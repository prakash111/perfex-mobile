import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:perfex_mobile/app/dashboard.dart';
import 'package:perfex_mobile/app/dashboard_widgets.dart';
import 'package:perfex_mobile/app/theme.dart';
import 'package:perfex_mobile/app/workspace.dart';
import 'package:perfex_mobile/app/workspace_tools.dart';
import 'package:perfex_mobile/core/session.dart';
import 'package:perfex_mobile/data/cache.dart';
import 'package:perfex_mobile/data/repository.dart';

class _ReportCache implements DeviceCache {
  final store = <String, Object?>{};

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

// Copied directly from the CRM server response for report 20 (Invoice revenue)
// on 5 Dec 2026, with an unpaid ₹6,900.00 invoice dated Dec 2026.
Json _realInvoiceRevenueFixture({
  String period = 'month',
  bool emptyPeriod = false,
  bool stringAndNullNumbers = false,
}) {
  final allMonths = [
    ('2026-01-01', 'Jan 2026', 0),
    ('2026-02-01', 'Feb 2026', 0),
    ('2026-03-01', 'Mar 2026', 0),
    ('2026-04-01', 'Apr 2026', 0),
    ('2026-05-01', 'May 2026', 0),
    ('2026-06-01', 'Jun 2026', 0),
    ('2026-07-01', 'Jul 2026', 0),
    ('2026-08-01', 'Aug 2026', 0),
    ('2026-09-01', 'Sep 2026', 0),
    ('2026-10-01', 'Oct 2026', 0),
    ('2026-11-01', 'Nov 2026', 0),
    ('2026-12-01', 'Dec 2026', emptyPeriod ? 0 : 6900),
  ];
  return {
    'key': '20',
    'source': 'invoices',
    'flag': 'revenue',
    'title': 'Invoice revenue',
    'visualization': 'bar',
    'rows': [
      for (final (key, label, total) in allMonths)
        {
          'key': key,
          'label': label,
          'color': null,
          'values': {
            'sum:total': stringAndNullNumbers ? '$total' : total,
            'sum:amount_paid': 0,
            'sum:amount_due': total,
            'count': total > 0 ? 1 : 0,
          },
        },
    ],
    'totals': {
      'sum:total': emptyPeriod ? 0 : (stringAndNullNumbers ? '6900' : 6900),
      'sum:amount_paid': 0,
      'sum:amount_due': emptyPeriod ? 0 : 6900,
      'count': emptyPeriod ? 0 : 1,
    },
    'chart': {
      'data': [
        for (final (index, (_, label, total)) in allMonths.indexed)
          {
            'label': label,
            'v0': stringAndNullNumbers ? (index == 0 ? null : '$total') : total,
            'v1': 0,
            'v2': total,
          },
      ],
      'series': [
        {'field': 'v0', 'label': 'Invoiced', 'color': '#3b82f6'},
        {'field': 'v1', 'label': 'Paid', 'color': '#22c55e'},
        {'field': 'v2', 'label': 'Outstanding', 'color': '#f59e0b'},
      ],
      'colors': ['#3b82f6'],
      'yFormat': {
        'style': 'currency',
        'currency': 'INR',
        'maximumFractionDigits': 0,
      },
    },
    'summary': {
      'available': true,
      'period': period,
      'currency': 'INR',
      'billed': emptyPeriod ? 0 : 6900,
      'paid': 0,
      'collected': 0,
      'outstanding': emptyPeriod ? 0 : 6900,
      'overdue': 0,
      'change_percent': null,
      'billed_change_percent': emptyPeriod ? null : 15.0,
      'invoice_count': emptyPeriod ? 0 : 1,
      'period_invoice_count': emptyPeriod ? 0 : 1,
    },
    'breakdown': {
      'statuses': emptyPeriod
          ? <Json>[]
          : [
              {'key': 'paid', 'label': 'Paid', 'count': 0, 'amount': 0},
              {'key': 'unpaid', 'label': 'Unpaid', 'count': 1, 'amount': 6900},
              {'key': 'overdue', 'label': 'Overdue', 'count': 0, 'amount': 0},
            ],
      'top_customers': emptyPeriod
          ? <Json>[]
          : [
              {'name': 'prakash singh', 'count': 1, 'billed': 6900, 'paid': 0},
            ],
    },
    'truncated': false,
  };
}

class _ReportSession extends Session {
  _ReportSession({this.emptyPeriod, this.failOnce = false, this.delay})
    : super(openCache: (_) async => _ReportCache()) {
    stage = Stage.ready;
    cache = _ReportCache();
    bootstrap = {
      'currency': 'INR',
      'locale': 'en_IN',
      'staff': {'id': 1, 'name': 'Aman Kumar'},
      'menu': [
        {'name': 'invoices', 'label': 'Invoices'},
        {'name': 'deals', 'label': 'Deals'},
        {'name': 'tasks', 'label': 'Tasks'},
      ],
      'permissions': {
        'invoices': {'view_any': true, 'create': true},
        'deals': {'view_any': true, 'create': true},
        'tasks': {'view_any': true, 'create': true},
      },
      'features': {'reports': true},
    };
  }

