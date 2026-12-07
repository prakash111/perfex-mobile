import 'package:dio/dio.dart';
import 'package:flutter/material.dart';

import '../../core/session.dart';
import '../../shared/app_scaffold.dart';
import '../../shared/widgets.dart';
import 'mobile_parity_client.dart';

/// Modal sheet to create, edit, or delete a Deal Pipeline.
Future<Json?> showDealPipelineEditorSheet(
  BuildContext context,
  Session session, {
  Json? existing,
  bool isDefault = false,
  List<Json> moveTargets = const [],
}) => showAppSheet<Json>(
  context: context,
  builder: (_) => _DealPipelineEditorSheet(
    session: session,
    existing: existing,
    isDefault: isDefault,
    moveTargets: moveTargets,
  ),
);

/// Modal sheet to create, edit, or delete a Deal Stage inside a pipeline.
Future<Json?> showDealStageEditorSheet(
  BuildContext context,
  Session session, {
  required int pipelineId,
  Json? existing,
  bool isLastOfPipeline = false,
  List<Json> moveTargets = const [],
}) => showAppSheet<Json>(
  context: context,
  builder: (_) => _DealStageEditorSheet(
    session: session,
    pipelineId: pipelineId,
    existing: existing,
    isLastOfPipeline: isLastOfPipeline,
    moveTargets: moveTargets,
  ),
);

/// Modal sheet to create, edit, or delete a Deal Lost Reason.
Future<Json?> showDealLostReasonEditorSheet(
  BuildContext context,
  Session session, {
  Json? existing,
}) => showAppSheet<Json>(
  context: context,
  builder: (_) =>
      _DealLostReasonEditorSheet(session: session, existing: existing),
);

Future<int?> _pickMoveTargetStageDialog(
  BuildContext context, {
  required String title,
  required List<Json> targets,
}) async {
  if (targets.isEmpty) return null;
  int selectedId =
      int.tryParse(
        (targets.first['id'] ?? targets.first['value']).toString(),
      ) ??
      0;
  return showDialog<int>(
    context: context,
    useRootNavigator: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setModalState) => AlertDialog(
        title: Text(title),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            const Text(
              'Deals are still in it. Choose the stage they move to before it is deleted.',
            ),
            DropdownButtonFormField<int>(
              initialValue: selectedId,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Move deals to'),
              items: [
                for (final t in targets)
                  DropdownMenuItem<int>(
                    value:
                        int.tryParse((t['id'] ?? t['value']).toString()) ?? 0,
                    child: Text(
                      t['label']?.toString() ?? t['name']?.toString() ?? '',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: (next) {
                if (next != null) setModalState(() => selectedId = next);
              },
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
              foregroundColor: Theme.of(ctx).colorScheme.onError,
            ),
            onPressed: () => Navigator.of(ctx).pop(selectedId),
            child: const Text('Move deals & delete'),
          ),
        ],
      ),
    ),
  );
}

class _DealPipelineEditorSheet extends StatefulWidget {
  const _DealPipelineEditorSheet({
    required this.session,
    required this.isDefault,
    required this.moveTargets,
    this.existing,
  });

  final Session session;
  final Json? existing;
  final bool isDefault;
  final List<Json> moveTargets;

  @override
  State<_DealPipelineEditorSheet> createState() =>
      _DealPipelineEditorSheetState();
}

class _DealPipelineEditorSheetState extends State<_DealPipelineEditorSheet> {
  late final TextEditingController _nameCtrl;
  late bool _allowOverride;
  late bool _isDefault;
  bool _withStartingStages = true;
  bool _busy = false;
  String? _error;

