import 'package:dio/dio.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:perfex_mobile/app/dashboard.dart';
import 'package:perfex_mobile/app/draft_recovery.dart';
import 'package:perfex_mobile/app/navigation.dart';
import 'package:perfex_mobile/app/push.dart';
import 'package:perfex_mobile/app/theme.dart';
import 'package:perfex_mobile/app/workspace.dart';
import 'package:perfex_mobile/app/workspace_tools.dart';
import 'package:perfex_mobile/core/bootstrap_navigation.dart';
import 'package:perfex_mobile/core/module_visibility.dart';
import 'package:perfex_mobile/core/session.dart';
import 'package:perfex_mobile/data/cache.dart';
import 'package:perfex_mobile/data/repository.dart';
import 'package:perfex_mobile/extensions/ai_assistant/ai_assistant_screen.dart';
import 'package:perfex_mobile/extensions/ai_assistant/ai_history_screen.dart';
import 'package:perfex_mobile/extensions/mobile_parity/mobile_parity_client.dart';
import 'package:perfex_mobile/extensions/mobile_parity/more_and_search_screens.dart';
import 'package:perfex_mobile/main.dart';
import 'package:perfex_mobile/shared/module_unavailable_screen.dart';

class _MemCache implements DeviceCache {
  final Map<String, Object?> data = {};

  @override
  Future<void> clear() async => data.clear();

  @override
  Future<void> put(String key, Object? value) async => data[key] = value;

  @override
  Future<Object?> read(String key) async => data[key];
}

class _VisibilitySession extends Session {
  _VisibilitySession(
    this.memCache, {
    required this.navPayload,
    required this.bootstrapPayload,
  }) : super(openCache: (_) async => memCache) {
    cache = memCache;
    server = 'https://workspace.example';
    stage = Stage.ready;
    startupDone = true;
    bootstrap = bootstrapPayload;
    finishStartup();
    updateNavManifest(navPayload);
  }

  final _MemCache memCache;
  Json navPayload;
  Json bootstrapPayload;

  @override
  Future<void> restore() async {}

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
    if (path == 'mobile/nav') return navPayload;
    if (path == 'flutter/v1/bootstrap') return bootstrapPayload;
    if (path == 'flutter/v1/mobile/config') return {'app_name': 'Workspace'};
    if (path == 'flutter/v1/dashboard') {
      final sec = query?['section']?.toString();
      if (sec == 'revenue') {
        return {'available': false, 'reason': 'module_hidden_in_mobile'};
      }
      if (sec == 'agenda') {
        return {'items': const [], 'sources': const [], 'unread_count': 0};
      }
      if (sec == 'insights') {
        return const <String, dynamic>{};
      }
    }
    return {'data': const <Object>[]};
  }

  @override
  Future<dynamic> callBackground(
    String path, {
    String method = 'GET',
    Json? data,
    Json? query,
    bool auth = true,
    Options? options,
    CancelToken? cancelToken,
  }) => call(path, method: method, data: data, query: query, auth: auth);
}

Map<String, dynamic> _moduleEntry(
  String key,
  String label, {
  bool enabled = true,
  bool locked = false,
  String group = 'operations',
  String groupLabel = 'Tools & Administration',
  Map<String, bool>? sections,
  bool viewAny = true,
  bool create = true,
}) {
  final resolvedSections =
      sections ??
      {
        'bottomBar': enabled,
        'more': enabled,
        'dashboard': enabled,
        'quickCreate': enabled,
        'search': enabled,
        'relatedTabs': enabled,
        'notifications': enabled,
        'ai': enabled,
      };
  return {
    'key': key,
    'label': label,
    'icon': key == 'leads'
        ? 'funnel'
        : key == 'tasks'
        ? 'check-circle'
        : key == 'invoices'
        ? 'document-currency-dollar'
        : key == 'deals'
        ? 'briefcase'
        : 'squares-2x2',
    'route_key': key,
    'order': 0,
    'enabled': enabled,
    'locked': locked,
    'status': !enabled
        ? 'hidden'
        : resolvedSections.values.contains(false)
        ? 'customised'
        : 'everywhere',
    'group': group,
    'group_label': groupLabel,
    'sections': resolvedSections,
    'permissions': {
      'view_any': viewAny,
      'create': create,
      'update': true,
      'delete': false,
    },
    'dependencies': {
      'requires': const [],
      'dependents': const [],
      'impacts': const [],
    },
    'supports_bottom_bar': !locked && key != 'dashboard_widgets',
  };
}

