import 'package:flutter/material.dart';

import '../../core/extension_registry.dart';
import '../../core/session.dart';
import '../../shared/module_unavailable_screen.dart';
import 'social_scheduler_manifest.dart';
import 'social_scheduler_screen.dart';

void registerSocialSchedulerExtension() {
  AppExtensionRegistry.instance.register(
    AppExtension(
      id: 'social_scheduler',
      sectionOverrides: [
        ExtensionSectionOverride(
          section: 'social-scheduler',
          builder: (context, session) => _SocialSchedulerHost(session: session),
        ),
      ],
      menuEntries: [
        ExtensionMenuEntry(
          key: 'social-scheduler',
          label: 'Social Scheduler',
          icon: Icons.campaign_outlined,
          group: 'Other modules',
          visible: (session) => !session.customer && !session.offline,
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
  late final Future<SocialSchedulerManifest> _manifestFuture;

  @override
  void initState() {
    super.initState();
    _manifestFuture = _loadManifest();
  }

  Future<SocialSchedulerManifest> _loadManifest() async {
    try {
      final res = await widget.session.callBackground(
        'flutter-app/social-scheduler/manifest',
      );
      if (res is Map) {
        return SocialSchedulerManifest.fromJson(Map<String, dynamic>.from(res));
      }
    } catch (_) {}
    return const SocialSchedulerManifest(visible: false);
  }

  Future<String> _generateAi(String prompt, String tone) async {
    final res = await widget.session.call(
      'flutter-app/social-scheduler/ai/generate',
      method: 'POST',
      data: {'prompt': prompt, 'tone': tone},
    );
    if (res is Map && res['ok'] == true && res['content'] != null) {
      return res['content'].toString();
    }
    throw Exception('Could not generate AI content.');
  }

  Future<void> _submitPost({
    required String content,
    required bool publishNow,
    required DateTime? scheduledAt,
    required String timezone,
  }) async {
    final accountsRes = await widget.session.call(
      'flutter-app/social-scheduler/accounts',
    );
    final accountsList = accountsRes is Map && accountsRes['data'] is List
        ? accountsRes['data'] as List
        : const [];
    final accountIds = accountsList
        .whereType<Map>()
        .map((a) => int.tryParse(a['id']?.toString() ?? ''))
        .whereType<int>()
        .toList();

    if (accountIds.isEmpty) {
      throw Exception('Connect a social account in the web dashboard first.');
    }

    await widget.session.call(
      'flutter-app/social-scheduler/posts',
      method: 'POST',
      data: {
        'base_content': content,
        'status': publishNow ? 'publish_now' : 'scheduled',
        'timezone': timezone,
        if (scheduledAt != null)
          'scheduled_at': scheduledAt.toUtc().toIso8601String(),
        'account_ids': accountIds,
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<SocialSchedulerManifest>(
      future: _manifestFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        final manifest =
            snapshot.data ?? const SocialSchedulerManifest(visible: false);
        if (!manifest.visible) {
          return const ModuleUnavailableView();
        }
        return SocialSchedulerScreen(
          manifest: manifest,
          onGenerateAi: _generateAi,
          onSubmitPost: _submitPost,
        );
      },
    );
  }
}
