import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../../core/core_settings_repository.dart';
import '../../core/module_visibility.dart';
import '../../core/session.dart';

class MobileParityState extends ChangeNotifier {
  MobileParityState._();

  static final MobileParityState instance = MobileParityState._();

  Json? nav;
  bool loadingNav = false;
  String? navError;
  bool killSwitched = false;
  final Map<String, Json> _schemaCache = {};
  final ValueNotifier<int> billingSettingsRevision = ValueNotifier<int>(0);
  final ValueNotifier<int> dealsSettingsRevision = ValueNotifier<int>(0);
  final ValueNotifier<Json?> onboardingNotifier = ValueNotifier<Json?>(null);
  Json? billingSettings;
  List<Json> savedWorkspaces = const [];
  String _syncedServer = '';
  int _syncedEpoch = -1;
  Future<void>? _inFlightSync;

  bool isExtensionEnabled(Session session) =>
      session.stage == Stage.ready && !killSwitched;

  List<String> get pins => [
    for (final item in (nav?['pins'] as List? ?? const [])) item.toString(),
  ];

  List<String> get userRoles {
    final user = nav?['user'];
    if (user is Map && user['roles'] is List) {
      return [
        for (final r in user['roles'] as List)
          if (r != null && r.toString().trim().isNotEmpty) r.toString().trim(),
      ];
    }
    return const [];
  }

  List<Json> get quickCreateItems => [
    for (final item in (nav?['quick_create'] as List? ?? const []))
      if (item is Map) Map<String, dynamic>.from(item),
  ];

  /// Single unified quick-create resolver shared by Dashboard Quick Actions
  /// and the Global Quick Create (`⚡`) menu.
  List<Json> resolvedQuickCreateItems(Session session) {
    final visibility = session.moduleVisibility;
    bool allowed(String key) =>
        visibility.isVisible(key, ModuleSection.any) &&
        visibility.isVisible(key, ModuleSection.quickCreate);

    final fromNav = quickCreateItems
        .where((item) => allowed(item['key']?.toString() ?? ''))
        .toList();
    if (quickCreateItems.isNotEmpty || nav != null) return fromNav;
    final perms = session.bootstrap['permissions'];
    if (perms is! Map) return const [];
    const fallbackDefs = [
      ('leads', 'New Lead', 'funnel'),
      ('deals', 'New Deal', 'briefcase'),
      ('contacts', 'New Contact', 'user'),
      ('companies', 'New Company', 'building-office'),
      ('projects', 'New Project', 'folder'),
      ('tasks', 'New Task', 'check-circle'),
      ('tickets', 'New Ticket', 'ticket'),
      ('documents', 'New Quote', 'document-text'),
      ('invoices', 'New Invoice', 'document-currency-dollar'),
      ('expenses', 'New Expense', 'receipt-percent'),
      ('credit_notes', 'New Credit Note', 'document-minus'),
    ];
    return [
      for (final (key, label, icon) in fallbackDefs)
        if (allowed(key) && perms[key] is Map && perms[key]['create'] == true)
          <String, dynamic>{
            'key': key == 'documents' ? 'quote' : key,
            if (key == 'documents') 'doc_type': 'quote',
            'label': label,
            'icon': icon,
          },
    ];
  }

  List<Json> get documentTypesFromNav {
    for (final item in (nav?['items'] as List? ?? const [])) {
      if (item is Map &&
          item['key'] == 'documents' &&
          item['doc_types'] is List) {
        return [
          for (final t in item['doc_types'] as List)
            if (t is Map) Map<String, dynamic>.from(t),
        ];
      }
    }
    return const [];
  }

  Json? get workspace => nav?['workspace'] is Map
      ? Map<String, dynamic>.from(nav!['workspace'] as Map)
      : null;

  List<Json> get settingsSections => [
    for (final row in (nav?['settings_sections'] as List? ?? const []))
      if (row is Map) Map<String, dynamic>.from(row),
  ];

  List<Json> get settingsPages => [
    for (final row in (nav?['settings_pages'] as List? ?? const []))
      if (row is Map) Map<String, dynamic>.from(row),
  ];

  Json? settingsPageEntry(String key) {
    for (final page in settingsPages) {
      if (page['key']?.toString() == key) return page;
    }
    return null;
  }

