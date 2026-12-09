import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../data/repository.dart';

enum ModuleSection {
  any,
  bottomBar,
  more,
  dashboard,
  quickCreate,
  search,
  relatedTabs,
  notifications,
  ai,
}

class ModuleManifestItem {
  const ModuleManifestItem({
    required this.key,
    required this.label,
    required this.icon,
    required this.routeKey,
    required this.order,
    required this.enabled,
    required this.locked,
    required this.status,
    required this.sections,
    required this.permissions,
    this.group = 'operations',
    this.groupLabel = 'Tools & Administration',
    this.lockReason,
    this.requires = const [],
    this.dependents = const [],
    this.badgeCount = 0,
    this.pinned = false,
    this.viewMode = 'native',
    this.supportsSchema = false,
    this.supportsBoard = false,
    this.supportsBottomBar = true,
  });

  final String key;
  final String label;
  final String icon;
  final String routeKey;
  final int order;
  final bool enabled;
  final bool locked;
  final String status;
  final String group;
  final String groupLabel;
  final String? lockReason;
  final Map<ModuleSection, bool> sections;
  final Map<String, bool> permissions;
  final List<String> requires;
  final List<String> dependents;
  final int badgeCount;
  final bool pinned;
  final String viewMode;
  final bool supportsSchema;
  final bool supportsBoard;
  final bool supportsBottomBar;

  factory ModuleManifestItem.fromJson(Map<String, dynamic> json) {
    final rawSections = json['sections'] is Map
        ? Map<String, dynamic>.from(json['sections'] as Map)
        : const <String, dynamic>{};
    final sections = <ModuleSection, bool>{};
    for (final s in ModuleSection.values) {
      if (s == ModuleSection.any) continue;
      sections[s] = rawSections.containsKey(s.name)
          ? rawSections[s.name] == true
          : (json['enabled'] ?? true) == true;
    }

    final rawPerms = json['permissions'] is Map
        ? Map<String, dynamic>.from(json['permissions'] as Map)
        : const <String, dynamic>{};
    final perms = <String, bool>{
      'view_any': rawPerms['view_any'] != false,
      'create': rawPerms['create'] == true,
      'update': rawPerms['update'] == true,
      'delete': rawPerms['delete'] == true,
    };

    final deps = json['dependencies'] is Map
        ? Map<String, dynamic>.from(json['dependencies'] as Map)
        : const <String, dynamic>{};

    return ModuleManifestItem(
      key: ModuleVisibility.canonicalKey((json['key'] ?? '').toString()),
      label: (json['label'] ?? '').toString(),
      icon: (json['icon'] ?? 'squares-2x2').toString(),
      routeKey: (json['route_key'] ?? json['key'] ?? '').toString(),
      order: (json['order'] as num?)?.toInt() ?? 0,
      enabled: json['enabled'] != false,
      locked: json['locked'] == true,
      status: (json['status'] ?? 'everywhere').toString(),
      group: (json['group'] ?? 'operations').toString(),
      groupLabel: (json['group_label'] ?? 'Tools & Administration').toString(),
      lockReason: json['lock_reason']?.toString(),
      sections: sections,
      permissions: perms,
      requires: [
        for (final r in (deps['requires'] as List? ?? const [])) r.toString(),
      ],
      dependents: [
        for (final d in (deps['dependents'] as List? ?? const [])) d.toString(),
      ],
      badgeCount: (json['badge_count'] as num?)?.toInt() ?? 0,
      pinned: json['pinned'] == true,
      viewMode: (json['view_mode'] ?? 'native').toString(),
      supportsSchema: json['supports_schema'] == true,
      supportsBoard: json['supports_board'] == true,
      supportsBottomBar: json['supports_bottom_bar'] != false,
    );
  }
}

/// Central gate queried by every UI surface in Perfex Mobile to determine
/// whether a module is enabled and visible in a given surface.
class ModuleVisibility {
  ModuleVisibility._({
    required this.hasManifest,
    required Map<String, ModuleManifestItem> modules,
    required List<ModuleManifestItem> bottomBar,
  }) : _modules = modules,
       _bottomBar = bottomBar;

