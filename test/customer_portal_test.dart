import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:perfex_mobile/app/customer_portal.dart';
import 'package:perfex_mobile/core/session.dart';

class _CustomerSession extends Session {
  _CustomerSession() {
    bootstrap = {
      'modules': [
        {'key': 'invoices', 'label': 'Invoices'},
        {'key': 'profile', 'label': 'Profile'},
      ],
    };
  }

  final calls = <String>[];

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
    calls.add(path);
    return switch (path) {
      'flutter/v1/customer/dashboard' => {
        'customer': {'name': 'Customer'},
        'sections': [
          {'key': 'invoices', 'label': 'Invoices', 'count': 1},
        ],
      },
      'flutter/v1/customer/invoices' => {
        'data': [
          {'id': 1, 'name': 'INV-001', 'status': 'Unpaid'},
        ],
      },
      'flutter/v1/customer/profile' => {
        'name': 'Customer',
        'email': 'customer@example.test',
      },
      _ => throw StateError('Unexpected request: $path'),
    };
  }
}

void main() {
  testWidgets('customer navigation uses only authorized portal endpoints', (
    tester,
  ) async {
    final session = _CustomerSession();
    addTearDown(session.dispose);
    await tester.pumpWidget(
      MaterialApp(home: CustomerPortalScreen(session: session)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Welcome, Customer'), findsOneWidget);
    expect(find.text('Projects'), findsNothing);
    expect(find.text('Leads'), findsNothing);

    await tester.tap(find.text('Invoices'));
    await tester.pumpAndSettle();
    expect(find.text('INV-001'), findsOneWidget);

    await tester.tap(find.text('Profile'));
    await tester.pumpAndSettle();
    expect(find.text('customer@example.test'), findsOneWidget);
    expect(session.calls, [
      'flutter/v1/customer/dashboard',
      'flutter/v1/customer/invoices',
      'flutter/v1/customer/profile',
    ]);
  });
}
