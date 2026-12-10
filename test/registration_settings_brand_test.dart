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
  testWidgets('login shows registration only when the CRM enables it', (
    tester,
  ) async {
    final session = _RegistrationSession()..stage = Stage.login;
    addTearDown(session.dispose);
    await tester.pumpWidget(
      _host(AuthScreen(session, openRegistration: () {})),
    );
    expect(find.text('Create an account'), findsNothing);
    session.brand = {
      'auth': {'registration_enabled': true},
    };
    session.notifyNetwork();
    await tester.pump();
    expect(find.text('Create an account'), findsOneWidget);
    session.brand = {
      'auth': {'registration_enabled': false},
    };
    session.notifyNetwork();
    await tester.pump();
    expect(find.text('Create an account'), findsNothing);
  });

  testWidgets('registration opens the verification confirmation', (
    tester,
  ) async {
    final session = _RegistrationSession()
      ..brand = {
        'auth': {'registration_enabled': true, 'require_privacy_policy': true},
      };
    addTearDown(session.dispose);
    await tester.pumpWidget(
      _host(RegistrationScreen(session: session, signIn: () {})),
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'First name'),
      'Sam',
    );
    final form = find.byType(Scrollable).first;
    final privacy = find.text('I accept the privacy policy.');
    await tester.scrollUntilVisible(privacy, 150, scrollable: form);
    await tester.tap(privacy);
    final create = find.widgetWithText(FilledButton, 'Create account');
    await tester.scrollUntilVisible(create, 100, scrollable: form);
    await tester.tap(create);
    await tester.pumpAndSettle();
    expect(session.submission?['first_name'], 'Sam');
    expect(session.submission?['accept_privacy_policy'], true);
    expect(find.text('Check your email'), findsOneWidget);
  });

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
