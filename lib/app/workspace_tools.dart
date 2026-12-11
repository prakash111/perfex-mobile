import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:table_calendar/table_calendar.dart';
import '../core/extension_registry.dart';
import '../core/module_visibility.dart';
import '../core/session.dart';
import '../data/repository.dart';
import '../shared/module_unavailable_screen.dart';
import '../shared/surfaces.dart';
import '../shared/motion.dart';
import 'conversation.dart';
import '../shared/widgets.dart';
import 'dashboard.dart';
import '../i18n/app_strings.dart';

class WorkspaceTools extends StatefulWidget {
  const WorkspaceTools({
    required this.session,
    required this.section,
    required this.openRecord,
    required this.openReport,
    this.clock = DateTime.now,
    super.key,
  });
  final Session session;
  final String section;
  final void Function(String, Object?) openRecord;
  final ValueChanged<String> openReport;
  final DateTime Function() clock;

  @override
  State<WorkspaceTools> createState() => _WorkspaceToolsState();
}

class _WorkspaceToolsState extends State<WorkspaceTools> {
  String query = '';
  final searchText = TextEditingController();
  final recent = <String>[];
  String? searchGroup;
  String? selectedReport;
  late final profile = api.watch('me');
  String? summaryKey;
  Stream<dynamic>? reportSummary;

  Stream<dynamic> summaryFor(String key) {
    if (key != summaryKey) {
      summaryKey = key;
      reportSummary = api.watch(
        'flutter/v1/reports/${Uri.encodeComponent(key)}',
      );
    }
    return reportSummary!;
  }

  @override
  void dispose() {
    searchText.dispose();
    super.dispose();
  }

  void searchFor(String input) {
    final value = input.trim();
    setState(() {
      query = value;
      searchGroup = null;
      if (value.isNotEmpty) {
        recent.remove(value);
        recent.insert(0, value);
      }
    });
  }

  bool unreadOnly = false;
  late DateTime selected = widget.clock();
  late DateTime month = widget.clock();
  Session get session => widget.session;
  CrmRepository get api => CrmRepository(session);

  @override
  Widget build(BuildContext context) {
    final visibility = session.moduleVisibility;
    final sectionModule = switch (widget.section) {
      'ai' => 'ai_assistant',
      'search' || 'notifications' || 'notification-preferences' => null,
      _ => widget.section,
    };
    if (sectionModule != null &&
        !visibility.isVisible(sectionModule, ModuleSection.any)) {
      return const ModuleUnavailableView();
    }
    final override = AppExtensionRegistry.instance.sectionOverride(
      widget.section,
      context,
      session,
    );
    if (override != null) return override;
    bool toolEnabled(String key) =>
        visibility.isVisible(key, ModuleSection.any) &&
        (session.feature(key) || visibility.hasManifest);

    return switch (widget.section) {
      'search' => search(),
      'notifications' => notifications(),
      'calendar' when toolEnabled('calendar') => calendar(),
      'reports' when toolEnabled('reports') => reports(),
      'settings' => settings(),
      'notification-preferences' => preferences(),
      'inbox' => InboxLayout(enabled: toolEnabled('inbox')),
      'ai' => WorkspaceAssistant(
        key: ValueKey((session.server, session.epoch)),
        session: session,
      ),
      _ => StatePanel(tr('Page unavailable')),
    };
  }

