import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../core/session.dart';
import 'navigation.dart';
import 'theme.dart';
import '../i18n/app_strings.dart';

String dashboardAmount(num amount, String? currency, String? locale) =>
    currency == null || currency.isEmpty
    ? NumberFormat.decimalPattern(locale).format(amount)
    : NumberFormat.simpleCurrency(
        name: currency,
        locale: currency == 'INR' ? 'en_IN' : locale,
      ).format(amount);

String heroPaidLabel(String period) => switch (period) {
  'quarter' => tr('Collected this quarter'),
  'year' => tr('Collected this year'),
  _ => tr('Collected this month'),
};

class DashboardHero extends StatelessWidget {
  const DashboardHero({
    required this.staff,
    required this.hour,
    required this.period,
    required this.onPeriod,
    required this.onSearch,
    required this.onNotifications,
    required this.unread,
    required this.payload,
    required this.pending,
    required this.onRetry,
    required this.onReport,
    required this.onCreate,
    this.updated = false,
    this.failed = false,
    this.avatar,
    this.locale,
    this.onTimer,
    this.extraHeaderActions = const [],
    this.workspaceSwitcher,
    this.showRevenue = true,
    this.summaryMetrics = const [],
    super.key,
  });

  final String staff, period;
  final int hour, unread;
  final String? locale, avatar;
  final ValueChanged<String> onPeriod;
  final VoidCallback onSearch, onRetry;
  final VoidCallback? onNotifications;
  final VoidCallback? onReport, onCreate, onTimer;
  final Json? payload;
  final bool pending, failed, updated, showRevenue;
  final List<Widget> extraHeaderActions;
  final Widget? workspaceSwitcher;
  final List<({String label, String value})> summaryMetrics;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tint = colors.onPrimary.withValues(alpha: .14);
    final chipFill = Color.alphaBlend(
      colors.shadow.withValues(
        alpha: colors.brightness == Brightness.dark ? .10 : .14,
      ),
      colors.primary,
    );
    final radius = theme.extension<AppRadius>()!;
    final palette = theme.extension<AppColors>()!;
    final currency = payload?['currency']?.toString();
    final revenue = payload?['revenue'] as num?;
    final change = payload?['change_percent'] as num?;
    final empty = payload?['invoice_count'] == 0;
    final points = (payload?['points'] as List? ?? const [])
        .whereType<Map>()
        .map((row) => (row['value'] as num).toDouble())
        .toList();
    return ClipRRect(
      borderRadius: BorderRadius.vertical(bottom: Radius.circular(radius.hero)),
      child: ColoredBox(
        color: colors.primary,
        child: Stack(
          children: [
            Positioned.fill(
              child: IgnorePointer(
                child: RepaintBoundary(
                  child: CustomPaint(painter: _HeroRings(colors.onPrimary)),
                ),
              ),
            ),
            SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 6, 18, 28),
                child: DefaultTextStyle.merge(
                  style: TextStyle(color: colors.onPrimary),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 4,
                    children: [
                      Row(
                        spacing: 8,
                        children: [
                          Hero(
                            tag: 'startup-z',
                            child: CircleAvatar(
                              radius: 20,
                              backgroundColor: colors.onPrimary,
                              foregroundColor: colors.primary,
                              foregroundImage: avatar == null
                                  ? null
                                  : NetworkImage(avatar!),
                              onForegroundImageError: avatar == null
                                  ? null
                                  : (_, _) {},
                              child: Text(
                                staff
                                    .trim()
                                    .split(RegExp(r'\s+'))
                                    .take(2)
                                    .where((part) => part.isNotEmpty)
                                    .map(
                                      (part) =>
                                          part.characters.first.toUpperCase(),
                                    )
                                    .join(),
                                style: const TextStyle(
                                  fontFamily: zoomHeading,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                FittedBox(
                                  fit: BoxFit.scaleDown,
                                  alignment: Alignment.centerLeft,
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    spacing: 6,
                                    children: [
                                      Text(
                                        hour < 12
                                            ? tr('Good morning')
                                            : hour < 18
                                            ? tr('Good afternoon')
                                            : tr('Good evening'),
                                        style: theme.textTheme.bodySmall
                                            ?.copyWith(
                                              color: colors.onPrimary
                                                  .withValues(alpha: .88),
                                            ),
                                      ),
                                      if (updated)
                                        Text(
                                          tr('· Updated just now'),
                                          maxLines: 1,
                                          style: theme.textTheme.labelSmall
                                              ?.copyWith(
                                                fontSize: 10.5,
                                                color: colors.onPrimary
                                                    .withValues(alpha: .74),
                                              ),
                                        ),
                                    ],
                                  ),
                                ),
                                Text(
                                  staff,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.titleMedium?.copyWith(
                                    color: colors.onPrimary,
                                  ),
                                ),
                                ?workspaceSwitcher,
                              ],
                            ),
                          ),
                          ...extraHeaderActions,
                          if (onTimer != null)
                            _HeroButton(
                              Icons.timer_outlined,
                              tr('Running task timer'),
                              onTimer!,
                              tint,
                            ),
                          _HeroButton(
                            Icons.search,
                            tr('Search'),
                            onSearch,
                            tint,
                          ),
                          if (onNotifications != null)
                            _HeroButton(
                              Icons.notifications_outlined,
                              unread > 0
                                  ? tr('Notifications, {0} unread', [unread])
                                  : tr('Notifications'),
                              onNotifications!,
                              tint,
                              alert: unread > 0 ? palette.coral : null,
                            ),
                        ],
                      ),
                      if (!showRevenue ||
                          payload?['reason']?.toString() ==
                              'module_hidden_in_mobile') ...[
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            spacing: 8,
                            children: [
                              Text(
                                tr('Workspace overview'),
                                style: theme.textTheme.titleSmall?.copyWith(
                                  fontSize: 13.5,
                                  color: colors.onPrimary,
                                ),
                              ),
                              if (summaryMetrics.isNotEmpty)
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: [
                                    for (final stat in summaryMetrics)
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 6,
                                        ),
                                        decoration: BoxDecoration(
                                          color: tint,
                                          borderRadius: BorderRadius.circular(
                                            14,
                                          ),
                                        ),
                                        child: Text(
                                          '${stat.label}: ${stat.value}',
                                          style: theme.textTheme.labelMedium
                                              ?.copyWith(
                                                color: colors.onPrimary,
                                                fontWeight: FontWeight.w600,
                                              ),
                                        ),
                                      ),
                                  ],
                                )
                              else
                                Text(
                                  tr(
                                    'Everything enabled for your role is ready below.',
                                  ),
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    color: colors.onPrimary.withValues(
                                      alpha: .88,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ] else ...[
                        Row(
                          spacing: 4,
                          children: [
                            Text(
                              tr('Invoice revenue'),
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontSize: 13.5,
                                color: colors.onPrimary,
                              ),
                            ),
                            Expanded(
                              child: Align(
                                alignment: AlignmentDirectional.centerEnd,
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  alignment: AlignmentDirectional.centerEnd,
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    spacing: 4,
                                    children: [
                                      for (final (key, label) in [
                                        ('month', 'This month'),
                                        ('quarter', 'Quarter'),
                                        ('year', 'Year'),
                                      ])
                                        PressScale(
                                          child: ChoiceChip(
                                            label: Text(tr(label)),
                                            visualDensity:
                                                VisualDensity.compact,
                                            materialTapTargetSize:
                                                MaterialTapTargetSize
                                                    .shrinkWrap,
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 3,
                                              vertical: 2,
                                            ),
                                            labelPadding:
                                                const EdgeInsets.symmetric(
                                                  horizontal: 6,
                                                ),
                                            labelStyle: TextStyle(
                                              fontSize: 11.5,
                                              color: key == period
                                                  ? colors.primary
                                                  : colors.onPrimary,
                                            ),
                                            side: BorderSide(color: tint),
                                            backgroundColor: chipFill,
                                            selectedColor: colors.onPrimary,
                                            selected: key == period,
                                            onSelected: (_) => onPeriod(key),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (payload == null && pending)
                          const DashboardSkeleton()
                        else if (payload == null) ...[
                          Text(tr('Could not load invoice revenue.')),
                          TextButton(
                            onPressed: onRetry,
                            style: TextButton.styleFrom(
                              foregroundColor: colors.onPrimary,
                            ),
                            child: Text(tr('Retry')),
                          ),
                        ] else if (payload?['available'] == false)
                          Text(
                            tr(
                              'Invoice revenue is unavailable for this account.',
                            ),
                          )
                        else if (empty) ...[
                          Text(tr('No invoices yet')),
                          SparklineChart(const [], color: colors.onPrimary),
                          if (onCreate != null)
                            _HeroLink('Create invoice', onCreate!),
                        ] else if (revenue != null &&
                            (revenue != 0 ||
                                payload?['period_invoice_count'] != 0)) ...[
                          CountUpAmount(
                            revenue,
                            currency: currency,
                            locale: locale,
                          ),
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                revenue == 0 &&
                                        (payload?['kpis']?['billed'] as num? ??
                                                0) >
                                            0
                                    ? tr('{0} · Total billed {1}', [
                                        heroPaidLabel(period),
                                        dashboardAmount(
                                          payload!['kpis']['billed'] as num,
                                          currency,
                                          locale,
                                        ),
                                      ])
                                    : heroPaidLabel(period),
                                style: theme.textTheme.labelMedium?.copyWith(
                                  color: colors.onPrimary.withValues(
                                    alpha: .88,
                                  ),
                                ),
                              ),
                              if (change != null)
                                DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: tint,
                                    borderRadius: BorderRadius.circular(
                                      radius.pill,
                                    ),
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 3,
                                    ),
                                    child: Text(
                                      tr('{0}{1}% vs previous period', [
                                        change > 0 ? '+' : '',
                                        NumberFormat.decimalPattern(
                                          locale,
                                        ).format(change),
                                      ]),
                                      style: const TextStyle(fontSize: 11.5),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          SparklineChart(
                            points.every((v) => v == 0) ? const [] : points,
                            color: colors.onPrimary,
                          ),
                        ] else ...[
                          Text(tr('No revenue for this period.')),
                          SparklineChart(const [], color: colors.onPrimary),
                        ],
                        if (pending && payload != null)
                          LinearProgressIndicator(
                            color: colors.onPrimary,
                            backgroundColor: tint,
                          )
                        else if (failed && payload != null)
                          TextButton(
                            onPressed: onRetry,
                            style: TextButton.styleFrom(
                              foregroundColor: colors.onPrimary,
                            ),
                            child: Text(tr('Retry revenue refresh')),
                          ),
                        if (onReport != null)
                          _HeroLink('Open report', onReport!),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HeroButton extends StatelessWidget {
  const _HeroButton(this.icon, this.label, this.onTap, this.fill, {this.alert});
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color fill;
  final Color? alert;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return PressScale(
      child: Stack(
        children: [
          IconButton(
            tooltip: label,
            onPressed: onTap,
            style: IconButton.styleFrom(
              minimumSize: const Size.square(46),
              backgroundColor: fill,
              foregroundColor: colors.onPrimary,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
            icon: Icon(icon),
          ),
          if (alert != null)
            PositionedDirectional(
              end: 9,
              top: 8,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: alert,
                    shape: BoxShape.circle,
                    border: Border.all(color: colors.primary, width: 2),
                  ),
                  child: const SizedBox.square(dimension: 10),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _HeroLink extends StatelessWidget {
  const _HeroLink(this.label, this.onTap);
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return PressScale(
      child: FilledButton(
        onPressed: onTap,
        style: FilledButton.styleFrom(
          backgroundColor: colors.onPrimary,
          foregroundColor: colors.primary,
          minimumSize: const Size(44, 38),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
        ),
        child: Text('${tr(label)} →'),
      ),
    );
  }
}

class _HeroRings extends CustomPainter {
  _HeroRings(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color.withValues(alpha: .22)
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke;
    final center = Offset(size.width - 20, 31);
    canvas.drawCircle(center, 95, paint);
    canvas.drawCircle(center, 130, paint);
  }

  @override
  bool shouldRepaint(_HeroRings oldDelegate) => color != oldDelegate.color;
}

class CountUpAmount extends StatelessWidget {
  const CountUpAmount(this.amount, {this.currency, this.locale, super.key});
  final num amount;
  final String? currency, locale;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.displaySmall?.copyWith(
      color: theme.colorScheme.onPrimary,
      fontSize: 40,
      height: 1.08,
    );
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: amount.toDouble()),
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 800),
      curve: Curves.easeOutCubic,
      builder: (context, value, _) => FittedBox(
        fit: BoxFit.scaleDown,
        alignment: AlignmentDirectional.centerStart,
        child: Text(dashboardAmount(value, currency, locale), style: style),
      ),
    );
  }
}

class DashboardCard extends StatelessWidget {
  const DashboardCard({
    required this.child,
    this.radius,
    this.onTap,
    super.key,
  });
  final Widget child;
  final double? radius;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final border = BorderRadius.circular(
      radius ?? theme.extension<AppRadius>()!.large,
    );
    return Material(
      color: theme.colorScheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: border,
        side: BorderSide(color: theme.colorScheme.outline),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: border,
        child: Padding(padding: const EdgeInsets.all(14), child: child),
      ),
    );
  }
}

class KpiCard extends StatelessWidget {
  const KpiCard(
    this.title,
    this.amount, {
    required this.onTap,
    this.overdue = false,
    super.key,
  });
  final String title, amount;
  final VoidCallback? onTap;
  final bool overdue;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = theme.extension<AppColors>()!;
    return SizedBox(
      width: 150,
      child: PressScale(
        child: DashboardCard(
          radius: theme.extension<AppRadius>()!.kpi,
          onTap: onTap,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 4,
            children: [
              Text(
                trLabel(title),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
              ),
              Text(
                amount,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleMedium?.copyWith(
                  color: overdue
                      ? Color.lerp(
                          palette.coral,
                          theme.colorScheme.onSurface,
                          .45,
                        )
                      : null,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class QuickActionTile extends StatelessWidget {
  const QuickActionTile(
    this.label,
    this.icon,
    this.color,
    this.onTap, {
    super.key,
  });
  final String label;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => PressScale(
    child: DashboardCard(
      radius: Theme.of(context).extension<AppRadius>()!.kpi,
      onTap: onTap,
      child: Column(
        spacing: 5,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(12),
            ),
            child: SizedBox.square(
              dimension: 34,
              child: Icon(icon, size: 20, color: zoomInk),
            ),
          ),
          FittedBox(fit: BoxFit.scaleDown, child: Text(tr(label))),
        ],
      ),
    ),
  );
}

class AgendaRow extends StatelessWidget {
  const AgendaRow(this.row, this.onTap, {super.key});
  final Json row;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = theme.extension<AppColors>()!;
    final tint = switch (row['resource']) {
      'tasks' => palette.coral,
      'leads' => palette.amber,
      _ => palette.teal,
    };
    final clock = row['time']?.toString().split(':');
    final time = clock == null || clock.length != 2
        ? tr('Due')
        : MaterialLocalizations.of(context).formatTimeOfDay(
            TimeOfDay(hour: int.parse(clock[0]), minute: int.parse(clock[1])),
          );
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 52),
        child: Row(
          spacing: 9,
          children: [
            SizedBox(
              width: 56,
              child: Text(time, style: theme.textTheme.bodySmall),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    row['title']?.toString() ?? '',
                    style: theme.textTheme.titleSmall,
                  ),
                  if (row['subtitle'] != null)
                    Text(
                      row['subtitle'].toString(),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                ],
              ),
            ),
            if (row['tag'] != null)
              DecoratedBox(
                decoration: BoxDecoration(
                  color: tint,
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  child: Text(
                    trLabel(row['tag']),
                    style: const TextStyle(color: zoomInk, fontSize: 11),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class SparklineChart extends StatelessWidget {
  const SparklineChart(this.points, {required this.color, super.key});
  final List<double> points;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final noData = points.isEmpty || points.every((v) => v == 0);
    return Semantics(
      label: noData
          ? tr('No payments yet')
          : tr('Net invoice revenue over time'),
      child: noData
          ? SizedBox(
              height: 26,
              width: double.infinity,
              child: Row(
                spacing: 8,
                children: [
                  Expanded(
                    child: RepaintBoundary(
                      child: CustomPaint(
                        painter: _SparklinePainter(const [], color),
                      ),
                    ),
                  ),
                  Text(
                    tr('No payments yet'),
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: color.withValues(alpha: .78),
                    ),
                  ),
                ],
              ),
            )
          : SizedBox(
              height: 36,
              width: double.infinity,
              child: RepaintBoundary(
                child: CustomPaint(painter: _SparklinePainter(points, color)),
              ),
            ),
    );
  }
}

class _SparklinePainter extends CustomPainter {
  _SparklinePainter(this.points, this.color);
  final List<double> points;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (points.isEmpty) {
      final dotPaint = Paint()
        ..color = color.withValues(alpha: .48)
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round;
      final y = size.height / 2;
      for (double x = 0; x < size.width; x += 8) {
        canvas.drawLine(
          Offset(x, y),
          Offset(math.min(x + 2, size.width), y),
          dotPaint,
        );
      }
      return;
    }
    final minimum = points.reduce(math.min), maximum = points.reduce(math.max);
    final path = Path();
    for (final (index, value) in points.indexed) {
      final x = points.length == 1
          ? size.width / 2
          : size.width * index / (points.length - 1);
      final y = minimum == maximum
          ? size.height / 2
          : size.height -
                4 -
                (value - minimum) / (maximum - minimum) * (size.height - 8);
      if (index == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    if (points.length == 1) {
      canvas.drawCircle(
        Offset(size.width / 2, size.height / 2),
        3,
        Paint()..color = color,
      );
      return;
    }
    canvas.drawPath(
      Path.from(path)
        ..lineTo(size.width, size.height)
        ..lineTo(0, size.height)
        ..close(),
      Paint()..color = color.withValues(alpha: .14),
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..strokeWidth = 3
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_SparklinePainter oldDelegate) =>
      oldDelegate.points != points || oldDelegate.color != color;
}

List<Color> chartColors(BuildContext context) {
  final theme = Theme.of(context);
  final palette = theme.extension<AppColors>()!;
  return [
    theme.colorScheme.primary,
    palette.amber,
    palette.coral,
    palette.teal,
  ];
}

class StackedBar extends StatelessWidget {
  const StackedBar(this.counts, {super.key});
  final List<int> counts;

  @override
  Widget build(BuildContext context) {
    final colors = chartColors(context);
    return RepaintBoundary(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(99),
        child: SizedBox(
          height: 12,
          child: Row(
            children: [
              for (final (index, count) in counts.indexed)
                if (count > 0)
                  Expanded(
                    flex: count,
                    child: ColoredBox(color: colors[index % colors.length]),
                  ),
            ],
          ),
        ),
      ),
    );
  }
}

class DonutChart extends StatelessWidget {
  const DonutChart(this.counts, {this.locale, super.key});
  final List<int> counts;
  final String? locale;

  @override
  Widget build(BuildContext context) {
    final total = counts.fold<int>(0, (sum, count) => sum + count);
    return SizedBox.square(
      dimension: 84,
      child: Stack(
        fit: StackFit.expand,
        children: [
          RepaintBoundary(
            child: CustomPaint(
              painter: _DonutPainter(counts, chartColors(context), total),
            ),
          ),
          Center(
            child: Text(
              NumberFormat.decimalPattern(locale).format(total),
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
        ],
      ),
    );
  }
}

class _DonutPainter extends CustomPainter {
  _DonutPainter(this.counts, this.colors, this.total);
  final List<int> counts;
  final List<Color> colors;
  final int total;

  @override
  void paint(Canvas canvas, Size size) {
    if (total == 0) return;
    final arc = Rect.fromCircle(
      center: size.center(Offset.zero),
      radius: (size.width - 14) / 2,
    );
    var start = -math.pi / 2;
    for (final (i, count) in counts.indexed) {
      final sweep = 2 * math.pi * count / total;
      canvas.drawArc(
        arc,
        start,
        sweep,
        false,
        Paint()
          ..color = colors[i % colors.length]
          ..style = PaintingStyle.stroke
          ..strokeWidth = 14,
      );
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(_DonutPainter oldDelegate) =>
      oldDelegate.counts != counts || oldDelegate.colors != colors;
}

class StaggeredEntrance extends StatelessWidget {
  const StaggeredEntrance({
    required this.index,
    required this.child,
    super.key,
  });
  final int index;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    final delay = 60 * index, length = 650 + delay;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: length),
      child: child,
      builder: (context, value, child) {
        final tick = Interval(
          delay / length,
          1,
          curve: Curves.easeOutCubic,
        ).transform(value);
        return Opacity(
          opacity: tick,
          child: Transform.translate(
            offset: Offset(0, 16 * (1 - tick)),
            child: child,
          ),
        );
      },
    );
  }
}

class DashboardSkeleton extends StatefulWidget {
  const DashboardSkeleton({super.key});

  @override
  State<DashboardSkeleton> createState() => _DashboardSkeletonState();
}

class _DashboardSkeletonState extends State<DashboardSkeleton>
    with SingleTickerProviderStateMixin {
  late final AnimationController shimmer = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1350),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      shimmer.stop();
    } else if (!shimmer.isAnimating) {
      shimmer.repeat();
    }
  }

  @override
  void dispose() {
    shimmer.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final bars = Column(
      spacing: 8,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final width in [112.0, 158.0, 208.0])
          Container(
            height: 11,
            width: width,
            decoration: BoxDecoration(
              color: colors.outline,
              borderRadius: BorderRadius.circular(8),
            ),
          ),
      ],
    );
    return Semantics(
      label: tr('Loading dashboard'),
      child: RepaintBoundary(
        child: MediaQuery.disableAnimationsOf(context)
            ? bars
            : AnimatedBuilder(
                animation: shimmer,
                child: bars,
                builder: (context, child) => ShaderMask(
                  blendMode: BlendMode.srcATop,
                  shaderCallback: (bounds) {
                    final center = shimmer.value * 4 - 2;
                    return LinearGradient(
                      begin: Alignment(center - 1, 0),
                      end: Alignment(center + 1, 0),
                      colors: [
                        colors.outline,
                        colors.surfaceContainerHighest,
                        colors.outline,
                      ],
                    ).createShader(bounds);
                  },
                  child: child,
                ),
              ),
      ),
    );
  }
}
