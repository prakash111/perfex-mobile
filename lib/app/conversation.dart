import 'package:flutter/material.dart';
import '../shared/motion.dart';
import '../shared/surfaces.dart';
import '../shared/widgets.dart';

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
                            ? 'Unread · $unread'
                            : label,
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
              const StatePanel(
                'Inbox unavailable',
                icon: Icons.mail_outline,
                message: 'Messaging is disabled on this CRM server.',
              )
            else if (results.isEmpty)
              const StatePanel('No conversations', icon: Icons.mail_outline)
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
                      if (row.unread) const Pill('Unread'),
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
              tooltip: 'Compose',
              onPressed: widget.onCompose,
              child: const Icon(Icons.edit_outlined),
            ),
          ),
      ],
    );
  }
}

class AssistantLayout extends StatefulWidget {
  const AssistantLayout({
    required this.enabled,
    this.entries = const [],
    this.waiting = false,
    this.onSend,
    super.key,
  });
  final bool enabled, waiting;
  final List<ChatEntry> entries;
  final ValueChanged<String>? onSend;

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
              const StatePanel(
                'AI Assistant is off',
                icon: Icons.auto_awesome_outlined,
                message:
                    'Ask your CRM administrator to enable the AI Assistant.',
              )
            else ...[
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
                for (final prompt in [
                  'Draft reminder',
                  'Pipeline summary',
                  'Tasks today',
                ])
                  ActionChip(
                    label: Text(prompt),
                    onPressed: widget.onSend == null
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
                decoration: const InputDecoration(hintText: 'Ask anything…'),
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
              child: const Icon(Icons.send_rounded, semanticLabel: 'Send'),
            ),
          ],
        ),
      ),
    ],
  );
}
