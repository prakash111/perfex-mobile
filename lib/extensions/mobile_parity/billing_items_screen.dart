import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/navigation.dart';
import '../../app/theme.dart';
import '../../core/extension_registry.dart';
import '../../core/module_visibility.dart';
import '../../core/session.dart';
import '../../shared/app_scaffold.dart';
import '../../shared/surfaces.dart';
import '../../shared/widgets.dart';
import 'mobile_parity_client.dart';
import '../../i18n/app_strings.dart';

class BillingItemsScreen extends StatefulWidget {
  const BillingItemsScreen({
    required this.session,
    this.inTab = false,
    super.key,
  });

  final Session session;
  final bool inTab;

  @override
  State<BillingItemsScreen> createState() => _BillingItemsScreenState();
}

class _BillingItemsScreenState extends State<BillingItemsScreen> {
  final _searchCtrl = TextEditingController();
  final _scrollCtrl = ScrollController();

  List<Json> _items = const [];
  List<Json> _taxes = const [];
  List<Json> _taxGroups = const [];
  List<String> _unitTypes = const [];
  Json _summary = const {};
  Json _permissions = const {};
  String _currency = '';

  String _typeFilter = '';
  bool? _activeFilter;
  int? _taxGroupFilter;
  String _sort = 'name';
  int _page = 1;
  int? _nextPage;
  bool _loading = true;
  bool _loadingMore = false;
  bool _forbidden = false;
  Object? _error;

  MobileParityClient get _client => MobileParityClient(widget.session);

