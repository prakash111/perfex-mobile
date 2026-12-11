import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../core/session.dart';
import '../extensions/mobile_parity/mobile_parity_client.dart';
import '../shared/app_scaffold.dart';
import '../shared/formatters.dart';
import '../shared/in_app_file_viewer.dart';
import '../shared/label_resolver.dart';
import '../shared/record_inputs.dart';
import '../shared/rich_text_field.dart';
import '../shared/surfaces.dart';
import '../shared/widgets.dart';
import 'dashboard.dart';
import 'navigation.dart';
import 'quote_wizard_screen.dart';
import 'theme.dart';
import '../i18n/app_strings.dart';

Color _docStatusColor(String status, {bool isExpired = false}) {
  if (isExpired) return zoomCoral;
  return switch (status.toLowerCase()) {
    'accepted' || 'converted' => zoomTeal,
    'declined' => zoomCoral,
    'sent' => zoomAmber,
    _ => zoomViolet,
  };
}

IconData _docStatusIcon(String status, {bool isExpired = false}) {
  if (isExpired) return Icons.warning_amber_rounded;
  return switch (status.toLowerCase()) {
    'accepted' => Icons.check_circle_outline,
    'converted' => Icons.receipt_long_outlined,
    'declined' => Icons.cancel_outlined,
    'sent' => Icons.send_outlined,
    _ => Icons.edit_note_outlined,
  };
}

/// Native Quotes & Documents screen matching web `/admin/documents`.
class DocumentsScreen extends StatefulWidget {
  const DocumentsScreen({
    required this.session,
    this.initialType,
    this.inTab = false,
    super.key,
  });

  final Session session;
  final String? initialType;
  final bool inTab;

  @override
  State<DocumentsScreen> createState() => _DocumentsScreenState();
}

class _DocumentsScreenState extends State<DocumentsScreen> {
  late final MobileParityClient _client = MobileParityClient(widget.session);
  final _searchCtrl = TextEditingController();
  final _scrollCtrl = ScrollController();
  Timer? _debounce;

  bool _loading = true;
  bool _loadingMore = false;
  bool _offlineFallback = false;
  String? _error;

  String? _typeFilter; // null = all, 'quote', 'estimate', ...
  String _statusFilter = 'all';
  String _sort = 'document_date';
  String _dir = 'desc';
  String? _dateFrom;
  String? _dateTo;
  String? _expiryFrom;
  String? _expiryTo;
  String? _currency;
  String? _saleAgentId;

  List<Json> _types = const [];
  List<Json> _rows = const [];
  List<Json> _byCurrency = const [];
  int _selectedCurrencyIdx = 0;
  int? _nextPage;
  bool _canCreate = true;

  String get _listCacheKey => 'documents_parity_list_${widget.session.server}';

