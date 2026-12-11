import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';

import 'session.dart';
import '../i18n/app_strings.dart';

enum AppLockTimeout {
  off(key: 'off', label: 'Off', duration: null),
  immediately(
    key: 'immediately',
    label: 'Immediately',
    duration: Duration.zero,
  ),
  oneMinute(
    key: '1m',
    label: 'After 1 min',
    duration: Duration(minutes: 1),
  ),
  fiveMinutes(
    key: '5m',
    label: 'After 5 min',
    duration: Duration(minutes: 5),
  ),
  fifteenMinutes(
    key: '15m',
    label: 'After 15 min',
    duration: Duration(minutes: 15),
  );

  const AppLockTimeout({
    required this.key,
    required String label,
    required this.duration,
  }) : _label = label;

  final String key;
  final String _label;
  String get label => tr(_label);
  final Duration? duration;

  static AppLockTimeout fromKey(String? raw) =>
      values.firstWhere((v) => v.key == raw, orElse: () => AppLockTimeout.off);
}

enum BiometricKind {
  fingerprint,
  face,
  biometric;

  String get featureLabel => switch (this) {
    BiometricKind.fingerprint => tr('Fingerprint unlock'),
    BiometricKind.face => tr('Face unlock'),
    BiometricKind.biometric => tr('Biometric unlock'),
  };

  String get signInButtonLabel => switch (this) {
    BiometricKind.fingerprint => tr('Use fingerprint'),
    BiometricKind.face => tr('Use face unlock'),
    BiometricKind.biometric => tr('Use biometric unlock'),
  };

  IconData get icon => switch (this) {
    BiometricKind.face => Icons.face_unlock_outlined,
    _ => Icons.fingerprint,
  };
}

class BiometricCapabilities {
  const BiometricCapabilities({
    required this.hardwareSupported,
    required this.enrolledOnDevice,
    required this.kind,
  });

  final bool hardwareSupported;
  final bool enrolledOnDevice;
  final BiometricKind kind;

  bool get ready => hardwareSupported && enrolledOnDevice;
}

class BiometricNotEnrolledException implements Exception {
  const BiometricNotEnrolledException();
}

const MethodChannel _securityChannel = MethodChannel('zoomcrm/security');

class BiometricService {
  BiometricService({
    LocalAuthentication? localAuth,
    Future<BiometricCapabilities> Function()? probeCapabilities,
    Future<Map<String, String>> Function()? deviceInfoProvider,
    Future<bool> Function()? ensureKeyProvider,
    Future<bool> Function()? verifyKeyProvider,
    Future<void> Function()? clearKeyProvider,
  }) : _localAuth = localAuth ?? LocalAuthentication(),
       _probeCapabilities = probeCapabilities,
       _deviceInfoProvider = deviceInfoProvider,
       _ensureKeyProvider = ensureKeyProvider,
       _verifyKeyProvider = verifyKeyProvider,
       _clearKeyProvider = clearKeyProvider;

  static const int maxFailedAttempts = 5;

  final LocalAuthentication _localAuth;
  final Future<BiometricCapabilities> Function()? _probeCapabilities;
  final Future<Map<String, String>> Function()? _deviceInfoProvider;
  final Future<bool> Function()? _ensureKeyProvider;
  final Future<bool> Function()? _verifyKeyProvider;
  final Future<void> Function()? _clearKeyProvider;

  final Map<String, int> _failedAttempts = {};

  static String _enrolmentKey(String server, String email) {
    final normalized = '${server.trim()}|${email.trim().toLowerCase()}';
    return 'biometric_enrol_${base64Url.encode(utf8.encode(normalized))}';
  }

  static String _lastAccountKey(String server) =>
      'biometric_last_${base64Url.encode(utf8.encode(server.trim()))}';

  static String _appLockKey(String server) =>
      'app_lock_timeout_${base64Url.encode(utf8.encode(server.trim()))}';

  static String _attemptBucket(String server, String? email) =>
      '${server.trim()}|${(email ?? '').trim().toLowerCase()}';

  bool get _isHeadlessWidgetTest =>
      WidgetsBinding.instance.runtimeType.toString().contains('Test');

  int failedCount(String server, String? email) =>
      _failedAttempts[_attemptBucket(server, email)] ?? 0;

  bool isLockedOut(String server, String? email) =>
      failedCount(server, email) >= maxFailedAttempts;

  void resetFailures(String server, String? email) {
    _failedAttempts.remove(_attemptBucket(server, email));
  }

