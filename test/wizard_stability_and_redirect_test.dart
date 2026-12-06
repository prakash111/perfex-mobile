import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:perfex_mobile/app/form.dart';
import 'package:perfex_mobile/app/navigation.dart';
import 'package:perfex_mobile/app/quote_wizard_screen.dart';
import 'package:perfex_mobile/core/bootstrap_navigation.dart';
import 'package:perfex_mobile/core/navigation_diagnostics.dart';
import 'package:perfex_mobile/core/session.dart';
import 'package:perfex_mobile/data/cache.dart';
import 'package:perfex_mobile/data/repository.dart';
import 'package:perfex_mobile/main.dart';
import 'package:perfex_mobile/shared/quick_create_controller.dart';

class _MemCache implements DeviceCache {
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

class _Harness {
  _Harness({this.invoiceOptionsCompleter});

  final _MemCache cache = _MemCache();
  final Completer<void>? invoiceOptionsCompleter;
  bool failBackgroundEndpoints = false;
  int dashboardRevision = 1;

  late final Session session = _buildSession();

  Session _buildSession() {
    const host = 'https://crm.zoomnearby.com';
    FlutterSecureStorage.setMockInitialValues({
      'server': host,
      'session': jsonEncode({
        'server': host,
        'cache_key': base64Encode(List.filled(32, 1)),
        'tokens': {'access_token': 'acc', 'refresh_token': 'ref'},
      }),
      'mobile_brand:$host': jsonEncode({'app_name': 'ZooM CRM'}),
    });
    final s = Session(openCache: (_) async => cache);
    s.dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (req, handler) async {
          final path = req.uri.path;
          Response<Object?> ok(Object? data) =>
              Response(requestOptions: req, statusCode: 200, data: data);

          if (failBackgroundEndpoints &&
              (path.endsWith('/mobile/capabilities') ||
                  path.endsWith('/mobile/ai/status') ||
                  path.endsWith('/mobile/nav') ||
                  path.endsWith('/dashboard'))) {
            return handler.reject(
              DioException(
                requestOptions: req,
                type: DioExceptionType.badResponse,
                response: Response(
                  requestOptions: req,
                  statusCode: path.endsWith('/mobile/capabilities') ? 401 : 500,
                  data: {'message': 'Transient background failure'},
                ),
              ),
            );
          }

          if (path.endsWith('/mobile/config')) {
            return handler.resolve(ok({'app_name': 'ZooM CRM'}));
          }
          if (path.endsWith('/bootstrap')) {
            return handler.resolve(
              ok({
                'currency': 'INR',
                'locale': 'en',
                'inventory': false,
                'push': true,
                'staff': {'id': 1, 'name': 'Admin'},
                'menu': [
                  {'name': 'leads', 'label': 'Leads'},
                  {'name': 'invoices', 'label': 'Invoices'},
                  {'name': 'documents', 'label': 'Quotes'},
                ],
                'permissions': {
                  'leads': {'view_any': true, 'create': true, 'update': true},
                  'invoices': {
                    'view_any': true,
                    'create': true,
                    'update': true,
                  },
                  'documents': {
                    'view_any': true,
                    'create': true,
                    'update': true,
                  },
                },
                'features': {
                  'dashboard': true,
                  'inventory': false,
                  'invoice_actions': true,
                },
              }),
            );
          }
          if (path.endsWith('/dashboard')) {
            return handler.resolve(
              ok({
                'available': true,
                'revenue': 7000 + dashboardRevision,
                'task_attention_count': dashboardRevision,
              }),
            );
          }
          if (path.endsWith('/resources/invoices/fields')) {
            return handler.resolve(
              ok([
                {
                  'attribute': 'billing_party',
                  'label': 'Customer',
                  'type': 'object',
                  'required': true,
                  'properties': [
                    {
                      'attribute': 'type',
                      'label': 'Type',
                      'type': 'pick',
                      'required': true,
                      'options': [
                        {
                          'value': 'company',
                          'label': 'Company',
                          'related_resource': 'companies',
                        },
                        {
                          'value': 'contact',
                          'label': 'Contact',
                          'related_resource': 'contacts',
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
                {
                  'attribute': 'billing_name',
                  'label': 'Bill to',
                  'type': 'string',
                  'required': true,
                },
                {
                  'attribute': 'billing_address_line_1',
                  'label': 'Address',
                  'type': 'string',
                },
                {
                  'attribute': 'billing_country',
                  'label': 'Country',
                  'type': 'pick',
                  'options': [
                    {'value': 'IN', 'label': 'India'},
                  ],
                },
                {
                  'attribute': 'currency',
                  'label': 'Currency',
                  'type': 'pick',
                  'options': [
                    {'value': 'INR', 'label': 'INR'},
                  ],
                },
                {
                  'attribute': 'payment_terms',
                  'label': 'Payment terms',
                  'type': 'pick',
                  'options': [
                    {'value': 'due_on_receipt', 'label': 'Due on receipt'},
                  ],
                },
                {
                  'attribute': 'tax_type',
                  'label': 'Tax type',
                  'type': 'pick',
                  'options': [
                    {'value': 'exclusive', 'label': 'Tax Exclusive'},
                  ],
                },
                {
                  'attribute': 'discount_type',
                  'label': 'Discount type',
                  'type': 'pick',
                  'options': [
                    {'value': 'before_tax', 'label': 'Before tax'},
                  ],
                },
                {'attribute': 'line_items', 'label': 'Items', 'type': 'array'},
              ]),
            );
          }
          if (path.endsWith('/resources/leads/fields')) {
            return handler.resolve(
              ok([
                {
                  'attribute': 'first_name',
                  'label': 'First name',
                  'type': 'string',
                  'required': true,
                },
              ]),
            );
          }
          if (path.endsWith('/resources/invoices')) {
            return handler.resolve(
              ok({
                'data': [
                  {
                    'id': 5,
                    'formatted_number': 'INV-00005',
                    'billing_name': 'Prakash Singh',
                    'billing_party': {'type': 'contact', 'id': 1},
                    'billing_address_line_1': 'MG Road, Bengaluru',
                    'billing_country': 'IN',
                    'currency': 'INR',
                    'payment_terms': 'due_on_receipt',
                    'status': 'draft',
                    'total': 475,
                  },
                ],
                'meta': {'current_page': 1, 'last_page': 1, 'total': 1},
              }),
            );
          }
          if (path.endsWith('/resources/invoices/5')) {
            return handler.resolve(
              ok({
                'id': 5,
                'formatted_number': 'INV-00005',
                'billing_name': 'Prakash Singh',
                'billing_party': {'type': 'contact', 'id': 1},
                'billing_address_line_1': 'MG Road, Bengaluru',
                'billing_country': 'IN',
                'currency': 'INR',
                'payment_terms': 'due_on_receipt',
                'status': 'draft',
                'total': 475,
                'line_items': [],
              }),
            );
          }
          if (path.endsWith('/resources/contacts') ||
              path.endsWith('/flutter/v1/contacts')) {
            return handler.resolve(
              ok({
                'data': [
                  {
                    'id': 1,
                    'full_name': 'Prakash Singh',
                    'name': 'Prakash Singh',
                    'email': 'prakash@example.com',
                  },
                ],
                'meta': {'current_page': 1, 'last_page': 1, 'total': 1},
              }),
            );
          }
          if (path.endsWith('/resources/companies') ||
              path.endsWith('/flutter/v1/companies')) {
            return handler.resolve(
              ok({
                'data': [
                  {'id': 2, 'name': 'ZoomnearBy Technology'},
                ],
                'meta': {'current_page': 1, 'last_page': 1, 'total': 1},
              }),
            );
          }
          if (path.endsWith('/flutter/v1/billing-parties/contact/1')) {
            return handler.resolve(
              ok({
                'id': 1,
                'billing_name': 'Prakash Singh',
                'billing_address_line_1': 'MG Road, Bengaluru',
                'billing_country': 'IN',
                'currency': 'INR',
                'payment_terms': 'due_on_receipt',
              }),
            );
          }
          if (path.endsWith('/invoice-form-options')) {
            if (invoiceOptionsCompleter != null &&
                !invoiceOptionsCompleter!.isCompleted) {
              await invoiceOptionsCompleter!.future;
            }
            return handler.resolve(
              ok({
                'payment_methods': [],
                'taxes': [],
                'tax_groups': [],
                'default_tax_type': 'exclusive',
                'default_discount_type': 'before_tax',
              }),
            );
          }
          if (path.endsWith('/flutter/v1/documents/schema')) {
            return handler.resolve(
              ok({
                'type': {
                  'key': 'quote',
                  'label': 'Quote',
                  'requires_line_items': true,
                },
                'types': [
                  {'key': 'quote', 'label': 'Quote'},
                ],
                'defaults': {
                  'document_date': '2026-12-06',
                  'currency': 'INR',
                  'tax_type': 'exclusive',
                  'discount_type': 'before_tax',
                  'payment_terms': 'net_30',
                },
                'options': {
                  'billing_party_types': [
                    {'value': 'company', 'label': 'Company'},
                    {'value': 'contact', 'label': 'Contact'},
                  ],
                  'payment_terms': [
                    {'value': 'net_30', 'label': 'Net 30'},
                  ],
                  'tax_types': [],
                  'discount_types': [],
                  'currencies': [
                    {'value': 'INR', 'label': 'INR'},
                  ],
                  'taxes': [],
                  'tax_groups': [],
                  'sale_agents': [],
                  'pdf_templates': [],
                  'custom_fields': [],
                  'templates': {'saved_terms': [], 'content_templates': []},
                  'billing_links': {},
                },
              }),
            );
          }
          if (path.endsWith('/mobile/capabilities')) {
            return handler.resolve(ok({'capabilities': {}}));
          }
          if (path.endsWith('/mobile/ai/status')) {
            return handler.resolve(ok({'enabled': false}));
          }
          return handler.resolve(ok({}));
        },
      ),
    );
    return s;
  }
}

void main() {
  testWidgets(
    'New Invoice wizard survives 60s of background events, retains Contact Prakash Singh prefill when invoice-form-options completes asynchronously, and preserves Quote/Lead/Edit wizards',
    (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );

      final optionsCompleter = Completer<void>();
      final harness = _Harness(invoiceOptionsCompleter: optionsCompleter);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [mobileSessionProvider.overrideWithValue(harness.session)],
          child: const MobileApp(),
        ),
      );
      await tester.pumpAndSettle();

      final initialRouter = GoRouter.of(rootNavigatorKey.currentContext!);

      // Open New Invoice from Home quick action.
      await tester.tap(find.text('Invoice').last);
      await tester.pumpAndSettle();

      expect(find.byType(RecordForm), findsOneWidget);
      expect(find.text('New Invoice'), findsOneWidget);
      expect(appNavigationObserver.hasActiveWizard, isTrue);

      // Switch Type -> Contact and pick Prakash Singh BEFORE delayed invoice-form-options completes.
      await tester.tap(
        find.ancestor(of: find.text('Type'), matching: find.byType(InkWell)),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Contact').last);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Select'));
      await tester.pumpAndSettle();

      await tester.tap(
        find.ancestor(
          of: find.text('Linked to'),
          matching: find.byType(InkWell),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Prakash Singh'));
      await tester.pump();

      // Complete invoice-form-options while picker sheet is open (regression check for revision++ unmounting).
      optionsCompleter.complete();
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(FilledButton, 'Select'));
      await tester.pumpAndSettle();

      expect(find.text('Prakash Singh'), findsWidgets);
      expect(find.text('MG Road, Bengaluru'), findsOneWidget);
      expect(find.text('Due on receipt'), findsOneWidget);

      // Pump 60 simulated seconds with periodic background updates & failures.
      harness.failBackgroundEndpoints = true;
      for (var sec = 0; sec < 60; sec++) {
        if (sec % 3 == 0) {
          harness.dashboardRevision++;
          harness.session.updateTaskAttention(harness.dashboardRevision);
        }
        if (sec % 5 == 0) {
          unawaited(
            harness.session
                .callBackground('mobile/capabilities')
                .catchError((_) {}),
          );
          unawaited(
            harness.session
                .callBackground(
                  'flutter/v1/bootstrap',
                  query: {'include': 'inventory'},
                )
                .catchError((_) {}),
          );
        }
        if (sec == 10) {
          // Even a late push prompt request must not leave an active wizard.
          harness.session.showPushPrompt();
        }
        if (sec == 20) {
          QuickCreateController.instance.recoverStuck();
        }
        await tester.pump(const Duration(seconds: 1));
        expect(find.byType(RecordForm), findsOneWidget);
        expect(find.text('New Invoice'), findsOneWidget);
      }
      harness.failBackgroundEndpoints = false;

      // Router instance must never have been recreated and typed data stays intact.
      expect(
        identical(initialRouter, GoRouter.of(rootNavigatorKey.currentContext!)),
        isTrue,
      );
      expect(find.text('Prakash Singh'), findsWidgets);
      expect(find.text('MG Road, Bengaluru'), findsOneWidget);

      // Leave New Invoice while keeping the draft, and verify Dashboard "Resume draft" card restores it.
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Keep draft'));
      await tester.pumpAndSettle();
      expect(find.byType(RecordForm), findsNothing);
      expect(appNavigationObserver.hasActiveWizard, isFalse);

      expect(find.text('Resume draft'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Resume'));
      await tester.pumpAndSettle();
      expect(find.byType(RecordForm), findsOneWidget);
      expect(find.text('Prakash Singh'), findsWidgets);
      expect(find.text('MG Road, Bengaluru'), findsOneWidget);

      // Discard draft and close cleanly.
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Discard'));
      await tester.pumpAndSettle();
      expect(find.text('Resume draft'), findsNothing);

      // Verify Quote wizard also stays open under background noise.
      await tester.tap(find.text('Quote').last);
      await tester.pumpAndSettle();
      expect(find.byType(QuoteWizardScreen), findsOneWidget);
      expect(appNavigationObserver.hasActiveWizard, isTrue);
      for (var sec = 0; sec < 5; sec++) {
        harness.session.updateTaskAttention(sec + 20);
        await tester.pump(const Duration(seconds: 1));
        expect(find.byType(QuoteWizardScreen), findsOneWidget);
      }
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.byType(QuoteWizardScreen), findsNothing);

      // Verify Lead quick-create / wizard stays stable under background noise.
      await tester.tap(find.text('Lead').last);
      await tester.pumpAndSettle();
      expect(find.text('New Lead'), findsWidgets);
      for (var sec = 0; sec < 4; sec++) {
        harness.session.updateTaskAttention(sec + 30);
        await tester.pump(const Duration(seconds: 1));
        expect(find.text('New Lead'), findsWidgets);
      }
      await tester.tap(find.text('Cancel').last);
      await tester.pumpAndSettle();

      // Verify New Invoice opened from Invoices "+" stays open under background noise.
      await tester.tap(find.text('Invoices').last);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Create invoice'));
      await tester.pumpAndSettle();
      expect(find.byType(RecordForm), findsOneWidget);
      expect(appNavigationObserver.hasActiveWizard, isTrue);
      for (var sec = 0; sec < 5; sec++) {
        harness.session.updateTaskAttention(sec + 40);
        await tester.pump(const Duration(seconds: 1));
        expect(find.byType(RecordForm), findsOneWidget);
      }
      await tester.tap(find.text('Cancel').last);
      await tester.pumpAndSettle();
      expect(find.byType(RecordForm), findsNothing);

      // Verify Edit Invoice wizard pushed from detail/workspace stays open.
      final nav = rootNavigatorKey.currentState!;
      unawaited(
        nav.push(
          MaterialPageRoute<bool>(
            settings: const RouteSettings(name: '/wizard/invoices/edit'),
            builder: (_) => RecordForm(
              GenericResourceRepository(
                CrmRepository(harness.session),
                'invoices',
              ),
              const [
                {
                  'attribute': 'billing_name',
                  'label': 'Bill to',
                  'type': 'string',
                },
              ],
              const {'id': 5, 'billing_name': 'Prakash Singh'},
              resourceLabel: 'Invoice',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(RecordForm), findsOneWidget);
      expect(find.text('Edit Invoice'), findsOneWidget);
      expect(appNavigationObserver.hasActiveWizard, isTrue);
      await tester.pump(const Duration(seconds: 5));
      expect(find.byType(RecordForm), findsOneWidget);
    },
  );

  testWidgets(
    'QuickCreateController.recoverStuck only removes its tracked sheet route and never pops a pushed wizard',
    (tester) async {
      final controller = QuickCreateController.forTest();
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: rootNavigatorKey,
          navigatorObservers: [appNavigationObserver],
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () {
                  unawaited(
                    controller.runSheet<void>(
                      context: context,
                      debugLabel: 'test-stalled-sheet',
                      show: (nav) => Completer<void>().future,
                    ),
                  );
                  unawaited(
                    Navigator.of(context).push<void>(
                      MaterialPageRoute<void>(
                        settings: const RouteSettings(
                          name: '/wizard/invoices/new',
                        ),
                        builder: (_) =>
                            const Scaffold(body: Text('Protected Wizard')),
                      ),
                    ),
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(find.text('Protected Wizard'), findsOneWidget);

      controller.recoverStuck();
      await tester.pumpAndSettle();
      expect(find.text('Protected Wizard'), findsOneWidget);
      controller.dispose();
    },
  );

  testWidgets(
    'BrandedErrorFallback renders branded recovery UI instead of blank grey box and recovers cleanly',
    (tester) async {
      final previousBuilder = ErrorWidget.builder;
      final previousFlutterError = FlutterError.onError;
      try {
        installGlobalErrorHandlers(navigatorKey: rootNavigatorKey);
        final installedHandler = FlutterError.onError!;
        FlutterError.onError = (details) {
          installedHandler(details);
          previousFlutterError?.call(details);
        };

        await tester.pumpWidget(
          MaterialApp(
            navigatorKey: rootNavigatorKey,
            home: Scaffold(
              body: Builder(
                builder: (context) => ElevatedButton(
                  onPressed: () {
                    unawaited(
                      Navigator.of(context).push<void>(
                        MaterialPageRoute<void>(
                          builder: (_) =>
                              const Scaffold(body: _ThrowingChild()),
                        ),
                      ),
                    );
                  },
                  child: const Text('Crash'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Crash'));
        await tester.pumpAndSettle();
        final dynamic exception = tester.takeException();
        expect(exception, isA<StateError>());
        await tester.pump();

        expect(find.byType(BrandedErrorFallback), findsOneWidget);
        expect(find.text('Something went wrong'), findsOneWidget);
        expect(find.text('Go back'), findsOneWidget);
        expect(find.text('Back to Home'), findsOneWidget);

        await tester.tap(find.text('Go back'));
        await tester.pumpAndSettle();
        expect(find.byType(BrandedErrorFallback), findsNothing);
        expect(find.text('Crash'), findsOneWidget);
      } finally {
        ErrorWidget.builder = previousBuilder;
        FlutterError.onError = previousFlutterError;
      }
    },
  );

  test('bootstrapRedirect is pure and idempotent across phases and wizards', () {
    const locations = [
      '/',
      '/splash',
      '/auth',
      '/server',
      '/home',
      '/push',
      '/more',
      '/wizard/invoices/new',
      '/wizard/quote',
      '/resources/contacts/42',
    ];
    for (final phase in BootstrapPhase.values) {
      for (final splashDone in [false, true]) {
        for (final pushPrompt in [false, true]) {
          for (final inventory in [false, true]) {
            for (final wizardActive in [false, true]) {
              final state = (
                phase: phase,
                splashAnimationDone: splashDone,
                inventoryAvailable: inventory,
                pushPrompt: pushPrompt,
              );
              for (final loc in locations) {
                final uri = Uri.parse(loc);
                final first = bootstrapRedirect(
                  uri,
                  state,
                  wizardActive: wizardActive,
                );
                if (first != null) {
                  expect(
                    bootstrapRedirect(
                      Uri.parse(first),
                      state,
                      wizardActive: wizardActive,
                    ),
                    isNull,
                    reason:
                        'Non-idempotent redirect for $phase done=$splashDone push=$pushPrompt inv=$inventory wiz=$wizardActive loc=$loc -> $first',
                  );
                }
                if (splashDone &&
                    phase == BootstrapPhase.authenticated &&
                    (isWizardLocationPath(uri.path) ||
                        (wizardActive &&
                            const {
                              '/',
                              '/more',
                              '/resources/contacts/42',
                            }.contains(uri.path)))) {
                  expect(first, isNull);
                }
              }
            }
          }
        }
      }
    }
  });
}

class _ThrowingChild extends StatelessWidget {
  const _ThrowingChild();

  @override
  Widget build(BuildContext context) {
    throw StateError('Simulated wizard build crash');
  }
}