  final String? emptyPeriod;
  bool failOnce;
  final Duration? delay;
  double billedAmount = 6900;

  final List<({String path, Json? query})> requests = [];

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
    requests.add((path: path, query: query));
    if (delay != null) await Future<void>.delayed(delay!);
    if (failOnce) {
      failOnce = false;
      throw DioException.connectionError(
        requestOptions: RequestOptions(path: path),
        reason: 'Offline',
      );
    }

    if (path == 'flutter/v1/dashboard') {
      return switch (query?['section']) {
        'agenda' => {
          'items': <Json>[],
          'sources': ['tasks', 'leads', 'invoices'],
          'task_attention_count': 0,
          'unread_count': 0,
        },
        'insights' => {
          'deals': {
            'report_id': '4',
            'groups': [
              {'name': 'Qualified', 'count': 2},
              {'name': 'Proposal', 'count': 1},
            ],
          },
          'tasks': {
            'report_id': '25',
            'groups': [
              {'name': 'In Progress', 'count': 3},
              {'name': 'Not Started', 'count': 2},
            ],
          },
        },
        _ => {
          'available': true,
          'currency': 'INR',
          'report_id': '20',
          'invoice_count': 1,
          'period_invoice_count': 1,
          'revenue': 0,
          'change_percent': null,
          'billed_change_percent': 15.0,
          'kpis': {
            'billed': billedAmount,
            'paid': 0,
            'outstanding': billedAmount,
            'overdue': 0,
          },
          'points': <Json>[],
        },
      };
    }

    if (path == 'flutter/v1/reports/20') {
      final period = query?['period']?.toString() ?? 'month';
      final isEmpty = emptyPeriod == period;
      final fixture = _realInvoiceRevenueFixture(
        period: period,
        emptyPeriod: isEmpty,
      );
      if (!isEmpty && billedAmount != 6900) {
        (fixture['summary'] as Json)['billed'] = billedAmount;
        (fixture['summary'] as Json)['outstanding'] = billedAmount;
        final chartData = fixture['chart']['data'] as List;
        (chartData.last as Json)['v0'] = billedAmount;
      }
      return fixture;
    }

    if (path == 'flutter/v1/reports/31') {
      return {
        'key': '31',
        'source': 'lead_conversions',
        'flag': 'conversions',
        'title': 'Conversions by month',
        'visualization': 'bar',
        'rows': [
          for (final (key, label) in [
            ('2026-05-01', 'May 2026'),
            ('2026-06-01', 'Jun 2026'),
            ('2026-07-01', 'Jul 2026'),
            ('2026-08-01', 'Aug 2026'),
            ('2026-09-01', 'Sep 2026'),
            ('2026-10-01', 'Oct 2026'),
            ('2026-11-01', 'Nov 2026'),
            ('2026-12-01', 'Dec 2026'),
          ])
            {
              'key': key,
              'label': label,
              'values': {'distinct:lead': 0},
            },
        ],
        'totals': {'distinct:lead': 0},
        'chart': {
          'data': [
            for (final label in [
              'May 2026',
              'Jun 2026',
              'Jul 2026',
              'Aug 2026',
              'Sep 2026',
              'Oct 2026',
              'Nov 2026',
              'Dec 2026',
            ])
              {'label': label, 'v0': 0},
          ],
          'series': [
            {'field': 'v0', 'label': 'Converted', 'color': '#3b82f6'},
          ],
          'yFormat': {'maximumFractionDigits': 0},
        },
        'truncated': false,
      };
    }

