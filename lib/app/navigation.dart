import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import '../core/module_visibility.dart';
import '../core/session.dart';
import '../data/repository.dart';
import '../shared/app_scaffold.dart';
import 'theme.dart';
import '../i18n/app_strings.dart';

/// Root navigator key shared by GoRouter and full-screen wizards/sheets so
/// routes and bottom sheets never mount beneath the tab shell bottom nav.
final GlobalKey<NavigatorState> rootNavigatorKey = GlobalKey<NavigatorState>(
  debugLabel: 'rootNavigator',
);

/// Central reference-counted visibility flag for hiding the workspace bottom
/// navigation bar during full-screen wizards and forms.
class BottomNavVisibilityController extends ChangeNotifier {
  int _locks = 0;

  bool get hidden => _locks > 0;

  VoidCallback acquire() {
    _locks++;
    _notifySafe();
    var released = false;
    return () {
      if (released) return;
      released = true;
      if (_locks > 0) _locks--;
      _notifySafe();
    };
  }

  void reset() {
    if (_locks == 0) return;
    _locks = 0;
    _notifySafe();
  }

  void _notifySafe() {
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) => notifyListeners());
    } else {
      notifyListeners();
    }
  }
}

final BottomNavVisibilityController bottomNavVisibility =
    BottomNavVisibilityController();

const double dockedNavHeight = 72.0;

double dockedNavClearance(BuildContext context) =>
    dockedNavHeight + 16 + MediaQuery.viewPaddingOf(context).bottom;

int workspaceTabIndex(String? section) => switch (section) {
  null || '' || 'dashboard' => 0,
  'leads' => 1,
  'tasks' => 2,
  'invoices' => 3,
  _ => 4,
};

const workspaceTabs = [
  ('/', 'Home', Icons.home_outlined),
  ('/leads', 'Leads', Icons.people_outline),
  ('/tasks', 'Tasks', Icons.task_alt),
  ('/invoices', 'Invoices', Icons.receipt_long_outlined),
  ('/more', 'More', Icons.grid_view_rounded),
];

typedef BottomNavEntry = ({
  String key,
  String route,
  String label,
  IconData icon,
});

