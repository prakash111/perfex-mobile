import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/theme.dart';
import '../../core/session.dart';
import '../../data/repository.dart';
import '../../shared/record_inputs.dart';
import '../../shared/surfaces.dart';
import '../../shared/widgets.dart';
import 'mobile_parity_client.dart';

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
    unawaited(_init());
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
    final saved = await RecordPaymentSheet.show(
      context,
      widget.session,
      options: _options,
      existing: existing,
    );
    if (saved == true && mounted) unawaited(_load());
  }

  @override
  Widget build(BuildContext context) {
    final canCreate =
        widget.session.bootstrap['permissions']?['invoices']?['view_any'] ==
        true;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Payments'),
        actions: [
          if (canCreate)
            IconButton(
              tooltip: 'Record payment',
              icon: const Icon(Icons.add),
              onPressed: () => _openRecordSheet(null),
            ),
        ],
      ),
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
                          'Total Collected',
                          style: Theme.of(context).textTheme.labelMedium,
                        ),
                        Text(
                          _summary!['formatted_total']?.toString() ?? '0.00',
                          style: Theme.of(context).textTheme.titleLarge
                              ?.copyWith(fontWeight: FontWeight.w800),
                        ),
                      ],
                    ),
                    Pill(
                      '${_summary!['count'] ?? 0} payments',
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
                  child: TextField(
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search),
                      hintText: 'Reference, invoice #, method...',
                      isDense: true,
                    ),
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
                    'Could not load payments',
                    message: _error,
                    action: _load,
                  )
                : _payments.isEmpty
                ? StatePanel(
                    'No payments found',
                    message: 'Record a payment against any sent invoice.',
                    icon: Icons.payments_outlined,
                    action: canCreate ? () => _openRecordSheet(null) : null,
                    label: 'Record payment',
                  )
                : RefreshIndicator(
                    onRefresh: _load,
                    child: ListView.builder(
                      padding: const EdgeInsets.all(16),
                      itemCount: _payments.length,
                      itemBuilder: (ctx, i) {
                        final p = _payments[i];
                        final id = p['id'] as int;
                        return RecordTile(
                          title:
                              '${p['formatted_amount'] ?? p['amount']} · ${p['invoice_number'] ?? ''}',
                          subtitle:
                              '${p['customer_name'] ?? 'Customer'} · ${p['payment_method'] ?? ''} · ${p['payment_date'] ?? ''}',
                          trailing: Pill(
                            p['status_label']?.toString() ??
                                p['status']?.toString() ??
                                '',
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
          SnackBar(content: Text('Receipt emailed to ${res['recipient']}')),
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
    final uri = Uri.parse(
      '${widget.session.server}/api/mobile/payments/${widget.paymentId}/receipt',
    );
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  Future<void> _refund() async {
    final controller = TextEditingController(
      text: (_payment?['remaining_invoice_amount'] ?? '').toString(),
    );
    final amount = await showDialog<double>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Refund Payment'),
        content: TextField(
          controller: controller,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(labelText: 'Refund amount'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.of(ctx).pop(double.tryParse(controller.text)),
            child: const Text('Confirm Refund'),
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
        title: const Text('Delete Payment?'),
        content: const Text(
          'This removes the payment and recalculates the invoice balance.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Delete'),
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
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.of(context).pop(_changed);
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(p == null ? 'Payment' : 'Payment #${p['id']}'),
          actions: [
            if (perms?['update'] == true && p != null)
              IconButton(
                tooltip: 'Edit',
                icon: const Icon(Icons.edit_outlined),
                onPressed: () async {
                  final saved = await RecordPaymentSheet.show(
                    context,
                    widget.session,
                    options: widget.options,
                    existing: p,
                  );
                  if (saved == true) {
                    _changed = true;
                    unawaited(_load());
                  }
                },
              ),
            if (perms?['delete'] == true)
              IconButton(
                tooltip: 'Delete',
                icon: const Icon(Icons.delete_outline),
                onPressed: _delete,
              ),
          ],
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
            ? StatePanel(
                'Unable to load payment',
                message: _error,
                action: _load,
              )
            : p == null
            ? const StatePanel('Payment not found')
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
                            Pill(
                              p['status_label']?.toString() ?? '',
                              color: zoomTeal,
                            ),
                          ],
                        ),
                        Text('Invoice: ${p['invoice_number'] ?? ''}'),
                        if (p['customer_name'] != null)
                          Text('Customer: ${p['customer_name']}'),
                        Text('Method: ${p['payment_method'] ?? ''}'),
                        Text('Date: ${p['payment_date'] ?? ''}'),
                        if ((p['reference'] ?? '').toString().isNotEmpty)
                          Text('Reference: ${p['reference']}'),
                        if ((p['notes'] ?? '').toString().isNotEmpty)
                          Text('Notes: ${p['notes']}'),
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
                          label: const Text('Receipt PDF'),
                        ),
                        OutlinedButton.icon(
                          onPressed: _emailReceipt,
                          icon: const Icon(Icons.email_outlined),
                          label: const Text('Email Receipt'),
                        ),
                      ],
                      if (perms?['refund'] == true)
                        OutlinedButton.icon(
                          onPressed: _refund,
                          icon: const Icon(Icons.undo_rounded),
                          label: const Text('Refund'),
                        ),
                    ],
                  ),
                ],
              ),
      ),
    );
  }
}

class RecordPaymentSheet extends StatefulWidget {
  const RecordPaymentSheet({
    required this.session,
    this.options,
    this.existing,
    this.initialInvoiceId,
    this.initialInvoiceLabel,
    super.key,
  });

