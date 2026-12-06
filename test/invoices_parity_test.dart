import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:perfex_mobile/app/invoices_screen.dart';
import 'package:perfex_mobile/app/theme.dart';
import 'package:perfex_mobile/core/session.dart';
import 'package:perfex_mobile/shared/formatters.dart';

class _InvoicesParityMockSession extends Session {
  _InvoicesParityMockSession() {
    stage = Stage.ready;
    bootstrap = {
      'user': {'id': 1, 'name': 'Alex Admin', 'super_admin': true},
      'currency': 'INR',
      'timezone': 'Asia/Kolkata',
      'features': {'invoice_actions': true},
      'menu': [
        {'name': 'invoices', 'label': 'Invoices', 'icon': 'receipt'},
      ],
    };
  }

  final List<({String method, String path, Json? query, Json? data})> calls =
      [];
  bool forbidden = false;
  bool failList = false;
  bool emptyList = false;
  bool canCreate = true;
  bool canUpdateAny = true;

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
    calls.add((method: method, path: path, query: query, data: data));
    if (path == 'flutter/v1/bootstrap') return bootstrap;

    if (path == 'mobile/invoices/meta') {
      if (forbidden) {
        final req = RequestOptions(path: path);
        throw DioException.badResponse(
          statusCode: 403,
          requestOptions: req,
          response: Response(requestOptions: req, statusCode: 403),
        );
      }
      return {
        'base_currency': 'INR',
        'default_sort': 'invoice_date',
        'default_dir': 'desc',
        'statuses': [
          {'code': 'all', 'label': 'All'},
          {'code': 'draft', 'label': 'Draft'},
          {'code': 'unpaid', 'label': 'Unpaid'},
          {'code': 'partially_paid', 'label': 'Partially paid'},
          {'code': 'overdue', 'label': 'Overdue'},
          {'code': 'paid', 'label': 'Paid'},
          {'code': 'cancelled', 'label': 'Cancelled'},
        ],
        'saved_views': [
          {'id': 'all-invoices', 'name': 'All invoices', 'builtin': true},
          {'id': 'overdue-invoices', 'name': 'Overdue', 'builtin': true},
        ],
        'sorts': [
          {'key': 'invoice_date', 'label': 'Invoice date'},
          {'key': 'total', 'label': 'Total'},
        ],
        'create_options': [
          if (canCreate)
            {
              'key': 'create_invoice',
              'label': 'Create Invoice',
              'icon': 'plus',
            },
          if (canUpdateAny)
            {
              'key': 'record_bulk_payment',
              'label': 'Record bulk payment',
              'icon': 'banknotes',
            },
        ],
        'permissions': {
          'view': true,
          'create': canCreate,
          'update_any': canUpdateAny,
          'delete_any': true,
          'bulk_delete': true,
          'recurring_view': true,
          'recurring_create': true,
        },
        'filter_options': {
          'customers': [
            {
              'key': 'Modules\\Companies\\Models\\Company:5',
              'id': 5,
              'type': 'Modules\\Companies\\Models\\Company',
              'name': 'prakash singh',
            },
          ],
          'sale_agents': [
            {'id': 1, 'name': 'Alex Admin (Me)'},
          ],
          'deals': <Json>[],
          'projects': <Json>[],
          'currencies': [
            {'code': 'INR', 'symbol': '₹'},
            {'code': 'USD', 'symbol': r'$'},
          ],
        },
      };
    }

