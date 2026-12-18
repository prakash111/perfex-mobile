import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'session.dart';

class ExtensionHostContext {
  const ExtensionHostContext({
    required this.session,
    this.openForm,
    this.openRecord,
  });

  final Session session;
  final Future<void> Function(String resource, {Json prefill, int initialStep})?
  openForm;
  final void Function(String resource, Object? id)? openRecord;
}

class ExtensionHostActions {
  const ExtensionHostActions({
    required this.openForm,
    required this.openRecord,
  });

  final Future<void> Function(
    BuildContext context,
    String resource, {
    Json prefill,
    int initialStep,
  })
  openForm;
  final void Function(BuildContext context, String resource, Object? id)
  openRecord;
}

class ExtensionRoute {
  const ExtensionRoute({required this.path, required this.builder});

  final String path;
  final Widget Function(
    BuildContext context,
    Session session,
    Uri uri,
    Map<String, String> params,
  )
  builder;
}

class ExtensionMenuEntry {
  const ExtensionMenuEntry({
    required this.key,
    required this.label,
    required this.icon,
    this.group = 'Insights',
    this.color,
    this.visible,
  });

  final String key;
  final String label;
  final IconData icon;
  final String group;
  final Color? color;
  final bool Function(Session session)? visible;
}

class ExtensionQuickAction {
  const ExtensionQuickAction({
    required this.key,
    required this.label,
    required this.icon,
    required this.onTap,
    this.color,
    this.visible,
  });

  final String key;
  final String label;
  final IconData icon;
  final Color? color;
  final bool Function(Session session)? visible;
  final void Function(BuildContext context, Session session) onTap;
}

class ExtensionRecordAction {
  const ExtensionRecordAction({
    required this.id,
    required this.label,
    required this.icon,
    required this.onTap,
    this.supports,
  });

  final String id;
  final String label;
  final IconData icon;
  final bool Function(Session session, String resource)? supports;
  final void Function(
    BuildContext context,
    ExtensionHostContext host,
    String resource,
    String recordId,
    Json row,
  )
  onTap;
}

class ExtensionRecordSlot {
  const ExtensionRecordSlot({
    required this.id,
    required this.title,
    required this.builder,
    this.supports,
  });

  final String id;
  final String title;
  final bool Function(Session session, String resource)? supports;
  final Widget Function(
    BuildContext context,
    ExtensionHostContext host,
    String resource,
    String recordId,
    Json row,
  )
  builder;
}

class ExtensionFieldHelper {
  const ExtensionFieldHelper({
    required this.id,
    required this.tooltip,
    required this.icon,
    required this.pickText,
    this.supports,
  });

  final String id;
  final String tooltip;
  final IconData icon;
  final bool Function(
    Session session,
    String resource,
    String attribute,
    String fieldType,
  )?
  supports;
  final Future<String?> Function(
    BuildContext context,
    Session session,
    String resource,
    String attribute,
    String? currentText,
  )
  pickText;
}

class ExtensionSectionOverride {
  const ExtensionSectionOverride({
    required this.section,
    required this.builder,
  });

  final String section;
  final Widget Function(BuildContext context, Session session) builder;
}

class ExtensionWidgetSlot {
  const ExtensionWidgetSlot({
    required this.id,
    required this.location,
    required this.builder,
    this.priority = 100,
    this.supports,
  });

  final String id;
  final String location;
  final int priority;
  final bool Function(Session session)? supports;
  final Widget Function(BuildContext context, Session session) builder;
}

class AppExtension {
  const AppExtension({
    required this.id,
    this.isEnabled,
    this.onSessionChanged,
    this.routes = const [],
    this.menuEntries = const [],
    this.quickActions = const [],
    this.recordActions = const [],
    this.recordSlots = const [],
    this.fieldHelpers = const [],
    this.sectionOverrides = const [],
    this.widgetSlots = const [],
  });

  final String id;
  final bool Function(Session session)? isEnabled;
  final Future<void> Function(Session session)? onSessionChanged;
  final List<ExtensionRoute> routes;
  final List<ExtensionMenuEntry> menuEntries;
  final List<ExtensionQuickAction> quickActions;
  final List<ExtensionRecordAction> recordActions;
  final List<ExtensionRecordSlot> recordSlots;
  final List<ExtensionFieldHelper> fieldHelpers;
  final List<ExtensionSectionOverride> sectionOverrides;
  final List<ExtensionWidgetSlot> widgetSlots;
}

