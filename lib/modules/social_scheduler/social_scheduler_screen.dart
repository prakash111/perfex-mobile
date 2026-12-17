import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'social_ai_controller.dart';
import 'social_scheduler_manifest.dart';

typedef SocialPostSubmitter = Future<void> Function({
  required String content,
  required bool publishNow,
  required DateTime? scheduledAt,
  required String timezone,
});

class SocialSchedulerScreen extends ConsumerStatefulWidget {
  final SocialSchedulerManifest manifest;
  final SocialAiFetcher? onGenerateAi;
  final SocialPostSubmitter? onSubmitPost;

  const SocialSchedulerScreen({
    super.key,
    required this.manifest,
    this.onGenerateAi,
    this.onSubmitPost,
  });

  @override
  ConsumerState<SocialSchedulerScreen> createState() =>
      _SocialSchedulerScreenState();
}

class _SocialSchedulerScreenState extends ConsumerState<SocialSchedulerScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  final TextEditingController _promptController = TextEditingController();
  final TextEditingController _contentController = TextEditingController();

  bool _composerOpen = false;
  int _wizardStep = 0;
  bool _publishNow = false;
  bool _submitting = false;
  DateTime _scheduledAt = DateTime.now().add(const Duration(hours: 1));
  String _selectedTone = 'professional';

  static const _stepTitles = [
    'Content',
    'Networks',
    'Media',
    'Schedule',
    'Review',
  ];

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    _promptController.dispose();
    _contentController.dispose();
    super.dispose();
  }

  Future<void> _triggerAiGeneration() async {
    Future<String> defaultFetcher(String prompt, String tone) async {
      return '[$tone] $prompt';
    }

    final notifier = ref.read(socialAiCaptionProvider.notifier);
    await notifier.generate(
      prompt: _promptController.text,
      tone: _selectedTone,
      fetcher: widget.onGenerateAi ?? defaultFetcher,
    );
  }

  Future<void> _submitPost() async {
    if (_submitting) return;
    setState(() => _submitting = true);
    try {
      if (widget.onSubmitPost != null) {
        await widget.onSubmitPost!(
          content: _contentController.text.trim(),
          publishNow: _publishNow && widget.manifest.canPublish,
          scheduledAt: _publishNow ? null : _scheduledAt,
          timezone: widget.manifest.timezone,
        );
      }
      if (!mounted) return;
      setState(() {
        _composerOpen = false;
        _wizardStep = 0;
      });
      final msg = _publishNow
          ? 'Post dispatched immediately.'
          : 'Post scheduled.';
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    } finally {
      if (mounted) {
        setState(() => _submitting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.manifest.visible) {
      return const SizedBox.shrink();
    }

    final aiState = ref.watch(socialAiCaptionProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.manifest.title),
        actions: [
          if (_composerOpen)
            TextButton(
              onPressed: () => setState(() => _composerOpen = false),
              child: const Text('Back to Tabs'),
            ),
        ],
        bottom: _composerOpen
            ? null
            : TabBar(
                controller: _tabController,
                tabs: const [
                  Tab(text: 'Agenda'),
                  Tab(text: 'Approvals'),
                  Tab(text: 'Analytics'),
                  Tab(text: 'Accounts'),
                ],
              ),
      ),
      body: _composerOpen
          ? _buildComposerWizard(context, aiState)
          : TabBarView(
              controller: _tabController,
              children: [
                const _KeepAliveTab(
                  child: Center(child: Text('Scheduled Posts Agenda')),
                ),
                _KeepAliveTab(
                  child: Center(
                    child: Text(
                      widget.manifest.canApprove
                          ? 'Approvals Inbox'
                          : 'Approval permission required',
                    ),
                  ),
                ),
                _KeepAliveTab(
                  child: Center(
                    child: Text(
                      widget.manifest.canAnalytics
                          ? 'Performance Overview'
                          : 'Analytics permission required',
                    ),
                  ),
                ),
                const _KeepAliveTab(
                  child: Center(
                    child: Text(
                      'Connect your social accounts in the web dashboard.',
                    ),
                  ),
                ),
              ],
            ),
      floatingActionButton: widget.manifest.canCreate && !_composerOpen
          ? FloatingActionButton.extended(
              onPressed: () => setState(() => _composerOpen = true),
              icon: const Icon(Icons.add),
              label: Text('New Post (Step ${_wizardStep + 1}/5)'),
            )
          : null,
    );
  }

  Widget _buildComposerWizard(
    BuildContext context,
    SocialAiCaptionState aiState,
  ) {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Step ${_wizardStep + 1} of 5: ${_stepTitles[_wizardStep]}',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 12),
          Expanded(
            child: SingleChildScrollView(
              child: switch (_wizardStep) {
                0 => _buildContentStep(context, aiState),
                1 => const Text(
                  'Select connected social accounts in your CRM workspace.',
                ),
                2 => const Text('Optional media attachments (images/video).'),
                3 => _buildScheduleStep(context),
                _ => _buildReviewStep(context),
              },
            ),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              if (_wizardStep > 0)
                OutlinedButton(
                  onPressed: () => setState(() => _wizardStep--),
                  child: const Text('Back'),
                )
              else
                const SizedBox.shrink(),
              if (_wizardStep < 4)
                FilledButton(
                  onPressed: () => setState(() => _wizardStep++),
                  child: const Text('Next'),
                )
              else
                FilledButton(
                  onPressed: _submitting ? null : _submitPost,
                  child: Text(_publishNow ? 'Publish Now' : 'Schedule Post'),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildContentStep(BuildContext context, SocialAiCaptionState aiState) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.manifest.aiEnabled) ...[
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'AI Assistant',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    key: const Key('social_ai_prompt_input'),
                    controller: _promptController,
                    onChanged: (v) {
                      final n = ref.read(socialAiCaptionProvider.notifier);
                      n.updatePrompt(v);
                    },
                    decoration: const InputDecoration(
                      labelText: 'AI Prompt / Topic',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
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
                            value: 'promotional',
                            child: Text('Promotional'),
                          ),
                        ],
                        onChanged: (val) {
                          if (val != null) {
                            setState(() => _selectedTone = val);
                          }
                        },
                      ),
                      const Spacer(),
                      FilledButton.icon(
                        key: const Key('social_ai_generate_btn'),
                        onPressed: aiState.isLoading
                            ? null
                            : _triggerAiGeneration,
                        icon: aiState.isLoading
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.auto_awesome),
                        label: Text(
                          aiState.isLoading
                              ? 'Generating...'
                              : 'Generate with AI',
                        ),
                      ),
                    ],
                  ),
                  if (aiState.status == SocialAiStatus.error &&
                      aiState.errorMessage != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        aiState.errorMessage!,
                        style: const TextStyle(color: Colors.red),
                      ),
                    ),
                  if (aiState.status == SocialAiStatus.completed &&
                      aiState.generatedText.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        border: Border.all(color: Colors.blue.shade200),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            aiState.generatedText,
                            key: const Key('social_ai_result_text'),
                          ),
                          Align(
                            alignment: Alignment.centerRight,
                            child: TextButton(
                              onPressed: () {
                                _contentController.text = aiState.generatedText;
                              },
                              child: const Text('Use in Post'),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
        ],
        TextField(
          key: const Key('social_post_content_input'),
          controller: _contentController,
          maxLines: 5,
          decoration: const InputDecoration(
            labelText: 'Post Content',
            border: OutlineInputBorder(),
          ),
        ),
      ],
    );
  }

  Widget _buildScheduleStep(BuildContext context) {
    final tz = widget.manifest.timezone;
    final loc = widget.manifest.locale;
    final fmt = widget.manifest.dateFormat;
    final locSummary = '$tz · $loc · $fmt';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.manifest.canPublish)
          SwitchListTile(
            key: const Key('social_publish_now_switch'),
            title: const Text('Publish Now'),
            subtitle: const Text('Post immediately'),
            value: _publishNow,
            onChanged: (val) => setState(() => _publishNow = val),
          ),
        if (!_publishNow)
          ListTile(
            key: const Key('social_scheduled_datetime_picker'),
            leading: const Icon(Icons.schedule),
            title: const Text('Scheduled Date & Time'),
            subtitle: Text(_scheduledAt.toLocal().toString()),
            onTap: () async {
              final pickedDate = await showDatePicker(
                context: context,
                initialDate: _scheduledAt,
                firstDate: DateTime.now(),
                lastDate: DateTime.now().add(const Duration(days: 365)),
              );
              if (!mounted || pickedDate == null) return;
              setState(() {
                _scheduledAt = DateTime(
                  pickedDate.year,
                  pickedDate.month,
                  pickedDate.day,
                  _scheduledAt.hour,
                  _scheduledAt.minute,
                );
              });
            },
          ),
        ListTile(
          leading: const Icon(Icons.public),
          title: const Text('Timezone'),
          subtitle: Text(locSummary),
        ),
      ],
    );
  }

  Widget _buildReviewStep(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Mode: ${_publishNow ? 'Publish Now' : 'Scheduled'}'),
        const SizedBox(height: 8),
        Text('Timezone: ${widget.manifest.timezone}'),
        const SizedBox(height: 8),
        Text('Content: ${_contentController.text}'),
      ],
    );
  }
}

class _KeepAliveTab extends StatefulWidget {
  final Widget child;
  const _KeepAliveTab({required this.child});

  @override
  State<_KeepAliveTab> createState() => _KeepAliveTabState();
}

class _KeepAliveTabState extends State<_KeepAliveTab>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}
