import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/navigation.dart';
import '../../app/theme.dart';
import '../../core/session.dart';
import '../../shared/formatters.dart';
import '../../shared/label_resolver.dart';
import '../../shared/record_inputs.dart';
import '../../shared/rich_text_field.dart';
import '../../shared/surfaces.dart';
import '../../shared/widgets.dart';
import 'billing_gst_sheets_and_wizard.dart';
import 'mobile_parity_client.dart';

class BillingSettingsScreen extends StatelessWidget {
  const BillingSettingsScreen({required this.session, super.key});

  final Session session;

  @override
  Widget build(BuildContext context) =>
      SchemaSettingsScreen(session: session, pageKey: 'billing');
}

/// Generic schema-driven settings screen supporting controlled collapsible
/// groups, search, dependency toggling, live numbering previews, typed field
/// renderers, GST/tax/payment-method management, guided setup wizard, sticky
/// save footer, dirty-back confirmation, and version conflict handling.
class SchemaSettingsScreen extends StatefulWidget {
  const SchemaSettingsScreen({
    required this.session,
    required this.pageKey,
    super.key,
  });

  final Session session;
  final String pageKey;

  @override
  State<SchemaSettingsScreen> createState() => _SchemaSettingsScreenState();
}

class _SchemaSettingsScreenState extends State<SchemaSettingsScreen> {
  final Map<String, TextEditingController> _controllers = {};
  final Map<String, bool> _expanded = {};
  final Map<String, String> _fieldErrors = {};
  final Set<String> _dirtyKeys = {};

  Json? _schema;
  Json _values = {};
  Json _initialValues = {};
  Json _options = {};
  String _version = '';
  String _search = '';
  bool _loading = true;
  bool _saving = false;
  bool _permissionDenied = false;
  bool _setupBannerDismissed = false;
  String? _error;
  VoidCallback? _releaseBottomNav;

  bool get _isBilling => widget.pageKey == 'billing';

  bool get _canEdit {
    final perms = _schema?['permissions'];
    return perms is Map && perms['can_edit'] == true;
  }

  bool get _canManageTaxes {
    final perms = _schema?['permissions'];
    return _canEdit || (perms is Map && perms['can_manage_taxes'] == true);
  }

  bool get _canManagePaymentMethods {
    final perms = _schema?['permissions'];
    return _canEdit ||
        (perms is Map && perms['can_manage_payment_methods'] == true);
  }

  bool get _hasChanges => _dirtyKeys.isNotEmpty;

  bool get _needsBillingSetup {
    if (!_isBilling || !_canEdit || _setupBannerDismissed) return false;
    final setup = _options['setup_status'];
    if (setup is Map && setup['needs_setup'] == true) return true;
    final taxes = _optionList('taxes');
    final methods = _optionList('payment_methods');
    return taxes.isEmpty || methods.isEmpty;
  }

  @override
  void initState() {
    super.initState();
    _releaseBottomNav = bottomNavVisibility.acquire();
    unawaited(_load());
  }