  Future<BiometricCapabilities> detectCapabilities() async {
    if (_probeCapabilities != null) return _probeCapabilities();
    if (_isHeadlessWidgetTest) {
      return const BiometricCapabilities(
        hardwareSupported: false,
        enrolledOnDevice: false,
        kind: BiometricKind.biometric,
      );
    }
    try {
      final supported = await _localAuth.isDeviceSupported().timeout(
        const Duration(seconds: 2),
        onTimeout: () => false,
      );
      final canCheck = await _localAuth.canCheckBiometrics.timeout(
        const Duration(seconds: 2),
        onTimeout: () => false,
      );
      final available = supported
          ? await _localAuth.getAvailableBiometrics().timeout(
              const Duration(seconds: 2),
              onTimeout: () => const <BiometricType>[],
            )
          : const <BiometricType>[];
      final hasFace = available.contains(BiometricType.face);
      final hasFingerprint =
          available.contains(BiometricType.fingerprint) ||
          available.contains(BiometricType.strong);
      final kind = hasFace && !hasFingerprint
          ? BiometricKind.face
          : hasFingerprint
          ? BiometricKind.fingerprint
          : BiometricKind.biometric;
      return BiometricCapabilities(
        hardwareSupported: supported && canCheck,
        enrolledOnDevice: available.isNotEmpty,
        kind: kind,
      );
    } on MissingPluginException {
      return const BiometricCapabilities(
        hardwareSupported: false,
        enrolledOnDevice: false,
        kind: BiometricKind.biometric,
      );
    } catch (_) {
      return const BiometricCapabilities(
        hardwareSupported: false,
        enrolledOnDevice: false,
        kind: BiometricKind.biometric,
      );
    }
  }

  Future<Map<String, String>> deviceInfo() async {
    if (_deviceInfoProvider != null) return _deviceInfoProvider();
    if (!_isHeadlessWidgetTest) {
      try {
        final info = await _securityChannel
            .invokeMapMethod<String, dynamic>('deviceInfo')
            .timeout(const Duration(seconds: 2));
        if (info != null && (info['device_id']?.toString() ?? '').isNotEmpty) {
          return {
            'device_id': info['device_id'].toString(),
            'device_name': info['device_name']?.toString() ?? 'Mobile Device',
            'platform':
                info['platform']?.toString() ?? defaultTargetPlatform.name,
          };
        }
      } catch (_) {}
    }
    return {
      'device_id': 'device-${defaultTargetPlatform.name}',
      'device_name': defaultTargetPlatform.name,
      'platform': defaultTargetPlatform.name,
    };
  }

  Future<bool> _ensureKeyValid() async {
    if (_ensureKeyProvider != null) return _ensureKeyProvider();
    if (_isHeadlessWidgetTest) return true;
    try {
      return await _securityChannel.invokeMethod<bool>('ensureBiometricKey') ??
          true;
    } catch (_) {
      return true;
    }
  }

  Future<bool> _verifyKeyValid() async {
    if (_verifyKeyProvider != null) return _verifyKeyProvider();
    if (_isHeadlessWidgetTest) return true;
    try {
      return await _securityChannel.invokeMethod<bool>(
            'verifyBiometricKeyValid',
          ) ??
          true;
    } catch (_) {
      return true;
    }
  }

  Future<void> _clearKey() async {
    if (_clearKeyProvider != null) {
      await _clearKeyProvider();
      return;
    }
    if (_isHeadlessWidgetTest) return;
    try {
      await _securityChannel.invokeMethod<bool>('clearBiometricKey');
    } catch (_) {}
  }

  Future<bool> openDeviceSecuritySettings() async {
    if (_isHeadlessWidgetTest) return false;
    try {
      return await _securityChannel.invokeMethod<bool>(
            'openSecuritySettings',
          ) ??
          false;
    } catch (_) {
      return false;
    }
  }

  Future<void> setPrivacyScreen(bool enabled) async {
    if (_isHeadlessWidgetTest) return;
    try {
      await _securityChannel.invokeMethod<bool>('setPrivacyScreen', {
        'enabled': enabled,
      });
    } catch (_) {}
  }

  Future<void> clearWebViewCookies() async {
    if (_isHeadlessWidgetTest) return;
    try {
      await _securityChannel.invokeMethod<bool>('clearWebViewCookies');
    } catch (_) {}
  }

