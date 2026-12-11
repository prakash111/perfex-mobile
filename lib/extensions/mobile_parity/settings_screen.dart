import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';

import '../../app/navigation.dart';
import '../../core/session.dart';
import '../../shared/label_resolver.dart';
import '../../shared/record_inputs.dart';
import '../../shared/rich_text_field.dart';
import '../../shared/surfaces.dart';
import '../../shared/widgets.dart';
import 'deals_settings_wizard.dart';
import 'mobile_parity_client.dart';
import '../../i18n/app_strings.dart';

/// Schema-driven workspace settings view for non-billing extension settings
/// such as `deals`. Core settings (including Billing) open via InAppWebScreen.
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
  String? _error;
  VoidCallback? _releaseBottomNav;

  bool get _isDeals => widget.pageKey == 'deals';

  bool get _canEdit {
    final perms = _schema?['permissions'];
    return perms is Map && perms['can_edit'] == true;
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
  }

  List<Json> _groupsFrom() => [
    for (final g in (_schema?['groups'] as List? ?? const []))
      if (g is Map) Map<String, dynamic>.from(g),
  ];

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

  TextEditingController _controllerFor(String key, Object? initialValue) =>
      _controllers.putIfAbsent(
        key,
        () => TextEditingController(text: initialValue?.toString() ?? ''),
      );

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
    return out;
  }

  Future<void> _save({bool force = false}) async {
    if (!_canEdit || !_hasChanges) return;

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
      if (_isDeals) {
        MobileParityState.instance.bumpDealsSettings(widget.session);
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr('{0} saved.', [_schema?['title']?.toString() ?? 'Settings']),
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
            title: Text(tr('Settings changed on web')),
            content: Text(
              body['message']?.toString() ??
                  tr(
                    'Someone updated these settings since you opened them. Reload the latest values or overwrite with your changes?',
                  ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop('cancel'),
                child: Text(tr('Cancel')),
              ),
              OutlinedButton(
                onPressed: () => Navigator.of(ctx).pop('reload'),
                child: Text(tr('Reload')),
              ),
              FilledButton(
                onPressed: () => Navigator.of(ctx).pop('overwrite'),
                child: Text(tr('Overwrite')),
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
          nextErrors[k.toString()] = v is List && v.isNotEmpty
              ? v.first.toString()
              : v.toString();
        });
        setState(() => _fieldErrors.addAll(nextErrors));
        toast(context, tr('Please review the highlighted settings.'));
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
        title: Text(tr('Discard unsaved changes?')),
        content: Text(tr('Your unsaved edits will be lost.')),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(tr('Keep editing')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(tr('Discard')),
          ),
        ],
      ),
    );
    return result == true;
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
              Text(
                error,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.error,
                  fontSize: 12,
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
        return InkWell(
          onTap: readOnly
              ? null
              : () async {
                  final picked = await pickRecord(
                    context,
                    title: tr('Select {0}', [label]),
                    selected: val,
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
        );

      case 'rich_text':
        return RichTextField(
          value: val,
          enabled: !readOnly,
          decoration: InputDecoration(
            labelText: label,
            errorText: error,
            helperText: helpText.isEmpty ? null : helpText,
          ),
          onChanged: (next) => _setFieldValue(key, next),
        );

      case 'number':
      case 'money':
        final ctrl = _controllerFor(key, val);
        return TextFormField(
          controller: ctrl,
          readOnly: readOnly,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText: label,
            errorText: error,
            helperText: helpText.isEmpty ? null : helpText,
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
          ),
          onChanged: (v) => _setFieldValue(key, v),
        );
    }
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
            hintText: tr('Search settings...'),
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
                  tr('Save & Finish'),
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
    final title = _schema?['title']?.toString() ?? tr('Settings');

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
              tooltip: tr('Refresh'),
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
                    ? tr('Access restricted')
                    : tr('Could not load settings'),
                message: _error,
                icon: _permissionDenied
                    ? Icons.lock_outline
                    : Icons.warning_amber_outlined,
                action: _permissionDenied ? null : _load,
              )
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