/// Generic lazy extension registry so core screens remain isolated from
/// extension packages and never fail when an extension is disabled or absent.
class AppExtensionRegistry extends ChangeNotifier {
  AppExtensionRegistry._();

  static final AppExtensionRegistry instance = AppExtensionRegistry._();

  bool enabled = true;
  ExtensionHostActions? hostActions;
  final Map<String, AppExtension> _extensions = {};
  final Set<String> _loadedLoaders = {};

  void register(AppExtension extension) {
    _extensions[extension.id] = extension;
    notifyListeners();
  }

  void unregister(String id) {
    if (_extensions.remove(id) != null) {
      notifyListeners();
    }
  }

  final Map<String, String> _badges = <String, String>{};

  String? badgeFor(String key) => _badges[key];

  void setBadge(String key, String? label) {
    final next = label?.trim();
    if (next == null || next.isEmpty) {
      if (_badges.remove(key) != null) {
        notifyListeners();
      }
      return;
    }
    if (_badges[key] != next) {
      _badges[key] = next;
      notifyListeners();
    }
  }

  void notifyChanged() => notifyListeners();

  void reset() {
    _extensions.clear();
    _loadedLoaders.clear();
    _badges.clear();
    hostActions = null;
    enabled = true;
    notifyListeners();
  }

  Future<void> ensureLoaded(
    String key,
    Future<void> Function() loader, {
    Session? session,
  }) async {
    if (!enabled) return;
    if (_loadedLoaders.contains(key)) {
      if (session != null) {
        await sync(session);
        notifyListeners();
      }
      return;
    }
    _loadedLoaders.add(key);
    try {
      await loader();
      if (session != null) {
        await sync(session);
      }
      notifyListeners();
    } catch (_) {
      _loadedLoaders.remove(key);
    }
  }

  Future<void> sync(Session session) async {
    if (!enabled) return;
    for (final ext in _extensions.values) {
      try {
        if (ext.onSessionChanged != null) {
          await ext.onSessionChanged!(session);
        }
      } catch (_) {
        // Extension errors must never break core startup or session sync.
      }
    }
  }

  bool _isExtensionActive(AppExtension ext, Session session) {
    if (!enabled) return false;
    try {
      return ext.isEnabled?.call(session) ?? true;
    } catch (_) {
      return false;
    }
  }

  List<GoRoute> routes(
    Session session,
    Page<void> Function(GoRouterState state, Widget child) wrapPage,
  ) {
    final result = <GoRoute>[];
    for (final ext in _extensions.values) {
      for (final route in ext.routes) {
        result.add(
          GoRoute(
            path: route.path,
            pageBuilder: (context, state) => wrapPage(
              state,
              _SafeExtensionBoundary(
                fallback: const Scaffold(body: SizedBox.shrink()),
                builder: (ctx) {
                  if (!_isExtensionActive(ext, session)) {
                    return const Scaffold(body: SizedBox.shrink());
                  }
                  return route.builder(
                    ctx,
                    session,
                    state.uri,
                    state.pathParameters,
                  );
                },
              ),
            ),
          ),
        );
      }
    }
    return result;
  }

  List<ExtensionMenuEntry> menuEntries(Session session) {
    if (!enabled) return const [];
    final items = <ExtensionMenuEntry>[];
    for (final ext in _extensions.values) {
      if (!_isExtensionActive(ext, session)) continue;
      for (final entry in ext.menuEntries) {
        try {
          if (entry.visible?.call(session) ?? true) {
            items.add(entry);
          }
        } catch (_) {}
      }
    }
    return items;
  }

  IconData? menuIcon(String key) {
    if (!enabled) return null;
    for (final ext in _extensions.values) {
      for (final entry in ext.menuEntries) {
        if (entry.key == key) return entry.icon;
      }
    }
    return null;
  }

  String? menuLabel(String key) {
    if (!enabled) return null;
    for (final ext in _extensions.values) {
      for (final entry in ext.menuEntries) {
        if (entry.key == key) return entry.label;
      }
    }
    return null;
  }

  List<ExtensionQuickAction> quickActions(Session session) {
    if (!enabled) return const [];
    final items = <ExtensionQuickAction>[];
    for (final ext in _extensions.values) {
      if (!_isExtensionActive(ext, session)) continue;
      for (final action in ext.quickActions) {
        try {
          if (action.visible?.call(session) ?? true) {
            items.add(action);
          }
        } catch (_) {}
      }
    }
    return items;
  }

