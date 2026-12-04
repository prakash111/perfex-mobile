import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';
import '../core/session.dart';
import '../data/repository.dart';
import '../shared/surfaces.dart';
import '../shared/motion.dart';
import '../shared/widgets.dart';
import 'dashboard.dart';
import 'contact.dart';
import 'form.dart';
import 'inventory.dart';
import 'workspace_tools.dart';
import 'theme.dart';

IconData sectionIcon(String key) => switch (key) {
  'dashboard' => Icons.home_outlined,
  'leads' || 'contacts' || 'companies' => Icons.people_outline,
  'tasks' => Icons.task_alt,
  'invoices' || 'credit_notes' => Icons.receipt_long_outlined,
  'billing-items' ||
  'billing_items' ||
  'inventory' => Icons.inventory_2_outlined,
  'expenses' => Icons.payments_outlined,
  'deals' => Icons.view_kanban_outlined,
  'projects' => Icons.folder_open,
  'notifications' => Icons.notifications_outlined,
  'calendar' => Icons.calendar_month_outlined,
  'reports' => Icons.bar_chart_outlined,
  'settings' => Icons.settings_outlined,
  'search' => Icons.search,
  'inbox' => Icons.mail_outline,
  'ai' => Icons.auto_awesome_outlined,
  'tickets' => Icons.confirmation_number_outlined,
  'more' => Icons.grid_view_rounded,
  _ => Icons.description_outlined,
};

class Workspace extends StatefulWidget {
  const Workspace({
    required this.session,
    this.section,
    this.record,
    this.clock = DateTime.now,
    this.startInBoard = false,
    super.key,
  });
  final Session session;
  final DateTime Function() clock;
  final bool startInBoard;
  final String? section, record;

  @override
  State<Workspace> createState() => _WorkspaceState();
}

class _WorkspaceState extends State<Workspace> {
  String search = '';
  int page = 1;
  String? filter;
  late bool board = widget.startInBoard;
  late Stream<dynamic> staffProfile = api.watch('me');
  int refresh = 0;
  int searchReset = 0;
  Session get session => widget.session;
  String get current => widget.section ?? 'dashboard';
  String? get record => widget.record;
  CrmRepository get api => CrmRepository(session);
  GenericResourceRepository get repo => GenericResourceRepository(api, current);

