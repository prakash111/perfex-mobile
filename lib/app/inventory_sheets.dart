part of 'inventory.dart';

Future<void> _showStockItemSheet(
  BuildContext context, {
  required Session session,
  required MobileParityClient client,
  required Json row,
  required bool canDraft,
  required VoidCallback onChanged,
  required Future<void> Function(String type, {int? itemId, int? warehouseId})
  onStartOperation,
}) async {
  final isLow = row['is_low_stock'] == true;
  await showAppSheet<void>(
    context: context,
    builder: (ctx) => AppSheetFrame(
      title: row['item']?.toString() ?? tr('Stock item'),
      subtitle: tr('SKU: {0} · {1}', [
        row['sku'] ?? '',
        row['warehouse'] ?? '',
      ]),
      icon: Icons.inventory_2_outlined,
      footer: canDraft
          ? Row(
              spacing: 8,
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () {
                      Navigator.of(ctx).pop();
                      unawaited(
                        onStartOperation(
                          'transfer',
                          itemId: row['item_id'] as int?,
                          warehouseId: row['warehouse_id'] as int?,
                        ),
                      );
                    },
                    icon: const Icon(Icons.swap_horiz_rounded, size: 18),
                    label: Text(tr('Transfer')),
                  ),
                ),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () {
                      Navigator.of(ctx).pop();
                      unawaited(
                        onStartOperation(
                          'adjustment',
                          itemId: row['item_id'] as int?,
                          warehouseId: row['warehouse_id'] as int?,
                        ),
                      );
                    },
                    icon: const Icon(Icons.tune_rounded, size: 18),
                    label: Text(tr('Adjust stock')),
                  ),
                ),
              ],
            )
          : null,
      child: Surface(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 10,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  '${row['quantity']} ${row['unit'] ?? ''}',
                  style: Theme.of(ctx).textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Wrap(
                  spacing: 6,
                  children: [
                    Pill(
                      pretty(row['status']?.toString() ?? 'available'),
                      color: row['status'] == 'damaged'
                          ? zoomCoral
                          : row['status'] == 'transit'
                          ? zoomAmber
                          : zoomTeal,
                    ),
                    if (isLow) Pill(tr('Low stock'), color: zoomCoral),
                  ],
                ),
              ],
            ),
            if (row['barcode'] != null && row['barcode'].toString().isNotEmpty)
              Text(tr('Barcode: {0}', [row['barcode']])),
            if (row['reorder_quantity'] != null)
              Text(
                tr('Reorder level: {0} {1}', [
                  row['reorder_quantity'],
                  row['unit'] ?? '',
                ]),
              ),
          ],
        ),
      ),
    ),
  );
}

Future<void> _showOperationDetailSheet(
  BuildContext context, {
  required MobileParityClient client,
  required int operationId,
  required VoidCallback onChanged,
}) async {
  await showAppSheet<void>(
    context: context,
    builder: (ctx) => _OperationDetailSheet(
      client: client,
      operationId: operationId,
      onChanged: onChanged,
    ),
  );
}

class _OperationDetailSheet extends StatefulWidget {
  const _OperationDetailSheet({
    required this.client,
    required this.operationId,
    required this.onChanged,
  });

  final MobileParityClient client;
  final int operationId;
  final VoidCallback onChanged;

  @override
  State<_OperationDetailSheet> createState() => _OperationDetailSheetState();
}

