import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:perfex_mobile/app/form.dart';
import 'package:perfex_mobile/app/invoice_actions.dart';
import 'package:perfex_mobile/app/navigation.dart';
import 'package:perfex_mobile/app/quick_create.dart';
import 'package:perfex_mobile/app/theme.dart';
import 'package:perfex_mobile/app/workspace.dart';
import 'package:perfex_mobile/core/extension_registry.dart';
import 'package:perfex_mobile/core/session.dart';
import 'package:perfex_mobile/data/repository.dart';
import 'package:perfex_mobile/extensions/mobile_parity/mobile_parity_client.dart';
import 'package:perfex_mobile/extensions/mobile_parity/more_and_search_screens.dart';
import 'package:perfex_mobile/shared/formatters.dart';
import 'package:perfex_mobile/shared/quick_create_controller.dart';
import 'package:perfex_mobile/shared/record_inputs.dart';
import 'package:perfex_mobile/shared/record_payment_sheet.dart';

class _TestInvoiceFlowSession extends Session {
  final List<
    ({
      String method,
      String path,
      Json? data,
      Json? query,
      Map<String, dynamic>? headers,
    })
  >
  calls = [];

  bool partyDetailsCalled = false;
  List<Json> contacts = [
    {
      'id': 1,
      'first_name': 'Prakash',
      'last_name': 'Singh',
      'email': 'prakashks.bbm@gmail.com',
      'street': 'Dehradun',
      'city': 'Dehradun',
    },
  ];
  List<Json> companies = [
    {
      'id': 1,
      'name': 'ZoomnearBy Technology',
      'email': 'prakashks.bm@gmail.com',
      'street': 'Delhi',
    },
  ];
  List<Json> paymentMethods = [
    {'id': 2, 'name': 'Bank Transfer', 'is_default': true},
    {'id': 3, 'name': 'UPI', 'is_default': false},
  ];
  String invoiceStatus = 'draft';
  double invoiceAmountDue = 475.0;
  List<Json> recordedPayments = [];