    if (path == 'flutter/v1/reports/4') {
      return {
        'key': '4',
        'source': 'deals',
        'flag': 'pipeline-by-stage',
        'title': 'Open deals by stage',
        'visualization': 'bar',
        'rows': [
          {
            'key': '1',
            'label': 'Qualified',
            'color': '#3b82f6',
            'values': {'sum:value': 50000, 'count': 2},
          },
          {
            'key': '2',
            'label': 'Proposal',
            'color': '#22c55e',
            'values': {'sum:value': 80000, 'count': 1},
          },
        ],
        'totals': {'sum:value': 130000, 'count': 3},
        'chart': {
          'data': [
            {'label': 'Qualified', 'v0': 50000},
            {'label': 'Proposal', 'v0': 80000},
          ],
          'series': [
            {'field': 'v0', 'label': 'Value', 'color': '#3b82f6'},
          ],
          'colors': ['#3b82f6', '#22c55e'],
          'yFormat': {
            'style': 'currency',
            'currency': 'INR',
            'maximumFractionDigits': 0,
          },
        },
        'truncated': false,
      };
    }

    if (path == 'flutter/v1/reports/25') {
      return {
        'key': '25',
        'source': 'tasks',
        'flag': 'by-status',
        'title': 'Open tasks by status',
        'visualization': 'donut',
        'rows': [
          {
            'key': '1',
            'label': 'In Progress',
            'color': '#3b82f6',
            'values': {'count': 3},
          },
          {
            'key': '2',
            'label': 'Not Started',
            'color': '#64748b',
            'values': {'count': 2},
          },
        ],
        'totals': {'count': 5},
        'chart': {
          'data': [
            {'label': 'In Progress', 'v0': 3},
            {'label': 'Not Started', 'v0': 2},
          ],
          'series': [
            {'field': 'v0', 'label': 'Tasks', 'color': '#3b82f6'},
          ],
          'colors': ['#3b82f6', '#64748b'],
          'yFormat': {'maximumFractionDigits': 0},
        },
        'truncated': false,
      };
    }

    throw StateError('Unexpected path: $path');
  }
}

