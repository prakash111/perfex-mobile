import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/session.dart';
import '../../shared/app_scaffold.dart';
import '../../shared/module_unavailable_screen.dart';
import '../../shared/surfaces.dart';
import '../../shared/widgets.dart';
import 'social_ai_controller.dart';
import 'social_post_wizard.dart';
import 'social_scheduler_controller.dart';
import 'social_scheduler_manifest.dart';

class SocialSchedulerScreen extends ConsumerStatefulWidget {
  final SocialSchedulerManifest manifest;
  final Session? session;
  final SocialAiFetcher? onGenerateAi;
  final SocialPostSubmitter? onSubmitPost;

  const SocialSchedulerScreen({
    super.key,
    required this.manifest,
    this.session,
    this.onGenerateAi,
    this.onSubmitPost,
  });

  @override
  ConsumerState<SocialSchedulerScreen> createState() =>
      _SocialSchedulerScreenState();
}

class _SocialSchedulerScreenState extends ConsumerState<SocialSchedulerScreen> {
  final SocialSchedulerController _controller =
      SocialSchedulerController.instance;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onChanged);
    final s = widget.session;
    if (s != null && widget.manifest.visible) {
      unawaited(_controller.loadAll(s));
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  SocialSchedulerManifest get _manifest {
    if (widget.session != null && _controller.manifestLoaded) {
      return _controller.manifest;
    }
    return widget.manifest;
  }

  Future<void> _openComposer([Map<String, dynamic>? existing]) async {
    final m = _manifest;
    if (!m.canCreate && existing == null) return;
    final ok = await openSocialPostWizard(
      context,
      manifest: m,
      accounts: _controller.accounts,
      onGenerateAi: widget.onGenerateAi ?? _defaultAiFetcher,
      onSubmitPost:
          widget.onSubmitPost ??
          ({
            required String content,
            required String title,
            required String status,
            required DateTime? scheduledAt,
            required String timezone,
            required List<int> accountIds,
            String? trackUrl,
          }) async {
            final s = widget.session;
            if (s == null) return;
            if (existing != null && existing['id'] != null) {
              await s.call(
                'flutter-app/social-scheduler/posts/${existing['id']}',
                method: 'PUT',
                data: {
                  'title': title,
                  'base_content': content,
                  'timezone': timezone,
                  if (scheduledAt != null)
                    'scheduled_at': scheduledAt.toUtc().toIso8601String(),
                },
              );
            } else {
              await s.call(
                'flutter-app/social-scheduler/posts',
                method: 'POST',
                data: {
                  'title': title,
                  'base_content': content,
                  'status': status,
                  'timezone': timezone,
                  if (scheduledAt != null)
                    'scheduled_at': scheduledAt.toUtc().toIso8601String(),
                  if (accountIds.isNotEmpty) 'account_ids': accountIds,
                  'track_url': ?trackUrl,
                },
              );
            }
          },
      initialPost: existing,
    );
    if (ok == true && mounted && widget.session != null) {
      unawaited(_controller.loadAll(widget.session!));
    }
  }

  Future<String> _defaultAiFetcher(
    String prompt,
    String tone, {
    String action = 'generate',
    String content = '',
    List<String> networks = const [],
    int? maxChars,
  }) async {
    final s = widget.session;
    if (s == null) return '[$tone] $prompt';
    final res = await s.call(
      'flutter-app/social-scheduler/ai/generate',
      method: 'POST',
      data: {
        'action': action,
        'prompt': prompt,
        'content': content,
        'tone': tone,
        if (networks.isNotEmpty) 'networks': networks,
        'max_chars': ?maxChars,
      },
    );
    if (res is Map && res['ok'] == true && res['content'] != null) {
      return res['content'].toString();
    }
    throw Exception('Could not generate AI content.');
  }

  @override
  Widget build(BuildContext context) {
    final m = _manifest;
    if (!m.visible) {
      return const AppScaffold(
        title: 'Social Scheduler',
        parentRoute: '/more',
        body: ModuleUnavailableView(),
      );
    }

    final tabs = <({String label, Widget body})>[
      (label: 'Agenda', body: _buildAgendaTab(context, m)),
      if (m.canApprove)
        (label: 'Approvals', body: _buildApprovalsTab(context, m)),
      if (m.canAnalytics)
        (label: 'Analytics', body: _buildAnalyticsTab(context)),
      (label: 'Accounts', body: _buildAccountsTab(context)),
    ];

    return DefaultTabController(
      length: tabs.length,
      child: AppScaffold(
        title: m.title,
        parentRoute: '/more',
        actions: [
          if (widget.session != null)
            IconButton(
              tooltip: 'Refresh',
              onPressed: () => _controller.loadAll(widget.session!),
              icon: const Icon(Icons.refresh),
            ),
          if (m.canCreate)
            IconButton(
              key: const Key('social_appbar_new_post'),
              tooltip: 'New Post',
              onPressed: () => _openComposer(),
              icon: const Icon(Icons.add),
            ),
        ],
        body: Column(
          children: [
            TabBar(
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              tabs: [for (final t in tabs) Tab(text: t.label)],
            ),
            Expanded(
              child: TabBarView(children: [for (final t in tabs) t.body]),
            ),
          ],
        ),
        floatingActionButton: m.canCreate
            ? FloatingActionButton.extended(
                key: const Key('social_fab_new_post'),
                onPressed: () => _openComposer(),
                icon: const Icon(Icons.add),
                label: const Text('New Post'),
              )
            : null,
      ),
    );
  }

  Widget _buildAgendaTab(BuildContext context, SocialSchedulerManifest m) {
    const filters = [
      ('all', 'All'),
      ('scheduled', 'Scheduled'),
      ('draft', 'Draft'),
      ('pending_approval', 'Pending Approval'),
      ('published', 'Published'),
      ('failed', 'Failed'),
    ];

    final posts = _controller.posts;
    final loading = _controller.postsLoading && posts.isEmpty;

    return RefreshIndicator(
      onRefresh: () async {
        if (widget.session != null) {
          await _controller.loadPosts(widget.session!);
        }
      },
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              spacing: 8,
              children: [
                for (final (key, label) in filters)
                  ChoiceChip(
                    label: Text(label),
                    selected: _controller.statusFilter == key,
                    onSelected: (_) {
                      if (widget.session != null) {
                        _controller.setStatusFilter(widget.session!, key);
                      }
                    },
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          if (loading)
            const SkeletonList(shrinkWrap: true, count: 4)
          else if (_controller.postsError != null)
            StatePanel(
              'Could not load posts',
              icon: Icons.cloud_off_outlined,
              message: _controller.postsError,
              label: 'Retry',
              action: widget.session == null
                  ? null
                  : () => _controller.loadPosts(widget.session!),
            )
          else if (posts.isEmpty)
            StatePanel(
              'No posts yet',
              icon: Icons.campaign_outlined,
              message: 'Create, schedule, or publish your first social post.',
              label: 'Create your first post',
              action: m.canCreate ? () => _openComposer() : null,
            )
          else
            for (final post in posts)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Surface(
                  padding: const EdgeInsets.all(12),
                  child: InkWell(
                    onTap: () => _openPostSheet(context, m, post),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 6,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                (post['title']?.toString().trim().isNotEmpty ==
                                        true)
                                    ? post['title'].toString()
                                    : 'Untitled Post',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            Pill((post['status'] ?? 'draft').toString()),
                          ],
                        ),
                        Text(
                          (post['base_content'] ?? '').toString(),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        if (post['scheduled_at'] != null)
                          Text(
                            '${post['scheduled_at']} (${m.timezone})',
                            style: Theme.of(context).textTheme.labelSmall,
                          ),
                      ],
                    ),
                  ),
                ),
              ),
        ],
      ),
    );
  }

  Future<void> _openPostSheet(
    BuildContext context,
    SocialSchedulerManifest m,
    Map<String, dynamic> post,
  ) async {
    final id = int.tryParse(post['id']?.toString() ?? '') ?? 0;
    final variants = (post['variants'] as List? ?? const [])
        .whereType<Map>()
        .map((v) => Map<String, dynamic>.from(v))
        .toList();

    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 10,
            children: [
              Text(
                (post['title']?.toString().trim().isNotEmpty == true)
                    ? post['title'].toString()
                    : 'Post Details',
                style: Theme.of(ctx).textTheme.titleMedium,
              ),
              Text((post['base_content'] ?? '').toString()),
              if (variants.isNotEmpty)
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final v in variants)
                      Pill('${v['provider']}: ${v['status']}'),
                  ],
                ),
              Row(
                children: [
                  if (m.canEdit)
                    OutlinedButton(
                      onPressed: () {
                        Navigator.of(ctx).pop();
                        unawaited(_openComposer(post));
                      },
                      child: const Text('Edit'),
                    ),
                  const SizedBox(width: 8),
                  if (m.canDelete && widget.session != null && id > 0)
                    TextButton(
                      onPressed: () async {
                        Navigator.of(ctx).pop();
                        await _controller.deletePost(widget.session!, id);
                      },
                      child: const Text('Delete'),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildApprovalsTab(BuildContext context, SocialSchedulerManifest m) {
    final items = _controller.approvals;
    if (_controller.approvalsLoading && items.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(16),
        child: SkeletonList(shrinkWrap: true, count: 4),
      );
    }
    if (items.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(16),
        child: StatePanel(
          'No posts waiting for approval',
          icon: Icons.verified_outlined,
          message: 'Posts submitted for review will appear here.',
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        for (final item in items)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Surface(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 8,
                children: [
                  Text(
                    (item['title']?.toString().trim().isNotEmpty == true)
                        ? item['title'].toString()
                        : 'Post #${item['id']}',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  Text((item['base_content'] ?? '').toString()),
                  if (item['scheduled_at'] != null)
                    Text(
                      '${item['scheduled_at']} (${m.timezone})',
                      style: Theme.of(context).textTheme.labelSmall,
                    ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    spacing: 8,
                    children: [
                      OutlinedButton(
                        onPressed: widget.session == null
                            ? null
                            : () => _controller.decideApproval(
                                widget.session!,
                                int.parse(item['id'].toString()),
                                'reject',
                              ),
                        child: const Text('Request Changes'),
                      ),
                      FilledButton(
                        onPressed: widget.session == null
                            ? null
                            : () => _controller.decideApproval(
                                widget.session!,
                                int.parse(item['id'].toString()),
                                'approve',
                              ),
                        child: const Text('Approve'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildAnalyticsTab(BuildContext context) {
    if (_controller.analyticsLoading && _controller.analyticsSummary.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(16),
        child: SkeletonList(shrinkWrap: true, count: 4),
      );
    }
    final summary = _controller.analyticsSummary;
    final platforms = _controller.analyticsPlatforms;
    final kpis = [
      ('Published', summary['published'] ?? 0),
      ('Scheduled', summary['scheduled'] ?? 0),
      ('Failed', summary['failed'] ?? 0),
      ('Impressions', summary['impressions'] ?? 0),
      ('Clicks', summary['short_link_clicks'] ?? 0),
    ];

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (final (label, value) in kpis)
              SizedBox(
                width: 156,
                child: Surface(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label,
                        style: Theme.of(context).textTheme.labelMedium,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        value.toString(),
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 16),
        if (platforms.isEmpty)
          const StatePanel(
            'No platform metrics yet',
            icon: Icons.bar_chart_outlined,
            message: 'Publish posts to start collecting performance metrics.',
          )
        else
          for (final p in platforms)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Surface(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        (p['provider'] ?? '').toString().toUpperCase(),
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                    Text('Published: ${p['published'] ?? 0}'),
                  ],
                ),
              ),
            ),
      ],
    );
  }

  Widget _buildAccountsTab(BuildContext context) {
    final accounts = _controller.accounts;
    if (_controller.accountsLoading && accounts.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(16),
        child: SkeletonList(shrinkWrap: true, count: 4),
      );
    }
    if (accounts.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(16),
        child: StatePanel(
          'No social accounts connected',
          icon: Icons.link_off_outlined,
          message:
              'Connect social accounts in Web Admin → Social Scheduler → Accounts.',
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        for (final acc in accounts)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Surface(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  const Icon(Icons.public),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${acc['name'] ?? acc['provider']} (${(acc['provider'] ?? '').toString().toUpperCase()})',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        if ((acc['handle'] ?? '').toString().isNotEmpty)
                          Text((acc['handle'] ?? '').toString()),
                      ],
                    ),
                  ),
                  Pill((acc['status'] ?? 'active').toString()),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
