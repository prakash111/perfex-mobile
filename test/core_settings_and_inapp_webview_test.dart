import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:perfex_mobile/core/core_settings_repository.dart';
import 'package:perfex_mobile/core/extension_registry.dart';
import 'package:perfex_mobile/core/session.dart';
import 'package:perfex_mobile/extensions/mobile_parity/core_settings_menu_screen.dart';
import 'package:perfex_mobile/extensions/mobile_parity/mobile_parity_client.dart';
import 'package:perfex_mobile/extensions/mobile_parity/mobile_parity_extension.dart';
import 'package:perfex_mobile/extensions/mobile_parity/more_and_search_screens.dart';
import 'package:perfex_mobile/main.dart';
import 'package:perfex_mobile/shared/app_link_opener.dart';
import 'package:perfex_mobile/shared/in_app_file_viewer.dart';
import 'package:perfex_mobile/shared/in_app_web_screen.dart';
import 'package:url_launcher/url_launcher.dart' as url_launcher;

class _FakeWebController implements InAppWebController {
  final List<String> loadedUrls = [];
  bool canPop = false;
  bool reloaded = false;

  @override
  Future<bool> canGoBack() async => canPop;

  @override
  Future<bool> goBack() async {
    if (!canPop) return false;
    canPop = false;
    return true;
  }

  @override
  Future<void> loadUrl(String url, {Map<String, String>? headers}) async {
    loadedUrls.add(url);
  }

  @override
  Future<void> reload() async {
    reloaded = true;
  }

  @override
  Future<void> setAllowedHost(
    String host, {
    required bool authenticated,
  }) async {}

  @override
  void dispose() {}
}

class _CoreSettingsTestSession extends Session {
  _CoreSettingsTestSession() : super(storage: const FlutterSecureStorage()) {
    server = 'https://crm.zoomnearby.com';
    stage = Stage.ready;
    brand = {'name': 'ZooM CRM'};
    bootstrap = {
      'staff': {
        'id': 1,
        'name': 'Alex Admin',
        'email': 'alex@zoomnearby.com',
        'super_admin': true,
      },
      'currency': 'INR',
      'menu': [
        {'name': 'leads', 'label': 'Leads', 'icon': 'funnel'},
      ],
      'permissions': {
        'leads': {'view_any': true, 'create': true},
      },
    };
  }

  final List<String> issuedSsoTargets = [];
  final List<String> apiCalls = [];
  bool allowSettings = true;

