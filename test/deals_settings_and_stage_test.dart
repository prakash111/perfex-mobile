import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:perfex_mobile/app/form.dart';
import 'package:perfex_mobile/core/session.dart';
import 'package:perfex_mobile/data/repository.dart';
import 'package:perfex_mobile/extensions/mobile_parity/mobile_parity_client.dart';
import 'package:perfex_mobile/extensions/mobile_parity/settings_screen.dart';

class _DealsParityTestSession extends Session {
  _DealsParityTestSession({this.emptyPipelines = false}) {
    stage = Stage.ready;
    bootstrap = {
      'staff': {'id': 1, 'name': 'Alex Admin', 'super_admin': true},
      'currency': 'INR',
      'locale': 'en_IN',
      'timezone': 'Asia/Kolkata',
      'menu': [
        {'name': 'deals', 'label': 'Deals', 'icon': 'briefcase'},
      ],
      'permissions': {
        'deals': {'view_any': true, 'create': true},
      },
    };
  }

  final bool emptyPipelines;
  final calls = <({String method, String path, Json? data, Json? query})>[];

  late List<Json> pipelines = emptyPipelines
      ? <Json>[]
      : <Json>[
          {
            'id': 1,
            'name': 'Sales pipeline',
            'position': 1,
            'is_default': false,
            'allow_probability_override': false,
            'deals_count': 2,
            'stages': [
              {
                'id': 10,
                'pipeline_id': 1,
                'name': 'Qualified',
                'probability': 20,
                'rotting_days': 7,
                'position': 1,
                'color': '#6b7280',
                'deals_count': 2,
              },
              {
                'id': 11,
                'pipeline_id': 1,
                'name': 'Proposal sent',
                'probability': 60,
                'rotting_days': null,
                'position': 2,
                'color': '#6b7280',
                'deals_count': 0,
              },
            ],
          },
          {
            'id': 2,
            'name': 'Enterprise pipeline',
            'position': 2,
            'is_default': true,
            'allow_probability_override': true,
            'deals_count': 1,
            'stages': [
              {
                'id': 20,
                'pipeline_id': 2,
                'name': 'Enterprise Qualified',
                'probability': 25,
                'rotting_days': 14,
                'position': 1,
                'color': '#6b7280',
                'deals_count': 1,
              },
              {
                'id': 21,
                'pipeline_id': 2,
                'name': 'Security Review',
                'probability': 75,
                'rotting_days': 10,
                'position': 2,
                'color': '#6b7280',
                'deals_count': 0,
              },
            ],
          },
        ];

  late List<Json> lostReasons = <Json>[
    {'id': 1, 'name': 'Price', 'position': 1, 'deals_count': 3},
    {'id': 2, 'name': 'Timing', 'position': 2, 'deals_count': 1},
  ];

  bool lostReasonRequired = true;
  bool createOnLeadConversion = true;
  bool wonOnDocAccepted = false;
  bool rottingEnabled = true;

  Json _dealsSettingsSnapshot() {
    final defaultPipe = pipelines
        .where((p) => p['is_default'] == true)
        .firstOrNull;
    final defaultId = defaultPipe?['id'];
    final moveTargets = <Json>[
      for (final p in pipelines)
        for (final s in (p['stages'] as List? ?? const []).whereType<Map>())
          {
            'id': s['id'],
            'value': s['id'],
            'label': '${s['name']} (${p['name']})',
            'name': s['name'],
            'pipeline_id': p['id'],
          },
    ];
    return {
      'page': 'deals',
      'title': 'Deals Settings',
      'description': 'Pipelines, stages, lost reasons and rotting deals.',
      'version': 'v-${pipelines.length}-${lostReasons.length}',
      'permissions': {'can_view': true, 'can_edit': true},
      'groups': [
        {
          'key': 'general',
          'title': 'General',
          'fields': [
            {
              'key': 'default_pipeline_id',
              'label': 'Default pipeline',
              'type': 'select',
              'options_key': 'pipeline_choices',
              'default': defaultId,
            },
            {
              'key': 'deals_lost_reason_required',
              'label': 'Require a reason for lost deals',
              'type': 'boolean',
              'default': true,
            },
            {
              'key': 'deals_create_on_lead_conversion',
              'label': 'Create a deal when converting a lead',
              'type': 'boolean',
              'default': true,
            },
            {
              'key': 'deals_won_on_document_accepted',
              'label': 'Win a deal when its quote is accepted',
              'type': 'boolean',
              'default': false,
            },
            {
              'key': 'deals_rotting_enabled',
              'label': 'Mark idle deals as rotting',
              'type': 'boolean',
              'default': true,
            },
          ],
        },
      ],
      'values': {
        'default_pipeline_id': defaultId,
        'deals_lost_reason_required': lostReasonRequired,
        'deals_create_on_lead_conversion': createOnLeadConversion,
        'deals_won_on_document_accepted': wonOnDocAccepted,
        'deals_rotting_enabled': rottingEnabled,
      },
      'options': {
        'pipelines': pipelines,
        'pipeline_choices': [
          for (final p in pipelines)
            {
              'value': p['id'],
              'label': p['name'],
              'is_default': p['is_default'],
            },
        ],
        'lost_reasons': lostReasons,
        'move_targets': moveTargets,
        'billing_defaults': {
          'base_currency': 'INR',
          'default_tax_type': 'tax_exclusive',
          'default_tax_type_label': 'Tax exclusive',
          'default_discount_type': 'before_tax',
          'default_discount_type_label': 'Before tax',
        },
      },
    };
  }

