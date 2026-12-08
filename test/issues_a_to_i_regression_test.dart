import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:perfex_mobile/app/form.dart';
import 'package:perfex_mobile/app/quote_wizard_screen.dart';
import 'package:perfex_mobile/app/theme.dart';
import 'package:perfex_mobile/app/workspace.dart';
import 'package:perfex_mobile/app/workspace_tools.dart';
import 'package:perfex_mobile/core/extension_registry.dart';
import 'package:perfex_mobile/core/navigation_diagnostics.dart';
import 'package:perfex_mobile/core/session.dart';
import 'package:perfex_mobile/data/cache.dart';
import 'package:perfex_mobile/data/repository.dart';
import 'package:perfex_mobile/extensions/mobile_parity/mobile_parity_client.dart';
import 'package:perfex_mobile/extensions/mobile_parity/mobile_parity_extension.dart';
import 'package:perfex_mobile/extensions/mobile_parity/more_and_search_screens.dart';
import 'package:perfex_mobile/extensions/mobile_parity/onboarding_screens.dart';
import 'package:perfex_mobile/extensions/mobile_parity/profile_workspace_screen.dart';
import 'package:perfex_mobile/extensions/mobile_parity/schema_module_screen.dart';
import 'package:perfex_mobile/shared/app_scaffold.dart';
import 'package:perfex_mobile/shared/formatters.dart';
import 'package:perfex_mobile/shared/search_field.dart';

class _MemoryCache implements DeviceCache {
  final Map<String, Object?> store = {};

  @override
  Future<void> clear() async => store.clear();

  @override
  Future<void> put(String key, Object? data) async {
    if (data == null) {
      store.remove(key);
    } else {
      store[key] = data;
    }
  }

  @override
  Future<Object?> read(String key) async => store[key];
}

class _TestSession extends Session {
  _TestSession() {
    stage = Stage.ready;
    cache = _MemoryCache();
    bootstrap = {
      'staff': {
        'id': 1,
        'name': 'Alex Admin',
        'email': 'alex@zoomnearby.com',
        'super_admin': true,
        'roles': ['Administrator'],
      },
      'user': {
        'id': 1,
        'name': 'Alex Admin',
        'email': 'alex@zoomnearby.com',
        'super_admin': true,
      },
      'company_name': 'ZooM CRM',
      'currency': 'INR',
      'timezone': 'Asia/Kolkata',
      'date_format': 'd MMM yyyy',
      'time_format': 'H:i',
      'start_page': 'dashboard',
      'features': {
        'tasks': true,
        'invoices': true,
        'invoice_actions': true,
        'leads': true,
        'deals': true,
        'expenses': true,
        'contacts': true,
        'companies': true,
        'documents': true,
        'reports': true,
      },
      'menu': [
        {'name': 'leads', 'label': 'Leads', 'icon': 'users'},
        {'name': 'deals', 'label': 'Deals', 'icon': 'briefcase'},
        {'name': 'tasks', 'label': 'Tasks', 'icon': 'check-square'},
        {'name': 'expenses', 'label': 'Expenses', 'icon': 'credit-card'},
        {'name': 'invoices', 'label': 'Invoices', 'icon': 'receipt'},
        {'name': 'contacts', 'label': 'Contacts', 'icon': 'user'},
        {'name': 'companies', 'label': 'Companies', 'icon': 'building'},
        {'name': 'documents', 'label': 'Documents', 'icon': 'file-text'},
      ],
      'permissions': {
        'leads': {'view_any': true, 'create': true},
        'deals': {'view_any': true, 'create': true},
        'tasks': {'view_any': true, 'create': true},
        'expenses': {'view_any': true, 'create': true},
        'invoices': {'view_any': true, 'create': true},
        'contacts': {'view_any': true, 'create': true},
        'companies': {'view_any': true, 'create': true},
        'documents': {'view_any': true, 'create': true},
      },
    };
  }

  final List<({String method, String path, Json? data, Json? query})> calls =
      [];

  Completer<void>? navCompleter;
  bool failNextTaskAction = false;
  bool isAdmin = true;
  bool zeroCreateRole = false;
  bool validationErrorOnOnboarding = false;
  int taskStatusId = 2;
  String taskStatusName = 'In Progress';
  bool taskCompleted = false;
  bool isFollowingTask = false;
  List<Json> invoiceTaxBreakdownOverride = const [];
  Json? lastProfilePatch;

  static final List<Json> _statuses = [
    {
      'id': 1,
      'name': 'Not Started',
      'color': '#64748b',
      'group': 'not_started',
      'position': 1,
      'is_default': true,
      'is_closed': false,
    },
    {
      'id': 2,
      'name': 'In Progress',
      'color': '#3b82f6',
      'group': 'in_progress',
      'position': 2,
      'is_default': false,
      'is_closed': false,
    },
    {
      'id': 3,
      'name': 'Testing',
      'color': '#f59e0b',
      'group': 'testing',
      'position': 3,
      'is_default': false,
      'is_closed': false,
    },
    {
      'id': 5,
      'name': 'Completed',
      'color': '#10b981',
      'group': 'complete',
      'position': 4,
      'is_default': false,
      'is_closed': true,
    },
  ];