class _OperationDetailSheetState extends State<_OperationDetailSheet> {
  Json? _op;
  List<Json> _lines = const [];
  List<Json> _postings = const [];
  Json _actions = const {};
  final Map<int, TextEditingController> _receiveCtrls = {};
  final _reasonCtrl = TextEditingController();
  bool _loading = true;
  bool _acting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    for (final c in _receiveCtrls.values) {
      c.dispose();
    }
    _reasonCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await widget.client.getInventoryOperation(widget.operationId);
      if (!mounted) return;
      final lines = [
        for (final r in (res['lines'] as List? ?? const []))
          if (r is Map) Map<String, dynamic>.from(r),
      ];
      for (final l in lines) {
        final lid = l['id'] as int;
        _receiveCtrls.putIfAbsent(
          lid,
          () => TextEditingController(
            text: l['remaining_quantity']?.toString() ?? '0',
          ),
        );
      }
      setState(() {
        _op = res['operation'] is Map
            ? Map<String, dynamic>.from(res['operation'] as Map)
            : null;
        _lines = lines;
        _postings = [
          for (final p in (res['postings'] as List? ?? const []))
            if (p is Map) Map<String, dynamic>.from(p),
        ];
        _actions = res['actions'] is Map
            ? Map<String, dynamic>.from(res['actions'] as Map)
            : const {};
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = errorText(e);
          _loading = false;
        });
      }
    }
  }

  Future<void> _runTransition(String action, {bool askReason = false}) async {
    String? reason;
    if (askReason) {
      _reasonCtrl.clear();
      final ok = await showDialog<bool>(
        context: context,
        useRootNavigator: true,
        builder: (dCtx) => AlertDialog(
          title: Text(tr('{0} operation', [pretty(action)])),
          content: TextField(
            controller: _reasonCtrl,
            decoration: InputDecoration(labelText: tr('Reason *')),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dCtx).pop(false),
              child: Text(tr('Cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dCtx).pop(true),
              child: Text(tr('Confirm')),
            ),
          ],
        ),
      );
      if (ok != true || _reasonCtrl.text.trim().isEmpty) return;
      reason = _reasonCtrl.text.trim();
    }

    setState(() {
      _acting = true;
      _error = null;
    });
    try {
      final received = <String, String>{};
      if (action == 'receive' ||
          action == 'discrepancy' ||
          action == 'send_back') {
        for (final entry in _receiveCtrls.entries) {
          final v = entry.value.text.trim();
          if (v.isNotEmpty) received[entry.key.toString()] = v;
        }
      }
      await widget.client.transitionInventoryOperation(widget.operationId, {
        'request_id': _uuidV4(),
        'action': action,
        if (received.isNotEmpty) 'received': received,
        'reason': ?reason,
      });
      widget.onChanged();
      if (mounted) await _load();
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _acting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final op = _op;
    return AppSheetFrame(
      title: op == null
          ? tr('Operation #{0}', [widget.operationId])
          : '${pretty(op['type'].toString())} #${op['id']}',
      subtitle: op == null
          ? null
          : '${LabelResolver.status(op['state'])} · ${AppDateTimeFormatter.formatRawDate(op['effective_date']?.toString())}',
      icon: Icons.swap_vert_circle_outlined,
      footer: _loading || op == null
          ? null
          : Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (_actions['post'] == true)
                  FilledButton(
                    onPressed: _acting ? null : () => _runTransition('post'),
                    child: Text(tr('Post operation')),
                  ),
                if (_actions['dispatch'] == true)
                  FilledButton(
                    onPressed: _acting
                        ? null
                        : () => _runTransition('dispatch'),
                    child: Text(tr('Dispatch transfer')),
                  ),
                if (_actions['receive'] == true)
                  FilledButton(
                    onPressed: _acting ? null : () => _runTransition('receive'),
                    child: Text(tr('Receive transfer')),
                  ),
                if (_actions['discrepancy'] == true)
                  OutlinedButton(
                    onPressed: _acting
                        ? null
                        : () => _runTransition('discrepancy', askReason: true),
                    child: Text(tr('Record shortage')),
                  ),
                if (_actions['send_back'] == true)
                  OutlinedButton(
                    onPressed: _acting
                        ? null
                        : () => _runTransition('send_back', askReason: true),
                    child: Text(tr('Return to source')),
                  ),
                if (_actions['cancel'] == true)
                  OutlinedButton(
                    onPressed: _acting ? null : () => _runTransition('cancel'),
                    child: Text(tr('Cancel draft')),
                  ),
                if (_actions['reverse'] == true)
                  OutlinedButton(
                    onPressed: _acting
                        ? null
                        : () => _runTransition('reverse', askReason: true),
                    child: Text(tr('Reverse')),
                  ),
              ],
            ),
      child: _loading
          ? const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator()),
            )
          : _error != null && op == null
          ? StatePanel(
              tr('Could not load operation'),
              message: _error,
              action: _load,
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: [
                if (_error != null)
                  Text(
                    _error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                if (op != null)
                  Surface(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 4,
                      children: [
                        Text(
                          tr('Warehouse: {0}', [op['warehouse_name'] ?? '']),
                        ),
                        if (op['destination_name'] != null)
                          Text(
                            tr('Destination: {0}', [op['destination_name']]),
                          ),
                        if ((op['reference'] ?? '').toString().isNotEmpty)
                          Text(tr('Reference: {0}', [op['reference']])),
                        if ((op['reason'] ?? '').toString().isNotEmpty)
                          Text(tr('Reason: {0}', [op['reason']])),
                        Text(tr('By: {0}', [op['actor_name'] ?? 'System'])),
                      ],
                    ),
                  ),
                Text(
                  tr('Lines'),
                  style: Theme.of(context).textTheme.labelLarge,
                ),
                for (final l in _lines)
                  Surface(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 6,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Text(
                                '${l['item_name'] ?? l['sku']} (${l['sku']})',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            Text('${l['quantity']} ${l['unit'] ?? ''}'),
                          ],
                        ),
                        if (_actions['receive'] == true ||
                            _actions['discrepancy'] == true ||
                            _actions['send_back'] == true)
                          TextField(
                            controller: _receiveCtrls[l['id'] as int],
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            decoration: InputDecoration(
                              labelText: tr('Receive qty (remaining {0} {1})', [
                                l['remaining_quantity'],
                                l['unit'] ?? '',
                              ]),
                            ),
                          ),
                      ],
                    ),
                  ),
                if (_postings.isNotEmpty) ...[
                  Text(
                    tr('Audit trail'),
                    style: Theme.of(context).textTheme.labelLarge,
                  ),
                  for (final p in _postings)
                    Text(
                      '• ${LabelResolver.humanizeKey(p['action'].toString())} · ${p['actor_name'] ?? 'System'} · ${AppDateTimeFormatter.formatRawDate(p['created_at']?.toString(), withTime: true)}${p['reason'] != null ? ' — ${p['reason']}' : ''}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                ],
              ],
            ),
    );
  }
}