    if (path == 'mobile/invoices') {
      if (failList) {
        final req = RequestOptions(path: path);
        throw DioException.badResponse(
          statusCode: 500,
          requestOptions: req,
          response: Response(requestOptions: req, statusCode: 500),
        );
      }
      if (emptyList) {
        return {
          'data': <Json>[],
          'next_page': null,
          'aggregates': {
            'total_count': 0,
            'by_currency': [
              {
                'currency': 'INR',
                'symbol': '₹',
                'outstanding_amount': 0,
                'formatted_outstanding': '₹0.00',
                'overdue_amount': 0,
                'formatted_overdue': '₹0.00',
              },
            ],
          },
        };
      }

      final statusFilter = query?['status']?.toString();
      final invFrom = query?['invoice_date_from']?.toString();
      final today = DateTime.now();
      final todayIso =
          '${today.year.toString().padLeft(4, '0')}-${today.month.toString().padLeft(2, '0')}-${today.day.toString().padLeft(2, '0')}';
      final allRows = <Json>[
        {
          'id': 1,
          'formatted_number': 'INV-DRAFT',
          'status': 'draft',
          'status_label': 'Draft',
          'is_overdue': false,
          'customer_name': 'prakash singh',
          'currency': 'INR',
          'currency_symbol': '₹',
          'total': 475,
          'formatted_total': '₹475.00',
          'amount_due': 475,
          'formatted_amount_due': '₹475.00',
          'invoice_date': todayIso,
          'due_date': '2026-12-20',
          'permissions': {'view': true, 'edit': true, 'delete': true},
        },
        {
          'id': 2,
          'formatted_number': 'INV-00001',
          'status': 'paid',
          'status_label': 'Paid',
          'is_overdue': false,
          'customer_name': 'prakash singh',
          'currency': 'INR',
          'currency_symbol': '₹',
          'total': 6900,
          'formatted_total': '₹6,900.00',
          'amount_due': 0,
          'formatted_amount_due': '₹0.00',
          'invoice_date': '2026-12-01',
          'due_date': '2026-12-15',
          'sale_agent_name': 'Alex Admin',
          'deal_name': 'Enterprise Plan',
          'permissions': {'view': true, 'edit': false, 'delete': false},
        },
        {
          'id': 3,
          'formatted_number': 'INV-00002',
          'status': 'partially_paid',
          'status_label': 'Partially paid',
          'is_overdue': true,
          'days_overdue': 3,
          'customer_name': 'Acme Pvt Ltd',
          'currency': 'INR',
          'currency_symbol': '₹',
          'total': 1000,
          'formatted_total': '₹1,000.00',
          'amount_due': 600,
          'formatted_amount_due': '₹600.00',
          'invoice_date': '2026-11-20',
          'due_date': '2026-12-03',
          'permissions': {'view': true, 'edit': true, 'delete': false},
        },
        {
          'id': 4,
          'formatted_number': 'INV-00003',
          'status': 'unpaid',
          'status_label': 'Unpaid',
          'is_sent': true,
          'is_overdue': false,
          'due_in_days': 4,
          'customer_name': 'Void Client',
          'currency': 'USD',
          'currency_symbol': r'$',
          'total': 250,
          'formatted_total': r'$250.00',
          'amount_due': 250,
          'formatted_amount_due': r'$250.00',
          'invoice_date': '2026-12-05',
          'due_date': '2026-12-10',
          'permissions': {'view': true, 'edit': true, 'delete': true},
        },
      ];

      final filtered = allRows.where((r) {
        if (statusFilter != null && statusFilter != 'all') {
          if (statusFilter == 'overdue') return r['is_overdue'] == true;
          if (r['status'] != statusFilter) return false;
        }
        if (invFrom != null &&
            (r['invoice_date']?.toString() ?? '').compareTo(invFrom) < 0) {
          return false;
        }
        return true;
      }).toList();

      return {
        'data': filtered,
        'next_page': null,
        'aggregates': {
          'total_count': filtered.length,
          'by_currency': statusFilter == 'draft'
              ? [
                  {
                    'currency': 'INR',
                    'symbol': '₹',
                    'outstanding_amount': 0,
                    'formatted_outstanding': '₹0.00',
                    'overdue_amount': 0,
                    'formatted_overdue': '₹0.00',
                  },
                ]
              : [
                  {
                    'currency': 'INR',
                    'symbol': '₹',
                    'outstanding_amount': 600,
                    'formatted_outstanding': '₹600.00',
                    'overdue_amount': 600,
                    'formatted_overdue': '₹600.00',
                  },
                  {
                    'currency': 'USD',
                    'symbol': r'$',
                    'outstanding_amount': 250,
                    'formatted_outstanding': r'$250.00',
                    'overdue_amount': 0,
                    'formatted_overdue': r'$0.00',
                  },
                ],
        },
      };
    }

    if (path == 'mobile/recurring-invoices') {
      return {
        'data': [
          {
            'id': 9,
            'name': 'Monthly Retainer',
            'customer_name': 'prakash singh',
            'currency': 'INR',
            'currency_symbol': '₹',
            'total': 4500,
            'formatted_total': '₹4,500.00',
            'interval_label': 'Every 1 month',
            'next_recurring_date': '2027-01-06',
            'is_active': true,
            'status': 'active',
            'status_label': 'Active',
            'permissions': {'edit': true, 'delete': true},
          },
        ],
        'next_page': null,
        'permissions': {'create': true},
      };
    }

    return {'data': <Json>[]};
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Shared DocumentNumberFormatter & MoneyFormatter', () {
    test(
      'DocumentNumberFormatter uses server strings & handles drafts safely',
      () {
        expect(
          DocumentNumberFormatter.format({
            'id': 1,
            'formatted_number': 'INV-00001',
          }),
          'INV-00001',
        );
        expect(
          DocumentNumberFormatter.format({
            'id': 1,
            'prefix': 'INV-',
            'number': null,
          }),
          'INV-DRAFT',
        );
        expect(
          DocumentNumberFormatter.format({
            'id': 9,
            'display_name': 'EST-00009',
          }),
          'EST-00009',
        );
        expect(DocumentNumberFormatter.format({'id': 7}), '#7');
      },
    );

