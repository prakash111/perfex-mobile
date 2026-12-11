import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:perfex_mobile/app/form.dart';
import 'package:perfex_mobile/core/session.dart';
import 'package:perfex_mobile/data/cache.dart';
import 'package:perfex_mobile/data/repository.dart';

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

List<Json> _invoiceFields({List<Json>? schemaPaymentOptions}) => [
  {
    'attribute': 'billing_party',
    'label': 'Linked to',
    'type': 'object',
    'required': true,
    'properties': [
      {
        'attribute': 'type',
        'label': 'Type',
        'type': 'select',
        'required': true,
        'options': [
          {
            'value': 'company',
            'label': 'Company',
            'related_resource': 'companies',
          },
        ],
      },
      {
        'attribute': 'id',
        'label': 'Linked to',
        'type': 'reference',
        'required': true,
        'depends_on': 'type',
      },
    ],
  },
  {'attribute': 'currency', 'label': 'Currency', 'type': 'string'},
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
    'attribute': 'invoice_date',
    'label': 'Invoice date',
    'type': 'date',
    'required': true,
  },
  {
    'attribute': 'allowed_payment_modes',
    'label': 'Payment methods',
    'type': 'list',
    'required': false,
    'items': {'type': 'select', 'options': schemaPaymentOptions},
  },
  {
    'attribute': 'line_items',
    'label': 'Line items',
    'type': 'list',
    'required': true,
    'min_items': 1,
    'items': {
      'type': 'object',
      'properties': [
        {'attribute': 'id', 'label': 'Line item ID', 'type': 'integer'},
        {
          'attribute': 'name',
          'label': 'Item',
          'type': 'string',
          'required': true,
        },
        {
          'attribute': 'quantity',
          'label': 'Qty',
          'type': 'number',
          'required': true,
          'min': 0,
        },
        {
          'attribute': 'unit_price',
          'label': 'Price',
          'type': 'number',
          'required': true,
        },
        {
          'attribute': 'discount_type',
          'label': 'Discount type',
          'type': 'select',
          'options': [
            {'value': 'percentage', 'label': '%'},
            {'value': 'fixed', 'label': 'Amount'},
          ],
        },
        {
          'attribute': 'discount_value',
          'label': 'Discount',
          'type': 'number',
          'min': 0,
        },
        {
          'attribute': 'tax_group_id',
          'label': 'Tax group',
          'type': 'reference',
        },
        {
          'attribute': 'taxes',
          'label': 'Tax',
          'type': 'list',
          'items': {
            'type': 'object',
            'properties': [
              {'attribute': 'name', 'type': 'string', 'required': true},
              {'attribute': 'rate', 'type': 'number', 'required': true},
              {
                'attribute': 'type',
                'type': 'select',
                'options': [
                  {'value': 'percentage', 'label': '%'},
                  {'value': 'fixed', 'label': 'Amount'},
                ],
              },
              {'attribute': 'is_compound', 'type': 'boolean'},
              {'attribute': 'order', 'type': 'integer'},
              {
                'attribute': 'role',
                'type': 'select',
                'options': [
                  {'value': 'charged', 'label': 'Charged'},
                  {'value': 'withheld', 'label': 'Withheld'},
                ],
              },
              {
                'attribute': 'classification',
                'type': 'object',
                'properties': [],
              },
            ],
          },
        },
        {'attribute': 'metadata', 'type': 'object', 'properties': []},
      ],
    },
  },
  {'attribute': 'customer_notes', 'label': 'Notes', 'type': 'text'},
  {'attribute': 'terms', 'label': 'Terms', 'type': 'text'},
];

class _InvoiceWizardSession extends Session {
  _InvoiceWizardSession({
    this.paymentMethods = const [
      {'id': 1, 'name': 'UPI'},
      {'id': 2, 'name': 'Bank transfer'},
      {'id': 3, 'name': 'Card'},
    ],
    this.rejectPaymentValidation = false,
  }) : super(openCache: (_) async => _MemoryCache()) {
    cache = _MemoryCache();
    bootstrap = {
      'currency': 'INR',
      'locale': 'en_IN',
      'features': {'invoice_actions': false},
    };
  }

