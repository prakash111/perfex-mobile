import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../core/session.dart';
import '../data/repository.dart';
import '../extensions/mobile_parity/mobile_parity_client.dart';
import '../shared/app_scaffold.dart';
import '../shared/formatters.dart';
import '../shared/label_resolver.dart';
import '../shared/record_payment_sheet.dart';
import '../shared/surfaces.dart';
import '../shared/widgets.dart';
import 'theme.dart';
import '../i18n/app_strings.dart';

part 'invoices_sheets.dart';

/// Full-parity Invoices & Recurring Invoices screen matching web `/admin/invoices`.
class InvoicesScreen extends StatefulWidget {
  const InvoicesScreen({
    required this.session,
    required this.inTab,
    required this.onCreateInvoice,
    required this.onOpenInvoice,
    this.trailingActions = const [],
    super.key,
  });

  final Session session;
  final bool inTab;
  final Future<void> Function() onCreateInvoice;
  final void Function(String id) onOpenInvoice;
  final List<Widget> trailingActions;

  @override
  State<InvoicesScreen> createState() => _InvoicesScreenState();
}

class _InvoicesScreenState extends State<InvoicesScreen> {
  final _searchCtrl = TextEditingController();
  final _recurringSearchCtrl = TextEditingController();
  final _scrollCtrl = ScrollController();
  final _recurringScrollCtrl = ScrollController();
  Timer? _debounce;

  late final MobileParityClient _client = MobileParityClient(widget.session);

  int _tab = 0; // 0 = Invoices, 1 = Recurring invoices
  bool _legacyMode = false;
  bool _loadingMeta = true;
  bool _loading = true;
  bool _loadingMore = false;
  bool _forbidden = false;
  Object? _error;

  Json _meta = const {};
  List<Json> _rows = const [];
  List<Json> _byCurrency = const [];
  int _selectedCurrencyIdx = 0;
  int _page = 1;
  int? _nextPage;

  // Filters, saved views, sorting & column visibility matching web defaults
  String _status = 'all';
  String? _savedView;
  String? _invoiceDateFrom;
  String? _invoiceDateTo;
  String? _dueDateFrom;
  String? _dueDateTo;
  String? _customerKey;
  String? _customerLabel;
  String? _saleAgentId;
  String? _saleAgentLabel;
  int? _dealId;
  String? _dealLabel;
  int? _projectId;
  String? _projectLabel;
  String? _currencyFilter;
  String? _amountMin;
  String? _amountMax;
  bool _overdueOnly = false;
  String _sort = 'invoice_date';
  String _dir = 'desc';

  bool _showSaleAgent = true;
  bool _showDealProject = true;
  bool _showAmountPaid = false;

  // Multi-select bulk actions
  final Set<int> _selectedIds = {};
  bool _bulkBusy = false;

  // Recurring invoices state
  bool _loadingRecurring = false;
  bool _loadingMoreRecurring = false;
  Object? _recurringError;
  List<Json> _recurringRows = const [];
  String _recurringStatus = 'all';
  int _recurringPage = 1;
  int? _recurringNextPage;
  bool _canCreateRecurring = false;

  @override
  void initState() {
    super.initState();
    _scrollCtrl.addListener(_onScroll);
    _recurringScrollCtrl.addListener(_onRecurringScroll);
    BillingRefreshBus.instance.addListener(_onBillingRefresh);
    unawaited(_bootstrap());
  }

  void _onBillingRefresh() {
    if (mounted) unawaited(_loadInvoices());
  }

  void _update(VoidCallback fn) => setState(fn);

