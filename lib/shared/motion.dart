import 'dart:math' as math;
import 'package:flutter/material.dart';

class Reveal extends StatelessWidget {
  const Reveal({required this.child, this.order = 0, super.key});
  final Widget child;
  final int order;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    final delay = math.min(order, 5) * 35;
    final duration = 340 + delay;
    return TweenAnimationBuilder<double>(
      duration: Duration(milliseconds: duration),
      tween: Tween(begin: 0, end: 1),
      child: child,
      builder: (context, value, child) {
        final progress = Curves.easeOutCubic.transform(
          ((value * duration - delay) / 340).clamp(0.0, 1.0),
        );
        return Opacity(
          opacity: progress,
          child: Transform.translate(
            offset: Offset(0, 12 * (1 - progress)),
            child: child,
          ),
        );
      },
    );
  }
}

class MotionLoop extends StatefulWidget {
  const MotionLoop({
    required this.builder,
    this.child,
    this.duration = const Duration(seconds: 3),
    super.key,
  });
  final Widget Function(BuildContext, double, Widget?) builder;
  final Widget? child;
  final Duration duration;

  @override
  State<MotionLoop> createState() => _MotionLoopState();
}

class _MotionLoopState extends State<MotionLoop>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final controller = AnimationController(
    vsync: this,
    duration: widget.duration,
  );
  bool active = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    update();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    active = state == AppLifecycleState.resumed;
    update();
  }

  void update() {
    final reduced = MediaQuery.disableAnimationsOf(context);
    final visible =
        TickerMode.valuesOf(context).enabled &&
        (ModalRoute.of(context)?.isCurrent ?? true);
    if (active && visible && !reduced) {
      if (!controller.isAnimating) controller.repeat();
    } else {
      controller.stop();
      if (reduced) controller.value = 0;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: controller,
    child: widget.child,
    builder: (context, child) =>
        widget.builder(context, controller.value, child),
  );
}

class ScreenSymbol extends StatelessWidget {
  const ScreenSymbol(this.icon, {this.color, super.key});
  final IconData icon;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final ink = color ?? Theme.of(context).colorScheme.primary;
    return ExcludeSemantics(
      child: MotionLoop(
        builder: (_, value, child) => Transform.translate(
          offset: Offset(0, -7 * math.sin(value * math.pi)),
          child: child,
        ),
        child: Container(
          width: 88,
          height: 88,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: RadialGradient(
              colors: [ink.withValues(alpha: .19), ink.withValues(alpha: .035)],
            ),
          ),
          child: Icon(icon, size: 48, color: ink),
        ),
      ),
    );
  }
}
