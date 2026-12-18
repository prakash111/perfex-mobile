import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/navigation.dart';
import '../../shared/app_scaffold.dart';
import '../../shared/form_wizard.dart';
import '../../shared/surfaces.dart';
import '../../shared/widgets.dart';
import 'social_ai_controller.dart';
import 'social_scheduler_manifest.dart';

typedef SocialPostSubmitter =
    Future<void> Function({
      required String content,
      required String title,
      required String status,
      required DateTime? scheduledAt,
      required String timezone,
      required List<int> accountIds,
      String? trackUrl,
    });

Future<bool?> openSocialPostWizard(
  BuildContext context, {
  required SocialSchedulerManifest manifest,
  required List<Map<String, dynamic>> accounts,
  SocialAiFetcher? onGenerateAi,
  SocialPostSubmitter? onSubmitPost,
  Map<String, dynamic>? initialPost,
}) {
  return Navigator.of(context, rootNavigator: true).push<bool>(
    MaterialPageRoute<bool>(
      builder: (_) => SocialPostWizardScreen(
        manifest: manifest,
        accounts: accounts,
        onGenerateAi: onGenerateAi,
        onSubmitPost: onSubmitPost,
        initialPost: initialPost,
      ),
    ),
  );
}

class SocialPostWizardScreen extends ConsumerStatefulWidget {
  const SocialPostWizardScreen({
    required this.manifest,
    required this.accounts,
    this.onGenerateAi,
    this.onSubmitPost,
    this.initialPost,
    super.key,
  });

  final SocialSchedulerManifest manifest;
  final List<Map<String, dynamic>> accounts;
  final SocialAiFetcher? onGenerateAi;
  final SocialPostSubmitter? onSubmitPost;
  final Map<String, dynamic>? initialPost;

  @override
  ConsumerState<SocialPostWizardScreen> createState() =>
      _SocialPostWizardScreenState();
}

