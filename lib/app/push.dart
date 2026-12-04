import 'dart:async';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../core/session.dart';
import '../shared/surfaces.dart';
import '../shared/widgets.dart';

class MobilePush {
  MobilePush(this.session, {required this.open, required this.foreground});
  final Session session;
  final ValueChanged<String> open;
  final ValueChanged<RemoteMessage> foreground;
  final subscriptions = <StreamSubscription<dynamic>>[];
  Future<FirebaseApp>? initializing;
  int? listeningEpoch;

  bool get supported =>
      !kIsWeb &&
      [
        TargetPlatform.android,
        TargetPlatform.iOS,
      ].contains(defaultTargetPlatform);

  Future<FirebaseApp> initialize() => initializing ??= Firebase.initializeApp()
      .onError((Object error, StackTrace stackTrace) {
        initializing = null;
        Error.throwWithStackTrace(error, stackTrace);
      });

  Future<bool> enable() async {
    if (!supported || !session.feature('push')) return false;
    final epoch = session.epoch;
    await initialize();
    final messaging = FirebaseMessaging.instance;
    final settings = await messaging.requestPermission();
    if (![
      AuthorizationStatus.authorized,
      AuthorizationStatus.provisional,
    ].contains(settings.authorizationStatus)) {
      return false;
    }
    await attach(epoch);
    return true;
  }

  Future<void> restore() async {
    if (!supported || !session.feature('push') || session.askPush) return;
    final epoch = session.epoch;
    await initialize();
    final settings = await FirebaseMessaging.instance.getNotificationSettings();
    if ([
      AuthorizationStatus.authorized,
      AuthorizationStatus.provisional,
    ].contains(settings.authorizationStatus)) {
      await attach(epoch);
    }
  }

  bool current(int epoch) =>
      session.epoch == epoch && session.stage == Stage.ready;

  Future<void> attach(int epoch) async {
    if (!current(epoch) || listeningEpoch == epoch) return;
    await stop();
    if (!current(epoch)) return;
    listeningEpoch = epoch;
    final messaging = FirebaseMessaging.instance;
    try {
      subscriptions.add(
        // The connector sends to FCM tokens. The onRegistered event emits installation IDs.
        // ignore: deprecated_member_use
        messaging.onTokenRefresh.listen((value) {
          unawaited(register(value, epoch).catchError((Object _) {}));
        }),
      );
      subscriptions.add(
        FirebaseMessaging.onMessage.listen((message) {
          if (current(epoch)) foreground(message);
        }),
      );
      subscriptions.add(
        FirebaseMessaging.onMessageOpenedApp.listen((message) {
          if (current(epoch)) route(message);
        }),
      );
      final initial = await messaging.getInitialMessage();
      if (initial != null && current(epoch)) route(initial);
      if (defaultTargetPlatform == TargetPlatform.iOS &&
          await messaging.getAPNSToken() == null) {
        return;
      }
      // The connector device endpoint requires an FCM token.
      // ignore: deprecated_member_use
      final value = await messaging.getToken();
      if (value != null) await register(value, epoch);
    } catch (_) {
      if (listeningEpoch == epoch) await stop();
      rethrow;
    }
  }

  Future<void> register(String value, int epoch) async {
    if (!current(epoch)) return;
    await session.call(
      'flutter/v1/devices',
      method: 'POST',
      data: {
        'fcm_token': value,
        'platform': defaultTargetPlatform == TargetPlatform.iOS
            ? 'ios'
            : 'android',
        'app_version': const String.fromEnvironment(
          'APP_VERSION',
          defaultValue: '1.0.0',
        ),
        'locale': (session.bootstrap['locale'] ?? 'en').toString(),
      },
    );
  }

  void route(RemoteMessage message) {
    final path = Uri.tryParse(message.data['deeplink']?.toString() ?? '');
    if (path == null || path.hasAuthority || path.hasScheme) return;
    final parts = path.pathSegments;
    if (parts.length == 3 &&
        parts[0] == 'resources' &&
        session.menu.any((entry) => entry.name == parts[1]) &&
        RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(parts[2])) {
      open(
        '/resources/${Uri.encodeComponent(parts[1])}/${Uri.encodeComponent(parts[2])}',
      );
    } else if (path.path == '/notifications') {
      open('/notifications');
    }
  }

  Future<void> stop() async {
    listeningEpoch = null;
    final currentSubscriptions = [...subscriptions];
    subscriptions.clear();
    for (final subscription in currentSubscriptions) {
      await subscription.cancel();
    }
  }
}

class PushPermissionScreen extends StatefulWidget {
  const PushPermissionScreen({
    required this.enable,
    required this.skip,
    super.key,
  });
  final Future<bool> Function() enable;
  final VoidCallback skip;

  @override
  State<PushPermissionScreen> createState() => _PushPermissionState();
}

class _PushPermissionState extends State<PushPermissionScreen> {
  bool busy = false;

  Future<void> allow() async {
    setState(() => busy = true);
    try {
      final allowed = await widget.enable();
      if (!mounted) return;
      if (allowed) {
        widget.skip();
      } else {
        toast(context, 'Notifications are off for this device.');
      }
    } catch (_) {
      if (mounted) toast(context, 'Couldn’t enable push notifications.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 450),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(18, 28, 18, 18),
            children: [
              const StatePanel(
                'Stay in the loop',
                icon: Icons.notifications_active_outlined,
                message:
                    'Get alerts for payments, assigned tasks, tickets and mentions.',
              ),
              Surface(
                child: Column(
                  children: [
                    for (final (index, item) in [
                      (
                        'Payment received',
                        'An invoice payment was recorded',
                        Icons.payments_outlined,
                        const Color(0xff168245),
                      ),
                      (
                        'Task assigned to you',
                        'A teammate assigned you a task',
                        Icons.assignment_outlined,
                        violet,
                      ),
                      (
                        'New support ticket',
                        'A customer opened a ticket',
                        Icons.confirmation_number_outlined,
                        amber,
                      ),
                    ].indexed)
                      RecordTile(
                        title: item.$1,
                        subtitle: item.$2,
                        icon: item.$3,
                        color: item.$4,
                        animationOrder: index,
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              GradientButton('Allow notifications', allow, busy: busy),
              TextButton(
                onPressed: busy ? null : widget.skip,
                child: const Text('Not now'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
