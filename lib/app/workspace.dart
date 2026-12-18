import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import '../core/extension_registry.dart';
import '../core/module_visibility.dart';
import '../core/session.dart';
import '../data/repository.dart';
import '../extensions/mobile_parity/mobile_parity_client.dart';
import '../extensions/mobile_parity/p2_collaboration_and_modules.dart';
import '../shared/app_link_opener.dart';
import '../shared/app_scaffold.dart';
import '../shared/formatters.dart';
import '../shared/in_app_file_viewer.dart';
import '../shared/label_resolver.dart';
import '../shared/module_unavailable_screen.dart';
import '../shared/record_action_registry.dart';
import '../shared/record_inputs.dart';
import '../shared/surfaces.dart';
import '../shared/motion.dart';
import '../shared/rich_text_field.dart';
import '../shared/widgets.dart';
import 'dashboard.dart';
import 'contact.dart';
import 'documents_screen.dart';
import 'form.dart';
import 'inventory.dart';
import 'invoice_actions.dart';
import 'invoices_screen.dart';
import 'navigation.dart';
import 'quote_wizard_screen.dart';
import 'workspace_tools.dart';
import 'theme.dart';
import '../i18n/app_strings.dart';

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
    this.parentRoute,
    super.key,
  });
  final Session session;
  final DateTime Function() clock;
  final bool startInBoard, inTab;
  final String? section, record, parentRoute;

  @override
  State<Workspace> createState() => _WorkspaceState();
}

class _SectionFilterState {
  String search = '';
  int page = 1;
  String? filter;
  bool? board;
}

class _WorkspaceState extends State<Workspace> {
  final Map<String, _SectionFilterState> _sectionStates = {};
  final Map<String, ScrollController> _scrollControllers = {};
  int refresh = 0;
  int searchReset = 0;
  Session get session => widget.session;
  String get current => widget.section ?? 'dashboard';
  String? get record => widget.record;
  CrmRepository get api => CrmRepository(session);
  GenericResourceRepository get repo => GenericResourceRepository(api, current);

  _SectionFilterState get _secState =>
      _sectionStates.putIfAbsent(current, _SectionFilterState.new);

  String get search => _secState.search;
  set search(String v) => _secState.search = v;

  int get page => _secState.page;
  set page(int v) => _secState.page = v;

  String? get filter => _secState.filter;
  set filter(String? v) => _secState.filter = v;

  bool get board => _secState.board ?? widget.startInBoard;
  set board(bool v) => _secState.board = v;

  ScrollController _controllerFor(String key) =>
      _scrollControllers.putIfAbsent(key, ScrollController.new);

  @override
  void initState() {
    super.initState();
    widget.session.resourceRevision.addListener(_onResourceRevision);
  }

  void _onResourceRevision() {
    final changed = widget.session.lastChangedResource;
    if (changed == null || changed == current) {
      if (mounted) setState(() => refresh++);
    }
  }

