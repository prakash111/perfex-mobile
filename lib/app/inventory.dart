import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import '../core/session.dart';
import '../shared/record_inputs.dart';
import '../shared/widgets.dart';

class InventoryView extends StatefulWidget {
  const InventoryView({required this.session, super.key});

  final Session session;

  @override
  State<InventoryView> createState() => _InventoryViewState();
}

class _InventoryViewState extends State<InventoryView> {
  final search = TextEditingController();
  CancelToken? request;
  Timer? check;
  List<dynamic> rows = [];
  List<dynamic> warehouses = [];
  int? warehouse, next;
  String view = 'stock';
  Object? error;
  bool busy = true;

  @override
  void initState() {
    super.initState();
    unawaited(open());
    check = Timer.periodic(const Duration(seconds: 30), (_) {
      unawaited(widget.session.refreshInventoryAvailability());
    });
  }

  Future<void> open() async {
    await widget.session.refreshInventoryAvailability();
    if (mounted && widget.session.inventoryAvailable) await load();
  }

  Future<void> load({int page = 1}) async {
    if (!widget.session.inventoryAvailable) return;
    request?.cancel();
    final token = CancelToken();
    request = token;
    setState(() {
      busy = true;
      error = null;
      if (page == 1) {
        rows = [];
        next = null;
      }
    });
    try {
      final data =
          await widget.session.call(
                'flutter/v1/inventory',
                query: {
                  'view': view,
                  'page': page,
                  if (warehouse != null) 'warehouse': warehouse,
                  if (search.text.isNotEmpty) 'q': search.text.trim(),
                },
                cancelToken: token,
              )
              as Json;
      if (!mounted || request != token || !widget.session.inventoryAvailable) {
        return;
      }
      setState(() {
        rows = [...rows, ...data['data'] as List];
        warehouses = data['warehouses'] as List;
        next = data['next_page'] as int?;
      });
    } on DioException catch (exception) {
      if (!mounted || request != token || token.isCancelled) return;
      if (exception.response?.statusCode == 404) {
        widget.session.hideInventory();
        return;
      }
      setState(() => error = exception);
    } catch (exception) {
      if (mounted && request == token) setState(() => error = exception);
    } finally {
      if (mounted && request == token) setState(() => busy = false);
    }
  }

  @override
  void dispose() {
    check?.cancel();
    request?.cancel();
    search.dispose();
    super.dispose();
  }

  Future<void> selectWarehouse() async {
    final selected = await pickRecord(
      context,
      title: 'Select warehouse',
      selected: warehouse,
      load: (query) async => warehouses
          .whereType<Json>()
          .where((row) => matchesOption(row, query))
          .toList(),
    );
    if (!mounted || selected == null) return;
    setState(() => warehouse = selected['id'] as int?);
    unawaited(load());
  }

  String get warehouseLabel {
    for (final row in warehouses) {
      if (row['id'] == warehouse) return row['name'].toString();
    }
    return 'All warehouses';
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.session.inventoryAvailable) return const SizedBox.shrink();
    return RefreshIndicator(
      onRefresh: load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: [
          SegmentedButton<String>(
            selected: {view},
            segments: const [
              ButtonSegment(value: 'stock', label: Text('Stock')),
              ButtonSegment(value: 'movements', label: Text('Movements')),
            ],
            onSelectionChanged: (selection) {
              setState(() => view = selection.single);
              unawaited(load());
            },
          ),
          const SizedBox(height: 12),
          TextField(
            controller: search,
            maxLength: 100,
            onSubmitted: (_) => unawaited(load()),
            decoration: InputDecoration(
              labelText: 'Find item, SKU or barcode',
              counterText: '',
              suffixIcon: IconButton(
                tooltip: 'Search inventory',
                onPressed: () => unawaited(load()),
                icon: const Icon(Icons.search),
              ),
            ),
          ),
          if (warehouses.isNotEmpty)
            ListTile(
              title: Text(warehouseLabel),
              trailing: const Icon(Icons.expand_more),
              onTap: selectWarehouse,
            ),
          if (busy) const LinearProgressIndicator(),
          if (error case final failure?)
            StatePanel(
              'Could not load inventory',
              message: errorText(failure),
              action: () => unawaited(load()),
            )
          else if (rows.isEmpty && !busy)
            const StatePanel(
              'No inventory records',
              message: 'Try a different item or warehouse.',
              icon: Icons.inventory_2_outlined,
            ),
          for (final row in rows)
            Card(
              child: ListTile(
                title: Text(row['item'].toString()),
                subtitle: Text(
                  [
                    row['sku'],
                    row['warehouse'],
                    row['status'],
                    if (row['type'] != null) row['type'],
                    if (row['date'] != null) row['date'],
                  ].join(' · '),
                ),
                trailing: Text('${row['quantity']} ${row['unit']}'),
              ),
            ),
          if (next case final page?)
            OutlinedButton(
              onPressed: busy ? null : () => unawaited(load(page: page)),
              child: const Text('Load more'),
            ),
        ],
      ),
    );
  }
}
