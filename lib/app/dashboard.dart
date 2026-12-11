import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import '../core/extension_registry.dart';
import '../core/module_visibility.dart';
import '../core/session.dart';
import '../extensions/mobile_parity/mobile_parity_client.dart';
import '../shared/module_unavailable_screen.dart';
import '../shared/surfaces.dart';
import '../shared/motion.dart';
import '../data/repository.dart';
import 'dashboard_widgets.dart';
import 'draft_recovery.dart';
import 'navigation.dart';
import 'theme.dart';
import '../shared/widgets.dart';
import '../i18n/app_strings.dart';

List<Json> rowsOf(Object? value) =>
    value is List ? value.whereType<Json>().toList() : const [];
String? labelOf(Object? value) {
  final label = display(value);
  return label.isEmpty || label == '—' ? null : label;
}

class DashboardWorkspace extends StatefulWidget {
  const DashboardWorkspace({
    required this.api,
    required this.clock,
    required this.onReport,
    required this.onRecord,
    required this.onSearch,
    required this.onNotifications,
    required this.actions,
    this.onAddDeal,
    this.onTimer,
    this.onResumeDraft,
    super.key,
  });
  final CrmRepository api;
  final DateTime Function() clock;
  final ValueChanged<String> onReport;
  final void Function(String, Object?) onRecord;
  final VoidCallback onSearch, onNotifications;
  final Map<String, VoidCallback> actions;
  final VoidCallback? onAddDeal, onTimer;
  final void Function(String resource, String draftKey)? onResumeDraft;

  @override
  State<DashboardWorkspace> createState() => _DashboardWorkspaceState();
}

class _DashboardWorkspaceState extends State<DashboardWorkspace> {
  static const sections = ['revenue', 'agenda', 'insights'];
  final data = <String, Json>{};
  final requests = <String, int>{};
  final errors = <String>{};
  final pending = <String>{...sections};
  String period = 'month';
  bool updated = false;
  Map<String, dynamic>? _activeDraft;

  @override
  void initState() {
    super.initState();
    widget.api.session.reportRevision.addListener(_onReportsInvalidated);
    ActiveDraftStore.revision.addListener(_onDraftRevision);
    unawaited(_refreshActiveDraft());
    for (final section in sections) {
      unawaited(load(section));
    }
  }

  @override
  void dispose() {
    widget.api.session.reportRevision.removeListener(_onReportsInvalidated);
    ActiveDraftStore.revision.removeListener(_onDraftRevision);
    super.dispose();
  }

  void _onDraftRevision() {
    unawaited(_refreshActiveDraft());
  }

  Future<void> _refreshActiveDraft() async {
    final draft = await ActiveDraftStore.readActive(widget.api.session.cache);
    if (!mounted) return;
    setState(() => _activeDraft = draft);
  }

  void _onReportsInvalidated() {
    unawaited(refresh());
  }

  Future<void> load(String section, {bool refresh = false}) async {
    final generation = (requests[section] ?? 0) + 1;
    requests[section] = generation;
    if (mounted) {
      setState(() {
        pending.add(section);
        errors.remove(section);
      });
    }
    try {
      await for (final payload in widget.api.watch(
        'flutter/v1/dashboard',
        query: {'section': section, if (section == 'revenue') 'period': period},
        refresh: refresh,
        background: true,
      )) {
        if (!mounted || requests[section] != generation) return;
        if (payload is Json) {
          setState(() => data[section] = payload);
          if (section == 'agenda' && payload['task_attention_count'] is int) {
            widget.api.session.updateTaskAttention(
              payload['task_attention_count'] as int,
            );
          }
        }
      }
    } catch (_) {
      if (mounted && requests[section] == generation) {
        setState(() => errors.add(section));
      }
    } finally {
      if (mounted && requests[section] == generation) {
        setState(() => pending.remove(section));
      }
    }
  }

  Future<void> refresh() async {
    await Future.wait([
      widget.api.session.refreshInventoryAvailability(),
      MobileParityState.instance
          .sync(widget.api.session, refresh: true)
          .catchError((Object _) {}),
      for (final section in sections) load(section, refresh: true),
    ]);
    if (mounted && errors.isEmpty && !widget.api.session.offline) {
      setState(() => updated = true);
    }
  }

  bool _shouldShowActiveDraft(ModuleVisibility visibility) {
    final draft = _activeDraft;
    if (draft == null || widget.onResumeDraft == null) return false;
    final resource = draft['resource']?.toString() ?? '';
    return visibility.isVisible(resource, ModuleSection.any);
  }

  @override
  Widget build(BuildContext context) {
    final session = widget.api.session;
    return ListenableBuilder(
      listenable: Listenable.merge([MobileParityState.instance, session]),
      builder: (context, _) {
        final visibility = session.moduleVisibility;
        return DashboardContent(
          data: data['revenue'] ?? const {},
          agenda: data['agenda'],
          insights: data['insights'],
          pending: pending,
          errors: errors,
          moduleVisibility: visibility,
          onRetry: (section) => unawaited(load(section)),
          onReport: widget.onReport,
          onTask: (id) => widget.onRecord('tasks', id),
          onRecord: widget.onRecord,
          onSearch: widget.onSearch,
          onNotifications: widget.onNotifications,
          onTimer: widget.onTimer,
          staff:
              (session.bootstrap['staff'] as Map?)?['name']?.toString() ??
              session.name,
          locale: session.bootstrap['locale']?.toString(),
          avatar: (session.bootstrap['staff'] as Map?)?['avatar_url']
              ?.toString(),
          hour: widget.clock().hour,
          period: period,
          onPeriod: (next) {
            if (period == next) return;
            setState(() => period = next);
            unawaited(load('revenue'));
          },
          updated: updated,
          onRefresh: refresh,
          actions: widget.actions,
          onAddDeal: widget.onAddDeal,
          extraActions: [
            for (final ext in AppExtensionRegistry.instance.quickActions(
              session,
            ))
              if (ext.key != 'ai-ask' ||
                  (visibility.isVisible('ai_assistant', ModuleSection.ai) &&
                      visibility.isVisible(
                        'ai_assistant',
                        ModuleSection.dashboard,
                      )))
                (ext.label, ext.icon, () => ext.onTap(context, session)),
          ],
          topSlots: [
            if (_shouldShowActiveDraft(visibility))
              _ResumeDraftBanner(
                draft: _activeDraft!,
                onResume: () {
                  final res = _activeDraft!['resource']?.toString() ?? '';
                  final key = _activeDraft!['draft_key']?.toString() ?? '';
                  if (res.isNotEmpty) widget.onResumeDraft!(res, key);
                },
                onDiscard: () {
                  final key = _activeDraft!['draft_key']?.toString() ?? '';
                  if (key.isNotEmpty) {
                    unawaited(
                      ActiveDraftStore.discard(widget.api.session.cache, key),
                    );
                  }
                },
              ),
            ...AppExtensionRegistry.instance.widgetSlots(
              'dashboard_top',
              context,
              session,
            ),
          ],
          heroActionSlots: AppExtensionRegistry.instance.widgetSlots(
            'dashboard_header_action',
            context,
            session,
          ),
          workspaceSwitcherSlot: AppExtensionRegistry.instance
              .widgetSlots('dashboard_header_title', context, session)
              .firstOrNull,
          currency: session.bootstrap['currency']?.toString(),
        );
      },
    );
  }
}

class _ResumeDraftBanner extends StatelessWidget {
  const _ResumeDraftBanner({
    required this.draft,
    required this.onResume,
    required this.onDiscard,
  });

