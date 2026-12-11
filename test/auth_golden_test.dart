import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:perfex_mobile/app/auth.dart';
import 'package:perfex_mobile/app/dashboard.dart';
import 'package:perfex_mobile/app/dashboard_widgets.dart';
import 'package:perfex_mobile/app/quick_create.dart';
import 'package:perfex_mobile/app/navigation.dart';
import 'package:perfex_mobile/app/splash.dart';
import 'package:perfex_mobile/app/contact.dart';
import 'package:perfex_mobile/app/conversation.dart';
import 'package:perfex_mobile/app/form.dart';
import 'package:perfex_mobile/app/push.dart';
import 'package:perfex_mobile/data/repository.dart';
import 'package:perfex_mobile/shared/surfaces.dart';
import 'package:perfex_mobile/shared/widgets.dart';
import 'package:perfex_mobile/app/theme.dart';
import 'package:perfex_mobile/app/workspace.dart';
import 'package:perfex_mobile/core/session.dart';
import 'contact_test.dart' show ContactFixture;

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

  testWidgets('Contact detail shows the real module layout', (tester) async {
    final session = ContactFixture();
    session.bootstrap = {
      'features': {'contact_detail': true},
      'menu': [
        {'name': 'contacts', 'label': 'Contacts'},
      ],
    };
    await render(
      tester,
      Workspace(session: session, section: 'contacts', record: '17'),
    );
    await tester.pump(const Duration(milliseconds: 450));
    expect(find.byType(ContactDetail), findsOneWidget);
    await expectLater(
      find.byType(Scaffold),
      matchesGoldenFile('goldens/contact-detail-phone.png'),
    );
  });

  testWidgets('Contact form shows the CRM field groups and sticky actions', (
    tester,
  ) async {
    await render(
      tester,
      RecordForm(
        GenericResourceRepository(CrmRepository(ContactFixture()), 'contacts'),
        const [
          {
            'attribute': 'first_name',
            'label': 'First name',
            'type': 'string',
            'required': true,
          },
          {'attribute': 'last_name', 'label': 'Last name', 'type': 'string'},
          {'attribute': 'email', 'label': 'Email', 'type': 'string'},
          {
            'attribute': 'user_id',
            'label': 'Owner',
            'type': 'reference',
            'related_resource': 'users',
          },
          {'attribute': 'phone', 'label': 'Phone', 'type': 'string'},
          {'attribute': 'job_title', 'label': 'Job title', 'type': 'string'},
          {
            'attribute': 'tags',
            'type': 'list',
            'items': {
              'type': 'reference',
              'options': [
                {'value': 7, 'label': 'VIP'},
              ],
            },
          },
          {
            'attribute': 'country',
            'label': 'Country',
            'type': 'string',
            'format': 'country',
            'options': [
              {'value': 'IN', 'label': 'India'},
            ],
          },
        ],
        const {
          'id': 17,
          'first_name': 'Asha',
          'last_name': 'Contact',
          'email': 'asha@example.test',
          'user_id': 3,
          'user': {'id': 3, 'name': 'Asha Sharma'},
          'phone': '+91 55555 01234',
          'job_title': 'Operations Manager',
          'tags': [7],
          'country': 'IN',
        },
        resourceLabel: 'Contact',
      ),
    );
    expect(find.text('Cancel'), findsOneWidget);
    expect(find.text('Next'), findsOneWidget);
    await expectLater(
      find.byType(Scaffold),
      matchesGoldenFile('goldens/contact-edit-phone.png'),
    );
  });

  prototypeScreens();

  for (final variant in [
    'phone',
    'tablet',
    'dark',
    'light',
    'reduced-motion',
  ]) {
    testWidgets('Connect server on $variant', (tester) async {
      await render(
        tester,
        AuthScreen(Session()..stage = Stage.connect),
        variant: variant,
      );
      await expectLater(
        find.byType(Scaffold),
        matchesGoldenFile('goldens/connect-$variant.png'),
      );
    });
  }

  testWidgets('Staff sign-in uses the prototype hero and form sheet', (
    tester,
  ) async {
    final session = Session()
      ..stage = Stage.login
      ..server = 'https://crm.example.com'
      ..brand = {'name': 'Acme CRM', 'tagline': 'Work from anywhere'};
    await render(tester, AuthScreen(session));
    expect(find.text(session.name), findsOneWidget);
    expect(find.text('Sign in'), findsOneWidget);
    await expectLater(
      find.byType(Scaffold),
      matchesGoldenFile('goldens/login-phone.png'),
    );
  });

  testWidgets(
    'Sign in stays above the keyboard and validates missing credentials',
    (tester) async {
      final session = Session()
        ..stage = Stage.login
        ..server = 'https://crm.example.com';
      await render(tester, AuthScreen(session));
      tester.view.viewInsets = const FakeViewPadding(bottom: 320);
      addTearDown(tester.view.resetViewInsets);
      await tester.pump();
      final submit = find.widgetWithText(FilledButton, 'Sign in');
      expect(tester.getBottomLeft(submit).dy, lessThan(524));
      await tester.tap(submit);
      await tester.pump();
      expect(find.text('Enter your work email'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Lead wizard validates a step and keeps entries when navigating back',
    (tester) async {
      await render(
        tester,
        RecordForm(
          GenericResourceRepository(
            CrmRepository(_PrototypeSession()),
            'leads',
          ),
          _leadFields,
          null,
          resourceLabel: 'Lead',
        ),
      );
      await tester.tap(find.text('Next'));
      await tester.pump();
      expect(find.text('Required'), findsOneWidget);
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Lead name'),
        'Anita',
      );
      await tester.tap(find.text('Referral'));
      await tester.tap(find.text('Next'));
      await tester.pump();
      expect(find.text('Step 2 of 3 · Contact details'), findsOneWidget);
      await tester.tap(find.byType(BackButton));
      await tester.pump();
      expect(find.text('Anita'), findsOneWidget);
      expect(
        tester
            .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Referral'))
            .selected,
        isTrue,
      );
    },
  );

  testWidgets('Cold startup consumes work then completes the orbit intro', (
    tester,
  ) async {
    final session = Session()
      ..brand = {'name': 'Acme CRM', 'tagline': 'Work from anywhere'};
    await render(tester, StartupSplash(session));
    await tester.pump(const Duration(milliseconds: 2400));
    expect(find.text('Work from anywhere'), findsOneWidget);
    session.startupDone = true;
    session.notifyNetwork();
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    expect(session.startupVisible, isFalse);
  });

  testWidgets(
    'Warm startup completes within two seconds with cached identity',
    (tester) async {
      final session = _WarmSession()
        ..startupDone = true
        ..brand = {'app_name': 'Acme CRM', 'tagline': 'Cached workspace'};
      await render(tester, StartupSplash(session), variant: 'light');
      await tester.pump(const Duration(milliseconds: 700));
      await tester.pump(const Duration(milliseconds: 480));
      await tester.pump();
      expect(session.startupVisible, isFalse);
    },
  );

  testWidgets('Quick-create sheet opens and cancels', (tester) async {
    await render(
      tester,
      Scaffold(
        body: Builder(
          builder: (context) => FilledButton(
            onPressed: () => QuickCreateSheet.show(
              context,
              GenericResourceRepository(
                CrmRepository(_PrototypeSession()),
                'leads',
              ),
              _leadFields,
              'Lead',
            ),
            child: const Text('Quick-create'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Quick-create'));
    await tester.pumpAndSettle();
    expect(find.byType(QuickCreateSheet), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.byType(QuickCreateSheet), findsNothing);
  });

  testWidgets(
    'Tab fade keeps both branches mounted and supports reduced motion',
    (tester) async {
      var selected = 0;
      late StateSetter update;
      await render(
        tester,
        StatefulBuilder(
          builder: (context, setState) {
            update = setState;
            return Scaffold(
              body: FadeThroughTabs(
                index: selected,
                children: const [
                  Center(child: Text('First page')),
                  Center(child: Text('Second page')),
                ],
              ),
            );
          },
        ),
        variant: 'reduced-motion',
      );
      update(() => selected = 1);
      await tester.pump();
      expect(find.text('Second page'), findsOneWidget);
      expect(find.text('First page', skipOffstage: false), findsOneWidget);
    },
  );

  testWidgets('Slow startup exposes Retry and Change server', (tester) async {
    final session = Session();
    await render(tester, StartupSplash(session));
    await tester.pump(const Duration(seconds: 6));
    expect(find.text('Still connecting…'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
    expect(find.text('Change server'), findsOneWidget);
  });

  testWidgets('Floating navigation caps the task badge and selects a tab', (
    tester,
  ) async {
    var selected = 0;
    await render(
      tester,
      StatefulBuilder(
        builder: (context, update) => Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: FloatingWorkspaceNav(
              selected: selected,
              taskCount: 14,
              onTap: (index) => update(() => selected = index),
            ),
          ),
        ),
      ),
    );
    expect(find.text('9+'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.task_alt));
    await tester.pump(const Duration(milliseconds: 510));
    expect(selected, 2);
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(Scaffold),
      matchesGoldenFile('goldens/floating-nav-phone.png'),
    );
  });

  testWidgets(
    'Floating navigation hides when the keyboard covers the viewport',
    (tester) async {
      await render(
        tester,
        Scaffold(
          resizeToAvoidBottomInset: false,
          body: FloatingWorkspaceNav(selected: 0, taskCount: 0, onTap: (_) {}),
        ),
      );
      expect(find.text('Home'), findsOneWidget);
      tester.view.viewInsets = const FakeViewPadding(bottom: 320);
      addTearDown(tester.view.resetViewInsets);
      await tester.pump();
      expect(find.text('Home'), findsNothing);
    },
  );

  testWidgets('A pushed detail reverses back to the dashboard route', (
    tester,
  ) async {
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          pageBuilder: (context, state) => SoftPushRoute(
            key: state.pageKey,
            child: Scaffold(
              body: TextButton(
                onPressed: () => context.push('/sample-detail'),
                child: const Text('Open detail'),
              ),
            ),
          ),
        ),
        GoRoute(
          path: '/sample-detail',
          pageBuilder: (context, state) => SoftPushRoute(
            key: state.pageKey,
            child: Scaffold(
              body: TextButton(
                onPressed: context.pop,
                child: const Text('Close detail'),
              ),
            ),
          ),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.tap(find.text('Open detail'));
    await tester.pumpAndSettle();
    expect(find.text('Close detail'), findsOneWidget);
    await tester.tap(find.text('Close detail'));
    await tester.pumpAndSettle();
    expect(find.text('Open detail'), findsOneWidget);
  });

  testWidgets(
    'Invoice edit opens with customer data and moves to date settings',
    (tester) async {
      final session = _PrototypeSession();
      await render(
        tester,
        RecordForm(
          GenericResourceRepository(CrmRepository(session), 'invoices'),
          const [
            ..._invoiceFields,
            {
              'attribute': 'invoice_date',
              'label': 'Invoice date',
              'type': 'date',
            },
          ],
          const {
            'id': 4,
            'billing_city': 'Mumbai',
            'invoice_date': '2026-12-11',
          },
          resourceLabel: 'Invoice',
        ),
      );
      expect(find.text('Mumbai'), findsOneWidget);
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
      expect(find.text('Step 2 of 4 · Dates and settings'), findsOneWidget);
      expect(find.text('11 Dec 2026'), findsOneWidget);
    },
  );

  testWidgets('Dashboard isolates a loading agenda from a revenue error', (
    tester,
  ) async {
    var retry = '';
    await render(
      tester,
      Scaffold(
        body: DashboardContent(
          data: const {},
          pending: const {'agenda'},
          errors: const {'revenue'},
          onReport: (_) {},
          onTask: null,
          onRefresh: () async {},
          onRetry: (section) => retry = section,
        ),
      ),
      variant: 'reduced-motion',
    );
    expect(find.byType(DashboardSkeleton), findsOneWidget);
    await tester.tap(find.text('Retry'));
    expect(retry, 'revenue');
  });

  testWidgets(
    'A dashboard count-up displays Indian currency in reduced motion',
    (tester) async {
      await render(
        tester,
        const Scaffold(body: CountUpAmount(125000, currency: 'INR')),
        variant: 'reduced-motion',
      );
      expect(find.textContaining('1,25,000'), findsOneWidget);
    },
  );

  testWidgets('Changing the revenue period counts to the new amount', (
    tester,
  ) async {
    var amount = 100;
    late StateSetter update;
    await render(
      tester,
      StatefulBuilder(
        builder: (context, setState) {
          update = setState;
          return Scaffold(body: CountUpAmount(amount, currency: 'INR'));
        },
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('100.00'), findsOneWidget);
    update(() => amount = 500);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.textContaining('500.00'), findsNothing);
    await tester.pumpAndSettle();
    expect(find.textContaining('500.00'), findsOneWidget);
  });

  testWidgets('Dashboard displays live metric cards and navigation', (
    tester,
  ) async {
    await render(
      tester,
      Workspace(
        session: _PreviewSession(),
        clock: () => DateTime(2026, 12, 3, 9),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('TODAY'), findsOneWidget);
    expect(find.text('Invoice revenue'), findsOneWidget);
    expect(find.byType(KpiCard), findsWidgets);
    expect(find.text('Review invoice'), findsOneWidget);
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(Scaffold),
      matchesGoldenFile('goldens/dashboard-phone.png'),
    );
  });

  testWidgets(
    'Dashboard renders the empty revenue state at 360 dp in light mode',
    (tester) async {
      await render(
        tester,
        Scaffold(
          body: DashboardContent(
            data: const {'available': true, 'invoice_count': 0},
            onReport: (_) {},
            onTask: null,
            onRefresh: () async {},
            actions: {'Invoice': () {}},
          ),
        ),
        variant: 'light-small',
      );
      expect(find.text('No invoices yet'), findsOneWidget);
      expect(find.textContaining('Create invoice'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(Scaffold),
        matchesGoldenFile('goldens/dashboard-empty-light.png'),
      );
    },
  );

  testWidgets('Leads list displays search, status pills and records', (
    tester,
  ) async {
    await render(
      tester,
      Workspace(session: _PreviewSession(), section: 'leads'),
    );
    expect(find.text('Acme Industries'), findsOneWidget);
    expect(find.text('Search leads…'), findsOneWidget);
    await expectLater(
      find.byType(Scaffold),
      matchesGoldenFile('goldens/leads-phone.png'),
    );
  });
}

Future<void> render(
  WidgetTester tester,
  Widget child, {
  String variant = 'phone',
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = variant == 'tablet'
      ? const Size(820, 1180)
      : variant == 'light-small'
      ? const Size(360, 800)
      : const Size(390, 844);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      theme: appTheme(
        zoomViolet,
        variant.startsWith('light') ? Brightness.light : Brightness.dark,
      ),
      home: Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(disableAnimations: variant == 'reduced-motion'),
          child: child,
        ),
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 150));
  await tester.pump(const Duration(milliseconds: 550));
}

class _WarmSession extends Session {
  @override
  bool get warmStartup => true;
}

class _PreviewSession extends Session {
  _PreviewSession({this.hasDue = true}) {
    stage = Stage.ready;
    brand = {'name': 'Acme CRM'};
    bootstrap = {
      'menu': [
        for (final name in ['leads', 'tasks', 'invoices'])
          {
            'name': name,
            'label': '${name[0].toUpperCase()}${name.substring(1)}',
          },
      ],
      'permissions': {
        for (final key in [
          'leads',
          'tasks',
          'invoices',
          'expenses',
          'companies',
        ])
          key: {'create': true},
      },
    };
  }

  final bool hasDue;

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
    'flutter/v1/dashboard' => switch (query?['section']) {
      'agenda' => {
        'items': [
          if (hasDue)
            {
              'id': 1,
              'title': 'Review invoice',
              'resource': 'tasks',
              'tag': 'Task',
              'time': '15:00',
            },
        ],
        'sources': ['tasks', 'leads', 'invoices'],
        'task_attention_count': hasDue ? 1 : 0,
      },
      'insights' => {
        'deals': {
          'report_id': 2,
          'groups': [
            {'name': 'Qualified', 'count': 5},
          ],
        },
        'tasks': {
          'report_id': 3,
          'groups': [
            {'name': 'Open', 'count': 2},
          ],
        },
      },
      _ => {
        'available': true,
        'currency': 'USD',
        'invoice_count': 2,
        'report_id': 1,
        'revenue': 24260,
        'change_percent': 5.3,
        'kpis': {
          'billed': 28540,
          'paid': 24260,
          'outstanding': 4280,
          'overdue': 90,
        },
        'points': [
          for (final value in [500, 900, 720, 1300, 1750]) {'value': value},
        ],
      },
    },
    'resources/leads' => {
      'data': [
        {
          'id': 1,
          'name': 'Acme Industries',
          'email': 'hello@example.com',
          'status': 'Qualified',
        },
        {'id': 2, 'name': 'Nova Retail', 'status': 'New'},
      ],
      'last_page': 1,
    },
    _ => throw StateError('Unexpected preview path: $path'),
  };
}

DateTime prototypeDate() => DateTime(2026, 12, 3, 9, 24, 10);

Widget _toolPage(
  String section, {
  String? record,
  bool board = false,
  _PrototypeSession? session,
}) => Workspace(
  session: session ?? _PrototypeSession(),
  section: section,
  record: record,
  startInBoard: board,
  clock: prototypeDate,
);

Widget samplePage(String title, Widget child) => Scaffold(
  appBar: AppBar(title: Text(title)),
  body: child,
);

void prototypeScreens() {
  final screens = <String, Widget Function()>{
    'splash-phone': () => AuthScreen(_PrototypeSession()..stage = Stage.splash),
    'reset-phone': () => ResetPasswordScreen(onBack: () {}, onOpen: () {}),
    'verification-phone': () =>
        AuthScreen(_PrototypeSession()..stage = Stage.challenge),
    'push-permission-phone': () =>
        PushPermissionScreen(enable: () async => true, skip: () {}),
    'push-settings-phone': () => _toolPage('notification-preferences'),
    'license-inactive-phone': () =>
        AuthScreen(_PrototypeSession()..stage = Stage.inactive),
    'loading-phone': () => samplePage('Leads', const SkeletonList()),
    'assistant-off-phone': () =>
        samplePage('AI Assistant', const AssistantLayout(enabled: false)),
    'empty-companies-phone': () =>
        _toolPage('companies', session: _PrototypeSession(empty: true)),
    'dashboard-clear-phone': () => Workspace(
      session: _PreviewSession(hasDue: false),
      clock: () => DateTime(2026, 12, 3, 9),
    ),
    'empty-phone': () =>
        _toolPage('leads', session: _PrototypeSession(empty: true)),
    'error-phone': () =>
        _toolPage('leads', session: _PrototypeSession(status: 500)),
    'no-access-phone': () =>
        _toolPage('reports', session: _PrototypeSession(status: 403)),
    'offline-phone': () => samplePage(
      'Leads',
      Column(
        children: [
          OfflineNotice(pending: 2, onSync: () {}),
          const Padding(
            padding: EdgeInsets.all(16),
            child: RecordTile(
              title: 'Acme Industries',
              subtitle: 'Website enquiry',
              trailing: Pill('Qualified'),
            ),
          ),
        ],
      ),
    ),
    'detail-phone': () => _toolPage('invoices', record: '1'),
    'create-lead-phone': () => RecordForm(
      GenericResourceRepository(CrmRepository(_PrototypeSession()), 'leads'),
      _leadFields,
      null,
      resourceLabel: 'Lead',
    ),
    'create-form-phone': () => RecordForm(
      GenericResourceRepository(CrmRepository(_PrototypeSession()), 'invoices'),
      _invoiceFields,
      null,
      resourceLabel: 'Invoice',
    ),
    'kanban-phone': () => _toolPage('deals', board: true),
    'tasks-phone': () {
      final session = _PrototypeSession()
        ..taskTimer = {
          'task_id': 1,
          'title': 'Acme website',
          'started_at': DateTime(2026, 12, 3, 9).toIso8601String(),
        };
      return _toolPage('tasks', session: session);
    },
    'calendar-phone': () => _toolPage('calendar'),
    'inbox-phone': () => samplePage(
      'Inbox',
      const InboxLayout(
        enabled: true,
        items: [
          (
            name: 'Priya Shah',
            preview: 'CRM rollout · Can we start next week?',
            time: '9:12',
            category: 'All',
            unread: true,
          ),
          (
            name: 'Acme Support',
            preview: 'Ticket #204 · Login issue',
            time: '8:40',
            category: 'Tickets',
            unread: true,
          ),
          (
            name: 'John Miller',
            preview: 'Proposal feedback · Looks great',
            time: 'Yesterday',
            category: 'All',
            unread: false,
          ),
        ],
      ),
    ),
    'assistant-phone': () => samplePage(
      'AI Assistant',
      const AssistantLayout(
        enabled: true,
        entries: [
          (
            outgoing: false,
            text: 'I can help search your records and summarize your pipeline.',
          ),
          (outgoing: true, text: 'Show overdue invoices'),
          (
            outgoing: false,
            text: 'You have one overdue invoice: INV-0140 · BlueTech Labs.',
          ),
        ],
      ),
    ),
    'reports-phone': () => _toolPage('reports'),
    'notifications-phone': () => _toolPage('notifications'),
    'more-phone': () => _toolPage('more'),
    'settings-phone': () => _toolPage('settings'),
    'invoices-phone': () => _toolPage('invoices'),
  };
  for (final entry in screens.entries) {
    testWidgets('Prototype layout ${entry.key}', (tester) async {
      await render(tester, entry.value());
      if (entry.key == 'splash-phone') {
        await tester.pump(const Duration(milliseconds: 2450));
      }
      if (entry.key == 'reports-phone' ||
          entry.key == 'dashboard-clear-phone') {
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 650));
      }
      expect(tester.takeException(), isNull);
      await expectLater(
        find.byType(Scaffold),
        matchesGoldenFile('goldens/${entry.key}.png'),
      );
    });
  }

  testWidgets('Prototype search with grouped results', (tester) async {
    await render(tester, _toolPage('search'));
    await tester.enterText(find.byType(TextField), 'acme');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 550));
    expect(find.text('Acme Industries'), findsNWidgets(2));
    await expectLater(
      find.byType(Scaffold),
      matchesGoldenFile('goldens/search-phone.png'),
    );
  });

  testWidgets('Server verification card shows real discovery response', (
    tester,
  ) async {
    final session = _PrototypeSession()..stage = Stage.connect;
    await render(tester, AuthScreen(session));
    await tester.tap(find.text('Connect'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 550));
    expect(find.text('Continue'), findsOneWidget);
    await expectLater(
      find.byType(Scaffold),
      matchesGoldenFile('goldens/server-confirmed-phone.png'),
    );
  });

  testWidgets('Invoice review step renders nested contact without raw text', (
    tester,
  ) async {
    final session = _PrototypeSession();
    final repo = GenericResourceRepository(CrmRepository(session), 'invoices');
    const fields = <Json>[
      {
        'attribute': 'billing_party',
        'label': 'Customer',
        'type': 'object',
        'properties': [
          {
            'attribute': 'type',
            'label': 'Type',
            'type': 'select',
            'options': [
              {'value': 'contact', 'label': 'Contact'},
              {'value': 'company', 'label': 'Company'},
            ],
          },
          {'attribute': 'id', 'label': 'Linked record', 'type': 'reference'},
        ],
      },
      {'attribute': 'billing_name', 'label': 'Bill to', 'type': 'string'},
      {
        'attribute': 'billing_address_line_1',
        'label': 'Address',
        'type': 'string',
      },
      {'attribute': 'billing_city', 'label': 'City', 'type': 'string'},
      {'attribute': 'billing_country', 'label': 'Country', 'type': 'string'},
      {'attribute': 'currency', 'label': 'Currency', 'type': 'string'},
      {
        'attribute': 'payment_terms',
        'label': 'Payment terms',
        'type': 'select',
        'options': [
          {'value': 'net_30', 'label': 'Net 30'},
        ],
      },
      {'attribute': 'invoice_date', 'label': 'Invoice date', 'type': 'date'},
      {'attribute': 'due_date', 'label': 'Due date', 'type': 'date'},
      {'attribute': 'tax_type', 'label': 'Tax mode', 'type': 'select'},
      {
        'attribute': 'discount_type',
        'label': 'Discount mode',
        'type': 'select',
      },
      {'attribute': 'line_items', 'label': 'Items', 'type': 'list'},
      {'attribute': 'customer_notes', 'label': 'Notes', 'type': 'text'},
    ];
    await render(
      tester,
      RecordForm(
        repo,
        fields,
        null,
        resourceLabel: 'Invoice',
        initialStep: 3,
        prefill: const {
          'billing_party': const {
            'type': 'contact',
            'id': const {
              'id': 1,
              'full_name': 'Prakash Singh',
              'email': 'prakash@zoomnearby.com',
              'tags': const [
                {'id': 2, 'name': 'delhi', 'color': '#000000'},
              ],
              'country': const {'code': 'IN', 'localized': 'India'},
              'created_at': '2026-12-04T09:29:53.000000Z',
              'open_deals_count': 0,
              'label': 'Prakash Singh',
            },
          },
          'billing_name': 'Prakash Singh',
          'billing_address_line_1': 'MG Road',
          'billing_city': 'Dehradun',
          'billing_country': const {'code': 'IN', 'localized': 'India'},
          'currency': 'INR',
          'payment_terms': 'net_30',
          'invoice_date': '2026-12-07',
          'due_date': '2027-01-06',
          'tax_type': 'tax_exclusive',
          'discount_type': 'after_tax',
          'line_items': const [
            {
              'description': 'CRM Setup',
              'quantity': 1,
              'unit_price': 1000,
              'discount_type': 'percentage',
              'discount_value': 10,
              'taxes': const [
                {'name': 'gst', 'rate': 18, 'type': 'percentage'},
              ],
            },
          ],
          'customer_notes': 'Thank you for your business.',
        },
      ),
    );
    await tester.pump();
    expect(find.text('Contact'), findsOneWidget);
    expect(find.text('Net 30'), findsOneWidget);
    expect(find.text('7 Dec 2026'), findsOneWidget);
    expect(find.textContaining('{id:'), findsNothing);
    await expectLater(
      find.byType(Scaffold),
      matchesGoldenFile('goldens/invoice-review-phone.png'),
    );
  });
}

