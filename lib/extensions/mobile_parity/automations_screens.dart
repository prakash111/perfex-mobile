import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/navigation.dart';
import '../../core/session.dart';
import '../../shared/app_link_opener.dart';
import '../../shared/app_scaffold.dart';
import '../../shared/formatters.dart';
import '../../shared/label_resolver.dart';
import '../../shared/surfaces.dart';
import '../../shared/widgets.dart';
import 'mobile_parity_client.dart';
import '../../i18n/app_strings.dart';

class AutomationsListScreen extends StatefulWidget {
  const AutomationsListScreen({
    required this.session,
    this.initialAutomationId,
    this.openCreateOnLaunch = false,
    super.key,
  });

  final Session session;
  final int? initialAutomationId;
  final bool openCreateOnLaunch;

  @override
  State<AutomationsListScreen> createState() => _AutomationsListScreenState();
}

class _AutomationsListScreenState extends State<AutomationsListScreen> {
  List<Json> _items = const [];
  Json? _options;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_init());
  }

  Future<void> _init() async {
    await _load();
    if (!mounted) return;
    if (widget.initialAutomationId != null) {
      await _openDetail(widget.initialAutomationId!);
    } else if (widget.openCreateOnLaunch) {
      await _openWizard(null);
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final client = MobileParityClient(widget.session);
      final res = await Future.wait([
        client.listAutomations(),
        _options == null ? client.automationOptions() : Future.value(_options!),
      ]);
      if (!mounted) return;
      setState(() {
        _items = [
          for (final a in (res[0]['data'] as List? ?? const []))
            if (a is Map) Map<String, dynamic>.from(a),
        ];
        _options = res[1];
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = errorText(e);
        });
      }
    }
  }

  Future<void> _openDetail(int id) async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => AutomationDetailScreen(
          session: widget.session,
          automationId: id,
          options: _options,
        ),
      ),
    );
    if (changed == true && mounted) unawaited(_load());
  }

  Future<void> _openWizard(Json? existing) async {
    final nav =
        rootNavigatorKey.currentState ??
        Navigator.of(context, rootNavigator: true);
    final saved = await nav.push<bool>(
      MaterialPageRoute<bool>(
        settings: RouteSettings(
          name: '/wizard/automations/${existing == null ? 'new' : 'edit'}',
        ),
        builder: (_) => AutomationWizardScreen(
          session: widget.session,
          options: _options ?? const {},
          existing: existing,
        ),
      ),
    );
    if (saved == true && mounted) unawaited(_load());
  }

  @override
  Widget build(BuildContext context) {
    return AppScaffold(
      title: tr('Automations'),
      parentRoute: '/more',
      actions: [
        IconButton(
          tooltip: tr('New Automation'),
          icon: const Icon(Icons.add),
          onPressed: () => _openWizard(null),
        ),
      ],
      body: _loading
          ? const SkeletonList()
          : _error != null
          ? StatePanel(
              tr('Unable to load automations'),
              message: _error,
              action: _load,
            )
          : _items.isEmpty
          ? StatePanel(
              tr('No automations yet'),
              action: () => _openWizard(null),
              label: tr('Create Automation'),
            )
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView.builder(
                padding: const EdgeInsets.all(16),
                itemCount: _items.length,
                itemBuilder: (ctx, i) {
                  final a = _items[i];
                  final enabled = a['enabled'] == true;
                  return RecordTile(
                    title: a['name']?.toString() ?? '',
                    subtitle: tr('{0} · {1} runs', [
                      a['subject_key'] ?? '',
                      a['executions_count'] ?? 0,
                    ]),
                    trailing: Switch(
                      value: enabled,
                      onChanged: (next) async {
                        await MobileParityClient(
                          widget.session,
                        ).toggleAutomation(a['id'] as int, enabled: next);
                        unawaited(_load());
                      },
                    ),
                    onTap: () => _openDetail(a['id'] as int),
                  );
                },
              ),
            ),
    );
  }
}

class AutomationDetailScreen extends StatefulWidget {
  const AutomationDetailScreen({
    required this.session,
    required this.automationId,
    this.options,
    super.key,
  });

  final Session session;
  final int automationId;
  final Json? options;

  @override
  State<AutomationDetailScreen> createState() => _AutomationDetailScreenState();
}

