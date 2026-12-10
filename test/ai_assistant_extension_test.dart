import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:perfex_mobile/app/navigation.dart';
import 'package:perfex_mobile/app/theme.dart';
import 'package:perfex_mobile/app/workspace.dart';
import 'package:perfex_mobile/app/workspace_tools.dart';
import 'package:perfex_mobile/core/extension_registry.dart';
import 'package:perfex_mobile/core/session.dart';
import 'package:perfex_mobile/extensions/ai_assistant/ai_assistant_extension.dart';
import 'package:perfex_mobile/extensions/ai_assistant/ai_assistant_screen.dart';
import 'package:perfex_mobile/extensions/ai_assistant/ai_client.dart';
import 'package:perfex_mobile/extensions/ai_assistant/ai_draft_card.dart';
import 'package:perfex_mobile/extensions/ai_assistant/ai_history_screen.dart';
import 'package:perfex_mobile/extensions/ai_assistant/ai_models.dart';
import 'package:perfex_mobile/extensions/ai_assistant/rich_text_converter.dart';

class _TestSession extends Session {
  _TestSession({
    this.extensionEnabled = true,
    this.missingRoutes = false,
    this.failCreateOnce = false,
    this.sseCompleter,
  }) {
    stage = Stage.ready;
    bootstrap = {
      'currency': 'INR',
      'locale': 'en_IN',
      'staff': {'id': 1, 'name': 'Staff Tester'},
      'menu': [
        {'name': 'invoices', 'label': 'Invoices'},
        {'name': 'contacts', 'label': 'Contacts'},
      ],
      'permissions': {
        'invoices': {'view_any': true, 'create': true},
        'contacts': {'view_any': true, 'create': true},
      },
      'features': {
        'ai': true,
        'reports': true,
        'calendar': false,
        'dashboard': true,
        'invoice_actions': false,
      },
    };
  }

  final bool extensionEnabled;
  final bool missingRoutes;
  bool failCreateOnce;
  final Completer<void>? sseCompleter;
  final List<({String path, String method, Json? data, Json? query})> calls =
      [];
  final List<AiJson> createdHistory = [];
  bool historyCleared = false;
  bool itemPinned = false;
  int nextInvoiceId = 501;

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
    calls.add((path: path, method: method, data: data, query: query));

    if (missingRoutes && path.startsWith('mobile/ai/')) {
      throw DioException(
        requestOptions: RequestOptions(path: path),
        response: Response(
          requestOptions: RequestOptions(path: path),
          statusCode: 404,
          data: {'message': 'Not Found'},
        ),
        type: DioExceptionType.badResponse,
      );
    }

    if (path == 'mobile/capabilities') {
      return {
        'connector_version': '1.0.0',
        'active_extensions': missingRoutes
            ? <Json>[]
            : <Json>[
                {
                  'key': 'ai_assistant',
                  'name': 'AI Assistant',
                  'version': '1.0.0',
                  'capabilities': ['ai_assistant', 'ai.chat', 'ai.history'],
                },
              ],
        'capabilities': missingRoutes
            ? <String, dynamic>{}
            : {
                'ai_assistant': {
                  'version': '1.0.0',
                  'capabilities': ['ai_assistant', 'ai.chat', 'ai.history'],
                },
              },
      };
    }

    if (path == 'flutter/v1/assistant') {
      return {'status': 'disabled'};
    }

    if (path == 'mobile/ai/status') {
      return {
        'extension_enabled': extensionEnabled,
        'status': extensionEnabled ? 'ready' : 'extension_disabled',
        'provider': 'gemini',
        'model': 'gemini-2.5-flash',
        'require_review': true,
        'allowed_create_types': ['invoices', 'documents', 'contacts', 'tasks'],
        'permissions': {
          'use': true,
          'create_records': true,
          'view_all_history': false,
        },
        'usage': {'daily_used': 1, 'daily_limit': 100, 'per_minute_limit': 15},
        'templates': [
          {
            'key': 'payment_reminder',
            'label': 'Payment reminder',
            'description': 'Remind client politely.',
            'prompt': 'Draft a payment reminder.',
          },
          {
            'key': 'invoice_notes_terms',
            'label': 'Invoice notes & terms',
            'description': 'Payment terms and notes.',
            'prompt': 'Write invoice notes and terms.',
          },
        ],
      };
    }

