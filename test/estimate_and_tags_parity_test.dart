import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:perfex_mobile/app/navigation.dart';
import 'package:perfex_mobile/core/session.dart';
import 'package:perfex_mobile/extensions/mobile_parity/mobile_parity_client.dart';
import 'package:perfex_mobile/extensions/mobile_parity/more_and_search_screens.dart';
import 'package:perfex_mobile/extensions/mobile_parity/settings_screen.dart';
import 'package:perfex_mobile/shared/quick_create_controller.dart';

class _ParityDocTestSession extends Session {
  _ParityDocTestSession() {
    stage = Stage.ready;
    bootstrap = {
      'staff': {'id': 1, 'name': 'Alex Admin', 'super_admin': true},
      'currency': 'INR',
      'locale': 'en_IN',
      'timezone': 'Asia/Kolkata',
      'menu': [
        {'name': 'documents', 'label': 'Documents', 'icon': 'document'},
        {'name': 'companies', 'label': 'Companies', 'icon': 'building'},
      ],
      'permissions': {
        'documents': {'view_any': true, 'create': true},
        'companies': {'view_any': true, 'create': true},
      },
    };
  }

  final calls = <({String method, String path, Json? data, Json? query})>[];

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
    if (path.endsWith('nav')) {
      return {
        'workspace': {'name': 'ZooM CRM', 'currency': 'INR'},
        'items': [
          {
            'key': 'documents',
            'group': 'getting_started',
            'label': 'Documents',
            'icon': 'document-text',
            'doc_types': [
              {'key': 'quote', 'label': 'Quote', 'plural_label': 'Quotes'},
              {
                'key': 'estimate',
                'label': 'Estimate',
                'plural_label': 'Estimates',
              },
            ],
          },
        ],
        'groups': [],
        'pins': <String>[],
        'quick_create': [
          {
            'key': 'quote',
            'doc_type': 'quote',
            'label': 'New Quote',
            'icon': 'document-text',
            'action': 'create_quote',
          },
          {
            'key': 'documents',
            'doc_type': 'estimate',
            'label': 'New Estimate',
            'icon': 'calculator',
            'action': 'create_estimate',
          },
        ],
        'settings_pages': [
          {'key': 'billing', 'title': 'Billing Settings', 'can_edit': true},
        ],
      };
    }

    if (path.endsWith('documents/schema')) {
      final t = query?['type']?.toString() ?? 'quote';
      final isEst = t == 'estimate';
      return {
        'type': {
          'key': t,
          'label': isEst ? 'Estimate' : 'Quote',
          'plural_label': isEst ? 'Estimates' : 'Quotes',
          'supports_selectable_items': isEst,
          'requires_line_items': true,
        },
        'types': [
          {
            'key': 'quote',
            'label': 'Quote',
            'plural_label': 'Quotes',
            'supports_selectable_items': false,
          },
          {
            'key': 'estimate',
            'label': 'Estimate',
            'plural_label': 'Estimates',
            'supports_selectable_items': true,
          },
        ],
        'defaults': {
          'type': t,
          'document_date': '2026-12-08',
          'expiry_date': '2027-01-07',
          'payment_terms': 'net_30',
          'currency': 'INR',
          'tax_type': 'tax_exclusive',
          'discount_type': 'before_tax',
          'tax_rounding': 'per_line',
          'next_number_preview': isEst ? 'EST-00001' : 'Q-00001',
          'sale_agent_id': 1,
        },
        'options': {
          'billing_party_types': [
            {'key': 'company', 'label': 'Company', 'is_default': true},
          ],
          'payment_terms': [
            {'key': 'net_30', 'label': 'Net 30', 'days': 30},
          ],
          'tax_types': [
            {'value': 'tax_exclusive', 'label': 'Tax exclusive'},
          ],
          'discount_types': [
            {'value': 'before_tax', 'label': 'Before tax'},
          ],
          'currencies': [
            {'code': 'INR', 'name': 'Indian Rupee', 'precision': 2},
          ],
          'taxes': [],
          'tax_groups': [],
          'sale_agents': [
            {'id': 1, 'name': 'Alex Admin', 'email': 'alex@zoomnearby.com'},
          ],
          'pdf_templates': [],
          'custom_fields': [],
          'tags': [
            {'id': 1, 'name': 'VIP'},
            {'id': 2, 'name': 'Urgent'},
          ],
          'billing_links': {'deals_enabled': false, 'projects_enabled': false},
          'templates': {'saved_terms': [], 'content_templates': []},
        },
      };
    }

    if (path.endsWith('documents/prefill')) {
      return {
        'billing_party_type': 'company',
        'billing_party_id': 10,
        'billing_name': 'Acme Corp',
      };
    }

    if (path.endsWith('companies')) {
      return {
        'data': [
          {'id': 10, 'name': 'Acme Corp'},
        ],
      };
    }

    if (path.endsWith('documents') && method == 'POST') {
      return {
        'data': {
          'id': 99,
          'type': data?['type'] ?? 'estimate',
          'formatted_number': 'EST-00001',
          'tags': data?['tags'] ?? [],
        },
      };
    }

