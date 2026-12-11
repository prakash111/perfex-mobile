part of 'invoices_screen.dart';

extension _InvoicesSheets on _InvoicesScreenState {
  Future<void> _openSavedViewsSheet() async {
    final views = _asRows(_meta['saved_views']);
    await showAppSheet<void>(
      context: context,
      builder: (ctx) => AppSheetFrame(
        title: tr('Saved views'),
        icon: Icons.bookmarks_outlined,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final v in views)
              ListTile(
                title: Text(v['name']?.toString() ?? ''),
                trailing: (_savedView ?? 'all-invoices') == v['id']?.toString()
                    ? Icon(
                        Icons.check_rounded,
                        color: Theme.of(ctx).colorScheme.primary,
                      )
                    : null,
                onTap: () {
                  Navigator.of(ctx).pop();
                  _update(() {
                    final id = v['id']?.toString();
                    _savedView = id == 'all-invoices' ? null : id;
                    _status = 'all';
                  });
                  unawaited(_loadInvoices());
                },
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _openInvoiceDateQuickSheet() async {
    final now = DateTime.now();
    String fmt(DateTime d) => DateFormat('yyyy-MM-dd').format(d);
    await showAppSheet<void>(
      context: context,
      builder: (ctx) => AppSheetFrame(
        title: tr('Invoice date'),
        icon: Icons.date_range_outlined,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(tr('Today')),
              onTap: () {
                Navigator.of(ctx).pop();
                _update(() {
                  _invoiceDateFrom = fmt(now);
                  _invoiceDateTo = fmt(now);
                });
                unawaited(_loadInvoices());
              },
            ),
            ListTile(
              title: Text(tr('This month')),
              onTap: () {
                Navigator.of(ctx).pop();
                _update(() {
                  _invoiceDateFrom = fmt(DateTime(now.year, now.month, 1));
                  _invoiceDateTo = fmt(now);
                });
                unawaited(_loadInvoices());
              },
            ),
            ListTile(
              title: Text(tr('Last 30 days')),
              onTap: () {
                Navigator.of(ctx).pop();
                _update(() {
                  _invoiceDateFrom = fmt(
                    now.subtract(const Duration(days: 30)),
                  );
                  _invoiceDateTo = fmt(now);
                });
                unawaited(_loadInvoices());
              },
            ),
            ListTile(
              title: Text(tr('Clear date filter')),
              onTap: () {
                Navigator.of(ctx).pop();
                _update(() {
                  _invoiceDateFrom = null;
                  _invoiceDateTo = null;
                });
                unawaited(_loadInvoices());
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openFiltersSheet() async {
    final opts = _meta['filter_options'] is Map
        ? Map<String, dynamic>.from(_meta['filter_options'] as Map)
        : const <String, dynamic>{};
    final customers = _asRows(opts['customers']);
    final agents = _asRows(opts['sale_agents']);
    final deals = _asRows(opts['deals']);
    final projects = _asRows(opts['projects']);
    final currencies = _asRows(opts['currencies']);

    var localInvFrom = _invoiceDateFrom;
    var localInvTo = _invoiceDateTo;
    var localDueFrom = _dueDateFrom;
    var localDueTo = _dueDateTo;
    var localCustomerKey = _customerKey;
    var localCustomerLabel = _customerLabel;
    var localAgentId = _saleAgentId;
    var localAgentLabel = _saleAgentLabel;
    var localDealId = _dealId;
    var localDealLabel = _dealLabel;
    var localProjectId = _projectId;
    var localProjectLabel = _projectLabel;
    var localCurr = _currencyFilter;
    var localOverdue = _overdueOnly;
    final minCtrl = TextEditingController(text: _amountMin ?? '');
    final maxCtrl = TextEditingController(text: _amountMax ?? '');

    Future<String?> pickDate(BuildContext ctx, String? initial) async {
      final init = DateTime.tryParse(initial ?? '') ?? DateTime.now();
      final picked = await showDatePicker(
        context: ctx,
        initialDate: init,
        firstDate: DateTime(2015),
        lastDate: DateTime(2035),
      );
      return picked == null ? null : DateFormat('yyyy-MM-dd').format(picked);
    }

    await showAppSheet<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => AppSheetFrame(
          title: tr('Filter invoices'),
          icon: Icons.tune_rounded,
          footer: Row(
            spacing: 8,
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () {
                    Navigator.of(ctx).pop();
                    _clearAllFilters();
                  },
                  child: Text(tr('Clear')),
                ),
              ),
              Expanded(
                child: FilledButton(
                  onPressed: () {
                    Navigator.of(ctx).pop();
                    _update(() {
                      _invoiceDateFrom = localInvFrom;
                      _invoiceDateTo = localInvTo;
                      _dueDateFrom = localDueFrom;
                      _dueDateTo = localDueTo;
                      _customerKey = localCustomerKey;
                      _customerLabel = localCustomerLabel;
                      _saleAgentId = localAgentId;
                      _saleAgentLabel = localAgentLabel;
                      _dealId = localDealId;
                      _dealLabel = localDealLabel;
                      _projectId = localProjectId;
                      _projectLabel = localProjectLabel;
                      _currencyFilter = localCurr;
                      _amountMin = minCtrl.text.trim();
                      _amountMax = maxCtrl.text.trim();
                      _overdueOnly = localOverdue;
                    });
                    unawaited(_loadInvoices());
                  },
                  child: Text(tr('Apply')),
                ),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(tr('Overdue invoices only')),
                value: localOverdue,
                onChanged: (v) => setSheet(() => localOverdue = v),
              ),
              Text(
                tr('Invoice date range'),
                style: Theme.of(ctx).textTheme.labelLarge,
              ),
              Row(
                spacing: 8,
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () async {
                        final d = await pickDate(ctx, localInvFrom);
                        if (d != null) setSheet(() => localInvFrom = d);
                      },
                      child: Text(localInvFrom ?? tr('From date')),
                    ),
                  ),
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () async {
                        final d = await pickDate(ctx, localInvTo);
                        if (d != null) setSheet(() => localInvTo = d);
                      },
                      child: Text(localInvTo ?? tr('To date')),
                    ),
                  ),
                ],
              ),
              Text(
                tr('Due date range'),
                style: Theme.of(ctx).textTheme.labelLarge,
              ),
              Row(
                spacing: 8,
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () async {
                        final d = await pickDate(ctx, localDueFrom);
                        if (d != null) setSheet(() => localDueFrom = d);
                      },
                      child: Text(localDueFrom ?? tr('From date')),
                    ),
                  ),
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () async {
                        final d = await pickDate(ctx, localDueTo);
                        if (d != null) setSheet(() => localDueTo = d);
                      },
                      child: Text(localDueTo ?? tr('To date')),
                    ),
                  ),
                ],
              ),
              if (customers.isNotEmpty)
                DropdownButtonFormField<String?>(
                  initialValue:
                      customers.any(
                        (c) => c['key']?.toString() == localCustomerKey,
                      )
                      ? localCustomerKey
                      : null,
                  decoration: InputDecoration(labelText: tr('Customer')),
                  items: [
                    DropdownMenuItem(value: null, child: Text(tr('Any'))),
                    for (final c in customers)
                      DropdownMenuItem(
                        value: c['key']?.toString(),
                        child: Text(c['name']?.toString() ?? ''),
                      ),
                  ],
                  onChanged: (val) => setSheet(() {
                    localCustomerKey = val;
                    localCustomerLabel = customers
                        .where((c) => c['key']?.toString() == val)
                        .firstOrNull?['name']
                        ?.toString();
                  }),
                ),
              if (agents.isNotEmpty)
                DropdownButtonFormField<String?>(
                  initialValue:
                      agents.any((a) => a['id']?.toString() == localAgentId)
                      ? localAgentId
                      : null,
                  decoration: InputDecoration(labelText: tr('Sale agent')),
                  items: [
                    DropdownMenuItem(value: null, child: Text(tr('Any'))),
                    for (final a in agents)
                      DropdownMenuItem(
                        value: a['id']?.toString(),
                        child: Text(a['name']?.toString() ?? ''),
                      ),
                  ],
                  onChanged: (val) => setSheet(() {
                    localAgentId = val;
                    localAgentLabel = agents
                        .where((a) => a['id']?.toString() == val)
                        .firstOrNull?['name']
                        ?.toString();
                  }),
                ),
              if (deals.isNotEmpty)
                DropdownButtonFormField<int?>(
                  initialValue:
                      deals.any(
                        (d) =>
                            int.tryParse(d['id']?.toString() ?? '') ==
                            localDealId,
                      )
                      ? localDealId
                      : null,
                  decoration: InputDecoration(labelText: tr('Deal')),
                  items: [
                    DropdownMenuItem(value: null, child: Text(tr('Any'))),
                    for (final d in deals)
                      if (int.tryParse(d['id']?.toString() ?? '')
                          case final id?)
                        DropdownMenuItem(
                          value: id,
                          child: Text(d['name']?.toString() ?? ''),
                        ),
                  ],
                  onChanged: (val) => setSheet(() {
                    localDealId = val;
                    localDealLabel = deals
                        .where(
                          (d) => int.tryParse(d['id']?.toString() ?? '') == val,
                        )
                        .firstOrNull?['name']
                        ?.toString();
                  }),
                ),
              if (projects.isNotEmpty)
                DropdownButtonFormField<int?>(
                  initialValue:
                      projects.any(
                        (p) =>
                            int.tryParse(p['id']?.toString() ?? '') ==
                            localProjectId,
                      )
                      ? localProjectId
                      : null,
                  decoration: InputDecoration(labelText: tr('Project')),
                  items: [
                    DropdownMenuItem(value: null, child: Text(tr('Any'))),
                    for (final p in projects)
                      if (int.tryParse(p['id']?.toString() ?? '')
                          case final id?)
                        DropdownMenuItem(
                          value: id,
                          child: Text(p['name']?.toString() ?? ''),
                        ),
                  ],
                  onChanged: (val) => setSheet(() {
                    localProjectId = val;
                    localProjectLabel = projects
                        .where(
                          (p) => int.tryParse(p['id']?.toString() ?? '') == val,
                        )
                        .firstOrNull?['name']
                        ?.toString();
                  }),
                ),
              if (currencies.isNotEmpty)
                DropdownButtonFormField<String?>(
                  initialValue:
                      currencies.any((c) => c['code']?.toString() == localCurr)
                      ? localCurr
                      : null,
                  decoration: InputDecoration(labelText: tr('Currency')),
                  items: [
                    DropdownMenuItem(value: null, child: Text(tr('All'))),
                    for (final c in currencies)
                      DropdownMenuItem(
                        value: c['code']?.toString(),
                        child: Text(
                          '${c['symbol'] ?? ''} ${c['code'] ?? ''}'.trim(),
                        ),
                      ),
                  ],
                  onChanged: (val) => setSheet(() => localCurr = val),
                ),
              Text(
                tr('Total range'),
                style: Theme.of(ctx).textTheme.labelLarge,
              ),
              Row(
                spacing: 8,
                children: [
                  Expanded(
                    child: TextField(
                      controller: minCtrl,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(labelText: tr('Min amount')),
                    ),
                  ),
                  Expanded(
                    child: TextField(
                      controller: maxCtrl,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(labelText: tr('Max amount')),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    unawaited(
      Future<void>.delayed(const Duration(milliseconds: 350), () {
        minCtrl.dispose();
        maxCtrl.dispose();
      }),
    );
  }

  Future<void> _openSortSheet() async {
    final sorts = _asRows(_meta['sorts']);
    var localSort = _sort;
    var localDir = _dir;
    await showAppSheet<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => AppSheetFrame(
          title: tr('Sort invoices'),
          icon: Icons.swap_vert_rounded,
          footer: FilledButton(
            onPressed: () {
              Navigator.of(ctx).pop();
              _update(() {
                _sort = localSort;
                _dir = localDir;
              });
              unawaited(_loadInvoices());
            },
            child: Text(tr('Apply')),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 8,
            children: [
              SegmentedButton<String>(
                segments: [
                  ButtonSegment(value: 'desc', label: Text(tr('Descending'))),
                  ButtonSegment(value: 'asc', label: Text(tr('Ascending'))),
                ],
                selected: {localDir},
                onSelectionChanged: (sel) =>
                    setSheet(() => localDir = sel.first),
              ),
              for (final s in sorts)
                ListTile(
                  title: Text(s['label']?.toString() ?? ''),
                  trailing: localSort == s['key']?.toString()
                      ? Icon(
                          Icons.check_rounded,
                          color: Theme.of(ctx).colorScheme.primary,
                        )
                      : null,
                  onTap: () => setSheet(
                    () => localSort = s['key']?.toString() ?? 'invoice_date',
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openColumnsSheet() async {
    var localAgent = _showSaleAgent;
    var localDealProj = _showDealProject;
    var localPaid = _showAmountPaid;
    await showAppSheet<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => AppSheetFrame(
          title: tr('Visible card fields'),
          icon: Icons.view_column_outlined,
          footer: FilledButton(
            onPressed: () {
              Navigator.of(ctx).pop();
              _update(() {
                _showSaleAgent = localAgent;
                _showDealProject = localDealProj;
                _showAmountPaid = localPaid;
              });
            },
            child: Text(tr('Apply')),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SwitchListTile(
                title: Text(tr('Sale agent')),
                value: localAgent,
                onChanged: (v) => setSheet(() => localAgent = v),
              ),
              SwitchListTile(
                title: Text(tr('Deal & Project tags')),
                value: localDealProj,
                onChanged: (v) => setSheet(() => localDealProj = v),
              ),
              SwitchListTile(
                title: Text(tr('Amount paid line')),
                value: localPaid,
                onChanged: (v) => setSheet(() => localPaid = v),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _toggleRecurring(int id) async {
    try {
      await _client.toggleRecurringInvoice(id);
      if (mounted) await _loadRecurring(page: _recurringPage);
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    }
  }

  Future<void> _deleteRecurring(Json row) async {
    final ok = await showAppConfirmDialog(
      context,
      title: tr('Delete ?'),
      message: tr('This stops future invoices from generating.'),
      confirmLabel: tr('Delete'),
      destructive: true,
    );
    if (ok != true || !mounted) return;
    try {
      await _client.deleteRecurringInvoice(row['id'] as int);
      if (mounted) await _loadRecurring(page: _recurringPage);
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    }
  }

  Future<void> _openCreateRecurringSheet() async {
    final opts = _meta['filter_options'] is Map
        ? Map<String, dynamic>.from(_meta['filter_options'] as Map)
        : const <String, dynamic>{};
    final customers = _asRows(opts['customers']);
    final nameCtrl = TextEditingController();
    final descCtrl = TextEditingController();
    final priceCtrl = TextEditingController();
    final intervalCtrl = TextEditingController(text: '1');
    var unit = 'month';
    String? customerKey = customers.isNotEmpty
        ? customers.first['key']?.toString()
        : null;
    var saving = false;
    String? err;

    await showAppSheet<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => AppSheetFrame(
          title: tr('Create recurring invoice'),
          icon: Icons.autorenew_rounded,
          footer: FilledButton(
            onPressed: saving
                ? null
                : () async {
                    if (nameCtrl.text.trim().isEmpty || customerKey == null) {
                      setSheet(() => err = 'Enter template name and customer.');
                      return;
                    }
                    final cust = customers
                        .where((c) => c['key']?.toString() == customerKey)
                        .firstOrNull;
                    final qtyPrice = num.tryParse(priceCtrl.text.trim()) ?? 0;
                    setSheet(() {
                      saving = true;
                      err = null;
                    });
                    try {
                      await _client.createRecurringInvoice({
                        'name': nameCtrl.text.trim(),
                        'billing_party_type': cust?['type'],
                        'billing_party_id': cust?['id'],
                        'interval_count':
                            int.tryParse(intervalCtrl.text.trim()) ?? 1,
                        'interval_unit': unit,
                        'start_date': DateFormat(
                          'yyyy-MM-dd',
                        ).format(DateTime.now()),
                        'line_items': descCtrl.text.trim().isNotEmpty
                            ? [
                                {
                                  'description': descCtrl.text.trim(),
                                  'quantity': 1,
                                  'unit_price': qtyPrice,
                                },
                              ]
                            : <Json>[],
                      });
                      if (ctx.mounted) Navigator.of(ctx).pop();
                      if (mounted) await _loadRecurring();
                    } catch (e) {
                      setSheet(() {
                        err = errorText(e);
                        saving = false;
                      });
                    }
                  },
            child: Text(saving ? tr('Creating…') : tr('Create template')),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              if (err != null)
                Text(
                  err!,
                  style: TextStyle(color: Theme.of(ctx).colorScheme.error),
                ),
              TextField(
                controller: nameCtrl,
                decoration: InputDecoration(labelText: tr('Template name *')),
              ),
              if (customers.isNotEmpty)
                DropdownButtonFormField<String?>(
                  initialValue:
                      customers.any((c) => c['key']?.toString() == customerKey)
                      ? customerKey
                      : null,
                  decoration: InputDecoration(labelText: tr('Customer *')),
                  items: [
                    for (final c in customers)
                      DropdownMenuItem(
                        value: c['key']?.toString(),
                        child: Text(c['name']?.toString() ?? ''),
                      ),
                  ],
                  onChanged: (v) => setSheet(() => customerKey = v),
                ),
              Row(
                spacing: 8,
                children: [
                  Expanded(
                    child: TextField(
                      controller: intervalCtrl,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(labelText: tr('Every')),
                    ),
                  ),
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: unit,
                      decoration: InputDecoration(labelText: tr('Unit')),
                      items: [
                        DropdownMenuItem(
                          value: 'day',
                          child: Text(tr('Day(s)')),
                        ),
                        DropdownMenuItem(
                          value: 'week',
                          child: Text(tr('Week(s)')),
                        ),
                        DropdownMenuItem(
                          value: 'month',
                          child: Text(tr('Month(s)')),
                        ),
                        DropdownMenuItem(
                          value: 'year',
                          child: Text(tr('Year(s)')),
                        ),
                      ],
                      onChanged: (v) => setSheet(() => unit = v ?? 'month'),
                    ),
                  ),
                ],
              ),
              TextField(
                controller: descCtrl,
                decoration: InputDecoration(labelText: tr('Line item')),
              ),
              TextField(
                controller: priceCtrl,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(labelText: tr('Amount')),
              ),
            ],
          ),
        ),
      ),
    );
    unawaited(
      Future<void>.delayed(const Duration(milliseconds: 350), () {
        nameCtrl.dispose();
        descCtrl.dispose();
        priceCtrl.dispose();
        intervalCtrl.dispose();
      }),
    );
  }
}
