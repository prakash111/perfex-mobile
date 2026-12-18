import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:perfex_mobile/core/extension_registry.dart';
import 'package:perfex_mobile/core/session.dart';
import 'package:perfex_mobile/extensions/ai_assistant/ai_assistant_controller.dart';
import 'package:perfex_mobile/extensions/ai_assistant/ai_client.dart';
import 'package:perfex_mobile/extensions/ai_assistant/ai_models.dart';

class _FakeSession extends Session {
  _FakeSession() {
    stage = Stage.ready;
    server = 'https://perfex.zoomnearby.com';
    bootstrap = {
      'staff': {'id': 1, 'name': 'Staff Tester'},
    };
  }
}

class _FakeAiClient extends AiAssistantClient {
  _FakeAiClient(super.session);

  StreamController<AiStreamEvent>? activeController;
  CancelToken? lastCancelToken;

  @override
  Future<AiStatusInfo> fetchStatus({bool refresh = false}) async {
    return const AiStatusInfo(
      extensionEnabled: true,
      status: 'ready',
      requireReview: false,
    );
  }

  @override
  Stream<AiStreamEvent> sendMessage({
    required String message,
    int? conversationId,
    String? relType,
    int? relId,
    String? template,
    String? tone,
    String? length,
    String? language,
    List<AiMessageItem> history = const [],
    bool stream = true,
    CancelToken? cancelToken,
  }) {
    lastCancelToken = cancelToken;
    activeController = StreamController<AiStreamEvent>();
    return activeController!.stream;
  }
}

void main() {
  late AiAssistantSessionController controller;
  late _FakeSession session;
  late _FakeAiClient client;

  setUp(() {
    controller = AiAssistantSessionController.instance;
    controller.reset();
    session = _FakeSession();
    client = _FakeAiClient(session);
    controller.setClientForTesting(client);
  });

  tearDown(() {
    controller.setClientForTesting(null);
    controller.reset();
  });

  test(
    'keeps AI request alive across screen detach and resumes with reply',
    () async {
      await controller.ensureInitialized(session);
      controller.setScreenVisible(true);
      expect(controller.status?.isReady, isTrue);

      final sendFuture = controller.sendPrompt(
        session,
        'Meeting notes to checklist',
      );
      expect(controller.isStreaming, isTrue);
      expect(controller.messages.length, 1);

      // Navigate back to More while request is still in-flight
      controller.setScreenVisible(false);
      expect(client.lastCancelToken?.isCancelled, isFalse);
      expect(
        AppExtensionRegistry.instance.badgeFor('ai_assistant'),
        'Thinking…',
      );

      // Complete AI response while screen is detached
      client.activeController!.add(
        AiStreamStart(conversationId: 42, contextChips: ['Record header']),
      );
      client.activeController!.add(
        AiStreamDone(
          conversationId: 42,
          generationId: 100,
          reply: '- Item 1\n- Item 2',
        ),
      );
      await client.activeController!.close();
      await sendFuture;

      expect(controller.isStreaming, isFalse);
      expect(controller.conversationId, 42);
      expect(controller.messages.length, 2);
      expect(controller.messages.last.text, '- Item 1\n- Item 2');
      expect(controller.hasUnreadReply, isTrue);
      expect(
        AppExtensionRegistry.instance.badgeFor('ai_assistant'),
        'Reply ready',
      );

      // Re-open screen: no loading spinner and badge clears immediately
      controller.setScreenVisible(true);
      await controller.ensureInitialized(session);
      expect(controller.bootstrapping, isFalse);
      expect(controller.hasUnreadReply, isFalse);
      expect(AppExtensionRegistry.instance.badgeFor('ai_assistant'), isNull);
    },
  );

  test('stopStreaming explicitly cancels in-flight CancelToken', () async {
    await controller.ensureInitialized(session);
    controller.setScreenVisible(true);

    unawaited(controller.sendPrompt(session, 'Draft a follow-up'));
    expect(controller.isStreaming, isTrue);

    controller.stopStreaming();
    expect(client.lastCancelToken?.isCancelled, isTrue);
    expect(controller.isStreaming, isFalse);
    expect(controller.runStatus, AiRunStatus.cancelled);
    await client.activeController?.close();
  });

  test('session logout/switch wipes cached AI chat state', () async {
    await controller.ensureInitialized(session);
    unawaited(controller.sendPrompt(session, 'Summarize account'));
    expect(controller.messages.length, 1);

    session.stage = Stage.login;
    session.epoch++;
    session.notifyListeners();

    expect(client.lastCancelToken?.isCancelled, isTrue);
    expect(controller.messages, isEmpty);
    expect(controller.conversationId, isNull);
    expect(controller.status, isNull);
    expect(AppExtensionRegistry.instance.badgeFor('ai_assistant'), isNull);
  });
}
