import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';

import '../../app/navigation.dart';
import '../../app/theme.dart';
import '../../core/module_visibility.dart';
import '../../core/session.dart';
import '../../data/repository.dart';
import '../../shared/app_scaffold.dart';
import '../../shared/formatters.dart';
import '../../shared/label_resolver.dart';
import '../../shared/module_unavailable_screen.dart';
import '../../shared/record_inputs.dart';
import '../../shared/rich_text_field.dart';
import '../../shared/surfaces.dart';
import '../../shared/widgets.dart';
import 'mobile_parity_client.dart';
import 'p2_collaboration_and_modules.dart';

class SchemaModuleScreen extends StatefulWidget {
  const SchemaModuleScreen({
    required this.session,
    required this.moduleKey,
    this.openCreateOnLaunch = false,
    super.key,
  });

  final Session session;
  final String moduleKey;
  final bool openCreateOnLaunch;

  @override
  State<SchemaModuleScreen> createState() => _SchemaModuleScreenState();
}

class _SchemaModuleScreenState extends State<SchemaModuleScreen> {
  Json? _schema;
  List<Json> _rows = const [];
  bool _loading = true;
  bool _unavailable = false;
  String? _error;
  String _search = '';
  final String _sort = '';
  final Map<String, Json> _activeFilters = {};
  final Set<int> _selectedIds = {};

  @override
  void initState() {
    super.initState();
    unawaited(_load(openCreate: widget.openCreateOnLaunch));
  }

  Future<void> _load({bool openCreate = false}) async {
    setState(() {
      _loading = true;
      _unavailable = false;
      _error = null;
    });
    try {
      final schema = await MobileParityState.instance.fetchSchema(
        widget.session,
        widget.moduleKey,
      );
      List<Json> rows = const [];
      if (schema['is_core_resource'] == true) {
        final query = <String, dynamic>{
          'per_page': 25,
          if (_search.trim().isNotEmpty) 'search': _search.trim(),
          if (_sort.isNotEmpty) 'sort': _sort,
        };
        if (_activeFilters.isNotEmpty) {
          query['filter'] = _activeFilters;
        }
        final res = await widget.session.call(
          'resources/${widget.moduleKey}',
          query: query,
        );
        final list = res is Map ? res['data'] : res;
        if (list is List) {
          rows = [
            for (final r in list)
              if (r is Map) Map<String, dynamic>.from(r),
          ];
        }
      } else if (widget.moduleKey == 'recurring_invoices') {
        final res = await MobileParityClient(
          widget.session,
        ).listRecurringInvoices();
        rows = [
          for (final r in (res['data'] as List? ?? const []))
            if (r is Map) Map<String, dynamic>.from(r),
        ];
      } else if (widget.moduleKey == 'recurring_expenses') {
        final res = await MobileParityClient(
          widget.session,
        ).listRecurringExpenses();
        rows = [
          for (final r in (res['data'] as List? ?? const []))
            if (r is Map) Map<String, dynamic>.from(r),
        ];
      }

      if (!mounted) return;
      setState(() {
        _schema = schema;
        _rows = rows;
        _loading = false;
      });
      if (openCreate && schema['permissions']?['create'] == true) {
        unawaited(_openForm(null));
      }
    } catch (e) {
      if (mounted) {
        final isUnknownOrHidden =
            isModuleHiddenInMobileError(e) ||
            (e is DioException && e.response?.statusCode == 404) ||
            errorText(e).toLowerCase().contains('unknown module key');
        setState(() {
          _loading = false;
          _unavailable = isUnknownOrHidden;
          _error = isUnknownOrHidden ? null : errorText(e);
        });
      }
    }
  }

