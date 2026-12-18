import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/navigation.dart';
import '../../core/extension_registry.dart';
import '../../core/module_visibility.dart';
import '../../core/session.dart';
import '../../shared/app_scaffold.dart';
import '../../shared/module_unavailable_screen.dart';
import '../../shared/motion.dart';
import '../../shared/surfaces.dart';
import '../../shared/widgets.dart';
import 'ai_assistant_controller.dart';
import 'ai_client.dart';
import 'ai_draft_card.dart';
import 'ai_history_screen.dart';
import 'ai_models.dart';
import 'markdown_view.dart';
import 'rich_text_converter.dart';
import '../../i18n/app_strings.dart';

const _shareChannel = MethodChannel('zoomcrm/share');

Future<void> _defaultShareHandler(BuildContext context, String text) async {
  try {
    await _shareChannel.invokeMethod<void>('shareText', {'text': text});
  } on MissingPluginException {
    await Clipboard.setData(ClipboardData(text: text));
    await HapticFeedback.selectionClick();
    if (context.mounted) toast(context, tr('Copied to share'));
  } catch (_) {
    await Clipboard.setData(ClipboardData(text: text));
    if (context.mounted) toast(context, tr('Copied to share'));
  }
}

class AiAssistantScreen extends StatefulWidget {
  const AiAssistantScreen({
    required this.session,
    this.host,
    this.initialAttachment,
    this.initialConversationId,
    this.initialPrompt,
    this.initialTemplate,
    this.pickMode = false,
    this.targetFieldLabel,
    this.onShare,
    super.key,
  });

  final Session session;
  final ExtensionHostContext? host;
  final AiRecordAttachment? initialAttachment;
  final int? initialConversationId;
  final String? initialPrompt;
  final String? initialTemplate;
  final bool pickMode;
  final String? targetFieldLabel;
  final Future<void> Function(BuildContext context, String text)? onShare;

  @override
  State<AiAssistantScreen> createState() => _AiAssistantScreenState();
}

