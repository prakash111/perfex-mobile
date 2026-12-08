import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:perfex_mobile/app/invoice_actions.dart';
import 'package:perfex_mobile/core/session.dart';

class _InvoiceSession extends Session {
  bool mayUpdate = true;
  bool paymentFailed = false;
  final submissions = <String>[];
  Json? sent;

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
    if (path.endsWith('/actions')) {
      return {
        'actions': {
          'send': mayUpdate,
          'record-payment': mayUpdate,
          'pdf': true,
        },
        'amount_due': 125,
        'currency': 'INR',
        'today': '2026-12-05',
        'payment_methods': ['Bank transfer'],
        'receipt_enabled': true,
        'payments': <Json>[],
      };
    }
    if (path.endsWith('/recipients')) {
      return {
        'recipients': [
          {'label': 'Billing', 'email': 'billing@example.test'},
        ],
        'attach_pdf': true,
        'attachments': [
          {'id': 8, 'name': 'Statement.pdf'},
        ],
      };
    }
    if (path.endsWith('/payment-methods')) {
      return {
        'data': [
          {'id': 4, 'name': 'Bank transfer', 'is_default': true},
        ],
        'has_methods': true,
      };
    }
    if (path == 'mobile/payments' || path.endsWith('/record-payment')) {
      submissions.add(options!.headers!['Idempotency-Key'] as String);
      if (!paymentFailed) {
        paymentFailed = true;
        throw DioException.connectionError(
          requestOptions: RequestOptions(path: path),
          reason: 'Connection lost',
        );
      }
      return {
        'id': 1,
        'payment_id': 1,
        'invoice_id': 2,
        'formatted_amount': '₹125.00',
      };
    }
    if (path.endsWith('/send')) {
      sent = data;
      return null;
    }
    if (path.endsWith('/pdf')) return [37, 80, 68, 70];
    throw StateError(path);
  }
}

Widget _host(Session session) => MaterialApp(
  home: Scaffold(
    body: InvoiceActions(
      session: session,
      id: '2',
      edit: () {},
      reload: () {},
      builder: (panels) => Center(child: panels.footer),
    ),
  ),
);

void main() {
  testWidgets('invoice email submits recipients and selected attachments', (
    tester,
  ) async {
    final session = _InvoiceSession();
    addTearDown(session.dispose);
    await tester.pumpWidget(_host(session));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(OutlinedButton, 'Send invoice'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Statement.pdf'));
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Send invoice'));
    await tester.pumpAndSettle();
    expect(session.sent?['recipients'], ['billing@example.test']);
    expect(session.sent?['attachment_ids'], [8]);
    expect(session.sent?['attach_pdf'], isTrue);
  });

  testWidgets('retrying a payment reuses its idempotency key', (tester) async {
    final session = _InvoiceSession();
    addTearDown(session.dispose);
    await tester.pumpWidget(_host(session));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Record payment'));
    await tester.pumpAndSettle();
    final submit = find.widgetWithText(FilledButton, 'Record payment').last;
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(
      find.text('Cannot reach the server. Check your connection.'),
      findsOneWidget,
    );
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(session.submissions, hasLength(2));
    expect(session.submissions.first, session.submissions.last);
  });

  testWidgets(
    'read-only staff can preview a PDF inside the app without seeing write actions',
    (tester) async {
      final session = _InvoiceSession()..mayUpdate = false;
      addTearDown(session.dispose);
      const channel = MethodChannel('zoomcrm/documents');
      final methodsCalled = <String>[];
      final png1x1 = Uint8List.fromList([
        0x89,
        0x50,
        0x4E,
        0x47,
        0x0D,
        0x0A,
        0x1A,
        0x0A,
        0x00,
        0x00,
        0x00,
        0x0D,
        0x49,
        0x48,
        0x44,
        0x52,
        0x00,
        0x00,
        0x00,
        0x01,
        0x00,
        0x00,
        0x00,
        0x01,
        0x08,
        0x06,
        0x00,
        0x00,
        0x00,
        0x1F,
        0x15,
        0xC4,
        0x89,
        0x00,
        0x00,
        0x00,
        0x0A,
        0x49,
        0x44,
        0x41,
        0x54,
        0x78,
        0x9C,
        0x63,
        0x00,
        0x01,
        0x00,
        0x00,
        0x05,
        0x00,
        0x01,
        0x0D,
        0x0A,
        0x2D,
        0xB4,
        0x00,
        0x00,
        0x00,
        0x00,
        0x49,
        0x45,
        0x4E,
        0x44,
        0xAE,
        0x42,
        0x60,
        0x82,
      ]);
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        methodsCalled.add(call.method);
        if (call.method == 'renderPdfInfo') return {'pageCount': 1};
        if (call.method == 'renderPdfPage') return png1x1;
        return true;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await tester.pumpWidget(_host(session));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Invoice actions'));
      await tester.pumpAndSettle();
      expect(find.text('Record payment'), findsNothing);
      expect(find.text('Send invoice'), findsNothing);
      await tester.tap(find.text('View PDF'));
      await tester.pumpAndSettle();
      expect(methodsCalled, contains('renderPdfInfo'));
      expect(methodsCalled, isNot(contains('preview')));
      expect(find.text('Page 1 of 1'), findsOneWidget);
      expect(find.byTooltip('Share'), findsOneWidget);
      expect(find.byTooltip('Save'), findsOneWidget);
      expect(find.byTooltip('Print'), findsOneWidget);
    },
  );
}
