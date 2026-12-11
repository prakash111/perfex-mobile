import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:perfex_mobile/app/theme.dart';
import 'package:perfex_mobile/core/extension_registry.dart';
import 'package:perfex_mobile/core/session.dart';
import 'package:perfex_mobile/data/cache.dart';
import 'package:perfex_mobile/extensions/mobile_parity/automations_screens.dart';
import 'package:perfex_mobile/extensions/mobile_parity/mobile_parity_client.dart';
import 'package:perfex_mobile/extensions/mobile_parity/mobile_parity_extension.dart';
import 'package:perfex_mobile/extensions/mobile_parity/more_and_search_screens.dart';
import 'package:perfex_mobile/extensions/mobile_parity/onboarding_screens.dart';
import 'package:perfex_mobile/extensions/mobile_parity/p2_collaboration_and_modules.dart';
import 'package:perfex_mobile/extensions/mobile_parity/payments_screens.dart';
import 'package:perfex_mobile/extensions/mobile_parity/profile_workspace_screen.dart';
import 'package:perfex_mobile/extensions/mobile_parity/schema_module_screen.dart';
import 'package:perfex_mobile/extensions/mobile_parity/users_screens.dart';
import 'package:perfex_mobile/i18n/app_strings.dart';

class _FakeCache implements DeviceCache {
  final values = <String, Object?>{};
  @override
  Future<void> clear() async => values.clear();
  @override
  Future<void> put(String key, Object? data) async => values[key] = data;
  @override
  Future<Object?> read(String key) async => values[key];
}

class _ParityTestSession extends Session {
  _ParityTestSession() : super(openCache: (_) async => _FakeCache()) {
    stage = Stage.ready;
    server = 'https://crm.zoomnearby.com';
    bootstrap = {
      'name': 'Zoom CRM',
      'currency': 'INR',
      'locale': 'en',
      'staff': {'id': 1, 'name': 'Aarav Shah'},
      'menu': [
        {'name': 'leads', 'label': 'Leads'},
        {'name': 'invoices', 'label': 'Invoices'},
      ],
      'permissions': {
        'leads': {'view_any': true, 'create': true},
        'invoices': {'view_any': true, 'create': true},
      },
    };
  }

  final List<({String path, String method, Json? data, Json? query})> requests =
      [];
  List<String> pins = ['payments'];
  bool automationEnabled = false;
  bool clearCalled = false;

  @override
  Future<void> clear({bool preserveBiometricState = false}) async {
    clearCalled = true;
    await vault.delete(key: 'session');
  }

