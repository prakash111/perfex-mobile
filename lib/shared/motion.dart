import 'dart:math' as math;
import 'package:flutter/material.dart';

class Reveal extends StatefulWidget {
  const Reveal({required this.child, this.order = 0, super.key});
  final Widget child;
  final int order;

  @override
  State<Reveal> createState() => _RevealState();
}

class _RevealState extends State<Reveal> with SingleTickerProviderStateMixin {
  late final int _delay = math.min(widget.order, 5) * 35;
  late final int _totalMs = 340 + _delay;
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: _totalMs),
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.value = 1;
    } else {
      _controller.forward();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return widget.child;
    return AnimatedBuilder(
      animation: _controller,
      child: widget.child,
      builder: (context, child) {
        final progress = Curves.easeOutCubic.transform(
          ((_controller.value * _totalMs - _delay) / 340).clamp(0.0, 1.0),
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