  final Session session;
  final Json? options;
  final Json? existing;
  final int? initialInvoiceId;
  final String? initialInvoiceLabel;

  static Future<bool?> show(
    BuildContext context,
    Session session, {
    Json? options,
    Json? existing,
    int? initialInvoiceId,
    String? initialInvoiceLabel,
  }) => showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => RecordPaymentSheet(
      session: session,
      options: options,
      existing: existing,
      initialInvoiceId: initialInvoiceId,
      initialInvoiceLabel: initialInvoiceLabel,
    ),
  );

  @override
  State<RecordPaymentSheet> createState() => _RecordPaymentSheetState();
}

class _RecordPaymentSheetState extends State<RecordPaymentSheet> {
  final _amountController = TextEditingController();
  final _refController = TextEditingController();
  final _notesController = TextEditingController();
  int? _invoiceId;
  String? _invoiceLabel;
  int? _paymentMethodId;
  String _date = DateTime.now().toIso8601String().split('T').first;
  bool _sendReceipt = true;
  bool _saving = false;
  Json? _loadedOptions;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadedOptions = widget.options;
    final ex = widget.existing;
    if (ex != null) {
      _invoiceId = ex['invoice_id'] as int?;
      _invoiceLabel = ex['invoice_number']?.toString();
      _amountController.text = (ex['amount'] ?? '').toString();
      _date = ex['payment_date']?.toString() ?? _date;
      _refController.text = ex['reference']?.toString() ?? '';
      _notesController.text = ex['notes']?.toString() ?? '';
    } else {
      _invoiceId = widget.initialInvoiceId;
      _invoiceLabel = widget.initialInvoiceLabel;
    }
    if (_loadedOptions == null) {
      unawaited(
        MobileParityClient(widget.session).paymentOptions().then((opt) {
          if (mounted) setState(() => _loadedOptions = opt);
        }),
      );
    }
  }

  @override
  void dispose() {
    _amountController.dispose();
    _refController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final amount = double.tryParse(_amountController.text.trim());
    if (widget.existing == null && _invoiceId == null) {
      setState(() => _error = 'Please select an invoice.');
      return;
    }
    if (amount == null || amount <= 0) {
      setState(() => _error = 'Enter a valid positive amount.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final client = MobileParityClient(widget.session);
      final payload = <String, dynamic>{
        if (widget.existing == null) 'invoice_id': _invoiceId,
        'amount': amount,
        'payment_date': _date,
        'payment_method_id': ?_paymentMethodId,
        'reference': _refController.text.trim(),
        'notes': _notesController.text.trim(),
        if (widget.existing == null) 'send_receipt': _sendReceipt,
      };
      if (widget.existing != null) {
        await client.updatePayment(widget.existing!['id'] as int, payload);
      } else {
        await client.createPayment(payload);
      }
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final methods = [
      for (final m in (_loadedOptions?['payment_methods'] as List? ?? const []))
        if (m is Map) Map<String, dynamic>.from(m),
    ];
    return Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        12,
        16,
        16 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 10,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    widget.existing == null ? 'Record Payment' : 'Edit Payment',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            if (_error != null)
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            if (widget.existing == null)
              ListTile(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: BorderSide(
                    color: Theme.of(context).colorScheme.outlineVariant,
                  ),
                ),
                title: const Text('Invoice *'),
                subtitle: Text(_invoiceLabel ?? 'Tap to select invoice'),
                trailing: const Icon(Icons.search),
                onTap: () async {
                  final picked = await pickRecord(
                    context,
                    title: 'Select Invoice',
                    load: (q) => searchRecords(
                      CrmRepository(widget.session),
                      'invoices',
                      q,
                    ),
                  );
                  if (picked != null) {
                    setState(() {
                      _invoiceId = picked['id'] as int?;
                      _invoiceLabel =
                          picked['invoice_number']?.toString() ??
                          '#${picked['id']}';
                      if (_amountController.text.isEmpty &&
                          picked['amount_due'] != null) {
                        _amountController.text = picked['amount_due']
                            .toString();
                      }
                    });
                  }
                },
              ),
            TextField(
              controller: _amountController,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(labelText: 'Amount *'),
            ),
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: BorderSide(
                  color: Theme.of(context).colorScheme.outlineVariant,
                ),
              ),
              title: const Text('Payment Date'),
              subtitle: Text(_date),
              trailing: const Icon(Icons.calendar_today_outlined),
              onTap: () async {
                final picked = await pickRecordDate(
                  context,
                  title: 'Payment Date',
                  time: false,
                  value: _date,
                );
                if (picked != null) {
                  setState(() => _date = picked);
                }
              },
            ),
            if (methods.isNotEmpty)
              DropdownButtonFormField<int>(
                initialValue: _paymentMethodId,
                decoration: const InputDecoration(labelText: 'Payment Method'),
                items: [
                  for (final m in methods)
                    DropdownMenuItem(
                      value: m['id'] as int,
                      child: Text(m['name'].toString()),
                    ),
                ],
                onChanged: (v) => setState(() => _paymentMethodId = v),
              ),
            TextField(
              controller: _refController,
              decoration: const InputDecoration(labelText: 'Reference'),
            ),
            TextField(
              controller: _notesController,
              maxLines: 2,
              decoration: const InputDecoration(labelText: 'Notes'),
            ),
            if (widget.existing == null)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Email receipt to customer'),
                value: _sendReceipt,
                onChanged: (v) => setState(() => _sendReceipt = v),
              ),
            GradientButton(
              widget.existing == null ? 'Record Payment' : 'Save Changes',
              _saving ? null : _save,
              busy: _saving,
            ),
          ],
        ),
      ),
    );
  }
}
