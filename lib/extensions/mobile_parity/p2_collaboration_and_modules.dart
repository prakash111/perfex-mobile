import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../core/session.dart';
import '../../shared/app_scaffold.dart';
import '../../shared/formatters.dart';
import '../../shared/in_app_file_viewer.dart';
import '../../shared/label_resolver.dart';
import '../../shared/record_action_registry.dart';
import '../../shared/rich_text_field.dart';
import '../../shared/surfaces.dart';
import '../../shared/widgets.dart';
import 'mobile_parity_client.dart';
import '../../i18n/app_strings.dart';

class RecordCollabSlot extends StatefulWidget {
  const RecordCollabSlot({
    required this.session,
    required this.resource,
    required this.recordId,
    super.key,
  });

  final Session session;
  final String resource;
  final String recordId;

  @override
  State<RecordCollabSlot> createState() => _RecordCollabSlotState();
}

class _RecordCollabSlotState extends State<RecordCollabSlot> {
  final _noteCtrl = TextEditingController();
  Object? _commentDoc;
  List<Json> _notes = const [];
  List<Json> _comments = const [];
  List<Json> _files = const [];
  List<Json> _activity = const [];
  List<Json> _checklists = const [];
  bool _loading = true;
  int _tab = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _noteCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final id = int.tryParse(widget.recordId);
    if (id == null) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    setState(() => _loading = true);
    try {
      final client = MobileParityClient(widget.session);
      final futures = <Future<Json>>[
        client.listNotes(widget.resource, id),
        client.listComments(widget.resource, id),
        client.listAttachments(widget.resource, id),
        client.listActivity(widget.resource, id),
        if (widget.resource == 'tasks') client.taskChecklists(id),
      ];
      final res = await Future.wait(futures);
      if (!mounted) return;
      setState(() {
        _notes = _asList(res[0]['data']);
        _comments = _asList(res[1]['data']);
        _files = _asList(res[2]['data']);
        _activity = _asList(res[3]['data']);
        if (widget.resource == 'tasks' && res.length > 4) {
          _checklists = _asList(res[4]['data']);
        }
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  List<Json> _asList(Object? raw) => [
    for (final r in (raw is List ? raw : const []))
      if (r is Map) Map<String, dynamic>.from(r),
  ];

  Future<void> _addNote() async {
    final id = int.tryParse(widget.recordId);
    final text = _noteCtrl.text.trim();
    if (id == null || text.isEmpty) return;
    await MobileParityClient(
      widget.session,
    ).createNote(widget.resource, id, text);
    _noteCtrl.clear();
    await _load();
  }

  Future<void> _addComment() async {
    final id = int.tryParse(widget.recordId);
    if (id == null || _commentDoc == null) return;
    await MobileParityClient(
      widget.session,
    ).createComment(widget.resource, id, _commentDoc!);
    _commentDoc = null;
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final id = int.tryParse(widget.recordId);
    final isTask = widget.resource == 'tasks';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            spacing: 6,
            children: [
              for (final (idx, label) in [
                (0, 'Notes (${_notes.length})'),
                (1, 'Comments (${_comments.length})'),
                (2, 'Files (${_files.length})'),
                (3, 'Activity (${_activity.length})'),
                if (isTask) (4, 'Checklists (${_checklists.length})'),
              ])
                ChoiceChip(
                  label: Text(label),
                  selected: _tab == idx,
                  onSelected: (_) => setState(() => _tab = idx),
                ),
            ],
          ),
        ),
        if (_loading)
          const Padding(
            padding: EdgeInsets.all(16),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (_tab == 0) ...[
          Row(
            spacing: 8,
            children: [
              Expanded(
                child: TextField(
                  controller: _noteCtrl,
                  decoration: InputDecoration(
                    hintText: tr('Add a staff note...'),
                    isDense: true,
                  ),
                ),
              ),
              IconButton.filled(
                onPressed: _addNote,
                icon: const Icon(Icons.send),
              ),
            ],
          ),
          for (final n in _notes)
            Surface(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 4,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          n['user']?['name']?.toString() ?? tr('Staff'),
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                      if (n['is_pinned'] == true)
                        Pill(tr('Pinned'), color: zoomViolet),
                      if (id != null)
                        IconButton(
                          icon: const Icon(Icons.delete_outline, size: 18),
                          onPressed: () async {
                            await MobileParityClient(
                              widget.session,
                            ).deleteNote(widget.resource, id, n['id'] as int);
                            unawaited(_load());
                          },
                        ),
                    ],
                  ),
                  RichTextView(document: n['body']),
                ],
              ),
            ),
        ] else if (_tab == 1) ...[
          RichTextField(
            value: _commentDoc,
            decoration: InputDecoration(labelText: tr('Add Comment')),
            onChanged: (doc) => _commentDoc = doc,
          ),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton(
              onPressed: _addComment,
              child: Text(tr('Post Comment')),
            ),
          ),
          for (final c in _comments)
            Surface(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 4,
                children: [
                  Text(
                    c['author_name']?.toString() ?? tr('Staff'),
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  RichTextView(document: c['body']),
                ],
              ),
            ),
        ] else if (_tab == 2) ...[
          if (_files.isEmpty)
            Padding(
              padding: const EdgeInsets.all(12),
              child: Text(tr('No attachments yet.')),
            ),
          for (final f in _files)
            RecordTile(
              title: f['file_name']?.toString() ?? '',
              subtitle: tr('{0} · {1} bytes', [
                f['mime_type'] ?? '',
                f['size'] ?? 0,
              ]),
              trailing: id == null
                  ? null
                  : IconButton(
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () async {
                        await MobileParityClient(
                          widget.session,
                        ).deleteAttachment(widget.resource, id, f['id'] as int);
                        unawaited(_load());
                      },
                    ),
            ),
        ] else if (_tab == 3) ...[
          if (_activity.isEmpty)
            Padding(
              padding: const EdgeInsets.all(12),
              child: Text(tr('No activity logged yet.')),
            ),
          for (final a in _activity)
            RecordTile(
              title: a['description']?.toString() ?? '',
              subtitle:
                  '${LabelResolver.humanizeKey((a['event'] ?? '').toString())} · ${AppDateTimeFormatter.formatRawDate(a['created_at']?.toString(), withTime: true)}',
            ),
        ] else if (_tab == 4 && isTask && id != null) ...[
          for (final list in _checklists)
            Surface(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    list['name']?.toString() ?? tr('Checklist'),
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  for (final item in _asList(list['items']))
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(item['description']?.toString() ?? ''),
                      value: item['completed'] == true,
                      onChanged: (_) async {
                        await MobileParityClient(
                          widget.session,
                        ).toggleChecklistItem(id, item['id'] as int);
                        unawaited(_load());
                      },
                    ),
                ],
              ),
            ),
        ],
      ],
    );
  }
}

