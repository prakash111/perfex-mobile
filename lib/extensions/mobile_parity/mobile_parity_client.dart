import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../core/session.dart';

class MobileParityState extends ChangeNotifier {
  MobileParityState._();

  static final MobileParityState instance = MobileParityState._();

  Json? nav;
  bool loadingNav = false;
  String? navError;
  bool killSwitched = false;
  final Map<String, Json> _schemaCache = {};
  List<Json> savedWorkspaces = const [];

  bool isExtensionEnabled(Session session) =>
      session.stage == Stage.ready && !killSwitched;

  List<String> get pins => [
    for (final item in (nav?['pins'] as List? ?? const [])) item.toString(),
  ];

  List<Json> get quickCreateItems => [
    for (final item in (nav?['quick_create'] as List? ?? const []))
      if (item is Map) Map<String, dynamic>.from(item),
  ];

  Json? get workspace => nav?['workspace'] is Map
      ? Map<String, dynamic>.from(nav!['workspace'] as Map)
      : null;

  Future<void> sync(Session session, {bool refresh = false}) async {
    if (session.stage != Stage.ready) return;
    loadingNav = true;
    navError = null;
    notifyListeners();
    try {
      await _loadSavedWorkspaces(session);
      await _rememberCurrentWorkspace(session);
      final cached = session.cache == null
          ? null
          : await session.cache!.read('mobile_parity_nav');
      if (cached is Map && nav == null && !refresh) {
        nav = Map<String, dynamic>.from(cached);
        notifyListeners();
      }
      final fresh = await MobileParityClient(session).fetchNav();
      nav = fresh;
      killSwitched = false;
      unawaited(
        session.cache
            ?.put('mobile_parity_nav', fresh)
            .catchError((Object _) {}),
      );
    } catch (e) {
      if (e.toString().contains('503') ||
          e.toString().contains('extension_disabled')) {
        killSwitched = true;
      } else {
        navError = errorText(e);
      }
    } finally {
      loadingNav = false;
      notifyListeners();
    }
  }

  Future<Json> fetchSchema(
    Session session,
    String key, {
    bool refresh = false,
  }) async {
    final cacheKey = '${session.server}|$key';
    if (!refresh && _schemaCache.containsKey(cacheKey)) {
      return _schemaCache[cacheKey]!;
    }
    final diskKey = 'mobile_parity_schema_$key';
    if (!refresh && session.cache != null) {
      final cached = await session.cache!.read(diskKey);
      if (cached is Map) {
        final copy = Map<String, dynamic>.from(cached);
        _schemaCache[cacheKey] = copy;
        return copy;
      }
    }
    final fresh = await MobileParityClient(session).fetchModuleSchema(key);
    _schemaCache[cacheKey] = fresh;
    unawaited(session.cache?.put(diskKey, fresh).catchError((Object _) {}));
    return fresh;
  }

  Future<void> togglePin(Session session, String moduleKey) async {
    final next = List<String>.from(pins);
    if (next.contains(moduleKey)) {
      next.remove(moduleKey);
    } else {
      next.add(moduleKey);
    }
    final saved = await MobileParityClient(session).savePins(next);
    if (nav != null) {
      nav = {...nav!, 'pins': saved};
      notifyListeners();
      unawaited(
        session.cache?.put('mobile_parity_nav', nav!).catchError((Object _) {}),
      );
    }
  }

  Future<void> _loadSavedWorkspaces(Session session) async {
    try {
      final raw = await session.vault.read(key: 'saved_workspaces');
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        savedWorkspaces = [
          for (final row in decoded)
            if (row is Map) Map<String, dynamic>.from(row),
        ];
      }
    } catch (_) {}
  }

  Future<void> _rememberCurrentWorkspace(Session session) async {
    if (session.server.isEmpty) return;
    final staff = session.bootstrap['staff'] as Map?;
    final entry = <String, dynamic>{
      'server': session.server,
      'name': session.name,
      'staff_name': staff?['name']?.toString() ?? '',
      'currency': session.bootstrap['currency']?.toString() ?? 'USD',
      'brand': session.brand,
      'updated_at': DateTime.now().toIso8601String(),
    };
    final list = List<Json>.from(savedWorkspaces)
      ..removeWhere((item) => item['server'] == session.server);
    list.insert(0, entry);
    savedWorkspaces = list.take(8).toList();
    try {
      await session.vault.write(
        key: 'saved_workspaces',
        value: jsonEncode(savedWorkspaces),
      );
    } catch (_) {}
  }

  void clearRuntimeCaches() {
    nav = null;
    _schemaCache.clear();
    navError = null;
    notifyListeners();
  }
}

class MobileParityClient {
  MobileParityClient(this.session);

  final Session session;

