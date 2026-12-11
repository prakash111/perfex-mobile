import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:perfex_mobile/app/form.dart';
import 'package:perfex_mobile/app/theme.dart';
import 'package:perfex_mobile/app/workspace.dart';
import 'package:perfex_mobile/core/session.dart';
import 'package:perfex_mobile/data/cache.dart';
import 'package:perfex_mobile/data/repository.dart';
import 'package:perfex_mobile/extensions/mobile_parity/onboarding_screens.dart';
import 'package:perfex_mobile/extensions/mobile_parity/schema_module_screen.dart';

class _E2ECache implements DeviceCache {
  final Map<String, Object?> store = {};
  @override
  Future<void> clear() async => store.clear();
  @override
  Future<void> put(String key, Object? data) async =>
      data == null ? store.remove(key) : store[key] = data;
  @override
  Future<Object?> read(String key) async => store[key];
}

class _E2ESession extends Session {
  _E2ESession() {
    stage = Stage.ready;
    cache = _E2ECache();
    bootstrap = {
      'staff': {
        'id': 1,
        'name': 'Alex Admin',
        'email': 'alex@zoomnearby.com',
        'super_admin': true,
        'roles': ['Administrator'],
      },
      'currency': 'INR',
      'timezone': 'Asia/Kolkata',
      'date_format': 'd MMM yyyy',
      'time_format': 'H:i',
      'features': {'tasks': true, 'invoices': true, 'leads': true},
      'menu': [
        {'name': 'leads', 'label': 'Leads'},
        {'name': 'tasks', 'label': 'Tasks'},
        {'name': 'invoices', 'label': 'Invoices'},
      ],
      'permissions': {
        'leads': {'view_any': true, 'create': true},
        'tasks': {'view_any': true, 'create': true},
        'invoices': {'view_any': true, 'create': true},
      },
    };
  }

  int taskStatusId = 2;
  bool taskCompleted = false;

  static const _statuses = [
    {
      'id': 1,
      'name': 'Not Started',
      'color': '#64748b',
      'group': 'not_started',
      'is_closed': false,
    },
    {
      'id': 2,
      'name': 'In Progress',
      'color': '#3b82f6',
      'group': 'in_progress',
      'is_closed': false,
    },
    {
      'id': 5,
      'name': 'Completed',
      'color': '#10b981',
      'group': 'complete',
      'is_closed': true,
    },
  ];