  bool get _isEdit => widget.existing != null && widget.existing!['id'] != null;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(
      text: widget.existing?['name']?.toString() ?? '',
    );
    _allowOverride = widget.existing?['allow_probability_override'] == true;
    _isDefault = widget.isDefault;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  Future<void> _delete() async {
    final pipelineId = int.tryParse(widget.existing!['id'].toString()) ?? 0;
    final confirmed = await showAppConfirmDialog(
      context,
      title: 'Delete pipeline?',
      message: 'Delete "${_nameCtrl.text.trim()}"?',
      confirmLabel: 'Delete',
      destructive: true,
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final res = await MobileParityClient(
        widget.session,
      ).deleteDealPipeline(pipelineId);
      if (mounted) Navigator.of(context).pop(res);
    } on DioException catch (e) {
      if (!mounted) return;
      final body = e.response?.data;
      if (e.response?.statusCode == 409 &&
          body is Map &&
          body['code'] == 'deals_present') {
        final eligible = [
          for (final t in widget.moveTargets)
            if (int.tryParse(t['pipeline_id']?.toString() ?? '') != pipelineId)
              t,
        ];
        final targetId = await _pickMoveTargetStageDialog(
          context,
          title: 'Delete pipeline',
          targets: eligible,
        );
        if (targetId == null || !mounted) {
          setState(() => _busy = false);
          return;
        }
        try {
          final movedRes = await MobileParityClient(
            widget.session,
          ).deleteDealPipeline(pipelineId, moveToStageId: targetId);
          if (mounted) Navigator.of(context).pop(movedRes);
        } catch (err) {
          if (mounted) {
            setState(() {
              _busy = false;
              _error = errorText(err);
            });
          }
        }
        return;
      }
      setState(() {
        _busy = false;
        _error = errorText(e);
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = errorText(e);
        });
      }
    }
  }

  Future<void> _save() async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Enter a pipeline name.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final client = MobileParityClient(widget.session);
      final payload = <String, dynamic>{
        'name': name,
        'allow_probability_override': _allowOverride,
        'is_default': _isDefault,
        if (!_isEdit) 'with_starting_stages': _withStartingStages,
      };
      final res = _isEdit
          ? await client.updateDealPipeline(
              int.parse(widget.existing!['id'].toString()),
              payload,
            )
          : await client.createDealPipeline(payload);
      if (mounted) Navigator.of(context).pop(res);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = errorText(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return AppSheetFrame(
      title: _isEdit ? 'Edit pipeline' : 'Add pipeline',
      icon: Icons.view_kanban_outlined,
      footer: Row(
        spacing: 10,
        children: [
          if (_isEdit && !widget.isDefault)
            IconButton(
              tooltip: 'Delete pipeline',
              onPressed: _busy ? null : _delete,
              icon: Icon(Icons.delete_outline, color: colors.error),
            ),
          Expanded(
            child: OutlinedButton(
              onPressed: _busy ? null : () => Navigator.of(context).pop(),
              child: const Text('Cancel'),
            ),
          ),
          Expanded(
            child: FilledButton(
              onPressed: _busy ? null : _save,
              child: Text(_busy ? 'Saving...' : 'Save'),
            ),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          if (_error != null)
            Text(_error!, style: TextStyle(color: colors.error, fontSize: 13)),
          TextFormField(
            controller: _nameCtrl,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(
              labelText: 'Pipeline name *',
              hintText: 'e.g. Enterprise Sales',
            ),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _allowOverride,
            onChanged: _busy ? null : (v) => setState(() => _allowOverride = v),
            title: const Text('Allow probability per deal'),
            subtitle: const Text(
              'Deals in this pipeline may set their own probability instead of their stage\'s.',
            ),
          ),
          if (!widget.isDefault)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _isDefault,
              onChanged: _busy ? null : (v) => setState(() => _isDefault = v),
              title: const Text('Make default pipeline'),
              subtitle: const Text(
                'New deals start in this pipeline unless another is chosen.',
              ),
            ),
          if (!_isEdit)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _withStartingStages,
              onChanged: _busy
                  ? null
                  : (v) => setState(() => _withStartingStages = v),
              title: const Text('Create starting stages'),
              subtitle: const Text(
                'Adds Qualified, Discovery, Proposal sent, and Negotiation.',
              ),
            ),
        ],
      ),
    );
  }
}

