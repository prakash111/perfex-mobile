import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:perfex_mobile/app/theme.dart';
import 'package:perfex_mobile/core/session.dart';
import 'package:perfex_mobile/data/cache.dart';
import 'package:perfex_mobile/extensions/mobile_parity/onboarding_screens.dart';

class _MemCache implements DeviceCache {
  final Map<String, Object?> _data = {};

  @override
  Future<void> clear() async => _data.clear();

  @override
  Future<Object?> read(String key) async => _data[key];

  @override
  Future<void> put(String key, Object? data) async {
    _data[key] = data;
  }
}

class _OnboardingParitySession extends Session {
  _OnboardingParitySession() {
    stage = Stage.ready;
    cache = _MemCache();
    bootstrap = {
      'staff': {
        'id': 1,
        'name': 'Alex Admin',
        'email': 'alex@zoomnearby.com',
        'super_admin': true,
      },
      'currency': 'INR',
      'timezone': 'Asia/Kolkata',
    };
  }

  bool schedulerRunning = false;
  bool mailConfigured = false;
  String? mailDriver;
  String fromEmail = '';
  String fromName = 'Zoom CRM';

  final Map<String, String> stepStatus = {
    'welcome': 'pending',
    'scheduler': 'pending',
    'company': 'pending',
    'mail': 'pending',
    'localization': 'pending',
    'teams': 'pending',
    'invite': 'pending',
    'billing': 'pending',
    'finish': 'pending',
  };

  final List<Json> teams = [
    {
      'id': 1,
      'name': 'Default Team',
      'user_id': 1,
      'manager_name': 'Alex Admin',
      'is_default': true,
      'members_count': 1,
      'member_ids': <int>[1],
    },
  ];

  final List<Json> invitations = [];
  final List<(String method, String path, Json? data)> calls = [];
  int _nextId = 10;
  bool completedAll = false;

  // Simulates empty defaults for localization to test client fallbacks too.
  bool omitLocalizationDefaults = false;