class _OperationWizardScreen extends StatefulWidget {
  const _OperationWizardScreen({
    required this.client,
    required this.warehouses,
    required this.canApprove,
    this.initialType = 'receipt',
    this.initialItemId,
    this.initialWarehouseId,
  });

  final MobileParityClient client;
  final List<Json> warehouses;
  final bool canApprove;
  final String initialType;
  final int? initialItemId;
  final int? initialWarehouseId;

  @override
  State<_OperationWizardScreen> createState() => _OperationWizardScreenState();
}

class _OperationWizardScreenState extends State<_OperationWizardScreen> {
  late String _type = widget.initialType;
  late int? _warehouseId =
      widget.initialWarehouseId ??
      (widget.warehouses.isNotEmpty
          ? widget.warehouses.first['id'] as int
          : null);
  int? _destinationId;
  final _refCtrl = TextEditingController();
  final _reasonCtrl = TextEditingController();
  final List<({int? itemId, String? itemLabel, TextEditingController qtyCtrl})>
  _lines = [];
  List<Json> _catalog = const [];
  bool _postNow = true;
  bool _saving = false;
  bool _dirty = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _lines.add((
      itemId: widget.initialItemId,
      itemLabel: null,
      qtyCtrl: TextEditingController(text: '1'),
    ));
    unawaited(_loadItems());
  }

  @override
  void dispose() {
    _refCtrl.dispose();
    _reasonCtrl.dispose();
    for (final l in _lines) {
      l.qtyCtrl.dispose();
    }
    super.dispose();
  }

  Future<void> _loadItems() async {
    try {
      final res = await widget.client.inventoryItems(status: 'active');
      if (!mounted) return;
      final items = [
        for (final r in (res['data'] as List? ?? const []))
          if (r is Map) Map<String, dynamic>.from(r),
      ];
      setState(() {
        _catalog = items;
        if (widget.initialItemId != null && _lines.isNotEmpty) {
          final match = items
              .where((i) => i['id'] == widget.initialItemId)
              .firstOrNull;
          if (match != null) {
            _lines[0] = (
              itemId: match['id'] as int,
              itemLabel: '${match['name']} (${match['sku']})',
              qtyCtrl: _lines[0].qtyCtrl,
            );
          }
        }
      });
    } catch (_) {}
  }

  Future<void> _submit() async {
    if (_warehouseId == null) {
      setState(() => _error = tr('Choose a source warehouse.'));
      return;
    }
    if (_type == 'transfer' &&
        (_destinationId == null || _destinationId == _warehouseId)) {
      setState(() => _error = tr('Choose a different destination warehouse.'));
      return;
    }
    if (_type == 'receipt' && _refCtrl.text.trim().isEmpty) {
      setState(() => _error = tr('Enter a supplier receipt reference.'));
      return;
    }
    if (_type == 'adjustment' && _reasonCtrl.text.trim().isEmpty) {
      setState(() => _error = tr('Enter a reason for this adjustment.'));
      return;
    }
    final payloadLines = <Json>[];
    for (final line in _lines) {
      if (line.itemId == null) {
        setState(() => _error = tr('Select an item on every line.'));
        return;
      }
      final q = line.qtyCtrl.text.trim();
      if (num.tryParse(q) == null) {
        setState(() => _error = tr('Enter valid quantities on every line.'));
        return;
      }
      payloadLines.add({'item_id': line.itemId, 'quantity': q});
    }

    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final needsApproval = _type == 'adjustment';
      await widget.client.createInventoryOperation({
        'type': _type,
        'warehouse_id': _warehouseId,
        if (_type == 'transfer') 'destination_id': _destinationId,
        if (_refCtrl.text.trim().isNotEmpty) 'reference': _refCtrl.text.trim(),
        if (_reasonCtrl.text.trim().isNotEmpty)
          'reason': _reasonCtrl.text.trim(),
        'post_now': _postNow && (!needsApproval || widget.canApprove),
        'request_id': _uuidV4(),
        'lines': payloadLines,
      });
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final activeWarehouses = widget.warehouses
        .where((w) => w['active'] != false)
        .toList();
    return AppScaffold(
      title: tr('New stock operation'),
      dirty: _dirty,
      body: Column(
        children: [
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
                DropdownButtonFormField<String>(
                  initialValue: _type,
                  decoration: InputDecoration(labelText: tr('Operation type')),
                  items: [
                    DropdownMenuItem(
                      value: 'receipt',
                      child: Text(tr('Receipt')),
                    ),
                    DropdownMenuItem(value: 'issue', child: Text(tr('Issue'))),
                    DropdownMenuItem(
                      value: 'transfer',
                      child: Text(tr('Transfer')),
                    ),
                    DropdownMenuItem(
                      value: 'adjustment',
                      child: Text(tr('Adjustment')),
                    ),
                  ],
                  onChanged: (v) {
                    if (v == null) return;
                    setState(() {
                      _type = v;
                      _dirty = true;
                    });
                  },
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<int?>(
                  initialValue: _warehouseId,
                  decoration: InputDecoration(
                    labelText: _type == 'transfer'
                        ? tr('Source warehouse *')
                        : tr('Warehouse *'),
                  ),
                  items: [
                    for (final w in activeWarehouses)
                      DropdownMenuItem(
                        value: w['id'] as int,
                        child: Text(w['name'].toString()),
                      ),
                  ],
                  onChanged: (v) => setState(() {
                    _warehouseId = v;
                    _dirty = true;
                  }),
                ),
                if (_type == 'transfer') ...[
                  const SizedBox(height: 12),
                  DropdownButtonFormField<int?>(
                    initialValue: _destinationId,
                    decoration: InputDecoration(
                      labelText: tr('Destination warehouse *'),
                    ),
                    items: [
                      for (final w in activeWarehouses)
                        if (w['id'] != _warehouseId)
                          DropdownMenuItem(
                            value: w['id'] as int,
                            child: Text(w['name'].toString()),
                          ),
                    ],
                    onChanged: (v) => setState(() {
                      _destinationId = v;
                      _dirty = true;
                    }),
                  ),
                ],
                const SizedBox(height: 12),
                TextField(
                  controller: _refCtrl,
                  onChanged: (_) => _dirty = true,
                  decoration: InputDecoration(
                    labelText: _type == 'receipt'
                        ? tr('Supplier receipt reference *')
                        : tr('Reference (optional)'),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _reasonCtrl,
                  onChanged: (_) => _dirty = true,
                  decoration: InputDecoration(
                    labelText: _type == 'adjustment'
                        ? tr('Reason *')
                        : tr('Reason / note (optional)'),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      tr('Items'),
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    TextButton.icon(
                      onPressed: () => setState(() {
                        _lines.add((
                          itemId: null,
                          itemLabel: null,
                          qtyCtrl: TextEditingController(text: '1'),
                        ));
                        _dirty = true;
                      }),
                      icon: const Icon(Icons.add, size: 18),
                      label: Text(tr('Add line')),
                    ),
                  ],
                ),
                for (final (idx, line) in _lines.indexed)
                  Surface(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      spacing: 8,
                      children: [
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            line.itemLabel ?? tr('Select stock item *'),
                          ),
                          trailing: const Icon(Icons.search),
                          onTap: () async {
                            final picked = await pickRecord(
                              context,
                              title: tr('Select stock item'),
                              load: (q) async {
                                final term = q.trim().toLowerCase();
                                return [
                                  for (final item in _catalog)
                                    if (term.isEmpty ||
                                        item['name']
                                            .toString()
                                            .toLowerCase()
                                            .contains(term) ||
                                        item['sku']
                                            .toString()
                                            .toLowerCase()
                                            .contains(term))
                                      {
                                        'id': item['id'],
                                        'name':
                                            '${item['name']} · ${item['sku']} (${item['total_available']} ${item['unit']})',
                                      },
                                ];
                              },
                            );
                            if (picked != null) {
                              setState(() {
                                _lines[idx] = (
                                  itemId: picked['id'] as int,
                                  itemLabel: picked['name'].toString(),
                                  qtyCtrl: line.qtyCtrl,
                                );
                                _dirty = true;
                              });
                            }
                          },
                        ),
                        Row(
                          spacing: 8,
                          children: [
                            Expanded(
                              child: TextField(
                                controller: line.qtyCtrl,
                                onChanged: (_) => _dirty = true,
                                keyboardType: TextInputType.numberWithOptions(
                                  decimal: true,
                                  signed: _type == 'adjustment',
                                ),
                                decoration: InputDecoration(
                                  labelText: _type == 'adjustment'
                                      ? tr('Delta (+/-)')
                                      : tr('Quantity *'),
                                ),
                              ),
                            ),
                            if (_lines.length > 1)
                              IconButton(
                                tooltip: tr('Remove line'),
                                onPressed: () => setState(() {
                                  _lines[idx].qtyCtrl.dispose();
                                  _lines.removeAt(idx);
                                }),
                                icon: const Icon(Icons.delete_outline),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 8),
                if (_type != 'adjustment' || widget.canApprove)
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      _type == 'transfer'
                          ? tr('Dispatch transfer immediately')
                          : tr('Post operation immediately'),
                    ),
                    value: _postNow,
                    onChanged: (v) => setState(() => _postNow = v),
                  ),
              ],
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: _saving ? null : _submit,
                  child: Text(
                    _saving
                        ? tr('Submitting…')
                        : (_postNow
                              ? tr('Submit operation')
                              : tr('Save as draft')),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

String _uuidV4() {
  final random = Random.secure();
  final bytes = List.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 15) | 64;
  bytes[8] = (bytes[8] & 63) | 128;
  final hex = bytes.map((v) => v.toRadixString(16).padLeft(2, '0')).join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
      '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}