String _shellRouteForModule(String moduleKey) {
  final key = ModuleVisibility.canonicalKey(moduleKey);
  if (key == 'home') return '/';
  if (key == 'leads' || key == 'tasks' || key == 'invoices' || key == 'more') {
    return '/$key';
  }
  final target = ModuleVisibility.routeForModule(key);
  if (target.startsWith('/more/') || target == '/more') return target;
  if (target.startsWith('/ext/')) return '/more$target';
  return '/more/$key';
}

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
      final data = await CrmRepository(widget.session)
          .watch(
            'flutter/v1/dashboard',
            query: {'section': 'agenda'},
            background: true,
          )
          .last;
      if (mounted && data is Map && data['task_attention_count'] is int) {
        widget.session.updateTaskAttention(data['task_attention_count'] as int);
      }
    } catch (_) {
      // The dashboard can retry its agenda independently.
    }
  }

  @override
  Widget build(BuildContext context) {
    final location = GoRouterState.of(context).uri.path;
    final atTabRoot = const {
      '/',
      '/leads',
      '/tasks',
      '/invoices',
      '/more',
    }.contains(location);
    Future<bool> handleSystemBack() async {
      if (Navigator.of(context, rootNavigator: true).canPop()) {
        return false;
      }
      final router = GoRouter.of(context);
      if (router.canPop()) {
        return false;
      }
      final currentPath = GoRouterState.of(context).uri.path;
      final onRoot = const {
        '/',
        '/leads',
        '/tasks',
        '/invoices',
        '/more',
      }.contains(currentPath);
      if (!onRoot) {
        if (currentPath.startsWith('/more/')) {
          router.go(
            widget.session.moduleVisibility.isVisible('more') ? '/more' : '/',
          );
          return true;
        }
        return false;
      }
      if (widget.shell.currentIndex != 0) {
        widget.shell.goBranch(0, initialLocation: true);
        return true;
      }
      unawaited(
        confirmExitApp(context).then((exit) async {
          if (exit == true) {
            await SystemNavigator.pop();
          }
        }),
      );
      return true;
    }

    return BackButtonListener(
      onBackButtonPressed: handleSystemBack,
      child: PopScope<Object?>(
        canPop: !atTabRoot,
        onPopInvokedWithResult: (didPop, _) async {
          if (didPop || !atTabRoot) return;
          if (widget.shell.currentIndex != 0) {
            widget.shell.goBranch(0, initialLocation: true);
            return;
          }
          final exit = await confirmExitApp(context);
          if (exit == true) {
            await SystemNavigator.pop();
          }
        },
        child: ListenableBuilder(
          listenable: bottomNavVisibility,
          builder: (context, _) {
            final hideNav =
                bottomNavVisibility.hidden ||
                MediaQuery.viewInsetsOf(context).bottom > 0;
            return Stack(
              fit: StackFit.expand,
              children: [
                widget.shell,
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: Offstage(
                    offstage: hideNav,
                    child: IgnorePointer(
                      ignoring: hideNav,
                      child: AnimatedSlide(
                        duration: MediaQuery.disableAnimationsOf(context)
                            ? Duration.zero
                            : const Duration(milliseconds: 140),
                        curve: Curves.easeOutCubic,
                        offset: hideNav ? const Offset(0, 1) : Offset.zero,
                        child: AnimatedOpacity(
                          duration: MediaQuery.disableAnimationsOf(context)
                              ? Duration.zero
                              : const Duration(milliseconds: 140),
                          opacity: hideNav ? 0 : 1,
                          child: ListenableBuilder(
                            listenable: widget.session,
                            builder: (context, _) {
                              final visibility =
                                  widget.session.moduleVisibility;
                              final dynamicTabs = <BottomNavEntry>[
                                (
                                  key: 'home',
                                  route: '/',
                                  label: tr('Home'),
                                  icon: Icons.home_outlined,
                                ),
                                for (final item
                                    in visibility.bottomBarModules())
                                  (
                                    key: item.key,
                                    route: _shellRouteForModule(item.key),
                                    label: trLabel(item.label),
                                    icon: ModuleVisibility.iconForName(
                                      item.icon,
                                      item.key,
                                    ),
                                  ),
                                if (visibility.isVisible(
                                  'more',
                                  ModuleSection.bottomBar,
                                ))
                                  (
                                    key: 'more',
                                    route: '/more',
                                    label: tr('More'),
                                    icon: Icons.grid_view_rounded,
                                  ),
                              ];
                              final currentUri = GoRouterState.of(context).uri;
                              final activeModuleKey =
                                  switch (widget.shell.currentIndex) {
                                    0 => 'home',
                                    1 => 'leads',
                                    2 => 'tasks',
                                    3 => 'invoices',
                                    _ =>
                                      ModuleVisibility.moduleKeyForLocation(
                                            currentUri,
                                          ) ??
                                          'more',
                                  };
                              var selectedIdx = dynamicTabs.indexWhere(
                                (t) => t.key == activeModuleKey,
                              );
                              if (selectedIdx < 0) {
                                final more = dynamicTabs.indexWhere(
                                  (tab) => tab.key == 'more',
                                );
                                selectedIdx = more < 0 ? 0 : more;
                              }
                              return DockedWorkspaceNav(
                                selected: selectedIdx,
                                taskCount: widget.session.taskAttention,
                                tabs: dynamicTabs,
                                onTap: (index) {
                                  final tapped = dynamicTabs[index];
                                  switch (tapped.route) {
                                    case '/':
                                      widget.shell.goBranch(
                                        0,
                                        initialLocation:
                                            widget.shell.currentIndex == 0,
                                      );
                                    case '/leads':
                                      widget.shell.goBranch(
                                        1,
                                        initialLocation:
                                            widget.shell.currentIndex == 1,
                                      );
                                    case '/tasks':
                                      widget.shell.goBranch(
                                        2,
                                        initialLocation:
                                            widget.shell.currentIndex == 2,
                                      );
                                    case '/invoices':
                                      widget.shell.goBranch(
                                        3,
                                        initialLocation:
                                            widget.shell.currentIndex == 3,
                                      );
                                    case '/more':
                                      widget.shell.goBranch(
                                        4,
                                        initialLocation: true,
                                      );
                                    default:
                                      GoRouter.of(context).go(tapped.route);
                                  }
                                },
                              );
                            },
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

typedef FloatingWorkspaceNav = DockedWorkspaceNav;

class DockedWorkspaceNav extends StatelessWidget {
  const DockedWorkspaceNav({
    required this.selected,
    required this.taskCount,
    required this.onTap,
    this.tabs,
    super.key,
  });
  final int selected, taskCount;
  final ValueChanged<int> onTap;
  final List<BottomNavEntry>? tabs;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.viewInsetsOf(context).bottom > 0) {
      return const SizedBox.shrink();
    }
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final palette = theme.extension<AppColors>()!;
    final reduced = MediaQuery.disableAnimationsOf(context);
    final bottomInset = MediaQuery.viewPaddingOf(context).bottom;
    const radius = Radius.circular(24);
    const barShape = BorderRadius.vertical(top: radius);

    return DecoratedBox(
      decoration: BoxDecoration(
        color: palette.dock,
        borderRadius: barShape,
        boxShadow: [
          BoxShadow(
            color: Color.fromRGBO(
              0,
              0,
              0,
              colors.brightness == Brightness.dark ? .18 : .06,
            ),
            blurRadius: 24,
            offset: const Offset(0, -8),
          ),
        ],
      ),
      child: Material(
        type: MaterialType.transparency,
        borderRadius: barShape,
        clipBehavior: Clip.antiAlias,
        child: CustomPaint(
          foregroundPainter: _DockTopBorderPainter(palette.dockBorder),
          child: Semantics(
            container: true,
            label: tr('Main navigation'),
            child: Padding(
              padding: EdgeInsets.fromLTRB(8, 8, 8, 8 + bottomInset),
              child: Row(
                children: [
                  for (final (index, tab)
                      in (tabs ??
                              [
                                for (final t in workspaceTabs)
                                  (
                                    key: t.$1 == '/'
                                        ? 'home'
                                        : t.$1.substring(1),
                                    route: t.$1,
                                    label: tr(t.$2),
                                    icon: t.$3,
                                  ),
                              ])
                          .indexed)
                    Expanded(
                      child: _DockedTabItem(
                        label: trLabel(tab.label),
                        icon: tab.icon,
                        selected: index == selected,
                        badgeCount: tab.key == 'tasks' ? taskCount : 0,
                        reducedMotion: reduced,
                        colors: colors,
                        palette: palette,
                        onTap: () {
                          HapticFeedback.selectionClick();
                          onTap(index);
                        },
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DockedTabItem extends StatelessWidget {
  const _DockedTabItem({
    required this.label,
    required this.icon,
    required this.selected,
    required this.badgeCount,
    required this.reducedMotion,
    required this.colors,
    required this.palette,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected, reducedMotion;
  final int badgeCount;
  final ColorScheme colors;
  final AppColors palette;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final springDuration = reducedMotion
        ? Duration.zero
        : const Duration(milliseconds: 450);
    final fadeDuration = reducedMotion
        ? Duration.zero
        : const Duration(milliseconds: 250);
    const springCurve = Cubic(.34, 1.3, .5, 1);

    return Semantics(
      button: true,
      selected: selected,
      label: badgeCount > 0
          ? tr('{0}, {1} due or overdue', [label, badgeCount])
          : label,
      onTap: onTap,
      child: ExcludeSemantics(
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 56),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              spacing: 4,
              children: [
                PressScale(
                  scale: .92,
                  child: SizedBox(
                    width: 60,
                    height: 32,
                    child: Stack(
                      clipBehavior: Clip.none,
                      alignment: Alignment.center,
                      children: [
                        TweenAnimationBuilder<double>(
                          tween: Tween(
                            begin: selected ? 1.0 : .3,
                            end: selected ? 1.0 : .3,
                          ),
                          duration: springDuration,
                          curve: springCurve,
                          builder: (context, scaleX, child) =>
                              Transform.scale(scaleX: scaleX, child: child),
                          child: AnimatedOpacity(
                            duration: fadeDuration,
                            opacity: selected ? .22 : 0,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: colors.primary,
                                borderRadius: BorderRadius.circular(16),
                              ),
                              child: const SizedBox.expand(),
                            ),
                          ),
                        ),
                        Icon(
                          icon,
                          size: 24,
                          color: selected ? colors.primary : palette.navMuted,
                        ),
                        if (badgeCount > 0)
                          PositionedDirectional(
                            top: -3,
                            end: 8,
                            child: Container(
                              constraints: const BoxConstraints(
                                minWidth: 18,
                                minHeight: 18,
                              ),
                              alignment: Alignment.center,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 3,
                              ),
                              decoration: BoxDecoration(
                                color: palette.coral,
                                border: Border.all(
                                  color: palette.dock,
                                  width: 2,
                                ),
                                borderRadius: BorderRadius.circular(9),
                              ),
                              child: Text(
                                badgeCount > 9 ? '9+' : '$badgeCount',
                                style: TextStyle(
                                  color: palette.dark ? zoomInk : Colors.white,
                                  fontSize: 11,
                                  height: 1.0,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    height: 1.15,
                    fontWeight: FontWeight.w600,
                    color: selected ? colors.onSurface : palette.navMuted,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DockTopBorderPainter extends CustomPainter {
  const _DockTopBorderPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const r = 24.0;
    final path = Path()
      ..moveTo(0, r)
      ..arcToPoint(const Offset(r, 0), radius: const Radius.circular(r))
      ..lineTo(size.width - r, 0)
      ..arcToPoint(Offset(size.width, r), radius: const Radius.circular(r));
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..strokeWidth = 1
        ..style = PaintingStyle.stroke,
    );
  }

  @override
  bool shouldRepaint(_DockTopBorderPainter oldDelegate) =>
      oldDelegate.color != color;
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
  const EdgeBack({required this.child, this.parentRoute, super.key});
  final Widget child;
  final String? parentRoute;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      child,
      if (context.canPop() || parentRoute != null)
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
              if ((details.primaryVelocity ?? 0) * sign > 140) {
                unawaited(
                  AppScaffold.handleBack(context, parentRoute: parentRoute),
                );
              }
            },
          ),
        ),
    ],
  );
}