class _AutomationDetailScreenState extends State<AutomationDetailScreen> {
  Json? _automation;
  Json? _testResult;
  bool _loading = true;
  bool _changed = false;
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
      final res = await MobileParityClient(
        widget.session,
      ).getAutomation(widget.automationId);
      if (mounted) {
        setState(() {
          _automation = res;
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

  Future<void> _testRun() async {
    try {
      final res = await MobileParityClient(
        widget.session,
      ).testAutomation(widget.automationId);
      if (mounted) setState(() => _testResult = res);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(errorText(e))));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final a = _automation;
    final editableOnMobile = a?['editable_on_mobile'] != false;
    final webUrl = a?['edit_on_web_url']?.toString();
    return AppScaffold(
      title: a?['name']?.toString() ?? tr('Automation'),
      parentRoute: '/more/ext/parity/automations',
      onBackPressed: () {
        if (Navigator.of(context).canPop()) {
          Navigator.of(context).pop(_changed);
        }
      },
      actions: [
        if (a != null && editableOnMobile)
          IconButton(
            tooltip: tr('Edit Wizard'),
            icon: const Icon(Icons.edit_outlined),
            onPressed: () async {
              final saved = await Navigator.of(context).push<bool>(
                MaterialPageRoute<bool>(
                  builder: (_) => AutomationWizardScreen(
                    session: widget.session,
                    options: widget.options ?? const {},
                    existing: a,
                  ),
                ),
              );
              if (saved == true) {
                _changed = true;
                unawaited(_load());
              }
            },
          ),
      ],
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? StatePanel(
              tr('Unable to load automation'),
              message: _error,
              action: _load,
            )
          : a == null
          ? StatePanel(tr('Automation not found'))
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Surface(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 8,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              a['name']?.toString() ?? '',
                              style: Theme.of(context).textTheme.titleMedium
                                  ?.copyWith(fontWeight: FontWeight.w800),
                            ),
                          ),
                          Switch(
                            value: a['enabled'] == true,
                            onChanged: (v) async {
                              await MobileParityClient(
                                widget.session,
                              ).toggleAutomation(
                                widget.automationId,
                                enabled: v,
                              );
                              _changed = true;
                              unawaited(_load());
                            },
                          ),
                        ],
                      ),
                      if ((a['description'] ?? '').toString().isNotEmpty)
                        Text(a['description'].toString()),
                      Text(
                        tr('Module: {0} · Runs: {1}', [
                          a['subject_key'] ?? '',
                          a['executions_count'] ?? 0,
                        ]),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  spacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: _testRun,
                      icon: const Icon(Icons.play_arrow_outlined),
                      label: Text(tr('Dry-Run Test')),
                    ),
                    if (!editableOnMobile && webUrl != null)
                      OutlinedButton.icon(
                        onPressed: () => unawaited(
                          AppLinkOpener.openUrl(
                            context,
                            widget.session,
                            Uri.parse(webUrl),
                            title: a['name']?.toString() ?? tr('Automation'),
                          ),
                        ),
                        icon: const Icon(Icons.tune_outlined),
                        label: Text(tr('Open workflow editor')),
                      ),
                  ],
                ),
                if (_testResult != null) ...[
                  const SizedBox(height: 10),
                  Surface(
                    child: Text(
                      tr('Dry-run {0} ({1} planned actions)', [
                        _testResult!['would_execute'] == true
                            ? 'would execute'
                            : 'would not execute',
                        (_testResult!['actions_planned'] as List? ?? const [])
                            .length,
                      ]),
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                Text(
                  tr('Recent Execution Logs'),
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const SizedBox(height: 6),
                for (final log in (a['logs'] as List? ?? const []))
                  if (log is Map)
                    RecordTile(
                      title: log['message']?.toString() ?? '',
                      subtitle:
                          '${LabelResolver.humanizeKey((log['level'] ?? 'info').toString())} · ${AppDateTimeFormatter.formatRawDate(log['created_at']?.toString(), withTime: true)}',
                    ),
              ],
            ),
    );
  }
}

class AutomationWizardScreen extends StatefulWidget {
  const AutomationWizardScreen({
    required this.session,
    required this.options,
    this.existing,
    super.key,
  });

  final Session session;
  final Json options;
  final Json? existing;

  @override
  State<AutomationWizardScreen> createState() => _AutomationWizardScreenState();
}

