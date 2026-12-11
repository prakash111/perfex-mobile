import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme.dart';
import '../../core/session.dart';
import '../../shared/app_scaffold.dart';
import '../../shared/record_inputs.dart';
import '../../shared/surfaces.dart';
import '../../shared/widgets.dart';
import 'mobile_parity_client.dart';
import '../../i18n/app_strings.dart';

/// Maps Heroicon names from Core OnboardingStep definitions to Material icons.
IconData onboardingIconForName(String? iconName) => switch (iconName) {
  'information-circle' => Icons.info_outline,
  'clock' => Icons.schedule_outlined,
  'building-office-2' || 'building-office' => Icons.business_outlined,
  'envelope' => Icons.mail_outline,
  'globe-alt' => Icons.language_outlined,
  'user-group' || 'users' => Icons.groups_outlined,
  'user-plus' => Icons.person_add_outlined,
  'receipt-percent' => Icons.percent_outlined,
  'currency-dollar' => Icons.attach_money_outlined,
  'shield-check' => Icons.verified_user_outlined,
  'document-text' => Icons.description_outlined,
  'photo' => Icons.image_outlined,
  'swatch' => Icons.palette_outlined,
  'hashtag' => Icons.tag_outlined,
  'sparkles' => Icons.auto_awesome_outlined,
  'identification' => Icons.badge_outlined,
  _ => Icons.check_circle_outline,
};

/// Step 1 (Overview): renders the `"What you will set up"` checklist matching
/// Core's `steps/welcome.blade.php`.
class OnboardingWelcomeStepView extends StatelessWidget {
  const OnboardingWelcomeStepView({
    required this.step,
    required this.allSteps,
    super.key,
  });

