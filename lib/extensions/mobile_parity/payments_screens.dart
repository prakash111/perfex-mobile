import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../core/module_visibility.dart';
import '../../core/session.dart';
import '../../shared/app_scaffold.dart';
import '../../shared/formatters.dart';
import '../../shared/in_app_file_viewer.dart';
import '../../shared/label_resolver.dart';
import '../../shared/module_unavailable_screen.dart';
import '../../shared/record_inputs.dart';
import '../../shared/record_payment_sheet.dart';
import '../../shared/surfaces.dart';
import '../../shared/widgets.dart';
import 'mobile_parity_client.dart';
import '../../i18n/app_strings.dart';

export '../../shared/record_payment_sheet.dart';

class PaymentsListScreen extends StatefulWidget {
  const PaymentsListScreen({
    required this.session,
    this.initialPaymentId,
    this.openCreateOnLaunch = false,
    super.key,
  });

  final Session session;
  final int? initialPaymentId;
  final bool openCreateOnLaunch;

  @override
  State<PaymentsListScreen> createState() => _PaymentsListScreenState();
}

class _PaymentsListScreenState extends State<PaymentsListScreen> {
  List<Json> _payments = const [];
  Json? _summary;
  Json? _options;
  bool _loading = true;
  String? _error;
  String _search = '';
  String _status = '';

  @override
  void initState() {
    super.initState();
    BillingRefreshBus.instance.addListener(_onBillingRefresh);
    unawaited(_init());
  }

  @override
  void dispose() {
    BillingRefreshBus.instance.removeListener(_onBillingRefresh);
    super.dispose();
  }

  void _onBillingRefresh() {
    if (mounted) unawaited(_load());
  }

