import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:perfex_mobile/app/theme.dart';
import 'package:perfex_mobile/app/workspace.dart';
import 'package:perfex_mobile/core/extension_registry.dart';
import 'package:perfex_mobile/core/session.dart';
import 'package:perfex_mobile/extensions/ai_assistant/ai_assistant_extension.dart';
import 'package:perfex_mobile/extensions/ai_assistant/ai_client.dart';
import 'package:perfex_mobile/extensions/ai_assistant/ai_record_slot.dart';
import 'package:perfex_mobile/shared/widgets.dart';

class _AiRecordTestSession extends Session {
  _AiRecordTestSession({this.mode = 'loaded'});

  String
  mode; // loading, loaded, empty, offline, disabled, restricted, server_fault
  Completer<void>? loadingCompleter;
  final List<Json> leadHistory = [];
  final Map<String, Object?> memCache = {};

  @override
  Json get bootstrap => {
    'currency': 'INR',
    'locale': 'en_IN',
    'features': {'ai': true},
    'permissions': {
      'leads': {'view_any': true, 'create': true},
    },
  };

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
    if (path == 'mobile/capabilities') {
      return mode == 'disabled'
          ? {'active_extensions': const [], 'capabilities': const {}}
          : {
              'active_extensions': [
                {'key': 'ai_assistant', 'version': '1.0.0'},
              ],
              'capabilities': {
                'ai_assistant': {'version': '1.0.0'},
              },
            };
    }

    if (path == 'mobile/ai/status') {
      return {
        'extension_enabled': mode != 'disabled',
        'status': mode == 'disabled' ? 'extension_disabled' : 'ready',
        'require_review': true,
        'permissions': {'use': mode != 'restricted', 'create_records': true},
        'templates': const [],
        'schemas': const <String, dynamic>{},
      };
    }

    if (path == 'mobile/ai/chat' && method == 'POST') {
      final prompt = data?['message']?.toString() ?? '';
      const reply = 'Follow-up note drafted for Ravi Singh.';
      leadHistory.insert(0, {
        'id': leadHistory.length + 10,
        'conversation_id': 77,
        'prompt': prompt,
        'response': reply,
        'created_at': '2026-12-06T12:00:00Z',
      });
      return {
        'conversation_id': 77,
        'message_id': 88,
        'generation_id': 10,
        'rel_type': 'leads',
        'rel_id': 3,
        'rel_label': 'ravi singh',
        'context_chips': ['Record header', 'Description'],
        'reply': reply,
        'draft': null,
      };
    }

