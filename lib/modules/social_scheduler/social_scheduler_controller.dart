import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/extension_registry.dart';
import '../../core/session.dart';
import 'social_scheduler_manifest.dart';

class SocialSchedulerController extends ChangeNotifier {
  SocialSchedulerController._();

  static final SocialSchedulerController instance =
      SocialSchedulerController._();

  Session? _attachedSession;
  String _sessionKey = '';
  Future<void>? _pendingManifestSync;

  SocialSchedulerManifest _manifest = const SocialSchedulerManifest(
    visible: false,
  );
  bool _manifestLoaded = false;
  bool _manifestLoading = false;
  String? _manifestError;

  List<Map<String, dynamic>> _posts = const [];
  bool _postsLoading = false;
  String? _postsError;
  String _statusFilter = 'all';

  List<Map<String, dynamic>> _accounts = const [];
  bool _accountsLoading = false;

  List<Map<String, dynamic>> _approvals = const [];
  bool _approvalsLoading = false;

  Map<String, dynamic> _analyticsSummary = const {};
  List<Map<String, dynamic>> _analyticsPlatforms = const [];
  bool _analyticsLoading = false;

  SocialSchedulerManifest get manifest => _manifest;
  bool get manifestLoaded => _manifestLoaded;
  bool get manifestLoading => _manifestLoading;
  String? get manifestError => _manifestError;

  List<Map<String, dynamic>> get posts => _posts;
  bool get postsLoading => _postsLoading;
  String? get postsError => _postsError;
  String get statusFilter => _statusFilter;

  List<Map<String, dynamic>> get accounts => _accounts;
  bool get accountsLoading => _accountsLoading;

  List<Map<String, dynamic>> get approvals => _approvals;
  bool get approvalsLoading => _approvalsLoading;

  Map<String, dynamic> get analyticsSummary => _analyticsSummary;
  List<Map<String, dynamic>> get analyticsPlatforms => _analyticsPlatforms;
  bool get analyticsLoading => _analyticsLoading;

  String _computeSessionKey(Session session) {
    final staff = session.bootstrap['staff'];
    final userId = staff is Map ? (staff['id']?.toString() ?? '') : '';
    return '${session.server}|${session.epoch}|$userId';
  }

  void _attachSession(Session session) {
    if (!identical(_attachedSession, session)) {
      final hadPrevious = _attachedSession != null;
      _attachedSession?.removeListener(_onSessionChanged);
      _attachedSession = session;
      session.addListener(_onSessionChanged);
      if (hadPrevious) {
        reset();
      }
    }
    final nextKey = _computeSessionKey(session);
    final loggedOut =
        session.stage == Stage.login || session.stage == Stage.connect;
    if ((_sessionKey.isNotEmpty && nextKey != _sessionKey) || loggedOut) {
      reset();
    }
    if (!loggedOut) {
      _sessionKey = nextKey;
    }
  }

  void _onSessionChanged() {
    final session = _attachedSession;
    if (session == null) return;
    _attachSession(session);
    if (session.stage == Stage.ready &&
        !session.customer &&
        !session.offline &&
        !_manifestLoaded) {
      unawaited(syncManifest(session));
    }
  }

  bool isMenuVisibleFor(Session session) {
    _attachSession(session);
    if (session.customer || session.offline) return false;
    return _manifestLoaded && _manifest.visible;
  }

  Future<SocialSchedulerManifest> syncManifest(
    Session session, {
    bool force = false,
  }) async {
    _attachSession(session);
    if (session.customer || session.offline) {
      _manifest = const SocialSchedulerManifest(visible: false);
      _manifestLoaded = true;
      AppExtensionRegistry.instance.notifyChanged();
      notifyListeners();
      return _manifest;
    }
    if (_manifestLoaded && !force) {
      return _manifest;
    }
    final active = _pendingManifestSync;
    if (active != null && !force) {
      await active;
      return _manifest;
    }

    final future = () async {
      _manifestLoading = true;
      _manifestError = null;
      notifyListeners();
      try {
        final res = await session.callBackground(
          'flutter-app/social-scheduler/manifest',
        );
        if (res is Map) {
          _manifest = SocialSchedulerManifest.fromJson(
            Map<String, dynamic>.from(res),
          );
          _manifestError = null;
        } else if (!_manifest.visible) {
          _manifest = const SocialSchedulerManifest(visible: false);
        }
        _manifestLoaded = true;
      } catch (_) {
        if (!_manifest.visible) {
          _manifest = const SocialSchedulerManifest(visible: false);
        }
        _manifestLoaded = true;
        _manifestError = 'Could not load Social Scheduler status.';
      } finally {
        _manifestLoading = false;
        AppExtensionRegistry.instance.notifyChanged();
        notifyListeners();
      }
    }();

    _pendingManifestSync = future;
    try {
      await future;
    } finally {
      if (identical(_pendingManifestSync, future)) {
        _pendingManifestSync = null;
      }
    }
    return _manifest;
  }