  Future<void> _init() async {
    await _load();
    if (!mounted) return;
    if (widget.initialPaymentId != null) {
      await _openDetail(widget.initialPaymentId!);
    } else if (widget.openCreateOnLaunch) {
      await _openRecordSheet(null);
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final client = MobileParityClient(widget.session);
      final results = await Future.wait([
        client.listPayments(search: _search, status: _status),
        _options == null ? client.paymentOptions() : Future.value(_options!),
      ]);
      if (!mounted) return;
      setState(() {
        _payments = [
          for (final p in (results[0]['data'] as List? ?? const []))
            if (p is Map) Map<String, dynamic>.from(p),
        ];
        _summary = results[0]['summary'] as Json?;
        _options = results[1];
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = errorText(e);
        });
      }
    }
  }

  Future<void> _openDetail(int id) async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => PaymentDetailScreen(
          session: widget.session,
          paymentId: id,
          options: _options,
        ),
      ),
    );
    if (changed == true && mounted) unawaited(_load());
  }

  Future<void> _openRecordSheet(Json? existing) async {
    final result = await RecordPaymentSheet.show(
      context,
      widget.session,
      options: _options,
      existing: existing,
    );
    if (result != null && mounted) {
      toast(
        context,
        tr('Payment {0} recorded', [result.formattedAmount]),
        action:
            result.canViewReceipt &&
                result.invoiceId > 0 &&
                result.paymentId > 0
            ? SnackBarAction(
                label: tr('View receipt'),
                onPressed: () {
                  unawaited(
                    InAppFileViewerScreen.openFromEndpoint(
                      context,
                      widget.session,
                      endpointPath:
                          'mobile/payments/${result.paymentId}/receipt',
                      title: tr('Receipt #{0}', [result.paymentId]),
                      fileName: 'payment-receipt-${result.paymentId}.pdf',
                    ),
                  );
                },
              )
            : null,
      );
      unawaited(_load());
    }
  }

  @override
  Widget build(BuildContext context) {
    final visibility = widget.session.moduleVisibility;
    if (!visibility.isVisible('payments', ModuleSection.any)) {
      return AppScaffold(
        title: tr('Payments'),
        parentRoute: '/more',
        body: const ModuleUnavailableView(),
      );
    }
    final canCreate =
        visibility.isVisible('invoices', ModuleSection.any) &&
        visibility.isVisible('payments', ModuleSection.quickCreate) &&
        widget.session.bootstrap['permissions']?['invoices']?['view_any'] ==
            true;
    return AppScaffold(
      title: tr('Payments'),
      parentRoute: '/more',
      hasInlineSearch: true,
      actions: [
        if (canCreate)
          IconButton(
            tooltip: tr('Record payment'),
            icon: const Icon(Icons.add),
            onPressed: () => _openRecordSheet(null),
          ),
      ],
      body: Column(
        children: [
          if (_summary != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: Surface(
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          tr('Total Collected'),
                          style: Theme.of(context).textTheme.labelMedium,
                        ),
                        Text(
                          _summary!['formatted_total']?.toString() ??
                              MoneyFormatter.format(
                                _summary!['total_amount'] ?? 0,
                                currency: _summary!['currency']?.toString(),
                              ),
                          style: Theme.of(context).textTheme.titleLarge
                              ?.copyWith(fontWeight: FontWeight.w800),
                        ),
                      ],
                    ),
                    Pill(
                      tr('{0} payments', [_summary!['count'] ?? 0]),
                      color: zoomTeal,
                    ),
                  ],
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 4),
            child: Row(
              spacing: 8,
              children: [
                Expanded(
                  child: SearchField(
                    key: const ValueKey('payments-search'),
                    hintText: tr('Reference, invoice #, method...'),
                    dense: true,
                    onChanged: (v) {
                      if (_search == v) return;
                      _search = v;
                      unawaited(_load());
                    },
                    onSubmitted: (v) {
                      _search = v;
                      unawaited(_load());
                    },
                  ),
                ),
              ],
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Row(
              spacing: 6,
              children: [
                for (final (key, label) in const [
                  ('', 'All'),
                  ('processed', 'Processed'),
                  ('pending', 'Pending'),
                  ('partially_refunded', 'Partial Refund'),
                  ('refunded', 'Refunded'),
                ])
                  ChoiceChip(
                    label: Text(label),
                    selected: _status == key,
                    onSelected: (_) {
                      setState(() => _status = key);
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
                    tr('Could not load payments'),
                    message: _error,
                    action: _load,
                  )
                : _payments.isEmpty
                ? StatePanel(
                    tr('No payments found'),
                    message: tr('Record a payment against any sent invoice.'),
                    icon: Icons.payments_outlined,
                    action: canCreate ? () => _openRecordSheet(null) : null,
                    label: tr('Record payment'),
                  )
                : RefreshIndicator(
                    onRefresh: _load,
                    child: ListView.builder(
                      padding: const EdgeInsets.all(16),
                      itemCount: _payments.length,
                      itemBuilder: (ctx, i) {
                        final p = _payments[i];
                        final id = p['id'] as int;
                        final amt = MoneyFormatter.format(
                          p['amount'],
                          currency: p['currency']?.toString(),
                          formatted: p['formatted_amount']?.toString(),
                          symbol: p['currency_symbol']?.toString(),
                        );
                        final invNum = DocumentNumberFormatter.format({
                          'formatted_number':
                              p['formatted_invoice_number'] ??
                              p['invoice_number'],
                          'id': p['invoice_id'],
                        }, idPrefix: 'INV #');
                        final dateText = p['payment_date'] != null
                            ? formatRecordDate(
                                p['payment_date'].toString(),
                                false,
                                null,
                              )
                            : '';
                        return RecordTile(
                          title: invNum.isEmpty ? amt : '$amt · $invNum',
                          subtitle:
                              '${p['customer_name'] ?? 'Customer'} · ${p['payment_method'] ?? ''} · $dateText',
                          trailing: Pill(
                            LabelResolver.status(p),
                            color: zoomTeal,
                          ),
                          onTap: () => _openDetail(id),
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

class PaymentDetailScreen extends StatefulWidget {
  const PaymentDetailScreen({
    required this.session,
    required this.paymentId,
    this.options,
    super.key,
  });

  final Session session;
  final int paymentId;
  final Json? options;

  @override
  State<PaymentDetailScreen> createState() => _PaymentDetailScreenState();
}

class _PaymentDetailScreenState extends State<PaymentDetailScreen> {
  Json? _payment;
  bool _loading = true;
  bool _changed = false;
  String? _error;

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
      final data = await MobileParityClient(
        widget.session,
      ).getPayment(widget.paymentId);
      if (mounted) {
        setState(() {
          _payment = data;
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

  Future<void> _emailReceipt() async {
    try {
      final res = await MobileParityClient(
        widget.session,
      ).emailPaymentReceipt(widget.paymentId);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(tr('Receipt emailed to {0}', [res['recipient']])),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(errorText(e))));
      }
    }
  }

  Future<void> _openReceiptPdf() async {
    await InAppFileViewerScreen.openFromEndpoint(
      context,
      widget.session,
      endpointPath: 'mobile/payments/${widget.paymentId}/receipt',
      title: tr('Receipt #{0}', [widget.paymentId]),
      fileName: 'payment-receipt-${widget.paymentId}.pdf',
    );
  }

  Future<void> _refund() async {
    final controller = TextEditingController(
      text: (_payment?['remaining_invoice_amount'] ?? '').toString(),
    );
    final amount = await showDialog<double>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Refund Payment')),
        content: TextField(
          controller: controller,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(labelText: tr('Refund amount')),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(tr('Cancel')),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.of(ctx).pop(double.tryParse(controller.text)),
            child: Text(tr('Confirm Refund')),
          ),
        ],
      ),
    );
    controller.dispose();
    if (amount == null || amount <= 0) return;
    try {
      await MobileParityClient(
        widget.session,
      ).refundPayment(widget.paymentId, amount: amount);
      _changed = true;
      await _load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(errorText(e))));
      }
    }
  }

  Future<void> _delete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Delete Payment?')),
        content: Text(
          tr('This removes the payment and recalculates the invoice balance.'),
        ),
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
    if (ok != true) return;
    try {
      await MobileParityClient(widget.session).deletePayment(widget.paymentId);
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(errorText(e))));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = _payment;
    final perms = p?['permissions'] as Map?;
    return AppScaffold(
      title: p == null
          ? tr('Payment')
          : tr('Payment · {0}', [
              MoneyFormatter.format(
                p['amount'],
                currency: p['currency']?.toString(),
                formatted: p['formatted_amount']?.toString(),
                symbol: p['currency_symbol']?.toString(),
              ),
            ]),
      parentRoute: '/more/ext/parity/payments',
      onBackPressed: () {
        if (Navigator.of(context).canPop()) {
          Navigator.of(context).pop(_changed);
        }
      },
      actions: [
        if (perms?['update'] == true && p != null)
          IconButton(
            tooltip: tr('Edit'),
            icon: const Icon(Icons.edit_outlined),
            onPressed: () async {
              final saved = await RecordPaymentSheet.show(
                context,
                widget.session,
                options: widget.options,
                existing: p,
              );
              if (saved != null) {
                _changed = true;
                unawaited(_load());
              }
            },
          ),
        if (perms?['delete'] == true)
          IconButton(
            tooltip: tr('Delete'),
            icon: const Icon(Icons.delete_outline),
            onPressed: _delete,
          ),
      ],
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? StatePanel(
              tr('Unable to load payment'),
              message: _error,
              action: _load,
            )
          : p == null
          ? StatePanel(tr('Payment not found'))
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Surface(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 8,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            p['formatted_amount']?.toString() ?? '',
                            style: Theme.of(context).textTheme.headlineSmall
                                ?.copyWith(fontWeight: FontWeight.w800),
                          ),
                          Pill(LabelResolver.status(p), color: zoomTeal),
                        ],
                      ),
                      Text(
                        tr('Invoice: {0}', [
                          DocumentNumberFormatter.format({
                            'formatted_number':
                                p['formatted_invoice_number'] ??
                                p['invoice_number'],
                            'id': p['invoice_id'],
                          }),
                        ]),
                      ),
                      if (p['customer_name'] != null)
                        Text(tr('Customer: {0}', [p['customer_name']])),
                      Text(tr('Method: {0}', [p['payment_method'] ?? ''])),
                      Text(
                        tr('Date: {0}', [
                          p['payment_date'] != null
                              ? formatRecordDate(
                                  p['payment_date'].toString(),
                                  false,
                                  null,
                                )
                              : '',
                        ]),
                      ),
                      if ((p['reference'] ?? '').toString().isNotEmpty)
                        Text(tr('Reference: {0}', [p['reference']])),
                      if ((p['notes'] ?? '').toString().isNotEmpty)
                        Text(tr('Notes: {0}', [p['notes']])),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (perms?['view_receipt'] == true) ...[
                      OutlinedButton.icon(
                        onPressed: _openReceiptPdf,
                        icon: const Icon(Icons.picture_as_pdf_outlined),
                        label: Text(tr('Receipt PDF')),
                      ),
                      OutlinedButton.icon(
                        onPressed: _emailReceipt,
                        icon: const Icon(Icons.email_outlined),
                        label: Text(tr('Email Receipt')),
                      ),
                    ],
                    if (perms?['refund'] == true)
                      OutlinedButton.icon(
                        onPressed: _refund,
                        icon: const Icon(Icons.undo_rounded),
                        label: Text(tr('Refund')),
                      ),
                  ],
                ),
              ],
            ),
    );
  }
}