const _leadFields = <Json>[
  {
    'attribute': 'name',
    'label': 'Lead name',
    'type': 'string',
    'required': true,
  },
  {'attribute': 'description', 'label': 'Description', 'type': 'text'},
  {
    'attribute': 'status',
    'label': 'Status',
    'type': 'select',
    'options': [
      {'value': 'new', 'label': 'New'},
      {'value': 'qualified', 'label': 'Qualified'},
    ],
  },
  {
    'attribute': 'source',
    'label': 'Source',
    'type': 'select',
    'options': [
      {'value': 'web', 'label': 'Website'},
      {'value': 'referral', 'label': 'Referral'},
    ],
  },
  {'attribute': 'value', 'label': 'Value', 'type': 'number'},
  {'attribute': 'currency', 'label': 'Currency', 'type': 'string'},
  {'attribute': 'email', 'label': 'Email', 'type': 'string'},
  {'attribute': 'owner', 'label': 'Owner', 'type': 'string'},
];

const _invoiceFields = <Json>[
  {
    'attribute': 'customer',
    'label': 'Customer',
    'type': 'reference',
    'related_resource': 'companies',
  },
  {'attribute': 'billing_city', 'label': 'City', 'type': 'string'},
  {
    'attribute': 'billing_address_line_1',
    'label': 'Address line 1',
    'type': 'string',
  },
  {
    'attribute': 'currency',
    'label': 'Currency',
    'type': 'select',
    'options': [
      {'label': 'USD', 'value': 'USD'},
      {'label': 'EUR', 'value': 'EUR'},
    ],
  },
  {'attribute': 'date', 'label': 'Date', 'type': 'date'},
  {'attribute': 'due_date', 'label': 'Due date', 'type': 'date'},
  {
    'attribute': 'status',
    'label': 'Status',
    'type': 'select',
    'options': [
      {'value': 'draft', 'label': 'Draft'},
      {'value': 'unpaid', 'label': 'Unpaid'},
      {'value': 'paid', 'label': 'Paid'},
    ],
  },
  {
    'attribute': 'items',
    'label': 'Items',
    'type': 'list',
    'items': {
      'type': 'object',
      'properties': [
        {'attribute': 'description', 'type': 'string'},
        {'attribute': 'quantity', 'type': 'integer', 'min': 1},
      ],
    },
  },
  {'attribute': 'notes', 'label': 'Notes', 'type': 'text'},
];