  bool canViewSettingsPage(String key) {
    final entry = settingsPageEntry(key);
    if (entry != null) return entry['can_view'] == true;
    return false;
  }

  bool canEditSettingsPage(String key) {
    final entry = settingsPageEntry(key);
    if (entry != null) return entry['can_edit'] == true;
    return false;
  }

  Future<Json?> loadBillingSettings(
    Session session, {
    bool refresh = false,
  }) async {
    if (session.stage != Stage.ready) return billingSettings;
    if (!refresh && billingSettings != null) {
      return billingSettings;
    }
    try {
      final raw = await session.call('mobile/core-settings/billing-defaults');
      if (raw is Map) {
        final data = Map<String, dynamic>.from(raw);
        CoreSettingsRepository.instance.refresh(session);
        final normalized = <String, dynamic>{
          'web_url': data['web_url'] ?? '/admin/settings/billing',
          'values': {
            'billing_base_currency': data['base_currency'] ?? 'USD',
            'billing_default_payment_terms':
                data['default_payment_terms'] ?? '',
            'billing_fiscal_year_start': data['fiscal_year_start'] ?? '01-01',
            'billing_default_tax_type':
                data['default_tax_type'] ?? 'tax_exclusive',
            'billing_default_discount_type':
                data['default_discount_type'] ?? 'before_tax',
            'billing_tax_rounding': data['tax_rounding'] ?? 'per_line',
            'billing_display_line_item_taxes':
                data['display_line_item_taxes'] == true,
          },
          'options': {
            'taxes': data['taxes'] ?? const [],
            'tax_groups': data['tax_groups'] ?? const [],
            'payment_methods': data['payment_methods'] ?? const [],
            'payment_terms': data['payment_terms'] ?? const [],
          },
        };
        updateCachedBillingSettings(session, normalized);
      }
    } catch (_) {}
    return billingSettings;
  }

  void updateCachedBillingSettings(Session session, Json payload) {
    final merged = <String, dynamic>{
      ...?billingSettings,
      ...payload,
      if (payload['values'] is Map)
        'values': Map<String, dynamic>.from(payload['values'] as Map),
    };
    billingSettings = merged;
    billingSettingsRevision.value++;
    unawaited(
      session.cache
          ?.put('mobile_settings_billing', merged)
          .catchError((Object _) {}),
    );
    notifyListeners();
  }

  void updateCachedOnboarding(Json payload) {
    onboardingNotifier.value = normalizeOnboardingState(payload);
  }

  void bumpDealsSettings(Session session) {
    session.invalidateResources('deals');
    dealsSettingsRevision.value++;
    notifyListeners();
  }

  Future<void> sync(Session session, {bool refresh = false}) async {
    if (session.stage != Stage.ready) return;
    final serverChanged =
        _syncedServer != session.server || _syncedEpoch != session.epoch;
    if (serverChanged) {
      _syncedServer = session.server;
      _syncedEpoch = session.epoch;
      nav = null;
      navError = null;
      killSwitched = false;
      billingSettings = null;
      onboardingNotifier.value = null;
      _schemaCache.clear();
      _inFlightSync = null;
    }
    if (_inFlightSync != null && !refresh) {
      return _inFlightSync!;
    }
    final targetEpoch = session.epoch;
    final language = session.languageCode;
    final cacheKey = session.localizedCacheKey('mobile_parity_nav');
    bool isCurrent() =>
        targetEpoch == session.epoch && language == session.languageCode;
    final completer = Completer<void>();
    _inFlightSync = completer.future;
    loadingNav = true;
    navError = null;
    notifyListeners();
    try {
      await _loadSavedWorkspaces(session);
      await _rememberCurrentWorkspace(session);
      final cached = session.cache == null
          ? null
          : await session.cache!.read(cacheKey);
      if (!isCurrent()) return;
      if (cached is Map && nav == null && !refresh) {
        nav = Map<String, dynamic>.from(cached);
        session.updateNavManifest(nav);
        notifyListeners();
      }
      final fresh = await MobileParityClient(session).fetchNav();
      if (!isCurrent()) return;
      nav = fresh;
      killSwitched = false;
      session.updateNavManifest(fresh);
      unawaited(
        session.cache
            ?.put(cacheKey, fresh)
            .catchError((Object _) {}),
      );
    } catch (e) {
      if (!isCurrent()) return;
      final isDisabled =
          (e is DioException && e.response?.statusCode == 503) ||
          errorText(e).contains('extension_disabled');
      if (isDisabled) {
        killSwitched = true;
      } else {
        navError = errorText(e);
      }
    } finally {
      if (isCurrent()) {
        loadingNav = false;
        notifyListeners();
      }
      if (identical(_inFlightSync, completer.future)) {
        _inFlightSync = null;
      }
      if (!completer.isCompleted) completer.complete();
    }
  }

