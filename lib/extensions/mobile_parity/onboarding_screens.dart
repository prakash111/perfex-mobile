import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/navigation.dart';
import '../../app/theme.dart';
import '../../core/session.dart';
import '../../shared/app_scaffold.dart';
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
  VoidCallback? _releaseBottomNav;
  final Map<String, Map<String, dynamic>> _stepDrafts = {};

  @override
  void initState() {
    super.initState();
    _releaseBottomNav = bottomNavVisibility.acquire();
    unawaited(_load());
  }

  @override
  void dispose() {
    _releaseBottomNav?.call();
    super.dispose();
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

  Future<void> _openStepFlow(int initialIndex) async {
    final steps = _steps();
    if (steps.isEmpty) return;
    final nav =
        rootNavigatorKey.currentState ??
        Navigator.of(context, rootNavigator: true);
    final updated = await nav.push<Json>(
      MaterialPageRoute<Json>(
        settings: RouteSettings(
          name: '/wizard/onboarding/${steps[initialIndex]['key']}',
        ),
        builder: (_) => OnboardingStepWizardScreen(
          session: widget.session,
          initialData: _data!,
          initialIndex: initialIndex,
          draftValuesByStep: _stepDrafts,
        ),
      ),
    );
    if (updated != null && mounted) {
      setState(() => _data = updated);
      unawaited(MobileParityState.instance.sync(widget.session, refresh: true));
    }
  }

  List<Json> _steps() => [
    for (final s in (_data?['steps'] as List? ?? const []))
      if (s is Map) Map<String, dynamic>.from(s),
  ];

  @override
  Widget build(BuildContext context) {
    final steps = _steps();
    final percent = (_data?['percent'] as num?)?.toInt() ?? 0;
    final nextPendingIdx = steps.indexWhere(
      (s) => s['status'] != 'completed' && s['status'] != 'skipped',
    );
    final startIdx = nextPendingIdx >= 0 ? nextPendingIdx : 0;

    return AppScaffold(
      title: 'Workspace Onboarding',
      parentRoute: '/more',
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
      body: _loading
          ? const SkeletonList()
          : _error != null
          ? StatePanel(
              'Unable to load onboarding',
              message: _error,
              action: _load,
            )
          : Column(
              children: [
                Expanded(
                  child: ListView(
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
                                  style: Theme.of(
                                    context,
                                  ).textTheme.titleMedium,
                                ),
                                Pill('$percent%', color: zoomTeal),
                              ],
                            ),
                            LinearProgressIndicator(value: percent / 100),
                            if (_data?['completed_count'] != null &&
                                _data?['total_count'] != null)
                              Text(
                                '${_data!['completed_count']} of ${_data!['total_count']} steps complete',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      for (final (idx, s) in steps.indexed)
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
                          onTap: () => unawaited(_openStepFlow(idx)),
                        ),
                    ],
                  ),
                ),
                if (steps.isNotEmpty)
                  SafeArea(
                    top: false,
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.surface,
                        border: Border(
                          top: BorderSide(
                            color: Theme.of(
                              context,
                            ).colorScheme.outline.withValues(alpha: .45),
                          ),
                        ),
                      ),
                      child: GradientButton(
                        _data?['completed'] == true
                            ? 'Review steps'
                            : 'Continue setup',
                        () => unawaited(_openStepFlow(startIdx)),
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}

/// Full-screen root-navigator onboarding step flow with a persistent sticky
/// footer on every step (above the keyboard, never hidden by the bottom nav).
class OnboardingStepWizardScreen extends StatefulWidget {
  const OnboardingStepWizardScreen({
    required this.session,
    required this.initialData,
    required this.initialIndex,
    required this.draftValuesByStep,
    super.key,
  });

  final Session session;
  final Json initialData;
  final int initialIndex;
  final Map<String, Map<String, dynamic>> draftValuesByStep;

  @override
  State<OnboardingStepWizardScreen> createState() =>
      _OnboardingStepWizardScreenState();
}

class _OnboardingStepWizardScreenState
    extends State<OnboardingStepWizardScreen> {
  late Json _data = Json.from(widget.initialData);
  late int _index = widget.initialIndex;
  final Map<String, String> _fieldErrors = {};
  final Map<String, TextEditingController> _controllers = {};
  bool _saving = false;
  String? _submitError;
  VoidCallback? _releaseBottomNav;

  List<Json> get _steps => [
    for (final s in (_data['steps'] as List? ?? const []))
      if (s is Map) Map<String, dynamic>.from(s),
  ];

  Json get _currentStep => _steps[_index];

  List<Json> _fieldsFor(Json step) => [
    for (final f in (step['fields'] as List? ?? const []))
      if (f is Map) Map<String, dynamic>.from(f),
  ];

  Map<String, dynamic> _valuesFor(Json step) {
    final key = step['key'].toString();
    return widget.draftValuesByStep.putIfAbsent(key, () {
      final map = <String, dynamic>{};
      for (final f in _fieldsFor(step)) {
        if (f['name'] != null && f['default'] != null) {
          map[f['name'].toString()] = f['default'];
        }
      }
      return map;
    });
  }

  TextEditingController _controllerFor(String stepKey, Json field) {
    final name = field['name'].toString();
    final cacheKey = '$stepKey::$name';
    return _controllers.putIfAbsent(cacheKey, () {
      final values = _valuesFor(_currentStep);
      return TextEditingController(text: values[name]?.toString() ?? '');
    });
  }

  @override
  void initState() {
    super.initState();
    _releaseBottomNav = bottomNavVisibility.acquire();
  }

  @override
  void dispose() {
    _releaseBottomNav?.call();
    for (final c in _controllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  List<Json> get _editableFields =>
      _fieldsFor(_currentStep).where((f) => f['type'] != 'info').toList();

  String? get _missingRequiredReason {
    final values = _valuesFor(_currentStep);
    final missing = <String>[];
    for (final f in _editableFields) {
      if (f['required'] == true) {
        final name = f['name']?.toString() ?? '';
        final val = values[name]?.toString().trim() ?? '';
        if (val.isEmpty) {
          missing.add(f['label']?.toString() ?? name);
        }
      }
    }
    if (missing.isEmpty) return null;
    return 'Required: ${missing.join(', ')}';
  }

  String _primaryLabel() {
    final isLast = _index >= _steps.length - 1;
    if (isLast) return 'Save and complete';
    if (_editableFields.isEmpty) return 'Continue';
    return 'Save and continue';
  }

  Future<void> _submitCurrent({bool skip = false}) async {
    final step = _currentStep;
    final stepKey = step['key'].toString();
    final isLast = _index >= _steps.length - 1;
    final client = MobileParityClient(widget.session);

    setState(() {
      _saving = true;
      _submitError = null;
      _fieldErrors.clear();
    });

    try {
      final updated = skip
          ? await client.skipOnboardingStep(stepKey)
          : await client.completeOnboardingStep(stepKey, _valuesFor(step));
      if (!mounted) return;
      if (isLast) {
        if (updated['completed'] != true) {
          final finished = await client.finishOnboarding();
          if (mounted) Navigator.of(context).pop(finished);
          return;
        }
        Navigator.of(context).pop(updated);
        return;
      }
      setState(() {
        _data = updated;
        _index = (_index + 1).clamp(0, _steps.length - 1);
        _saving = false;
      });
    } on DioException catch (e) {
      if (!mounted) return;
      final body = e.response?.data;
      if (body is Map && body['errors'] is Map) {
        final errs = body['errors'] as Map;
        for (final entry in errs.entries) {
          final msg = entry.value is List
              ? (entry.value as List).join('\n')
              : entry.value.toString();
          _fieldErrors[entry.key.toString()] = msg;
        }
      }
      setState(() {
        _saving = false;
        _submitError = errorText(e);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _submitError = errorText(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final steps = _steps;
    final step = _currentStep;
    final stepKey = step['key'].toString();
    final fields = _fieldsFor(step);
    final values = _valuesFor(step);
    final missingReason = _missingRequiredReason;
    final percent = (_data['percent'] as num?)?.toInt() ?? 0;
    final isSkippable = step['skippable'] == true;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return PopScope<Json?>(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_index > 0) {
          setState(() {
            _index--;
            _submitError = null;
            _fieldErrors.clear();
          });
        } else {
          Navigator.of(context).pop(_data);
        }
      },
      child: Scaffold(
        resizeToAvoidBottomInset: true,
        appBar: AppBar(
          leading: BackButton(
            onPressed: _saving
                ? null
                : () {
                    if (_index > 0) {
                      setState(() {
                        _index--;
                        _submitError = null;
                        _fieldErrors.clear();
                      });
                    } else {
                      Navigator.of(context).pop(_data);
                    }
                  },
          ),
          title: Text(step['title']?.toString() ?? 'Workspace Onboarding'),
        ),
        body: SafeArea(
          top: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 6,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Step ${_index + 1} of ${steps.length}',
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Pill('$percent%', color: zoomTeal),
                      ],
                    ),
                    LinearProgressIndicator(
                      value: (_index + 1) / steps.length.clamp(1, 99),
                      minHeight: 5,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: SingleChildScrollView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 12,
                    children: [
                      if ((step['description'] ?? '').toString().isNotEmpty)
                        Text(
                          step['description'].toString(),
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      if (_submitError != null)
                        Surface(
                          child: Text(
                            _submitError!,
                            style: TextStyle(color: colors.error),
                          ),
                        ),
                      if (fields.isEmpty)
                        Surface(
                          child: Row(
                            spacing: 12,
                            children: [
                              Icon(
                                Icons.check_circle_outline,
                                color: colors.primary,
                              ),
                              Expanded(
                                child: Text(
                                  step['incomplete_message']?.toString() ??
                                      'Review this step and continue when ready.',
                                ),
                              ),
                            ],
                          ),
                        ),
                      for (final (i, f) in fields.indexed)
                        if (f['type'] == 'info')
                          Surface(child: Text(f['message']?.toString() ?? ''))
                        else if (f['options'] is List &&
                            (f['options'] as List).isNotEmpty)
                          Builder(
                            builder: (_) {
                              final name = f['name'].toString();
                              final options = [
                                for (final opt in f['options'] as List)
                                  if (opt is Map)
                                    Map<String, dynamic>.from(opt),
                              ];
                              final currentVal = values[name]?.toString();
                              final matched = options.any(
                                (o) =>
                                    (o['value'] ?? o['id'])?.toString() ==
                                    currentVal,
                              );
                              return DropdownButtonFormField<String>(
                                initialValue: matched ? currentVal : null,
                                decoration: InputDecoration(
                                  labelText: f['required'] == true
                                      ? '${f['label']} *'
                                      : f['label']?.toString(),
                                  helperText: f['help']?.toString(),
                                  errorText: _fieldErrors[name],
                                ),
                                items: [
                                  for (final opt in options)
                                    DropdownMenuItem(
                                      value:
                                          (opt['value'] ?? opt['id'])
                                              ?.toString() ??
                                          '',
                                      child: Text(
                                        opt['label']?.toString() ??
                                            opt['name']?.toString() ??
                                            '',
                                      ),
                                    ),
                                ],
                                onChanged: (v) {
                                  setState(() {
                                    values[name] = v;
                                    _fieldErrors.remove(name);
                                  });
                                },
                              );
                            },
                          )
                        else
                          TextFormField(
                            key: ValueKey('onboard-$stepKey-${f['name']}'),
                            controller: _controllerFor(stepKey, f),
                            scrollPadding: const EdgeInsets.only(bottom: 108),
                            textInputAction: i == fields.length - 1
                                ? TextInputAction.done
                                : TextInputAction.next,
                            decoration: InputDecoration(
                              labelText: f['required'] == true
                                  ? '${f['label']} *'
                                  : f['label']?.toString(),
                              hintText: f['placeholder']?.toString(),
                              helperText: f['help']?.toString(),
                              errorText: _fieldErrors[f['name']?.toString()],
                            ),
                            onChanged: (v) {
                              setState(() {
                                values[f['name'].toString()] = v;
                                _fieldErrors.remove(f['name']?.toString());
                              });
                            },
                          ),
                    ],
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
                decoration: BoxDecoration(
                  color: colors.surface,
                  border: Border(
                    top: BorderSide(
                      color: colors.outline.withValues(alpha: .45),
                    ),
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 6,
                  children: [
                    if (missingReason != null)
                      Text(
                        missingReason,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: colors.error,
                        ),
                      ),
                    Row(
                      spacing: 8,
                      children: [
                        if (isSkippable)
                          Expanded(
                            child: OutlinedButton(
                              onPressed: _saving
                                  ? null
                                  : () => unawaited(_submitCurrent(skip: true)),
                              child: const Text('Skip for now'),
                            ),
                          ),
                        Expanded(
                          flex: 2,
                          child: GradientButton(
                            _primaryLabel(),
                            (_saving || missingReason != null)
                                ? null
                                : () => unawaited(_submitCurrent()),
                            busy: _saving,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