  Json buildPayload() {
    final highlights = [
      {
        'key': 'scheduler',
        'title': 'Scheduler',
        'description': 'Run scheduled tasks with a cron job.',
        'icon': 'clock',
        'status': stepStatus['scheduler'],
      },
      {
        'key': 'company',
        'title': 'Company profile',
        'description': 'Used on invoices, emails and the public portal.',
        'icon': 'building-office-2',
        'status': stepStatus['company'],
      },
      {
        'key': 'mail',
        'title': 'Email',
        'description': 'Configure how the application sends emails.',
        'icon': 'envelope',
        'status': stepStatus['mail'],
      },
      {
        'key': 'localization',
        'title': 'Localization',
        'description': 'Default locale, and date/time formats.',
        'icon': 'globe-alt',
        'status': stepStatus['localization'],
      },
      {
        'key': 'teams',
        'title': 'Teams',
        'description': 'Group users into teams with a manager and members.',
        'icon': 'user-group',
        'status': stepStatus['teams'],
      },
      {
        'key': 'invite',
        'title': 'Invite users',
        'description':
            'Send invitations to the people who will work in the CRM.',
        'icon': 'user-plus',
        'status': stepStatus['invite'],
      },
      {
        'key': 'billing',
        'title': 'Billing defaults',
        'description':
            'Set your base currency, fiscal year, and default tax and payment settings.',
        'icon': 'currency-dollar',
        'status': stepStatus['billing'],
      },
    ];

    final steps = [
      {
        'key': 'welcome',
        'title': 'Overview',
        'description': 'This setup covers workspace configuration.',
        'icon': 'information-circle',
        'skippable': false,
        'status': stepStatus['welcome'],
        'fields': const <Json>[],
        'meta': {
          'what_youll_set_up': 'What you will set up',
          'skip_note': 'You can skip optional steps.',
          'highlights': highlights,
        },
      },
      {
        'key': 'scheduler',
        'title': 'Scheduler',
        'description': 'Run scheduled tasks with a cron job.',
        'icon': 'clock',
        'skippable': true,
        'status': schedulerRunning ? 'completed' : stepStatus['scheduler'],
        'already_completed': schedulerRunning,
        'incomplete_message':
            'The scheduler has not run yet. Add the cron entry, or skip this step for now.',
        'fields': const <Json>[],
        'meta': {
          'cron_entry': '* * * * * php artisan schedule:run >> /dev/null 2>&1',
          'is_running': schedulerRunning,
          'last_run_human': schedulerRunning
              ? 'Last run 1 minute ago'
              : 'The scheduler has not run yet. This updates once the cron entry runs it.',
        },
      },
      {
        'key': 'company',
        'title': 'Company profile',
        'description': 'Used on invoices, emails and the public portal.',
        'icon': 'building-office-2',
        'skippable': true,
        'status': stepStatus['company'],
        'fields': [
          {
            'type': 'text',
            'name': 'company_name',
            'label': 'Company name',
            'required': true,
            'default': 'ZoomNearby CRM',
          },
          {
            'type': 'textarea',
            'name': 'billing_company_information',
            'label': 'Company information',
            'required': true,
            'default': 'ZoomNearby Pvt Ltd',
          },
          {
            'type': 'country',
            'name': 'company_country',
            'label': 'Country',
            'required': true,
            'default': 'IN',
            'options': [
              {'value': 'IN', 'label': 'India'},
              {'value': 'US', 'label': 'United States'},
            ],
          },
        ],
        'meta': const <String, dynamic>{},
      },
      {
        'key': 'mail',
        'title': 'Email',
        'description': 'Configure how the application sends emails.',
        'icon': 'envelope',
        'skippable': true,
        'status': mailConfigured ? 'completed' : stepStatus['mail'],
        'already_completed': mailConfigured,
        'incomplete_message': 'Mail is not configured yet.',
        'fields': const <Json>[],
        'meta': {
          'configured': mailConfigured,
          'configured_driver': mailDriver,
          'sends_with_environment': false,
          'status_text': mailConfigured
              ? 'Mail is sent via SMTP.'
              : 'Mail is not configured yet.',
          'from_email': fromEmail,
          'from_name': fromName,
          'available_drivers': [
            {
              'key': 'smtp',
              'name': 'SMTP',
              'fields': [
                {
                  'key': 'smtp_host',
                  'label': 'SMTP Host',
                  'type': 'text',
                  'required': true,
                  'value': '',
                },
                {
                  'key': 'smtp_port',
                  'label': 'SMTP Port',
                  'type': 'number',
                  'required': true,
                  'value': '587',
                },
              ],
            },
          ],
        },
      },
      {
        'key': 'localization',
        'title': 'Localization',
        'description': 'Default locale, and date/time formats.',
        'icon': 'globe-alt',
        'skippable': true,
        'status': stepStatus['localization'],
        'fields': [
          {
            'type': 'select',
            'name': 'locale',
            'label': 'Locale',
            'required': true,
            'default': omitLocalizationDefaults ? null : 'en',
            'options': omitLocalizationDefaults
                ? null
                : [
                    {'value': 'en', 'label': 'English (en)'},
                    {'value': 'fr', 'label': 'French (fr)'},
                  ],
          },
          {
            'type': 'select',
            'name': 'company_timezone',
            'label': 'Company timezone',
            'required': true,
            'default': omitLocalizationDefaults ? '' : 'Asia/Kolkata',
            'options': omitLocalizationDefaults
                ? null
                : [
                    {'value': 'UTC', 'label': 'UTC'},
                    {'value': 'Asia/Kolkata', 'label': 'Asia/Kolkata'},
                  ],
          },
          {
            'type': 'select',
            'name': 'date_format',
            'label': 'Date format',
            'required': true,
            'default': 'd MMM yyyy',
            'options': [
              {'value': 'd MMM yyyy', 'label': 'd MMM yyyy'},
            ],
          },
          {
            'type': 'select',
            'name': 'time_format',
            'label': 'Time format',
            'required': true,
            'default': 'H:i',
            'options': [
              {'value': 'H:i', 'label': 'H:i'},
            ],
          },
        ],
        'meta': const <String, dynamic>{},
      },
      {
        'key': 'teams',
        'title': 'Teams',
        'description': 'Group users into teams with a manager and members.',
        'icon': 'user-group',
        'skippable': true,
        'status': stepStatus['teams'],
        'fields': const <Json>[],
        'meta': {
          'teams': teams,
          'users': [
            {'id': 1, 'value': 1, 'name': 'Alex Admin', 'label': 'Alex Admin'},
            {'id': 2, 'value': 2, 'name': 'Maya Staff', 'label': 'Maya Staff'},
          ],
        },
      },
      {
        'key': 'invite',
        'title': 'Invite users',
        'description': 'Send invitations to people who work in the CRM.',
        'icon': 'user-plus',
        'skippable': true,
        'status': stepStatus['invite'],
        'fields': const <Json>[],
        'meta': {
          'invitations': invitations,
          'available_roles': [
            {'value': 'Sales Rep', 'label': 'Sales Rep'},
          ],
          'available_teams': [
            for (final t in teams)
              {'id': t['id'], 'value': t['id'], 'name': t['name']},
          ],
        },
      },
      {
        'key': 'billing',
        'title': 'Billing defaults',
        'description': 'Set base currency, fiscal year, tax & payment terms.',
        'icon': 'currency-dollar',
        'skippable': true,
        'status': stepStatus['billing'],
        'fields': [
          {
            'type': 'currency',
            'name': 'billing_base_currency',
            'label': 'Base currency',
            'required': true,
            'default': 'INR',
            'options': [
              {'value': 'INR', 'label': 'INR — Indian Rupee'},
              {'value': 'USD', 'label': 'USD — US Dollar'},
            ],
          },
          {
            'type': 'text',
            'name': 'billing_fiscal_year_start',
            'label': 'Fiscal year start (MM-DD)',
            'required': false,
            'default': '04-01',
          },
          {
            'type': 'select',
            'name': 'billing_default_tax_type',
            'label': 'Default tax type',
            'required': true,
            'default': 'tax_exclusive',
            'options': [
              {'value': 'tax_exclusive', 'label': 'Tax exclusive'},
              {'value': 'tax_inclusive', 'label': 'Tax inclusive'},
            ],
          },
          {
            'type': 'select',
            'name': 'billing_default_payment_terms',
            'label': 'Default payment terms',
            'required': true,
            'default': 'net_30',
            'options': [
              {'value': 'net_30', 'label': 'Net 30'},
              {'value': 'net_45', 'label': 'Net 45'},
            ],
          },
        ],
        'meta': const <String, dynamic>{},
      },
      {
        'key': 'finish',
        'title': 'Done',
        'description': 'Setup is complete.',
        'icon': 'check-circle',
        'skippable': false,
        'status': stepStatus['finish'],
        'fields': const <Json>[],
        'meta': {
          'body': 'The settings from this setup are saved.',
          'next_actions': [
            {
              'destination': 'users',
              'icon': 'users',
              'title': 'Manage users',
              'description': 'Review users and roles.',
            },
          ],
        },
      },
    ];

    final completedCount = steps
        .where((s) => s['status'] == 'completed')
        .length;
    return {
      'completed': completedAll,
      'percent': ((completedCount / steps.length) * 100).round(),
      'completed_count': completedCount,
      'total_count': steps.length,
      'steps': steps,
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
  }) async {
    final clean = path.replaceFirst(RegExp(r'^/'), '');
    calls.add((method, clean, data));

    if (clean == 'mobile/onboarding') {
      return buildPayload();
    }
    if (clean.startsWith('mobile/onboarding/steps/') &&
        clean.endsWith('/complete')) {
      final key = clean.split('/')[3];
      if (key == 'scheduler' && !schedulerRunning) {
        throw DioException(
          requestOptions: RequestOptions(path: clean),
          response: Response(
            requestOptions: RequestOptions(path: clean),
            statusCode: 422,
            data: {
              'message':
                  'The scheduler has not run yet. Add the cron entry, or skip this step for now.',
            },
          ),
        );
      }
      if (key == 'mail' && !mailConfigured) {
        throw DioException(
          requestOptions: RequestOptions(path: clean),
          response: Response(
            requestOptions: RequestOptions(path: clean),
            statusCode: 422,
            data: {'message': 'Mail is not configured yet.'},
          ),
        );
      }
      stepStatus[key] = 'completed';
      return buildPayload();
    }
    if (clean.startsWith('mobile/onboarding/steps/') &&
        clean.endsWith('/skip')) {
      final key = clean.split('/')[3];
      stepStatus[key] = 'skipped';
      return buildPayload();
    }
    if (clean == 'mobile/onboarding/mail') {
      mailDriver = data?['driver']?.toString() ?? 'smtp';
      fromEmail = data?['from_email']?.toString() ?? 'ops@zoomnearby.com';
      fromName = data?['from_name']?.toString() ?? 'Zoom CRM';
      mailConfigured = true;
      stepStatus['mail'] = 'completed';
      return buildPayload();
    }
    if (clean == 'mobile/onboarding/teams' && method == 'POST') {
      final id = _nextId++;
      teams.add({
        'id': id,
        'name': data?['name'] ?? 'Team',
        'user_id': data?['user_id'] ?? 1,
        'manager_name': 'Alex Admin',
        'is_default': data?['is_default'] == true,
        'members_count': (data?['members'] as List? ?? const []).length,
        'member_ids': data?['members'] ?? <int>[],
      });
      return buildPayload();
    }
    if (clean == 'mobile/onboarding/invitations' && method == 'POST') {
      for (final e in (data?['emails'] as List? ?? const [])) {
        invitations.add({
          'id': _nextId++,
          'email': e.toString(),
          'roles': data?['roles'] ?? const [],
          'expired': false,
          'created_human': 'just now',
        });
      }
      return buildPayload();
    }
    if (clean == 'mobile/onboarding/finish') {
      stepStatus['finish'] = 'completed';
      completedAll = true;
      return buildPayload();
    }
    return <String, dynamic>{};
  }
}