class P2InboxScreen extends StatefulWidget {
  const P2InboxScreen({required this.session, super.key});

  final Session session;

  @override
  State<P2InboxScreen> createState() => _P2InboxScreenState();
}

class _P2InboxScreenState extends State<P2InboxScreen> {
  List<Json> _conversations = const [];
  bool _loading = true;
  String? _error;
  String _status = '';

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
      ).listConversations(status: _status);
      if (mounted) {
        setState(() {
          _conversations = [
            for (final c in (res['data'] as List? ?? const []))
              if (c is Map) Map<String, dynamic>.from(c),
          ];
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

  @override
  Widget build(BuildContext context) {
    return AppScaffold(
      title: tr('Inbox & Conversations'),
      parentRoute: '/more',
      body: Column(
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Row(
              spacing: 6,
              children: [
                for (final (k, lbl) in const [
                  ('', 'All'),
                  ('open', 'Open'),
                  ('snoozed', 'Snoozed'),
                  ('done', 'Done'),
                ])
                  ChoiceChip(
                    label: Text(lbl),
                    selected: _status == k,
                    onSelected: (_) {
                      setState(() => _status = k);
                      unawaited(_load());
                    },
                  ),
              ],
            ),
          ),
          Expanded(
            child: _loading
                ? const SkeletonList()
                : _error != null
                ? StatePanel(
                    tr('Unable to load inbox'),
                    message: _error,
                    action: _load,
                  )
                : _conversations.isEmpty
                ? StatePanel(tr('Inbox is empty'), icon: Icons.inbox_outlined)
                : RefreshIndicator(
                    onRefresh: _load,
                    child: ListView.builder(
                      padding: const EdgeInsets.all(16),
                      itemCount: _conversations.length,
                      itemBuilder: (ctx, i) {
                        final c = _conversations[i];
                        return RecordTile(
                          title: c['subject']?.toString() ?? '',
                          subtitle:
                              '${c['channel']?['name'] ?? ''} · ${c['assignee']?['name'] ?? tr('Unassigned')}',
                          trailing: Pill(
                            c['status']?.toString() ?? '',
                            color: zoomViolet,
                          ),
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => _ConversationThreadScreen(
                                session: widget.session,
                                conversationId: c['id'] as int,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _ConversationThreadScreen extends StatefulWidget {
  const _ConversationThreadScreen({
    required this.session,
    required this.conversationId,
  });

  final Session session;
  final int conversationId;

  @override
  State<_ConversationThreadScreen> createState() =>
      _ConversationThreadScreenState();
}

class _ConversationThreadScreenState extends State<_ConversationThreadScreen> {
  Json? _conv;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final res = await MobileParityClient(
        widget.session,
      ).getConversation(widget.conversationId);
      if (mounted) {
        setState(() {
          _conv = res;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final msgs = [
      for (final m in (_conv?['messages'] as List? ?? const []))
        if (m is Map) Map<String, dynamic>.from(m),
    ];
    return AppScaffold(
      title: _conv?['subject']?.toString() ?? tr('Conversation'),
      parentRoute: '/more/ext/parity/inbox',
      actions: [
        PopupMenuButton<String>(
          onSelected: (status) async {
            await MobileParityClient(widget.session).setConversationStatus(
              widget.conversationId,
              status,
              snoozedUntil: status == 'snoozed'
                  ? DateTime.now()
                        .add(const Duration(days: 1))
                        .toIso8601String()
                  : null,
            );
            unawaited(_load());
          },
          itemBuilder: (_) => [
            PopupMenuItem(value: 'open', child: Text(tr('Mark Open'))),
            PopupMenuItem(value: 'snoozed', child: Text(tr('Snooze 24h'))),
            PopupMenuItem(value: 'done', child: Text(tr('Mark Done'))),
          ],
        ),
      ],
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: msgs.length,
              itemBuilder: (_, i) {
                final m = msgs[i];
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Surface(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 4,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              m['author_name']?.toString() ?? '',
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            if (m['is_internal'] == true)
                              Pill(tr('Internal Note'), color: zoomAmber),
                          ],
                        ),
                        RichTextView(document: m['body']),
                      ],
                    ),
                  ),
                );
              },
            ),
    );
  }
}

class P2PartyStatementSheet extends StatefulWidget {
  const P2PartyStatementSheet({
    required this.session,
    required this.partyType,
    required this.partyId,
    super.key,
  });

  final Session session;
  final String partyType;
  final int partyId;

  static Future<void> show(
    BuildContext context,
    Session session,
    String partyType,
    int partyId,
  ) => showAppSheet<void>(
    context: context,
    builder: (_) => P2PartyStatementSheet(
      session: session,
      partyType: partyType,
      partyId: partyId,
    ),
  );

  @override
  State<P2PartyStatementSheet> createState() => _P2PartyStatementSheetState();
}

class _P2PartyStatementSheetState extends State<P2PartyStatementSheet> {
  Json? _data;
  bool _loading = true;
  String _period = 'this_month';

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final res = await MobileParityClient(
        widget.session,
      ).getStatement(widget.partyType, widget.partyId, period: _period);
      if (mounted) {
        setState(() {
          _data = res;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  tr('Account Statement'),
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 16,
                  ),
                ),
              ),
              IconButton(
                tooltip: tr('Open PDF'),
                icon: const Icon(Icons.picture_as_pdf_outlined),
                onPressed: () => unawaited(
                  InAppFileViewerScreen.openFromEndpoint(
                    context,
                    widget.session,
                    endpointPath:
                        'mobile/statements/${widget.partyType}/${widget.partyId}',
                    query: {'period': _period, 'format': 'pdf'},
                    title: tr('Account Statement'),
                    fileName: 'statement-${widget.partyId}.pdf',
                  ),
                ),
              ),
              IconButton(
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(Icons.close),
              ),
            ],
          ),
          DropdownButtonFormField<String>(
            initialValue: _period,
            decoration: InputDecoration(labelText: tr('Period')),
            items: [
              DropdownMenuItem(
                value: 'this_month',
                child: Text(tr('This Month')),
              ),
              DropdownMenuItem(
                value: 'last_month',
                child: Text(tr('Last Month')),
              ),
              DropdownMenuItem(
                value: 'this_year',
                child: Text(tr('This Year')),
              ),
              DropdownMenuItem(value: 'all', child: Text(tr('All Time'))),
            ],
            onChanged: (v) {
              if (v != null) {
                setState(() => _period = v);
                unawaited(_load());
              }
            },
          ),
          if (_loading)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_data != null)
            Surface(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 6,
                children: [
                  Text(
                    tr('Range: {0} to {1}', [
                      _data!['start_date'],
                      _data!['end_date'],
                    ]),
                  ),
                  Text(
                    tr('Balance Due: {0}', [
                      _data!['summary']?['formatted_balance_due'] ??
                          MoneyFormatter.format(
                            _data!['summary']?['balance_due'] ?? 0,
                            currency: _data!['currency']?.toString(),
                            symbol: _data!['currency_symbol']?.toString(),
                          ),
                    ]),
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  Text(
                    tr('Entries: {0}', [
                      (_data!['entries'] as List? ?? const []).length,
                    ]),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

Future<void> runWorkflowActionSheet(
  BuildContext context,
  Session session,
  String resource,
  int recordId,
  Json row,
) async {
  final client = MobileParityClient(session);
  final actions = RecordActionRegistry.workflowActionsForRecord(
    resource: resource,
    row: row,
    onWorkflow: (act) async {
      switch (resource) {
        case 'leads':
          await client.leadAction(recordId, act);
        case 'deals':
          await client.dealAction(recordId, act);
        case 'tasks':
          await client.taskAction(recordId, act);
        case 'documents':
          await client.documentAction(recordId, act);
        case 'credit_notes':
          await client.creditNoteAction(recordId, act);
        case 'expenses':
          await client.expenseAction(recordId, act);
        case 'contacts':
          await client.toggleContactBookmark(recordId);
      }
    },
    onViewPdf: () {
      final seg = resource == 'credit_notes' ? 'credit-notes' : 'documents';
      unawaited(
        InAppFileViewerScreen.openFromEndpoint(
          context,
          session,
          endpointPath: 'mobile/$seg/$recordId/actions/pdf',
          title: resource == 'credit_notes'
              ? tr('Credit Note #{0}', [recordId])
              : tr('Document #{0}', [recordId]),
          fileName: '$seg-$recordId.pdf',
        ),
      );
    },
    onStatement: () {
      unawaited(
        P2PartyStatementSheet.show(context, session, resource, recordId),
      );
    },
  );
  await showAppSheet<void>(
    context: context,
    builder: (ctx) => AppSheetFrame(
      title: RecordActionRegistry.sheetTitleForResource(resource),
      icon: Icons.tune_rounded,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (actions.isEmpty)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(tr('No actions available for the current status.')),
            )
          else
            for (final act in actions)
              ListTile(
                leading: Icon(
                  act.icon,
                  color: act.destructive
                      ? Theme.of(ctx).colorScheme.error
                      : null,
                ),
                title: Text(act.label),
                onTap: () {
                  Navigator.of(ctx).pop();
                  act.onTap();
                },
              ),
        ],
      ),
    ),
  );
}
