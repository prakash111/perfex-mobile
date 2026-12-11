import 'dart:async';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';

import '../core/session.dart';
import '../extensions/mobile_parity/mobile_parity_client.dart';
import '../shared/app_scaffold.dart';
import '../shared/barcode_scanner.dart';
import '../shared/formatters.dart';
import '../shared/label_resolver.dart';
import '../shared/record_inputs.dart';
import '../shared/surfaces.dart';
import '../shared/widgets.dart';
import 'navigation.dart';
import 'theme.dart';
import '../i18n/app_strings.dart';

part 'inventory_sheets.dart';

class InventoryView extends StatefulWidget {
  const InventoryView({required this.session, super.key});

  final Session session;

  @override
  State<InventoryView> createState() => _InventoryViewState();
}

enum _InvTab { stock, movements, items, operations, warehouses, count }

class _InventoryViewState extends State<InventoryView> {
  final _queryCtrl = TextEditingController();
  final _scrollCtrl = ScrollController();

  bool _legacyMode = false;
  bool _loadingMeta = true;
  bool _loading = true;
  bool _loadingMore = false;
  bool _forbidden = false;
  Object? _error;

  _InvTab _tab = _InvTab.stock;
  int? _warehouseId;
  String? _bucket;
  bool _lowStockOnly = false;
  String? _asOfDate;
  String _sort = 'name';
  String? _opTypeFilter;
  String? _opStateFilter;
  final String _itemsStatus = 'all';

  Json _meta = const {};
  List<Json> _warehouses = const [];
  List<Json> _rows = const [];
  List<Json> _untrackedBilling = const [];
  int? _nextPage;

  // Cycle count session state
  Json? _activeCount;
  final Set<int> _selectedCountItems = {};
  final Map<int, TextEditingController> _countQtyCtrls = {};
  final _countReasonCtrl = TextEditingController();
  bool _countBusy = false;

  MobileParityClient get _client => MobileParityClient(widget.session);

  bool get _canDraft => _meta['permissions']?['draft'] == true;
  bool get _canApprove => _meta['permissions']?['approve'] == true;
  bool get _canManage => _meta['permissions']?['manage'] == true;
  bool get _isSuperAdmin => _meta['permissions']?['is_super_admin'] == true;

  @override
  void initState() {
    super.initState();
    unawaited(_bootstrap());
  }

