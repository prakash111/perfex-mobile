import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:perfex_mobile/app/splash.dart';
import 'package:perfex_mobile/core/bootstrap_navigation.dart';
import 'package:perfex_mobile/core/session.dart';
import 'package:perfex_mobile/data/cache.dart';
import 'package:perfex_mobile/data/repository.dart';
import 'package:perfex_mobile/main.dart';

const _host = 'https://workspace.example';
const _identity = {'app_name': 'Test workspace'};
const _staff = {'menu': <Object>[], 'features': <String, bool>{}};

class _Cache implements DeviceCache {
  final values = <String, Object?>{'bootstrap': _staff};
  @override
  Future<void> clear() async => values.clear();
  @override
  Future<void> put(String key, Object? data) async => values[key] = data;
  @override
  Future<Object?> read(String key) async => values[key];
}

void main() {
  Future<Session> launch(
    WidgetTester tester, {
    bool server = true,
    bool saved = false,
    bool expired = false,
    bool expiredLegacyToken = false,
    bool offline = false,
    bool unreachable = false,
    bool invalid = false,
    bool oldServer = false,
    int configStatus = 200,
    bool slowConfig = false,
    bool slowStorage = false,
    String? initialPath,
  }) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    if (initialPath != null) {
      tester.platformDispatcher.defaultRouteNameTestValue = initialPath;
      addTearDown(tester.platformDispatcher.clearDefaultRouteNameTestValue);
    }
    FlutterSecureStorage.setMockInitialValues({
      if (server) 'server': oldServer ? 'http://workspace.example' : _host,
      if (saved)
        'session': invalid
            ? '{bad'
            : jsonEncode({
                'server': _host,
                'cache_key': base64Encode(List.filled(32, 0)),
                'tokens': {
                  'access_token': expiredLegacyToken
                      ? 'header.eyJleHAiOjF9.signature'
                      : 'access',
                  'refresh_token': 'refresh',
                },
              }),
      if (saved) 'mobile_brand:$_host': jsonEncode(_identity),
    });
    final memory = _Cache();
    var cacheOpens = 0;
    final session = Session(
      openCache: (_) {
        if (slowStorage && cacheOpens++ == 0) {
          return Future.delayed(const Duration(seconds: 7), () => memory);
        }
        return Future.value(memory);
      },
    );
    session.dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (request, handler) {
          final path = request.uri.path;
          Response<Object?> reply(Object? data, [int status = 200]) =>
              Response(requestOptions: request, statusCode: status, data: data);
          void reject(int status) => handler.reject(
            DioException(
              requestOptions: request,
              response: reply({}, status),
              type: DioExceptionType.badResponse,
            ),
          );
          void disconnected() => handler.reject(
            DioException(
              requestOptions: request,
              type: DioExceptionType.connectionError,
            ),
          );
          if (unreachable || offline) {
            disconnected();
          } else if (path.endsWith('/mobile/config')) {
            if (slowConfig) {
              Future<void>.delayed(const Duration(seconds: 2), () {
                handler.resolve(reply(_identity));
              });
            } else if (configStatus == 404) {
              reject(404);
            } else {
              handler.resolve(reply(_identity));
            }
          } else if (path.endsWith('/bootstrap/public')) {
            reject(404);
          } else if (path.endsWith('/bootstrap') && expired ||
              path.endsWith('/auth/refresh')) {
            reject(401);
          } else if (path.endsWith('/bootstrap')) {
            handler.resolve(reply(_staff));
          } else if (path.endsWith('/auth/login')) {
            handler.resolve(
              reply({
                'access_token': 'new access',
                'refresh_token': 'new refresh',
              }),
            );
          } else {
            handler.resolve(reply({'data': <Object>[]}));
          }
        },
      ),
    );
    addTearDown(session.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [mobileSessionProvider.overrideWithValue(session)],
        child: const MobileApp(),
      ),
    );
    return session;
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(tester.takeException(), isNull);
  }

  String location(WidgetTester tester) {
    final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
    final router = app.routerConfig! as GoRouter;
    return router.routeInformationProvider.value.uri.path;
  }

  testWidgets('cold start mounts the splash and opens server setup', (
    tester,
  ) async {
    await launch(tester, server: false);
    expect(find.byType(StartupSplash), findsOneWidget);
    await settle(tester);
    expect(location(tester), '/server');
    expect(find.text('Connect your CRM'), findsOneWidget);
  });

  testWidgets('cold start restores a saved session and opens Home', (
    tester,
  ) async {
    await launch(tester, saved: true);
    await settle(tester);
    expect(location(tester), '/');
  });

  testWidgets('cold-start notification route survives bootstrap', (
    tester,
  ) async {
    await launch(tester, saved: true, initialPath: '/resources/contacts/42');
    await settle(tester);
    expect(location(tester), '/resources/contacts/42');
  });

  testWidgets('expired or rejected credentials return to sign-in', (
    tester,
  ) async {
    final session = await launch(tester, saved: true, expired: true);
    await settle(tester);
    expect(location(tester), '/auth');
    expect(await session.vault.read(key: 'session'), isNull);
  });

  testWidgets('offline startup uses the saved session cache', (tester) async {
    final session = await launch(tester, saved: true, offline: true);
    await settle(tester);
    expect(location(tester), '/');
    expect(session.offline, isTrue);
  });

  testWidgets('offline restore rejects an expired legacy token', (
    tester,
  ) async {
    final session = await launch(
      tester,
      saved: true,
      offline: true,
      expiredLegacyToken: true,
    );
    await settle(tester);
    expect(location(tester), '/auth');
    expect(await session.vault.read(key: 'session'), isNull);
  });

  testWidgets('an unreachable first workspace opens server setup', (
    tester,
  ) async {
    await launch(tester, unreachable: true);
    await settle(tester);
    expect(location(tester), '/server');
  });

  testWidgets('malformed persisted credentials are discarded', (tester) async {
    final session = await launch(tester, saved: true, invalid: true);
    await settle(tester);
    expect(location(tester), '/auth');
    expect(await session.vault.read(key: 'session'), isNull);
  });

  testWidgets('invalid legacy server is cleared and setup opens', (
    tester,
  ) async {
    final session = await launch(tester, saved: true, oldServer: true);
    await settle(tester);
    expect(location(tester), '/server');
    expect(await session.vault.read(key: 'server'), isNull);
  });

  testWidgets('config 404 is non-fatal', (tester) async {
    await launch(tester, configStatus: 404);
    await settle(tester);
    expect(location(tester), '/auth');
  });

  testWidgets('slow config releases startup and refreshes in the background', (
    tester,
  ) async {
    final session = await launch(tester, slowConfig: true);
    await tester.pump(const Duration(milliseconds: 1510));
    await settle(tester);
    expect(location(tester), '/auth');
    expect(session.name, 'Test workspace');
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('six-second recovery ends initialization and Retry works', (
    tester,
  ) async {
    final session = await launch(tester, saved: true, slowStorage: true);
    await tester.pump(const Duration(seconds: 6));
    await tester.pump();
    expect(location(tester), '/splash');
    expect(session.navigation.value.phase, BootstrapPhase.offlineError);
    expect(find.text('Still connecting…'), findsOneWidget);
    await tester.ensureVisible(find.text('Retry'));
    await tester.tap(find.text('Retry'));
    await settle(tester);
    expect(location(tester), '/');
  });

  testWidgets('back during splash and sign-in introduces no redirect cycle', (
    tester,
  ) async {
    await launch(tester, slowConfig: true);
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(location(tester), '/splash');
    await tester.pump(const Duration(seconds: 2));
    await settle(tester);
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(location(tester), '/auth');
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('logout then sign-in goes through the same router guard', (
    tester,
  ) async {
    final session = await launch(tester, saved: true);
    await settle(tester);
    await tester.runAsync(session.logout);
    await settle(tester);
    expect(location(tester), '/auth');
    await tester.runAsync(
      () => session.login('staff@example.test', 'test-only-password'),
    );
    await settle(tester);
    expect(location(tester), '/');
  });
}
