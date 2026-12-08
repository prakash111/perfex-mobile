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
import 'billing_settings_sheets.dart';
import 'deals_settings_wizard.dart';
import 'mobile_parity_client.dart';

class BillingSettingsScreen extends StatelessWidget {
  const BillingSettingsScreen({required this.session, super.key});

  final Session session;

  @override
  Widget build(BuildContext context) =>
      SchemaSettingsScreen(session: session, pageKey: 'billing');
}

class _BillingMatch {
  const _BillingMatch({
    required this.step,
    required this.label,
    this.docScope,
    this.fieldKey,
  });

  final int step;
  final String label;
  final String? docScope;
  final String? fieldKey;
}

/// Schema-driven settings screen. For `billing`, renders a clean 5-step
/// wizard matching Core Perfex Next's global billing architecture without
/// custom regional hardcoding or overwhelming long-scroll accordions.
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
  static const List<String> _billingStepTitles = [
    'General & Currency',
    'Taxes & Tax Groups',
    'Payment Methods & Company Info',
    'Numbering & Document Defaults',
    'Billing Items & Exchange Rates',
  ];

  static const List<String> _billingStepShort = [
    '1. General',
    '2. Taxes',
    '3. Payments & Info',
    '4. Numbering & Docs',
    '5. Catalog & FX',
  ];

  final Map<String, TextEditingController> _controllers = {};
  final Map<String, String> _fieldErrors = {};
  final Set<String> _dirtyKeys = {};
  final ScrollController _bodyScrollCtrl = ScrollController();

  Json? _schema;
  Json _values = {};
  Json _initialValues = {};
  Json _options = {};
  String _version = '';
  String _search = '';
  int _step = 0;
  String _docScope = 'invoices';
  bool _loading = true;
  bool _saving = false;
  bool _permissionDenied = false;
  String? _error;
  VoidCallback? _releaseBottomNav;

  bool get _isBilling => widget.pageKey == 'billing';
  bool get _isDeals => widget.pageKey == 'deals';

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

  @override
  void initState() {
    super.initState();
    _releaseBottomNav = bottomNavVisibility.acquire();
    unawaited(_load());
  }

  @override
  void dispose() {
    _releaseBottomNav?.call();
    _bodyScrollCtrl.dispose();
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

    _dirtyKeys.clear();
    _fieldErrors.clear();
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
          'default_pipeline_id',
          'deals_lost_reason_required',
          'deals_create_on_lead_conversion',
          'deals_won_on_document_accepted',
          'deals_rotting_enabled',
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

  Json? _groupByKey(String key) {
    for (final g in _groupsFrom()) {
      if (g['key']?.toString() == key) return g;
    }
    return null;
  }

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

  int _stepForField(String groupKey, String fieldKey) {
    if (groupKey == 'invoices_numbering' ||
        groupKey == 'quotes_numbering' ||
        groupKey == 'estimates_numbering' ||
        groupKey == 'credit_notes_numbering' ||
        groupKey == 'document_defaults' ||
        groupKey == 'recurring_invoices' ||
        fieldKey.startsWith('invoices_') ||
        fieldKey.startsWith('quotes_') ||
        fieldKey.startsWith('estimates_') ||
        fieldKey.startsWith('credit_notes_') ||
        fieldKey.startsWith('recurring_invoice_')) {
      return 3;
    }
    if (groupKey == 'general') {
      if (fieldKey == 'billing_address_format' ||
          fieldKey == 'billing_company_information') {
        return 2;
      }
      return 0;
    }
    if (groupKey == 'taxes_and_methods') {
      if (fieldKey == 'billing_default_allowed_payment_modes') {
        return 2;
      }
      return 1;
    }
    return 0;
  }

  String? _docScopeForField(String groupKey, String fieldKey) {
    if (groupKey == 'invoices_numbering' || fieldKey.startsWith('invoices_')) {
      return 'invoices';
    }
    if (groupKey == 'quotes_numbering' || fieldKey.startsWith('quotes_')) {
      return 'quotes';
    }
    if (groupKey == 'estimates_numbering' ||
        fieldKey.startsWith('estimates_')) {
      return 'estimates';
    }
    if (groupKey == 'credit_notes_numbering' ||
        fieldKey.startsWith('credit_notes_')) {
      return 'credit_notes';
    }
    if (groupKey == 'recurring_invoices' ||
        fieldKey.startsWith('recurring_invoice_')) {
      return 'recurring';
    }
    return null;
  }

  bool _stepHasDirty(int stepIndex) {
    for (final g in _groupsFrom()) {
      final gk = g['key']?.toString() ?? '';
      for (final f in _fieldsOf(g)) {
        final fk = f['key']?.toString() ?? '';
        if (_dirtyKeys.contains(fk) && _stepForField(gk, fk) == stepIndex) {
          return true;
        }
      }
    }
    return false;
  }

  void _goToStep(int target, {String? docScope}) {
    final clamped = target.clamp(0, _billingStepTitles.length - 1);
    setState(() {
      _step = clamped;
      if (docScope != null) _docScope = docScope;
    });
    if (_bodyScrollCtrl.hasClients) {
      _bodyScrollCtrl.jumpTo(0);
    }
  }

  List<_BillingMatch> _billingSearchMatches(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return const [];
    final hits = <_BillingMatch>[];
    final seen = <String>{};

    void addHit(int step, String label, {String? docScope, String? fieldKey}) {
      final token = '$step:${docScope ?? ''}:${fieldKey ?? label}';
      if (seen.add(token)) {
        hits.add(
          _BillingMatch(
            step: step,
            label: label,
            docScope: docScope,
            fieldKey: fieldKey,
          ),
        );
      }
    }

    for (final g in _groupsFrom()) {
      final gk = g['key']?.toString() ?? '';
      final gt = (g['title'] ?? '').toString().toLowerCase();
      for (final f in _fieldsOf(g)) {
        if (!_isFieldVisible(f)) continue;
        final fk = f['key']?.toString() ?? '';
        final lbl = (f['label'] ?? LabelResolver.humanizeKey(fk)).toString();
        final help = (f['help_text'] ?? '').toString().toLowerCase();
        if (lbl.toLowerCase().contains(q) ||
            fk.toLowerCase().contains(q) ||
            help.contains(q) ||
            gt.contains(q)) {
          addHit(
            _stepForField(gk, fk),
            lbl,
            docScope: _docScopeForField(gk, fk),
            fieldKey: fk,
          );
        }
      }
    }

    if ('taxes tax rate percentage fixed withheld compound'.contains(q) ||
        q == 'tax') {
      addHit(1, 'Taxes', fieldKey: '__taxes');
    }
    if ('tax groups composite default group'.contains(q)) {
      addHit(1, 'Tax Groups', fieldKey: '__tax_groups');
    }
    if ('payment methods instructions cash card bank'.contains(q)) {
      addHit(2, 'Payment Methods', fieldKey: '__payment_methods');
    }
    if ('billing items catalog products services sku unit'.contains(q)) {
      addHit(4, 'Billing Items Catalog', fieldKey: '__billing_items');
    }
    if ('exchange rates fx currency providers'.contains(q)) {
      addHit(4, 'Exchange Rates', fieldKey: '__fx_providers');
    }

    return hits;
  }

  void _onSearchChanged(String raw) {
    if (_search == raw) return;
    final matches = _isBilling
        ? _billingSearchMatches(raw)
        : const <_BillingMatch>[];
    setState(() {
      _search = raw;
      if (matches.isNotEmpty) {
        final hasCurrentMatch = matches.any(
          (m) =>
              m.step == _step &&
              (m.docScope == null || m.docScope == _docScope),
        );
        if (!hasCurrentMatch) {
          _step = matches.first.step;
          if (matches.first.docScope != null) {
            _docScope = matches.first.docScope!;
          }
        }
      }
    });
  }

  bool _validateClient() {
    final errors = <String, String>{};
    int? firstErrorStep;
    String? firstErrorDocScope;

    void markError(String gk, String key, String msg) {
      errors[key] = msg;
      firstErrorStep ??= _stepForField(gk, key);
      firstErrorDocScope ??= _docScopeForField(gk, key);
    }

    for (final group in _groupsFrom()) {
      final gk = group['key']?.toString() ?? '';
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
          markError(gk, key, '${field['label'] ?? key} is required.');
          continue;
        }
        final exactLen = (rules['length'] as num?)?.toInt();
        if (strVal.isNotEmpty &&
            exactLen != null &&
            strVal.length != exactLen) {
          markError(gk, key, 'Must be exactly $exactLen characters.');
        }
        final maxLen = (rules['max_length'] as num?)?.toInt();
        if (strVal.isNotEmpty && maxLen != null && strVal.length > maxLen) {
          markError(gk, key, 'Must be at most $maxLen characters.');
        }
        final pattern = rules['pattern']?.toString();
        if (strVal.isNotEmpty && pattern != null && pattern.isNotEmpty) {
          try {
            if (!RegExp(pattern).hasMatch(strVal)) {
              markError(gk, key, 'Invalid format.');
            }
          } catch (_) {}
        }
        if ((type == 'number' || type == 'money') && strVal.isNotEmpty) {
          final numVal = num.tryParse(strVal);
          if (numVal == null) {
            markError(gk, key, 'Enter a valid number.');
          } else {
            if (rules['min'] is num && numVal < (rules['min'] as num)) {
              markError(gk, key, 'Must be at least ${rules['min']}.');
            }
            if (rules['max'] is num && numVal > (rules['max'] as num)) {
              markError(gk, key, 'Must be at most ${rules['max']}.');
            }
          }
        }
      }
    }

    setState(() {
      _fieldErrors
        ..clear()
        ..addAll(errors);
      if (_isBilling && firstErrorStep != null) {
        _step = firstErrorStep!;
        if (firstErrorDocScope != null) _docScope = firstErrorDocScope!;
      }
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
      } else if (_isDeals) {
        MobileParityState.instance.bumpDealsSettings(widget.session);
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${_schema?['title']?.toString() ?? 'Settings'} saved.',
          ),
        ),
      );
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
        int? firstErrStep;
        String? firstErrScope;
        (body['errors'] as Map).forEach((k, v) {
          final key = k.toString();
          final msg = v is List && v.isNotEmpty
              ? v.first.toString()
              : v.toString();
          nextErrors[key] = msg;
          for (final g in _groupsFrom()) {
            final gk = g['key']?.toString() ?? '';
            if (_fieldsOf(g).any((f) => f['key']?.toString() == key)) {
              firstErrStep ??= _stepForField(gk, key);
              firstErrScope ??= _docScopeForField(gk, key);
            }
          }
        });
        setState(() {
          _fieldErrors.addAll(nextErrors);
          if (_isBilling && firstErrStep != null) {
            _step = firstErrStep!;
            if (firstErrScope != null) _docScope = firstErrScope!;
          }
        });
        toast(context, 'Please review the highlighted settings.');
        return;
      }
      toast(context, errorText(e));
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      toast(context, errorText(e));
    }
  }

  Future<bool> _confirmDiscard() async {
    final result = await showDialog<bool>(
      context: context,
      useRootNavigator: true,
      builder: (ctx) => AlertDialog(
        title: const Text('Discard unsaved changes?'),
        content: const Text(
          'You have unsaved billing setting edits that will be lost.',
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
    return result == true;
  }

  Widget _highlightWrap(Widget child, {required bool highlighted}) {
    if (!highlighted) return child;
    final primary = Theme.of(context).colorScheme.primary;
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: primary.withValues(alpha: .10),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: primary.withValues(alpha: .65), width: 1.5),
      ),
      child: child,
    );
  }

  Widget _buildStepHeaderCard(String subtitle) => Surface(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    child: Text(
      subtitle,
      style: Theme.of(context).textTheme.bodySmall?.copyWith(
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    ),
  );

  List<Widget> _buildMatchingFields(
    String groupKey,
    List<String> keys,
    Set<String> matchedKeys,
  ) {
    final group = _groupByKey(groupKey);
    if (group == null) return const [];
    final widgets = <Widget>[];
    final fields = _fieldsOf(group);
    for (final k in keys) {
      for (final f in fields) {
        if (f['key']?.toString() != k || !_isFieldVisible(f)) continue;
        widgets.add(
          _highlightWrap(_buildField(f), highlighted: matchedKeys.contains(k)),
        );
      }
    }
    return widgets;
  }

  Widget _buildStep1General(Set<String> matchedKeys) {
    const step1PrimaryKeys = [
      'billing_base_currency',
      'billing_default_payment_terms',
      'billing_fiscal_year_start',
    ];
    const step1TaxRuleKeys = [
      'billing_default_tax_type',
      'billing_default_discount_type',
      'billing_tax_rounding',
      'billing_display_line_item_taxes',
    ];
    const step3Keys = {'billing_address_format', 'billing_company_information'};
    final currencyAndTerms = _buildMatchingFields(
      'general',
      step1PrimaryKeys,
      matchedKeys,
    );
    final taxAndDiscountRules = _buildMatchingFields(
      'general',
      step1TaxRuleKeys,
      matchedKeys,
    );
    final handled = {...step1PrimaryKeys, ...step1TaxRuleKeys, ...step3Keys};
    final extraGeneralKeys = [
      for (final f in _fieldsOf(_groupByKey('general') ?? const {}))
        if (!handled.contains(f['key']?.toString()) &&
            _stepForField('general', f['key']?.toString() ?? '') == 0)
          f['key']?.toString() ?? '',
    ];
    final extraGeneralFields = _buildMatchingFields(
      'general',
      extraGeneralKeys,
      matchedKeys,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        _buildStepHeaderCard(
          'Set your workspace currency, payment terms, fiscal year start, and tax calculation defaults.',
        ),
        if (currencyAndTerms.isNotEmpty)
          Surface(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 14,
              children: [
                const Text(
                  'Currency, Terms & Fiscal Year',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
                ...currencyAndTerms,
              ],
            ),
          ),
        if (taxAndDiscountRules.isNotEmpty || extraGeneralFields.isNotEmpty)
          Surface(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 14,
              children: [
                const Text(
                  'Tax & Discount Rules',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
                ...taxAndDiscountRules,
                ...extraGeneralFields,
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildStep2Taxes(Set<String> matchedKeys) {
    final taxes = _optionList('taxes');
    final groups = _optionList('tax_groups');
    final defaultTaxFields = _buildMatchingFields('taxes_and_methods', const [
      'billing_default_tax_mode',
      'billing_default_tax_id',
      'billing_default_tax_group_id',
    ], matchedKeys);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        _buildStepHeaderCard(
          'Create global Taxes and composite Tax Groups, and pick the default tax applied to new documents.',
        ),
        if (defaultTaxFields.isNotEmpty)
          Surface(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 14,
              children: [
                const Text(
                  'Default Tax Selection',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
                ...defaultTaxFields,
              ],
            ),
          ),
        _highlightWrap(
          Surface(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 10,
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Taxes',
                        style: TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                    if (_canManageTaxes)
                      FilledButton.tonalIcon(
                        onPressed: () async {
                          final res = await showBillingTaxEditorSheet(
                            context,
                            widget.session,
                          );
                          if (res != null && mounted) {
                            _applyResourceMutationSnapshot(res);
                            toast(context, 'Tax saved.');
                          }
                        },
                        icon: const Icon(Icons.add, size: 16),
                        label: const Text('Add tax'),
                      ),
                  ],
                ),
                if (taxes.isEmpty)
                  Text(
                    'No taxes configured yet.',
                    style: Theme.of(context).textTheme.bodySmall,
                  )
                else
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 6,
                    children: [
                      for (final tax in taxes)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: Theme.of(
                                context,
                              ).colorScheme.outline.withValues(alpha: .3),
                            ),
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
                                      toast(context, 'Tax updated.');
                                    }
                                  }
                                : null,
                            child: Row(
                              spacing: 8,
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    spacing: 4,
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
                                            const Pill(
                                              'Default',
                                              color: zoomTeal,
                                            ),
                                          if (tax['is_compound'] == true)
                                            const Pill(
                                              'Compound',
                                              color: zoomAmber,
                                            ),
                                          if (tax['role'] == 'withheld')
                                            const Pill(
                                              'Withheld',
                                              color: zoomViolet,
                                            ),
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
              ],
            ),
          ),
          highlighted: matchedKeys.contains('__taxes'),
        ),
        _highlightWrap(
          Surface(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 10,
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Tax Groups',
                        style: TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                    if (_canManageTaxes)
                      OutlinedButton.icon(
                        onPressed: taxes.length < 2
                            ? null
                            : () async {
                                final res =
                                    await showBillingTaxGroupEditorSheet(
                                      context,
                                      widget.session,
                                      availableTaxes: taxes,
                                    );
                                if (res != null && mounted) {
                                  _applyResourceMutationSnapshot(res);
                                  toast(context, 'Tax group saved.');
                                }
                              },
                        icon: const Icon(Icons.add, size: 16),
                        label: const Text('Add tax group'),
                      ),
                  ],
                ),
                if (groups.isEmpty)
                  Text(
                    taxes.length < 2
                        ? 'Add at least 2 taxes to combine them into a Tax Group.'
                        : 'No tax groups configured.',
                    style: Theme.of(context).textTheme.bodySmall,
                  )
                else
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 6,
                    children: [
                      for (final group in groups)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: Theme.of(
                                context,
                              ).colorScheme.outline.withValues(alpha: .3),
                            ),
                          ),
                          child: InkWell(
                            onTap: _canManageTaxes
                                ? () async {
                                    final res =
                                        await showBillingTaxGroupEditorSheet(
                                          context,
                                          widget.session,
                                          availableTaxes: taxes,
                                          existing: group,
                                        );
                                    if (res != null && mounted) {
                                      _applyResourceMutationSnapshot(res);
                                      toast(context, 'Tax group updated.');
                                    }
                                  }
                                : null,
                            child: Row(
                              spacing: 8,
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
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
                                            const Pill(
                                              'Default',
                                              color: zoomTeal,
                                            ),
                                        ],
                                      ),
                                      if ((group['taxes_summary'] ?? '')
                                          .toString()
                                          .isNotEmpty)
                                        Text(
                                          group['taxes_summary'].toString(),
                                          style: Theme.of(
                                            context,
                                          ).textTheme.bodySmall,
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
              ],
            ),
          ),
          highlighted: matchedKeys.contains('__tax_groups'),
        ),
      ],
    );
  }

  Widget _buildStep3PaymentsAndInfo(Set<String> matchedKeys) {
    final methods = _optionList('payment_methods');
    final allowedModesFields = _buildMatchingFields('taxes_and_methods', const [
      'billing_default_allowed_payment_modes',
    ], matchedKeys);
    final companyAndAddressFields = _buildMatchingFields('general', const [
      'billing_address_format',
      'billing_company_information',
    ], matchedKeys);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        _buildStepHeaderCard(
          'Manage accepted payment methods, default allowed payment modes, billing address layout, and company details.',
        ),
        _highlightWrap(
          Surface(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Payment Methods',
                        style: TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                    if (_canManagePaymentMethods)
                      FilledButton.tonalIcon(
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
                        label: const Text('Add payment method'),
                      ),
                  ],
                ),
                if (methods.isEmpty)
                  Text(
                    'No payment methods configured yet.',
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
                                  final res =
                                      await showBillingPaymentMethodEditorSheet(
                                        context,
                                        widget.session,
                                        existing: method,
                                      );
                                  if (res != null && mounted) {
                                    _applyResourceMutationSnapshot(res);
                                    toast(context, 'Payment method updated.');
                                  }
                                }
                              : null,
                        ),
                    ],
                  ),
                ...allowedModesFields,
              ],
            ),
          ),
          highlighted: matchedKeys.contains('__payment_methods'),
        ),
        if (companyAndAddressFields.isNotEmpty)
          Surface(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 14,
              children: [
                const Text(
                  'Billing Address & Company Information',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
                ...companyAndAddressFields,
              ],
            ),
          ),
      ],
    );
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
      'estimates' => 'Next estimate',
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

  Widget _buildStep4NumberingAndDocs(Set<String> matchedKeys) {
    final hasQuotes =
        _groupByKey('quotes_numbering') != null ||
        _values.containsKey('quotes_prefix');
    final hasEstimates =
        _groupByKey('estimates_numbering') != null ||
        _values.containsKey('estimates_prefix');
    final hasRecurring = _groupByKey('recurring_invoices') != null;
    final scopeTabs = <(String, String)>[
      ('invoices', 'Invoices'),
      if (hasQuotes) ('quotes', 'Quotes'),
      if (hasEstimates) ('estimates', 'Estimates'),
      ('credit_notes', 'Credit Notes'),
      if (hasRecurring) ('recurring', 'Recurring'),
    ];
    final activeScope = scopeTabs.any((t) => t.$1 == _docScope)
        ? _docScope
        : 'invoices';

    Widget scopeBody;
    if (activeScope == 'recurring') {
      final recurringFields = _buildMatchingFields('recurring_invoices', const [
        'recurring_invoice_auto_send_generated',
        'recurring_invoice_generated_status',
      ], matchedKeys);
      scopeBody = Surface(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 14,
          children: [
            const Text(
              'Recurring Invoices',
              style: TextStyle(fontWeight: FontWeight.w800),
            ),
            ...recurringFields,
          ],
        ),
      );
    } else {
      final numGroupKey = '${activeScope}_numbering';
      final numKeys = [
        '${activeScope}_prefix',
        '${activeScope}_next_number',
        '${activeScope}_padding',
        '${activeScope}_format',
        '${activeScope}_custom_format',
        '${activeScope}_fiscal_year_numbering',
      ];
      final docKeys = [
        if (activeScope != 'credit_notes') '${activeScope}_default_notes',
        '${activeScope}_default_terms',
        '${activeScope}_attach_pdf_to_email',
        '${activeScope}_require_logged_in_contact',
        if (activeScope == 'quotes' || activeScope == 'estimates') ...[
          '${activeScope}_require_company_signature',
          '${activeScope}_require_signing_code',
          '${activeScope}_auto_convert_on_accept',
        ],
      ];
      final numFields = _buildMatchingFields(numGroupKey, numKeys, matchedKeys);
      final docFields = _buildMatchingFields(
        'document_defaults',
        docKeys,
        matchedKeys,
      );
      final titlePrefix = switch (activeScope) {
        'quotes' => 'Quote',
        'estimates' => 'Estimate',
        'credit_notes' => 'Credit Note',
        _ => 'Invoice',
      };

      scopeBody = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          if (_groupByKey(numGroupKey) != null)
            Surface(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 14,
                children: [
                  Text(
                    '$titlePrefix Numbering',
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  _buildNumberingPreviewCard(activeScope),
                  ...numFields,
                ],
              ),
            ),
          if (docFields.isNotEmpty)
            Surface(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 14,
                children: [
                  Text(
                    '$titlePrefix Defaults & PDF / Email',
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  ...docFields,
                ],
              ),
            ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        _buildStepHeaderCard(
          'Select a document type to configure numbering sequences, live previews, default notes/terms, and PDF email rules.',
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            spacing: 8,
            children: [
              for (final (key, label) in scopeTabs)
                ChoiceChip(
                  label: Text(label),
                  selected: activeScope == key,
                  onSelected: (_) => setState(() => _docScope = key),
                ),
            ],
          ),
        ),
        scopeBody,
      ],
    );
  }

  Widget _buildStep5CatalogAndFx(Set<String> matchedKeys) {
    final fxProviders = _optionList('fx_providers');
    final currency =
        optionValue(_values['billing_base_currency'])?.toString() ?? 'USD';
    final termsOpt = _optionList('payment_terms').where(
      (o) =>
          optionValue(o)?.toString() ==
          optionValue(_values['billing_default_payment_terms'])?.toString(),
    );
    final termsLabel =
        termsOpt.firstOrNull?['label']?.toString() ??
        LabelResolver.humanizeKey(
          optionValue(_values['billing_default_payment_terms'])?.toString() ??
              '',
        );
    final taxMode =
        optionValue(_values['billing_default_tax_mode'])?.toString() ?? 'none';
    final defaultTaxLabel = switch (taxMode) {
      'tax' =>
        _optionList('taxes')
                .where(
                  (t) =>
                      optionValue(t)?.toString() ==
                      optionValue(
                        _values['billing_default_tax_id'],
                      )?.toString(),
                )
                .firstOrNull?['label']
                ?.toString() ??
            'Single tax',
      'tax_group' =>
        _optionList('tax_groups')
                .where(
                  (g) =>
                      optionValue(g)?.toString() ==
                      optionValue(
                        _values['billing_default_tax_group_id'],
                      )?.toString(),
                )
                .firstOrNull?['label']
                ?.toString() ??
            'Tax group',
      _ => 'No default tax',
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        _buildStepHeaderCard(
          'Access your Billing Items catalog, inspect configured currency exchange providers, and save your settings.',
        ),
        _highlightWrap(
          Surface(
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => context.push('/more/billing_items'),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  spacing: 12,
                  children: [
                    Icon(
                      Icons.inventory_2_outlined,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 2,
                        children: [
                          const Text(
                            'Manage Billing Items & Catalog',
                            style: TextStyle(fontWeight: FontWeight.w800),
                          ),
                          Text(
                            'Create and update reusable products, services, units, SKUs, and tax links.',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    const Icon(Icons.chevron_right),
                  ],
                ),
              ),
            ),
          ),
          highlighted: matchedKeys.contains('__billing_items'),
        ),
        _highlightWrap(
          Surface(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 10,
              children: [
                const Text(
                  'Exchange Rates & FX Providers',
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
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            spacing: 2,
                            children: [
                              Text(
                                p['label']?.toString() ??
                                    p['service']?.toString() ??
                                    'FX Provider',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              if (p['currencies'] is List &&
                                  (p['currencies'] as List).isNotEmpty)
                                Text(
                                  (p['currencies'] as List)
                                      .map((c) => c.toString())
                                      .join(', '),
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
              ],
            ),
          ),
          highlighted: matchedKeys.contains('__fx_providers'),
        ),
        Surface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 8,
            children: [
              const Text(
                'Configuration Summary',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
              _summaryRow('Base currency', currency),
              _summaryRow('Default payment terms', termsLabel),
              _summaryRow('Default tax', defaultTaxLabel),
              _summaryRow(
                'Pending changes',
                _hasChanges
                    ? '${_dirtyKeys.length} unsaved update(s)'
                    : 'All changes saved',
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _summaryRow(String label, String value) => Row(
    children: [
      Expanded(
        child: Text(label, style: Theme.of(context).textTheme.bodySmall),
      ),
      Text(value, style: const TextStyle(fontWeight: FontWeight.w700)),
    ],
  );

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

  Widget _buildBillingWizardBody(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final matches = _billingSearchMatches(_search);
    final matchedKeys = {
      for (final m in matches)
        if (m.fieldKey != null) m.fieldKey!,
    };

    Widget activeStepContent = switch (_step) {
      0 => _buildStep1General(matchedKeys),
      1 => _buildStep2Taxes(matchedKeys),
      2 => _buildStep3PaymentsAndInfo(matchedKeys),
      3 => _buildStep4NumberingAndDocs(matchedKeys),
      _ => _buildStep5CatalogAndFx(matchedKeys),
    };

    final footerDisabledReason = !_canEdit
        ? 'Read-only access — edit permission required'
        : _step == _billingStepTitles.length - 1 && !_hasChanges
        ? 'No changes to save'
        : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!_canEdit)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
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
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
          child: SearchField(
            key: const ValueKey('billing-settings-search'),
            hintText: 'Search settings, taxes, numbering...',
            dense: true,
            debounce: Duration.zero,
            onChanged: _onSearchChanged,
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 7,
            children: [
              Text(
                'Step ${_step + 1} of ${_billingStepTitles.length} · ${_billingStepTitles[_step]}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(
                  context,
                ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
              ),
              LinearProgressIndicator(
                value: (_step + 1) / _billingStepTitles.length,
                minHeight: 5,
                borderRadius: BorderRadius.circular(4),
                semanticsLabel: 'Billing setup progress',
              ),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  spacing: 6,
                  children: [
                    for (var i = 0; i < _billingStepShort.length; i++)
                      ChoiceChip(
                        label: Row(
                          mainAxisSize: MainAxisSize.min,
                          spacing: 4,
                          children: [
                            Text(_billingStepShort[i]),
                            if (_stepHasDirty(i))
                              Container(
                                width: 6,
                                height: 6,
                                decoration: BoxDecoration(
                                  color: i == _step
                                      ? colors.onPrimaryContainer
                                      : colors.primary,
                                  shape: BoxShape.circle,
                                ),
                              ),
                          ],
                        ),
                        selected: _step == i,
                        onSelected: (_) => _goToStep(i),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
        if (_search.trim().isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
            child: matches.isEmpty
                ? Text(
                    'No matching billing settings for "${_search.trim()}".',
                    style: Theme.of(context).textTheme.bodySmall,
                  )
                : SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      spacing: 6,
                      children: [
                        for (final m in matches.take(8))
                          ActionChip(
                            visualDensity: VisualDensity.compact,
                            avatar: Icon(
                              Icons.arrow_forward,
                              size: 14,
                              color: colors.primary,
                            ),
                            label: Text(
                              'Step ${m.step + 1} · ${m.label}',
                              style: const TextStyle(fontSize: 12),
                            ),
                            onPressed: () =>
                                _goToStep(m.step, docScope: m.docScope),
                          ),
                      ],
                    ),
                  ),
          ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _load,
            child: SingleChildScrollView(
              controller: _bodyScrollCtrl,
              physics: const AlwaysScrollableScrollPhysics(),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
              child: KeyedSubtree(
                key: ValueKey('billing-step-$_step-$_docScope'),
                child: activeStepContent,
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
                top: BorderSide(color: colors.outline.withValues(alpha: .45)),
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
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                Row(
                  spacing: 10,
                  children: [
                    if (_step > 0)
                      OutlinedButton(
                        onPressed: _saving ? null : () => _goToStep(_step - 1),
                        child: const Text('Back'),
                      ),
                    if (_step < _billingStepTitles.length - 1 &&
                        _canEdit &&
                        _hasChanges)
                      OutlinedButton(
                        onPressed: _saving ? null : _save,
                        child: const Text('Save changes'),
                      ),
                    Expanded(
                      child: _step < _billingStepTitles.length - 1
                          ? GradientButton(
                              'Continue',
                              _saving ? null : () => _goToStep(_step + 1),
                            )
                          : GradientButton(
                              'Save & Finish',
                              _canEdit && _hasChanges && !_saving
                                  ? _save
                                  : null,
                              busy: _saving,
                            ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildGenericBody(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final groups = _groupsFrom();
    final q = _search.trim().toLowerCase();
    final footerDisabledReason = !_canEdit
        ? 'Read-only access — edit permission required'
        : !_hasChanges
        ? 'No changes to save'
        : null;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
          child: SearchField(
            key: const ValueKey('billing-settings-search'),
            hintText: 'Search settings...',
            dense: true,
            debounce: Duration.zero,
            onChanged: (v) => setState(() => _search = v),
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _load,
            child: SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 12,
                children: [
                  for (final g in groups)
                    Surface(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: 12,
                        children: [
                          Text(
                            g['title']?.toString() ?? '',
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                          for (final f in _fieldsOf(g))
                            if (_isFieldVisible(f) &&
                                (q.isEmpty ||
                                    (f['label'] ?? '')
                                        .toString()
                                        .toLowerCase()
                                        .contains(q)))
                              _buildField(f),
                        ],
                      ),
                    ),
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
                top: BorderSide(color: colors.outline.withValues(alpha: .45)),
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
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                GradientButton(
                  'Save & Finish',
                  _canEdit && _hasChanges && !_saving ? _save : null,
                  busy: _saving,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final title =
        _schema?['title']?.toString() ??
        (_isDeals ? 'Deals Settings' : 'Billing Settings');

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
            : _isBilling
            ? _buildBillingWizardBody(context)
            : _isDeals
            ? DealsSettingsWizardView(
                session: widget.session,
                schema: _schema,
                values: _values,
                options: _options,
                fieldWidgets: [
                  for (final f in _fieldsOf(_groupByKey('general') ?? const {}))
                    if (_isFieldVisible(f)) _buildField(f),
                ],
                canEdit: _canEdit,
                hasChanges: _hasChanges,
                saving: _saving,
                dirtyKeys: _dirtyKeys,
                onSave: _save,
                onRefresh: _load,
                onSnapshotUpdated: _applyResourceMutationSnapshot,
              )
            : _buildGenericBody(context),
      ),
    );
  }
}