  Future<Json> fetchSchema(
    Session session,
    String key, {
    bool refresh = false,
  }) async {
    final cacheKey = session.localizedCacheKey('${session.server}|$key');
    if (!refresh && _schemaCache.containsKey(cacheKey)) {
      return _schemaCache[cacheKey]!;
    }
    final diskKey = session.localizedCacheKey('mobile_parity_schema_$key');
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
        session.cache
            ?.put(session.localizedCacheKey('mobile_parity_nav'), nav!)
            .catchError((Object _) {}),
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
    billingSettings = null;
    _schemaCache.clear();
    navError = null;
    notifyListeners();
  }
}

class MobileParityClient {
  MobileParityClient(this.session);

  final Session session;

  Future<Json> _get(String path, {Json? query, bool background = false}) async {
    final res = background
        ? await session.callBackground('mobile/$path', query: query)
        : await session.call('mobile/$path', query: query);
    return res is Map
        ? Map<String, dynamic>.from(res)
        : <String, dynamic>{'data': res};
  }

  Future<Json> _post(String path, {Json? data, Options? options}) async {
    final res = await session.call(
      'mobile/$path',
      method: 'POST',
      data: data,
      options: options,
    );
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
  Future<Json> fetchNav() => _get('nav', background: true);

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

  Future<Json> paymentOptions({int? invoiceId}) =>
      _get('payments/options', query: {'invoice_id': ?invoiceId});
  Future<Json> listPayableInvoices({int page = 1, String search = ''}) => _get(
    'invoices/payable',
    query: {
      'page': page,
      if (search.isNotEmpty) 'search': search,
      'per_page': 25,
    },
  );
  Future<Json> getPayment(int id) => _get('payments/$id');
  Future<Json> createPayment(Json data, {String? idempotencyKey}) => _post(
    'payments',
    data: data,
    options: idempotencyKey == null
        ? null
        : Options(headers: {'Idempotency-Key': idempotencyKey}),
  );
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
  Future<Json> _onboardingMutation(Future<Json> call) async {
    final normalized = normalizeOnboardingState(await call);
    MobileParityState.instance.updateCachedOnboarding(normalized);
    return normalized;
  }

  Future<Json> getOnboarding() => _onboardingMutation(_get('onboarding'));
  Future<Json> completeOnboardingStep(String key, Json data) =>
      _onboardingMutation(
        _post('onboarding/steps/$key/complete', data: {'data': data}),
      );
  Future<Json> skipOnboardingStep(String key) =>
      _onboardingMutation(_post('onboarding/steps/$key/skip'));
  Future<Json> saveOnboardingMail(Json data) =>
      _onboardingMutation(_post('onboarding/mail', data: data));
  Future<Json> sendOnboardingTestMail(String email) =>
      _post('onboarding/mail/test', data: {'email': email});
  Future<Json> disconnectOnboardingMail() =>
      _onboardingMutation(_post('onboarding/mail/disconnect'));
  Future<Json> createOnboardingTeam(Json data) =>
      _onboardingMutation(_post('onboarding/teams', data: data));
  Future<Json> updateOnboardingTeam(int id, Json data) =>
      _onboardingMutation(_patch('onboarding/teams/$id', data: data));
  Future<Json> deleteOnboardingTeam(int id) =>
      _onboardingMutation(_deleteJson('onboarding/teams/$id'));
  Future<Json> sendOnboardingInvitation(Json data) =>
      _onboardingMutation(_post('onboarding/invitations', data: data));
  Future<Json> deleteOnboardingInvitation(int id) =>
      _onboardingMutation(_deleteJson('onboarding/invitations/$id'));
  Future<Json> finishOnboarding() =>
      _onboardingMutation(_post('onboarding/finish'));
  Future<Json> resetOnboarding() =>
      _onboardingMutation(_post('onboarding/reset'));

  // P1: Profile & Workspace
  Future<Json> getProfile() => _get('profile');
  Future<Json> updateProfile(Json data) => _patch('profile', data: data);
  Future<Json> deleteProfilePhoto() async {
    final res = await session.call('mobile/profile/photo', method: 'DELETE');
    return res is Map ? Map<String, dynamic>.from(res) : <String, dynamic>{};
  }

  Future<Json> uploadProfilePhoto(List<int> bytes, String filename) => _post(
    'profile/photo',
    data: {'photo': MultipartFile.fromBytes(bytes, filename: filename)},
    options: Options(contentType: 'multipart/form-data'),
  );

  Future<Json> updatePassword(Json data) =>
      _post('profile/password', data: data);
  Future<Json> getWorkspace() => _get('workspace');

  // Generic Settings Engine
  Future<Json> fetchSettingsSchema(String page) =>
      _get('settings/$page/schema');

  Future<Json?> fetchSettingsValues(String page, {String? ifNoneMatch}) async {
    final res = await session.dio.get<dynamic>(
      '${session.server}/api/mobile/settings/$page',
      options: Options(
        headers: {
          if ((ifNoneMatch ?? '').isNotEmpty) 'If-None-Match': '"$ifNoneMatch"',
        },
        validateStatus: (code) =>
            code != null && (code == 304 || (code >= 200 && code < 300)),
      ),
    );
    if (res.statusCode == 304) return null;
    final data = res.data;
    return data is Map ? Map<String, dynamic>.from(data) : <String, dynamic>{};
  }

  Future<Json> saveSettings(
    String page, {
    required Json values,
    String? section,
    String? version,
    bool force = false,
  }) => _patch(
    'settings/$page',
    data: {
      'values': values,
      if (section != null && section.isNotEmpty) 'section': section,
      if (version != null && version.isNotEmpty) 'version': version,
      if (force) 'force': true,
    },
  );

  Future<Json> _deleteJson(String path, {Json? data}) async {
    final res = await session.call(
      'mobile/$path',
      method: 'DELETE',
      data: data,
    );
    return res is Map
        ? Map<String, dynamic>.from(res)
        : <String, dynamic>{'data': res};
  }

  Future<Json> fetchCoreSettingsMenu() => _get('settings/menu');

  Future<Json> fetchCoreBillingDefaults() =>
      _get('core-settings/billing-defaults');

  Future<Json> createDealPipeline(Json data) =>
      _post('settings/deals/pipelines', data: data);

  Future<Json> updateDealPipeline(int id, Json data) =>
      _patch('settings/deals/pipelines/$id', data: data);

  Future<Json> setDefaultDealPipeline(int id) =>
      _post('settings/deals/pipelines/$id/default');

  Future<Json> reorderDealPipelines(List<int> order) =>
      _post('settings/deals/pipelines/reorder', data: {'order': order});

  Future<Json> deleteDealPipeline(int id, {int? moveToStageId}) => _deleteJson(
    'settings/deals/pipelines/$id',
    data: moveToStageId == null ? null : {'move_to_stage_id': moveToStageId},
  );

  Future<Json> createDealStage(Json data) =>
      _post('settings/deals/stages', data: data);

  Future<Json> updateDealStage(int id, Json data) =>
      _patch('settings/deals/stages/$id', data: data);

  Future<Json> reorderDealStages(int pipelineId, List<int> order) => _post(
    'settings/deals/stages/reorder',
    data: {'pipeline_id': pipelineId, 'order': order},
  );

  Future<Json> deleteDealStage(int id, {int? moveToStageId}) => _deleteJson(
    'settings/deals/stages/$id',
    data: moveToStageId == null ? null : {'move_to_stage_id': moveToStageId},
  );

  Future<Json> createDealLostReason(Json data) =>
      _post('settings/deals/lost-reasons', data: data);

  Future<Json> updateDealLostReason(int id, Json data) =>
      _patch('settings/deals/lost-reasons/$id', data: data);

  Future<Json> reorderDealLostReasons(List<int> order) =>
      _post('settings/deals/lost-reasons/reorder', data: {'order': order});

  Future<Json> deleteDealLostReason(int id) =>
      _deleteJson('settings/deals/lost-reasons/$id');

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
  Future<Json> taskStatuses() => _get('tasks/statuses');
  Future<Json> taskAction(int id, String action, {Json? data}) =>
      _post('tasks/$id/actions/$action', data: data);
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
  Future<Json> listRecurringExpenses() => _get('recurring-expenses');
  Future<Json> toggleContactBookmark(int contactId) =>
      _post('contacts/$contactId/bookmark');

  // Inventory Parity
  Future<Json> inventoryMeta() => _get('inventory/meta');
  Future<Json> inventoryStock({
    String q = '',
    int? warehouseId,
    String? bucket,
    bool lowStock = false,
    String? asOf,
    String sort = 'name',
    int page = 1,
  }) => _get(
    'inventory/stock',
    query: {
      'page': page,
      'sort': sort,
      if (q.trim().isNotEmpty) 'q': q.trim(),
      'warehouse_id': ?warehouseId,
      if (bucket != null && bucket.isNotEmpty) 'bucket': bucket,
      if (lowStock) 'low_stock': 1,
      if (asOf != null && asOf.isNotEmpty) 'as_of': asOf,
    },
  );
  Future<Json> inventoryMovements({
    String q = '',
    int? warehouseId,
    String? type,
    int page = 1,
  }) => _get(
    'inventory/movements',
    query: {
      'page': page,
      if (q.trim().isNotEmpty) 'q': q.trim(),
      'warehouse_id': ?warehouseId,
      if (type != null && type.isNotEmpty) 'type': type,
    },
  );
  Future<Json> inventoryItems({
    String q = '',
    String status = 'all',
    int page = 1,
  }) => _get(
    'inventory/items',
    query: {
      'page': page,
      'status': status,
      if (q.trim().isNotEmpty) 'q': q.trim(),
    },
  );
  Future<Json> saveInventoryItem(Json data) =>
      _post('inventory/items', data: data);
  Future<Json> saveReorderLevel(int itemId, int warehouseId, String qty) =>
      _post(
        'inventory/items/$itemId/reorder',
        data: {'warehouse_id': warehouseId, 'quantity': qty},
      );
  Future<Json> inventoryWarehouses() => _get('inventory/warehouses');
  Future<Json> createWarehouse(Json data) =>
      _post('inventory/warehouses', data: data);
  Future<Json> updateWarehouse(int id, Json data) =>
      _patch('inventory/warehouses/$id', data: data);
  Future<Json> inventoryStaff() => _get('inventory/staff');
  Future<Json> saveInventoryStaff(Json data) =>
      _post('inventory/staff', data: data);
  Future<Json> inventoryOperations({
    int? warehouseId,
    String? type,
    String? state,
    int page = 1,
  }) => _get(
    'inventory/operations',
    query: {
      'page': page,
      'warehouse_id': ?warehouseId,
      if (type != null && type.isNotEmpty) 'type': type,
      if (state != null && state.isNotEmpty) 'state': state,
    },
  );
  Future<Json> getInventoryOperation(int id) =>
      _get('inventory/operations/$id');
  Future<Json> createInventoryOperation(Json data) =>
      _post('inventory/operations', data: data);
  Future<Json> transitionInventoryOperation(int id, Json data) =>
      _post('inventory/operations/$id/transition', data: data);
  Future<Json> startCycleCount(int warehouseId, List<int> itemIds) => _post(
    'inventory/counts/start',
    data: {'warehouse_id': warehouseId, 'items': itemIds},
  );
  Future<Json> submitCycleCount(String token, Json data) =>
      _post('inventory/counts/$token/submit', data: data);

  // Billing Items Parity
  Future<Json> listBillingItems({
    String q = '',
    String? type,
    bool? isActive,
    int? taxGroupId,
    String sort = 'name',
    int page = 1,
  }) => _get(
    'billing-items',
    query: {
      'page': page,
      'sort': sort,
      if (q.trim().isNotEmpty) 'q': q.trim(),
      if (type != null && type.isNotEmpty) 'type': type,
      if (isActive != null) 'is_active': isActive ? 1 : 0,
      'tax_group_id': ?taxGroupId,
    },
  );
  Future<Json> billingItemOptions() => _get('billing-items/options');
  Future<Json> createBillingItem(Json data) =>
      _post('billing-items', data: data);
  Future<Json> updateBillingItem(int id, Json data) =>
      _patch('billing-items/$id', data: data);
  Future<void> deleteBillingItem(int id) => _delete('billing-items/$id');

  // Invoices & Recurring Invoices Parity
  Future<Json> invoicesMeta() => _get('invoices/meta');

  Future<Json> listInvoices({
    String q = '',
    String? status,
    String? view,
    String? invoiceDateFrom,
    String? invoiceDateTo,
    String? dueDateFrom,
    String? dueDateTo,
    String? customerKey,
    String? saleAgentId,
    int? dealId,
    int? projectId,
    String? currency,
    String? amountMin,
    String? amountMax,
    bool overdueOnly = false,
    String sort = 'invoice_date',
    String dir = 'desc',
    int page = 1,
    int perPage = 20,
  }) => _get(
    'invoices',
    query: {
      'page': page,
      'per_page': perPage,
      'sort': sort,
      'dir': dir,
      if (q.trim().isNotEmpty) 'q': q.trim(),
      if (status != null && status.isNotEmpty && status != 'all')
        'status': status,
      if (view != null && view.isNotEmpty) 'view': view,
      if (invoiceDateFrom != null && invoiceDateFrom.isNotEmpty)
        'invoice_date_from': invoiceDateFrom,
      if (invoiceDateTo != null && invoiceDateTo.isNotEmpty)
        'invoice_date_to': invoiceDateTo,
      if (dueDateFrom != null && dueDateFrom.isNotEmpty)
        'due_date_from': dueDateFrom,
      if (dueDateTo != null && dueDateTo.isNotEmpty) 'due_date_to': dueDateTo,
      if (customerKey != null && customerKey.isNotEmpty)
        'customer_key': customerKey,
      if (saleAgentId != null && saleAgentId.isNotEmpty)
        'sale_agent_id': saleAgentId,
      'deal_id': ?dealId,
      'project_id': ?projectId,
      if (currency != null && currency.isNotEmpty) 'currency': currency,
      if (amountMin != null && amountMin.trim().isNotEmpty)
        'amount_min': amountMin.trim(),
      if (amountMax != null && amountMax.trim().isNotEmpty)
        'amount_max': amountMax.trim(),
      if (overdueOnly) 'overdue_only': 1,
    },
  );

  Future<Json> bulkDeleteInvoices(List<int> ids) =>
      _post('invoices/bulk-delete', data: {'ids': ids});

  Future<Json> listRecurringInvoices({
    String q = '',
    String status = 'all',
    String sort = 'next_recurring_date',
    String dir = 'desc',
    int page = 1,
  }) => _get(
    'recurring-invoices',
    query: {
      'page': page,
      'status': status,
      'sort': sort,
      'dir': dir,
      if (q.trim().isNotEmpty) 'q': q.trim(),
    },
  );

  Future<Json> createRecurringInvoice(Json data) =>
      _post('recurring-invoices', data: data);

  Future<Json> toggleRecurringInvoice(int id) =>
      _post('recurring-invoices/$id/toggle');

  Future<void> deleteRecurringInvoice(int id) =>
      _delete('recurring-invoices/$id');

  // Documents & Quotes Parity
  Future<Json> fetchDocumentTypes() => _get('documents/types');

  Future<Json> fetchDocumentSchema({String type = 'quote', int? id}) =>
      _get('documents/schema', query: {'type': type, 'id': ?id});

  Future<Json> fetchDocumentTemplates({String type = 'quote'}) =>
      _get('documents/templates', query: {'type': type});

  Future<Json> fetchDocumentPrefill({
    required String entityType,
    required int entityId,
    String type = 'quote',
  }) => _get(
    'documents/prefill',
    query: {'entity_type': entityType, 'entity_id': entityId, 'type': type},
  );

  Future<Json> listDocuments({
    String? type,
    String? status,
    String q = '',
    String? partyType,
    int? partyId,
    String? saleAgentId,
    int? dealId,
    int? projectId,
    String? dateFrom,
    String? dateTo,
    String? expiryFrom,
    String? expiryTo,
    String? currency,
    bool expiredOnly = false,
    String sort = 'document_date',
    String dir = 'desc',
    int page = 1,
    int perPage = 20,
  }) => _get(
    'documents',
    query: {
      'page': page,
      'per_page': perPage,
      'sort': sort,
      'dir': dir,
      if (type != null && type.isNotEmpty && type != 'all') 'type': type,
      if (status != null && status.isNotEmpty && status != 'all')
        'status': status,
      if (q.trim().isNotEmpty) 'q': q.trim(),
      if (partyType != null && partyType.isNotEmpty)
        'billing_party_type': partyType,
      'billing_party_id': ?partyId,
      if (saleAgentId != null && saleAgentId.isNotEmpty)
        'sale_agent_id': saleAgentId,
      'deal_id': ?dealId,
      'project_id': ?projectId,
      if (dateFrom != null && dateFrom.isNotEmpty) 'date_from': dateFrom,
      if (dateTo != null && dateTo.isNotEmpty) 'date_to': dateTo,
      if (expiryFrom != null && expiryFrom.isNotEmpty)
        'expiry_from': expiryFrom,
      if (expiryTo != null && expiryTo.isNotEmpty) 'expiry_to': expiryTo,
      if (currency != null && currency.isNotEmpty) 'currency': currency,
      if (expiredOnly) 'expired_only': 1,
    },
  );

  Future<Json> getDocument(int id) => _get('documents/$id');

  Future<Json> createDocument(Json data, {String? idempotencyKey}) => _post(
    'documents',
    data: data,
    options: idempotencyKey == null
        ? null
        : Options(headers: {'Idempotency-Key': idempotencyKey}),
  );

  Future<Json> updateDocument(int id, Json data) =>
      _patch('documents/$id', data: data);

  Future<void> deleteDocument(int id) => _delete('documents/$id');

  Future<Json> documentRecipients(int id) => _get('documents/$id/recipients');

  Future<Json> sendDocument(int id, Json data, {String? idempotencyKey}) =>
      _post(
        'documents/$id/send',
        data: data,
        options: idempotencyKey == null
            ? null
            : Options(headers: {'Idempotency-Key': idempotencyKey}),
      );

  Future<Json> documentActionWithResult(int id, String action, {Json? data}) =>
      _post('documents/$id/actions/$action', data: data);

  Future<List<int>> downloadDocumentPdf(int id, {String? locale}) async {
    final response = await session.call(
      'mobile/documents/$id/actions/pdf',
      query: {if (locale != null && locale.isNotEmpty) 'locale': locale},
      options: Options(responseType: ResponseType.bytes),
    );
    if (response is List<int>) return response;
    if (response is List) return response.whereType<int>().toList();
    return const [];
  }
}

/// Computes canonical onboarding progress (`completed_count`, `total_count`,
/// and `percent`) directly from real server step statuses so the Home
/// Workspace Setup card, Checklist screen, and 9-step Wizard stay in sync.
Json normalizeOnboardingState(Json raw) {
  final steps = [
    for (final s in (raw['steps'] as List? ?? const []))
      if (s is Map) Map<String, dynamic>.from(s),
  ];
  if (steps.isEmpty) {
    final completedCount = (raw['completed_count'] as num?)?.toInt() ?? 0;
    final totalCount = (raw['total_count'] as num?)?.toInt() ?? 0;
    final percent = totalCount > 0
        ? ((completedCount / totalCount) * 100).round()
        : ((raw['percent'] as num?)?.toInt() ?? 0);
    return {
      ...raw,
      'completed_count': completedCount,
      'total_count': totalCount,
      'percent': percent,
    };
  }
  final totalCount = steps.length;
  final completedCount = steps
      .where((s) => s['status']?.toString() == 'completed')
      .length;
  final percent = ((completedCount / totalCount) * 100).round();
  return {
    ...raw,
    'steps': steps,
    'completed_count': completedCount,
    'total_count': totalCount,
    'percent': percent,
  };
}