  Widget search() => Column(
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
        child: SearchField(
          controller: searchText,
          hintText: tr('Search CRM records…'),
          onChanged: (_) {},
          onSubmitted: searchFor,
        ),
      ),
      if (query.isEmpty && recent.isNotEmpty)
        Expanded(
          child: ListView(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            children: [
              _caption('Recent'),
              Wrap(
                spacing: 8,
                children: [
                  for (final value in recent.take(6))
                    ActionChip(
                      label: Text(value),
                      onPressed: () {
                        searchText.text = value;
                        searchFor(value);
                      },
                    ),
                ],
              ),
            ],
          ),
        ),
      if (query.isNotEmpty)
        Expanded(
          child: ReadPanel(
            identity: query,
            load: () =>
                api.watch('flutter/v1/search', query: {'search': query}),
            render: (data, _) {
              final visibility = session.moduleVisibility;
              final groups = rowsOf(data['groups'])
                  .where(
                    (g) => visibility.isVisible(
                      g['resource']?.toString() ?? '',
                      ModuleSection.search,
                    ),
                  )
                  .toList();
              if (groups.isEmpty) {
                return StatePanel(tr('No results'), icon: Icons.search_off);
              }
              return ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      spacing: 8,
                      children: [
                        ChoiceChip(
                          label: Text(tr('All')),
                          selected: searchGroup == null,
                          onSelected: (_) => setState(() => searchGroup = null),
                        ),
                        for (final group in groups)
                          ChoiceChip(
                            label: Text(trLabel(group['label'])),
                            selected: searchGroup == group['resource'],
                            onSelected: (_) => setState(
                              () => searchGroup = group['resource']?.toString(),
                            ),
                          ),
                      ],
                    ),
                  ),
                  for (final group in groups)
                    if (searchGroup == null ||
                        group['resource'] == searchGroup) ...[
                      _caption(display(group['label'])),
                      for (final row in rowsOf(group['items']))
                        RecordTile(
                          title: recordTitle(row),
                          subtitle: labelOf(row['subtitle']),
                          onTap: () => widget.openRecord(
                            group['resource'].toString(),
                            row['id'],
                          ),
                        ),
                    ],
                ],
              );
            },
          ),
        ),
    ],
  );

  Widget notifications() => ReadPanel(
    identity: unreadOnly,
    load: () => api.watch(
      'flutter/v1/notifications',
      query: unreadOnly ? {'unread': 1} : null,
    ),
    render: (data, reload) {
      final visibility = session.moduleVisibility;
      final items = rowsOf(data['data']).where((row) {
        final rawPath = Uri.tryParse(row['path']?.toString() ?? '');
        final segs = rawPath?.pathSegments ?? const [];
        if (segs.length >= 2 && segs[0] == 'resources') {
          return visibility.isVisible(segs[1], ModuleSection.notifications);
        }
        return true;
      }).toList();
      final now = widget.clock();
      bool today(Json row) => isSameDay(
        DateTime.tryParse(row['created_at']?.toString() ?? '')?.toLocal(),
        now,
      );
      return ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              FilterChip(
                label: Text(tr('Unread · {0}', [data['unread_count'] ?? 0])),
                selected: unreadOnly,
                onSelected: (value) => setState(() => unreadOnly = value),
              ),
              if ((data['unread_count'] as int? ?? 0) > 0)
                TextButton(
                  onPressed: () =>
                      write('flutter/v1/notifications/read-all', reload),
                  child: Text(tr('Mark all read')),
                ),
            ],
          ),
          if (items.isEmpty)
            StatePanel(tr('No notifications'), icon: Icons.notifications_none),
          for (final (label, group) in [
            ('Today', items.where(today)),
            ('Earlier', items.where((row) => !today(row))),
          ])
            if (group.isNotEmpty) ...[
              _caption(label),
              for (final row in group)
                RecordTile(
                  title: labelOf(row['message']) ?? display(row['type']),
                  subtitle: labelOf(row['created_at']),
                  icon: Icons.notifications_none,
                  trailing: row['read_at'] == null ? Pill(tr('Unread')) : null,
                  onTap: () async {
                    if (row['read_at'] == null) {
                      await write(
                        'flutter/v1/notifications/${Uri.encodeComponent(row['id'].toString())}/read',
                        reload,
                      );
                    }
                    if (!mounted) return;
                    final path = Uri.tryParse(row['path']?.toString() ?? '');
                    final parts = path?.pathSegments ?? [];
                    if (path != null &&
                        !path.hasScheme &&
                        !path.hasAuthority &&
                        parts.length == 3 &&
                        parts[0] == 'resources') {
                      widget.openRecord(parts[1], parts[2]);
                    }
                  },
                ),
            ],
        ],
      );
    },
  );

  Widget calendar() {
    final start = DateTime(month.year, month.month);
    final end = DateTime(month.year, month.month + 1);
    String date(DateTime value) => value.toIso8601String().split('T').first;
    return ReadPanel(
      identity: date(start),
      load: () => api.watch(
        'flutter/v1/calendar',
        query: {'start': date(start), 'end': date(end)},
      ),
      render: (data, _) {
        final events = rowsOf(data);
        final accent = Theme.of(context).colorScheme.primary;
        List<Json> forDay(DateTime day) => events
            .where(
              (event) => isSameDay(
                DateTime.tryParse(event['start']?.toString() ?? '')?.toLocal(),
                day,
              ),
            )
            .toList();
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Surface(
              child: TableCalendar<Json>(
                firstDay: DateTime(1900),
                lastDay: DateTime(2100),
                focusedDay: month,
                currentDay: widget.clock(),
                calendarStyle: CalendarStyle(
                  outsideDaysVisible: false,
                  selectedDecoration: BoxDecoration(
                    color: accent,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  todayDecoration: BoxDecoration(
                    color: accent.withValues(alpha: .7),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  markerDecoration: BoxDecoration(
                    color: accent,
                    shape: BoxShape.circle,
                  ),
                  markersMaxCount: 1,
                ),
                selectedDayPredicate: (day) => isSameDay(day, selected),
                eventLoader: forDay,
                availableCalendarFormats: const {CalendarFormat.month: 'Month'},
                headerStyle: const HeaderStyle(
                  formatButtonVisible: false,
                  titleCentered: true,
                ),
                onDaySelected: (day, focus) => setState(() {
                  selected = day;
                  month = focus;
                }),
                onPageChanged: (focus) => setState(() {
                  month = focus;
                  selected = focus;
                }),
              ),
            ),
            _caption(
              MaterialLocalizations.of(context).formatMediumDate(selected),
            ),
            if (forDay(selected).isEmpty)
              Surface(child: Text(tr('No events on this date.'))),
            for (final event in forDay(selected))
              RecordTile(
                title: display(event['title']),
                subtitle: labelOf(event['start']),
                icon: Icons.event_outlined,
              ),
          ],
        );
      },
    );
  }

  Widget reports() => ReadPanel(
    identity: 'reports',
    load: () => api.watch('flutter/v1/reports'),
    render: (data, _) {
      final visibility = session.moduleVisibility;
      final reports = rowsOf(data['reports']).where((r) {
        if (!visibility.isVisible('reports', ModuleSection.any)) return false;
        final src = r['source']?.toString() ?? '';
        if (src.isEmpty || src == 'all') return true;
        return visibility.isVisible(src, ModuleSection.any);
      }).toList();
      if (reports.isEmpty) {
        return StatePanel(
          tr('No reports available'),
          icon: Icons.bar_chart_outlined,
        );
      }
      final sources = reports
          .map((report) => report['source']?.toString() ?? '')
          .toSet();
      final current = sources.contains(selectedReport)
          ? selectedReport
          : sources.first;
      final visible = reports
          .where((row) => (row['source'] ?? '') == current)
          .toList();
      return ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Surface(
            padding: const EdgeInsets.all(4),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                spacing: 4,
                children: [
                  for (final source in sources)
                    ChoiceChip(
                      label: Text(
                        source.isEmpty
                            ? tr('Reports')
                            : trLabel(pretty(source)),
                        style: TextStyle(
                          color: current == source
                              ? Theme.of(context).colorScheme.onPrimary
                              : Theme.of(context).colorScheme.onSurface,
                        ),
                      ),
                      selected: current == source,
                      onSelected: (_) =>
                          setState(() => selectedReport = source),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            spacing: 8,
            children: [
              Expanded(
                child: MetricCard(tr('Reports'), visible.length.toString()),
              ),
              Expanded(
                child: MetricCard(tr('Categories'), sources.length.toString()),
              ),
            ],
          ),
          if (visible.isNotEmpty)
            StreamBuilder<dynamic>(
              key: ValueKey(visible.first['key']),
              stream: summaryFor(visible.first['key'].toString()),
              builder: (context, snapshot) {
                final report = snapshot.data;
                final totals = report is Map ? report['totals'] as Map? : null;
                if (totals == null || totals.isEmpty) {
                  return const SizedBox.shrink();
                }
                final series = rowsOf((report['chart'] as Map?)?['series']);
                return Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Row(
                    spacing: 8,
                    children: [
                      for (final item in totals.entries.take(2))
                        Expanded(
                          child: MetricCard(
                            labelOf(
                                  series
                                      .where(
                                        (entry) => entry['key'] == item.key,
                                      )
                                      .firstOrNull?['label'],
                                ) ??
                                pretty(item.key.toString()),
                            display(item.value),
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
          const SizedBox(height: 8),
          Text(tr('Reports'), style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          for (final report in visible)
            RecordTile(
              title: trLabel(display(report['title'])),
              subtitle: labelOf(trLabel(report['description'])),
              icon: Icons.bar_chart_outlined,
              onTap: () => widget.openReport(report['key'].toString()),
            ),
        ],
      );
    },
  );

  Widget settings() => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      StreamBuilder<dynamic>(
        stream: profile,
        builder: (context, snapshot) {
          final account = snapshot.data;
          final name = account is Map
              ? labelOf(account['name']) ?? session.name
              : session.name;
          return Reveal(
            child: ProfileHero(
              name: name,
              subtitle: account is Map ? labelOf(account['email']) : null,
            ),
          );
        },
      ),
      const SizedBox(height: 12),
      Surface(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(
          children: [
            SwitchListTile(
              title: Text(tr('Dark mode')),
              value: Theme.of(context).brightness == Brightness.dark,
              onChanged: (value) {
                session.appearance(
                  mode: value ? Brightness.dark : Brightness.light,
                );
                setState(() {});
              },
            ),
            if (session.remember)
              SwitchListTile(
                value: session.biometric,
                title: Text(tr('Biometric unlock')),
                onChanged: (value) async {
                  try {
                    await session.enableBiometric(value);
                    if (mounted) setState(() {});
                  } catch (error) {
                    if (mounted) toast(context, errorText(error));
                  }
                },
              ),
            if (session.moduleVisibility.isVisible('notifications'))
              ListTile(
                title: Text(tr('Push notifications')),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => context.push('/notification-preferences'),
              ),
          ],
        ),
      ),
      const SizedBox(height: 10),
      Surface(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 8,
          children: [
            Text(
              tr('Accent color'),
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
            Wrap(
              spacing: 7,
              children: [
                for (final (label, hex, color) in const [
                  ('Violet', '#8C7BFF', Color(0xff8c7bff)),
                  ('Iris', '#827BFF', Color(0xff827bff)),
                  ('Lavender', '#9D7BFF', Color(0xff9d7bff)),
                  ('Orchid', '#AC7BFF', Color(0xffac7bff)),
                  ('Lilac', '#BA7BFF', Color(0xffba7bff)),
                ])
                  IconButton(
                    tooltip: label,
                    onPressed: () => session.appearance(accent: hex),
                    icon: Icon(Icons.circle, color: color, size: 28),
                  ),
                IconButton(
                  tooltip: tr('Server accent'),
                  onPressed: () => session.appearance(accent: ''),
                  icon: const Icon(Icons.restart_alt),
                ),
              ],
            ),
          ],
        ),
      ),
      const SizedBox(height: 10),
      Surface(
        child: Column(
          spacing: 10,
          children: [
            _setting(
              'Server',
              Uri.tryParse(session.server)?.host ?? session.server,
            ),
            _setting(
              'Version',
              const String.fromEnvironment(
                'APP_VERSION',
                defaultValue: '1.0.0',
              ),
            ),
            if (session.bootstrap['locale'] != null)
              _setting('Language', display(session.bootstrap['locale'])),
          ],
        ),
      ),
      const SizedBox(height: 12),
      FilledButton.icon(
        style: FilledButton.styleFrom(
          backgroundColor: const Color(0xffb91c1c),
          foregroundColor: Colors.white,
        ),
        onPressed: () async {
          try {
            await session.logout();
          } catch (error) {
            if (mounted) toast(context, errorText(error));
          }
        },
        icon: const Icon(Icons.logout),
        label: Text(tr('Log out')),
      ),
    ],
  );

  Widget _setting(String key, String value) => Row(
    spacing: 10,
    children: [
      Expanded(child: Text(key)),
      Expanded(
        child: Text(
          value,
          textAlign: TextAlign.end,
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
    ],
  );

  Widget preferences() => ReadPanel(
    identity: 'preferences',
    load: () => api.watch('flutter/v1/notification-preferences'),
    render: (data, reload) {
      final events = data['events'] as Map? ?? {};
      final hours = data['quiet_hours'] as Map?;
      return ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (session.feature('push'))
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Surface(
                padding: EdgeInsets.zero,
                child: ListTile(
                  title: Text(tr('Push notifications')),
                  leading: const Icon(Icons.notifications_outlined),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: session.showPushPrompt,
                ),
              ),
            ),
          Surface(
            padding: EdgeInsets.zero,
            child: ListTile(
              title: Text(tr('Quiet hours')),
              subtitle: Text(
                hours == null
                    ? tr('Off')
                    : '${hours['start']}–${hours['end']} · ${hours['timezone']}',
              ),
              leading: const Icon(Icons.bedtime_outlined),
              trailing: const Icon(Icons.edit_outlined),
              onTap: () async {
                final update = await showDialog<Json>(
                  context: context,
                  builder: (_) => _QuietHours(hours),
                );
                if (update != null && mounted) {
                  await write(
                    'flutter/v1/notification-preferences',
                    reload,
                    method: 'PUT',
                    data: update,
                  );
                }
              },
            ),
          ),
          const SizedBox(height: 12),
          _PreferenceRow('Event', [
            Text(tr('Push'), textAlign: TextAlign.center),
            Text(tr('Email'), textAlign: TextAlign.center),
          ]),
          Surface(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Column(
              children: [
                for (final event in events.entries)
                  _PreferenceRow(display(event.value['name']), [
                    for (final channel in ['push', 'email'])
                      if (event.value[channel] is bool)
                        Semantics(
                          label: tr('{0} for {1}', [
                            pretty(channel),
                            display(event.value['name']),
                          ]),
                          child: FittedBox(
                            child: Switch(
                              value: event.value[channel] == true,
                              onChanged: (value) => write(
                                'flutter/v1/notification-preferences',
                                reload,
                                method: 'PUT',
                                data: {
                                  'events': {
                                    event.key: {channel: value},
                                  },
                                },
                              ),
                            ),
                          ),
                        )
                      else
                        const SizedBox.shrink(),
                  ]),
              ],
            ),
          ),
        ],
      );
    },
  );

  Future<void> write(
    String path,
    VoidCallback reload, {
    String method = 'POST',
    Json? data,
  }) async {
    try {
      await session.call(path, method: method, data: data);
      if (mounted) reload();
    } catch (error) {
      if (mounted) toast(context, errorText(error));
    }
  }
}

Widget reportPage(
  CrmRepository api,
  String? key, {
  DateTime Function()? clock,
  VoidCallback? onCreateInvoice,
}) => ReportScreen(
  api: api,
  reportKey: key,
  clock: clock ?? DateTime.now,
  onCreateInvoice: onCreateInvoice,
);

Widget _caption(String label) => Padding(
  padding: const EdgeInsets.symmetric(vertical: 10),
  child: Text(
    trLabel(label),
    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
  ),
);

class _QuietHours extends StatefulWidget {
  const _QuietHours(this.current);
  final Map? current;
  @override
  State<_QuietHours> createState() => _QuietHoursState();
}

class _QuietHoursState extends State<_QuietHours> {
  final form = GlobalKey<FormState>();
  late final start = TextEditingController(
    text: widget.current?['start']?.toString() ?? '22:00',
  );
  late final end = TextEditingController(
    text: widget.current?['end']?.toString() ?? '07:00',
  );
  late final zone = TextEditingController(
    text: widget.current?['timezone']?.toString() ?? 'UTC',
  );

  @override
  void dispose() {
    start.dispose();
    end.dispose();
    zone.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    String? time(String? value) =>
        RegExp(r'^(?:[01][0-9]|2[0-3]):[0-5][0-9]$').hasMatch(value ?? '')
        ? null
        : 'Use HH:mm';
    return AlertDialog(
      title: Text(tr('Quiet hours')),
      content: Form(
        key: form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 10,
          children: [
            TextFormField(
              controller: start,
              decoration: InputDecoration(labelText: tr('Start')),
              validator: time,
            ),
            TextFormField(
              controller: end,
              decoration: InputDecoration(labelText: tr('End')),
              validator: (value) =>
                  value == start.text ? 'Choose a different time' : time(value),
            ),
            TextFormField(
              controller: zone,
              decoration: InputDecoration(
                labelText: tr('Time zone'),
                hintText: 'Asia/Kolkata',
              ),
              validator: (value) => value == null || value.trim().isEmpty
                  ? 'Enter an IANA time zone'
                  : null,
            ),
          ],
        ),
      ),
      actions: [
        if (widget.current != null)
          TextButton(
            onPressed: () => Navigator.pop(context, {'quiet_hours': null}),
            child: Text(tr('Turn off')),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr('Cancel')),
        ),
        FilledButton(
          onPressed: () {
            if (form.currentState!.validate()) {
              Navigator.pop(context, {
                'quiet_hours': {
                  'start': start.text,
                  'end': end.text,
                  'timezone': zone.text.trim(),
                },
              });
            }
          },
          child: Text(tr('Save')),
        ),
      ],
    );
  }
}

class TaskTimer extends StatefulWidget {
  const TaskTimer({
    required this.session,
    required this.id,
    this.title,
    this.clock = DateTime.now,
    this.onChanged,
    super.key,
  });
  final String? title;
  final DateTime Function() clock;
  final Session session;
  final String id;
  final VoidCallback? onChanged;

  @override
  State<TaskTimer> createState() => _TaskTimerState();
}

class _TaskTimerState extends State<TaskTimer> {
  late final ticks = Stream<int>.periodic(const Duration(seconds: 1), (i) => i);

  Json? get running {
    final value = widget.session.taskTimer;
    return value?['task_id']?.toString() == widget.id ? value : null;
  }

  bool busy = false;

  Future<void> updateTimer(bool start) async {
    setState(() => busy = true);
    try {
      final path =
          'flutter/v1/tasks/${Uri.encodeComponent(widget.id)}/timer/${start ? 'start' : 'stop'}';
      final response = await widget.session.call(path, method: 'POST') as Json;
      if (!mounted) return;
      widget.session.trackTask(
        start
            ? {...response, 'title': response['task_name'] ?? widget.title}
            : null,
      );
      widget.session.invalidateReports();
      widget.session.invalidateResources('tasks');
      widget.onChanged?.call();
      toast(context, start ? tr('Timer started') : tr('Timer stopped'));
    } catch (error) {
      if (mounted) toast(context, errorText(error));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final current = running;
    final started = DateTime.tryParse(current?['started_at']?.toString() ?? '');
    String elapsed() {
      final seconds = widget
          .clock()
          .difference(started!)
          .inSeconds
          .clamp(0, 359999);
      return [
        seconds ~/ 3600,
        seconds ~/ 60 % 60,
        seconds % 60,
      ].map((part) => part.toString().padLeft(2, '0')).join(':');
    }

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xff0f172a), Color(0xff312e81)],
        ),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        spacing: 6,
        children: [
          const Icon(Icons.timer_outlined, color: Colors.white),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 2,
              children: [
                Text(
                  started == null
                      ? tr('Task timer')
                      : tr('Tracking · {0}', [current?['title'] ?? 'Task']),
                  style: const TextStyle(color: Colors.white70, fontSize: 12),
                ),
                if (started != null)
                  StreamBuilder<int>(
                    stream: ticks,
                    builder: (_, _) => Text(
                      elapsed(),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 26,
                        fontFeatures: [FontFeature.tabularFigures()],
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          IconButton(
            tooltip: tr('Start timer'),
            color: Colors.white,
            onPressed: busy || widget.session.taskTimer != null
                ? null
                : () => updateTimer(true),
            icon: const Icon(Icons.play_arrow_rounded),
          ),
          IconButton(
            tooltip: tr('Stop timer'),
            color: Colors.white,
            onPressed: busy || current == null
                ? null
                : () => updateTimer(false),
            icon: const Icon(Icons.stop_rounded),
          ),
        ],
      ),
    );
  }
}

class _PreferenceRow extends StatelessWidget {
  const _PreferenceRow(this.label, this.columns);
  final String label;
  final List<Widget> columns;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 5),
    child: Row(
      spacing: 6,
      children: [
        Expanded(
          child: Text(
            label,
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12),
          ),
        ),
        for (final item in columns)
          SizedBox(width: 50, height: 34, child: Center(child: item)),
      ],
    ),
  );
}
