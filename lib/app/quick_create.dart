import 'dart:async';

import 'package:flutter/material.dart';

import '../core/session.dart';
import '../data/repository.dart';
import '../shared/quick_create_controller.dart';
import '../shared/widgets.dart';
import 'form.dart';
import 'navigation.dart';
import '../i18n/app_strings.dart';

class QuickCreateSheet extends StatelessWidget {
  const QuickCreateSheet(this.repo, this.fields, this.label, {super.key});
  final GenericResourceRepository repo;
  final List<Json> fields;
  final String label;

  static Future<Object?> show(
    BuildContext context,
    GenericResourceRepository repo,
    List<Json> fields,
    String label, {
    NavigatorState? rootNavigatorOverride,
  }) async {
    final focused = FocusManager.instance.primaryFocus;
    final reduced = MediaQuery.disableAnimationsOf(context);
    final result = await QuickCreateController.instance.runSheet<Object?>(
      context: context,
      rootNavigatorOverride: rootNavigatorOverride,
      debugLabel: 'quick_create_${repo.name}',
      show: (nav) => showModalBottomSheet<Object?>(
        context: nav.context,
        useRootNavigator: true,
        isScrollControlled: true,
        useSafeArea: true,
        showDragHandle: true,
        barrierColor: Theme.of(
          context,
        ).colorScheme.scrim.withValues(alpha: .62),
        sheetAnimationStyle: reduced
            ? AnimationStyle.noAnimation
            : const AnimationStyle(
                duration: Duration(milliseconds: 550),
                reverseDuration: Duration(milliseconds: 350),
              ),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
        ),
        builder: (_) =>
            _QuickCreateContainer(child: QuickCreateSheet(repo, fields, label)),
      ),
    );
    if (focused?.context?.mounted == true) focused?.requestFocus();
    return result;
  }

  /// Opens immediately on the root navigator with a loading skeleton and an
  /// 8-second schema fetch timeout + Retry/Close recovery inside the sheet (`D`).
  static Future<Object?> showLoading(
    BuildContext context,
    GenericResourceRepository repo,
    String label, {
    Duration timeout = const Duration(seconds: 8),
    NavigatorState? rootNavigatorOverride,
  }) async {
    final focused = FocusManager.instance.primaryFocus;
    final reduced = MediaQuery.disableAnimationsOf(context);
    final result = await QuickCreateController.instance.runSheet<Object?>(
      context: context,
      rootNavigatorOverride:
          rootNavigatorOverride ?? rootNavigatorKey.currentState,
      debugLabel: 'quick_create_${repo.name}',
      show: (nav) => showModalBottomSheet<Object?>(
        context: nav.context,
        useRootNavigator: true,
        isScrollControlled: true,
        useSafeArea: true,
        showDragHandle: true,
        barrierColor: Theme.of(
          context,
        ).colorScheme.scrim.withValues(alpha: .62),
        sheetAnimationStyle: reduced
            ? AnimationStyle.noAnimation
            : const AnimationStyle(
                duration: Duration(milliseconds: 350),
                reverseDuration: Duration(milliseconds: 250),
              ),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
        ),
        builder: (_) => _QuickCreateContainer(
          child: _LoadingQuickCreateBody(
            repo: repo,
            label: label,
            timeout: timeout,
          ),
        ),
      ),
    );
    if (focused?.context?.mounted == true) focused?.requestFocus();
    return result;
  }

  @override
  Widget build(BuildContext context) =>
      RecordForm(repo, fields, null, resourceLabel: label, embedded: true);
}

class _QuickCreateContainer extends StatelessWidget {
  const _QuickCreateContainer({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final maxHeight = MediaQuery.sizeOf(context).height * 0.9;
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
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

class _LoadingQuickCreateBody extends StatefulWidget {
  const _LoadingQuickCreateBody({
    required this.repo,
    required this.label,
    required this.timeout,
  });
  final GenericResourceRepository repo;
  final String label;
  final Duration timeout;

  @override
  State<_LoadingQuickCreateBody> createState() =>
      _LoadingQuickCreateBodyState();
}

class _LoadingQuickCreateBodyState extends State<_LoadingQuickCreateBody> {
  List<Json>? _fields;
  Object? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final loaded = await widget.repo.fields(false).timeout(widget.timeout);
      if (!mounted) return;
      setState(() {
        _fields = loaded;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_fields != null) {
      return RecordForm(
        widget.repo,
        _fields!,
        null,
        resourceLabel: widget.label,
        embedded: true,
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 8, 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  tr('New {0}', [trLabel(widget.label)]),
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              IconButton(
                tooltip: tr('Close'),
                icon: const Icon(Icons.close),
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
        ),
        if (_loading)
          const SizedBox(height: 320, child: SkeletonList())
        else
          Padding(
            padding: const EdgeInsets.all(16),
            child: StatePanel(
              tr('Couldn’t load form'),
              message: _error is TimeoutException
                  ? tr('Loading timed out after {0} seconds.', [
                      widget.timeout.inSeconds,
                    ])
                  : errorText(_error!),
              icon: Icons.warning_amber_outlined,
              action: _load,
            ),
          ),
      ],
    );
  }
}
