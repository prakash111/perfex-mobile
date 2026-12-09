import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/form.dart';
import '../../app/navigation.dart';
import '../../app/quote_wizard_screen.dart';
import '../../app/theme.dart';
import '../../core/core_settings_repository.dart';
import '../../core/extension_registry.dart';
import '../../core/module_visibility.dart';
import '../../core/session.dart';
import '../../data/repository.dart';
import '../../shared/app_link_opener.dart';
import '../../shared/app_scaffold.dart';
import '../../shared/quick_create_controller.dart';
import '../../shared/surfaces.dart';
import '../../shared/widgets.dart';
import 'core_settings_menu_screen.dart';
import 'mobile_parity_client.dart';

IconData parityIcon(String? icon) => switch (icon) {
  'sparkles' => Icons.auto_awesome_outlined,
  'home' => Icons.home_outlined,
  'funnel' => Icons.filter_alt_outlined,
  'briefcase' => Icons.work_outline,
  'user' => Icons.person_outline,
  'folder' => Icons.folder_outlined,
  'building-office' => Icons.business_outlined,
  'inbox' => Icons.inbox_outlined,
  'ticket' => Icons.confirmation_number_outlined,
  'check-circle' => Icons.task_alt_outlined,
  'calendar' => Icons.calendar_today_outlined,
  'calculator' => Icons.calculate_outlined,
  'document-text' => Icons.description_outlined,
  'document-currency-dollar' => Icons.receipt_long_outlined,
  'banknotes' => Icons.payments_outlined,
  'receipt-percent' => Icons.receipt_outlined,
  'document-minus' => Icons.note_outlined,
  'archive-box' => Icons.inventory_2_outlined,
  'bolt' => Icons.bolt_outlined,
  'users' => Icons.group_outlined,
  'chart-bar' => Icons.bar_chart_outlined,
  'cog-6-tooth' => Icons.settings_outlined,
  'arrow-path' || 'arrow-path-rounded-square' => Icons.autorenew_outlined,
  _ => Icons.apps_outlined,
};

const Map<String, String> _webSettingsFallbackPaths = {
  'web_forms': '/admin/web-forms',
  'lead_forms': '/admin/web-forms/lead',
  'translator': '/admin/settings/translator',
  'updater': '/admin/settings/updater',
  'privacy': '/admin/settings/privacy',
  'frontend': '/admin/settings/frontend',
  'webhooks': '/admin/settings/webhooks',
  'einvoicing': '/admin/settings/einvoicing',
  'verifactu': '/admin/settings/verifactu',
  'integrations': '/admin/user/connected-accounts',
};

