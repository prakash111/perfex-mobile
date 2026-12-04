import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../core/session.dart';
import '../shared/surfaces.dart';
import '../shared/motion.dart';
import '../shared/orbit.dart';
import 'theme.dart';
import '../shared/widgets.dart';

List<Json> rowsOf(Object? value) =>
    value is List ? value.whereType<Json>().toList() : const [];
String? labelOf(Object? value) {
  final label = display(value);
  return label.isEmpty || label == '—' ? null : label;
}

class DashboardContent extends StatelessWidget {
  const DashboardContent({
    required this.data,
    required this.onReport,
    required this.onTask,
    required this.onRefresh,
    this.actions = const {},
    this.currency,
    super.key,
  });
  final Json data;
  final String? currency;
  final ValueChanged<String> onReport;
  final ValueChanged<String>? onTask;
  final Future<void> Function() onRefresh;
  final Map<String, VoidCallback> actions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final reports = rowsOf(data['widgets']);
    final tasks = rowsOf(data['due_today']);
    final revenue = reports.where((report) {
      final totals = report['totals'] as Map?;
      return totals?.containsKey('sum:total') == true ||
          totals?.containsKey('revenue') == true;
    }).toList();
    final chartReport =
        revenue
            .where(
              (report) => rowsOf((report['chart'] as Map?)?['data']).isNotEmpty,
            )
            .firstOrNull ??
        revenue.firstOrNull;
    final totals = chartReport?['totals'] as Map? ?? const {};
    final chart = chartReport?['chart'] as Map?;
    final currencyCode =
        (chart?['yFormat'] as Map?)?['currency']?.toString() ?? currency;
    final billed = _revenueLabel(
      context,
      totals['sum:total'] ?? totals['revenue'],
      currencyCode,
    );
    final paid = _revenueLabel(
      context,
      totals['sum:amount_paid'],
      currencyCode,
    );
    final series = rowsOf(chart?['series']);
    final key =
        (series.where((item) => item['key'] == 'sum:total').firstOrNull ??
        series.firstOrNull)?['field'];
    final buckets = rowsOf(chart?['data']);
    final points = [
      ...List.filled(math.max(0, 8 - buckets.length), 0.0),
      for (final row in buckets.skip(math.max(0, buckets.length - 8)))
        (double.tryParse(row[key].toString()) ?? 0).abs(),
    ];
    final peak = points.fold(0.0, math.max);
    final reportId = chartReport?['report_id']?.toString();
    return RefreshIndicator(
      onRefresh: onRefresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          if (chartReport != null) ...[
            Reveal(
              child: Surface(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(18),
                  child: OrbitArtwork(
                    alignment: const Alignment(.92, -.1),
                    child: Padding(
                      padding: const EdgeInsets.all(4),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 8,
                        children: [
                          Text(
                            'Invoice revenue',
                            style: theme.textTheme.titleMedium,
                          ),
                          Row(
                            spacing: 8,
                            children: [
                              Expanded(
                                flex: 5,
                                child: FittedBox(
                                  alignment: Alignment.centerLeft,
                                  fit: BoxFit.scaleDown,
                                  child: _RevenueAmount(billed),
                                ),
                              ),
                              if (buckets.isNotEmpty)
                                Expanded(
                                  flex: 3,
                                  child: Semantics(
                                    label:
                                        'Invoice revenue by period, latest on the right',
                                    child: SizedBox(
                                      height: 48,
                                      child: Row(
                                        spacing: 4,
                                        crossAxisAlignment:
                                            CrossAxisAlignment.end,
                                        children: [
                                          for (final (index, value)
                                              in points.indexed)
                                            Expanded(
                                              child: Container(
                                                height: peak == 0
                                                    ? 3
                                                    : 3 + 45 * value / peak,
                                                decoration: BoxDecoration(
                                                  color: colors.primary
                                                      .withValues(
                                                        alpha:
                                                            index ==
                                                                points.length -
                                                                    1
                                                            ? 1
                                                            : .48,
                                                      ),
                                                  borderRadius:
                                                      BorderRadius.circular(5),
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          if (reportId != null)
                            TextButton.icon(
                              icon: const Icon(Icons.arrow_outward, size: 16),
                              onPressed: () => onReport(reportId),
                              label: const Text('Open report'),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Reveal(
              order: 1,
              child: Row(
                spacing: 10,
                children: [
                  Expanded(child: MetricCard('Total billed', billed)),
                  Expanded(child: MetricCard('Amount paid', paid)),
                ],
              ),
            ),
          ],
          if (actions.isNotEmpty) ...[
            const SizedBox(height: 15),
            Text('Quick actions', style: theme.textTheme.titleSmall),
            const SizedBox(height: 8),
            Reveal(
              order: 2,
              child: Row(
                spacing: 6,
                children: [
                  for (final (label, icon, color) in const [
                    ('Lead', Icons.person_add_alt_outlined, zoomViolet),
                    ('Invoice', Icons.receipt_long_outlined, zoomTeal),
                    ('Task', Icons.task_alt, zoomAmber),
                    ('Expense', Icons.payments_outlined, zoomCoral),
                  ])
                    if (actions[label] case final VoidCallback action)
                      Expanded(
                        child: Tooltip(
                          message: 'New ${label.toLowerCase()}',
                          child: Surface(
                            padding: EdgeInsets.zero,
                            child: InkWell(
                              borderRadius: BorderRadius.circular(22),
                              onTap: action,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 10,
                                ),
                                child: Column(
                                  spacing: 6,
                                  children: [
                                    CircleAvatar(
                                      radius: 16,
                                      backgroundColor: color,
                                      foregroundColor: zoomInk,
                                      child: Icon(icon, size: 17),
                                    ),
                                    Text(
                                      label,
                                      style: theme.textTheme.labelMedium,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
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
          ],
          const SizedBox(height: 16),
          Text('Due today', style: theme.textTheme.titleSmall),
          const SizedBox(height: 8),
          if (tasks.isEmpty)
            Reveal(
              order: 3,
              child: Surface(
                child: Row(
                  spacing: 12,
                  children: [
                    OrbitArtwork(
                      child: SizedBox.square(
                        dimension: 54,
                        child: Icon(Icons.done_all, color: colors.primary),
                      ),
                    ),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'All clear',
                            style: TextStyle(fontWeight: FontWeight.w700),
                          ),
                          Text('You have no tasks due today.'),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          for (final task in tasks)
            RecordTile(
              title: recordTitle(task),
              icon: Icons.task_alt,
              onTap: onTask == null
                  ? null
                  : () => onTask!(task['id'].toString()),
            ),
          for (final report in reports)
            if (report != chartReport && report['report_id'] != null)
              RecordTile(
                title: display(report['title']),
                icon: Icons.bar_chart_outlined,
                onTap: () => onReport(report['report_id'].toString()),
              ),
        ],
      ),
    );
  }
}

String _revenueLabel(BuildContext context, Object? raw, String? currency) {
  final text = display(raw);
  final number = num.tryParse(text);
  if (number == null || !number.isFinite) return text;
  final decimals = currency == 'JPY' ? 0 : 2;
  final rounded = number.abs().toStringAsFixed(decimals).split('.');
  final amount = MaterialLocalizations.of(
    context,
  ).formatDecimal(int.tryParse(rounded.first) ?? number.abs().round());
  return [
    if (currency != null) currency,
    '${number < 0 ? '−' : ''}$amount${rounded.length > 1 ? '.${rounded.last}' : ''}',
  ].join(' ');
}

class _RevenueAmount extends StatelessWidget {
  const _RevenueAmount(this.amount);
  final String amount;

  @override
  Widget build(BuildContext context) {
    final text = amount;
    final numeric = RegExp(r'[0-9][0-9,]*(?:\.[0-9]+)?').firstMatch(text);
    final value = double.tryParse(numeric?.group(0)?.replaceAll(',', '') ?? '');
    final style = Theme.of(context).textTheme.displaySmall?.copyWith(
      fontSize: 40,
      fontWeight: FontWeight.w700,
    );
    if (value == null ||
        !value.isFinite ||
        MediaQuery.disableAnimationsOf(context)) {
      return Text(text, style: style);
    }
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: value),
      duration: const Duration(milliseconds: 640),
      curve: Curves.easeOutCubic,
      builder: (context, current, _) => Text(
        current == value
            ? text
            : text.replaceRange(
                numeric!.start,
                numeric.end,
                MaterialLocalizations.of(
                  context,
                ).formatDecimal(current.round()),
              ),
        style: style,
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
                                          milliseconds: 390 + index * 40,
                                        ),
                                  curve: Curves.easeOutCubic,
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
