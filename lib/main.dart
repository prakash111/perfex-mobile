import 'dart:async';
import 'dart:developer' as developer;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'app/theme.dart';
import 'app/splash.dart';
import 'app/navigation.dart';
import 'app/auth.dart';
import 'app/quote_wizard_screen.dart';
import 'app/workspace.dart';
import 'app/push.dart';
import 'core/session.dart';
import 'core/bootstrap_navigation.dart';
import 'core/extension_registry.dart';
import 'core/navigation_diagnostics.dart';
import 'extensions/extensions_loader.dart';
import 'data/repository.dart';

void main() {
  runGuardedApp(() {
    runApp(const ProviderScope(child: MobileApp()));
  }, navigatorKey: rootNavigatorKey);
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

  int _lastSyncedEpoch = -1;

  Future<void> _syncExtensions() async {
    await registerAppExtensions(session: session);
  }

  void sessionChanged() {
    if (session.navigation.value.phase == BootstrapPhase.authenticated &&
        session.navigation.value.splashAnimationDone &&
        session.feature('push')) {
      unawaited(push.restore().catchError((Object _) {}));
    } else {
      unawaited(push.stop());
    }
    if (session.stage == Stage.ready && _lastSyncedEpoch != session.epoch) {
      _lastSyncedEpoch = session.epoch;
      unawaited(_syncExtensions());
    }
  }

  late final GoRouter router = GoRouter(
    navigatorKey: rootNavigatorKey,
    initialLocation: '/splash',
    observers: [appNavigationObserver],
    refreshListenable: session.navigation,
    redirect: (_, state) {
      final navState = session.navigation.value;
      final out = bootstrapRedirect(
        state.uri,
        navState,
        wizardActive: appNavigationObserver.hasActiveWizard,
        startPage: session.startPage,
      );
      appNavigationObserver.logRedirect(
        state.uri,
        out,
        'phase=${navState.phase.name},wizard=${appNavigationObserver.hasActiveWizard},push=${navState.pushPrompt}',
      );
      return out;
    },
    errorBuilder: (context, state) => _NavigationError(
      session: session,
      path: state.uri.toString(),
      errorType: state.error.runtimeType.toString(),
    ),
    routes: [
      GoRoute(
        path: '/splash',
        pageBuilder: (c, s) => _workspacePage(s, StartupSplash(session)),
      ),
      GoRoute(
        path: '/auth',
        pageBuilder: (c, s) => _workspacePage(
          s,
          AuthScreen(
            session,
            openForgotPassword: () =>
                c.push(s.uri.replace(path: '/forgot-password').toString()),
          ),
        ),
      ),
      GoRoute(
        path: '/server',
        pageBuilder: (c, s) => _workspacePage(s, AuthScreen(session)),
      ),
      GoRoute(
        path: '/forgot-password',
        pageBuilder: (c, s) => _workspacePage(
          s,
          AuthScreen(
            session,
            forgotPassword: true,
            closeForgotPassword: () {
              if (c.canPop()) {
                c.pop();
              } else {
                c.go(s.uri.replace(path: '/auth').toString());
              }
            },
          ),
        ),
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
                  routes: [
                    if (tab.$1 == '/more') ...[
                      GoRoute(
                        path: 'ext/:id',
                        pageBuilder: (c, s) => SoftPushRoute(
                          key: s.pageKey,
                          child: EdgeBack(
                            parentRoute: '/more',
                            child:
                                AppExtensionRegistry.instance
                                    .resolveExtensionRoute(
                                      c,
                                      session,
                                      s.uri.replace(
                                        path: '/ext/${s.pathParameters['id']}',
                                      ),
                                      s.pathParameters,
                                    ) ??
                                const Scaffold(body: SizedBox.shrink()),
                          ),
                        ),
                      ),
                      GoRoute(
                        path: 'ext/:id/:sub',
                        pageBuilder: (c, s) => SoftPushRoute(
                          key: s.pageKey,
                          child: EdgeBack(
                            parentRoute: '/more',
                            child:
                                AppExtensionRegistry.instance.resolveExtensionRoute(
                                  c,
                                  session,
                                  s.uri.replace(
                                    path:
                                        '/ext/${s.pathParameters['id']}/${s.pathParameters['sub']}',
                                  ),
                                  s.pathParameters,
                                ) ??
                                const Scaffold(body: SizedBox.shrink()),
                          ),
                        ),
                      ),
                      GoRoute(
                        path: 'report/:id',
                        pageBuilder: (c, s) => SoftPushRoute(
                          key: s.pageKey,
                          child: EdgeBack(
                            parentRoute: '/more/reports',
                            child: Workspace(
                              session: session,
                              section: 'report',
                              record: s.pathParameters['id'],
                              inTab: true,
                              parentRoute: '/more/reports',
                            ),
                          ),
                        ),
                      ),
                      GoRoute(
                        path: ':section',
                        pageBuilder: (c, s) => SoftPushRoute(
                          key: s.pageKey,
                          child: EdgeBack(
                            parentRoute: '/more',
                            child: Workspace(
                              session: session,
                              section: s.pathParameters['section'],
                              inTab: true,
                              parentRoute: '/more',
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
        ],
      ),
      GoRoute(
        path: '/resources/:resource/:id',
        pageBuilder: (c, s) {
          final res = s.pathParameters['resource'] ?? '';
          final fallback = const {'leads', 'tasks', 'invoices'}.contains(res)
              ? '/$res'
              : '/more/$res';
          return SoftPushRoute(
            key: s.pageKey,
            child: EdgeBack(
              parentRoute: fallback,
              child: Workspace(
                session: session,
                section: res,
                record: s.pathParameters['id'],
                parentRoute: fallback,
              ),
            ),
          );
        },
      ),
      GoRoute(
        path: '/report/:id',
        pageBuilder: (c, s) => SoftPushRoute(
          key: s.pageKey,
          child: EdgeBack(
            parentRoute: '/more/reports',
            child: Workspace(
              session: session,
              section: 'report',
              record: s.pathParameters['id'],
              parentRoute: '/more/reports',
            ),
          ),
        ),
      ),
      GoRoute(
        path: '/ext/:id',
        pageBuilder: (c, s) => SoftPushRoute(
          key: s.pageKey,
          child: EdgeBack(
            parentRoute: '/more',
            child:
                AppExtensionRegistry.instance.resolveExtensionRoute(
                  c,
                  session,
                  s.uri,
                  s.pathParameters,
                ) ??
                const Scaffold(body: SizedBox.shrink()),
          ),
        ),
      ),
      GoRoute(
        path: '/ext/:id/:sub',
        pageBuilder: (c, s) => SoftPushRoute(
          key: s.pageKey,
          child: EdgeBack(
            parentRoute: '/more',
            child:
                AppExtensionRegistry.instance.resolveExtensionRoute(
                  c,
                  session,
                  s.uri,
                  s.pathParameters,
                ) ??
                const Scaffold(body: SizedBox.shrink()),
          ),
        ),
      ),
      ...AppExtensionRegistry.instance.routes(
        session,
        (s, child) => SoftPushRoute(
          key: s.pageKey,
          child: EdgeBack(parentRoute: '/more', child: child),
        ),
      ),
      GoRoute(
        path: '/wizard/quote',
        pageBuilder: (c, s) => SoftPushRoute(
          key: s.pageKey,
          child: QuoteWizardScreen(
            session: session,
            initialType: s.uri.queryParameters['type'] ?? 'quote',
          ),
        ),
      ),
      GoRoute(
        path: '/:section',
        pageBuilder: (c, s) {
          final sec = s.pathParameters['section'] ?? '';
          final fallback = (sec == 'search' || sec == 'notifications')
              ? '/'
              : '/more';
          return SoftPushRoute(
            key: s.pageKey,
            child: EdgeBack(
              parentRoute: fallback,
              child: Workspace(
                session: session,
                section: sec,
                parentRoute: fallback,
              ),
            ),
          );
        },
      ),
    ],
  );
  @override
  void initState() {
    super.initState();
    session.addListener(sessionChanged);
    unawaited(registerAppExtensions());
    lifecycle = AppLifecycleListener(
      onResume: () {
        sessionChanged();
        unawaited(session.refreshInventoryAvailability());
      },
    );
    unawaited(session.restore());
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

class _NavigationError extends StatefulWidget {
  const _NavigationError({
    required this.session,
    required this.path,
    required this.errorType,
  });
  final Session session;
  final String path, errorType;

  @override
  State<_NavigationError> createState() => _NavigationErrorState();
}

class _NavigationErrorState extends State<_NavigationError> {
  @override
  void initState() {
    super.initState();
    // Only log the error type. URLs and redirect parameters can contain data.
    developer.log(
      'Workspace navigation failed: ${widget.errorType}',
      name: 'crm.navigation',
      level: 1000,
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.session.navigation.value;
    final signedIn = state.phase == BootstrapPhase.authenticated;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              spacing: 12,
              children: [
                Icon(
                  Icons.link_off,
                  color: Theme.of(context).colorScheme.primary,
                ),
                Text(
                  'Could not open this page',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const Text(
                  'Try the link again or return to your workspace.',
                  textAlign: TextAlign.center,
                ),
                FilledButton(
                  onPressed: () => context.go(widget.path),
                  child: const Text('Retry'),
                ),
                TextButton(
                  onPressed: () => context.go(signedIn ? '/' : '/auth'),
                  child: Text(signedIn ? 'Go to home' : 'Go to sign in'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
