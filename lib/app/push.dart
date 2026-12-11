import 'dart:async';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../core/module_visibility.dart';
import '../core/session.dart';
import '../shared/surfaces.dart';
import '../shared/widgets.dart';
import '../i18n/app_strings.dart';

class MobilePush {
  MobilePush(
    this.session, {
    required this.open,
    required this.foreground,
    this.onConfigChanged,
  });
  final Session session;
  final ValueChanged<String> open;
  final ValueChanged<RemoteMessage> foreground;
  final VoidCallback? onConfigChanged;
  final subscriptions = <StreamSubscription<dynamic>>[];
  Future<FirebaseApp>? initializing;
  int? listeningEpoch;
  int? _offeredEpoch;
  Future<void>? _restoring;
  Future<void>? _registering;
  String? _registeredToken;
  String? _pendingToken;
  static const _promptKey = 'push_prompt_seen';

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

  void dismissPrompt() {
    unawaited(
      session.vault
          .write(key: _promptKey, value: '1')
          .catchError((Object _) {}),
    );
    session.dismissPushPrompt();
  }

  Future<Json> choices() async {
    final response = await session.call('flutter/v1/notification-preferences');
    return Map<String, dynamic>.from(response['events'] as Map);
  }

  Future<void> saveChoices(Map<String, bool> categories) async {
    final current = await choices();
    final events = <String, Json>{};
    for (final entry in current.entries) {
      final category = pushCategory(entry.key);
      if (category != null &&
          categories.containsKey(category) &&
          entry.value['push'] is bool) {
        events[entry.key] = {'push': categories[category]};
      }
    }
    if (events.isNotEmpty) {
      await session.call(
        'flutter/v1/notification-preferences',
        method: 'PUT',
        data: {'events': events},
      );
    }
  }

  Future<void> restore() =>
      _restoring ??= _restore().whenComplete(() => _restoring = null);

  Future<void> _restore() async {
    if (!supported || !session.feature('push') || session.askPush) return;
    final epoch = session.epoch;
    await initialize();
    final settings = await FirebaseMessaging.instance.getNotificationSettings();
    if (!current(epoch)) return;
    if ([
      AuthorizationStatus.authorized,
      AuthorizationStatus.provisional,
    ].contains(settings.authorizationStatus)) {
      await attach(epoch);
    } else if (_offeredEpoch != epoch) {
      _offeredEpoch = epoch;
      if (await session.vault.read(key: _promptKey) == null && current(epoch)) {
        session.showPushPrompt();
      }
    }
  }

  bool current(int epoch) =>
      session.epoch == epoch &&
      session.stage == Stage.ready &&
      session.feature('push');

  Future<void> attach(int epoch) async {
    if (!current(epoch)) return;
    final messaging = FirebaseMessaging.instance;
    if (listeningEpoch != epoch) {
      await stop();
      if (!current(epoch) || listeningEpoch == epoch) return;
      listeningEpoch = epoch;
      subscriptions.add(
        // This connector uses the FCM token rather than the installation ID.
        // ignore: deprecated_member_use
        messaging.onTokenRefresh.listen((value) {
          unawaited(register(value, epoch).catchError((Object _) {}));
        }),
      );
      subscriptions.add(
        FirebaseMessaging.onMessage.listen((message) {
          if (!current(epoch)) return;
          if (message.data['type']?.toString() == 'mobile_config_changed') {
            onConfigChanged?.call();
            return;
          }
          foreground(message);
        }),
      );
      subscriptions.add(
        FirebaseMessaging.onMessageOpenedApp.listen((message) {
          if (current(epoch)) route(message);
        }),
      );
      final initial = await messaging.getInitialMessage();
      if (initial != null && current(epoch)) route(initial);
    }
    if (_pendingToken case final token?) {
      await register(token, epoch);
      return;
    }
    if (_registeredToken != null || !current(epoch)) return;
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      for (var attempt = 0; await messaging.getAPNSToken() == null; attempt++) {
        if (attempt == 2 || !current(epoch)) return;
        await Future<void>.delayed(const Duration(seconds: 1));
      }
    }
    // The native SDK keeps this token across app restarts and sign-ins.
    // ignore: deprecated_member_use
    final token = await messaging.getToken();
    if (token != null && _pendingToken == null && _registeredToken == null) {
      await register(token, epoch);
    }
  }

  Future<void> register(String value, int epoch) async {
    if (!current(epoch) || listeningEpoch != epoch) return;
    _pendingToken = value;
    final previous = _registering;
    final next = _registerLatest(value, epoch, previous);
    _registering = next;
    try {
      await next;
    } finally {
      if (identical(_registering, next)) _registering = null;
    }
  }

  Future<void> _registerLatest(
    String value,
    int epoch,
    Future<void>? previous,
  ) async {
    await previous?.catchError((Object _) {});
    if (!current(epoch) || listeningEpoch != epoch || _pendingToken != value) {
      return;
    }
    if (_registeredToken != value) {
      await session.callBackground(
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
      if (!current(epoch) || listeningEpoch != epoch) return;
      _registeredToken = value;
    }
    if (_pendingToken == value) _pendingToken = null;
  }

  void route(RemoteMessage message) {
    if (message.data['type']?.toString() == 'mobile_config_changed') {
      onConfigChanged?.call();
      return;
    }
    final path = Uri.tryParse(message.data['deeplink']?.toString() ?? '');
    if (path == null || path.hasAuthority || path.hasScheme) return;
    final visibility = session.moduleVisibility;
    final parts = path.pathSegments;
    if (parts.length == 3 &&
        parts[0] == 'resources' &&
        RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(parts[2])) {
      if (!visibility.isVisible(parts[1], ModuleSection.any)) {
        open('/unavailable');
        return;
      }
      if (session.menu.any((entry) => entry.name == parts[1]) ||
          visibility.hasManifest) {
        open(
          '/resources/${Uri.encodeComponent(parts[1])}/${Uri.encodeComponent(parts[2])}',
        );
      }
    } else if (path.path == '/inventory') {
      if (!visibility.isVisible('inventory', ModuleSection.any)) {
        open(visibility.hasManifest ? '/unavailable' : '/more');
      } else {
        open(session.inventoryAvailable ? '/inventory' : '/more');
      }
    } else if (path.path == '/notifications') {
      open('/notifications');
    } else {
      final modKey = ModuleVisibility.moduleKeyForLocation(path);
      if (modKey != null && !visibility.isVisible(modKey, ModuleSection.any)) {
        open('/unavailable');
        return;
      }
      if (path.path.startsWith('/admin/') ||
          path.path == '/admin' ||
          path.path.startsWith('/settings') ||
          path.path.startsWith('/more/') ||
          path.path.startsWith('/ext/') ||
          path.path == '/leads' ||
          path.path == '/tasks' ||
          path.path == '/invoices') {
        open(path.toString());
      }
    }
  }

  Future<void> stop() async {
    listeningEpoch = null;
    _registeredToken = null;
    _pendingToken = null;
    final currentSubscriptions = [...subscriptions];
    subscriptions.clear();
    for (final subscription in currentSubscriptions) {
      await subscription.cancel();
    }
  }
}

