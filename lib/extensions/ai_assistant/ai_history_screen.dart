import 'package:flutter/material.dart';

import '../../core/module_visibility.dart';
import '../../core/session.dart';
import '../../shared/app_scaffold.dart';
import '../../shared/module_unavailable_screen.dart';
import '../../shared/surfaces.dart';
import '../../shared/widgets.dart';
import 'ai_client.dart';
import 'ai_models.dart';
import '../../i18n/app_strings.dart';

class AiHistoryScreen extends StatefulWidget {
  const AiHistoryScreen({
    required this.session,
    this.onOpenConversation,
    super.key,
  });

  final Session session;
  final ValueChanged<int>? onOpenConversation;

  @override
  State<AiHistoryScreen> createState() => _AiHistoryScreenState();
}

class _AiHistoryScreenState extends State<AiHistoryScreen> {
  static const _filters = <(String, String)>[
    ('all', 'All'),
    ('invoices', 'Invoices'),
    ('documents', 'Quotations'),
    ('companies', 'Companies'),
    ('contacts', 'Contacts'),
    ('leads', 'Leads'),
    ('deals', 'Deals'),
    ('tasks', 'Tasks'),
    ('projects', 'Projects'),
    ('tickets', 'Tickets'),
    ('none', 'General'),
  ];

  late final AiAssistantClient _client = AiAssistantClient(widget.session);
  final _searchController = TextEditingController();

  List<AiConversationSummary> _items = const [];
  String _relType = 'all';
  int _page = 1;
  int _lastPage = 1;
  bool _loading = true;
  bool _fromCache = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _load({int page = 1, bool append = false}) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await _client.fetchHistory(
        search: _searchController.text,
        relType: _relType,
        page: page,
      );
      if (!mounted) return;
      setState(() {
        _items = append ? [..._items, ...result.items] : result.items;
        _page = result.currentPage;
        _lastPage = result.lastPage;
        _fromCache = result.fromCache;
      });
    } catch (err) {
      if (!mounted) return;
      setState(() => _error = aiErrorMessage(err));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _rename(AiConversationSummary item) async {
    final controller = TextEditingController(text: item.title);
    final updated = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Rename conversation')),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 180,
          decoration: InputDecoration(labelText: tr('Title')),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(tr('Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, controller.text.trim()),
            child: Text(tr('Save')),
          ),
        ],
      ),
    );
    controller.dispose();
    if (updated == null || updated.isEmpty || !mounted) return;
    await _client.updateConversation(item.id, title: updated);
    await _load();
  }

  Future<void> _togglePin(AiConversationSummary item) async {
    await _client.updateConversation(item.id, pinned: !item.pinned);
    await _load();
  }

  Future<void> _deleteItem(AiConversationSummary item) async {
    await _client.deleteConversation(item.id);
    await _load();
  }

  Future<void> _clearAll() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Clear AI history?')),
        content: Text(
          tr('Unpinned conversations will be removed from your AI history.'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(tr('Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr('Clear')),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;
    await _client.clearHistory();
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final visibility = widget.session.moduleVisibility;
    if (!visibility.isVisible('ai_assistant', ModuleSection.any) ||
        !visibility.isVisible('ai_assistant', ModuleSection.ai)) {
      return AppScaffold(
        title: tr('AI history'),
        parentRoute: '/more',
        body: const ModuleUnavailableView(),
      );
    }
    final visibleFilters = [
      for (final f in _filters)
        if (f.$1 == 'all' ||
            f.$1 == 'none' ||
            (visibility.isVisible(f.$1, ModuleSection.any) &&
                visibility.isVisible(f.$1, ModuleSection.ai)))
          f,
    ];
    final grouped = <String, List<AiConversationSummary>>{};
    for (final item in _items) {
      final rel = item.relType.trim();
      if (rel.isNotEmpty &&
          rel != 'none' &&
          (!visibility.isVisible(rel, ModuleSection.any) ||
              !visibility.isVisible(rel, ModuleSection.ai))) {
        continue;
      }
      grouped.putIfAbsent(item.dateGroup, () => []).add(item);
    }

    return AppScaffold(
      title: tr('AI history'),
      parentRoute: '/more',
      hasInlineSearch: true,
      actions: [
        IconButton(
          tooltip: tr('Clear history'),
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          onPressed: _items.isEmpty ? null : _clearAll,
          icon: const Icon(Icons.delete_sweep_outlined),
        ),
      ],
      body: RefreshIndicator(
        onRefresh: () => _load(),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            TextField(
              controller: _searchController,
              decoration: InputDecoration(
                hintText: tr('Search AI history…'),
                prefixIcon: const Icon(Icons.search),
              ),
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => _load(),
              onChanged: (_) => _load(),
            ),
            const SizedBox(height: 10),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                spacing: 6,
                children: [
                  for (final filter in visibleFilters)
                    ChoiceChip(
                      label: Text(filter.$2),
                      selected: _relType == filter.$1,
                      onSelected: (_) {
                        setState(() => _relType = filter.$1);
                        _load();
                      },
                    ),
                ],
              ),
            ),
            if (_fromCache)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Pill(tr('Showing offline cache')),
              ),
            const SizedBox(height: 12),
            if (_loading && _items.isEmpty)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_error != null && _items.isEmpty)
              StatePanel(
                tr('Couldn’t load history'),
                message: _error,
                action: _load,
              )
            else if (_items.isEmpty)
              StatePanel(
                tr('No AI history yet'),
                icon: Icons.history,
                message: tr('Your prompts and drafts will appear here.'),
              )
            else ...[
              for (final entry in grouped.entries) ...[
                Padding(
                  padding: const EdgeInsets.only(top: 8, bottom: 6),
                  child: Text(
                    entry.key,
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                for (final item in entry.value)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Surface(
                      padding: EdgeInsets.zero,
                      child: ListTile(
                        leading: Icon(
                          item.pinned
                              ? Icons.push_pin
                              : Icons.chat_bubble_outline,
                          color: item.pinned
                              ? Theme.of(context).colorScheme.primary
                              : null,
                        ),
                        title: Text(
                          item.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: 4,
                          children: [
                            if (item.preview != null &&
                                item.preview!.isNotEmpty)
                              Text(
                                item.preview!,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                            if (item.relLabel != null)
                              Pill('${item.relType}: ${item.relLabel}'),
                          ],
                        ),
                        trailing: PopupMenuButton<String>(
                          tooltip: tr('Conversation actions'),
                          onSelected: (action) {
                            switch (action) {
                              case 'pin':
                                _togglePin(item);
                              case 'rename':
                                _rename(item);
                              case 'delete':
                                _deleteItem(item);
                            }
                          },
                          itemBuilder: (_) => [
                            PopupMenuItem(
                              value: 'pin',
                              child: Text(
                                item.pinned ? tr('Unpin') : tr('Pin'),
                              ),
                            ),
                            PopupMenuItem(
                              value: 'rename',
                              child: Text(tr('Rename')),
                            ),
                            PopupMenuItem(
                              value: 'delete',
                              child: Text(tr('Delete')),
                            ),
                          ],
                        ),
                        onTap: () {
                          if (widget.onOpenConversation != null) {
                            widget.onOpenConversation!(item.id);
                          } else {
                            Navigator.of(context).pop(item.id);
                          }
                        },
                      ),
                    ),
                  ),
              ],
              if (_page < _lastPage)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: OutlinedButton(
                    onPressed: _loading
                        ? null
                        : () => _load(page: _page + 1, append: true),
                    child: Text(tr('Load more')),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}
