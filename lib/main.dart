import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'app/theme.dart';
import 'app/splash.dart';
import 'app/navigation.dart';
import 'app/auth.dart';
import 'app/workspace.dart';
import 'app/push.dart';
import 'core/session.dart';
import 'data/repository.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ProviderScope(child: MobileApp()));
}

CustomTransitionPage<void> _workspacePage(GoRouterState state, Widget child) =>
    CustomTransitionPage<void>(
      key: state.pageKey,
      child: child,
      transitionDuration: const Duration(milliseconds: 250),
      reverseTransitionDuration: const Duration(milliseconds: 250),
      transitionsBuilder: (context, animation, secondaryAnimation, child) {
        if (MediaQuery.disableAnimationsOf(context)) return child;
        final progress = animation.drive(
          CurveTween(curve: Curves.easeOutCubic),
        );
        return FadeTransition(
          opacity: progress,
          child: SlideTransition(
            position: progress.drive(
              Tween(begin: const Offset(0, .025), end: Offset.zero),
            ),
            child: child,
          ),
        );
      },
    );

class MobileApp extends ConsumerStatefulWidget {
  const MobileApp({super.key});
  @override
  ConsumerState<MobileApp> createState() => _MobileAppState();
}

class _MobileAppState extends ConsumerState<MobileApp> {
  late final Session session = ref.read(mobileSessionProvider);
  final messengerKey = GlobalKey<ScaffoldMessengerState>();
  late final AppLifecycleListener lifecycle;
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

  String? startupDestination;
  late final GoRouter router = GoRouter(
    refreshListenable: session,
    redirect: (c, state) {
      if (session.startupVisible && state.uri.path != '/splash') {
        if (!['/', '/auth', '/push'].contains(state.uri.path)) {
          startupDestination = state.uri.toString();
        }
        return '/splash';
      }
      if (state.uri.path == '/splash' && !session.startupVisible) {
        if (session.stage != Stage.ready) return '/auth';
        final destination = startupDestination;
        startupDestination = null;
        return destination ?? '/';
      }
      if (session.stage != Stage.ready) {
        return state.uri.path == '/auth' ? null : '/auth';
      }
      if (state.uri.path == '/inventory' && !session.inventoryAvailable) {
        return '/more';
      }
      if (state.uri.path.startsWith('/resources/inventory/')) {
        return session.inventoryAvailable ? '/inventory' : '/more';
      }
      if (session.askPush && session.feature('push') && push.supported) {
        return state.uri.path == '/push' ? null : '/push';
      }
      if (state.uri.path == '/auth' || state.uri.path == '/push') return '/';
      return null;
    },
    routes: [
      GoRoute(
        path: '/splash',
        pageBuilder: (c, s) => _workspacePage(s, StartupSplash(session)),
      ),
      GoRoute(
        path: '/auth',
        pageBuilder: (c, s) => _workspacePage(s, AuthScreen(session)),
      ),
      GoRoute(
        path: '/push',
        pageBuilder: (c, s) => _workspacePage(
          s,
          PushPermissionScreen(
            enable: push.enable,
            skip: push.dismissPrompt,
            loadChoices: push.choices,
            saveChoices: push.saveChoices,
          ),
        ),
      ),
      StatefulShellRoute(
        pageBuilder: (context, state, shell) => SoftPushRoute(
          key: state.pageKey,
          child: WorkspaceShell(session: session, shell: shell),
        ),
        navigatorContainerBuilder: (context, shell, children) =>
            FadeThroughTabs(index: shell.currentIndex, children: children),
        branches: [
          for (final tab in workspaceTabs)
            StatefulShellBranch(
              routes: [
                GoRoute(
                  path: tab.$1,
                  pageBuilder: (context, state) => NoTransitionPage<void>(
                    key: state.pageKey,
                    child: Workspace(
                      session: session,
                      section: tab.$1 == '/' ? null : tab.$1.substring(1),
                      inTab: true,
                    ),
                  ),
                ),
              ],
            ),
        ],
      ),
      GoRoute(
        path: '/resources/:resource/:id',
        pageBuilder: (c, s) => SoftPushRoute(
          key: s.pageKey,
          child: EdgeBack(
            child: Workspace(
              session: session,
              section: s.pathParameters['resource'],
              record: s.pathParameters['id'],
            ),
          ),
        ),
      ),
      GoRoute(
        path: '/report/:id',
        pageBuilder: (c, s) => SoftPushRoute(
          key: s.pageKey,
          child: EdgeBack(
            child: Workspace(
              session: session,
              section: 'report',
              record: s.pathParameters['id'],
            ),
          ),
        ),
      ),
      GoRoute(
        path: '/:section',
        pageBuilder: (c, s) => SoftPushRoute(
          key: s.pageKey,
          child: EdgeBack(
            child: Workspace(
              session: session,
              section: s.pathParameters['section'],
            ),
          ),
        ),
      ),
    ],
  );
  @override
  void initState() {
    super.initState();
    session.addListener(sessionChanged);
    lifecycle = AppLifecycleListener(
      onResume: () {
        sessionChanged();
        unawaited(session.refreshInventoryAvailability());
      },
    );
    session.restore();
  }

  @override
  void dispose() {
    lifecycle.dispose();
    session.removeListener(sessionChanged);
    unawaited(push.stop());
    router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext c) => ListenableBuilder(
    listenable: session,
    builder: (c, _) {
      final seed = accentOf(
        session.accentOverride ??
            session.brand['accent'] ??
            const String.fromEnvironment('ACCENT_COLOR'),
      );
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
