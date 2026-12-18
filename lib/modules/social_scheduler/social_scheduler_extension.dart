import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/extension_registry.dart';
import '../../core/session.dart';
import '../../shared/app_scaffold.dart';
import '../../shared/module_unavailable_screen.dart';
import '../../shared/widgets.dart';
import 'social_scheduler_controller.dart';
import 'social_scheduler_screen.dart';

void registerSocialSchedulerExtension({Session? session}) {
  if (session != null) {
    unawaited(SocialSchedulerController.instance.syncManifest(session));
  }

  AppExtensionRegistry.instance.register(
    AppExtension(
      id: 'social_scheduler',
      sectionOverrides: [
        ExtensionSectionOverride(
          section: 'social-scheduler',
          builder: (context, activeSession) =>
              _SocialSchedulerHost(session: activeSession),
        ),
      ],
      menuEntries: [
        ExtensionMenuEntry(
          key: 'social-scheduler',
          label: 'Social Scheduler',
          icon: Icons.campaign_outlined,
          group: 'Tools & Administration',
          visible: (activeSession) => SocialSchedulerController.instance
              .isMenuVisibleFor(activeSession),
        ),
      ],
    ),
  );
}

class _SocialSchedulerHost extends StatefulWidget {
  const _SocialSchedulerHost({required this.session});

  final Session session;

  @override
  State<_SocialSchedulerHost> createState() => _SocialSchedulerHostState();
}

class _SocialSchedulerHostState extends State<_SocialSchedulerHost> {
  final SocialSchedulerController _controller =
      SocialSchedulerController.instance;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onChanged);
    unawaited(_controller.syncManifest(widget.session));
  }

  @override
  void dispose() {
    _controller.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    if (!_controller.manifestLoaded || _controller.manifestLoading) {
      return const AppScaffold(
        title: 'Social Scheduler',
        parentRoute: '/more',
        body: Padding(
          padding: EdgeInsets.all(16),
          child: SkeletonList(shrinkWrap: true, count: 5),
        ),
      );
    }

    final manifest = _controller.manifest;
    if (!manifest.visible) {
      if (_controller.manifestError != null) {
        return AppScaffold(
          title: 'Social Scheduler',
          parentRoute: '/more',
          body: StatePanel(
            'Unable to load Social Scheduler',
            message: _controller.manifestError!,
            action: () => unawaited(
              _controller.syncManifest(widget.session, force: true),
            ),
          ),
        );
      }
      return const AppScaffold(
        title: 'Social Scheduler',
        parentRoute: '/more',
        body: ModuleUnavailableView(),
      );
    }

    return SocialSchedulerScreen(manifest: manifest, session: widget.session);
  }
}