  final Json step;
  final List<Json> allSteps;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final meta = step['meta'] is Map ? step['meta'] as Map : const {};
    final rawHighlights = meta['highlights'] is List
        ? [
            for (final h in meta['highlights'] as List)
              if (h is Map) Map<String, dynamic>.from(h),
          ]
        : [
            for (final s in allSteps)
              if (s['key'] != 'welcome' && s['key'] != 'finish') s,
          ];
    final heading =
        meta['what_youll_set_up']?.toString() ?? tr('What you will set up');
    final skipNote =
        meta['skip_note']?.toString() ??
        'You can skip optional steps and finish them later from Settings.';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        if (rawHighlights.isNotEmpty) ...[
          Text(
            heading,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          Surface(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              children: [
                for (var i = 0; i < rawHighlights.length; i++) ...[
                  if (i > 0) const Divider(height: 1),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 12,
                      children: [
                        Icon(
                          onboardingIconForName(
                            rawHighlights[i]['icon']?.toString(),
                          ),
                          size: 20,
                          color: colors.primary,
                        ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            spacing: 2,
                            children: [
                              Row(
                                spacing: 6,
                                children: [
                                  Expanded(
                                    child: Text(
                                      rawHighlights[i]['title']?.toString() ??
                                          '',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                  if (rawHighlights[i]['status'] == 'completed')
                                    Pill(tr('Done'), color: zoomTeal),
                                ],
                              ),
                              if ((rawHighlights[i]['description'] ?? '')
                                  .toString()
                                  .isNotEmpty)
                                Text(
                                  rawHighlights[i]['description'].toString(),
                                  style: theme.textTheme.bodySmall,
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
        Text(
          skipNote,
          style: theme.textTheme.bodySmall?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

/// Step 2 (Scheduler): renders the cron command with copy button and live
/// `_last_scheduler_run` status from backend metadata.
class OnboardingSchedulerStepView extends StatelessWidget {
  const OnboardingSchedulerStepView({
    required this.step,
    required this.onRefresh,
    this.busy = false,
    super.key,
  });

  final Json step;
  final VoidCallback onRefresh;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final meta = step['meta'] is Map ? step['meta'] as Map : const {};
    final cronEntry =
        meta['cron_entry']?.toString() ??
        '* * * * * php artisan schedule:run >> /dev/null 2>&1';
    final isRunning =
        meta['is_running'] == true || step['already_completed'] == true;
    final lastRunText =
        meta['last_run_human']?.toString() ??
        (isRunning
            ? 'Scheduler is active.'
            : 'The scheduler has not run yet. This updates once the cron entry runs it.');
    final bodyText =
        meta['body']?.toString() ??
        'Scheduled tasks only run when the server calls the scheduler every minute. Add this cron entry using the same user as the web server:';
    final helpText =
        meta['help']?.toString() ??
        'Some hosts need the full path to the PHP binary.';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        Surface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              Text(bodyText, style: theme.textTheme.bodyMedium),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: colors.surfaceContainerHighest.withValues(alpha: .45),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: colors.outline.withValues(alpha: .4),
                  ),
                ),
                child: Row(
                  spacing: 8,
                  children: [
                    Expanded(
                      child: SelectableText(
                        cronEntry,
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 12,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: tr('Copy cron command'),
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: cronEntry));
                        toast(context, tr('Cron command copied.'));
                      },
                      icon: const Icon(Icons.copy_outlined, size: 18),
                    ),
                  ],
                ),
              ),
              Row(
                spacing: 8,
                children: [
                  Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: isRunning ? zoomTeal : zoomAmber,
                      shape: BoxShape.circle,
                    ),
                  ),
                  Expanded(
                    child: Text(
                      lastRunText,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontWeight: isRunning
                            ? FontWeight.w700
                            : FontWeight.w500,
                      ),
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: busy ? null : onRefresh,
                    icon: const Icon(Icons.refresh, size: 16),
                    label: Text(tr('Check status')),
                  ),
                ],
              ),
              Text(
                helpText,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Step 4 (Email): configures mail driver credentials, From email & name,
/// disconnect, and test email sending matching `Core\Settings\MailSettings`.
class OnboardingMailStepView extends StatefulWidget {
  const OnboardingMailStepView({
    required this.session,
    required this.step,
    required this.onUpdated,
    super.key,
  });

  final Session session;
  final Json step;
  final ValueChanged<Json> onUpdated;

  @override
  State<OnboardingMailStepView> createState() => _OnboardingMailStepViewState();
}

class _OnboardingMailStepViewState extends State<OnboardingMailStepView> {
  final Map<String, TextEditingController> _driverCtrls = {};
  late final TextEditingController _fromEmailCtrl;
  late final TextEditingController _fromNameCtrl;
  late final TextEditingController _testEmailCtrl;
  String _selectedDriver = '';
  bool _savingMail = false;
  bool _sendingTest = false;
  String? _statusMessage;
  String? _error;

  Map get _meta => widget.step['meta'] is Map
      ? widget.step['meta'] as Map
      : const <String, dynamic>{};

  List<Json> get _drivers => [
    for (final d in (_meta['available_drivers'] as List? ?? const []))
      if (d is Map) Map<String, dynamic>.from(d),
  ];

  @override
  void initState() {
    super.initState();
    _fromEmailCtrl = TextEditingController(
      text: _meta['from_email']?.toString() ?? '',
    );
    _fromNameCtrl = TextEditingController(
      text: _meta['from_name']?.toString() ?? '',
    );
    _testEmailCtrl = TextEditingController();
    _syncDriverSelection();
  }

  @override
  void didUpdateWidget(covariant OnboardingMailStepView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.step != widget.step) {
      final serverFromEmail = _meta['from_email']?.toString() ?? '';
      final serverFromName = _meta['from_name']?.toString() ?? '';
      if (_fromEmailCtrl.text.isEmpty && serverFromEmail.isNotEmpty) {
        _fromEmailCtrl.text = serverFromEmail;
      }
      if (_fromNameCtrl.text.isEmpty && serverFromName.isNotEmpty) {
        _fromNameCtrl.text = serverFromName;
      }
      _syncDriverSelection();
    }
  }

  void _syncDriverSelection() {
    final configured = _meta['configured_driver']?.toString() ?? '';
    final drivers = _drivers;
    if (_selectedDriver.isEmpty) {
      _selectedDriver = configured.isNotEmpty
          ? configured
          : (drivers.isNotEmpty ? drivers.first['key']?.toString() ?? '' : '');
    }
    for (final d in drivers) {
      for (final f in (d['fields'] as List? ?? const [])) {
        if (f is! Map) continue;
        final key = f['key']?.toString() ?? '';
        if (key.isEmpty) continue;
        _driverCtrls.putIfAbsent(
          key,
          () => TextEditingController(text: f['value']?.toString() ?? ''),
        );
      }
    }
  }

  @override
  void dispose() {
    _fromEmailCtrl.dispose();
    _fromNameCtrl.dispose();
    _testEmailCtrl.dispose();
    for (final c in _driverCtrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _saveMail() async {
    setState(() {
      _savingMail = true;
      _error = null;
      _statusMessage = null;
    });
    try {
      final sendsWithEnv =
          _meta['sends_with_environment'] == true &&
          (_meta['configured_driver'] == null ||
              _meta['configured_driver'].toString().isEmpty);
      final selectedDriverDef = _drivers
          .where((d) => d['key']?.toString() == _selectedDriver)
          .firstOrNull;
      final driverSettings = <String, dynamic>{};
      if (!sendsWithEnv && selectedDriverDef != null) {
        for (final f in (selectedDriverDef['fields'] as List? ?? const [])) {
          if (f is! Map) continue;
          final key = f['key']?.toString() ?? '';
          if (key.isEmpty) continue;
          driverSettings[key] = _driverCtrls[key]?.text.trim() ?? '';
        }
      }
      final updated = await MobileParityClient(widget.session)
          .saveOnboardingMail({
            if (!sendsWithEnv && _selectedDriver.isNotEmpty)
              'driver': _selectedDriver,
            if (driverSettings.isNotEmpty) 'settings': driverSettings,
            if (_fromEmailCtrl.text.trim().isNotEmpty)
              'from_email': _fromEmailCtrl.text.trim(),
            if (_fromNameCtrl.text.trim().isNotEmpty)
              'from_name': _fromNameCtrl.text.trim(),
          });
      if (!mounted) return;
      setState(() {
        _savingMail = false;
        _statusMessage = 'Email settings saved.';
      });
      widget.onUpdated(updated);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _savingMail = false;
        _error = errorText(e);
      });
    }
  }

  Future<void> _disconnect() async {
    setState(() {
      _savingMail = true;
      _error = null;
    });
    try {
      final updated = await MobileParityClient(
        widget.session,
      ).disconnectOnboardingMail();
      if (!mounted) return;
      setState(() => _savingMail = false);
      widget.onUpdated(updated);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _savingMail = false;
        _error = errorText(e);
      });
    }
  }

  Future<void> _sendTest() async {
    final target = _testEmailCtrl.text.trim();
    if (target.isEmpty) {
      setState(() => _error = tr('Enter an email address for the test email.'));
      return;
    }
    setState(() {
      _sendingTest = true;
      _error = null;
      _statusMessage = null;
    });
    try {
      final res = await MobileParityClient(
        widget.session,
      ).sendOnboardingTestMail(target);
      if (!mounted) return;
      setState(() {
        _sendingTest = false;
        _statusMessage = res['message']?.toString() ?? 'Test email sent.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _sendingTest = false;
        _error = errorText(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final configured =
        _meta['configured'] == true || widget.step['already_completed'] == true;
    final configuredDriver = _meta['configured_driver']?.toString();
    final sendsWithEnv =
        _meta['sends_with_environment'] == true &&
        (configuredDriver == null || configuredDriver.isEmpty);
    final statusText =
        _meta['status_text']?.toString() ??
        (configured
            ? 'Mail delivery is configured.'
            : 'Mail is not configured yet.');
    final driverDef = _drivers
        .where((d) => d['key']?.toString() == _selectedDriver)
        .firstOrNull;
    final driverFields = [
      for (final f in (driverDef?['fields'] as List? ?? const []))
        if (f is Map) Map<String, dynamic>.from(f),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        Surface(
          child: Row(
            spacing: 10,
            children: [
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  color: configured ? zoomTeal : zoomAmber,
                  shape: BoxShape.circle,
                ),
              ),
              Expanded(
                child: Text(
                  statusText,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              if (configuredDriver != null && configuredDriver.isNotEmpty)
                TextButton(
                  onPressed: _savingMail ? null : _disconnect,
                  child: Text(tr('Disconnect')),
                ),
            ],
          ),
        ),
        if (_error != null)
          Surface(
            child: Text(_error!, style: TextStyle(color: colors.error)),
          ),
        if (_statusMessage != null)
          Surface(
            child: Text(
              _statusMessage!,
              style: const TextStyle(
                color: zoomTeal,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        Surface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              Text(
                tr('Mail Driver & Sender'),
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
              if (!sendsWithEnv && _drivers.isNotEmpty)
                DropdownButtonFormField<String>(
                  initialValue:
                      _drivers.any(
                        (d) => d['key']?.toString() == _selectedDriver,
                      )
                      ? _selectedDriver
                      : null,
                  isExpanded: true,
                  decoration: InputDecoration(labelText: tr('Mail driver *')),
                  items: [
                    for (final d in _drivers)
                      DropdownMenuItem(
                        value: d['key']?.toString() ?? '',
                        child: Text(d['name']?.toString() ?? ''),
                      ),
                  ],
                  onChanged: (v) {
                    if (v != null) setState(() => _selectedDriver = v);
                  },
                ),
              if (!sendsWithEnv)
                for (final f in driverFields)
                  TextField(
                    controller: _driverCtrls[f['key']?.toString() ?? ''],
                    obscureText: f['type'] == 'password',
                    keyboardType: f['type'] == 'number'
                        ? TextInputType.number
                        : TextInputType.text,
                    decoration: InputDecoration(
                      labelText: f['required'] == true
                          ? '${f['label']} *'
                          : f['label']?.toString(),
                      helperText: f['secret_stored'] == true
                          ? tr(
                              'Saved on server (leave blank to keep existing).',
                            )
                          : null,
                    ),
                  ),
              TextField(
                controller: _fromEmailCtrl,
                enabled: !sendsWithEnv,
                keyboardType: TextInputType.emailAddress,
                decoration: InputDecoration(
                  labelText: sendsWithEnv
                      ? tr('From email (environment)')
                      : tr('From email *'),
                  hintText: tr('noreply@yourcompany.com'),
                ),
              ),
              TextField(
                controller: _fromNameCtrl,
                decoration: InputDecoration(
                  labelText: tr('From name *'),
                  hintText: tr('Acme CRM'),
                ),
              ),
              FilledButton.tonalIcon(
                onPressed: _savingMail ? null : _saveMail,
                icon: _savingMail
                    ? const SizedBox.square(
                        dimension: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.save_outlined, size: 18),
                label: Text(tr('Save Email Settings')),
              ),
            ],
          ),
        ),
        if (configured)
          Surface(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 10,
              children: [
                Text(
                  tr('Send Test Email'),
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                Row(
                  spacing: 8,
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _testEmailCtrl,
                        keyboardType: TextInputType.emailAddress,
                        decoration: InputDecoration(
                          labelText: tr('Test recipient email'),
                          hintText: tr('you@example.com'),
                        ),
                      ),
                    ),
                    FilledButton(
                      onPressed: _sendingTest ? null : _sendTest,
                      child: _sendingTest
                          ? const SizedBox.square(
                              dimension: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Text(tr('Send')),
                    ),
                  ],
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Step 6 (Teams): interactive team list with manager, member count, create &
/// edit sheets matching `onboarding/livewire/teams.blade.php`.
class OnboardingTeamsStepView extends StatelessWidget {
  const OnboardingTeamsStepView({
    required this.session,
    required this.step,
    required this.onUpdated,
    super.key,
  });

  final Session session;
  final Json step;
  final ValueChanged<Json> onUpdated;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final meta = step['meta'] is Map ? step['meta'] as Map : const {};
    final teams = [
      for (final t in (meta['teams'] as List? ?? const []))
        if (t is Map) Map<String, dynamic>.from(t),
    ];
    final users = [
      for (final u in (meta['users'] as List? ?? const []))
        if (u is Map) Map<String, dynamic>.from(u),
    ];
    final inviteNote =
        meta['invite_note']?.toString() ??
        'Users you invite in the next step join the teams chosen on their invitation.';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        Surface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 10,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      tr('Workspace Teams'),
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                  FilledButton.tonalIcon(
                    onPressed: () async {
                      final updated = await showAppSheet<Json>(
                        context: context,
                        builder: (_) =>
                            _TeamEditorSheet(session: session, users: users),
                      );
                      if (updated != null) onUpdated(updated);
                    },
                    icon: const Icon(Icons.add, size: 16),
                    label: Text(tr('Add team')),
                  ),
                ],
              ),
              if (teams.isEmpty)
                Text(
                  tr(
                    'No teams created yet. Add a team with a manager and members.',
                  ),
                  style: theme.textTheme.bodySmall,
                )
              else
                for (final team in teams)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: theme.colorScheme.outline.withValues(alpha: .3),
                      ),
                    ),
                    child: Row(
                      spacing: 8,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            spacing: 3,
                            children: [
                              Row(
                                spacing: 6,
                                children: [
                                  Expanded(
                                    child: Text(
                                      team['name']?.toString() ?? tr('Team'),
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                  if (team['is_default'] == true)
                                    Pill(tr('Default'), color: zoomTeal),
                                ],
                              ),
                              Text(
                                [
                                  if ((team['manager_name'] ?? '')
                                      .toString()
                                      .isNotEmpty)
                                    tr('Manager: {0}', [team['manager_name']]),
                                  tr('{0} member(s)', [
                                    team['members_count'] ?? 0,
                                  ]),
                                ].join(' · '),
                                style: theme.textTheme.bodySmall,
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: tr('Edit team'),
                          onPressed: () async {
                            final updated = await showAppSheet<Json>(
                              context: context,
                              builder: (_) => _TeamEditorSheet(
                                session: session,
                                users: users,
                                existing: team,
                              ),
                            );
                            if (updated != null) onUpdated(updated);
                          },
                          icon: const Icon(Icons.edit_outlined, size: 18),
                        ),
                      ],
                    ),
                  ),
            ],
          ),
        ),
        Text(
          inviteNote,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

class _TeamEditorSheet extends StatefulWidget {
  const _TeamEditorSheet({
    required this.session,
    required this.users,
    this.existing,
  });

  final Session session;
  final List<Json> users;
  final Json? existing;

  @override
  State<_TeamEditorSheet> createState() => _TeamEditorSheetState();
}

class _TeamEditorSheetState extends State<_TeamEditorSheet> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _descCtrl;
  late int? _managerId;
  late final Set<int> _memberIds;
  late bool _isDefault;
  bool _busy = false;
  String? _error;

  bool get _isEdit => widget.existing != null && widget.existing!['id'] != null;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(
      text: widget.existing?['name']?.toString() ?? '',
    );
    _descCtrl = TextEditingController(
      text: widget.existing?['description']?.toString() ?? '',
    );
    _managerId =
        int.tryParse(widget.existing?['user_id']?.toString() ?? '') ??
        (widget.users.isNotEmpty
            ? int.tryParse(widget.users.first['id'].toString())
            : null);
    _memberIds = {
      for (final m in (widget.existing?['member_ids'] as List? ?? const []))
        if (int.tryParse(m.toString()) != null) int.parse(m.toString()),
    };
    _isDefault = widget.existing?['is_default'] == true;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _descCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      setState(() => _error = tr('Enter a team name.'));
      return;
    }
    if (_managerId == null) {
      setState(() => _error = tr('Select a team manager.'));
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
        'description': _descCtrl.text.trim(),
        'user_id': _managerId,
        'members': _memberIds.toList(),
        'is_default': _isDefault,
      };
      final updated = _isEdit
          ? await client.updateOnboardingTeam(
              int.parse(widget.existing!['id'].toString()),
              payload,
            )
          : await client.createOnboardingTeam(payload);
      if (mounted) Navigator.of(context).pop(updated);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = errorText(e);
        });
      }
    }
  }

  Future<void> _delete() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final id = int.parse(widget.existing!['id'].toString());
      final updated = await MobileParityClient(
        widget.session,
      ).deleteOnboardingTeam(id);
      if (mounted) Navigator.of(context).pop(updated);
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
    final mgrName =
        widget.users
            .where((u) => int.tryParse(u['id'].toString()) == _managerId)
            .firstOrNull?['name']
            ?.toString() ??
        'Select manager';

    return AppSheetFrame(
      title: _isEdit ? tr('Edit Team') : tr('Add Team'),
      subtitle: tr('Assign a manager and members to this team.'),
      icon: Icons.groups_outlined,
      footer: Row(
        spacing: 10,
        children: [
          if (_isEdit && !_isDefault)
            OutlinedButton(
              onPressed: _busy ? null : _delete,
              child: Text(tr('Delete')),
            ),
          Expanded(
            child: FilledButton(
              onPressed: _busy ? null : _submit,
              child: _busy
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text(_isEdit ? tr('Save team') : tr('Create team')),
            ),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          TextField(
            controller: _nameCtrl,
            decoration: InputDecoration(
              labelText: tr('Team name *'),
              hintText: tr('e.g. Sales Team'),
            ),
          ),
          TextField(
            controller: _descCtrl,
            decoration: InputDecoration(
              labelText: tr('Description (optional)'),
            ),
          ),
          InkWell(
            onTap: _busy || widget.users.isEmpty
                ? null
                : () async {
                    final picked = await pickRecord(
                      context,
                      title: tr('Select team manager'),
                      selected: _managerId,
                      load: (q) async => widget.users
                          .where(
                            (u) =>
                                q.trim().isEmpty ||
                                (u['name'] ?? '')
                                    .toString()
                                    .toLowerCase()
                                    .contains(q.trim().toLowerCase()),
                          )
                          .toList(),
                    );
                    if (picked != null && mounted) {
                      setState(
                        () => _managerId = int.tryParse(
                          optionValue(picked)?.toString() ?? '',
                        ),
                      );
                    }
                  },
            child: InputDecorator(
              decoration: InputDecoration(
                labelText: tr('Team manager *'),
                suffixIcon: const Icon(Icons.chevron_right),
              ),
              child: Text(mgrName),
            ),
          ),
          if (widget.users.isNotEmpty) ...[
            Text(
              tr('Team members'),
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final u in widget.users)
                  FilterChip(
                    label: Text(u['name']?.toString() ?? tr('User')),
                    selected: _memberIds.contains(
                      int.tryParse(u['id'].toString()),
                    ),
                    onSelected: _busy
                        ? null
                        : (selected) {
                            final id = int.tryParse(u['id'].toString());
                            if (id == null) return;
                            setState(() {
                              if (selected) {
                                _memberIds.add(id);
                              } else {
                                _memberIds.remove(id);
                              }
                            });
                          },
                  ),
              ],
            ),
          ],
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: Text(tr('Default team')),
            value: _isDefault,
            onChanged: _busy ? null : (v) => setState(() => _isDefault = v),
          ),
          if (_error != null)
            Text(
              _error!,
              style: TextStyle(
                color: Theme.of(context).colorScheme.error,
                fontSize: 12,
              ),
            ),
        ],
      ),
    );
  }
}

/// Step 7 (Invite users): sends email/role/team invitations and lists pending
/// invitations with delete support matching `onboarding/livewire/invitations.blade.php`.
class OnboardingInviteStepView extends StatefulWidget {
  const OnboardingInviteStepView({
    required this.session,
    required this.step,
    required this.onUpdated,
    super.key,
  });