void openParityModule(BuildContext context, Session session, String key) {
  final canonical = ModuleVisibility.canonicalKey(key);
  final visibility = session.moduleVisibility;
  if (key == 'settings_deals') {
    if (!visibility.isVisible('deals', ModuleSection.any)) {
      context.push('/unavailable');
      return;
    }
    context.push('/ext/parity/settings/deals');
    return;
  }
  if (key == 'settings_billing') {
    if (!visibility.isSettingsPageVisible('billing')) {
      context.push('/unavailable');
      return;
    }
    unawaited(
      AppLinkOpener.openCrmPath(
        context,
        session,
        '/admin/settings/billing',
        title: 'Billing',
      ),
    );
    return;
  }
  if (!visibility.isVisible(canonical, ModuleSection.any)) {
    context.push('/unavailable');
    return;
  }
  switch (canonical) {
    case 'payments':
      context.push('/more/ext/parity/payments');
      return;
    case 'documents':
      context.push('/more/ext/parity/documents');
      return;
    case 'users':
      context.push('/more/ext/parity/users');
      return;
    case 'automations':
      context.push('/more/ext/parity/automations');
      return;
    case 'onboarding':
      context.push('/ext/parity/onboarding');
      return;
    case 'profile':
      context.push('/ext/parity/profile');
      return;
    case 'settings':
      context.push('/ext/parity/settings');
      return;
    case 'inbox':
      context.push('/more/ext/parity/inbox');
      return;
    case 'recurring_invoices':
    case 'recurring_expenses':
      context.push('/more/ext/parity/schema?module=$canonical');
      return;
    case 'ai_assistant':
      context.push('/more/ai');
      return;
    case 'home':
      context.go('/');
      return;
    case 'leads':
    case 'tasks':
    case 'invoices':
      context.go('/$canonical');
      return;
    case 'notifications':
      context.push('/notifications');
      return;
    default:
      final encoded = Uri.encodeComponent(canonical);
      final item = visibility.itemFor(canonical);
      final inCoreMenu = session.menu.any(
        (row) => ModuleVisibility.canonicalKey(row.name) == canonical,
      );
      if (inCoreMenu ||
          const {
            'calendar',
            'reports',
            'inventory',
            'billing_items',
          }.contains(canonical)) {
        context.push('/more/$encoded');
      } else if (_webSettingsFallbackPaths[canonical] case final webPath?) {
        unawaited(
          AppLinkOpener.openCrmPath(
            context,
            session,
            webPath,
            title: item?.label ?? canonical,
          ),
        );
      } else if (item?.supportsSchema == true &&
          !ModuleVisibility.isKnownUnsupportedModule(canonical)) {
        context.push('/more/ext/parity/schema?module=$encoded');
      } else {
        context.push('/unavailable');
      }
  }
}

class WorkspaceSwitcherButton extends StatelessWidget {
  const WorkspaceSwitcherButton({
    required this.session,
    this.compact = false,
    super.key,
  });

  final Session session;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final state = MobileParityState.instance;
    final workspaceName = state.workspace?['name']?.toString() ?? session.name;
    return Semantics(
      button: true,
      label: 'Switch workspace ($workspaceName)',
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () => WorkspaceSwitcherSheet.show(context, session),
        child: Container(
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 8 : 10,
            vertical: 3,
          ),
          decoration: BoxDecoration(
            color: colors.onPrimary.withValues(alpha: .16),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 4,
            children: [
              Flexible(
                child: Text(
                  workspaceName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colors.onPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Icon(
                Icons.keyboard_arrow_down_rounded,
                size: 16,
                color: colors.onPrimary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class WorkspaceSwitcherSheet extends StatefulWidget {
  const WorkspaceSwitcherSheet({required this.session, super.key});

  final Session session;

  static Future<void> show(BuildContext context, Session session) =>
      showAppSheet<void>(
        context: context,
        builder: (_) => WorkspaceSwitcherSheet(session: session),
      );

  @override
  State<WorkspaceSwitcherSheet> createState() => _WorkspaceSwitcherSheetState();
}

class _WorkspaceSwitcherSheetState extends State<WorkspaceSwitcherSheet> {
  final _urlController = TextEditingController();
  String? _error;
  bool _switching = false;

  @override
  void dispose() {
    _urlController.dispose();
    super.dispose();
  }

  Future<void> _switchToServer(String serverUrl) async {
    setState(() {
      _switching = true;
      _error = null;
    });
    try {
      MobileParityState.instance.clearRuntimeCaches();
      await widget.session.switchWorkspace(nextServer: serverUrl);
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _switching = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = MobileParityState.instance;
    final ws = state.workspace;
    final saved = state.savedWorkspaces;
    final currency =
        ws?['currency']?.toString() ??
        widget.session.bootstrap['currency']?.toString() ??
        'USD';

    return AppSheetFrame(
      title: 'Workspaces & Server',
      icon: Icons.workspaces_outline,
      footer: TextField(
        controller: _urlController,
        keyboardType: TextInputType.url,
        decoration: InputDecoration(
          labelText: 'Connect another CRM URL',
          hintText: 'https://crm.example.com',
          errorText: _error,
          suffixIcon: IconButton(
            tooltip: 'Connect',
            onPressed: _switching
                ? null
                : () => _switchToServer(_urlController.text),
            icon: _switching
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.arrow_forward),
          ),
        ),
        onSubmitted: _switching ? null : _switchToServer,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          Surface(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 4,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        ws?['name']?.toString() ?? widget.session.name,
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    Pill('Active · $currency', color: zoomTeal),
                  ],
                ),
                Text(
                  widget.session.server,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 6),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    onPressed: () {
                      Navigator.of(context).pop();
                      context.push('/more/ext/parity/profile');
                    },
                    icon: const Icon(Icons.manage_accounts_outlined, size: 18),
                    label: const Text('Profile & Preferences'),
                  ),
                ),
              ],
            ),
          ),
          if (saved.length > 1) ...[
            Text(
              'Saved CRM Workspaces',
              style: Theme.of(context).textTheme.labelLarge,
            ),
            for (final item in saved)
              if (item['server'] != widget.session.server)
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.dns_outlined),
                  title: Text(item['name']?.toString() ?? 'CRM'),
                  subtitle: Text(item['server']?.toString() ?? ''),
                  trailing: const Icon(Icons.swap_horiz),
                  onTap: _switching
                      ? null
                      : () => _switchToServer(item['server'].toString()),
                ),
          ],
        ],
      ),
    );
  }
}