  @override
  void dispose() {
    _queryCtrl.dispose();
    _scrollCtrl.dispose();
    _countReasonCtrl.dispose();
    for (final c in _countQtyCtrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  List<Json> _asRows(Object? raw) => [
    for (final r in (raw is List ? raw : const []))
      if (r is Map) Map<String, dynamic>.from(r),
  ];

  Future<void> _bootstrap() async {
    setState(() {
      _loadingMeta = true;
      _error = null;
      _forbidden = false;
    });
    try {
      final meta = await _client.inventoryMeta();
      if (!mounted) return;
      if (meta['permissions'] is! Map || meta['available'] != true) {
        setState(() {
          _legacyMode = true;
          _loadingMeta = false;
        });
        await _loadLegacy();
        return;
      }
      setState(() {
        _meta = meta;
        _warehouses = _asRows(meta['warehouses']);
        _legacyMode = false;
        _loadingMeta = false;
      });
      await _loadTab();
    } on DioException catch (e) {
      if (!mounted) return;
      final code = e.response?.statusCode;
      if (code == 403) {
        setState(() {
          _forbidden = true;
          _loadingMeta = false;
          _loading = false;
        });
        return;
      }
      if (code == 404 || code == null) {
        // Fallback smoothly to flutter/v1/inventory when parity endpoint
        // isn't enabled or in legacy mocks.
        setState(() {
          _legacyMode = true;
          _loadingMeta = false;
        });
        await _loadLegacy();
        return;
      }
      setState(() {
        _error = e;
        _loadingMeta = false;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _legacyMode = true;
        _loadingMeta = false;
      });
      await _loadLegacy();
    }
  }

  Future<void> _loadLegacy({int page = 1}) async {
    setState(() {
      _loading = page == 1;
      _error = null;
    });
    try {
      final view = _tab == _InvTab.movements ? 'movements' : 'stock';
      final response =
          await widget.session.call(
                'flutter/v1/inventory',
                query: {
                  'view': view,
                  'page': page,
                  if (_warehouseId != null) 'warehouse': _warehouseId,
                  if (_queryCtrl.text.trim().isNotEmpty)
                    'q': _queryCtrl.text.trim(),
                },
              )
              as Json;
      if (!mounted) return;
      final data = _asRows(response['data']);
      setState(() {
        _warehouses = _asRows(response['warehouses']);
        _rows = page == 1 ? data : [..._rows, ...data];
        _nextPage = response['next_page'] as int?;
        _loading = false;
      });
    } on DioException catch (error) {
      if (!mounted) return;
      final status = error.response?.statusCode;
      if (status == 403 || status == 404) {
        widget.session.hideInventory();
      }
      setState(() {
        _error = status == 404 ? null : error;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error;
        _loading = false;
      });
    }
  }

  Future<void> _loadTab({int page = 1}) async {
    if (_legacyMode) {
      await _loadLegacy(page: page);
      return;
    }
    setState(() {
      if (page == 1) {
        _loading = true;
        _error = null;
      } else {
        _loadingMore = true;
      }
    });
    try {
      Json res;
      switch (_tab) {
        case _InvTab.stock:
          res = await _client.inventoryStock(
            q: _queryCtrl.text,
            warehouseId: _warehouseId,
            bucket: _bucket,
            lowStock: _lowStockOnly,
            asOf: _asOfDate,
            sort: _sort,
            page: page,
          );
        case _InvTab.movements:
          res = await _client.inventoryMovements(
            q: _queryCtrl.text,
            warehouseId: _warehouseId,
            type: _opTypeFilter,
            page: page,
          );
        case _InvTab.items:
          res = await _client.inventoryItems(
            q: _queryCtrl.text,
            status: _itemsStatus,
            page: page,
          );
        case _InvTab.operations:
          res = await _client.inventoryOperations(
            warehouseId: _warehouseId,
            type: _opTypeFilter,
            state: _opStateFilter,
            page: page,
          );
        case _InvTab.warehouses:
          res = await _client.inventoryWarehouses();
        case _InvTab.count:
          res = await _client.inventoryItems(
            q: _queryCtrl.text,
            status: 'active',
            page: page,
          );
      }
      if (!mounted) return;
      final rows = _asRows(res['data']);
      setState(() {
        _rows = page == 1 ? rows : [..._rows, ...rows];
        _nextPage = res['next_page'] as int?;
        if (_tab == _InvTab.items) {
          _untrackedBilling = _asRows(res['untracked_billing_items']);
        }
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

  Future<void> _chooseWarehouse() async {
    final choice = await pickRecord(
      context,
      title: tr('Warehouse'),
      selected: _warehouseId,
      load: (term) async => _warehouses
          .where((w) => matchesOption(w, term))
          .map(
            (w) => {'id': w['id'], 'name': '${w['name']} (${w['code'] ?? ''})'},
          )
          .toList(),
    );
    if (!mounted) return;
    if (choice == null && _warehouseId != null) {
      setState(() => _warehouseId = null);
      unawaited(_loadTab());
    } else if (choice != null) {
      final id = optionValue(choice) as int?;
      if (id != _warehouseId) {
        setState(() => _warehouseId = id);
        unawaited(_loadTab());
      }
    }
  }

  Future<void> _scanBarcode() async {
    final scanned = await scanOrEnterBarcode(
      context,
      initialValue: _queryCtrl.text,
    );
    if (scanned == null || !mounted) return;
    setState(() => _queryCtrl.text = scanned);
    await _loadTab();
  }

  Future<void> _openStockFilterSheet() async {
    var localBucket = _bucket;
    var localLow = _lowStockOnly;
    var localSort = _sort;
    var localAsOf = _asOfDate;

    await showAppSheet<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => AppSheetFrame(
          title: tr('Stock filters & sort'),
          icon: Icons.tune_rounded,
          footer: Row(
            spacing: 8,
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () {
                    Navigator.of(ctx).pop();
                    setState(() {
                      _bucket = null;
                      _lowStockOnly = false;
                      _asOfDate = null;
                      _sort = 'name';
                    });
                    unawaited(_loadTab());
                  },
                  child: Text(tr('Reset')),
                ),
              ),
              Expanded(
                child: FilledButton(
                  onPressed: () {
                    Navigator.of(ctx).pop();
                    setState(() {
                      _bucket = localBucket;
                      _lowStockOnly = localLow;
                      _sort = localSort;
                      _asOfDate = localAsOf;
                    });
                    unawaited(_loadTab());
                  },
                  child: Text(tr('Apply')),
                ),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 12,
            children: [
              Text(
                tr('Stock bucket'),
                style: Theme.of(ctx).textTheme.labelLarge,
              ),
              Wrap(
                spacing: 8,
                children: [
                  for (final (k, lbl) in const [
                    (null, 'All'),
                    ('available', 'Available'),
                    ('transit', 'In transit'),
                    ('damaged', 'Damaged'),
                  ])
                    ChoiceChip(
                      label: Text(lbl),
                      selected: localBucket == k,
                      onSelected: (_) => setSheet(() => localBucket = k),
                    ),
                ],
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(tr('Low stock items only')),
                value: localLow,
                onChanged: (v) => setSheet(() => localLow = v),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(tr('Stock on hand as of date')),
                subtitle: Text(localAsOf ?? tr('Current live balance')),
                trailing: const Icon(Icons.calendar_today_outlined),
                onTap: () async {
                  final picked = await pickRecordDate(
                    ctx,
                    title: tr('As of date'),
                    time: false,
                    value: localAsOf,
                  );
                  if (picked != null) setSheet(() => localAsOf = picked);
                },
              ),
              Text(tr('Sort order'), style: Theme.of(ctx).textTheme.labelLarge),
              Wrap(
                spacing: 8,
                children: [
                  for (final (k, lbl) in const [
                    ('name', 'Name A–Z'),
                    ('-name', 'Name Z–A'),
                    ('-units', 'Highest qty'),
                    ('units', 'Lowest qty'),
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

  Future<void> _openOperationWizard(
    String initialType, {
    int? itemId,
    int? warehouseId,
  }) async {
    final created = await Navigator.of(context, rootNavigator: true).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => _OperationWizardScreen(
          client: _client,
          warehouses: _warehouses,
          canApprove: _canApprove,
          initialType: initialType,
          initialItemId: itemId,
          initialWarehouseId: warehouseId ?? _warehouseId,
        ),
      ),
    );
    if (created == true && mounted) {
      await _bootstrap();
    }
  }

  Future<void> _openTrackItemSheet({Json? existing}) async {
    var selectedBilling = existing?['billing_item_id'] as int?;
    var unit = existing?['unit']?.toString() ?? 'pcs';
    var active = existing?['active'] != false;
    final barcodeCtrl = TextEditingController(
      text: existing?['barcode']?.toString() ?? '',
    );
    var busy = false;
    String? err;

    try {
      await showAppSheet<void>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setSheet) => AppSheetFrame(
            title: existing == null
                ? tr('Track billing item')
                : tr('Edit tracked item'),
            icon: Icons.qr_code_2_outlined,
            footer: FilledButton(
              onPressed: busy || selectedBilling == null
                  ? null
                  : () async {
                      setSheet(() {
                        busy = true;
                        err = null;
                      });
                      try {
                        await _client.saveInventoryItem({
                          'billing_item_id': selectedBilling,
                          'unit': unit,
                          'barcode': barcodeCtrl.text.trim().isEmpty
                              ? null
                              : barcodeCtrl.text.trim(),
                          'active': active,
                        });
                        if (ctx.mounted) Navigator.of(ctx).pop();
                        if (mounted) await _loadTab();
                      } catch (e) {
                        setSheet(() {
                          err = errorText(e);
                          busy = false;
                        });
                      }
                    },
              child: Text(busy ? tr('Saving…') : tr('Save tracked item')),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: [
                if (err != null)
                  Text(
                    err!,
                    style: TextStyle(color: Theme.of(ctx).colorScheme.error),
                  ),
                if (existing == null)
                  DropdownButtonFormField<int?>(
                    initialValue: selectedBilling,
                    decoration: InputDecoration(
                      labelText: tr('Billing item (with SKU) *'),
                    ),
                    items: [
                      for (final b in _untrackedBilling)
                        DropdownMenuItem(
                          value: b['id'] as int,
                          child: Text('${b['name']} · ${b['sku']}'),
                        ),
                    ],
                    onChanged: (v) => setSheet(() => selectedBilling = v),
                  ),
                DropdownButtonFormField<String>(
                  initialValue: unit,
                  decoration: InputDecoration(labelText: tr('Stock unit')),
                  items: [
                    for (final u in const [
                      'pcs',
                      'box',
                      'unit',
                      'kg',
                      'ltr',
                      'm',
                    ])
                      DropdownMenuItem(value: u, child: Text(u)),
                  ],
                  onChanged: existing != null
                      ? null
                      : (v) => setSheet(() => unit = v ?? 'pcs'),
                ),
                TextField(
                  controller: barcodeCtrl,
                  decoration: InputDecoration(
                    labelText: tr('Barcode (optional)'),
                    suffixIcon: IconButton(
                      tooltip: tr('Scan barcode'),
                      icon: const Icon(Icons.qr_code_scanner_rounded),
                      onPressed: () async {
                        final scanned = await scanOrEnterBarcode(ctx);
                        if (scanned != null) barcodeCtrl.text = scanned;
                      },
                    ),
                  ),
                ),
                if (existing != null)
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(tr('Active item')),
                    value: active,
                    onChanged: (v) => setSheet(() => active = v),
                  ),
              ],
            ),
          ),
        ),
      );
    } finally {
      unawaited(
        Future<void>.delayed(
          const Duration(milliseconds: 350),
          barcodeCtrl.dispose,
        ),
      );
    }
  }

  Future<void> _openWarehouseSheet({Json? existing}) async {
    final nameCtrl = TextEditingController(
      text: existing?['name']?.toString() ?? '',
    );
    final codeCtrl = TextEditingController(
      text: existing?['code']?.toString() ?? '',
    );
    final addrCtrl = TextEditingController(
      text: existing?['address']?.toString() ?? '',
    );
    var active = existing?['active'] != false;
    var isDefault = existing?['is_default'] == true;
    var busy = false;
    String? err;

    try {
      await showAppSheet<void>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setSheet) => AppSheetFrame(
            title: existing == null
                ? tr('New warehouse')
                : tr('Edit warehouse'),
            icon: Icons.warehouse_outlined,
            footer: FilledButton(
              onPressed: busy
                  ? null
                  : () async {
                      setSheet(() {
                        busy = true;
                        err = null;
                      });
                      try {
                        final payload = {
                          'name': nameCtrl.text.trim(),
                          'code': codeCtrl.text.trim().toUpperCase(),
                          'address': addrCtrl.text.trim(),
                          'active': active,
                          'default': isDefault,
                        };
                        if (existing == null) {
                          await _client.createWarehouse(payload);
                        } else {
                          await _client.updateWarehouse(
                            existing['id'] as int,
                            payload,
                          );
                        }
                        if (ctx.mounted) Navigator.of(ctx).pop();
                        if (mounted) await _bootstrap();
                      } catch (e) {
                        setSheet(() {
                          err = errorText(e);
                          busy = false;
                        });
                      }
                    },
              child: Text(busy ? tr('Saving…') : tr('Save warehouse')),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: [
                if (err != null)
                  Text(
                    err!,
                    style: TextStyle(color: Theme.of(ctx).colorScheme.error),
                  ),
                TextField(
                  controller: nameCtrl,
                  decoration: InputDecoration(labelText: tr('Name *')),
                ),
                TextField(
                  controller: codeCtrl,
                  decoration: InputDecoration(labelText: tr('Code *')),
                ),
                TextField(
                  controller: addrCtrl,
                  maxLines: 2,
                  decoration: InputDecoration(labelText: tr('Address')),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(tr('Active warehouse')),
                  value: active,
                  onChanged: (v) => setSheet(() => active = v),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(tr('Default warehouse')),
                  value: isDefault,
                  onChanged: (v) => setSheet(() => isDefault = v),
                ),
              ],
            ),
          ),
        ),
      );
    } finally {
      unawaited(
        Future<void>.delayed(const Duration(milliseconds: 350), () {
          nameCtrl.dispose();
          codeCtrl.dispose();
          addrCtrl.dispose();
        }),
      );
    }
  }

  Future<void> _startCycleCount() async {
    if (_selectedCountItems.isEmpty) {
      toast(context, tr('Select at least one item to count.'));
      return;
    }
    final wid =
        _warehouseId ??
        (_warehouses.isNotEmpty ? _warehouses.first['id'] as int : null);
    if (wid == null) return;
    setState(() => _countBusy = true);
    try {
      final res = await _client.startCycleCount(
        wid,
        _selectedCountItems.toList(),
      );
      if (!mounted) return;
      for (final c in _countQtyCtrls.values) {
        c.dispose();
      }
      _countQtyCtrls.clear();
      for (final item in _asRows(res['items'])) {
        _countQtyCtrls[item['item_id'] as int] = TextEditingController();
      }
      setState(() {
        _activeCount = res;
        _countBusy = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() => _countBusy = false);
        toast(context, errorText(e));
      }
    }
  }

  Future<void> _submitCycleCount() async {
    final active = _activeCount;
    if (active == null) return;
    final reason = _countReasonCtrl.text.trim();
    if (reason.isEmpty) {
      toast(context, tr('Enter a reason for the cycle count.'));
      return;
    }
    final lines = <Json>[];
    for (final entry in _countQtyCtrls.entries) {
      final qty = entry.value.text.trim();
      if (qty.isEmpty) {
        toast(context, tr('Enter counted quantity for all items.'));
        return;
      }
      lines.add({'item_id': entry.key, 'quantity': qty});
    }
    setState(() => _countBusy = true);
    try {
      await _client.submitCycleCount(active['token'].toString(), {
        'reason': reason,
        'lines': lines,
        if (_canApprove) 'approve_now': true,
        if (_canApprove) 'request_id': _uuidV4(),
      });
      if (!mounted) return;
      toast(
        context,
        _canApprove
            ? tr('Cycle count approved and posted.')
            : tr('Cycle count saved for approval.'),
      );
      setState(() {
        _activeCount = null;
        _selectedCountItems.clear();
        _countReasonCtrl.clear();
        _countBusy = false;
        _tab = _InvTab.operations;
      });
      await _loadTab();
    } catch (e) {
      if (mounted) {
        setState(() => _countBusy = false);
        toast(context, errorText(e));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loadingMeta) return const SkeletonList();
    if (_forbidden) {
      return StatePanel(
        tr('Access restricted'),
        message: tr('Ask your administrator for warehouse access.'),
        icon: Icons.lock_outline,
      );
    }

    final tabs = _legacyMode
        ? const [(_InvTab.stock, 'Stock'), (_InvTab.movements, 'Movements')]
        : [
            (_InvTab.stock, 'Stock'),
            (_InvTab.movements, 'Movements'),
            (_InvTab.operations, 'Operations'),
            (_InvTab.items, 'Items'),
            (_InvTab.warehouses, 'Warehouses'),
            if (_canDraft) (_InvTab.count, 'Cycle count'),
          ];

    final warehouseName =
        _warehouses
            .where((w) => optionValue(w) == _warehouseId)
            .firstOrNull?['name']
            ?.toString() ??
        'All warehouses';
    final summary = _meta['summary'] is Map
        ? Map<String, dynamic>.from(_meta['summary'] as Map)
        : const <String, dynamic>{};

    return Scaffold(
      floatingActionButton: !_legacyMode && _canDraft
          ? FloatingActionButton.extended(
              heroTag: 'fab-inventory-op',
              onPressed: () => _openOperationWizard('receipt'),
              icon: const Icon(Icons.add_rounded),
              label: Text(tr('New operation')),
            )
          : null,
      body: RefreshIndicator(
        onRefresh: _bootstrap,
        child: ListView(
          key: PageStorageKey('inventory-${_tab.name}'),
          controller: _scrollCtrl,
          padding: EdgeInsets.fromLTRB(
            16,
            10,
            16,
            dockedNavClearance(context) + (_canDraft ? 72 : 0),
          ),
          children: [
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                spacing: 8,
                children: [
                  for (final (tab, label) in tabs)
                    ChoiceChip(
                      label: Text(label),
                      selected: _tab == tab,
                      onSelected: (_) {
                        setState(() => _tab = tab);
                        unawaited(_loadTab());
                      },
                    ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            if (!_legacyMode && _tab == _InvTab.stock && summary.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Surface(
                  child: Row(
                    children: [
                      for (final (lbl, val, onTap) in [
                        (
                          'In transit',
                          summary['in_transit_transfers'] ?? 0,
                          () {
                            setState(() {
                              _tab = _InvTab.operations;
                              _opTypeFilter = 'transfer';
                              _opStateFilter = 'in_transit';
                            });
                            unawaited(_loadTab());
                          },
                        ),
                        (
                          'Low stock',
                          summary['low_stock_count'] ?? 0,
                          () {
                            setState(() => _lowStockOnly = !_lowStockOnly);
                            unawaited(_loadTab());
                          },
                        ),
                        ('Awaiting', summary['awaiting_shipments'] ?? 0, null),
                      ])
                        Expanded(
                          child: InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap: onTap,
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
                                  style: Theme.of(context).textTheme.labelSmall,
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            if (_tab != _InvTab.warehouses && _tab != _InvTab.operations)
              Row(
                spacing: 8,
                children: [
                  Expanded(
                    child: SearchField(
                      key: const ValueKey('inventory-search'),
                      controller: _queryCtrl,
                      labelText: tr('Find item, SKU or barcode'),
                      hintText: tr('Find item, SKU or barcode'),
                      debounce: Duration.zero,
                      trailingAction: !_legacyMode
                          ? IconButton(
                              tooltip: tr('Scan barcode'),
                              icon: const Icon(Icons.qr_code_scanner_rounded),
                              onPressed: _scanBarcode,
                            )
                          : null,
                      onChanged: (_) {},
                      onCleared: () => unawaited(_loadTab()),
                      onSubmitted: (_) => unawaited(_loadTab()),
                    ),
                  ),
                  FilledButton.tonal(
                    onPressed: _loading ? null : () => unawaited(_loadTab()),
                    child: Text(tr('Search')),
                  ),
                ],
              ),
            if (_warehouses.isNotEmpty ||
                (!_legacyMode && _tab == _InvTab.stock)) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  if (_warehouses.isNotEmpty &&
                      _tab != _InvTab.items &&
                      _tab != _InvTab.warehouses)
                    ActionChip(
                      avatar: const Icon(Icons.warehouse_outlined, size: 18),
                      label: Text(warehouseName),
                      onPressed: _chooseWarehouse,
                    ),
                  if (!_legacyMode && _tab == _InvTab.stock)
                    ActionChip(
                      avatar: const Icon(Icons.tune_rounded, size: 18),
                      label: Text(
                        _lowStockOnly
                            ? tr('Low stock')
                            : (_bucket != null
                                  ? pretty(_bucket!)
                                  : tr('Filter & Sort')),
                      ),
                      onPressed: _openStockFilterSheet,
                    ),
                  if (!_legacyMode && _tab == _InvTab.operations) ...[
                    FilterChip(
                      label: Text(tr('Transfers in transit')),
                      selected:
                          _opTypeFilter == 'transfer' &&
                          _opStateFilter == 'in_transit',
                      onSelected: (sel) {
                        setState(() {
                          _opTypeFilter = sel ? 'transfer' : null;
                          _opStateFilter = sel ? 'in_transit' : null;
                        });
                        unawaited(_loadTab());
                      },
                    ),
                    FilterChip(
                      label: Text(tr('Drafts')),
                      selected: _opStateFilter == 'draft',
                      onSelected: (sel) {
                        setState(() {
                          _opTypeFilter = null;
                          _opStateFilter = sel ? 'draft' : null;
                        });
                        unawaited(_loadTab());
                      },
                    ),
                  ],
                  if (!_legacyMode && _tab == _InvTab.items && _canManage)
                    ActionChip(
                      avatar: const Icon(Icons.add_link, size: 18),
                      label: Text(tr('Track billing item')),
                      onPressed: () => unawaited(_openTrackItemSheet()),
                    ),
                  if (!_legacyMode &&
                      _tab == _InvTab.warehouses &&
                      _isSuperAdmin)
                    ActionChip(
                      avatar: const Icon(Icons.add_business_outlined, size: 18),
                      label: Text(tr('New warehouse')),
                      onPressed: () => unawaited(_openWarehouseSheet()),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 10),
            if (_tab == _InvTab.count) ..._buildCycleCountSection(context),
            if (_tab != _InvTab.count) ...[
              if (_loading && _rows.isEmpty) const SkeletonList(),
              if (_error != null)
                StatePanel(
                  tr('Could not load inventory'),
                  message: errorText(_error!),
                  icon: Icons.error_outline,
                  action: () => _loadTab(),
                ),
              if (!_loading && _error == null && _rows.isEmpty)
                StatePanel(
                  tr('No inventory records'),
                  message: tr(
                    'Try a different filter or record a stock operation.',
                  ),
                  icon: Icons.inventory_2_outlined,
                  label: !_legacyMode && _canDraft
                      ? tr('New operation')
                      : tr('Retry'),
                  action: !_legacyMode && _canDraft
                      ? () => unawaited(_openOperationWizard('receipt'))
                      : null,
                ),
              for (final row in _rows) _buildTabRow(context, row),
              if (_nextPage case final page?)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: OutlinedButton(
                    onPressed: _loadingMore
                        ? null
                        : () => unawaited(_loadTab(page: page)),
                    child: Text(
                      _loadingMore ? tr('Loading…') : tr('Load more'),
                    ),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildTabRow(BuildContext context, Json row) {
    switch (_tab) {
      case _InvTab.stock:
      case _InvTab.movements:
        return Card(
          margin: const EdgeInsets.only(bottom: 8),
          child: ListTile(
            title: Text(LabelResolver.safeText(row['item'], fallback: 'Item')),
            subtitle: Text(
              [
                LabelResolver.safeText(row['sku'], fallback: ''),
                LabelResolver.safeText(row['warehouse'], fallback: ''),
                LabelResolver.status(row['status']),
                if (row['type'] != null)
                  LabelResolver.humanizeKey(row['type'].toString()),
                if (row['date'] != null)
                  AppDateTimeFormatter.formatRawDate(row['date']?.toString()),
              ].where((s) => s.isNotEmpty && s != '—').join(' · '),
            ),
            trailing: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  '${row['quantity'] ?? 0} ${LabelResolver.unit(row['unit'])}',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                if (row['is_low_stock'] == true)
                  Pill(tr('Low'), color: zoomCoral),
              ],
            ),
            onTap: _legacyMode || _tab != _InvTab.stock
                ? null
                : () => unawaited(
                    _showStockItemSheet(
                      context,
                      session: widget.session,
                      client: _client,
                      row: row,
                      canDraft: _canDraft,
                      onChanged: _bootstrap,
                      onStartOperation: _openOperationWizard,
                    ),
                  ),
          ),
        );
      case _InvTab.items:
        return Card(
          margin: const EdgeInsets.only(bottom: 8),
          child: ListTile(
            title: Text(row['name']?.toString() ?? ''),
            subtitle: Text(
              '${row['sku']} · ${row['total_available']} ${row['unit']}${row['barcode'] != null ? ' · ${row['barcode']}' : ''}',
            ),
            trailing: Pill(
              row['active'] == true ? tr('Active') : tr('Archived'),
              color: row['active'] == true ? zoomTeal : zoomCoral,
            ),
            onTap: _canManage
                ? () => unawaited(_openTrackItemSheet(existing: row))
                : null,
          ),
        );
      case _InvTab.operations:
        return Card(
          margin: const EdgeInsets.only(bottom: 8),
          child: ListTile(
            title: Text('${pretty(row['type'].toString())} #${row['id']}'),
            subtitle: Text(
              [
                row['warehouse_name']?.toString() ?? '',
                if (row['destination_name'] != null)
                  '→ ${row['destination_name']}',
                if (row['effective_date'] != null)
                  AppDateTimeFormatter.formatRawDate(
                    row['effective_date']?.toString(),
                  ),
                if ((row['reference'] ?? '').toString().isNotEmpty)
                  row['reference'].toString(),
              ].where((s) => s.isNotEmpty && s != '—').join(' · '),
            ),
            trailing: Pill(
              LabelResolver.status(row['state']),
              color: row['state'] == 'posted'
                  ? zoomTeal
                  : row['state'] == 'in_transit'
                  ? zoomAmber
                  : null,
            ),
            onTap: () => unawaited(
              _showOperationDetailSheet(
                context,
                client: _client,
                operationId: row['id'] as int,
                onChanged: _bootstrap,
              ),
            ),
          ),
        );
      case _InvTab.warehouses:
        return Card(
          margin: const EdgeInsets.only(bottom: 8),
          child: ListTile(
            title: Text('${row['name']} (${row['code']})'),
            subtitle: Text(
              [
                row['active'] == true ? tr('Active') : tr('Archived'),
                if (row['is_default'] == true) tr('Default'),
                if (row['role'] != null) tr('Role: {0}', [row['role']]),
              ].join(' · '),
            ),
            trailing: _isSuperAdmin
                ? IconButton(
                    tooltip: tr('Edit warehouse'),
                    icon: const Icon(Icons.edit_outlined),
                    onPressed: () =>
                        unawaited(_openWarehouseSheet(existing: row)),
                  )
                : const Icon(Icons.chevron_right),
            onTap: () {
              setState(() {
                _warehouseId = row['id'] as int;
                _tab = _InvTab.stock;
              });
              unawaited(_loadTab());
            },
          ),
        );
      case _InvTab.count:
        return const SizedBox.shrink();
    }
  }

  List<Widget> _buildCycleCountSection(BuildContext context) {
    final active = _activeCount;
    if (active == null) {
      return [
        Surface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 10,
            children: [
              Text(
                tr('Select items to count'),
                style: Theme.of(context).textTheme.titleSmall,
              ),
              Text(
                tr(
                  'Choose a warehouse chip above and select tracked items to capture expected stock.',
                ),
                style: Theme.of(context).textTheme.bodySmall,
              ),
              FilledButton(
                onPressed: _countBusy ? null : _startCycleCount,
                child: Text(
                  _countBusy
                      ? tr('Capturing snapshot…')
                      : tr('Start count ({0})', [_selectedCountItems.length]),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        for (final row in _rows)
          CheckboxListTile(
            value: _selectedCountItems.contains(row['id']),
            title: Text(row['name']?.toString() ?? ''),
            subtitle: Text(
              tr('{0} · Expected total: {1} {2}', [
                row['sku'],
                row['total_available'],
                row['unit'],
              ]),
            ),
            onChanged: (checked) {
              setState(() {
                final id = row['id'] as int;
                if (checked == true) {
                  _selectedCountItems.add(id);
                } else {
                  _selectedCountItems.remove(id);
                }
              });
            },
          ),
      ];
    }

    final items = _asRows(active['items']);
    return [
      Surface(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            Text(
              tr('Enter physical counts'),
              style: Theme.of(context).textTheme.titleSmall,
            ),
            for (final item in items)
              TextField(
                controller: _countQtyCtrls[item['item_id'] as int],
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText:
                      '${item['name']} (${item['sku']}) · ${item['unit']}',
                  helperText: tr('System balance: {0} {1}', [
                    item['expected'],
                    item['unit'],
                  ]),
                ),
              ),
            TextField(
              controller: _countReasonCtrl,
              decoration: InputDecoration(
                labelText: tr('Count reason / notes *'),
              ),
            ),
            Row(
              spacing: 8,
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: _countBusy
                        ? null
                        : () => setState(() => _activeCount = null),
                    child: Text(tr('Cancel')),
                  ),
                ),
                Expanded(
                  child: FilledButton(
                    onPressed: _countBusy ? null : _submitCycleCount,
                    child: Text(
                      _countBusy
                          ? tr('Submitting…')
                          : (_canApprove
                                ? tr('Save & post count')
                                : tr('Save count')),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ];
  }
}
