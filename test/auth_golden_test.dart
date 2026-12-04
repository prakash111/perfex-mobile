import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:perfex_mobile/app/auth.dart';
import 'package:perfex_mobile/app/theme.dart';
import 'package:perfex_mobile/app/workspace.dart';
import 'package:perfex_mobile/core/session.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final font = FontLoader('Inter')
      ..addFont(rootBundle.load('assets/fonts/Inter.ttf'));
    final icons = FontLoader('MaterialIcons')
      ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    await Future.wait([font.load(), icons.load()]);
  });

  for (final variant in ['phone', 'tablet', 'dark', 'reduced-motion']) {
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
      ..brand = {
        'name': 'Acme CRM',
        'tagline': 'Your business, in your pocket',
      };
    await render(tester, AuthScreen(session));
    expect(find.text('Welcome back'), findsOneWidget);
    expect(find.text('Sign in'), findsOneWidget);
    await expectLater(
      find.byType(Scaffold),
      matchesGoldenFile('goldens/login-phone.png'),
    );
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
    expect(find.text('Due today'), findsOneWidget);
    expect(find.text('Review invoice'), findsOneWidget);
    expect(find.text('More'), findsOneWidget);
    await expectLater(
      find.byType(Scaffold),
      matchesGoldenFile('goldens/dashboard-phone.png'),
    );
  });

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
      : const Size(390, 844);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      theme: appTheme(
        const Color(0xff4f46e5),
        variant == 'dark' ? Brightness.dark : Brightness.light,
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
  await tester.pump();
}

class _PreviewSession extends Session {
  _PreviewSession() {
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
        'leads': {'create': true},
      },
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
  }) async => switch (path) {
    'me' => {'id': 1, 'name': 'Aman Kumar'},
    'flutter/v1/dashboard' => {
      'widgets': [
        {
          'report_id': 1,
          'title': 'Revenue trend',
          'visualization': 'line',
          'totals': {'revenue': 'USD 28,540', 'outstanding': 'USD 4,280'},
          'chart': {
            'series': [
              {'field': 'v0', 'key': 'revenue', 'label': 'Revenue'},
            ],
            'data': [
              {'label': 'Oct', 'v0': 8200},
              {'label': 'Nov', 'v0': 7800},
              {'label': 'Dec', 'v0': 12540},
            ],
          },
        },
      ],
      'due_today': [
        {'id': 1, 'title': 'Review invoice'},
      ],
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