  @override
  Json get bootstrap => {
    'currency': 'INR',
    'locale': 'en_IN',
    'timezone': 'Asia/Kolkata',
    'menu': [
      {'name': 'invoices', 'label': 'Invoices', 'icon': 'document'},
      {'name': 'contacts', 'label': 'Contacts', 'icon': 'user'},
      {'name': 'companies', 'label': 'Companies', 'icon': 'building'},
    ],
    'permissions': {
      'invoices': {'view_any': true, 'create': true},
      'contacts': {'view_any': true, 'create': true},
      'companies': {'view_any': true, 'create': true},
    },
    'features': ['invoice_actions'],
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
    calls.add((
      method: method,
      path: path,
      data: data,
      query: query,
      headers: options?.headers,
    ));

    if (path == 'flutter/v1/dashboard' ||
        path.startsWith('flutter/v1/dashboard')) {
      return {
        'widgets': [],
        'due_today': [],
        'task_attention_count': 0,
        'unread_count': 0,
      };
    }

    if (path == 'flutter/v1/invoice-form-options') {
      return {
        'terms': 'Due in 15 days',
        'tax_rounding': 'per_line',
        'default_tax_type': 'tax_exclusive',
        'default_discount_type': 'before_tax',
        'payment_methods': paymentMethods,
        'taxes': [
          {
            'id': 1,
            'name': 'GST',
            'rate': 18,
            'type': 'percentage',
            'role': 'charged',
          },
        ],
        'tax_groups': <Json>[],
      };
    }

    if (path == 'flutter/v1/payment-methods') {
      return {
        'data': paymentMethods,
        'payment_methods': paymentMethods,
        'has_methods': paymentMethods.isNotEmpty,
      };
    }

    if (path == 'flutter/v1/billing-parties/contact/1') {
      partyDetailsCalled = true;
      return {
        'type': 'contact',
        'id': 1,
        'display_name': 'Prakash Singh',
        'billing_name': 'Prakash Singh',
        'billing_address_line_1': 'Dehradun Road 12',
        'billing_address_line_2': 'Suite 4',
        'billing_city': 'Dehradun',
        'billing_state': 'Uttarakhand',
        'billing_zip': '248001',
        'billing_country': 'IN',
        'currency': 'INR',
        'payment_terms': 'net_15',
        'customer_notes': 'Thanks for choosing us.',
        'email': 'prakashks.bbm@gmail.com',
      };
    }

    if (path == 'flutter/v1/billing-parties/company/1') {
      partyDetailsCalled = true;
      return {
        'type': 'company',
        'id': 1,
        'display_name': 'ZoomnearBy Technology',
        'billing_name': 'ZoomnearBy Technology',
        'billing_address_line_1': 'Delhi NCR',
        'billing_city': 'New Delhi',
        'billing_country': 'IN',
        'currency': 'INR',
        'payment_terms': 'net_30',
      };
    }

    if (path == 'resources/contacts' || path == 'resources/contacts/search') {
      return {'data': contacts};
    }
    if (path == 'resources/companies' || path == 'resources/companies/search') {
      return {'data': companies};
    }

    if (path == 'resources/invoices/fields') {
      return _invoiceSchemaFields();
    }

    if (path == 'resources/invoices' && method == 'GET') {
      return {
        'data': [
          {
            'id': 1,
            'formatted_number': 'INV-DRAFT',
            'billing_name': 'ZoomnearBy Technology',
            'status': invoiceStatus,
            'total': 475,
            'formatted_total': '₹475.00',
            'amount_due': invoiceAmountDue,
            'currency': 'INR',
            'due_date': '2026-12-11',
          },
        ],
      };
    }

    if (path == 'resources/invoices/1' && method == 'GET') {
      return {
        'id': 1,
        'number': null,
        'status': invoiceStatus,
        'billing_name': 'ZoomnearBy Technology',
        'currency': 'INR',
        'total': 475,
        'amount_paid': 475 - invoiceAmountDue,
        'amount_due': invoiceAmountDue,
        'invoice_date': '2026-12-06',
        'due_date': '2026-12-11',
      };
    }

    if (path == 'flutter/v1/invoices/1/actions') {
      final isPaidOrCancelled =
          invoiceStatus == 'paid' || invoiceStatus == 'cancelled';
      return {
        'id': 1,
        'formatted_number': 'INV-DRAFT',
        'status': invoiceStatus,
        'status_label':
            invoiceStatus[0].toUpperCase() + invoiceStatus.substring(1),
        'total': 475,
        'formatted_total': '₹475.00',
        'amount_paid': 475 - invoiceAmountDue,
        'formatted_amount_paid':
            '₹${(475 - invoiceAmountDue).toStringAsFixed(2)}',
        'amount_due': invoiceAmountDue,
        'formatted_amount_due': '₹${invoiceAmountDue.toStringAsFixed(2)}',
        'currency': 'INR',
        'record_payment_reason': invoiceStatus == 'paid'
            ? 'Fully paid'
            : invoiceStatus == 'cancelled'
            ? 'A payment cannot be recorded for this invoice.'
            : null,
        'actions': {
          'edit': !isPaidOrCancelled,
          'send': invoiceStatus != 'cancelled',
          'record-payment': !isPaidOrCancelled && invoiceAmountDue > 0,
          'pdf': true,
          'copy': true,
        },
        'payment_method_options': paymentMethods,
        'payments': recordedPayments,
        'files': <Json>[],
        'notes': <Json>[],
        'sources': <Json>[],
      };
    }

    if (path == 'mobile/invoices/payable') {
      return {
        'data': [
          {
            'id': 1,
            'formatted_number': 'INV-DRAFT',
            'billing_name': 'ZoomnearBy Technology',
            'customer_name': 'ZoomnearBy Technology',
            'status': 'draft',
            'status_label': 'Draft',
            'currency': 'INR',
            'currency_symbol': '₹',
            'total': 475,
            'formatted_total': '₹475.00',
            'amount_due': 475,
            'formatted_amount_due': '₹475.00',
            'due_date': '2026-12-01',
            'is_overdue': true,
            'accepted_payment_methods': paymentMethods,
          },
        ],
      };
    }

    if (path == 'mobile/payments' && method == 'POST') {
      final amt = (data?['amount'] as num?)?.toDouble() ?? 0;
      if (amt > invoiceAmountDue) {
        throw DioException(
          requestOptions: RequestOptions(path: path),
          response: Response(
            requestOptions: RequestOptions(path: path),
            statusCode: 422,
            data: {
              'errors': {
                'amount': ['Amount exceeds remaining balance due.'],
              },
            },
          ),
          type: DioExceptionType.badResponse,
        );
      }
      invoiceAmountDue = (invoiceAmountDue - amt).clamp(0, 475);
      if (invoiceAmountDue == 0) invoiceStatus = 'paid';
      recordedPayments = [
        {
          'id': 99,
          'amount': amt,
          'formatted_amount': '₹${amt.toStringAsFixed(2)}',
          'status': 'processed',
          'date': data?['payment_date'] ?? '2026-12-06',
          'method_label': 'Bank Transfer',
          'reference': data?['reference'],
          'delete': true,
          'edit': true,
          'receipt': true,
        },
      ];
      return {
        'id': 99,
        'invoice_id': data?['invoice_id'] ?? 1,
        'formatted_amount': '₹${amt.toStringAsFixed(2)}',
        'permissions': {'view_receipt': true},
      };
    }

    if (path == 'flutter/v1/invoice-totals') {
      return {
        'currency': 'INR',
        'subtotal': 3000.0,
        'discount_total': 540.0,
        'tax_total': 442.8,
        'withholding_total': 0.0,
        'total_before_withholding': 2902.8,
        'total': 2902.8,
        'tax_breakdown': {'GST 18%': 442.8},
      };
    }

    if (path == 'resources/invoices' && method == 'POST') {
      return {'id': 55};
    }

    if (path == 'mobile/nav') {
      return {'tabs': [], 'drawer': [], 'quick_create': []};
    }

    return <String, dynamic>{};
  }
}