    if (path == 'mobile/ai/records/leads/3/history') {
      if (mode == 'loading' && loadingCompleter != null) {
        await loadingCompleter!.future;
      }
      final reqOpts = RequestOptions(path: path);
      if (mode == 'offline') {
        throw DioException.connectionError(
          requestOptions: reqOpts,
          reason: 'No internet',
        );
      }
      if (mode == 'restricted') {
        throw DioException.badResponse(
          statusCode: 403,
          requestOptions: reqOpts,
          response: Response(
            requestOptions: reqOpts,
            statusCode: 403,
            data: {
              'code': 'restricted',
              'message':
                  'Your staff role does not have permission to use the AI Assistant.',
            },
          ),
        );
      }
      if (mode == 'disabled') {
        throw DioException.badResponse(
          statusCode: 403,
          requestOptions: reqOpts,
          response: Response(
            requestOptions: reqOpts,
            statusCode: 403,
            data: {
              'code': 'extension_disabled',
              'reason': 'kill_switch',
              'message':
                  'Mobile AI Assistant extension is disabled on this CRM server.',
            },
          ),
        );
      }
      if (mode == 'server_fault') {
        throw DioException.badResponse(
          statusCode: 500,
          requestOptions: reqOpts,
          response: Response(
            requestOptions: reqOpts,
            statusCode: 500,
            data: {
              'code': 'server_error',
              'message': 'Server Error',
              'request_id': 'req-diag-9876',
            },
          ),
        );
      }
      if (mode == 'empty') {
        return {
          'rel_type': 'leads',
          'rel_id': 3,
          'rel_label': 'ravi singh',
          'context_chips': const ['Record header'],
          'save_targets': const [],
          'items': const [],
        };
      }
      return {
        'rel_type': 'leads',
        'rel_id': 3,
        'rel_label': 'ravi singh',
        'context_chips': const ['Record header', 'Description'],
        'save_targets': const [],
        'items': leadHistory,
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
  tearDown(() {
    AiExtensionState.instance.reset();
    AppExtensionRegistry.instance.enabled = true;
  });

  test(
    'resolveAiRecordLabel never emits raw #id when name/company/email exist',
    () {
      expect(
        resolveAiRecordLabel({
          'id': 3,
          'first_name': 'ravi',
          'last_name': 'singh',
        }, resource: 'leads'),
        'ravi singh',
      );
      expect(
        resolveAiRecordLabel({
          'id': 3,
          'company': 'Zoomnearby Solutions',
        }, resource: 'leads'),
        'Zoomnearby Solutions',
      );
      expect(
        resolveAiRecordLabel({
          'id': 3,
          'email': 'ravi@zoomnearby.test',
        }, resource: 'leads'),
        'ravi@zoomnearby.test',
      );
      expect(resolveAiRecordLabel({'id': 3}, resource: 'leads'), 'this lead');
    },
  );

  testWidgets(
    'AiRecordHistorySlot renders loading, loaded, empty, offline, permission/disabled & server fault states without raw "Server Error" or #3',
    (tester) async {
      final host = ExtensionHostContext(session: _AiRecordTestSession());

      // 1. Loading skeleton
      final loadingCompleter = Completer<void>();
      final loadingSession = _AiRecordTestSession(mode: 'loading')
        ..loadingCompleter = loadingCompleter;
      await tester.pumpWidget(
        _wrap(
          Scaffold(
            body: AiRecordHistorySlot(
              key: const ValueKey('slot-loading'),
              host: ExtensionHostContext(session: loadingSession),
              relType: 'leads',
              relId: '3',
              recordLabel: 'ravi singh',
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.byType(SkeletonList), findsOneWidget);
      expect(find.text('Ask AI about ravi singh'), findsOneWidget);
      loadingCompleter.complete();
      await tester.pumpAndSettle();

      // 2. Empty state for lead #3
      final emptySession = _AiRecordTestSession(mode: 'empty');
      await tester.pumpWidget(
        _wrap(
          Scaffold(
            body: AiRecordHistorySlot(
              key: const ValueKey('slot-empty'),
              host: ExtensionHostContext(session: emptySession),
              relType: 'leads',
              relId: '3',
              recordLabel: 'ravi singh',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('No AI history for this lead yet'), findsOneWidget);
      expect(find.text('Ask AI about ravi singh'), findsOneWidget);
      expect(find.textContaining('#3'), findsNothing);

      // 3. Offline state
      final offlineSession = _AiRecordTestSession(mode: 'offline');
      await tester.pumpWidget(
        _wrap(
          Scaffold(
            body: AiRecordHistorySlot(
              key: const ValueKey('slot-offline'),
              host: ExtensionHostContext(session: offlineSession),
              relType: 'leads',
              relId: '3',
              recordLabel: 'ravi singh',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('No internet connection'), findsOneWidget);
      expect(find.text('Server Error'), findsNothing);

      // 4. Permission denied state
      final deniedSession = _AiRecordTestSession(mode: 'restricted');
      await tester.pumpWidget(
        _wrap(
          Scaffold(
            body: AiRecordHistorySlot(
              key: const ValueKey('slot-restricted'),
              host: ExtensionHostContext(session: deniedSession),
              relType: 'leads',
              relId: '3',
              recordLabel: 'ravi singh',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Permission required'), findsOneWidget);

      // 5. Extension disabled state
      final disabledSession = _AiRecordTestSession(mode: 'disabled');
      await tester.pumpWidget(
        _wrap(
          Scaffold(
            body: AiRecordHistorySlot(
              key: const ValueKey('slot-disabled'),
              host: ExtensionHostContext(session: disabledSession),
              relType: 'leads',
              relId: '3',
              recordLabel: 'ravi singh',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('AI Assistant unavailable'), findsOneWidget);

      // 6. Server fault state: friendly text (no bare "Server Error"), code + ref, Retry & Report problem
      String? copiedClipboard;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copiedClipboard = (call.arguments as Map?)?['text']?.toString();
          }
          return null;
        },
      );

      final faultSession = _AiRecordTestSession(mode: 'server_fault');
      await tester.pumpWidget(
        _wrap(
          Scaffold(
            body: AiRecordHistorySlot(
              key: const ValueKey('slot-fault'),
              host: ExtensionHostContext(session: faultSession),
              relType: 'leads',
              relId: '3',
              recordLabel: 'ravi singh',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Server Error'), findsNothing);
      expect(find.text('Couldn’t load AI history'), findsOneWidget);
      expect(find.textContaining('server_error'), findsOneWidget);
      expect(find.textContaining('req-diag-9876'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
      await tester.tap(find.text('Report problem'));
      await tester.pumpAndSettle();
      expect(copiedClipboard, contains('req-diag-9876'));
      expect(host.session.server, isEmpty);
    },
  );

  testWidgets(
    'Integration: opening a Lead hides tab when disabled, and when active asks AI and shows item on refresh',
    (tester) async {
      registerAiAssistantExtension();

      // Hidden when kill-switch/capabilities disabled
      final offSession = _AiRecordTestSession(mode: 'disabled');
      await AiAssistantClient(offSession).fetchStatus(refresh: true);
      await tester.pumpWidget(
        _wrap(
          Scaffold(
            body: RecordDetail(
              key: const ValueKey('lead-disabled'),
              resource: 'leads',
              row: const {'id': 3, 'first_name': 'ravi', 'last_name': 'singh'},
              onEdit: () {},
              onReload: () {},
              session: offSession,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('AI history'), findsNothing);

      // Reset & test active Lead -> Ask AI about ravi singh -> ask prompt -> back refreshes AI history
      AiExtensionState.instance.reset();
      final session = _AiRecordTestSession(mode: 'loaded');
      await AiAssistantClient(session).fetchStatus(refresh: true);

      await tester.pumpWidget(
        _wrap(
          Scaffold(
            body: RecordDetail(
              key: const ValueKey('lead-active'),
              resource: 'leads',
              row: const {'id': 3, 'first_name': 'ravi', 'last_name': 'singh'},
              onEdit: () {},
              onReload: () {},
              session: session,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('AI history'), findsOneWidget);
      await tester.tap(find.text('AI history'));
      await tester.pumpAndSettle();

      expect(find.text('Ask AI about ravi singh'), findsOneWidget);
      expect(find.text('No AI history for this lead yet'), findsOneWidget);

      await tester.tap(find.text('Ask AI about ravi singh'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byType(TextField),
        'Write intro note for Ravi',
      );
      await tester.tap(find.bySemanticsLabel('Send'));
      await tester.pumpAndSettle();
      expect(
        find.text('Follow-up note drafted for Ravi Singh.'),
        findsOneWidget,
      );

      // Pop back to Lead AI history tab and verify item appears automatically on refresh
      Navigator.of(
        tester.element(find.text('Follow-up note drafted for Ravi Singh.')),
      ).pop();
      await tester.pumpAndSettle();
      expect(find.text('Write intro note for Ravi'), findsOneWidget);
      expect(
        find.text('Follow-up note drafted for Ravi Singh.'),
        findsOneWidget,
      );
    },
  );
}
