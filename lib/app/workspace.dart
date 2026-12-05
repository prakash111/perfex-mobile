import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';
import '../core/extension_registry.dart';
import '../core/session.dart';
import '../data/repository.dart';
import '../shared/surfaces.dart';
import '../shared/motion.dart';
import '../shared/rich_text_field.dart';
import '../shared/widgets.dart';
import 'dashboard.dart';
import 'quick_create.dart';
import 'contact.dart';
import 'form.dart';
import 'inventory.dart';
import 'invoice_actions.dart';
import 'navigation.dart';
import 'workspace_tools.dart';
import 'theme.dart';

IconData sectionIcon(String key) =>
    AppExtensionRegistry.instance.menuIcon(key) ??
    switch (key) {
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
    this.inTab = false,
    super.key,
  });
  final Session session;
  final DateTime Function() clock;
  final bool startInBoard, inTab;
  final String? section, record;

  @override
  State<Workspace> createState() => _WorkspaceState();
}

class _WorkspaceState extends State<Workspace> {
  String search = '';
  int page = 1;
  String? filter;
  late bool board = widget.startInBoard;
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
    if (widget.section != oldWidget.section) {
      search = '';
      page = 1;
      filter = null;
      board = widget.startInBoard;
    }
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

  void openReport(String key) {
    final focused = FocusManager.instance.primaryFocus;
    unawaited(
      context.push('/report/${Uri.encodeComponent(key)}').then((_) {
        if (focused?.context?.mounted == true) focused?.requestFocus();
      }),
    );
  }

  Future<void> quickCreate(String resource) async {
    final repository = GenericResourceRepository(api, resource);
    try {
      final fields = await repository.fields(false);
      if (!mounted) return;
      final saved = await QuickCreateSheet.show(
        context,
        repository,
        fields,
        createLabel(resource),
      );
      if (!mounted) return;
      if (saved is Json && resource == 'invoices') {
        await edit(
          resource,
          null,
          () => setState(() => refresh++),
          prefill: saved,
          fieldsOverride: fields,
          initialStep: 1,
        );
      } else if (saved == true) {
        setState(() => refresh++);
      }
    } catch (error) {
      if (mounted) toast(context, errorText(error));
    }
  }