void main() {
  test(
    'rolling window ends at December 2026 on 5 Dec 2026 and handles year rollover',
    () {
      final fixture = _realInvoiceRevenueFixture();
      final points = mergeReportPoints(fixture);
      final dec5 = DateTime(2026, 12, 5);

      final monthWindow = rollingMonthlyWindow(
        points,
        period: 'month',
        now: dec5,
      );
      expect(monthWindow.map((p) => p['label']).toList(), [
        'May 2026',
        'Jun 2026',
        'Jul 2026',
        'Aug 2026',
        'Sep 2026',
        'Oct 2026',
        'Nov 2026',
        'Dec 2026',
      ]);
      expect(shortMonthLabels(monthWindow), [
        'May',
        'Jun',
        'Jul',
        'Aug',
        'Sep',
        'Oct',
        'Nov',
        'Dec',
      ]);

      final quarterWindow = rollingMonthlyWindow(
        points,
        period: 'quarter',
        now: dec5,
      );
      expect(quarterWindow.map((p) => p['label']).toList(), [
        'Oct 2026',
        'Nov 2026',
        'Dec 2026',
      ]);

      final yearWindow = rollingMonthlyWindow(
        points,
        period: 'year',
        now: dec5,
      );
      expect(yearWindow, hasLength(12));
      expect(yearWindow.first['label'], 'Jan 2026');
      expect(yearWindow.last['label'], 'Dec 2026');

      final crossYearPoints = [
        for (var m = 8; m <= 12; m++)
          {
            'key': '2025-${m.toString().padLeft(2, '0')}-01',
            'label': '${['Aug', 'Sep', 'Oct', 'Nov', 'Dec'][m - 8]} 2025',
            'v0': 10,
          },
        for (var m = 1; m <= 3; m++)
          {
            'key': '2026-0$m-01',
            'label': '${['Jan', 'Feb', 'Mar'][m - 1]} 2026',
            'v0': 20,
          },
      ];
      final mar5 = DateTime(2026, 3, 5);
      final crossWindow = rollingMonthlyWindow(
        crossYearPoints,
        period: 'month',
        now: mar5,
      );
      expect(shortMonthLabels(crossWindow), [
        'Aug',
        'Sep',
        'Oct',
        'Nov',
        'Dec',
        'Jan\n2026',
        'Feb',
        'Mar',
      ]);
    },
  );

  test(
    'parses string numbers, nulls, and empty series from server fixture safely',
    () {
      final stringFixture = _realInvoiceRevenueFixture(
        stringAndNullNumbers: true,
      );
      final points = mergeReportPoints(stringFixture);
      expect(points, hasLength(12));
      expect(parseReportNum(points.first['v0']), isNull);
      expect(parseReportNum(points.last['v0']), 6900.0);

      final emptyPoints = mergeReportPoints({
        'chart': {'data': <Object>[], 'series': <Object>[]},
        'rows': <Object>[],
      });
      expect(emptyPoints, isEmpty);
    },
  );

  testWidgets(
    'report screen displays loading, loaded at 360dp with golden, tap callout, and period chips',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 800);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      final session = _ReportSession(delay: const Duration(milliseconds: 20));
      addTearDown(session.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: appTheme(zoomViolet, Brightness.light),
          home: Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: true),
              child: ReportScreen(
                api: CrmRepository(session),
                reportKey: '20',
                clock: () => DateTime(2026, 12, 5),
              ),
            ),
          ),
        ),
      );

      // Loading skeleton
      expect(find.byType(DashboardSkeleton), findsWidgets);
      await tester.pumpAndSettle();

      // Title is report's own name, never bare "Report"
      expect(find.text('Invoice revenue'), findsOneWidget);
      expect(find.text('Report'), findsNothing);

      // Summary + short non-truncated month labels + breakdowns
      expect(find.text('₹6,900.00'), findsWidgets);
      expect(find.textContaining('15% vs previous period'), findsOneWidget);
      for (final m in [
        'May',
        'Jun',
        'Jul',
        'Aug',
        'Sep',
        'Oct',
        'Nov',
        'Dec',
      ]) {
        expect(find.text(m), findsOneWidget);
      }
      expect(find.textContaining('…'), findsNothing);
      await expectLater(
        find.byType(Scaffold),
        matchesGoldenFile('goldens/report-invoice-revenue-360.png'),
      );

      // Scroll down to verify below-the-fold breakdowns, then back up to chart
      await tester.scrollUntilVisible(find.text('Top customers'), 200);
      expect(find.text('Status breakdown'), findsOneWidget);
      expect(find.text('Top customers'), findsOneWidget);
      expect(find.text('prakash singh'), findsOneWidget);

      await tester.scrollUntilVisible(find.text('Dec'), -200);
      await tester.pumpAndSettle();

      // Tap Dec bar to show exact month & amount callout
      await tester.tap(find.text('Dec'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Dec 2026 · ₹6,900.00'), findsOneWidget);

      // Period chips trigger new requests with period parameter
      await tester.scrollUntilVisible(
        find.widgetWithText(ChoiceChip, 'Quarter'),
        -200,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ChoiceChip, 'Quarter'));
      await tester.pumpAndSettle();
      expect(
        session.requests.any(
          (r) =>
              r.path == 'flutter/v1/reports/20' &&
              r.query?['period'] == 'quarter',
        ),
        isTrue,
      );
      expect(find.text('Oct'), findsOneWidget);
      expect(find.text('May'), findsNothing);

      await tester.tap(find.widgetWithText(ChoiceChip, 'Year'));
      await tester.pumpAndSettle();
      expect(
        session.requests.any(
          (r) =>
              r.path == 'flutter/v1/reports/20' && r.query?['period'] == 'year',
        ),
        isTrue,
      );
      expect(find.text('Jan'), findsOneWidget);
      expect(find.text('Dec'), findsOneWidget);
    },
  );

  testWidgets(
    'report screen handles zero-max bars, empty period state, and error retry',
    (tester) async {
      final session = _ReportSession(emptyPeriod: 'month', failOnce: true);
      addTearDown(session.dispose);
      var created = false;

      await tester.pumpWidget(
        MaterialApp(
          theme: appTheme(zoomViolet, Brightness.light),
          home: Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: true),
              child: ReportScreen(
                api: CrmRepository(session),
                reportKey: '20',
                clock: () => DateTime(2026, 12, 5),
                onCreateInvoice: () => created = true,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Error state with Retry
      expect(find.text('Couldn’t load report'), findsOneWidget);
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();

      // Empty period state ("No invoices in this period" + "Create invoice")
      expect(find.text('No invoices in this period'), findsOneWidget);
      await tester.tap(find.text('Create invoice'));
      await tester.pump();
      expect(created, isTrue);

      // Switch to Quarter where data exists
      await tester.tap(find.widgetWithText(ChoiceChip, 'Quarter'));
      await tester.pumpAndSettle();
      expect(find.text('₹6,900.00'), findsWidgets);

      // Zero-max bars on generic monthly bar chart
      await tester.pumpWidget(
        MaterialApp(
          theme: appTheme(zoomViolet, Brightness.light),
          home: Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: true),
              child: ReportScreen(
                api: CrmRepository(session),
                reportKey: '31',
                clock: () => DateTime(2026, 12, 5),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Conversions by month'), findsWidgets);
      expect(find.text('Dec'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('open deals by stage and open tasks by status render real data', (
    tester,
  ) async {
    final session = _ReportSession();
    addTearDown(session.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme(zoomViolet, Brightness.light),
        home: ReportScreen(
          api: CrmRepository(session),
          reportKey: '4',
          clock: () => DateTime(2026, 12, 5),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Open deals by stage'), findsOneWidget);
    expect(find.byType(StackedBar), findsOneWidget);
    expect(find.text('Qualified'), findsOneWidget);
    expect(find.text('Proposal'), findsOneWidget);
    expect(find.text('₹50,000.00'), findsOneWidget);
    expect(find.text('₹80,000.00'), findsOneWidget);

    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme(zoomViolet, Brightness.light),
        home: ReportScreen(
          api: CrmRepository(session),
          reportKey: '25',
          clock: () => DateTime(2026, 12, 5),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Open tasks by status'), findsOneWidget);
    expect(find.byType(DonutChart), findsOneWidget);
    expect(find.text('In Progress'), findsOneWidget);
    expect(find.text('Not Started'), findsOneWidget);
  });

  testWidgets(
    'integration: Home -> Open report matches Dashboard totals and refreshes on invoice change',
    (tester) async {
      final session = _ReportSession();
      addTearDown(session.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: appTheme(zoomViolet, Brightness.light),
          home: Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: true),
              child: Navigator(
                onGenerateRoute: (_) => MaterialPageRoute<void>(
                  builder: (navContext) => Workspace(
                    session: session,
                    clock: () => DateTime(2026, 12, 5, 10),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Dashboard shows Total billed ₹6,900.00 and clarifies Paid vs Total billed
      expect(find.text('Total billed'), findsOneWidget);
      expect(find.text('₹6,900.00'), findsWidgets);
      expect(
        find.text('Collected this month · Total billed ₹6,900.00'),
        findsOneWidget,
      );

      // Verify invalidation refreshes report data without stale cache
      session.billedAmount = 8500;
      session.invalidateReports();
      await tester.pumpAndSettle();
      expect(find.text('₹8,500.00'), findsWidgets);

      // Open ReportScreen via reportPage matching Home's report_id 20
      await tester.pumpWidget(
        MaterialApp(
          theme: appTheme(zoomViolet, Brightness.light),
          home: reportPage(
            CrmRepository(session),
            '20',
            clock: () => DateTime(2026, 12, 5),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Invoice revenue'), findsOneWidget);
      expect(find.text('₹8,500.00'), findsWidgets);
      expect(find.text('Dec'), findsOneWidget);
    },
  );
}
