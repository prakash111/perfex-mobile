import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:perfex_mobile/app/quote_wizard_screen.dart';
import 'package:perfex_mobile/core/session.dart';
import 'package:perfex_mobile/extensions/mobile_parity/mobile_parity_client.dart';

class _CountryTestSession extends Session {
  _CountryTestSession({this.failCountriesEndpoint = false}) {
    stage = Stage.ready;
    bootstrap = {
      'staff': {'id': 1, 'name': 'Alex Admin', 'super_admin': true},
      'currency': 'INR',
      'locale': 'en_IN',
      'timezone': 'Asia/Kolkata',
      'features': {'contact_detail': true},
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

  final bool failCountriesEndpoint;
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
    if (path.endsWith('documents/schema')) {
      return {
        'type': {
          'key': 'quote',
          'label': 'Quote',
          'plural_label': 'Quotes',
          'supports_selectable_items': false,
          'requires_line_items': false,
        },
        'types': [
          {'key': 'quote', 'label': 'Quote', 'plural_label': 'Quotes'},
        ],
        'defaults': {
          'type': 'quote',
          'document_date': '2026-12-08',
          'expiry_date': '2027-01-07',
          'payment_terms': 'net_30',
          'currency': 'INR',
          'tax_type': 'tax_exclusive',
          'discount_type': 'before_tax',
          'tax_rounding': 'per_line',
          'next_number_preview': 'Q-00001',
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
          'tags': [],
          'billing_links': {'deals_enabled': false, 'projects_enabled': false},
          'templates': {'saved_terms': [], 'content_templates': []},
        },
      };
    }

    if (path == 'flutter/v1/contact-options/countries') {
      if (failCountriesEndpoint) {
        throw DioException(
          requestOptions: RequestOptions(path: path),
          response: Response(
            requestOptions: RequestOptions(path: path),
            statusCode: 404,
          ),
          type: DioExceptionType.badResponse,
        );
      }
      return {
        'data': [
          {'id': 'AU', 'iso2': 'AU', 'short_name': 'Australia'},
          {'value': 'GB', 'code': 'GB', 'label': 'United Kingdom'},
        ],
      };
    }

    if (path.endsWith('companies')) {
      return {
        'data': [
          {'id': 10, 'name': 'Acme Corp'},
        ],
      };
    }

    if (path.endsWith('documents/prefill')) {
      return {
        'billing_party_type': 'company',
        'billing_party_id': 10,
        'billing_name': 'Acme Corp',
      };
    }

    if (path.endsWith('documents') && method == 'POST') {
      return {
        'data': {'id': 99, 'formatted_number': 'Q-00001'},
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
  });

  testWidgets(
    'Quote country picker falls back to bundled ISO countries and saves ISO code',
    (tester) async {
      final session = _CountryTestSession(failCountriesEndpoint: true);

      await tester.pumpWidget(
        MaterialApp(
          home: QuoteWizardScreen(session: session, initialType: 'quote'),
        ),
      );
      await tester.pumpAndSettle();

      // Pick Customer so Step 1 validates cleanly
      await tester.tap(find.text('Tap to select a record'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Acme Corp').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Select'));
      await tester.pumpAndSettle();

      // Scroll Step 1 ListView to reveal Country picker while endpoint fails
      await tester.scrollUntilVisible(
        find.text('Select'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Select'));
      await tester.pumpAndSettle();

      expect(find.text('Select country'), findsOneWidget);
      expect(find.text('Couldn’t load options'), findsNothing);

      // Search & pick India from bundled fallback
      await tester.enterText(find.byType(TextField).last, 'India');
      await tester.pumpAndSettle();
      await tester.tap(find.text('India').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Select').last);
      await tester.pumpAndSettle();

      // Field renders human-readable name while storing ISO-2 code
      expect(find.text('India'), findsOneWidget);

      // Advance to Step 5 and save as draft
      for (var i = 0; i < 4; i++) {
        await tester.tap(find.text('Next'));
        await tester.pumpAndSettle();
      }
      expect(find.textContaining('India'), findsWidgets);
      await tester.tap(find.text('Save as draft'));
      await tester.pumpAndSettle();

      final post = session.calls.lastWhere(
        (c) => c.path.endsWith('documents') && c.method == 'POST',
      );
      expect(post.data?['billing_country'], 'IN');
      expect(
        session.calls.any((c) => c.path.contains('resources/countries')),
        isFalse,
      );
    },
  );

  testWidgets(
    'Quote country picker parses contact-options/countries data list & iso2 keys',
    (tester) async {
      final session = _CountryTestSession(failCountriesEndpoint: false);

      await tester.pumpWidget(
        MaterialApp(
          home: QuoteWizardScreen(session: session, initialType: 'quote'),
        ),
      );
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('Select'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Select'));
      await tester.pumpAndSettle();

      expect(find.text('Australia'), findsOneWidget);
      expect(find.text('United Kingdom'), findsOneWidget);

      await tester.tap(find.text('Australia').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Select').last);
      await tester.pumpAndSettle();

      expect(find.text('Australia'), findsOneWidget);
    },
  );
}
