import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../shared/quick_create_controller.dart';
import '../i18n/app_strings.dart';

/// Records navigation transitions and unexpected non-user route removals
/// without logging PII or query payload contents.
class AppRouteDiagnosticsObserver extends NavigatorObserver {
  final Set<Route<dynamic>> _wizardRoutes = <Route<dynamic>>{};
  final ValueNotifier<int> activeWizardCount = ValueNotifier<int>(0);
  final List<String> events = <String>[];

  static bool isWizardRoute(Route<dynamic>? route) {
    final name = route?.settings.name ?? '';
    return name.startsWith('/wizard/');
  }

  bool get hasActiveWizard => _wizardRoutes.isNotEmpty;

  void _syncCount() {
    activeWizardCount.value = _wizardRoutes.length;
  }

  void _record(String message) {
    if (events.length >= 200) events.removeAt(0);
    events.add(message);
    developer.log(message, name: 'perfex.navigation');
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    QuickCreateController.instance.attachSheetRoute(route);
    if (isWizardRoute(route)) {
      _wizardRoutes.add(route);
      _syncCount();
    }
    _record(
      'push ${route.settings.name ?? route.runtimeType} (from ${previousRoute?.settings.name ?? previousRoute?.runtimeType ?? 'none'})',
    );
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    QuickCreateController.instance.detachSheetRoute(route);
    if (_wizardRoutes.remove(route)) {
      _syncCount();
    }
    _record(
      'pop ${route.settings.name ?? route.runtimeType} -> ${previousRoute?.settings.name ?? previousRoute?.runtimeType ?? 'none'}',
    );
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    QuickCreateController.instance.detachSheetRoute(route);
    final wasWizard = _wizardRoutes.remove(route);
    if (wasWizard) {
      _syncCount();
      _record(
        'UNEXPECTED_REMOVE ${route.settings.name ?? route.runtimeType}\n${StackTrace.current}',
      );
    } else {
      _record('remove ${route.settings.name ?? route.runtimeType}');
    }
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    final removedWizard = oldRoute != null && _wizardRoutes.remove(oldRoute);
    if (newRoute != null && isWizardRoute(newRoute)) {
      _wizardRoutes.add(newRoute);
    }
    if (removedWizard || isWizardRoute(newRoute)) {
      _syncCount();
    }
    _record(
      'replace ${oldRoute?.settings.name ?? oldRoute?.runtimeType} -> ${newRoute?.settings.name ?? newRoute?.runtimeType}',
    );
  }

  void logRedirect(Uri from, String? to, String reason) {
    if (to == null) return;
    _record('redirect ${from.path} -> $to ($reason)');
  }
}

final AppRouteDiagnosticsObserver appNavigationObserver =
    AppRouteDiagnosticsObserver();

/// Installs global Flutter, platform dispatcher, and release ErrorWidget capture.
void installGlobalErrorHandlers({
  void Function(Object error, StackTrace stack)? onCapturedError,
  GlobalKey<NavigatorState>? navigatorKey,
}) {
  final previousBuilder = ErrorWidget.builder;
  ErrorWidget.builder = (FlutterErrorDetails details) {
    developer.log(
      'Widget build error: ${details.exceptionAsString()}',
      name: 'perfex.ui_error',
      error: details.exception,
      stackTrace: details.stack,
      level: 1000,
    );
    onCapturedError?.call(
      details.exception,
      details.stack ?? StackTrace.current,
    );
    return BrandedErrorFallback(
      details: details,
      navigatorKey: navigatorKey,
      fallbackRaw: kDebugMode ? previousBuilder(details) : null,
    );
  };

  FlutterError.onError = (FlutterErrorDetails details) {
    developer.log(
      'FlutterError: ${details.exceptionAsString()}',
      name: 'perfex.flutter_error',
      error: details.exception,
      stackTrace: details.stack,
      level: 1000,
    );
    onCapturedError?.call(
      details.exception,
      details.stack ?? StackTrace.current,
    );
    FlutterError.presentError(details);
  };

  PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
    developer.log(
      'PlatformDispatcher uncaught error: $error',
      name: 'perfex.platform_error',
      error: error,
      stackTrace: stack,
      level: 1000,
    );
    onCapturedError?.call(error, stack);
    return true;
  };
}

/// Branded fallback shown instead of Flutter's default grey release ErrorWidget.
class BrandedErrorFallback extends StatelessWidget {
  const BrandedErrorFallback({
    required this.details,
    this.navigatorKey,
    this.fallbackRaw,
    super.key,
  });

  final FlutterErrorDetails details;
  final GlobalKey<NavigatorState>? navigatorKey;
  final Widget? fallbackRaw;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final canPopLocal = Navigator.maybeOf(context)?.canPop() ?? false;
    final canPopRoot = navigatorKey?.currentState?.canPop() ?? false;
    final showDiagnostics = kDebugMode || kProfileMode;
    final diagnosticText =
        '${details.exceptionAsString()}\n${details.stack ?? ''}'.trim();

    void goBack() {
      final rootNav = navigatorKey?.currentState;
      if (rootNav != null && rootNav.canPop()) {
        rootNav.pop();
        return;
      }
      final nav = Navigator.maybeOf(context);
      if (nav != null && nav.canPop()) {
        nav.pop();
      }
    }

    void goHome() {
      final router = GoRouter.maybeOf(context);
      if (router != null) {
        router.go('/');
      }
      final rootNav = navigatorKey?.currentState;
      if (rootNav != null) {
        rootNav.popUntil((route) => route.isFirst);
        return;
      }
      Navigator.maybeOf(context)?.popUntil((route) => route.isFirst);
    }

    return Material(
      color: colors.surface,
      child: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 380),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 12,
                children: [
                  Icon(
                    Icons.error_outline_rounded,
                    size: 40,
                    color: colors.error,
                  ),
                  Text(
                    tr('Something went wrong'),
                    textAlign: TextAlign.center,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(
                    tr(
                      'This view ran into an unexpected error. Your unsaved draft is preserved when possible.',
                    ),
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  if (showDiagnostics) ...[
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: colors.errorContainer.withValues(alpha: .35),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        details.exceptionAsString(),
                        maxLines: 4,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontFamily: 'monospace',
                          color: colors.onSurface,
                        ),
                      ),
                    ),
                    TextButton.icon(
                      onPressed: () {
                        unawaited(
                          Clipboard.setData(
                            ClipboardData(text: diagnosticText),
                          ),
                        );
                        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                          SnackBar(
                            content: Text(
                              tr('Diagnostics copied to clipboard.'),
                            ),
                          ),
                        );
                      },
                      icon: const Icon(Icons.copy_rounded, size: 16),
                      label: Text(tr('Copy diagnostics')),
                    ),
                  ],
                  if (canPopLocal || canPopRoot)
                    FilledButton(onPressed: goBack, child: Text(tr('Go back'))),
                  OutlinedButton(
                    onPressed: goHome,
                    child: Text(tr('Back to Home')),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Runs [body] inside a guarded zone forwarding uncaught async errors.
void runGuardedApp(
  FutureOr<void> Function() body, {
  GlobalKey<NavigatorState>? navigatorKey,
}) {
  installGlobalErrorHandlers(navigatorKey: navigatorKey);
  runZonedGuarded(
    () {
      WidgetsFlutterBinding.ensureInitialized();
      installGlobalErrorHandlers(navigatorKey: navigatorKey);
      body();
    },
    (Object error, StackTrace stack) {
      developer.log(
        'Zone uncaught error: $error',
        name: 'perfex.zone_error',
        error: error,
        stackTrace: stack,
        level: 1000,
      );
    },
  );
}