  Future<AppLockTimeout> readAppLockTimeout(
    FlutterSecureStorage vault,
    String server,
  ) async {
    if (server.trim().isEmpty) return AppLockTimeout.off;
    try {
      final raw = await vault
          .read(key: _appLockKey(server))
          .timeout(const Duration(seconds: 2), onTimeout: () => null);
      return AppLockTimeout.fromKey(raw);
    } catch (_) {
      return AppLockTimeout.off;
    }
  }

  Future<void> saveAppLockTimeout(
    FlutterSecureStorage vault,
    String server,
    AppLockTimeout timeout,
  ) async {
    if (server.trim().isEmpty) return;
    await vault.write(key: _appLockKey(server), value: timeout.key);
  }

  Future<String?> lastEnrolledEmail(
    FlutterSecureStorage vault,
    String server,
  ) async {
    if (server.trim().isEmpty) return null;
    try {
      final email = await vault.read(key: _lastAccountKey(server));
      if (email == null || email.trim().isEmpty) return null;
      final stored = await _readStoredEnrolment(vault, server, email);
      return stored == null ? null : email.trim();
    } catch (_) {
      return null;
    }
  }

  Future<bool> hasStoredEnrolment(
    FlutterSecureStorage vault,
    String server,
    String? email,
  ) async {
    if (server.trim().isEmpty) return false;
    final target = (email != null && email.trim().isNotEmpty)
        ? email.trim()
        : await lastEnrolledEmail(vault, server);
    if (target == null || target.isEmpty) return false;
    final stored = await _readStoredEnrolment(vault, server, target);
    return stored != null;
  }