    if (path == 'mobile/ai/lookups') {
      final type = query?['resource_type']?.toString();
      if (type == 'companies') {
        return {
          'resource_type': 'companies',
          'results': [
            {
              'id': 42,
              'resource_type': 'companies',
              'label': 'Acme Corp',
              'email': 'billing@acme.test',
            },
          ],
        };
      }
      return {
        'currency': 'INR',
        'payment_methods': [
          {'id': 2, 'name': 'UPI'},
          {'id': 5, 'name': 'Bank Transfer'},
        ],
        'taxes': [
          {
            'id': 1,
            'name': 'GST',
            'rate': 18,
            'type': 'percentage',
            'is_compound': false,
            'order': 0,
            'role': 'charged',
            'classification': {
              'einvoicing': {'category': 'S'},
            },
          },
        ],
      };
    }

    if (path == 'mobile/ai/chat') {
      final prompt = data?['message']?.toString() ?? '';
      if (sseCompleter != null) {
        final ctrl = StreamController<Uint8List>();
        ctrl.add(
          utf8.encode(
            'event: start\ndata: {"conversation_id": 77, "context_chips": ["Record header"]}\n\n'
            'event: delta\ndata: {"text": "Partial streamed response "}\n\n',
          ),
        );
        unawaited(
          sseCompleter!.future.then((_) {
            if (!ctrl.isClosed) {
              ctrl.add(
                utf8.encode(
                  'event: done\ndata: {"conversation": {"id": 77}, "message": {"content": "Partial streamed response completed."}, "generation": {"id": 9}}\n\n',
                ),
              );
              ctrl.close();
            }
          }),
        );
        cancelToken?.whenCancel.then((_) {
          if (!ctrl.isClosed) ctrl.close();
        });
        return ResponseBody(ctrl.stream, 200);
      }

      if (prompt.toLowerCase().contains('create') &&
          prompt.toLowerCase().contains('invoice')) {
        createdHistory.insert(0, {
          'id': 101,
          'title': prompt,
          'rel_type': 'companies',
          'rel_id': 42,
          'rel_label': 'Acme Corp',
          'pinned': itemPinned,
          'date_group': 'Today',
          'last_message_at': '2026-12-05T12:00:00Z',
          'preview': 'Draft invoice prepared for Acme Corp.',
        });
        return {
          'conversation': {'id': 101},
          'generation': {'id': 55},
          'context_chips': ['Customer', 'Line items (1)'],
          'reply':
              'I prepared a **Draft Invoice** for Acme Corp with **UPI** and **GST (18%)**.',
          'draft': {
            'valid': true,
            'resource_type': 'invoices',
            'title': 'Draft Invoice',
            'fields': {
              'billing_party': {
                'type': 'company',
                'id': 42,
                'name': 'Acme Corp',
              },
              'invoice_date': '2026-12-05',
              'currency': 'INR',
              'allowed_payment_modes': [2],
              'line_items': [
                {
                  'name': 'CRM Retainer',
                  'quantity': 1,
                  'unit_price': 5000,
                  'taxes': [
                    {
                      'tax_id': 1,
                      'name': 'GST',
                      'rate': 18,
                      'type': 'percentage',
                      'is_compound': false,
                      'order': 0,
                      'role': 'charged',
                      'classification': {
                        'einvoicing': {'category': 'S'},
                      },
                      'metadata': null,
                    },
                  ],
                },
              ],
            },
            'duplicates': [],
            'validation_errors': [],
          },
        };
      }

      return {
        'conversation': {'id': 88},
        'generation': {'id': 12},
        'context_chips': data?['rel_id'] != null
            ? ['Record header', 'Customer', 'Dates & totals']
            : const [],
        'save_targets': data?['rel_id'] != null
            ? [
                {
                  'field': 'customer_notes',
                  'label': 'Customer notes',
                  'rich_text': false,
                },
                {'field': 'note', 'label': 'Internal note', 'rich_text': false},
              ]
            : const [],
        'reply':
            '# Payment Summary\n\n**Invoice INV-001** is due:\n\n- Check **UPI** option\n- [x] Verify balance\n\n| Item | Total |\n| --- | --- |\n| Setup | ₹5,000 |\n\n```text\nREF: INV-001\n```',
      };
    }