  @override
  Future<dynamic> call(
    String path, {
    String method = 'GET',
    Json? data,
    Json? query,
    bool auth = true,
    dynamic options,
    dynamic cancelToken,
  }) async {
    requests.add((path: path, method: method, data: data, query: query));
    if (path == 'flutter/v1/auth/login') {
      return {
        'access_token': 'test-access-token',
        'refresh_token': 'test-refresh-token',
        'expires_in': 3600,
      };
    }
    if (path == 'flutter/v1/bootstrap') {
      return bootstrap;
    }
    if (path == 'mobile/nav') {
      return {
        'min_app_version': '1.0.0',
        'workspace': {
          'name': 'Zoom CRM',
          'currency': 'INR',
          'server_url': 'https://crm.zoomnearby.com',
        },
        'pins': pins,
        'groups': [
          {'key': 'getting_started', 'label': 'Getting started'},
          {'key': 'finance', 'label': 'Finance'},
          {'key': 'operations', 'label': 'Tools & Administration'},
        ],
        'items': [
          {
            'key': 'leads',
            'group': 'getting_started',
            'label': 'Leads',
            'icon': 'funnel',
            'badge_count': 0,
          },
          {
            'key': 'payments',
            'group': 'finance',
            'label': 'Payments',
            'icon': 'banknotes',
            'badge_count': 2,
          },
          {
            'key': 'users',
            'group': 'operations',
            'label': 'Users',
            'icon': 'users',
            'badge_count': 0,
          },
        ],
        'quick_create': [
          {'key': 'leads', 'label': 'New Lead', 'icon': 'funnel'},
          {'key': 'payments', 'label': 'Record Payment', 'icon': 'banknotes'},
        ],
        'settings_sections': [
          {
            'id': 'finance',
            'label': 'Finance',
            'entries': [
              {
                'id': 'billing',
                'key': 'billing',
                'label': 'Billing',
                'description': 'Billing settings',
                'icon': 'banknotes',
                'path': '/admin/settings/billing',
              },
            ],
          },
        ],
      };
    }
    if (path == 'mobile/nav/pins' && method == 'POST') {
      pins = [
        for (final p in (data?['pins'] as List? ?? const [])) p.toString(),
      ];
      return {'pins': pins};
    }
    if (path == 'mobile/payments') {
      return {
        'data': [
          {
            'id': 11,
            'invoice_id': 9,
            'invoice_number': 'INV-0009',
            'customer_name': 'Acme Pvt Ltd',
            'amount': 2500,
            'formatted_amount': '₹2,500.00',
            'currency': 'INR',
            'payment_date': '2026-12-06',
            'payment_method': 'Bank Transfer',
            'status': 'processed',
            'status_label': 'Processed',
          },
        ],
        'summary': {
          'count': 1,
          'total_amount': 2500,
          'formatted_total': '₹2,500.00',
        },
      };
    }
    if (path == 'mobile/payments/options') {
      return {
        'payment_methods': [
          {'id': 1, 'name': 'Bank Transfer'},
          {'id': 2, 'name': 'UPI'},
        ],
      };
    }
    if (path == 'mobile/payments' && method == 'POST') {
      return {'id': 12, ...?data};
    }
    if (path == 'mobile/users') {
      return {
        'data': [
          {
            'id': 1,
            'name': 'Aarav Shah',
            'email': 'aarav@zoomnearby.com',
            'is_active': true,
            'super_admin': true,
            'roles': ['Admin'],
          },
        ],
      };
    }
    if (path == 'mobile/users/options') {
      return {
        'roles': [
          {'id': 1, 'name': 'Admin'},
        ],
        'teams': const [],
        'can_grant_super_admin': true,
      };
    }
    if (path == 'mobile/automations') {
      return {
        'data': [
          {
            'id': 3,
            'name': 'Notify Owner on Lead',
            'subject_key': 'leads',
            'enabled': automationEnabled,
            'executions_count': 7,
          },
        ],
      };
    }
    if (path == 'mobile/automations/options') {
      return {
        'subjects': [
          {'key': 'leads', 'label': 'Leads'},
        ],
        'triggers': [
          {'key': 'record-created', 'name': 'Record Created'},
        ],
        'actions': [
          {'key': 'notify-users', 'name': 'Notify Users'},
        ],
      };
    }
    if (path == 'mobile/automations/3/toggle') {
      automationEnabled = data?['enabled'] == true;
      return {'id': 3, 'enabled': automationEnabled};
    }
    if (path == 'mobile/onboarding') {
      return {
        'completed': false,
        'percent': 50,
        'completed_count': 1,
        'total_count': 2,
        'steps': [
          {
            'key': 'company',
            'title': 'Company Details',
            'description': 'Set company profile',
            'skippable': true,
            'status': 'completed',
            'fields': const [],
          },
          {
            'key': 'billing',
            'title': 'Billing Setup',
            'description': 'Configure invoice defaults',
            'skippable': true,
            'status': 'pending',
            'fields': const [],
          },
        ],
      };
    }
    if (path == 'mobile/profile') {
      if (method == 'PATCH') {
        return {'user': data};
      }
      return {
        'user': {
          'id': 1,
          'name': 'Aarav Shah',
          'email': 'aarav@zoomnearby.com',
          'locale': 'en',
          'timezone': 'Asia/Kolkata',
          'date_format': 'Y-m-d',
          'time_format': 'H:i',
          'start_page': 'dashboard',
          'email_signature': 'Thanks!',
        },
        'options': {
          'locales': [
            {'value': 'en', 'label': 'English'},
          ],
          'timezones': ['Asia/Kolkata', 'UTC'],
          'date_formats': ['Y-m-d', 'd/m/Y'],
          'time_formats': ['H:i', 'g:i A'],
          'start_pages': [
            {'id': 'dashboard', 'label': 'Dashboard'},
          ],
        },
      };
    }
    if (path.endsWith('/notes')) {
      if (method == 'POST') {
        return {
          'id': 44,
          'body': data?['body'] ?? '',
          'is_pinned': false,
          'user': {'id': 1, 'name': 'Aarav Shah'},
        };
      }
      return {
        'data': [
          {
            'id': 1,
            'body': 'Initial call completed',
            'is_pinned': true,
            'user': {'id': 1, 'name': 'Aarav Shah'},
          },
        ],
      };
    }
    if (path.endsWith('/comments')) {
      return {
        'data': [
          {
            'id': 2,
            'author_name': 'Aarav Shah',
            'body': {
              'type': 'doc',
              'content': [
                {
                  'type': 'paragraph',
                  'content': [
                    {'type': 'text', 'text': 'Proposal sent cleanly'},
                  ],
                },
              ],
            },
          },
        ],
      };
    }
    if (path.endsWith('/attachments') || path.endsWith('/activity')) {
      return {'data': const []};
    }
    return const {};
  }
}

