import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import '../core/session.dart';
import '../data/repository.dart';
import 'theme.dart';

const workspaceTabs = [
  ('/', 'Home', Icons.home_outlined),
  ('/leads', 'Leads', Icons.people_outline),
  ('/tasks', 'Tasks', Icons.task_alt),
  ('/invoices', 'Invoices', Icons.receipt_long_outlined),
  ('/more', 'More', Icons.grid_view_rounded),
];

class WorkspaceShell extends StatefulWidget {
  const WorkspaceShell({required this.session, required this.shell, super.key});
  final Session session;
  final StatefulNavigationShell shell;

  @override
  State<WorkspaceShell> createState() => _WorkspaceShellState();
}

class _WorkspaceShellState extends State<WorkspaceShell> {
  @override
  void initState() {
    super.initState();
    if (widget.shell.currentIndex != 0) loadAttention();
  }

  Future<void> loadAttention() async {
    try {
      final data = await CrmRepository(
        widget.session,
      ).watch('flutter/v1/dashboard', query: {'section': 'agenda'}).last;
      if (mounted && data is Map && data['task_attention_count'] is int) {
        widget.session.updateTaskAttention(data['task_attention_count'] as int);
      }
    } catch (_) {
      // The dashboard can retry its agenda independently.
    }
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        widget.shell,
        if (MediaQuery.viewInsetsOf(context).bottom == 0)
          Positioned(
            left: 12,
            right: 12,
            bottom: 14 + MediaQuery.viewPaddingOf(context).bottom,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: ListenableBuilder(
                  listenable: widget.session,
                  builder: (context, _) => FloatingWorkspaceNav(
                    selected: widget.shell.currentIndex,
                    taskCount: widget.session.taskAttention,
                    onTap: (index) => widget.shell.goBranch(index),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class FloatingWorkspaceNav extends StatelessWidget {
  const FloatingWorkspaceNav({
    required this.selected,
    required this.taskCount,
    required this.onTap,
    super.key,
  });
  final int selected, taskCount;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.viewInsetsOf(context).bottom > 0) {
      return const SizedBox.shrink();
    }
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final palette = theme.extension<AppColors>()!;
    final reduced = MediaQuery.disableAnimationsOf(context);
    final duration = reduced
        ? Duration.zero
        : const Duration(milliseconds: 500);
    const curve = Cubic(.34, 1.25, .5, 1);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border.all(color: colors.outline),
        borderRadius: BorderRadius.circular(30),
        boxShadow: [
          BoxShadow(
            color: colors.shadow.withValues(alpha: .20),
            blurRadius: 30,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: SizedBox(
        height: 68,
        child: LayoutBuilder(
          builder: (context, size) {
            final inactive = ((size.maxWidth - 104) / 4).clamp(48.0, 56.0);
            final active = size.maxWidth - 28 - 4 * inactive;
            double offset(int index) =>
                6 +
                index * (inactive + 4) +
                (index > selected ? active - inactive : 0);
            return Stack(
              children: [
                AnimatedPositionedDirectional(
                  key: const ValueKey('nav-pill'),
                  duration: duration,
                  curve: curve,
                  start: offset(selected),
                  top: 7,
                  width: active,
                  height: 54,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: colors.primary,
                      borderRadius: BorderRadius.circular(24),
                    ),
                  ),
                ),
                for (final (index, tab) in workspaceTabs.indexed)
                  AnimatedPositionedDirectional(
                    duration: duration,
                    curve: curve,
                    start: offset(index),
                    top: 7,
                    width: index == selected ? active : inactive,
                    height: 54,
                    child: Semantics(
                      button: true,
                      onTap: index == selected
                          ? null
                          : () {
                              HapticFeedback.selectionClick();
                              onTap(index);
                            },
                      selected: index == selected,
                      label: index == 2 && taskCount > 0
                          ? '${tab.$2}, $taskCount due or overdue'
                          : tab.$2,
                      child: ExcludeSemantics(
                        child: PressScale(
                          scale: .94,
                          child: Material(
                            color: colors.surface.withValues(alpha: 0),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(24),
                              onTap: () {
                                if (index == selected) return;
                                HapticFeedback.selectionClick();
                                onTap(index);
                              },
                              child: LayoutBuilder(
                                builder: (context, constraints) => Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Stack(
                                      clipBehavior: Clip.none,
                                      children: [
                                        Icon(
                                          tab.$3,
                                          size: 24,
                                          color: index == selected
                                              ? colors.onPrimary
                                              : colors.onSurfaceVariant,
                                        ),
                                        if (index == 2 && taskCount > 0)
                                          PositionedDirectional(
                                            top: -7,
                                            end: -9,
                                            child: Container(
                                              constraints: const BoxConstraints(
                                                minWidth: 18,
                                                minHeight: 18,
                                              ),
                                              alignment: Alignment.center,
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 2,
                                                  ),
                                              decoration: BoxDecoration(
                                                color: palette.coral,
                                                border: Border.all(
                                                  color: colors.surface,
                                                  width: 2,
                                                ),
                                                borderRadius:
                                                    BorderRadius.circular(99),
                                              ),
                                              child: Text(
                                                taskCount > 9
                                                    ? '9+'
                                                    : '$taskCount',
                                                style: TextStyle(
                                                  color: zoomInk,
                                                  fontSize: 10,
                                                  fontWeight: FontWeight.w700,
                                                ),
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                    AnimatedOpacity(
                                      duration: reduced
                                          ? Duration.zero
                                          : const Duration(milliseconds: 300),
                                      opacity: index == selected ? 1 : 0,
                                      child: SizedBox(
                                        width: index == selected
                                            ? (constraints.maxWidth - 28).clamp(
                                                0.0,
                                                90.0,
                                              )
                                            : 0,
                                        child: Padding(
                                          padding:
                                              const EdgeInsetsDirectional.only(
                                                start: 4,
                                              ),
                                          child: Text(
                                            tab.$2,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              color: colors.onPrimary,
                                              fontSize: 13,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class PressScale extends StatefulWidget {
  const PressScale({required this.child, this.scale = .96, super.key});
  final Widget child;
  final double scale;

  @override
  State<PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<PressScale> {
  bool down = false;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return widget.child;
    return Listener(
      onPointerDown: (_) => setState(() => down = true),
      onPointerUp: (_) => setState(() => down = false),
      onPointerCancel: (_) => setState(() => down = false),
      child: AnimatedScale(
        scale: down ? widget.scale : 1,
        duration: const Duration(milliseconds: 150),
        child: widget.child,
      ),
    );
  }
}

class TabVisibility extends InheritedWidget {
  const TabVisibility(this.revision, {required super.child, super.key});
  final int revision;

  static int of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<TabVisibility>()?.revision ??
      0;

  @override
  bool updateShouldNotify(TabVisibility oldWidget) =>
      oldWidget.revision != revision;
}

class FadeThroughTabs extends StatefulWidget {
  const FadeThroughTabs({
    required this.index,
    required this.children,
    super.key,
  });
  final int index;
  final List<Widget> children;

  @override
  State<FadeThroughTabs> createState() => _FadeThroughTabsState();
}

class _FadeThroughTabsState extends State<FadeThroughTabs>
    with SingleTickerProviderStateMixin {
  late final AnimationController transition = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 550),
    value: 1,
  );
  late final List<int> revisions = List.filled(widget.children.length, 0);
  int? previous;

  @override
  void didUpdateWidget(FadeThroughTabs oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.index == widget.index) return;
    previous = oldWidget.index;
    revisions[widget.index]++;
    if (MediaQuery.disableAnimationsOf(context)) {
      transition.value = 1;
    } else {
      transition.forward(from: 0);
    }
  }

  @override
  void dispose() {
    transition.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final direction = Directionality.of(context) == TextDirection.ltr ? 1 : -1;
    return Stack(
      fit: StackFit.expand,
      children: [
        for (final (index, child) in widget.children.indexed)
          AnimatedBuilder(
            animation: transition,
            child: TabVisibility(revisions[index], child: child),
            builder: (context, child) {
              final incoming = index == widget.index;
              final moving = !transition.isCompleted;
              final visible = incoming || moving && index == previous;
              final color = incoming
                  ? const Interval(
                      .22,
                      1,
                      curve: zoomTransition,
                    ).transform(transition.value)
                  : 1 -
                        const Interval(
                          0,
                          .75,
                          curve: zoomTransition,
                        ).transform(transition.value);
              final delta = previous != null && widget.index < previous!
                  ? -30.0
                  : 30.0;
              final travel = zoomTransition.transform(transition.value);
              return Offstage(
                offstage: !visible,
                child: TickerMode(
                  enabled: visible,
                  child: IgnorePointer(
                    ignoring: !incoming || moving,
                    child: ExcludeSemantics(
                      excluding: !incoming,
                      child: Opacity(
                        opacity: color,
                        child: Transform.translate(
                          offset: Offset(
                            direction *
                                delta *
                                (incoming ? 1 - travel : -travel),
                            0,
                          ),
                          child: child,
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
      ],
    );
  }
}

class SoftPushRoute extends CustomTransitionPage<void> {
  const SoftPushRoute({required super.child, super.key})
    : super(
        transitionDuration: const Duration(milliseconds: 550),
        reverseTransitionDuration: const Duration(milliseconds: 550),
        transitionsBuilder: _transition,
      );

  static Widget _transition(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    final incoming = animation.drive(CurveTween(curve: zoomTransition));
    final outgoing = secondaryAnimation.drive(
      CurveTween(curve: zoomTransition),
    );
    final lead = Directionality.of(context) == TextDirection.ltr ? 1.0 : -1.0;
    return SlideTransition(
      position: incoming.drive(Tween(begin: Offset(lead, 0), end: Offset.zero)),
      child: SlideTransition(
        position: outgoing.drive(
          Tween(begin: Offset.zero, end: Offset(-.05 * lead, 0)),
        ),
        child: ScaleTransition(
          scale: outgoing.drive(Tween(begin: 1.0, end: .93)),
          child: FadeTransition(
            opacity: outgoing.drive(Tween(begin: 1.0, end: .45)),
            child: child,
          ),
        ),
      ),
    );
  }
}

class EdgeBack extends StatelessWidget {
  const EdgeBack({required this.child, super.key});
  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      child,
      if (context.canPop())
        PositionedDirectional(
          start: 0,
          top: 78,
          bottom: 0,
          width: 20,
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onHorizontalDragEnd: (details) {
              final sign = Directionality.of(context) == TextDirection.ltr
                  ? 1
                  : -1;
              if ((details.primaryVelocity ?? 0) * sign > 140) context.pop();
            },
          ),
        ),
    ],
  );
}