class _PrototypeSession extends _PreviewSession {
  _PrototypeSession({this.empty = false, this.status}) {
    server = 'https://crm.example.com';
    bootstrap['menu'] = [
      for (final key in [
        'leads',
        'tasks',
        'invoices',
        'deals',
        'companies',
        'projects',
        'tickets',
        'knowledge',
      ])
        {'name': key, 'label': '${key[0].toUpperCase()}${key.substring(1)}'},
    ];
    bootstrap['features'] = {
      'calendar': true,
      'reports': true,
      'task_timers': true,
    };
    bootstrap['locale'] = 'en';
  }

  final bool empty;
  final int? status;

  @override
  Future<Json> discover(String address) async => {
    'api_version': 1,
    'name': 'Acme CRM',
  };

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
    if (status != null) {
      final request = RequestOptions(path: path);
      throw DioException.badResponse(
        statusCode: status!,
        requestOptions: request,
        response: Response(
          requestOptions: request,
          statusCode: status,
          data: {'message': 'Try again to reload your records.'},
        ),
      );
    }
    if (empty) return {'data': <Json>[], 'last_page': 1};

    return switch (path) {
      'me' => {'id': 1, 'name': 'Aman Kumar', 'email': 'aman@example.com'},
      'resources/invoices' => {
        'data': [_invoice],
        'last_page': 1,
      },
      'resources/invoices/1' => _invoice,
      'resources/tasks' => {
        'data': [
          {
            'id': 1,
            'title': 'Acme website',
            'due_date': '2026-12-03',
            'status': 'High',
          },
          {
            'id': 2,
            'title': 'Schedule launch',
            'due_date': '2026-12-07',
            'status': 'Open',
          },
          {'id': 3, 'title': 'Review invoice', 'status': 'Done'},
        ],
        'last_page': 1,
      },
      'resources/deals' => {
        'data': [
          {
            'id': 1,
            'title': 'Orbit Intranet',
            'stage': {'id': 4, 'name': 'New'},
            'pipeline_id': 1,
          },
          {
            'id': 2,
            'title': 'Acme CRM rollout',
            'stage': {'id': 5, 'name': 'Qualified'},
            'pipeline_id': 1,
          },
          {
            'id': 3,
            'title': 'Zen mobile app',
            'stage': {'id': 4, 'name': 'New'},
            'pipeline_id': 1,
          },
        ],
        'last_page': 1,
      },
      'flutter/v1/calendar' => [
        {'id': '1', 'title': 'Team standup', 'start': '2026-12-03T10:00:00'},
        {
          'id': '2',
          'title': 'Acme proposal due',
          'start': '2026-12-03T11:00:00',
        },
      ],
      'flutter/v1/notifications' => {
        'unread_count': 2,
        'data': [
          {
            'id': 'one',
            'message': 'Payment received',
            'created_at': '2026-12-03T08:00:00',
          },
          {
            'id': 'two',
            'message': 'Task assigned',
            'created_at': '2026-12-03T07:40:00',
          },
          {
            'id': 'three',
            'message': 'Deal won',
            'created_at': '2026-12-01T10:30:00',
            'read_at': '2026-12-03T08:00:00',
          },
        ],
      },
      'flutter/v1/notification-preferences' => {
        'quiet_hours': {
          'start': '22:00',
          'end': '07:00',
          'timezone': 'Asia/Kolkata',
        },
        'events': {
          'invoice': {'name': 'Invoice assigned', 'push': true, 'email': true},
          'payment': {'name': 'Payment received', 'push': true, 'email': false},
          'mention': {
            'name': 'Conversation mention',
            'push': true,
            'email': true,
          },
        },
      },
      'flutter/v1/search' => {
        'groups': [
          {
            'resource': 'companies',
            'label': 'Customers',
            'items': [
              {
                'id': 1,
                'title': 'Acme Industries',
                'subtitle': 'Customer · New York',
              },
            ],
          },
          {
            'resource': 'invoices',
            'label': 'Invoices',
            'items': [
              {'id': 1, 'title': 'INV-0142', 'subtitle': 'Acme Industries'},
            ],
          },
        ],
      },
      'flutter/v1/reports' => {
        'reports': [
          {'key': '1', 'source': 'sales', 'title': 'Monthly revenue'},
          {'key': '2', 'source': 'sales', 'title': 'Income by source'},
          {'key': '3', 'source': 'expenses', 'title': 'Expense categories'},
        ],
      },
      'flutter/v1/reports/1' || 'flutter/v1/reports/2' => {
        'title': path.endsWith('/1') ? 'Monthly revenue' : 'Income by source',
        'visualization': path.endsWith('/1') ? 'bar' : 'donut',
        'totals': {'total': 'USD 28,540', 'paid': 'USD 24,260'},
        'chart': {
          'series': [
            {'field': 'v0', 'key': 'total', 'label': 'Total billed'},
            {'field': 'v1', 'key': 'paid', 'label': 'Amount paid'},
          ],
          'data': [
            {'label': 'Oct', 'v0': 45},
            {'label': 'Nov', 'v0': 68},
            {'label': 'Dec', 'v0': 91},
          ],
        },
      },
      _ => super.call(
        path,
        method: method,
        data: data,
        query: query,
        auth: auth,
        options: options,
      ),
    };
  }
}

const Json _invoice = {
  'id': 1,
  'formatted_number': 'INV-0142',
  'customer': {'name': 'Acme Industries'},
  'total': 4820.50,
  'currency': 'USD',
  'amount_paid': 2000,
  'amount_due': 2820.50,
  'status': 'Part paid',
  'date': '2026-12-01',
  'due_date': '2026-12-15',
  'items': [
    {'description': 'Web design', 'total': 3200},
    {'description': 'Hosting', 'total': 1200},
  ],
};