  final Session session;
  final Json step;
  final ValueChanged<Json> onUpdated;

  @override
  State<OnboardingInviteStepView> createState() =>
      _OnboardingInviteStepViewState();
}

class _OnboardingInviteStepViewState extends State<OnboardingInviteStepView> {
  final TextEditingController _emailsCtrl = TextEditingController();
  final Set<String> _selectedRoles = {};
  final Set<int> _selectedTeams = {};
  bool _accessApi = true;
  bool _sending = false;
  String? _statusMessage;
  String? _error;

  Map get _meta => widget.step['meta'] is Map
      ? widget.step['meta'] as Map
      : const <String, dynamic>{};

  @override
  void dispose() {
    _emailsCtrl.dispose();
    super.dispose();
  }

  Future<void> _sendInvite() async {
    final emails = _emailsCtrl.text
        .split(RegExp(r'[\s,;]+'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    if (emails.isEmpty) {
      setState(() => _error = tr('Enter one or more email addresses.'));
      return;
    }
    setState(() {
      _sending = true;
      _statusMessage = null;
      _error = null;
    });
    try {
      final updated = await MobileParityClient(widget.session)
          .sendOnboardingInvitation({
            'emails': emails,
            'roles': _selectedRoles.toList(),
            'teams': _selectedTeams.toList(),
            'access_api': _accessApi,
          });
      if (!mounted) return;
      _emailsCtrl.clear();
      setState(() {
        _sending = false;
        _statusMessage = 'Invitation(s) sent.';
      });
      widget.onUpdated(updated);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _sending = false;
        _error = errorText(e);
      });
    }
  }