  final Map<String, dynamic> draft;
  final VoidCallback onResume;
  final VoidCallback onDiscard;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final label = draft['label']?.toString().trim() ?? tr('Draft');
    final title = draft['title']?.toString().trim() ?? '';
    final subtitle = title.isEmpty ? label : '$label — $title';
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Surface(
        child: Row(
          children: [
            Icon(Icons.edit_note_rounded, color: scheme.primary),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tr('Resume draft'),
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            TextButton(onPressed: onDiscard, child: Text(tr('Discard'))),
            const SizedBox(width: 4),
            FilledButton.tonal(onPressed: onResume, child: Text(tr('Resume'))),
          ],
        ),
      ),
    );
  }
}

class DashboardContent extends StatelessWidget {
  const DashboardContent({
    required this.data,
    required this.onReport,
    required this.onTask,
    required this.onRefresh,
    this.actions = const {},
    this.extraActions = const [],
    this.topSlots = const [],
    this.heroActionSlots = const [],
    this.workspaceSwitcherSlot,
    this.onAddDeal,
    this.currency,
    this.agenda,
    this.insights,
    this.locale,
    this.avatar,
    this.staff = 'Workspace',
    this.hour = 12,
    this.period = 'month',
    this.onPeriod,
    this.onRecord,
    this.onSearch,
    this.onNotifications,
    this.onTimer,
    this.onRetry,
    this.pending = const {},
    this.errors = const {},
    this.updated = false,
    this.moduleVisibility,
    super.key,
  });
  final Json data;
  final Json? agenda, insights;
  final String? currency, locale, avatar;
  final String staff, period;
  final int hour;
  final ValueChanged<String> onReport;
  final ValueChanged<String>? onTask, onPeriod, onRetry;
  final void Function(String, Object?)? onRecord;
  final Future<void> Function() onRefresh;
  final Map<String, VoidCallback> actions;
  final List<(String, IconData, VoidCallback)> extraActions;
  final List<Widget> topSlots;
  final List<Widget> heroActionSlots;
  final Widget? workspaceSwitcherSlot;
  final VoidCallback? onAddDeal, onSearch, onNotifications, onTimer;
  final Set<String> pending, errors;
  final bool updated;
  final ModuleVisibility? moduleVisibility;

  num? number(Object? value) =>
      value is num ? value : num.tryParse(value?.toString() ?? '');

  Json? get revenue {
    if (data.containsKey('available')) return data;
    final report = rowsOf(data['widgets']).where((item) {
      final totals = item['totals'];
      return totals is Map &&
          (totals.containsKey('sum:total') || totals.containsKey('revenue'));
    }).firstOrNull;
    if (report == null) return null;
    final totals = report['totals'] as Map;
    final chart = report['chart'] as Map?;
    final key = rowsOf(chart?['series']).firstOrNull?['field'];
    return {
      'available': true,
      'currency': (chart?['yFormat'] as Map?)?['currency'] ?? currency,
      'report_id': report['report_id'],
      'invoice_count': totals['count'],
      'revenue': number(totals['sum:total'] ?? totals['revenue']),
      'kpis': {
        'billed': number(totals['sum:total']),
        'paid': number(totals['sum:amount_paid']),
        'outstanding': number(totals['sum:amount_due']),
      },
      'points': [
        for (final row in rowsOf(chart?['data']))
          if (number(row[key]) case final num value) {'value': value},
      ],
    };
  }