class _AutomationWizardScreenState extends State<AutomationWizardScreen> {
  final _nameCtrl = TextEditingController();
  final _descCtrl = TextEditingController();
  String _subjectKey = 'leads';
  String _triggerKey = 'record-created';
  String _actionKey = 'notify-users';
  bool _enabled = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final ex = widget.existing;
    if (ex != null) {
      _nameCtrl.text = ex['name']?.toString() ?? '';
      _descCtrl.text = ex['description']?.toString() ?? '';
      _subjectKey = ex['subject_key']?.toString() ?? _subjectKey;
      _enabled = ex['enabled'] == true;
      final triggers = ex['triggers'] as List? ?? const [];
      if (triggers.isNotEmpty && triggers.first is Map) {
        _triggerKey = triggers.first['key']?.toString() ?? _triggerKey;
      }
      final actions = ex['actions'] as List? ?? const [];
      if (actions.isNotEmpty && actions.first is Map) {
        _actionKey = actions.first['key']?.toString() ?? _actionKey;
      }
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _descCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_nameCtrl.text.trim().isEmpty) {
      setState(() => _error = tr('Name is required.'));
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final client = MobileParityClient(widget.session);
      final payload = <String, dynamic>{
        'name': _nameCtrl.text.trim(),
        'description': _descCtrl.text.trim(),
        'subject_key': _subjectKey,
        'enabled': _enabled,
        'triggers': [
          {'key': _triggerKey, 'data': const <String, dynamic>{}},
        ],
        'conditions': const <Json>[],
        'actions': [
          {'key': _actionKey, 'data': const <String, dynamic>{}},
        ],
      };
      if (widget.existing != null) {
        await client.updateAutomation(widget.existing!['id'] as int, payload);
      } else {
        await client.createAutomation(payload);
      }
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final subjects = [
      for (final s in (widget.options['subjects'] as List? ?? const []))
        if (s is Map) Map<String, dynamic>.from(s),
    ];
    final triggers = [
      for (final t in (widget.options['triggers'] as List? ?? const []))
        if (t is Map) Map<String, dynamic>.from(t),
    ];
    final actions = [
      for (final a in (widget.options['actions'] as List? ?? const []))
        if (a is Map) Map<String, dynamic>.from(a),
    ];

    return AppScaffold(
      title: widget.existing == null
          ? tr('New Automation')
          : tr('Edit Automation'),
      dirty: _nameCtrl.text.trim().isNotEmpty,
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          TextField(
            controller: _nameCtrl,
            decoration: InputDecoration(labelText: tr('Automation Name *')),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _descCtrl,
            decoration: InputDecoration(labelText: tr('Description')),
          ),
          const SizedBox(height: 12),
          if (subjects.isNotEmpty)
            DropdownButtonFormField<String>(
              initialValue: subjects.any((s) => s['key'] == _subjectKey)
                  ? _subjectKey
                  : subjects.first['key'].toString(),
              decoration: InputDecoration(labelText: tr('Module')),
              items: [
                for (final s in subjects)
                  DropdownMenuItem(
                    value: s['key'].toString(),
                    child: Text(s['label'].toString()),
                  ),
              ],
              onChanged: (v) {
                if (v != null) setState(() => _subjectKey = v);
              },
            ),
          const SizedBox(height: 12),
          if (triggers.isNotEmpty)
            DropdownButtonFormField<String>(
              initialValue: triggers.any((t) => t['key'] == _triggerKey)
                  ? _triggerKey
                  : triggers.first['key'].toString(),
              decoration: InputDecoration(labelText: tr('Trigger')),
              items: [
                for (final t in triggers)
                  DropdownMenuItem(
                    value: t['key'].toString(),
                    child: Text(t['name'].toString()),
                  ),
              ],
              onChanged: (v) {
                if (v != null) setState(() => _triggerKey = v);
              },
            ),
          const SizedBox(height: 12),
          if (actions.isNotEmpty)
            DropdownButtonFormField<String>(
              initialValue: actions.any((a) => a['key'] == _actionKey)
                  ? _actionKey
                  : actions.first['key'].toString(),
              decoration: InputDecoration(labelText: tr('Action')),
              items: [
                for (final a in actions)
                  DropdownMenuItem(
                    value: a['key'].toString(),
                    child: Text(a['name'].toString()),
                  ),
              ],
              onChanged: (v) {
                if (v != null) setState(() => _actionKey = v);
              },
            ),
          const SizedBox(height: 12),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(tr('Enabled immediately')),
            value: _enabled,
            onChanged: (v) => setState(() => _enabled = v),
          ),
          const SizedBox(height: 16),
          GradientButton(
            tr('Save Automation'),
            _saving ? null : _save,
            busy: _saving,
          ),
        ],
      ),
    );
  }
}
