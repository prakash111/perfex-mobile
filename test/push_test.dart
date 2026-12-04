import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:perfex_mobile/app/push.dart';
import 'package:perfex_mobile/core/session.dart';

class _PushSession extends Session {
  _PushSession() {
    stage = Stage.ready;
    bootstrap = {
      'features': {'push': true},
    };
  }

  final sent = <String>[];
  Completer<void>? acknowledgement;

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
    expect(path, 'flutter/v1/devices');
    expect(method, 'POST');
    sent.add(data!['fcm_token'] as String);
    await acknowledgement?.future;
  }
}

void main() {
  test('registers one token per session and picks up token changes', () async {
    final session = _PushSession();
    final push = MobilePush(session, open: (_) {}, foreground: (_) {})
      ..listeningEpoch = session.epoch;

    await Future.wait([
      push.register('existing', session.epoch),
      push.register('existing', session.epoch),
    ]);
    await push.register('existing', session.epoch);
    expect(session.sent, ['existing']);

    await push.register('rotated', session.epoch);
    expect(session.sent, ['existing', 'rotated']);

    await push.stop();
    session.epoch++;
    push.listeningEpoch = session.epoch;
    await push.register('rotated', session.epoch - 1);
    await push.register('rotated', session.epoch);
    expect(session.sent, ['existing', 'rotated', 'rotated']);
  });

  test('an unacknowledged token can be registered again', () async {
    final session = _PushSession();
    final push = MobilePush(session, open: (_) {}, foreground: (_) {})
      ..listeningEpoch = session.epoch;
    final acknowledgement = Completer<void>();
    session.acknowledgement = acknowledgement;
    final result = expectLater(
      push.register('existing', session.epoch),
      throwsStateError,
    );
    await Future<void>.delayed(Duration.zero);
    acknowledgement.completeError(StateError('Network unavailable'));
    await result;

    session.acknowledgement = null;
    await push.register('existing', session.epoch);
    expect(session.sent, ['existing', 'existing']);
  });
}
