import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../app/navigation.dart';
import 'formatters.dart';
import '../i18n/app_strings.dart';

/// Shared application scaffold used across tab roots, secondary screens,
/// extensions, and wizards so back navigation, AppBar title priority,
/// bottom-bar clearance, and system back behavior stay consistent everywhere.
class AppScaffold extends StatelessWidget {
  const AppScaffold({
    required this.title,
    required this.body,
    this.isTabRoot = false,
    this.parentRoute,
    this.onNavigateHome,
    this.onBackPressed,
    this.dirty = false,
    this.hideAppBar = false,
    this.inTab = false,
    this.hasInlineSearch = false,
    this.actions = const [],
    this.floatingActionButton,
    this.bottomNavigationBar,
    this.resizeToAvoidBottomInset = true,
    this.statusBarStyle,
    super.key,
  });

  final String title;
  final Widget body;

  /// True only for primary tab roots (Home, Leads, Tasks, Invoices, More).
  final bool isTabRoot;

  /// Fallback destination when [context.canPop()] is false on a non-root screen
  /// (deep link, notification, or restored state). Never exits unexpectedly.
  final String? parentRoute;

  /// Invoked when hardware/system back is pressed on a non-Home tab root.
  final VoidCallback? onNavigateHome;

  /// Custom handler for the leading back button (e.g., multi-step wizard back).
  final VoidCallback? onBackPressed;

  /// When true on a non-root screen, system/app-bar back prompts to discard.
  final bool dirty;
  final bool hideAppBar;
  final bool inTab;

  /// When true, signals that this screen renders an inline search field so
  /// callers omit redundant search icons in the AppBar.
  final bool hasInlineSearch;
  final List<Widget> actions;
  final Widget? floatingActionButton;
  final Widget? bottomNavigationBar;
  final bool resizeToAvoidBottomInset;
  final SystemUiOverlayStyle? statusBarStyle;

  bool _canNavigateBack(BuildContext context) {
    if (isTabRoot) return false;
    return Navigator.of(context).canPop() ||
        _safeGoRouterCanPop(context) ||
        parentRoute != null;
  }

  static bool _safeGoRouterCanPop(BuildContext context) {
    try {
      return GoRouter.maybeOf(context)?.canPop() ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> handleBack(
    BuildContext context, {
    String? parentRoute,
    bool dirty = false,
    VoidCallback? customBack,
  }) async {
    if (dirty) {
      final discard = await confirmDiscardChanges(context);
      if (discard != true || !context.mounted) return;
    }
    if (customBack != null) {
      customBack();
      return;
    }
    if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
      return;
    }
    final router = GoRouter.maybeOf(context);
    if (router != null && router.canPop()) {
      router.pop();
      return;
    }
    if (parentRoute != null && router != null) {
      router.go(parentRoute);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final showBack = _canNavigateBack(context);
    final navClearance =
        inTab &&
            !bottomNavVisibility.hidden &&
            MediaQuery.viewInsetsOf(context).bottom == 0
        ? dockedNavHeight + 16 + MediaQuery.viewPaddingOf(context).bottom
        : 0.0;

    // Keep the Padding wrapper permanently in the tree so opening or closing
    // the keyboard animates bottom clearance without unmounting `body`.
    final effectiveBody = AnimatedPadding(
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 140),
      curve: Curves.easeOutCubic,
      padding: EdgeInsets.only(bottom: navClearance),
      child: body,
    );

    final scaffold = Scaffold(
      resizeToAvoidBottomInset: resizeToAvoidBottomInset,
      appBar: hideAppBar
          ? null
          : AppBar(
              automaticallyImplyLeading: false,
              titleSpacing: showBack ? 2 : 16,
              leadingWidth: showBack ? 48 : null,
              leading: showBack
                  ? Semantics(
                      label: tr('Back'),
                      button: true,
                      child: SizedBox(
                        width: 48,
                        height: 48,
                        child: IconButton(
                          tooltip: tr('Back'),
                          icon: const Icon(Icons.arrow_back_rounded),
                          onPressed: () => unawaited(
                            handleBack(
                              context,
                              parentRoute: parentRoute,
                              dirty: dirty,
                              customBack: onBackPressed,
                            ),
                          ),
                        ),
                      ),
                    )
                  : null,
              title: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                softWrap: false,
                style: TextStyle(
                  fontFamily: theme.textTheme.titleLarge?.fontFamily,
                  fontSize: showBack ? 20 : 22,
                  fontWeight: FontWeight.w700,
                  color: colors.onSurface,
                ),
              ),
              actions: actions.isEmpty
                  ? null
                  : [...actions, const SizedBox(width: 8)],
              bottom: PreferredSize(
                preferredSize: const Size.fromHeight(1),
                child: Divider(
                  height: 1,
                  thickness: 0.6,
                  color: colors.outline.withValues(alpha: .5),
                ),
              ),
            ),
      body: effectiveBody,
      floatingActionButton: floatingActionButton,
      bottomNavigationBar: bottomNavigationBar,
    );

    var wrapped = isTabRoot
        ? PopScope<Object?>(
            canPop: false,
            onPopInvokedWithResult: (didPop, _) async {
              if (didPop) return;
              if (onNavigateHome != null) {
                onNavigateHome!();
                return;
              }
              final shouldExit = await confirmExitApp(context);
              if (shouldExit == true) {
                await SystemNavigator.pop();
              }
            },
            child: scaffold,
          )
        : (parentRoute != null || dirty)
        ? PopScope<Object?>(
            canPop: false,
            onPopInvokedWithResult: (didPop, _) {
              if (didPop) return;
              unawaited(
                handleBack(
                  context,
                  parentRoute: parentRoute,
                  dirty: dirty,
                  customBack: onBackPressed,
                ),
              );
            },
            child: scaffold,
          )
        : scaffold;

    if (Router.maybeOf(context) != null &&
        !isTabRoot &&
        (dirty || parentRoute != null)) {
      wrapped = BackButtonListener(
        onBackButtonPressed: () async {
          if (ModalRoute.of(context)?.isCurrent != true) return false;
          final navigator = Navigator.of(context);
          if (!dirty && (navigator.canPop() || _safeGoRouterCanPop(context))) {
            return false;
          }
          unawaited(
            handleBack(
              context,
              parentRoute: parentRoute,
              dirty: dirty,
              customBack: onBackPressed,
            ),
          );
          return true;
        },
        child: wrapped,
      );
    }

    if (statusBarStyle != null) {
      return AnnotatedRegion<SystemUiOverlayStyle>(
        value: statusBarStyle!,
        child: wrapped,
      );
    }
    return wrapped;
  }
}