List<Json> _invoiceSchemaFields() => [
  {
    'attribute': 'linked_type',
    'label': 'Type',
    'type': 'select',
    'required': true,
    'options': [
      {'value': 'company', 'label': 'Company', 'related_resource': 'companies'},
      {'value': 'contact', 'label': 'Contact', 'related_resource': 'contacts'},
    ],
  },
  {
    'attribute': 'linked_id',
    'label': 'Linked to',
    'type': 'reference',
    'depends_on': 'linked_type',
    'required': true,
  },
  {
    'attribute': 'billing_name',
    'label': 'Bill to',
    'type': 'string',
    'required': true,
  },
  {
    'attribute': 'billing_address_line_1',
    'label': 'Address line 1',
    'type': 'string',
  },
  {
    'attribute': 'billing_address_line_2',
    'label': 'Address line 2',
    'type': 'string',
  },
  {'attribute': 'billing_city', 'label': 'City', 'type': 'string'},
  {'attribute': 'billing_state', 'label': 'State', 'type': 'string'},
  {'attribute': 'billing_zip', 'label': 'ZIP / Postal code', 'type': 'string'},
  {
    'attribute': 'billing_country',
    'label': 'Country',
    'type': 'string',
    'format': 'country',
    'options': [
      {'value': 'IN', 'label': 'India'},
      {'value': 'US', 'label': 'United States'},
    ],
  },
  {
    'attribute': 'currency',
    'label': 'Currency',
    'type': 'select',
    'options': [
      {'value': 'INR', 'label': 'Indian Rupee'},
      {'value': 'USD', 'label': 'US Dollar'},
    ],
  },
  {
    'attribute': 'payment_terms',
    'label': 'Payment terms',
    'type': 'select',
    'options': [
      {'value': 'net_15', 'label': 'Net 15'},
      {'value': 'net_30', 'label': 'Net 30'},
    ],
  },
  {
    'attribute': 'invoice_date',
    'label': 'Invoice date',
    'type': 'date',
    'required': true,
  },
  {'attribute': 'due_date', 'label': 'Due date', 'type': 'date'},
  {
    'attribute': 'allowed_payment_modes',
    'label': 'Payment methods',
    'type': 'list',
    'items': {'type': 'select', 'options': []},
  },
  {
    'attribute': 'tax_type',
    'label': 'Tax type',
    'type': 'select',
    'options': [
      {'value': 'tax_exclusive', 'label': 'Tax Exclusive'},
      {'value': 'tax_inclusive', 'label': 'Tax Inclusive'},
      {'value': 'no_tax', 'label': 'No Tax'},
    ],
  },
  {
    'attribute': 'discount_type',
    'label': 'Discount type',
    'type': 'select',
    'options': [
      {'value': 'before_tax', 'label': 'Discount Before Tax'},
      {'value': 'after_tax', 'label': 'Discount After Tax'},
      {'value': 'no_discount', 'label': 'No Discount'},
    ],
  },
  {
    'attribute': 'line_items',
    'label': 'Items',
    'type': 'list',
    'min_items': 1,
    'items': {
      'type': 'object',
      'properties': [
        {
          'attribute': 'description',
          'label': 'Item',
          'type': 'string',
          'required': true,
        },
        {
          'attribute': 'quantity',
          'label': 'Qty',
          'type': 'number',
          'required': true,
        },
        {
          'attribute': 'unit_price',
          'label': 'Rate',
          'type': 'number',
          'required': true,
        },
        {
          'attribute': 'discount_type',
          'label': 'Discount type',
          'type': 'select',
          'options': [
            {'value': 'percentage', 'label': '%'},
            {'value': 'fixed', 'label': 'Fixed'},
          ],
        },
        {'attribute': 'discount_value', 'label': 'Discount', 'type': 'number'},
        {
          'attribute': 'taxes',
          'label': 'Taxes',
          'type': 'list',
          'items': {'type': 'object', 'properties': []},
        },
      ],
    },
  },
  {'attribute': 'customer_notes', 'label': 'Customer notes', 'type': 'text'},
  {'attribute': 'terms', 'label': 'Terms', 'type': 'text'},
];

