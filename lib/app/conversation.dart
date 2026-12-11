import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import '../core/session.dart';
import '../shared/motion.dart';
import '../shared/surfaces.dart';
import '../shared/widgets.dart';
import '../i18n/app_strings.dart';

typedef InboxItem = ({
  String name,
  String preview,
  String time,
  String category,
  bool unread,
});
typedef ChatEntry = ({bool outgoing, String text});

class InboxLayout extends StatefulWidget {
  const InboxLayout({
    required this.enabled,
    this.items = const [],
    this.onCompose,
    this.onOpen,
    super.key,
  });
  final bool enabled;
  final List<InboxItem> items;
  final VoidCallback? onCompose;
  final ValueChanged<InboxItem>? onOpen;

  @override
  State<InboxLayout> createState() => _InboxLayoutState();
}

class _InboxLayoutState extends State<InboxLayout> {
  String filter = 'All';

  @override
  Widget build(BuildContext context) {
    final unread = widget.items.where((row) => row.unread).length;
    final results = widget.items.where(
      (row) => switch (filter) {
        'Unread' => row.unread,
        'Tickets' || 'Sent' => row.category == filter,
        _ => true,
      },
    );
    return Stack(
      children: [
        ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 84),
          children: [
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                spacing: 8,
                children: [
                  for (final label in ['All', 'Unread', 'Tickets', 'Sent'])
                    ChoiceChip(
                      label: Text(
                        label == 'Unread' && unread > 0
                            ? tr('Unread · {0}', [unread])
                            : tr(label),
                      ),
                      selected: filter == label,
                      onSelected: widget.enabled
                          ? (_) => setState(() => filter = label)
                          : null,
                    ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            if (!widget.enabled)
              StatePanel(
                tr('Inbox unavailable'),
                icon: Icons.mail_outline,
                message: tr('Messaging is disabled on this CRM server.'),
              )
            else if (results.isEmpty)
              StatePanel(tr('No conversations'), icon: Icons.mail_outline)
            else
              for (final (index, row) in results.indexed)
                RecordTile(
                  title: row.name,
                  subtitle: row.preview,
                  animationOrder: index,
                  onTap: widget.onOpen == null
                      ? null
                      : () => widget.onOpen!(row),
                  trailing: Column(
                    spacing: 5,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        row.time,
                        style: Theme.of(context).textTheme.labelSmall,
                      ),
                      if (row.unread) Pill(tr('Unread')),
                    ],
                  ),
                ),
          ],
        ),
        if (widget.enabled && widget.onCompose != null)
          Positioned(
            right: 16,
            bottom: 12,
            child: FloatingActionButton(
              tooltip: tr('Compose'),
              onPressed: widget.onCompose,
              child: const Icon(Icons.edit_outlined),
            ),
          ),
      ],
    );
  }
}

class WorkspaceAssistant extends StatefulWidget {
  const WorkspaceAssistant({required this.session, super.key});

  final Session session;

  @override
  State<WorkspaceAssistant> createState() => _WorkspaceAssistantState();
}

class _WorkspaceAssistantState extends State<WorkspaceAssistant> {
  static const path = 'flutter/v1/assistant';
  final cancellation = CancelToken();
  final messages = <ChatEntry>[];
  String? status, failure, pending, retryMessage;
  bool loading = true;

  @override
  void initState() {
    super.initState();
    unawaited(refresh());
  }

  @override
  void dispose() {
    cancellation.cancel();
    super.dispose();
  }

