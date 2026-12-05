import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../core/session.dart';
import 'theme.dart';

class StartupMark extends StatelessWidget {
  const StartupMark({this.size = 96, this.avatar = false, super.key});
  final double size;
  final bool avatar;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final dark = colors.brightness == Brightness.dark;
    return Hero(
      tag: 'startup-z',
      child: Material(
        color: avatar
            ? colors.onPrimary
            : dark
            ? zoomViolet
            : zoomLightPrimary,
        borderRadius: BorderRadius.circular(size * 30 / 96),
        child: SizedBox.square(
          dimension: size,
          child: Center(
            child: Text(
              'Z',
              style: TextStyle(
                color: avatar
                    ? colors.primary
                    : dark
                    ? zoomInk
                    : colors.onPrimary,
                fontFamily: zoomHeading,
                fontSize: size * 46 / 96,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class StartupSplash extends StatefulWidget {
  const StartupSplash(this.session, {super.key});
  final Session session;

  @override
  State<StartupSplash> createState() => _StartupSplashState();
}

class _StartupSplashState extends State<StartupSplash>
    with SingleTickerProviderStateMixin {
  late final AnimationController timing = AnimationController.unbounded(
    vsync: this,
  );
  Timer? slow;
  bool showRecovery = false;
  bool exiting = false;
  double? convergence;
  Session get session => widget.session;

  @override
  void initState() {
    super.initState();
    session.addListener(workChanged);
    timing.addListener(workChanged);
    timing.animateTo(
      600,
      duration: const Duration(minutes: 10),
      curve: Curves.linear,
    );
    startRecoveryTimer();
  }

  void startRecoveryTimer() {
    slow?.cancel();
    slow = Timer(const Duration(seconds: 6), () {
      if (mounted && !session.startupDone) {
        setState(() => showRecovery = true);
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    workChanged();
  }

  void workChanged() {
    if (!mounted || exiting || !session.startupDone) return;
    final reduced = MediaQuery.disableAnimationsOf(context);
    final warm = session.warmStartup;
    final start = warm ? 1.35 : 5.0;
    final finish = warm ? 1.8 : 6.6;
    if (reduced) {
      exiting = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) session.finishStartup();
      });
    } else if (timing.value >= start && convergence == null) {
      convergence = timing.value;
      final duration = finish - start;
      timing
          .animateTo(
            convergence! + duration,
            duration: Duration(milliseconds: (duration * 1000).round()),
          )
          .then((_) {
            if (!mounted || exiting) return;
            exiting = true;
            session.finishStartup();
          });
    }
  }

  Future<void> retry() async {
    await session.clear();
    if (!mounted) return;
    setState(() => showRecovery = false);
    session.move(Stage.splash);
    startRecoveryTimer();
    await session.restore();
  }

  @override
  void dispose() {
    slow?.cancel();
    session.removeListener(workChanged);
    timing.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.disableAnimationsOf(context);
    final colors = Theme.of(context).colorScheme;
    final dark = colors.brightness == Brightness.dark;
    final palette = Theme.of(context).extension<AppColors>()!;
    final mark = dark ? zoomViolet : zoomLightPrimary;
    final rings = dark ? zoomOutline : zoomLightRings;
    return Scaffold(
      body: LayoutBuilder(
        builder: (context, size) {
          final center = size.maxHeight / 2;
          return Stack(
            fit: StackFit.expand,
            children: [
              RepaintBoundary(
                child: CustomPaint(
                  painter: _StartupOrbits(
                    timing,
                    seconds: () => reduced
                        ? 3.6
                        : timing.value * (session.warmStartup ? 3.6 : 1),
                    collapse: () => reduced ? 0 : finishPhase,
                    line: rings,
                    dots: [mark, palette.teal, palette.amber, palette.coral],
                  ),
                ),
              ),
              Center(
                child: AnimatedBuilder(
                  animation: timing,
                  child: const StartupMark(),
                  builder: (context, child) {
                    final t = seconds(reduced);
                    final pop = phase(
                      t,
                      1,
                      1.9,
                      const Cubic(.34, 1.56, .64, 1),
                    );
                    final pulse = math.sin(finishPhase * math.pi) * .20;
                    if (t < 1) {
                      return Opacity(
                        opacity: 1 - phase(t, .85, 1),
                        child: child,
                      );
                    }
                    return Transform.rotate(
                      angle: (1 - pop) * -.42,
                      child: Transform.scale(
                        scale: pop + (reduced ? 0 : pulse),
                        child: child,
                      ),
                    );
                  },
                ),
              ),
              Positioned(
                top: center + 58,
                left: 20,
                right: 20,
                bottom: 0,
                child: SafeArea(
                  top: false,
                  child: SingleChildScrollView(
                    child: ListenableBuilder(
                      listenable: session,
                      builder: (context, _) => Column(
                        spacing: 10,
                        children: [
                          AnimatedBuilder(
                            animation: timing,
                            builder: (context, _) => Semantics(
                              label: session.name,
                              child: ExcludeSemantics(
                                child: Wrap(
                                  alignment: WrapAlignment.center,
                                  children: [
                                    for (final (index, letter)
                                        in session.name.characters.indexed)
                                      appear(
                                        phase(
                                          seconds(reduced),
                                          1.9 + index * .06,
                                          2.5 + index * .06,
                                          zoomTransition,
                                        ),
                                        Text(
                                          letter,
                                          style: Theme.of(
                                            context,
                                          ).textTheme.headlineMedium,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          if (session.tagline.isNotEmpty)
                            AnimatedBuilder(
                              animation: timing,
                              child: Text(
                                session.tagline,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                              builder: (context, child) => appear(
                                phase(seconds(reduced), 2.8, 3.6),
                                child!,
                              ),
                            ),
                          AnimatedBuilder(
                            animation: timing,
                            child: SizedBox(
                              width: 160,
                              child: LinearProgressIndicator(
                                value: session.startupProgress,
                                minHeight: 5,
                                borderRadius: BorderRadius.circular(9),
                                backgroundColor: rings,
                                semanticsLabel: 'Workspace startup',
                              ),
                            ),
                            builder: (context, child) => appear(
                              phase(seconds(reduced), 2.9, 3.1),
                              child!,
                            ),
                          ),
                          if (showRecovery && !session.startupDone) ...[
                            const Text('Still connecting…'),
                            Wrap(
                              children: [
                                TextButton(
                                  onPressed: retry,
                                  child: const Text('Retry'),
                                ),
                                TextButton(
                                  onPressed: session.changeStartupServer,
                                  child: const Text('Change server'),
                                ),
                              ],
                            ),
                          ],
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
    );
  }

  double seconds(bool reduced) =>
      reduced ? 10 : timing.value * (session.warmStartup ? 3.6 : 1);

  double get finishPhase {
    final start = convergence;
    if (start == null) return 0;
    return ((timing.value - start) / (session.warmStartup ? .45 : 1.6)).clamp(
      0.0,
      1.0,
    );
  }

  Widget appear(double value, Widget child) => Opacity(
    opacity: value,
    child: Transform.translate(
      offset: Offset(0, 18 * (1 - value)),
      child: child,
    ),
  );
}

double phase(
  double second,
  double start,
  double end, [
  Curve curve = Curves.easeOut,
]) => Interval(
  0,
  1,
  curve: curve,
).transform(((second - start) / (end - start)).clamp(0.0, 1.0));

class _StartupOrbits extends CustomPainter {
  _StartupOrbits(
    AnimationController controller, {
    required this.seconds,
    required this.collapse,
    required this.line,
    required this.dots,
  }) : super(repaint: controller);

  final double Function() seconds;
  final double Function() collapse;
  final Color line;
  final List<Color> dots;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final scale = math.min(size.width, 430) / 400;
    final t = seconds();
    final inward = Curves.easeIn.transform((collapse() * 1.78).clamp(0.0, 1.0));
    for (var i = 0; i < 4; i++) {
      final radius = (70 + 40 * i) * scale;
      final path = Path()
        ..addArc(
          Rect.fromCircle(center: center, radius: radius),
          -math.pi / 2,
          2 * math.pi,
        );
      final metric = path.computeMetrics().first;
      final drawn = phase(
        t,
        .1 + i * .15,
        1.4 + i * .15,
        const Cubic(.3, .7, .2, 1),
      );
      canvas.drawPath(
        metric.extractPath(0, drawn * metric.length),
        Paint()
          ..color = line
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5 * scale,
      );
      final opacity = phase(t, .9 + i * .2, 1.4 + i * .2) * (1 - inward);
      final angle =
          -math.pi / 2 + (i.isEven ? 1 : -1) * t * 2 * math.pi / (6 + i * 2);
      canvas.drawCircle(
        center +
            Offset(math.cos(angle), math.sin(angle)) * radius * (1 - inward),
        i.isEven ? 7 * scale : 8 * scale,
        Paint()..color = dots[i].withValues(alpha: opacity),
      );
    }
    for (final ripple in [
      t >= 1.3 && t <= 2.6 ? (t - 1.3) / 1.3 : 1.0,
      ((collapse() - .56) / .44).clamp(0.0, 1.0),
    ]) {
      if (ripple <= 0 || ripple >= 1) continue;
      final grow = 1 + 4 * Curves.easeOut.transform(ripple);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: center, width: 96 * grow, height: 96 * grow),
          Radius.circular(30 * grow),
        ),
        Paint()
          ..color = dots.first.withValues(alpha: .7 * (1 - ripple))
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
    }
  }

  @override
  bool shouldRepaint(_StartupOrbits oldDelegate) =>
      oldDelegate.line != line || oldDelegate.dots != dots;
}