    if (path == 'mobile/ai/drafts/create') {
      if (failCreateOnce) {
        failCreateOnce = false;
        throw DioException(
          requestOptions: RequestOptions(path: path),
          response: Response(
            requestOptions: RequestOptions(path: path),
            statusCode: 422,
            data: {
              'code': 'validation_error',
              'message': 'Temporary tax check failed',
            },
          ),
          type: DioExceptionType.badResponse,
        );
      }
      final newId = nextInvoiceId++;
      return {
        'resource_type': data?['resource_type'] ?? 'invoices',
        'id': newId,
        'number': 'INV-2026-009',
        'label': 'INV-2026-009',
      };
    }

    if (path == 'mobile/ai/history') {
      if (method == 'DELETE') {
        historyCleared = true;
        createdHistory.clear();
        return {'cleared': 1};
      }
      final filterType = query?['rel_type']?.toString();
      final search = query?['search']?.toString().toLowerCase() ?? '';
      final all = [
        ...createdHistory,
        if (!historyCleared) ...[
          {
            'id': 1,
            'title': 'Overdue invoice follow-up',
            'rel_type': 'invoices',
            'rel_id': 9,
            'rel_label': 'INV-0009',
            'pinned': itemPinned,
            'date_group': 'Today',
            'preview': 'Polite payment reminder drafted.',
          },
          {
            'id': 2,
            'title': 'Lead welcome summary',
            'rel_type': 'leads',
            'rel_id': 4,
            'rel_label': 'Priya Sharma',
            'pinned': false,
            'date_group': 'Yesterday',
            'preview': 'Key requirements summary.',
          },
        ],
      ];
      final filtered = all.where((row) {
        if (filterType != null &&
            filterType != 'all' &&
            row['rel_type'] != filterType) {
          return false;
        }
        if (search.isNotEmpty &&
            !row['title'].toString().toLowerCase().contains(search)) {
          return false;
        }
        return true;
      }).toList();
      return {
        'items': filtered,
        'pagination': {
          'current_page': 1,
          'last_page': 1,
          'per_page': 20,
          'total': filtered.length,
        },
      };
    }

    if (path == 'mobile/ai/history/1') {
      return {
        'conversation': {
          'id': 1,
          'title': 'Overdue invoice follow-up',
          'rel_type': 'invoices',
          'rel_id': 9,
          'rel_label': 'INV-0009',
        },
        'messages': [
          {'id': 10, 'role': 'user', 'content': 'Write payment reminder'},
          {
            'id': 11,
            'role': 'assistant',
            'content': 'Dear customer, please settle INV-0009 this week.',
          },
        ],
        'context_chips': ['Record header', 'Customer', 'Dates & totals'],
        'save_targets': [
          {
            'field': 'customer_notes',
            'label': 'Customer notes',
            'rich_text': false,
          },
        ],
      };
    }

    if (path.startsWith('mobile/ai/history/') && method == 'PATCH') {
      if (data?['pinned'] is bool) itemPinned = data!['pinned'] as bool;
      return {
        'conversation': {'id': 1, 'pinned': itemPinned},
      };
    }

    if (path == 'mobile/ai/records/invoices/9/history') {
      return {
        'rel_type': 'invoices',
        'rel_id': 9,
        'rel_label': 'INV-0009',
        'context_chips': ['Record header', 'Customer', 'Dates & totals'],
        'items': [
          {
            'id': 33,
            'conversation_id': 1,
            'rel_type': 'invoices',
            'rel_id': 9,
            'prompt': 'Write payment reminder',
            'response': 'Dear customer, please **settle INV-0009** this week.',
          },
        ],
      };
    }

