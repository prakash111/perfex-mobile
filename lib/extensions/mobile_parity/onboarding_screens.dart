import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme.dart';
import '../../core/session.dart';
import '../../shared/surfaces.dart';
import '../../shared/widgets.dart';
import 'mobile_parity_client.dart';

class OnboardingDashboardCard extends StatefulWidget {
  const OnboardingDashboardCard({required this.session, super.key});

  final Session session;

  @override
  State<OnboardingDashboardCard> createState() =>
      _OnboardingDashboardCardState();
}

class _OnboardingDashboardCardState extends State<OnboardingDashboardCard> {
  Json? _data;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final res = await MobileParityClient(widget.session).getOnboarding();
      if (mounted) setState(() => _data = res);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final d = _data;
    if (d == null || d['completed'] == true) {
      return const SizedBox.shrink();
    }
    final percent = (d['percent'] as num?)?.toInt() ?? 0;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () => context.push('/ext/parity/onboarding'),
        child: Surface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 8,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.rocket_launch_outlined,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Workspace Setup ($percent%)',
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  Pill(
                    '${d['completed_count']}/${d['total_count']}',
                    color: zoomViolet,
                  ),
                ],
              ),
              LinearProgressIndicator(value: percent / 100),
              Text(
                'Finish configuring company info, billing, mail, and team.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class OnboardingChecklistScreen extends StatefulWidget {
  const OnboardingChecklistScreen({required this.session, super.key});

  final Session session;

  @override
  State<OnboardingChecklistScreen> createState() =>
      _OnboardingChecklistScreenState();
}

class _OnboardingChecklistScreenState extends State<OnboardingChecklistScreen> {
  Json? _data;
  bool _loading = true;
  String? _error;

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
      final res = await MobileParityClient(widget.session).getOnboarding();
      if (mounted) {
        setState(() {
          _data = res;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = errorText(e);
        });
      }
    }
  }

  Future<void> _openStepSheet(Json step) async {
    final fields = [
      for (final f in (step['fields'] as List? ?? const []))
        if (f is Map) Map<String, dynamic>.from(f),
    ];
    final values = <String, dynamic>{
      for (final f in fields)
        if (f['name'] != null && f['default'] != null)
          f['name'].toString(): f['default'],
    };

    final completed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(
          16,
          12,
          16,
          16 + MediaQuery.viewInsetsOf(ctx).bottom,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 10,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      step['title']?.toString() ?? '',
                      style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(ctx).pop(),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              if ((step['description'] ?? '').toString().isNotEmpty)
                Text(step['description'].toString()),
              for (final f in fields)
                if (f['type'] == 'info')
                  Surface(child: Text(f['message']?.toString() ?? ''))
                else
                  TextFormField(
                    initialValue: values[f['name']]?.toString() ?? '',
                    decoration: InputDecoration(
                      labelText: f['required'] == true
                          ? '${f['label']} *'
                          : f['label']?.toString(),
                      helperText: f['help']?.toString(),
                    ),
                    onChanged: (v) => values[f['name'].toString()] = v,
                  ),
              const SizedBox(height: 6),
              Row(
                spacing: 8,
                children: [
                  if (step['skippable'] == true)
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () async {
                          final updated = await MobileParityClient(
                            widget.session,
                          ).skipOnboardingStep(step['key'].toString());
                          if (ctx.mounted) {
                            setState(() => _data = updated);
                            Navigator.of(ctx).pop(true);
                          }
                        },
                        child: const Text('Skip'),
                      ),
                    ),
                  Expanded(
                    flex: 2,
                    child: GradientButton('Save & Complete', () async {
                      try {
                        final updated = await MobileParityClient(widget.session)
                            .completeOnboardingStep(
                              step['key'].toString(),
                              values,
                            );
                        if (ctx.mounted) {
                          setState(() => _data = updated);
                          Navigator.of(ctx).pop(true);
                        }
                      } catch (e) {
                        if (ctx.mounted) {
                          ScaffoldMessenger.of(
                            ctx,
                          ).showSnackBar(SnackBar(content: Text(errorText(e))));
                        }
                      }
                    }),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (completed == true && mounted) {
      unawaited(MobileParityState.instance.sync(widget.session, refresh: true));
    }
  }

  @override
  Widget build(BuildContext context) {
    final steps = [
      for (final s in (_data?['steps'] as List? ?? const []))
        if (s is Map) Map<String, dynamic>.from(s),
    ];
    final percent = (_data?['percent'] as num?)?.toInt() ?? 0;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Workspace Onboarding'),
        actions: [
          if (_data?['completed'] == true)
            TextButton(
              onPressed: () async {
                final updated = await MobileParityClient(
                  widget.session,
                ).resetOnboarding();
                if (mounted) setState(() => _data = updated);
              },
              child: const Text('Reset'),
            )
          else if (_data != null)
            TextButton(
              onPressed: () async {
                final updated = await MobileParityClient(
                  widget.session,
                ).finishOnboarding();
                if (mounted) setState(() => _data = updated);
              },
              child: const Text('Finish'),
            ),
        ],
      ),
      body: _loading
          ? const SkeletonList()
          : _error != null
          ? StatePanel(
              'Unable to load onboarding',
              message: _error,
              action: _load,
            )
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Surface(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 8,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            _data?['completed'] == true
                                ? 'Onboarding Completed'
                                : 'Setup Progress',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          Pill('$percent%', color: zoomTeal),
                        ],
                      ),
                      LinearProgressIndicator(value: percent / 100),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                for (final s in steps)
                  RecordTile(
                    title: s['title']?.toString() ?? '',
                    subtitle: s['description']?.toString() ?? '',
                    trailing: Pill(
                      s['status']?.toString() ?? 'pending',
                      color: s['status'] == 'completed'
                          ? zoomTeal
                          : s['status'] == 'skipped'
                          ? zoomAmber
                          : zoomMuted,
                    ),
                    onTap: () => _openStepSheet(s),
                  ),
              ],
            ),
    );
  }
}
