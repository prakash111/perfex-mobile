import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/theme.dart';
import '../../core/extension_registry.dart';
import '../../shared/surfaces.dart';
import '../../shared/widgets.dart';
import 'ai_assistant_extension.dart';
import 'ai_assistant_screen.dart';
import 'ai_client.dart';
import 'ai_models.dart';
import 'rich_text_converter.dart';
import '../../i18n/app_strings.dart';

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
  late AiAssistantClient _client = AiAssistantClient(widget.host.session);
  List<AiGenerationItem> _items = const [];
  String? _serverRelLabel;
  bool _loading = true;
  bool _fromCache = false;
  AiExtensionException? _error;

  String get _effectiveLabel {
    final server = _serverRelLabel?.trim() ?? '';
    if (server.isNotEmpty &&
        !RegExp(r'^#?\d+$').hasMatch(server) &&
        !server.endsWith('#${widget.relId}')) {
      return server;
    }
    final passed = widget.recordLabel.trim();
    if (passed.isNotEmpty &&
        !RegExp(r'^#?\d+$').hasMatch(passed) &&
        passed != 'Record #${widget.relId}') {
      return passed;
    }
    return 'this ${singularAiRecordNoun(widget.relType)}';
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant AiRecordHistorySlot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.host.session != widget.host.session ||
        oldWidget.relType != widget.relType ||
        oldWidget.relId != widget.relId) {
      _client = AiAssistantClient(widget.host.session);
      _items = const [];
      _serverRelLabel = null;
      _error = null;
      _fromCache = false;
      _load();
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
      _fromCache = false;
    });
    try {
      final res = await _client.fetchRecordHistory(
        widget.relType,
        widget.relId,
      );
      if (mounted) {
        setState(() {
          _items = res.items;
          _serverRelLabel = res.relLabel;
          _fromCache = res.fromCache;
        });
      }
    } on AiExtensionException catch (err) {
      if (mounted) setState(() => _error = err);
    } catch (err) {
      if (mounted) {
        setState(() {
          _error = AiExtensionException('error', aiErrorMessage(err));
        });
      }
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
                      label: _effectiveLabel,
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
    if (mounted) toast(context, tr('Copied'));
  }

  Future<void> _copyDiagnostics(AiExtensionException error) async {
    final details = [
      'AI History Diagnostic Report',
      'Endpoint: mobile/ai/records/${widget.relType}/${widget.relId}/history',
      'Status: ${error.statusCode ?? 'unknown'}',
      'Code: ${error.code}',
      if (error.reason != null) 'Reason: ${error.reason}',
      if (error.requestId != null) 'Request ID: ${error.requestId}',
      'Message: ${error.message}',
      'Timestamp: ${DateTime.now().toUtc().toIso8601String()}',
    ].join('\n');
    await Clipboard.setData(ClipboardData(text: details));
    await HapticFeedback.selectionClick();
    if (mounted) toast(context, tr('Diagnostic details copied'));
  }

  @override
  Widget build(BuildContext context) {
    final noun = singularAiRecordNoun(widget.relType);
    final buttonLabel = 'Ask AI about $_effectiveLabel';

    return ListView(
      shrinkWrap: widget.shrinkWrap,
      physics: widget.shrinkWrap ? const NeverScrollableScrollPhysics() : null,
      padding: const EdgeInsets.only(bottom: 16),
      children: [
        if (!(_error?.isPermissionOrDisabled ?? false))
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: FilledButton.tonalIcon(
              onPressed: (_error?.isOffline ?? false)
                  ? null
                  : () => _openInAssistant(),
              icon: const Icon(Icons.auto_awesome_outlined),
              label: Text(buttonLabel),
            ),
          ),
        if (_fromCache)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Surface(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(
                spacing: 8,
                children: [
                  const Icon(
                    Icons.wifi_off_outlined,
                    size: 18,
                    color: zoomAmber,
                  ),
                  Expanded(
                    child: Text(
                      tr('Offline — showing previously cached AI history.'),
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  TextButton(onPressed: _load, child: Text(tr('Retry'))),
                ],
              ),
            ),
          ),
        if (_loading)
          const SkeletonList(shrinkWrap: true, count: 3)
        else if (_error != null)
          _buildErrorState(context, _error!)
        else if (_items.isEmpty)
          Surface(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 10,
              children: [
                Text(
                  tr('No AI history for this {0} yet', [noun]),
                  style: Theme.of(
                    context,
                  ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                ),
                Text(
                  tr('Start a conversation to generate notes, drafts, or summaries linked to this record.'),
                ),
              ],
            ),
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
                          label: tr('Copy response'),
                          button: true,
                          child: SizedBox(
                            height: 44,
                            child: OutlinedButton.icon(
                              onPressed: () => _copy(item),
                              icon: const Icon(Icons.copy_outlined, size: 17),
                              label: Text(tr('Copy')),
                            ),
                          ),
                        ),
                        SizedBox(
                          height: 44,
                          child: TextButton.icon(
                            onPressed: () => _openInAssistant(
                              conversationId: item.conversationId,
                            ),
                            icon: const Icon(
                              Icons.open_in_new_outlined,
                              size: 17,
                            ),
                            label: Text(tr('Open in assistant')),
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

  Widget _buildErrorState(BuildContext context, AiExtensionException error) {
    if (error.isOffline) {
      return StatePanel(
        tr('No internet connection'),
        message: error.message,
        icon: Icons.wifi_off_outlined,
        action: _load,
      );
    }

    if (error.isPermissionOrDisabled) {
      final isDisabled =
          error.code == 'extension_disabled' ||
          error.code == 'kill_switch' ||
          error.code == 'disabled';
      return Surface(
        child: Row(
          spacing: 12,
          children: [
            Icon(
              isDisabled ? Icons.extension_off_outlined : Icons.lock_outline,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 4,
                children: [
                  Text(
                    isDisabled
                        ? tr('AI Assistant unavailable')
                        : tr('Permission required'),
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  Text(
                    error.message,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    final diagParts = <String>[
      'Code: ${error.code}',
      if (error.requestId != null && error.requestId!.isNotEmpty)
        'Ref: ${error.requestId}',
    ].join(' · ');

    return Surface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          Row(
            spacing: 10,
            children: [
              Icon(
                Icons.error_outline,
                color: Theme.of(context).colorScheme.error,
              ),
              Expanded(
                child: Text(
                  tr('Couldn’t load AI history'),
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            ],
          ),
          Text(error.message),
          Text(
            diagParts,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          Row(
            spacing: 8,
            children: [
              Expanded(
                child: FilledButton(
                  onPressed: _load,
                  child: Text(tr('Retry')),
                ),
              ),
              OutlinedButton.icon(
                onPressed: () => _copyDiagnostics(error),
                icon: const Icon(Icons.bug_report_outlined, size: 17),
                label: Text(tr('Report problem')),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