  @override
  void dispose() {
    widget.session.resourceRevision.removeListener(_onResourceRevision);
    for (final c in _scrollControllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  String createLabel(String resource) => switch (resource) {
    'companies' => tr('Company'),
    'billing-items' || 'billing_items' => tr('Billing item'),
    'credit-notes' || 'credit_notes' => tr('Credit note'),
    'knowledge-base' || 'knowledge_base' => tr('Article'),
    'knowledge_articles' => tr('Article'),
    _ => trLabel(
      pretty(
        resource.endsWith('s')
            ? resource.substring(0, resource.length - 1)
            : resource,
      ),
    ),
  };

  void open(String resource, Object? id) {
    if (id == null) return;
    if (!session.moduleVisibility.isVisible(resource, ModuleSection.any)) {
      context.push('/unavailable');
      return;
    }
    if (!session.menu.any((row) => row.name == resource)) return;
    final path =
        '/resources/${Uri.encodeComponent(resource)}/${Uri.encodeComponent(id.toString())}';
    if (MediaQuery.sizeOf(context).width >= 1000 && current == resource) {
      context.go(path);
    } else {
      context.push(path);
    }
  }

  void openReport(String key) {
    if (!session.moduleVisibility.isVisible('reports', ModuleSection.any)) {
      context.push('/unavailable');
      return;
    }
    final focused = FocusManager.instance.primaryFocus;
    unawaited(
      context.push('/report/${Uri.encodeComponent(key)}').then((_) {
        if (focused?.context?.mounted == true) focused?.requestFocus();
      }),
    );
  }

  Future<void> quickCreate(String resource) async {
    if (!session.moduleVisibility.isVisible(resource, ModuleSection.any) ||
        !session.moduleVisibility.isVisible(
          resource,
          ModuleSection.quickCreate,
        )) {
      return;
    }
    if (resource == 'documents' || resource == 'quote') {
      final saved = await openQuoteWizard(
        context,
        session,
        initialType: 'quote',
      );
      if (saved != null && mounted) setState(() => refresh++);
      return;
    }
    await edit(resource, null, () => setState(() => refresh++));
  }

  Future<void> edit(
    String resource,
    Json? row,
    VoidCallback reload, {
    Json prefill = const {},
    List<Json>? fieldsOverride,
    int initialStep = 0,
    bool resumeDraft = false,
    String? draftKeyOverride,
  }) async {
    if (resource == 'documents') {
      final saved = await openQuoteWizard(
        context,
        session,
        documentId: int.tryParse(row?['id']?.toString() ?? ''),
        initialType:
            row?['type']?.toString() ?? prefill['type']?.toString() ?? 'quote',
        initialPrefill: prefill.isEmpty ? null : prefill,
        lockBillingParty: prefill['billing_party_locked'] == true,
      );
      if (saved != null && mounted) {
        reload();
      }
      return;
    }
    final repository = GenericResourceRepository(api, resource);
    final label = createLabel(resource);
    final nav =
        rootNavigatorKey.currentState ??
        Navigator.of(context, rootNavigator: true);
    try {
      final saved = await nav.push<Object?>(
        MaterialPageRoute<Object?>(
          settings: RouteSettings(
            name: '/wizard/${repository.name}/${row == null ? 'new' : 'edit'}',
          ),
          builder: (_) => fieldsOverride != null
              ? RecordForm(
                  repository,
                  fieldsOverride,
                  row,
                  resourceLabel: label,
                  prefill: prefill,
                  initialStep: initialStep,
                  resumeDraft: resumeDraft,
                  draftKeyOverride: draftKeyOverride,
                )
              : RecordWizardScreen(
                  repo: repository,
                  resourceLabel: label,
                  row: row,
                  prefill: prefill,
                  initialStep: initialStep,
                  resumeDraft: resumeDraft,
                  draftKeyOverride: draftKeyOverride,
                ),
        ),
      );
      if ((saved == true || saved is Json) && mounted) {
        reload();
        if (resource == 'contacts' || prefill.isNotEmpty) {
          toast(context, tr('{0} saved', [label]));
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
            ? tr('Edits synced')
            : tr('Rejected edits: {0}', [failures.join(', ')]),
      );
    } catch (error) {
      if (mounted) toast(context, errorText(error));
    }
  }

  bool canCreate(String resource) {
    if (!session.moduleVisibility.isVisible(resource, ModuleSection.any)) {
      return false;
    }
    return session.bootstrap['permissions']?[resource]?['create'] == true ||
        MobileParityState.instance.quickCreateItems.any(
          (item) => item['key'] == resource,
        );
  }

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
    final visibility = session.moduleVisibility;
    final currentVisible =
        current == 'dashboard' ||
        current == 'search' ||
        visibility.isVisible(
          current == 'report' ? 'reports' : current,
          ModuleSection.any,
        );
    final available =
        current != 'inventory' &&
        currentVisible &&
        menu.any((entry) => entry.name == current);
    final width = MediaQuery.sizeOf(context).width;
    final hasMaster = available && record != null && width >= 1000;
    String label(String key) => trLabel(
      AppExtensionRegistry.instance.menuLabel(key) ??
          switch (key) {
            'dashboard' => 'Home',
            'notification-preferences' => 'Notification settings',
            'ai' => 'AI Assistant',
            'ai-history' || 'ai_history' => 'AI History',
            _ =>
              menu.where((row) => row.name == key).firstOrNull?.label ??
                  pretty(key),
          },
    );
    final extensionSection =
        !currentVisible ||
            current == 'dashboard' ||
            current == 'inventory' ||
            current == 'report' ||
            (available &&
                current != 'billing_items' &&
                current != 'billing-items')
        ? null
        : AppExtensionRegistry.instance.sectionOverride(
            current,
            context,
            session,
          );
    final body =
        extensionSection ??
        (!currentVisible
            ? const ModuleUnavailableView()
            : available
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
                          visibility.isVisible('tasks', ModuleSection.any) &&
                          menu.any((row) => row.name == 'tasks')
                      ? () => open('tasks', session.taskTimer!['task_id'])
                      : null,
                  actions: {
                    for (final (key, title) in [
                      ('leads', 'Lead'),
                      ('documents', 'Quote'),
                      ('invoices', 'Invoice'),
                      ('tasks', 'Task'),
                      ('expenses', 'Expense'),
                    ])
                      if (canCreate(key) &&
                          visibility.isVisible(key, ModuleSection.dashboard) &&
                          visibility.isVisible(key, ModuleSection.quickCreate))
                        title: () => unawaited(quickCreate(key)),
                  },
                  onAddDeal:
                      canCreate('deals') &&
                          visibility.isVisible(
                            'deals',
                            ModuleSection.dashboard,
                          ) &&
                          visibility.isVisible(
                            'deals',
                            ModuleSection.quickCreate,
                          )
                      ? () => unawaited(quickCreate('deals'))
                      : null,
                  onResumeDraft: (resource, draftKey) {
                    if (!canCreate(resource)) return;
                    unawaited(
                      edit(
                        resource,
                        null,
                        () => setState(() => refresh++),
                        resumeDraft: true,
                        draftKeyOverride: draftKey,
                      ),
                    );
                  },
                ),
                'more' => more(),
                'inventory' => InventoryView(session: session),
                'leads' || 'tasks' || 'invoices' =>
                  visibility.isVisible(current, ModuleSection.any)
                      ? StatePanel(
                          tr('Access restricted'),
                          message: tr(
                            'Ask your administrator to give you access.',
                          ),
                          icon: Icons.lock_outline,
                        )
                      : const ModuleUnavailableView(),
                'report' => reportPage(
                  api,
                  record,
                  clock: widget.clock,
                  onCreateInvoice:
                      canCreate('invoices') &&
                          visibility.isVisible(
                            'invoices',
                            ModuleSection.quickCreate,
                          )
                      ? () => edit(
                          'invoices',
                          null,
                          () => setState(() => refresh++),
                        )
                      : null,
                ),
                _ => WorkspaceTools(
                  session: session,
                  clock: widget.clock,
                  section: current,
                  openRecord: open,
                  openReport: openReport,
                ),
              });
    final hero = current == 'dashboard';
    final isTabRoot =
        widget.inTab &&
        record == null &&
        const {
          'dashboard',
          'leads',
          'tasks',
          'invoices',
          'more',
        }.contains(current);
    final fallbackParent = isTabRoot
        ? null
        : record != null
        ? (const {'leads', 'tasks', 'invoices'}.contains(current)
              ? '/$current'
              : '/more/$current')
        : (current == 'search' || current == 'notifications')
        ? '/'
        : (widget.parentRoute ?? '/more');
    final hasInlineSearch =
        (available && record == null) ||
        current == 'inventory' ||
        current == 'billing_items' ||
        current == 'billing-items' ||
        current == 'more' ||
        current == 'search';
    final selfManagingExtScreen = extensionSection != null && current != 'more';
    final darkIcons =
        Theme.of(context).colorScheme.onPrimary.computeLuminance() < .5;
    final overlay = SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: hero
          ? (darkIcons ? Brightness.dark : Brightness.light)
          : (Theme.of(context).brightness == Brightness.dark
                ? Brightness.light
                : Brightness.dark),
      statusBarBrightness: hero
          ? (darkIcons ? Brightness.light : Brightness.dark)
          : Theme.of(context).brightness,
    );
    if (selfManagingExtScreen) {
      return AnnotatedRegion<SystemUiOverlayStyle>(value: overlay, child: body);
    }
    if (available && current == 'invoices' && record == null && !hasMaster) {
      return AnnotatedRegion<SystemUiOverlayStyle>(
        value: overlay,
        child: InvoicesScreen(
          key: ValueKey((session.epoch, refresh)),
          session: session,
          inTab: widget.inTab,
          onCreateInvoice: () =>
              edit('invoices', null, () => setState(() => refresh++)),
          onOpenInvoice: (id) => open('invoices', id),
          trailingActions: [
            if (session.taskTimer != null &&
                menu.any((row) => row.name == 'tasks'))
              SquareIcon(
                Icons.timer_outlined,
                tr('Open running task timer'),
                () => open('tasks', session.taskTimer!['task_id']),
              ),
            if (visibility.isVisible('notifications'))
              SquareIcon(
                Icons.notifications_outlined,
                tr('Notifications'),
                () => context.push('/notifications'),
              ),
          ],
        ),
      );
    }
    return AppScaffold(
      title: label(current),
      isTabRoot: isTabRoot,
      parentRoute: fallbackParent,
      hideAppBar: hero || current == 'report',
      inTab: widget.inTab && !hero,
      hasInlineSearch: hasInlineSearch,
      statusBarStyle: overlay,
      onBackPressed: current == 'contacts' && record != null
          ? () {
              if (context.canPop()) {
                context.pop();
              } else {
                context.go('/more/contacts');
              }
            }
          : null,
      actions: [
        if (session.taskTimer != null &&
            current != 'tasks' &&
            menu.any((row) => row.name == 'tasks'))
          SquareIcon(
            Icons.timer_outlined,
            tr('Open running task timer'),
            () => open('tasks', session.taskTimer!['task_id']),
          ),
        if (!hasInlineSearch && current != 'search')
          SquareIcon(
            Icons.search,
            tr('Search CRM'),
            () => context.push('/search'),
          ),
        if (visibility.isVisible('notifications') &&
            current != 'notifications' &&
            current != 'billing_items' &&
            current != 'billing-items')
          SquareIcon(
            Icons.notifications_outlined,
            tr('Notifications'),
            () => context.push('/notifications'),
          ),
        ...AppExtensionRegistry.instance.widgetSlots(
          'appbar_action',
          context,
          session,
        ),
        if (current == 'deals' && record == null)
          SquareIcon(
            board ? Icons.view_list_outlined : Icons.view_kanban_outlined,
            board ? tr('List view') : tr('Pipeline board'),
            () => setState(() => board = !board),
          ),
      ],
      floatingActionButton:
          available &&
              (record == null || hasMaster) &&
              canCreate(current) &&
              visibility.isVisible(current, ModuleSection.quickCreate)
          ? FloatingActionButton.extended(
              heroTag: 'fab-$current',
              onPressed: () =>
                  edit(current, null, () => setState(() => refresh++)),
              icon: const Icon(Icons.add_rounded),
              label: Text(addRecordLabel()),
            )
          : null,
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
          Expanded(child: body),
        ],
      ),
    );
  }

  String get listLabel => switch (current) {
    'knowledge_articles' ||
    'knowledge-base' ||
    'knowledge_base' => tr('Knowledge base articles'),
    _ => trLabel(pretty(current)),
  };

  String addRecordLabel({bool lowercase = false}) {
    if (current == 'projects') return tr('Add project');
    final name = createLabel(current);
    return tr('Add {0}', [lowercase ? name.toLowerCase() : name]);
  }

  String get listSearchLabel => switch (current) {
    'knowledge_articles' ||
    'knowledge-base' ||
    'knowledge_base' => tr('Search knowledge base articles…'),
    _ => tr('Search {0}…', [listLabel.toLowerCase()]),
  };

  Widget listing() => Column(
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        child: SearchField(
          key: ValueKey('workspace-search-$current-$searchReset'),
          initialValue: search,
          hintText: listSearchLabel,
          debounce: const Duration(milliseconds: 260),
          onChanged: (value) {
            final next = value.trim();
            if (next == search) return;
            setState(() {
              search = next;
              page = 1;
              filter = null;
            });
          },
          onCleared: () {
            setState(() {
              search = '';
              page = 1;
              filter = null;
              searchReset++;
            });
          },
          onSubmitted: (value) {
            final next = value.trim();
            setState(() {
              search = next;
              page = 1;
              filter = null;
            });
          },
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
                  : statusOf(row) ?? tr('No status');
              groups.putIfAbsent(label, () => []).add(row);
            }

            if (board && current == 'deals' && groups.isNotEmpty) {
              return pipeline(groups, reload);
            }
            return ListView(
              key: PageStorageKey('workspace-list-$current'),
              controller: _controllerFor(current),
              padding: EdgeInsets.fromLTRB(
                16,
                2,
                16,
                (widget.inTab ? dockedNavClearance(context) : 24) + 72,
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
                          label: Text(tr('All')),
                          selected: filter == null,
                          onSelected: (_) => setState(() => filter = null),
                        ),
                        for (final status
                            in current == 'tasks'
                                ? ['Today', 'Upcoming', 'Overdue', 'Done']
                                : groups.keys)
                          ChoiceChip(
                            label: Text(trLabel(status)),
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
                        ? tr('No {0} yet', [listLabel.toLowerCase()])
                        : tr('No results found'),
                    message: search.isEmpty && filter == null
                        ? tr('New {0} will appear here.', [
                            listLabel.toLowerCase(),
                          ])
                        : tr('Try a different search or filter.'),
                    icon: sectionIcon(current),
                    label: addRecordLabel(lowercase: true),
                    action:
                        search.isEmpty &&
                            canCreate(current) &&
                            session.moduleVisibility.isVisible(
                              current,
                              ModuleSection.quickCreate,
                            )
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
                        tooltip: tr('Previous page'),
                        onPressed: page > 1
                            ? () => setState(() {
                                page--;
                                filter = null;
                              })
                            : null,
                        icon: const Icon(Icons.chevron_left),
                      ),
                      Text(
                        tr('Page {0}', [
                          MaterialLocalizations.of(context).formatDecimal(page),
                        ]),
                      ),
                      IconButton(
                        tooltip: tr('Next page'),
                        onPressed: page < (data['last_page'] as int? ?? 1)
                            ? () => setState(() {
                                page++;
                                filter = null;
                              })
                            : null,
                        icon: const Icon(Icons.chevron_right),
                      ),
                      IconButton(
                        tooltip: tr('Reload'),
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
      final status = statusOf(row)?.toLowerCase() ?? '';
      if (status == 'draft' || status == 'cancelled') continue;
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
                ('Outstanding', outstanding, false),
                ('Overdue', overdue, true),
              ])
                Expanded(
                  child: Column(
                    spacing: 4,
                    children: [
                      Text(
                        MoneyFormatter.format(number, currency: currency),
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          color: accent ? const Color(0xffb91c1c) : null,
                        ),
                      ),
                      Text(
                        tr(title),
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
    final isNumberedDoc = const {
      'invoices',
      'credit_notes',
      'documents',
      'estimates',
      'proposals',
      'expenses',
      'contracts',
      'tickets',
    }.contains(current);
    final isMoneyMod = const {
      'invoices',
      'credit_notes',
      'documents',
      'estimates',
      'proposals',
      'expenses',
      'deals',
    }.contains(current);
    final title = isNumberedDoc
        ? DocumentNumberFormatter.format(row, fallbackLabel: recordTitle(row))
        : recordTitle(row);
    final rawDue = labelOf(row['due_date']);
    final subtitle = labelOf(
      row['subtitle'] ??
          row['customer_name'] ??
          row['company'] ??
          row['customer'] ??
          row['bill_to'] ??
          row['billing_name'] ??
          (rawDue != null ? formatRecordDate(rawDue, false, null) : null) ??
          row['email'],
    );
    final total = isMoneyMod
        ? MoneyFormatter.formattedFromRow(row) ??
              MoneyFormatter.format(
                row['total'] ?? row['amount'],
                currency:
                    row['currency']?.toString() ??
                    session.bootstrap['currency']?.toString(),
                symbol: row['currency_symbol']?.toString(),
              )
        : labelOf(row['formatted_total']);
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
                if (status != null) Pill(trLabel(status), color: color),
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
    if (current == 'documents' && int.tryParse(record ?? '') != null) {
      return DocumentDetailScreen(
        key: ValueKey('doc_detail_$record'),
        session: session,
        documentId: int.parse(record!),
      );
    }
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
    final visibility = session.moduleVisibility;
    final extEntries = AppExtensionRegistry.instance.menuEntries(session);
    final rawDestinations = {
      for (final entry in session.menu) entry.name: entry.label,
      if (session.feature('calendar')) 'calendar': 'Calendar',
      if (session.feature('reports')) 'reports': 'Reports',
      'inbox': 'Inbox',
      'ai': 'AI Assistant',
      'settings': 'Settings',
      for (final ext in extEntries) ext.key: ext.label,
    };
    final destinations = <String, String>{
      for (final entry in rawDestinations.entries)
        if (visibility.isVisible(entry.key, ModuleSection.more))
          entry.key: entry.value,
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
                    Text(
                      trLabel(title),
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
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

class RecordDetail extends StatefulWidget {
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

  @override
  State<RecordDetail> createState() => _RecordDetailState();
}

class _RecordDetailState extends State<RecordDetail> {
  late Json _row = Json.from(widget.row);
  bool _taskBusy = false;
  List<Json> _taskChecklists = const [];
  List<Json>? _fetchedTimesheets;

  String get resource => widget.resource;
  VoidCallback get onEdit => widget.onEdit;
  VoidCallback get onReload => widget.onReload;
  Session get session => widget.session;
  InvoicePanels? get invoice => widget.invoice;
  ExtensionHostContext? get host => widget.host;

  @override
  void initState() {
    super.initState();
    if (resource == 'tasks') {
      unawaited(_loadTaskExtras());
    }
  }

  @override
  void didUpdateWidget(RecordDetail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.row, widget.row)) {
      _row = Json.from(widget.row);
      if (resource == 'tasks') {
        unawaited(_loadTaskExtras());
      }
    }
  }

  Future<void> _loadTaskExtras() async {
    final id = int.tryParse(_row['id']?.toString() ?? '');
    if (id == null || session.stage != Stage.ready) return;
    final client = MobileParityClient(session);
    try {
      final res = await client.taskChecklists(id);
      if (mounted && res['data'] is List) {
        setState(() {
          _taskChecklists = [
            for (final c in res['data'] as List)
              if (c is Map) Json.from(c),
          ];
        });
      }
    } catch (_) {}
    if ((_row['time_entries'] as List?)?.isNotEmpty != true) {
      try {
        final res = await client.taskTimesheets(id);
        if (mounted && res['data'] is List) {
          setState(() {
            _fetchedTimesheets = [
              for (final t in res['data'] as List)
                if (t is Map) Json.from(t),
            ];
          });
        }
      } catch (_) {}
    }
  }

  static Color _parseHexColor(String? hex, Color fallback) {
    if (hex == null || hex.trim().isEmpty) return fallback;
    final clean = hex.trim().replaceFirst('#', '');
    if (clean.length == 6) {
      final parsed = int.tryParse('FF$clean', radix: 16);
      if (parsed != null) return Color(parsed);
    }
    return fallback;
  }

  Future<void> openInvoice(BuildContext context, {bool pdf = false}) async {
    final id = _row['id']?.toString() ?? '';
    if (!RegExp(r'^[0-9]+$').hasMatch(id)) return;
    if (pdf) {
      await InAppFileViewerScreen.openFromEndpoint(
        context,
        session,
        endpointPath: 'flutter/v1/invoices/$id/pdf',
        title: tr('Invoice #{0}', [id]),
        fileName: 'invoice-$id.pdf',
      );
      return;
    }
    await AppLinkOpener.openCrmPath(
      context,
      session,
      '/admin/invoices/$id',
      title: tr('Invoice #{0}', [id]),
    );
  }

  List<Json> _taskStatusesFromRow() {
    final raw = _row['available_statuses'];
    if (raw is List) {
      return [
        for (final s in raw)
          if (s is Map) Json.from(s),
      ];
    }
    return const [];
  }

  List<Json> _taskUsers(String detailKey, String idKey) {
    final details = _row[detailKey];
    if (details is List && details.isNotEmpty) {
      return [
        for (final item in details)
          if (item is Map) Json.from(item),
      ];
    }
    final raw = _row[idKey];
    if (raw is List && raw.isNotEmpty) {
      return [
        for (final item in raw)
          if (item is Map)
            Json.from(item)
          else
            <String, dynamic>{'id': item, 'name': 'User #$item'},
      ];
    }
    return const [];
  }

  bool get _isFollowingTask {
    if (_row['is_following'] == true) return true;
    final myId = (session.bootstrap['staff'] as Map?)?['id']?.toString();
    if (myId != null && myId.isNotEmpty) {
      for (final f in _taskUsers('follower_details', 'followers')) {
        if (f['id']?.toString() == myId) return true;
      }
      final raw = _row['followers'];
      if (raw is List && raw.any((e) => e?.toString() == myId)) return true;
    }
    return false;
  }

  Future<void> _persistCachedTask(Json updatedTask) async {
    final cache = session.cache;
    final id = updatedTask['id']?.toString() ?? _row['id']?.toString();
    if (cache == null || id == null || id.isEmpty) return;
    final repo = CrmRepository(session);
    await cache
        .put(repo.key('resources/tasks/$id', null), updatedTask)
        .catchError((Object _) {});
  }

  Future<void> _showChangeTaskStatusSheet(BuildContext context) async {
    final id = int.tryParse(_row['id']?.toString() ?? '');
    if (id == null) return;
    var statuses = _taskStatusesFromRow();
    if (statuses.isEmpty) {
      try {
        final res = await MobileParityClient(session).taskStatuses();
        statuses = [
          for (final item in (res['data'] as List? ?? const []))
            if (item is Map) Json.from(item),
        ];
        if (statuses.isNotEmpty && mounted) {
          setState(() => _row['available_statuses'] = statuses);
        }
      } catch (e) {
        if (context.mounted) toast(context, errorText(e));
        return;
      }
    }
    if (!context.mounted) return;
    if (statuses.isEmpty) {
      toast(context, tr('No task statuses available.'));
      return;
    }
    final currentStatusId =
        (_row['status'] is Map ? _row['status']['id'] : null) ??
        _row['task_status_id'];
    final chosen = await showAppSheet<Json>(
      context: context,
      builder: (sheetCtx) => AppSheetFrame(
        title: tr('Change status'),
        subtitle: recordTitle(_row),
        icon: Icons.swap_horiz_rounded,
        footer: OutlinedButton(
          onPressed: () => Navigator.of(sheetCtx).pop(),
          child: Text(tr('Cancel')),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final s in statuses)
              ListTile(
                leading: CircleAvatar(
                  radius: 8,
                  backgroundColor: _parseHexColor(
                    s['color']?.toString(),
                    Theme.of(sheetCtx).colorScheme.primary,
                  ),
                ),
                title: Text(
                  s['name']?.toString() ?? tr('Status'),
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: s['group'] != null
                    ? Text(pretty(s['group'].toString()))
                    : null,
                trailing: s['id']?.toString() == currentStatusId?.toString()
                    ? Icon(
                        Icons.check_rounded,
                        color: Theme.of(sheetCtx).colorScheme.primary,
                      )
                    : null,
                onTap: () => Navigator.of(sheetCtx).pop(s),
              ),
          ],
        ),
      ),
    );
    if (chosen == null || !context.mounted) return;
    if (chosen['id']?.toString() == currentStatusId?.toString()) return;
    await _runTaskStatusTransition(
      context,
      action: 'status',
      targetStatus: chosen,
    );
  }

  Future<void> _runTaskStatusTransition(
    BuildContext context, {
    required String action,
    Json? targetStatus,
    bool allowUndo = true,
  }) async {
    final id = int.tryParse(_row['id']?.toString() ?? '');
    if (id == null || _taskBusy) return;
    final previousRow = Json.from(_row);
    final prevStatus = previousRow['status'] is Map
        ? Json.from(previousRow['status'] as Map)
        : null;
    final prevStatusId = prevStatus?['id'] ?? previousRow['task_status_id'];

    final statuses = _taskStatusesFromRow();
    Json? optimisticStatus = targetStatus;
    if (optimisticStatus == null && action == 'complete') {
      optimisticStatus = statuses
          .where((s) => s['is_closed'] == true || s['group'] == 'closed')
          .firstOrNull;
    } else if (optimisticStatus == null && action == 'reopen') {
      optimisticStatus = statuses
          .where((s) => s['is_closed'] != true && s['group'] != 'closed')
          .firstOrNull;
    }

    setState(() {
      _taskBusy = true;
      if (optimisticStatus != null) {
        _row['status'] = optimisticStatus;
        _row['task_status_id'] = optimisticStatus['id'];
        if (optimisticStatus['is_closed'] == true || action == 'complete') {
          _row['completed_at'] ??= DateTime.now().toIso8601String();
        } else {
          _row['completed_at'] = null;
        }
      } else if (action == 'complete') {
        _row['completed_at'] = DateTime.now().toIso8601String();
      } else if (action == 'reopen') {
        _row['completed_at'] = null;
      }
    });

    try {
      final res = await MobileParityClient(session).taskAction(
        id,
        action,
        data: targetStatus != null ? {'status_id': targetStatus['id']} : null,
      );
      final serverTask = res['task'];
      if (serverTask is Map) {
        final merged = Json.from(serverTask);
        if (mounted) {
          setState(() => _row = merged);
        }
        await _persistCachedTask(merged);
      } else {
        await _persistCachedTask(_row);
      }
      session.invalidateReports();
      session.invalidateResources('tasks');
      unawaited(MobileParityState.instance.sync(session, refresh: true));
      onReload();

      if (context.mounted) {
        final statusName =
            (_row['status'] is Map
                ? _row['status']['name']?.toString()
                : null) ??
            (action == 'complete' ? 'Completed' : 'Updated');
        final messenger = ScaffoldMessenger.maybeOf(context);
        if (messenger != null) {
          messenger.hideCurrentSnackBar();
          messenger.showSnackBar(
            SnackBar(
              content: Text(tr('Status changed to {0}', [statusName])),
              action: allowUndo && prevStatusId != null
                  ? SnackBarAction(
                      label: tr('Undo'),
                      onPressed: () {
                        unawaited(
                          _runTaskStatusTransition(
                            context,
                            action: 'status',
                            targetStatus: prevStatus ?? {'id': prevStatusId},
                            allowUndo: false,
                          ),
                        );
                      },
                    )
                  : null,
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() => _row = previousRow);
      }
      if (context.mounted) toast(context, errorText(e));
    } finally {
      if (mounted) setState(() => _taskBusy = false);
    }
  }

  Widget _buildTaskHeaderStatusChip(BuildContext context) {
    final statusObj = _row['status'];
    final statusName = statusObj is Map
        ? (statusObj['name']?.toString() ?? 'Unknown')
        : (labelOf(statusObj) ?? 'Unknown');
    final statusColor = _parseHexColor(
      statusObj is Map ? statusObj['color']?.toString() : null,
      Theme.of(context).colorScheme.primary,
    );
    final isClosed =
        (statusObj is Map && statusObj['is_closed'] == true) ||
        _row['completed_at'] != null;
    return ActionChip(
      avatar: Icon(
        isClosed ? Icons.check_circle_rounded : Icons.radio_button_checked,
        size: 16,
        color: statusColor,
      ),
      label: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 4,
        children: [
          Text(
            statusName,
            style: TextStyle(fontWeight: FontWeight.w700, color: statusColor),
          ),
          Icon(Icons.expand_more_rounded, size: 16, color: statusColor),
        ],
      ),
      side: BorderSide(color: statusColor.withValues(alpha: .45)),
      backgroundColor: statusColor.withValues(alpha: .10),
      onPressed: _taskBusy ? null : () => _showChangeTaskStatusSheet(context),
    );
  }

  Widget _buildUserRow(BuildContext context, Json user) {
    final name = user['name']?.toString().trim().isNotEmpty == true
        ? user['name'].toString().trim()
        : 'User #${user['id'] ?? ''}';
    final avatarUrl = user['avatar_url']?.toString();
    final parts = name.split(RegExp(r'\s+')).where((p) => p.isNotEmpty).take(2);
    final initials = parts.map((p) => p[0].toUpperCase()).join();
    return Row(
      spacing: 10,
      children: [
        CircleAvatar(
          radius: 14,
          foregroundImage: avatarUrl != null && avatarUrl.isNotEmpty
              ? NetworkImage(avatarUrl)
              : null,
          child: Text(
            initials.isEmpty ? 'U' : initials,
            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
          ),
        ),
        Expanded(
          child: Text(
            name,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
      ],
    );
  }

  Widget _buildTaskOverview(BuildContext context, String currencyCode) {
    final colors = Theme.of(context).colorScheme;
    final zone = session.bootstrap['timezone']?.toString();
    final schedule = _row['schedule'] is Map ? _row['schedule'] as Map : null;
    final start = schedule?['start'] is Map ? schedule!['start'] as Map : null;
    final due = schedule?['due'] is Map ? schedule!['due'] as Map : null;
    final startDateStr =
        start?['date']?.toString() ?? _row['start_date']?.toString();
    final startTimeStr =
        start?['time']?.toString() ?? _row['start_time']?.toString();
    final dueDateStr = due?['date']?.toString() ?? _row['due_date']?.toString();
    final dueTimeStr = due?['time']?.toString() ?? _row['due_time']?.toString();
    final completedAtStr = _row['completed_at']?.toString();

    String formatTaskDate(String? date, String? time) {
      if (date == null || date.trim().isEmpty) return '';
      final formatted = formatRecordDate(date, false, zone);
      return time != null && time.trim().isNotEmpty
          ? '$formatted · ${time.trim()}'
          : formatted;
    }

    final startDisplay = formatTaskDate(startDateStr, startTimeStr);
    final dueDisplay = formatTaskDate(dueDateStr, dueTimeStr);
    final completedDisplay =
        completedAtStr != null && completedAtStr.trim().isNotEmpty
        ? formatRecordDate(completedAtStr, true, zone)
        : '';

    final priority =
        _row['priority_label']?.toString() ??
        (_row['priority'] != null
            ? LabelResolver.priority(_row['priority'])
            : null);
    final priorityColor = _parseHexColor(
      _row['priority_color']?.toString(),
      colors.secondary,
    );

    final related = _row['related_record'] is Map
        ? _row['related_record'] as Map
        : null;
    final relatedText =
        related != null && related['name']?.toString().trim().isNotEmpty == true
        ? '${related['type_label'] ?? pretty(related['type']?.toString() ?? '')}: ${related['name']}'
        : null;

    final assignees = _taskUsers('assignee_details', 'assignees');
    final followers = _taskUsers('follower_details', 'followers');

    final billing = _row['billing'] is Map ? _row['billing'] as Map : null;
    final billingType = billing?['billing_type']?.toString() ?? 'non_billable';
    final isBillable = billingType != 'non_billable';
    final billingCurrency =
        billing?['currency']?.toString().trim().isNotEmpty == true
        ? billing!['currency'].toString().trim()
        : currencyCode;
    final hourlyRate = billing?['hourly_rate'];
    final fixedPrice = billing?['fixed_price'];

    final recurrence = _row['recurrence'] is Map
        ? _row['recurrence'] as Map
        : null;
    final hasRecurrence =
        recurrence != null &&
        recurrence['frequency'] != null &&
        recurrence['frequency'].toString().trim().isNotEmpty;

    final timeEntries = [
      for (final t
          in ((_row['time_entries'] as List?) ??
              _fetchedTimesheets ??
              const []))
        if (t is Map) Json.from(t),
    ];
    final loggedSeconds =
        (_row['logged_seconds'] as num?)?.toInt() ??
        timeEntries.fold<int>(
          0,
          (sum, t) => sum + ((t['seconds'] as num?)?.toInt() ?? 0),
        );

    String formatDuration(int seconds) {
      final h = seconds ~/ 3600;
      final m = (seconds % 3600) ~/ 60;
      final s = seconds % 60;
      if (h > 0) return '${h}h ${m}m';
      if (m > 0) return '${m}m ${s}s';
      return '${s}s';
    }

    Widget infoRow(String label, Widget trailing) => Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 8,
      children: [
        Expanded(
          child: Text(label, style: TextStyle(color: colors.onSurfaceVariant)),
        ),
        Flexible(child: trailing),
      ],
    );

    return ListView(
      children: [
        Surface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              infoRow('Status', _buildTaskHeaderStatusChip(context)),
              if (priority != null)
                infoRow('Priority', Pill(priority, color: priorityColor)),
              if (startDisplay.isNotEmpty)
                infoRow(
                  'Start date',
                  Text(
                    startDisplay,
                    textAlign: TextAlign.end,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
              if (dueDisplay.isNotEmpty)
                infoRow(
                  'Due date',
                  Text(
                    dueDisplay,
                    textAlign: TextAlign.end,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
              if (completedDisplay.isNotEmpty)
                infoRow(
                  'Completed at',
                  Text(
                    completedDisplay,
                    textAlign: TextAlign.end,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
              if (relatedText != null)
                infoRow(
                  'Related record',
                  Text(
                    relatedText,
                    textAlign: TextAlign.end,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
              if (RichTextDocument.isDocumentValue(_row['description']) ||
                  (_row['description'] is String &&
                      _row['description'].toString().trim().isNotEmpty)) ...[
                const Divider(height: 1),
                Text(
                  tr('Description'),
                  style: TextStyle(color: colors.onSurfaceVariant),
                ),
                RichTextDocument.isDocumentValue(_row['description'])
                    ? RichTextView(document: _row['description'])
                    : Text(_row['description'].toString()),
              ],
              if (assignees.isNotEmpty) ...[
                const Divider(height: 1),
                Text(
                  tr('Assignees'),
                  style: TextStyle(color: colors.onSurfaceVariant),
                ),
                for (final u in assignees) _buildUserRow(context, u),
              ],
              if (followers.isNotEmpty) ...[
                const Divider(height: 1),
                Text(
                  tr('Followers'),
                  style: TextStyle(color: colors.onSurfaceVariant),
                ),
                for (final u in followers) _buildUserRow(context, u),
              ],
              if (_taskChecklists.isNotEmpty) ...[
                const Divider(height: 1),
                Text(
                  tr('Checklist'),
                  style: TextStyle(color: colors.onSurfaceVariant),
                ),
                for (final list in _taskChecklists) ...[
                  Text(
                    list['name']?.toString() ?? tr('Checklist'),
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  for (final item
                      in (list['items'] as List? ?? const []).whereType<Map>())
                    CheckboxListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      title: Text(item['description']?.toString() ?? ''),
                      value: item['completed'] == true,
                      onChanged: (next) async {
                        final itemId = int.tryParse(
                          item['id']?.toString() ?? '',
                        );
                        final taskId = int.tryParse(
                          _row['id']?.toString() ?? '',
                        );
                        if (itemId == null || taskId == null) return;
                        final prev = item['completed'] == true;
                        setState(() => item['completed'] = next == true);
                        try {
                          await MobileParityClient(
                            session,
                          ).toggleChecklistItem(taskId, itemId);
                        } catch (e) {
                          if (mounted) {
                            setState(() => item['completed'] = prev);
                          }
                          if (context.mounted) {
                            toast(context, errorText(e));
                          }
                        }
                      },
                    ),
                ],
              ],
              if (_row['estimated_minutes'] != null &&
                  (_row['estimated_minutes'] as num? ?? 0) > 0)
                infoRow(
                  'Estimated time',
                  Text(
                    tr('{0} min', [_row['estimated_minutes']]),
                    textAlign: TextAlign.end,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
              if (isBillable || _row.containsKey('portal_visible')) ...[
                const Divider(height: 1),
                infoRow(
                  'Billable',
                  Text(
                    isBillable ? pretty(billingType) : tr('Non-billable'),
                    textAlign: TextAlign.end,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                if (isBillable && hourlyRate != null)
                  infoRow(
                    'Hourly rate',
                    Text(
                      tr('{0}/hr', [
                        MoneyFormatter.format(
                          hourlyRate,
                          currency: billingCurrency,
                        ),
                      ]),
                      textAlign: TextAlign.end,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                if (isBillable && fixedPrice != null)
                  infoRow(
                    'Fixed price',
                    Text(
                      MoneyFormatter.format(
                        fixedPrice,
                        currency: billingCurrency,
                      ),
                      textAlign: TextAlign.end,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                if (_row.containsKey('portal_visible'))
                  infoRow(
                    'Visible to customer',
                    Text(
                      _row['portal_visible'] == true ? tr('Yes') : tr('No'),
                      textAlign: TextAlign.end,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
              ],
              if (hasRecurrence) ...[
                const Divider(height: 1),
                infoRow(
                  'Recurrence',
                  Text(
                    pretty(recurrence['frequency'].toString()),
                    textAlign: TextAlign.end,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
              ],
              if (loggedSeconds > 0 || timeEntries.isNotEmpty) ...[
                const Divider(height: 1),
                infoRow(
                  'Time logged',
                  Text(
                    formatDuration(loggedSeconds),
                    textAlign: TextAlign.end,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                for (final entry in timeEntries.take(5))
                  Row(
                    spacing: 8,
                    children: [
                      const Icon(Icons.schedule, size: 15),
                      Expanded(
                        child: Text(
                          '${(entry['user'] is Map ? entry['user']['name'] : null) ?? 'Staff'} · ${formatDuration((entry['seconds'] as num?)?.toInt() ?? 0)}',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                      if (entry['started_at'] != null)
                        Text(
                          formatRecordDate(
                            entry['started_at'].toString(),
                            false,
                            zone,
                          ),
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: colors.onSurfaceVariant),
                        ),
                    ],
                  ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final row = _row;
    final currencyCode =
        (invoice?.currency ??
                row['currency'] ??
                session.bootstrap['currency'] ??
                '')
            .toString();
    final bill = const {
      'invoices',
      'credit_notes',
      'documents',
      'expenses',
    }.contains(resource);
    final isNumberedDoc = const {
      'invoices',
      'credit_notes',
      'documents',
    }.contains(resource);
    final hasMoney = bill || resource == 'deals';

    List<MapEntry<String, dynamic>> listEntries(Object? raw, {String? key}) {
      if (resource == 'tasks' && key == 'assignees') {
        final users = _taskUsers('assignee_details', 'assignees');
        return [for (final u in users) MapEntry('user', u)];
      }
      if (resource == 'tasks' && key == 'followers') {
        final users = _taskUsers('follower_details', 'followers');
        return [for (final u in users) MapEntry('user', u)];
      }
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
              MoneyFormatter.formattedFromRow(
                    Map<String, dynamic>.from(item),
                  ) ??
                  (item['total'] != null || item['amount'] != null
                      ? MoneyFormatter.format(
                          item['total'] ?? item['amount'],
                          currency:
                              item['currency']?.toString() ?? currencyCode,
                        )
                      : (item['filename'] ?? LabelResolver.safeText(item))),
            )
          else
            MapEntry((index + 1).toString(), item),
      ];
    }

    final moneyKeys = {
      'amount',
      'amount_paid',
      'amount_due',
      'balance',
      'total',
      'total_tax',
      'subtotal',
      'tax_total',
      'discount_total',
    };
    const internalKeys = {
      'is_compound',
      'order',
      'role',
      'classification',
      'metadata',
    };
    const taskHiddenKeys = {
      'task_status_id',
      'taskable',
      'portal_visible',
      'is_billed',
      'available_statuses',
      'assignee_details',
      'follower_details',
      'is_following',
      'priority_label',
      'priority_color',
      'related_record',
      'logged_seconds',
      'time_entries',
      'schedule',
      'billing',
      'recurrence',
    };
    final formattedDocNumber = isNumberedDoc
        ? (invoice?.formattedNumber?.trim().isNotEmpty == true
              ? invoice!.formattedNumber!.trim()
              : DocumentNumberFormatter.format(
                  row,
                  fallbackLabel: recordTitle(row),
                ))
        : recordTitle(row);
    String formatEntryValue(String key, dynamic val) {
      if (hasMoney && moneyKeys.contains(key)) {
        final serverKey = 'formatted_$key';
        final serverStr = row[serverKey]?.toString().trim();
        return MoneyFormatter.format(
          val,
          currency: currencyCode,
          formatted: (serverStr != null && serverStr.isNotEmpty)
              ? serverStr
              : null,
        );
      }
      if (const {
            'date',
            'invoice_date',
            'issue_date',
            'due_date',
          }.contains(key) &&
          val is String &&
          val.trim().isNotEmpty) {
        return formatRecordDate(val, false, null);
      }
      return display(val);
    }

    final visibility = session.moduleVisibility;
    bool relatedTabAllowed(String title) {
      final mod = switch (title.trim().toLowerCase()) {
        'payments' => 'payments',
        'tasks' => 'tasks',
        'tickets' => 'tickets',
        'invoices' => 'invoices',
        'deals' => 'deals',
        'projects' => 'projects',
        'contacts' => 'contacts',
        'leads' => 'leads',
        'expenses' => 'expenses',
        'documents' || 'quotes' => 'documents',
        'credit notes' => 'credit_notes',
        'reminders' => 'notifications',
        _ => null,
      };
      if (mod == null) return true;
      return visibility.isVisible(mod, ModuleSection.relatedTabs);
    }

    final sections = <String, List<MapEntry<String, dynamic>>>{
      'Overview': row.entries
          .where(
            (entry) =>
                entry.value != null &&
                entry.value is! List &&
                !internalKeys.contains(entry.key) &&
                !(resource == 'tasks' && taskHiddenKeys.contains(entry.key)) &&
                (bill
                    ? [
                        'date',
                        'invoice_date',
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
        if (relatedTabAllowed('Payments'))
          'Payments': listEntries(row['payments']),
        'Files': listEntries(row['files'] ?? row['attachments']),
      } else
        for (final entry in row.entries)
          if (entry.value is List &&
              (entry.value as List).isNotEmpty &&
              !(resource == 'tasks' &&
                  const {
                    'available_statuses',
                    'assignee_details',
                    'follower_details',
                    'time_entries',
                  }.contains(entry.key)) &&
              relatedTabAllowed(pretty(entry.key)))
            pretty(entry.key): listEntries(entry.value, key: entry.key),
    };
    final invoicePanels = invoice;
    if (invoicePanels != null) {
      sections['Overview']!.addAll(invoicePanels.overview.entries);
      for (final name in invoicePanels.tabs.keys) {
        if (relatedTabAllowed(name)) {
          sections.putIfAbsent(name, () => []);
        }
      }
    }
    final recordId = row['id']?.toString() ?? '';
    final effectiveHost = host ?? ExtensionHostContext(session: session);
    final rawExtActions = AppExtensionRegistry.instance.recordActions(
      session,
      resource,
    );
    final aiAllowedOnRecord =
        visibility.isVisible('ai_assistant', ModuleSection.ai) &&
        visibility.isVisible(resource, ModuleSection.ai);
    final aiActions = aiAllowedOnRecord
        ? rawExtActions.where((a) => a.id == 'ai-assist').toList()
        : const [];
    final otherExtActions = rawExtActions
        .where(
          (a) =>
              a.id != 'ai-assist' &&
              !(a.id == 'parity-workflow-actions' &&
                  RecordActionRegistry.unifiedWorkflowResources.contains(
                    resource,
                  )),
        )
        .toList();
    bool workflowActionAllowed(RecordActionDef act) {
      return switch (act.id) {
        'record-payment' => visibility.isVisible(
          'payments',
          ModuleSection.relatedTabs,
        ),
        'convert-to-invoice' =>
          visibility.isVisible('invoices', ModuleSection.relatedTabs) &&
              visibility.isVisible('invoices', ModuleSection.quickCreate),
        'copy-to-credit' || 'apply-credit' => visibility.isVisible(
          'credit_notes',
          ModuleSection.relatedTabs,
        ),
        'reminders' => visibility.isVisible('notifications', ModuleSection.any),
        'ai-assist' => aiAllowedOnRecord,
        _ => true,
      };
    }

    final nonInvoiceWorkflowActions =
        (invoicePanels != null
                ? const <RecordActionDef>[]
                : RecordActionRegistry.workflowActionsForRecord(
                    resource: resource,
                    row: row,
                    isFollowingTask: resource == 'tasks'
                        ? _isFollowingTask
                        : null,
                    onChangeTaskStatus: resource == 'tasks'
                        ? () => unawaited(_showChangeTaskStatusSheet(context))
                        : null,
                    onWorkflow: (act) async {
                      if (resource == 'tasks' &&
                          (act == 'complete' || act == 'reopen')) {
                        await _runTaskStatusTransition(context, action: act);
                        return;
                      }
                      final id = int.tryParse(recordId);
                      if (id == null) return;
                      final client = MobileParityClient(session);
                      try {
                        switch (resource) {
                          case 'documents':
                            await client.documentAction(id, act);
                          case 'credit_notes':
                            await client.creditNoteAction(id, act);
                          case 'expenses':
                            await client.expenseAction(id, act);
                          case 'deals':
                            await client.dealAction(id, act);
                          case 'tickets':
                            await client.ticketAction(id, act);
                          case 'tasks':
                            final res = await client.taskAction(id, act);
                            if (act == 'toggle_follow' && mounted) {
                              if (res['task'] is Map) {
                                setState(
                                  () => _row = Json.from(res['task'] as Map),
                                );
                              } else {
                                setState(
                                  () => _row['is_following'] =
                                      res['following'] == true,
                                );
                              }
                              if (context.mounted) {
                                toast(
                                  context,
                                  res['following'] == true
                                      ? tr('Following task')
                                      : tr('Unfollowed task'),
                                );
                              }
                            } else if (act == 'copy' && context.mounted) {
                              toast(context, tr('Task duplicated'));
                            }
                          case 'leads':
                            await client.leadAction(id, act);
                          case 'contacts':
                            if (act == 'bookmark') {
                              await client.toggleContactBookmark(id);
                            }
                        }
                        onReload();
                      } catch (e) {
                        if (context.mounted) toast(context, errorText(e));
                      }
                    },
                    onViewPdf:
                        (resource == 'documents' ||
                                resource == 'credit_notes') &&
                            int.tryParse(recordId) != null
                        ? () {
                            final seg = resource == 'documents'
                                ? 'documents'
                                : 'credit-notes';
                            unawaited(
                              InAppFileViewerScreen.openFromEndpoint(
                                context,
                                session,
                                endpointPath:
                                    'mobile/$seg/$recordId/actions/pdf',
                                title: resource == 'documents'
                                    ? tr('Document #{0}', [recordId])
                                    : tr('Credit Note #{0}', [recordId]),
                                fileName: '$seg-$recordId.pdf',
                              ),
                            );
                          }
                        : null,
                    onStatement:
                        (resource == 'contacts' || resource == 'companies') &&
                            int.tryParse(recordId) != null
                        ? () {
                            unawaited(
                              P2PartyStatementSheet.show(
                                context,
                                session,
                                resource,
                                int.parse(recordId),
                              ),
                            );
                          }
                        : null,
                  ))
            .where(workflowActionAllowed)
            .toList();
    final extSlots = AppExtensionRegistry.instance
        .recordSlots(session, resource)
        .where((slot) {
          final slotKey = slot.id.toLowerCase();
          if (slotKey.contains('ai')) return aiAllowedOnRecord;
          if (slotKey.contains('payment')) {
            return visibility.isVisible('payments', ModuleSection.relatedTabs);
          }
          if (slotKey.contains('invoice')) {
            return visibility.isVisible('invoices', ModuleSection.relatedTabs);
          }
          return true;
        })
        .toList();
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
        ? (row['formatted_total']?.toString() ??
              invoicePanels?.formattedTotal ??
              MoneyFormatter.format(
                row['total'] ?? row['amount'],
                currency: currencyCode,
              ))
        : (resource == 'deals' && row['amount'] != null
              ? MoneyFormatter.format(
                  row['amount'],
                  currency: currencyCode,
                  formatted: row['formatted_total']?.toString(),
                )
              : null);
    final status = invoicePanels?.statusLabel?.trim().isNotEmpty == true
        ? invoicePanels!.statusLabel!.trim()
        : (row['status'] != null ? LabelResolver.status(row) : null);
    final customerHeading = labelOf(
      row['billing_name'] ??
          row['customer_name'] ??
          row['customer'] ??
          row['company'] ??
          row['bill_to'],
    );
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
            Row(
              children: [
                if (bill)
                  Expanded(
                    child: Row(
                      spacing: 8,
                      children: [
                        Flexible(
                          child: Text(
                            formattedDocNumber,
                            style: Theme.of(context).textTheme.titleMedium
                                ?.copyWith(fontWeight: FontWeight.w800),
                          ),
                        ),
                        if (status != null)
                          Pill(
                            status,
                            icon: switch (status.toLowerCase()) {
                              'paid' => Icons.check_circle_outline,
                              'overdue' => Icons.warning_amber_rounded,
                              'cancelled' => Icons.cancel_outlined,
                              'partially paid' => Icons.timelapse_outlined,
                              _ => Icons.edit_note_outlined,
                            },
                            color: switch (status.toLowerCase()) {
                              'paid' => zoomTeal,
                              'overdue' || 'cancelled' => zoomCoral,
                              'partially paid' || 'unpaid' => zoomAmber,
                              _ => null,
                            },
                          ),
                      ],
                    ),
                  )
                else if (resource == 'tasks')
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: _buildTaskHeaderStatusChip(context),
                    ),
                  )
                else
                  const Spacer(),
                for (final aiAction in aiActions)
                  ActionChip(
                    tooltip: aiAction.label,
                    avatar: Icon(aiAction.icon, size: 16),
                    label: Text(trLabel(aiAction.label)),
                    visualDensity: VisualDensity.compact,
                    onPressed: () => aiAction.onTap(
                      context,
                      effectiveHost,
                      resource,
                      recordId,
                      row,
                    ),
                  ),
              ],
            ),
            Reveal(
              child: MetricCard(
                amount == null
                    ? pretty(resource)
                    : (customerHeading ?? pretty(resource)),
                amount ?? formattedDocNumber,
                subtitle: bill || resource == 'tasks' ? null : status,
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
                onChanged: onReload,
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
                    if (resource == 'tasks' && section.key == 'Overview')
                      _buildTaskOverview(context, currencyCode)
                    else
                      invoicePanels?.tabs[section.key] ??
                          slotWidgets[section.key] ??
                          ListView(
                            children: [
                              Surface(
                                child: Column(
                                  spacing: 12,
                                  children: [
                                    if (section.value.isEmpty)
                                      Text(tr('No additional details.')),
                                    for (final entry in section.value)
                                      if (entry.key == 'user' &&
                                          entry.value is Map)
                                        _buildUserRow(
                                          context,
                                          Json.from(entry.value as Map),
                                        )
                                      else if (RichTextDocument.isDocumentValue(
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
                                                  color: Theme.of(context)
                                                      .colorScheme
                                                      .onSurfaceVariant,
                                                ),
                                              ),
                                            ),
                                            Expanded(
                                              child: Text(
                                                hasMoney
                                                    ? formatEntryValue(
                                                        entry.key,
                                                        entry.value,
                                                      )
                                                    : display(entry.value),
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
              invoicePanels.footer
            else
              Row(
                children: [
                  if (resource == 'invoices')
                    SquareIcon(
                      Icons.picture_as_pdf_outlined,
                      tr('Open invoice PDF in browser'),
                      () => openInvoice(context, pdf: true),
                    )
                  else
                    SquareIcon(Icons.refresh, tr('Reload'), onReload),
                  const SizedBox(width: 6),
                  Expanded(child: GradientButton(tr('Edit record'), onEdit)),
                  if (const {
                        'companies',
                        'leads',
                        'deals',
                        'projects',
                      }.contains(resource) &&
                      visibility.isVisible(
                        'documents',
                        ModuleSection.relatedTabs,
                      ) &&
                      visibility.isVisible(
                        'documents',
                        ModuleSection.quickCreate,
                      ) &&
                      session.bootstrap['permissions']?['documents']?['create'] ==
                          true &&
                      int.tryParse(recordId) != null) ...[
                    const SizedBox(width: 6),
                    SquareIcon(
                      Icons.request_quote_outlined,
                      tr('Create quote'),
                      () async {
                        final saved = await openQuoteWizard(
                          context,
                          session,
                          entityType: resource,
                          entityId: int.parse(recordId),
                          lockBillingParty: true,
                        );
                        if (saved != null) onReload();
                      },
                    ),
                  ],
                  for (final action in otherExtActions) ...[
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
                  if (nonInvoiceWorkflowActions.isNotEmpty) ...[
                    const SizedBox(width: 6),
                    PopupMenuButton<int>(
                      tooltip: RecordActionRegistry.sheetTitleForResource(
                        resource,
                      ),
                      onSelected: (idx) =>
                          nonInvoiceWorkflowActions[idx].onTap(),
                      itemBuilder: (_) => [
                        for (final (idx, act)
                            in nonInvoiceWorkflowActions.indexed)
                          PopupMenuItem(
                            value: idx,
                            child: Row(
                              spacing: 8,
                              children: [
                                Icon(
                                  act.icon,
                                  size: 18,
                                  color: act.destructive
                                      ? Theme.of(context).colorScheme.error
                                      : null,
                                ),
                                Text(act.label),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ],
                  if (resource == 'invoices')
                    SquareIcon(
                      Icons.open_in_new,
                      tr('Open invoice actions in browser'),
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
