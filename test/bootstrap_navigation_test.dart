import 'package:flutter_test/flutter_test.dart';
import 'package:perfex_mobile/core/bootstrap_navigation.dart';

void main() {
  const deepLink = '/resources/contacts/42?tab=conversations';
  const paths = [
    '/',
    '/splash',
    '/auth',
    '/server',
    '/home',
    deepLink,
    '/forgot-password',
  ];
  String withNext(String path) =>
      Uri(path: path, queryParameters: {'next': deepLink}).toString();

  test('customer sessions enter the portal and never open staff routes', () {
    const state = (
      phase: BootstrapPhase.authenticated,
      splashAnimationDone: true,
      inventoryAvailable: false,
      pushPrompt: false,
    );
    for (final path in ['/auth', '/', '/invoices', '/more', deepLink]) {
      expect(
        bootstrapRedirect(Uri.parse(path), state, customer: true),
        '/customer',
      );
    }
    expect(
      bootstrapRedirect(Uri.parse('/customer'), state, customer: true),
      isNull,
    );
    expect(bootstrapRedirect(Uri.parse('/customer'), state), '/');
  });

  test('all startup phases and locations resolve to a fixed point', () {
    final expected = {
      BootstrapPhase.initializing: [
        '/splash',
        null,
        '/splash',
        '/splash',
        '/splash',
        withNext('/splash'),
        '/splash',
      ],
      BootstrapPhase.needsServer: [
        '/server',
        '/server',
        '/server',
        null,
        '/server',
        withNext('/server'),
        '/server',
      ],
      BootstrapPhase.unauthenticated: [
        '/auth',
        '/auth',
        null,
        '/auth',
        '/auth',
        withNext('/auth'),
        null,
      ],
      BootstrapPhase.authenticated: [null, '/', '/', '/', '/', null, '/'],
      BootstrapPhase.offlineError: [
        '/auth',
        '/auth',
        null,
        '/auth',
        '/auth',
        withNext('/auth'),
        '/auth',
      ],
    };
    for (final phase in BootstrapPhase.values) {
      for (final done in [false, true]) {
        final state = (
          phase: phase,
          splashAnimationDone: done,
          inventoryAvailable: false,
          pushPrompt: false,
        );
        for (var index = 0; index < paths.length; index++) {
          final location = Uri.parse(paths[index]);
          final first = bootstrapRedirect(location, state);
          final reason = '$phase, animation done: $done, $location';
          expect(
            first,
            (done
                ? expected[phase]!
                : expected[BootstrapPhase.initializing]!)[index],
            reason: reason,
          );
          if (first != null) {
            expect(
              bootstrapRedirect(Uri.parse(first), state),
              isNull,
              reason: reason,
            );
          }
        }
      }
    }
  });

  test(
    'a pending link survives server selection, sign-in and push consent',
    () {
      AppBootstrapState state(
        BootstrapPhase phase, {
        bool pushPrompt = false,
      }) => (
        phase: phase,
        splashAnimationDone: true,
        inventoryAvailable: false,
        pushPrompt: pushPrompt,
      );
      final splash = bootstrapRedirect(
        Uri.parse(deepLink),
        state(BootstrapPhase.initializing),
      )!;
      final server = bootstrapRedirect(
        Uri.parse(splash),
        state(BootstrapPhase.needsServer),
      )!;
      final auth = bootstrapRedirect(
        Uri.parse(server),
        state(BootstrapPhase.unauthenticated),
      )!;
      final push = bootstrapRedirect(
        Uri.parse(auth),
        state(BootstrapPhase.authenticated, pushPrompt: true),
      )!;
      expect(push, withNext('/push'));
      expect(
        bootstrapRedirect(Uri.parse(push), state(BootstrapPhase.authenticated)),
        deepLink,
      );
    },
  );

  test('external links and unavailable inventory use safe destinations', () {
    const state = (
      phase: BootstrapPhase.authenticated,
      splashAnimationDone: true,
      inventoryAvailable: false,
      pushPrompt: false,
    );
    for (final next in [
      'https://example.org',
      '//example.org',
      '/%5Cexample.org',
      '/auth',
    ]) {
      final location = Uri(path: '/splash', queryParameters: {'next': next});
      expect(bootstrapRedirect(location, state), '/');
    }
    expect(
      bootstrapRedirect(Uri.parse('/resources/inventory/1'), state),
      '/more',
    );
    expect(bootstrapRedirect(Uri.parse('/more'), state), isNull);
  });
}