class _SocialPostWizardScreenState
    extends ConsumerState<SocialPostWizardScreen> {
  late final VoidCallback _releaseBottomNav;
  late final TextEditingController _titleController;
  late final TextEditingController _contentController;
  late final TextEditingController _linkController;
  late final TextEditingController _aiPromptController;

  int _step = 0;
  final Set<int> _selectedAccountIds = <int>{};
  String _targetStatus = 'draft';
  DateTime _scheduledAt = DateTime.now().add(const Duration(hours: 1));
  String _selectedTone = 'professional';
  bool _aiPanelOpen = false;
  bool _submitting = false;
  String? _submitError;

  static const _steps = ['Accounts', 'Content', 'Schedule', 'Review'];

  @override
  void initState() {
    super.initState();
    _releaseBottomNav = bottomNavVisibility.acquire();
    final init = widget.initialPost;
    _titleController = TextEditingController(
      text: (init?['title'] ?? '').toString(),
    );
    _contentController = TextEditingController(
      text: (init?['base_content'] ?? '').toString(),
    );
    _linkController = TextEditingController();
    _aiPromptController = TextEditingController();

    if (init != null && init['status'] != null) {
      final st = init['status'].toString();
      if (const {'draft', 'pending_approval', 'scheduled'}.contains(st)) {
        _targetStatus = st;
      }
    } else if (!widget.manifest.requiresApproval &&
        widget.accounts.isNotEmpty) {
      _targetStatus = 'scheduled';
    }
  }

  @override
  void dispose() {
    _titleController.dispose();
    _contentController.dispose();
    _linkController.dispose();
    _aiPromptController.dispose();
    _releaseBottomNav();
    super.dispose();
  }

  int? get _tightestCharLimit {
    final limits = widget.manifest.platformCharLimits;
    if (limits.isEmpty) return null;
    int? minLimit;
    for (final acc in widget.accounts) {
      final id = int.tryParse(acc['id']?.toString() ?? '');
      if (id == null || !_selectedAccountIds.contains(id)) continue;
      final provider = (acc['provider'] ?? '').toString().toLowerCase();
      final lim = limits[provider];
      if (lim != null && (minLimit == null || lim < minLimit)) {
        minLimit = lim;
      }
    }
    return minLimit;
  }

  List<String> get _selectedNetworks {
    final nets = <String>[];
    for (final acc in widget.accounts) {
      final id = int.tryParse(acc['id']?.toString() ?? '');
      if (id != null && _selectedAccountIds.contains(id)) {
        nets.add((acc['provider'] ?? '').toString());
      }
    }
    return nets;
  }

  Future<void> _runAi(String action) async {
    final fetcher =
        widget.onGenerateAi ??
        (
          String prompt,
          String tone, {
          String action = 'generate',
          String content = '',
          List<String> networks = const [],
          int? maxChars,
        }) async {
          if (action == 'correct') return content;
          return '[$tone] $prompt';
        };

    await ref
        .read(socialAiCaptionProvider.notifier)
        .run(
          action: action,
          prompt: _aiPromptController.text,
          content: _contentController.text,
          tone: _selectedTone,
          fetcher: fetcher,
          networks: _selectedNetworks,
          maxChars: _tightestCharLimit,
        );
  }

  Future<void> _submit() async {
    if (_submitting) return;
    final content = _contentController.text.trim();
    if (content.isEmpty) {
      setState(() => _submitError = 'Please enter post content.');
      return;
    }
    if (_targetStatus != 'draft' && _selectedAccountIds.isEmpty) {
      setState(() => _submitError = 'Select at least one connected account.');
      return;
    }

    setState(() {
      _submitting = true;
      _submitError = null;
    });

    try {
      if (widget.onSubmitPost != null) {
        await widget.onSubmitPost!(
          content: content,
          title: _titleController.text.trim(),
          status: _targetStatus,
          scheduledAt: _targetStatus == 'scheduled' ? _scheduledAt : null,
          timezone: widget.manifest.timezone,
          accountIds: _selectedAccountIds.toList(),
          trackUrl: _linkController.text.trim().isEmpty
              ? null
              : _linkController.text.trim(),
        );
      }
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _submitError = 'Could not save post. Please check details and retry.';
      });
    } finally {
      if (mounted) {
        setState(() => _submitting = false);
      }
    }
  }

  String get _submitLabel => switch (_targetStatus) {
    'publish_now' => 'Publish Now',
    'scheduled' => 'Schedule Post',
    'pending_approval' => 'Submit for Approval',
    _ => 'Save Draft',
  };

  @override
  Widget build(BuildContext context) {
    final aiState = ref.watch(socialAiCaptionProvider);

    return AppScaffold(
      title: widget.initialPost == null ? 'New Post' : 'Edit Post',
      body: FormWizard(
        steps: _steps,
        index: _step,
        onBack: _step > 0 ? () => setState(() => _step--) : null,
        onNext: _step < _steps.length - 1
            ? () => setState(() => _step++)
            : null,
        actions: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: Row(
              children: [
                if (_step > 0)
                  OutlinedButton(
                    onPressed: _submitting
                        ? null
                        : () => setState(() => _step--),
                    child: const Text('Back'),
                  ),
                const Spacer(),
                if (_step < _steps.length - 1)
                  FilledButton(
                    onPressed: () => setState(() => _step++),
                    child: const Text('Next'),
                  )
                else
                  FilledButton(
                    key: const Key('social_wizard_submit_btn'),
                    onPressed: _submitting ? null : _submit,
                    child: _submitting
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Text(_submitLabel),
                  ),
              ],
            ),
          ),
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: switch (_step) {
            0 => _buildAccountsStep(context),
            1 => _buildContentStep(context, aiState),
            2 => _buildScheduleStep(context),
            _ => _buildReviewStep(context),
          },
        ),
      ),
    );
  }

  Widget _buildAccountsStep(BuildContext context) {
    if (widget.accounts.isEmpty) {
      return const StatePanel(
        'No connected accounts yet',
        icon: Icons.link_off_outlined,
        message:
            'Connect social accounts in Web Admin → Social Scheduler → Accounts. You can still save a draft.',
      );
    }

    final limit = _tightestCharLimit;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (limit != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Pill('Max $limit characters'),
            ),
          ),
        for (final acc in widget.accounts)
          Builder(
            builder: (context) {
              final id = int.tryParse(acc['id']?.toString() ?? '') ?? 0;
              final selected = _selectedAccountIds.contains(id);
              final provider = (acc['provider'] ?? '').toString();
              final name = (acc['name'] ?? provider).toString();
              final handle = (acc['handle'] ?? '').toString();
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Surface(
                  padding: EdgeInsets.zero,
                  child: CheckboxListTile(
                    value: selected,
                    title: Text('$name (${provider.toUpperCase()})'),
                    subtitle: handle.isNotEmpty ? Text(handle) : null,
                    onChanged: (val) {
                      setState(() {
                        if (val == true) {
                          _selectedAccountIds.add(id);
                        } else {
                          _selectedAccountIds.remove(id);
                        }
                      });
                    },
                  ),
                ),
              );
            },
          ),
      ],
    );
  }

  Widget _buildContentStep(BuildContext context, SocialAiCaptionState aiState) {
    final hasContent = _contentController.text.trim().isNotEmpty;
    final limit = _tightestCharLimit;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _titleController,
          decoration: const InputDecoration(
            labelText: 'Title (Optional)',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            const Text(
              'Post Content',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            const Spacer(),
            if (widget.manifest.aiEnabled)
              TextButton.icon(
                key: const Key('social_inline_ai_toggle'),
                onPressed: () => setState(() => _aiPanelOpen = !_aiPanelOpen),
                icon: const Icon(Icons.auto_awesome, size: 18),
                label: const Text('AI'),
              ),
          ],
        ),
        if (_aiPanelOpen && widget.manifest.aiEnabled) ...[
          Surface(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (hasContent)
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      FilledButton.tonalIcon(
                        key: const Key('social_ai_correct_btn'),
                        onPressed: aiState.isLoading
                            ? null
                            : () => _runAi('correct'),
                        icon: const Icon(Icons.spellcheck, size: 16),
                        label: const Text('Correct with AI'),
                      ),
                      ActionChip(
                        label: const Text('Improve'),
                        onPressed: aiState.isLoading
                            ? null
                            : () => _runAi('improve'),
                      ),
                      ActionChip(
                        label: const Text('Shorten'),
                        onPressed: aiState.isLoading
                            ? null
                            : () => _runAi('shorten'),
                      ),
                      ActionChip(
                        label: const Text('Tone'),
                        onPressed: aiState.isLoading
                            ? null
                            : () => _runAi('tone'),
                      ),
                      ActionChip(
                        label: const Text('Hashtags'),
                        onPressed: aiState.isLoading
                            ? null
                            : () => _runAi('hashtags'),
                      ),
                    ],
                  ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        key: const Key('social_ai_prompt_input'),
                        controller: _aiPromptController,
                        onChanged: (v) => ref
                            .read(socialAiCaptionProvider.notifier)
                            .updatePrompt(v),
                        decoration: InputDecoration(
                          hintText: hasContent
                              ? 'Custom instruction...'
                              : 'Describe what you want to post...',
                          isDense: true,
                          border: const OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    DropdownButton<String>(
                      value: _selectedTone,
                      items: const [
                        DropdownMenuItem(
                          value: 'professional',
                          child: Text('Professional'),
                        ),
                        DropdownMenuItem(
                          value: 'friendly',
                          child: Text('Friendly'),
                        ),
                        DropdownMenuItem(
                          value: 'concise',
                          child: Text('Concise'),
                        ),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => _selectedTone = v);
                      },
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      key: const Key('social_ai_generate_btn'),
                      onPressed: aiState.isLoading
                          ? null
                          : () => _runAi('generate'),
                      child: aiState.isLoading
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Text('Go'),
                    ),
                  ],
                ),
                if (aiState.status == SocialAiStatus.error &&
                    aiState.errorMessage != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      aiState.errorMessage!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                        fontSize: 12,
                      ),
                    ),
                  ),
                if (aiState.status == SocialAiStatus.completed &&
                    aiState.generatedText.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      border: Border.all(
                        color: Theme.of(context).colorScheme.outlineVariant,
                      ),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          aiState.generatedText,
                          key: const Key('social_ai_result_text'),
                        ),
                        const SizedBox(height: 6),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            if (aiState.previousContent != null)
                              TextButton(
                                onPressed: () {
                                  _contentController.text =
                                      aiState.previousContent!;
                                  setState(() {});
                                },
                                child: const Text('Undo'),
                              ),
                            FilledButton.tonal(
                              onPressed: () {
                                final notifier = ref.read(
                                  socialAiCaptionProvider.notifier,
                                );
                                notifier.recordPreviousContent(
                                  _contentController.text,
                                );
                                _contentController.text = aiState.generatedText;
                                notifier.clearPreview();
                                setState(() {});
                              },
                              child: const Text('Apply'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 10),
        ],
        TextField(
          key: const Key('social_post_content_input'),
          controller: _contentController,
          maxLines: 5,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            hintText: 'Write your post...',
            border: const OutlineInputBorder(),
            helperText: limit != null
                ? '${_contentController.text.length} / $limit'
                : '${_contentController.text.length} chars',
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _linkController,
          keyboardType: TextInputType.url,
          decoration: const InputDecoration(
            labelText: 'Destination Link (Optional)',
            border: OutlineInputBorder(),
          ),
        ),
      ],
    );
  }

  Widget _buildScheduleStep(BuildContext context) {
    final canPublishNow =
        widget.manifest.canPublish && !widget.manifest.requiresApproval;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        RadioGroup<String>(
          groupValue: _targetStatus,
          onChanged: (val) {
            if (val != null) setState(() => _targetStatus = val);
          },
          child: Column(
            children: [
              const RadioListTile<String>(
                value: 'draft',
                title: Text('Save as Draft'),
              ),
              if (widget.manifest.requiresApproval)
                const RadioListTile<String>(
                  value: 'pending_approval',
                  title: Text('Submit for Approval'),
                )
              else
                const RadioListTile<String>(
                  value: 'scheduled',
                  title: Text('Schedule Post'),
                ),
              if (canPublishNow)
                const RadioListTile<String>(
                  key: Key('social_publish_now_radio'),
                  value: 'publish_now',
                  title: Text('Publish Now'),
                  subtitle: Text('Post immediately'),
                ),
            ],
          ),
        ),
        if (_targetStatus == 'scheduled')
          ListTile(
            key: const Key('social_scheduled_datetime_picker'),
            leading: const Icon(Icons.schedule),
            title: const Text('Scheduled Date & Time'),
            subtitle: Text(
              '${_scheduledAt.toLocal()} (${widget.manifest.timezone})',
            ),
            onTap: () async {
              final date = await showDatePicker(
                context: context,
                initialDate: _scheduledAt,
                firstDate: DateTime.now(),
                lastDate: DateTime.now().add(const Duration(days: 365)),
              );
              if (!context.mounted || date == null) return;
              final time = await showTimePicker(
                context: context,
                initialTime: TimeOfDay.fromDateTime(_scheduledAt),
              );
              if (!context.mounted) return;
              setState(() {
                _scheduledAt = DateTime(
                  date.year,
                  date.month,
                  date.day,
                  time?.hour ?? _scheduledAt.hour,
                  time?.minute ?? _scheduledAt.minute,
                );
              });
            },
          ),
        ListTile(
          leading: const Icon(Icons.public),
          title: const Text('Timezone'),
          subtitle: Text(
            '${widget.manifest.timezone} · ${widget.manifest.locale}',
          ),
        ),
      ],
    );
  }

  Widget _buildReviewStep(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_submitError != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Surface(
              padding: const EdgeInsets.all(12),
              child: Text(
                _submitError!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          ),
        Surface(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 8,
            children: [
              Text(
                'Status: $_submitLabel',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              Text('Accounts: ${_selectedAccountIds.length} selected'),
              Text('Timezone: ${widget.manifest.timezone}'),
              if (_targetStatus == 'scheduled')
                Text('Scheduled: ${_scheduledAt.toLocal()}'),
              const Divider(),
              Text(_contentController.text.trim()),
            ],
          ),
        ),
      ],
    );
  }
}