  final List<Json> paymentMethods;
  final List<Json> taxes = const [
    {
      'id': 10,
      'name': 'CGST',
      'rate': 9,
      'type': 'percentage',
      'is_compound': false,
      'order': 0,
      'role': 'charged',
      'classification': {
        'einvoicing': {'category': 'S'},
      },
    },
    {
      'id': 11,
      'name': 'SGST',
      'rate': 9,
      'type': 'percentage',
      'is_compound': false,
      'order': 1,
      'role': 'charged',
      'classification': <String, dynamic>{},
    },
    {
      'id': 12,
      'name': 'CESS',
      'rate': 5,
      'type': 'percentage',
      'is_compound': true,
      'order': 2,
      'role': 'charged',
      'classification': <String, dynamic>{},
    },
  ];
  final List<Json> taxGroups = const [
    {
      'id': 4,
      'name': 'GST 18% Split',
      'taxes': [
        {
          'name': 'CGST',
          'rate': 9,
          'type': 'percentage',
          'is_compound': false,
          'order': 0,
          'role': 'charged',
          'classification': <String, dynamic>{},
        },
        {
          'name': 'SGST',
          'rate': 9,
          'type': 'percentage',
          'is_compound': false,
          'order': 1,
          'role': 'charged',
          'classification': <String, dynamic>{},
        },
      ],
    },
  ];
  final bool rejectPaymentValidation;

  final List<({String method, String path, Json? data})> requests = [];
  Json? lastSavedInvoice;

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
    requests.add((
      method: method,
      path: path,
      data: data == null ? null : jsonDecode(jsonEncode(data)) as Json,
    ));

    if (path == 'flutter/v1/invoice-form-options') {
      return {
        'terms': 'Net 30',
        'payment_methods': paymentMethods,
        'taxes': taxes,
        'tax_groups': taxGroups,
      };
    }

    if (path == 'resources/companies' || path == 'resources/companies/search') {
      return {
        'data': [
          {'id': 1, 'name': 'Acme Pvt Ltd'},
        ],
      };
    }

    if (path == 'flutter/v1/invoice-totals') {
      final items = (data?['items'] as List? ?? const []).whereType<Map>();
      final taxType = (data?['tax_type'] ?? 'tax_exclusive').toString();
      final discountType = (data?['discount_type'] ?? 'before_tax').toString();
      var subtotal = 0.0,
          discount = 0.0,
          tax = 0.0,
          withheld = 0.0,
          total = 0.0;
      for (final item in items) {
        final calc = calculateInvoiceLine(item, taxType, discountType, 2);
        subtotal += calc.subtotal;
        discount += calc.discount;
        tax += calc.taxTotal;
        withheld += calc.withholdingTotal;
        total += calc.total;
      }
      return {
        'currency': data?['currency'] ?? 'INR',
        'subtotal': roundMoney(subtotal),
        'discount_total': roundMoney(discount),
        'tax_total': roundMoney(tax),
        'withholding_total': roundMoney(withheld),
        'total_before_withholding': roundMoney(total),
        'total': roundMoney(total - withheld),
      };
    }

    if (path == 'resources/invoices' && method == 'POST') {
      if (rejectPaymentValidation) {
        throw DioException.badResponse(
          statusCode: 422,
          requestOptions: RequestOptions(path: path),
          response: Response(
            requestOptions: RequestOptions(path: path),
            statusCode: 422,
            data: {
              'message': 'Validation error',
              'errors': {
                'allowed_payment_modes.0': [
                  'The Payment methods field must be an integer.',
                ],
              },
            },
          ),
        );
      }
      _assertValidServerPayload(data!);
      lastSavedInvoice = {'id': 42, ...data};
      return lastSavedInvoice;
    }

    if (path.startsWith('resources/invoices/') && method == 'PATCH') {
      _assertValidServerPayload(data!, isPatch: true);
      lastSavedInvoice = {
        ...?lastSavedInvoice,
        ...data,
        'id': int.parse(path.split('/').last),
      };
      return lastSavedInvoice;
    }