  Future<Map<String, dynamic>?> _readStoredEnrolment(
    FlutterSecureStorage vault,
    String server,
    String email,
  ) async {
    try {
      final raw = await vault.read(key: _enrolmentKey(server, email));
      if (raw == null || raw.isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final map = Map<String, dynamic>.from(decoded);
      final token = map['token']?.toString() ?? '';
      final deviceId = map['device_id']?.toString() ?? '';
      if (token.isEmpty || deviceId.isEmpty) return null;
      final expiresRaw = map['expires_at']?.toString();
      if (expiresRaw != null) {
        final exp = DateTime.tryParse(expiresRaw);
        if (exp != null && DateTime.now().isAfter(exp)) {
          await clearLocalEnrolment(vault, server, email);
          return null;
        }
      }
      return map;
    } catch (_) {
      return null;
    }
  }

  Future<void> clearLocalEnrolment(
    FlutterSecureStorage vault,
    String server,
    String? email,
  ) async {
    if (server.trim().isEmpty) return;
    final target = (email != null && email.trim().isNotEmpty)
        ? email.trim()
        : await lastEnrolledEmail(vault, server);
    if (target != null && target.isNotEmpty) {
      await vault.delete(key: _enrolmentKey(server, target));
    }
    final last = await vault.read(key: _lastAccountKey(server));
    if (target == null ||
        (last != null && last.toLowerCase() == target.toLowerCase())) {
      await vault.delete(key: _lastAccountKey(server));
    }
    await _clearKey();
  }

  /// Authenticates locally via device biometrics and enrols a device-bound
  /// rotating server token after verifying [password] via Core auth.
  Future<void> enrol(
    Session session, {
    required String password,
    required String accountEmail,
  }) async {
    final caps = await detectCapabilities();
    if (!caps.hardwareSupported) {
      throw FormatException(
        tr('This device does not support biometric hardware.'),
      );
    }
    if (!caps.enrolledOnDevice) {
      throw const BiometricNotEnrolledException();
    }
    final approved = await session.biometricCheck(
      'Confirm ${caps.kind.featureLabel.toLowerCase()} for ${session.name}',
    );
    if (!approved) {
      throw FormatException(tr('Biometric confirmation cancelled.'));
    }

    await _ensureKeyValid();
    final info = await deviceInfo();
    final response = await session.call(
      'flutter/v1/auth/biometric/enrol',
      method: 'POST',
      data: {
        'password': password,
        'device_id': info['device_id'],
        'device_name': info['device_name'],
        'platform': info['platform'],
      },
    );
    if (response is! Map ||
        (response['biometric_token'] ?? '').toString().isEmpty) {
      throw FormatException(tr('Could not register biometric device.'));
    }
    final cleanEmail = accountEmail.trim().toLowerCase();
    await session.vault.write(
      key: _enrolmentKey(session.server, cleanEmail),
      value: jsonEncode({
        'token': response['biometric_token'].toString(),
        'device_id': info['device_id'],
        'email': cleanEmail,
        'server': session.server,
        'expires_at': response['expires_at']?.toString(),
      }),
    );
    await session.vault.write(
      key: _lastAccountKey(session.server),
      value: cleanEmail,
    );
    resetFailures(session.server, cleanEmail);
    session.setBiometricState(enabled: true);
  }

  /// Signs into [session] using stored biometric credentials and rotates the
  /// server-issued biometric token cleanly on every use.
  Future<void> signInWithBiometrics(
    Session session, {
    String? accountEmail,
  }) async {
    final targetEmail = (accountEmail != null && accountEmail.trim().isNotEmpty)
        ? accountEmail.trim().toLowerCase()
        : (await lastEnrolledEmail(session.vault, session.server)) ?? '';

    if (targetEmail.isEmpty) {
      throw FormatException(
        tr('Biometric unlock is not set up for this account on this server.'),
      );
    }
    if (isLockedOut(session.server, targetEmail)) {
      throw FormatException(
        tr('Too many biometric attempts. Sign in with your password.'),
      );
    }

    final stored = await _readStoredEnrolment(
      session.vault,
      session.server,
      targetEmail,
    );
    if (stored == null) {
      throw FormatException(
        tr('Biometric unlock is not set up for this account on this server.'),
      );
    }

    final validKey = await _verifyKeyValid();
    if (!validKey) {
      await clearLocalEnrolment(session.vault, session.server, targetEmail);
      session.setBiometricState(enabled: false);
      throw FormatException(
        tr(
          'Device biometrics changed. Sign in with your password to re-enable biometric unlock.',
        ),
      );
    }

    final approved = await session.biometricCheck('Sign in to ${session.name}');
    if (!approved) {
      final bucket = _attemptBucket(session.server, targetEmail);
      final nextCount = (_failedAttempts[bucket] ?? 0) + 1;
      _failedAttempts[bucket] = nextCount;
      if (nextCount >= maxFailedAttempts) {
        throw FormatException(
          tr('Too many failed attempts. Please sign in with your password.'),
        );
      }
      throw FormatException(tr('Biometric verification did not match.'));
    }

    try {
      final res = await session.call(
        'flutter/v1/auth/biometric/login',
        method: 'POST',
        auth: false,
        data: {
          'biometric_token': stored['token'],
          'device_id': stored['device_id'],
          'email': targetEmail,
        },
      );
      if (res is! Map) {
        throw FormatException(tr('Biometric sign-in failed.'));
      }
      final map = Map<String, dynamic>.from(res);
      final nextToken = map.remove('biometric_token')?.toString() ?? '';
      final nextExpiry = map.remove('biometric_expires_at')?.toString();
      if (nextToken.isNotEmpty) {
        await session.vault.write(
          key: _enrolmentKey(session.server, targetEmail),
          value: jsonEncode({
            'token': nextToken,
            'device_id': stored['device_id'],
            'email': targetEmail,
            'server': session.server,
            'expires_at': nextExpiry,
          }),
        );
      }
      resetFailures(session.server, targetEmail);
      session.setBiometricState(enabled: true);
      await session.acceptExternalTokens(map);
    } on DioException catch (e) {
      final code = e.response?.statusCode;
      if (code == 401 || code == 403 || code == 429) {
        await clearLocalEnrolment(session.vault, session.server, targetEmail);
        session.setBiometricState(enabled: false);
        throw FormatException(
          tr(
            'Biometric session expired or revoked. Sign in with your password.',
          ),
        );
      }
      rethrow;
    }
  }

  Future<void> disableCurrentDevice(
    Session session, {
    String? accountEmail,
  }) async {
    final info = await deviceInfo();
    final currentDeviceId = info['device_id'];
    try {
      final res = await session.call('flutter/v1/auth/biometric/devices');
      if (res is Map && res['devices'] is List) {
        for (final item in res['devices'] as List) {
          if (item is Map &&
              item['device_id']?.toString() == currentDeviceId &&
              item['id'] != null) {
            await session.call(
              'flutter/v1/auth/biometric/devices/${item['id']}',
              method: 'DELETE',
            );
          }
        }
      }
    } catch (_) {}
    await clearLocalEnrolment(session.vault, session.server, accountEmail);
    session.setBiometricState(enabled: false);
  }

  Future<void> revokeAllDevices(Session session, {String? accountEmail}) async {
    await session.call('flutter/v1/auth/biometric/devices', method: 'DELETE');
    await clearLocalEnrolment(session.vault, session.server, accountEmail);
    session.setBiometricState(enabled: false);
  }
}
