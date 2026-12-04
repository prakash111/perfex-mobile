import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'app/theme.dart';
import 'app/auth.dart';
import 'app/workspace.dart';
import 'app/push.dart';
import 'core/session.dart';
import 'data/repository.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ProviderScope(child: MobileApp()));
}

class MobileApp extends ConsumerStatefulWidget {
  const MobileApp({super.key});
  @override
  ConsumerState<MobileApp> createState() => _MobileAppState();
}

class _MobileAppState extends ConsumerState<MobileApp> {
  late final Session session = ref.read(mobileSessionProvider);
  final messengerKey = GlobalKey<ScaffoldMessengerState>();
  late final MobilePush push = MobilePush(
    session,
    open: (path) => router.push(path),
    foreground: (message) {
      final title = message.notification?.title ?? message.notification?.body;
      if (title != null) {
        messengerKey.currentState?.showSnackBar(
          SnackBar(
            content: Text(title),
            action: SnackBarAction(
              label: 'Open',
              onPressed: () => push.route(message),
            ),
          ),
        );
      }
    },
  );

  void sessionChanged() {
    if (session.stage == Stage.ready && session.feature('push')) {
      unawaited(push.restore().catchError((Object _) {}));
    } else {
      unawaited(push.stop());
    }
  }

  late final GoRouter router = GoRouter(
    refreshListenable: session,
    redirect: (c, state) {
      if (session.stage != Stage.ready) {
        return state.uri.path == '/auth' ? null : '/auth';
      }
      if (session.askPush && session.feature('push') && push.supported) {
        return state.uri.path == '/push' ? null : '/push';
      }
      if (state.uri.path == '/auth' || state.uri.path == '/push') return '/';
      return null;
    },
    routes: [
      GoRoute(path: '/auth', builder: (c, s) => AuthScreen(session)),
      GoRoute(
        path: '/push',
        builder: (c, s) => PushPermissionScreen(
          enable: push.enable,
          skip: session.dismissPushPrompt,
        ),
      ),
      GoRoute(
        path: '/',
        builder: (c, s) => Workspace(session: session),
      ),
      GoRoute(
        path: '/resources/:resource/:id',
        builder: (c, s) => Workspace(
          session: session,
          section: s.pathParameters['resource'],
          record: s.pathParameters['id'],
        ),
      ),
      GoRoute(
        path: '/report/:id',
        builder: (c, s) => Workspace(
          session: session,
          section: 'report',
          record: s.pathParameters['id'],
        ),
      ),
      GoRoute(
        path: '/:section',
        builder: (c, s) =>
            Workspace(session: session, section: s.pathParameters['section']),
      ),
    ],
  );
  @override
  void initState() {
    super.initState();
    session.addListener(sessionChanged);
    session.restore();
  }

  @override
  void dispose() {
    session.removeListener(sessionChanged);
    unawaited(push.stop());
    router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext c) => ListenableBuilder(
    listenable: session,
    builder: (c, _) {
      final seed = accentOf(session.accentOverride ?? session.brand['accent']);
      return MaterialApp.router(
        title: session.name,
        scaffoldMessengerKey: messengerKey,
        theme: appTheme(seed, Brightness.light),
        darkTheme: appTheme(seed, Brightness.dark),
        themeMode: switch (session.brightness) {
          Brightness.dark => ThemeMode.dark,
          Brightness.light => ThemeMode.light,
          null => ThemeMode.system,
        },
        routerConfig: router,
      );
    },
  );
}