String? pushCategory(String event) {
  if (event.contains('mention')) return 'Mentions';
  if (event.startsWith('ticket-')) return 'Tickets';
  if (event.contains('payment')) return 'Payments';
  if (event.startsWith('task-') || event.startsWith('portal-task-')) {
    return 'Tasks';
  }
  return null;
}

class PushPermissionScreen extends StatefulWidget {
  const PushPermissionScreen({
    required this.enable,
    required this.skip,
    this.loadChoices,
    this.saveChoices,
    super.key,
  });
  final Future<bool> Function() enable;
  final VoidCallback skip;
  final Future<Json> Function()? loadChoices;
  final Future<void> Function(Map<String, bool>)? saveChoices;

  @override
  State<PushPermissionScreen> createState() => _PushPermissionState();
}

class _PushPermissionState extends State<PushPermissionScreen> {
  bool busy = false;

  final categories = <String, bool>{
    'Payments': true,
    'Tasks': true,
    'Tickets': true,
    'Mentions': true,
  };
  final edited = <String, bool>{};

  @override
  void initState() {
    super.initState();
    unawaited(restoreChoices());
  }

  Future<void> restoreChoices() async {
    try {
      final events = await widget.loadChoices?.call();
      if (!mounted || events == null) return;
      final settings = <String, List<bool>>{};
      for (final entry in events.entries) {
        final category = pushCategory(entry.key);
        final value = entry.value['push'];
        if (category != null && value is bool) {
          settings.putIfAbsent(category, () => []).add(value);
        }
      }
      setState(() {
        for (final entry in settings.entries) {
          if (!edited.containsKey(entry.key)) {
            categories[entry.key] = entry.value.any((enabled) => enabled);
          }
        }
      });
    } catch (_) {
      // The permission prompt can still display while offline.
    }
  }

  Future<void> finish({required bool enable}) async {
    setState(() => busy = true);
    try {
      if (edited.isNotEmpty) await widget.saveChoices?.call(edited);
      final allowed = !enable || await widget.enable();
      if (!mounted) return;
      if (allowed) {
        widget.skip();
      } else {
        toast(context, tr('Notifications are off for this device.'));
      }
    } catch (_) {
      if (mounted) {
        toast(context, tr('Couldn’t save notification settings. Try again.'));
      }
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
              StatePanel(
                tr('Stay in the loop'),
                icon: Icons.notifications_active_outlined,
                message: tr(
                  'Get alerts for payments, assigned tasks, tickets and mentions.',
                ),
              ),
              Surface(
                child: Column(
                  children: [
                    for (final entry in categories.entries)
                      SwitchListTile(
                        title: Text(tr(entry.key)),
                        value: entry.value,
                        onChanged: busy
                            ? null
                            : (value) => setState(() {
                                categories[entry.key] = value;
                                edited[entry.key] = value;
                              }),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              GradientButton(
                tr('Allow notifications'),
                () => finish(enable: true),
                busy: busy,
              ),
              TextButton(
                onPressed: busy ? null : () => finish(enable: false),
                child: Text(tr('Not now')),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
