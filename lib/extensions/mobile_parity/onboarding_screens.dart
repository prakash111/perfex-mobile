import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/navigation.dart';
import '../../app/theme.dart';
import '../../core/session.dart';
import '../../shared/app_scaffold.dart';
import '../../shared/label_resolver.dart';
import '../../shared/record_inputs.dart';
import '../../shared/surfaces.dart';
import '../../shared/widgets.dart';
import 'mobile_parity_client.dart';
import 'onboarding_step_views.dart';

class OnboardingDashboardCard extends StatefulWidget {
  const OnboardingDashboardCard({required this.session, super.key});

  final Session session;

  @override
  State<OnboardingDashboardCard> createState() =>
      _OnboardingDashboardCardState();
}

class _OnboardingDashboardCardState extends State<OnboardingDashboardCard> {
  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      await MobileParityClient(widget.session).getOnboarding();
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Json?>(
      valueListenable: MobileParityState.instance.onboardingNotifier,
      builder: (context, cached, _) {
        if (cached == null || cached['completed'] == true) {
          return const SizedBox.shrink();
        }
        final d = normalizeOnboardingState(cached);
        final percent = (d['percent'] as num?)?.toInt() ?? 0;
        final doneCount = (d['completed_count'] as num?)?.toInt() ?? 0;
        final totalCount = (d['total_count'] as num?)?.toInt() ?? 0;

        return Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: () async {
              await context.push('/ext/parity/onboarding');
              if (mounted) unawaited(_load());
            },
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
                          style: Theme.of(context).textTheme.titleSmall
                              ?.copyWith(fontWeight: FontWeight.w800),
                        ),
                      ),
                      Pill('$doneCount/$totalCount', color: zoomViolet),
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
      },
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
          _data = normalizeOnboardingState(res);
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
      final normalized = normalizeOnboardingState(updated);
      MobileParityState.instance.updateCachedOnboarding(normalized);
      setState(() => _data = normalized);
      unawaited(MobileParityState.instance.sync(widget.session, refresh: true));
    }
  }

  List<Json> _steps() => [
    for (final s in (_data?['steps'] as List? ?? const []))
      if (s is Map) Map<String, dynamic>.from(s),
  ];

  @override
  Widget build(BuildContext context) {
    final normalized = _data == null ? null : normalizeOnboardingState(_data!);
    final steps = _steps();
    final percent = (normalized?['percent'] as num?)?.toInt() ?? 0;
    final completedCount =
        (normalized?['completed_count'] as num?)?.toInt() ?? 0;
    final totalCount =
        (normalized?['total_count'] as num?)?.toInt() ?? steps.length;
    final nextPendingIdx = steps.indexWhere(
      (s) => s['status'] != 'completed' && s['status'] != 'skipped',
    );
    final startIdx = nextPendingIdx >= 0 ? nextPendingIdx : 0;

    return AppScaffold(
      title: 'Workspace Onboarding',
      parentRoute: '/more',
      actions: [
        if (normalized?['completed'] == true)
          TextButton(
            onPressed: () async {
              final updated = await MobileParityClient(
                widget.session,
              ).resetOnboarding();
              if (mounted) {
                setState(() => _data = normalizeOnboardingState(updated));
              }
            },
            child: const Text('Reset'),
          )
        else if (normalized != null)
          TextButton(
            onPressed: () async {
              final updated = await MobileParityClient(
                widget.session,
              ).finishOnboarding();
              if (mounted) {
                setState(() => _data = normalizeOnboardingState(updated));
              }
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
                                  normalized?['completed'] == true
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
                            Text(
                              '$completedCount of $totalCount steps complete',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      for (final (idx, s) in steps.indexed)
                        RecordTile(
                          icon: onboardingIconForName(s['icon']?.toString()),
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
                        normalized?['completed'] == true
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

/// Full-screen root-navigator onboarding step flow matching web `/admin/onboarding`,
/// binding all 9 steps and computing real completion progress from backend state.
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
  static const List<Map<String, String>> _fallbackLocales = [
    {'value': 'en', 'label': 'English (en)'},
    {'value': 'es', 'label': 'Spanish (es)'},
    {'value': 'fr', 'label': 'French (fr)'},
    {'value': 'de', 'label': 'German (de)'},
    {'value': 'it', 'label': 'Italian (it)'},
    {'value': 'pt_BR', 'label': 'Portuguese (Brazil)'},
    {'value': 'tr', 'label': 'Turkish (tr)'},
    {'value': 'id', 'label': 'Indonesian (id)'},
  ];

  static const List<Map<String, String>> _fallbackTimezones = [
    {'value': 'UTC', 'label': 'UTC'},
    {'value': 'Asia/Kolkata', 'label': 'Asia/Kolkata'},
    {'value': 'America/New_York', 'label': 'America/New_York'},
    {'value': 'America/Chicago', 'label': 'America/Chicago'},
    {'value': 'America/Los_Angeles', 'label': 'America/Los_Angeles'},
    {'value': 'Europe/London', 'label': 'Europe/London'},
    {'value': 'Europe/Berlin', 'label': 'Europe/Berlin'},
    {'value': 'Europe/Madrid', 'label': 'Europe/Madrid'},
    {'value': 'Asia/Dubai', 'label': 'Asia/Dubai'},
    {'value': 'Asia/Singapore', 'label': 'Asia/Singapore'},
    {'value': 'Australia/Sydney', 'label': 'Australia/Sydney'},
  ];

  static const List<Map<String, String>> _fallbackDateFormats = [
    {'value': 'd MMM yyyy', 'label': 'd MMM yyyy'},
    {'value': 'Y-m-d', 'label': 'Y-m-d'},
    {'value': 'd/m/Y', 'label': 'd/m/Y'},
    {'value': 'm/d/Y', 'label': 'm/d/Y'},
    {'value': 'd.m.Y', 'label': 'd.m.Y'},
  ];

  static const List<Map<String, String>> _fallbackTimeFormats = [
    {'value': 'H:i', 'label': 'H:i'},
    {'value': 'g:i A', 'label': 'g:i A'},
    {'value': 'h:i a', 'label': 'h:i a'},
  ];

  static const List<Map<String, String>> _fallbackCountries = [
    {'value': 'US', 'label': 'United States'},
    {'value': 'IN', 'label': 'India'},
    {'value': 'GB', 'label': 'United Kingdom'},
    {'value': 'CA', 'label': 'Canada'},
    {'value': 'AU', 'label': 'Australia'},
    {'value': 'DE', 'label': 'Germany'},
    {'value': 'ES', 'label': 'Spain'},
    {'value': 'FR', 'label': 'France'},
    {'value': 'AE', 'label': 'United Arab Emirates'},
    {'value': 'SG', 'label': 'Singapore'},
  ];

  static const List<Map<String, String>> _fallbackCurrencies = [
    {'value': 'USD', 'label': 'USD — US Dollar'},
    {'value': 'INR', 'label': 'INR — Indian Rupee'},
    {'value': 'EUR', 'label': 'EUR — Euro'},
    {'value': 'GBP', 'label': 'GBP — British Pound'},
    {'value': 'AUD', 'label': 'AUD — Australian Dollar'},
    {'value': 'CAD', 'label': 'CAD — Canadian Dollar'},
    {'value': 'AED', 'label': 'AED — UAE Dirham'},
    {'value': 'SGD', 'label': 'SGD — Singapore Dollar'},
  ];

  static const List<Map<String, String>> _fallbackTaxTypes = [
    {'value': 'tax_exclusive', 'label': 'Tax exclusive'},
    {'value': 'tax_inclusive', 'label': 'Tax inclusive'},
    {'value': 'no_tax', 'label': 'No tax'},
  ];

  static const List<Map<String, String>> _fallbackPaymentTerms = [
    {'value': 'net_15', 'label': 'Net 15'},
    {'value': 'net_30', 'label': 'Net 30'},
    {'value': 'net_45', 'label': 'Net 45'},
    {'value': 'net_60', 'label': 'Net 60'},
    {'value': 'due_on_receipt', 'label': 'Due on receipt'},
  ];

  late Json _data = normalizeOnboardingState(Json.from(widget.initialData));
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

  List<Json> _optionsForField(String stepKey, Json field) {
    final name = field['name']?.toString() ?? '';
    final type = field['type']?.toString() ?? '';
    final rawOpts = field['options'];
    final out = <Json>[];

    if (rawOpts is List) {
      for (final item in rawOpts) {
        if (item is Map) {
          final m = Map<String, dynamic>.from(item);
          final val = (m['value'] ?? m['id'] ?? m['code'] ?? '').toString();
          final lbl = (m['label'] ?? m['name'] ?? m['localized'] ?? val)
              .toString();
          if (val.isNotEmpty) {
            out.add({'value': val, 'label': lbl});
          }
        } else if (item != null && item.toString().trim().isNotEmpty) {
          final s = item.toString().trim();
          out.add({'value': s, 'label': s});
        }
      }
    } else if (rawOpts is Map) {
      rawOpts.forEach((k, v) {
        final key = k.toString();
        final lbl = (v ?? key).toString();
        if (key.isNotEmpty) {
          out.add({'value': key, 'label': lbl});
        }
      });
    }

    if (out.isNotEmpty) return out;

    final fallback = switch ('$stepKey.$name') {
      'localization.locale' => _fallbackLocales,
      'localization.company_timezone' => _fallbackTimezones,
      'localization.date_format' => _fallbackDateFormats,
      'localization.time_format' => _fallbackTimeFormats,
      'billing.billing_base_currency' => _fallbackCurrencies,
      'billing.billing_default_tax_type' => _fallbackTaxTypes,
      'billing.billing_default_payment_terms' => _fallbackPaymentTerms,
      _ => switch (type) {
        'country' => _fallbackCountries,
        'currency' => _fallbackCurrencies,
        _ => const <Map<String, String>>[],
      },
    };
    return [for (final f in fallback) Map<String, dynamic>.from(f)];
  }

  Object? _fallbackDefaultFor(String stepKey, Json field, List<Json> options) {
    final name = field['name']?.toString() ?? '';
    final type = field['type']?.toString() ?? '';
    final explicit = field['default'];
    if (explicit != null && explicit.toString().trim().isNotEmpty) {
      if (type == 'toggle') return explicit == true || explicit == 'true';
      return explicit;
    }
    if (type == 'toggle') return false;

    final bootstrap = widget.session.bootstrap;
    final bsTz = bootstrap['timezone']?.toString().trim() ?? '';
    final bsCurrency = bootstrap['currency']?.toString().trim() ?? '';

    switch ('$stepKey.$name') {
      case 'localization.locale':
        return _firstMatchingOrDefault(options, 'en');
      case 'localization.company_timezone':
        return _firstMatchingOrDefault(
          options,
          bsTz.isNotEmpty ? bsTz : 'Asia/Kolkata',
        );
      case 'localization.date_format':
        return _firstMatchingOrDefault(options, 'd MMM yyyy');
      case 'localization.time_format':
        return _firstMatchingOrDefault(options, 'H:i');
      case 'billing.billing_base_currency':
        return _firstMatchingOrDefault(
          options,
          bsCurrency.isNotEmpty ? bsCurrency : 'USD',
        );
      case 'billing.billing_fiscal_year_start':
        return '01-01';
      case 'billing.billing_default_tax_type':
        return _firstMatchingOrDefault(options, 'tax_exclusive');
      case 'billing.billing_default_payment_terms':
        return _firstMatchingOrDefault(options, 'net_30');
      default:
        return null;
    }
  }

  String? _firstMatchingOrDefault(List<Json> options, String preferred) {
    if (options.isEmpty) return preferred;
    for (final opt in options) {
      if (opt['value']?.toString() == preferred) return preferred;
    }
    return options.first['value']?.toString() ?? preferred;
  }

  Map<String, dynamic> _valuesFor(Json step) {
    final key = step['key'].toString();
    final map = widget.draftValuesByStep.putIfAbsent(
      key,
      () => <String, dynamic>{},
    );
    for (final f in _fieldsFor(step)) {
      if (f['type'] == 'info' || f['name'] == null) continue;
      final name = f['name'].toString();
      final existing = map[name];
      if (existing == null || existing.toString().trim().isEmpty) {
        final opts = _optionsForField(key, f);
        final fallback = _fallbackDefaultFor(key, f, opts);
        if (fallback != null) {
          map[name] = fallback;
        }
      }
    }
    return map;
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
    final stepKey = _currentStep['key']?.toString() ?? '';
    final isLast = _index >= _steps.length - 1;
    if (isLast) return 'Save and complete';
    if (_index == 0 && stepKey == 'welcome') return 'Get started';
    if (stepKey == 'scheduler') return 'Check and continue';
    if (stepKey == 'mail' || stepKey == 'teams' || stepKey == 'invite') {
      return 'Save and continue';
    }
    if (_editableFields.isEmpty) return 'Continue';
    return 'Save and continue';
  }

  void _applyUpdatedData(Json updated, {bool advanceStep = false}) {
    final normalized = normalizeOnboardingState(updated);
    MobileParityState.instance.updateCachedOnboarding(normalized);
    setState(() {
      _data = normalized;
      if (advanceStep) {
        _index = (_index + 1).clamp(0, _steps.length - 1);
      }
      _saving = false;
      _submitError = null;
      _fieldErrors.clear();
    });
  }

  Future<void> _refreshStatusOnly() async {
    setState(() {
      _saving = true;
      _submitError = null;
    });
    try {
      final fresh = await MobileParityClient(widget.session).getOnboarding();
      if (!mounted) return;
      _applyUpdatedData(fresh);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _submitError = errorText(e);
      });
    }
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
      final normalized = normalizeOnboardingState(updated);
      MobileParityState.instance.updateCachedOnboarding(normalized);
      if (isLast) {
        if (normalized['completed'] != true) {
          final finished = await client.finishOnboarding();
          if (mounted) Navigator.of(context).pop(finished);
          return;
        }
        Navigator.of(context).pop(normalized);
        return;
      }
      setState(() {
        _data = normalized;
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

  Widget _buildSearchableOptionField(
    String stepKey,
    Json field,
    List<Json> options,
    Map<String, dynamic> values,
  ) {
    final name = field['name'].toString();
    final currentVal = values[name]?.toString() ?? '';
    final label = field['required'] == true
        ? '${field['label']} *'
        : field['label']?.toString();
    final matchedOpt = options
        .where((o) => o['value']?.toString() == currentVal)
        .firstOrNull;
    final displayText = matchedOpt != null
        ? (matchedOpt['label']?.toString() ?? currentVal)
        : (currentVal.isEmpty
              ? 'Select...'
              : LabelResolver.humanizeKey(currentVal));

    return InkWell(
      onTap: () async {
        final picked = await pickRecord(
          context,
          title: 'Select ${field['label'] ?? name}',
          selected: currentVal.isEmpty ? null : currentVal,
          load: (q) async {
            final lower = q.trim().toLowerCase();
            return options
                .where(
                  (o) =>
                      lower.isEmpty ||
                      (o['label'] ?? '').toString().toLowerCase().contains(
                        lower,
                      ) ||
                      (o['value'] ?? '').toString().toLowerCase().contains(
                        lower,
                      ),
                )
                .toList();
          },
        );
        if (picked != null && mounted) {
          final selectedVal = optionValue(picked)?.toString();
          if (selectedVal != null) {
            setState(() {
              values[name] = selectedVal;
              _fieldErrors.remove(name);
            });
          }
        }
      },
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          helperText: field['help']?.toString(),
          errorText: _fieldErrors[name],
          suffixIcon: const Icon(Icons.chevron_right),
        ),
        child: Text(displayText),
      ),
    );
  }

  Widget _buildFieldWidget(
    String stepKey,
    Json field,
    int idx,
    int fieldCount,
    Map<String, dynamic> values,
  ) {
    final type = field['type']?.toString() ?? 'text';
    final name = field['name']?.toString() ?? '';
    final labelText = field['required'] == true
        ? '${field['label']} *'
        : field['label']?.toString();

    if (type == 'info') {
      return Surface(child: Text(field['message']?.toString() ?? ''));
    }

    if (type == 'toggle') {
      final checked = values[name] == true || values[name] == 'true';
      return Surface(
        child: SwitchListTile.adaptive(
          contentPadding: EdgeInsets.zero,
          title: Text(field['label']?.toString() ?? name),
          subtitle: (field['help'] ?? '').toString().isNotEmpty
              ? Text(field['help'].toString())
              : null,
          value: checked,
          onChanged: (v) {
            setState(() {
              values[name] = v;
              _fieldErrors.remove(name);
            });
          },
        ),
      );
    }

    final options = _optionsForField(stepKey, field);
    if (options.isNotEmpty) {
      if (options.length > 15 || type == 'country' || type == 'currency') {
        return _buildSearchableOptionField(stepKey, field, options, values);
      }
      final currentVal = values[name]?.toString();
      final matched = options.any((o) => o['value']?.toString() == currentVal);
      return DropdownButtonFormField<String>(
        key: ValueKey('onboard-$stepKey-$name-dropdown'),
        initialValue: matched ? currentVal : null,
        isExpanded: true,
        decoration: InputDecoration(
          labelText: labelText,
          helperText: field['help']?.toString(),
          errorText: _fieldErrors[name],
        ),
        items: [
          for (final opt in options)
            DropdownMenuItem(
              value: opt['value']?.toString() ?? '',
              child: Text(
                opt['label']?.toString() ?? '',
                overflow: TextOverflow.ellipsis,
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
    }

    final isMultiline = type == 'textarea';
    return TextFormField(
      key: ValueKey('onboard-$stepKey-$name'),
      controller: _controllerFor(stepKey, field),
      scrollPadding: const EdgeInsets.only(bottom: 108),
      minLines: isMultiline ? 3 : 1,
      maxLines: isMultiline ? 5 : 1,
      obscureText: type == 'password',
      keyboardType: type == 'number'
          ? const TextInputType.numberWithOptions(decimal: true)
          : (isMultiline ? TextInputType.multiline : TextInputType.text),
      textInputAction: isMultiline
          ? TextInputAction.newline
          : (idx == fieldCount - 1
                ? TextInputAction.done
                : TextInputAction.next),
      decoration: InputDecoration(
        labelText: labelText,
        hintText: field['placeholder']?.toString(),
        helperText: field['help']?.toString(),
        errorText: _fieldErrors[name],
      ),
      onChanged: (v) {
        setState(() {
          values[name] = v;
          _fieldErrors.remove(name);
        });
      },
    );
  }

  Widget _buildCustomStepBody(
    String stepKey,
    Json step,
    List<Json> steps,
    List<Json> fields,
  ) {
    final meta = step['meta'] is Map ? step['meta'] as Map : const {};
    switch (stepKey) {
      case 'welcome':
        if (fields.isEmpty &&
            (meta['highlights'] is List || steps.length > 3)) {
          return OnboardingWelcomeStepView(step: step, allSteps: steps);
        }
      case 'scheduler':
        if (fields.isEmpty) {
          return OnboardingSchedulerStepView(
            step: step,
            busy: _saving,
            onRefresh: () => unawaited(_refreshStatusOnly()),
          );
        }
      case 'mail':
        if (fields.isEmpty) {
          return OnboardingMailStepView(
            session: widget.session,
            step: step,
            onUpdated: _applyUpdatedData,
          );
        }
      case 'teams':
        if (fields.isEmpty) {
          return OnboardingTeamsStepView(
            session: widget.session,
            step: step,
            onUpdated: _applyUpdatedData,
          );
        }
      case 'invite':
        if (fields.isEmpty) {
          return OnboardingInviteStepView(
            session: widget.session,
            step: step,
            onUpdated: _applyUpdatedData,
          );
        }
      case 'finish':
        if (fields.isEmpty) {
          return OnboardingFinishStepView(step: step);
        }
    }

    if (fields.isEmpty) {
      return Surface(
        child: Row(
          spacing: 12,
          children: [
            Icon(
              Icons.check_circle_outline,
              color: Theme.of(context).colorScheme.primary,
            ),
            Expanded(
              child: Text(
                step['incomplete_message']?.toString().isNotEmpty == true
                    ? step['incomplete_message'].toString()
                    : 'Review this step and continue when ready.',
              ),
            ),
          ],
        ),
      );
    }

    final values = _valuesFor(step);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        for (final (i, f) in fields.indexed)
          _buildFieldWidget(stepKey, f, i, fields.length, values),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final normalized = normalizeOnboardingState(_data);
    final steps = _steps;
    final step = _currentStep;
    final stepKey = step['key'].toString();
    final fields = _fieldsFor(step);
    // Ensure required defaults are populated cleanly on initial build.
    _valuesFor(step);
    final missingReason = _missingRequiredReason;
    final percent = (normalized['percent'] as num?)?.toInt() ?? 0;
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
          Navigator.of(context).pop(normalized);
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
                      Navigator.of(context).pop(normalized);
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
                      _buildCustomStepBody(stepKey, step, steps, fields),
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