  factory ModuleVisibility.fromSessionData({
    required Map<String, dynamic> bootstrap,
    Map<String, dynamic>? navManifest,
  }) {
    final rawModules =
        (navManifest?['modules'] is List &&
            (navManifest!['modules'] as List).isNotEmpty)
        ? navManifest['modules'] as List
        : (bootstrap['modules'] is List ? bootstrap['modules'] as List : null);

    if (rawModules == null || rawModules.isEmpty) {
      return ModuleVisibility._legacyFallback(bootstrap);
    }

    final map = <String, ModuleManifestItem>{};
    for (final raw in rawModules) {
      if (raw is! Map) continue;
      final item = ModuleManifestItem.fromJson(Map<String, dynamic>.from(raw));
      if (item.key.isNotEmpty) {
        map[item.key] = item;
      }
    }

    final rawBar = navManifest?['bottom_bar'] is List
        ? navManifest!['bottom_bar'] as List
        : (bootstrap['bottom_bar'] is List
              ? bootstrap['bottom_bar'] as List
              : const []);

    final bar = <ModuleManifestItem>[];
    for (final raw in rawBar) {
      if (raw is! Map) continue;
      final key = canonicalKey((raw['key'] ?? '').toString());
      final resolved =
          map[key] ??
          ModuleManifestItem.fromJson(Map<String, dynamic>.from(raw));
      if (resolved.key.isNotEmpty &&
          !resolved.locked &&
          resolved.enabled &&
          (resolved.sections[ModuleSection.bottomBar] ?? false)) {
        bar.add(resolved);
      }
      if (bar.length >= 4) break;
    }

    return ModuleVisibility._(
      hasManifest: true,
      modules: map,
      bottomBar: List<ModuleManifestItem>.unmodifiable(bar),
    );
  }

  factory ModuleVisibility._legacyFallback(Map<String, dynamic> bootstrap) {
    final features = bootstrap['features'];
    final invAvailable = features is Map
        ? features['inventory'] == true
        : false;
    final legacyBar = <ModuleManifestItem>[
      ModuleManifestItem(
        key: 'leads',
        label: 'Leads',
        icon: 'funnel',
        routeKey: 'leads',
        order: 1,
        enabled: true,
        locked: false,
        status: 'everywhere',
        sections: {
          for (final s in ModuleSection.values)
            if (s != ModuleSection.any) s: true,
        },
        permissions: const {'view_any': true},
      ),
      ModuleManifestItem(
        key: 'tasks',
        label: 'Tasks',
        icon: 'check-circle',
        routeKey: 'tasks',
        order: 2,
        enabled: true,
        locked: false,
        status: 'everywhere',
        sections: {
          for (final s in ModuleSection.values)
            if (s != ModuleSection.any) s: true,
        },
        permissions: const {'view_any': true},
      ),
      ModuleManifestItem(
        key: 'invoices',
        label: 'Invoices',
        icon: 'document-currency-dollar',
        routeKey: 'invoices',
        order: 3,
        enabled: true,
        locked: false,
        status: 'everywhere',
        sections: {
          for (final s in ModuleSection.values)
            if (s != ModuleSection.any) s: true,
        },
        permissions: const {'view_any': true},
      ),
    ];

    final map = <String, ModuleManifestItem>{
      for (final item in legacyBar) item.key: item,
      'inventory': ModuleManifestItem(
        key: 'inventory',
        label: 'Inventory',
        icon: 'archive-box',
        routeKey: 'inventory',
        order: 99,
        enabled: invAvailable,
        locked: false,
        status: invAvailable ? 'everywhere' : 'hidden',
        sections: {
          for (final s in ModuleSection.values)
            if (s != ModuleSection.any) s: invAvailable,
        },
        permissions: {'view_any': invAvailable},
      ),
    };

    return ModuleVisibility._(
      hasManifest: false,
      modules: map,
      bottomBar: legacyBar,
    );
  }

  final bool hasManifest;
  final Map<String, ModuleManifestItem> _modules;
  final List<ModuleManifestItem> _bottomBar;

  static const Set<String> _lockedKeys = {
    'home',
    'more',
    'profile',
    'notifications',
  };

  static const Map<String, String> _aliases = {
    'dashboard': 'home',
    'quote': 'documents',
    'quotes': 'documents',
    'invoices-list': 'invoices',
    'invoices-payments': 'payments',
    'expenses-list': 'expenses',
    'credit-notes': 'credit_notes',
    'billing-items': 'billing_items',
    'billing': 'billing_items',
    'recurring-invoices': 'recurring_invoices',
    'recurring-expenses': 'recurring_expenses',
    'knowledge-base': 'knowledge_articles',
    'knowledgebase': 'knowledge_articles',
    'ai': 'ai_assistant',
    'ai-assistant': 'ai_assistant',
    'ai-history': 'ai_assistant',
    'conversations': 'inbox',
    'web-forms': 'web_forms',
    'lead-forms': 'lead_forms',
    'dashboard-widgets': 'dashboard_widgets',
  };