  List<Json> dealSchemaFields() => [
    {
      'attribute': 'title',
      'label': 'Title',
      'type': 'string',
      'required': true,
    },
    {
      'attribute': 'company_id',
      'label': 'Company',
      'type': 'reference',
      'related_resource': 'companies',
    },
    {
      'attribute': 'contact_id',
      'label': 'Primary contact',
      'type': 'reference',
      'related_resource': 'contacts',
    },
    {
      'attribute': 'value',
      'label': 'Value',
      'type': 'object',
      'properties': [
        {'attribute': 'amount', 'label': 'Value', 'type': 'number'},
        {
          'attribute': 'currency',
          'label': 'Currency',
          'type': 'string',
          'format': 'currency',
          'options': [
            {'value': 'INR', 'label': 'INR — Indian Rupee'},
            {'value': 'USD', 'label': 'USD — US Dollar'},
          ],
        },
      ],
    },
    {
      'attribute': 'tax_type',
      'label': 'Tax type',
      'type': 'select',
      'options': [
        {'value': 'tax_exclusive', 'label': 'Tax exclusive'},
        {'value': 'tax_inclusive', 'label': 'Tax inclusive'},
        {'value': 'no_tax', 'label': 'No tax'},
      ],
    },
    {
      'attribute': 'discount_type',
      'label': 'Discount type',
      'type': 'select',
      'options': [
        {'value': 'before_tax', 'label': 'Before tax'},
        {'value': 'after_tax', 'label': 'After tax'},
        {'value': 'no_discount', 'label': 'No discount'},
      ],
    },
    {
      'attribute': 'pipeline_id',
      'label': 'Pipeline',
      'type': 'reference',
      'options': emptyPipelines
          ? <Json>[]
          : [
              {'value': 1, 'label': 'Sales pipeline'},
            ],
    },
    {
      'attribute': 'deal_stage_id',
      'label': 'Stage',
      'type': 'reference',
      'depends_on': 'pipeline_id',
      'options': emptyPipelines
          ? <Json>[]
          : [
              {'value': 10, 'label': 'Qualified', 'pipeline_id': 1},
            ],
    },
    {
      'attribute': 'probability_override',
      'label': 'Probability',
      'type': 'integer',
      'depends_on': 'pipeline_id',
      'visible_when': {
        'pipeline_id': [2],
      },
    },
    {
      'attribute': 'expected_close_date',
      'label': 'Expected close date',
      'type': 'date',
    },
  ];