  Future<void> refresh() async {
    setState(() {
      loading = true;
      failure = null;
    });
    try {
      final response = await widget.session.call(
        path,
        cancelToken: cancellation,
      );
      if (!mounted) return;
      setState(
        () => status = response is Map ? response['status'] as String? : null,
      );
    } catch (error) {
      if (!mounted) return;
      setState(() {
        status = null;
        failure = error is DioException && error.response?.statusCode == 404
            ? 'This workspace needs a newer mobile connector.'
            : errorText(error);
      });
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> send(String text) async {
    if (status != 'ready' || pending != null) return;
    if (text.runes.length > 2000) {
      setState(() {
        retryMessage = null;
        failure = 'Use 2,000 characters or fewer.';
      });
      return;
    }
    setState(() {
      pending = text;
      failure = null;
      retryMessage = null;
    });
    try {
      final history = messages.skip(
        messages.length > 8 ? messages.length - 8 : 0,
      );
      final response = await widget.session.call(
        path,
        method: 'POST',
        cancelToken: cancellation,
        data: {
          'message': text,
          'history': [
            for (final entry in history)
              {
                'role': entry.outgoing ? 'user' : 'assistant',
                'text': entry.text,
              },
          ],
        },
      );
      final reply = response is Map ? response['reply'] : null;
      if (reply is! String || reply.trim().isEmpty) {
        throw FormatException(tr('The assistant returned an empty reply.'));
      }
      if (!mounted) return;
      setState(
        () => messages.addAll([
          (outgoing: true, text: text),
          (outgoing: false, text: reply),
        ]),
      );
    } catch (error) {
      if (!mounted) return;
      final data = error is DioException ? error.response?.data : null;
      final code = data is Map ? data['code'] : null;
      setState(() {
        if (code == 'disabled' ||
            code == 'restricted' ||
            code == 'provider_not_configured') {
          status = code as String;
        } else {
          failure = errorText(error);
          retryMessage = text;
        }
      });
    } finally {
      if (mounted) setState(() => pending = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (loading) return const Center(child: CircularProgressIndicator());
    final ready = status == 'ready';
    final (title, message) = switch (status) {
      'disabled' => (
        'AI Assistant is off',
        'Ask your CRM administrator to enable the AI Assistant.',
      ),
      'restricted' => (
        'AI Assistant access restricted',
        'Ask your CRM administrator to grant AI access to your staff role.',
      ),
      'provider_not_configured' => (
        'AI provider needs setup',
        'Ask your CRM administrator to configure an AI text provider in Settings.',
      ),
      _ => (
        'AI Assistant unavailable',
        failure ?? 'Couldn’t check the assistant. Try again.',
      ),
    };
    return AssistantLayout(
      enabled: ready,
      unavailable: ready
          ? null
          : StatePanel(
              title,
              icon: Icons.auto_awesome_outlined,
              message: message,
              action: refresh,
            ),
      intro:
          'Draft a message, turn notes into a checklist, or summarize text you share here.',
      prompts: const [
        'Draft a payment reminder',
        'Draft a follow-up',
        'Create a task checklist',
      ],
      waiting: pending != null,
      entries: [
        ...messages,
        if (pending case final String text) (outgoing: true, text: text),
      ],
      onSend: send,
      error: ready && failure != null
          ? StatePanel(
              tr('Couldn’t send message'),
              message: failure,
              action: retryMessage == null ? null : () => send(retryMessage!),
            )
          : null,
    );
  }
}

class AssistantLayout extends StatefulWidget {
  const AssistantLayout({
    required this.enabled,
    this.entries = const [],
    this.waiting = false,
    this.onSend,
    this.unavailable,
    this.intro,
    this.error,
    this.prompts = const ['Draft reminder', 'Pipeline summary', 'Tasks today'],
    super.key,
  });
  final bool enabled, waiting;
  final List<ChatEntry> entries;
  final ValueChanged<String>? onSend;
  final Widget? unavailable, error;
  final String? intro;
  final List<String> prompts;

  @override
  State<AssistantLayout> createState() => _AssistantLayoutState();
}

class _AssistantLayoutState extends State<AssistantLayout> {
  final controller = TextEditingController();

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  void send() {
    final value = controller.text.trim();
    if (value.isEmpty || widget.onSend == null) return;
    widget.onSend!(value);
    controller.clear();
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Expanded(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (!widget.enabled)
              widget.unavailable ??
                  StatePanel(
                    tr('AI Assistant is off'),
                    icon: Icons.auto_awesome_outlined,
                    message: tr(
                      'Ask your CRM administrator to enable the AI Assistant.',
                    ),
                  )
            else ...[
              if (widget.entries.isEmpty && widget.intro != null)
                StatePanel(
                  tr('AI Assistant'),
                  icon: Icons.auto_awesome_outlined,
                  message: widget.intro,
                ),
              for (final (index, entry) in widget.entries.indexed)
                Align(
                  alignment: entry.outgoing
                      ? Alignment.centerRight
                      : Alignment.centerLeft,
                  child: Reveal(
                    order: index,
                    child: FractionallySizedBox(
                      widthFactor: .84,
                      child: Container(
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.all(13),
                        decoration: BoxDecoration(
                          gradient: entry.outgoing
                              ? brandGradient(context)
                              : null,
                          color: entry.outgoing
                              ? null
                              : Theme.of(context).colorScheme.surface,
                          borderRadius: BorderRadius.only(
                            topLeft: const Radius.circular(18),
                            topRight: const Radius.circular(18),
                            bottomLeft: Radius.circular(
                              entry.outgoing ? 18 : 6,
                            ),
                            bottomRight: Radius.circular(
                              entry.outgoing ? 6 : 18,
                            ),
                          ),
                        ),
                        child: Text(
                          entry.text,
                          style: TextStyle(
                            color: entry.outgoing ? Colors.white : null,
                            height: 1.4,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              if (widget.error case final Widget error) error,
              if (widget.waiting)
                Align(
                  alignment: Alignment.centerLeft,
                  child: Surface(
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 5,
                      children: [
                        for (var i = 0; i < 3; i++)
                          MotionLoop(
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
            ],
          ],
        ),
      ),
      if (widget.enabled)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              spacing: 7,
              children: [
                for (final prompt in widget.prompts)
                  ActionChip(
                    label: Text(prompt),
                    onPressed: widget.onSend == null || widget.waiting
                        ? null
                        : () => widget.onSend!(prompt),
                  ),
              ],
            ),
          ),
        ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
        child: Row(
          spacing: 6,
          children: [
            Expanded(
              child: TextField(
                controller: controller,
                enabled:
                    widget.enabled && widget.onSend != null && !widget.waiting,
                decoration: InputDecoration(hintText: tr('Ask anything…')),
                textInputAction: TextInputAction.send,
                onSubmitted: (_) => send(),
              ),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                minimumSize: const Size.square(47),
                padding: EdgeInsets.zero,
              ),
              onPressed:
                  widget.enabled && widget.onSend != null && !widget.waiting
                  ? send
                  : null,
              child: Icon(Icons.send_rounded, semanticLabel: tr('Send')),
            ),
          ],
        ),
      ),
    ],
  );
}