Widget _wrap(Widget child) =>
    MaterialApp(theme: appTheme(zoomViolet, Brightness.dark), home: child);

void main() {
  testWidgets('Review steps matches the full-width Overview footer', (
    tester,
  ) async {
    final session = _OnboardingParitySession()..completedAll = true;
    final draftValues = <String, Map<String, dynamic>>{};
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 640);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(_wrap(OnboardingChecklistScreen(session: session)));
    await tester.pumpAndSettle();
    final review = tester.getRect(
      find.widgetWithText(FilledButton, 'Review steps'),
    );
    expect(review.left, 16);
    expect(review.right, 344);

    await tester.pumpWidget(
      _wrap(
        OnboardingStepWizardScreen(
          session: session,
          initialData: session.buildPayload(),
          initialIndex: 0,
          draftValuesByStep: draftValues,
        ),
      ),
    );
    await tester.pumpAndSettle();
    final getStarted = tester.getRect(
      find.widgetWithText(FilledButton, 'Get started'),
    );
    expect(getStarted, review);
  });

  testWidgets(
    'Workspace Setup Home card and 9-step Checklist compute matching real completion counts and never inflate skipped steps',
    (tester) async {
      final session = _OnboardingParitySession()
        ..stepStatus['billing'] = 'completed'
        ..stepStatus['scheduler'] = 'skipped';

      await tester.pumpWidget(
        _wrap(Scaffold(body: OnboardingDashboardCard(session: session))),
      );
      await tester.pumpAndSettle();

      // 1 completed out of 9 visible steps -> 11%, 1/9 (skipped scheduler excluded from completed)
      expect(find.text('Workspace Setup (11%)'), findsOneWidget);
      expect(find.text('1/9'), findsOneWidget);

      await tester.pumpWidget(
        _wrap(OnboardingChecklistScreen(session: session)),
      );
      await tester.pumpAndSettle();
      expect(find.text('1 of 9 steps complete'), findsOneWidget);
      expect(find.text('11%'), findsOneWidget);

      // Step 1 Overview shows "What you will set up" checklist items
      await tester.tap(find.text('Overview'));
      await tester.pumpAndSettle();
      expect(find.text('Step 1 of 9'), findsOneWidget);
      expect(find.text('What you will set up'), findsOneWidget);
      expect(find.text('Scheduler'), findsOneWidget);
      expect(find.text('Company profile'), findsOneWidget);
      expect(find.text('Billing defaults'), findsOneWidget);
      await tester.tap(find.text('Get started'));
      await tester.pumpAndSettle();

      // Now 2 completed out of 9 -> 22%; Step 2 Scheduler blocks fake completion without cron
      expect(find.text('Step 2 of 9'), findsOneWidget);
      expect(find.text('22%'), findsOneWidget);
      expect(find.textContaining('php artisan schedule:run'), findsOneWidget);
      await tester.tap(find.text('Check and continue'));
      await tester.pumpAndSettle();
      expect(find.text('Step 2 of 9'), findsOneWidget);
      expect(find.textContaining('scheduler has not run yet'), findsWidgets);

      // Skip Scheduler -> stays 22% (2/9), never marked completed
      await tester.tap(find.text('Skip for now'));
      await tester.pumpAndSettle();
      expect(find.text('Step 3 of 9'), findsOneWidget);
      expect(find.text('22%'), findsOneWidget);

      // Step 3 Company profile shows human country label 'India' and defaults
      expect(find.text('ZoomNearby CRM'), findsOneWidget);
      expect(find.text('India'), findsOneWidget);
      await tester.tap(find.text('Save and continue'));
      await tester.pumpAndSettle();

      // Step 4 Email configures driver & From email interactively
      expect(find.text('Step 4 of 9'), findsOneWidget);
      await tester.enterText(
        find.widgetWithText(TextField, 'SMTP Host *'),
        'smtp.zoomnearby.com',
      );
      await tester.ensureVisible(
        find.widgetWithText(TextField, 'From email *'),
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'From email *'),
        'crm@zoomnearby.com',
      );
      await tester.ensureVisible(find.text('Save Email Settings'));
      await tester.tap(find.text('Save Email Settings'));
      await tester.pumpAndSettle();
      expect(find.text('Mail is sent via SMTP.'), findsOneWidget);
      await tester.tap(find.text('Save and continue'));
      await tester.pumpAndSettle();

      // Step 5 Localization pre-binds locale & timezone cleanly
      expect(find.text('Step 5 of 9'), findsOneWidget);
      expect(find.text('English (en)'), findsOneWidget);
      expect(find.text('Asia/Kolkata'), findsOneWidget);
      await tester.tap(find.text('Save and continue'));
      await tester.pumpAndSettle();

      // Step 6 Teams creates a new team interactively
      expect(find.text('Step 6 of 9'), findsOneWidget);
      expect(find.text('Default Team'), findsOneWidget);
      await tester.tap(find.text('Add team'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Team name *'),
        'Sales Ops',
      );
      await tester.tap(find.text('Create team'));
      await tester.pumpAndSettle();
      expect(find.text('Sales Ops'), findsOneWidget);
      await tester.tap(find.text('Save and continue'));
      await tester.pumpAndSettle();

      // Step 7 Invite users sends invitation and lists it
      expect(find.text('Step 7 of 9'), findsOneWidget);
      await tester.enterText(
        find.widgetWithText(TextField, 'Email address(es) *'),
        'maya@zoomnearby.com',
      );
      await tester.ensureVisible(find.text('Send invitations'));
      await tester.tap(find.text('Send invitations'));
      await tester.pumpAndSettle();
      expect(find.text('maya@zoomnearby.com'), findsOneWidget);
      await tester.tap(find.text('Save and continue'));
      await tester.pumpAndSettle();

      // Step 8 Billing defaults renders human-readable labels and submits keys
      expect(find.text('Step 8 of 9'), findsOneWidget);
      expect(find.text('INR — Indian Rupee'), findsOneWidget);
      expect(find.text('Tax exclusive'), findsOneWidget);
      expect(find.text('Net 30'), findsOneWidget);
      await tester.tap(find.text('Save and continue'));
      await tester.pumpAndSettle();

      final billingCall = session.calls
          .where((c) => c.$2 == 'mobile/onboarding/steps/billing/complete')
          .single;
      expect(
        billingCall.$3?['data']?['billing_default_tax_type'],
        'tax_exclusive',
      );
      expect(
        billingCall.$3?['data']?['billing_default_payment_terms'],
        'net_30',
      );

      // Step 9 Done shows next actions and Save and complete
      expect(find.text('Step 9 of 9'), findsOneWidget);
      expect(find.text('Manage users'), findsOneWidget);
      await tester.tap(find.text('Save and complete'));
      await tester.pumpAndSettle();

      expect(session.completedAll, isTrue);
    },
  );

  testWidgets(
    'Localization fallback options & defaults prevent empty Locale and Timezone even when backend omits options',
    (tester) async {
      final session = _OnboardingParitySession()
        ..omitLocalizationDefaults = true;
      final data = session.buildPayload();
      final draftValues = <String, Map<String, dynamic>>{};

      await tester.pumpWidget(
        _wrap(
          OnboardingStepWizardScreen(
            session: session,
            initialData: data,
            initialIndex: 4, // Localization step
            draftValuesByStep: draftValues,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('English (en)'), findsOneWidget);
      expect(find.text('Asia/Kolkata'), findsOneWidget);
      expect(find.textContaining('Required:'), findsNothing);
    },
  );
}