class GlobalQuickCreateButton extends StatelessWidget {
  const GlobalQuickCreateButton({
    required this.session,
    this.heroStyle = false,
    super.key,
  });

  final Session session;
  final bool heroStyle;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: MobileParityState.instance,
      builder: (context, _) {
        final state = MobileParityState.instance;
        if (state.nav != null &&
            state.resolvedQuickCreateItems(session).isEmpty) {
          return const SizedBox.shrink();
        }
        final colors = Theme.of(context).colorScheme;
        if (heroStyle) {
          return IconButton(
            tooltip: 'Quick create',
            style: IconButton.styleFrom(
              backgroundColor: colors.onPrimary.withValues(alpha: .14),
              foregroundColor: colors.onPrimary,
            ),
            icon: const Icon(Icons.add_rounded),
            onPressed: () => GlobalQuickCreateSheet.show(context, session),
          );
        }
        return IconButton(
          tooltip: 'Quick create',
          icon: const Icon(Icons.bolt_outlined),
          onPressed: () => GlobalQuickCreateSheet.show(context, session),
        );
      },
    );
  }
}

class GlobalQuickCreateSheet extends StatefulWidget {
  const GlobalQuickCreateSheet({required this.session, super.key});

  final Session session;

  static Future<void> show(
    BuildContext context,
    Session session, {
    NavigatorState? rootNavigatorOverride,
  }) async {
    final chosen = await QuickCreateController.instance.runSheet<String>(
      context: context,
      rootNavigatorOverride:
          rootNavigatorOverride ?? rootNavigatorKey.currentState,
      debugLabel: 'global_quick_create',
      show: (nav) => showAppSheet<String>(
        context: nav.context,
        allowOverlap: true,
        builder: (_) => GlobalQuickCreateSheet(session: session),
      ),
    );
    if (chosen == null || chosen.isEmpty) return;
    final targetContext = rootNavigatorKey.currentContext ?? context;
    if (!targetContext.mounted) return;
    if (chosen.startsWith('doc:')) {
      final docType = chosen.substring(4).trim();
      unawaited(
        openQuoteWizard(
          targetContext,
          session,
          initialType: docType.isEmpty ? 'quote' : docType,
        ),
      );
      return;
    }
    switch (chosen) {
      case 'quote':
        unawaited(
          openQuoteWizard(targetContext, session, initialType: 'quote'),
        );
      case 'documents':
        final docType = await showDocumentTypePickerSheet(
          targetContext,
          session,
        );
        if (docType != null && targetContext.mounted) {
          unawaited(
            openQuoteWizard(targetContext, session, initialType: docType),
          );
        }
      case 'payments':
        unawaited(
          GoRouter.of(targetContext).push('/ext/parity/payments?create=1'),
        );
      case 'users':
        unawaited(
          GoRouter.of(targetContext).push('/ext/parity/users?create=1'),
        );
      case 'automations':
        unawaited(
          GoRouter.of(targetContext).push('/ext/parity/automations?create=1'),
        );
      default:
        final host = AppExtensionRegistry.instance.hostActions;
        if (host != null && session.menu.any((m) => m.name == chosen)) {
          unawaited(host.openForm(targetContext, chosen));
        } else if (session.menu.any((m) => m.name == chosen)) {
          final nav =
              rootNavigatorKey.currentState ??
              Navigator.of(targetContext, rootNavigator: true);
          final label = switch (chosen) {
            'companies' => 'Company',
            'credit_notes' => 'Credit note',
            _ => pretty(
              chosen.endsWith('s')
                  ? chosen.substring(0, chosen.length - 1)
                  : chosen,
            ),
          };
          unawaited(
            nav.push(
              MaterialPageRoute<Object?>(
                settings: RouteSettings(name: '/wizard/$chosen/new'),
                builder: (_) => RecordWizardScreen(
                  repo: GenericResourceRepository(
                    CrmRepository(session),
                    chosen,
                  ),
                  resourceLabel: label,
                ),
              ),
            ),
          );
        } else {
          unawaited(
            GoRouter.of(
              targetContext,
            ).push('/ext/parity/schema?module=$chosen&create=1'),
          );
        }
    }
  }