  @override
  Future<dynamic> call(
    String path, {
    String method = 'GET',
    dynamic data,
    Json? query,
    bool auth = true,
    dynamic options,
    dynamic cancelToken,
  }) async {
    calls.add((
      method: method,
      path: path,
      data: data is Map ? Map<String, dynamic>.from(data) : null,
      query: query,
    ));

    if (path == 'mobile/settings/billing') {
      return {
        'page': 'billing',
        'version': 'v1',
        'values': {
          'billing_base_currency': 'INR',
          'billing_default_tax_type': 'tax_exclusive',
          'billing_default_discount_type': 'before_tax',
        },
      };
    }

    if (path == 'mobile/deals/pipelines') {
      final defPipe = pipelines
          .where((p) => p['is_default'] == true)
          .firstOrNull;
      return {'data': pipelines, 'default_pipeline_id': defPipe?['id']};
    }

    if (path == 'mobile/settings/deals/schema') {
      return _dealsSettingsSnapshot();
    }

    if (path == 'mobile/settings/deals' && method == 'PATCH') {
      final vals = (data?['values'] as Map?) ?? const {};
      if (vals.containsKey('deals_lost_reason_required')) {
        lostReasonRequired = vals['deals_lost_reason_required'] == true;
      }
      if (vals.containsKey('deals_rotting_enabled')) {
        rottingEnabled = vals['deals_rotting_enabled'] == true;
      }
      if (vals.containsKey('default_pipeline_id')) {
        final targetId = vals['default_pipeline_id'];
        for (final p in pipelines) {
          p['is_default'] = p['id'] == targetId;
        }
      }
      return _dealsSettingsSnapshot();
    }

    if (path == 'mobile/settings/deals/pipelines' && method == 'POST') {
      final newId = pipelines.length + 10;
      pipelines = [
        ...pipelines,
        {
          'id': newId,
          'name': data?['name']?.toString() ?? 'Partner Channel',
          'position': pipelines.length + 1,
          'is_default': data?['is_default'] == true,
          'allow_probability_override':
              data?['allow_probability_override'] == true,
          'deals_count': 0,
          'stages': [
            {
              'id': newId * 10,
              'pipeline_id': newId,
              'name': 'Qualified',
              'probability': 20,
              'rotting_days': null,
              'position': 1,
              'color': '#6b7280',
              'deals_count': 0,
            },
          ],
        },
      ];
      return _dealsSettingsSnapshot();
    }

    if (path == 'mobile/settings/deals/lost-reasons' && method == 'POST') {
      final newId = lostReasons.length + 10;
      lostReasons = [
        ...lostReasons,
        {
          'id': newId,
          'name': data?['name']?.toString() ?? 'No fit',
          'position': lostReasons.length + 1,
          'deals_count': 0,
        },
      ];
      return _dealsSettingsSnapshot();
    }

    if (path == 'resources/deals' && method == 'POST') {
      return {'id': 501, if (data is Map) ...Map<String, dynamic>.from(data)};
    }

    return {};
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await initializeDateFormatting('en');
  });

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    MobileParityState.instance.clearRuntimeCaches();
  });

  testWidgets(
    'New Deal auto-selects default pipeline & stage, loads tax/discount defaults, and updates stages on pipeline switch',
    (tester) async {
      final session = _DealsParityTestSession();
      final repo = GenericResourceRepository(CrmRepository(session), 'deals');

      await tester.pumpWidget(
        MaterialApp(
          home: RecordForm(
            repo,
            session.dealSchemaFields(),
            null,
            resourceLabel: 'Deal',
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Default pipeline ("Enterprise pipeline") and its first stage ("Enterprise Qualified") are auto-selected
      expect(find.text('Enterprise pipeline'), findsOneWidget);
      expect(find.text('Enterprise Qualified'), findsOneWidget);
      // Billing defaults applied cleanly for tax & discount
      expect(find.text('Tax exclusive'), findsOneWidget);
      expect(find.text('Before tax'), findsOneWidget);
      // Probability field appears because Enterprise pipeline allows override
      expect(find.text('Probability'), findsOneWidget);

      // Switch pipeline to "Sales pipeline" -> Stage resets to "Sales pipeline"'s first stage ("Qualified")
      await tester.tap(find.text('Enterprise pipeline'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sales pipeline').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Select').last);
      await tester.pumpAndSettle();

      expect(find.text('Sales pipeline'), findsOneWidget);
      expect(find.text('Qualified'), findsOneWidget);
      // Probability override hides when switching to Sales pipeline
      expect(find.text('Probability'), findsNothing);

      // Open Stage picker and confirm Sales pipeline's stages render (never "No matching records")
      await tester.tap(find.text('Qualified'));
      await tester.pumpAndSettle();
      expect(find.text('Proposal sent'), findsOneWidget);
      expect(find.text('No matching records'), findsNothing);

      await tester.tap(find.text('Proposal sent').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Select').last);
      await tester.pumpAndSettle();
      expect(find.text('Proposal sent'), findsOneWidget);
    },
  );

  testWidgets(
    'New Deal shows Configure Pipelines & Stages empty state when backend has no pipelines',
    (tester) async {
      final session = _DealsParityTestSession(emptyPipelines: true);
      final repo = GenericResourceRepository(CrmRepository(session), 'deals');

      await tester.pumpWidget(
        MaterialApp(
          home: RecordForm(
            repo,
            session.dealSchemaFields(),
            null,
            resourceLabel: 'Deal',
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('No deal pipelines configured'), findsOneWidget);
      expect(find.text('Configure Pipelines & Stages'), findsOneWidget);
    },
  );

  testWidgets(
    'Deals Settings wizard manages General toggles, Pipelines/Stages, and Loss Reasons',
    (tester) async {
      final session = _DealsParityTestSession();

      await tester.pumpWidget(
        MaterialApp(
          home: SchemaSettingsScreen(session: session, pageKey: 'deals'),
        ),
      );
      await tester.pumpAndSettle();

      // Step 1: General & Deal Defaults + Billing defaults pills
      expect(
        find.text('Step 1 of 3 · General & Deal Defaults'),
        findsOneWidget,
      );
      expect(find.text('Require a reason for lost deals'), findsOneWidget);
      expect(find.text('Currency: INR'), findsOneWidget);

      // Navigate to Step 2: Pipelines & Stages
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(find.text('Step 2 of 3 · Pipelines & Stages'), findsOneWidget);
      expect(find.text('Sales pipeline'), findsOneWidget);
      expect(find.text('Enterprise pipeline'), findsOneWidget);
      expect(find.text('Enterprise Qualified'), findsOneWidget);

      // Create a new pipeline
      await tester.tap(find.text('Add pipeline'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, 'Partner Channel');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('Partner Channel'), findsOneWidget);

      // Navigate to Step 3: Loss Reasons
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(find.text('Step 3 of 3 · Loss Reasons'), findsOneWidget);
      expect(find.text('Price'), findsOneWidget);

      // Add a new lost reason
      await tester.tap(find.text('Add reason'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, 'Missing SSO');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('Missing SSO'), findsOneWidget);
    },
  );
}