  Future<void> edit(
    String resource,
    Json? row,
    VoidCallback reload, {
    Json prefill = const {},
    List<Json>? fieldsOverride,
    int initialStep = 0,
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
            initialStep: initialStep,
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
    AppExtensionRegistry.instance.hostActions = ExtensionHostActions(
      openForm: (ctx, res, {prefill = const {}, initialStep = 0}) => edit(
        res,
        null,
        () {
          if (mounted) setState(() => refresh++);
        },
        prefill: prefill,
        initialStep: initialStep,
      ),
      openRecord: (_, res, id) => open(res, id),
    );
    final menu = session.menu;
    final available =
        current != 'inventory' && menu.any((entry) => entry.name == current);
    final width = MediaQuery.sizeOf(context).width;
    final hasMaster = available && record != null && width >= 1000;
    String label(String key) =>
        AppExtensionRegistry.instance.menuLabel(key) ??
        switch (key) {
          'dashboard' => 'Home',
          'notification-preferences' => 'Notification settings',
          'ai' => 'AI Assistant',
          _ =>
            menu.where((row) => row.name == key).firstOrNull?.label ??
                pretty(key),
        };
    final extensionSection =
        available ||
            current == 'dashboard' ||
            current == 'more' ||
            current == 'inventory' ||
            current == 'report'
        ? null
        : AppExtensionRegistry.instance.sectionOverride(
            current,
            context,
            session,
          );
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
            'dashboard' => DashboardWorkspace(
              key: ValueKey((session.epoch, refresh)),
              api: api,
              clock: widget.clock,
              onReport: openReport,
              onRecord: open,
              onSearch: () => context.push('/search'),
              onNotifications: () => context.push('/notifications'),
              onTimer:
                  session.taskTimer != null &&
                      menu.any((row) => row.name == 'tasks')
                  ? () => open('tasks', session.taskTimer!['task_id'])
                  : null,
              actions: {
                for (final (key, title) in [
                  ('leads', 'Lead'),
                  ('invoices', 'Invoice'),
                  ('tasks', 'Task'),
                  ('expenses', 'Expense'),
                ])
                  if (canCreate(key)) title: () => unawaited(quickCreate(key)),
              },
              onAddDeal: canCreate('deals')
                  ? () => unawaited(quickCreate('deals'))
                  : null,
            ),
            'more' => more(),
            'inventory' => InventoryView(session: session),
            'leads' || 'tasks' || 'invoices' => const StatePanel(
              'Access restricted',
              message: 'Ask your administrator to give you access.',
              icon: Icons.lock_outline,
            ),
            'report' => reportPage(
              api,
              record,
              clock: widget.clock,
              onCreateInvoice: canCreate('invoices')
                  ? () =>
                        edit('invoices', null, () => setState(() => refresh++))
                  : null,
            ),
            _ => WorkspaceTools(
              session: session,
              clock: widget.clock,
              section: current,
              openRecord: open,
              openReport: openReport,
            ),
          };
    final hero = current == 'dashboard';
    final darkIcons =
        Theme.of(context).colorScheme.onPrimary.computeLuminance() < .5;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: hero
            ? (darkIcons ? Brightness.dark : Brightness.light)
            : (Theme.of(context).brightness == Brightness.dark
                  ? Brightness.light
                  : Brightness.dark),
        statusBarBrightness: hero
            ? (darkIcons ? Brightness.light : Brightness.dark)
            : Theme.of(context).brightness,
      ),
      child: Scaffold(
        appBar: hero || current == 'report' || extensionSection != null
            ? null
            : AppBar(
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
                    : record != null && Navigator.of(context).canPop()
                    ? Focus(autofocus: true, child: const BackButton())
                    : null,
                title: Text(label(current)),
                actions: [
                  if (session.taskTimer != null &&
                      current != 'tasks' &&
                      menu.any((row) => row.name == 'tasks'))
                    SquareIcon(
                      Icons.timer_outlined,
                      'Open running task timer',
                      () => open('tasks', session.taskTimer!['task_id']),
                    ),
                  if (available &&
                      (record == null || hasMaster) &&
                      canCreate(current))
                    SquareIcon(
                      Icons.add,
                      'New ${createLabel(current).toLowerCase()}',
                      () =>
                          edit(current, null, () => setState(() => refresh++)),
                    ),
                  if (current != 'search')
                    SquareIcon(
                      Icons.search,
                      'Search',
                      () => context.push('/search'),
                    ),
                  if (current != 'notifications')
                    SquareIcon(
                      Icons.notifications_outlined,
                      'Notifications',
                      () => context.push('/notifications'),
                    ),
                  ...AppExtensionRegistry.instance.widgetSlots(
                    'appbar_action',
                    context,
                    session,
                  ),
                  if (current == 'deals' && record == null)
                    SquareIcon(
                      board
                          ? Icons.view_list_outlined
                          : Icons.view_kanban_outlined,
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
              child: Padding(
                padding: EdgeInsets.only(
                  bottom:
                      widget.inTab &&
                          current != 'dashboard' &&
                          MediaQuery.viewInsetsOf(context).bottom == 0
                      ? 100 + MediaQuery.viewPaddingOf(context).bottom
                      : 0,
                ),
                child: body,
              ),
            ),
          ],
        ),
      ),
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
              padding: EdgeInsets.fromLTRB(
                16,
                2,
                16,
                widget.inTab ? dockedNavClearance(context) : 24,
              ),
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
        padding: EdgeInsets.fromLTRB(
          16,
          16,
          16,
          widget.inTab ? dockedNavClearance(context) : 16,
        ),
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
      render: (data, reload) {
        final row = data as Json;
        void openEdit() => edit(current, row, reload);
        Widget recordView([InvoicePanels? invoice]) => RecordDetail(
          resource: current,
          row: row,
          onEdit: openEdit,
          onReload: reload,
          session: session,
          invoice: invoice,
          host: ExtensionHostContext(
            session: session,
            openForm: (res, {prefill = const {}, initialStep = 0}) => edit(
              res,
              null,
              reload,
              prefill: prefill,
              initialStep: initialStep,
            ),
            openRecord: open,
          ),
        );
        return current == 'invoices' && session.feature('invoice_actions')
            ? InvoiceActions(
                key: ValueKey(record),
                session: session,
                id: record!,
                edit: openEdit,
                reload: reload,
                createTask: (type, refresh) => edit(
                  'tasks',
                  null,
                  refresh,
                  prefill: {
                    'taskable': {'type': type, 'id': record},
                  },
                ),
                builder: recordView,
              )
            : recordView();
      },
    );
  }

  Widget more() {
    final override = AppExtensionRegistry.instance.sectionOverride(
      'more',
      context,
      session,
    );
    if (override != null) return override;
    final extEntries = AppExtensionRegistry.instance.menuEntries(session);
    final destinations = {
      for (final entry in session.menu) entry.name: entry.label,
      if (session.feature('calendar')) 'calendar': 'Calendar',
      if (session.feature('reports')) 'reports': 'Reports',
      'inbox': 'Inbox',
      'ai': 'AI Assistant',
      'settings': 'Settings',
      for (final ext in extEntries) ext.key: ext.label,
    };
    final groups = [
      ('Sales', zoomViolet, ['deals', 'companies', 'contacts', 'leads']),
      (
        'Money',
        zoomTeal,
        ['invoices', 'billing-items', 'billing_items', 'expenses'],
      ),
      ('Work', zoomAmber, ['tasks', 'projects', 'calendar', 'tickets']),
      (
        'Insights',
        zoomCoral,
        [
          'reports',
          'ai',
          'inbox',
          'settings',
          for (final ext in extEntries)
            if (ext.group == 'Insights') ext.key,
        ],
      ),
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
      padding: EdgeInsets.fromLTRB(
        16,
        8,
        16,
        widget.inTab ? dockedNavClearance(context) : 24,
      ),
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
                                        if (const {
                                          'leads',
                                          'tasks',
                                          'invoices',
                                        }.contains(key)) {
                                          context.go('/$key');
                                        } else {
                                          context.push(
                                            '/more/${Uri.encodeComponent(key)}',
                                          );
                                        }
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
    this.invoice,
    this.host,
    super.key,
  });
  final String resource;
  final Json row;
  final VoidCallback onEdit, onReload;
  final Session session;
  final InvoicePanels? invoice;
  final ExtensionHostContext? host;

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
    final invoicePanels = invoice;
    if (invoicePanels != null) {
      sections['Overview']!.addAll(invoicePanels.overview.entries);
      for (final name in invoicePanels.tabs.keys) {
        sections.putIfAbsent(name, () => []);
      }
    }
    final recordId = row['id']?.toString() ?? '';
    final effectiveHost = host ?? ExtensionHostContext(session: session);
    final extActions = AppExtensionRegistry.instance.recordActions(
      session,
      resource,
    );
    final extSlots = AppExtensionRegistry.instance.recordSlots(
      session,
      resource,
    );
    final slotWidgets = <String, Widget>{
      for (final slot in extSlots)
        slot.title:
            AppExtensionRegistry.instance.buildRecordSlot(
              slot,
              context,
              effectiveHost,
              resource,
              recordId,
              row,
            ) ??
            const SizedBox.shrink(),
    };
    for (final name in slotWidgets.keys) {
      sections.putIfAbsent(name, () => []);
    }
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
                  for (final section in sections.entries)
                    invoicePanels?.tabs[section.key] ??
                        slotWidgets[section.key] ??
                        ListView(
                          children: [
                            Surface(
                              child: Column(
                                spacing: 12,
                                children: [
                                  if (section.value.isEmpty)
                                    const Text('No additional details.'),
                                  for (final entry in section.value)
                                    if (RichTextDocument.isDocumentValue(
                                      entry.value,
                                    ))
                                      Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        spacing: 6,
                                        children: [
                                          Text(
                                            pretty(entry.key),
                                            style: TextStyle(
                                              color: Theme.of(
                                                context,
                                              ).colorScheme.onSurfaceVariant,
                                            ),
                                          ),
                                          RichTextView(document: entry.value),
                                        ],
                                      )
                                    else
                                      Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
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
            if (invoicePanels != null)
              Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 8,
                children: [
                  if (extActions.isNotEmpty)
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final action in extActions)
                          OutlinedButton.icon(
                            onPressed: () => action.onTap(
                              context,
                              effectiveHost,
                              resource,
                              recordId,
                              row,
                            ),
                            icon: Icon(action.icon, size: 18),
                            label: Text(action.label),
                          ),
                      ],
                    ),
                  invoicePanels.footer,
                ],
              )
            else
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
                  for (final action in extActions) ...[
                    const SizedBox(width: 6),
                    SquareIcon(
                      action.icon,
                      action.label,
                      () => action.onTap(
                        context,
                        effectiveHost,
                        resource,
                        recordId,
                        row,
                      ),
                    ),
                  ],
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