  List<ExtensionRecordAction> recordActions(Session session, String resource) {
    if (!enabled) return const [];
    final items = <ExtensionRecordAction>[];
    for (final ext in _extensions.values) {
      if (!_isExtensionActive(ext, session)) continue;
      for (final action in ext.recordActions) {
        try {
          if (action.supports?.call(session, resource) ?? true) {
            items.add(action);
          }
        } catch (_) {}
      }
    }
    return items;
  }

  List<ExtensionRecordSlot> recordSlots(Session session, String resource) {
    if (!enabled) return const [];
    final items = <ExtensionRecordSlot>[];
    for (final ext in _extensions.values) {
      if (!_isExtensionActive(ext, session)) continue;
      for (final slot in ext.recordSlots) {
        try {
          if (slot.supports?.call(session, resource) ?? true) {
            items.add(slot);
          }
        } catch (_) {}
      }
    }
    return items;
  }

  Widget? buildRecordSlot(
    ExtensionRecordSlot slot,
    BuildContext context,
    ExtensionHostContext host,
    String resource,
    String recordId,
    Json row,
  ) {
    if (!enabled) return null;
    return _SafeExtensionBoundary(
      fallback: const SizedBox.shrink(),
      builder: (ctx) => slot.builder(ctx, host, resource, recordId, row),
    );
  }

  ExtensionFieldHelper? fieldHelper(
    Session session,
    String resource,
    String attribute,
    String fieldType,
  ) {
    if (!enabled) return null;
    for (final ext in _extensions.values) {
      if (!_isExtensionActive(ext, session)) continue;
      for (final helper in ext.fieldHelpers) {
        try {
          if (helper.supports?.call(session, resource, attribute, fieldType) ??
              false) {
            return helper;
          }
        } catch (_) {}
      }
    }
    return null;
  }

  Widget? sectionOverride(
    String section,
    BuildContext context,
    Session session,
  ) {
    if (!enabled) return null;
    for (final ext in _extensions.values) {
      if (!_isExtensionActive(ext, session)) continue;
      for (final item in ext.sectionOverrides) {
        if (item.section == section) {
          return _SafeExtensionBoundary(
            fallback: null,
            builder: (ctx) => item.builder(ctx, session),
          );
        }
      }
    }
    return null;
  }

  List<Widget> widgetSlots(
    String location,
    BuildContext context,
    Session session,
  ) {
    if (!enabled) return const [];
    final matched = <ExtensionWidgetSlot>[];
    for (final ext in _extensions.values) {
      if (!_isExtensionActive(ext, session)) continue;
      for (final slot in ext.widgetSlots) {
        if (slot.location != location) continue;
        try {
          if (slot.supports?.call(session) ?? true) {
            matched.add(slot);
          }
        } catch (_) {}
      }
    }
    matched.sort((a, b) => a.priority.compareTo(b.priority));
    return [
      for (final slot in matched)
        _SafeExtensionBoundary(
          fallback: const SizedBox.shrink(),
          builder: (ctx) => slot.builder(ctx, session),
        ),
    ];
  }

  Widget? resolveExtensionRoute(
    BuildContext context,
    Session session,
    Uri uri,
    Map<String, String> params,
  ) {
    if (!enabled) return null;
    final routePath = uri.path;
    final candidatePaths = <String>[
      routePath,
      if (params['id'] != null && params['sub'] != null)
        '/ext/${params['id']}/${params['sub']}',
      if (params['id'] != null) '/ext/${params['id']}',
    ];
    final activeExtensions = [
      for (final ext in _extensions.values)
        if (_isExtensionActive(ext, session)) ext,
    ];
    for (final target in candidatePaths) {
      for (final ext in activeExtensions) {
        for (final route in ext.routes) {
          if (route.path == target) {
            return _SafeExtensionBoundary(
              fallback: null,
              builder: (ctx) => route.builder(ctx, session, uri, params),
            );
          }
        }
      }
    }
    return null;
  }
}

class _SafeExtensionBoundary extends StatelessWidget {
  const _SafeExtensionBoundary({required this.builder, required this.fallback});

  final Widget Function(BuildContext context) builder;
  final Widget? fallback;

  @override
  Widget build(BuildContext context) {
    try {
      return builder(context);
    } catch (_) {
      return fallback ?? const SizedBox.shrink();
    }
  }
}
