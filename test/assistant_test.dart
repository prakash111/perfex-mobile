import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:perfex_mobile/app/conversation.dart';
import 'package:perfex_mobile/core/session.dart';

class _AssistantSession extends Session {
  _AssistantSession(this.status) {
    bootstrap = {
      'features': {'ai': false},
    };
  }

  String status;
  final requests = <Json>[];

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
    expect(path, 'flutter/v1/assistant');
    if (method == 'GET') return {'status': status};
    requests.add(data!);
    return {'reply': 'A short draft.'};
  }
}

Widget _screen(Session session) => MaterialApp(
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(disableAnimations: true),
    child: child!,
  ),
  home: Scaffold(body: WorkspaceAssistant(session: session)),
);

void main() {
  testWidgets('assistant uses live readiness and sends conversation history', (
    tester,
  ) async {
    final session = _AssistantSession('ready');
    addTearDown(session.dispose);
    await tester.pumpWidget(_screen(session));
    await tester.pumpAndSettle();

    expect(find.text('AI Assistant is off'), findsNothing);
    final field = find.byType(TextField);
    expect(tester.widget<TextField>(field).enabled, isTrue);
    await tester.enterText(field, 'Draft a reminder');
    await tester.tap(find.byIcon(Icons.send_rounded));
    await tester.pumpAndSettle();
    expect(find.text('A short draft.'), findsOneWidget);
    expect(session.requests.single, {
      'message': 'Draft a reminder',
      'history': [],
    });

    await tester.enterText(field, 'Make it shorter');
    await tester.tap(find.byIcon(Icons.send_rounded));
    await tester.pumpAndSettle();
    expect(session.requests.last['history'], [
      {'role': 'user', 'text': 'Draft a reminder'},
      {'role': 'assistant', 'text': 'A short draft.'},
    ]);
  });

  testWidgets('assistant distinguishes missing setup and refreshes on Retry', (
    tester,
  ) async {
    final session = _AssistantSession('provider_not_configured');
    addTearDown(session.dispose);
    await tester.pumpWidget(_screen(session));
    await tester.pumpAndSettle();
    expect(find.text('AI provider needs setup'), findsOneWidget);
    expect(find.text('AI Assistant is off'), findsNothing);
    expect(tester.widget<TextField>(find.byType(TextField)).enabled, isFalse);

    session.status = 'ready';
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.byType(TextField)).enabled, isTrue);
  });

  testWidgets('staff without assistant permission cannot send', (tester) async {
    final session = _AssistantSession('restricted');
    addTearDown(session.dispose);
    await tester.pumpWidget(_screen(session));
    await tester.pumpAndSettle();
    expect(find.text('AI Assistant access restricted'), findsOneWidget);
    expect(tester.widget<TextField>(find.byType(TextField)).enabled, isFalse);
    expect(session.requests, isEmpty);
  });
}