class _AiAssistantScreenState extends State<AiAssistantScreen>
    with WidgetsBindingObserver {
  static List<AiTemplateOption> get _fallbackTemplates => [
    AiTemplateOption(
      key: 'payment_reminder',
      label: tr('Payment reminder'),
      description: tr('Polite reminder for an overdue or upcoming invoice.'),
      prompt: 'Draft a polite payment reminder.',
    ),
    AiTemplateOption(
      key: 'follow_up',
      label: tr('Follow-up'),
      description: tr('Check in cleanly with next steps.'),
      prompt: 'Draft a helpful customer follow-up.',
    ),
    AiTemplateOption(
      key: 'quotation_cover_letter',
      label: tr('Quotation cover letter'),
      description: tr('Introduce scope and pricing clearly.'),
      prompt: 'Write a quotation cover letter.',
    ),
    AiTemplateOption(
      key: 'invoice_notes_terms',
      label: tr('Invoice notes & terms'),
      description: tr('Ready-to-paste invoice customer notes and terms.'),
      prompt: 'Draft clear invoice notes and payment terms.',
    ),
    AiTemplateOption(
      key: 'product_description',
      label: tr('Product or service description'),
      description: tr('Crisp description highlighting deliverables.'),
      prompt: 'Write a clear service description.',
    ),
    AiTemplateOption(
      key: 'email_reply',
      label: tr('Email reply'),
      description: tr('Direct email reply to customer questions.'),
      prompt: 'Draft an email reply.',
    ),
    AiTemplateOption(
      key: 'record_summary',
      label: tr('Record summary'),
      description: tr('Key dates, amounts, and status summary.'),
      prompt: 'Summarize this CRM record and next steps.',
    ),
    AiTemplateOption(
      key: 'meeting_notes_checklist',
      label: tr('Meeting notes to checklist'),
      description: tr('Convert notes into `- [ ]` action items.'),
      prompt: 'Turn these notes into an actionable checklist.',
    ),
  ];

  late final AiAssistantClient _client = AiAssistantClient(widget.session);
  final AiAssistantSessionController _controller =
      AiAssistantSessionController.instance;
  final _inputController = TextEditingController();
  final _scrollController = ScrollController();
  late final VoidCallback _releaseBottomNav;

  AiStatusInfo? get _status => _controller.status;
  bool get _loading => _controller.bootstrapping;
  bool get _streaming => _controller.isStreaming;
  String? get _error => _controller.errorMessage;
  String? get _retryText => _controller.retryPrompt;
  int? get _conversationId => _controller.conversationId;
  AiRecordAttachment? get _attachment => _controller.attachment;
  String? get _selectedTemplate => _controller.selectedTemplate;
  String get _tone => _controller.tone;
  String get _length => _controller.length;
  String get _language => _controller.language;
  List<AiMessageItem> get _messages => _controller.messages;
  String get _streamBuffer => _controller.streamBuffer;
  AiDraft? get _streamDraft => _controller.streamDraft;
  List<String> get _contextChips => _controller.contextChips;
  List<AiSaveTarget> get _saveTargets => _controller.saveTargets;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _releaseBottomNav = bottomNavVisibility.acquire();
    _controller.addListener(_onControllerChanged);
    _controller.setScreenVisible(true);
    final seedPrompt = widget.initialPrompt;
    if (seedPrompt != null && seedPrompt.isNotEmpty) {
      _inputController.text = seedPrompt;
    } else if (_controller.draftText.isNotEmpty) {
      _inputController.text = _controller.draftText;
    }
    _inputController.addListener(_onDraftChanged);
    unawaited(_init());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_controller.handleAppResumed(widget.session));
    }
  }

  void _onDraftChanged() {
    _controller.updateDraftText(_inputController.text);
  }

  void _onControllerChanged() {
    if (!mounted) return;
    setState(() {});
    if (_controller.isStreaming) {
      _scrollToBottom();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.removeListener(_onControllerChanged);
    _controller.setScreenVisible(false);
    _inputController.removeListener(_onDraftChanged);
    _inputController.dispose();
    _scrollController.dispose();
    _releaseBottomNav();
    super.dispose();
  }

  Future<void> _init() async {
    await _controller.ensureInitialized(
      widget.session,
      initialConversationId: widget.initialConversationId,
      initialAttachment: widget.initialAttachment,
      initialTemplate: widget.initialTemplate,
      initialPrompt: widget.initialPrompt,
    );
  }

  Future<void> _openConversation(int id, {bool refreshStatus = true}) async {
    await _controller.openConversation(
      widget.session,
      id,
      refreshStatus: refreshStatus,
    );
  }

  Future<void> _sendPrompt([String? override]) async {
    final text = (override ?? _inputController.text).trim();
    if (text.isEmpty || _streaming || !(_status?.isReady ?? false)) return;
    if (override == null) _inputController.clear();
    _scrollToBottom();
    await _controller.sendPrompt(
      widget.session,
      text,
      clearDraft: override == null,
    );
  }

  Future<void> _regenerateLast() async {
    await _controller.regenerateLast(widget.session);
  }

  void _stopStreaming() {
    _controller.stopStreaming();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.jumpTo(_scrollController.position.maxScrollExtent);
      }
    });
  }

  Future<void> _copyPlain(String markdown) async {
    await Clipboard.setData(
      ClipboardData(text: RichTextConverter.toPlainText(markdown)),
    );
    await HapticFeedback.selectionClick();
    if (mounted) toast(context, tr('Copied'));
  }

  Future<void> _copyMarkdown(String markdown) async {
    await Clipboard.setData(ClipboardData(text: markdown));
    await HapticFeedback.selectionClick();
    if (mounted) toast(context, tr('Copied as Markdown'));
  }

  Future<void> _share(String markdown) async {
    final text = RichTextConverter.toPlainText(markdown);
    if (widget.onShare != null) {
      await widget.onShare!(context, text);
    } else {
      await _defaultShareHandler(context, text);
    }
  }

  Future<void> _saveToRecordSheet(AiMessageItem item) async {
    if (_attachment == null) {
      await _pickAttachment();
      if (_attachment == null || !mounted) return;
    }

    var targets = item.saveTargets.isNotEmpty ? item.saveTargets : _saveTargets;
    if (targets.isEmpty) {
      targets = [
        if (_attachment!.relType == 'invoices' ||
            _attachment!.relType == 'documents') ...[
          AiSaveTarget(
            field: 'customer_notes',
            label: tr('Customer notes'),
            richText: false,
          ),
          AiSaveTarget(
            field: 'terms',
            label: tr('Terms & conditions'),
            richText: false,
          ),
          if (_attachment!.relType == 'documents')
            AiSaveTarget(
              field: 'content',
              label: tr('Document content (Rich text)'),
              richText: true,
            ),
        ] else if ([
          'leads',
          'tasks',
          'projects',
        ].contains(_attachment!.relType))
          AiSaveTarget(
            field: 'description',
            label: tr('Description (Rich text)'),
            richText: true,
          ),
        AiSaveTarget(
          field: 'note',
          label: tr('Internal note'),
          richText: false,
        ),
      ];
    }

    final selectedField = await showModalBottomSheet<String>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(
          16,
          0,
          16,
          24 + MediaQuery.viewPaddingOf(ctx).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [
            Text(
              tr('Save to {0} {1}', [
                _attachment!.displayType,
                _attachment!.label,
              ]),
              style: Theme.of(ctx).textTheme.titleLarge,
            ),
            for (final target in targets)
              ListTile(
                leading: Icon(
                  target.richText
                      ? Icons.description_outlined
                      : Icons.note_add_outlined,
                ),
                title: Text(target.label),
                subtitle: target.richText
                    ? Text(tr('Saved as ProseMirror rich-text document'))
                    : null,
                onTap: () => Navigator.of(ctx).pop(target.field),
              ),
          ],
        ),
      ),
    );

    if (selectedField == null || !mounted) return;
    try {
      await _client.saveToRecord(
        relType: _attachment!.relType,
        relId: _attachment!.relId,
        field: selectedField,
        text: item.text,
        generationId: item.generationId,
      );
      if (mounted) {
        toast(context, tr('Saved to {0}', [_attachment!.label]));
      }
    } catch (err) {
      if (mounted) toast(context, aiErrorMessage(err));
    }
  }

  Future<void> _openHistory() async {
    final selectedId = await Navigator.of(context).push<int>(
      MaterialPageRoute<int>(
        builder: (_) => AiHistoryScreen(session: widget.session),
      ),
    );
    if (selectedId != null && mounted) {
      await _openConversation(selectedId);
    }
  }

  bool _templateAllowed(AiTemplateOption tpl) {
    final visibility = widget.session.moduleVisibility;
    return switch (tpl.key) {
      'payment_reminder' =>
        (visibility.isVisible('invoices', ModuleSection.ai) &&
                visibility.isVisible('invoices', ModuleSection.any)) ||
            (visibility.isVisible('payments', ModuleSection.ai) &&
                visibility.isVisible('payments', ModuleSection.any)),
      'invoice_notes_terms' =>
        visibility.isVisible('invoices', ModuleSection.ai) &&
            visibility.isVisible('invoices', ModuleSection.any),
      'quotation_cover_letter' =>
        visibility.isVisible('documents', ModuleSection.ai) &&
            visibility.isVisible('documents', ModuleSection.any),
      'product_description' =>
        visibility.isVisible('billing_items', ModuleSection.ai) ||
            visibility.isVisible('inventory', ModuleSection.ai),
      _ => true,
    };
  }

  Future<void> _openTemplateSheet() async {
    final templates =
        (_status?.templates.isNotEmpty == true
                ? _status!.templates
                : _fallbackTemplates)
            .where(_templateAllowed)
            .toList();
    await showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => Padding(
          padding: EdgeInsets.fromLTRB(
            16,
            0,
            16,
            24 + MediaQuery.viewPaddingOf(ctx).bottom,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: [
                Text(
                  tr('Templates & options'),
                  style: Theme.of(ctx).textTheme.titleLarge,
                ),
                Text(tr('Template'), style: Theme.of(ctx).textTheme.labelLarge),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    ChoiceChip(
                      label: Text(tr('Free-form')),
                      selected: _selectedTemplate == null,
                      onSelected: (_) {
                        _controller.selectTemplate(null);
                        setModalState(() {});
                      },
                    ),
                    for (final tpl in templates)
                      ChoiceChip(
                        label: Text(tpl.label),
                        selected: _selectedTemplate == tpl.key,
                        onSelected: (_) {
                          _controller.selectTemplate(tpl.key);
                          if (_inputController.text.trim().isEmpty) {
                            _inputController.text = tpl.prompt;
                          }
                          setModalState(() {});
                        },
                      ),
                  ],
                ),
                Text(tr('Tone'), style: Theme.of(ctx).textTheme.labelLarge),
                Wrap(
                  spacing: 6,
                  children: [
                    for (final t in [
                      'Professional',
                      'Friendly',
                      'Concise',
                      'Firm',
                    ])
                      ChoiceChip(
                        label: Text(t),
                        selected: _tone == t,
                        onSelected: (_) {
                          _controller.updateOptions(tone: t);
                          setModalState(() {});
                        },
                      ),
                  ],
                ),
                Text(tr('Length'), style: Theme.of(ctx).textTheme.labelLarge),
                Wrap(
                  spacing: 6,
                  children: [
                    for (final l in ['Short', 'Medium', 'Detailed'])
                      ChoiceChip(
                        label: Text(l),
                        selected: _length == l,
                        onSelected: (_) {
                          _controller.updateOptions(length: l);
                          setModalState(() {});
                        },
                      ),
                  ],
                ),
                Text(tr('Language'), style: Theme.of(ctx).textTheme.labelLarge),
                Wrap(
                  spacing: 6,
                  children: [
                    for (final lang in [
                      'English',
                      'Spanish',
                      'French',
                      'Hindi',
                    ])
                      ChoiceChip(
                        label: Text(lang),
                        selected: _language == lang,
                        onSelected: (_) {
                          _controller.updateOptions(language: lang);
                          setModalState(() {});
                        },
                      ),
                  ],
                ),
                SizedBox(
                  height: 44,
                  child: FilledButton(
                    onPressed: () => Navigator.of(ctx).pop(),
                    child: Text(tr('Apply')),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _pickAttachment() async {
    final chosen = await showModalBottomSheet<AiRecordAttachment>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => _AttachmentPickerSheet(client: _client),
    );
    if (chosen == null || !mounted) return;
    _controller.setAttachment(chosen);
  }

  void _newConversation() {
    _controller.newConversation();
  }

  List<String> get _contextualPrompts {
    final visibility = widget.session.moduleVisibility;
    bool allowed(String mod, [ModuleSection sec = ModuleSection.ai]) =>
        visibility.isVisible(mod, ModuleSection.any) &&
        visibility.isVisible(mod, sec);

    if (_attachment == null) {
      return [
        if (allowed('documents') &&
            allowed('documents', ModuleSection.quickCreate))
          'Draft quote',
        if (allowed('invoices') &&
            allowed('invoices', ModuleSection.quickCreate))
          'Create an invoice',
        if (allowed('invoices') || allowed('payments'))
          'Draft a payment reminder',
        'Draft a follow-up',
        'Meeting notes to checklist',
      ];
    }
    return switch (_attachment!.relType) {
      'invoices' => const [
        'Draft a payment reminder',
        'Write invoice notes and terms',
        'Summarize this invoice',
      ],
      'documents' => const [
        'Write a quotation cover letter',
        'Draft a follow-up',
        'Summarize this quotation',
      ],
      'companies' || 'contacts' || 'leads' || 'deals' || 'projects' => [
        if (allowed('documents') &&
            allowed('documents', ModuleSection.quickCreate))
          'Draft quote',
        'Draft a follow-up email',
        if (allowed('invoices') &&
            allowed('invoices', ModuleSection.quickCreate))
          'Create an invoice for this customer',
        'Summarize this account',
      ],
      _ => const [
        'Summarize this record',
        'Turn notes into a checklist',
        'Draft a follow-up',
      ],
    };
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.session.moduleVisibility.isVisible(
      'ai_assistant',
      ModuleSection.any,
    )) {
      return AppScaffold(
        title: tr('AI Assistant'),
        parentRoute: '/more',
        body: const ModuleUnavailableView(),
      );
    }
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final ready = _status?.isReady ?? false;

    return AppScaffold(
      title: widget.pickMode && widget.targetFieldLabel != null
          ? tr('Draft {0}', [widget.targetFieldLabel])
          : tr('AI Assistant'),
      parentRoute: '/more',
      resizeToAvoidBottomInset: true,
      actions: [
        Semantics(
          label: tr('Templates and options'),
          button: true,
          child: IconButton(
            tooltip: tr('Templates & options'),
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            onPressed: ready ? _openTemplateSheet : null,
            icon: const Icon(Icons.tune),
          ),
        ),
        Semantics(
          label: tr('AI history'),
          button: true,
          child: IconButton(
            tooltip: tr('AI history'),
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            onPressed: _openHistory,
            icon: const Icon(Icons.history),
          ),
        ),
        IconButton(
          tooltip: tr('New chat'),
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          onPressed: _streaming ? null : _newConversation,
          icon: const Icon(Icons.add_comment_outlined),
        ),
      ],
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                if (ready) _buildAttachmentBar(colors, theme),
                Expanded(
                  child: !ready
                      ? _buildUnavailableState()
                      : ListView(
                          controller: _scrollController,
                          padding: const EdgeInsets.all(16),
                          children: [
                            if (_messages.isEmpty && !_streaming)
                              StatePanel(
                                tr('AI Assistant'),
                                icon: Icons.auto_awesome_outlined,
                                message: tr(
                                  'Draft content with templates, attach a CRM record for context, or ask me to prepare an invoice, quote, contact, or task.',
                                ),
                              ),
                            for (final (index, entry) in _messages.indexed)
                              _buildBubble(
                                context,
                                entry,
                                index,
                                isLastAssistant:
                                    !entry.outgoing &&
                                    index ==
                                        _messages.lastIndexWhere(
                                          (m) => !m.outgoing,
                                        ),
                              ),
                            if (_streaming && _streamBuffer.isNotEmpty)
                              _buildStreamingBubble(context),
                            if (_streaming) _buildTypingIndicator(context),
                            if (_error != null)
                              StatePanel(
                                tr('Couldn’t send message'),
                                message: _error,
                                action: _retryText == null
                                    ? null
                                    : () => _sendPrompt(_retryText),
                              ),
                          ],
                        ),
                ),
                if (ready)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        spacing: 7,
                        children: [
                          for (final prompt in _contextualPrompts)
                            ActionChip(
                              label: Text(prompt),
                              onPressed: _streaming
                                  ? null
                                  : () => _sendPrompt(prompt),
                            ),
                        ],
                      ),
                    ),
                  ),
                SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
                    child: Row(
                      spacing: 8,
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _inputController,
                            enabled: ready && !_streaming,
                            maxLines: 3,
                            minLines: 1,
                            decoration: InputDecoration(
                              hintText: _attachment == null
                                  ? tr('Ask AI or say ')
                                  : tr('Ask about {0}…', [_attachment!.label]),
                            ),
                            textInputAction: TextInputAction.send,
                            onSubmitted: (_) => _sendPrompt(),
                          ),
                        ),
                        if (_streaming)
                          Semantics(
                            label: tr('Stop generating'),
                            button: true,
                            child: FilledButton(
                              style: FilledButton.styleFrom(
                                minimumSize: const Size.square(48),
                                padding: EdgeInsets.zero,
                                backgroundColor: colors.error,
                                foregroundColor: colors.onError,
                              ),
                              onPressed: _stopStreaming,
                              child: const Icon(Icons.stop_rounded),
                            ),
                          )
                        else
                          Semantics(
                            label: tr('Send'),
                            button: true,
                            child: FilledButton(
                              style: FilledButton.styleFrom(
                                minimumSize: const Size.square(48),
                                padding: EdgeInsets.zero,
                              ),
                              onPressed: ready ? () => _sendPrompt() : null,
                              child: const Icon(Icons.send_rounded),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
    );
  }

  Widget _buildAttachmentBar(ColorScheme colors, ThemeData theme) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 6,
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              if (_attachment != null)
                InputChip(
                  avatar: const Icon(Icons.link, size: 16),
                  label: Text(
                    '${_attachment!.displayType}: ${_attachment!.label}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  onDeleted: _streaming
                      ? null
                      : () => _controller.setAttachment(null),
                  onPressed: _streaming ? null : _pickAttachment,
                )
              else
                ActionChip(
                  avatar: const Icon(Icons.attach_file, size: 16),
                  label: Text(tr('Attach record')),
                  onPressed: _streaming ? null : _pickAttachment,
                ),
              if (_selectedTemplate != null)
                InputChip(
                  label: Text(
                    tr('Template: {0}', [_selectedTemplate]),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  onDeleted: () => _controller.selectTemplate(null),
                ),
              ActionChip(
                label: Text('$_tone · $_length · $_language'),
                onPressed: _openTemplateSheet,
              ),
            ],
          ),
          if (_contextChips.isNotEmpty)
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                Text(
                  tr('Context used:'),
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
                for (final chip in _contextChips) Pill(chip),
              ],
            ),
        ],
      ),
    );
  }

  Widget _buildUnavailableState() {
    final status = _status?.status;
    final (title, message) = switch (status) {
      'extension_disabled' || 'disabled' => (
        'AI Assistant is off',
        'Ask your CRM administrator to enable the AI Assistant extension.',
      ),
      'restricted' => (
        'AI Assistant access restricted',
        'Ask your CRM administrator to grant AI permissions to your role.',
      ),
      'provider_not_configured' => (
        'AI provider needs setup',
        'Ask your CRM administrator to configure an AI text provider in Settings.',
      ),
      _ => (
        'AI Assistant unavailable',
        _error ?? 'Couldn’t check assistant availability. Try again.',
      ),
    };
    return StatePanel(
      title,
      icon: Icons.auto_awesome_outlined,
      message: message,
      action: _init,
    );
  }

  Widget _buildBubble(
    BuildContext context,
    AiMessageItem entry,
    int index, {
    required bool isLastAssistant,
  }) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final bubbleRadius = BorderRadius.only(
      topLeft: const Radius.circular(18),
      topRight: const Radius.circular(18),
      bottomLeft: Radius.circular(entry.outgoing ? 18 : 6),
      bottomRight: Radius.circular(entry.outgoing ? 6 : 18),
    );

    if (entry.outgoing) {
      return Align(
        alignment: Alignment.centerRight,
        child: FractionallySizedBox(
          widthFactor: .84,
          child: Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(13),
            decoration: BoxDecoration(
              gradient: brandGradient(context),
              color: colors.primary,
              borderRadius: bubbleRadius,
            ),
            child: SelectableText(
              entry.text,
              style: TextStyle(color: colors.onPrimary, height: 1.4),
            ),
          ),
        ),
      );
    }

    return Align(
      alignment: Alignment.centerLeft,
      child: FractionallySizedBox(
        widthFactor: .92,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [
            Container(
              margin: const EdgeInsets.only(bottom: 2),
              padding: const EdgeInsets.all(13),
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: bubbleRadius,
                border: Border.all(color: colors.outlineVariant),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 8,
                children: [
                  AiMarkdownView(markdown: entry.text),
                  Wrap(
                    spacing: 2,
                    runSpacing: 2,
                    children: [
                      _ActionIconButton(
                        icon: Icons.copy_outlined,
                        tooltip: tr('Copy'),
                        semanticsLabel: tr('Copy response'),
                        onPressed: () => _copyPlain(entry.text),
                      ),
                      _ActionIconButton(
                        icon: Icons.code_rounded,
                        tooltip: tr('Copy as Markdown'),
                        semanticsLabel: tr('Copy as Markdown'),
                        onPressed: () => _copyMarkdown(entry.text),
                      ),
                      _ActionIconButton(
                        icon: Icons.share_outlined,
                        tooltip: tr('Share'),
                        semanticsLabel: tr('Share response'),
                        onPressed: () => _share(entry.text),
                      ),
                      if (isLastAssistant && _conversationId != null)
                        _ActionIconButton(
                          icon: Icons.refresh,
                          tooltip: tr('Regenerate'),
                          semanticsLabel: tr('Regenerate response'),
                          onPressed: _streaming ? null : _regenerateLast,
                        ),
                      _ActionIconButton(
                        icon: Icons.bookmark_add_outlined,
                        tooltip: tr('Save to record'),
                        semanticsLabel: tr('Save to record'),
                        onPressed: () => _saveToRecordSheet(entry),
                      ),
                      if (widget.pickMode)
                        SizedBox(
                          height: 44,
                          child: FilledButton.tonalIcon(
                            onPressed: () => Navigator.of(
                              context,
                            ).pop(RichTextConverter.toPlainText(entry.text)),
                            icon: const Icon(Icons.input, size: 17),
                            label: Text(tr('Insert into field')),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            if (entry.draft case final AiDraft draft)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: AiDraftReviewCard(
                  draft: draft,
                  client: _client,
                  canCreate: _status?.canCreateRecords ?? true,
                  generationId: entry.generationId,
                  host: widget.host,
                  onUpdated: (updated) {
                    setState(() {
                      _messages[index] = entry.copyWith(draft: updated);
                    });
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildStreamingBubble(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Align(
      alignment: Alignment.centerLeft,
      child: FractionallySizedBox(
        widthFactor: .92,
        child: Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.all(13),
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(18),
              topRight: Radius.circular(18),
              bottomLeft: Radius.circular(6),
              bottomRight: Radius.circular(18),
            ),
            border: Border.all(color: colors.outlineVariant),
          ),
          child: AiMarkdownView(markdown: _streamBuffer),
        ),
      ),
    );
  }

  Widget _buildTypingIndicator(BuildContext context) {
    final reduced = MediaQuery.disableAnimationsOf(context);
    return Align(
      alignment: Alignment.centerLeft,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Surface(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 5,
            children: [
              for (var i = 0; i < 3; i++)
                reduced
                    ? const Icon(Icons.circle, size: 7)
                    : MotionLoop(
                        duration: Duration(milliseconds: 800 + 160 * i),
                        builder: (context, value, child) => Opacity(
                          opacity: .35 + .65 * (1 - (value * 2 - 1).abs()),
                          child: child,
                        ),
                        child: const Icon(Icons.circle, size: 7),
                      ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ActionIconButton extends StatelessWidget {
  const _ActionIconButton({
    required this.icon,
    required this.tooltip,
    required this.semanticsLabel,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip, semanticsLabel;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: semanticsLabel,
      button: true,
      child: IconButton(
        tooltip: tooltip,
        constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
        padding: const EdgeInsets.all(10),
        iconSize: 20,
        onPressed: onPressed,
        icon: Icon(icon),
      ),
    );
  }
}

class _AttachmentPickerSheet extends StatefulWidget {
  const _AttachmentPickerSheet({required this.client});

  final AiAssistantClient client;

  @override
  State<_AttachmentPickerSheet> createState() => _AttachmentPickerSheetState();
}

class _AttachmentPickerSheetState extends State<_AttachmentPickerSheet> {
  static const _types = <(String, String)>[
    ('invoices', 'Invoices'),
    ('documents', 'Quotations'),
    ('companies', 'Companies'),
    ('contacts', 'Contacts'),
    ('leads', 'Leads'),
    ('deals', 'Deals'),
    ('tasks', 'Tasks'),
    ('projects', 'Projects'),
    ('tickets', 'Tickets'),
  ];

  final _search = TextEditingController();
  late final List<(String, String)> _visibleTypes = [
    for (final t in _types)
      if (widget.client.session.moduleVisibility.isVisible(
            t.$1,
            ModuleSection.any,
          ) &&
          widget.client.session.moduleVisibility.isVisible(
            t.$1,
            ModuleSection.ai,
          ))
        t,
  ];
  late String _selectedType = _visibleTypes.firstOrNull?.$1 ?? 'contacts';
  List<AiJson> _rows = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    if (_visibleTypes.isNotEmpty) {
      _load();
    } else {
      _loading = false;
    }
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final res = await widget.client.fetchLookups(
        resourceType: _selectedType,
        search: _search.text,
      );
      if (mounted) {
        setState(() {
          _rows = (res['results'] as List? ?? const [])
              .whereType<Map>()
              .map((m) => AiJson.from(m))
              .toList();
        });
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        0,
        16,
        24 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: SizedBox(
        height: 460,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 10,
          children: [
            Text(
              tr('Attach CRM record'),
              style: Theme.of(context).textTheme.titleLarge,
            ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                spacing: 6,
                children: [
                  for (final pair in _visibleTypes)
                    ChoiceChip(
                      label: Text(pair.$2),
                      selected: _selectedType == pair.$1,
                      onSelected: (_) {
                        setState(() => _selectedType = pair.$1);
                        _load();
                      },
                    ),
                ],
              ),
            ),
            TextField(
              controller: _search,
              decoration: InputDecoration(
                hintText: tr('Search record…'),
                prefixIcon: const Icon(Icons.search),
              ),
              onChanged: (_) => _load(),
              onSubmitted: (_) => _load(),
            ),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _rows.isEmpty
                  ? Center(child: Text(tr('No records found.')))
                  : ListView.builder(
                      itemCount: _rows.length,
                      itemBuilder: (_, idx) {
                        final row = _rows[idx];
                        return ListTile(
                          title: Text(row['label']?.toString() ?? ''),
                          subtitle: row['subtitle'] != null
                              ? Text(row['subtitle'].toString())
                              : null,
                          onTap: () {
                            final id = int.tryParse(
                              row['id']?.toString() ?? '',
                            );
                            if (id == null) return;
                            Navigator.of(context).pop(
                              AiRecordAttachment(
                                relType: _selectedType,
                                relId: id,
                                label: row['label']?.toString() ?? '#$id',
                              ),
                            );
                          },
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
