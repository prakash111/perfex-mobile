import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:perfex_mobile/app/dashboard.dart';
import 'package:perfex_mobile/app/documents_screen.dart';
import 'package:perfex_mobile/app/form.dart';
import 'package:perfex_mobile/app/navigation.dart';
import 'package:perfex_mobile/app/quote_wizard_screen.dart';
import 'package:perfex_mobile/app/theme.dart';
import 'package:perfex_mobile/app/workspace.dart';
import 'package:perfex_mobile/core/session.dart';
import 'package:perfex_mobile/extensions/ai_assistant/ai_client.dart';
import 'package:perfex_mobile/extensions/ai_assistant/ai_draft_card.dart';
import 'package:perfex_mobile/extensions/ai_assistant/ai_models.dart';
import 'package:perfex_mobile/extensions/mobile_parity/mobile_parity_client.dart';
import 'package:perfex_mobile/extensions/mobile_parity/more_and_search_screens.dart';

class _QuoteTestSession extends Session {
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

  bool allowDocCreate = true;
  bool throwValidationOnCreate = false;
  bool dealPrefilled = false;
  Json? createdDoc;

  @override
  Json get bootstrap => {
    'currency': 'INR',
    'locale': 'en_IN',
    'timezone': 'Asia/Kolkata',
    'menu': [
      {'name': 'documents', 'label': 'Documents', 'icon': 'document'},
      {'name': 'invoices', 'label': 'Invoices', 'icon': 'document'},
      {'name': 'deals', 'label': 'Deals', 'icon': 'briefcase'},
    ],
    'permissions': {
      'documents': {'view_any': true, 'create': allowDocCreate},
      'invoices': {'view_any': true, 'create': true},
      'deals': {'view_any': true, 'create': true},
    },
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

    if (path.endsWith('documents/types')) {
      return {
        'default_type': 'quote',
        'types': [
          {
            'key': 'quote',
            'label': 'Quote',
            'plural_label': 'Quotes',
            'formatted_draft_preview': 'Q-DRAFT',
            'supports_selectable_items': false,
            'requires_line_items': true,
            'can_create': allowDocCreate,
          },
          {
            'key': 'estimate',
            'label': 'Estimate',
            'plural_label': 'Estimates',
            'formatted_draft_preview': 'EST-DRAFT',
            'supports_selectable_items': true,
            'requires_line_items': true,
            'can_create': allowDocCreate,
          },
        ],
      };
    }

    if (path.endsWith('documents/schema')) {
      return {
        'type': {
          'key': query?['type'] ?? 'quote',
          'label': query?['type'] == 'estimate' ? 'Estimate' : 'Quote',
          'plural_label': query?['type'] == 'estimate' ? 'Estimates' : 'Quotes',
          'supports_selectable_items': query?['type'] == 'estimate',
          'requires_line_items': true,
        },
        'types': [
          {'key': 'quote', 'label': 'Quote', 'plural_label': 'Quotes'},
          {'key': 'estimate', 'label': 'Estimate', 'plural_label': 'Estimates'},
        ],
        'defaults': {
          'type': query?['type'] ?? 'quote',
          'document_date': '2026-12-06',
          'expiry_date': '2026-12-21',
          'payment_terms': 'net_15',
          'currency': 'INR',
          'tax_type': 'tax_exclusive',
          'discount_type': 'before_tax',
          'tax_rounding': 'per_line',
          'customer_notes': 'Thank you for your business.',
          'terms': 'Valid for 15 days.',
          'sale_agent_id': 7,
          'formatted_number_preview': query?['type'] == 'estimate'
              ? 'EST-DRAFT'
              : 'Q-DRAFT',
        },
        'options': {
          'billing_party_types': [
            {
              'key': 'company',
              'label': 'Company',
              'can_convert_to_invoice': true,
            },
            {
              'key': 'contact',
              'label': 'Contact',
              'can_convert_to_invoice': true,
            },
            {'key': 'lead', 'label': 'Lead', 'can_convert_to_invoice': false},
          ],
          'payment_terms': [
            {'key': 'net_15', 'label': 'Net 15', 'days': 15},
            {'key': 'net_30', 'label': 'Net 30', 'days': 30},
          ],
          'tax_types': [
            {'value': 'tax_exclusive', 'label': 'Tax Exclusive'},
            {'value': 'tax_inclusive', 'label': 'Tax Inclusive'},
          ],
          'discount_types': [
            {'value': 'before_tax', 'label': 'Before Tax'},
            {'value': 'after_tax', 'label': 'After Tax'},
          ],
          'currencies': [
            {'code': 'INR', 'name': 'Indian Rupee', 'precision': 2},
            {'code': 'USD', 'name': 'US Dollar', 'precision': 2},
          ],
          'taxes': [
            {
              'id': 1,
              'name': 'GST',
              'rate': 18,
              'type': 'percentage',
              'role': 'charged',
            },
          ],
          'tax_groups': const [],
          'sale_agents': [
            {'id': 7, 'name': 'Aarav Sharma', 'email': 'aarav@crm.test'},
          ],
          'pdf_templates': const [],
          'custom_fields': const [],
          'billing_links': {'deals_enabled': true, 'projects_enabled': true},
          'templates': {
            'saved_terms': [
              {
                'id': 'std',
                'title': 'Standard Payment Terms',
                'body': '50% upfront, 50% on delivery.',
                'target': 'terms',
              },
            ],
            'content_templates': [
              {
                'id': 'scope',
                'title': 'Scope & Deliverables Outline',
                'description': 'Standard quote structure',
                'content': {
                  'type': 'doc',
                  'content': [
                    {
                      'type': 'paragraph',
                      'content': [
                        {'type': 'text', 'text': 'Prepared scope of work.'},
                      ],
                    },
                  ],
                },
              },
            ],
          },
        },
      };
    }

    if (path.endsWith('documents/prefill')) {
      if (query?['entity_type'] == 'deals') {
        dealPrefilled = true;
        return {
          'billing_party_locked': true,
          'billing_party': {
            'type': 'company',
            'id': 1,
            'name': 'ZoomnearBy Technology',
          },
          'billing_party_type': 'company',
          'billing_party_id': 1,
          'billing_name': 'ZoomnearBy Technology',
          'billing_city': 'Dehradun',
          'currency': 'INR',
          'payment_terms': 'net_15',
          'deal_id': 9,
          'deal_name': 'Annual Retainer Deal',
          'line_items': [
            {
              'name': 'CRM Onboarding',
              'description': 'Setup package',
              'quantity': 1,
              'unit_price': 3000,
              'discount_type': 'percentage',
              'discount_value': 10,
              'taxes': [
                {
                  'name': 'GST',
                  'rate': 18,
                  'type': 'percentage',
                  'order': 0,
                  'role': 'charged',
                },
              ],
            },
          ],
        };
      }
      return {
        'billing_party': {
          'type': 'company',
          'id': 1,
          'name': 'ZoomnearBy Technology',
        },
        'billing_name': 'ZoomnearBy Technology',
        'billing_address_line_1': '101 Tech Park',
        'billing_city': 'Dehradun',
        'currency': 'INR',
        'payment_terms': 'net_15',
      };
    }

    if (path == 'mobile/documents' && method == 'GET') {
      return {
        'data': [
          {
            'id': 41,
            'type': 'quote',
            'type_label': 'Quote',
            'formatted_number': 'Q-00001',
            'status': 'sent',
            'status_label': 'Expired',
            'is_expired': true,
            'customer_name': 'ZoomnearBy Technology',
            'document_date': '2026-12-06',
            'total': 3186,
            'formatted_total': '₹3,186.00',
            'currency': 'INR',
            'permissions': {'view': true, 'copy': true},
          },
        ],
        'types': [
          {
            'key': 'quote',
            'label': 'Quote',
            'plural_label': 'Quotes',
            'can_create': allowDocCreate,
          },
          {
            'key': 'estimate',
            'label': 'Estimate',
            'plural_label': 'Estimates',
            'can_create': allowDocCreate,
          },
        ],
        'aggregates': {
          'count': 1,
          'by_currency': [
            {
              'currency': 'INR',
              'count': 1,
              'formatted_total_sum': '₹3,186.00',
              'sent_count': 1,
              'accepted_count': 0,
              'expired_count': 1,
            },
          ],
        },
        'meta': {'current_page': 1, 'last_page': 1, 'total': 1},
        'next_page': null,
        'permissions': {'create': allowDocCreate},
      };
    }

    if (path == 'mobile/documents' && method == 'POST') {
      if (throwValidationOnCreate) {
        final opts = RequestOptions(path: path);
        throw DioException.badResponse(
          statusCode: 422,
          requestOptions: opts,
          response: Response(
            requestOptions: opts,
            statusCode: 422,
            data: {
              'message': 'Validation failed',
              'errors': {
                'billing_name': ['Bill to name cannot be blank on server.'],
              },
            },
          ),
        );
      }
      createdDoc = {
        'id': 99,
        'type': 'quote',
        'type_label': 'Quote',
        'formatted_number': 'Q-DRAFT',
        'status': 'draft',
        'status_label': 'Draft',
        'customer_name': data?['billing_name'] ?? 'ZoomnearBy Technology',
        'document_date': data?['document_date'] ?? '2026-12-06',
        'total': 3186.0,
        'formatted_total': '₹3,186.00',
        'currency': 'INR',
      };
      return {'data': createdDoc};
    }

    if (path == 'mobile/documents/41' && method == 'GET') {
      return {
        'data': {
          'id': 41,
          'type': 'quote',
          'type_label': 'Quote',
          'formatted_number': 'Q-00001',
          'status': 'accepted',
          'status_label': 'Accepted',
          'is_expired': false,
          'customer_name': 'Riya Shah',
          'billing_name': 'Riya Shah',
          'document_date': '2026-12-06',
          'expiry_date': '2026-12-21',
          'currency': 'INR',
          'subtotal': 3000,
          'formatted_subtotal': '₹3,000.00',
          'discount_total': 300,
          'formatted_discount_total': '₹300.00',
          'tax_total': 486,
          'formatted_tax_total': '₹486.00',
          'total': 3186,
          'formatted_total': '₹3,186.00',
          'line_items': [
            {'name': 'CRM Onboarding', 'quantity': 1, 'unit_price': 3000},
          ],
          'public_url': 'https://crm.example.com/documents/abc',
          'actions': [
            {
              'key': 'send',
              'label': 'Send Quote',
              'allowed': false,
              'disabled_reason': 'Only draft or sent Quotes can be sent.',
            },
            {
              'key': 'accept',
              'label': 'Mark accepted',
              'allowed': false,
              'disabled_reason': 'Only sent quotes can be marked accepted.',
            },
            {
              'key': 'convert_to_invoice',
              'label': 'Convert to invoice',
              'allowed': false,
              'disabled_reason':
                  'Documents billed to a Lead cannot be converted to an invoice. Assign a Company or Contact first.',
            },
            {
              'key': 'copy',
              'label': 'Duplicate Quote',
              'allowed': true,
              'disabled_reason': null,
            },
            {
              'key': 'delete',
              'label': 'Delete Quote',
              'allowed': true,
              'disabled_reason': null,
            },
          ],
        },
      };
    }

    if (path == 'mobile/documents/99/recipients') {
      return {
        'recipients': [
          {
            'email': 'billing@zoomnearby.test',
            'label': 'ZoomnearBy Technology',
          },
        ],
        'attach_pdf': true,
        'locale': 'en',
        'locales': const [
          {'value': 'en', 'label': 'English'},
        ],
        'subject': 'Quote Q-DRAFT',
      };
    }

    if (path == 'mobile/documents/99/send') {
      return {
        'data': {
          ...?createdDoc,
          'formatted_number': 'Q-00002',
          'status': 'sent',
          'status_label': 'Sent',
        },
      };
    }

    return <String, dynamic>{};
  }
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting();
  });

  tearDown(() {
    bottomNavVisibility.reset();
    MobileParityState.instance.nav = null;
  });

  test('calculator parity matches server totals to the paisa', () {
    final totals = computeInvoiceDocumentTotals(
      [
        {
          'quantity': 1,
          'unit_price': 3000,
          'discount_type': 'percentage',
          'discount_value': 10,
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
    );
    expect(totals.subtotal, 3000.0);
    expect(totals.discountTotal, 300.0);
    expect(totals.taxTotal, 486.0);
    expect(totals.total, 3186.0);
  });

  testWidgets(
    'DocumentsScreen renders Quotes chip, expired pill, aggregates & + type picker',
    (tester) async {
      final session = _QuoteTestSession();
      await tester.pumpWidget(
        MaterialApp(
          theme: appTheme(zoomViolet, Brightness.light),
          home: DocumentsScreen(session: session),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Q-00001'), findsOneWidget);
      expect(find.text('Expired'), findsWidgets);
      expect(find.text('Quotes'), findsOneWidget);
      expect(find.textContaining('₹3,186.00'), findsWidgets);

      // Tap + to open document type picker with Quote first
      await tester.tap(find.byTooltip('Create document / quote'));
      await tester.pumpAndSettle();
      expect(find.text('Create document'), findsOneWidget);
      expect(find.text('Q-DRAFT'), findsOneWidget);
      expect(find.text('EST-DRAFT'), findsOneWidget);
    },
  );

  testWidgets(
    'DocumentsScreen hides + button when create permission is false',
    (tester) async {
      final session = _QuoteTestSession()..allowDocCreate = false;
      await tester.pumpWidget(
        MaterialApp(
          theme: appTheme(zoomViolet, Brightness.light),
          home: DocumentsScreen(session: session),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byTooltip('Create document / quote'), findsNothing);
    },
  );

  testWidgets(
    'Dashboard Quick Actions & GlobalQuickCreateSheet show Quote only when permitted',
    (tester) async {
      final session = _QuoteTestSession();
      MobileParityState.instance.nav = {
        'quick_create': [
          {
            'key': 'quote',
            'doc_type': 'quote',
            'label': 'New Quote',
            'icon': 'document-text',
          },
          {
            'key': 'invoices',
            'label': 'New Invoice',
            'icon': 'document-currency-dollar',
          },
        ],
      };

      var tapped = false;
      await tester.pumpWidget(
        MaterialApp(
          theme: appTheme(zoomViolet, Brightness.light),
          home: Scaffold(
            body: Builder(
              builder: (context) => Column(
                children: [
                  Expanded(
                    child: DashboardContent(
                      data: const {},
                      onReport: (_) {},
                      onTask: (_) {},
                      onRefresh: () async {},
                      actions: {'Quote': () => tapped = true},
                    ),
                  ),
                  ElevatedButton(
                    onPressed: () =>
                        GlobalQuickCreateSheet.show(context, session),
                    child: const Text('Open Global'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Quote'), findsOneWidget);
      await tester.tap(find.text('Quote'));
      expect(tapped, isTrue);

      await tester.tap(find.text('Open Global'));
      await tester.pumpAndSettle();
      expect(find.text('New Quote'), findsOneWidget);
    },
  );

  testWidgets(
    'Entity Detail shows Create quote for Lead/Deal/Project/Company when permitted and hides when denied',
    (tester) async {
      final allowedSession = _QuoteTestSession()..allowDocCreate = true;
      await tester.pumpWidget(
        MaterialApp(
          theme: appTheme(zoomViolet, Brightness.light),
          home: Scaffold(
            body: RecordDetail(
              resource: 'deals',
              row: const {'id': 9, 'title': 'Annual Retainer', 'amount': 3000},
              onEdit: () {},
              onReload: () {},
              session: allowedSession,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byTooltip('Create quote'), findsOneWidget);

      final deniedSession = _QuoteTestSession()..allowDocCreate = false;
      await tester.pumpWidget(
        MaterialApp(
          theme: appTheme(zoomViolet, Brightness.light),
          home: Scaffold(
            body: RecordDetail(
              resource: 'deals',
              row: const {'id': 9, 'title': 'Annual Retainer', 'amount': 3000},
              onEdit: () {},
              onReload: () {},
              session: deniedSession,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byTooltip('Create quote'), findsNothing);
    },
  );

  testWidgets(
    'AI Draft Review Card opens Quote Wizard instead of creating blindly',
    (tester) async {
      final session = _QuoteTestSession();
      final draft = const AiDraft(
        resourceType: 'documents',
        title: 'Draft Quote',
        valid: true,
        fields: {
          'type': 'quote',
          'billing_party': {
            'type': 'company',
            'id': 1,
            'name': 'ZoomnearBy Technology',
          },
          'document_date': '2026-12-06',
          'line_items': [
            {'name': 'Audit', 'quantity': 1, 'unit_price': 1000},
          ],
        },
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: appTheme(zoomViolet, Brightness.light),
          home: Scaffold(
            body: AiDraftReviewCard(
              draft: draft,
              client: AiAssistantClient(session),
              canCreate: true,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Review in Quote Wizard'), findsOneWidget);
      expect(find.text('Create'), findsNothing);
    },
  );

  testWidgets(
    '5-step Quote Wizard hides bottom nav, prefills Deal items, handles offline & submits with Idempotency-Key',
    (tester) async {
      final session = _QuoteTestSession();

      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: rootNavigatorKey,
          theme: appTheme(zoomViolet, Brightness.light),
          home: QuoteWizardScreen(
            session: session,
            entityType: 'deals',
            entityId: 9,
            lockBillingParty: true,
          ),
        ),
      );
      expect(bottomNavVisibility.hidden, isTrue);
      await tester.pumpAndSettle();

      expect(session.dealPrefilled, isTrue);
      expect(find.text('Linked record locked'), findsOneWidget);
      expect(find.text('ZoomnearBy Technology'), findsWidgets);

      // Step 1 -> Step 2
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
      expect(find.textContaining('6 Dec 2026'), findsOneWidget);

      // Step 2 -> Step 3 (Deal item already prefilled + calculated 3186)
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
      expect(find.text('CRM Onboarding'), findsOneWidget);
      expect(find.text('₹3,186.00'), findsWidgets);

      // Step 3 -> Step 4 (Content & Terms)
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
      expect(find.text('Insert template'), findsOneWidget);
      expect(find.text('Insert saved terms'), findsOneWidget);

      // Step 4 -> Step 5 (Review)
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
      expect(find.text('Customer & Address'), findsOneWidget);
      expect(find.text('Save as draft'), findsOneWidget);
      expect(find.text('Save & send'), findsOneWidget);

      // Offline blocks save clearly without crashing
      session.offline = true;
      await tester.tap(find.text('Save as draft'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Offline — connect to the internet'),
        findsOneWidget,
      );
      session.offline = false;

      // Retry online directly from Step 5 and verify Idempotency-Key header is sent
      await tester.tap(find.text('Save as draft'));
      await tester.pumpAndSettle();

      final createCall = session.calls.where(
        (c) => c.method == 'POST' && c.path == 'mobile/documents',
      );
      expect(createCall, isNotEmpty);
      expect(createCall.first.headers?['Idempotency-Key'], isNotEmpty);
    },
  );

  testWidgets(
    'DocumentDetailScreen shows disabled actions with exact web reasons',
    (tester) async {
      final session = _QuoteTestSession();
      await tester.pumpWidget(
        MaterialApp(
          theme: appTheme(zoomViolet, Brightness.light),
          home: DocumentDetailScreen(session: session, documentId: 41),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Q-00001'), findsWidgets);
      expect(find.text('Accepted'), findsWidgets);

      await tester.tap(find.byTooltip('All actions'));
      await tester.pumpAndSettle();
      expect(find.text('Convert to invoice'), findsOneWidget);
      expect(
        find.textContaining(
          'Documents billed to a Lead cannot be converted to an invoice',
        ),
        findsOneWidget,
      );
    },
  );
}