/// Shows a themed modal bottom sheet that always renders above the docked bottom
/// navigation bar (`useRootNavigator: true`, top radius 30, safe-area inset).
Future<T?> showAppSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool isScrollControlled = true,
  bool isDismissible = true,
  bool enableDrag = true,
  bool allowOverlap = false,
}) {
  final theme = Theme.of(context);
  final borderColor = theme.colorScheme.outline;
  return showModalBottomSheet<T>(
    context: context,
    useRootNavigator: true,
    useSafeArea: true,
    isScrollControlled: isScrollControlled,
    isDismissible: isDismissible,
    enableDrag: enableDrag,
    backgroundColor: theme.colorScheme.surface,
    shape: RoundedRectangleBorder(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(30)),
      side: BorderSide(color: borderColor.withValues(alpha: .6)),
    ),
    builder: (ctx) => builder(ctx),
  );
}

/// Consistent modal bottom sheet frame with drag handle, header, scrollable
/// content, and pinned footer above system navigation insets.
class AppSheetFrame extends StatelessWidget {
  const AppSheetFrame({
    required this.title,
    required this.child,
    this.icon,
    this.subtitle,
    this.footer,
    this.padding = const EdgeInsets.fromLTRB(16, 6, 16, 16),
    super.key,
  });

  final String title;
  final String? subtitle;
  final IconData? icon;
  final Widget child;
  final Widget? footer;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final handleColor = theme.colorScheme.outline;
    final screenHeight = MediaQuery.sizeOf(context).height;
    final maxHeight = screenHeight * 0.9;
    final keyboardBottom = MediaQuery.viewInsetsOf(context).bottom;
    final reduced = MediaQuery.disableAnimationsOf(context);
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: Padding(
          padding: EdgeInsets.only(bottom: keyboardBottom),
          child: MediaQuery.removeViewInsets(
            context: context,
            removeBottom: true,
            child: AnimatedSize(
              duration: reduced
                  ? Duration.zero
                  : const Duration(milliseconds: 180),
              curve: Curves.easeOutCubic,
              alignment: Alignment.topCenter,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(height: 10),
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: handleColor,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 10, 8, 8),
                    child: Row(
                      spacing: 8,
                      children: [
                        if (icon != null)
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: theme.colorScheme.primaryContainer,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Icon(
                              icon,
                              size: 20,
                              color: theme.colorScheme.onPrimaryContainer,
                            ),
                          ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              if (subtitle != null && subtitle!.isNotEmpty)
                                Text(
                                  subtitle!,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        SizedBox(
                          width: 44,
                          height: 44,
                          child: IconButton(
                            tooltip: tr('Close'),
                            icon: const Icon(Icons.close_rounded),
                            onPressed: () => Navigator.of(context).pop(),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Divider(
                    height: 1,
                    color: theme.colorScheme.outline.withValues(alpha: .55),
                  ),
                  Flexible(
                    child: SingleChildScrollView(
                      padding: padding,
                      child: child,
                    ),
                  ),
                  if (footer != null) ...[
                    Divider(
                      height: 1,
                      color: theme.colorScheme.outline.withValues(alpha: .55),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                      child: footer!,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Shows a themed confirmation dialog matching app surface/border tokens.
Future<bool?> showAppConfirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  String confirmLabel = 'Confirm',
  String cancelLabel = 'Cancel',
  bool destructive = false,
}) {
  final theme = Theme.of(context);
  return showDialog<bool>(
    context: context,
    useRootNavigator: true,
    builder: (ctx) => AlertDialog(
      backgroundColor: theme.colorScheme.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: BorderSide(color: theme.colorScheme.outline),
      ),
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: Text(cancelLabel),
        ),
        FilledButton(
          style: destructive
              ? FilledButton.styleFrom(
                  backgroundColor: theme.colorScheme.error,
                  foregroundColor: theme.colorScheme.onError,
                )
              : null,
          onPressed: () => Navigator.of(ctx).pop(true),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
}

Future<bool?> confirmDiscardChanges(BuildContext context) =>
    showAppConfirmDialog(
      context,
      title: tr('Discard changes?'),
      message: tr('You have unsaved changes on this form.'),
      confirmLabel: tr('Discard'),
      cancelLabel: tr('Keep editing'),
      destructive: true,
    );

Future<bool?> confirmExitApp(BuildContext context) => showAppConfirmDialog(
  context,
  title: tr('Exit app?'),
  message: tr('Do you want to close ZoomCRM?'),
  confirmLabel: tr('Exit'),
  cancelLabel: tr('Stay'),
);

/// Formats numeric currency values with currency symbol and 2 decimal places
/// (e.g., `₹475.00`, `$125.00`), falling back cleanly when currency is empty.
String formatCurrencyAmount(Object? raw, String? currency, {String? symbol}) =>
    MoneyFormatter.format(raw, currency: currency, symbol: symbol);