    return <String, dynamic>{};
  }
}

Widget _wrap(Widget child) => MaterialApp(
  theme: appTheme(zoomViolet, Brightness.light),
  builder: (context, body) => MediaQuery(
    data: MediaQuery.of(context).copyWith(disableAnimations: true),
    child: body!,
  ),
  home: child,
);

void main() {
  setUp(() {
    AppExtensionRegistry.instance.reset();
    AiExtensionState.instance.reset();
  });

  test(
    'RichTextConverter converts Markdown/plain text to ProseMirror doc and back',
    () {
      const md =
          '# Heading One\n\nHello **Acme** with `code`.\n\n- [ ] Task one\n- [x] Done task';
      final doc = RichTextConverter.toDocument(md);

      expect(doc, isNotNull);
      expect(doc!['type'], 'doc');
      final content = doc['content'] as List;
      expect((content[0] as Map)['type'], 'heading');
      expect((content[1] as Map)['type'], 'paragraph');
      expect((content[2] as Map)['type'], 'taskList');

      final back = RichTextConverter.toMarkdown(doc);
      expect(back, contains('# Heading One'));
      expect(back, contains('**Acme**'));
      expect(back, contains('- [x] Done task'));
      expect(RichTextConverter.toPlainText(doc), contains('[done] Done task'));
    },
  );

  testWidgets('AI composer remains visible across keyboard changes', (
    tester,
  ) async {
    final session = _TestSession();
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    tester.view.padding = const FakeViewPadding(bottom: 24);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetPadding);
    addTearDown(tester.view.resetViewInsets);

    await tester.pumpWidget(_wrap(AiAssistantScreen(session: session)));
    await tester.pumpAndSettle();

    final composer = find.byType(TextField);
    final send = find.bySemanticsLabel('Send');
    expect(bottomNavVisibility.hidden, isTrue);
    expect(tester.getRect(composer).bottom, lessThanOrEqualTo(616));
    expect(tester.getRect(send).bottom, lessThanOrEqualTo(616));
    expect(
      tester.getRect(find.text('Professional · Medium · English')).right,
      lessThanOrEqualTo(304),
    );

    await tester.tap(composer);
    tester.view.padding = const FakeViewPadding();
    tester.view.viewInsets = const FakeViewPadding(bottom: 260);
    await tester.pumpAndSettle();
    expect(tester.getRect(composer).bottom, lessThanOrEqualTo(380));
    expect(tester.getRect(send).bottom, lessThanOrEqualTo(380));

    tester.view.viewInsets = const FakeViewPadding();
    tester.view.padding = const FakeViewPadding(bottom: 24);
    await tester.pumpAndSettle();
    expect(tester.getRect(composer).bottom, greaterThan(550));
    expect(tester.getRect(send).bottom, lessThanOrEqualTo(616));
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(_wrap(const SizedBox.shrink()));
    expect(bottomNavVisibility.hidden, isFalse);
  });

  testWidgets(
    'Markdown renders, Copy/Markdown copy write clipboard with haptic feedback & snackbar',
    (tester) async {
      final clipboard = <String>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
            if (call.method == 'Clipboard.setData') {
              final args = call.arguments as Map;
              clipboard.add(args['text'].toString());
            }
            return null;
          });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, null);
      });

      final session = _TestSession();
      await tester.pumpWidget(_wrap(AiAssistantScreen(session: session)));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'Summarize invoice');
      await tester.tap(find.bySemanticsLabel('Send'));
      await tester.pumpAndSettle();

      // Markdown elements rendered cleanly
      expect(find.textContaining('Payment Summary'), findsOneWidget);
      expect(find.textContaining('INV-001'), findsWidgets);
      expect(find.byType(DataTable), findsOneWidget);

      // 44px+ minimum target + Semantics labels
      final copyButton = find.bySemanticsLabel('Copy response');
      expect(copyButton, findsOneWidget);
      expect(tester.getSize(copyButton).height, greaterThanOrEqualTo(44));
      await tester.tap(copyButton);
      await tester.pumpAndSettle();

      expect(clipboard.last, isNot(contains('**')));
      expect(clipboard.last, contains('Invoice INV-001'));
      expect(find.text('Copied'), findsOneWidget);

      await tester.tap(find.bySemanticsLabel('Copy as Markdown'));
      await tester.pumpAndSettle();
      expect(clipboard.last, contains('**Invoice INV-001**'));
      expect(clipboard.last, contains('| Item | Total |'));
    },
  );

  testWidgets(
    'SSE streaming renders partial tokens and Stop button cancels generation',
    (tester) async {
      final completer = Completer<void>();
      final session = _TestSession(sseCompleter: completer);

      await tester.pumpWidget(_wrap(AiAssistantScreen(session: session)));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'Stream something');
      await tester.tap(find.bySemanticsLabel('Send'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.textContaining('Partial streamed response'), findsOneWidget);
      final stopFinder = find.bySemanticsLabel('Stop generating');
      expect(stopFinder, findsOneWidget);

      await tester.tap(stopFinder);
      await tester.pumpAndSettle();

      expect(find.bySemanticsLabel('Stop generating'), findsNothing);
      expect(find.textContaining('Partial streamed response'), findsOneWidget);
    },
  );

  testWidgets(
    'History screen groups by date, filters, pins and clears conversations',
    (tester) async {
      final session = _TestSession();
      await tester.pumpWidget(_wrap(AiHistoryScreen(session: session)));
      await tester.pumpAndSettle();

      expect(find.text('Today'), findsOneWidget);
      expect(find.text('Yesterday'), findsOneWidget);
      expect(find.text('Overdue invoice follow-up'), findsOneWidget);
      expect(find.text('Lead welcome summary'), findsOneWidget);

      await tester.tap(find.widgetWithText(ChoiceChip, 'Invoices'));
      await tester.pumpAndSettle();
      expect(find.text('Overdue invoice follow-up'), findsOneWidget);
      expect(find.text('Lead welcome summary'), findsNothing);

      await tester.tap(find.byTooltip('Clear history'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Clear'));
      await tester.pumpAndSettle();
      expect(find.text('No AI history yet'), findsOneWidget);
    },
  );

  testWidgets(
    'RecordDetail shows AI history slot and attached AI Assistant shows Context used chips',
    (tester) async {
      registerAiAssistantExtension();
      final session = _TestSession();
      final client = AiAssistantClient(session);
      await client.fetchStatus(refresh: true);

      await tester.pumpWidget(
        _wrap(
          Scaffold(
            body: RecordDetail(
              resource: 'invoices',
              row: const {'id': 9, 'number': 'INV-0009', 'total': '6900'},
              onEdit: () {},
              onReload: () {},
              session: session,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // AI history tab & AI Assistant action exist via extension registry
      expect(find.text('AI history'), findsOneWidget);
      expect(find.byTooltip('AI Assistant'), findsOneWidget);

      await tester.tap(find.text('AI history'));
      await tester.pumpAndSettle();
      expect(find.text('Write payment reminder'), findsOneWidget);
      expect(find.text('Open in assistant'), findsOneWidget);

      await tester.tap(find.text('Open in assistant'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Context used:'), findsOneWidget);
      expect(find.text('Dates & totals'), findsOneWidget);
    },
  );

  testWidgets(
    'Integration: AI drafts invoice with customer, payment method & tax, handles retry idempotently, and appears in history',
    (tester) async {
      final session = _TestSession(failCreateOnce: true);

      await tester.pumpWidget(_wrap(AiAssistantScreen(session: session)));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byType(TextField),
        'Create invoice for Acme Corp via UPI with GST 18%',
      );
      await tester.tap(find.bySemanticsLabel('Send'));
      await tester.pumpAndSettle();

      // Structured review card shown (without internal tax fields in UI)
      expect(find.byType(AiDraftReviewCard), findsOneWidget);
      expect(find.text('Draft Invoice'), findsWidgets);
      expect(find.text('Acme Corp'), findsOneWidget);
      expect(find.text('UPI'), findsOneWidget);
      expect(find.text('GST — 18%'), findsOneWidget);
      expect(find.textContaining('is_compound'), findsNothing);
      expect(find.textContaining('classification'), findsNothing);

      // First tap triggers validation error; retry reuses SAME idempotency_key
      final createBtn = find.widgetWithText(FilledButton, 'Create');
      await tester.drag(
        find.descendant(
          of: find.byType(AiAssistantScreen),
          matching: find.byType(ListView),
        ),
        const Offset(0, -400),
      );
      await tester.pumpAndSettle();
      await tester.tap(createBtn);
      await tester.pumpAndSettle();
      expect(find.textContaining('Temporary tax check failed'), findsOneWidget);

      await tester.tap(find.widgetWithText(FilledButton, 'Create'));
      await tester.pumpAndSettle();

      expect(find.text('Created INV-2026-009'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Open'), findsOneWidget);

      final createCalls = session.calls
          .where((c) => c.path == 'mobile/ai/drafts/create')
          .toList();
      expect(createCalls.length, 2);
      expect(
        createCalls[0].data!['idempotency_key'],
        createCalls[1].data!['idempotency_key'],
      );
      expect(createCalls[1].data!['fields']['allowed_payment_modes'], [2]);
      expect(
        createCalls[1].data!['fields']['line_items'][0]['taxes'][0]['tax_id'],
        1,
      );

      // Confirm history lists the invoice creation prompt
      await tester.tap(find.bySemanticsLabel('AI history'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Create invoice for Acme Corp'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'Isolation: disabling extension or missing routes leaves core app clean and functional',
    (tester) async {
      // Case 1: Registry master kill-switch disabled
      registerAiAssistantExtension();
      AppExtensionRegistry.instance.enabled = false;
      final disabledSession = _TestSession(
        extensionEnabled: false,
        missingRoutes: true,
      );

      await tester.pumpWidget(
        _wrap(
          Scaffold(
            body: RecordDetail(
              resource: 'invoices',
              row: const {'id': 9, 'number': 'INV-0009', 'total': '6900'},
              onEdit: () {},
              onReload: () {},
              session: disabledSession,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('AI history'), findsNothing);
      expect(find.byTooltip('AI Assistant'), findsNothing);
      expect(find.text('Edit record'), findsOneWidget);

      // Core WorkspaceTools('ai') falls back seamlessly to core WorkspaceAssistant
      await tester.pumpWidget(
        _wrap(
          Scaffold(
            body: WorkspaceTools(
              session: disabledSession,
              section: 'ai',
              openRecord: (_, _) {},
              openReport: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('AI Assistant is off'), findsOneWidget);

      // Case 2: Extension disabled via /mobile/capabilities & kill switch
      AppExtensionRegistry.instance.enabled = true;
      AiExtensionState.instance.reset();
      final inactiveByCapSession = _TestSession(
        extensionEnabled: true,
        missingRoutes: true,
      );
      final capDisabledStatus = await AiAssistantClient(
        inactiveByCapSession,
      ).fetchStatus(refresh: true);
      expect(capDisabledStatus.extensionEnabled, isFalse);
      expect(AiExtensionState.instance.isActive(inactiveByCapSession), isFalse);

      AiExtensionState.instance.reset();
      final killSwitchSession = _TestSession(
        extensionEnabled: false,
        missingRoutes: false,
      );
      final killedStatus = await AiAssistantClient(
        killSwitchSession,
      ).fetchStatus(refresh: true);
      expect(killedStatus.extensionEnabled, isFalse);
      expect(AiExtensionState.instance.isActive(killSwitchSession), isFalse);

      // When active, /mobile/capabilities lists ai_assistant
      AiExtensionState.instance.reset();
      final activeSession = _TestSession(
        extensionEnabled: true,
        missingRoutes: false,
      );
      final readyStatus = await AiAssistantClient(
        activeSession,
      ).fetchStatus(refresh: true);
      expect(readyStatus.extensionEnabled, isTrue);
      expect(
        activeSession.calls.any((c) => c.path == 'mobile/capabilities'),
        isTrue,
      );
      expect(AiExtensionState.instance.isActive(activeSession), isTrue);
    },
  );
}