  Future<void> _openForm(Json? existing) async {
    final schema = _schema;
    if (schema == null) return;
    final form = schema['form'] as Map?;
    final dynamic raw = existing == null
        ? (form == null ? null : form['create_fields'])
        : (form == null ? null : form['update_fields']);
    final rawFields = raw is List ? raw : const [];
    final fields = [
      for (final f in rawFields)
        if (f is Map) Map<String, dynamic>.from(f),
    ];
    final nav =
        rootNavigatorKey.currentState ??
        Navigator.of(context, rootNavigator: true);
    final saved = await nav.push<bool>(
      MaterialPageRoute<bool>(
        settings: RouteSettings(
          name:
              '/wizard/${widget.moduleKey}/${existing == null ? 'new' : 'edit'}',
        ),
        builder: (_) => SchemaRecordFormWizard(
          session: widget.session,
          moduleKey: widget.moduleKey,
          label: schema['singular_label']?.toString() ?? widget.moduleKey,
          fields: fields,
          existing: existing,
        ),
      ),
    );
    if (saved == true && mounted) {
      unawaited(_load());
    }
  }

  Future<void> _runBulkAction(String action) async {
    if (_selectedIds.isEmpty) return;
    try {
      await MobileParityClient(
        widget.session,
      ).bulkAction(widget.moduleKey, action, _selectedIds.toList());
      if (!mounted) return;
      setState(() => _selectedIds.clear());
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Bulk action "$action" completed.')),
      );
      unawaited(_load());
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(errorText(e))));
      }
    }
  }

  String _titleOf(Json row) => DocumentNumberFormatter.format(row);

  @override
  Widget build(BuildContext context) {
    final title = _schema?['label']?.toString() ?? widget.moduleKey;
    final canCreate = _schema?['permissions']?['create'] == true;
    final bulkActions = [
      for (final b in (_schema?['bulk_actions'] as List? ?? const []))
        if (b is Map) Map<String, dynamic>.from(b),
    ];
    final filters = [
      for (final f in (_schema?['list']?['filters'] as List? ?? const []))
        if (f is Map) Map<String, dynamic>.from(f),
    ];

    return AppScaffold(
      title: _selectedIds.isEmpty ? title : '${_selectedIds.length} selected',
      parentRoute: '/more',
      hasInlineSearch: _schema?['list']?['searchable'] == true,
      actions: [
        if (_selectedIds.isNotEmpty)
          for (final b in bulkActions)
            IconButton(
              tooltip: b['label']?.toString() ?? '',
              icon: Icon(
                b['destructive'] == true
                    ? Icons.delete_outline
                    : Icons.done_all,
              ),
              onPressed: () => _runBulkAction(b['key'].toString()),
            ),
        if (filters.isNotEmpty)
          IconButton(
            tooltip: 'Filters',
            icon: Badge(
              isLabelVisible: _activeFilters.isNotEmpty,
              label: Text('${_activeFilters.length}'),
              child: const Icon(Icons.filter_list_rounded),
            ),
            onPressed: () => _showFilterSheet(filters),
          ),
        if (canCreate)
          IconButton(
            tooltip: 'New',
            icon: const Icon(Icons.add),
            onPressed: () => _openForm(null),
          ),
      ],
      body: Column(
        children: [
          if (_schema?['list']?['searchable'] == true)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: SearchField(
                key: ValueKey('schema-search-${widget.moduleKey}'),
                hintText: 'Search $title...',
                dense: true,
                onChanged: (v) {
                  if (_search == v) return;
                  _search = v;
                  unawaited(_load());
                },
                onSubmitted: (v) {
                  _search = v;
                  unawaited(_load());
                },
              ),
            ),
          Expanded(
            child: _loading
                ? const SkeletonList()
                : _unavailable
                ? const ModuleUnavailableView()
                : _error != null
                ? StatePanel(
                    'Unable to load $title',
                    message: _error,
                    action: _load,
                  )
                : _rows.isEmpty
                ? StatePanel(
                    'No $title yet',
                    message: canCreate
                        ? 'Tap + to add your first entry.'
                        : 'Nothing to show here yet.',
                    action: canCreate ? () => _openForm(null) : null,
                    label: 'Create new',
                  )
                : RefreshIndicator(
                    onRefresh: _load,
                    child: ListView.builder(
                      padding: const EdgeInsets.all(16),
                      itemCount: _rows.length,
                      itemBuilder: (ctx, i) {
                        final row = _rows[i];
                        final id = int.tryParse(row['id']?.toString() ?? '');
                        final selected =
                            id != null && _selectedIds.contains(id);
                        return GestureDetector(
                          onLongPress: id == null || bulkActions.isEmpty
                              ? null
                              : () => setState(() {
                                  if (selected) {
                                    _selectedIds.remove(id);
                                  } else {
                                    _selectedIds.add(id);
                                  }
                                }),
                          child: RecordTile(
                            title: _titleOf(row),
                            subtitle:
                                row['customer_name']?.toString() ??
                                (row['status'] != null
                                    ? LabelResolver.status(row)
                                    : null) ??
                                (row['frequency'] != null
                                    ? LabelResolver.humanizeKey(
                                        row['frequency'].toString(),
                                      )
                                    : null) ??
                                row['email']?.toString() ??
                                '',
                            trailing: selected
                                ? const Icon(
                                    Icons.check_circle,
                                    color: zoomViolet,
                                  )
                                : MoneyFormatter.formattedFromRow(row) != null
                                ? Text(
                                    MoneyFormatter.formattedFromRow(row)!,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  )
                                : null,
                            onTap: () async {
                              if (_selectedIds.isNotEmpty && id != null) {
                                setState(() {
                                  if (selected) {
                                    _selectedIds.remove(id);
                                  } else {
                                    _selectedIds.add(id);
                                  }
                                });
                                return;
                              }
                              if (id != null &&
                                  _schema?['is_core_resource'] == true) {
                                await showAppSheet<void>(
                                  context: context,
                                  builder: (_) => _SchemaRecordDetailSheet(
                                    session: widget.session,
                                    moduleKey: widget.moduleKey,
                                    row: row,
                                    canEdit:
                                        _schema?['permissions']?['edit'] ==
                                        true,
                                    onEdit: () {
                                      Navigator.of(context).pop();
                                      unawaited(_openForm(row));
                                    },
                                  ),
                                );
                              }
                            },
                          ),
                        );
                      },
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Future<void> _showFilterSheet(List<Json> filters) async {
    await showAppSheet<void>(
      context: context,
      builder: (ctx) => AppSheetFrame(
        title: 'Filters',
        icon: Icons.filter_list_rounded,
        footer: TextButton(
          onPressed: () {
            setState(() => _activeFilters.clear());
            Navigator.of(ctx).pop();
            unawaited(_load());
          },
          child: const Text('Clear all'),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 6,
          children: [
            for (final filter in filters.take(8))
              ListTile(
                dense: true,
                title: Text(filter['label']?.toString() ?? ''),
                subtitle: Text(
                  _activeFilters[filter['code']]?['value']?.toString() ?? 'Any',
                ),
                onTap: () {
                  final opts = filter['options'] as List?;
                  if (opts != null && opts.isNotEmpty) {
                    setState(() {
                      final first = opts.first is Map
                          ? opts.first['value'] ?? opts.first['id']
                          : opts.first;
                      _activeFilters[filter['code'].toString()] = {
                        'operator': 'equal',
                        'value': first,
                      };
                    });
                    Navigator.of(ctx).pop();
                    unawaited(_load());
                  }
                },
              ),
          ],
        ),
      ),
    );
  }
}

class _SchemaRecordDetailSheet extends StatelessWidget {
  const _SchemaRecordDetailSheet({
    required this.session,
    required this.moduleKey,
    required this.row,
    required this.canEdit,
    required this.onEdit,
  });

  final Session session;
  final String moduleKey;
  final Json row;
  final bool canEdit;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final blocked = {
      'is_compound',
      'order',
      'role',
      'classification',
      'metadata',
    };
    final id = row['id']?.toString() ?? '';
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.78,
      builder: (context, controller) => Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    DocumentNumberFormatter.format(row, idPrefix: '#'),
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                if (canEdit)
                  TextButton.icon(
                    onPressed: onEdit,
                    icon: const Icon(Icons.edit_outlined, size: 18),
                    label: const Text('Edit'),
                  ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: ListView(
              controller: controller,
              padding: const EdgeInsets.all(16),
              children: [
                for (final entry in row.entries)
                  if (!blocked.contains(entry.key) &&
                      entry.value != null &&
                      entry.value is! List)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: RichTextDocument.tryParseMap(entry.value) != null
                          ? Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              spacing: 4,
                              children: [
                                Text(
                                  entry.key.replaceAll('_', ' '),
                                  style: Theme.of(
                                    context,
                                  ).textTheme.labelMedium,
                                ),
                                RichTextView(document: entry.value),
                              ],
                            )
                          : Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  flex: 2,
                                  child: Text(
                                    entry.key.replaceAll('_', ' '),
                                    style: Theme.of(
                                      context,
                                    ).textTheme.labelMedium,
                                  ),
                                ),
                                Expanded(
                                  flex: 3,
                                  child: Text(
                                    const {
                                          'total',
                                          'amount',
                                          'subtotal',
                                          'tax_total',
                                          'discount_total',
                                          'amount_due',
                                          'amount_paid',
                                          'unit_price',
                                        }.contains(entry.key)
                                        ? MoneyFormatter.format(
                                            entry.value,
                                            currency: row['currency']
                                                ?.toString(),
                                            formatted:
                                                row['formatted_${entry.key}']
                                                    ?.toString(),
                                          )
                                        : entry.value.toString(),
                                  ),
                                ),
                              ],
                            ),
                    ),
                const SizedBox(height: 12),
                RecordCollabSlot(
                  session: session,
                  resource: moduleKey,
                  recordId: id,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class SchemaRecordFormWizard extends StatefulWidget {
  const SchemaRecordFormWizard({
    required this.session,
    required this.moduleKey,
    required this.label,
    required this.fields,
    this.existing,
    super.key,
  });

  final Session session;
  final String moduleKey;
  final String label;
  final List<Json> fields;
  final Json? existing;

  @override
  State<SchemaRecordFormWizard> createState() => _SchemaRecordFormWizardState();
}

class _SchemaRecordFormWizardState extends State<SchemaRecordFormWizard> {
  final Map<String, dynamic> _values = {};
  int _step = 0;
  bool _saving = false;
  String? _error;
  VoidCallback? _releaseBottomNav;

  static const _blockedKeys = {
    'is_compound',
    'order',
    'role',
    'classification',
    'metadata',
  };

  List<Json> get _visibleFields => widget.fields
      .where((f) => !_blockedKeys.contains(f['attribute']?.toString()))
      .toList();

  List<List<Json>> get _pages {
    final fields = _visibleFields;
    if (fields.length <= 6) return [fields];
    const perPage = 5;
    return [
      for (var i = 0; i < fields.length; i += perPage)
        fields.sublist(i, (i + perPage).clamp(0, fields.length)),
    ];
  }

  @override
  void initState() {
    super.initState();
    _releaseBottomNav = bottomNavVisibility.acquire();
    for (final f in _visibleFields) {
      final attr = f['attribute'].toString();
      if (widget.existing != null && widget.existing!.containsKey(attr)) {
        _values[attr] = widget.existing![attr];
      } else if (f.containsKey('default')) {
        _values[attr] = f['default'];
      }
    }
  }

  @override
  void dispose() {
    _releaseBottomNav?.call();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final isEdit = widget.existing?['id'] != null;
      await widget.session.call(
        isEdit
            ? 'resources/${widget.moduleKey}/${widget.existing!['id']}'
            : 'resources/${widget.moduleKey}',
        method: isEdit ? 'PATCH' : 'POST',
        data: _values,
      );
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pages = _pages;
    final pageFields = pages.isEmpty ? const <Json>[] : pages[_step];
    final isLast = _step >= pages.length - 1;

    return AppScaffold(
      title: '${widget.existing == null ? 'New' : 'Edit'} ${widget.label}',
      dirty: _values.isNotEmpty,
      body: Column(
        children: [
          if (pages.length > 1)
            LinearProgressIndicator(value: (_step + 1) / pages.length),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text(
                      _error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                for (final f in pageFields) ...[
                  _buildField(f),
                  const SizedBox(height: 12),
                ],
              ],
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: Row(
                spacing: 10,
                children: [
                  if (_step > 0)
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _saving
                            ? null
                            : () => setState(() => _step--),
                        child: const Text('Back'),
                      ),
                    ),
                  Expanded(
                    flex: 2,
                    child: GradientButton(
                      isLast
                          ? (widget.existing == null ? 'Create' : 'Save')
                          : 'Continue (${_step + 1}/${pages.length})',
                      _saving
                          ? null
                          : () {
                              if (isLast) {
                                unawaited(_submit());
                              } else {
                                setState(() => _step++);
                              }
                            },
                      busy: _saving,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildField(Json f) {
    final attr = f['attribute'].toString();
    final label = f['label']?.toString() ?? attr;
    final type = f['type']?.toString() ?? 'text';
    final required = f['required'] == true;
    final displayLabel = required ? '$label *' : label;

    if (f['rich_text'] == true || type == 'editor' || type == 'rich-text') {
      return RichTextField(
        value: _values[attr],
        decoration: InputDecoration(labelText: displayLabel),
        onChanged: (doc) => _values[attr] = doc,
      );
    }

    if (type == 'boolean' || type == 'checkbox' || type == 'switch') {
      return SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(displayLabel),
        value: _values[attr] == true,
        onChanged: (v) => setState(() => _values[attr] = v),
      );
    }

    if (type == 'date' || type == 'datetime') {
      final current = _values[attr]?.toString() ?? '';
      return ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 12),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
        ),
        title: Text(displayLabel),
        subtitle: Text(current.isEmpty ? 'Select date' : current),
        trailing: const Icon(Icons.calendar_today_outlined),
        onTap: () async {
          final picked = await pickRecordDate(
            context,
            title: label,
            time: type == 'datetime',
            value: current.isEmpty ? null : current,
          );
          if (picked != null && mounted) {
            setState(() => _values[attr] = picked);
          }
        },
      );
    }

    if (type == 'select' && f['options'] is List) {
      final options = [
        for (final opt in (f['options'] as List))
          if (opt is Map) Map<String, dynamic>.from(opt),
      ];
      final currentVal = _values[attr]?.toString();
      final matchedOpt = options
          .where((opt) => (opt['value'] ?? opt['id'])?.toString() == currentVal)
          .firstOrNull;
      return DropdownButtonFormField<Object?>(
        initialValue: matchedOpt != null
            ? (matchedOpt['value'] ?? matchedOpt['id'])
            : null,
        decoration: InputDecoration(labelText: displayLabel),
        items: [
          for (final opt in options)
            DropdownMenuItem(
              value: opt['value'] ?? opt['id'],
              child: Text(
                opt['label']?.toString() ?? opt['name']?.toString() ?? '',
              ),
            ),
        ],
        onChanged: (v) => setState(() => _values[attr] = v),
      );
    }

    if (type == 'belongsTo' && f['resource'] is String) {
      final targetResource = f['resource'].toString();
      return ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 12),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
        ),
        title: Text(displayLabel),
        subtitle: Text(
          _values['${attr}_label']?.toString() ??
              _values[attr]?.toString() ??
              'Tap to select',
        ),
        trailing: const Icon(Icons.search),
        onTap: () async {
          final picked = await pickRecord(
            context,
            title: 'Select $label',
            load: (q) =>
                searchRecords(CrmRepository(widget.session), targetResource, q),
          );
          if (picked != null && mounted) {
            setState(() {
              _values[attr] = picked['id'];
              _values['${attr}_label'] =
                  picked['name'] ?? picked['title'] ?? '#${picked['id']}';
            });
          }
        },
      );
    }

    return TextFormField(
      initialValue: _values[attr]?.toString() ?? '',
      scrollPadding: const EdgeInsets.only(bottom: 108),
      keyboardType:
          (type == 'numeric' || type == 'integer' || type == 'decimal')
          ? const TextInputType.numberWithOptions(decimal: true)
          : TextInputType.text,
      maxLines: type == 'textarea' ? 4 : 1,
      textInputAction: type == 'textarea'
          ? TextInputAction.newline
          : TextInputAction.next,
      decoration: InputDecoration(labelText: displayLabel),
      onChanged: (v) {
        if (type == 'integer') {
          _values[attr] = int.tryParse(v);
        } else if (type == 'numeric' || type == 'decimal') {
          _values[attr] = double.tryParse(v);
        } else {
          _values[attr] = v;
        }
      },
    );
  }
}