  void setStatusFilter(Session session, String status) {
    _statusFilter = status;
    notifyListeners();
    unawaited(loadPosts(session));
  }

  Future<void> loadAll(Session session) async {
    if (!_manifestLoaded) {
      await syncManifest(session);
    }
    if (!_manifest.visible) return;
    await Future.wait([
      loadPosts(session),
      loadAccounts(session),
      if (_manifest.canApprove) loadApprovals(session),
      if (_manifest.canAnalytics) loadAnalytics(session),
    ]);
  }

  Future<void> loadPosts(Session session) async {
    _attachSession(session);
    if (!_manifest.visible) return;
    _postsLoading = true;
    _postsError = null;
    notifyListeners();
    try {
      final res = await session.callBackground(
        'flutter-app/social-scheduler/calendar',
        query: _statusFilter != 'all' ? {'status': _statusFilter} : null,
      );
      if (res is Map && res['data'] is List) {
        _posts = (res['data'] as List)
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      } else {
        _posts = const [];
      }
    } catch (_) {
      _postsError = 'Could not load posts. Pull to retry.';
    } finally {
      _postsLoading = false;
      notifyListeners();
    }
  }

  Future<void> loadAccounts(Session session) async {
    _attachSession(session);
    if (!_manifest.visible) return;
    _accountsLoading = true;
    notifyListeners();
    try {
      final res = await session.callBackground(
        'flutter-app/social-scheduler/accounts',
      );
      if (res is Map && res['data'] is List) {
        _accounts = (res['data'] as List)
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      }
    } catch (_) {
    } finally {
      _accountsLoading = false;
      notifyListeners();
    }
  }

  Future<void> loadApprovals(Session session) async {
    _attachSession(session);
    if (!_manifest.visible || !_manifest.canApprove) return;
    _approvalsLoading = true;
    notifyListeners();
    try {
      final res = await session.callBackground(
        'flutter-app/social-scheduler/approvals',
      );
      if (res is Map && res['data'] is List) {
        _approvals = (res['data'] as List)
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      }
    } catch (_) {
    } finally {
      _approvalsLoading = false;
      notifyListeners();
    }
  }

  Future<void> loadAnalytics(Session session) async {
    _attachSession(session);
    if (!_manifest.visible || !_manifest.canAnalytics) return;
    _analyticsLoading = true;
    notifyListeners();
    try {
      final res = await session.callBackground(
        'flutter-app/social-scheduler/analytics',
      );
      if (res is Map) {
        if (res['summary'] is Map) {
          _analyticsSummary = Map<String, dynamic>.from(res['summary'] as Map);
        }
        if (res['by_platform'] is List) {
          _analyticsPlatforms = (res['by_platform'] as List)
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList();
        }
      }
    } catch (_) {
    } finally {
      _analyticsLoading = false;
      notifyListeners();
    }
  }

  Future<void> decideApproval(
    Session session,
    int postId,
    String decision, {
    String? note,
  }) async {
    await session.call(
      'flutter-app/social-scheduler/approvals/$postId',
      method: 'POST',
      data: {'decision': decision, 'note': ?note},
    );
    await Future.wait([loadApprovals(session), loadPosts(session)]);
  }

  Future<void> deletePost(Session session, int postId) async {
    await session.call(
      'flutter-app/social-scheduler/posts/$postId',
      method: 'DELETE',
    );
    await loadPosts(session);
  }

  Future<void> retryVariant(Session session, int variantId) async {
    await session.call(
      'flutter-app/social-scheduler/variants/$variantId/retry',
      method: 'POST',
    );
    await loadPosts(session);
  }

  @visibleForTesting
  void setManifestForTesting(SocialSchedulerManifest manifest) {
    _manifest = manifest;
    _manifestLoaded = true;
    AppExtensionRegistry.instance.notifyChanged();
    notifyListeners();
  }

  void reset() {
    _sessionKey = '';
    _pendingManifestSync = null;
    _manifest = const SocialSchedulerManifest(visible: false);
    _manifestLoaded = false;
    _manifestLoading = false;
    _manifestError = null;
    _posts = const [];
    _postsLoading = false;
    _postsError = null;
    _statusFilter = 'all';
    _accounts = const [];
    _accountsLoading = false;
    _approvals = const [];
    _approvalsLoading = false;
    _analyticsSummary = const {};
    _analyticsPlatforms = const [];
    _analyticsLoading = false;
    notifyListeners();
  }
}