    throw StateError('Unexpected API call: $method $path');
  }

  void _assertValidServerPayload(Json data, {bool isPatch = false}) {
    if (data.containsKey('allowed_payment_modes') &&
        data['allowed_payment_modes'] != null) {
      expect(data['allowed_payment_modes'], isA<List>());
      for (final id in data['allowed_payment_modes'] as List) {
        expect(id, isA<int>());
      }
    }
    if (!isPatch) {
      expect(data['line_items'], isA<List>());
      expect((data['line_items'] as List), isNotEmpty);
    }
    if (data.containsKey('line_items')) {
      for (final item in (data['line_items'] as List).whereType<Map>()) {
        expect(item['metadata'], isA<Map>());
        expect(item['metadata'], isNot(isA<List>()));
        expect(item['metadata'], isNot(isA<String>()));
        final taxes = item['taxes'] as List;
        for (var i = 0; i < taxes.length; i++) {
          final tax = taxes[i] as Map;
          expect(tax['name'], isA<String>());
          expect(tax['rate'], isA<num>());
          expect(tax['type'], anyOf('percentage', 'fixed'));
          expect(tax['is_compound'], isA<bool>());
          expect(tax['order'], i);
          expect(tax['role'], anyOf('charged', 'withheld'));
          expect(tax['classification'], isA<Map>());
          expect(tax['classification'], isNot(isA<List>()));
          expect(tax['classification'], isNot(isA<String>()));
        }
      }
    }
  }
}