  @override
  void initState() {
    super.initState();
    _typeFilter = widget.initialType;
    _scrollCtrl.addListener(_onScroll);
    unawaited(_load());
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_scrollCtrl.position.pixels >=
            _scrollCtrl.position.maxScrollExtent - 240 &&
        !_loadingMore &&
        _nextPage != null) {
      unawaited(_loadMore());
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
      _offlineFallback = false;
    });
    try {
      final res = await _client.listDocuments(
        type: _typeFilter,
        status: _statusFilter,
        q: _searchCtrl.text,
        saleAgentId: _saleAgentId,
        dateFrom: _dateFrom,
        dateTo: _dateTo,
        expiryFrom: _expiryFrom,
        expiryTo: _expiryTo,
        currency: _currency,
        sort: _sort,
        dir: _dir,
        page: 1,
      );
      if (!mounted) return;
      _applyResponse(res, append: false);
      unawaited(
        widget.session.cache?.put(_listCacheKey, res).catchError((Object _) {}),
      );
    } catch (e) {
      final cached = await widget.session.cache?.read(_listCacheKey);
      if (cached is Map && mounted) {
        _applyResponse(Json.from(cached), append: false);
        setState(() => _offlineFallback = true);
      } else if (mounted) {
        setState(() => _error = errorText(e));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _loadMore() async {
    final next = _nextPage;
    if (next == null || _loadingMore) return;
    setState(() => _loadingMore = true);
    try {
      final res = await _client.listDocuments(
        type: _typeFilter,
        status: _statusFilter,
        q: _searchCtrl.text,
        saleAgentId: _saleAgentId,
        dateFrom: _dateFrom,
        dateTo: _dateTo,
        expiryFrom: _expiryFrom,
        expiryTo: _expiryTo,
        currency: _currency,
        sort: _sort,
        dir: _dir,
        page: next,
      );
      if (!mounted) return;
      _applyResponse(res, append: true);
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  void _applyResponse(Json res, {required bool append}) {
    final data = [
      for (final r in (res['data'] as List? ?? const []))
        if (r is Map) Json.from(r),
    ];
    final types = [
      for (final t in (res['types'] as List? ?? const []))
        if (t is Map) Json.from(t),
    ];
    final agg = res['aggregates'] is Map
        ? Json.from(res['aggregates'] as Map)
        : const <String, dynamic>{};
    final byCurr = [
      for (final c in (agg['by_currency'] as List? ?? const []))
        if (c is Map) Json.from(c),
    ];

    setState(() {
      _rows = append ? [..._rows, ...data] : data;
      if (types.isNotEmpty) _types = types;
      _byCurrency = byCurr;
      if (_selectedCurrencyIdx >= _byCurrency.length) _selectedCurrencyIdx = 0;
      _nextPage = (res['next_page'] as num?)?.toInt();
      _canCreate = res['permissions']?['create'] != false;
    });
  }

  Future<void> _createNew() async {
    if (!_canCreate) return;
    final chosen = _typeFilter != null
        ? _typeFilter!
        : await showDocumentTypePickerSheet(
            context,
            widget.session,
            types: _types.isNotEmpty ? _types : null,
          );
    if (chosen == null || !mounted) return;
    final saved = await openQuoteWizard(
      context,
      widget.session,
      initialType: chosen,
    );
    if (saved != null && mounted) {
      await _load();
    }
  }

  Future<void> _openDetail(int docId) async {
    final nav =
        rootNavigatorKey.currentState ??
        Navigator.of(context, rootNavigator: true);
    final changed = await nav.push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) =>
            DocumentDetailScreen(session: widget.session, documentId: docId),
      ),
    );
    if (changed == true && mounted) {
      await _load();
    }
  }

  Future<void> _runSwipeAction(Json row, String action) async {
    final docId = (row['id'] as num?)?.toInt();
    if (docId == null) return;
    try {
      await _client.documentActionWithResult(docId, action);
      if (mounted) {
        toast(
          context,
          tr('Updated {0}', [DocumentNumberFormatter.format(row)]),
        );
        await _load();
      }
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    }
  }

  Future<void> _showFilters() async {
    String? nextDateFrom = _dateFrom;
    String? nextDateTo = _dateTo;
    String nextSort = _sort;
    String nextDir = _dir;

    final apply = await showAppSheet<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => AppSheetFrame(
          title: tr('Filter & sort documents'),
          icon: Icons.filter_list_rounded,
          footer: Row(
            spacing: 10,
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () {
                    nextDateFrom = null;
                    nextDateTo = null;
                    nextSort = 'document_date';
                    nextDir = 'desc';
                    Navigator.of(ctx).pop(true);
                  },
                  child: Text(tr('Reset')),
                ),
              ),
              Expanded(
                child: FilledButton(
                  onPressed: () => Navigator.of(ctx).pop(true),
                  child: Text(tr('Apply')),
                ),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 10,
            children: [
              DropdownButtonFormField<String>(
                initialValue: nextSort,
                decoration: InputDecoration(labelText: tr('Sort by')),
                items: [
                  DropdownMenuItem(
                    value: 'document_date',
                    child: Text(tr('Issue date')),
                  ),
                  DropdownMenuItem(
                    value: 'expiry_date',
                    child: Text(tr('Valid until')),
                  ),
                  DropdownMenuItem(
                    value: 'total',
                    child: Text(tr('Total amount')),
                  ),
                  DropdownMenuItem(
                    value: 'number',
                    child: Text(tr('Document number')),
                  ),
                  DropdownMenuItem(
                    value: 'billing_name',
                    child: Text(tr('Customer')),
                  ),
                ],
                onChanged: (v) => setSheetState(() => nextSort = v ?? nextSort),
              ),
              DropdownButtonFormField<String>(
                initialValue: nextDir,
                decoration: InputDecoration(labelText: tr('Order')),
                items: [
                  DropdownMenuItem(
                    value: 'desc',
                    child: Text(tr('Descending')),
                  ),
                  DropdownMenuItem(value: 'asc', child: Text(tr('Ascending'))),
                ],
                onChanged: (v) => setSheetState(() => nextDir = v ?? nextDir),
              ),
            ],
          ),
        ),
      ),
    );
    if (apply == true && mounted) {
      setState(() {
        _dateFrom = nextDateFrom;
        _dateTo = nextDateTo;
        _sort = nextSort;
        _dir = nextDir;
      });
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final typeChips = <({String? key, String label})>[
      const (key: null, label: 'All types'),
      const (key: 'quote', label: 'Quotes'),
      for (final t in _types)
        if (t['key'] != 'quote')
          (
            key: t['key']?.toString(),
            label:
                t['plural_label']?.toString() ?? t['label']?.toString() ?? '',
          ),
    ];

    const statusChips = [
      ('all', 'All'),
      ('draft', 'Draft'),
      ('sent', 'Sent'),
      ('accepted', 'Accepted'),
      ('declined', 'Declined'),
      ('expired', 'Expired'),
      ('converted', 'Converted'),
    ];

    final activeTypeInfo = _typeFilter == null
        ? null
        : _types.where((t) => t['key'] == _typeFilter).firstOrNull;
    final screenTitle = _typeFilter == null
        ? 'Documents'
        : (activeTypeInfo?['plural_label']?.toString() ??
              (_typeFilter == 'quote'
                  ? 'Quotes'
                  : '${LabelResolver.humanizeKey(_typeFilter!)}s'));
    final singularLabel = _typeFilter == null
        ? 'document'
        : (activeTypeInfo?['label']?.toString().toLowerCase() ??
              LabelResolver.humanizeKey(_typeFilter!).toLowerCase());

    return AppScaffold(
      title: screenTitle,
      parentRoute: '/more',
      hasInlineSearch: true,
      actions: [
        IconButton(
          tooltip: tr('Filter & sort'),
          icon: const Icon(Icons.filter_list_rounded),
          onPressed: _showFilters,
        ),
        if (_canCreate)
          IconButton(
            tooltip: tr('Create document / quote'),
            icon: const Icon(Icons.add),
            onPressed: _createNew,
          ),
      ],
      body: Column(
        children: [
          if (_offlineFallback)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              color: zoomAmber.withValues(alpha: .15),
              child: Text(
                tr('Showing cached documents while offline.'),
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: SearchField(
              key: const ValueKey('documents-search'),
              controller: _searchCtrl,
              dense: true,
              hintText: tr('Search quotes, numbers, customers…'),
              debounce: Duration.zero,
              onChanged: (_) {
                _debounce?.cancel();
                _debounce = Timer(const Duration(milliseconds: 300), () {
                  if (mounted) unawaited(_load());
                });
              },
              onCleared: () => unawaited(_load()),
              onSubmitted: (_) => unawaited(_load()),
            ),
          ),
          SizedBox(
            height: 44,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              children: [
                for (final tc in typeChips)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(tr(tc.label)),
                      selected: _typeFilter == tc.key,
                      onSelected: (_) {
                        setState(() => _typeFilter = tc.key);
                        unawaited(_load());
                      },
                    ),
                  ),
              ],
            ),
          ),
          SizedBox(
            height: 40,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              children: [
                for (final (code, label) in statusChips)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: FilterChip(
                      label: Text(tr(label)),
                      selected: _statusFilter == code,
                      onSelected: (_) {
                        setState(() => _statusFilter = code);
                        unawaited(_load());
                      },
                    ),
                  ),
              ],
            ),
          ),
          if (_byCurrency.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
              child: _AggregateBar(
                entry: _byCurrency[_selectedCurrencyIdx],
                multiple: _byCurrency.length > 1,
                onCycle: () => setState(() {
                  _selectedCurrencyIdx =
                      (_selectedCurrencyIdx + 1) % _byCurrency.length;
                }),
              ),
            ),
          Expanded(
            child: _loading
                ? const SkeletonList()
                : _error != null
                ? StatePanel(
                    tr('Unable to load documents'),
                    message: _error,
                    action: _load,
                  )
                : _rows.isEmpty
                ? StatePanel(
                    _typeFilter == null
                        ? tr('No documents yet')
                        : tr('No {0} yet', [screenTitle.toLowerCase()]),
                    message: _canCreate
                        ? tr('Tap + to create your first {0}.', [singularLabel])
                        : tr('Nothing matches these filters.'),
                    action: _canCreate ? _createNew : null,
                    label: tr('Create {0}', [singularLabel]),
                  )
                : RefreshIndicator(
                    onRefresh: _load,
                    child: ListView.builder(
                      controller: _scrollCtrl,
                      padding: EdgeInsets.fromLTRB(
                        16,
                        4,
                        16,
                        widget.inTab ? 96 : 24,
                      ),
                      itemCount: _rows.length + (_loadingMore ? 1 : 0),
                      itemBuilder: (context, index) {
                        if (index >= _rows.length) {
                          return const Padding(
                            padding: EdgeInsets.all(16),
                            child: Center(child: CircularProgressIndicator()),
                          );
                        }
                        final row = _rows[index];
                        final docId = (row['id'] as num?)?.toInt() ?? 0;
                        final status = row['status']?.toString() ?? 'draft';
                        final statusLabel = LabelResolver.status(row);
                        final expired = row['is_expired'] == true;
                        final color = _docStatusColor(
                          status,
                          isExpired: expired,
                        );
                        final formattedNum = DocumentNumberFormatter.format(
                          row,
                        );
                        final customer =
                            row['customer_name']?.toString() ??
                            row['billing_name']?.toString() ??
                            '—';
                        final issueDate = formatRecordDate(
                          row['document_date']?.toString() ?? '',
                          false,
                          null,
                        );
                        final total =
                            MoneyFormatter.formattedFromRow(row) ??
                            MoneyFormatter.format(
                              row['total'],
                              currency: row['currency']?.toString(),
                            );
                        final canCopy = row['permissions']?['copy'] == true;

                        return Dismissible(
                          key: ValueKey('doc_row_$docId'),
                          direction: canCopy
                              ? DismissDirection.endToStart
                              : DismissDirection.none,
                          confirmDismiss: (_) async {
                            await _runSwipeAction(row, 'copy');
                            return false;
                          },
                          background: Container(
                            margin: const EdgeInsets.only(bottom: 8),
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            alignment: Alignment.centerRight,
                            decoration: BoxDecoration(
                              color: Theme.of(
                                context,
                              ).colorScheme.primaryContainer,
                              borderRadius: BorderRadius.circular(18),
                            ),
                            child: const Icon(Icons.copy_outlined),
                          ),
                          child: RecordTile(
                            title: formattedNum,
                            subtitle:
                                '$customer · ${row['type_label'] ?? 'Quote'} · $issueDate',
                            icon: Icons.description_outlined,
                            color: color,
                            trailing: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.end,
                              spacing: 4,
                              children: [
                                Text(
                                  total,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                Pill(
                                  statusLabel,
                                  icon: _docStatusIcon(
                                    status,
                                    isExpired: expired,
                                  ),
                                  color: color,
                                ),
                              ],
                            ),
                            onTap: () => _openDetail(docId),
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

class _AggregateBar extends StatelessWidget {
  const _AggregateBar({
    required this.entry,
    required this.multiple,
    required this.onCycle,
  });

  final Json entry;
  final bool multiple;
  final VoidCallback onCycle;

  @override
  Widget build(BuildContext context) {
    final totalSum = entry['formatted_total_sum']?.toString() ?? '0';
    final count = entry['count']?.toString() ?? '0';
    final sent = entry['sent_count']?.toString() ?? '0';
    final accepted = entry['accepted_count']?.toString() ?? '0';
    final expired = entry['expired_count']?.toString() ?? '0';

    return Surface(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 2,
              children: [
                Text(
                  tr('{0} docs · {1}', [count, totalSum]),
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 13.5,
                  ),
                ),
                Text(
                  tr('Sent {0} · Accepted {1} · Expired {2}', [
                    sent,
                    accepted,
                    expired,
                  ]),
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          if (multiple)
            TextButton(
              onPressed: onCycle,
              child: Text(entry['currency']?.toString() ?? ''),
            ),
        ],
      ),
    );
  }
}

/// Full-parity Quote & Document Detail screen backed by `/api/mobile/documents/{id}`.
class DocumentDetailScreen extends StatefulWidget {
  const DocumentDetailScreen({
    required this.session,
    required this.documentId,
    super.key,
  });

  final Session session;
  final int documentId;

  @override
  State<DocumentDetailScreen> createState() => _DocumentDetailScreenState();
}

class _DocumentDetailScreenState extends State<DocumentDetailScreen> {
  late final MobileParityClient _client = MobileParityClient(widget.session);

  bool _loading = true;
  bool _busy = false;
  bool _mutated = false;
  String? _error;
  Json? _doc;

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
      final res = await _client.getDocument(widget.documentId);
      final data = res['data'] is Map
          ? Json.from(res['data'] as Map)
          : Json.from(res);
      if (mounted) setState(() => _doc = data);
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  List<Json> _actions() => [
    for (final a in (_doc?['actions'] as List? ?? const []))
      if (a is Map) Json.from(a),
  ];

  Json? _actionDef(String key) =>
      _actions().where((a) => a['key'] == key).firstOrNull;

  Future<void> _executeAction(String key) async {
    if (_busy || _doc == null) return;
    final def = _actionDef(key);
    if (def != null && def['allowed'] != true) {
      final reason =
          def['disabled_reason']?.toString() ??
          'Action is currently unavailable.';
      toast(context, reason);
      return;
    }

    switch (key) {
      case 'edit':
        final updated = await openQuoteWizard(
          context,
          widget.session,
          documentId: widget.documentId,
          initialType: _doc!['type']?.toString() ?? 'quote',
        );
        if (updated != null && mounted) {
          _mutated = true;
          await _load();
        }
        return;
      case 'send':
        final sent = await showSendDocumentSheet(
          context,
          widget.session,
          widget.documentId,
          formattedNumber: _doc!['formatted_number']?.toString(),
        );
        if (sent != null && mounted) {
          _mutated = true;
          setState(() => _doc = sent);
          final label =
              sent['type_label']?.toString() ??
              LabelResolver.humanizeKey(sent['type']?.toString() ?? 'document');
          toast(context, tr('{0} sent.', [label]));
        }
        return;
      case 'pdf':
        await _openPdf();
        return;
      case 'share_link':
        await _copyShareLink();
        return;
      case 'delete':
        final confirm = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(
              tr('Delete {0}?', [_doc!['formatted_number'] ?? 'document']),
            ),
            content: Text(tr('This action cannot be undone.')),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: Text(tr('Cancel')),
              ),
              FilledButton(
                onPressed: () => Navigator.of(ctx).pop(true),
                child: Text(tr('Delete')),
              ),
            ],
          ),
        );
        if (confirm != true) return;
        setState(() => _busy = true);
        try {
          await _client.deleteDocument(widget.documentId);
          if (mounted) {
            toast(context, tr('Deleted'));
            Navigator.of(context).pop(true);
          }
        } catch (e) {
          if (mounted) toast(context, errorText(e));
        } finally {
          if (mounted) setState(() => _busy = false);
        }
        return;
      default:
        setState(() => _busy = true);
        try {
          final res = await _client.documentActionWithResult(
            widget.documentId,
            key,
          );
          _mutated = true;
          if (res['data'] is Map && mounted) {
            setState(() => _doc = Json.from(res['data'] as Map));
          } else {
            await _load();
          }
          if (!mounted) return;
          if (key == 'convert_to_invoice' && res['invoice_id'] != null) {
            toast(
              context,
              tr('Converted to {0}', [res['invoice_number'] ?? 'Invoice']),
            );
          } else if (key == 'copy' && res['id'] != null) {
            toast(context, tr('Duplicated to draft'));
          } else {
            toast(context, tr('Action completed'));
          }
        } catch (e) {
          if (mounted) toast(context, errorText(e));
        } finally {
          if (mounted) setState(() => _busy = false);
        }
    }
  }

  Future<void> _openPdf() async {
    final name = '${_doc?['formatted_number'] ?? 'document'}.pdf'.toLowerCase();
    await InAppFileViewerScreen.openFromEndpoint(
      context,
      widget.session,
      endpointPath: 'mobile/documents/${widget.documentId}/actions/pdf',
      title: _doc?['formatted_number']?.toString() ?? tr('Document PDF'),
      fileName: name,
    );
  }

  Future<void> _copyShareLink() async {
    final url = _doc?['public_url']?.toString();
    if (url == null || url.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: url));
    if (mounted) toast(context, tr('Share link copied'));
  }

  Future<void> _openAllActionsSheet() async {
    final actions = _actions();
    final picked = await showAppSheet<String>(
      context: context,
      builder: (ctx) => AppSheetFrame(
        title: tr('{0} actions', [_doc?['formatted_number'] ?? 'Document']),
        icon: Icons.bolt_outlined,
        footer: OutlinedButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: Text(tr('Close')),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final a in actions)
              ListTile(
                enabled: a['allowed'] == true,
                title: Text(a['label']?.toString() ?? a['key'].toString()),
                subtitle: a['allowed'] == true
                    ? null
                    : Text(
                        a['disabled_reason']?.toString() ?? tr('Unavailable'),
                        style: TextStyle(
                          fontSize: 12,
                          color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                        ),
                      ),
                leading: Icon(_actionIcon(a['key']?.toString() ?? '')),
                onTap: a['allowed'] == true
                    ? () => Navigator.of(ctx).pop(a['key'].toString())
                    : () => toast(
                        context,
                        a['disabled_reason']?.toString() ?? tr('Unavailable'),
                      ),
              ),
          ],
        ),
      ),
    );
    if (picked != null && mounted) {
      await _executeAction(picked);
    }
  }

  IconData _actionIcon(String key) => switch (key) {
    'send' => Icons.send_outlined,
    'mark_as_sent' => Icons.mark_email_read_outlined,
    'pdf' => Icons.picture_as_pdf_outlined,
    'share_link' => Icons.link_outlined,
    'accept' => Icons.check_circle_outline,
    'decline' => Icons.cancel_outlined,
    'convert_to_invoice' => Icons.receipt_long_outlined,
    'copy' => Icons.copy_outlined,
    'toggle_reminders' => Icons.notifications_outlined,
    'edit' => Icons.edit_outlined,
    'delete' => Icons.delete_outline,
    _ => Icons.more_horiz,
  };

  @override
  Widget build(BuildContext context) {
    final doc = _doc;
    final status = doc?['status']?.toString() ?? 'draft';
    final expired = doc?['is_expired'] == true;
    final statusColor = _docStatusColor(status, isExpired: expired);
    final formattedNum = doc != null
        ? DocumentNumberFormatter.format(doc)
        : 'Quote #${widget.documentId}';

    return PopScope<bool>(
      canPop: true,
      onPopInvokedWithResult: (didPop, _) {},
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            icon: const Icon(Icons.arrow_back),
            onPressed: () => Navigator.of(context).pop(_mutated),
          ),
          title: Text(formattedNum),
          actions: [
            if (doc != null)
              IconButton(
                tooltip: tr('All actions'),
                icon: const Icon(Icons.more_vert),
                onPressed: _openAllActionsSheet,
              ),
          ],
        ),
        body: _loading
            ? const SkeletonList()
            : _error != null || doc == null
            ? StatePanel(
                tr('Unable to load quote'),
                message: _error,
                action: _load,
              )
            : DefaultTabController(
                length: 6,
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: 8,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  doc['customer_name']?.toString() ??
                                      doc['billing_name']?.toString() ??
                                      '—',
                                  style: Theme.of(context).textTheme.titleMedium
                                      ?.copyWith(fontWeight: FontWeight.w800),
                                ),
                              ),
                              Pill(
                                LabelResolver.status(doc),
                                icon: _docStatusIcon(
                                  status,
                                  isExpired: expired,
                                ),
                                color: statusColor,
                              ),
                            ],
                          ),
                          MetricCard(
                            doc['type_label']?.toString() ?? 'Quote',
                            doc['formatted_total']?.toString() ??
                                MoneyFormatter.format(
                                  doc['total'],
                                  currency: doc['currency']?.toString(),
                                ),
                          ),
                          if (doc['converted_invoice_id'] != null)
                            InkWell(
                              onTap: () => context.push(
                                '/invoices/${doc['converted_invoice_id']}',
                              ),
                              borderRadius: BorderRadius.circular(12),
                              child: Surface(
                                padding: const EdgeInsets.all(10),
                                child: Row(
                                  spacing: 8,
                                  children: [
                                    const Icon(
                                      Icons.receipt_long_outlined,
                                      size: 18,
                                      color: zoomTeal,
                                    ),
                                    Expanded(
                                      child: Text(
                                        tr('Converted to {0}', [
                                          doc['converted_invoice_number'] ??
                                              'Invoice #${doc['converted_invoice_id']}',
                                        ]),
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                    const Icon(Icons.chevron_right),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    TabBar(
                      isScrollable: true,
                      tabs: [
                        Tab(text: tr('Overview')),
                        Tab(text: tr('Items')),
                        Tab(text: tr('Signatures')),
                        Tab(text: tr('Notes')),
                        Tab(text: tr('Files')),
                        Tab(text: tr('Activity')),
                      ],
                    ),
                    Expanded(
                      child: TabBarView(
                        children: [
                          _buildOverviewTab(doc),
                          _buildItemsTab(doc),
                          _buildSignaturesTab(doc),
                          _buildNotesTab(doc),
                          _buildFilesTab(doc),
                          _buildActivityTab(doc),
                        ],
                      ),
                    ),
                    _buildBottomActionBar(doc),
                  ],
                ),
              ),
      ),
    );
  }

  Widget _buildOverviewTab(Json doc) {
    final rows = [
      ('Number', doc['formatted_number']),
      ('Status', LabelResolver.status(doc)),
      (
        'Issue date',
        formatRecordDate(doc['document_date']?.toString() ?? '', false, null),
      ),
      if (doc['expiry_date'] != null)
        (
          'Valid until',
          formatRecordDate(doc['expiry_date']?.toString() ?? '', false, null),
        ),
      if (doc['payment_terms_label'] != null)
        ('Payment terms', doc['payment_terms_label']),
      ('Currency', doc['currency']),
      if (doc['sale_agent_name'] != null)
        ('Sale agent', doc['sale_agent_name']),
      if (doc['deal_name'] != null) ('Deal', doc['deal_name']),
      if (doc['project_name'] != null) ('Project', doc['project_name']),
      if ((doc['customer_reference']?.toString() ?? '').isNotEmpty)
        ('Reference', doc['customer_reference']),
      if ((doc['purchase_order_number']?.toString() ?? '').isNotEmpty)
        ('PO number', doc['purchase_order_number']),
    ];
    final contentText = RichTextDocument.toPlainText(doc['content']);

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Surface(
          padding: const EdgeInsets.all(12),
          child: Column(
            children: [
              for (final (k, v) in rows)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          k,
                          style: TextStyle(
                            color: Theme.of(
                              context,
                            ).colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                      Text(
                        v?.toString() ?? '—',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        if (contentText.isNotEmpty) ...[
          const SizedBox(height: 12),
          Surface(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 6,
              children: [
                Text(
                  tr('Content'),
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                Text(contentText),
              ],
            ),
          ),
        ],
        if ((doc['customer_notes']?.toString() ?? '').isNotEmpty ||
            (doc['terms']?.toString() ?? '').isNotEmpty) ...[
          const SizedBox(height: 12),
          Surface(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 8,
              children: [
                if ((doc['customer_notes']?.toString() ?? '').isNotEmpty) ...[
                  Text(
                    tr('Customer notes'),
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  Text(doc['customer_notes'].toString()),
                ],
                if ((doc['terms']?.toString() ?? '').isNotEmpty) ...[
                  Text(
                    tr('Terms'),
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  Text(doc['terms'].toString()),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildItemsTab(Json doc) {
    final items = [
      for (final i in (doc['line_items'] as List? ?? const []))
        if (i is Map) Json.from(i),
    ];
    final currency = doc['currency']?.toString() ?? 'USD';

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        for (final item in items)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Surface(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 4,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          item['name']?.toString() ?? tr('Item'),
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                      Text(
                        MoneyFormatter.format(
                          (double.tryParse(
                                    item['quantity']?.toString() ?? '',
                                  ) ??
                                  1) *
                              (double.tryParse(
                                    item['unit_price']?.toString() ?? '',
                                  ) ??
                                  0),
                          currency: currency,
                        ),
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ],
                  ),
                  if ((item['description']?.toString() ?? '').isNotEmpty)
                    Text(
                      item['description'].toString(),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  Text(
                    tr('Qty {0} × {1}', [
                      item['quantity'],
                      MoneyFormatter.format(
                        item['unit_price'],
                        currency: currency,
                      ),
                    ]),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ),
        Surface(
          padding: const EdgeInsets.all(12),
          child: Column(
            spacing: 4,
            children: [
              _summaryRow(
                'Subtotal',
                doc['formatted_subtotal']?.toString() ?? '',
              ),
              if ((double.tryParse(doc['discount_total']?.toString() ?? '') ??
                      0) >
                  0)
                _summaryRow(
                  'Discount',
                  doc['formatted_discount_total']?.toString() ?? '',
                ),
              _summaryRow('Tax', doc['formatted_tax_total']?.toString() ?? ''),
              const Divider(height: 8),
              _summaryRow(
                'Total',
                doc['formatted_total']?.toString() ?? '',
                bold: true,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _summaryRow(String k, String v, {bool bold = false}) => Row(
    children: [
      Expanded(
        child: Text(
          k,
          style: bold ? const TextStyle(fontWeight: FontWeight.w800) : null,
        ),
      ),
      Text(
        v,
        style: TextStyle(fontWeight: bold ? FontWeight.w800 : FontWeight.w600),
      ),
    ],
  );

  Widget _buildSignaturesTab(Json doc) {
    final sig = doc['signatures'] is Map
        ? Json.from(doc['signatures'] as Map)
        : const <String, dynamic>{};
    final cust = sig['customer_signature'] is Map
        ? Json.from(sig['customer_signature'] as Map)
        : null;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Surface(
          padding: const EdgeInsets.all(14),
          child: cust == null
              ? Text(tr('No customer acceptance signature recorded yet.'))
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 4,
                  children: [
                    Text(
                      tr('Customer signed'),
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    Text(tr('Name: {0}', [cust['typed_name'] ?? '—'])),
                    Text(tr('Email: {0}', [cust['email'] ?? '—'])),
                    if (cust['signed_at'] != null)
                      Text(
                        tr('Signed at: {0}', [
                          formatRecordDate(
                            cust['signed_at'].toString(),
                            true,
                            null,
                          ),
                        ]),
                      ),
                  ],
                ),
        ),
      ],
    );
  }

  Widget _buildNotesTab(Json doc) {
    final notes = [
      for (final n in (doc['notes'] as List? ?? const []))
        if (n is Map) Json.from(n),
    ];
    return notes.isEmpty
        ? Center(child: Text(tr('No internal notes yet.')))
        : ListView(
            padding: const EdgeInsets.all(16),
            children: [
              for (final n in notes)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Surface(
                    padding: const EdgeInsets.all(12),
                    child: Text(n['body']?.toString() ?? ''),
                  ),
                ),
            ],
          );
  }

  Widget _buildFilesTab(Json doc) {
    final files = [
      for (final f in (doc['files'] as List? ?? const []))
        if (f is Map) Json.from(f),
    ];
    return files.isEmpty
        ? Center(child: Text(tr('No attachments yet.')))
        : ListView(
            padding: const EdgeInsets.all(16),
            children: [
              for (final f in files)
                ListTile(
                  leading: const Icon(Icons.attach_file),
                  title: Text(f['name']?.toString() ?? tr('File')),
                ),
            ],
          );
  }

  Widget _buildActivityTab(Json doc) {
    final items = [
      for (final a in (doc['activity'] as List? ?? const []))
        if (a is Map) Json.from(a),
    ];
    return items.isEmpty
        ? Center(child: Text(tr('No activity logged yet.')))
        : ListView(
            padding: const EdgeInsets.all(16),
            children: [
              for (final a in items)
                ListTile(
                  leading: const Icon(Icons.history),
                  title: Text(a['label']?.toString() ?? ''),
                  subtitle: a['at'] != null
                      ? Text(formatRecordDate(a['at'].toString(), true, null))
                      : null,
                ),
            ],
          );
  }

  Widget _buildBottomActionBar(Json doc) {
    final sendAllowed = _actionDef('send')?['allowed'] == true;
    final editAllowed = _actionDef('edit')?['allowed'] == true;
    final convertAllowed = _actionDef('convert_to_invoice')?['allowed'] == true;

    return Container(
      padding: EdgeInsets.fromLTRB(
        16,
        10,
        16,
        12 + MediaQuery.viewPaddingOf(context).bottom,
      ),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        border: Border(
          top: BorderSide(
            color: Theme.of(
              context,
            ).colorScheme.outlineVariant.withValues(alpha: .4),
          ),
        ),
      ),
      child: Row(
        spacing: 8,
        children: [
          if (editAllowed)
            OutlinedButton.icon(
              onPressed: _busy ? null : () => _executeAction('edit'),
              icon: const Icon(Icons.edit_outlined, size: 18),
              label: Text(tr('Edit')),
            ),
          Expanded(
            child: convertAllowed
                ? FilledButton.icon(
                    onPressed: _busy
                        ? null
                        : () => _executeAction('convert_to_invoice'),
                    icon: const Icon(Icons.receipt_long_outlined, size: 18),
                    label: Text(tr('Convert to invoice')),
                  )
                : FilledButton.icon(
                    onPressed: (_busy || !sendAllowed)
                        ? (_actionDef('send') != null
                              ? () => _executeAction('send')
                              : null)
                        : () => _executeAction('send'),
                    icon: const Icon(Icons.send_outlined, size: 18),
                    label: Text(tr('Send')),
                  ),
          ),
          IconButton.outlined(
            tooltip: tr('More actions'),
            onPressed: _busy ? null : _openAllActionsSheet,
            icon: const Icon(Icons.more_horiz),
          ),
        ],
      ),
    );
  }
}
