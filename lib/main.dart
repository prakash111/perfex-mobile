import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'app/theme.dart';
import 'app/auth.dart';
import 'app/workspace.dart';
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
  late final router = GoRouter(
    refreshListenable: session,
    redirect: (c, state) {
      if (session.stage != Stage.ready) {
        return state.uri.path == '/auth' ? null : '/auth';
      }
      if (state.uri.path == '/auth') return '/';
      return null;
    },
    routes: [
      GoRoute(path: '/auth', builder: (c, s) => AuthScreen(session)),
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
    session.restore();
  }

  @override
  void dispose() {
    router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext c) => ListenableBuilder(
    listenable: session,
    builder: (c, _) {
      final seed = accentOf(session.brand['accent']);
      return MaterialApp.router(
        title: session.name,
        theme: appTheme(seed, Brightness.light),
        darkTheme: appTheme(seed, Brightness.dark),
        routerConfig: router,
      );
    },
  );
}