Map<String, dynamic> _allHiddenManifest() => {
  'version': 'v-all-hidden',
  'modules': [
    _moduleEntry('home', 'Home', locked: true),
    _moduleEntry('more', 'More', locked: true),
    _moduleEntry('profile', 'Profile', locked: true),
    _moduleEntry('notifications', 'Notifications', locked: true),
    _moduleEntry('leads', 'Leads', enabled: false),
    _moduleEntry('tasks', 'Tasks', enabled: false),
    _moduleEntry('invoices', 'Invoices', enabled: false),
    _moduleEntry('payments', 'Payments', enabled: false),
    _moduleEntry('deals', 'Deals', enabled: false),
    _moduleEntry('contacts', 'Contacts', enabled: false),
    _moduleEntry('companies', 'Companies', enabled: false),
    _moduleEntry('ai_assistant', 'AI Assistant', enabled: false),
    _moduleEntry('reports', 'Reports', enabled: false),
    _moduleEntry('dashboard_widgets', 'Dashboard widgets', enabled: false),
  ],
  'bottom_bar': const [],
  'items': const [],
  'groups': const [],
  'quick_create': const [],
  'settings_sections': const [],
  'settings_pages': const [],
};

Future<void> _pumpFramed(
  WidgetTester tester, {
  required Brightness brightness,
  required Widget child,
  Size size = const Size(390, 844),
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: appTheme(zoomViolet, brightness),
      home: child,
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 250));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('profile, notifications and More honor the configurable manifest', () {
    final visibility = ModuleVisibility.fromSessionData(
      bootstrap: {
        'modules': [
          _moduleEntry('home', 'Home', locked: true),
          _moduleEntry('profile', 'Profile & Preferences', enabled: false),
          _moduleEntry('notifications', 'Notifications', enabled: false),
          _moduleEntry('more', 'More', enabled: false),
          _moduleEntry('deals', 'Deals'),
        ],
      },
    );
    for (final (path, key) in [
      ('/ext/parity/profile', 'profile'),
      ('/more/ext/parity/profile', 'profile'),
      ('/settings/profile', 'profile'),
      ('/notifications', 'notifications'),
      ('/notification-preferences', 'notifications'),
      ('/more', 'more'),
    ]) {
      expect(ModuleVisibility.moduleKeyForLocation(Uri.parse(path)), key);
      expect(visibility.isVisible(key), isFalse);
    }
    expect(visibility.isVisible('home'), isTrue);
    expect(
      ModuleVisibility.moduleKeyForLocation(Uri.parse('/more/deals')),
      'deals',
    );
    expect(visibility.isVisible('deals'), isTrue);
  });

  setUpAll(() async {
    final font = FontLoader('Inter')
      ..addFont(rootBundle.load('assets/fonts/Inter.ttf'));
    final headings = FontLoader('Space Grotesk')
      ..addFont(rootBundle.load('assets/fonts/SpaceGrotesk.ttf'));
    final icons = FontLoader('MaterialIcons')
      ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    await Future.wait([font.load(), headings.load(), icons.load()]);
  });

  group('ModuleVisibility & Manifest Gating', () {
    test('each of the 8 section toggles hides only that section', () {
      for (final targetSection in ModuleSection.values) {
        if (targetSection == ModuleSection.any) continue;
        final sections = {
          for (final s in ModuleSection.values)
            if (s != ModuleSection.any) s.name: s != targetSection,
        };
        final vis = ModuleVisibility.fromSessionData(
          bootstrap: {
            'modules': [_moduleEntry('leads', 'Leads', sections: sections)],
            'bottom_bar': const [],
          },
        );
        expect(
          vis.isVisible('leads', targetSection),
          isFalse,
          reason: '${targetSection.name} should be hidden',
        );
        for (final other in ModuleSection.values) {
          if (other == ModuleSection.any || other == targetSection) continue;
          expect(
            vis.isVisible('leads', other),
            isTrue,
            reason:
                '${other.name} should stay visible when only ${targetSection.name} is hidden',
          );
        }
        expect(vis.isVisible('leads', ModuleSection.any), isTrue);
      }
    });

    test(
      'bottom bar refills automatically when a pinned module is disabled',
      () {
        final manifest = {
          'modules': [
            _moduleEntry('home', 'Home', locked: true),
            _moduleEntry('more', 'More', locked: true),
            _moduleEntry('leads', 'Leads', enabled: true),
            _moduleEntry('tasks', 'Tasks', enabled: true),
            _moduleEntry('invoices', 'Invoices', enabled: false),
            _moduleEntry('deals', 'Deals', enabled: true),
          ],
          'bottom_bar': [
            _moduleEntry('leads', 'Leads', enabled: true),
            _moduleEntry('tasks', 'Tasks', enabled: true),
            _moduleEntry('deals', 'Deals', enabled: true),
          ],
        };

        final vis = ModuleVisibility.fromSessionData(
          bootstrap: manifest,
          navManifest: manifest,
        );
        expect(vis.bottomBarModules().map((m) => m.key).toList(), [
          'leads',
          'tasks',
          'deals',
        ]);
        expect(vis.isVisible('invoices', ModuleSection.any), isFalse);
        expect(vis.isVisible('more', ModuleSection.any), isTrue);
      },
    );

    test(
      'deep links and push routes to hidden modules redirect to /unavailable',
      () {
        final vis = ModuleVisibility.fromSessionData(
          bootstrap: _allHiddenManifest(),
          navManifest: _allHiddenManifest(),
        );
        const authState = (
          phase: BootstrapPhase.authenticated,
          splashAnimationDone: true,
          inventoryAvailable: false,
          pushPrompt: false,
        );

        for (final uri in [
          '/leads',
          '/invoices',
          '/resources/invoices/12',
          '/more/deals',
          '/ext/parity/payments',
          '/ext/ai',
          '/inventory',
        ]) {
          expect(
            bootstrapRedirect(Uri.parse(uri), authState, visibility: vis),
            '/unavailable',
            reason: '$uri should resolve to /unavailable when module is hidden',
          );
        }

        final session = Session()
          ..bootstrap = {
            'menu': const <Object>[],
            'features': const <String, bool>{},
          }
          ..updateNavManifest(_allHiddenManifest());
        final opened = <String>[];
        final push = MobilePush(session, open: opened.add, foreground: (_) {});
        push.route(
          const RemoteMessage(data: {'deeplink': '/resources/leads/42'}),
        );
        expect(opened, ['/unavailable']);
      },
    );

    testWidgets(
      'all optional modules hidden: shows Home + More nav and welcome card (light & dark goldens)',
      (tester) async {
        final vis = ModuleVisibility.fromSessionData(
          bootstrap: _allHiddenManifest(),
          navManifest: _allHiddenManifest(),
        );

        Future<void> pumpCase(Brightness brightness) => _pumpFramed(
          tester,
          brightness: brightness,
          child: Scaffold(
            body: DashboardContent(
              data: const {'available': false},
              staff: 'Alex',
              hour: 9,
              onReport: (_) {},
              onTask: (_) {},
              onRefresh: () async {},
              moduleVisibility: vis,
              actions: {
                'Lead': () {},
                'Quote': () {},
                'Invoice': () {},
                'Task': () {},
                'Expense': () {},
              },
              onAddDeal: () {},
            ),
            bottomNavigationBar: DockedWorkspaceNav(
              selected: 0,
              taskCount: 3,
              onTap: (_) {},
              tabs: const [
                (
                  key: 'home',
                  route: '/',
                  label: 'Home',
                  icon: Icons.home_outlined,
                ),
                (
                  key: 'more',
                  route: '/more',
                  label: 'More',
                  icon: Icons.grid_view_rounded,
                ),
              ],
            ),
          ),
        );

        await pumpCase(Brightness.light);
        expect(find.text('Home'), findsOneWidget);
        expect(find.text('More'), findsOneWidget);
        expect(find.text('Leads'), findsNothing);
        expect(find.text('Tasks'), findsNothing);
        expect(find.text('Invoices'), findsNothing);
        expect(find.text('Quick actions'), findsNothing);
        expect(
          find.text('Invoice revenue is unavailable for this account.'),
          findsNothing,
        );
        expect(find.text('Access restricted'), findsNothing);
        expect(find.text('Welcome to Alex'), findsOneWidget);
        expect(find.text('Open More'), findsOneWidget);
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('goldens/visibility-all-hidden-light.png'),
        );

        await pumpCase(Brightness.dark);
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('goldens/visibility-all-hidden-dark.png'),
        );
      },
    );

    testWidgets(
      'hiding invoices shows neutral overview, hides invoice quick action, and Workspace renders unavailable vs permission-denied Access restricted',
      (tester) async {
        final manifest = {
          'version': 'v-no-inv',
          'modules': [
            _moduleEntry('home', 'Home', locked: true),
            _moduleEntry('more', 'More', locked: true),
            _moduleEntry('profile', 'Profile', locked: true),
            _moduleEntry('notifications', 'Notifications', locked: true),
            _moduleEntry(
              'dashboard_widgets',
              'Dashboard widgets',
              enabled: true,
            ),
            _moduleEntry('leads', 'Leads', enabled: true),
            _moduleEntry('tasks', 'Tasks', enabled: true),
            _moduleEntry('deals', 'Deals', enabled: true),
            _moduleEntry('invoices', 'Invoices', enabled: false),
            _moduleEntry('payments', 'Payments', enabled: false),
          ],
          'bottom_bar': [
            _moduleEntry('leads', 'Leads', enabled: true),
            _moduleEntry('tasks', 'Tasks', enabled: true),
            _moduleEntry('deals', 'Deals', enabled: true),
          ],
          'items': [
            _moduleEntry('leads', 'Leads', enabled: true, group: 'operations'),
            _moduleEntry('tasks', 'Tasks', enabled: true, group: 'operations'),
            _moduleEntry('deals', 'Deals', enabled: true, group: 'operations'),
          ],
          'groups': [
            {'key': 'operations', 'label': 'Tools & Administration'},
          ],
          'quick_create': [
            {'key': 'leads', 'label': 'New Lead', 'icon': 'funnel'},
            {'key': 'tasks', 'label': 'New Task', 'icon': 'check-circle'},
            {
              'key': 'invoices',
              'label': 'New Invoice',
              'icon': 'document-currency-dollar',
            },
          ],
        };

        FlutterSecureStorage.setMockInitialValues({});
        final cache = _MemCache();
        final bootstrapPayload = {
          'menu': [
            {'name': 'tasks', 'label': 'Tasks', 'icon': 'check-circle'},
            {'name': 'deals', 'label': 'Deals', 'icon': 'briefcase'},
          ],
          'modules': manifest['modules'],
          'bottom_bar': manifest['bottom_bar'],
          'permissions': {
            'leads': {'view_any': false, 'create': false},
            'tasks': {'view_any': true, 'create': true},
            'invoices': {'view_any': true, 'create': true},
          },
          'features': {'dashboard': true},
        };
        await cache.put('bootstrap', bootstrapPayload);
        await cache.put('mobile_parity_nav', manifest);
        final session = _VisibilitySession(
          cache,
          navPayload: manifest,
          bootstrapPayload: bootstrapPayload,
        );
        MobileParityState.instance.nav = manifest;

        // Quick create resolver excludes hidden invoices even if present in fallback/nav
        expect(
          MobileParityState.instance
              .resolvedQuickCreateItems(session)
              .map((e) => e['key']),
          isNot(contains('invoices')),
        );

        // Hidden module -> ModuleUnavailableView ("This section isn't available in the mobile app")
        await _pumpFramed(
          tester,
          brightness: Brightness.light,
          child: Workspace(session: session, section: 'invoices'),
        );
        expect(find.byType(ModuleUnavailableView), findsOneWidget);
        expect(
          find.text("This section isn't available in the mobile app"),
          findsOneWidget,
        );
        expect(find.text('Access restricted'), findsNothing);

        // Enabled module with missing permission -> Access restricted
        await _pumpFramed(
          tester,
          brightness: Brightness.light,
          child: Workspace(session: session, section: 'leads'),
        );
        expect(find.text('Access restricted'), findsOneWidget);

        // ParityMoreScreen hides Invoices & shows Deals/Tasks/Leads
        await _pumpFramed(
          tester,
          brightness: Brightness.light,
          child: Scaffold(body: ParityMoreScreen(session: session)),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
        expect(find.text('Deals'), findsOneWidget);
        expect(find.text('Invoices'), findsNothing);
      },
    );

    testWidgets(
      'live hide while open returns gracefully to Home and keeps draft stored until module returns',
      (tester) async {
        tester.platformDispatcher.accessibilityFeaturesTestValue =
            const FakeAccessibilityFeatures(disableAnimations: true);
        addTearDown(
          tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
        );

        FlutterSecureStorage.setMockInitialValues({});
        final cache = _MemCache();
        await cache.put('inv_draft_1', {'total': 100});
        await ActiveDraftStore.mark(
          cache,
          resource: 'invoices',
          draftKey: 'inv_draft_1',
          label: 'Invoice',
          title: 'INV-DRAFT-99',
        );

        final visibleManifest = {
          'version': 'v1',
          'modules': [
            _moduleEntry('home', 'Home', locked: true),
            _moduleEntry('more', 'More', locked: true),
            _moduleEntry('profile', 'Profile', locked: true),
            _moduleEntry('notifications', 'Notifications', locked: true),
            _moduleEntry('invoices', 'Invoices', enabled: true),
          ],
          'bottom_bar': [_moduleEntry('invoices', 'Invoices', enabled: true)],
        };

        final bootstrapPayload = {
          'menu': [
            {
              'name': 'invoices',
              'label': 'Invoices',
              'icon': 'document-currency-dollar',
            },
          ],
          'modules': visibleManifest['modules'],
          'bottom_bar': visibleManifest['bottom_bar'],
          'features': {'dashboard': true, 'invoice_actions': false},
          'staff': {'name': 'Staff User'},
        };
        await cache.put('bootstrap', bootstrapPayload);

        final session = _VisibilitySession(
          cache,
          navPayload: visibleManifest,
          bootstrapPayload: bootstrapPayload,
        );

        // Build router using MobileApp with overridden session
        await tester.pumpWidget(
          ProviderScope(
            overrides: [mobileSessionProvider.overrideWith((_) => session)],
            child: const MobileApp(),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        // Navigate into /invoices while enabled
        final router = GoRouter.of(
          tester.element(find.byType(Workspace).first),
        );
        router.go('/invoices');
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        expect(
          router.routerDelegate.currentConfiguration.uri.path,
          '/invoices',
        );

        // Hide invoices live while app is open -> should return gracefully to Home '/'
        final hiddenManifest = {
          'version': 'v2',
          'modules': [
            _moduleEntry('home', 'Home', locked: true),
            _moduleEntry('more', 'More', locked: true),
            _moduleEntry('profile', 'Profile', locked: true),
            _moduleEntry('notifications', 'Notifications', locked: true),
            _moduleEntry('invoices', 'Invoices', enabled: false),
          ],
          'bottom_bar': const [],
        };
        session.navPayload = hiddenManifest;
        session.updateNavManifest(hiddenManifest);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));

        expect(router.routerDelegate.currentConfiguration.uri.path, '/');

        // Draft stays stored in ActiveDraftStore even while module is hidden
        final storedDraft = await ActiveDraftStore.readActive(cache);
        expect(storedDraft?['draft_key'], 'inv_draft_1');

        // Clean up Parity singleton
        MobileParityState.instance.nav = null;
      },
    );

    testWidgets(
      'hiding reports only in bottomBar keeps More entry and tool screen working without Unavailable',
      (tester) async {
        final cache = _MemCache();
        final manifest = {
          'version': 'v-per-section-reports',
          'modules': [
            _moduleEntry('home', 'Home', locked: true),
            _moduleEntry('more', 'More', locked: true),
            _moduleEntry('profile', 'Profile', locked: true),
            _moduleEntry('notifications', 'Notifications', locked: true),
            _moduleEntry(
              'reports',
              'Reports',
              enabled: true,
              sections: {
                'bottomBar': false,
                'more': true,
                'dashboard': true,
                'quickCreate': true,
                'search': true,
                'relatedTabs': true,
                'notifications': true,
                'ai': true,
              },
            ),
          ],
          'bottom_bar': const [],
        };
        final bootstrapPayload = {
          'modules': manifest['modules'],
          'bottom_bar': const [],
          'features': {'dashboard': true, 'reports': false},
          'staff': {'name': 'Staff User'},
        };
        await cache.put('bootstrap', bootstrapPayload);

        final session = _VisibilitySession(
          cache,
          navPayload: manifest,
          bootstrapPayload: bootstrapPayload,
        );

        final visibility = session.moduleVisibility;
        expect(
          visibility.isVisible('reports', ModuleSection.bottomBar),
          isFalse,
        );
        expect(visibility.isVisible('reports', ModuleSection.more), isTrue);
        expect(visibility.isVisible('reports', ModuleSection.any), isTrue);

        const state = (
          phase: BootstrapPhase.authenticated,
          splashAnimationDone: true,
          inventoryAvailable: false,
          pushPrompt: false,
        );
        expect(
          bootstrapRedirect(
            Uri.parse('/more/reports'),
            state,
            visibility: visibility,
          ),
          isNull,
        );

        await _pumpFramed(
          tester,
          brightness: Brightness.light,
          child: Scaffold(
            body: WorkspaceTools(
              session: session,
              section: 'reports',
              openRecord: (_, _) {},
              openReport: (_) {},
            ),
          ),
        );
        expect(find.byType(ModuleUnavailableView), findsNothing);
        expect(find.text('Page unavailable'), findsNothing);

        final hiddenEverywhere = ModuleVisibility.fromSessionData(
          bootstrap: {
            'modules': [
              _moduleEntry('home', 'Home', locked: true),
              _moduleEntry('more', 'More', locked: true),
              _moduleEntry('reports', 'Reports', enabled: false),
            ],
          },
        );
        expect(
          hiddenEverywhere.isVisible('reports', ModuleSection.any),
          isFalse,
        );
        expect(
          bootstrapRedirect(
            Uri.parse('/more/reports'),
            state,
            visibility: hiddenEverywhere,
          ),
          '/unavailable',
        );
      },
    );

    test(
      'hiding settings only in More hides More tile while preserving direct settings routes',
      () {
        final partial = ModuleVisibility.fromSessionData(
          bootstrap: {
            'show_settings_menu': true,
            'modules': [
              _moduleEntry('home', 'Home', locked: true),
              _moduleEntry('more', 'More', locked: true),
              _moduleEntry(
                'settings',
                'Settings',
                enabled: true,
                sections: {
                  'bottomBar': true,
                  'more': false,
                  'dashboard': true,
                  'quickCreate': true,
                  'search': true,
                  'relatedTabs': true,
                  'notifications': true,
                  'ai': true,
                },
              ),
            ],
          },
        );
        expect(partial.settingsVisible, isFalse);
        expect(partial.isVisible('settings', ModuleSection.any), isTrue);
        expect(partial.isSettingsPageVisible('general'), isTrue);

        const state = (
          phase: BootstrapPhase.authenticated,
          splashAnimationDone: true,
          inventoryAvailable: false,
          pushPrompt: false,
        );
        expect(
          bootstrapRedirect(
            Uri.parse('/ext/parity/settings'),
            state,
            visibility: partial,
          ),
          isNull,
        );
        expect(
          bootstrapRedirect(
            Uri.parse('/ext/parity/settings/billing'),
            state,
            visibility: partial,
          ),
          isNull,
        );

        expect(
          ModuleVisibility.moduleKeyForLocation(Uri.parse('/ext/parity/inbox')),
          'inbox',
        );
        expect(
          ModuleVisibility.moduleKeyForLocation(
            Uri.parse('/ext/parity/documents'),
          ),
          'documents',
        );
        expect(
          ModuleVisibility.moduleKeyForLocation(
            Uri.parse('/ext/parity/search'),
          ),
          isNull,
        );
        expect(
          ModuleVisibility.moduleKeyForLocation(
            Uri.parse('/ext/parity/settings/billing'),
          ),
          isNull,
        );

        final everywhereHidden = ModuleVisibility.fromSessionData(
          bootstrap: {
            'show_settings_menu': false,
            'modules': [
              _moduleEntry('home', 'Home', locked: true),
              _moduleEntry('settings', 'Settings', enabled: false),
            ],
          },
        );
        expect(
          everywhereHidden.isVisible('settings', ModuleSection.any),
          isFalse,
        );
        expect(
          bootstrapRedirect(
            Uri.parse('/ext/parity/settings'),
            state,
            visibility: everywhereHidden,
          ),
          '/unavailable',
        );
      },
    );

    testWidgets(
      'hiding ai_assistant only in ai section does not block AI Assistant or AI History screens',
      (tester) async {
        final cache = _MemCache();
        final manifest = {
          'version': 'v-per-section-ai',
          'modules': [
            _moduleEntry('home', 'Home', locked: true),
            _moduleEntry('more', 'More', locked: true),
            _moduleEntry(
              'ai_assistant',
              'AI Assistant',
              enabled: true,
              sections: {
                'bottomBar': false,
                'more': true,
                'dashboard': false,
                'quickCreate': false,
                'search': false,
                'relatedTabs': false,
                'notifications': false,
                'ai': false,
              },
            ),
          ],
        };
        final session = _VisibilitySession(
          cache,
          navPayload: manifest,
          bootstrapPayload: {'modules': manifest['modules']},
        );

        await _pumpFramed(
          tester,
          brightness: Brightness.light,
          child: AiAssistantScreen(session: session),
        );
        expect(find.byType(ModuleUnavailableView), findsNothing);

        await _pumpFramed(
          tester,
          brightness: Brightness.light,
          child: AiHistoryScreen(session: session, onOpenConversation: (_) {}),
        );
        expect(find.byType(ModuleUnavailableView), findsNothing);

        final everywhereHiddenManifest = {
          'version': 'v-hidden-ai',
          'modules': [
            _moduleEntry('home', 'Home', locked: true),
            _moduleEntry('more', 'More', locked: true),
            _moduleEntry('ai_assistant', 'AI Assistant', enabled: false),
          ],
        };
        session.updateNavManifest(everywhereHiddenManifest);

        await _pumpFramed(
          tester,
          brightness: Brightness.light,
          child: AiAssistantScreen(session: session),
        );
        expect(find.byType(ModuleUnavailableView), findsOneWidget);

        await _pumpFramed(
          tester,
          brightness: Brightness.light,
          child: AiHistoryScreen(session: session, onOpenConversation: (_) {}),
        );
        expect(find.byType(ModuleUnavailableView), findsOneWidget);
      },
    );

    test(
      'social_scheduler resolves hyphenated route and obeys bottom_bar vs more surface visibility',
      () {
        expect(
          ModuleVisibility.routeForModule('social_scheduler'),
          '/more/social-scheduler',
        );
        expect(
          ModuleVisibility.routeForModule('social-scheduler'),
          '/more/social-scheduler',
        );

        final enabledVis = ModuleVisibility.fromSessionData(
          bootstrap: null,
          navManifest: {
            'bottom_bar': ['leads', 'social_scheduler'],
            'modules': [
              _moduleEntry('home', 'Home', locked: true),
              _moduleEntry('more', 'More', locked: true),
              _moduleEntry('leads', 'Leads'),
              _moduleEntry(
                'social_scheduler',
                'Social Scheduler',
                group: 'operations',
              ),
            ],
          },
        );
        expect(
          enabledVis.bottomBarModules().map((m) => m.key).toList(),
          ['leads', 'social_scheduler'],
        );

        final hiddenBottomBarVis = ModuleVisibility.fromSessionData(
          bootstrap: null,
          navManifest: {
            'bottom_bar': ['leads', 'social_scheduler'],
            'modules': [
              _moduleEntry('home', 'Home', locked: true),
              _moduleEntry('more', 'More', locked: true),
              _moduleEntry('leads', 'Leads'),
              _moduleEntry(
                'social_scheduler',
                'Social Scheduler',
                group: 'operations',
                sections: {'bottomBar': false, 'more': true},
              ),
            ],
          },
        );
        expect(
          hiddenBottomBarVis.bottomBarModules().map((m) => m.key).toList(),
          ['leads'],
        );
        final moreKeys = hiddenBottomBarVis
            .moreMenuGroups()
            .expand((g) => g.items)
            .map((m) => m.key)
            .toList();
        expect(moreKeys, contains('social_scheduler'));
      },
    );
  });
}