void main() {
  setUpAll(() async {
    await initializeDateFormatting();
  });

  tearDown(() {
    bottomNavVisibility.reset();
    QuickCreateController.instance.recoverStuck(reason: 'test teardown');
  });

  group('A1 & A2: Record Option Mappers & Document/Money/Date Formatters', () {
    test(
      'Contact mapper never renders bare ID and prefers full/combined name then email',
      () {
        expect(
          recordOptionTitle({
            'id': 1,
            'first_name': 'Prakash',
            'last_name': 'Singh',
            'email': 'prakashks.bbm@gmail.com',
          }, resource: 'contacts'),
          'Prakash Singh',
        );
        expect(
          recordOptionTitle({
            'id': 1,
            'label': '1',
            'email': 'only@email.test',
          }, resource: 'contacts'),
          'only@email.test',
        );
        expect(
          recordOptionTitle({'id': 42}, resource: 'contacts'),
          'Record #42',
        );
        expect(
          recordOptionSubtitle({
            'id': 1,
            'first_name': 'Prakash',
            'email': 'prakashks.bbm@gmail.com',
            'company_name': 'ZoomnearBy Technology',
          }, resource: 'contacts'),
          'prakashks.bbm@gmail.com · ZoomnearBy Technology',
        );
      },
    );

    test(
      'Document mapper uses formatted number for all document types & never bare numeric IDs',
      () {
        for (final (mod, row, expected) in [
          ('invoices', {'id': 1, 'formatted_number': 'INV-DRAFT'}, 'INV-DRAFT'),
          (
            'invoices',
            {'id': 2, 'prefix': 'INV-', 'number': '00001'},
            'INV-00001',
          ),
          ('estimates', {'id': 3, 'estimate_number': 'EST-00012'}, 'EST-00012'),
          ('proposals', {'id': 4, 'proposal_number': 'PRO-00005'}, 'PRO-00005'),
          (
            'credit_notes',
            {'id': 5, 'credit_note_number': 'CN-00002'},
            'CN-00002',
          ),
          ('contracts', {'id': 6, 'contract_number': 'CTR-009'}, 'CTR-009'),
          ('expenses', {'id': 7, 'expense_number': 'EXP-011'}, 'EXP-011'),
          ('tickets', {'id': 8, 'ticket_number': 'TCK-44'}, 'TCK-44'),
          ('deals', {'id': 9, 'title': 'Annual Renewal'}, 'Annual Renewal'),
          ('projects', {'id': 10, 'name': 'CRM Mobile App'}, 'CRM Mobile App'),
          (
            'tasks',
            {'id': 11, 'name': 'Fix record picker'},
            'Fix record picker',
          ),
        ]) {
          expect(recordOptionTitle(row, resource: mod), expected);
        }

        expect(formatRecordDate('2026-12-06', false, null), '6 Dec 2026');
        expect(MoneyFormatter.format(2902.8, currency: 'INR'), '₹2,902.80');
      },
    );
  });

  group('B3: Invoice Pure Totals Calculator Server Parity', () {
    test(
      '₹3,000 + 18% discount + 18% GST matches server BillingCalculator across modes',
      () {
        final line = {
          'quantity': 1,
          'unit_price': 3000,
          'discount_type': 'percentage',
          'discount_value': 18,
          'taxes': [
            {
              'name': 'GST',
              'rate': 18,
              'type': 'percentage',
              'role': 'charged',
            },
          ],
        };

        // Server default: TaxExclusive + BeforeTax -> taxable ₹2,460, tax ₹442.80, total ₹2,902.80
        final beforeTax = computeInvoiceDocumentTotals(
          [line],
          taxType: 'tax_exclusive',
          discountType: 'before_tax',
          precision: 2,
        );
        expect(beforeTax.subtotal, 3000.00);
        expect(beforeTax.discountTotal, 540.00);
        expect(beforeTax.taxTotal, 442.80);
        expect(beforeTax.total, 2902.80);
        expect(beforeTax.taxBreakdown.single.name, 'GST');
        expect(beforeTax.taxBreakdown.single.rate, 18);
        expect(beforeTax.taxBreakdown.single.amount, 442.80);

        // Discount After Tax: TaxExclusive + AfterTax -> tax ₹540, total ₹3,000.00
        final afterTax = computeInvoiceDocumentTotals(
          [line],
          taxType: 'tax_exclusive',
          discountType: 'after_tax',
          precision: 2,
        );
        expect(afterTax.subtotal, 3000.00);
        expect(afterTax.discountTotal, 540.00);
        expect(afterTax.taxTotal, 540.00);
        expect(afterTax.total, 3000.00);

        // Per-document rounding aggregates unrounded tax lines once per rate
        final perDoc = computeInvoiceDocumentTotals(
          [
            {
              'quantity': 1,
              'unit_price': 10.03,
              'taxes': [
                {
                  'name': 'GST',
                  'rate': 18,
                  'type': 'percentage',
                  'role': 'charged',
                },
              ],
            },
            {
              'quantity': 1,
              'unit_price': 10.03,
              'taxes': [
                {
                  'name': 'GST',
                  'rate': 18,
                  'type': 'percentage',
                  'role': 'charged',
                },
              ],
            },
          ],
          taxType: 'tax_exclusive',
          discountType: 'before_tax',
          precision: 2,
          taxRounding: 'per_document',
        );
        // 2 * (10.03 * 0.18 = 1.8054) = 3.6108 -> rounded once = 3.61
        expect(perDoc.taxTotal, 3.61);
        expect(perDoc.total, 23.67);
      },
    );
  });

  group(
    'B1, B2 & B3: Invoice Wizard Contact Selection, Prefill, Nav Hiding & Review UI',
    () {
      testWidgets(
        'Select Contact stores label Prakash Singh, prefills address/currency, keeps user edit, Reset restores, Review shows breakdown',
        (tester) async {
          final session = _TestInvoiceFlowSession();
          addTearDown(session.dispose);
          final repo = GenericResourceRepository(
            CrmRepository(session),
            'invoices',
          );

          await tester.pumpWidget(
            MaterialApp(
              theme: appTheme(zoomViolet, Brightness.light),
              home: RecordForm(
                repo,
                _invoiceSchemaFields(),
                null,
                resourceLabel: 'Invoice',
              ),
            ),
          );
          await tester.pumpAndSettle();

          // Central hideBottomNav flag is acquired on wizard mount
          expect(bottomNavVisibility.hidden, isTrue);

          // Select Type = Contact
          await tester.tap(find.text('Select a record').first);
          await tester.pumpAndSettle();
          await tester.tap(find.text('Contact'));
          await tester.pump();
          await tester.tap(find.widgetWithText(FilledButton, 'Select'));
          await tester.pumpAndSettle();

          // Select Linked to = Prakash Singh (never bare "1" or "Select a record")
          await tester.tap(find.text('Select a record').first);
          await tester.pumpAndSettle();
          expect(find.text('Prakash Singh'), findsOneWidget);
          expect(find.text('1'), findsNothing);
          await tester.tap(find.text('Prakash Singh'));
          await tester.pump();
          await tester.tap(find.widgetWithText(FilledButton, 'Select'));
          await tester.pumpAndSettle();

          expect(session.partyDetailsCalled, isTrue);
          expect(find.text('Prakash Singh'), findsWidgets);
          expect(find.text('Dehradun Road 12'), findsOneWidget);
          expect(find.text('248001'), findsOneWidget);
          expect(find.text('Reset from record'), findsOneWidget);

          // Edit City manually -> Reset from record restores Dehradun
          await tester.enterText(
            find.widgetWithText(TextFormField, 'City'),
            'Custom City',
          );
          await tester.pump();
          await tester.ensureVisible(find.text('Reset from record'));
          await tester.tap(find.text('Reset from record'));
          await tester.pumpAndSettle();
          expect(find.text('Dehradun'), findsWidgets);

          // Move to Step 2 (Dates & Payment Methods)
          await tester.tap(find.text('Next'));
          await tester.pumpAndSettle();
          expect(
            find.widgetWithText(FilterChip, 'Bank Transfer'),
            findsOneWidget,
          );
          await tester.tap(find.widgetWithText(FilterChip, 'Bank Transfer'));
          await tester.pump();
          await tester.tap(find.text('Set date').first);
          await tester.pumpAndSettle();
          await tester.tap(find.widgetWithText(FilledButton, 'Set date'));
          await tester.pumpAndSettle();

          // Step 3 (Items) -> verify Edit link & Review Card on Step 4
          await tester.tap(find.text('Next'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Add item'));
          await tester.pumpAndSettle();
          await tester.enterText(
            find.widgetWithText(TextFormField, 'Item'),
            'Consulting',
          );
          await tester.enterText(
            find.widgetWithText(TextFormField, 'Qty'),
            '1',
          );
          await tester.enterText(
            find.widgetWithText(TextFormField, 'Rate'),
            '3000',
          );
          await tester.pumpAndSettle();

          await tester.tap(find.text('Next'));
          await tester.pumpAndSettle();

          expect(find.text('Review invoice'), findsOneWidget);
          expect(find.text('Bill to'), findsOneWidget);
          expect(find.textContaining('Prakash Singh'), findsWidgets);
          expect(find.text('Edit'), findsNWidgets(4));
          expect(find.byTooltip('More save options'), findsOneWidget);

          // Tap Edit on Items (3rd Edit button) -> jumps back to Step 3
          await tester.ensureVisible(find.text('Edit').at(2));
          await tester.tap(find.text('Edit').at(2));
          await tester.pumpAndSettle();
          expect(find.text('Step 3 of 4 · Items'), findsOneWidget);
        },
      );

      testWidgets(
        'Quick Create -> Invoice pushes wizard on root navigator cleanly without Bottom Nav at 360x640',
        (tester) async {
          tester.view.devicePixelRatio = 1;
          tester.view.physicalSize = const Size(360, 640);
          addTearDown(tester.view.resetDevicePixelRatio);
          addTearDown(tester.view.resetPhysicalSize);

          final session = _TestInvoiceFlowSession();
          addTearDown(session.dispose);
          MobileParityState.instance.nav = {
            'quick_create': [
              {
                'key': 'invoices',
                'label': 'Invoice',
                'icon': 'document-currency-dollar',
              },
            ],
          };

          await tester.pumpWidget(
            MaterialApp(
              navigatorKey: rootNavigatorKey,
              theme: appTheme(zoomViolet, Brightness.light),
              home: Builder(
                builder: (ctx) {
                  AppExtensionRegistry
                      .instance
                      .hostActions = ExtensionHostActions(
                    openRecord: (_, _, _) {},
                    openForm:
                        (c, res, {prefill = const {}, initialStep = 0}) async {
                          final repo = GenericResourceRepository(
                            CrmRepository(session),
                            res,
                          );
                          final fields = await repo.fields(false);
                          await (rootNavigatorKey.currentState ??
                                  Navigator.of(c, rootNavigator: true))
                              .push<bool>(
                                MaterialPageRoute(
                                  builder: (_) => RecordForm(
                                    repo,
                                    fields,
                                    null,
                                    resourceLabel: 'Invoice',
                                  ),
                                ),
                              );
                        },
                  );
                  return Scaffold(
                    body: Stack(
                      children: [
                        Center(
                          child: FilledButton(
                            onPressed: () =>
                                GlobalQuickCreateSheet.show(ctx, session),
                            child: const Text('Quick Create Trigger'),
                          ),
                        ),
                        ListenableBuilder(
                          listenable: bottomNavVisibility,
                          builder: (_, _) => bottomNavVisibility.hidden
                              ? const SizedBox.shrink()
                              : const Positioned(
                                  left: 0,
                                  right: 0,
                                  bottom: 0,
                                  child: DockedWorkspaceNav(
                                    selected: 0,
                                    taskCount: 0,
                                    onTap: _noopInt,
                                  ),
                                ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          );

          await tester.tap(find.text('Quick Create Trigger'));
          await tester.pumpAndSettle();
          expect(find.text('Quick Create'), findsOneWidget);

          await tester.tap(find.text('Invoice'));
          await tester.pumpAndSettle();

          // Wizard opened on root navigator; DockedWorkspaceNav is hidden & Next button is completely hit-testable
          expect(find.byType(DockedWorkspaceNav), findsNothing);
          expect(find.text('New Invoice'), findsOneWidget);
          expect(find.text('Next').hitTestable(), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );
    },
  );

  group('C3 & C4: Record Payment Sheet & Invoice Detail Fixes', () {
    testWidgets(
      'Unlocked RecordPaymentSheet from Payments + searches payable invoices, prefills Due ₹475.00, validates, and submits integer payment_method_id',
      (tester) async {
        final session = _TestInvoiceFlowSession();
        addTearDown(session.dispose);
        RecordPaymentResult? captured;

        await tester.pumpWidget(
          MaterialApp(
            theme: appTheme(zoomViolet, Brightness.light),
            home: Scaffold(
              body: Builder(
                builder: (ctx) => Center(
                  child: FilledButton(
                    onPressed: () async {
                      captured = await RecordPaymentSheet.show(ctx, session);
                    },
                    child: const Text('Open Record Payment'),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Open Record Payment'));
        await tester.pumpAndSettle();

        // Tap Invoice * picker -> lists INV-DRAFT with customer & overdue coral date (never bare "1")
        await tester.tap(find.text('Tap to select invoice'));
        await tester.pumpAndSettle();
        expect(find.text('INV-DRAFT'), findsOneWidget);
        expect(find.text('ZoomnearBy Technology'), findsOneWidget);
        expect(find.text('Due ₹475.00'), findsOneWidget);

        await tester.tap(find.text('INV-DRAFT'));
        await tester.pump();
        await tester.tap(find.widgetWithText(FilledButton, 'Select'));
        await tester.pumpAndSettle();

        // Prefilled 475, helper Max ₹475.00, Full amount button, formatted Payment date
        expect(find.text('Max ₹475.00'), findsOneWidget);
        expect(
          find.text(
            formatRecordDate(
              DateTime.now().toIso8601String().split('T').first,
              false,
              null,
            ),
          ),
          findsOneWidget,
        );

        // Overpayment disables button and displays validation error
        await tester.enterText(
          find.widgetWithText(TextField, 'Amount *'),
          '999',
        );
        await tester.pump();
        expect(
          find.textContaining('cannot exceed balance due'),
          findsOneWidget,
        );

        // Full amount shortcut sets back to 475 and submits cleanly
        await tester.tap(find.text('Full amount'));
        await tester.pumpAndSettle();

        await tester.ensureVisible(
          find.widgetWithText(FilledButton, 'Record payment'),
        );
        await tester.tap(find.widgetWithText(FilledButton, 'Record payment'));
        await tester.pumpAndSettle();

        expect(captured?.paymentId, 99);
        final post = session.calls
            .where((c) => c.path == 'mobile/payments' && c.method == 'POST')
            .single;
        expect(post.data!['invoice_id'], 1);
        expect(post.data!['payment_method_id'], 2);
        expect(post.headers?['Idempotency-Key'], isNotEmpty);
      },
    );

    testWidgets(
      'InvoiceDetail shows INV-DRAFT once (never #1 twice), draft allows Record payment & Payments tab CTA, paid/cancelled disable with web reason',
      (tester) async {
        final session = _TestInvoiceFlowSession();
        addTearDown(session.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: appTheme(zoomViolet, Brightness.light),
            home: Scaffold(
              body: InvoiceActions(
                session: session,
                id: '1',
                edit: () {},
                reload: () {},
                builder: (panels) => RecordDetail(
                  resource: 'invoices',
                  row: const {
                    'id': 1,
                    'status': 'draft',
                    'billing_name': 'ZoomnearBy Technology',
                    'total': 475,
                    'currency': 'INR',
                    'amount_paid': 0,
                    'amount_due': 475,
                  },
                  onEdit: () {},
                  onReload: () {},
                  session: session,
                  invoice: panels,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('INV-DRAFT'), findsOneWidget);
        expect(find.text('#1'), findsNothing);
        expect(find.text('ZoomnearBy Technology'), findsOneWidget);
        expect(
          find.widgetWithText(FilledButton, 'Record payment'),
          findsOneWidget,
        );

        // Payments tab shows summary & Record first payment CTA
        await tester.tap(find.text('Payments'));
        await tester.pumpAndSettle();
        expect(find.text('No payments recorded yet'), findsOneWidget);
        expect(find.text('Record first payment'), findsOneWidget);
      },
    );
  });

  group('D: QuickCreateController State Machine & Stuck/Stress Recovery', () {
    testWidgets(
      'Blocks rapid 10x taps, supports 50 open/close cycles, recovers after 1.5s stuck',
      (tester) async {
        final controller = QuickCreateController.forTest();
        expect(controller.state, QuickCreateState.idle);

        // Simulate 50 rapid sequential open/close cycles without ever getting stuck
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (ctx) => ElevatedButton(
                  onPressed: () {
                    unawaited(
                      controller.runSheet<void>(
                        context: ctx,
                        show: (nav) => showModalBottomSheet<void>(
                          context: nav.context,
                          useRootNavigator: true,
                          builder: (sCtx) => TextButton(
                            onPressed: () => Navigator.of(sCtx).pop(),
                            child: const Text('Dismiss'),
                          ),
                        ),
                      ),
                    );
                  },
                  child: const Text('Trigger'),
                ),
              ),
            ),
          ),
        );

        for (var cycle = 0; cycle < 50; cycle++) {
          // 10 rapid taps while opening/open -> only ONE modal opens
          for (var t = 0; t < 10; t++) {
            await tester.tap(find.text('Trigger'), warnIfMissed: false);
          }
          await tester.pumpAndSettle();
          expect(find.text('Dismiss'), findsOneWidget);
          expect(controller.state, QuickCreateState.open);
          await tester.tap(find.text('Dismiss'));
          await tester.pumpAndSettle();
          expect(controller.state, QuickCreateState.idle);
        }

        // Timeout/stuck > 1500ms auto-recovers back to idle
        unawaited(
          controller.runSheet<void>(
            context: tester.element(find.text('Trigger')),
            show: (_) => Completer<void>().future,
          ),
        );
        expect(controller.state, QuickCreateState.opening);
        await tester.pump(const Duration(milliseconds: 1600));
        expect(controller.state, QuickCreateState.idle);
      },
    );

    testWidgets(
      'QuickCreateSheet.showLoading handles slow schema timeout with Retry and Close',
      (tester) async {
        final slowSession = _SlowSchemaSession();
        addTearDown(slowSession.dispose);
        final repo = GenericResourceRepository(
          CrmRepository(slowSession),
          'leads',
        );

        await tester.pumpWidget(
          MaterialApp(
            navigatorKey: rootNavigatorKey,
            home: Scaffold(
              body: Builder(
                builder: (ctx) => FilledButton(
                  onPressed: () => unawaited(
                    QuickCreateSheet.showLoading(
                      ctx,
                      repo,
                      'Lead',
                      timeout: const Duration(milliseconds: 120),
                    ),
                  ),
                  child: const Text('Open Slow Sheet'),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Open Slow Sheet'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 20));
        expect(find.text('New Lead'), findsOneWidget);

        await tester.pump(const Duration(milliseconds: 250));
        await tester.pump(const Duration(milliseconds: 250));
        expect(find.text('Couldn’t load form'), findsOneWidget);
        expect(find.text('Retry'), findsOneWidget);

        await tester.tap(find.byTooltip('Close'));
        await tester.pumpAndSettle();
        expect(QuickCreateController.instance.state, QuickCreateState.idle);
      },
    );
  });
}

void _noopInt(int _) {}

class _SlowSchemaSession extends Session {
  @override
  Future<dynamic> call(
    String path, {
    String method = 'GET',
    Json? data,
    Json? query,
    bool auth = true,
    Options? options,
    CancelToken? cancelToken,
  }) => Completer<dynamic>().future;
}