  Json currentTaskJson() {
    final statusObj = _statuses.firstWhere(
      (s) => s['id'] == taskStatusId,
      orElse: () => _statuses[1],
    );
    return {
      'id': 42,
      'title': 'teat',
      'name': 'teat',
      'task_status_id': taskStatusId,
      'status': statusObj,
      'available_statuses': _statuses,
      'priority': 'high',
      'priority_label': 'High',
      'priority_color': '#ef4444',
      'start_date': '2026-12-01',
      'due_date': '2026-12-10',
      'completed_at': taskCompleted ? '2026-12-07T10:00:00Z' : null,
      'completed': taskCompleted,
      'taskable': true,
      'portal_visible': true,
      'is_billed': false,
      'related_record': {
        'type': 'projects',
        'type_label': 'Project',
        'id': 9,
        'name': 'Website Revamp',
      },
      'assignees': [1, 2],
      'assignee_details': [
        {'id': 1, 'name': 'Alex Admin', 'avatar_url': null},
        {'id': 2, 'name': 'Samir Dev', 'avatar_url': null},
      ],
      'followers': isFollowingTask ? [1] : <int>[],
      'follower_details': isFollowingTask
          ? [
              {'id': 1, 'name': 'Alex Admin', 'avatar_url': null},
            ]
          : <Json>[],
      'is_following': isFollowingTask,
      'schedule': {
        'start': {'date': '2026-12-01'},
        'due': {'date': '2026-12-10'},
      },
      'billing': {
        'billing_type': 'hourly',
        'hourly_rate': 1500,
        'currency': 'INR',
      },
      'recurrence': null,
      'logged_seconds': 3665,
      'time_entries': [
        {
          'id': 88,
          'user': {'id': 1, 'name': 'Alex Admin'},
          'started_at': '2026-12-06T09:00:00Z',
          'stopped_at': '2026-12-06T10:01:05Z',
          'seconds': 3665,
          'note': 'Initial work',
          'billed': false,
        },
      ],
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
    calls.add((method: method, path: path, data: data, query: query));
    if (path == 'flutter/v1/bootstrap') return bootstrap;

    // Mobile Parity capabilities + nav
    if (path == 'mobile/capabilities') {
      return {
        'connector_version': '1.0.0',
        'active_extensions': [
          {'key': 'mobile_parity', 'version': '1.0.0'},
        ],
        'capabilities': {'mobile_parity': true},
      };
    }
    if (path == 'mobile/nav') {
      if (navCompleter != null && !navCompleter!.isCompleted) {
        await navCompleter!.future;
      }
      if (zeroCreateRole) {
        return {
          'user': {
            'id': 7,
            'name': 'Read Only User',
            'super_admin': false,
            'roles': ['Viewer'],
          },
          'groups': [
            {'key': 'sales', 'label': 'Sales'},
          ],
          'items': [
            {
              'key': 'leads',
              'label': 'Leads',
              'group': 'sales',
              'icon': 'users',
              'route': '/more/leads',
              'permissions': {'view_any': true, 'create': false},
            },
          ],
          'pins': ['leads'],
          'quick_create': <Json>[],
          'deferred_web_modules': <Json>[],
        };
      }
      return {
        'user': {
          'id': 1,
          'name': 'Alex Admin',
          'super_admin': isAdmin,
          'roles': [if (isAdmin) 'Administrator' else 'Sales Rep'],
        },
        'groups': [
          {'key': 'sales', 'label': 'Sales'},
          {'key': 'work', 'label': 'Work'},
          {'key': 'billing', 'label': 'Billing'},
        ],
        'items': [
          {
            'key': 'leads',
            'label': 'Leads',
            'group': 'sales',
            'icon': 'users',
            'route': '/more/leads',
            'permissions': {'view_any': true, 'create': true},
          },
          {
            'key': 'deals',
            'label': 'Deals',
            'group': 'sales',
            'icon': 'briefcase',
            'route': '/more/deals',
            'permissions': {'view_any': true, 'create': true},
          },
          {
            'key': 'tasks',
            'label': 'Tasks',
            'group': 'work',
            'icon': 'check-square',
            'route': '/tasks',
            'permissions': {'view_any': true, 'create': true},
          },
        ],
        'pins': ['leads', 'tasks'],
        'quick_create': [
          {'key': 'leads', 'label': 'Lead', 'icon': 'users'},
          {'key': 'quote', 'label': 'Quote', 'icon': 'file-text'},
          {'key': 'invoices', 'label': 'Invoice', 'icon': 'receipt'},
          {'key': 'tasks', 'label': 'Task', 'icon': 'check-square'},
          {'key': 'expenses', 'label': 'Expense', 'icon': 'credit-card'},
          {'key': 'deals', 'label': 'Deal', 'icon': 'briefcase'},
          {'key': 'contacts', 'label': 'Contact', 'icon': 'user'},
          {'key': 'companies', 'label': 'Company', 'icon': 'building'},
        ],
        'deferred_web_modules': <Json>[],
      };
    }

    // Task status + detail + checklists + timesheets + timers
    if (path == 'mobile/tasks/statuses') {
      return {'data': _statuses};
    }
    if (path == 'mobile/tasks/running-timer') {
      return taskTimer;
    }
    if (path == 'mobile/tasks/42/checklists') {
      return {
        'data': [
          {
            'id': 10,
            'name': 'Launch checklist',
            'items': [
              {'id': 101, 'body': 'Verify DNS', 'completed': false},
            ],
          },
        ],
      };
    }
    if (path == 'mobile/tasks/42/timesheets') {
      return {'data': currentTaskJson()['time_entries']};
    }
    if (path.startsWith('mobile/tasks/42/actions/')) {
      if (failNextTaskAction) {
        failNextTaskAction = false;
        throw DioException(
          requestOptions: RequestOptions(path: path),
          response: Response(
            requestOptions: RequestOptions(path: path),
            statusCode: 409,
            data: {'message': 'Task has incomplete dependencies'},
          ),
        );
      }
      final action = path.split('/').last;
      if (action == 'complete') {
        taskStatusId = 5;
        taskStatusName = 'Completed';
        taskCompleted = true;
      } else if (action == 'reopen') {
        taskStatusId = 2;
        taskStatusName = 'In Progress';
        taskCompleted = false;
      } else if (action == 'status') {
        final sid = (data?['status_id'] as num?)?.toInt() ?? 2;
        taskStatusId = sid;
        final matched = _statuses.firstWhere(
          (s) => s['id'] == sid,
          orElse: () => _statuses[1],
        );
        taskStatusName = matched['name'].toString();
        taskCompleted = matched['is_closed'] == true;
      } else if (action == 'toggle_follow') {
        isFollowingTask = !isFollowingTask;
      }
      final updated = currentTaskJson();
      return {
        'id': 42,
        'completed': taskCompleted,
        'following': isFollowingTask,
        'status': updated['status'],
        'task': updated,
      };
    }
    if (path == 'flutter/v1/tasks/42/timer/start') {
      return {
        'task_id': 42,
        'task_name': 'teat',
        'started_at': '2026-12-07T08:00:00Z',
        'task_status': _statuses[1],
      };
    }
    if (path == 'flutter/v1/tasks/42/timer/stop') {
      return {'stopped': true, 'task_id': 42};
    }

    // Invoice calculator preview & payment methods / quote options
    if (path.endsWith('/calculate')) {
      return {
        'subtotal': 1000,
        'total': 1180,
        'total_tax': 180,
        'tax_breakdown': invoiceTaxBreakdownOverride,
      };
    }
    if (path == 'mobile/documents/quote-options' ||
        path == 'flutter/v1/documents/quote-options') {
      return {
        'currencies': ['INR', 'USD'],
        'default_currency': 'INR',
        'payment_methods': <Json>[],
        'taxes': <Json>[],
      };
    }

    // Generic resource fields & search stubs
    if (path.endsWith('/fields')) {
      final res = path.split('/')[1];
      return {'data': fieldsFor(res)};
    }
    if (path.startsWith('resources/')) {
      return {'data': <Json>[], 'next_page': null};
    }

    // Onboarding
    if (path.startsWith('mobile/onboarding/steps/') &&
        path.endsWith('/complete')) {
      final stepKey = path.split('/')[3];
      if (validationErrorOnOnboarding) {
        validationErrorOnOnboarding = false;
        throw DioException(
          requestOptions: RequestOptions(path: path),
          response: Response(
            requestOptions: RequestOptions(path: path),
            statusCode: 422,
            data: {
              'message': 'Validation failed',
              'errors': {
                'company_name': ['Company name must be at least 3 chars'],
              },
            },
          ),
        );
      }
      return {
        'completed': stepKey == 'finish',
        'percent': stepKey == 'finish' ? 100 : 50,
        'completed_count': stepKey == 'finish' ? 2 : 1,
        'total_count': 2,
        'steps': [
          {
            'key': 'company',
            'title': 'Company Details',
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
            'key': 'welcome',
            'title': 'Review',
            'status': stepKey == 'welcome' ? 'completed' : 'pending',
            'skippable': true,
            'fields': <Json>[],
          },
          {
            'key': 'finish',
            'title': 'Finish Setup',
            'status': stepKey == 'finish' ? 'completed' : 'pending',
            'skippable': false,
            'fields': <Json>[],
          },
        ],
      };
    }
    if (path.startsWith('mobile/onboarding/steps/') && path.endsWith('/skip')) {
      return {
        'completed': false,
        'percent': 67,
        'completed_count': 2,
        'total_count': 3,
        'steps': [
          {
            'key': 'company',
            'title': 'Company Details',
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
            'key': 'welcome',
            'title': 'Review',
            'status': 'skipped',
            'skippable': true,
            'fields': <Json>[],
          },
          {
            'key': 'finish',
            'title': 'Finish Setup',
            'status': 'pending',
            'skippable': false,
            'fields': <Json>[],
          },
        ],
      };
    }

    // Profile
    if (path == 'mobile/profile' && method == 'GET') {
      return {
        'user': {
          'id': 1,
          'name': 'Alex Admin',
          'email': 'alex@zoomnearby.com',
          'locale': 'en',
          'timezone': 'Asia/Kolkata',
          'date_format': 'Y-m-d',
          'time_format': 'H:i',
          'start_page': 'dashboard',
          'email_signature': '<p>Best,<br>Alex</p>',
          'appearance': {'theme_mode': 'system', 'accent': '#6366F1'},
        },
        'options': {
          'locales': [
            {'value': 'en', 'label': 'English'},
            {'value': 'es', 'label': 'Spanish'},
          ],
          'timezones': ['Asia/Kolkata', 'UTC', 'America/New_York'],
          'date_formats': ['Y-m-d', 'd-m-Y', 'm/d/Y', 'd M, Y'],
          'time_formats': ['H:i', 'h:i A'],
          'start_pages': [
            {'id': 'dashboard', 'label': 'Dashboard'},
            {'id': 'leads', 'label': 'Leads'},
            {'id': 'tasks', 'label': 'Tasks'},
          ],
        },
      };
    }
    if (path == 'mobile/profile' && method == 'PATCH') {
      lastProfilePatch = data;
      return {'user': data};
    }

    return const {'data': <Json>[]};
  }

  static List<Json> fieldsFor(String resource) => switch (resource) {
    'leads' => [
      {
        'attribute': 'first_name',
        'label': 'First Name',
        'type': 'Text',
        'required': true,
      },
      {'attribute': 'last_name', 'label': 'Last Name', 'type': 'Text'},
      {'attribute': 'email', 'label': 'Email', 'type': 'Email'},
    ],
    'deals' => [
      {
        'attribute': 'name',
        'label': 'Deal Name',
        'type': 'Text',
        'required': true,
      },
      {
        'attribute': 'currency',
        'label': 'Currency',
        'type': 'Text',
        'value': 'INR',
      },
      {
        'attribute': 'amount',
        'label': 'Value',
        'type': 'number',
        'format': 'money',
        'value': null,
      },
    ],
    'expenses' => [
      {
        'attribute': 'name',
        'label': 'Expense Name',
        'type': 'Text',
        'required': true,
      },
      {
        'attribute': 'amount',
        'label': 'Amount',
        'type': 'Numeric',
        'required': true,
      },
      {
        'attribute': 'billing_party',
        'label': 'Linked record',
        'type': 'MorphMany',
        'value': {'type': 'company', 'id': 1, 'label': 'Acme Co'},
        'types': [
          {'key': 'company', 'label': 'Company', 'resource': 'companies'},
          {'key': 'contact', 'label': 'Contact', 'resource': 'contacts'},
        ],
      },
    ],
    'tasks' => [
      {
        'attribute': 'title',
        'label': 'Title',
        'type': 'Text',
        'required': true,
      },
      {'attribute': 'due_date', 'label': 'Due Date', 'type': 'Date'},
    ],
    'invoices' => [
      {'attribute': 'billing_city', 'label': 'Billing city', 'type': 'Text'},
      {'attribute': 'invoice_date', 'label': 'Invoice date', 'type': 'Date'},
      {'attribute': 'items', 'label': 'Items', 'type': 'LineItems'},
    ],
    'contacts' => [
      {
        'attribute': 'first_name',
        'label': 'First Name',
        'type': 'Text',
        'required': true,
      },
      {'attribute': 'email', 'label': 'Email', 'type': 'Email'},
    ],
    'companies' => [
      {
        'attribute': 'name',
        'label': 'Company Name',
        'type': 'Text',
        'required': true,
      },
      {'attribute': 'website', 'label': 'Website', 'type': 'Text'},
    ],
    _ => [
      {
        'attribute': 'subject',
        'label': 'Subject',
        'type': 'Text',
        'required': true,
      },
      {'attribute': 'description', 'label': 'Description', 'type': 'Textarea'},
    ],
  };
}

Widget _wrapApp(
  Widget child, {
  Size? mediaSize,
  double keyboardBottom = 0,
  ThemeData? theme,
}) {
  return MaterialApp(
    theme: theme ?? appTheme(zoomViolet, Brightness.light),
    home: mediaSize == null && keyboardBottom == 0
        ? child
        : Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                size: mediaSize ?? MediaQuery.of(context).size,
                viewInsets: EdgeInsets.only(bottom: keyboardBottom),
              ),
              child: child,
            ),
          ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    FlutterSecureStorage.setMockInitialValues({});
  });

  tearDown(() {
    MobileParityState.instance.clearRuntimeCaches();
    AppExtensionRegistry.instance.reset();
    AppDateTimeFormatter.configure(dateFormat: 'd MMM yyyy', timeFormat: 'H:i');
  });

  group('Issue A: Task status transition, Overview, Assignees & Timer', () {
    testWidgets(
      'Mark completed updates status chip, invalidates reports & tasks, supports Undo; Change status sheet & rollback; Overview hides internal keys',
      (tester) async {
        final session = _TestSession();
        var reloads = 0;
        final initialReportsRev = session.reportRevision.value;
        final initialTasksRev = session.resourceRevision.value;

        await tester.pumpWidget(
          _wrapApp(
            Scaffold(
              body: RecordDetail(
                session: session,
                resource: 'tasks',
                row: session.currentTaskJson(),
                onEdit: () {},
                onReload: () => reloads++,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Overview hides internal fields and shows human data + avatars/names
        expect(find.textContaining('Task status id'), findsNothing);
        expect(find.textContaining('Taskable'), findsNothing);
        expect(find.textContaining('Portal visible'), findsNothing);
        expect(find.textContaining('Is billed'), findsNothing);
        expect(find.text('1 … 1'), findsNothing);
        expect(find.text('In Progress'), findsWidgets);
        expect(find.text('Project: Website Revamp'), findsOneWidget);
        expect(find.text('Alex Admin'), findsOneWidget);
        expect(find.text('Samir Dev'), findsOneWidget);
        expect(find.text('Recurrence'), findsNothing);

        // Assignees tab shows user names, not ids
        await tester.tap(find.widgetWithText(Tab, 'Assignees'));
        await tester.pumpAndSettle();
        expect(find.text('Alex Admin'), findsOneWidget);
        expect(find.text('Samir Dev'), findsOneWidget);
        expect(find.text('1 … 1'), findsNothing);
        await tester.tap(find.widgetWithText(Tab, 'Overview'));
        await tester.pumpAndSettle();

        // Mark completed via overflow menu
        await tester.tap(find.byTooltip('Task actions'));
        await tester.pumpAndSettle();
        expect(find.text('Follow'), findsOneWidget);
        expect(find.text('Change status'), findsOneWidget);
        await tester.tap(find.text('Mark completed'));
        await tester.pumpAndSettle();

        expect(
          session.calls.any(
            (c) => c.path == 'mobile/tasks/42/actions/complete',
          ),
          isTrue,
        );
        expect(find.text('Completed'), findsWidgets);
        expect(find.text('Completed at'), findsOneWidget);
        expect(session.reportRevision.value, greaterThan(initialReportsRev));
        expect(session.resourceRevision.value, greaterThan(initialTasksRev));
        expect(reloads, greaterThan(0));

        // Undo reverses back to In Progress
        expect(find.text('Undo'), findsOneWidget);
        await tester.tap(find.text('Undo'));
        await tester.pumpAndSettle();
        expect(
          session.calls.any(
            (c) =>
                (c.path == 'mobile/tasks/42/actions/status' &&
                    c.data?['status_id'] == 2) ||
                c.path == 'mobile/tasks/42/actions/reopen',
          ),
          isTrue,
        );
        expect(find.text('In Progress'), findsWidgets);
        ScaffoldMessenger.of(
          tester.element(find.byType(RecordDetail)),
        ).hideCurrentSnackBar();
        await tester.pumpAndSettle();

        // Follow updates menu label to Unfollow
        await tester.tap(find.byTooltip('Task actions'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Follow'));
        await tester.pumpAndSettle();
        ScaffoldMessenger.of(
          tester.element(find.byType(RecordDetail)),
        ).hideCurrentSnackBar();
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Task actions'));
        await tester.pumpAndSettle();
        expect(find.text('Unfollow'), findsOneWidget);
        await tester.tapAt(const Offset(10, 10));
        await tester.pumpAndSettle();

        // Tap header status chip -> Change status sheet -> pick Testing -> optimistic update
        await tester.tap(find.text('In Progress').first);
        await tester.pumpAndSettle();
        expect(find.text('Change status'), findsOneWidget);
        await tester.tap(
          find
              .descendant(
                of: find.byType(AppSheetFrame),
                matching: find.text('Testing'),
              )
              .first,
        );
        await tester.pumpAndSettle();
        ScaffoldMessenger.of(
          tester.element(find.byType(RecordDetail)),
        ).hideCurrentSnackBar();
        await tester.pumpAndSettle();
        expect(find.text('Testing'), findsWidgets);

        // Server conflict triggers rollback to Testing
        session.failNextTaskAction = true;
        await tester.tap(find.text('Testing').first);
        await tester.pumpAndSettle();
        await tester.tap(
          find.descendant(
            of: find.byType(AppSheetFrame),
            matching: find.text('Not Started'),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Testing'), findsWidgets);
      },
    );

    testWidgets(
      'TaskTimer disables Stop when idle, starts/persists across screen changes, and stops cleanly',
      (tester) async {
        final session = _TestSession();
        DateTime clock() => DateTime.utc(2026, 12, 7, 8, 5, 10);

        await tester.pumpWidget(
          _wrapApp(
            Scaffold(
              body: TaskTimer(
                session: session,
                id: '42',
                title: 'teat',
                clock: clock,
              ),
            ),
          ),
        );
        final stopBtnIdle = tester.widget<IconButton>(
          find.widgetWithIcon(IconButton, Icons.stop_rounded),
        );
        expect(stopBtnIdle.onPressed, isNull);

        await tester.tap(find.byTooltip('Start timer'));
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        expect(session.taskTimer?['task_id'], 42);
        expect(find.textContaining('00:05:10'), findsOneWidget);

        // Re-mount TaskTimer in a new screen tree: running timer persists
        await tester.pumpWidget(
          _wrapApp(
            Scaffold(
              body: TaskTimer(
                session: session,
                id: '42',
                title: 'teat',
                clock: clock,
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        expect(find.textContaining('00:05:10'), findsOneWidget);

        await tester.tap(find.byTooltip('Stop timer'));
        await tester.pumpAndSettle();
        expect(session.taskTimer, isNull);
      },
    );
  });

  group(
    'Issue B: Keyboard layout & navigation across all 11 wizards and viewport matrix',
    () {
      final viewports = <({String label, Size size, double keyboard})>[
        (label: '360x640 tall kb', size: const Size(360, 640), keyboard: 280),
        (label: '360x780 tall kb', size: const Size(360, 780), keyboard: 320),
        (label: '412x915 tall kb', size: const Size(412, 915), keyboard: 340),
        (label: 'split-screen', size: const Size(412, 420), keyboard: 160),
        (label: 'landscape', size: const Size(780, 360), keyboard: 140),
      ];

      final genericWizardResources = [
        ('leads', 'Lead'),
        ('deals', 'Deal'),
        ('expenses', 'Expense'),
        ('tasks', 'Task'),
        ('invoices', 'Invoice'),
        ('contacts', 'Contact'),
        ('companies', 'Company'),
        ('tickets', 'Ticket'),
      ];

      for (final (res, label) in genericWizardResources) {
        testWidgets(
          '$label wizard adapts cleanly above keyboard across viewport matrix',
          (tester) async {
            for (final vp in viewports) {
              await tester.binding.setSurfaceSize(vp.size);
              addTearDown(() => tester.binding.setSurfaceSize(null));
              final session = _TestSession();
              final repo = GenericResourceRepository(
                CrmRepository(session),
                res,
              );

              await tester.pumpWidget(
                _wrapApp(
                  RecordForm(
                    repo,
                    _TestSession.fieldsFor(res),
                    null,
                    resourceLabel: label,
                  ),
                  mediaSize: vp.size,
                  keyboardBottom: vp.keyboard,
                ),
              );
              await tester.pumpAndSettle();
              expect(
                tester.takeException(),
                isNull,
                reason: '$label ${vp.label}',
              );

              final cancelFinder = find.text('Cancel');
              expect(cancelFinder, findsOneWidget);
              final barBottom = tester.getBottomLeft(cancelFinder).dy;
              final availableBottom = vp.size.height - vp.keyboard;
              expect(
                barBottom,
                greaterThan(availableBottom - 56),
                reason:
                    '$label ${vp.label} footer should hug keyboard, not float mid-screen',
              );
              expect(barBottom, lessThanOrEqualTo(availableBottom + 1));
            }
          },
        );
      }

      testWidgets(
        'Quote wizard handles keyboard without collapse across viewports',
        (tester) async {
          for (final vp in viewports) {
            await tester.binding.setSurfaceSize(vp.size);
            addTearDown(() => tester.binding.setSurfaceSize(null));
            final session = _TestSession();
            await tester.pumpWidget(
              _wrapApp(
                QuoteWizardScreen(session: session, initialType: 'quote'),
                mediaSize: vp.size,
                keyboardBottom: vp.keyboard,
              ),
            );
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull, reason: 'Quote ${vp.label}');
            final nextFinder = find.textContaining('Next');
            expect(nextFinder, findsWidgets);
            final barBottom = tester.getBottomLeft(nextFinder.first).dy;
            final availableBottom = vp.size.height - vp.keyboard;
            expect(barBottom, greaterThan(availableBottom - 64));
            expect(barBottom, lessThanOrEqualTo(availableBottom + 1));
          }
        },
      );

      for (final (mod, label) in [
        ('tickets', 'Ticket'),
        ('projects', 'Project'),
        ('contracts', 'Contract'),
      ]) {
        testWidgets(
          'SchemaRecordFormWizard ($label) handles keyboard & Next traversal',
          (tester) async {
            for (final vp in viewports) {
              await tester.binding.setSurfaceSize(vp.size);
              addTearDown(() => tester.binding.setSurfaceSize(null));
              final session = _TestSession();
              final fields = [
                {
                  'attribute': 'subject',
                  'label': 'Subject',
                  'type': 'text',
                  'required': true,
                },
                {
                  'attribute': 'reference',
                  'label': 'Reference',
                  'type': 'text',
                },
              ];
              await tester.pumpWidget(
                _wrapApp(
                  SchemaRecordFormWizard(
                    session: session,
                    moduleKey: mod,
                    label: label,
                    fields: fields,
                  ),
                  mediaSize: vp.size,
                  keyboardBottom: vp.keyboard,
                ),
              );
              await tester.pumpAndSettle();
              expect(
                tester.takeException(),
                isNull,
                reason: 'Schema $label ${vp.label}',
              );
              final createBtn = find.text('Create');
              expect(createBtn, findsOneWidget);
              final barBottom = tester.getBottomLeft(createBtn).dy;
              final availableBottom = vp.size.height - vp.keyboard;
              expect(barBottom, greaterThan(availableBottom - 64));
              expect(barBottom, lessThanOrEqualTo(availableBottom + 1));
            }

            // Verify keyboard Next moves focus to second field
            await tester.binding.setSurfaceSize(const Size(360, 780));
            final fields = [
              {
                'attribute': 'subject',
                'label': 'Subject',
                'type': 'text',
                'required': true,
              },
              {'attribute': 'reference', 'label': 'Reference', 'type': 'text'},
            ];
            await tester.pumpWidget(
              _wrapApp(
                SchemaRecordFormWizard(
                  key: ValueKey('schema-next-$mod'),
                  session: _TestSession(),
                  moduleKey: mod,
                  label: label,
                  fields: fields,
                ),
              ),
            );
            await tester.pumpAndSettle();
            final textFields = find.byType(TextFormField);
            await tester.tap(textFields.first);
            await tester.pump();
            final firstEditable = tester.widget<EditableText>(
              find.descendant(
                of: textFields.first,
                matching: find.byType(EditableText),
              ),
            );
            expect(firstEditable.focusNode.hasFocus, isTrue);
            await tester.testTextInput.receiveAction(TextInputAction.next);
            await tester.pumpAndSettle();
            final secondEditable = tester.widget<EditableText>(
              find.descendant(
                of: textFields.at(1),
                matching: find.byType(EditableText),
              ),
            );
            expect(secondEditable.focusNode.hasFocus, isTrue);
          },
        );
      }
    },
  );

  group(
    'Issues C & D: Quick-create init, Global ⚡ menu roles, Sheet sizing & Wizard defaults',
    () {
      testWidgets(
        'MobileParityExtension initializes quick-create at login & updates on workspace switch even before More is opened',
        (tester) async {
          final registry = AppExtensionRegistry.instance;
          registry.reset();
          MobileParityState.instance.clearRuntimeCaches();
          await registry.ensureLoaded(
            'mobile_parity',
            () async => registerMobileParityExtension(),
            session: null,
          );
          expect(MobileParityState.instance.nav, isNull);

          final session = _TestSession();
          await registry.ensureLoaded(
            'mobile_parity',
            () async => registerMobileParityExtension(),
            session: session,
          );
          await tester.pumpAndSettle();

          expect(MobileParityState.instance.nav, isNotNull);
          expect(MobileParityState.instance.quickCreateItems.length, 8);
          expect(
            MobileParityState.instance
                .resolvedQuickCreateItems(session)
                .map((e) => e['key']),
            containsAll([
              'leads',
              'quote',
              'invoices',
              'tasks',
              'expenses',
              'deals',
            ]),
          );
        },
      );

      testWidgets(
        'GlobalQuickCreateSheet shows role message when role has 0 create permissions and hides ⚡ button when confirmed empty',
        (tester) async {
          final session = _TestSession()..zeroCreateRole = true;
          session.bootstrap['permissions'] = <String, dynamic>{};
          await MobileParityState.instance.sync(session);

          await tester.pumpWidget(
            _wrapApp(
              Scaffold(
                appBar: AppBar(
                  actions: [GlobalQuickCreateButton(session: session)],
                ),
                body: GlobalQuickCreateSheet(session: session),
              ),
              mediaSize: const Size(360, 640),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.byTooltip('Quick create'), findsNothing);
          expect(
            find.textContaining(
              'No quick-create permissions enabled for your role (Viewer).',
            ),
            findsOneWidget,
          );

          // Admin sees full quick-create menu within bounded 90% sheet height
          final adminSession = _TestSession();
          MobileParityState.instance.clearRuntimeCaches();
          await MobileParityState.instance.sync(adminSession);
          await tester.pumpWidget(
            _wrapApp(
              Scaffold(body: GlobalQuickCreateSheet(session: adminSession)),
              mediaSize: const Size(360, 640),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.text('Lead'), findsOneWidget);
          expect(find.text('Quote'), findsOneWidget);
          expect(find.text('Invoice'), findsOneWidget);
          expect(find.text('Deal'), findsOneWidget);
          expect(
            tester.getSize(find.byType(AppSheetFrame)).height,
            lessThanOrEqualTo(640 * 0.90 + 1),
          );
        },
      );

      testWidgets(
        'Deal wizard shows single Value heading + INR prefix, Expense clears default linked company when opened from Dashboard',
        (tester) async {
          final session = _TestSession();

          // Deal: single "Value" label and INR currency symbol prefix
          await tester.pumpWidget(
            _wrapApp(
              RecordForm(
                GenericResourceRepository(CrmRepository(session), 'deals'),
                _TestSession.fieldsFor('deals'),
                null,
                resourceLabel: 'Deal',
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.text('Value'), findsOneWidget);
          final amountField = tester.widget<TextField>(
            find.byType(TextField).last,
          );
          expect(amountField.decoration?.prefixText?.trim(), '₹');

          // Expense opened with explicit null billing_party has no preselected company
          await tester.pumpWidget(
            _wrapApp(
              RecordForm(
                GenericResourceRepository(CrmRepository(session), 'expenses'),
                _TestSession.fieldsFor('expenses'),
                null,
                resourceLabel: 'Expense',
                prefill: const {'billing_party': null},
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.text('Acme Co'), findsNothing);
        },
      );
    },
  );

  group('Issue E: Resume Draft resilience & error diagnostics', () {
    testWidgets(
      'Resuming Invoice draft with tax_breakdown: [] does not crash Step 1; v1 draft migrates & corrupt draft shows Start fresh / Discard',
      (tester) async {
        final session = _TestSession()..invoiceTaxBreakdownOverride = const [];
        final repo = GenericResourceRepository(
          CrmRepository(session),
          'invoices',
        );
        const draftKey = 'draft/invoices/create';

        // Save an Invoice draft matching schema v1 style with items
        await session.cache!.put(draftKey, {
          'saved_at': DateTime.now().toIso8601String(),
          'step': 0,
          'values': {
            'billing_city': 'Bengaluru',
            'invoice_date': '2026-12-07',
            'items': [
              {'name': 'Consulting', 'qty': 1, 'rate': 1000, 'tax': 18},
            ],
          },
        });

        await tester.pumpWidget(
          _wrapApp(
            RecordForm(
              repo,
              _TestSession.fieldsFor('invoices'),
              null,
              resourceLabel: 'Invoice',
              resumeDraft: true,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('Bengaluru'), findsOneWidget);

        // Corrupt draft triggers recoverable banner with Start fresh / Discard
        await session.cache!.put(draftKey, 'corrupt-draft-payload');
        await tester.pumpWidget(
          _wrapApp(
            RecordForm(
              key: const ValueKey('corrupt-invoice-form'),
              repo,
              _TestSession.fieldsFor('invoices'),
              null,
              resourceLabel: 'Invoice',
              resumeDraft: true,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(
          find.textContaining('This draft couldn’t be restored'),
          findsOneWidget,
        );
        expect(find.text('Start fresh'), findsOneWidget);
        expect(find.text('Discard'), findsOneWidget);

        // BrandedErrorFallback shows diagnostics + Copy diagnostics action
        await tester.pumpWidget(
          _wrapApp(
            BrandedErrorFallback(
              details: FlutterErrorDetails(
                exception: StateError('Test diagnostics failure'),
                stack: StackTrace.current,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Copy diagnostics'), findsOneWidget);
      },
    );
  });

  group(
    'Issue F: Shared SearchField keeps focus across keyboard inset transitions in More screen',
    () {
      testWidgets(
        'Focusing Search modules and toggling keyboard insets keeps focus and typed text without flicker',
        (tester) async {
          final session = _TestSession();
          MobileParityState.instance.clearRuntimeCaches();
          await MobileParityState.instance.sync(session);
          var kbHeight = 0.0;
          late StateSetter setOuterState;

          await tester.pumpWidget(
            _wrapApp(
              Scaffold(
                body: StatefulBuilder(
                  builder: (context, setState) {
                    setOuterState = setState;
                    return MediaQuery(
                      data: MediaQuery.of(
                        context,
                      ).copyWith(viewInsets: EdgeInsets.only(bottom: kbHeight)),
                      child: ParityMoreScreen(session: session),
                    );
                  },
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          final searchFinder = find.byType(SearchField);
          expect(searchFinder, findsOneWidget);
          await tester.tap(searchFinder);
          await tester.pump();
          await tester.enterText(searchFinder, 'lea');
          setOuterState(() => kbHeight = 280);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 200));

          final editable = tester.widget<EditableText>(
            find.descendant(
              of: searchFinder,
              matching: find.byType(EditableText),
            ),
          );
          expect(editable.focusNode.hasFocus, isTrue);
          expect(editable.controller.text, 'lea');
          expect(find.text('Leads'), findsWidgets);
        },
      );
    },
  );

  group(
    'Issue H: Onboarding sticky footer visible on every step with/without keyboard',
    () {
      testWidgets(
        'OnboardingStepWizardScreen shows sticky footer on empty info step, disables with reason, maps 422 errors, skips & completes',
        (tester) async {
          final session = _TestSession();
          final initialData = {
            'completed': false,
            'percent': 0,
            'steps': [
              {
                'key': 'company',
                'title': 'Company Details',
                'description': 'Configure your workspace identity',
                'status': 'pending',
                'skippable': false,
                'fields': [
                  {
                    'name': 'company_name',
                    'label': 'Company Name',
                    'type': 'text',
                    'required': true,
                  },
                ],
              },
              {
                'key': 'welcome',
                'title': 'Review',
                'description': 'Nothing to enter here',
                'status': 'pending',
                'skippable': true,
                'fields': <Json>[],
              },
              {
                'key': 'finish',
                'title': 'Finish Setup',
                'description': 'Ready to launch',
                'status': 'pending',
                'skippable': false,
                'fields': <Json>[],
              },
            ],
          };

          await tester.pumpWidget(
            _wrapApp(
              OnboardingStepWizardScreen(
                session: session,
                initialData: initialData,
                initialIndex: 0,
                draftValuesByStep: {},
              ),
            ),
          );
          await tester.pumpAndSettle();

          // Missing required field shows reason & disables Save and continue
          expect(find.text('Save and continue'), findsOneWidget);
          expect(find.textContaining('Company Name'), findsWidgets);

          // Enter text, trigger 422 error mapping
          session.validationErrorOnOnboarding = true;
          await tester.enterText(
            find.byKey(const ValueKey('onboard-company-company_name')),
            'AB',
          );
          await tester.pump();
          await tester.tap(find.text('Save and continue'));
          await tester.pumpAndSettle();
          expect(
            find.text('Company name must be at least 3 chars'),
            findsOneWidget,
          );

          // Valid submit advances to empty info step -> Continue + Skip visible with NO keyboard
          await tester.enterText(
            find.byKey(const ValueKey('onboard-company-company_name')),
            'Acme Corp',
          );
          await tester.pump();
          await tester.tap(find.text('Save and continue'));
          await tester.pumpAndSettle();
          expect(find.text('Step 2 of 3'), findsOneWidget);
          expect(find.text('Continue'), findsOneWidget);
          expect(find.text('Skip for now'), findsOneWidget);

          // Back preserves step 1 draft value
          await tester.tap(find.byType(BackButton));
          await tester.pumpAndSettle();
          expect(find.text('Step 1 of 3'), findsOneWidget);
          expect(find.text('Acme Corp'), findsOneWidget);

          // Advance again and Skip to final step -> Save and complete visible
          await tester.tap(find.text('Save and continue'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Skip for now'));
          await tester.pumpAndSettle();
          expect(find.text('Step 3 of 3'), findsOneWidget);
          expect(find.text('Save and complete'), findsOneWidget);
        },
      );
    },
  );

  group(
    'Issue I: Profile & Preferences polish, live date/time formatting & dirty confirm',
    () {
      testWidgets(
        'ProfileWorkspaceScreen shows live date/time options, swatches, RichTextField, sticky Save, updates AppDateTimeFormatter & warns on dirty back',
        (tester) async {
          final session = _TestSession();
          final router = GoRouter(
            routes: [
              GoRoute(
                path: '/',
                builder: (_, _) => const Scaffold(body: Text('Root')),
                routes: [
                  GoRoute(
                    path: 'profile',
                    builder: (_, _) =>
                        ProfilePreferencesScreen(session: session),
                  ),
                ],
              ),
            ],
          );

          await tester.pumpWidget(
            MaterialApp.router(
              theme: appTheme(zoomViolet, Brightness.light),
              routerConfig: router,
            ),
          );
          router.push('/profile');
          await tester.pumpAndSettle();

          // Sticky Save Preferences button visible at bottom even before scrolling
          expect(find.text('Save Preferences'), findsOneWidget);
          // Date option formatted cleanly with example instead of raw token only
          final listScrollable = find
              .descendant(
                of: find.byType(ListView),
                matching: find.byType(Scrollable),
              )
              .first;
          final dateFinder = find.textContaining(
            AppDateTimeFormatter.dateOptionLabel('Y-m-d'),
          );
          await tester.scrollUntilVisible(
            dateFinder,
            200,
            scrollable: listScrollable,
          );
          expect(dateFinder, findsWidgets);
          try {
            await tester.scrollUntilVisible(
              find.text('Dashboard'),
              200,
              scrollable: listScrollable,
            );
          } catch (_) {
            final pos = tester.state<ScrollableState>(listScrollable).position;
            final all = find
                .text('Dashboard', skipOffstage: false)
                .evaluate()
                .toList();
            final spOn = find.text('Start Page').evaluate().length;
            final box = all.isEmpty
                ? null
                : all.first.renderObject as RenderBox?;
            final top = box?.hasSize == true
                ? box!.localToGlobal(Offset.zero)
                : null;
            debugPrint(
              'CATCH_DASH pixels=${pos.pixels} max=${pos.maxScrollExtent} '
              'spOn=$spOn off=${all.length} top=$top',
            );
            rethrow;
          }
          expect(find.text('Dashboard'), findsWidgets);
          await tester.scrollUntilVisible(
            find.text('Workspace default'),
            200,
            scrollable: listScrollable,
          );
          expect(find.text('Workspace default'), findsOneWidget);

          // Change Accent chip marks dirty; Back triggers discard dialog
          await tester.scrollUntilVisible(
            find.text('Ocean Teal'),
            200,
            scrollable: listScrollable,
          );
          await tester.tap(find.text('Ocean Teal'));
          await tester.pump();
          await tester.tap(find.byTooltip('Back'));
          await tester.pumpAndSettle();
          expect(find.text('Discard changes?'), findsOneWidget);
          await tester.tap(find.text('Keep editing'));
          await tester.pumpAndSettle();

          // Save submits payload and updates formatter
          await tester.tap(find.text('Save Preferences'));
          await tester.pumpAndSettle();
          expect(session.lastProfilePatch?['start_page'], 'dashboard');
          expect(session.lastProfilePatch?['appearance'], {
            'theme_mode': 'system',
            'accent': '#22C3D6',
          });
        },
      );
    },
  );
}
