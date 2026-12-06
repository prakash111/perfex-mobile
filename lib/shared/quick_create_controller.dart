import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter/material.dart';

/// Lifecycle states of the single modal quick-create / modal sheet coordinator.
enum QuickCreateState { idle, opening, open, closing }

/// Single coordinator preventing double-taps, overlapping modal sheets,
/// mid-transition pushes, and stuck scrim barriers without ever popping
/// unrelated routes (such as full-screen create/edit wizards).
class QuickCreateController extends ChangeNotifier with WidgetsBindingObserver {
  QuickCreateController._() {
    WidgetsBinding.instance.addObserver(this);
  }

  /// Creates an isolated instance for widget/unit tests.
  QuickCreateController.forTest();

  static final QuickCreateController instance = QuickCreateController._();

  static const Duration stuckThreshold = Duration(milliseconds: 1500);

  QuickCreateState _state = QuickCreateState.idle;
  DateTime? _transitionStartedAt;
  Timer? _watchdog;
  NavigatorState? _activeNavigator;
  Route<dynamic>? _sheetRoute;
  bool _openingSheetActive = false;

  QuickCreateState get state => _state;
  bool get isBusy => _state != QuickCreateState.idle;
  bool get scrimActive =>
      _state == QuickCreateState.opening || _state == QuickCreateState.open;
  Route<dynamic>? get activeSheetRoute => _sheetRoute;

  /// Binds the exact [ModalRoute] belonging to the active sheet so recovery
  /// can remove only that sheet route and never touch a pushed wizard.
  void attachSheetRoute(Route<dynamic> route) {
    if (!_openingSheetActive || _state == QuickCreateState.idle) return;
    if (route is ModalBottomSheetRoute || route is PopupRoute) {
      _sheetRoute = route;
      _log('attachedSheetRoute', '${route.settings.name ?? route.runtimeType}');
    }
  }

  /// Clears a tracked sheet route and cancels transitional timers as soon as
  /// the sheet closes normally.
  void detachSheetRoute(Route<dynamic> route) {
    if (identical(_sheetRoute, route)) {
      _sheetRoute = null;
      _openingSheetActive = false;
      _watchdog?.cancel();
      _watchdog = null;
    }
  }

  void _log(String event, [String? detail]) {
    developer.log(
      detail == null ? event : '$event: $detail',
      name: 'perfex.quick_create',
    );
  }

  void _setState(QuickCreateState next, [String? reason]) {
    if (_state == next && reason == null) return;
    final prev = _state;
    _state = next;
    if (next == QuickCreateState.opening || next == QuickCreateState.closing) {
      _transitionStartedAt = DateTime.now();
      _armWatchdog();
    } else if (next == QuickCreateState.idle) {
      _transitionStartedAt = null;
      _activeNavigator = null;
      _sheetRoute = null;
      _openingSheetActive = false;
      _watchdog?.cancel();
      _watchdog = null;
    } else {
      // open: cancel transitional watchdog; sheet route owns its dismissal.
      _transitionStartedAt = DateTime.now();
      _watchdog?.cancel();
      _watchdog = null;
    }
    _log('${prev.name} -> ${next.name}', reason);
    notifyListeners();
  }

  void _armWatchdog() {
    _watchdog?.cancel();
    _watchdog = Timer(stuckThreshold, () {
      if (_state == QuickCreateState.opening ||
          _state == QuickCreateState.closing) {
        recoverStuck(reason: 'watchdog timeout after 1500ms');
      }
    });
  }

  /// Resets stuck state if a route transition or scrim hung > 1500ms or was
  /// interrupted on resume. Closes only the tracked sheet route (via
  /// [NavigatorState.removeRoute]), never popping any other route or wizard.
  void recoverStuck({String reason = 'manual recovery'}) {
    final nav = _activeNavigator;
    final sheetRoute = _sheetRoute;
    _log(
      'recoverStuck',
      'state=${_state.name}, hasRoute=${sheetRoute != null}, reason=$reason',
    );
    if (nav != null &&
        nav.mounted &&
        _openingSheetActive &&
        sheetRoute != null &&
        sheetRoute.isActive &&
        sheetRoute.navigator == nav) {
      try {
        nav.removeRoute(sheetRoute);
      } catch (_) {}
    }
    try {
      FocusManager.instance.primaryFocus?.unfocus();
    } catch (_) {}
    _setState(QuickCreateState.idle, reason);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (_state == QuickCreateState.opening ||
          _state == QuickCreateState.closing) {
        recoverStuck(reason: 'app resumed mid-transition');
      }
    }
  }

  /// Guards any modal bottom sheet from double-opening or leaving a stuck state.
  /// Always checks for stale (>1.5s) transitions and recovers before opening.
  Future<T?> runSheet<T>({
    required BuildContext context,
    required Future<T?> Function(NavigatorState rootNav) show,
    NavigatorState? rootNavigatorOverride,
    String debugLabel = 'sheet',
  }) async {
    if (_state == QuickCreateState.opening ||
        _state == QuickCreateState.closing) {
      final elapsed = _transitionStartedAt == null
          ? Duration.zero
          : DateTime.now().difference(_transitionStartedAt!);
      if (elapsed > stuckThreshold) {
        recoverStuck(
          reason: 'stale ${elapsed.inMilliseconds}ms before $debugLabel',
        );
      } else {
        _log('ignored duplicate open', '$debugLabel while ${_state.name}');
        return null;
      }
    } else if (_state == QuickCreateState.open) {
      _log('ignored duplicate open', '$debugLabel while sheet already open');
      return null;
    }

    final nav =
        rootNavigatorOverride ??
        Navigator.maybeOf(context, rootNavigator: true);
    if (nav == null || !nav.mounted) {
      _log('aborted open', '$debugLabel: no mounted root navigator');
      return null;
    }

    _activeNavigator = nav;
    _sheetRoute = null;
    _openingSheetActive = true;
    _setState(QuickCreateState.opening, debugLabel);

    try {
      try {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (_state == QuickCreateState.opening &&
              nav.mounted &&
              nav.canPop()) {
            _setState(QuickCreateState.open, '$debugLabel active');
          }
        });
      } catch (_) {}
      final result = await show(nav);
      _sheetRoute = null;
      _openingSheetActive = false;
      if (_state != QuickCreateState.idle) {
        _setState(QuickCreateState.closing, '$debugLabel popped');
      }
      await _waitForNextFrame();
      return result;
    } catch (e) {
      _log('sheet error', '$debugLabel: $e');
      rethrow;
    } finally {
      _sheetRoute = null;
      _openingSheetActive = false;
      if (_state != QuickCreateState.idle) {
        _setState(QuickCreateState.idle, '$debugLabel finished');
      }
    }
  }

  Future<void> _waitForNextFrame() {
    final completer = Completer<void>();
    try {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!completer.isCompleted) completer.complete();
      });
    } catch (_) {
      if (!completer.isCompleted) completer.complete();
    }
    return completer.future.timeout(
      const Duration(milliseconds: 50),
      onTimeout: () {},
    );
  }
}
