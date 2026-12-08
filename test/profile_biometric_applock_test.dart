import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:perfex_mobile/app/auth.dart';
import 'package:perfex_mobile/core/biometric_service.dart';
import 'package:perfex_mobile/core/session.dart';
import 'package:perfex_mobile/data/cache.dart';
import 'package:perfex_mobile/extensions/mobile_parity/profile_workspace_screen.dart';
import 'package:perfex_mobile/shared/app_lock_overlay.dart';

class _InMemorySecureStorage extends FlutterSecureStorage {
  final Map<String, String> store = {};

  @override
  Future<String?> read({
    required String key,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => store[key];

  @override
  Future<void> write({
    required String key,
    required String? value,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (value == null) {
      store.remove(key);
    } else {
      store[key] = value;
    }
  }

  @override
  Future<void> delete({
    required String key,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    store.remove(key);
  }
}

class _FakeCache implements DeviceCache {
  final Map<String, Object?> data = {};

  @override
  Future<void> clear() async => data.clear();

  @override
  Future<void> put(String key, Object? value) async => data[key] = value;

  @override
  Future<Object?> read(String key) async => data[key];
}

class _ProfileBioSession extends Session {
  _ProfileBioSession({
    required _InMemorySecureStorage storage,
    required super.biometricService,
    bool Function(String reason)? onBiometricPrompt,
  }) : _onPrompt = onBiometricPrompt,
       super(
         storage: storage,
         openCache: (_) async => _FakeCache(),
         authenticate: (reason) async =>
             onBiometricPrompt != null ? onBiometricPrompt(reason) : true,
       ) {
    server = 'https://crm.zoomnearby.com';
    stage = Stage.ready;
    brand = {'name': 'ZooM CRM'};
    bootstrap = {
      'staff': {'id': 1, 'name': 'Alex Admin', 'email': 'alex@zoomnearby.com'},
      'currency': 'USD',
      'date_format': 'd MMM yyyy',
      'time_format': 'H:i',
      'start_page': 'dashboard',
    };
  }

  final bool Function(String reason)? _onPrompt;
  final List<String> calls = [];
  String serverPassword = 'Password123!';
  String currentBioToken = '';
  int revokedCount = 0;

  @override
  Future<bool> biometricCheck(
    String reason, {
    bool biometricOnly = true,
  }) async => _onPrompt != null ? _onPrompt(reason) : true;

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
    calls.add('$method $path');
    if (path == 'mobile/profile' && method == 'GET') {
      return {
        'user': {
          'id': 1,
          'name': 'Alex Admin',
          'email': 'alex@zoomnearby.com',
          'locale': 'en',
          'timezone': 'Asia/Kolkata',
          'date_format': 'd MMM yyyy',
          'time_format': 'H:i',
          'start_page': 'dashboard',
          'email_signature': '<p>Best regards</p>',
          'appearance': {'theme_mode': 'dark', 'accent': ''},
        },
        'options': {
          'locales': [
            {'value': 'en', 'label': 'English'},
          ],
          'timezones': ['Asia/Kolkata', 'UTC'],
          'date_formats': ['d MMM yyyy', 'Y-m-d'],
          'time_formats': ['H:i', 'h:i A'],
          'start_pages': [
            {'id': 'dashboard', 'label': 'Dashboard'},
          ],
        },
      };
    }
    if (path == 'mobile/profile' && method == 'PATCH') {
      return {
        'user': {'id': 1, ...?data},
        'options': {
          'locales': [
            {'value': 'en', 'label': 'English'},
          ],
          'timezones': ['Asia/Kolkata', 'UTC'],
          'date_formats': ['d MMM yyyy', 'Y-m-d'],
          'time_formats': ['H:i', 'h:i A'],
          'start_pages': [
            {'id': 'dashboard', 'label': 'Dashboard'},
          ],
        },
      };
    }
    if (path == 'flutter/v1/auth/biometric/enrol' && method == 'POST') {
      if (data?['password'] != serverPassword) {
        throw DioException(
          requestOptions: RequestOptions(path: path),
          response: Response(
            requestOptions: RequestOptions(path: path),
            statusCode: 422,
            data: {'message': 'Current password is incorrect.'},
          ),
        );
      }
      currentBioToken = 'bio-token-v1';
      return {
        'device_record_id': 77,
        'biometric_token': currentBioToken,
        'expires_at': DateTime.now()
            .add(const Duration(days: 90))
            .toIso8601String(),
      };
    }
    if (path == 'flutter/v1/auth/biometric/login' && method == 'POST') {
      if (data?['biometric_token'] != currentBioToken) {
        throw DioException(
          requestOptions: RequestOptions(path: path),
          response: Response(
            requestOptions: RequestOptions(path: path),
            statusCode: 401,
            data: {'message': 'Invalid biometric token'},
          ),
        );
      }
      currentBioToken = 'bio-token-v2-rotated';
      return {
        'access_token': 'new-access-token',
        'refresh_token': 'new-refresh-token',
        'expires_in': 3600,
        'token_type': 'Bearer',
        'biometric_token': currentBioToken,
        'biometric_expires_at': DateTime.now()
            .add(const Duration(days: 90))
            .toIso8601String(),
      };
    }
    if (path == 'flutter/v1/auth/biometric/devices' && method == 'DELETE') {
      revokedCount++;
      currentBioToken = '';
      return {'revoked': true, 'count': 1};
    }
    if (path == 'flutter/v1/bootstrap') {
      return bootstrap;
    }
    if (path == 'mobile/core-settings/billing-defaults') {
      return {'enabled': false};
    }
    return <String, dynamic>{};
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'ProfilePreferencesScreen contains only personal settings, hides Workspace Settings, and manages dirty sticky Save footer',
    (tester) async {
      final storage = _InMemorySecureStorage();
      final bio = BiometricService(
        probeCapabilities: () async => const BiometricCapabilities(
          hardwareSupported: true,
          enrolledOnDevice: true,
          kind: BiometricKind.fingerprint,
        ),
        deviceInfoProvider: () async => {
          'device_id': 'pixel-1',
          'device_name': 'Pixel',
          'platform': 'android',
        },
      );
      final session = _ProfileBioSession(
        storage: storage,
        biometricService: bio,
      );

      await tester.pumpWidget(
        MaterialApp(home: ProfilePreferencesScreen(session: session)),
      );
      await tester.pumpAndSettle();

      // Personal headings present, NO Workspace/Billing/Deals Settings
      expect(find.text('Profile'), findsOneWidget);
      expect(find.text('Preferences'), findsOneWidget);
      expect(find.text('Workspace Settings'), findsNothing);
      expect(find.text('Billing Settings'), findsNothing);
      expect(find.text('Deals Settings'), findsNothing);

      final scrollable = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(
        find.text('Appearance'),
        200,
        scrollable: scrollable,
      );
      expect(find.text('Appearance'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Security'),
        200,
        scrollable: scrollable,
      );
      expect(find.text('Security'), findsOneWidget);
      expect(find.text('Fingerprint unlock'), findsOneWidget);
      expect(find.text('Require unlock'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Account'),
        200,
        scrollable: scrollable,
      );
      expect(find.text('Account'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.widgetWithText(TextField, 'Full Name'),
        -200,
        scrollable: scrollable,
      );

      // Save button is disabled until a field changes
      FilledButton saveBtn = tester.widget(
        find.widgetWithText(FilledButton, 'Save Preferences'),
      );
      expect(saveBtn.onPressed, isNull);

      await tester.enterText(
        find.widgetWithText(TextField, 'Full Name'),
        'Alex Updated',
      );
      await tester.pumpAndSettle();

      saveBtn = tester.widget(
        find.widgetWithText(FilledButton, 'Save Preferences'),
      );
      expect(saveBtn.onPressed, isNotNull);

      await tester.tap(find.widgetWithText(FilledButton, 'Save Preferences'));
      await tester.pumpAndSettle();

      expect(session.calls, contains('PATCH mobile/profile'));
    },
  );

  testWidgets(
    'Biometric enrolment, AuthScreen adaptive sign-in button, token rotation, 5-fail lockout & App Lock overlay',
    (tester) async {
      final storage = _InMemorySecureStorage();
      var allowBioPrompt = true;
      var bioKeyValid = true;
      final bio = BiometricService(
        probeCapabilities: () async => const BiometricCapabilities(
          hardwareSupported: true,
          enrolledOnDevice: true,
          kind: BiometricKind.face,
        ),
        deviceInfoProvider: () async => {
          'device_id': 'iphone-15',
          'device_name': 'iPhone 15',
          'platform': 'ios',
        },
        ensureKeyProvider: () async => true,
        verifyKeyProvider: () async => bioKeyValid,
      );
      final session = _ProfileBioSession(
        storage: storage,
        biometricService: bio,
        onBiometricPrompt: (_) => allowBioPrompt,
      );

      // Initially not enrolled -> AuthScreen hides biometric button and shows no misleading toast
      session.stage = Stage.login;
      await session.refreshBiometricState();
      await tester.pumpWidget(MaterialApp(home: AuthScreen(session)));
      await tester.pumpAndSettle();
      expect(find.textContaining('Use face unlock'), findsNothing);
      expect(find.text('Use fingerprint'), findsNothing);

      // Sign in & enrol biometric with current password
      session.stage = Stage.ready;
      await session.enableBiometricWithPassword(
        'Password123!',
        accountEmail: 'alex@zoomnearby.com',
      );
      await session.setAppLockTimeout(AppLockTimeout.immediately);
      expect(session.canUseBiometricSignIn, isTrue);

      // App Lock triggers on background -> resume and shows AppLockOverlay
      session.onAppBackgrounded();
      session.onAppResumed();
      expect(session.appLocked, isTrue);

      await tester.pumpWidget(
        MaterialApp(home: AppLockOverlay(session: session)),
      );
      await tester.pumpAndSettle();
      expect(find.text('Unlock workspace'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Unlock workspace'));
      await tester.pumpAndSettle();
      expect(session.appLocked, isFalse);

      // Logout keeps server biometric sign-in ready for quick re-entry
      await session.logout();
      expect(session.stage, Stage.login);
      await tester.pumpWidget(MaterialApp(home: AuthScreen(session)));
      await tester.pumpAndSettle();
      expect(
        find.text('Use face unlock (alex@zoomnearby.com)'),
        findsOneWidget,
      );

      // Successful biometric sign-in rotates server token
      await tester.tap(find.text('Use face unlock (alex@zoomnearby.com)'));
      await tester.pumpAndSettle();
      expect(session.stage, Stage.ready);
      expect(session.currentBioToken, 'bio-token-v2-rotated');

      // OS key invalidation forces password re-auth and clears stored key
      bioKeyValid = false;
      await expectLater(
        () => session.signInWithBiometrics(email: 'alex@zoomnearby.com'),
        throwsA(isA<FormatException>()),
      );
      expect(session.biometric, isFalse);

      // Re-enrol then hit 5-attempt lockout
      bioKeyValid = true;
      await session.enableBiometricWithPassword(
        'Password123!',
        accountEmail: 'alex@zoomnearby.com',
      );
      allowBioPrompt = false;
      for (var i = 0; i < BiometricService.maxFailedAttempts; i++) {
        await expectLater(
          () => session.signInWithBiometrics(email: 'alex@zoomnearby.com'),
          throwsA(isA<FormatException>()),
        );
      }
      expect(bio.isLockedOut(session.server, 'alex@zoomnearby.com'), isTrue);
    },
  );
}