  @override
  Future<dynamic> call(
    String path, {
    String method = 'GET',
    Json? data,
    Json? query,
    bool auth = true,
    dynamic options,
    dynamic cancelToken,
  }) async {
    apiCalls.add('$method $path');
    if (path == 'flutter/v1/webview/session' && method == 'POST') {
      final target = data?['redirect_to']?.toString() ?? '/admin';
      issuedSsoTargets.add(target);
      return {
        'url':
            'https://crm.zoomnearby.com/flutter/webview/login?token=tok-${issuedSsoTargets.length}&device_id=test',
        'redirect_to': target,
        'expires_in': 60,
      };
    }
    if (path == 'mobile/settings/menu') {
      return {
        'sections': allowSettings
            ? [
                {
                  'id': 'company',
                  'label': 'Company',
                  'entries': [
                    {
                      'id': 'general',
                      'key': 'general',
                      'label': 'General',
                      'description': 'Manage general application settings.',
                      'icon': 'cog',
                      'path': '/admin/settings/general',
                      'is_dialog': false,
                    },
                    {
                      'id': 'locales',
                      'key': 'locales',
                      'label': 'Locales',
                      'description': 'Choose selectable locales.',
                      'icon': 'language',
                      'path': '/admin/settings?dialog=locales',
                      'is_dialog': true,
                    },
                  ],
                },
                {
                  'id': 'finance',
                  'label': 'Finance',
                  'entries': [
                    {
                      'id': 'billing',
                      'key': 'billing',
                      'label': 'Billing',
                      'description':
                          'Manage billing settings, taxes, payment methods, and billing items.',
                      'icon': 'banknotes',
                      'path': '/admin/settings/billing',
                      'is_dialog': false,
                    },
                    {
                      'id': 'payment-gateways',
                      'key': 'payment-gateways',
                      'label': 'Payment gateways',
                      'description': 'Configure online payment providers.',
                      'icon': 'credit-card',
                      'path': '/admin/settings/payment-gateways',
                      'is_dialog': false,
                    },
                  ],
                },
              ]
            : <Json>[],
        'entries': <Json>[],
      };
    }
    if (path == 'mobile/core-settings/billing-defaults') {
      return {
        'enabled': true,
        'web_url': '/admin/settings/billing',
        'base_currency': 'INR',
        'default_payment_terms': 'net_30',
        'default_tax_type': 'tax_exclusive',
        'default_discount_type': 'before_tax',
        'tax_rounding': 'per_line',
        'display_line_item_taxes': true,
        'taxes': [
          {'id': 1, 'name': 'GST 18%', 'rate': 18.0, 'type': 'percentage'},
        ],
        'tax_groups': <Json>[],
        'payment_methods': [
          {'id': 2, 'name': 'UPI', 'instructions': 'Pay via UPI'},
        ],
        'payment_terms': <Json>[],
      };
    }
    if (path == 'mobile/nav') {
      return {
        'min_app_version': '1.0.0',
        'workspace': {'name': 'ZooM CRM', 'currency': 'INR'},
        'groups': [
          {
            'key': 'getting_started',
            'label': 'Getting started',
            'items': [
              {'key': 'leads', 'group': 'getting_started', 'label': 'Leads'},
            ],
          },
        ],
        'items': [
          {'key': 'leads', 'group': 'getting_started', 'label': 'Leads'},
        ],
        'pins': <String>[],
        'quick_create': <Json>[],
        'settings_sections': [
          {
            'id': 'finance',
            'label': 'Finance',
            'entries': [
              {
                'id': 'billing',
                'key': 'billing',
                'label': 'Billing',
                'description':
                    'Manage billing settings, taxes, payment methods, and billing items.',
                'icon': 'banknotes',
                'path': '/admin/settings/billing',
              },
            ],
          },
        ],
      };
    }
    return <String, dynamic>{};
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    MobileParityState.instance.clearRuntimeCaches();
  });

  tearDown(() {
    InAppWebScreen.debugViewBuilder = null;
    AppLinkOpener.debugLauncher = null;
    CoreSettingsRepository.instance.clear();
  });

  testWidgets(
    'CoreSettingsMenuScreen follows Core hierarchy, filters entries, and opens Billing inside InAppWebScreen',
    (tester) async {
      final session = _CoreSettingsTestSession();
      final controller = _FakeWebController();
      String? createdInitialUrl;
      String? lastFinishedUrl;

      InAppWebScreen.debugViewBuilder =
          ({
            required initialUrl,
            required allowedHost,
            required authenticated,
            required onCreated,
            required onProgress,
            required onTitleChanged,
            required onPageStarted,
            required onPageFinished,
            required onError,
            required onSessionExpired,
            required onBlockedHost,
            required onOsScheme,
          }) {
            createdInitialUrl = initialUrl;
            onCreated(controller);
            if (lastFinishedUrl != initialUrl) {
              lastFinishedUrl = initialUrl;
              WidgetsBinding.instance.addPostFrameCallback((_) {
                onPageFinished(initialUrl);
              });
            }
            return const Center(child: Text('Embedded CRM WebView'));
          };

      await tester.pumpWidget(
        MaterialApp(home: CoreSettingsMenuScreen(session: session)),
      );
      await tester.pumpAndSettle();

      expect(find.text('Company'), findsOneWidget);
      expect(find.text('Finance'), findsOneWidget);
      expect(find.text('General'), findsOneWidget);
      expect(find.text('Locales'), findsOneWidget);
      expect(find.text('Billing'), findsOneWidget);
      expect(find.text('Desktop / Web Only'), findsNothing);

      await tester.enterText(find.byType(TextField).first, 'Billing');
      await tester.pumpAndSettle();
      expect(find.text('General'), findsNothing);
      expect(find.widgetWithText(ListTile, 'Billing'), findsOneWidget);

      await tester.tap(find.widgetWithText(ListTile, 'Billing'));
      await tester.pumpAndSettle();

      expect(session.issuedSsoTargets, contains('/admin/settings/billing'));
      expect(createdInitialUrl, contains('/flutter/webview/login?token=tok-1'));
      expect(find.text('Embedded CRM WebView'), findsOneWidget);
    },
  );

  testWidgets(
    'InAppWebScreen retries SSO once on session expiry, handles errors with Retry, and prompts on external host',
    (tester) async {
      final session = _CoreSettingsTestSession();
      final controller = _FakeWebController();
      void Function()? triggerExpired;
      void Function(String)? triggerError;
      void Function(String)? triggerBlocked;
      String? lastFinishedUrl;

      InAppWebScreen.debugViewBuilder =
          ({
            required initialUrl,
            required allowedHost,
            required authenticated,
            required onCreated,
            required onProgress,
            required onTitleChanged,
            required onPageStarted,
            required onPageFinished,
            required onError,
            required onSessionExpired,
            required onBlockedHost,
            required onOsScheme,
          }) {
            triggerExpired = onSessionExpired;
            triggerError = onError;
            triggerBlocked = onBlockedHost;
            onCreated(controller);
            if (lastFinishedUrl != initialUrl) {
              lastFinishedUrl = initialUrl;
              WidgetsBinding.instance.addPostFrameCallback((_) {
                onPageFinished(initialUrl);
              });
            }
            return Text('Web:$allowedHost');
          };

      await tester.pumpWidget(
        MaterialApp(
          home: InAppWebScreen(
            session: session,
            targetPathOrUrl: '/admin/settings/billing',
            title: 'Billing',
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(session.issuedSsoTargets.length, 1);

      // First session expiry silently re-issues once
      triggerExpired!();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(session.issuedSsoTargets.length, 2);
      expect(controller.loadedUrls.length, 1);

      // Second expiry shows error panel instead of looping
      triggerExpired!();
      await tester.pumpAndSettle();
      expect(find.text('Retry'), findsOneWidget);

      // Retry re-issues fresh SSO session
      await tester.tap(find.text('Retry'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(session.issuedSsoTargets.length, 3);

      // Simulated blocked third-party host shows confirmation dialog before opening secondary InAppWebScreen
      triggerBlocked!('https://docs.stripe.com/payments');
      await tester.pumpAndSettle();
      expect(find.text('Open external page?'), findsOneWidget);
      expect(find.textContaining('docs.stripe.com'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Open'));
      await tester.pumpAndSettle();
      expect(find.text('Web:docs.stripe.com'), findsOneWidget);

      // Simulated HTTP/web error renders Retry + Go back
      triggerError!('Timeout');
      await tester.pumpAndSettle();
      expect(find.text('Timeout'), findsOneWidget);
      expect(find.text('Go back'), findsOneWidget);
    },
  );

  testWidgets(
    'AppLinkOpener routes OS schemes safely and blocks non-HTTP schemes from OS launcher',
    (tester) async {
      final launched = <Uri>[];
      AppLinkOpener.debugLauncher = (uri, mode) async {
        launched.add(uri);
        return true;
      };

      late BuildContext capturedContext;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) {
                capturedContext = context;
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );

      final httpRejected = await AppLinkOpener.openOsScheme(
        capturedContext,
        Uri.parse('https://evil.example'),
      );
      expect(httpRejected, isFalse);
      expect(launched, isEmpty);

      final telAllowed = await AppLinkOpener.openOsScheme(
        capturedContext,
        Uri.parse('tel:+919999999999'),
      );
      expect(telAllowed, isTrue);
      expect(launched.single.scheme, 'tel');

      await AppLinkOpener.openMaps(capturedContext, 'Connaught Place, Delhi');
      expect(launched.last.host, 'www.google.com');
      expect(url_launcher.LaunchMode.externalApplication, isNotNull);
    },
  );

  testWidgets(
    'Extension route /ext/parity/settings/billing and wildcard routes resolve cleanly to InAppWebScreen',
    (tester) async {
      final session = _CoreSettingsTestSession();
      AppExtensionRegistry.instance.reset();
      registerMobileParityExtension();
      MobileParityState.instance.nav = await MobileParityClient(
        session,
      ).fetchNav();

      String? lastFinishedUrl;
      InAppWebScreen.debugViewBuilder =
          ({
            required initialUrl,
            required allowedHost,
            required authenticated,
            required onCreated,
            required onProgress,
            required onTitleChanged,
            required onPageStarted,
            required onPageFinished,
            required onError,
            required onSessionExpired,
            required onBlockedHost,
            required onOsScheme,
          }) {
            if (lastFinishedUrl != initialUrl) {
              lastFinishedUrl = initialUrl;
              WidgetsBinding.instance.addPostFrameCallback((_) {
                onPageFinished(initialUrl);
              });
            }
            return const Center(child: Text('Billing Web Screen Active'));
          };

      final router = GoRouter(
        initialLocation: '/ext/parity/settings/billing',
        routes: [
          ...buildExtensionWildcardRoutes(session),
          ...AppExtensionRegistry.instance.routes(
            session,
            (s, child) => MaterialPage<void>(key: s.pageKey, child: child),
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pumpAndSettle();

      expect(find.text('Could not open this page'), findsNothing);
      expect(find.text('Billing Web Screen Active'), findsOneWidget);
    },
  );

  testWidgets(
    'MoreScreen omits inline Core settings list without Desktop/Web Only placeholders and syncs CoreBillingDefaults',
    (tester) async {
      final session = _CoreSettingsTestSession();
      MobileParityState.instance.nav = await MobileParityClient(
        session,
      ).fetchNav();
      await CoreSettingsRepository.instance.refresh(session);
      expect(
        CoreSettingsRepository.instance.billingDefaults?.baseCurrency,
        'INR',
      );
      expect(
        CoreSettingsRepository.instance.billingDefaults?.taxes.first['name'],
        'GST 18%',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: ParityMoreScreen(session: session)),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Desktop / Web Only'), findsNothing);
      expect(find.text('All Settings'), findsNothing);
      expect(find.text('Billing'), findsNothing);
    },
  );

  testWidgets(
    'InAppFileViewerScreen renders PDF pages inside Flutter via platform channel with Print/Save/Share actions',
    (tester) async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(const MethodChannel('zoomcrm/documents'), (
            call,
          ) async {
            if (call.method == 'renderPdfInfo') {
              return {'pageCount': 2};
            }
            if (call.method == 'renderPdfPage') {
              // 1x1 transparent PNG
              return Uint8List.fromList([
                0x89,
                0x50,
                0x4E,
                0x47,
                0x0D,
                0x0A,
                0x1A,
                0x0A,
                0x00,
                0x00,
                0x00,
                0x0D,
                0x49,
                0x48,
                0x44,
                0x52,
                0x00,
                0x00,
                0x00,
                0x01,
                0x00,
                0x00,
                0x00,
                0x01,
                0x08,
                0x06,
                0x00,
                0x00,
                0x00,
                0x1F,
                0x15,
                0xC4,
                0x89,
                0x00,
                0x00,
                0x00,
                0x0A,
                0x49,
                0x44,
                0x41,
                0x54,
                0x78,
                0x9C,
                0x63,
                0x00,
                0x01,
                0x00,
                0x00,
                0x05,
                0x00,
                0x01,
                0x0D,
                0x0A,
                0x2D,
                0xB4,
                0x00,
                0x00,
                0x00,
                0x00,
                0x49,
                0x45,
                0x4E,
                0x44,
                0xAE,
                0x42,
                0x60,
                0x82,
              ]);
            }
            return true;
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
              const MethodChannel('zoomcrm/documents'),
              null,
            ),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: InAppFileViewerScreen(
            title: 'INV-0001.pdf',
            fileName: 'inv-0001.pdf',
            mimeType: 'application/pdf',
            bytes: Uint8List.fromList([1, 2, 3]),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Page 1 of 2'), findsOneWidget);
      expect(find.byTooltip('Print'), findsOneWidget);
      expect(find.byTooltip('Save'), findsOneWidget);
      expect(find.byTooltip('Share'), findsOneWidget);
    },
  );
}