void main() {
  test(
    'payload converts PHP [] to JSON objects and preserves existing objects',
    () {
      final fields = _invoiceFields();
      final created = schemaValues(fields, {
        'allowed_payment_modes': [1, '2', null],
        'line_items': [
          {
            'name': 'Consulting',
            'quantity': 1,
            'unit_price': 500,
            'metadata': <Object>[],
            'taxes': [
              {
                'name': 'GST',
                'rate': 18,
                'type': 'percentage',
                'is_compound': false,
                'role': 'charged',
                'classification': <Object>[],
              },
              {
                'name': 'CESS',
                'rate': 5,
                'type': 'percentage',
                'is_compound': true,
                'role': 'charged',
              },
            ],
          },
        ],
      });
      expect(created['allowed_payment_modes'], [1, 2]);
      final createdItems = created['line_items'] as List;
      expect(createdItems.single['metadata'], isA<Map>());
      expect(createdItems.single['metadata'], isEmpty);
      final createdTaxes = createdItems.single['taxes'] as List;
      expect(createdTaxes[0]['order'], 0);
      expect(createdTaxes[0]['classification'], isA<Map>());
      expect(createdTaxes[0]['classification'], isEmpty);
      expect(createdTaxes[1]['order'], 1);
      expect(createdTaxes[1]['is_compound'], isTrue);
      expect(createdTaxes[1]['role'], 'charged');
      expect(createdTaxes[1]['classification'], isA<Map>());
      expect(jsonEncode(created), isNot(contains('"classification":[]')));
      expect(jsonEncode(created), isNot(contains('"metadata":[]')));

      final edited = schemaValues(fields, {
        'line_items': [
          {
            'id': 9,
            'name': 'Consulting',
            'quantity': 1,
            'unit_price': 500,
            'metadata': {'erp_id': 'A-9'},
            'taxes': [
              {
                'name': 'GST',
                'rate': 18,
                'type': 'percentage',
                'is_compound': false,
                'order': 0,
                'role': 'charged',
                'classification': {
                  'einvoicing': {'category': 'S'},
                },
              },
            ],
          },
        ],
      });
      final editedItem = (edited['line_items'] as List).single as Map;
      expect(editedItem['metadata'], {'erp_id': 'A-9'});
      expect((editedItem['taxes'] as List).single['classification'], {
        'einvoicing': {'category': 'S'},
      });
    },
  );

  test('line calculation matches CRM BillingCalculator across tax modes', () {
    final compound = calculateInvoiceLine(
      {
        'quantity': 2,
        'unit_price': 100.33,
        'discount_type': 'percentage',
        'discount_value': 10,
        'taxes': [
          {'name': 'CGST', 'rate': 9, 'order': 0, 'is_compound': false},
          {'name': 'CESS', 'rate': 5, 'order': 1, 'is_compound': true},
        ],
      },
      'tax_exclusive',
      'before_tax',
      2,
    );
    expect(compound.subtotal, 200.66);
    expect(compound.discount, 20.07);
    expect(compound.taxAmounts, [16.25, 9.84]);
    expect(compound.taxTotal, 26.09);
    expect(compound.total, 206.68);

    final inclusive = calculateInvoiceLine(
      {
        'quantity': 1,
        'unit_price': 500,
        'discount_type': 'percentage',
        'discount_value': 5,
        'taxes': [
          {'name': 'GST', 'rate': 18, 'order': 0, 'is_compound': false},
        ],
      },
      'tax_inclusive',
      'after_tax',
      2,
    );
    expect(inclusive.subtotal, 500.0);
    expect(inclusive.discount, 25.0);
    expect(inclusive.taxAmounts, [76.27]);
    expect(inclusive.taxTotal, 76.27);
    expect(inclusive.total, 475.0);
  });

  testWidgets(
    'payment methods show names as chips, prefill on edit, send integer ids, and render server errors',
    (tester) async {
      final session = _InvoiceWizardSession(rejectPaymentValidation: true);
      addTearDown(session.dispose);
      final repo = GenericResourceRepository(
        CrmRepository(session),
        'invoices',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: RecordForm(
            repo,
            _invoiceFields(),
            const {
              'id': 7,
              'billing_party': const {'type': 'company', 'id': 1},
              'invoice_date': '2026-12-05',
              'allowed_payment_modes': const [2],
              'line_items': const [
                {
                  'id': 1,
                  'name': 'Support',
                  'quantity': 1,
                  'unit_price': 100,
                  'taxes': const [],
                  'metadata': const [],
                },
              ],
            },
            resourceLabel: 'Invoice',
            initialStep: 1,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Value'), findsNothing);
      expect(find.byIcon(Icons.remove_circle_outline), findsNothing);
      expect(find.widgetWithText(FilterChip, 'UPI'), findsOneWidget);
      expect(find.widgetWithText(FilterChip, 'Bank transfer'), findsOneWidget);

      final bankChip = tester.widget<FilterChip>(
        find.widgetWithText(FilterChip, 'Bank transfer'),
      );
      expect(bankChip.selected, isTrue);

      await tester.tap(find.widgetWithText(FilterChip, 'UPI'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();

      // Trigger create/save error display on a create form
      final createSession = _InvoiceWizardSession(
        rejectPaymentValidation: true,
      );
      addTearDown(createSession.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: RecordForm(
            GenericResourceRepository(CrmRepository(createSession), 'invoices'),
            _invoiceFields(),
            null,
            prefill: const {
              'billing_party': const {'type': 'company', 'id': 1},
              'invoice_date': '2026-12-05',
              'allowed_payment_modes': const [1],
              'line_items': const [
                {
                  'name': 'Item',
                  'quantity': 1,
                  'unit_price': 100,
                  'taxes': const [],
                },
              ],
            },
            resourceLabel: 'Invoice',
            initialStep: 3,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(find.text('Step 2 of 4 · Dates and settings'), findsOneWidget);
      expect(
        find.text('The Payment methods field must be an integer.'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'tax rows hide internal fields, show Name — rate% and amount, support Tax group, and preserve metadata/classification',
    (tester) async {
      final session = _InvoiceWizardSession();
      addTearDown(session.dispose);
      final repo = GenericResourceRepository(
        CrmRepository(session),
        'invoices',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: RecordForm(
            repo,
            _invoiceFields(),
            const {
              'id': 12,
              'billing_party': const {'type': 'company', 'id': 1},
              'currency': 'INR',
              'tax_type': 'tax_exclusive',
              'discount_type': 'before_tax',
              'invoice_date': '2026-12-05',
              'allowed_payment_modes': const [1],
              'line_items': const [
                {
                  'id': 3,
                  'name': 'Audit',
                  'quantity': 1,
                  'unit_price': 1000,
                  'taxes': const [
                    {
                      'name': 'CGST',
                      'rate': 9,
                      'type': 'percentage',
                      'is_compound': false,
                      'order': 0,
                      'role': 'charged',
                      'classification': const [],
                    },
                  ],
                  'metadata': const [],
                },
              ],
            },
            resourceLabel: 'Invoice',
            initialStep: 2,
          ),
        ),
      );
      await tester.pumpAndSettle();

      for (final hidden in [
        'Is compound',
        'Order',
        'Role',
        'Classification',
        'Metadata',
        'Enter a JSON object',
        '[]',
      ]) {
        expect(find.text(hidden), findsNothing);
      }

      expect(find.text('CGST 9%'), findsOneWidget);
      expect(find.text('₹90.00'), findsWidgets);

      // Apply Tax group to fill 2 tax rows (CGST 9% + SGST 9%)
      await tester.ensureVisible(find.text('Tax group'));
      await tester.tap(find.text('Tax group'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('GST 18% Split'));
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Select'));
      await tester.pumpAndSettle();

      expect(find.text('CGST 9%'), findsOneWidget);
      expect(find.text('SGST 9%'), findsOneWidget);
      expect(find.text('₹180.00'), findsWidgets);
      expect(find.text('₹1,180.00'), findsWidgets);

      // Remove one tax row
      await tester.ensureVisible(find.byTooltip('Remove tax 2'));
      await tester.tap(find.byTooltip('Remove tax 2'));
      await tester.pumpAndSettle();
      expect(find.text('SGST 9%'), findsNothing);
      expect(find.text('₹1,090.00'), findsWidgets);
    },
  );

  testWidgets(
    'integration: creates and edits an invoice with payment methods and two tax rows without validation errors',
    (tester) async {
      final session = _InvoiceWizardSession();
      addTearDown(session.dispose);
      final repo = GenericResourceRepository(
        CrmRepository(session),
        'invoices',
      );
      final fields = _invoiceFields();

      bool? saved;
      Future<void> openWizard(Json? row, {Key? key}) async {
        saved = null;
        await tester.pumpWidget(
          MaterialApp(
            key: key,
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () async {
                    saved = await Navigator.of(context).push<bool>(
                      MaterialPageRoute(
                        builder: (_) => RecordForm(
                          repo,
                          fields,
                          row,
                          resourceLabel: 'Invoice',
                        ),
                      ),
                    );
                  },
                  child: const Text('Open wizard'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open wizard'));
        await tester.pumpAndSettle();
      }

      // 1. NEW INVOICE
      await openWizard(null, key: const ValueKey('create-host'));

      // Step 1: Select Customer (Company -> Acme Pvt Ltd)
      await tester.tap(find.text('Select a record').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Company'));
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Select'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Select a record').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Acme Pvt Ltd'));
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Select'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();

      // Step 2: Set Invoice date and select two payment methods
      await tester.tap(find.text('Set date'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Set date'));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.widgetWithText(FilterChip, 'UPI'));
      await tester.tap(find.widgetWithText(FilterChip, 'UPI'));
      await tester.pump();
      await tester.tap(find.widgetWithText(FilterChip, 'Bank transfer'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();

      // Step 3: Add a line item with 2 tax rows (CGST 9% + CESS 5% compound)
      await tester.tap(find.text('Add item'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Item'),
        'Web design',
      );
      await tester.enterText(find.widgetWithText(TextFormField, 'Qty'), '2');
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Price'),
        '100.33',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Discount'),
        '10',
      );
      await tester.pumpAndSettle();

      // Select Percentage discount type on the line item
      await tester.ensureVisible(find.text('Select a record').last);
      await tester.tap(find.text('Select a record').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('%'));
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Select'));
      await tester.pumpAndSettle();

      // Add Tax 1: CGST 9%
      await tester.ensureVisible(find.text('Add tax'));
      await tester.tap(find.text('Add tax'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('CGST 9%'));
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Select'));
      await tester.pumpAndSettle();

      // Add Tax 2: CESS 5% (compound)
      await tester.ensureVisible(find.text('Add tax'));
      await tester.tap(find.text('Add tax'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('CESS 5%'));
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Select'));
      await tester.pumpAndSettle();

      expect(find.text('CGST 9%'), findsOneWidget);
      expect(find.text('CESS 5%'), findsOneWidget);
      expect(find.text('₹16.25'), findsOneWidget);
      expect(find.text('₹9.84'), findsOneWidget);
      expect(find.text('₹200.66'), findsOneWidget);
      expect(find.text('₹20.07'), findsOneWidget);
      expect(find.text('₹26.09'), findsOneWidget);
      expect(find.text('₹206.68'), findsOneWidget);

      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();

      // Step 4: Save
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(saved, isTrue);

      final post = session.requests
          .where((r) => r.method == 'POST' && r.path == 'resources/invoices')
          .single;
      expect(post.data!['allowed_payment_modes'], [1, 2]);
      final savedLine = (post.data!['line_items'] as List).single as Json;
      expect(savedLine['metadata'], <String, dynamic>{});
      final savedTaxes = savedLine['taxes'] as List;
      expect(savedTaxes, hasLength(2));
      expect(savedTaxes[0]['order'], 0);
      expect(savedTaxes[0]['classification'], {
        'einvoicing': {'category': 'S'},
      });
      expect(savedTaxes[1]['order'], 1);
      expect(savedTaxes[1]['is_compound'], isTrue);
      expect(savedTaxes[1]['classification'], <String, dynamic>{});

      // 2. EDIT INVOICE (with existing classification and metadata preserved)
      final loadedInvoice = {
        'id': 42,
        'billing_party': {'type': 'company', 'id': 1},
        'currency': 'INR',
        'tax_type': 'tax_exclusive',
        'discount_type': 'before_tax',
        'invoice_date': '2026-12-05',
        'allowed_payment_modes': [1, 2],
        'line_items': [
          {
            'id': 99,
            'name': 'Web design',
            'quantity': 2,
            'unit_price': 100.33,
            'discount_type': 'percentage',
            'discount_value': 10,
            'metadata': {'erp_batch': 'B-42'},
            'taxes': [
              {
                'name': 'CGST',
                'rate': 9,
                'type': 'percentage',
                'is_compound': false,
                'order': 0,
                'role': 'charged',
                'classification': {
                  'einvoicing': {'category': 'S'},
                },
              },
              {
                'name': 'CESS',
                'rate': 5,
                'type': 'percentage',
                'is_compound': true,
                'order': 1,
                'role': 'charged',
                'classification': <Object>[],
              },
            ],
          },
        ],
      };

      await openWizard(loadedInvoice, key: const ValueKey('edit-host'));

      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();

      // Preselected payment methods + toggle Card (3)
      expect(
        tester
            .widget<FilterChip>(find.widgetWithText(FilterChip, 'UPI'))
            .selected,
        isTrue,
      );
      expect(
        tester
            .widget<FilterChip>(
              find.widgetWithText(FilterChip, 'Bank transfer'),
            )
            .selected,
        isTrue,
      );
      await tester.ensureVisible(find.widgetWithText(FilterChip, 'Card'));
      await tester.tap(find.widgetWithText(FilterChip, 'Card'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();

      // Update quantity to 3 and confirm existing metadata & classification survive
      await tester.enterText(find.widgetWithText(TextFormField, 'Qty'), '3');
      await tester.pumpAndSettle();

      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(saved, isTrue);

      final patch = session.requests
          .where(
            (r) => r.method == 'PATCH' && r.path == 'resources/invoices/42',
          )
          .single;
      expect(patch.data!['allowed_payment_modes'], [1, 2, 3]);
      final patchedLine = (patch.data!['line_items'] as List).single as Json;
      expect(patchedLine['metadata'], {'erp_batch': 'B-42'});
      final patchedTaxes = patchedLine['taxes'] as List;
      expect(patchedTaxes[0]['classification'], {
        'einvoicing': {'category': 'S'},
      });
      expect(patchedTaxes[1]['classification'], <String, dynamic>{});
      expect(patchedTaxes[0]['order'], 0);
      expect(patchedTaxes[1]['order'], 1);
    },
  );

  testWidgets(
    'empty payment methods shows no blank row and schema options work as fallback',
    (tester) async {
      final emptySession = _InvoiceWizardSession(paymentMethods: const []);
      addTearDown(emptySession.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: RecordForm(
            GenericResourceRepository(CrmRepository(emptySession), 'invoices'),
            _invoiceFields(),
            null,
            resourceLabel: 'Invoice',
            initialStep: 1,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Payment methods'), findsOneWidget);
      expect(find.text('No payment methods available.'), findsOneWidget);
      expect(find.text('Value'), findsNothing);
      expect(find.byIcon(Icons.remove_circle_outline), findsNothing);

      await tester.pumpWidget(
        MaterialApp(
          home: RecordForm(
            GenericResourceRepository(CrmRepository(emptySession), 'invoices'),
            _invoiceFields(
              schemaPaymentOptions: const [
                {'value': 5, 'label': 'Cash'},
              ],
            ),
            null,
            key: const ValueKey('schema-fallback'),
            resourceLabel: 'Invoice',
            initialStep: 1,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.widgetWithText(FilterChip, 'Cash'), findsOneWidget);
    },
  );

  testWidgets(
    'invoice create omits null optional fields, clears transient error locks, and lets users recover after timeout',
    (tester) async {
      final session = _InvoiceWizardSession();
      addTearDown(session.dispose);
      final repo = GenericResourceRepository(
        CrmRepository(session),
        'invoices',
      );

      // 1. Null optional fields like cleared currency/tax_type/discount_type are omitted on create
      await tester.pumpWidget(
        MaterialApp(
          key: const ValueKey('omit-null-app'),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<bool>(
                    builder: (_) => RecordForm(
                      repo,
                      _invoiceFields(),
                      null,
                      prefill: const {
                        'billing_party': const {'type': 'company', 'id': 1},
                        'currency': null,
                        'tax_type': null,
                        'discount_type': null,
                        'invoice_date': '2026-12-06',
                        'line_items': const [
                          {
                            'name': 'Audit',
                            'quantity': 1,
                            'unit_price': 100,
                            'taxes': const [],
                          },
                        ],
                      },
                      resourceLabel: 'Invoice',
                      initialStep: 3,
                    ),
                  ),
                ),
                child: const Text('Launch1'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Launch1'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      final createPost = session.requests
          .where((r) => r.method == 'POST' && r.path == 'resources/invoices')
          .single;
      expect(createPost.data!.containsKey('currency'), isFalse);
      expect(createPost.data!.containsKey('tax_type'), isFalse);
      expect(createPost.data!.containsKey('discount_type'), isFalse);

      // 2. connectionError & HTTP 500 do not leave reconcile/resources/invoices locked
      await guardedWrite(session, 'resources/invoices', {
        'test': 1,
      }).catchError((_) => null);
      await session.cache!.put('reconcile/resources/invoices', null);

      final failSession = _FailingInvoiceSession();
      addTearDown(failSession.dispose);
      failSession.nextError = DioException(
        requestOptions: RequestOptions(path: 'resources/invoices'),
        type: DioExceptionType.connectionError,
      );
      await expectLater(
        guardedWrite(failSession, 'resources/invoices', {'a': 1}),
        throwsA(isA<DioException>()),
      );
      expect(
        await failSession.cache!.read('reconcile/resources/invoices'),
        isNull,
      );

      failSession.nextError = DioException(
        requestOptions: RequestOptions(path: 'resources/invoices'),
        response: Response(
          requestOptions: RequestOptions(path: 'resources/invoices'),
          statusCode: 500,
        ),
        type: DioExceptionType.badResponse,
      );
      await expectLater(
        guardedWrite(failSession, 'resources/invoices', {'a': 1}),
        throwsA(isA<DioException>()),
      );
      expect(
        await failSession.cache!.read('reconcile/resources/invoices'),
        isNull,
      );

      // 3. receiveTimeout locks reconcile key and RecordForm offers 'Save anyway' recovery
      failSession.nextError = DioException(
        requestOptions: RequestOptions(path: 'resources/invoices'),
        type: DioExceptionType.receiveTimeout,
      );
      await tester.pumpWidget(
        MaterialApp(
          key: const ValueKey('timeout-app'),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<bool>(
                    builder: (_) => RecordForm(
                      GenericResourceRepository(
                        CrmRepository(failSession),
                        'invoices',
                      ),
                      _invoiceFields(),
                      null,
                      key: const ValueKey('timeout-form'),
                      prefill: const {
                        'billing_party': const {'type': 'company', 'id': 1},
                        'invoice_date': '2026-12-06',
                        'line_items': const [
                          {
                            'name': 'Audit',
                            'quantity': 1,
                            'unit_price': 100,
                            'taxes': const [],
                          },
                        ],
                      },
                      resourceLabel: 'Invoice',
                      initialStep: 3,
                    ),
                  ),
                ),
                child: const Text('Launch2'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Launch2'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'The server outcome is unknown. Check the record before trying again.',
        ),
        findsOneWidget,
      );

      // Retry without timeout -> shows confirmation dialog, tapping Save anyway succeeds
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      failSession.nextError = null;
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('Confirm invoice save'), findsOneWidget);
      await tester.tap(find.text('Save anyway'));
      await tester.pumpAndSettle();
      expect(failSession.posts, hasLength(4));
    },
  );
}

class _FailingInvoiceSession extends _InvoiceWizardSession {
  DioException? nextError;
  final List<Object?> posts = [];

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
    if (path == 'resources/invoices' && method == 'POST') {
      posts.add(data);
      if (nextError != null) throw nextError!;
      return {'id': 101};
    }
    return super.call(
      path,
      method: method,
      data: data,
      query: query,
      auth: auth,
      options: options,
      cancelToken: cancelToken,
    );
  }
}