  @override
  State<GlobalQuickCreateSheet> createState() => _GlobalQuickCreateSheetState();
}

class _GlobalQuickCreateSheetState extends State<GlobalQuickCreateSheet> {
  @override
  void initState() {
    super.initState();
    final state = MobileParityState.instance;
    if (state.nav == null && !state.loadingNav) {
      unawaited(state.sync(widget.session));
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: MobileParityState.instance,
      builder: (context, _) {
        final state = MobileParityState.instance;
        final items = state.resolvedQuickCreateItems(widget.session);
        final loading = state.loadingNav && state.nav == null && items.isEmpty;
        final roles = state.userRoles.isNotEmpty
            ? state.userRoles
            : widget.session.staffRoles;
        final roleSuffix = roles.isNotEmpty ? ' (${roles.join(', ')})' : '';
        return AppSheetFrame(
          title: 'Quick Create',
          subtitle: 'Global create menu',
          icon: Icons.bolt_rounded,
          footer: OutlinedButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Close'),
          ),
          child: loading
              ? const SkeletonList(shrinkWrap: true, count: 4)
              : items.isEmpty
              ? Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 10,
                    children: [
                      Text(
                        state.navError != null
                            ? 'Could not load quick-create permissions.'
                            : 'No quick-create permissions enabled for your role$roleSuffix.',
                      ),
                      if (state.navError != null)
                        OutlinedButton(
                          onPressed: () => unawaited(
                            state.sync(widget.session, refresh: true),
                          ),
                          child: const Text('Retry'),
                        ),
                    ],
                  ),
                )
              : GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: items.length,
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    mainAxisSpacing: 8,
                    crossAxisSpacing: 8,
                    childAspectRatio: 2.8,
                  ),
                  itemBuilder: (ctx, i) {
                    final item = items[i];
                    final key = item['key']?.toString() ?? '';
                    final docType = item['doc_type']?.toString().trim() ?? '';
                    final popValue = docType.isNotEmpty ? 'doc:$docType' : key;
                    return InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: () => Navigator.of(ctx).pop(popValue),
                      child: Surface(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        child: Row(
                          spacing: 8,
                          children: [
                            Icon(
                              parityIcon(item['icon']?.toString()),
                              size: 20,
                              color: Theme.of(context).colorScheme.primary,
                            ),
                            Expanded(
                              child: Text(
                                item['label']?.toString() ?? key,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        );
      },
    );
  }
}

class ParityMoreScreen extends StatefulWidget {
  const ParityMoreScreen({required this.session, super.key});

  final Session session;

  @override
  State<ParityMoreScreen> createState() => _ParityMoreScreenState();
}

class _ParityMoreScreenState extends State<ParityMoreScreen> {
  String _query = '';

  @override
  void initState() {
    super.initState();
    unawaited(MobileParityState.instance.sync(widget.session));
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        MobileParityState.instance,
        widget.session,
      ]),
      builder: (context, _) {
        final state = MobileParityState.instance;
        final nav = state.nav;
        final visibility = widget.session.moduleVisibility;
        if (state.loadingNav && nav == null) {
          return const SkeletonList();
        }
        if (nav == null) {
          return StatePanel(
            'Could not load workspace menu',
            message: state.navError ?? 'Check connection and retry.',
            action: () => unawaited(state.sync(widget.session, refresh: true)),
          );
        }

        final coreMenuKeys = {
          for (final row in widget.session.menu)
            ModuleVisibility.canonicalKey(row.name),
        };
        final extensionKeys = {
          for (final ext in AppExtensionRegistry.instance.menuEntries(
            widget.session,
          ))
            ModuleVisibility.canonicalKey(ext.key),
        };
        final items = <Map<String, dynamic>>[];
        for (final row in (nav['items'] as List? ?? const [])) {
          if (row is! Map) continue;
          final map = Map<String, dynamic>.from(row);
          final key = map['key']?.toString() ?? '';
          if (!visibility.isVisible(key, ModuleSection.more)) continue;
          final manifestItem =
              visibility.itemFor(key) ?? ModuleManifestItem.fromJson(map);
          if (!ModuleVisibility.isSupportedModule(
            manifestItem,
            coreMenuKeys: coreMenuKeys,
            extensionKeys: extensionKeys,
          )) {
            continue;
          }
          items.add(map);
        }
        final visibleKeys = {
          for (final item in items) item['key']?.toString() ?? '',
        };
        final pins = state.pins
            .where(
              (k) =>
                  visibleKeys.contains(k) &&
                  visibility.isVisible(k, ModuleSection.more),
            )
            .toList();
        final q = _query.trim().toLowerCase();
        final filtered = items.where((item) {
          if (q.isEmpty) return true;
          final label = (item['label'] ?? '').toString().toLowerCase();
          final key = (item['key'] ?? '').toString().toLowerCase();
          return label.contains(q) || key.contains(q);
        }).toList();
        final pinnedItems = [
          for (final pinKey in pins)
            ...filtered.where((i) => i['key'] == pinKey),
        ];
        final groups = [
          for (final g in (nav['groups'] as List? ?? const []))
            if (g is Map) Map<String, dynamic>.from(g),
        ];
        final settingsSections = <({String label, List<Json> entries})>[];
        if (state.settingsSections.isNotEmpty) {
          for (final sec in state.settingsSections) {
            final entries =
                [
                  for (final e in (sec['entries'] as List? ?? const []))
                    if (e is Map) Map<String, dynamic>.from(e),
                ].where((e) {
                  final key = (e['key'] ?? e['id'] ?? '').toString();
                  if (!visibility.isSettingsPageVisible(key)) return false;
                  if (q.isEmpty) return true;
                  final title = (e['label'] ?? '').toString().toLowerCase();
                  final desc = (e['description'] ?? '')
                      .toString()
                      .toLowerCase();
                  return title.contains(q) ||
                      desc.contains(q) ||
                      key.toLowerCase().contains(q) ||
                      'settings'.contains(q);
                }).toList();
            if (entries.isNotEmpty) {
              settingsSections.add((
                label: (sec['label'] ?? '').toString(),
                entries: entries,
              ));
            }
          }
        } else {
          final fallbackEntries = state.settingsPages.where((p) {
            final key = (p['key'] ?? '').toString();
            if (!visibility.isSettingsPageVisible(key)) return false;
            if (q.isEmpty) return true;
            final title = (p['label'] ?? p['title'] ?? '')
                .toString()
                .toLowerCase();
            return title.contains(q) ||
                key.toLowerCase().contains(q) ||
                'settings'.contains(q);
          }).toList();
          if (fallbackEntries.isNotEmpty) {
            settingsSections.add((label: '', entries: fallbackEntries));
          }
        }

        return RefreshIndicator(
          onRefresh: () async {
            await Future.wait([
              widget.session.refreshInventoryAvailability(),
              state.sync(widget.session, refresh: true),
            ]);
          },
          child: ListView(
            padding: EdgeInsets.fromLTRB(
              16,
              10,
              16,
              dockedNavClearance(context),
            ),
            children: [
              Row(
                spacing: 8,
                children: [
                  Expanded(
                    child: SearchField(
                      key: const ValueKey('more-modules-search'),
                      hintText: 'Search modules...',
                      dense: true,
                      debounce: Duration.zero,
                      onChanged: (v) {
                        if (_query != v) {
                          setState(() => _query = v);
                        }
                      },
                    ),
                  ),
                  IconButton.filledTonal(
                    tooltip: 'Global CRM Search',
                    icon: const Icon(Icons.manage_search_rounded),
                    onPressed: () => context.push('/ext/parity/search'),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              if (filtered.isEmpty && settingsSections.isEmpty)
                StatePanel(
                  q.isEmpty ? 'No modules enabled here' : 'No matching modules',
                  message: q.isEmpty
                      ? 'Ask your workspace administrator to enable modules in Mobile Menu settings.'
                      : 'Try another search term.',
                  icon: Icons.grid_view_outlined,
                ),
              if (pinnedItems.isNotEmpty) ...[
                Text(
                  'Pinned Favorites',
                  style: Theme.of(
                    context,
                  ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 8),
                _ModuleGrid(
                  items: pinnedItems,
                  pins: pins,
                  onOpen: (key) =>
                      openParityModule(context, widget.session, key),
                  onTogglePin: (key) => state.togglePin(widget.session, key),
                ),
                const SizedBox(height: 16),
              ],
              for (final group in groups) ...[
                if (filtered
                    .where((i) => i['group'] == group['key'])
                    .isNotEmpty) ...[
                  Text(
                    group['label']?.toString() ?? '',
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 8),
                  _ModuleGrid(
                    items: filtered
                        .where((i) => i['group'] == group['key'])
                        .toList(),
                    pins: pins,
                    onOpen: (key) =>
                        openParityModule(context, widget.session, key),
                    onTogglePin: (key) => state.togglePin(widget.session, key),
                  ),
                  const SizedBox(height: 16),
                ],
              ],
              if (settingsSections.isNotEmpty) ...[
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Settings',
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () => context.push('/ext/parity/settings'),
                      child: const Text('All Settings'),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                for (final sec in settingsSections) ...[
                  if (sec.label.isNotEmpty) ...[
                    Padding(
                      padding: const EdgeInsets.only(top: 6, bottom: 6),
                      child: Text(
                        sec.label,
                        style: Theme.of(context).textTheme.labelLarge?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                  for (final page in sec.entries)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Surface(
                        padding: EdgeInsets.zero,
                        child: ListTile(
                          leading: Icon(
                            coreSettingsIcon(page['icon']?.toString()),
                          ),
                          title: Text(
                            (page['label'] ?? page['title'] ?? 'Settings')
                                .toString(),
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          subtitle:
                              (page['description'] ?? '')
                                  .toString()
                                  .trim()
                                  .isNotEmpty
                              ? Text(page['description'].toString())
                              : null,
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            spacing: 6,
                            children: [
                              if ((page['badge'] ?? '')
                                  .toString()
                                  .trim()
                                  .isNotEmpty)
                                Pill(page['badge'].toString()),
                              const Icon(Icons.chevron_right),
                            ],
                          ),
                          onTap: () async {
                            final path =
                                page['path']?.toString().trim().isNotEmpty ==
                                    true
                                ? page['path'].toString().trim()
                                : '/admin/settings/${page['key']}';
                            final label =
                                (page['label'] ?? page['title'] ?? 'Settings')
                                    .toString();
                            await AppLinkOpener.openCrmPath(
                              context,
                              widget.session,
                              path,
                              title: label,
                            );
                            if (context.mounted) {
                              unawaited(
                                CoreSettingsRepository.instance.refresh(
                                  widget.session,
                                ),
                              );
                              unawaited(
                                state.loadBillingSettings(
                                  widget.session,
                                  refresh: true,
                                ),
                              );
                            }
                          },
                        ),
                      ),
                    ),
                ],
                const SizedBox(height: 8),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _ModuleGrid extends StatelessWidget {
  const _ModuleGrid({
    required this.items,
    required this.pins,
    required this.onOpen,
    required this.onTogglePin,
  });

  final List<Json> items;
  final List<String> pins;
  final void Function(String key) onOpen;
  final void Function(String key) onTogglePin;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final cols = constraints.maxWidth >= 600 ? 3 : 2;
        final width = (constraints.maxWidth - (cols - 1) * 8) / cols;
        return Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final item in items)
              SizedBox(
                key: ValueKey('more-module-${item['key']}'),
                width: width,
                child: InkWell(
                  borderRadius: BorderRadius.circular(18),
                  onTap: () => onOpen(item['key'].toString()),
                  onLongPress: () => onTogglePin(item['key'].toString()),
                  child: Surface(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    child: Row(
                      spacing: 8,
                      children: [
                        Icon(
                          parityIcon(item['icon']?.toString()),
                          size: 20,
                          color: theme.colorScheme.primary,
                        ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                item['label']?.toString() ?? '',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                  fontSize: 13.5,
                                ),
                              ),
                              if (item['doc_types'] is List &&
                                  (item['doc_types'] as List).isNotEmpty)
                                Text(
                                  (item['doc_types'] as List)
                                      .whereType<Map>()
                                      .map(
                                        (t) => t['plural_label'] ?? t['label'],
                                      )
                                      .where((v) => v != null)
                                      .join(' · '),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        if ((item['badge_count'] as int? ?? 0) > 0)
                          Pill(
                            item['badge_count'].toString(),
                            color: zoomCoral,
                          ),
                        GestureDetector(
                          onTap: () => onTogglePin(item['key'].toString()),
                          child: Icon(
                            pins.contains(item['key'].toString())
                                ? Icons.push_pin
                                : Icons.push_pin_outlined,
                            size: 16,
                            color: pins.contains(item['key'].toString())
                                ? theme.colorScheme.primary
                                : theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class ParityGlobalSearchScreen extends StatefulWidget {
  const ParityGlobalSearchScreen({required this.session, super.key});

  final Session session;

  @override
  State<ParityGlobalSearchScreen> createState() =>
      _ParityGlobalSearchScreenState();
}

class _ParityGlobalSearchScreenState extends State<ParityGlobalSearchScreen> {
  final _controller = TextEditingController();
  Timer? _debounce;
  bool _loading = false;
  String? _error;
  List<Json> _groups = const [];
  final Set<String> _moduleFilter = {};

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _scheduleSearch(String value) {
    _debounce?.cancel();
    if (value.trim().isEmpty) {
      setState(() {
        _groups = const [];
        _error = null;
      });
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 280), _runSearch);
  }

  Future<void> _runSearch() async {
    final q = _controller.text.trim();
    if (q.isEmpty) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await MobileParityClient(
        widget.session,
      ).globalSearch(q, modules: _moduleFilter.toList());
      if (!mounted) return;
      setState(() {
        _groups = [
          for (final g in (res['groups'] as List? ?? const []))
            if (g is Map) Map<String, dynamic>.from(g),
        ];
      });
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final visibility = widget.session.moduleVisibility;
    final filterModules = [
      'leads',
      'deals',
      'contacts',
      'companies',
      'invoices',
      'payments',
      'tasks',
      'tickets',
      'users',
      'automations',
    ].where((k) => visibility.isVisible(k, ModuleSection.search)).toList();
    final visibleGroups = _groups
        .where(
          (g) => visibility.isVisible(
            (g['resource'] ?? g['route_key'] ?? g['key'] ?? '').toString(),
            ModuleSection.search,
          ),
        )
        .toList();
    final filterSet = filterModules.toSet();
    final activeFilters = _moduleFilter.where(filterSet.contains).toSet();
    return AppScaffold(
      title: 'Global search',
      parentRoute: '/more',
      hasInlineSearch: true,
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
            child: SearchField(
              key: const ValueKey('global-search-field'),
              controller: _controller,
              autofocus: true,
              hintText: 'Search CRM modules...',
              debounce: const Duration(milliseconds: 280),
              onChanged: _scheduleSearch,
              onCleared: () => _scheduleSearch(''),
              onSubmitted: (_) => _runSearch(),
            ),
          ),
          if (_loading) const LinearProgressIndicator(minHeight: 2),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Row(
              spacing: 6,
              children: [
                FilterChip(
                  label: const Text('All modules'),
                  selected: activeFilters.isEmpty,
                  onSelected: (_) {
                    setState(() => _moduleFilter.clear());
                    unawaited(_runSearch());
                  },
                ),
                for (final key in filterModules)
                  FilterChip(
                    label: Text(key),
                    selected: activeFilters.contains(key),
                    onSelected: (selected) {
                      setState(() {
                        if (selected) {
                          _moduleFilter.add(key);
                        } else {
                          _moduleFilter.remove(key);
                        }
                      });
                      unawaited(_runSearch());
                    },
                  ),
              ],
            ),
          ),
          Expanded(
            child: _error != null
                ? StatePanel(
                    'Search failed',
                    message: _error,
                    action: _runSearch,
                  )
                : visibleGroups.isEmpty
                ? StatePanel(
                    _controller.text.trim().isEmpty
                        ? 'Search across CRM'
                        : 'No matching records',
                    message: _controller.text.trim().isEmpty
                        ? (filterModules.isEmpty
                              ? 'Search results appear when modules are enabled for mobile search.'
                              : 'Find records across ${filterModules.take(5).join(', ')}.')
                        : 'Try another keyword or clear module filters.',
                    icon: Icons.manage_search_rounded,
                  )
                : ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      for (final group in visibleGroups) ...[
                        Padding(
                          padding: const EdgeInsets.only(bottom: 6, top: 8),
                          child: Text(
                            group['label']?.toString() ?? '',
                            style: Theme.of(context).textTheme.labelLarge,
                          ),
                        ),
                        for (final item
                            in (group['items'] as List? ?? const []))
                          if (item is Map)
                            RecordTile(
                              title: item['title']?.toString() ?? '',
                              subtitle: item['subtitle']?.toString() ?? '',
                              trailing:
                                  item['formatted_total']?.toString() != null &&
                                      item['formatted_total']
                                          .toString()
                                          .isNotEmpty
                                  ? Text(
                                      item['formatted_total'].toString(),
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    )
                                  : null,
                              onTap: () {
                                final mod = item['route_key']?.toString() ?? '';
                                if (!visibility.isVisible(
                                  mod,
                                  ModuleSection.any,
                                )) {
                                  context.push('/unavailable');
                                  return;
                                }
                                final id = item['id'];
                                switch (mod) {
                                  case 'payments':
                                    context.push('/ext/parity/payments?id=$id');
                                  case 'users':
                                    context.push('/ext/parity/users?id=$id');
                                  case 'automations':
                                    context.push(
                                      '/ext/parity/automations?id=$id',
                                    );
                                  default:
                                    context.push('/resources/$mod/$id');
                                }
                              },
                            ),
                      ],
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}