  @override
  void initState() {
    super.initState();
    unawaited(_loadOptions());
    unawaited(_load());
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadOptions() async {
    try {
      final res = await _client.billingItemOptions();
      if (!mounted) return;
      setState(() {
        _taxes = _rows(res['taxes']);
        _taxGroups = _rows(res['tax_groups']);
        _unitTypes = [
          for (final u in (res['unit_types'] as List? ?? const []))
            u.toString(),
        ];
        if (res['permissions'] is Map) {
          _permissions = Map<String, dynamic>.from(res['permissions'] as Map);
        }
        _currency = res['currency']?.toString() ?? _currency;
      });
    } catch (_) {
      // Main list loader reports errors cleanly.
    }
  }

  Future<void> _load({int page = 1}) async {
    if (!mounted) return;
    setState(() {
      if (page == 1) {
        _loading = true;
        _error = null;
        _forbidden = false;
      } else {
        _loadingMore = true;
      }
    });
    try {
      final res = await _client.listBillingItems(
        q: _searchCtrl.text,
        type: _typeFilter.isEmpty ? null : _typeFilter,
        isActive: _activeFilter,
        taxGroupId: _taxGroupFilter,
        sort: _sort,
        page: page,
      );
      if (!mounted) return;
      final rows = _rows(res['data']);
      setState(() {
        _items = page == 1 ? rows : [..._items, ...rows];
        _page = page;
        _nextPage = res['next_page'] as int?;
        if (res['summary'] is Map) {
          _summary = Map<String, dynamic>.from(res['summary'] as Map);
        }
        if (res['permissions'] is Map) {
          _permissions = Map<String, dynamic>.from(res['permissions'] as Map);
        }
        _currency =
            res['currency']?.toString() ??
            widget.session.bootstrap['currency']?.toString() ??
            'USD';
        _loading = false;
        _loadingMore = false;
      });
    } on DioException catch (e) {
      if (!mounted) return;
      if (e.response?.statusCode == 403) {
        setState(() {
          _forbidden = true;
          _loading = false;
          _loadingMore = false;
        });
        return;
      }
      setState(() {
        _error = e;
        _loading = false;
        _loadingMore = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e;
        _loading = false;
        _loadingMore = false;
      });
    }
  }

  List<Json> _rows(Object? raw) => [
    for (final r in (raw is List ? raw : const []))
      if (r is Map) Map<String, dynamic>.from(r),
  ];

  bool get _hasFilters =>
      _searchCtrl.text.trim().isNotEmpty ||
      _typeFilter.isNotEmpty ||
      _activeFilter != null ||
      _taxGroupFilter != null ||
      _sort != 'name';

  void _clearFilters() {
    _searchCtrl.clear();
    setState(() {
      _typeFilter = '';
      _activeFilter = null;
      _taxGroupFilter = null;
      _sort = 'name';
    });
    unawaited(_load());
  }

  Future<void> _openWizard(Json? existing) async {
    final saved = await Navigator.of(context, rootNavigator: true).push<bool>(
      MaterialPageRoute<bool>(
        settings: RouteSettings(
          name: '/wizard/billing-items/${existing == null ? 'new' : 'edit'}',
        ),
        builder: (_) => BillingItemWizard(
          session: widget.session,
          existing: existing,
          taxes: _taxes,
          taxGroups: _taxGroups,
          unitTypes: _unitTypes,
          currency: _currency,
        ),
      ),
    );
    if (saved == true && mounted) {
      await _load();
    }
  }

  Future<void> _openDetail(Json row) async {
    final canEdit = _permissions['edit'] == true;
    final canDelete = _permissions['delete'] == true;
    final canTrackInv = _permissions['can_track_inventory'] == true;

    await showAppSheet<void>(
      context: context,
      builder: (ctx) => AppSheetFrame(
        title: row['name']?.toString() ?? tr('Billing item'),
        subtitle: row['sku'] != null && row['sku'].toString().isNotEmpty
            ? tr('SKU: {0}', [row['sku']])
            : pretty(row['type']?.toString() ?? 'service'),
        icon: Icons.inventory_2_outlined,
        footer: (canEdit || canDelete)
            ? Row(
                spacing: 8,
                children: [
                  if (canDelete)
                    OutlinedButton.icon(
                      onPressed: () async {
                        final confirm = await showAppConfirmDialog(
                          ctx,
                          title: tr('Delete billing item?'),
                          message: tr('Are you sure you want to delete ?'),
                          confirmLabel: tr('Delete'),
                          destructive: true,
                        );
                        if (confirm != true || !ctx.mounted) return;
                        try {
                          await _client.deleteBillingItem(row['id'] as int);
                          if (ctx.mounted) Navigator.of(ctx).pop();
                          if (mounted) {
                            toast(context, tr('Billing item deleted.'));
                            unawaited(_load());
                          }
                        } catch (e) {
                          if (ctx.mounted) toast(ctx, errorText(e));
                        }
                      },
                      icon: const Icon(Icons.delete_outline, size: 18),
                      label: Text(tr('Delete')),
                    ),
                  if (canEdit)
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: () {
                          Navigator.of(ctx).pop();
                          unawaited(_openWizard(row));
                        },
                        icon: const Icon(Icons.edit_outlined, size: 18),
                        label: Text(tr('Edit item')),
                      ),
                    ),
                ],
              )
            : null,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            Surface(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 8,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        row['formatted_unit_price']?.toString() ??
                            formatCurrencyAmount(row['unit_price'], _currency),
                        style: Theme.of(ctx).textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Pill(
                        row['is_active'] == true
                            ? tr('Active')
                            : tr('Inactive'),
                        color: row['is_active'] == true ? zoomTeal : zoomCoral,
                      ),
                    ],
                  ),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      Pill(
                        row['type'] == 'product'
                            ? tr('Product')
                            : tr('Service'),
                        color: zoomViolet,
                      ),
                      if (row['unit_type'] != null &&
                          row['unit_type'].toString().isNotEmpty)
                        Pill(tr('Per {0}', [row['unit_type']])),
                      if (row['tax_label'] != null &&
                          row['tax_label'].toString().isNotEmpty)
                        Pill(
                          tr('Tax: {0}', [row['tax_label']]),
                          color: zoomAmber,
                        ),
                    ],
                  ),
                ],
              ),
            ),
            if ((row['description'] ?? '').toString().trim().isNotEmpty)
              Surface(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 6,
                  children: [
                    Text(
                      tr('Description'),
                      style: Theme.of(ctx).textTheme.labelMedium,
                    ),
                    Text(row['description'].toString()),
                  ],
                ),
              ),
            if (widget.session.inventoryAvailable &&
                widget.session.moduleVisibility.isVisible(
                  'inventory',
                  ModuleSection.relatedTabs,
                ))
              Surface(
                child: Row(
                  spacing: 10,
                  children: [
                    Icon(
                      Icons.warehouse_outlined,
                      color: row['inventory_tracked'] == true
                          ? zoomTeal
                          : Theme.of(ctx).colorScheme.onSurfaceVariant,
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            row['inventory_tracked'] == true
                                ? tr('Tracked in Inventory')
                                : tr('Not tracked in Inventory'),
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          if (row['inventory_tracked'] == true)
                            Text(
                              tr('Unit: {0} · Barcode: {1}', [
                                row['inventory_unit'] ?? '',
                                row['inventory_barcode'] ?? 'None',
                              ]),
                              style: Theme.of(ctx).textTheme.bodySmall,
                            )
                          else if (canTrackInv)
                            Text(
                              tr('Requires an active item with a unique SKU.'),
                              style: Theme.of(ctx).textTheme.bodySmall,
                            ),
                        ],
                      ),
                    ),
                    if (row['inventory_tracked'] == true)
                      TextButton(
                        onPressed: () {
                          Navigator.of(ctx).pop();
                          context.push('/more/inventory');
                        },
                        child: Text(tr('Open')),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _openFilterSheet() async {
    var localActive = _activeFilter;
    var localTaxGroup = _taxGroupFilter;
    var localSort = _sort;

    await showAppSheet<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => AppSheetFrame(
          title: tr('Filter & Sort'),
          icon: Icons.tune_rounded,
          footer: Row(
            spacing: 8,
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () {
                    Navigator.of(ctx).pop();
                    _clearFilters();
                  },
                  child: Text(tr('Reset')),
                ),
              ),
              Expanded(
                child: FilledButton(
                  onPressed: () {
                    Navigator.of(ctx).pop();
                    setState(() {
                      _activeFilter = localActive;
                      _taxGroupFilter = localTaxGroup;
                      _sort = localSort;
                    });
                    unawaited(_load());
                  },
                  child: Text(tr('Apply')),
                ),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 14,
            children: [
              Text(tr('Status'), style: Theme.of(ctx).textTheme.labelLarge),
              Wrap(
                spacing: 8,
                children: [
                  ChoiceChip(
                    label: Text(tr('All')),
                    selected: localActive == null,
                    onSelected: (_) => setSheet(() => localActive = null),
                  ),
                  ChoiceChip(
                    label: Text(tr('Active')),
                    selected: localActive == true,
                    onSelected: (_) => setSheet(() => localActive = true),
                  ),
                  ChoiceChip(
                    label: Text(tr('Inactive')),
                    selected: localActive == false,
                    onSelected: (_) => setSheet(() => localActive = false),
                  ),
                ],
              ),
              if (_taxGroups.isNotEmpty) ...[
                Text(
                  tr('Tax group'),
                  style: Theme.of(ctx).textTheme.labelLarge,
                ),
                DropdownButtonFormField<int?>(
                  initialValue: localTaxGroup,
                  decoration: InputDecoration(labelText: tr('Tax group')),
                  items: [
                    DropdownMenuItem<int?>(
                      value: null,
                      child: Text(tr('All tax groups')),
                    ),
                    for (final g in _taxGroups)
                      DropdownMenuItem<int?>(
                        value: g['id'] as int,
                        child: Text(g['name'].toString()),
                      ),
                  ],
                  onChanged: (v) => setSheet(() => localTaxGroup = v),
                ),
              ],
              Text(tr('Sort order'), style: Theme.of(ctx).textTheme.labelLarge),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final (k, lbl) in const [
                    ('name', 'Name A–Z'),
                    ('-name', 'Name Z–A'),
                    ('-unit_price', 'Highest price'),
                    ('unit_price', 'Lowest price'),
                    ('-created_at', 'Newest'),
                  ])
                    ChoiceChip(
                      label: Text(lbl),
                      selected: localSort == k,
                      onSelected: (_) => setSheet(() => localSort = k),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final canCreate = _permissions['create'] == true;
    final activeFilterCount =
        (_activeFilter != null ? 1 : 0) +
        (_taxGroupFilter != null ? 1 : 0) +
        (_sort != 'name' ? 1 : 0);

    return AppScaffold(
      title: tr('Billing items'),
      parentRoute: '/more',
      inTab: widget.inTab,
      hasInlineSearch: true,
      actions: [
        IconButton(
          tooltip: tr('Filter and sort'),
          icon: Badge(
            isLabelVisible: activeFilterCount > 0,
            label: Text('$activeFilterCount'),
            child: const Icon(Icons.tune_rounded),
          ),
          onPressed: _openFilterSheet,
        ),
        ...AppExtensionRegistry.instance.widgetSlots(
          'appbar_action',
          context,
          widget.session,
        ),
      ],
      floatingActionButton: canCreate
          ? FloatingActionButton.extended(
              heroTag: 'fab-billing-items',
              onPressed: () => _openWizard(null),
              icon: const Icon(Icons.add_rounded),
              label: Text(tr('Add item')),
            )
          : null,
      body: _forbidden
          ? StatePanel(
              tr('Access restricted'),
              message: tr(
                'Ask your administrator for permission to view billing items.',
              ),
              icon: Icons.lock_outline,
            )
          : Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
                  child: Column(
                    spacing: 8,
                    children: [
                      SearchField(
                        key: const ValueKey('billing-items-search'),
                        controller: _searchCtrl,
                        hintText: tr('Search item, SKU or description'),
                        debounce: const Duration(milliseconds: 220),
                        onChanged: (_) => unawaited(_load()),
                        onSubmitted: (_) => unawaited(_load()),
                      ),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          spacing: 8,
                          children: [
                            for (final (key, lbl) in const [
                              ('', 'All types'),
                              ('product', 'Products'),
                              ('service', 'Services'),
                            ])
                              ChoiceChip(
                                label: Text(lbl),
                                selected: _typeFilter == key,
                                onSelected: (_) {
                                  setState(() => _typeFilter = key);
                                  unawaited(_load());
                                },
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: _loading
                      ? const SkeletonList()
                      : _error != null
                      ? StatePanel(
                          tr('Unable to load billing items'),
                          message: errorText(_error!),
                          icon: Icons.error_outline,
                          action: () => _load(page: _page),
                        )
                      : RefreshIndicator(
                          onRefresh: () => _load(),
                          child: ListView(
                            key: const PageStorageKey('billing-items-list'),
                            controller: _scrollCtrl,
                            padding: EdgeInsets.fromLTRB(
                              16,
                              4,
                              16,
                              (widget.inTab
                                      ? dockedNavClearance(context)
                                      : 24) +
                                  72,
                            ),
                            children: [
                              if (_summary.isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 10),
                                  child: Surface(
                                    child: Row(
                                      children: [
                                        for (final (lbl, val) in [
                                          ('Active', _summary['active'] ?? 0),
                                          (
                                            'Products',
                                            _summary['products'] ?? 0,
                                          ),
                                          (
                                            'Services',
                                            _summary['services'] ?? 0,
                                          ),
                                        ])
                                          Expanded(
                                            child: Column(
                                              spacing: 2,
                                              children: [
                                                Text(
                                                  val.toString(),
                                                  style: const TextStyle(
                                                    fontWeight: FontWeight.w800,
                                                    fontSize: 16,
                                                  ),
                                                ),
                                                Text(
                                                  lbl,
                                                  style: Theme.of(
                                                    context,
                                                  ).textTheme.labelSmall,
                                                ),
                                              ],
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                              if (_items.isEmpty)
                                StatePanel(
                                  _hasFilters
                                      ? tr('No matching billing items')
                                      : tr('No billing items yet'),
                                  message: _hasFilters
                                      ? tr(
                                          'Try clearing your search or filters.',
                                        )
                                      : tr(
                                          'Create reusable products and services for invoices and estimates.',
                                        ),
                                  icon: Icons.inventory_2_outlined,
                                  label: _hasFilters
                                      ? tr('Clear filters')
                                      : tr('Add billing item'),
                                  action: _hasFilters
                                      ? _clearFilters
                                      : (canCreate
                                            ? () => _openWizard(null)
                                            : null),
                                )
                              else
                                for (final row in _items)
                                  Card(
                                    margin: const EdgeInsets.only(bottom: 8),
                                    child: ListTile(
                                      leading: CircleAvatar(
                                        backgroundColor: Theme.of(
                                          context,
                                        ).colorScheme.primaryContainer,
                                        child: Icon(
                                          row['type'] == 'product'
                                              ? Icons.inventory_2_outlined
                                              : Icons.design_services_outlined,
                                          size: 20,
                                        ),
                                      ),
                                      title: Text(
                                        row['name']?.toString() ?? '',
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      subtitle: Text(
                                        [
                                          row['type'] == 'product'
                                              ? tr('Product')
                                              : tr('Service'),
                                          if ((row['sku'] ?? '')
                                              .toString()
                                              .isNotEmpty)
                                            tr('SKU {0}', [row['sku']]),
                                          if ((row['tax_label'] ?? '')
                                              .toString()
                                              .isNotEmpty)
                                            row['tax_label'].toString(),
                                          if (row['inventory_tracked'] == true)
                                            tr('Tracked'),
                                        ].join(' · '),
                                      ),
                                      trailing: Column(
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        crossAxisAlignment:
                                            CrossAxisAlignment.end,
                                        spacing: 2,
                                        children: [
                                          Text(
                                            row['formatted_unit_price']
                                                    ?.toString() ??
                                                formatCurrencyAmount(
                                                  row['unit_price'],
                                                  _currency,
                                                ),
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                          if ((row['unit_type'] ?? '')
                                              .toString()
                                              .isNotEmpty)
                                            Text(
                                              '/${row['unit_type']}',
                                              style: Theme.of(
                                                context,
                                              ).textTheme.labelSmall,
                                            ),
                                        ],
                                      ),
                                      onTap: () => unawaited(_openDetail(row)),
                                    ),
                                  ),
                              if (_nextPage case final next?)
                                Padding(
                                  padding: const EdgeInsets.only(top: 4),
                                  child: OutlinedButton(
                                    onPressed: _loadingMore
                                        ? null
                                        : () => unawaited(_load(page: next)),
                                    child: Text(
                                      _loadingMore
                                          ? tr('Loading more…')
                                          : tr('Load more'),
                                    ),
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
}

class BillingItemWizard extends StatefulWidget {
  const BillingItemWizard({
    required this.session,
    required this.taxes,
    required this.taxGroups,
    required this.unitTypes,
    required this.currency,
    this.existing,
    super.key,
  });

  final Session session;
  final Json? existing;
  final List<Json> taxes;
  final List<Json> taxGroups;
  final List<String> unitTypes;
  final String currency;

  @override
  State<BillingItemWizard> createState() => _BillingItemWizardState();
}

class _BillingItemWizardState extends State<BillingItemWizard> {
  final _formKey = GlobalKey<FormState>();
  late final _nameCtrl = TextEditingController(
    text: widget.existing?['name']?.toString() ?? '',
  );
  late final _skuCtrl = TextEditingController(
    text: widget.existing?['sku']?.toString() ?? '',
  );
  late final _priceCtrl = TextEditingController(
    text: widget.existing?['unit_price']?.toString() ?? '',
  );
  late final _unitCtrl = TextEditingController(
    text: widget.existing?['unit_type']?.toString() ?? '',
  );
  late final _descCtrl = TextEditingController(
    text: widget.existing?['description']?.toString() ?? '',
  );

  late String _type = widget.existing?['type']?.toString() ?? 'service';
  late bool _isActive = widget.existing?['is_active'] != false;
  late String _taxMode = widget.existing?['tax_mode']?.toString() ?? 'none';
  late int? _taxId = widget.existing?['tax_id'] as int?;
  late int? _taxGroupId = widget.existing?['tax_group_id'] as int?;

  int _step = 0;
  bool _saving = false;
  bool _dirty = false;
  String? _error;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _skuCtrl.dispose();
    _priceCtrl.dispose();
    _unitCtrl.dispose();
    _descCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_formKey.currentState?.validate() != true) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final payload = <String, dynamic>{
        'name': _nameCtrl.text.trim(),
        'type': _type,
        'sku': _skuCtrl.text.trim().isEmpty ? null : _skuCtrl.text.trim(),
        'is_active': _isActive,
        'unit_price': double.tryParse(_priceCtrl.text.trim()) ?? 0,
        'unit_type': _unitCtrl.text.trim().isEmpty
            ? null
            : _unitCtrl.text.trim(),
        'description': _descCtrl.text.trim().isEmpty
            ? null
            : _descCtrl.text.trim(),
        'tax_mode': _taxMode,
        if (_taxMode == 'tax') 'tax_id': _taxId,
        if (_taxMode == 'group') 'tax_group_id': _taxGroupId,
      };
      final client = MobileParityClient(widget.session);
      if (widget.existing == null) {
        await client.createBillingItem(payload);
      } else {
        await client.updateBillingItem(widget.existing!['id'] as int, payload);
      }
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _nextStep() {
    if (_step == 0 && _nameCtrl.text.trim().isEmpty) {
      setState(() => _error = tr('Please enter an item name.'));
      return;
    }
    if (_step == 1 && double.tryParse(_priceCtrl.text.trim()) == null) {
      setState(() => _error = tr('Please enter a valid unit price.'));
      return;
    }
    setState(() {
      _error = null;
      _step = (_step + 1).clamp(0, 2);
    });
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.existing != null;
    return AppScaffold(
      title: editing ? tr('Edit billing item') : tr('New billing item'),
      dirty: _dirty,
      onBackPressed: () async {
        if (_step > 0) {
          setState(() => _step--);
          return;
        }
        await AppScaffold.handleBack(context, dirty: _dirty);
      },
      body: Form(
        key: _formKey,
        onChanged: () {
          if (!_dirty) setState(() => _dirty = true);
        },
        child: Column(
          children: [
            LinearProgressIndicator(value: (_step + 1) / 3),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Text(
                        _error!,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                  if (_step == 0) ...[
                    Text(
                      tr('Step 1 · Basic Info'),
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _nameCtrl,
                      decoration: InputDecoration(labelText: tr('Item name *')),
                      validator: (v) =>
                          (v == null || v.trim().isEmpty) ? 'Required' : null,
                    ),
                    const SizedBox(height: 12),
                    SegmentedButton<String>(
                      segments: [
                        ButtonSegment(
                          value: 'service',
                          label: Text(tr('Service')),
                        ),
                        ButtonSegment(
                          value: 'product',
                          label: Text(tr('Product')),
                        ),
                      ],
                      selected: {_type},
                      onSelectionChanged: (s) => setState(() {
                        _type = s.first;
                        _dirty = true;
                      }),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _skuCtrl,
                      decoration: InputDecoration(
                        labelText: tr('SKU (optional)'),
                        hintText: tr('Required to track in Inventory'),
                      ),
                    ),
                    const SizedBox(height: 8),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(tr('Active')),
                      subtitle: Text(
                        tr('Only active items can be selected on new invoices'),
                      ),
                      value: _isActive,
                      onChanged: (v) => setState(() {
                        _isActive = v;
                        _dirty = true;
                      }),
                    ),
                  ] else if (_step == 1) ...[
                    Text(
                      tr('Step 2 · Pricing & Details'),
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _priceCtrl,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        labelText: tr('Unit price ({0}) *', [widget.currency]),
                      ),
                      validator: (v) {
                        final num? parsed = num.tryParse(v?.trim() ?? '');
                        if (parsed == null || parsed < 0) {
                          return tr('Enter a valid non-negative price');
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _unitCtrl,
                      decoration: InputDecoration(
                        labelText: tr('Unit label (optional)'),
                        hintText: tr('hour, pcs, month…'),
                      ),
                    ),
                    if (widget.unitTypes.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final u in widget.unitTypes.take(6))
                            ActionChip(
                              label: Text(u),
                              onPressed: () => setState(() {
                                _unitCtrl.text = u;
                                _dirty = true;
                              }),
                            ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _descCtrl,
                      maxLines: 4,
                      decoration: InputDecoration(labelText: tr('Description')),
                    ),
                  ] else ...[
                    Text(
                      tr('Step 3 · Default Tax'),
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 12),
                    SegmentedButton<String>(
                      segments: [
                        ButtonSegment(value: 'none', label: Text(tr('No tax'))),
                        ButtonSegment(value: 'tax', label: Text(tr('Tax'))),
                        ButtonSegment(
                          value: 'group',
                          label: Text(tr('Tax group')),
                        ),
                      ],
                      selected: {_taxMode},
                      onSelectionChanged: (s) => setState(() {
                        _taxMode = s.first;
                        _dirty = true;
                      }),
                    ),
                    const SizedBox(height: 12),
                    if (_taxMode == 'tax')
                      DropdownButtonFormField<int?>(
                        initialValue: _taxId,
                        decoration: InputDecoration(
                          labelText: tr('Select tax'),
                        ),
                        items: [
                          for (final t in widget.taxes)
                            DropdownMenuItem(
                              value: t['id'] as int,
                              child: Text('${t['name']} (${t['rate']}%)'),
                            ),
                        ],
                        onChanged: (v) => setState(() {
                          _taxId = v;
                          _dirty = true;
                        }),
                      ),
                    if (_taxMode == 'group')
                      DropdownButtonFormField<int?>(
                        initialValue: _taxGroupId,
                        decoration: InputDecoration(
                          labelText: tr('Select tax group'),
                        ),
                        items: [
                          for (final g in widget.taxGroups)
                            DropdownMenuItem(
                              value: g['id'] as int,
                              child: Text(
                                '${g['name']} — ${g['taxes_summary'] ?? ''}',
                              ),
                            ),
                        ],
                        onChanged: (v) => setState(() {
                          _taxGroupId = v;
                          _dirty = true;
                        }),
                      ),
                  ],
                ],
              ),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                child: Row(
                  spacing: 8,
                  children: [
                    if (_step > 0)
                      OutlinedButton(
                        onPressed: _saving
                            ? null
                            : () => setState(() => _step--),
                        child: Text(tr('Back')),
                      ),
                    Expanded(
                      child: FilledButton(
                        onPressed: _saving
                            ? null
                            : (_step < 2 ? _nextStep : _save),
                        child: Text(
                          _saving
                              ? tr('Saving…')
                              : _step < 2
                              ? tr('Next')
                              : (editing ? tr('Save item') : tr('Create item')),
                        ),
                      ),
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