  static String canonicalKey(String raw) {
    final trimmed = raw.trim().toLowerCase();
    if (trimmed.isEmpty) return '';
    if (_aliases.containsKey(trimmed)) return _aliases[trimmed]!;
    final underscored = trimmed.replaceAll('-', '_');
    return _aliases[underscored] ?? underscored;
  }

  /// True when the module is locked, or enabled and visible in [section].
  bool isVisible(
    String moduleKey, [
    ModuleSection section = ModuleSection.any,
  ]) {
    final key = canonicalKey(moduleKey);
    if (key.isEmpty || _lockedKeys.contains(key)) return true;

    final entry = _modules[key];
    if (!hasManifest) {
      if (key == 'inventory') {
        return entry?.enabled == true;
      }
      return true;
    }

    if (entry == null) {
      // Locked settings fallback for admins only when explicitly present;
      // otherwise hidden/unentitled modules stay hidden.
      return false;
    }
    if (entry.locked) return true;
    if (!entry.enabled) return false;
    if (section == ModuleSection.any) {
      return entry.sections.values.any((v) => v);
    }
    return entry.sections[section] ?? false;
  }

  bool isEnabled(String moduleKey) => isVisible(moduleKey, ModuleSection.any);

  /// Whether a settings page configures a visible module (or global settings).
  bool isSettingsPageVisible(String pageKey) {
    final key = pageKey.trim().toLowerCase().replaceAll('-', '_');
    if (key.isEmpty) return isVisible('settings', ModuleSection.any);
    if (key.contains('deal') || key == 'pipelines') {
      return isVisible('deals', ModuleSection.any);
    }
    if (key == 'billing' ||
        key == 'taxes' ||
        key == 'payment_methods' ||
        key == 'currencies' ||
        key.contains('invoice')) {
      return isVisible('invoices', ModuleSection.any) ||
          isVisible('payments', ModuleSection.any) ||
          isVisible('billing_items', ModuleSection.any) ||
          isVisible('documents', ModuleSection.any);
    }
    if (key == 'lead_forms' || key == 'leads') {
      return isVisible('lead_forms', ModuleSection.any) ||
          isVisible('leads', ModuleSection.any);
    }
    if (key == 'web_forms') {
      return itemFor('web_forms') != null
          ? isVisible('web_forms', ModuleSection.any)
          : isVisible('settings', ModuleSection.any);
    }
    if (key == 'tickets' || key == 'support') {
      return isVisible('tickets', ModuleSection.any);
    }
    if (key == 'projects') return isVisible('projects', ModuleSection.any);
    if (key == 'tasks') return isVisible('tasks', ModuleSection.any);
    if (key == 'ai' || key == 'ai_assistant') {
      return isVisible('ai_assistant', ModuleSection.any);
    }
    if (key == 'inventory') return isVisible('inventory', ModuleSection.any);
    if (key == 'automations') {
      return isVisible('automations', ModuleSection.any);
    }
    return isVisible('settings', ModuleSection.any);
  }

  bool hasPermission(String moduleKey, [String ability = 'view_any']) {
    final entry = _modules[canonicalKey(moduleKey)];
    if (entry == null) return true;
    return entry.permissions[ability] ?? false;
  }

  ModuleManifestItem? itemFor(String moduleKey) =>
      _modules[canonicalKey(moduleKey)];

  List<ModuleManifestItem> get allModules =>
      List<ModuleManifestItem>.unmodifiable(_modules.values);

  static const Set<String> _supportedNativeModules = {
    'home',
    'more',
    'profile',
    'notifications',
    'settings',
    'leads',
    'deals',
    'contacts',
    'companies',
    'projects',
    'tasks',
    'tickets',
    'documents',
    'invoices',
    'expenses',
    'credit_notes',
    'knowledge_articles',
    'billing_items',
    'payments',
    'users',
    'automations',
    'onboarding',
    'inbox',
    'recurring_invoices',
    'recurring_expenses',
    'calendar',
    'reports',
    'inventory',
    'ai_assistant',
  };