  Future<void> _deleteInvite(int id) async {
    try {
      final updated = await MobileParityClient(
        widget.session,
      ).deleteOnboardingInvitation(id);
      if (mounted) widget.onUpdated(updated);
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final invitations = [
      for (final i in (_meta['invitations'] as List? ?? const []))
        if (i is Map) Map<String, dynamic>.from(i),
    ];
    final roles = [
      for (final r in (_meta['available_roles'] as List? ?? const []))
        if (r is Map) Map<String, dynamic>.from(r),
    ];
    final teams = [
      for (final t in (_meta['available_teams'] as List? ?? const []))
        if (t is Map) Map<String, dynamic>.from(t),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        Surface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              Text(
                tr('Invite Team Members'),
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
              TextField(
                controller: _emailsCtrl,
                minLines: 2,
                maxLines: 3,
                keyboardType: TextInputType.emailAddress,
                decoration: InputDecoration(
                  labelText: tr('Email address(es) *'),
                  hintText: tr('alex@company.com, sam@company.com'),
                  helperText: tr(
                    'Separate multiple emails with commas or spaces.',
                  ),
                ),
              ),
              if (roles.isNotEmpty) ...[
                Text(
                  tr('Roles'),
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    for (final role in roles)
                      FilterChip(
                        label: Text(role['label']?.toString() ?? ''),
                        selected: _selectedRoles.contains(
                          role['value']?.toString(),
                        ),
                        onSelected: (selected) {
                          final val = role['value']?.toString();
                          if (val == null) return;
                          setState(() {
                            if (selected) {
                              _selectedRoles.add(val);
                            } else {
                              _selectedRoles.remove(val);
                            }
                          });
                        },
                      ),
                  ],
                ),
              ],
              if (teams.isNotEmpty) ...[
                Text(
                  tr('Teams'),
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    for (final t in teams)
                      FilterChip(
                        label: Text(t['name']?.toString() ?? ''),
                        selected: _selectedTeams.contains(
                          int.tryParse(t['id'].toString()),
                        ),
                        onSelected: (selected) {
                          final id = int.tryParse(t['id'].toString());
                          if (id == null) return;
                          setState(() {
                            if (selected) {
                              _selectedTeams.add(id);
                            } else {
                              _selectedTeams.remove(id);
                            }
                          });
                        },
                      ),
                  ],
                ),
              ],
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                title: Text(tr('API / mobile access')),
                value: _accessApi,
                onChanged: (v) => setState(() => _accessApi = v),
              ),
              if (_error != null)
                Text(
                  _error!,
                  style: TextStyle(
                    color: theme.colorScheme.error,
                    fontSize: 12,
                  ),
                ),
              if (_statusMessage != null)
                Text(
                  _statusMessage!,
                  style: const TextStyle(
                    color: zoomTeal,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              FilledButton.tonalIcon(
                onPressed: _sending ? null : _sendInvite,
                icon: _sending
                    ? const SizedBox.square(
                        dimension: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.send_outlined, size: 18),
                label: Text(tr('Send invitations')),
              ),
            ],
          ),
        ),
        if (invitations.isNotEmpty)
          Surface(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 8,
              children: [
                Text(
                  tr('Invitations sent'),
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                for (final inv in invitations)
                  Row(
                    spacing: 8,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: 2,
                          children: [
                            Text(
                              inv['email']?.toString() ?? '',
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            if ((inv['roles'] as List? ?? const []).isNotEmpty)
                              Text(
                                (inv['roles'] as List).join(', '),
                                style: theme.textTheme.bodySmall,
                              ),
                          ],
                        ),
                      ),
                      if (inv['expired'] == true)
                        Pill(tr('Expired'), color: zoomAmber)
                      else if ((inv['created_human'] ?? '')
                          .toString()
                          .isNotEmpty)
                        Text(
                          inv['created_human'].toString(),
                          style: theme.textTheme.bodySmall,
                        ),
                      IconButton(
                        tooltip: tr('Delete invitation'),
                        onPressed: () {
                          final id = int.tryParse(inv['id'].toString());
                          if (id != null) _deleteInvite(id);
                        },
                        icon: const Icon(Icons.delete_outline, size: 18),
                      ),
                    ],
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Step 9 (Finish): displays post-setup recommendations matching
/// `onboarding/steps/finish.blade.php`.
class OnboardingFinishStepView extends StatelessWidget {
  const OnboardingFinishStepView({required this.step, super.key});

  final Json step;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final meta = step['meta'] is Map ? step['meta'] as Map : const {};
    final body =
        meta['body']?.toString() ??
        'The settings from this setup are saved and can be changed at any time in Settings.';
    final nextActions = [
      for (final a in (meta['next_actions'] as List? ?? const []))
        if (a is Map) Map<String, dynamic>.from(a),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        Surface(child: Text(body, style: theme.textTheme.bodyMedium)),
        if (nextActions.isNotEmpty) ...[
          Text(
            tr('Next steps'),
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          for (final action in nextActions)
            Surface(
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () {
                  final dest = action['destination']?.toString() ?? '';
                  switch (dest) {
                    case 'users':
                      context.push('/ext/parity/users');
                    case 'invoice-numbering':
                      context.push('/admin/settings/invoices');
                    case 'contacts':
                      context.push('/crm/contacts');
                    default:
                      context.push('/more');
                  }
                },
                child: Row(
                  spacing: 12,
                  children: [
                    Icon(
                      onboardingIconForName(action['icon']?.toString()),
                      color: theme.colorScheme.primary,
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 2,
                        children: [
                          Text(
                            action['title']?.toString() ?? '',
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          Text(
                            action['description']?.toString() ?? '',
                            style: theme.textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    const Icon(Icons.chevron_right),
                  ],
                ),
              ),
            ),
        ],
      ],
    );
  }
}
