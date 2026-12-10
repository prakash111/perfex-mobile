import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:perfex_mobile/app/auth.dart';
import 'package:perfex_mobile/app/register.dart';
import 'package:perfex_mobile/app/theme.dart';
import 'package:perfex_mobile/core/bootstrap_navigation.dart';
import 'package:perfex_mobile/core/module_visibility.dart';
import 'package:perfex_mobile/core/session.dart';
import 'package:perfex_mobile/shared/workspace_brand_mark.dart';

class _RegistrationSession extends Session {
  Json? submission;
  late Completer<Json> loginConfig;
  bool? customerAttempt;

  @override
  Future<bool> refreshLoginConfig({CancelToken? cancelToken}) async {
    final config = await loginConfig.future;
    brand = {...brand, 'auth': config};
    notifyNetwork();
    return true;
  }

  @override
  Future<void> login(
    String email,
    String password, {
    bool asCustomer = false,
    Future<void> Function()? onAccepted,
  }) async {
    customerAttempt = asCustomer;
  }

  @override
  Future<void> refreshMobileConfig() async {}

  @override
  Future<Json> registerContact(Json fields) async {
    submission = fields;
    return {'status': 'check_email', 'message': 'Check your inbox.'};
  }
}

Widget _host(Widget child) => MaterialApp(
  theme: appTheme(const Color(0xff8c7bff), Brightness.dark),
  builder: (context, page) => MediaQuery(
    data: MediaQuery.of(context).copyWith(disableAnimations: true),
    child: page!,
  ),
  home: child,
);