class _DealStageEditorSheet extends StatefulWidget {
  const _DealStageEditorSheet({
    required this.session,
    required this.pipelineId,
    required this.isLastOfPipeline,
    required this.moveTargets,
    this.existing,
  });

  final Session session;
  final int pipelineId;
  final Json? existing;
  final bool isLastOfPipeline;
  final List<Json> moveTargets;

  @override
  State<_DealStageEditorSheet> createState() => _DealStageEditorSheetState();
}

class _DealStageEditorSheetState extends State<_DealStageEditorSheet> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _probCtrl;
  late final TextEditingController _rotCtrl;
  bool _busy = false;
  String? _error;

  bool get _isEdit => widget.existing != null && widget.existing!['id'] != null;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(
      text: widget.existing?['name']?.toString() ?? '',
    );
    _probCtrl = TextEditingController(
      text: (widget.existing?['probability'] ?? 50).toString(),
    );
    _rotCtrl = TextEditingController(
      text: widget.existing?['rotting_days']?.toString() ?? '',
    );
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _probCtrl.dispose();
    _rotCtrl.dispose();
    super.dispose();
  }

  Future<void> _delete() async {
    final stageId = int.tryParse(widget.existing!['id'].toString()) ?? 0;
    final confirmed = await showAppConfirmDialog(
      context,
      title: 'Delete stage?',
      message: 'Delete "${_nameCtrl.text.trim()}"?',
      confirmLabel: 'Delete',
      destructive: true,
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final res = await MobileParityClient(
        widget.session,
      ).deleteDealStage(stageId);
      if (mounted) Navigator.of(context).pop(res);
    } on DioException catch (e) {
      if (!mounted) return;
      final body = e.response?.data;
      if (e.response?.statusCode == 409 &&
          body is Map &&
          body['code'] == 'deals_present') {
        final eligible = [
          for (final t in widget.moveTargets)
            if (int.tryParse((t['id'] ?? t['value']).toString()) != stageId) t,
        ];
        final targetId = await _pickMoveTargetStageDialog(
          context,
          title: 'Delete stage',
          targets: eligible,
        );
        if (targetId == null || !mounted) {
          setState(() => _busy = false);
          return;
        }
        try {
          final movedRes = await MobileParityClient(
            widget.session,
          ).deleteDealStage(stageId, moveToStageId: targetId);
          if (mounted) Navigator.of(context).pop(movedRes);
        } catch (err) {
          if (mounted) {
            setState(() {
              _busy = false;
              _error = errorText(err);
            });
          }
        }
        return;
      }
      setState(() {
        _busy = false;
        _error = errorText(e);
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = errorText(e);
        });
      }
    }
  }

  Future<void> _save() async {
    final name = _nameCtrl.text.trim();
    final prob = int.tryParse(_probCtrl.text.trim());
    final rotRaw = _rotCtrl.text.trim();
    final rot = rotRaw.isEmpty ? null : int.tryParse(rotRaw);

    if (name.isEmpty) {
      setState(() => _error = 'Enter a stage name.');
      return;
    }
    if (prob == null || prob < 0 || prob > 100) {
      setState(
        () => _error = 'Probability must be a whole number from 0 to 100.',
      );
      return;
    }
    if (rotRaw.isNotEmpty && (rot == null || rot < 1 || rot > 3650)) {
      setState(() => _error = 'Rotting days must be between 1 and 3650.');
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final client = MobileParityClient(widget.session);
      final payload = <String, dynamic>{
        if (!_isEdit) 'pipeline_id': widget.pipelineId,
        'name': name,
        'probability': prob,
        'rotting_days': rot,
      };
      final res = _isEdit
          ? await client.updateDealStage(
              int.parse(widget.existing!['id'].toString()),
              payload,
            )
          : await client.createDealStage(payload);
      if (mounted) Navigator.of(context).pop(res);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = errorText(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return AppSheetFrame(
      title: _isEdit ? 'Edit stage' : 'Add stage',
      icon: Icons.filter_alt_outlined,
      footer: Row(
        spacing: 10,
        children: [
          if (_isEdit && !widget.isLastOfPipeline)
            IconButton(
              tooltip: 'Delete stage',
              onPressed: _busy ? null : _delete,
              icon: Icon(Icons.delete_outline, color: colors.error),
            ),
          Expanded(
            child: OutlinedButton(
              onPressed: _busy ? null : () => Navigator.of(context).pop(),
              child: const Text('Cancel'),
            ),
          ),
          Expanded(
            child: FilledButton(
              onPressed: _busy ? null : _save,
              child: Text(_busy ? 'Saving...' : 'Save'),
            ),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          if (_error != null)
            Text(_error!, style: TextStyle(color: colors.error, fontSize: 13)),
          TextFormField(
            controller: _nameCtrl,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              labelText: 'Stage name *',
              hintText: 'e.g. Security Review',
            ),
          ),
          Row(
            spacing: 10,
            children: [
              Expanded(
                child: TextFormField(
                  controller: _probCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Probability (%) *',
                    suffixText: '%',
                  ),
                ),
              ),
              Expanded(
                child: TextFormField(
                  controller: _rotCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Rotting days',
                    hintText: 'Never rot',
                  ),
                ),
              ),
            ],
          ),
          Text(
            'Deals idle longer than Rotting days highlight on the board when rotting is enabled.',
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

class _DealLostReasonEditorSheet extends StatefulWidget {
  const _DealLostReasonEditorSheet({required this.session, this.existing});

  final Session session;
  final Json? existing;

  @override
  State<_DealLostReasonEditorSheet> createState() =>
      _DealLostReasonEditorSheetState();
}

class _DealLostReasonEditorSheetState
    extends State<_DealLostReasonEditorSheet> {
  late final TextEditingController _nameCtrl;
  bool _busy = false;
  String? _error;

  bool get _isEdit => widget.existing != null && widget.existing!['id'] != null;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(
      text: widget.existing?['name']?.toString() ?? '',
    );
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  Future<void> _delete() async {
    final confirmed = await showAppConfirmDialog(
      context,
      title: 'Delete lost reason?',
      message: 'Delete "${_nameCtrl.text.trim()}"?',
      confirmLabel: 'Delete',
      destructive: true,
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final res = await MobileParityClient(
        widget.session,
      ).deleteDealLostReason(int.parse(widget.existing!['id'].toString()));
      if (mounted) Navigator.of(context).pop(res);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = errorText(e);
        });
      }
    }
  }

  Future<void> _save() async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Enter a lost reason.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final client = MobileParityClient(widget.session);
      final payload = <String, dynamic>{'name': name};
      final res = _isEdit
          ? await client.updateDealLostReason(
              int.parse(widget.existing!['id'].toString()),
              payload,
            )
          : await client.createDealLostReason(payload);
      if (mounted) Navigator.of(context).pop(res);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = errorText(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return AppSheetFrame(
      title: _isEdit ? 'Edit lost reason' : 'Add lost reason',
      icon: Icons.flag_outlined,
      footer: Row(
        spacing: 10,
        children: [
          if (_isEdit)
            IconButton(
              tooltip: 'Delete lost reason',
              onPressed: _busy ? null : _delete,
              icon: Icon(Icons.delete_outline, color: colors.error),
            ),
          Expanded(
            child: OutlinedButton(
              onPressed: _busy ? null : () => Navigator.of(context).pop(),
              child: const Text('Cancel'),
            ),
          ),
          Expanded(
            child: FilledButton(
              onPressed: _busy ? null : _save,
              child: Text(_busy ? 'Saving...' : 'Save'),
            ),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          if (_error != null)
            Text(_error!, style: TextStyle(color: colors.error, fontSize: 13)),
          TextFormField(
            controller: _nameCtrl,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              labelText: 'Reason *',
              hintText: 'e.g. Budget constraints',
            ),
          ),
        ],
      ),
    );
  }
}