    if (path.endsWith('settings/billing/schema')) {
      return {
        'page': 'billing',
        'title': 'Billing Settings',
        'version': 'v1',
        'permissions': {
          'can_view': true,
          'can_edit': true,
          'can_manage_taxes': true,
          'can_manage_payment_methods': true,
        },
        'groups': [
          {'key': 'general', 'title': 'General & Defaults', 'fields': []},
          {
            'key': 'taxes_and_methods',
            'title': 'Default Taxes & Payment Methods',
            'fields': [],
          },
          {
            'key': 'invoices_numbering',
            'title': 'Invoice Numbering',
            'fields': [
              {'key': 'invoices_prefix', 'label': 'Prefix', 'type': 'text'},
            ],
          },
          {
            'key': 'quotes_numbering',
            'title': 'Quote Numbering',
            'fields': [
              {'key': 'quotes_prefix', 'label': 'Prefix', 'type': 'text'},
            ],
          },
          {
            'key': 'estimates_numbering',
            'title': 'Estimate Numbering',
            'fields': [
              {'key': 'estimates_prefix', 'label': 'Prefix', 'type': 'text'},
            ],
          },
          {
            'key': 'credit_notes_numbering',
            'title': 'Credit Note Numbering',
            'fields': [
              {'key': 'credit_notes_prefix', 'label': 'Prefix', 'type': 'text'},
            ],
          },
          {
            'key': 'document_defaults',
            'title': 'Document Defaults & PDF / Email',
            'fields': [
              {
                'key': 'estimates_default_terms',
                'label': 'Default estimate terms & conditions',
                'type': 'rich_text',
              },
              {
                'key': 'estimates_auto_convert_on_accept',
                'label': 'Auto-convert accepted estimates to invoice',
                'type': 'boolean',
              },
            ],
          },
        ],
        'values': {
          'invoices_prefix': 'INV-',
          'quotes_prefix': 'Q-',
          'estimates_prefix': 'EST-',
          'credit_notes_prefix': 'CN-',
          'estimates_default_terms': 'Valid 30 days',
          'estimates_auto_convert_on_accept': true,
        },
        'options': {
          'taxes': [],
          'tax_groups': [],
          'payment_methods': [],
          'currencies': [],
          'payment_terms': [],
          'fx_providers': [],
        },
      };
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
    QuickCreateController.instance.recoverStuck(reason: 'test setup');
  });

  tearDown(() {
    QuickCreateController.instance.recoverStuck(reason: 'test teardown');
  });

  testWidgets(
    'Quick Create New Estimate opens Estimate wizard directly and saves tags',
    (tester) async {
      final session = _ParityDocTestSession();
      await MobileParityState.instance.sync(session, refresh: true);

      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: rootNavigatorKey,
          home: Scaffold(
            body: Builder(
              builder: (ctx) => Center(
                child: FilledButton(
                  onPressed: () => GlobalQuickCreateSheet.show(ctx, session),
                  child: const Text('Open Quick Create'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Open Quick Create'));
      await tester.pumpAndSettle();

      expect(find.text('New Estimate'), findsOneWidget);
      await tester.tap(find.text('New Estimate'));
      await tester.pumpAndSettle();

      // Opens New Estimate directly without showing an intermediate type picker
      expect(find.text('New Estimate'), findsOneWidget);
      expect(find.text('Choose the type you want to draft'), findsNothing);

      // Pick Customer
      await tester.tap(find.text('Tap to select a record'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Acme Corp').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Select'));
      await tester.pumpAndSettle();

      // Step 2: Details -> verify EST-00001 preview + pick Tag
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
      expect(find.text('EST-00001'), findsOneWidget);

      await tester.ensureVisible(find.text('Select or add tags'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Select or add tags'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('VIP'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();

      // Step 3: Items -> add one item and verify selectable checkbox on Estimate
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add item'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Item name *'),
        'Audit package',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Unit price (INR) *'),
        '500',
      );
      await tester.tap(find.text('Done').last);
      await tester.pumpAndSettle();
      expect(find.byType(Checkbox), findsOneWidget);

      // Step 4 -> Step 5 -> Save as draft
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
      expect(find.text('Tags: VIP'), findsOneWidget);

      await tester.tap(find.text('Save as draft'));
      await tester.pumpAndSettle();

      final post = session.calls.lastWhere(
        (c) => c.path.endsWith('documents') && c.method == 'POST',
      );
      expect(post.data?['type'], 'estimate');
      expect(post.data?['tags'], ['VIP']);
    },
  );

  testWidgets('BillingSettingsScreen Step 4 shows Estimates tab and defaults', (
    tester,
  ) async {
    final session = _ParityDocTestSession();
    await tester.pumpWidget(
      MaterialApp(home: BillingSettingsScreen(session: session)),
    );
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('4. Numbering & Docs'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('4. Numbering & Docs'));
    await tester.pumpAndSettle();

    expect(find.text('Quotes'), findsOneWidget);
    expect(find.text('Estimates'), findsOneWidget);

    await tester.tap(find.text('Estimates'));
    await tester.pumpAndSettle();

    expect(find.text('Estimate Numbering'), findsOneWidget);
    expect(find.text('Estimate Defaults & PDF / Email'), findsOneWidget);
    expect(
      find.text('Auto-convert accepted estimates to invoice'),
      findsOneWidget,
    );
  });
}