    test(
      'MoneyFormatter uses server formatted totals & formats INR/USD cleanly',
      () {
        expect(
          MoneyFormatter.format(475, currency: 'INR', formatted: '₹475.00'),
          '₹475.00',
        );
        expect(MoneyFormatter.format(6900, currency: 'INR'), '₹6,900.00');
        expect(MoneyFormatter.format(250, currency: 'USD'), r'$250.00');
        expect(
          MoneyFormatter.format({'amount': 1250.5, 'currency': 'INR'}),
          '₹1,250.50',
        );
      },
    );
  });

  group('InvoicesScreen Web Parity', () {
    testWidgets(
      'renders INV-DRAFT & INV-00001 rows, per-currency summary, statuses, recurring tab, and + options',
      (tester) async {
        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final session = _InvoicesParityMockSession();

        await tester.pumpWidget(
          MaterialApp(
            theme: appTheme(zoomViolet, Brightness.light),
            home: InvoicesScreen(
              session: session,
              inTab: true,
              onCreateInvoice: () async {},
              onOpenInvoice: (_) {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Acceptance rows
        expect(find.text('INV-DRAFT'), findsOneWidget);
        expect(find.text('₹475.00'), findsOneWidget);
        expect(find.text('INV-00001'), findsOneWidget);
        expect(find.text('₹6,900.00'), findsOneWidget);
        expect(find.text('prakash singh'), findsWidgets);

        // Scroll slightly to confirm Partially paid row ("Due ₹600.00") & Overdue badge
        await tester.scrollUntilVisible(
          find.text('INV-00002'),
          150,
          scrollable: find
              .descendant(
                of: find.byKey(const PageStorageKey('invoices-parity-list')),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        expect(find.text('Due ₹600.00'), findsOneWidget);
        expect(find.text('Partially paid'), findsWidgets);

        // Scroll back to top and check Summary card: Outstanding ₹600.00 (draft excluded!) & USD switcher
        tester
            .widget<ListView>(
              find.byKey(const PageStorageKey('invoices-parity-list')),
            )
            .controller!
            .jumpTo(0);
        await tester.pumpAndSettle();
        expect(find.text('Outstanding'), findsOneWidget);
        expect(find.text('₹600.00'), findsWidgets);
        expect(find.textContaining('USD'), findsOneWidget);
        await tester.tap(find.textContaining('USD'));
        await tester.pumpAndSettle();
        expect(find.text(r'$250.00'), findsWidgets);

        // AppBar has single + create button (opens dropdown with Create Invoice + Record bulk payment) & NO AppBar search icon
        expect(find.byTooltip('Search CRM'), findsNothing);
        await tester.tap(find.byTooltip('Create invoice'));
        await tester.pumpAndSettle();
        expect(find.text('Record bulk payment'), findsOneWidget);
        Navigator.of(tester.element(find.text('Record bulk payment'))).pop();
        await tester.pumpAndSettle();

        // Status filter chip = Draft updates aggregates to ₹0.00 Outstanding
        await tester.tap(find.widgetWithText(ChoiceChip, 'Draft'));
        await tester.pumpAndSettle();
        expect(find.text('INV-DRAFT'), findsOneWidget);
        expect(find.text('INV-00001'), findsNothing);
        expect(find.text('₹0.00'), findsWidgets);

        // Integration check: Quick Invoice Date filter -> "Today" queries mobile/invoices with invoice_date_from
        await tester.tap(find.widgetWithText(FilterChip, 'Invoice date'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Today'));
        await tester.pumpAndSettle();
        expect(
          session.calls.any(
            (c) =>
                c.path == 'mobile/invoices' &&
                c.query?['invoice_date_from'] != null,
          ),
          isTrue,
        );
        await tester.tap(find.text('Clear all'));
        await tester.pumpAndSettle();

        // Switch to Recurring invoices tab
        await tester.tap(find.text('Recurring invoices'));
        await tester.pumpAndSettle();
        expect(find.text('Monthly Retainer'), findsOneWidget);
        expect(find.text('Every 1 month'), findsOneWidget);
        expect(find.text('₹4,500.00'), findsOneWidget);
      },
    );

    testWidgets('handles empty, 403 restricted & error states gracefully', (
      tester,
    ) async {
      final session = _InvoicesParityMockSession()..emptyList = true;
      await tester.pumpWidget(
        MaterialApp(
          theme: appTheme(zoomViolet, Brightness.light),
          home: InvoicesScreen(
            key: const ValueKey('inv-empty'),
            session: session,
            inTab: false,
            onCreateInvoice: () async {},
            onOpenInvoice: (_) {},
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('No invoices yet'), findsOneWidget);
      // Non-tab root gets semantic Back button
      expect(find.byTooltip('Back'), findsOneWidget);

      final deniedSession = _InvoicesParityMockSession()..forbidden = true;
      await tester.pumpWidget(
        MaterialApp(
          key: const ValueKey('app-inv-403'),
          theme: appTheme(zoomViolet, Brightness.light),
          home: InvoicesScreen(
            key: const ValueKey('inv-403'),
            session: deniedSession,
            inTab: true,
            onCreateInvoice: () async {},
            onOpenInvoice: (_) {},
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('Access restricted'), findsOneWidget);

      final errSession = _InvoicesParityMockSession()..failList = true;
      await tester.pumpWidget(
        MaterialApp(
          key: const ValueKey('app-inv-err'),
          theme: appTheme(zoomViolet, Brightness.light),
          home: InvoicesScreen(
            key: const ValueKey('inv-err'),
            session: errSession,
            inTab: true,
            onCreateInvoice: () async {},
            onOpenInvoice: (_) {},
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('Unable to load invoices'), findsOneWidget);
    });
  });
}
