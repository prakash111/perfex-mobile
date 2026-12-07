import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:perfex_mobile/app/dashboard.dart';
import 'package:perfex_mobile/app/navigation.dart';
import 'package:perfex_mobile/app/theme.dart';
import 'package:perfex_mobile/app/workspace.dart';
import 'package:perfex_mobile/core/session.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final font = FontLoader('Inter')
      ..addFont(rootBundle.load('assets/fonts/Inter.ttf'));
    final headings = FontLoader('Space Grotesk')
      ..addFont(rootBundle.load('assets/fonts/SpaceGrotesk.ttf'));
    final icons = FontLoader('MaterialIcons')
      ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    await Future.wait([font.load(), headings.load(), icons.load()]);
  });

  group('Docked bottom navigation', () {
    test('theme tokens distinguish dock from surface in dark and light', () {
      final dark = appTheme(zoomViolet, Brightness.dark);
      final light = appTheme(zoomViolet, Brightness.light);
      final darkPalette = dark.extension<AppColors>()!;
      final lightPalette = light.extension<AppColors>()!;

      expect(darkPalette.dock, const Color(0xFF1D2548));
      expect(dark.colorScheme.surface, const Color(0xFF141A33));
      expect(darkPalette.dockBorder, const Color(0xFF323C70));
      expect(darkPalette.navMuted, const Color(0xFFB0B7D6));

      expect(lightPalette.dock, const Color(0xFFFFFFFF));
      expect(lightPalette.dockBorder, const Color(0xFFCFC8F2));
      expect(lightPalette.navMuted, const Color(0xFF555C80));
    });

    test('workspaceTabIndex maps More sub-screens to More tab', () {
      expect(workspaceTabIndex(null), 0);
      expect(workspaceTabIndex('dashboard'), 0);
      expect(workspaceTabIndex('leads'), 1);
      expect(workspaceTabIndex('tasks'), 2);
      expect(workspaceTabIndex('invoices'), 3);
      expect(workspaceTabIndex('more'), 4);
      expect(workspaceTabIndex('deals'), 4);
      expect(workspaceTabIndex('settings'), 4);
      expect(workspaceTabIndex('reports'), 4);
    });

    testWidgets(
      'dark 360dp shows selected capsule, labels, coral badge, and semantics',
      (tester) async {
        final haptics = <String>[];
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (call) async {
            if (call.method == 'HapticFeedback.vibrate') {
              haptics.add(call.arguments?.toString() ?? '');
            }
            return null;
          },
        );
        addTearDown(
          () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            SystemChannels.platform,
            null,
          ),
        );

        int? tapped;
        await _pumpPhone(
          tester,
          size: const Size(360, 780),
          brightness: Brightness.dark,
          child: Scaffold(
            body: Stack(
              fit: StackFit.expand,
              children: [
                const Center(child: Text('Tab canvas')),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: DockedWorkspaceNav(
                    selected: 1,
                    taskCount: 4,
                    onTap: (index) => tapped = index,
                  ),
                ),
              ],
            ),
          ),
        );

        for (final label in ['Home', 'Leads', 'Tasks', 'Invoices', 'More']) {
          expect(find.text(label), findsOneWidget);
          expect(tester.getSize(find.text(label)).width, greaterThan(0));
        }
        expect(find.text('4'), findsOneWidget);

        // Capsule 60x32 and touch targets >= 56px tall.
        final capsule = find.byWidgetPredicate(
          (w) =>
              w is SizedBox &&
              w.width == 60 &&
              w.height == 32 &&
              w.child is Stack,
        );
        expect(capsule, findsNWidgets(5));
        expect(
          tester.getSize(find.byType(DockedWorkspaceNav)).height,
          greaterThanOrEqualTo(dockedNavHeight),
        );
        for (final label in ['Home', 'Leads', 'Tasks', 'Invoices', 'More']) {
          final ink = find.ancestor(
            of: find.text(label),
            matching: find.byType(InkWell),
          );
          expect(tester.getSize(ink).height, greaterThanOrEqualTo(56));
        }

        await tester.tap(find.text('Tasks'));
        await tester.pump();
        expect(tapped, 2);
        expect(haptics, contains('HapticFeedbackType.selectionClick'));

        await expectLater(
          find.byType(Scaffold),
          matchesGoldenFile('goldens/docked-nav-dark-360.png'),
        );
      },
    );

    testWidgets(
      'light 412dp caps badge at 9+, hides at 0, respects keyboard & reduced motion',
      (tester) async {
        await _pumpPhone(
          tester,
          size: const Size(412, 860),
          brightness: Brightness.light,
          disableAnimations: true,
          child: Scaffold(
            body: Stack(
              fit: StackFit.expand,
              children: [
                const Center(child: Text('Light canvas')),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: DockedWorkspaceNav(
                    selected: 4,
                    taskCount: 15,
                    onTap: (_) {},
                  ),
                ),
              ],
            ),
          ),
        );

        expect(find.text('9+'), findsOneWidget);
        final scales = tester.widgetList<AnimatedScale>(
          find.byType(AnimatedScale),
        );
        expect(scales.every((s) => s.duration == Duration.zero), isTrue);

        await expectLater(
          find.byType(Scaffold),
          matchesGoldenFile('goldens/docked-nav-light-412.png'),
        );

        // Badge hidden at 0.
        await _pumpPhone(
          tester,
          size: const Size(412, 860),
          brightness: Brightness.light,
          child: Scaffold(
            bottomNavigationBar: DockedWorkspaceNav(
              selected: 0,
              taskCount: 0,
              onTap: (_) {},
            ),
            body: const SizedBox.shrink(),
          ),
        );
        expect(find.text('0'), findsNothing);
        expect(find.text('9+'), findsNothing);

        // Hidden when keyboard is open (viewInsets.bottom > 0).
        await _pumpPhone(
          tester,
          size: const Size(412, 860),
          brightness: Brightness.light,
          viewInsets: const EdgeInsets.only(bottom: 300),
          child: Stack(
            fit: StackFit.expand,
            children: [
              const Scaffold(body: SizedBox.shrink()),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: DockedWorkspaceNav(
                  selected: 0,
                  taskCount: 3,
                  onTap: (_) {},
                ),
              ),
            ],
          ),
        );
        expect(find.text('Home'), findsNothing);
        expect(find.text('More'), findsNothing);
      },
    );

    testWidgets(
      'More stays active on /more/:section sub-screens inside StatefulShellRoute',
      (tester) async {
        final session = _PolishSession();
        final router = GoRouter(
          initialLocation: '/more',
          routes: [
            StatefulShellRoute(
              builder: (context, state, shell) =>
                  WorkspaceShell(session: session, shell: shell),
              navigatorContainerBuilder: (context, shell, children) =>
                  FadeThroughTabs(
                    index: shell.currentIndex,
                    children: children,
                  ),
              branches: [
                for (final tab in workspaceTabs)
                  StatefulShellBranch(
                    routes: [
                      GoRoute(
                        path: tab.$1,
                        builder: (context, state) => Workspace(
                          session: session,
                          section: tab.$1 == '/' ? null : tab.$1.substring(1),
                          inTab: true,
                        ),
                        routes: [
                          if (tab.$1 == '/more')
                            GoRoute(
                              path: ':section',
                              builder: (context, state) => Workspace(
                                session: session,
                                section: state.pathParameters['section'],
                                inTab: true,
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
              ],
            ),
          ],
        );
        addTearDown(router.dispose);

        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(360, 780);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          MaterialApp.router(
            theme: appTheme(zoomViolet, Brightness.dark),
            routerConfig: router,
          ),
        );
        await tester.pump(const Duration(milliseconds: 250));
        await tester.pump(const Duration(milliseconds: 550));

        var nav = tester.widget<DockedWorkspaceNav>(
          find.byType(DockedWorkspaceNav),
        );
        expect(nav.selected, 4);

        await tester.tap(find.text('Deals'));
        await tester.pumpAndSettle();

        final dealFinder = find.text('Acme Enterprise Deal');
        expect(dealFinder, findsOneWidget);
        expect(
          GoRouterState.of(tester.element(dealFinder)).uri.path,
          '/more/deals',
        );

        nav = tester.widget<DockedWorkspaceNav>(
          find.byType(DockedWorkspaceNav),
        );
        expect(nav.selected, 4);
      },
    );

    testWidgets(
      'long scroll view leaves bottom clearance above the docked bar',
      (tester) async {
        final session = _PolishSession();
        String? navigated;
        final router = GoRouter(
          initialLocation: '/more',
          routes: [
            GoRoute(
              path: '/more',
              builder: (context, state) => Scaffold(
                body: Stack(
                  fit: StackFit.expand,
                  children: [
                    Workspace(session: session, section: 'more', inTab: true),
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: DockedWorkspaceNav(
                        selected: 4,
                        taskCount: 2,
                        onTap: (_) {},
                      ),
                    ),
                  ],
                ),
              ),
              routes: [
                GoRoute(
                  path: ':section',
                  builder: (context, state) {
                    navigated = state.pathParameters['section'];
                    return const Scaffold(body: Text('Opened sub-section'));
                  },
                ),
              ],
            ),
          ],
        );
        addTearDown(router.dispose);

        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(360, 780);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          MaterialApp.router(
            theme: appTheme(zoomViolet, Brightness.dark),
            routerConfig: router,
          ),
        );
        await tester.pump(const Duration(milliseconds: 250));
        await tester.pump(const Duration(milliseconds: 550));

        final scrollable = find.byType(ListView);
        await tester.drag(scrollable, const Offset(0, -1200));
        await tester.pumpAndSettle();

        final barTop = tester.getTopLeft(find.byType(DockedWorkspaceNav)).dy;
        final lastTile = find.text('Knowledge');
        expect(lastTile, findsOneWidget);
        final lastBottom = tester.getBottomLeft(lastTile).dy;
        // Last item must sit at least 16px clear above the docked bar.
        expect(lastBottom, lessThanOrEqualTo(barTop - 16));

        await tester.tap(lastTile);
        await tester.pumpAndSettle();
        expect(navigated, 'knowledge');
      },
    );
  });

  group('Dashboard layout polish on 360x780', () {
    testWidgets(
      'dark 360x780 loaded shows synced definitions, Updated in top bar, Today and first Insight without scrolling',
      (tester) async {
        var period = 'month';
        late StateSetter refresh;

        await _pumpPhone(
          tester,
          size: const Size(360, 780),
          brightness: Brightness.dark,
          child: StatefulBuilder(
            builder: (context, setState) {
              refresh = setState;
              return Scaffold(
                body: Stack(
                  fit: StackFit.expand,
                  children: [
                    DashboardContent(
                      staff: 'Aman Kumar',
                      hour: 10,
                      currency: 'INR',
                      period: period,
                      updated: true,
                      onPeriod: (next) => refresh(() => period = next),
                      onReport: (_) {},
                      onTask: (_) {},
                      onRefresh: () async {},
                      actions: {
                        'Lead': () {},
                        'Invoice': () {},
                        'Task': () {},
                        'Expense': () {},
                      },
                      onSearch: () {},
                      onNotifications: () {},
                      data: const {
                        'available': true,
                        'currency': 'INR',
                        'report_id': 1,
                        'invoice_count': 4,
                        'revenue': 4200,
                        'change_percent': 20,
                        'kpis': {
                          'billed': 6900,
                          'paid': 4200,
                          'outstanding': 2700,
                          'overdue': 900,
                        },
                        'points': [
                          {'value': 1200},
                          {'value': 2100},
                          {'value': 1800},
                          {'value': 4200},
                        ],
                      },
                      agenda: const {
                        'items': [
                          {
                            'id': 1,
                            'title': 'Follow up Acme quote',
                            'resource': 'tasks',
                            'tag': 'Task',
                            'time': '11:30',
                          },
                        ],
                      },
                      insights: const {
                        'deals': {
                          'report_id': 2,
                          'groups': [
                            {'name': 'Proposal sent', 'count': 3},
                          ],
                        },
                        'tasks': {
                          'report_id': 3,
                          'groups': [
                            {'name': 'In progress', 'count': 4},
                          ],
                        },
                      },
                    ),
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: DockedWorkspaceNav(
                        selected: 0,
                        taskCount: 3,
                        onTap: (_) {},
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        );

        expect(tester.takeException(), isNull);
        expect(find.text('· Updated just now'), findsOneWidget);
        expect(find.text('Collected this month'), findsOneWidget);
        expect(find.text('Paid on billed'), findsOneWidget);
        expect(find.text('Total billed'), findsOneWidget);
        expect(find.text('₹4,200.00'), findsNWidgets(2));

        // Today and the first Insight card fit completely above the docked bar at 360x780.
        final barTop = tester.getTopLeft(find.byType(DockedWorkspaceNav)).dy;
        expect(
          tester.getBottomLeft(find.text('Follow up Acme quote')).dy,
          lessThan(barTop),
        );
        expect(
          tester.getBottomLeft(find.text('Open deals by stage')).dy,
          lessThan(barTop),
        );
        expect(
          tester.getBottomLeft(find.text('Proposal sent 3')).dy,
          lessThan(barTop),
        );

        await expectLater(
          find.byType(Scaffold),
          matchesGoldenFile('goldens/dashboard-polish-dark-360x780.png'),
        );

        // Period switch updates hero and KPI labels symmetrically.
        await tester.tap(find.text('Quarter'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 550));
        expect(find.text('Collected this quarter'), findsOneWidget);
        expect(find.text('Paid on billed'), findsOneWidget);
      },
    );

    testWidgets(
      'light 360x780 unpaid/empty state shows dotted baseline, No payments yet, and compact insight empty cards',
      (tester) async {
        await _pumpPhone(
          tester,
          size: const Size(360, 780),
          brightness: Brightness.light,
          child: Scaffold(
            body: Stack(
              fit: StackFit.expand,
              children: [
                DashboardContent(
                  staff: 'Aman Kumar',
                  hour: 15,
                  currency: 'INR',
                  period: 'month',
                  onReport: (_) {},
                  onTask: (_) {},
                  onAddDeal: () {},
                  onRefresh: () async {},
                  actions: {'Invoice': () {}, 'Task': () {}},
                  onSearch: () {},
                  onNotifications: () {},
                  data: const {
                    'available': true,
                    'currency': 'INR',
                    'report_id': 1,
                    'invoice_count': 2,
                    'revenue': 0,
                    'kpis': {'billed': 6900, 'paid': 0, 'outstanding': 6900},
                    'points': [
                      {'value': 0},
                      {'value': 0},
                    ],
                  },
                  agenda: const {
                    'items': <Json>[],
                    'sources': ['tasks', 'leads'],
                  },
                  insights: const {
                    'deals': {'groups': <Json>[]},
                    'tasks': {'groups': <Json>[]},
                  },
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: DockedWorkspaceNav(
                    selected: 0,
                    taskCount: 0,
                    onTap: (_) {},
                  ),
                ),
              ],
            ),
          ),
        );

        expect(tester.takeException(), isNull);
        expect(find.text('No payments yet'), findsOneWidget);
        expect(
          find.text('Collected this month · Total billed ₹6,900.00'),
          findsOneWidget,
        );
        expect(find.text('Paid on billed'), findsOneWidget);
        expect(find.text('No open deals'), findsOneWidget);
        expect(find.text('Add deal'), findsOneWidget);
        expect(find.text('No open tasks'), findsOneWidget);
        expect(find.text('Add task'), findsOneWidget);

        final barTop = tester.getTopLeft(find.byType(DockedWorkspaceNav)).dy;
        expect(
          tester.getBottomLeft(find.text('Add deal')).dy,
          lessThan(barTop),
        );

        await expectLater(
          find.byType(Scaffold),
          matchesGoldenFile('goldens/dashboard-polish-light-360x780.png'),
        );
      },
    );
  });
}

Future<void> _pumpPhone(
  WidgetTester tester, {
  required Size size,
  required Brightness brightness,
  required Widget child,
  bool disableAnimations = false,
  EdgeInsets viewInsets = EdgeInsets.zero,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      theme: appTheme(zoomViolet, brightness),
      home: Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            disableAnimations: disableAnimations,
            viewInsets: viewInsets,
          ),
          child: child,
        ),
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 150));
  await tester.pump(const Duration(milliseconds: 800));
}

class _PolishSession extends Session {
  _PolishSession() {
    stage = Stage.ready;
    server = 'https://crm.example.com';
    brand = {'name': 'Acme CRM'};
    bootstrap = {
      'menu': [
        for (final key in [
          'leads',
          'tasks',
          'invoices',
          'deals',
          'companies',
          'contacts',
          'projects',
          'tickets',
          'estimates',
          'proposals',
          'expenses',
          'knowledge',
        ])
          {'name': key, 'label': '${key[0].toUpperCase()}${key.substring(1)}'},
      ],
      'features': {'reports': true, 'calendar': true},
    };
  }

  @override
  Future<dynamic> call(
    String path, {
    String method = 'GET',
    Json? data,
    Json? query,
    bool auth = true,
    Options? options,
    CancelToken? cancelToken,
  }) async => switch (path) {
    'me' => {'id': 1, 'name': 'Aman Kumar'},
    'flutter/v1/dashboard' => {'task_attention_count': 2},
    'resources/deals' => {
      'data': [
        {'id': 10, 'name': 'Acme Enterprise Deal', 'stage': 'Proposal'},
      ],
      'last_page': 1,
    },
    _ => {'data': <Json>[], 'last_page': 1},
  };
}