  Json taskPayload() {
    final s = _statuses.firstWhere((e) => e['id'] == taskStatusId);
    return {
      'id': 42,
      'title': 'teat',
      'name': 'teat',
      'task_status_id': taskStatusId,
      'status': s,
      'available_statuses': _statuses,
      'priority_label': 'High',
      'completed': taskCompleted,
      'completed_at': taskCompleted ? '2026-12-07T10:00:00Z' : null,
      'assignee_details': [
        {'id': 1, 'name': 'Alex Admin'},
      ],
      'follower_details': const <Json>[],
      'is_following': false,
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
    if (path == 'flutter/v1/bootstrap') return bootstrap;
    if (path == 'mobile/tasks/statuses') return {'data': _statuses};
    if (path == 'mobile/tasks/42/checklists') return {'data': const <Json>[]};
    if (path == 'mobile/tasks/42/timesheets') return {'data': const <Json>[]};
    if (path == 'mobile/tasks/42/actions/complete') {
      taskStatusId = 5;
      taskCompleted = true;
      return {'id': 42, 'completed': true, 'task': taskPayload()};
    }
    if (path == 'mobile/tasks/42/actions/status') {
      final sid = (data?['status_id'] as num?)?.toInt() ?? 2;
      taskStatusId = sid;
      taskCompleted = sid == 5;
      return {'id': 42, 'completed': taskCompleted, 'task': taskPayload()};
    }
    if (path.endsWith('/calculate')) {
      return {
        'subtotal': 1000,
        'total': 1180,
        'total_tax': 180,
        'tax_breakdown': const <Json>[],
      };
    }
    if (path == 'mobile/documents/quote-options' ||
        path == 'flutter/v1/documents/quote-options') {
      return {
        'currencies': ['INR', 'USD'],
        'default_currency': 'INR',
        'payment_methods': const <Json>[],
        'taxes': const <Json>[],
      };
    }
    if (path.startsWith('mobile/onboarding/steps/') &&
        path.endsWith('/complete')) {
      return {
        'completed': false,
        'percent': 50,
        'steps': [
          {
            'key': 'company',
            'title': 'Company',
            'status': 'completed',
            'skippable': false,
            'fields': [
              {
                'name': 'company_name',
                'label': 'Company Name',
                'required': true,
                'type': 'text',
              },
            ],
          },
          {
            'key': 'info',
            'title': 'Review',
            'status': 'pending',
            'skippable': true,
            'fields': const <Json>[],
          },
        ],
      };
    }
    return const {'data': <Json>[]};
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  FlutterSecureStorage.setMockInitialValues({});

  testWidgets(
    'E2E: task completion + Undo, wizard typing, draft resume, and onboarding sticky footer',
    (tester) async {
      final session = _E2ESession();

      // 1. Task completion & Undo
      await tester.pumpWidget(
        MaterialApp(
          theme: appTheme(zoomViolet, Brightness.light),
          home: Scaffold(
            body: RecordDetail(
              session: session,
              resource: 'tasks',
              row: session.taskPayload(),
              onEdit: () {},
              onReload: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('In Progress'), findsWidgets);
      await tester.tap(find.byTooltip('Task actions'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mark completed'));
      await tester.pumpAndSettle();
      expect(find.text('Completed'), findsWidgets);
      expect(find.text('Completed at'), findsOneWidget);
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(find.text('In Progress'), findsWidgets);

      // 2. Wizard typing with keyboard viewInsets + Next focus traversal
      await tester.pumpWidget(
        MaterialApp(
          theme: appTheme(zoomViolet, Brightness.light),
          home: Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                size: const Size(360, 780),
                viewInsets: const EdgeInsets.only(bottom: 300),
              ),
              child: SchemaRecordFormWizard(
                session: session,
                moduleKey: 'tickets',
                label: 'Ticket',
                fields: const [
                  {
                    'attribute': 'subject',
                    'label': 'Subject',
                    'type': 'text',
                    'required': true,
                  },
                  {'attribute': 'ref', 'label': 'Reference', 'type': 'text'},
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final inputs = find.byType(TextFormField);
      await tester.enterText(inputs.first, 'Printer issue');
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pumpAndSettle();
      final second = tester.widget<EditableText>(
        find.descendant(of: inputs.at(1), matching: find.byType(EditableText)),
      );
      expect(second.focusNode.hasFocus, isTrue);

      // 3. Invoice draft resume with tax_breakdown: []
      await session.cache!.put('draft/invoices/create', {
        'saved_at': DateTime.now().toIso8601String(),
        'step': 0,
        'values': {'billing_city': 'Bengaluru'},
      });
      await tester.pumpWidget(
        MaterialApp(
          theme: appTheme(zoomViolet, Brightness.light),
          home: RecordForm(
            GenericResourceRepository(CrmRepository(session), 'invoices'),
            const [
              {
                'attribute': 'billing_city',
                'label': 'Billing city',
                'type': 'Text',
              },
            ],
            null,
            resourceLabel: 'Invoice',
            resumeDraft: true,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Bengaluru'), findsOneWidget);

      // 4. Onboarding sticky footer visible with and without keyboard
      await tester.pumpWidget(
        MaterialApp(
          theme: appTheme(zoomViolet, Brightness.light),
          home: OnboardingStepWizardScreen(
            session: session,
            initialIndex: 0,
            draftValuesByStep: const {},
            initialData: const {
              'percent': 0,
              'steps': [
                {
                  'key': 'company',
                  'title': 'Company',
                  'status': 'pending',
                  'skippable': false,
                  'fields': [
                    {
                      'name': 'company_name',
                      'label': 'Company Name',
                      'required': true,
                      'type': 'text',
                    },
                  ],
                },
                {
                  'key': 'info',
                  'title': 'Review',
                  'status': 'pending',
                  'skippable': true,
                  'fields': <Json>[],
                },
              ],
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).first, 'Acme CRM');
      await tester.pump();
      await tester.tap(find.text('Save and continue'));
      await tester.pumpAndSettle();
      expect(find.text('Continue'), findsOneWidget);
      expect(find.text('Skip for now'), findsOneWidget);
    },
  );
}