  Future<Json> _get(String path, {Json? query}) async {
    final res = await session.call('mobile/$path', query: query);
    return res is Map
        ? Map<String, dynamic>.from(res)
        : <String, dynamic>{'data': res};
  }

  Future<Json> _post(String path, {Json? data}) async {
    final res = await session.call('mobile/$path', method: 'POST', data: data);
    return res is Map
        ? Map<String, dynamic>.from(res)
        : <String, dynamic>{'data': res};
  }

  Future<Json> _patch(String path, {Json? data}) async {
    final res = await session.call('mobile/$path', method: 'PATCH', data: data);
    return res is Map
        ? Map<String, dynamic>.from(res)
        : <String, dynamic>{'data': res};
  }

  Future<void> _delete(String path, {Json? data}) async {
    await session.call('mobile/$path', method: 'DELETE', data: data);
  }

  // Phase 2
  Future<Json> fetchNav() => _get('nav');

  Future<List<String>> savePins(List<String> pins) async {
    final res = await _post('nav/pins', data: {'pins': pins});
    return [for (final p in (res['pins'] as List? ?? const [])) p.toString()];
  }

  Future<Json> globalSearch(String query, {List<String> modules = const []}) =>
      _get(
        'search',
        query: {'q': query, if (modules.isNotEmpty) 'modules': modules},
      );

  Future<Json> fetchModuleSchema(String key) => _get('modules/$key/schema');

  Future<Json> bulkAction(
    String key,
    String action,
    List<int> ids, {
    Json? data,
  }) => _post(
    'modules/$key/bulk',
    data: {'action': action, 'ids': ids, 'data': ?data},
  );

  // P0: Payments
  Future<Json> listPayments({
    int page = 1,
    String search = '',
    String status = '',
    int? invoiceId,
  }) => _get(
    'payments',
    query: {
      'page': page,
      if (search.isNotEmpty) 'search': search,
      if (status.isNotEmpty) 'status': status,
      'invoice_id': ?invoiceId,
    },
  );

  Future<Json> paymentOptions() => _get('payments/options');
  Future<Json> getPayment(int id) => _get('payments/$id');
  Future<Json> createPayment(Json data) => _post('payments', data: data);
  Future<Json> updatePayment(int id, Json data) =>
      _patch('payments/$id', data: data);
  Future<void> deletePayment(int id) => _delete('payments/$id');
  Future<Json> emailPaymentReceipt(int id, {String? email}) => _post(
    'payments/$id/email-receipt',
    data: email == null ? const {} : {'email': email},
  );
  Future<Json> refundPayment(int id, {double? amount}) => _post(
    'payments/$id/refund',
    data: amount == null ? const {} : {'amount': amount},
  );

  // P0: Users
  Future<Json> listUsers({
    int page = 1,
    String search = '',
    String status = '',
    String role = '',
  }) => _get(
    'users',
    query: {
      'page': page,
      if (search.isNotEmpty) 'search': search,
      if (status.isNotEmpty) 'status': status,
      if (role.isNotEmpty) 'role': role,
    },
  );

  Future<Json> userOptions() => _get('users/options');
  Future<Json> getUser(int id) => _get('users/$id');
  Future<Json> createUser(Json data) => _post('users', data: data);
  Future<Json> updateUser(int id, Json data) => _patch('users/$id', data: data);
  Future<Json> setUserStatus(int id, bool active, {String? reason}) =>
      _post('users/$id/status', data: {'active': active, 'reason': ?reason});
  Future<Json> resetUserPassword(int id) => _post('users/$id/reset-password');
  Future<void> deleteUser(int id, int transferToUserId) =>
      _delete('users/$id', data: {'transfer_to_user_id': transferToUserId});

  // P0: Automations
  Future<Json> listAutomations({String search = '', bool? enabled}) => _get(
    'automations',
    query: {
      if (search.isNotEmpty) 'search': search,
      if (enabled != null) 'enabled': enabled.toString(),
    },
  );

  Future<Json> automationOptions() => _get('automations/options');
  Future<Json> getAutomation(int id) => _get('automations/$id');
  Future<Json> createAutomation(Json data) => _post('automations', data: data);
  Future<Json> updateAutomation(int id, Json data) =>
      _patch('automations/$id', data: data);
  Future<Json> toggleAutomation(int id, {bool? enabled}) =>
      _post('automations/$id/toggle', data: {'enabled': ?enabled});
  Future<Json> testAutomation(int id, {int? subjectId}) =>
      _post('automations/$id/test', data: {'subject_id': ?subjectId});