  @override
  void dispose() {
    BillingRefreshBus.instance.removeListener(_onBillingRefresh);
    _debounce?.cancel();
    _searchCtrl.dispose();
    _recurringSearchCtrl.dispose();
    _scrollCtrl.dispose();
    _recurringScrollCtrl.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_nextPage == null || _loadingMore || _loading) return;
    if (_scrollCtrl.position.pixels >=
        _scrollCtrl.position.maxScrollExtent - 240) {
      unawaited(_loadInvoices(page: _nextPage!));
    }
  }

  void _onRecurringScroll() {
    if (_recurringNextPage == null ||
        _loadingMoreRecurring ||
        _loadingRecurring) {
      return;
    }
    if (_recurringScrollCtrl.position.pixels >=
        _recurringScrollCtrl.position.maxScrollExtent - 240) {
      unawaited(_loadRecurring(page: _recurringNextPage!));
    }
  }

  List<Json> _asRows(Object? raw) => [
    for (final item in (raw is List ? raw : const []))
      if (item is Map) Map<String, dynamic>.from(item),
  ];

  Json get _permissions => _meta['permissions'] is Map
      ? Map<String, dynamic>.from(_meta['permissions'] as Map)
      : const {};

  bool get _canRecurring => _permissions['recurring_view'] == true;

  bool get _hasActiveFilters =>
      (_savedView != null && _savedView != 'all-invoices') ||
      _invoiceDateFrom != null ||
      _invoiceDateTo != null ||
      _dueDateFrom != null ||
      _dueDateTo != null ||
      _customerKey != null ||
      _saleAgentId != null ||
      _dealId != null ||
      _projectId != null ||
      _currencyFilter != null ||
      (_amountMin ?? '').isNotEmpty ||
      (_amountMax ?? '').isNotEmpty ||
      _overdueOnly;

  int get _advancedFilterCount =>
      (_invoiceDateFrom != null || _invoiceDateTo != null ? 1 : 0) +
      (_dueDateFrom != null || _dueDateTo != null ? 1 : 0) +
      (_customerKey != null ? 1 : 0) +
      (_saleAgentId != null ? 1 : 0) +
      (_dealId != null ? 1 : 0) +
      (_projectId != null ? 1 : 0) +
      (_currencyFilter != null ? 1 : 0) +
      ((_amountMin ?? '').isNotEmpty || (_amountMax ?? '').isNotEmpty ? 1 : 0) +
      (_overdueOnly ? 1 : 0);

  Future<void> _bootstrap() async {
    setState(() {
      _loadingMeta = true;
      _error = null;
      _forbidden = false;
    });
    try {
      final meta = await _client.invoicesMeta();
      if (!mounted) return;
      if (meta['statuses'] is! List) {
        _legacyMode = true;
        setState(() => _loadingMeta = false);
        await _loadLegacyInvoices();
        return;
      }
      setState(() {
        _meta = meta;
        _legacyMode = false;
        _loadingMeta = false;
        _sort = meta['default_sort']?.toString() ?? 'invoice_date';
        _dir = meta['default_dir']?.toString() ?? 'desc';
      });
      await _loadInvoices();
    } on DioException catch (e) {
      if (!mounted) return;
      final code = e.response?.statusCode;
      if (code == 403) {
        setState(() {
          _forbidden = true;
          _loadingMeta = false;
          _loading = false;
        });
        return;
      }
      if (code == 404 || code == null) {
        setState(() {
          _legacyMode = true;
          _loadingMeta = false;
        });
        await _loadLegacyInvoices();
        return;
      }
      setState(() {
        _error = e;
        _loadingMeta = false;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _legacyMode = true;
        _loadingMeta = false;
      });
      await _loadLegacyInvoices();
    }
  }

  Future<void> _loadLegacyInvoices({int page = 1}) async {
    setState(() {
      if (page == 1) {
        _loading = true;
        _error = null;
      } else {
        _loadingMore = true;
      }
    });
    try {
      final res =
          await CrmRepository(widget.session)
                  .watch(
                    'resources/invoices',
                    query: {
                      'page': page,
                      if (_searchCtrl.text.trim().isNotEmpty)
                        'search': _searchCtrl.text.trim(),
                    },
                    refresh: true,
                  )
                  .last
              as Json;
      if (!mounted) return;
      final rows = _asRows(res['data']);
      setState(() {
        _rows = page == 1 ? rows : [..._rows, ...rows];
        _page = page;
        _nextPage = res['next_page'] as int?;
        _byCurrency = const [];
        _loading = false;
        _loadingMore = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e;
        _loading = false;
        _loadingMore = false;
      });
    }
  }

  Future<void> _loadInvoices({int page = 1}) async {
    if (_legacyMode) {
      await _loadLegacyInvoices(page: page);
      return;
    }
    setState(() {
      if (page == 1) {
        _loading = true;
        _error = null;
        _selectedIds.clear();
      } else {
        _loadingMore = true;
      }
    });
    try {
      final res = await _client.listInvoices(
        q: _searchCtrl.text,
        status: _status,
        view: _savedView,
        invoiceDateFrom: _invoiceDateFrom,
        invoiceDateTo: _invoiceDateTo,
        dueDateFrom: _dueDateFrom,
        dueDateTo: _dueDateTo,
        customerKey: _customerKey,
        saleAgentId: _saleAgentId,
        dealId: _dealId,
        projectId: _projectId,
        currency: _currencyFilter,
        amountMin: _amountMin,
        amountMax: _amountMax,
        overdueOnly: _overdueOnly,
        sort: _sort,
        dir: _dir,
        page: page,
      );
      if (!mounted) return;
      final rows = _asRows(res['data']);
      final agg = res['aggregates'] is Map
          ? Map<String, dynamic>.from(res['aggregates'] as Map)
          : const <String, dynamic>{};
      final byCurr = _asRows(agg['by_currency']);
      setState(() {
        _rows = page == 1 ? rows : [..._rows, ...rows];
        _page = page;
        _nextPage = res['next_page'] as int?;
        _byCurrency = byCurr;
        if (_selectedCurrencyIdx >= _byCurrency.length) {
          _selectedCurrencyIdx = 0;
        }
        _loading = false;
        _loadingMore = false;
      });
    } on DioException catch (e) {
      if (!mounted) return;
      if (e.response?.statusCode == 403) {
        setState(() {
          _forbidden = true;
          _loading = false;
          _loadingMore = false;
        });
        return;
      }
      setState(() {
        _error = e;
        _loading = false;
        _loadingMore = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e;
        _loading = false;
        _loadingMore = false;
      });
    }
  }

  Future<void> _loadRecurring({int page = 1}) async {
    setState(() {
      if (page == 1) {
        _loadingRecurring = true;
        _recurringError = null;
      } else {
        _loadingMoreRecurring = true;
      }
    });
    try {
      final res = await _client.listRecurringInvoices(
        q: _recurringSearchCtrl.text,
        status: _recurringStatus,
        page: page,
      );
      if (!mounted) return;
      final rows = _asRows(res['data']);
      final perms = res['permissions'] is Map
          ? Map<String, dynamic>.from(res['permissions'] as Map)
          : const <String, dynamic>{};
      setState(() {
        _recurringRows = page == 1 ? rows : [..._recurringRows, ...rows];
        _recurringPage = page;
        _recurringNextPage = res['next_page'] as int?;
        _canCreateRecurring = perms['create'] == true;
        _loadingRecurring = false;
        _loadingMoreRecurring = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _recurringError = e;
        _loadingRecurring = false;
        _loadingMoreRecurring = false;
      });
    }
  }

  void _clearAllFilters() {
    setState(() {
      _status = 'all';
      _savedView = null;
      _invoiceDateFrom = null;
      _invoiceDateTo = null;
      _dueDateFrom = null;
      _dueDateTo = null;
      _customerKey = null;
      _customerLabel = null;
      _saleAgentId = null;
      _saleAgentLabel = null;
      _dealId = null;
      _dealLabel = null;
      _projectId = null;
      _projectLabel = null;
      _currencyFilter = null;
      _amountMin = null;
      _amountMax = null;
      _overdueOnly = false;
    });
    unawaited(_loadInvoices());
  }

  void _onSearchChanged(String _) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () {
      if (!mounted) return;
      unawaited(_tab == 0 ? _loadInvoices() : _loadRecurring());
    });
  }

  Future<void> _handleCreatePressed() async {
    if (_tab == 1 && _canCreateRecurring) {
      await _openCreateRecurringSheet();
      return;
    }
    final options = _asRows(_meta['create_options']);
    if (options.length <= 1) {
      await widget.onCreateInvoice();
      if (mounted) await _loadInvoices();
      return;
    }
    await showAppSheet<void>(
      context: context,
      builder: (ctx) => AppSheetFrame(
        title: tr('Invoices'),
        icon: Icons.add_circle_outline,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final opt in options)
              ListTile(
                leading: Icon(
                  opt['key'] == 'record_bulk_payment'
                      ? Icons.payments_outlined
                      : Icons.receipt_long_outlined,
                ),
                title: Text(opt['label']?.toString() ?? ''),
                onTap: () async {
                  Navigator.of(ctx).pop();
                  if (opt['key'] == 'record_bulk_payment') {
                    context.push('/ext/parity/payments?create=1');
                  } else {
                    await widget.onCreateInvoice();
                    if (mounted) await _loadInvoices();
                  }
                },
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _deleteSingleInvoice(Json row) async {
    final id = row['id'];
    if (id == null) return;
    final numLabel = DocumentNumberFormatter.format(row);
    final ok = await showAppConfirmDialog(
      context,
      title: tr('Delete {0}?', [numLabel]),
      message: tr('This invoice will be permanently deleted.'),
      confirmLabel: tr('Delete'),
      destructive: true,
    );
    if (ok != true || !mounted) return;
    try {
      await widget.session.call('resources/invoices/$id', method: 'DELETE');
      if (!mounted) return;
      toast(context, tr('{0} deleted.', [numLabel]));
      await _loadInvoices();
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    }
  }

  Future<void> _bulkDeleteSelected() async {
    if (_selectedIds.isEmpty || _bulkBusy) return;
    final count = _selectedIds.length;
    final ok = await showAppConfirmDialog(
      context,
      title: trCount(count, 'Delete {0} invoice?', 'Delete {0} invoices?'),
      message: tr(
        'Invoices with payments or protected numbers will be skipped.',
      ),
      confirmLabel: tr('Delete'),
      destructive: true,
    );
    if (ok != true || !mounted) return;
    setState(() => _bulkBusy = true);
    try {
      final res = await _client.bulkDeleteInvoices(_selectedIds.toList());
      if (!mounted) return;
      final deleted = (res['deleted_ids'] as List? ?? const []).length;
      final skipped = (res['skipped'] as List? ?? const []).length;
      _selectedIds.clear();
      toast(
        context,
        skipped > 0
            ? tr('Deleted {0}, skipped {1} protected.', [deleted, skipped])
            : trCount(deleted, 'Deleted {0} invoice.', 'Deleted {0} invoices.'),
      );
      await _loadInvoices();
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    } finally {
      if (mounted) setState(() => _bulkBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final canCreate = _legacyMode
        ? true
        : (_tab == 1
              ? _canCreateRecurring
              : (_permissions['create'] == true ||
                    _permissions['update_any'] == true));

    return AppScaffold(
      title: tr('Invoices'),
      isTabRoot: widget.inTab,
      parentRoute: widget.inTab ? null : '/more',
      inTab: widget.inTab,
      hasInlineSearch: true,
      actions: [
        if (canCreate)
          IconButton(
            tooltip: _tab == 1
                ? tr('Create recurring invoice')
                : tr('Create invoice'),
            icon: const Icon(Icons.add_rounded),
            onPressed: _handleCreatePressed,
          ),
        ...widget.trailingActions,
      ],
      body: _forbidden
          ? StatePanel(
              tr('Access restricted'),
              message: tr(
                'Ask your administrator for permission to view invoices.',
              ),
              icon: Icons.lock_outline,
            )
          : _loadingMeta
          ? const SkeletonList()
          : Column(
              children: [
                if (_canRecurring && !_legacyMode)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 2),
                    child: SegmentedButton<int>(
                      segments: [
                        ButtonSegment(value: 0, label: Text(tr('Invoices'))),
                        ButtonSegment(
                          value: 1,
                          label: Text(tr('Recurring invoices')),
                        ),
                      ],
                      selected: {_tab},
                      onSelectionChanged: (sel) {
                        final next = sel.first;
                        if (next == _tab) return;
                        setState(() => _tab = next);
                        if (next == 1 && _recurringRows.isEmpty) {
                          unawaited(_loadRecurring());
                        }
                      },
                    ),
                  ),
                Expanded(
                  child: _tab == 0
                      ? _buildInvoicesBody(context)
                      : _buildRecurringBody(context),
                ),
              ],
            ),
    );
  }

  Widget _buildInvoicesBody(BuildContext context) {
    final statuses = _asRows(_meta['statuses']);
    final canBulkDelete = _permissions['bulk_delete'] == true;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 8,
            children: [
              SearchField(
                key: const ValueKey('invoices-search'),
                controller: _searchCtrl,
                hintText: tr('Search number, customer, reference…'),
                debounce: Duration.zero,
                onChanged: _onSearchChanged,
                onCleared: () => unawaited(_loadInvoices()),
                onSubmitted: (_) => unawaited(_loadInvoices()),
              ),
              if (!_legacyMode)
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    spacing: 8,
                    children: [
                      if (_asRows(_meta['saved_views']).isNotEmpty)
                        ActionChip(
                          avatar: const Icon(
                            Icons.bookmarks_outlined,
                            size: 17,
                          ),
                          label: Text(_savedViewLabel()),
                          onPressed: _openSavedViewsSheet,
                        ),
                      FilterChip(
                        avatar: const Icon(Icons.date_range_outlined, size: 17),
                        label: Text(tr('Invoice date')),
                        selected:
                            _invoiceDateFrom != null || _invoiceDateTo != null,
                        onSelected: (_) =>
                            unawaited(_openInvoiceDateQuickSheet()),
                      ),
                      ActionChip(
                        avatar: Badge(
                          isLabelVisible: _advancedFilterCount > 0,
                          label: Text('$_advancedFilterCount'),
                          child: const Icon(Icons.tune_rounded, size: 17),
                        ),
                        label: Text(tr('Filters')),
                        onPressed: _openFiltersSheet,
                      ),
                      ActionChip(
                        avatar: const Icon(Icons.swap_vert_rounded, size: 17),
                        label: Text(_sortLabel()),
                        onPressed: _openSortSheet,
                      ),
                      ActionChip(
                        avatar: const Icon(
                          Icons.view_column_outlined,
                          size: 17,
                        ),
                        label: Text(tr('Columns')),
                        onPressed: _openColumnsSheet,
                      ),
                    ],
                  ),
                ),
              if (statuses.isNotEmpty)
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    spacing: 8,
                    children: [
                      for (final st in statuses)
                        ChoiceChip(
                          label: Text(st['label']?.toString() ?? ''),
                          selected: _status == st['code']?.toString(),
                          onSelected: (_) {
                            setState(() => _status = st['code'].toString());
                            unawaited(_loadInvoices());
                          },
                        ),
                    ],
                  ),
                ),
              if (_hasActiveFilters) _buildActiveFilterChips(),
            ],
          ),
        ),
        if (_selectedIds.isNotEmpty)
          Material(
            color: Theme.of(context).colorScheme.primaryContainer,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      tr('{0} selected', [_selectedIds.length]),
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                  TextButton(
                    onPressed: () => setState(() => _selectedIds.clear()),
                    child: Text(tr('Cancel')),
                  ),
                  if (canBulkDelete)
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: Theme.of(context).colorScheme.error,
                        foregroundColor: Theme.of(context).colorScheme.onError,
                      ),
                      onPressed: _bulkBusy ? null : _bulkDeleteSelected,
                      icon: const Icon(Icons.delete_outline, size: 18),
                      label: Text(_bulkBusy ? tr('Deleting…') : tr('Delete')),
                    ),
                ],
              ),
            ),
          ),
        Expanded(
          child: _loading && _rows.isEmpty
              ? const SkeletonList()
              : _error != null && _rows.isEmpty
              ? ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    StatePanel(
                      tr('Unable to load invoices'),
                      message: errorText(_error!),
                      icon: Icons.error_outline,
                      action: () => _loadInvoices(page: _page),
                    ),
                  ],
                )
              : RefreshIndicator(
                  onRefresh: () => _loadInvoices(),
                  child: ListView(
                    key: const PageStorageKey('invoices-parity-list'),
                    controller: _scrollCtrl,
                    padding: EdgeInsets.fromLTRB(
                      16,
                      4,
                      16,
                      widget.inTab ? 16 : 24,
                    ),
                    children: [
                      if (_byCurrency.isNotEmpty) _buildSummaryCard(context),
                      if (_rows.isEmpty)
                        StatePanel(
                          _hasActiveFilters ||
                                  _status != 'all' ||
                                  _searchCtrl.text.trim().isNotEmpty
                              ? tr('No matching invoices')
                              : tr('No invoices yet'),
                          message:
                              _hasActiveFilters ||
                                  _status != 'all' ||
                                  _searchCtrl.text.trim().isNotEmpty
                              ? tr('Try adjusting or clearing your filters.')
                              : tr(
                                  'Create your first invoice to bill a customer.',
                                ),
                          icon: Icons.receipt_long_outlined,
                          label: _hasActiveFilters || _status != 'all'
                              ? tr('Clear filters')
                              : (_permissions['create'] == true
                                    ? tr('Create Invoice')
                                    : tr('Retry')),
                          action: _hasActiveFilters || _status != 'all'
                              ? _clearAllFilters
                              : (_permissions['create'] == true
                                    ? _handleCreatePressed
                                    : () => _loadInvoices()),
                        )
                      else ...[
                        for (final row in _rows)
                          _buildInvoiceCard(context, row),
                        if (_loadingMore)
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 16),
                            child: Center(
                              child: SizedBox.square(
                                dimension: 22,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ],
                  ),
                ),
        ),
      ],
    );
  }

  Widget _buildActiveFilterChips() => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    child: Row(
      spacing: 6,
      children: [
        ActionChip(label: Text(tr('Clear all')), onPressed: _clearAllFilters),
        if (_savedView != null && _savedView != 'all-invoices')
          InputChip(
            label: Text(tr('View: {0}', [_savedViewLabel()])),
            onDeleted: () {
              setState(() => _savedView = null);
              unawaited(_loadInvoices());
            },
          ),
        if (_invoiceDateFrom != null || _invoiceDateTo != null)
          InputChip(
            label: Text(
              tr('Invoice: {0} → {1}', [
                _invoiceDateFrom ?? '…',
                _invoiceDateTo ?? '…',
              ]),
            ),
            onDeleted: () {
              setState(() {
                _invoiceDateFrom = null;
                _invoiceDateTo = null;
              });
              unawaited(_loadInvoices());
            },
          ),
        if (_dueDateFrom != null || _dueDateTo != null)
          InputChip(
            label: Text(
              tr('Due: {0} → {1}', [_dueDateFrom ?? '…', _dueDateTo ?? '…']),
            ),
            onDeleted: () {
              setState(() {
                _dueDateFrom = null;
                _dueDateTo = null;
              });
              unawaited(_loadInvoices());
            },
          ),
        if (_customerLabel != null)
          InputChip(
            label: Text(tr('Customer: {0}', [_customerLabel])),
            onDeleted: () {
              setState(() {
                _customerKey = null;
                _customerLabel = null;
              });
              unawaited(_loadInvoices());
            },
          ),
        if (_saleAgentLabel != null)
          InputChip(
            label: Text(tr('Agent: {0}', [_saleAgentLabel])),
            onDeleted: () {
              setState(() {
                _saleAgentId = null;
                _saleAgentLabel = null;
              });
              unawaited(_loadInvoices());
            },
          ),
        if (_dealLabel != null)
          InputChip(
            label: Text(tr('Deal: {0}', [_dealLabel])),
            onDeleted: () {
              setState(() {
                _dealId = null;
                _dealLabel = null;
              });
              unawaited(_loadInvoices());
            },
          ),
        if (_projectLabel != null)
          InputChip(
            label: Text(tr('Project: {0}', [_projectLabel])),
            onDeleted: () {
              setState(() {
                _projectId = null;
                _projectLabel = null;
              });
              unawaited(_loadInvoices());
            },
          ),
        if (_currencyFilter != null)
          InputChip(
            label: Text(tr('Currency: {0}', [_currencyFilter])),
            onDeleted: () {
              setState(() => _currencyFilter = null);
              unawaited(_loadInvoices());
            },
          ),
        if ((_amountMin ?? '').isNotEmpty || (_amountMax ?? '').isNotEmpty)
          InputChip(
            label: Text(
              tr('Total: {0} – {1}', [
                _amountMin?.isNotEmpty == true ? _amountMin : '0',
                _amountMax?.isNotEmpty == true ? _amountMax : '∞',
              ]),
            ),
            onDeleted: () {
              setState(() {
                _amountMin = null;
                _amountMax = null;
              });
              unawaited(_loadInvoices());
            },
          ),
        if (_overdueOnly)
          InputChip(
            label: Text(tr('Overdue only')),
            onDeleted: () {
              setState(() => _overdueOnly = false);
              unawaited(_loadInvoices());
            },
          ),
      ],
    ),
  );

  Widget _buildSummaryCard(BuildContext context) {
    final active = _byCurrency[_selectedCurrencyIdx];
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final outFormatted = MoneyFormatter.format(
      active['outstanding_amount'],
      currency: active['currency']?.toString(),
      formatted: active['formatted_outstanding']?.toString(),
      symbol: active['symbol']?.toString(),
    );
    final overFormatted = MoneyFormatter.format(
      active['overdue_amount'],
      currency: active['currency']?.toString(),
      formatted: active['formatted_overdue']?.toString(),
      symbol: active['symbol']?.toString(),
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Surface(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 10,
          children: [
            if (_byCurrency.length > 1)
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  spacing: 6,
                  children: [
                    for (final (idx, entry) in _byCurrency.indexed)
                      ChoiceChip(
                        visualDensity: VisualDensity.compact,
                        label: Text(
                          '${entry['symbol'] ?? ''} ${entry['currency'] ?? ''}'
                              .trim(),
                        ),
                        selected: idx == _selectedCurrencyIdx,
                        onSelected: (_) =>
                            setState(() => _selectedCurrencyIdx = idx),
                      ),
                  ],
                ),
              ),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 2,
                    children: [
                      Text(
                        tr('Outstanding'),
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                      Text(
                        outFormatted,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 2,
                    children: [
                      Text(
                        tr('Overdue'),
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: zoomCoral,
                        ),
                      ),
                      Text(
                        overFormatted,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                          color: (active['overdue_amount'] as num? ?? 0) > 0
                              ? zoomCoral
                              : null,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildInvoiceCard(BuildContext context, Json row) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final id = row['id'];
    final intId = id is int ? id : int.tryParse(id?.toString() ?? '');
    final selected = intId != null && _selectedIds.contains(intId);

    final numLabel = DocumentNumberFormatter.format(row);
    final customer =
        row['customer_name']?.toString() ??
        row['bill_to']?.toString() ??
        row['billing_name']?.toString() ??
        '';

    final statusStyle = _statusBadge(context, row);
    final formattedTotal = MoneyFormatter.format(
      row['total'],
      currency: row['currency']?.toString(),
      formatted: row['formatted_total']?.toString(),
      symbol: row['currency_symbol']?.toString(),
    );
    final statusCode = row['status']?.toString().toLowerCase() ?? '';
    final dueVal = num.tryParse(row['amount_due']?.toString() ?? '') ?? 0;
    final formattedDue = statusCode == 'partially_paid' && dueVal > 0
        ? MoneyFormatter.format(
            row['amount_due'],
            currency: row['currency']?.toString(),
            formatted: row['formatted_amount_due']?.toString(),
            symbol: row['currency_symbol']?.toString(),
          )
        : null;

    final invDateStr = _formatDateLabel(
      row['formatted_invoice_date']?.toString() ??
          row['invoice_date']?.toString(),
    );
    final dueDateStr = _formatDateLabel(
      row['formatted_due_date']?.toString() ?? row['due_date']?.toString(),
    );
    final isOverdue = row['is_overdue'] == true;
    final dueInDays = row['due_in_days'] as int?;
    final perms = row['permissions'] is Map
        ? Map<String, dynamic>.from(row['permissions'] as Map)
        : const <String, dynamic>{};
    final canDelete = perms['delete'] == true;
    final agent = row['sale_agent_name']?.toString();
    final deal = row['deal_name']?.toString();
    final project = row['project_name']?.toString();

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: selected
            ? colors.primaryContainer.withValues(alpha: .35)
            : colors.surface,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: () {
            if (_selectedIds.isNotEmpty && intId != null) {
              setState(() {
                if (selected) {
                  _selectedIds.remove(intId);
                } else {
                  _selectedIds.add(intId);
                }
              });
              return;
            }
            if (id != null) widget.onOpenInvoice(id.toString());
          },
          onLongPress: intId == null
              ? null
              : () => setState(() {
                  if (selected) {
                    _selectedIds.remove(intId);
                  } else {
                    _selectedIds.add(intId);
                  }
                }),
          child: Container(
            padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: selected ? colors.primary : colors.outline,
                width: selected ? 1.5 : 0.9,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 6,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  spacing: 8,
                  children: [
                    if (selected)
                      Icon(Icons.check_circle, size: 18, color: colors.primary),
                    Expanded(
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            numLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 15,
                            ),
                          ),
                          _StatusChip(
                            label: statusStyle.label,
                            icon: statusStyle.icon,
                            color: statusStyle.color,
                          ),
                        ],
                      ),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          formattedTotal,
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 15,
                          ),
                        ),
                        if (formattedDue != null)
                          Text(
                            tr('Due {0}', [formattedDue]),
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: isOverdue
                                  ? zoomCoral
                                  : colors.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                    if (canDelete)
                      PopupMenuButton<String>(
                        tooltip: tr('Invoice actions'),
                        padding: EdgeInsets.zero,
                        icon: Icon(
                          Icons.more_vert,
                          size: 18,
                          color: colors.onSurfaceVariant,
                        ),
                        onSelected: (act) {
                          if (act == 'view' && id != null) {
                            widget.onOpenInvoice(id.toString());
                          } else if (act == 'delete') {
                            unawaited(_deleteSingleInvoice(row));
                          }
                        },
                        itemBuilder: (_) => [
                          PopupMenuItem(
                            value: 'view',
                            child: Text(tr('View invoice')),
                          ),
                          PopupMenuItem(
                            value: 'delete',
                            child: Text(tr('Delete')),
                          ),
                        ],
                      ),
                  ],
                ),
                if (customer.isNotEmpty)
                  Text(
                    customer,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                Wrap(
                  spacing: 6,
                  runSpacing: 2,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (invDateStr.isNotEmpty)
                      Text(
                        tr('Invoice date {0}', [invDateStr]),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    if (invDateStr.isNotEmpty && dueDateStr.isNotEmpty)
                      Text(
                        '·',
                        style: TextStyle(color: colors.onSurfaceVariant),
                      ),
                    if (dueDateStr.isNotEmpty)
                      Text(
                        tr('Due {0}{1}', [
                          dueDateStr,
                          dueInDays != null
                              ? ' (in ${dueInDays == 0 ? 'today' : '${dueInDays}d'})'
                              : '',
                        ]),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: isOverdue
                              ? zoomCoral
                              : colors.onSurfaceVariant,
                          fontWeight: isOverdue ? FontWeight.w700 : null,
                        ),
                      ),
                  ],
                ),
                if (_showAmountPaid && row['formatted_amount_paid'] != null)
                  Text(
                    tr('Paid: {0}', [row['formatted_amount_paid']]),
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                if ((_showSaleAgent && (agent ?? '').isNotEmpty) ||
                    (_showDealProject &&
                        ((deal ?? '').isNotEmpty ||
                            (project ?? '').isNotEmpty)))
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      if (_showSaleAgent && (agent ?? '').isNotEmpty)
                        _MetaTag(icon: Icons.person_outline, label: agent!),
                      if (_showDealProject && (deal ?? '').isNotEmpty)
                        _MetaTag(icon: Icons.handshake_outlined, label: deal!),
                      if (_showDealProject && (project ?? '').isNotEmpty)
                        _MetaTag(icon: Icons.folder_outlined, label: project!),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildRecurringBody(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 8,
            children: [
              SearchField(
                key: const ValueKey('recurring-invoices-search'),
                controller: _recurringSearchCtrl,
                hintText: tr('Search recurring templates or customer…'),
                debounce: Duration.zero,
                onChanged: _onSearchChanged,
                onCleared: () => unawaited(_loadRecurring()),
                onSubmitted: (_) => unawaited(_loadRecurring()),
              ),
              Row(
                spacing: 8,
                children: [
                  for (final (code, lbl) in const [
                    ('all', 'All'),
                    ('active', 'Active'),
                    ('paused', 'Paused'),
                  ])
                    ChoiceChip(
                      label: Text(lbl),
                      selected: _recurringStatus == code,
                      onSelected: (_) {
                        setState(() => _recurringStatus = code);
                        unawaited(_loadRecurring());
                      },
                    ),
                ],
              ),
            ],
          ),
        ),
        Expanded(
          child: _loadingRecurring && _recurringRows.isEmpty
              ? const SkeletonList()
              : _recurringError != null && _recurringRows.isEmpty
              ? StatePanel(
                  tr('Unable to load recurring invoices'),
                  message: errorText(_recurringError!),
                  icon: Icons.error_outline,
                  action: () => _loadRecurring(page: _recurringPage),
                )
              : RefreshIndicator(
                  onRefresh: () => _loadRecurring(),
                  child: ListView(
                    key: const PageStorageKey('recurring-invoices-list'),
                    controller: _recurringScrollCtrl,
                    padding: EdgeInsets.fromLTRB(
                      16,
                      4,
                      16,
                      widget.inTab ? 16 : 24,
                    ),
                    children: [
                      if (_recurringRows.isEmpty)
                        StatePanel(
                          tr('No recurring invoices'),
                          message: tr(
                            'Create a recurring template to auto-generate invoices on a schedule.',
                          ),
                          icon: Icons.autorenew_rounded,
                          label: _canCreateRecurring
                              ? tr('Create recurring invoice')
                              : tr('Retry'),
                          action: _canCreateRecurring
                              ? _openCreateRecurringSheet
                              : () => _loadRecurring(),
                        )
                      else
                        for (final r in _recurringRows)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: Surface(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                spacing: 6,
                                children: [
                                  Row(
                                    spacing: 8,
                                    children: [
                                      Expanded(
                                        child: Text(
                                          r['name']?.toString() ?? '',
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w800,
                                            fontSize: 15,
                                          ),
                                        ),
                                      ),
                                      _StatusChip(
                                        label:
                                            r['status_label']?.toString() ??
                                            tr('Active'),
                                        icon: r['is_active'] == true
                                            ? Icons.autorenew
                                            : Icons.pause_circle_outline,
                                        color: r['is_active'] == true
                                            ? zoomTeal
                                            : colors.onSurfaceVariant,
                                      ),
                                      Text(
                                        MoneyFormatter.format(
                                          r['total'],
                                          currency: r['currency']?.toString(),
                                          formatted: r['formatted_total']
                                              ?.toString(),
                                          symbol: r['currency_symbol']
                                              ?.toString(),
                                        ),
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ],
                                  ),
                                  if ((r['customer_name'] ?? '')
                                      .toString()
                                      .isNotEmpty)
                                    Text(
                                      r['customer_name'].toString(),
                                      style: theme.textTheme.bodyMedium,
                                    ),
                                  Wrap(
                                    spacing: 10,
                                    children: [
                                      Text(
                                        r['interval_label']?.toString() ?? '',
                                        style: theme.textTheme.bodySmall
                                            ?.copyWith(
                                              color: colors.onSurfaceVariant,
                                            ),
                                      ),
                                      if ((r['formatted_next_recurring_date'] ??
                                              r['next_recurring_date']) !=
                                          null)
                                        Text(
                                          tr('Next {0}', [
                                            _formatDateLabel(
                                              (r['formatted_next_recurring_date'] ??
                                                      r['next_recurring_date'])
                                                  .toString(),
                                            ),
                                          ]),
                                          style: theme.textTheme.bodySmall
                                              ?.copyWith(
                                                color: colors.onSurfaceVariant,
                                              ),
                                        ),
                                      if (r['cycles_remaining'] != null)
                                        Text(
                                          tr('{0} left', [
                                            r['cycles_remaining'],
                                          ]),
                                          style: theme.textTheme.bodySmall
                                              ?.copyWith(
                                                color: colors.onSurfaceVariant,
                                              ),
                                        ),
                                    ],
                                  ),
                                  if (r['permissions'] is Map)
                                    Row(
                                      mainAxisAlignment: MainAxisAlignment.end,
                                      spacing: 8,
                                      children: [
                                        if (r['permissions']['edit'] == true)
                                          TextButton(
                                            onPressed: () => unawaited(
                                              _toggleRecurring(r['id'] as int),
                                            ),
                                            child: Text(
                                              r['is_active'] == true
                                                  ? tr('Pause')
                                                  : tr('Resume'),
                                            ),
                                          ),
                                        if (r['permissions']['delete'] == true)
                                          TextButton(
                                            onPressed: () =>
                                                unawaited(_deleteRecurring(r)),
                                            child: Text(
                                              tr('Delete'),
                                              style: TextStyle(
                                                color: colors.error,
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                ],
                              ),
                            ),
                          ),
                      if (_loadingMoreRecurring)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 16),
                          child: Center(
                            child: SizedBox.square(
                              dimension: 22,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
        ),
      ],
    );
  }

  String _formatDateLabel(String? raw) {
    if (raw == null || raw.trim().isEmpty) return '';
    final formatted = AppDateTimeFormatter.formatRawDate(raw);
    return formatted == '—' ? '' : formatted;
  }

  String _savedViewLabel() {
    for (final v in _asRows(_meta['saved_views'])) {
      if (v['id']?.toString() == _savedView) {
        return v['name']?.toString() ?? tr('View');
      }
    }
    return tr('View: All');
  }

  String _sortLabel() {
    for (final s in _asRows(_meta['sorts'])) {
      if (s['key']?.toString() == _sort) {
        return tr('Sort: {0}', [s['label']]);
      }
    }
    return tr('Sort');
  }

  ({String label, IconData icon, Color color}) _statusBadge(
    BuildContext context,
    Json row,
  ) {
    final isOverdue = row['is_overdue'] == true;
    if (isOverdue) {
      return (
        label: tr('Overdue'),
        icon: Icons.warning_amber_rounded,
        color: zoomCoral,
      );
    }
    final code = row['status']?.toString().toLowerCase() ?? '';
    final colors = Theme.of(context).colorScheme;
    final label = LabelResolver.status(row);
    return switch (code) {
      'draft' => (
        label: label,
        icon: Icons.inventory_2_outlined,
        color: colors.onSurfaceVariant,
      ),
      'sent' => (
        label: label,
        icon: Icons.send_outlined,
        color: colors.primary,
      ),
      'paid' => (
        label: label,
        icon: Icons.check_circle_outline,
        color: zoomTeal,
      ),
      'partially_paid' => (
        label: label,
        icon: Icons.pie_chart_outline,
        color: zoomAmber,
      ),
      'cancelled' => (
        label: label,
        icon: Icons.cancel_outlined,
        color: colors.outline,
      ),
      _ => (
        label: row['is_sent'] == true ? '$label · Sent' : label,
        icon: row['is_sent'] == true ? Icons.send_outlined : Icons.schedule,
        color: row['is_sent'] == true ? colors.primary : zoomAmber,
      ),
    };
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({
    required this.label,
    required this.icon,
    required this.color,
  });

  final String label;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(
      color: color.withValues(alpha: .13),
      borderRadius: BorderRadius.circular(20),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 4,
      children: [
        Icon(icon, size: 12, color: color),
        Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: color,
          ),
        ),
      ],
    ),
  );
}

class _MetaTag extends StatelessWidget {
  const _MetaTag({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: colors.surfaceContainerHighest.withValues(alpha: .55),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 4,
        children: [
          Icon(icon, size: 12, color: colors.onSurfaceVariant),
          Text(
            label,
            style: TextStyle(fontSize: 11, color: colors.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}