  @override
  void didUpdateWidget(Workspace oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.session != oldWidget.session) {
      staffProfile = api.watch('me');
    }
    if (widget.section != oldWidget.section) {
      search = '';
      page = 1;
      filter = null;
      board = widget.startInBoard;
    }
  }

  void go(String name) {
    HapticFeedback.selectionClick();
    context.go(name == 'dashboard' ? '/' : '/${Uri.encodeComponent(name)}');
  }

  String createLabel(String resource) => switch (resource) {
    'companies' => 'Company',
    'billing-items' || 'billing_items' => 'Billing item',
    'credit-notes' || 'credit_notes' => 'Credit note',
    'knowledge-base' || 'knowledge_base' => 'Article',
    _ => pretty(
      resource.endsWith('s')
          ? resource.substring(0, resource.length - 1)
          : resource,
    ),
  };

  void open(String resource, Object? id) {
    if (id == null || !session.menu.any((row) => row.name == resource)) return;
    final path =
        '/resources/${Uri.encodeComponent(resource)}/${Uri.encodeComponent(id.toString())}';
    if (MediaQuery.sizeOf(context).width >= 1000 && current == resource) {
      context.go(path);
    } else {
      context.push(path);
    }
  }

  void openReport(String key) =>
      context.push('/report/${Uri.encodeComponent(key)}');

  Future<void> edit(
    String resource,
    Json? row,
    VoidCallback reload, {
    Json prefill = const {},
    List<Json>? fieldsOverride,
  }) async {
    final repository = GenericResourceRepository(api, resource);
    try {
      final fields = fieldsOverride ?? await repository.fields(row != null);
      if (!mounted) return;
      final label = createLabel(resource);
      final saved = await Navigator.push<bool>(
        context,
        MaterialPageRoute(
          builder: (_) => RecordForm(
            repository,
            fields,
            row,
            resourceLabel: label,
            prefill: prefill,
          ),
        ),
      );
      if (saved == true && mounted) {
        reload();
        if (resource == 'contacts' || prefill.isNotEmpty) {
          toast(context, '$label saved');
        }
      }
    } catch (error) {
      if (mounted) toast(context, errorText(error));
    }
  }

  Future<void> sync() async {
    try {
      final failures = await syncEdits(api);
      if (!mounted) return;
      setState(() => refresh++);
      toast(
        context,
        failures.isEmpty
            ? 'Edits synced'
            : 'Rejected edits: ${failures.join(', ')}',
      );
    } catch (error) {
      if (mounted) toast(context, errorText(error));
    }
  }

  bool canCreate(String resource) =>
      session.bootstrap['permissions']?[resource]?['create'] == true;

  @override
  Widget build(BuildContext context) {
    final menu = session.menu;
    final available =
        current != 'inventory' && menu.any((entry) => entry.name == current);
    final width = MediaQuery.sizeOf(context).width;
    final hasMaster = available && record != null && width >= 1000;
    const navigation = ['dashboard', 'leads', 'tasks', 'invoices', 'more'];
    final colors = Theme.of(context).colorScheme;
    String label(String key) => switch (key) {
      'dashboard' => 'Home',
      'notification-preferences' => 'Notification settings',
      'ai' => 'AI Assistant',
      _ =>
        menu.where((row) => row.name == key).firstOrNull?.label ?? pretty(key),
    };
    final navIndex = navigation.contains(current)
        ? navigation.indexOf(current)
        : navigation.indexOf('more');
    final body = available
        ? record == null
              ? listing()
              : hasMaster
              ? Row(
                  children: [
                    Expanded(child: listing()),
                    const VerticalDivider(width: 1),
                    Expanded(child: detail()),
                  ],
                )
              : detail()
        : switch (current) {
            'dashboard' => ReadPanel(
              identity: (session.epoch, refresh),
              load: () => api.watch('flutter/v1/dashboard'),
              render: (data, reload) => DashboardContent(
                data: data as Json,
                onReport: openReport,
                onRefresh: reload,
                currency: session.bootstrap['currency']?.toString(),
                onTask: menu.any((row) => row.name == 'tasks')
                    ? (id) => open('tasks', id)
                    : null,
                actions: {
                  for (final (key, title) in [
                    ('leads', 'Lead'),
                    ('invoices', 'Invoice'),
                    ('tasks', 'Task'),
                    ('expenses', 'Expense'),
                  ])
                    if (canCreate(key)) title: () => edit(key, null, reload),
                },
              ),
            ),
            'more' => more(),
            'inventory' => InventoryView(session: session),
            'leads' || 'tasks' || 'invoices' => const StatePanel(
              'Access restricted',
              message: 'Ask your administrator to give you access.',
              icon: Icons.lock_outline,
            ),
            'report' => reportPage(api, record),
            _ => WorkspaceTools(
              session: session,
              clock: widget.clock,
              section: current,
              openRecord: open,
              openReport: openReport,
            ),
          };
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: current != 'dashboard',
        leading: current == 'contacts' && record != null
            ? IconButton(
                tooltip: 'Back to Contacts',
                icon: const Icon(Icons.arrow_back),
                onPressed: () {
                  if (context.canPop()) {
                    context.pop();
                  } else {
                    context.go('/contacts');
                  }
                },
              )
            : null,
        title: current == 'dashboard'
            ? StreamBuilder<dynamic>(
                stream: staffProfile,
                builder: (context, snapshot) {
                  final profile = snapshot.data;
                  final staff = profile is Map
                      ? labelOf(profile['name'])
                      : null;
                  final initials = (staff ?? session.name)
                      .split(RegExp(r'\s+'))
                      .where((part) => part.isNotEmpty)
                      .take(2)
                      .map((part) => String.fromCharCode(part.runes.first))
                      .join()
                      .toUpperCase();
                  final hour = widget.clock().hour;
                  final greeting = hour < 12
                      ? 'Good morning'
                      : hour < 18
                      ? 'Good afternoon'
                      : 'Good evening';
                  return Row(
                    spacing: 10,
                    children: [
                      Container(
                        alignment: Alignment.center,
                        width: 39,
                        height: 39,
                        decoration: BoxDecoration(
                          gradient: brandGradient(context),
                          borderRadius: BorderRadius.circular(13),
                        ),
                        child: Text(
                          initials,
                          style: const TextStyle(
                            fontSize: 13,
                            color: Colors.white,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              staff == null ? 'Workspace' : greeting,
                              style: Theme.of(context).textTheme.labelSmall,
                            ),
                            Text(
                              staff ?? session.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                    ],
                  );
                },
              )
            : Text(label(current)),
        actions: [
          if (session.taskTimer != null &&
              current != 'tasks' &&
              menu.any((row) => row.name == 'tasks'))
            SquareIcon(
              Icons.timer_outlined,
              'Open running task timer',
              () => open('tasks', session.taskTimer!['task_id']),
            ),
          if (available && (record == null || hasMaster) && canCreate(current))
            SquareIcon(
              Icons.add,
              'New ${createLabel(current).toLowerCase()}',
              () => edit(current, null, () => setState(() => refresh++)),
            ),
          if (current != 'search')
            SquareIcon(Icons.search, 'Search', () => context.push('/search')),
          if (current != 'notifications')
            SquareIcon(
              Icons.notifications_outlined,
              'Notifications',
              () => context.push('/notifications'),
            ),
          if (current == 'deals' && record == null)
            SquareIcon(
              board ? Icons.view_list_outlined : Icons.view_kanban_outlined,
              board ? 'List view' : 'Pipeline board',
              () => setState(() => board = !board),
            ),
          const SizedBox(width: 10),
        ],
      ),
      body: Column(
        children: [
          if (session.offline)
            FutureBuilder<dynamic>(
              future: session.cache?.read('outbox'),
              builder: (context, snapshot) => OfflineNotice(
                pending: snapshot.data is List
                    ? (snapshot.data as List).length
                    : 0,
                onSync: sync,
              ),
            ),
          Expanded(
            child: width >= 700
                ? Row(
                    children: [
                      NavigationRail(
                        selectedIndex: navIndex,
                        labelType: NavigationRailLabelType.all,
                        onDestinationSelected: (i) => go(navigation[i]),
                        destinations: [
                          for (final key in navigation)
                            NavigationRailDestination(
                              icon: Icon(sectionIcon(key)),
                              label: Text(label(key)),
                            ),
                        ],
                      ),
                      const VerticalDivider(width: 1),
                      Expanded(child: body),
                    ],
                  )
                : body,
          ),
        ],
      ),
      bottomNavigationBar: width < 700
          ? SafeArea(
              minimum: const EdgeInsets.fromLTRB(12, 0, 12, 9),
              child: Material(
                color: colors.surface,
                shape: StadiumBorder(
                  side: BorderSide(color: colors.outlineVariant),
                ),
                clipBehavior: Clip.antiAlias,
                child: Padding(
                  padding: const EdgeInsets.all(5),
                  child: Row(
                    children: [
                      for (final (index, destination) in navigation.indexed)
                        Expanded(
                          child: Semantics(
                            selected: navIndex == index,
                            button: true,
                            child: InkWell(
                              onTap: () => go(destination),
                              borderRadius: BorderRadius.circular(40),
                              child: Ink(
                                decoration: ShapeDecoration(
                                  color: navIndex == index
                                      ? colors.primary
                                      : Colors.transparent,
                                  shape: const StadiumBorder(),
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 6,
                                  ),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    spacing: 3,
                                    children: [
                                      Icon(
                                        sectionIcon(destination),
                                        size: 21,
                                        color: navIndex == index
                                            ? colors.onPrimary
                                            : colors.onSurfaceVariant,
                                      ),
                                      Text(
                                        label(destination),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
                                          color: navIndex == index
                                              ? colors.onPrimary
                                              : colors.onSurfaceVariant,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            )
          : null,
    );
  }

  Widget listing() => Column(
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        child: TextFormField(
          key: ValueKey((current, searchReset)),
          initialValue: search,
          decoration: InputDecoration(
            hintText: 'Search ${pretty(current).toLowerCase()}…',
            prefixIcon: const Icon(Icons.search),
            suffixIcon: search.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Clear search',
                    onPressed: () => setState(() {
                      search = '';
                      page = 1;
                      filter = null;
                      searchReset++;
                    }),
                    icon: const Icon(Icons.close),
                  ),
          ),
          textInputAction: TextInputAction.search,
          onFieldSubmitted: (value) => setState(() {
            search = value.trim();
            page = 1;
            filter = null;
          }),
        ),
      ),
      Expanded(
        child: ReadPanel(
          identity: (current, search, page, refresh),
          load: () => repo.list(page, search),
          render: (data, reload) {
            final records = rowsOf(data['data']);
            final groups = <String, List<Json>>{};
            for (final row in records) {
              final label = current == 'tasks'
                  ? taskGroup(row)
                  : statusOf(row) ?? 'No status';
              groups.putIfAbsent(label, () => []).add(row);
            }

            if (board && current == 'deals' && groups.isNotEmpty) {
              return pipeline(groups, reload);
            }
            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 2, 16, 80),
              children: [
                if (current == 'tasks' && session.taskTimer != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: TaskTimer(
                      session: session,
                      id: session.taskTimer!['task_id'].toString(),
                      clock: widget.clock,
                    ),
                  ),
                if (current == 'invoices' && records.isNotEmpty)
                  invoiceBalances(records),
                if (groups.length > 1 ||
                    current == 'tasks' ||
                    current == 'invoices')
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      spacing: 8,
                      children: [
                        ChoiceChip(
                          label: const Text('All'),
                          selected: filter == null,
                          onSelected: (_) => setState(() => filter = null),
                        ),
                        for (final status
                            in current == 'tasks'
                                ? ['Today', 'Upcoming', 'Overdue', 'Done']
                                : groups.keys)
                          ChoiceChip(
                            label: Text(status),
                            selected: filter == status,
                            onSelected: (_) => setState(() => filter = status),
                          ),
                      ],
                    ),
                  ),
                if (records.isEmpty ||
                    (filter != null && (groups[filter]?.isEmpty ?? true)))
                  StatePanel(
                    search.isEmpty && filter == null
                        ? 'No ${pretty(current).toLowerCase()} yet'
                        : 'No results found',
                    message: search.isEmpty && filter == null
                        ? 'New ${pretty(current).toLowerCase()} will appear here.'
                        : 'Try a different search or filter.',
                    icon: sectionIcon(current),
                    label: 'Add ${createLabel(current).toLowerCase()}',
                    action: search.isEmpty && canCreate(current)
                        ? () => edit(current, null, reload)
                        : null,
                  ),
                for (final row
                    in filter == null
                        ? records
                        : groups[filter] ?? const <Json>[])
                  tile(row),
                if (records.isNotEmpty)
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      IconButton(
                        tooltip: 'Previous page',
                        onPressed: page > 1
                            ? () => setState(() {
                                page--;
                                filter = null;
                              })
                            : null,
                        icon: const Icon(Icons.chevron_left),
                      ),
                      Text('Page $page'),
                      IconButton(
                        tooltip: 'Next page',
                        onPressed: page < (data['last_page'] as int? ?? 1)
                            ? () => setState(() {
                                page++;
                                filter = null;
                              })
                            : null,
                        icon: const Icon(Icons.chevron_right),
                      ),
                      IconButton(
                        tooltip: 'Reload',
                        onPressed: reload,
                        icon: const Icon(Icons.refresh),
                      ),
                    ],
                  ),
              ],
            );
          },
        ),
      ),
    ],
  );

  String taskGroup(Json row) {
    final status = row['status'];
    final group = status is Map
        ? (status['group'] ?? status['name']).toString().toLowerCase()
        : status?.toString().toLowerCase();
    if (['done', 'completed', 'complete', 'closed'].contains(group)) {
      return 'Done';
    }
    final due = DateTime.tryParse(row['due_date']?.toString() ?? '');
    if (due == null) return 'Upcoming';
    final now = widget.clock();
    final today = DateUtils.dateOnly(now);
    final dueDate = DateUtils.dateOnly(due);
    if (dueDate.isBefore(today)) return 'Overdue';
    return dueDate == today ? 'Today' : 'Upcoming';
  }

  Widget invoiceBalances(List<Json> invoices) {
    final currencies = invoices
        .map(
          (row) =>
              row['currency']?.toString() ??
              session.bootstrap['currency']?.toString() ??
              '',
        )
        .toSet();
    if (currencies.length != 1) return const SizedBox.shrink();
    num outstanding = 0, overdue = 0;
    var available = false;
    for (final row in invoices) {
      final raw = row['amount_due'];
      final balance = raw is Map ? raw['value'] ?? raw['amount'] : raw;
      final value = num.tryParse(balance?.toString() ?? '');
      if (value == null || value <= 0) continue;
      available = true;
      outstanding += value;
      final due = DateTime.tryParse(row['due_date']?.toString() ?? '');
      if (due != null &&
          DateUtils.dateOnly(
            due,
          ).isBefore(DateUtils.dateOnly(widget.clock()))) {
        overdue += value;
      }
    }
    if (!available) return const SizedBox.shrink();
    final currency = currencies.single;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Reveal(
        child: Surface(
          child: Row(
            children: [
              for (final (title, number, accent) in [
                ('Outstanding on page', outstanding, false),
                ('Overdue on page', overdue, true),
              ])
                Expanded(
                  child: Column(
                    spacing: 4,
                    children: [
                      Text(
                        '${currency.isEmpty ? '' : '$currency '}${number.toStringAsFixed(2)}',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          color: accent ? const Color(0xffb91c1c) : null,
                        ),
                      ),
                      Text(
                        title,
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.labelSmall,
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  String? statusOf(Json row) {
    final status =
        (current == 'deals'
            ? row['stage'] ?? row['deal_stage'] ?? row['dealStage']
            : null) ??
        row['status'] ??
        row['priority'];
    if (status is Map) {
      return labelOf(status['label'] ?? status['name'] ?? status['value']);
    }
    final label = labelOf(status);
    return label == null ? null : pretty(label);
  }

  Widget tile(Json row) {
    final status = statusOf(row);
    final lower = status?.toLowerCase() ?? '';
    final color = switch (lower) {
      'paid' ||
      'won' ||
      'qualified' ||
      'done' ||
      'completed' => const Color(0xff168245),
      'overdue' || 'lost' || 'cancelled' => const Color(0xffdc2626),
      'unpaid' || 'high' || 'part paid' => const Color(0xffa65b08),
      _ => null,
    };
    final title = recordTitle(row);
    final subtitle = labelOf(
      row['subtitle'] ??
          row['company'] ??
          row['customer'] ??
          row['bill_to'] ??
          row['due_date'] ??
          row['email'],
    );
    final total = current == 'invoices'
        ? labelOf(row['formatted_total'] ?? row['total'])
        : null;
    return RecordTile(
      title: title,
      subtitle: subtitle,
      icon: ['invoices', 'tasks', 'credit_notes'].contains(current)
          ? sectionIcon(current)
          : null,
      color: color,
      animationOrder: 2,
      trailing: status == null && total == null
          ? null
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              spacing: 3,
              children: [
                if (total != null)
                  Text(
                    total,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                if (status != null) Pill(status, color: color),
              ],
            ),
      onTap: () => open(current, row['id']),
    );
  }

  Object? dealStage(Json row) {
    final stage = row['stage'] ?? row['deal_stage'] ?? row['dealStage'];
    return row['deal_stage_id'] ?? (stage is Map ? stage['id'] : null);
  }

  Object? dealPipeline(Json row) {
    final pipeline = row['pipeline'];
    return row['pipeline_id'] ?? (pipeline is Map ? pipeline['id'] : null);
  }

  bool canMoveDeal(Json row, Json destination) {
    final from = dealStage(row),
        to = dealStage(destination),
        pipeline = dealPipeline(row);
    return row['id'] != null &&
        from != null &&
        to != null &&
        from.toString() != to.toString() &&
        pipeline != null &&
        dealPipeline(destination)?.toString() == pipeline.toString();
  }

  Future<void> moveDeal(Json row, Json destination, VoidCallback reload) async {
    try {
      await repo.save({
        'deal_stage_id': dealStage(destination),
      }, id: row['id'].toString());
      if (mounted) reload();
    } catch (error) {
      if (mounted) toast(context, errorText(error));
    }
  }

  Widget pipeline(Map<String, List<Json>> groups, VoidCallback reload) =>
      ListView(
        padding: const EdgeInsets.all(16),
        scrollDirection: Axis.horizontal,
        children: [
          for (final (index, group) in groups.entries.indexed)
            Reveal(
              order: index,
              child: DragTarget<Json>(
                onWillAcceptWithDetails: (detail) =>
                    canMoveDeal(detail.data, group.value.first),
                onAcceptWithDetails: (detail) =>
                    moveDeal(detail.data, group.value.first, reload),
                builder: (context, incoming, _) => AnimatedContainer(
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 150),
                  width: 226,
                  margin: const EdgeInsets.only(right: 10),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.primary.withValues(
                      alpha: incoming.isEmpty ? .09 : .19,
                    ),
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: ListView(
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Flexible(
                              child: Text(
                                group.key,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            Pill(group.value.length.toString()),
                          ],
                        ),
                      ),
                      for (final row in group.value)
                        if (dealStage(row) != null && dealPipeline(row) != null)
                          LongPressDraggable<Json>(
                            data: row,
                            feedback: SizedBox(
                              width: 206,
                              child: Material(
                                type: MaterialType.transparency,
                                child: tile(row),
                              ),
                            ),
                            childWhenDragging: Opacity(
                              opacity: .4,
                              child: tile(row),
                            ),
                            child: tile(row),
                          )
                        else
                          tile(row),
                    ],
                  ),
                ),
              ),
            ),
        ],
      );

  Widget detail() {
    if (current == 'contacts' && session.feature('contact_detail')) {
      return ContactDetail(
        key: ValueKey(record),
        id: record!,
        api: api,
        edit: (row, fields) =>
            edit('contacts', row, () {}, fieldsOverride: fields),
        create: (resource, values) =>
            edit(resource, null, () {}, prefill: values),
        open: open,
        deleted: () => context.go('/contacts'),
      );
    }
    return ReadPanel(
      identity: (current, record, refresh),
      load: () => repo.detail(record!),
      render: (data, reload) => RecordDetail(
        resource: current,
        row: data as Json,
        onEdit: () => edit(current, data, reload),
        onReload: reload,
        session: session,
      ),
    );
  }

  Widget more() {
    final destinations = {
      for (final entry in session.menu) entry.name: entry.label,
      if (session.feature('calendar')) 'calendar': 'Calendar',
      if (session.feature('reports')) 'reports': 'Reports',
      'inbox': 'Inbox',
      'ai': 'AI Assistant',
      'settings': 'Settings',
    };
    final groups = [
      ('Sales', zoomViolet, ['deals', 'companies', 'contacts', 'leads']),
      (
        'Money',
        zoomTeal,
        ['invoices', 'billing-items', 'billing_items', 'expenses'],
      ),
      ('Work', zoomAmber, ['tasks', 'projects', 'calendar', 'tickets']),
      ('Insights', zoomCoral, ['reports', 'ai', 'inbox', 'settings']),
    ];
    final grouped = groups.expand((group) => group.$3).toSet();
    final all = [
      ...groups,
      (
        'Other modules',
        zoomViolet,
        destinations.keys.where((key) => !grouped.contains(key)).toList(),
      ),
    ];
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        for (final (index, (title, color, keys)) in all.indexed)
          if (keys.any(destinations.containsKey))
            Reveal(
              order: index,
              child: Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 8,
                  children: [
                    Text(title, style: Theme.of(context).textTheme.titleMedium),
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final columns = constraints.maxWidth >= 620 ? 4 : 2;
                        final width =
                            (constraints.maxWidth - (columns - 1) * 8) /
                            columns;
                        return Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final key in keys)
                              if (destinations[key] case final String label)
                                SizedBox(
                                  width: width,
                                  child: Surface(
                                    padding: EdgeInsets.zero,
                                    child: InkWell(
                                      borderRadius: BorderRadius.circular(22),
                                      onTap: () {
                                        HapticFeedback.selectionClick();
                                        context.push(
                                          '/${Uri.encodeComponent(key)}',
                                        );
                                      },
                                      child: Padding(
                                        padding: const EdgeInsets.all(10),
                                        child: Row(
                                          spacing: 8,
                                          children: [
                                            CircleAvatar(
                                              radius: 17,
                                              backgroundColor: color,
                                              foregroundColor: zoomInk,
                                              child: Icon(
                                                sectionIcon(key),
                                                size: 18,
                                              ),
                                            ),
                                            Expanded(
                                              child: Text(
                                                label,
                                                maxLines: 2,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                  fontWeight: FontWeight.w600,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                          ],
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
      ],
    );
  }
}

class RecordDetail extends StatelessWidget {
  const RecordDetail({
    required this.resource,
    required this.row,
    required this.onEdit,
    required this.onReload,
    required this.session,
    super.key,
  });
  final String resource;
  final Json row;
  final VoidCallback onEdit, onReload;
  final Session session;

  Future<void> openInvoice(BuildContext context, {bool pdf = false}) async {
    final id = row['id']?.toString() ?? '';
    if (!RegExp(r'^[0-9]+$').hasMatch(id)) return;
    final url = Uri.parse(
      '${session.server}/admin/invoices/$id${pdf ? '/pdf' : ''}',
    );
    try {
      if (!await launchUrl(url, mode: LaunchMode.externalApplication) &&
          context.mounted) {
        toast(context, 'Couldn’t open the CRM in your browser.');
      }
    } catch (_) {
      if (context.mounted) {
        toast(context, 'Couldn’t open the CRM in your browser.');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    List<MapEntry<String, dynamic>> listEntries(Object? raw) {
      if (raw is! List) return [];
      return [
        for (final (index, item) in raw.indexed)
          if (item is Map)
            MapEntry(
              labelOf(
                    item['description'] ??
                        item['name'] ??
                        item['label'] ??
                        item['payment_method'],
                  ) ??
                  (index + 1).toString(),
              item['formatted_total'] ??
                  item['total'] ??
                  item['amount'] ??
                  item['filename'] ??
                  item,
            )
          else
            MapEntry((index + 1).toString(), item),
      ];
    }

    final bill = resource == 'invoices' || resource == 'credit_notes';
    final sections = <String, List<MapEntry<String, dynamic>>>{
      'Overview': row.entries
          .where(
            (entry) =>
                entry.value != null &&
                entry.value is! List &&
                (bill
                    ? [
                        'date',
                        'issue_date',
                        'due_date',
                        'amount_paid',
                        'amount_due',
                        'balance',
                        'currency',
                      ].contains(entry.key)
                    : ![
                        'id',
                        'display_name',
                        'name',
                        'title',
                      ].contains(entry.key)),
          )
          .toList(),
      if (bill) ...{
        'Items': listEntries(row['items'] ?? row['line_items']),
        'Payments': listEntries(row['payments']),
        'Files': listEntries(row['files'] ?? row['attachments']),
      } else
        for (final entry in row.entries)
          if (entry.value is List && (entry.value as List).isNotEmpty)
            pretty(entry.key): listEntries(entry.value),
    };
    final amount = bill
        ? labelOf(row['formatted_total'] ?? row['total'])
        : null;
    final status = labelOf(row['status']);
    final paid = num.tryParse(row['amount_paid']?.toString() ?? '');
    final total = num.tryParse(row['total']?.toString() ?? '');
    return DefaultTabController(
      length: sections.length,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 10,
          children: [
            if (bill)
              Text(
                recordTitle(row),
                style: Theme.of(
                  context,
                ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
              ),
            Reveal(
              child: MetricCard(
                amount == null
                    ? pretty(resource)
                    : labelOf(
                            row['customer'] ?? row['company'] ?? row['bill_to'],
                          ) ??
                          recordTitle(row),
                amount ?? recordTitle(row),
                subtitle: status,
                progress: paid != null && total != null && total > 0
                    ? (paid / total).clamp(0.0, 1.0)
                    : null,
              ),
            ),
            if (resource == 'tasks' && session.feature('task_timers'))
              TaskTimer(
                session: session,
                id: row['id'].toString(),
                title: recordTitle(row),
              ),
            if (sections.length > 1)
              TabBar(
                isScrollable: true,
                tabAlignment: TabAlignment.start,
                tabs: [for (final name in sections.keys) Tab(text: name)],
              ),
            Expanded(
              child: TabBarView(
                physics: sections.length > 1
                    ? null
                    : const NeverScrollableScrollPhysics(),
                children: [
                  for (final entries in sections.values)
                    ListView(
                      children: [
                        Surface(
                          child: Column(
                            spacing: 12,
                            children: [
                              if (entries.isEmpty)
                                const Text('No additional details.'),
                              for (final entry in entries)
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  spacing: 8,
                                  children: [
                                    Expanded(
                                      child: Text(
                                        pretty(entry.key),
                                        style: TextStyle(
                                          color: Theme.of(
                                            context,
                                          ).colorScheme.onSurfaceVariant,
                                        ),
                                      ),
                                    ),
                                    Expanded(
                                      child: Text(
                                        display(entry.value),
                                        textAlign: TextAlign.end,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            ),
            Row(
              children: [
                if (resource == 'invoices')
                  SquareIcon(
                    Icons.picture_as_pdf_outlined,
                    'Open invoice PDF in browser',
                    () => openInvoice(context, pdf: true),
                  )
                else
                  SquareIcon(Icons.refresh, 'Reload', onReload),
                const SizedBox(width: 6),
                Expanded(child: GradientButton('Edit record', onEdit)),
                if (resource == 'invoices')
                  SquareIcon(
                    Icons.open_in_new,
                    'Open invoice actions in browser',
                    () => openInvoice(context),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