  // P0: Onboarding
  Future<Json> getOnboarding() => _get('onboarding');
  Future<Json> completeOnboardingStep(String key, Json data) =>
      _post('onboarding/steps/$key/complete', data: {'data': data});
  Future<Json> skipOnboardingStep(String key) =>
      _post('onboarding/steps/$key/skip');
  Future<Json> finishOnboarding() => _post('onboarding/finish');
  Future<Json> resetOnboarding() => _post('onboarding/reset');

  // P1: Profile & Workspace
  Future<Json> getProfile() => _get('profile');
  Future<Json> updateProfile(Json data) => _patch('profile', data: data);
  Future<Json> deleteProfilePhoto() async {
    final res = await session.call('mobile/profile/photo', method: 'DELETE');
    return res is Map ? Map<String, dynamic>.from(res) : <String, dynamic>{};
  }

  Future<Json> updatePassword(Json data) =>
      _post('profile/password', data: data);
  Future<Json> getWorkspace() => _get('workspace');

  // P2: Record Collab & Workflows
  Future<Json> listNotes(String resource, int id) =>
      _get('records/$resource/$id/notes');
  Future<Json> createNote(
    String resource,
    int id,
    String body, {
    bool isPinned = false,
  }) => _post(
    'records/$resource/$id/notes',
    data: {'body': body, 'is_pinned': isPinned},
  );
  Future<void> deleteNote(String resource, int id, int noteId) =>
      _delete('records/$resource/$id/notes/$noteId');

  Future<Json> listComments(String resource, int id) =>
      _get('records/$resource/$id/comments');
  Future<Json> createComment(String resource, int id, Object body) =>
      _post('records/$resource/$id/comments', data: {'body': body});

  Future<Json> listAttachments(String resource, int id) =>
      _get('records/$resource/$id/attachments');
  Future<void> deleteAttachment(String resource, int id, int mediaId) =>
      _delete('records/$resource/$id/attachments/$mediaId');

  Future<Json> listActivity(String resource, int id) =>
      _get('records/$resource/$id/activity');

  Future<Json> taskChecklists(int taskId) => _get('tasks/$taskId/checklists');
  Future<Json> addChecklistItem(int taskId, String description) => _post(
    'tasks/$taskId/checklists/items',
    data: {'description': description},
  );
  Future<Json> toggleChecklistItem(int taskId, int itemId) =>
      _post('tasks/$taskId/checklists/items/$itemId/toggle');
  Future<Json> taskTimesheets(int taskId) => _get('tasks/$taskId/timesheets');
  Future<Json> runningTimer() => _get('tasks/running-timer');

  Future<Json> leadAction(int id, String action, {Json? data}) =>
      _post('leads/$id/actions/$action', data: data);
  Future<Json> dealPipelines() => _get('deals/pipelines');
  Future<Json> dealAction(int id, String action, {Json? data}) =>
      _post('deals/$id/actions/$action', data: data);
  Future<Json> taskAction(int id, String action) =>
      _post('tasks/$id/actions/$action');
  Future<Json> projectPhases(int id) => _get('projects/$id/phases');
  Future<Json> ticketThread(int id) => _get('tickets/$id/thread');
  Future<Json> ticketAction(int id, String action, {Json? data}) =>
      _post('tickets/$id/actions/$action', data: data);
  Future<Json> documentAction(int id, String action) =>
      _post('documents/$id/actions/$action');
  Future<Json> creditNoteAction(int id, String action, {Json? data}) =>
      _post('credit-notes/$id/actions/$action', data: data);
  Future<Json> expenseCategories() => _get('expenses/categories');
  Future<Json> expenseAction(int id, String action, {Json? data}) =>
      _post('expenses/$id/actions/$action', data: data);
  Future<Json> adjustStock(Json data) => _post('inventory/adjust', data: data);
  Future<Json> kbCategories() => _get('knowledge-base/categories');

  Future<Json> listConversations({String search = '', String status = ''}) =>
      _get(
        'inbox/conversations',
        query: {
          if (search.isNotEmpty) 'search': search,
          if (status.isNotEmpty) 'status': status,
        },
      );
  Future<Json> getConversation(int id) => _get('inbox/conversations/$id');
  Future<Json> setConversationStatus(
    int id,
    String status, {
    String? snoozedUntil,
  }) => _post(
    'inbox/conversations/$id/status',
    data: {'status': status, 'snoozed_until': ?snoozedUntil},
  );
  Future<Json> getStatement(
    String partyType,
    int partyId, {
    String period = 'this_month',
  }) => _get('statements/$partyType/$partyId', query: {'period': period});
  Future<Json> listRecurringInvoices() => _get('recurring-invoices');
  Future<Json> listRecurringExpenses() => _get('recurring-expenses');
  Future<Json> toggleContactBookmark(int contactId) =>
      _post('contacts/$contactId/bookmark');
}
