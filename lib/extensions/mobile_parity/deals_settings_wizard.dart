import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../core/core_settings_repository.dart';
import '../../core/session.dart';
import '../../shared/app_link_opener.dart';
import '../../shared/surfaces.dart';
import '../../shared/widgets.dart';
import 'deals_settings_sheets.dart';
import 'mobile_parity_client.dart';
import '../../i18n/app_strings.dart';

/// 3-step wizard content for Deals Settings matching Core Perfex Next's
/// `admin/settings/deals` (`General`, `Pipelines & Stages`, `Loss Reasons`).
class DealsSettingsWizardView extends StatefulWidget {
  const DealsSettingsWizardView({
    required this.session,
    required this.schema,
    required this.values,
    required this.options,
    required this.fieldWidgets,
    required this.canEdit,
    required this.hasChanges,
    required this.saving,
    required this.dirtyKeys,
    required this.onSave,
    required this.onRefresh,
    required this.onSnapshotUpdated,
    super.key,
  });

  final Session session;
  final Json? schema;
  final Json values;
  final Json options;
  final List<Widget> fieldWidgets;
  final bool canEdit;
  final bool hasChanges;
  final bool saving;
  final Set<String> dirtyKeys;
  final Future<void> Function() onSave;
  final Future<void> Function() onRefresh;
  final void Function(Json snapshot) onSnapshotUpdated;

  @override
  State<DealsSettingsWizardView> createState() =>
      _DealsSettingsWizardViewState();
}

class _DealsSettingsWizardViewState extends State<DealsSettingsWizardView> {
  static const List<String> _stepTitles = [
    'General & Deal Defaults',
    'Pipelines & Stages',
    'Loss Reasons',
  ];

  static const List<String> _stepShort = [
    '1. General',
    '2. Pipelines',
    '3. Lost Reasons',
  ];

  final ScrollController _scrollCtrl = ScrollController();
  int _step = 0;
  bool _mutating = false;

  @override
  void dispose() {
    _scrollCtrl.dispose();
    super.dispose();
  }

  List<Json> _mapList(Object? raw) => [
    for (final item in (raw as List? ?? const []))
      if (item is Map) Map<String, dynamic>.from(item),
  ];

  List<Json> get _pipelines => _mapList(widget.options['pipelines']);
  List<Json> get _lostReasons => _mapList(widget.options['lost_reasons']);
  List<Json> get _moveTargets => _mapList(widget.options['move_targets']);
  Json get _billingDefaults => widget.options['billing_defaults'] is Map
      ? Map<String, dynamic>.from(widget.options['billing_defaults'] as Map)
      : const <String, dynamic>{};

  int? get _defaultPipelineId => int.tryParse(
    (widget.values['default_pipeline_id'] ?? '').toString().trim(),
  );

  void _goToStep(int index) {
    setState(() => _step = index.clamp(0, _stepTitles.length - 1));
    if (_scrollCtrl.hasClients) {
      _scrollCtrl.jumpTo(0);
    }
  }

  Future<void> _runMutation(Future<Json?> Function() action) async {
    if (_mutating) return;
    setState(() => _mutating = true);
    try {
      final snapshot = await action();
      if (!mounted) return;
      if (snapshot != null) {
        widget.onSnapshotUpdated(snapshot);
        MobileParityState.instance.bumpDealsSettings(widget.session);
      }
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    } finally {
      if (mounted) setState(() => _mutating = false);
    }
  }

  Future<void> _reorderPipelines(int index, int delta) async {
    final ids = [
      for (final p in _pipelines)
        if (int.tryParse((p['id'] ?? '').toString()) != null)
          int.parse(p['id'].toString()),
    ];
    final target = index + delta;
    if (index < 0 ||
        index >= ids.length ||
        target < 0 ||
        target >= ids.length) {
      return;
    }
    final moved = ids.removeAt(index);
    ids.insert(target, moved);
    await _runMutation(
      () => MobileParityClient(widget.session).reorderDealPipelines(ids),
    );
  }

  Future<void> _reorderStages(
    int pipelineId,
    List<Json> stages,
    int index,
    int delta,
  ) async {
    final ids = [
      for (final s in stages)
        if (int.tryParse((s['id'] ?? '').toString()) != null)
          int.parse(s['id'].toString()),
    ];
    final target = index + delta;
    if (index < 0 ||
        index >= ids.length ||
        target < 0 ||
        target >= ids.length) {
      return;
    }
    final moved = ids.removeAt(index);
    ids.insert(target, moved);
    await _runMutation(
      () =>
          MobileParityClient(widget.session).reorderDealStages(pipelineId, ids),
    );
  }