  @override
  void dispose() {
    _releaseBottomNav?.call();
    for (final c in _controllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _syncControllersFromValues(Json values) {
    for (final entry in _controllers.entries) {
      final target = values[entry.key]?.toString() ?? '';
      if (entry.value.text != target) {
        entry.value.value = TextEditingValue(
          text: target,
          selection: TextSelection.collapsed(offset: target.length),
        );
      }
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
      _permissionDenied = false;
    });
    try {
      final data = await MobileParityClient(
        widget.session,
      ).fetchSettingsSchema(widget.pageKey);
      if (!mounted) return;
      _applyLoadedSchema(data);
    } catch (e) {
      if (!mounted) return;
      final denied = e is DioException && e.response?.statusCode == 403;
      setState(() {
        _loading = false;
        _permissionDenied = denied;
        _error = denied
            ? 'You do not have permission to view these settings.'
            : errorText(e);
      });
    }
  }

  void _applyLoadedSchema(Json data) {
    final rawValues = data['values'] is Map
        ? Map<String, dynamic>.from(data['values'] as Map)
        : <String, dynamic>{};
    final rawOptions = data['options'] is Map
        ? Map<String, dynamic>.from(data['options'] as Map)
        : <String, dynamic>{};
    final groups = _groupsFrom(data);

    _dirtyKeys.clear();
    _fieldErrors.clear();

    for (final g in groups) {
      final key = g['key']?.toString() ?? '';
      _expanded.putIfAbsent(key, () => g['default_expanded'] == true);
    }

    _syncControllersFromValues(rawValues);

    setState(() {
      _schema = data;
      _values = Map<String, dynamic>.from(rawValues);
      _initialValues = Map<String, dynamic>.from(rawValues);
      _options = rawOptions;
      _version = data['version']?.toString() ?? '';
      _loading = false;
    });

    if (_isBilling) {
      MobileParityState.instance.updateCachedBillingSettings(
        widget.session,
        data,
      );
    }
  }

  void _applyResourceMutationSnapshot(Json snapshot) {
    final nextVersion = snapshot['version']?.toString();
    final nextOptions = snapshot['options'] is Map
        ? Map<String, dynamic>.from(snapshot['options'] as Map)
        : null;
    final nextServerValues = snapshot['values'] is Map
        ? Map<String, dynamic>.from(snapshot['values'] as Map)
        : null;

    setState(() {
      if (nextVersion != null && nextVersion.isNotEmpty) {
        _version = nextVersion;
      }
      if (nextOptions != null) {
        _options = nextOptions;
      }
      if (nextServerValues != null) {
        for (final k in const [
          'billing_default_tax_mode',
          'billing_default_tax_id',
          'billing_default_tax_group_id',
          'billing_default_payment_terms',
          'billing_default_allowed_payment_modes',
        ]) {
          if (nextServerValues.containsKey(k)) {
            _values[k] = nextServerValues[k];
            _initialValues[k] = nextServerValues[k];
            _dirtyKeys.remove(k);
          }
        }
      }
    });

    if (_isBilling) {
      MobileParityState.instance.updateCachedBillingSettings(widget.session, {
        ...?_schema,
        'version': _version,
        'values': nextServerValues ?? _values,
        'options': _options,
      });
      widget.session.invalidateResources('billing_settings');
    }
  }

  List<Json> _groupsFrom([Json? source]) {
    final s = source ?? _schema;
    return [
      for (final g in (s?['groups'] as List? ?? const []))
        if (g is Map) Map<String, dynamic>.from(g),
    ];
  }

  List<Json> _fieldsOf(Json group) => [
    for (final f in (group['fields'] as List? ?? const []))
      if (f is Map) Map<String, dynamic>.from(f),
  ];

  List<Json> _optionList(String key) => [
    for (final item in (_options[key] as List? ?? const []))
      if (item is Map) Map<String, dynamic>.from(item),
  ];

  bool _isFieldVisible(Json field) {
    final dep = field['depends_on'];
    if (dep is! Map) return true;
    final key = dep['key']?.toString();
    if (key == null || key.isEmpty) return true;
    final current = optionValue(_values[key]);
    if (dep.containsKey('equals')) {
      return current?.toString() == dep['equals']?.toString();
    }
    if (dep['in'] is List) {
      return (dep['in'] as List).any(
        (v) => v?.toString() == current?.toString(),
      );
    }
    if (dep['not_empty'] == true) {
      return current != null && current.toString().trim().isNotEmpty;
    }
    return true;
  }

  TextEditingController _controllerFor(String key, Object? initialValue) {
    return _controllers.putIfAbsent(
      key,
      () => TextEditingController(text: initialValue?.toString() ?? ''),
    );
  }

  void _setFieldValue(String key, dynamic next) {
    setState(() {
      _values[key] = next;
      _fieldErrors.remove(key);
      if (_valuesEqual(_initialValues[key], next)) {
        _dirtyKeys.remove(key);
      } else {
        _dirtyKeys.add(key);
      }
    });
  }

  bool _valuesEqual(Object? a, Object? b) {
    if (a is List && b is List) {
      if (a.length != b.length) return false;
      for (var i = 0; i < a.length; i++) {
        if (a[i]?.toString() != b[i]?.toString()) return false;
      }
      return true;
    }
    return a?.toString() == b?.toString() && (a == null) == (b == null);
  }

  List<Json> _optionsForField(Json field) {
    final inline = field['options'];
    if (inline is List) {
      return [
        for (final o in inline)
          if (o is Map) Map<String, dynamic>.from(o),
      ];
    }
    final optKey = field['options_key']?.toString();
    if (optKey != null) return _optionList(optKey);
    return const [];
  }

  bool _validateClient() {
    final errors = <String, String>{};
    for (final group in _groupsFrom()) {
      for (final field in _fieldsOf(group)) {
        if (!_isFieldVisible(field) || field['read_only'] == true) continue;
        final key = field['key']?.toString() ?? '';
        final val = _values[key];
        final type = field['type']?.toString() ?? 'text';
        final rules = field['validation'] is Map
            ? field['validation'] as Map
            : const {};

        final isRequired =
            field['required'] == true || rules['required'] == true;
        final strVal = val?.toString().trim() ?? '';
        if (isRequired &&
            (val == null ||
                (val is String && strVal.isEmpty) ||
                (val is List && val.isEmpty))) {
          errors[key] = '${field['label'] ?? key} is required.';
          _expanded[group['key'].toString()] = true;
          continue;
        }
        final exactLen = (rules['length'] as num?)?.toInt();
        if (strVal.isNotEmpty &&
            exactLen != null &&
            strVal.length != exactLen) {
          errors[key] = 'Must be exactly $exactLen characters.';
          _expanded[group['key'].toString()] = true;
        }
        final maxLen = (rules['max_length'] as num?)?.toInt();
        if (strVal.isNotEmpty && maxLen != null && strVal.length > maxLen) {
          errors[key] = 'Must be at most $maxLen characters.';
          _expanded[group['key'].toString()] = true;
        }
        final pattern = rules['pattern']?.toString();
        if (strVal.isNotEmpty && pattern != null && pattern.isNotEmpty) {
          try {
            if (!RegExp(pattern).hasMatch(strVal)) {
              errors[key] = 'Invalid format.';
              _expanded[group['key'].toString()] = true;
            }
          } catch (_) {}
        }
        if ((type == 'number' || type == 'money') && strVal.isNotEmpty) {
          final numVal = num.tryParse(strVal);
          if (numVal == null) {
            errors[key] = 'Enter a valid number.';
            _expanded[group['key'].toString()] = true;
          } else {
            if (rules['min'] is num && numVal < (rules['min'] as num)) {
              errors[key] = 'Must be at least ${rules['min']}.';
              _expanded[group['key'].toString()] = true;
            }
            if (rules['max'] is num && numVal > (rules['max'] as num)) {
              errors[key] = 'Must be at most ${rules['max']}.';
              _expanded[group['key'].toString()] = true;
            }
          }
        }
      }
    }

    setState(() {
      _fieldErrors
        ..clear()
        ..addAll(errors);
    });
    return errors.isEmpty;
  }

  List<String> _collectSaveWarnings() {
    final warnings = <String>{};
    for (final group in _groupsFrom()) {
      final groupWarning = group['warning_on_save']?.toString().trim() ?? '';
      var groupTouched = false;
      for (final field in _fieldsOf(group)) {
        final key = field['key']?.toString() ?? '';
        if (_dirtyKeys.contains(key)) {
          groupTouched = true;
          final fieldWarning =
              field['warning_on_change']?.toString().trim() ?? '';
          if (fieldWarning.isNotEmpty) warnings.add(fieldWarning);
        }
      }
      if (groupTouched && groupWarning.isNotEmpty) {
        warnings.add(groupWarning);
      }
    }
    return warnings.toList();
  }

  Map<String, dynamic> _buildSavePayload() {
    final out = <String, dynamic>{};
    for (final group in _groupsFrom()) {
      for (final field in _fieldsOf(group)) {
        final key = field['key']?.toString() ?? '';
        if (!_dirtyKeys.contains(key)) continue;
        final type = field['type']?.toString() ?? 'text';
        var val = _values[key];
        if (type == 'number' || type == 'money') {
          if (val is String) {
            val =
                int.tryParse(val.trim()) ?? double.tryParse(val.trim()) ?? val;
          }
        } else if (type == 'boolean') {
          val = val == true;
        }
        out[key] = val;
      }
    }
    for (final group in _groupsFrom()) {
      final fields = _fieldsOf(group);
      final groupDirty = fields.any((f) => _dirtyKeys.contains(f['key']));
      if (!groupDirty) continue;
      for (final field in fields) {
        final key = field['key']?.toString() ?? '';
        if (field['read_only'] == true) continue;
        if (!out.containsKey(key) && _isFieldVisible(field)) {
          var val = _values[key];
          final type = field['type']?.toString() ?? 'text';
          if (type == 'number' || type == 'money') {
            if (val is String) {
              val =
                  int.tryParse(val.trim()) ??
                  double.tryParse(val.trim()) ??
                  val;
            }
          }
          out[key] = val;
        }
      }
    }
    return out;
  }

  Future<void> _save({bool force = false}) async {
    if (!_canEdit || !_hasChanges) return;
    if (!_validateClient()) return;

    if (!force) {
      final warnings = _collectSaveWarnings();
      if (warnings.isNotEmpty) {
        final proceed = await showDialog<bool>(
          context: context,
          useRootNavigator: true,
          builder: (ctx) => AlertDialog(
            title: const Text('Confirm workspace change'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 8,
              children: [
                for (final w in warnings) Text('• $w'),
                const Text('Apply these changes to the workspace?'),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(ctx).pop(true),
                child: const Text('Save changes'),
              ),
            ],
          ),
        );
        if (proceed != true || !mounted) return;
      }
    }

    setState(() {
      _saving = true;
      _fieldErrors.clear();
    });

    try {
      final payload = _buildSavePayload();
      final res = await MobileParityClient(widget.session).saveSettings(
        widget.pageKey,
        values: payload,
        version: _version,
        force: force,
      );
      if (!mounted) return;
      final nextValues = res['values'] is Map
          ? Map<String, dynamic>.from(res['values'] as Map)
          : _values;
      _syncControllersFromValues(nextValues);
      setState(() {
        _version = res['version']?.toString() ?? _version;
        _values = Map<String, dynamic>.from(nextValues);
        _initialValues = Map<String, dynamic>.from(nextValues);
        _dirtyKeys.clear();
        _saving = false;
      });
      if (_isBilling) {
        MobileParityState.instance.updateCachedBillingSettings(widget.session, {
          ...?_schema,
          'version': _version,
          'values': nextValues,
          'options': _options,
        });
        widget.session.invalidateResources('billing_settings');
      }
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Billing settings saved.')));
    } on DioException catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      final status = e.response?.statusCode;
      final body = e.response?.data;
      if (status == 409 && body is Map) {
        final serverVersion = body['current_version']?.toString() ?? '';
        final serverValues = body['current_values'] is Map
            ? Map<String, dynamic>.from(body['current_values'] as Map)
            : null;
        final choice = await showDialog<String>(
          context: context,
          useRootNavigator: true,
          builder: (ctx) => AlertDialog(
            title: const Text('Settings changed on web'),
            content: Text(
              body['message']?.toString() ??
                  'Someone updated these settings since you opened them. Reload the latest values or overwrite with your changes?',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop('cancel'),
                child: const Text('Cancel'),
              ),
              OutlinedButton(
                onPressed: () => Navigator.of(ctx).pop('reload'),
                child: const Text('Reload'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(ctx).pop('overwrite'),
                child: const Text('Overwrite'),
              ),
            ],
          ),
        );
        if (!mounted) return;
        if (choice == 'reload') {
          if (serverValues != null) {
            _syncControllersFromValues(serverValues);
            setState(() {
              _version = serverVersion;
              _values = Map<String, dynamic>.from(serverValues);
              _initialValues = Map<String, dynamic>.from(serverValues);
              _dirtyKeys.clear();
              _fieldErrors.clear();
            });
          } else {
            await _load();
          }
        } else if (choice == 'overwrite') {
          await _save(force: true);
        }
        return;
      }
      if (status == 422 && body is Map && body['errors'] is Map) {
        final nextErrors = <String, String>{};
        (body['errors'] as Map).forEach((k, v) {
          final msg = v is List && v.isNotEmpty
              ? v.first.toString()
              : v.toString();
          nextErrors[k.toString()] = msg;
        });
        setState(() {
          _fieldErrors.addAll(nextErrors);
          for (final g in _groupsFrom()) {
            if (_fieldsOf(g).any((f) => nextErrors.containsKey(f['key']))) {
              _expanded[g['key'].toString()] = true;
            }
          }
        });
      }
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(errorText(e))));
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(errorText(e))));
    }
  }

  Future<bool> _confirmDiscard() async {
    if (!_hasChanges) return true;
    final discard = await showDialog<bool>(
      context: context,
      useRootNavigator: true,
      builder: (ctx) => AlertDialog(
        title: const Text('Discard unsaved changes?'),
        content: const Text(
          'You have unsaved changes in Billing Settings. Leave without saving?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Keep editing'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Discard'),
          ),
        ],
      ),
    );
    return discard == true;
  }

  Future<void> _openSetupWizard() async {
    final result = await Navigator.of(context, rootNavigator: true).push<Json>(
      MaterialPageRoute<Json>(
        settings: const RouteSettings(name: '/wizard/billing-setup'),
        builder: (_) => BillingSetupWizardScreen(
          session: widget.session,
          initialSchema: _schema ?? const <String, dynamic>{},
          initialValues: _values,
          initialOptions: _options,
          initialVersion: _version,
        ),
      ),
    );
    if (result != null && mounted) {
      final nextValues = result['values'] is Map
          ? Map<String, dynamic>.from(result['values'] as Map)
          : _values;
      final nextOptions = result['options'] is Map
          ? Map<String, dynamic>.from(result['options'] as Map)
          : _options;
      _syncControllersFromValues(nextValues);
      setState(() {
        _version = result['version']?.toString() ?? _version;
        _values = nextValues;
        _initialValues = Map<String, dynamic>.from(nextValues);
        _options = nextOptions;
        _dirtyKeys.clear();
        _setupBannerDismissed = true;
      });
      toast(context, 'Billing & GST setup updated.');
    }
  }

  Widget _buildNumberingPreviewCard(String scope) {
    final prefix = _values['${scope}_prefix']?.toString() ?? '';
    final nextNumber =
        int.tryParse(_values['${scope}_next_number']?.toString() ?? '1') ?? 1;
    final padding =
        int.tryParse(_values['${scope}_padding']?.toString() ?? '5') ?? 5;
    final format = _values['${scope}_format']?.toString() ?? 'prefix_number';
    final customFormat = _values['${scope}_custom_format']?.toString();
    final fyNumbering =
        _values['${scope}_fiscal_year_numbering']?.toString() ?? 'continuous';

    final tokens = _options['fiscal_year_tokens'] is Map
        ? _options['fiscal_year_tokens'] as Map
        : null;
    final preview = BillingNumberingFormatter.preview(
      prefix: prefix,
      nextNumber: nextNumber,
      padding: padding,
      format: format,
      customFormat: customFormat,
      fiscalYear: tokens?['{FY}']?.toString(),
    );
    final label = switch (scope) {
      'invoices' => 'Next invoice',
      'quotes' => 'Next quote',
      'credit_notes' => 'Next credit note',
      _ => 'Next number',
    };
    final repeatsWarning =
        fyNumbering == 'restart_each_fiscal_year' &&
        !BillingNumberingFormatter.hasFiscalYearToken(format, customFormat);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: Theme.of(
              context,
            ).colorScheme.primaryContainer.withValues(alpha: .35),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            children: [
              const Icon(Icons.tag_outlined, size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '$label: $preview',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
        ),
        if (repeatsWarning)
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: zoomAmber.withValues(alpha: .12),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: zoomAmber.withValues(alpha: .4)),
            ),
            child: const Text(
              'Restarting each fiscal year without {FY} or {FY_YY} in the format can repeat numbers across fiscal years.',
              style: TextStyle(fontSize: 12),
            ),
          ),
      ],
    );
  }

  Widget _buildTaxesAndMethodsExtras() {
    final taxes = _optionList('taxes');
    final groups = _optionList('tax_groups');
    final methods = _optionList('payment_methods');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        const Divider(height: 8),
        Row(
          children: [
            const Expanded(
              child: Text(
                'Taxes & GST Rates',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
            if (_canManageTaxes)
              Wrap(
                spacing: 6,
                children: [
                  TextButton.icon(
                    onPressed: () async {
                      final res = await showBillingGstPresetSheet(
                        context,
                        widget.session,
                      );
                      if (res != null && mounted) {
                        _applyResourceMutationSnapshot(res);
                        toast(context, 'India GST rates applied.');
                      }
                    },
                    icon: const Icon(Icons.auto_awesome_outlined, size: 16),
                    label: const Text('GST Pack'),
                  ),
                  FilledButton.tonalIcon(
                    onPressed: () async {
                      final res = await showBillingTaxEditorSheet(
                        context,
                        widget.session,
                      );
                      if (res != null && mounted) {
                        _applyResourceMutationSnapshot(res);
                        toast(context, 'Tax rate saved.');
                      }
                    },
                    icon: const Icon(Icons.add, size: 16),
                    label: const Text('Add Tax'),
                  ),
                ],
              ),
          ],
        ),
        if (taxes.isEmpty)
          Text(
            'No taxes or GST rates configured yet.',
            style: Theme.of(context).textTheme.bodySmall,
          )
        else
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 6,
            children: [
              for (final tax in taxes)
                Surface(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  child: InkWell(
                    onTap: _canManageTaxes
                        ? () async {
                            final res = await showBillingTaxEditorSheet(
                              context,
                              widget.session,
                              existing: tax,
                            );
                            if (res != null && mounted) {
                              _applyResourceMutationSnapshot(res);
                              toast(context, 'Taxes updated.');
                            }
                          }
                        : null,
                    child: Row(
                      spacing: 8,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            spacing: 2,
                            children: [
                              Text(
                                tax['label']?.toString() ??
                                    tax['name']?.toString() ??
                                    'Tax',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Wrap(
                                spacing: 6,
                                runSpacing: 4,
                                children: [
                                  if (tax['is_default'] == true)
                                    const Pill('Default', color: zoomTeal),
                                  if (tax['is_compound'] == true)
                                    const Pill('Compound', color: zoomAmber),
                                  if (tax['role'] == 'withheld')
                                    const Pill('Withheld', color: zoomViolet),
                                ],
                              ),
                            ],
                          ),
                        ),
                        if (_canManageTaxes)
                          const Icon(Icons.edit_outlined, size: 18),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        Row(
          children: [
            const Expanded(
              child: Text(
                'Tax Groups (Composite GST)',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
            if (_canManageTaxes)
              OutlinedButton.icon(
                onPressed: taxes.length < 2
                    ? null
                    : () async {
                        final res = await showBillingTaxGroupEditorSheet(
                          context,
                          widget.session,
                          availableTaxes: taxes,
                        );
                        if (res != null && mounted) {
                          _applyResourceMutationSnapshot(res);
                          toast(context, 'Tax group saved.');
                        }
                      },
                icon: const Icon(Icons.layers_outlined, size: 16),
                label: const Text('Add Group'),
              ),
          ],
        ),
        if (groups.isEmpty)
          Text(
            taxes.length < 2
                ? 'Add at least 2 taxes (e.g. CGST 9% and SGST 9%) to create a composite tax group.'
                : 'No tax groups configured.',
            style: Theme.of(context).textTheme.bodySmall,
          )
        else
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 6,
            children: [
              for (final group in groups)
                Surface(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  child: InkWell(
                    onTap: _canManageTaxes
                        ? () async {
                            final res = await showBillingTaxGroupEditorSheet(
                              context,
                              widget.session,
                              availableTaxes: taxes,
                              existing: group,
                            );
                            if (res != null && mounted) {
                              _applyResourceMutationSnapshot(res);
                              toast(context, 'Tax groups updated.');
                            }
                          }
                        : null,
                    child: Row(
                      spacing: 8,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            spacing: 2,
                            children: [
                              Row(
                                spacing: 6,
                                children: [
                                  Expanded(
                                    child: Text(
                                      group['label']?.toString() ??
                                          group['name']?.toString() ??
                                          'Tax group',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                  if (group['is_default'] == true)
                                    const Pill('Default', color: zoomTeal),
                                ],
                              ),
                              if ((group['taxes_summary'] ?? '')
                                  .toString()
                                  .isNotEmpty)
                                Text(
                                  group['taxes_summary'].toString(),
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                            ],
                          ),
                        ),
                        if (_canManageTaxes)
                          const Icon(Icons.edit_outlined, size: 18),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        const Divider(height: 8),
        Row(
          children: [
            const Expanded(
              child: Text(
                'Payment Methods Registry',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
            if (_canManagePaymentMethods)
              OutlinedButton.icon(
                onPressed: () async {
                  final res = await showBillingPaymentMethodEditorSheet(
                    context,
                    widget.session,
                  );
                  if (res != null && mounted) {
                    _applyResourceMutationSnapshot(res);
                    toast(context, 'Payment method added.');
                  }
                },
                icon: const Icon(Icons.add, size: 16),
                label: const Text('Add Method'),
              ),
          ],
        ),
        if (methods.isEmpty)
          Text(
            'No payment methods configured.',
            style: Theme.of(context).textTheme.bodySmall,
          )
        else
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final method in methods)
                InputChip(
                  label: Text(
                    method['label']?.toString() ??
                        method['name']?.toString() ??
                        'Method',
                  ),
                  onPressed: _canManagePaymentMethods
                      ? () async {
                          final res = await showBillingPaymentMethodEditorSheet(
                            context,
                            widget.session,
                            existing: method,
                          );
                          if (res != null && mounted) {
                            _applyResourceMutationSnapshot(res);
                            toast(context, 'Payment methods updated.');
                          }
                        }
                      : null,
                ),
            ],
          ),
      ],
    );
  }

  Widget _buildField(Json field) {
    final key = field['key']?.toString() ?? '';
    final label = field['label']?.toString() ?? LabelResolver.humanizeKey(key);
    final type = field['type']?.toString() ?? 'text';
    final helpText = field['help_text']?.toString().trim() ?? '';
    final readOnly = !_canEdit || field['read_only'] == true;
    final error = _fieldErrors[key];
    final val = _values[key];
    final options = _optionsForField(field);

    switch (type) {
      case 'boolean':
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: readOnly ? null : () => _setFieldValue(key, val != true),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  spacing: 12,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 2,
                        children: [
                          Text(
                            label,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          if (helpText.isNotEmpty)
                            Text(
                              helpText,
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                        ],
                      ),
                    ),
                    Switch.adaptive(
                      value: val == true,
                      onChanged: readOnly
                          ? null
                          : (next) => _setFieldValue(key, next),
                    ),
                  ],
                ),
              ),
            ),
            if (error != null)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  error,
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.error,
                    fontSize: 12,
                  ),
                ),
              ),
          ],
        );

      case 'select':
        final rawOpt = optionValue(val)?.toString() ?? '';
        final selectedLabel = rawOpt.isEmpty
            ? 'Select...'
            : (options
                      .where((o) => optionValue(o)?.toString() == rawOpt)
                      .firstOrNull?['label']
                      ?.toString() ??
                  LabelResolver.humanizeKey(rawOpt));
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 4,
          children: [
            InkWell(
              onTap: readOnly
                  ? null
                  : () async {
                      final picked = await pickRecord(
                        context,
                        title: 'Select $label',
                        selected: val,
                        load: (q) async => options
                            .where(
                              (o) =>
                                  q.trim().isEmpty ||
                                  (o['label'] ?? '')
                                      .toString()
                                      .toLowerCase()
                                      .contains(q.trim().toLowerCase()) ||
                                  (o['value'] ?? '')
                                      .toString()
                                      .toLowerCase()
                                      .contains(q.trim().toLowerCase()),
                            )
                            .toList(),
                      );
                      if (picked != null && mounted) {
                        _setFieldValue(key, optionValue(picked));
                      }
                    },
              child: InputDecorator(
                decoration: InputDecoration(
                  labelText: label,
                  errorText: error,
                  helperText: helpText.isEmpty ? null : helpText,
                  helperMaxLines: 3,
                  suffixIcon: Icon(
                    readOnly ? Icons.lock_outline : Icons.chevron_right,
                  ),
                ),
                child: Text(selectedLabel),
              ),
            ),
            if (_isBilling &&
                key == 'billing_default_payment_terms' &&
                _canEdit)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () async {
                    final res = await showBillingPaymentTermEditorSheet(
                      context,
                      widget.session,
                    );
                    if (res != null && mounted) {
                      _applyResourceMutationSnapshot(res);
                      toast(context, 'Payment term added.');
                    }
                  },
                  icon: const Icon(Icons.add, size: 16),
                  label: const Text('Add custom payment term'),
                ),
              ),
          ],
        );

      case 'multiselect':
        final currentSet = {
          for (final item in (val is List ? val : const []))
            if (optionValue(item) != null) optionValue(item).toString(),
        };
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 6,
          children: [
            Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
            if (options.isEmpty)
              Text(
                'No options configured.',
                style: Theme.of(context).textTheme.bodySmall,
              )
            else
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (final opt in options)
                    FilterChip(
                      label: Text(opt['label']?.toString() ?? ''),
                      selected: currentSet.contains(
                        optionValue(opt)?.toString(),
                      ),
                      onSelected: readOnly
                          ? null
                          : (selected) {
                              final rawVal = optionValue(opt);
                              if (rawVal == null) return;
                              final next = List<dynamic>.from(
                                val is List ? val : const [],
                              );
                              if (selected) {
                                if (!next.any(
                                  (x) => x.toString() == rawVal.toString(),
                                )) {
                                  next.add(rawVal);
                                }
                              } else {
                                next.removeWhere(
                                  (x) => x.toString() == rawVal.toString(),
                                );
                              }
                              _setFieldValue(key, next);
                            },
                    ),
                ],
              ),
            if (helpText.isNotEmpty)
              Text(helpText, style: Theme.of(context).textTheme.bodySmall),
            if (error != null)
              Text(
                error,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.error,
                  fontSize: 12,
                ),
              ),
          ],
        );

      case 'rich_text':
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 4,
          children: [
            RichTextField(
              value: val,
              enabled: !readOnly,
              decoration: InputDecoration(
                labelText: label,
                errorText: error,
                helperText: helpText.isEmpty ? null : helpText,
                helperMaxLines: 3,
              ),
              onChanged: (next) => _setFieldValue(key, next),
            ),
          ],
        );

      case 'template':
        final ctrl = _controllerFor(key, val);
        final tags = (field['merge_tags'] as List? ?? const [])
            .map((tag) => tag.toString())
            .toList();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 6,
          children: [
            TextFormField(
              controller: ctrl,
              readOnly: readOnly,
              maxLines: 5,
              minLines: 3,
              decoration: InputDecoration(
                labelText: label,
                errorText: error,
                helperText: helpText.isEmpty ? null : helpText,
                helperMaxLines: 3,
              ),
              onChanged: (v) => _setFieldValue(key, v),
            ),
            if (!readOnly && tags.isNotEmpty)
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final tag in tags.take(12))
                    ActionChip(
                      visualDensity: VisualDensity.compact,
                      label: Text(tag, style: const TextStyle(fontSize: 11)),
                      onPressed: () {
                        final next = ctrl.text.isEmpty
                            ? tag
                            : '${ctrl.text}\n$tag';
                        ctrl.value = TextEditingValue(
                          text: next,
                          selection: TextSelection.collapsed(
                            offset: next.length,
                          ),
                        );
                        _setFieldValue(key, next);
                      },
                    ),
                ],
              ),
          ],
        );

      case 'color':
      case 'colour':
        final ctrl = _controllerFor(key, val);
        return TextFormField(
          controller: ctrl,
          readOnly: readOnly,
          decoration: InputDecoration(
            labelText: label,
            errorText: error,
            helperText: helpText.isEmpty ? null : helpText,
            prefixIcon: const Icon(Icons.palette_outlined),
          ),
          onChanged: (v) => _setFieldValue(key, v),
        );

      case 'record_picker':
      case 'record':
        final resource = field['related_resource']?.toString();
        final pickedLabel = LabelResolver.safeText(val, fallback: 'Select...');
        return InkWell(
          onTap: readOnly
              ? null
              : () async {
                  final picked = await pickRecord(
                    context,
                    title: 'Select $label',
                    selected: val,
                    resource: resource,
                    load: (q) async => options
                        .where(
                          (o) =>
                              q.trim().isEmpty ||
                              (o['label'] ?? '')
                                  .toString()
                                  .toLowerCase()
                                  .contains(q.trim().toLowerCase()),
                        )
                        .toList(),
                  );
                  if (picked != null && mounted) {
                    _setFieldValue(key, toSelectedRecordOption(picked));
                  }
                },
          child: InputDecorator(
            decoration: InputDecoration(
              labelText: label,
              errorText: error,
              helperText: helpText.isEmpty ? null : helpText,
              suffixIcon: const Icon(Icons.chevron_right),
            ),
            child: Text(pickedLabel),
          ),
        );

      case 'file':
        return InputDecorator(
          decoration: InputDecoration(
            labelText: label,
            errorText: error,
            helperText: helpText.isEmpty ? null : helpText,
            prefixIcon: const Icon(Icons.attach_file_outlined),
          ),
          child: Text(
            LabelResolver.safeText(val, fallback: 'No file selected'),
          ),
        );

      case 'number':
      case 'money':
        final ctrl = _controllerFor(key, val);
        final currencyCode =
            (_values['billing_base_currency']?.toString().trim() ?? '');
        return TextFormField(
          controller: ctrl,
          readOnly: readOnly,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText: label,
            errorText: error,
            helperText: helpText.isEmpty ? null : helpText,
            helperMaxLines: 3,
            prefixText: type == 'money' && currencyCode.isNotEmpty
                ? '$currencyCode '
                : null,
            suffixIcon: readOnly
                ? const Icon(Icons.lock_outline, size: 18)
                : null,
          ),
          onChanged: (v) => _setFieldValue(key, v),
        );

      default:
        final ctrl = _controllerFor(key, val);
        return TextFormField(
          controller: ctrl,
          readOnly: readOnly,
          decoration: InputDecoration(
            labelText: label,
            hintText: field['placeholder']?.toString(),
            errorText: error,
            helperText: helpText.isEmpty ? null : helpText,
            helperMaxLines: 3,
            suffixIcon: readOnly
                ? const Icon(Icons.lock_outline, size: 18)
                : null,
          ),
          onChanged: (v) => _setFieldValue(key, v),
        );
    }
  }

  Widget _buildBillingExtrasSection() {
    final fxProviders = _optionList('fx_providers');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        Surface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 8,
            children: [
              const Text(
                'Exchange Rates & Catalog',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
              if (fxProviders.isEmpty)
                Text(
                  'No exchange rate providers configured.',
                  style: Theme.of(context).textTheme.bodySmall,
                )
              else
                for (final p in fxProviders)
                  Row(
                    spacing: 8,
                    children: [
                      const Icon(Icons.currency_exchange_outlined, size: 18),
                      Expanded(
                        child: Text(
                          p['label']?.toString() ??
                              p['service']?.toString() ??
                              'FX Provider',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ),
                    ],
                  ),
              const Divider(height: 6),
              InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => context.push('/more/billing_items'),
                child: const Padding(
                  padding: EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      Icon(Icons.inventory_2_outlined, size: 18),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Manage Billing Items & Catalog',
                          style: TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ),
                      Icon(Icons.chevron_right),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final title = _schema?['title']?.toString() ?? 'Billing Settings';
    final groups = _groupsFrom();
    final q = _search.trim().toLowerCase();

    final filteredGroups = <(Json, List<Json>)>[];
    for (final g in groups) {
      final gKey = g['key']?.toString() ?? '';
      final gTitle = (g['title'] ?? '').toString().toLowerCase();
      final matchesTaxesExtra =
          _isBilling &&
          gKey == 'taxes_and_methods' &&
          ('gst cgst sgst igst tax group slab payment method'.contains(q) ||
              q.contains('gst') ||
              q.contains('tax'));
      final fields = _fieldsOf(g).where((f) {
        if (!_isFieldVisible(f)) return false;
        if (q.isEmpty || matchesTaxesExtra) return true;
        final lbl = (f['label'] ?? '').toString().toLowerCase();
        final k = (f['key'] ?? '').toString().toLowerCase();
        final help = (f['help_text'] ?? '').toString().toLowerCase();
        return lbl.contains(q) ||
            k.contains(q) ||
            help.contains(q) ||
            gTitle.contains(q);
      }).toList();
      if (fields.isNotEmpty || matchesTaxesExtra) {
        filteredGroups.add((g, fields));
      }
    }

    final footerDisabledReason = !_canEdit
        ? 'Read-only access — edit permission required'
        : !_hasChanges
        ? 'No changes to save'
        : null;

    return PopScope(
      canPop: !_hasChanges,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (await _confirmDiscard() && context.mounted) {
          Navigator.of(context).pop();
        }
      },
      child: Scaffold(
        resizeToAvoidBottomInset: true,
        appBar: AppBar(
          title: Text(title),
          actions: [
            if (_isBilling && _canEdit && !_loading && _error == null)
              IconButton(
                tooltip: 'Setup Wizard',
                onPressed: _saving ? null : _openSetupWizard,
                icon: const Icon(Icons.auto_fix_high_outlined),
              ),
            IconButton(
              tooltip: 'Refresh',
              onPressed: _loading || _saving ? null : _load,
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        body: _loading
            ? const SkeletonList()
            : _error != null
            ? StatePanel(
                _permissionDenied
                    ? 'Access restricted'
                    : 'Could not load settings',
                message: _error,
                icon: _permissionDenied
                    ? Icons.lock_outline
                    : Icons.warning_amber_outlined,
                action: _permissionDenied ? null : _load,
              )
            : Column(
                children: [
                  if (!_canEdit)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 10,
                      ),
                      color: zoomAmber.withValues(alpha: .14),
                      child: const Row(
                        spacing: 8,
                        children: [
                          Icon(Icons.visibility_outlined, size: 18),
                          Expanded(
                            child: Text(
                              'Read-only view: you can inspect Billing settings, but lack permission to edit them.',
                              style: TextStyle(fontSize: 12),
                            ),
                          ),
                        ],
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
                    child: SearchField(
                      key: const ValueKey('billing-settings-search'),
                      hintText: 'Search settings, GST, numbering...',
                      dense: true,
                      debounce: Duration.zero,
                      onChanged: (v) {
                        if (_search != v) {
                          setState(() => _search = v);
                        }
                      },
                    ),
                  ),
                  Expanded(
                    child: RefreshIndicator(
                      onRefresh: _load,
                      child: SingleChildScrollView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          spacing: 12,
                          children: [
                            if (_isBilling && _canEdit && q.isEmpty)
                              Surface(
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  spacing: 8,
                                  children: [
                                    Row(
                                      spacing: 8,
                                      children: [
                                        Icon(
                                          Icons.auto_fix_high_outlined,
                                          color: colors.primary,
                                          size: 20,
                                        ),
                                        Expanded(
                                          child: Text(
                                            _needsBillingSetup
                                                ? 'Finish Billing & GST Setup'
                                                : 'Quick Billing & GST Setup',
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                        ),
                                        if (_needsBillingSetup)
                                          const Pill(
                                            'Recommended',
                                            color: zoomAmber,
                                          ),
                                      ],
                                    ),
                                    Text(
                                      _needsBillingSetup
                                          ? 'Configure base currency, GST slabs, payment methods, and invoice prefixes in 4 guided steps.'
                                          : 'Run the 4-step wizard anytime to update currency, GST slabs, payment methods, or prefixes.',
                                      style: Theme.of(
                                        context,
                                      ).textTheme.bodySmall,
                                    ),
                                    Row(
                                      spacing: 8,
                                      children: [
                                        FilledButton.tonalIcon(
                                          onPressed: _openSetupWizard,
                                          icon: const Icon(
                                            Icons.play_arrow_rounded,
                                            size: 18,
                                          ),
                                          label: const Text('Setup Wizard'),
                                        ),
                                        if (_needsBillingSetup)
                                          TextButton(
                                            onPressed: () => setState(
                                              () =>
                                                  _setupBannerDismissed = true,
                                            ),
                                            child: const Text('Dismiss'),
                                          ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            if (filteredGroups.isEmpty)
                              const StatePanel(
                                'No matching settings',
                                message: 'Try a different search term.',
                                icon: Icons.search_off_outlined,
                              )
                            else
                              for (final (group, fields) in filteredGroups)
                                _ControlledGroupCard(
                                  key: ValueKey(
                                    'settings-group-${group['key']}',
                                  ),
                                  title: group['title']?.toString() ?? '',
                                  subtitle: group['description']?.toString(),
                                  expanded:
                                      q.isNotEmpty ||
                                      (_expanded[group['key']?.toString()] ??
                                          false),
                                  onToggle: () {
                                    final key = group['key'].toString();
                                    setState(() {
                                      _expanded[key] =
                                          !(_expanded[key] ?? false);
                                    });
                                  },
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    spacing: 14,
                                    children: [
                                      if (group['preview_scope'] != null)
                                        _buildNumberingPreviewCard(
                                          group['preview_scope'].toString(),
                                        ),
                                      for (final field in fields)
                                        _buildField(field),
                                      if (_isBilling &&
                                          group['key'] == 'taxes_and_methods')
                                        _buildTaxesAndMethodsExtras(),
                                    ],
                                  ),
                                ),
                            if (_isBilling &&
                                (q.isEmpty ||
                                    'exchange rates billing items fx'.contains(
                                      q,
                                    ) ||
                                    q.contains('fx') ||
                                    q.contains('exchange')))
                              _buildBillingExtrasSection(),
                          ],
                        ),
                      ),
                    ),
                  ),
                  SafeArea(
                    top: false,
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
                      decoration: BoxDecoration(
                        color: colors.surface,
                        border: Border(
                          top: BorderSide(
                            color: colors.outline.withValues(alpha: .45),
                          ),
                        ),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: 6,
                        children: [
                          if (footerDisabledReason != null)
                            Text(
                              footerDisabledReason,
                              textAlign: TextAlign.center,
                              style: Theme.of(context).textTheme.bodySmall
                                  ?.copyWith(color: colors.onSurfaceVariant),
                            ),
                          GradientButton(
                            'Save changes',
                            _canEdit && _hasChanges && !_saving ? _save : null,
                            busy: _saving,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

/// Controlled accordion card keeping collapsed field states mounted via
/// [Visibility(maintainState: true)] so collapsing/expanding never disposes
/// active form controllers or hits `PageStorageKey` / `ExpansionTile` races.
class _ControlledGroupCard extends StatelessWidget {
  const _ControlledGroupCard({
    required this.title,
    required this.expanded,
    required this.onToggle,
    required this.child,
    this.subtitle,
    super.key,
  });

  final String title;
  final String? subtitle;
  final bool expanded;
  final VoidCallback onToggle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.disableAnimationsOf(context);
    return Surface(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: onToggle,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                spacing: 10,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 2,
                      children: [
                        Text(
                          title,
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                        if (subtitle != null && subtitle!.trim().isNotEmpty)
                          Text(
                            subtitle!,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                      ],
                    ),
                  ),
                  AnimatedRotation(
                    turns: expanded ? 0.5 : 0,
                    duration: reduced
                        ? Duration.zero
                        : const Duration(milliseconds: 180),
                    child: const Icon(Icons.expand_more),
                  ),
                ],
              ),
            ),
          ),
          AnimatedSize(
            duration: reduced
                ? Duration.zero
                : const Duration(milliseconds: 200),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: Visibility(
              visible: expanded,
              maintainState: true,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 2, 14, 14),
                child: child,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