void main() {
  testWidgets('login waits for fresh settings and resets customer mode', (
    tester,
  ) async {
    final session = _RegistrationSession()
      ..stage = Stage.login
      ..brand = {
        'auth': {'customer_login_enabled': true, 'registration_enabled': true},
      }
      ..loginConfig = Completer<Json>();
    addTearDown(session.dispose);
    await tester.pumpWidget(
      _host(AuthScreen(session, openRegistration: () {})),
    );
    expect(find.text('Customer'), findsNothing);
    expect(find.text('Create an account'), findsNothing);

    session.loginConfig.complete({
      'customer_login_enabled': true,
      'registration_enabled': true,
    });
    await tester.pumpAndSettle();
    expect(find.text('Create an account'), findsOneWidget);
    await tester.tap(find.text('Customer'));
    await tester.pump();

    void resumeWith(Json config) {
      session.loginConfig = Completer<Json>()..complete(config);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    }

    resumeWith({'customer_login_enabled': false, 'registration_enabled': true});
    await tester.pumpAndSettle();
    expect(find.text('Customer'), findsNothing);
    expect(find.text('Create an account'), findsNothing);
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Email'),
      'p@example.test',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Password'),
      'fixture-password',
    );
    await tester.ensureVisible(find.text('Sign in'));
    await tester.tap(find.text('Sign in'));
    await tester.pumpAndSettle();
    expect(session.customerAttempt, isFalse);

    resumeWith({'customer_login_enabled': true, 'registration_enabled': false});
    await tester.pumpAndSettle();
    expect(find.text('Customer'), findsOneWidget);
    expect(find.text('Create an account'), findsNothing);

    resumeWith({'customer_login_enabled': true, 'registration_enabled': true});
    await tester.pumpAndSettle();
    expect(find.text('Create an account'), findsOneWidget);
  });

  testWidgets(
    'registration validates each step and preserves its API payload',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(480, 900);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final session = _RegistrationSession()
        ..brand = {
          'auth': {
            'registration_enabled': true,
            'customer_login_enabled': true,
            'require_privacy_policy': true,
            'register_as_company': true,
          },
        };
      addTearDown(session.dispose);
      await tester.pumpWidget(
        _host(RegistrationScreen(session: session, signIn: () {})),
      );

      Future<void> enter(String label, String text) =>
          tester.enterText(find.widgetWithText(TextFormField, label), text);
      Future<void> press(String label) async {
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
      }

      expect(find.text('Step 1 of 3 · Personal Info'), findsOneWidget);
      await press('Next');
      expect(find.text('Enter your first name.'), findsOneWidget);
      expect(find.text('Enter a valid email address.'), findsOneWidget);
      await enter('First name', 'Sam');
      await enter('Email', 'sam@example.test');
      await press('Next');

      expect(find.text('Step 2 of 3 · Location & Company'), findsOneWidget);
      await press('Address');
      final street = tester.getRect(find.byKey(const ValueKey('street')));
      final city = tester.getRect(find.byKey(const ValueKey('city')));
      final state = tester.getRect(find.byKey(const ValueKey('state')));
      final postal = tester.getRect(find.byKey(const ValueKey('postal_code')));
      expect(
        street.top - tester.getRect(find.text('Address')).bottom,
        greaterThan(12),
      );
      expect(city.top - street.bottom, 16);
      expect(state.top - city.bottom, 16);
      expect(postal.top - state.bottom, 16);
      await press('Address');
      await press('Register as a company');
      await press('Next');
      expect(find.text('Enter your company name.'), findsOneWidget);
      await enter('Company name', 'Example Company');
      await press('Back');
      expect(
        tester
            .widget<TextFormField>(find.byKey(const ValueKey('first_name')))
            .initialValue,
        'Sam',
      );
      await press('Next');
      expect(
        tester
            .widget<TextFormField>(find.byKey(const ValueKey('name')))
            .initialValue,
        'Example Company',
      );
      await press('Next');

      expect(find.text('Step 3 of 3 · Security & Terms'), findsOneWidget);
      await enter('Password', 'fixture-password');
      await enter('Confirm password', 'different-password');
      await press('Create account');
      expect(find.text('Enter the same password.'), findsOneWidget);
      expect(
        find.text('Accept the privacy policy to continue.'),
        findsOneWidget,
      );
      expect(session.submission, isNull);

      await enter('Confirm password', 'fixture-password');
      await tester.tap(find.byType(Checkbox));
      await tester.pump();
      await press('Create account');
      expect(session.submission, {
        'first_name': 'Sam',
        'email': 'sam@example.test',
        'name': 'Example Company',
        'password': 'fixture-password',
        'password_confirmation': 'fixture-password',
        'register_as_company': true,
        'accept_privacy_policy': true,
      });
      expect(find.text('Check your email'), findsOneWidget);
    },
  );

  test('mobile settings flag guards native settings and web shortcuts', () {
    final visibility = ModuleVisibility.fromSessionData(
      bootstrap: {'show_settings_menu': false},
    );
    const state = (
      phase: BootstrapPhase.authenticated,
      splashAnimationDone: true,
      inventoryAvailable: false,
      pushPrompt: false,
    );
    expect(visibility.settingsVisible, isFalse);
    for (final path in [
      '/settings',
      '/ext/parity/settings/billing',
      '/ext/parity/settings/deals/pipelines',
      '/admin/settings/locales',
      '/web?path=%2Fadmin%2Fsettings%2Fgeneral',
    ]) {
      expect(
        bootstrapRedirect(Uri.parse(path), state, visibility: visibility),
        '/unavailable',
      );
    }
  });

  testWidgets('no configured logo uses the workspace initial', (tester) async {
    final session = _RegistrationSession()
      ..brand = {'app_name': 'Acme', 'logo_url': null};
    addTearDown(session.dispose);
    await tester.pumpWidget(
      _host(Scaffold(body: WorkspaceBrandMark(session, size: 60))),
    );
    expect(find.text('A'), findsOneWidget);
    expect(find.text('Z'), findsNothing);
    session.server = 'https://example.test';
    session.brand = {
      'logo_light_url': '/light.png',
      'logo_dark_url': 'https://example.test/dark.png',
    };
    expect(
      session.logoFor(dark: false).toString(),
      'https://example.test/light.png',
    );
    expect(
      session.logoFor(dark: true).toString(),
      'https://example.test/dark.png',
    );
  });
}
