import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/extension_registry.dart';
import '../../shared/surfaces.dart';
import '../../shared/widgets.dart';
import 'ai_assistant_screen.dart';
import 'ai_client.dart';
import 'ai_models.dart';
import 'rich_text_converter.dart';

class AiRecordHistorySlot extends StatefulWidget {
  const AiRecordHistorySlot({
    required this.host,
    required this.relType,
    required this.relId,
    required this.recordLabel,
    this.shrinkWrap = false,
    super.key,
  });

  final ExtensionHostContext host;
  final String relType;
  final String relId;
  final String recordLabel;
  final bool shrinkWrap;

  @override
  State<AiRecordHistorySlot> createState() => _AiRecordHistorySlotState();
}

class _AiRecordHistorySlotState extends State<AiRecordHistorySlot> {
  late final AiAssistantClient _client = AiAssistantClient(widget.host.session);
  List<AiGenerationItem> _items = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await _client.fetchRecordHistory(
        widget.relType,
        widget.relId,
      );
      if (mounted) setState(() => _items = res.items);
    } catch (err) {
      if (mounted) setState(() => _error = err.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _openInAssistant({int? conversationId}) {
    final parsedId = int.tryParse(widget.relId);
    Navigator.of(context)
        .push(
          MaterialPageRoute<void>(
            builder: (_) => AiAssistantScreen(
              session: widget.host.session,
              host: widget.host,
              initialConversationId: conversationId,
              initialAttachment: parsedId == null
                  ? null
                  : AiRecordAttachment(
                      relType: widget.relType,
                      relId: parsedId,
                      label: widget.recordLabel,
                    ),
            ),
          ),
        )
        .then((_) {
          if (mounted) _load();
        });
  }

  Future<void> _copy(AiGenerationItem item) async {
    await Clipboard.setData(
      ClipboardData(text: RichTextConverter.toPlainText(item.response)),
    );
    await HapticFeedback.selectionClick();
    if (mounted) toast(context, 'Copied');
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      shrinkWrap: widget.shrinkWrap,
      physics: widget.shrinkWrap ? const NeverScrollableScrollPhysics() : null,
      padding: const EdgeInsets.only(bottom: 16),
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: FilledButton.tonalIcon(
            onPressed: () => _openInAssistant(),
            icon: const Icon(Icons.auto_awesome_outlined),
            label: Text('Ask AI about ${widget.recordLabel}'),
          ),
        ),
        if (_loading)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (_error != null)
          StatePanel('Couldn’t load AI history', message: _error, action: _load)
        else if (_items.isEmpty)
          const Surface(
            child: Text('No AI generations linked to this record yet.'),
          )
        else
          for (final item in _items)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Surface(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 6,
                  children: [
                    Text(
                      item.prompt,
                      style: Theme.of(context).textTheme.labelLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      RichTextConverter.toPlainText(item.response),
                      maxLines: 4,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Row(
                      spacing: 8,
                      children: [
                        Semantics(
                          label: 'Copy response',
                          button: true,
                          child: SizedBox(
                            height: 44,
                            child: OutlinedButton.icon(
                              onPressed: () => _copy(item),
                              icon: const Icon(Icons.copy_outlined, size: 17),
                              label: const Text('Copy'),
                            ),
                          ),
                        ),
                        SizedBox(
                          height: 44,
                          child: TextButton.icon(
                            onPressed: () => _openInAssistant(
                              conversationId: item.conversationId,
                            ),
                            icon: const Icon(Icons.open_in_new, size: 17),
                            label: const Text('Open in assistant'),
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