  static const Set<String> _unsupportedWebAdminModules = {
    'web_forms',
    'lead_forms',
    'support_connect',
    'updater',
    'localeswitcher',
    'locale_switcher',
    'frontend',
    'privacy',
    'signing',
    'translator',
    'webhooks',
    'einvoicing',
    'verifactu',
    'integrations',
    'customer_statements',
  };

  /// True when [moduleKey] is a web/admin-only or internal module without a
  /// standalone mobile module screen or schema endpoint.
  static bool isKnownUnsupportedModule(String moduleKey) =>
      _unsupportedWebAdminModules.contains(canonicalKey(moduleKey));

  /// True when [item] is backed by a native/parity screen, schema endpoint,
  /// core bootstrap menu entry, or registered Flutter extension.
  static bool isSupportedModule(
    ModuleManifestItem item, {
    Set<String> coreMenuKeys = const {},
    Set<String> extensionKeys = const {},
  }) {
    final key = canonicalKey(item.key);
    if (key.isEmpty || isKnownUnsupportedModule(key)) return false;
    if (item.supportsSchema) return true;
    if (_supportedNativeModules.contains(key)) return true;
    return coreMenuKeys.contains(key) || extensionKeys.contains(key);
  }

  /// Up to 4 enabled bottom-bar middle modules between Home and More.
  List<ModuleManifestItem> bottomBarModules() => _bottomBar;

  /// Resolves a canonical route for any bottom-bar or More module.
  static String routeForModule(String moduleKey) {
    final key = canonicalKey(moduleKey);
    return switch (key) {
      'home' => '/',
      'leads' => '/leads',
      'tasks' => '/tasks',
      'invoices' => '/invoices',
      'more' => '/more',
      'payments' => '/ext/parity/payments',
      'users' => '/ext/parity/users',
      'automations' => '/ext/parity/automations',
      'onboarding' => '/ext/parity/onboarding',
      'inbox' => '/ext/parity/inbox',
      'recurring_invoices' => '/ext/parity/schema?module=recurring_invoices',
      'recurring_expenses' => '/ext/parity/schema?module=recurring_expenses',
      'ai_assistant' => '/ext/ai',
      'notifications' => '/notifications',
      'profile' => '/ext/parity/profile',
      'settings' => '/ext/parity/settings',
      'reports' => '/more/reports',
      _ => '/more/$key',
    };
  }

  static String fallbackStartRoute(
    String? preferredStartPage,
    ModuleVisibility visibility,
  ) {
    final id = (preferredStartPage ?? '').trim().toLowerCase();
    if (id.isEmpty || id == 'dashboard' || id == 'home') return '/';
    final clean = canonicalKey(id.split('-').first);
    if (!visibility.isVisible(clean, ModuleSection.any)) return '/';
    if (clean == 'leads' || clean == 'tasks' || clean == 'invoices') {
      return '/$clean';
    }
    return routeForModule(clean);
  }

  /// Resolves which module owns a GoRouter URI location, or null for locked shell routes.
  static String? moduleKeyForLocation(Uri uri) {
    final path = uri.path;
    if (path == '/' ||
        path == '/home' ||
        path == '/more' ||
        path == '/notifications' ||
        path == '/search' ||
        path == '/unavailable' ||
        path == '/splash' ||
        path == '/auth' ||
        path == '/server' ||
        path == '/forgot-password' ||
        path == '/push' ||
        path == '/web') {
      return null;
    }

    final segs = uri.pathSegments;
    if (segs.isEmpty) return null;

    final first = segs.first.toLowerCase();
    if (first == 'settings' ||
        path.startsWith('/ext/parity/profile') ||
        path.startsWith('/ext/parity/search') ||
        path == '/ext/parity/settings') {
      return null;
    }
    if (path.startsWith('/ext/parity/settings/deals')) {
      return 'deals';
    }
    if (path.startsWith('/ext/parity/settings/')) {
      return null;
    }
    if (path.startsWith('/ext/parity/documents')) return 'documents';
    if (path.startsWith('/ext/parity/inbox')) return 'inbox';
    if (path.startsWith('/ext/parity/payments')) return 'payments';
    if (path.startsWith('/ext/parity/users')) return 'users';
    if (path.startsWith('/ext/parity/automations')) return 'automations';
    if (path.startsWith('/ext/parity/onboarding')) return 'onboarding';
    if (path.startsWith('/ext/parity/schema')) {
      final mod = uri.queryParameters['module'] ?? '';
      return mod.isEmpty ? null : canonicalKey(mod);
    }
    if (path.startsWith('/ext/ai')) return 'ai_assistant';
    if (first == 'wizard') {
      if (segs.length > 1 && segs[1] == 'quote') return 'documents';
      return null;
    }
    if (first == 'report') return 'reports';
    if (first == 'resources' && segs.length >= 2) {
      return canonicalKey(segs[1]);
    }
    if (first == 'more') {
      if (segs.length >= 2) {
        if (segs[1] == 'ext') {
          return moduleKeyForLocation(
            Uri(path: '/${segs.skip(1).join('/')}', query: uri.query),
          );
        }
        if (segs[1] == 'report') return 'reports';
        return canonicalKey(segs[1]);
      }
      return null;
    }

    return canonicalKey(first);
  }

