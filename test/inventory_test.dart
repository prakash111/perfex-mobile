import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:perfex_mobile/app/inventory.dart';
import 'package:perfex_mobile/core/session.dart';

class _InventorySession extends Session {
  _InventorySession() {
    stage = Stage.ready;
    bootstrap = enabled;
  }

  static final Json enabled = {
    'features': {'inventory': true},
    'menu': [
      {'name': 'inventory', 'label': 'Inventory', 'icon': 'archive-box'},
    ],
  };
  Json nextBootstrap = enabled;
  bool gone = false;
  String? lastView;

  @override
  Future<dynamic> call(
    String path, {
    String method = 'GET',
    Json? data,
    Json? query,
    bool auth = true,
    Options? options,
    CancelToken? cancelToken,
  }) async {
    if (path == 'flutter/v1/bootstrap') return nextBootstrap;
    lastView = query?['view'] as String?;
    if (gone) {
      final request = RequestOptions(path: path);
      throw DioException.badResponse(
        statusCode: 404,
        requestOptions: request,
        response: Response(requestOptions: request, statusCode: 404),
      );
    }
    return {
      'data': [
        {
          'item': lastView == 'stock' ? 'Stock item' : 'Movement item',
          'sku': 'ITEM',
          'warehouse': 'Warehouse A',
          'quantity': '3',
          'unit': 'pcs',
          'status': 'available',
        },
      ],
      'warehouses': <Json>[],
      'next_page': null,
    };
  }
}

void main() {
  test('missing and unconfirmed Inventory stay out of the menu', () async {
    final session = _InventorySession();
    expect(session.inventoryAvailable, isTrue);
    session.offline = true;
    expect(session.menu, isEmpty);
    session.nextBootstrap = {};
    await session.refreshInventoryAvailability();
    expect(session.inventoryAvailable, isFalse);
    expect(session.menu, isEmpty);
  });

  testWidgets('reads stock and movements and hides on unavailable', (
    tester,
  ) async {
    final session = _InventorySession();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: InventoryView(session: session)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Stock item'), findsOneWidget);
    await tester.tap(find.text('Movements'));
    await tester.pumpAndSettle();
    expect(find.text('Movement item'), findsOneWidget);

    session.gone = true;
    await tester.tap(find.text('Stock'));
    await tester.pumpAndSettle();
    expect(session.inventoryAvailable, isFalse);
    expect(find.text('Could not load inventory'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