  VoidCallback? reportAction(Object? id) =>
      id == null ? null : () => onReport(id.toString());

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = theme.extension<AppColors>()!;
    final visibility = TabVisibility.of(context);
    Widget enter(int index, Widget child) => StaggeredEntrance(
      index: index,
      key: ValueKey((visibility, index)),
      child: child,
    );
    final modVis = moduleVisibility;
    final dashboardWidgetsEnabled =
        modVis == null ||
        modVis.isVisible('dashboard_widgets', ModuleSection.dashboard);
    final showRevenue =
        dashboardWidgetsEnabled &&
        (modVis == null ||
            modVis.isVisible('invoices', ModuleSection.dashboard) ||
            modVis.isVisible('payments', ModuleSection.dashboard));
    final revenueData = showRevenue ? revenue : null;
    final kpis = revenueData?['kpis'] as Map?;
    final report =
        showRevenue &&
            (modVis == null ||
                modVis.isVisible('reports', ModuleSection.dashboard))
        ? reportAction(revenueData?['report_id'])
        : null;
    final rows =
        rowsOf(agenda?['items'] ?? agenda?['due_today'] ?? data['due_today'])
            .where(
              (row) =>
                  modVis == null ||
                  modVis.isVisible(
                    row['resource']?.toString() ?? 'tasks',
                    ModuleSection.dashboard,
                  ),
            )
            .toList();
    final sources = agenda?['sources'] as List?;
    final showAgenda =
        dashboardWidgetsEnabled &&
        (modVis == null ||
            const [
              'tasks',
              'leads',
              'invoices',
              'deals',
              'tickets',
              'projects',
              'calendar',
            ].any((m) => modVis.isVisible(m, ModuleSection.dashboard)));
    final showDealsInsight =
        dashboardWidgetsEnabled &&
        (modVis == null || modVis.isVisible('deals', ModuleSection.dashboard));
    final showTasksInsight =
        dashboardWidgetsEnabled &&
        (modVis == null || modVis.isVisible('tasks', ModuleSection.dashboard));
    final showInsightsSection = showDealsInsight || showTasksInsight;
    final visibleTiles = [
      for (final (label, modKey, icon, color) in [
        (
          'Lead',
          'leads',
          Icons.person_add_alt_outlined,
          theme.colorScheme.primary,
        ),
        (
          'Quote',
          'documents',
          Icons.request_quote_outlined,
          theme.colorScheme.secondary,
        ),
        ('Invoice', 'invoices', Icons.receipt_long_outlined, palette.teal),
        ('Task', 'tasks', Icons.task_alt, palette.amber),
        ('Expense', 'expenses', Icons.payments_outlined, palette.coral),
      ])
        if ((modVis == null ||
                (modVis.isVisible(modKey, ModuleSection.dashboard) &&
                    modVis.isVisible(modKey, ModuleSection.quickCreate))) &&
            actions[label] != null)
          (label, icon, color, actions[label]!),
    ];
    final hasQuickActions = visibleTiles.isNotEmpty || extraActions.isNotEmpty;
    final hasVisibleDashboardSections =
        showRevenue ||
        hasQuickActions ||
        showAgenda ||
        showInsightsSection ||
        topSlots.isNotEmpty;
    final summaryMetrics = <({String label, String value})>[
      if (!showRevenue && showAgenda)
        (label: tr('Due today'), value: '${rows.length}'),
      if (!showRevenue &&
          showDealsInsight &&
          insights?['deals'] is Map &&
          rowsOf((insights?['deals'] as Map)['groups']).isNotEmpty)
        (
          label: tr('Open deals'),
          value: rowsOf((insights!['deals'] as Map)['groups'])
              .fold<int>(
                0,
                (sum, g) => sum + ((g['count'] as num?)?.toInt() ?? 0),
              )
              .toString(),
        ),
      if (!showRevenue &&
          showTasksInsight &&
          insights?['tasks'] is Map &&
          rowsOf((insights?['tasks'] as Map)['groups']).isNotEmpty)
        (
          label: tr('Open tasks'),
          value: rowsOf((insights!['tasks'] as Map)['groups'])
              .fold<int>(
                0,
                (sum, g) => sum + ((g['count'] as num?)?.toInt() ?? 0),
              )
              .toString(),
        ),
    ];
    final account = revenueData?['currency']?.toString() ?? currency;
    final showKpis =
        showRevenue &&
        kpis != null &&
        revenueData?['invoice_count'] != 0 &&
        revenueData?['available'] != false;
    final kpiHeight = 42 + MediaQuery.textScalerOf(context).scale(36);
    return RefreshIndicator(
      onRefresh: onRefresh,
      child: ListView(
        key: const PageStorageKey('dashboard-scroll'),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.only(bottom: dockedNavClearance(context)),
        children: [
          Stack(
            children: [
              Padding(
                padding: EdgeInsets.only(bottom: showKpis ? kpiHeight - 30 : 0),
                child: enter(
                  0,
                  DashboardHero(
                    staff: staff,
                    hour: hour,
                    period: period,
                    avatar: avatar,
                    onPeriod: onPeriod ?? (_) {},
                    onSearch: onSearch ?? () {},
                    onNotifications:
                        moduleVisibility?.isVisible(
                              'notifications',
                              ModuleSection.dashboard,
                            ) ==
                            false
                        ? null
                        : onNotifications ?? () {},
                    unread:
                        (agenda?['unread_count'] ?? data['unread_count'])
                            as int? ??
                        0,
                    payload: revenueData,
                    pending: showRevenue && pending.contains('revenue'),
                    failed: showRevenue && errors.contains('revenue'),
                    updated: updated,
                    onRetry: () => onRetry?.call('revenue'),
                    onReport: report,
                    onCreate:
                        modVis == null ||
                            modVis.isVisible(
                              'invoices',
                              ModuleSection.quickCreate,
                            )
                        ? actions['Invoice']
                        : null,
                    onTimer:
                        modVis == null ||
                            modVis.isVisible('tasks', ModuleSection.any)
                        ? onTimer
                        : null,
                    locale: locale,
                    extraHeaderActions: heroActionSlots,
                    workspaceSwitcher: workspaceSwitcherSlot,
                    showRevenue: showRevenue,
                    summaryMetrics: summaryMetrics,
                  ),
                ),
              ),
              if (kpis != null && showKpis)
                Positioned(
                  bottom: 0,
                  left: 0,
                  right: 0,
                  height: kpiHeight,
                  child: enter(
                    1,
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Row(
                        spacing: 8,
                        children: [
                          for (final (key, label) in [
                            ('billed', 'Total billed'),
                            ('paid', 'Paid on billed'),
                            ('outstanding', 'Outstanding'),
                            ('overdue', 'Overdue'),
                          ])
                            if (number(kpis[key]) case final num value)
                              KpiCard(
                                label,
                                dashboardAmount(value, account, locale),
                                overdue: key == 'overdue',
                                onTap: report,
                              ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 8,
              children: [
                ...topSlots,
                if (hasQuickActions)
                  enter(
                    2,
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 4,
                      children: [
                        const _DashboardHeading('Quick actions'),
                        if (visibleTiles.isNotEmpty)
                          LayoutBuilder(
                            builder: (context, constraints) {
                              if (visibleTiles.length <= 4 &&
                                  constraints.maxWidth >= 320) {
                                return Row(
                                  spacing: 6,
                                  children: [
                                    for (final (label, icon, color, action)
                                        in visibleTiles)
                                      Expanded(
                                        child: QuickActionTile(
                                          label,
                                          icon,
                                          color,
                                          action,
                                        ),
                                      ),
                                  ],
                                );
                              }
                              return SingleChildScrollView(
                                scrollDirection: Axis.horizontal,
                                child: Row(
                                  spacing: 6,
                                  children: [
                                    for (final (label, icon, color, action)
                                        in visibleTiles)
                                      SizedBox(
                                        width: 82,
                                        child: QuickActionTile(
                                          label,
                                          icon,
                                          color,
                                          action,
                                        ),
                                      ),
                                  ],
                                ),
                              );
                            },
                          ),
                        if (extraActions.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              spacing: 6,
                              children: [
                                for (final (label, icon, onTap) in extraActions)
                                  ActionChip(
                                    avatar: Icon(icon, size: 18),
                                    label: Text(trLabel(label)),
                                    onPressed: onTap,
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                if (showAgenda)
                  enter(
                    3,
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 4,
                      children: [
                        const _DashboardHeading('Today'),
                        DashboardCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (agenda == null && pending.contains('agenda'))
                                const DashboardSkeleton()
                              else if (agenda == null &&
                                  errors.contains('agenda'))
                                _DashboardError(
                                  'Could not load today’s agenda.',
                                  () => onRetry?.call('agenda'),
                                )
                              else if (rows.isEmpty &&
                                  sources?.toSet().containsAll({
                                        'tasks',
                                        'leads',
                                        'invoices',
                                      }) ==
                                      true) ...[
                                Text(
                                  tr('All clear'),
                                  style: theme.textTheme.titleMedium,
                                ),
                                Text(
                                  tr(
                                    'No tasks, follow-ups or invoices due today.',
                                  ),
                                ),
                              ] else if (rows.isEmpty)
                                Text(
                                  tr(
                                    'No entries from the available agenda sources.',
                                  ),
                                ),
                              for (final (index, row) in rows.indexed) ...[
                                if (index > 0) const Divider(height: 1),
                                AgendaRow(row, () {
                                  if (row['resource']
                                      case final String resource) {
                                    onRecord?.call(resource, row['id']);
                                  } else {
                                    onTask?.call(row['id'].toString());
                                  }
                                }),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                if (showInsightsSection) ...[
                  const _DashboardHeading('Insights'),
                  if (insights == null && pending.contains('insights'))
                    const DashboardCard(child: DashboardSkeleton())
                  else if (insights == null && errors.contains('insights'))
                    DashboardCard(
                      child: _DashboardError(
                        'Could not load insights.',
                        () => onRetry?.call('insights'),
                      ),
                    ),
                  for (final (i, type, heading, allowed) in [
                    (4, 'deals', 'Open deals by stage', showDealsInsight),
                    (5, 'tasks', 'Open tasks by status', showTasksInsight),
                  ])
                    if (allowed && insights?[type] is Json)
                      enter(
                        i,
                        _InsightCard(
                          heading,
                          rowsOf((insights![type] as Json)['groups']),
                          donut: type == 'tasks',
                          emptyMessage: type == 'deals'
                              ? tr('No open deals')
                              : tr('No open tasks'),
                          emptyActionLabel: type == 'deals'
                              ? 'Add deal'
                              : 'Add task',
                          onEmptyAction: type == 'deals'
                              ? (modVis == null ||
                                        modVis.isVisible(
                                          'deals',
                                          ModuleSection.quickCreate,
                                        )
                                    ? onAddDeal
                                    : null)
                              : (modVis == null ||
                                        modVis.isVisible(
                                          'tasks',
                                          ModuleSection.quickCreate,
                                        )
                                    ? actions['Task']
                                    : null),
                          onReport:
                              modVis == null ||
                                  modVis.isVisible(
                                    'reports',
                                    ModuleSection.dashboard,
                                  )
                              ? reportAction(
                                  (insights![type] as Json)['report_id'],
                                )
                              : null,
                          locale: locale,
                        ),
                      ),
                ],
                if (!hasVisibleDashboardSections)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: DashboardCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 10,
                        children: [
                          Row(
                            spacing: 10,
                            children: [
                              Icon(
                                Icons.waving_hand_outlined,
                                color: theme.colorScheme.primary,
                              ),
                              Expanded(
                                child: Text(
                                  tr('Welcome to {0}', [staff]),
                                  style: theme.textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          Text(
                            tr(
                              'Your administrator has simplified your mobile home screen. Open More whenever you need your available workspace tools.',
                            ),
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                          FilledButton.tonalIcon(
                            onPressed: () {
                              final router = GoRouter.maybeOf(context);
                              if (router != null) router.go('/more');
                            },
                            icon: const Icon(Icons.grid_view_rounded),
                            label: Text(tr('Open More')),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DashboardHeading extends StatelessWidget {
  const _DashboardHeading(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Text(
    tr(text).toUpperCase(),
    style: Theme.of(context).textTheme.labelLarge?.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
      letterSpacing: .8,
    ),
  );
}

class _DashboardError extends StatelessWidget {
  const _DashboardError(this.text, this.retry);
  final String text;
  final VoidCallback retry;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(tr(text)),
      TextButton(onPressed: retry, child: Text(tr('Retry'))),
    ],
  );
}

class _InsightCard extends StatelessWidget {
  const _InsightCard(
    this.title,
    this.groups, {
    required this.donut,
    required this.emptyMessage,
    required this.emptyActionLabel,
    this.onEmptyAction,
    this.onReport,
    this.locale,
  });
  final String title, emptyMessage, emptyActionLabel;
  final List<Json> groups;
  final bool donut;
  final VoidCallback? onEmptyAction, onReport;
  final String? locale;

  @override
  Widget build(BuildContext context) {
    if (groups.isEmpty) {
      return DashboardCard(
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 36),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  emptyMessage,
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              if (onEmptyAction != null)
                TextButton(
                  style: TextButton.styleFrom(
                    minimumSize: const Size(44, 36),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                  ),
                  onPressed: onEmptyAction,
                  child: Text(tr(emptyActionLabel)),
                ),
            ],
          ),
        ),
      );
    }
    final colors = chartColors(context);
    final counts = [
      for (final group in groups) (group['count'] as num).toInt(),
    ];
    final legend = Wrap(
      spacing: 10,
      runSpacing: 4,
      children: [
        for (final (index, group) in groups.indexed)
          Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 5,
            children: [
              Icon(Icons.circle, size: 8, color: colors[index % colors.length]),
              Text(
                '${trLabel(group['name'])} ${NumberFormat.decimalPattern(locale).format(counts[index])}',
              ),
            ],
          ),
      ],
    );
    return DashboardCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  tr(title),
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              ),
              if (onReport != null)
                PressScale(
                  child: TextButton(
                    onPressed: onReport,
                    child: Text(tr('Report →')),
                  ),
                ),
            ],
          ),
          if (donut)
            Row(
              spacing: 16,
              children: [
                DonutChart(counts, locale: locale),
                Expanded(child: legend),
              ],
            )
          else ...[
            StackedBar(counts),
            legend,
          ],
        ],
      ),
    );
  }
}

class MetricCard extends StatelessWidget {
  const MetricCard(
    this.title,
    this.value, {
    this.subtitle,
    this.color,
    this.progress,
    super.key,
  });
  final String title, value;
  final String? subtitle;
  final double? progress;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final darkCard = theme.brightness == Brightness.dark || color != null;
    final ink = color != null
        ? zoomInk
        : darkCard
        ? zoomText
        : theme.colorScheme.onSurface;
    return Container(
      decoration: BoxDecoration(
        color: darkCard ? null : theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(22),
        gradient: color == null
            ? (darkCard ? brandGradient(context) : null)
            : LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [color!, Color.lerp(color!, Colors.black, .18)!],
              ),
      ),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        spacing: 4,
        children: [
          Text(
            title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: ink, fontSize: 12),
          ),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              maxLines: 1,
              style: TextStyle(
                color: ink,
                fontFamily: zoomHeading,
                fontSize: 23,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          if (subtitle != null)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: Colors.white24,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                subtitle!,
                style: TextStyle(color: ink, fontSize: 12),
              ),
            ),
          if (progress != null)
            LinearProgressIndicator(
              value: progress,
              color: const Color(0xff86efac),
              backgroundColor: Colors.white24,
              minHeight: 6,
              borderRadius: BorderRadius.circular(8),
            ),
        ],
      ),
    );
  }
}

double? parseReportNum(Object? value) {
  if (value is num) return value.toDouble();
  if (value is String) return double.tryParse(value.trim());
  return null;
}

const _monthNames = <String, int>{
  'jan': 1,
  'january': 1,
  'feb': 2,
  'february': 2,
  'mar': 3,
  'march': 3,
  'apr': 4,
  'april': 4,
  'may': 5,
  'jun': 6,
  'june': 6,
  'jul': 7,
  'july': 7,
  'aug': 8,
  'august': 8,
  'sep': 9,
  'sept': 9,
  'september': 9,
  'oct': 10,
  'october': 10,
  'nov': 11,
  'november': 11,
  'dec': 12,
  'december': 12,
};

const _shortMonths = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

DateTime? parseReportMonth(Map point) {
  final rawKey = point['key']?.toString().trim();
  if (rawKey != null && rawKey.isNotEmpty) {
    final keyMatch = RegExp(r'^(\d{4})-(\d{2})(?:-\d{2})?$').firstMatch(rawKey);
    if (keyMatch != null) {
      final year = int.tryParse(keyMatch.group(1)!);
      final month = int.tryParse(keyMatch.group(2)!);
      if (year != null && month != null && month >= 1 && month <= 12) {
        return DateTime(year, month);
      }
    }
  }
  final label = point['label']?.toString().trim();
  if (label == null || label.isEmpty) return null;
  final labelMatch = RegExp(r'^([A-Za-z]+)\s+(\d{2,4})$').firstMatch(label);
  if (labelMatch != null) {
    final month = _monthNames[labelMatch.group(1)!.toLowerCase()];
    final rawYear = int.tryParse(labelMatch.group(2)!);
    if (month != null && rawYear != null) {
      final year = rawYear < 100 ? 2000 + rawYear : rawYear;
      return DateTime(year, month);
    }
  }
  return null;
}

int rollingWindowLength(String period) => switch (period) {
  'quarter' => 3,
  'year' => 12,
  _ => 8,
};

List<Json> rollingMonthlyWindow(
  List<Json> points, {
  required String period,
  required DateTime now,
}) {
  if (points.isEmpty) return const [];
  final count = rollingWindowLength(period);
  final end = DateTime(now.year, now.month);
  final start = DateTime(end.year, end.month - (count - 1));
  final dated = <(DateTime, Json)>[];
  for (final point in points) {
    final month = parseReportMonth(point);
    if (month != null) {
      dated.add((month, point));
    }
  }
  if (dated.isEmpty) {
    return points.length <= count
        ? points
        : points.sublist(points.length - count);
  }
  dated.sort((a, b) => a.$1.compareTo(b.$1));
  final filtered = [
    for (final entry in dated)
      if (!entry.$1.isBefore(start) && !entry.$1.isAfter(end)) entry.$2,
  ];
  if (filtered.isNotEmpty) return filtered;
  return dated.length <= count
      ? [for (final entry in dated) entry.$2]
      : [for (final entry in dated.sublist(dated.length - count)) entry.$2];
}

List<String> shortMonthLabels(List<Json> points) {
  int? previousYear;
  final labels = <String>[];
  for (final point in points) {
    final month = parseReportMonth(point);
    if (month == null) {
      labels.add(trLabel(display(point['label'])));
      continue;
    }
    final short = _shortMonths[month.month - 1];
    if (previousYear != null && month.year != previousYear) {
      labels.add('$short\n${month.year}');
    } else {
      labels.add(short);
    }
    previousYear = month.year;
  }
  return labels;
}

String formatReportValue(
  num value,
  Map? yFormat, {
  String? fallbackCurrency,
  String? locale,
}) {
  final style = yFormat?['style']?.toString();
  if (style == 'currency') {
    final currency = yFormat?['currency']?.toString() ?? fallbackCurrency;
    return dashboardAmount(value, currency, locale);
  }
  if (style == 'percent') {
    return '${NumberFormat.decimalPattern(locale).format(value)}%';
  }
  return NumberFormat.decimalPattern(locale).format(value);
}

Color? parseHexColor(Object? raw) {
  final text = raw?.toString().trim();
  if (text == null || text.isEmpty) return null;
  final hex = text.startsWith('#') ? text.substring(1) : text;
  if (hex.length == 6) {
    final value = int.tryParse('ff$hex', radix: 16);
    if (value != null) return Color(value);
  }
  return null;
}

List<Json> mergeReportPoints(Json report) {
  final chart = report['chart'] as Map?;
  final data = rowsOf(chart?['data']);
  final rows = rowsOf(report['rows']);
  final series = rowsOf(chart?['series']).firstOrNull;
  final field = series?['field']?.toString() ?? 'v0';
  final result = <Json>[];
  for (var i = 0; i < data.length; i++) {
    final point = Json.from(data[i]);
    if (i < rows.length && rows[i]['key'] != null && point['key'] == null) {
      point['key'] = rows[i]['key'];
    }
    if (i < rows.length &&
        rows[i]['values'] is Map &&
        point['values'] == null) {
      point['values'] = rows[i]['values'];
    }
    if (i < rows.length && rows[i]['color'] != null && point['color'] == null) {
      point['color'] = rows[i]['color'];
    }
    if (point[field] != null && parseReportNum(point[field]) == null) {
      continue;
    }
    result.add(point);
  }
  return result;
}

class ReportScreen extends StatefulWidget {
  const ReportScreen({
    required this.api,
    required this.reportKey,
    this.clock = DateTime.now,
    this.initialPeriod = 'month',
    this.onCreateInvoice,
    super.key,
  });

  final CrmRepository api;
  final String? reportKey;
  final DateTime Function() clock;
  final String initialPeriod;
  final VoidCallback? onCreateInvoice;

  @override
  State<ReportScreen> createState() => _ReportScreenState();
}

class _ReportScreenState extends State<ReportScreen> {
  late String period = widget.initialPeriod;
  Json? data;
  Object? error;
  bool loading = true;
  int generation = 0;

  @override
  void initState() {
    super.initState();
    widget.api.session.reportRevision.addListener(_onInvalidated);
    unawaited(load());
  }

  @override
  void didUpdateWidget(ReportScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.reportKey != oldWidget.reportKey) {
      data = null;
      error = null;
      unawaited(load());
    }
  }

  @override
  void dispose() {
    widget.api.session.reportRevision.removeListener(_onInvalidated);
    super.dispose();
  }

  void _onInvalidated() {
    unawaited(load(fresh: true));
  }

  Future<void> load({bool fresh = false}) async {
    final key = widget.reportKey;
    if (key == null) {
      if (mounted) setState(() => loading = false);
      return;
    }
    final request = ++generation;
    if (mounted) {
      setState(() {
        loading = true;
        error = null;
      });
    }
    try {
      await for (final payload in widget.api.watch(
        'flutter/v1/reports/${Uri.encodeComponent(key)}',
        query: {'period': period},
        refresh: fresh,
      )) {
        if (!mounted || request != generation) return;
        if (payload is Map) {
          setState(() {
            data = Json.from(payload);
            error = null;
          });
        }
      }
    } catch (e) {
      if (mounted && request == generation) {
        setState(() => error = e);
      }
    } finally {
      if (mounted && request == generation) {
        setState(() => loading = false);
      }
    }
  }

  void selectPeriod(String next) {
    if (period == next) return;
    setState(() => period = next);
    unawaited(load());
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final session = widget.api.session;
    final locale = session.bootstrap['locale']?.toString();
    final fallbackCurrency = session.bootstrap['currency']?.toString();
    final report = data;
    final title = report == null
        ? (error != null ? tr('Unavailable') : '')
        : trLabel(labelOf(report['title']));

    Widget body;
    if (!session.moduleVisibility.isVisible('reports', ModuleSection.any)) {
      body = const ModuleUnavailableView();
    } else if (widget.reportKey == null) {
      body = StatePanel(
        tr('Report unavailable'),
        icon: Icons.bar_chart_outlined,
      );
    } else if (report == null && loading) {
      body = ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: const [
          DashboardCard(child: DashboardSkeleton()),
          SizedBox(height: 12),
          DashboardCard(child: DashboardSkeleton()),
        ],
      );
    } else if (report == null && error != null) {
      body = isModuleHiddenInMobileError(error!)
          ? const ModuleUnavailableView()
          : ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(16),
              children: [
                StatePanel(
                  tr('Couldn’t load report'),
                  message: errorText(error!),
                  icon: Icons.warning_amber_outlined,
                  action: () => unawaited(load(fresh: true)),
                ),
              ],
            );
    } else if (report != null) {
      body = _buildReportBody(
        context,
        report,
        locale: locale,
        fallbackCurrency: fallbackCurrency,
      );
    } else {
      body = const SizedBox.shrink();
    }

    return Scaffold(
      appBar: AppBar(
        leading: Navigator.of(context).canPop() ? const BackButton() : null,
        title: Text(title),
        backgroundColor: colors.surface,
      ),
      body: RefreshIndicator(onRefresh: () => load(fresh: true), child: body),
    );
  }

  Widget _buildReportBody(
    BuildContext context,
    Json report, {
    String? locale,
    String? fallbackCurrency,
  }) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final palette = theme.extension<AppColors>()!;
    final chart = report['chart'] as Map?;
    final yFormat = chart?['yFormat'] as Map?;
    final series = rowsOf(chart?['series']);
    final primarySeries = series.firstOrNull;
    final primaryField = primarySeries?['field']?.toString() ?? 'v0';
    final allPoints = mergeReportPoints(report);
    final visualization = report['visualization']?.toString() ?? 'bar';
    final source = report['source']?.toString() ?? '';
    final flag = report['flag']?.toString() ?? '';
    final summary = report['summary'] is Map ? report['summary'] as Map : null;
    final breakdown = report['breakdown'] is Map
        ? report['breakdown'] as Map
        : null;
    final totals = report['totals'] is Map ? report['totals'] as Map : const {};
    final reportTitle = labelOf(report['title']) ?? '';
    final hasDatedPoints = allPoints.any((p) => parseReportMonth(p) != null);
    final isInvoiceRevenue =
        (source == 'invoices' && flag == 'revenue') ||
        summary != null ||
        (hasDatedPoints &&
            yFormat?['style'] == 'currency' &&
            reportTitle.toLowerCase().contains('revenue'));
    final supportsPeriod = isInvoiceRevenue || hasDatedPoints;

    final visiblePoints = hasDatedPoints
        ? rollingMonthlyWindow(allPoints, period: period, now: widget.clock())
        : allPoints;

    final periodLabel = switch (period) {
      'quarter' => tr('This quarter'),
      'year' => tr('This year'),
      _ => tr('This month'),
    };

    final periodChips = Wrap(
      spacing: 8,
      children: [
        for (final (key, label) in const [
          ('month', 'This month'),
          ('quarter', 'Quarter'),
          ('year', 'Year'),
        ])
          ChoiceChip(
            label: Text(tr(label)),
            selected: key == period,
            onSelected: (_) => selectPeriod(key),
          ),
      ],
    );

    if (isInvoiceRevenue) {
      final currency =
          summary?['currency']?.toString() ??
          yFormat?['currency']?.toString() ??
          fallbackCurrency;
      final summaryBilled =
          parseReportNum(summary?['billed']) ??
          parseReportNum(totals['sum:total']) ??
          visiblePoints.fold<double>(
            0,
            (sum, p) => sum + (parseReportNum(p[primaryField]) ?? 0),
          );
      final summaryPaid =
          parseReportNum(summary?['paid']) ??
          parseReportNum(totals['sum:amount_paid']) ??
          0.0;
      final summaryOutstanding =
          parseReportNum(summary?['outstanding']) ??
          parseReportNum(totals['sum:amount_due']);
      final periodCount = summary?['period_invoice_count'] as num?;
      final allZeroBars = visiblePoints.every(
        (p) => (parseReportNum(p[primaryField]) ?? 0) == 0,
      );
      final isPeriodEmpty =
          visiblePoints.isEmpty ||
          (periodCount != null && periodCount == 0 && allZeroBars) ||
          (summary == null && allZeroBars && summaryBilled == 0);

      if (isPeriodEmpty) {
        return ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          children: [
            periodChips,
            const SizedBox(height: 12),
            if (loading) const LinearProgressIndicator(),
            StatePanel(
              tr('No invoices in this period'),
              message: tr('Switch period or create a new invoice.'),
              icon: Icons.receipt_long_outlined,
              action: widget.onCreateInvoice,
              label: tr('Create invoice'),
            ),
          ],
        );
      }

      final change =
          parseReportNum(summary?['billed_change_percent']) ??
          parseReportNum(summary?['change_percent']);
      final statuses = rowsOf(breakdown?['statuses']);
      final topCustomers = rowsOf(breakdown?['top_customers']);

      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: [
          periodChips,
          if (loading) ...[
            const SizedBox(height: 8),
            const LinearProgressIndicator(),
          ],
          const SizedBox(height: 12),
          DashboardCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 6,
              children: [
                Text(
                  tr('{0} · Total billed', [periodLabel]),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    dashboardAmount(summaryBilled, currency, locale),
                    style: theme.textTheme.displaySmall?.copyWith(
                      fontSize: 36,
                      fontWeight: FontWeight.w800,
                      color: colors.onSurface,
                    ),
                  ),
                ),
                if (change != null)
                  Text(
                    tr('{0} {1}% vs previous period', [
                      change >= 0 ? '▲' : '▼',
                      NumberFormat.decimalPattern(locale).format(change.abs()),
                    ]),
                    style: TextStyle(
                      color: change >= 0 ? palette.teal : palette.coral,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                Text(
                  [
                    tr('Paid {0}', [
                      dashboardAmount(summaryPaid, currency, locale),
                    ]),
                    if (summaryOutstanding != null)
                      tr('Outstanding {0}', [
                        dashboardAmount(summaryOutstanding, currency, locale),
                      ]),
                  ].join(' · '),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
                if (periodCount == 0 && widget.onCreateInvoice != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: OutlinedButton.icon(
                      onPressed: widget.onCreateInvoice,
                      icon: const Icon(Icons.add, size: 18),
                      label: Text(tr('Create invoice')),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          _MonthlyReportChart(
            title: tr('Revenue by month'),
            points: visiblePoints,
            series: series,
            primaryField: primaryField,
            yFormat: yFormat,
            now: widget.clock(),
            locale: locale,
            fallbackCurrency: currency,
          ),
          if (statuses.isNotEmpty) ...[
            const SizedBox(height: 14),
            Text(tr('Status breakdown'), style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            DashboardCard(
              child: Column(
                spacing: 10,
                children: [
                  for (final status in statuses)
                    Row(
                      children: [
                        Icon(
                          Icons.circle,
                          size: 10,
                          color: switch (status['key']) {
                            'paid' => palette.teal,
                            'overdue' => palette.coral,
                            _ => palette.amber,
                          },
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                trLabel(display(status['label'])),
                                style: theme.textTheme.titleSmall,
                              ),
                              Text(
                                '${status['count'] ?? 0} ${(status['count'] == 1) ? 'invoice' : 'invoices'}',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Text(
                          dashboardAmount(
                            parseReportNum(status['amount']) ?? 0,
                            currency,
                            locale,
                          ),
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ],
                    ),
                ],
              ),
            ),
          ],
          if (topCustomers.isNotEmpty) ...[
            const SizedBox(height: 14),
            Text(tr('Top customers'), style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            DashboardCard(
              child: Column(
                spacing: 10,
                children: [
                  for (final customer in topCustomers)
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                display(customer['name']),
                                style: theme.textTheme.titleSmall,
                              ),
                              Text(
                                '${customer['count'] ?? 0} ${(customer['count'] == 1) ? 'invoice' : 'invoices'}',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Text(
                          dashboardAmount(
                            parseReportNum(customer['billed']) ?? 0,
                            currency,
                            locale,
                          ),
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ],
                    ),
                ],
              ),
            ),
          ],
        ],
      );
    }

    // Generic reports: Open deals by stage, Open tasks by status, line/bar/donut/number/table
    final isDonut = ['pie', 'donut', 'doughnut'].contains(visualization);
    final isNumber = visualization == 'number';
    final hasAnyData =
        visiblePoints.isNotEmpty || (isNumber && totals.isNotEmpty);

    if (!hasAnyData) {
      final emptyTitle = switch (source) {
        'deals' => tr('No open deals'),
        'tasks' => tr('No open tasks'),
        _ => tr('No data for this report'),
      };
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: [
          if (supportsPeriod) ...[periodChips, const SizedBox(height: 12)],
          StatePanel(emptyTitle, icon: Icons.bar_chart_outlined),
        ],
      );
    }

    final paletteColors = chartColors(context);
    final apiColors = [
      for (final c in (chart?['colors'] as List? ?? const [])) parseHexColor(c),
    ];
    Color colorAt(int i) {
      final pointColor = i < visiblePoints.length
          ? parseHexColor(visiblePoints[i]['color'])
          : null;
      return pointColor ??
          (i < apiColors.length ? apiColors[i] : null) ??
          paletteColors[i % paletteColors.length];
    }

    final countsOrValues = [
      for (final p in visiblePoints)
        (parseReportNum(p[primaryField]) ?? 0).round(),
    ];

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(16),
      children: [
        if (supportsPeriod) ...[periodChips, const SizedBox(height: 12)],
        if (totals.isNotEmpty) ...[
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final entry in totals.entries.take(3))
                SizedBox(
                  width: 165,
                  child: DashboardCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 4,
                      children: [
                        Text(
                          _measureLabel(
                            entry.key.toString(),
                            series,
                            primaryField,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                        Text(
                          _formatTotalEntry(
                            entry.key.toString(),
                            entry.value,
                            yFormat,
                            fallbackCurrency: fallbackCurrency,
                            locale: locale,
                          ),
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
        ],
        if (hasDatedPoints && visualization == 'bar')
          _MonthlyReportChart(
            title: reportTitle,
            points: visiblePoints,
            series: series,
            primaryField: primaryField,
            yFormat: yFormat,
            now: widget.clock(),
            locale: locale,
            fallbackCurrency: fallbackCurrency,
          )
        else if (isDonut) ...[
          DashboardCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: [
                if (countsOrValues.any((c) => c > 0))
                  Center(child: DonutChart(countsOrValues, locale: locale)),
                for (final (i, p) in visiblePoints.indexed)
                  Row(
                    children: [
                      Icon(Icons.circle, size: 10, color: colorAt(i)),
                      const SizedBox(width: 8),
                      Expanded(child: Text(trLabel(display(p['label'])))),
                      Text(
                        formatReportValue(
                          parseReportNum(p[primaryField]) ?? 0,
                          yFormat,
                          fallbackCurrency: fallbackCurrency,
                          locale: locale,
                        ),
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ] else if (visiblePoints.isNotEmpty) ...[
          DashboardCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: [
                if (countsOrValues.any((c) => c > 0))
                  StackedBar(countsOrValues),
                for (final (i, p) in visiblePoints.indexed)
                  Row(
                    children: [
                      Icon(Icons.circle, size: 10, color: colorAt(i)),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              display(p['label']),
                              style: theme.textTheme.titleSmall,
                            ),
                            if (p['values'] is Map &&
                                (p['values'] as Map)['count'] != null)
                              Text(
                                tr('{0} records', [
                                  (p['values'] as Map)['count'],
                                ]),
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                          ],
                        ),
                      ),
                      Text(
                        formatReportValue(
                          parseReportNum(p[primaryField]) ?? 0,
                          yFormat,
                          fallbackCurrency: fallbackCurrency,
                          locale: locale,
                        ),
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  String _measureLabel(String key, List<Json> series, String primaryField) {
    if (key == 'count') return tr('Count');
    for (final s in series) {
      if (s['key'] == key ||
          (key.startsWith('sum:') && s['field'] == primaryField)) {
        return trLabel(s['label']);
      }
    }
    return trLabel(
      pretty(key.replaceFirst(RegExp(r'^(sum|avg|distinct):'), '')),
    );
  }

  String _formatTotalEntry(
    String key,
    Object? raw,
    Map? yFormat, {
    String? fallbackCurrency,
    String? locale,
  }) {
    final numValue = parseReportNum(raw);
    if (numValue == null) return display(raw);
    if (key == 'count' || key.startsWith('distinct:')) {
      return NumberFormat.decimalPattern(locale).format(numValue);
    }
    return formatReportValue(
      numValue,
      yFormat,
      fallbackCurrency: fallbackCurrency,
      locale: locale,
    );
  }
}

class _MonthlyReportChart extends StatefulWidget {
  const _MonthlyReportChart({
    required this.title,
    required this.points,
    required this.series,
    required this.primaryField,
    required this.yFormat,
    required this.now,
    this.locale,
    this.fallbackCurrency,
  });

  final String title;
  final List<Json> points;
  final List<Json> series;
  final String primaryField;
  final Map? yFormat;
  final DateTime now;
  final String? locale;
  final String? fallbackCurrency;

  @override
  State<_MonthlyReportChart> createState() => _MonthlyReportChartState();
}

class _MonthlyReportChartState extends State<_MonthlyReportChart> {
  int? selectedIndex;

  @override
  void didUpdateWidget(_MonthlyReportChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.points != widget.points) {
      selectedIndex = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final values = [
      for (final p in widget.points)
        (parseReportNum(p[widget.primaryField]) ?? 0).abs(),
    ];
    final maximum = values.fold<double>(0.0, math.max);
    final labels = shortMonthLabels(widget.points);
    final currentMonth = DateTime(widget.now.year, widget.now.month);
    final activeIdx =
        selectedIndex != null && selectedIndex! < widget.points.length
        ? selectedIndex!
        : null;
    final activePoint = activeIdx == null ? null : widget.points[activeIdx];
    final activeValue = activeIdx == null ? null : values[activeIdx];
    final paidField = widget.series
        .where((s) => s['label']?.toString().toLowerCase() == 'paid')
        .firstOrNull?['field']
        ?.toString();
    final activePaid = activePoint != null && paidField != null
        ? parseReportNum(activePoint[paidField])
        : null;

    return DashboardCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  widget.title,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              if (activePoint != null && activeValue != null)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: colors.primary.withValues(alpha: .12),
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(
                    [
                      '${display(activePoint['label'])} · ${formatReportValue(activeValue, widget.yFormat, fallbackCurrency: widget.fallbackCurrency, locale: widget.locale)}',
                      if (activePaid != null && activePaid > 0)
                        tr('Paid {0}', [
                          formatReportValue(
                            activePaid,
                            widget.yFormat,
                            fallbackCurrency: widget.fallbackCurrency,
                            locale: widget.locale,
                          ),
                        ]),
                    ].join(' · '),
                    style: TextStyle(
                      color: colors.primary,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
            ],
          ),
          SizedBox(
            height: 152,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              spacing: 4,
              children: [
                for (final (index, point) in widget.points.indexed)
                  Builder(
                    builder: (context) {
                      final pointMonth = parseReportMonth(point);
                      final isCurrent = pointMonth == currentMonth;
                      final isSelected = selectedIndex == index;
                      final highlighted =
                          isSelected || (selectedIndex == null && isCurrent);
                      final value = values[index];
                      final rawFactor = maximum == 0 ? 0.0 : value / maximum;
                      final factor = value > 0
                          ? rawFactor.clamp(0.04, 1.0)
                          : 0.0;
                      final formatted = formatReportValue(
                        value,
                        widget.yFormat,
                        fallbackCurrency: widget.fallbackCurrency,
                        locale: widget.locale,
                      );
                      return Expanded(
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => setState(() {
                            selectedIndex = selectedIndex == index
                                ? null
                                : index;
                          }),
                          onLongPress: () =>
                              setState(() => selectedIndex = index),
                          child: Semantics(
                            label: '${display(point['label'])} $formatted',
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.end,
                              spacing: 6,
                              children: [
                                SizedBox(
                                  height: 112,
                                  child: Align(
                                    alignment: Alignment.bottomCenter,
                                    child: value == 0
                                        ? Container(
                                            height: 2,
                                            width: double.infinity,
                                            margin: const EdgeInsets.symmetric(
                                              horizontal: 2,
                                            ),
                                            decoration: BoxDecoration(
                                              color: colors.outline,
                                              borderRadius:
                                                  BorderRadius.circular(2),
                                            ),
                                          )
                                        : TweenAnimationBuilder<double>(
                                            tween: Tween(begin: 0, end: factor),
                                            duration:
                                                MediaQuery.disableAnimationsOf(
                                                  context,
                                                )
                                                ? Duration.zero
                                                : Duration(
                                                    milliseconds:
                                                        1250 + index * 60,
                                                  ),
                                            curve: Interval(
                                              (550 + index * 60) /
                                                  (1250 + index * 60),
                                              1,
                                              curve: zoomTransition,
                                            ),
                                            builder: (_, height, _) =>
                                                FractionallySizedBox(
                                                  widthFactor: .88,
                                                  heightFactor: height,
                                                  child: DecoratedBox(
                                                    decoration: BoxDecoration(
                                                      gradient: highlighted
                                                          ? brandGradient(
                                                              context,
                                                            )
                                                          : null,
                                                      color: highlighted
                                                          ? null
                                                          : colors.primary
                                                                .withValues(
                                                                  alpha: .28,
                                                                ),
                                                      borderRadius:
                                                          const BorderRadius.vertical(
                                                            top:
                                                                Radius.circular(
                                                                  8,
                                                                ),
                                                          ),
                                                    ),
                                                  ),
                                                ),
                                          ),
                                  ),
                                ),
                                SizedBox(
                                  height: 26,
                                  child: Center(
                                    child: FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: Text(
                                        labels[index],
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          fontSize: 10,
                                          height: 1.1,
                                          fontWeight: highlighted
                                              ? FontWeight.w800
                                              : FontWeight.w500,
                                          color: highlighted
                                              ? colors.primary
                                              : colors.onSurfaceVariant,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class ReportCard extends StatelessWidget {
  const ReportCard(
    this.report, {
    this.onOpen,
    this.chartLayout = false,
    super.key,
  });
  final bool chartLayout;
  final Json report;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final chart = report['chart'] as Map?;
    final series = rowsOf(chart?['series']).firstOrNull;
    final key = series?['field'];
    final rawPoints = mergeReportPoints(report);
    final points = [
      for (final row in rawPoints)
        if (parseReportNum(row[key]) != null) row,
    ];
    final title = trLabel(labelOf(report['title']) ?? 'Report');
    final color = Theme.of(context).colorScheme.primary;
    final maximum = points.fold(
      0.0,
      (max, point) => math.max(max, (parseReportNum(point[key]) ?? 0).abs()),
    );
    final visualization = report['visualization'];
    final line =
        !chartLayout && (visualization == 'line' || visualization == 'area');
    final ring =
        chartLayout && ['pie', 'donut', 'doughnut'].contains(visualization);
    final hasDates = points.any((p) => parseReportMonth(p) != null);
    final chartPoints = hasDates
        ? rollingMonthlyWindow(points, period: 'month', now: DateTime.now())
        : points.take(8).toList();
    final labels = hasDates
        ? shortMonthLabels(chartPoints)
        : [for (final p in chartPoints) display(p['label'])];
    final range = chartPoints
        .map((point) => (parseReportNum(point[key]) ?? 0).abs())
        .toList();

    return Surface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
              if (onOpen != null)
                TextButton(onPressed: onOpen, child: Text(tr('Open report'))),
            ],
          ),
          if (points.isEmpty) Text(tr('No data for this report.')),
          if (points.length >= 2 && line)
            SizedBox(
              height: 88,
              child: Semantics(
                label: points
                    .map((point) => '${point['label']} ${point[key]}')
                    .join(', '),
                child: Reveal(
                  child: CustomPaint(
                    painter: _TrendPainter(
                      points
                          .map((point) => parseReportNum(point[key]) ?? 0)
                          .toList(),
                      color,
                    ),
                  ),
                ),
              ),
            )
          else if (ring && range.any((value) => value != 0))
            Reveal(
              child: Row(
                spacing: 15,
                children: [
                  SizedBox.square(
                    dimension: 108,
                    child: CustomPaint(
                      painter: _ReportRing(range, [color, cyan, amber, violet]),
                    ),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 6,
                      children: [
                        for (final (index, point) in chartPoints.indexed)
                          Text(
                            '● ${display(point['label'])} · ${display(point[key])}',
                            style: TextStyle(
                              color: [color, cyan, amber, violet][index % 4],
                              fontSize: 12,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            )
          else if (chartLayout && chartPoints.isNotEmpty)
            SizedBox(
              height: 135,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                spacing: 6,
                children: [
                  for (final (index, point) in chartPoints.indexed)
                    Expanded(
                      child: Semantics(
                        label:
                            '${display(point['label'])} ${display(point[key])}',
                        child: Column(
                          spacing: 5,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            SizedBox(
                              height: 98,
                              child: Align(
                                alignment: Alignment.bottomCenter,
                                child: TweenAnimationBuilder<double>(
                                  tween: Tween(
                                    begin: 0,
                                    end: maximum == 0
                                        ? 0
                                        : range[index] / maximum,
                                  ),
                                  duration:
                                      MediaQuery.disableAnimationsOf(context)
                                      ? Duration.zero
                                      : Duration(
                                          milliseconds: 1250 + index * 60,
                                        ),
                                  curve: Interval(
                                    (550 + index * 60) / (1250 + index * 60),
                                    1,
                                    curve: zoomTransition,
                                  ),
                                  builder: (_, height, _) =>
                                      FractionallySizedBox(
                                        widthFactor: .9,
                                        heightFactor: height,
                                        child: DecoratedBox(
                                          decoration: BoxDecoration(
                                            gradient: brandGradient(context),
                                            borderRadius:
                                                const BorderRadius.vertical(
                                                  top: Radius.circular(8),
                                                ),
                                          ),
                                        ),
                                      ),
                                ),
                              ),
                            ),
                            SizedBox(
                              height: 24,
                              child: Center(
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    labels[index],
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(fontSize: 10),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            )
          else
            for (final point in points.take(8)) ...[
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(
                    child: Text(
                      display(point['label']),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Text(
                    display(point[key]),
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ],
              ),
              LinearProgressIndicator(
                value: maximum == 0
                    ? 0
                    : (parseReportNum(point[key]) ?? 0).abs() / maximum,
                minHeight: 6,
                borderRadius: BorderRadius.circular(8),
              ),
            ],
        ],
      ),
    );
  }
}

class _TrendPainter extends CustomPainter {
  _TrendPainter(this.values, this.color);
  final List<double> values;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final minimum = values.reduce(math.min);
    final range = values.reduce(math.max) - minimum;
    final points = [
      for (var i = 0; i < values.length; i++)
        Offset(
          3 + (size.width - 6) * i / (values.length - 1),
          range == 0
              ? size.height / 2
              : 5 + (size.height - 10) * (1 - (values[i] - minimum) / range),
        ),
    ];
    final path = Path()..moveTo(points.first.dx, points.first.dy);
    for (var i = 1; i < points.length; i++) {
      final previous = points[i - 1], current = points[i];
      final center = (previous.dx + current.dx) / 2;
      path.cubicTo(
        center,
        previous.dy,
        center,
        current.dy,
        current.dx,
        current.dy,
      );
    }
    final area = Path.from(path)
      ..lineTo(points.last.dx, size.height)
      ..lineTo(points.first.dx, size.height)
      ..close();
    canvas.drawPath(
      area,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [color.withValues(alpha: .24), color.withValues(alpha: .02)],
        ).createShader(Offset.zero & size),
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round
        ..style = PaintingStyle.stroke,
    );
  }

  @override
  bool shouldRepaint(_TrendPainter oldDelegate) =>
      oldDelegate.values != values || oldDelegate.color != color;
}

class _ReportRing extends CustomPainter {
  _ReportRing(this.values, this.colors);
  final List<double> values;
  final List<Color> colors;
  @override
  void paint(Canvas canvas, Size size) {
    final total = values.fold(0.0, (sum, value) => sum + value);
    if (total == 0) return;
    final arc = (Offset.zero & size).deflate(12);
    var start = -math.pi / 2;
    for (final (index, value) in values.indexed) {
      final sweep = math.pi * 2 * value / total;
      canvas.drawArc(
        arc,
        start,
        sweep,
        false,
        Paint()
          ..color = colors[index % colors.length]
          ..style = PaintingStyle.stroke
          ..strokeWidth = 18,
      );
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(_ReportRing oldDelegate) =>
      oldDelegate.values != values || oldDelegate.colors != colors;
}
