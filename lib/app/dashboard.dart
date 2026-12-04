import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../core/session.dart';
import '../shared/surfaces.dart';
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
    this.actions = const {},
    super.key,
  });
  final Json data;
  final ValueChanged<String> onReport;
  final ValueChanged<String>? onTask;
  final Map<String, VoidCallback> actions;

  @override
  Widget build(BuildContext context) {
    final reports = rowsOf(data['widgets']);
    final tasks = rowsOf(data['due_today']);
    final metrics = [
      for (final report in reports)
        if (report['totals'] is Map)
          for (final entry in (report['totals'] as Map).entries)
            (
              metricLabel(report, entry.key.toString()),
              display(entry.value),
              report['report_id'],
            ),
    ];
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        if (metrics.isNotEmpty)
          SizedBox(
            height: 111,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: metrics.length,
              separatorBuilder: (_, _) => const SizedBox(width: 10),
              itemBuilder: (context, index) {
                final (title, value, id) = metrics[index];
                return SizedBox(
                  width: 157,
                  child: InkWell(
                    onTap: id == null ? null : () => onReport(id.toString()),
                    borderRadius: BorderRadius.circular(18),
                    child: MetricCard(
                      title,
                      value,
                      color: [null, cyan, amber][index % 3],
                    ),
                  ),
                );
              },
            ),
          ),
        if (actions.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Wrap(
              spacing: 8,
              children: [
                for (final action in actions.entries)
                  ActionChip(
                    avatar: const Icon(Icons.add, size: 15),
                    label: Text(action.key),
                    onPressed: action.value,
                  ),
              ],
            ),
          ),
        for (final report in reports)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: ReportCard(
              report,
              onOpen: report['report_id'] == null
                  ? null
                  : () => onReport(report['report_id'].toString()),
            ),
          ),
        const SizedBox(height: 6),
        Text(
          'Due today',
          style: Theme.of(
            context,
          ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 8),
        if (tasks.isEmpty) const Surface(child: Text('No tasks due today.')),
        for (final task in tasks)
          RecordTile(
            title: recordTitle(task),
            icon: Icons.task_alt,
            onTap: onTask == null ? null : () => onTask!(task['id'].toString()),
          ),
      ],
    );
  }

  String metricLabel(Json report, String key) {
    final match = rowsOf(
      (report['chart'] as Map?)?['series'],
    ).where((row) => row['key'] == key).firstOrNull;
    return labelOf(match?['label']) ??
        (key == 'count' ? display(report['title']) : pretty(key));
  }
}

class MetricCard extends StatelessWidget {
  const MetricCard(
    this.title,
    this.value, {
    this.subtitle,
    this.color,
    super.key,
  });
  final String title, value;
  final String? subtitle;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        gradient: color == null
            ? brandGradient(context)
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
            style: const TextStyle(color: Colors.white, fontSize: 12),
          ),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              maxLines: 1,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 23,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          if (subtitle != null)
            Text(
              subtitle!,
              style: const TextStyle(color: Colors.white, fontSize: 12),
            ),
        ],
      ),
    );
  }
}

class ReportCard extends StatelessWidget {
  const ReportCard(this.report, {this.onOpen, super.key});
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
    final line =
        report['visualization'] == 'line' || report['visualization'] == 'area';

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
                child: CustomPaint(
                  painter: _TrendPainter(
                    points
                        .map((point) => (point[key] as num).toDouble())
                        .toList(),
                    color,
                  ),
                ),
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