Widget _wrap(Widget child) => MaterialApp(
  theme: appTheme(zoomViolet, Brightness.light),
  builder: (context, child) => AppLanguageBoundary(child: child!),
  home: child,
);

void main() {
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    AppExtensionRegistry.instance.reset();
    MobileParityState.instance.clearRuntimeCaches();
    MobileParityState.instance.killSwitched = false;
  });

  testWidgets('extension registry falls back cleanly when disabled', (
    tester,
  ) async {
    final session = _ParityTestSession();
    registerMobileParityExtension();
    expect(
      AppExtensionRegistry.instance.widgetSlots(
        'dashboard_top',
        _FakeBuildContext(),
        session,
      ),
      isEmpty,
    );

    await AppExtensionRegistry.instance.sync(session);
    AppExtensionRegistry.instance.enabled = false;
    await tester.pumpWidget(
      _wrap(
        Builder(
          builder: (ctx) => Container(
            child:
                AppExtensionRegistry.instance.sectionOverride(
                  'more',
                  ctx,
                  session,
                ) ??
                const Text('Core Fallback More'),
          ),
        ),
      ),
    );
    expect(find.text('Core Fallback More'), findsOneWidget);
  });

  testWidgets('More translates connector labels and searches in French', (
    tester,
  ) async {
    final session = _ParityTestSession();
    await MobileParityState.instance.sync(session);
    await tester.runAsync(() => AppStrings.delegate.load(const Locale('fr')));
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme(zoomViolet, Brightness.light),
        locale: const Locale('fr'),
        supportedLocales: AppStrings.supportedLocales,
        localizationsDelegates: const [
          AppStrings.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        builder: (context, child) => AppLanguageBoundary(child: child!),
        home: Scaffold(body: ParityMoreScreen(session: session)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Premiers pas'), findsOneWidget);
    expect(find.text('Paiements'), findsWidgets);
    expect(find.text('Getting started'), findsNothing);
    expect(find.text('Payments'), findsNothing);

    await tester.enterText(find.byType(TextField).first, 'paiement');
    await tester.pumpAndSettle();
    expect(find.text('Paiements'), findsWidgets);
    expect(find.text('Premiers pas'), findsNothing);
  });

  testWidgets(
    'Phase 2 dynamic More renders groups, pins, search, and Core settings sections without Web Only badges',
    (tester) async {
      final session = _ParityTestSession();
      await MobileParityState.instance.sync(session);
      await tester.pumpWidget(
        _wrap(Scaffold(body: ParityMoreScreen(session: session))),
      );
      await tester.pumpAndSettle();

      expect(find.text('Pinned Favorites'), findsOneWidget);
      expect(find.text('Getting started'), findsOneWidget);
      expect(find.text('Finance'), findsWidgets);
      expect(find.text('Payments'), findsWidgets);
      expect(find.text('Desktop / Web Only'), findsNothing);
      await tester.scrollUntilVisible(
        find.text('Billing'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Billing'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.byType(TextField),
        -200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.enterText(find.byType(TextField), 'Payments');
      await tester.pump();
      expect(find.text('Payments'), findsWidgets);
      expect(find.text('Users'), findsNothing);
    },
  );

  testWidgets(
    'Phase 2 SchemaRecordFormWizard hides internal keys and splits >6 fields into steps',
    (tester) async {
      final session = _ParityTestSession();
      final fields = [
        for (var i = 1; i <= 7; i++)
          {'attribute': 'field_$i', 'type': 'text', 'label': 'Field $i'},
        {
          'attribute': 'is_compound',
          'type': 'boolean',
          'label': 'Internal Compound',
        },
        {
          'attribute': 'description',
          'type': 'editor',
          'rich_text': true,
          'label': 'Description',
        },
      ];
      await tester.pumpWidget(
        _wrap(
          SchemaRecordFormWizard(
            session: session,
            moduleKey: 'leads',
            label: 'Lead',
            fields: fields,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Field 1'), findsOneWidget);
      expect(find.text('Internal Compound'), findsNothing);
      expect(find.textContaining('Continue (1/2)'), findsOneWidget);

      await tester.tap(find.textContaining('Continue (1/2)'));
      await tester.pumpAndSettle();
      expect(find.text('Description'), findsOneWidget);
      expect(find.text('Create'), findsOneWidget);
    },
  );

  testWidgets(
    'P0 Payments, Users, Automations, and Onboarding screens render and mutate cleanly',
    (tester) async {
      final session = _ParityTestSession();

      await tester.pumpWidget(_wrap(PaymentsListScreen(session: session)));
      await tester.pumpAndSettle();
      expect(find.text('₹2,500.00'), findsWidgets);
      expect(find.textContaining('INV-0009'), findsOneWidget);

      await tester.pumpWidget(_wrap(UsersListScreen(session: session)));
      await tester.pumpAndSettle();
      expect(find.text('Aarav Shah'), findsOneWidget);
      expect(find.text('Active'), findsWidgets);

      await tester.pumpWidget(_wrap(AutomationsListScreen(session: session)));
      await tester.pumpAndSettle();
      expect(find.text('Notify Owner on Lead'), findsOneWidget);
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      expect(session.automationEnabled, isTrue);

      await tester.pumpWidget(
        _wrap(OnboardingChecklistScreen(session: session)),
      );
      await tester.pumpAndSettle();
      expect(find.text('Company Details'), findsOneWidget);
      expect(find.text('Billing Setup'), findsOneWidget);
    },
  );

  testWidgets('P1 Profile and Logout revoke push device before auth/logout', (
    tester,
  ) async {
    final session = _ParityTestSession();
    await session.login('aarav@zoomnearby.com', 'password123');
    session.requests.clear();
    await tester.pumpWidget(_wrap(ProfilePreferencesScreen(session: session)));
    await tester.pumpAndSettle();

    expect(find.text('Aarav Shah'), findsWidgets);
    await tester.scrollUntilVisible(
      find.text('Asia/Kolkata'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Asia/Kolkata'), findsOneWidget);

    await session.logout();
    expect(session.clearCalled, isTrue);
    final paths = [for (final r in session.requests) '${r.method}:${r.path}'];
    expect(
      paths,
      containsAllInOrder([
        'DELETE:flutter/v1/devices',
        'POST:flutter/v1/auth/logout',
      ]),
    );
  });

  testWidgets('P2 RecordCollabSlot loads notes & rich-text comments cleanly', (
    tester,
  ) async {
    final session = _ParityTestSession();
    await tester.pumpWidget(
      _wrap(
        Scaffold(
          body: SingleChildScrollView(
            child: RecordCollabSlot(
              session: session,
              resource: 'leads',
              recordId: '5',
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Initial call completed'), findsOneWidget);
    await tester.tap(find.text('Comments (1)'));
    await tester.pumpAndSettle();
    expect(find.text('Proposal sent cleanly'), findsOneWidget);
  });
}

class _FakeBuildContext extends BuildContext {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