  Future<void> _reorderLostReasons(int index, int delta) async {
    final ids = [
      for (final r in _lostReasons)
        if (int.tryParse((r['id'] ?? '').toString()) != null)
          int.parse(r['id'].toString()),
    ];
    final target = index + delta;
    if (index < 0 ||
        index >= ids.length ||
        target < 0 ||
        target >= ids.length) {
      return;
    }
    final moved = ids.removeAt(index);
    ids.insert(target, moved);
    await _runMutation(
      () => MobileParityClient(widget.session).reorderDealLostReasons(ids),
    );
  }

  Color _parseColor(String? hex, Color fallback) {
    if (hex == null || hex.isEmpty) return fallback;
    final normalized = hex.replaceFirst('#', '').trim();
    if (normalized.length == 6) {
      final parsed = int.tryParse('FF$normalized', radix: 16);
      if (parsed != null) return Color(parsed);
    }
    return fallback;
  }

  Widget _buildStep1General(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final currency = _billingDefaults['base_currency']?.toString() ?? '';
    final taxLabel =
        _billingDefaults['default_tax_type_label']?.toString() ?? '';
    final discountLabel =
        _billingDefaults['default_discount_type_label']?.toString() ?? '';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        Surface(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Text(
            tr(
              'Configure the default pipeline, lost-reason enforcement, lead conversion automation, and rotting deal alerts.',
            ),
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
          ),
        ),
        Surface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 14,
            children: [
              Text(
                tr('General Settings'),
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
              ...widget.fieldWidgets,
            ],
          ),
        ),
        if (_billingDefaults.isNotEmpty)
          Surface(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 10,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        tr('Deal Currency & Tax Defaults'),
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                    TextButton(
                      onPressed: () async {
                        await AppLinkOpener.openCrmPath(
                          context,
                          widget.session,
                          '/admin/settings/billing',
                          title: tr('Billing'),
                        );
                        if (context.mounted) {
                          await CoreSettingsRepository.instance.refresh(
                            widget.session,
                          );
                          await MobileParityState.instance.loadBillingSettings(
                            widget.session,
                            refresh: true,
                          );
                          await widget.onRefresh();
                        }
                      },
                      child: Text(tr('Billing Settings')),
                    ),
                  ],
                ),
                Text(
                  tr(
                    'New deals inherit base currency, tax calculation mode, and discount mode from Billing Settings.',
                  ),
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    if (currency.isNotEmpty)
                      Pill(tr('Currency: {0}', [currency]), color: zoomViolet),
                    if (taxLabel.isNotEmpty)
                      Pill(tr('Tax: {0}', [taxLabel]), color: zoomTeal),
                    if (discountLabel.isNotEmpty)
                      Pill(
                        tr('Discount: {0}', [discountLabel]),
                        color: zoomAmber,
                      ),
                  ],
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildStep2Pipelines(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final pipelines = _pipelines;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        Surface(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            spacing: 10,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 2,
                  children: [
                    Text(
                      tr('Pipelines & Stages'),
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    Text(
                      tr(
                        'Each pipeline is a sales process with ordered stages, win probabilities, and rotting thresholds.',
                      ),
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              if (widget.canEdit)
                FilledButton.icon(
                  onPressed: _mutating
                      ? null
                      : () => unawaited(
                          _runMutation(
                            () => showDealPipelineEditorSheet(
                              context,
                              widget.session,
                            ),
                          ),
                        ),
                  icon: const Icon(Icons.add, size: 18),
                  label: Text(tr('Add pipeline')),
                ),
            ],
          ),
        ),
        if (pipelines.isEmpty)
          Surface(
            child: StatePanel(
              tr('No pipelines yet'),
              message: tr(
                'Add your first sales pipeline so deals can move through stages.',
              ),
              icon: Icons.view_kanban_outlined,
              label: tr('Add pipeline'),
              action: widget.canEdit
                  ? () => unawaited(
                      _runMutation(
                        () => showDealPipelineEditorSheet(
                          context,
                          widget.session,
                        ),
                      ),
                    )
                  : null,
            ),
          )
        else
          for (var pIndex = 0; pIndex < pipelines.length; pIndex++)
            _buildPipelineCard(context, pipelines[pIndex], pIndex),
      ],
    );
  }

  Widget _buildPipelineCard(BuildContext context, Json pipeline, int index) {
    final colors = Theme.of(context).colorScheme;
    final pipelineId = int.tryParse(pipeline['id']?.toString() ?? '') ?? 0;
    final isDefault =
        pipeline['is_default'] == true ||
        (_defaultPipelineId != null && _defaultPipelineId == pipelineId);
    final allowOverride = pipeline['allow_probability_override'] == true;
    final stages = _mapList(pipeline['stages']);
    final dealsCount =
        int.tryParse(pipeline['deals_count']?.toString() ?? '0') ?? 0;

    return Surface(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 8, 8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 4,
                    children: [
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            pipeline['name']?.toString() ?? tr('Pipeline'),
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 15,
                            ),
                          ),
                          if (isDefault) Pill(tr('Default'), color: zoomAmber),
                          Pill(
                            trCount(dealsCount, '{0} deal', '{0} deals'),
                            color: colors.primary,
                          ),
                        ],
                      ),
                      if (allowOverride)
                        Text(
                          tr('Deals may set their own probability.'),
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: colors.onSurfaceVariant),
                        ),
                    ],
                  ),
                ),
                if (widget.canEdit) ...[
                  IconButton(
                    tooltip: tr('Move pipeline up'),
                    icon: const Icon(Icons.arrow_upward, size: 18),
                    onPressed: _mutating || index == 0
                        ? null
                        : () => unawaited(_reorderPipelines(index, -1)),
                  ),
                  IconButton(
                    tooltip: tr('Move pipeline down'),
                    icon: const Icon(Icons.arrow_downward, size: 18),
                    onPressed: _mutating || index >= _pipelines.length - 1
                        ? null
                        : () => unawaited(_reorderPipelines(index, 1)),
                  ),
                  PopupMenuButton<String>(
                    enabled: !_mutating,
                    onSelected: (action) {
                      if (action == 'edit') {
                        unawaited(
                          _runMutation(
                            () => showDealPipelineEditorSheet(
                              context,
                              widget.session,
                              existing: pipeline,
                              isDefault: isDefault,
                              moveTargets: _moveTargets,
                            ),
                          ),
                        );
                      } else if (action == 'default') {
                        unawaited(
                          _runMutation(
                            () => MobileParityClient(
                              widget.session,
                            ).setDefaultDealPipeline(pipelineId),
                          ),
                        );
                      }
                    },
                    itemBuilder: (_) => [
                      PopupMenuItem(
                        value: 'edit',
                        child: Text(tr('Edit / Delete pipeline')),
                      ),
                      if (!isDefault)
                        PopupMenuItem(
                          value: 'default',
                          child: Text(tr('Mark as default')),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          const Divider(height: 1),
          if (stages.isEmpty)
            Padding(
              padding: const EdgeInsets.all(14),
              child: Text(
                tr('No stages in this pipeline yet.'),
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
              ),
            )
          else
            for (var sIdx = 0; sIdx < stages.length; sIdx++) ...[
              if (sIdx > 0) const Divider(height: 1),
              _buildStageRow(
                context,
                pipelineId: pipelineId,
                stage: stages[sIdx],
                index: sIdx,
                total: stages.length,
              ),
            ],
          if (widget.canEdit) ...[
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
              child: Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  onPressed: _mutating
                      ? null
                      : () => unawaited(
                          _runMutation(
                            () => showDealStageEditorSheet(
                              context,
                              widget.session,
                              pipelineId: pipelineId,
                              moveTargets: _moveTargets,
                            ),
                          ),
                        ),
                  icon: const Icon(Icons.add, size: 18),
                  label: Text(tr('Add stage')),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildStageRow(
    BuildContext context, {
    required int pipelineId,
    required Json stage,
    required int index,
    required int total,
  }) {
    final colors = Theme.of(context).colorScheme;
    final prob = int.tryParse(stage['probability']?.toString() ?? '0') ?? 0;
    final rotDays = int.tryParse(stage['rotting_days']?.toString() ?? '');
    final stageDeals =
        int.tryParse(stage['deals_count']?.toString() ?? '0') ?? 0;
    final dotColor = _parseColor(stage['color']?.toString(), colors.primary);

    return ListTile(
      dense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
      leading: Container(
        width: 10,
        height: 10,
        decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
      ),
      title: Text(
        stage['name']?.toString() ?? tr('Stage'),
        style: const TextStyle(fontWeight: FontWeight.w700),
      ),
      subtitle: Wrap(
        spacing: 6,
        runSpacing: 4,
        children: [
          Text(
            tr('{0}% win probability', [prob]),
            style: TextStyle(color: colors.onSurfaceVariant, fontSize: 12),
          ),
          if (rotDays != null)
            Text(
              trCount(
                rotDays,
                '• Stale after {0} day',
                '• Stale after {0} days',
              ),
              style: const TextStyle(color: zoomCoral, fontSize: 12),
            ),
          Text(
            trCount(stageDeals, '• {0} deal', '• {0} deals'),
            style: TextStyle(color: colors.onSurfaceVariant, fontSize: 12),
          ),
        ],
      ),
      trailing: widget.canEdit
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: tr('Move stage up'),
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.keyboard_arrow_up, size: 20),
                  onPressed: _mutating || index == 0
                      ? null
                      : () => unawaited(
                          _reorderStages(
                            pipelineId,
                            _mapList(
                              _pipelines
                                  .where(
                                    (p) =>
                                        int.tryParse(p['id'].toString()) ==
                                        pipelineId,
                                  )
                                  .firstOrNull?['stages'],
                            ),
                            index,
                            -1,
                          ),
                        ),
                ),
                IconButton(
                  tooltip: tr('Move stage down'),
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.keyboard_arrow_down, size: 20),
                  onPressed: _mutating || index >= total - 1
                      ? null
                      : () => unawaited(
                          _reorderStages(
                            pipelineId,
                            _mapList(
                              _pipelines
                                  .where(
                                    (p) =>
                                        int.tryParse(p['id'].toString()) ==
                                        pipelineId,
                                  )
                                  .firstOrNull?['stages'],
                            ),
                            index,
                            1,
                          ),
                        ),
                ),
                IconButton(
                  tooltip: tr('Edit stage'),
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.edit_outlined, size: 18),
                  onPressed: _mutating
                      ? null
                      : () => unawaited(
                          _runMutation(
                            () => showDealStageEditorSheet(
                              context,
                              widget.session,
                              pipelineId: pipelineId,
                              existing: stage,
                              isLastOfPipeline: total <= 1,
                              moveTargets: _moveTargets,
                            ),
                          ),
                        ),
                ),
              ],
            )
          : null,
    );
  }

  Widget _buildStep3LostReasons(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final reasons = _lostReasons;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        Surface(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            spacing: 10,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 2,
                  children: [
                    Text(
                      tr('Lost Reasons'),
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    Text(
                      tr('The reasons offered when a deal is marked as lost.'),
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              if (widget.canEdit)
                FilledButton.icon(
                  onPressed: _mutating
                      ? null
                      : () => unawaited(
                          _runMutation(
                            () => showDealLostReasonEditorSheet(
                              context,
                              widget.session,
                            ),
                          ),
                        ),
                  icon: const Icon(Icons.add, size: 18),
                  label: Text(tr('Add reason')),
                ),
            ],
          ),
        ),
        if (reasons.isEmpty)
          Surface(
            child: StatePanel(
              tr('No lost reasons yet'),
              message: tr(
                'Add lost reasons so team members can record why deals did not close.',
              ),
              icon: Icons.flag_outlined,
              label: tr('Add reason'),
              action: widget.canEdit
                  ? () => unawaited(
                      _runMutation(
                        () => showDealLostReasonEditorSheet(
                          context,
                          widget.session,
                        ),
                      ),
                    )
                  : null,
            ),
          )
        else
          Surface(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (var idx = 0; idx < reasons.length; idx++) ...[
                  if (idx > 0) const Divider(height: 1),
                  ListTile(
                    title: Text(
                      reasons[idx]['name']?.toString() ?? '',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(
                      tr('{0} deals lost for this reason', [
                        reasons[idx]['deals_count'] ?? 0,
                      ]),
                      style: TextStyle(
                        color: colors.onSurfaceVariant,
                        fontSize: 12,
                      ),
                    ),
                    trailing: widget.canEdit
                        ? Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                tooltip: tr('Move up'),
                                visualDensity: VisualDensity.compact,
                                icon: const Icon(
                                  Icons.keyboard_arrow_up,
                                  size: 20,
                                ),
                                onPressed: _mutating || idx == 0
                                    ? null
                                    : () => unawaited(
                                        _reorderLostReasons(idx, -1),
                                      ),
                              ),
                              IconButton(
                                tooltip: tr('Move down'),
                                visualDensity: VisualDensity.compact,
                                icon: const Icon(
                                  Icons.keyboard_arrow_down,
                                  size: 20,
                                ),
                                onPressed:
                                    _mutating || idx >= reasons.length - 1
                                    ? null
                                    : () => unawaited(
                                        _reorderLostReasons(idx, 1),
                                      ),
                              ),
                              IconButton(
                                tooltip: tr('Edit lost reason'),
                                visualDensity: VisualDensity.compact,
                                icon: const Icon(Icons.edit_outlined, size: 18),
                                onPressed: _mutating
                                    ? null
                                    : () => unawaited(
                                        _runMutation(
                                          () => showDealLostReasonEditorSheet(
                                            context,
                                            widget.session,
                                            existing: reasons[idx],
                                          ),
                                        ),
                                      ),
                              ),
                            ],
                          )
                        : null,
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final activeContent = switch (_step) {
      0 => _buildStep1General(context),
      1 => _buildStep2Pipelines(context),
      _ => _buildStep3LostReasons(context),
    };

    final footerHint = !widget.canEdit
        ? 'Read-only access — edit permission required'
        : _step == _stepTitles.length - 1 && !widget.hasChanges
        ? 'All pipeline & reason edits save immediately; no pending General changes'
        : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!widget.canEdit)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            color: zoomAmber.withValues(alpha: .14),
            child: Row(
              spacing: 8,
              children: [
                const Icon(Icons.visibility_outlined, size: 18),
                Expanded(
                  child: Text(
                    tr(
                      'Read-only view: you can inspect Deals settings, but lack permission to edit them.',
                    ),
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 7,
            children: [
              Text(
                tr('Step {0} of {1} · {2}', [
                  _step + 1,
                  _stepTitles.length,
                  _stepTitles[_step],
                ]),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(
                  context,
                ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
              ),
              LinearProgressIndicator(
                value: (_step + 1) / _stepTitles.length,
                minHeight: 5,
                borderRadius: BorderRadius.circular(4),
                semanticsLabel: tr('Deals setup progress'),
              ),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  spacing: 6,
                  children: [
                    for (var i = 0; i < _stepShort.length; i++)
                      ChoiceChip(
                        label: Row(
                          mainAxisSize: MainAxisSize.min,
                          spacing: 4,
                          children: [
                            Text(_stepShort[i]),
                            if (i == 0 && widget.dirtyKeys.isNotEmpty)
                              Container(
                                width: 6,
                                height: 6,
                                decoration: BoxDecoration(
                                  color: i == _step
                                      ? colors.onPrimaryContainer
                                      : colors.primary,
                                  shape: BoxShape.circle,
                                ),
                              ),
                          ],
                        ),
                        selected: _step == i,
                        onSelected: (_) => _goToStep(i),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: widget.onRefresh,
            child: SingleChildScrollView(
              controller: _scrollCtrl,
              physics: const AlwaysScrollableScrollPhysics(),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
              child: KeyedSubtree(
                key: ValueKey('deals-step-$_step'),
                child: activeContent,
              ),
            ),
          ),
        ),
        SafeArea(
          top: false,
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
            decoration: BoxDecoration(
              color: colors.surface,
              border: Border(
                top: BorderSide(color: colors.outline.withValues(alpha: .45)),
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 6,
              children: [
                if (footerHint != null)
                  Text(
                    footerHint,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                Row(
                  spacing: 10,
                  children: [
                    if (_step > 0)
                      OutlinedButton(
                        onPressed: widget.saving
                            ? null
                            : () => _goToStep(_step - 1),
                        child: Text(tr('Back')),
                      ),
                    if (_step < _stepTitles.length - 1 &&
                        widget.canEdit &&
                        widget.hasChanges)
                      OutlinedButton(
                        onPressed: widget.saving
                            ? null
                            : () => unawaited(widget.onSave()),
                        child: Text(tr('Save changes')),
                      ),
                    Expanded(
                      child: _step < _stepTitles.length - 1
                          ? GradientButton(
                              tr('Continue'),
                              widget.saving ? null : () => _goToStep(_step + 1),
                            )
                          : GradientButton(
                              tr('Save & Finish'),
                              widget.canEdit &&
                                      widget.hasChanges &&
                                      !widget.saving
                                  ? () => unawaited(widget.onSave())
                                  : null,
                              busy: widget.saving,
                            ),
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
}
