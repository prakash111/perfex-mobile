import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../core/session.dart';
import '../shared/surfaces.dart';
import '../shared/motion.dart';
import '../data/repository.dart';
import 'dashboard_widgets.dart';
import 'navigation.dart';
import 'theme.dart';
import '../shared/widgets.dart';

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
    this.onTimer,
    super.key,
  });
  final CrmRepository api;
  final DateTime Function() clock;
  final ValueChanged<String> onReport;
  final void Function(String, Object?) onRecord;
  final VoidCallback onSearch, onNotifications;
  final Map<String, VoidCallback> actions;
  final VoidCallback? onTimer;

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

  @override
  void initState() {
    super.initState();
    for (final section in sections) {
      unawaited(load(section));
    }
  }

  Future<void> load(String section) async {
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
    await Future.wait(sections.map(load));
    if (mounted && errors.isEmpty && !widget.api.session.offline) {
      setState(() => updated = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = widget.api.session;
    return DashboardContent(
      data: data['revenue'] ?? const {},
      agenda: data['agenda'],
      insights: data['insights'],
      pending: pending,
      errors: errors,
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
      avatar: (session.bootstrap['staff'] as Map?)?['avatar_url']?.toString(),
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
      currency: session.bootstrap['currency']?.toString(),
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
  final VoidCallback? onSearch, onNotifications, onTimer;
  final Set<String> pending, errors;
  final bool updated;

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
    final revenueData = revenue;
    final kpis = revenueData?['kpis'] as Map?;
    final report = reportAction(revenueData?['report_id']);
    final rows = rowsOf(
      agenda?['items'] ?? agenda?['due_today'] ?? data['due_today'],
    );
    final sources = agenda?['sources'] as List?;
    final account = revenueData?['currency']?.toString() ?? currency;
    final showKpis = kpis != null && revenueData?['invoice_count'] != 0;
    final kpiHeight = 42 + MediaQuery.textScalerOf(context).scale(36);
    return RefreshIndicator(
      onRefresh: onRefresh,
      child: ListView(
        key: const PageStorageKey('dashboard-scroll'),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.only(
          bottom: 130 + MediaQuery.viewPaddingOf(context).bottom,
        ),
        children: [
          Stack(
            children: [
              Padding(
                padding: EdgeInsets.only(bottom: showKpis ? kpiHeight - 34 : 0),
                child: enter(
                  0,
                  DashboardHero(
                    staff: staff,
                    hour: hour,
                    period: period,
                    avatar: avatar,
                    onPeriod: onPeriod ?? (_) {},
                    onSearch: onSearch ?? () {},
                    onNotifications: onNotifications ?? () {},
                    unread:
                        (agenda?['unread_count'] ?? data['unread_count'])
                            as int? ??
                        0,
                    payload: revenueData,
                    pending: pending.contains('revenue'),
                    failed: errors.contains('revenue'),
                    onRetry: () => onRetry?.call('revenue'),
                    onReport: report,
                    onCreate: actions['Invoice'],
                    onTimer: onTimer,
                    locale: locale,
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
                            ('paid', 'Amount paid'),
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
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: [
                if (updated) const Text('Updated just now'),
                if (actions.isNotEmpty)
                  enter(
                    2,
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 6,
                      children: [
                        const _DashboardHeading('Quick actions'),
                        Row(
                          spacing: 6,
                          children: [
                            for (final (label, icon, color) in [
                              (
                                'Lead',
                                Icons.person_add_alt_outlined,
                                theme.colorScheme.primary,
                              ),
                              (
                                'Invoice',
                                Icons.receipt_long_outlined,
                                palette.teal,
                              ),
                              ('Task', Icons.task_alt, palette.amber),
                              (
                                'Expense',
                                Icons.payments_outlined,
                                palette.coral,
                              ),
                            ])
                              if (actions[label] case final VoidCallback action)
                                Expanded(
                                  child: QuickActionTile(
                                    label,
                                    icon,
                                    color,
                                    action,
                                  ),
                                ),
                          ],
                        ),
                      ],
                    ),
                  ),
                enter(
                  3,
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 6,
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
                                'All clear',
                                style: theme.textTheme.titleMedium,
                              ),
                              const Text(
                                'No tasks, follow-ups or invoices due today.',
                              ),
                            ] else if (rows.isEmpty)
                              const Text(
                                'No entries from the available agenda sources.',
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
                for (final (i, type, heading) in [
                  (4, 'deals', 'Open deals by stage'),
                  (5, 'tasks', 'Open tasks by status'),
                ])
                  if (insights?[type] case final Json insight)
                    enter(
                      i,
                      _InsightCard(
                        heading,
                        rowsOf(insight['groups']),
                        donut: type == 'tasks',
                        onReport: reportAction(insight['report_id']),
                        locale: locale,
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
    text.toUpperCase(),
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
      Text(text),
      TextButton(onPressed: retry, child: const Text('Retry')),
    ],
  );
}

class _InsightCard extends StatelessWidget {
  const _InsightCard(
    this.title,
    this.groups, {
    required this.donut,
    this.onReport,
    this.locale,
  });
  final String title;
  final List<Json> groups;
  final bool donut;
  final VoidCallback? onReport;
  final String? locale;

  @override
  Widget build(BuildContext context) {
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
                '${group['name']} ${NumberFormat.decimalPattern(locale).format(counts[index])}',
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
                  title,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              ),
              if (onReport != null)
                PressScale(
                  child: TextButton(
                    onPressed: onReport,
                    child: const Text('Report →'),
                  ),
                ),
            ],
          ),
          if (groups.isEmpty)
            const Text('No open records')
          else if (donut)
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
    final points = [
      for (final row in rowsOf(chart?['data']))
        if (row[key] is num) row,
    ];
    final title = labelOf(report['title']) ?? 'Report';
    final color = Theme.of(context).colorScheme.primary;
    final maximum = points.fold(
      0.0,
      (max, point) => math.max(max, (point[key] as num).abs().toDouble()),
    );
    final visualization = report['visualization'];
    final line =
        !chartLayout && (visualization == 'line' || visualization == 'area');
    final ring =
        chartLayout && ['pie', 'donut', 'doughnut'].contains(visualization);
    final chartPoints = points.take(8).toList();
    final range = chartPoints
        .map((point) => (point[key] as num).abs().toDouble())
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
                TextButton(onPressed: onOpen, child: const Text('Open report')),
            ],
          ),
          if (points.isEmpty) const Text('No data for this report.'),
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
                          .map((point) => (point[key] as num).toDouble())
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
                            Text(
                              display(point['label']),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 10),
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
                value: maximum == 0 ? 0 : (point[key] as num).abs() / maximum,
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