  static IconData iconForName(String iconName, [String? moduleKey]) {
    final key = canonicalKey(moduleKey ?? '');
    if (key == 'leads') return Icons.people_outline;
    if (key == 'tasks') return Icons.task_alt;
    if (key == 'invoices') return Icons.receipt_long_outlined;
    if (key == 'deals') return Icons.work_outline_rounded;
    if (key == 'contacts') return Icons.contacts_outlined;
    if (key == 'companies') return Icons.apartment_outlined;
    if (key == 'projects') return Icons.folder_outlined;
    if (key == 'tickets') return Icons.confirmation_number_outlined;
    if (key == 'payments') return Icons.payments_outlined;
    if (key == 'expenses') return Icons.receipt_outlined;
    if (key == 'documents') return Icons.description_outlined;
    if (key == 'calendar') return Icons.calendar_today_outlined;
    if (key == 'inventory') return Icons.inventory_2_outlined;
    if (key == 'billing_items') return Icons.sell_outlined;
    if (key == 'credit_notes') return Icons.assignment_return_outlined;
    if (key == 'recurring_invoices' || key == 'recurring_expenses') {
      return Icons.autorenew_rounded;
    }
    if (key == 'knowledge_articles') return Icons.menu_book_outlined;
    if (key == 'automations') return Icons.bolt_outlined;
    if (key == 'users') return Icons.manage_accounts_outlined;
    if (key == 'reports') return Icons.bar_chart_rounded;
    if (key == 'ai_assistant') return Icons.auto_awesome_outlined;
    if (key == 'inbox') return Icons.inbox_outlined;
    if (key == 'onboarding') return Icons.rocket_launch_outlined;

    return switch (iconName.trim().toLowerCase()) {
      'home' => Icons.home_outlined,
      'funnel' => Icons.filter_alt_outlined,
      'briefcase' => Icons.work_outline_rounded,
      'user' || 'users' => Icons.people_outline,
      'folder' => Icons.folder_outlined,
      'building-office' => Icons.apartment_outlined,
      'check-circle' => Icons.task_alt,
      'ticket' => Icons.confirmation_number_outlined,
      'calendar' => Icons.calendar_today_outlined,
      'document-text' => Icons.description_outlined,
      'document-currency-dollar' => Icons.receipt_long_outlined,
      'banknotes' => Icons.payments_outlined,
      'receipt-percent' => Icons.receipt_outlined,
      'document-minus' => Icons.assignment_return_outlined,
      'archive-box' => Icons.inventory_2_outlined,
      'book-open' => Icons.menu_book_outlined,
      'bolt' => Icons.bolt_outlined,
      'chart-bar' => Icons.bar_chart_rounded,
      'sparkles' => Icons.auto_awesome_outlined,
      'inbox' => Icons.inbox_outlined,
      'bell' => Icons.notifications_outlined,
      'user-circle' => Icons.account_circle_outlined,
      'cog-6-tooth' => Icons.settings_outlined,
      _ => Icons.apps_outlined,
    };
  }
}

/// Checks if an API error represents a module hidden in Mobile Menu settings
/// (vs a role-based permission denial).
bool isModuleHiddenInMobileError(Object error) {
  if (error is DioException) {
    final data = error.response?.data;
    if (data is Map &&
        (data['reason']?.toString() == 'module_hidden_in_mobile' ||
            data['code']?.toString() == 'module_hidden_in_mobile')) {
      return true;
    }
    if (error.message?.contains('module_hidden_in_mobile') == true) {
      return true;
    }
  }
  return error is FormatException &&
      error.message.contains('module_hidden_in_mobile');
}

final moduleVisibilityProvider = Provider<ModuleVisibility>((ref) {
  final session = ref.watch(mobileSessionProvider);
  return session.moduleVisibility;
});
