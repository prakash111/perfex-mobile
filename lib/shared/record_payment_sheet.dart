import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../app/theme.dart';
import '../core/session.dart';
import '../extensions/mobile_parity/mobile_parity_client.dart';
import 'app_scaffold.dart';
import 'formatters.dart';
import 'record_inputs.dart';
import 'surfaces.dart';
import '../i18n/app_strings.dart';

/// Shared notification bus so creating a payment refreshes invoice detail,
/// payments tab, invoices list, payments list, and dashboard consistently.
class BillingRefreshBus extends ChangeNotifier {
  BillingRefreshBus._();
  static final BillingRefreshBus instance = BillingRefreshBus._();

  int revision = 0;

  void notifyPaymentRecorded() {
    revision++;
    notifyListeners();
  }
}

class LockedPaymentInvoice {
  const LockedPaymentInvoice({
    required this.id,
    required this.formattedNumber,
    required this.amountDue,
    this.customerName,
    this.currency,
    this.currencySymbol,
    this.formattedAmountDue,
    this.status,
    this.statusLabel,
    this.dueDate,
    this.isOverdue = false,
    this.acceptedPaymentMethods = const [],
  });

  final int id;
  final String formattedNumber;
  final double amountDue;
  final String? customerName;
  final String? currency;
  final String? currencySymbol;
  final String? formattedAmountDue;
  final String? status;
  final String? statusLabel;
  final String? dueDate;
  final bool isOverdue;
  final List<Json> acceptedPaymentMethods;

  factory LockedPaymentInvoice.fromJson(Json row) {
    final dueRaw = row['amount_due'];
    final due = dueRaw is num
        ? dueRaw.toDouble()
        : double.tryParse(dueRaw?.toString() ?? '') ?? 0.0;
    final idRaw = row['id'];
    final id = idRaw is int
        ? idRaw
        : int.tryParse(idRaw?.toString() ?? '') ?? 0;
    return LockedPaymentInvoice(
      id: id,
      formattedNumber: DocumentNumberFormatter.format(row),
      amountDue: due,
      customerName: (row['customer_name'] ?? row['billing_name'])
          ?.toString()
          .trim(),
      currency: row['currency']?.toString(),
      currencySymbol: row['currency_symbol']?.toString(),
      formattedAmountDue: row['formatted_amount_due']?.toString(),
      status: row['status']?.toString(),
      statusLabel: row['status_label']?.toString(),
      dueDate: row['due_date']?.toString(),
      isOverdue: row['is_overdue'] == true,
      acceptedPaymentMethods: [
        for (final m in (row['accepted_payment_methods'] as List? ?? const []))
          if (m is Map) Map<String, dynamic>.from(m),
      ],
    );
  }
}

class RecordPaymentResult {
  const RecordPaymentResult({
    required this.paymentId,
    required this.invoiceId,
    required this.formattedAmount,
    this.canViewReceipt = false,
    this.payload = const {},
  });

  final int paymentId;
  final int invoiceId;
  final String formattedAmount;
  final bool canViewReceipt;
  final Json payload;
}

/// One shared Record Payment bottom sheet used by BOTH the Payments screen `+`
/// action (with searchable payable invoice picker) and Invoice Detail (with the
/// invoice preselected and locked).
class RecordPaymentSheet extends StatefulWidget {
  const RecordPaymentSheet({
    required this.session,
    this.lockedInvoice,
    this.options,
    this.existing,
    this.onLoadPayableInvoices,
    this.onLoadPaymentMethods,
    this.onSubmitCreate,
    super.key,
  });

  final Session session;
  final LockedPaymentInvoice? lockedInvoice;
  final Json? options;
  final Json? existing;

  /// Optional test seams overriding live API calls cleanly.
  final Future<List<Json>> Function(String query)? onLoadPayableInvoices;
  final Future<List<Json>> Function(int? invoiceId)? onLoadPaymentMethods;
  final Future<Json> Function(Json data, String idempotencyKey)? onSubmitCreate;

  static Future<RecordPaymentResult?> show(
    BuildContext context,
    Session session, {
    LockedPaymentInvoice? lockedInvoice,
    Json? options,
    Json? existing,
    Future<List<Json>> Function(String query)? onLoadPayableInvoices,
    Future<List<Json>> Function(int? invoiceId)? onLoadPaymentMethods,
    Future<Json> Function(Json data, String idempotencyKey)? onSubmitCreate,
  }) => showAppSheet<RecordPaymentResult>(
    context: context,
    allowOverlap: true,
    builder: (_) => RecordPaymentSheet(
      session: session,
      lockedInvoice: lockedInvoice,
      options: options,
      existing: existing,
      onLoadPayableInvoices: onLoadPayableInvoices,
      onLoadPaymentMethods: onLoadPaymentMethods,
      onSubmitCreate: onSubmitCreate,
    ),
  );

  @override
  State<RecordPaymentSheet> createState() => _RecordPaymentSheetState();
}

class _RecordPaymentSheetState extends State<RecordPaymentSheet> {
  final _amountController = TextEditingController();
  final _refController = TextEditingController();
  final _notesController = TextEditingController();

  LockedPaymentInvoice? _selectedInvoice;
  int? _paymentMethodId;
  String? _paymentMethodName;
  String _date = DateTime.now().toIso8601String().split('T').first;
  bool _sendReceipt = true;
  bool _saving = false;
  bool _loadingMethods = false;
  bool _methodsLoaded = false;
  bool _amountTouched = false;

  List<Json> _methods = const [];
  String? _generalError;
  Map<String, String> _fieldErrors = {};

  String? _pendingKey;
  String? _pendingPayloadSignature;

  bool get _isEditing => widget.existing != null;
  bool get _isInvoiceLocked => widget.lockedInvoice != null || _isEditing;

  String get _currency =>
      _selectedInvoice?.currency ??
      widget.existing?['currency']?.toString() ??
      widget.session.bootstrap['currency']?.toString() ??
      'USD';

  String get _currencySymbol {
    final explicit = _selectedInvoice?.currencySymbol?.trim();
    if (explicit != null && explicit.isNotEmpty) return explicit;
    if (_currency.toUpperCase() == 'INR') return '₹';
    try {
      return NumberFormat.simpleCurrency(name: _currency).currencySymbol;
    } catch (_) {
      return _currency;
    }
  }

  double? get _maxDue => _selectedInvoice?.amountDue;

  @override
  void initState() {
    super.initState();
    _amountController.addListener(_onFieldEdited);
    _refController.addListener(_onFieldEdited);
    _notesController.addListener(_onFieldEdited);

    if (widget.options?['send_receipt_default'] is bool) {
      _sendReceipt = widget.options!['send_receipt_default'] as bool;
    }

    final ex = widget.existing;
    if (ex != null) {
      _selectedInvoice = LockedPaymentInvoice(
        id: ex['invoice_id'] as int? ?? 0,
        formattedNumber: DocumentNumberFormatter.format({
          'formatted_number':
              ex['formatted_invoice_number'] ?? ex['invoice_number'],
          'id': ex['invoice_id'],
        }),
        customerName: ex['customer_name']?.toString(),
        currency: ex['currency']?.toString(),
        currencySymbol: ex['currency_symbol']?.toString(),
        amountDue: (ex['remaining_invoice_amount'] as num?)?.toDouble() ?? 0,
      );
      _amountController.text = (ex['amount'] ?? '').toString();
      _date = ex['payment_date']?.toString() ?? _date;
      _refController.text = ex['reference']?.toString() ?? '';
      _notesController.text = ex['notes']?.toString() ?? '';
      _paymentMethodName = ex['payment_method']?.toString();
    } else if (widget.lockedInvoice != null) {
      _applySelectedInvoice(widget.lockedInvoice!);
    }

    if (widget.options?['payment_methods'] is List) {
      _setMethodsFromRaw(widget.options!['payment_methods'] as List);
    }
    unawaited(_loadMethods(invoiceId: _selectedInvoice?.id));
  }

  void _onFieldEdited() {
    if (!mounted) return;
    setState(() {
      if (_amountController.text.isNotEmpty) _amountTouched = true;
      _fieldErrors.remove('amount');
      _generalError = null;
    });
  }

  void _setMethodsFromRaw(List<dynamic> raw) {
    final next = <Json>[];
    for (final m in raw) {
      if (m is! Map) continue;
      final id = m['id'] is int
          ? m['id'] as int
          : int.tryParse((m['id'] ?? m['value'] ?? '').toString());
      final name = (m['name'] ?? m['label'] ?? '').toString().trim();
      if (id != null && name.isNotEmpty) {
        next.add({
          'id': id,
          'value': id,
          'name': name,
          'label': name,
          'is_default': m['is_default'] == true,
        });
      }
    }
    _methods = next;
    _methodsLoaded = true;
    if (_paymentMethodId != null &&
        !next.any((m) => m['id'] == _paymentMethodId)) {
      _paymentMethodId = null;
      _paymentMethodName = null;
    }
    if (_paymentMethodId == null) {
      final defaultMethod = next
          .where((m) => m['is_default'] == true)
          .firstOrNull;
      if (defaultMethod != null) {
        _paymentMethodId = defaultMethod['id'] as int;
        _paymentMethodName = defaultMethod['name']?.toString();
      } else if (_paymentMethodName != null) {
        final match = next
            .where((m) => m['name'] == _paymentMethodName)
            .firstOrNull;
        if (match != null) {
          _paymentMethodId = match['id'] as int;
        }
      } else if (next.length == 1) {
        _paymentMethodId = next.first['id'] as int;
        _paymentMethodName = next.first['name']?.toString();
      }
    }
  }

  Future<void> _loadMethods({int? invoiceId}) async {
    setState(() => _loadingMethods = true);
    try {
      List<Json> items;
      if (widget.onLoadPaymentMethods != null) {
        items = await widget.onLoadPaymentMethods!(invoiceId);
      } else {
        try {
          final res =
              await widget.session.call(
                    'flutter/v1/payment-methods',
                    query: {'invoice_id': ?invoiceId},
                  )
                  as Json;
          final raw =
              (res['data'] as List?) ??
              (res['payment_methods'] as List?) ??
              const [];
          items = [
            for (final m in raw)
              if (m is Map) Map<String, dynamic>.from(m),
          ];
        } catch (_) {
          final res = await MobileParityClient(
            widget.session,
          ).paymentOptions(invoiceId: invoiceId);
          items = [
            for (final m in (res['payment_methods'] as List? ?? const []))
              if (m is Map) Map<String, dynamic>.from(m),
          ];
        }
      }
      if (!mounted) return;
      setState(() {
        _setMethodsFromRaw(items);
        _loadingMethods = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _methodsLoaded = true;
          _loadingMethods = false;
        });
      }
    }
  }

  void _applySelectedInvoice(LockedPaymentInvoice inv) {
    _selectedInvoice = inv;
    if (!_isEditing && inv.amountDue > 0) {
      final clean = inv.amountDue == inv.amountDue.truncateToDouble()
          ? inv.amountDue.toInt().toString()
          : inv.amountDue.toStringAsFixed(2);
      _amountController.text = clean;
    }
    if (inv.acceptedPaymentMethods.isNotEmpty) {
      _setMethodsFromRaw(inv.acceptedPaymentMethods);
    }
    _fieldErrors.remove('invoice_id');
    _fieldErrors.remove('amount');
  }

  Future<List<Json>> _loadPayableInvoices(String query) async {
    if (widget.onLoadPayableInvoices != null) {
      return widget.onLoadPayableInvoices!(query);
    }
    final res = await MobileParityClient(
      widget.session,
    ).listPayableInvoices(search: query);
    final raw = res['data'] as List? ?? const [];
    return [
      for (final row in raw)
        if (row is Map) Map<String, dynamic>.from(row),
    ];
  }

  Future<void> _pickInvoice() async {
    final picked = await pickRecord(
      context,
      title: tr('Select invoice'),
      resource: 'invoices',
      selected: _selectedInvoice?.id,
      allowClear: false,
      emptyMessage: tr('No invoices awaiting payment'),
      load: _loadPayableInvoices,
      itemBuilder: (ctx, row, selected, onTap) {
        final theme = Theme.of(ctx);
        final colors = theme.colorScheme;
        final isOverdue = row['is_overdue'] == true;
        final number = DocumentNumberFormatter.format(row);
        final customer = (row['customer_name'] ?? row['billing_name'] ?? '')
            .toString()
            .trim();
        final statusLabel = (row['status_label'] ?? row['status'] ?? '')
            .toString()
            .trim();
        final dueFormatted = MoneyFormatter.format(
          row['amount_due'],
          currency: row['currency']?.toString(),
          formatted: row['formatted_amount_due']?.toString(),
          symbol: row['currency_symbol']?.toString(),
        );
        final dueDateRaw = row['due_date']?.toString().trim() ?? '';
        final dueDateLabel = dueDateRaw.isEmpty
            ? null
            : formatRecordDate(dueDateRaw, false, null);
        final pillColor = switch (row['status']?.toString().toLowerCase()) {
          'partially_paid' => zoomAmber,
          'draft' => colors.onSurfaceVariant,
          _ => isOverdue ? zoomCoral : zoomViolet,
        };
        return ListTile(
          selected: selected,
          onTap: onTap,
          title: Row(
            children: [
              Expanded(
                child: Text(
                  number,
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
              if (statusLabel.isNotEmpty) Pill(statusLabel, color: pillColor),
            ],
          ),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 2,
            children: [
              if (customer.isNotEmpty) Text(customer),
              Row(
                children: [
                  Text(
                    tr('Due {0}', [dueFormatted]),
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  if (dueDateLabel != null) ...[
                    const Text(' · '),
                    Text(
                      tr('Due {0}', [dueDateLabel]),
                      style: TextStyle(
                        color: isOverdue ? zoomCoral : colors.onSurfaceVariant,
                        fontWeight: isOverdue ? FontWeight.w700 : null,
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
          trailing: selected
              ? Icon(Icons.check, semanticLabel: tr('Selected'))
              : null,
        );
      },
    );
    if (picked == null || picked.isEmpty || !mounted) return;
    final selectedInv = LockedPaymentInvoice.fromJson(picked);
    setState(() {
      _applySelectedInvoice(selectedInv);
    });
    unawaited(_loadMethods(invoiceId: selectedInv.id));
  }

  Future<void> _pickPaymentMethod() async {
    final picked = await pickRecord(
      context,
      title: tr('Payment method'),
      selected: _paymentMethodId,
      allowClear: false,
      emptyMessage: tr(
        'No payment methods available · Add on web in Billing Settings.',
      ),
      load: (q) async {
        final needle = q.trim().toLowerCase();
        if (needle.isEmpty) return _methods;
        return _methods
            .where((m) => m['name'].toString().toLowerCase().contains(needle))
            .toList();
      },
    );
    if (picked == null || picked.isEmpty || !mounted) return;
    final id = picked['id'] is int
        ? picked['id'] as int
        : int.tryParse(optionValue(picked)?.toString() ?? '');
    if (id == null) return;
    setState(() {
      _paymentMethodId = id;
      _paymentMethodName = (picked['name'] ?? picked['label'])?.toString();
      _fieldErrors.remove('payment_method_id');
      _fieldErrors.remove('payment_method');
    });
  }

  double? get _parsedAmount =>
      double.tryParse(_amountController.text.replaceAll(',', '').trim());

  String? _localAmountValidation() {
    final raw = _amountController.text.trim();
    if (raw.isEmpty) return _amountTouched ? 'Enter a payment amount.' : null;
    final amount = _parsedAmount;
    if (amount == null || amount <= 0) {
      return tr('Amount must be greater than zero.');
    }
    final maxDue = _maxDue;
    if (!_isEditing &&
        maxDue != null &&
        maxDue > 0 &&
        amount > maxDue + 0.0001) {
      final maxStr = MoneyFormatter.format(
        maxDue,
        currency: _currency,
        formatted: _selectedInvoice?.formattedAmountDue,
        symbol: _currencySymbol,
      );
      return tr('Amount cannot exceed balance due ({0}).', [maxStr]);
    }
    return null;
  }

  bool get _canSubmit {
    if (_saving) return false;
    if (!_isEditing && _selectedInvoice == null) return false;
    final amount = _parsedAmount;
    if (amount == null || amount <= 0) return false;
    final maxDue = _maxDue;
    if (!_isEditing &&
        maxDue != null &&
        maxDue > 0 &&
        amount > maxDue + 0.0001) {
      return false;
    }
    if (_methods.isNotEmpty && _paymentMethodId == null) return false;
    return true;
  }

  String _newUuid() {
    final random = Random.secure();
    final bytes = List.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 15) | 64;
    bytes[8] = (bytes[8] & 63) | 128;
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }

  Future<void> _submit() async {
    _amountTouched = true;
    final nextErrors = <String, String>{};
    if (!_isEditing && _selectedInvoice == null) {
      nextErrors['invoice_id'] = 'Select an invoice.';
    }
    final amtErr =
        _localAmountValidation() ??
        (_amountController.text.trim().isEmpty
            ? 'Enter a payment amount.'
            : null);
    if (amtErr != null) nextErrors['amount'] = amtErr;
    if (_methods.isNotEmpty && _paymentMethodId == null) {
      nextErrors['payment_method_id'] = 'Select a payment method.';
    }
    if (nextErrors.isNotEmpty) {
      setState(() => _fieldErrors = nextErrors);
      return;
    }

    final amount = _parsedAmount!;
    final payload = <String, dynamic>{
      if (!_isEditing) 'invoice_id': _selectedInvoice!.id,
      'amount': amount,
      'payment_date': _date,
      'payment_method_id': ?_paymentMethodId,
      'reference': _refController.text.trim(),
      'notes': _notesController.text.trim(),
      if (!_isEditing) 'send_receipt': _sendReceipt,
    };

    final sig = jsonEncode(payload);
    final key = (_pendingPayloadSignature == sig && _pendingKey != null)
        ? _pendingKey!
        : _newUuid();
    _pendingPayloadSignature = sig;
    _pendingKey = key;

    setState(() {
      _saving = true;
      _generalError = null;
      _fieldErrors = {};
    });

    try {
      final Json response;
      if (_isEditing) {
        response = await MobileParityClient(
          widget.session,
        ).updatePayment(widget.existing!['id'] as int, payload);
      } else if (widget.onSubmitCreate != null) {
        response = await widget.onSubmitCreate!(payload, key);
      } else {
        response = await MobileParityClient(
          widget.session,
        ).createPayment(payload, idempotencyKey: key);
      }
      _pendingKey = null;
      _pendingPayloadSignature = null;
      BillingRefreshBus.instance.notifyPaymentRecorded();
      if (!mounted) return;
      final payId = response['id'] is int
          ? response['id'] as int
          : int.tryParse(
                  (response['id'] ?? response['payment_id'] ?? '').toString(),
                ) ??
                0;
      final invId = response['invoice_id'] is int
          ? response['invoice_id'] as int
          : _selectedInvoice?.id ?? 0;
      final formattedAmt =
          response['formatted_amount']?.toString() ??
          MoneyFormatter.format(
            amount,
            currency: _currency,
            symbol: _currencySymbol,
          );
      final perms = response['permissions'] as Map?;
      final canReceipt = perms?['view_receipt'] == true || !_isEditing;
      Navigator.of(context).pop(
        RecordPaymentResult(
          paymentId: payId,
          invoiceId: invId,
          formattedAmount: formattedAmt,
          canViewReceipt: canReceipt,
          payload: response,
        ),
      );
    } on DioException catch (e) {
      if (!mounted) return;
      final body = e.response?.data;
      final extracted = <String, String>{};
      if (body is Map && body['errors'] is Map) {
        for (final entry in (body['errors'] as Map).entries) {
          final k = entry.key.toString();
          final v = entry.value;
          final msg = v is List && v.isNotEmpty
              ? v.first.toString()
              : v?.toString() ?? '';
          if (msg.isNotEmpty) {
            extracted[k == 'payment_method' ? 'payment_method_id' : k] = msg;
          }
        }
      }
      setState(() {
        _fieldErrors = extracted;
        _generalError = extracted.isEmpty ? errorText(e) : null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _generalError = errorText(e));
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  @override
  void dispose() {
    _amountController.dispose();
    _refController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final due = _maxDue;
    final formattedDue = due != null && due > 0
        ? MoneyFormatter.format(
            due,
            currency: _currency,
            formatted: _selectedInvoice?.formattedAmountDue,
            symbol: _currencySymbol,
          )
        : null;

    return AppSheetFrame(
      title: _isEditing ? tr('Edit Payment') : tr('Record Payment'),
      icon: Icons.payments_outlined,
      footer: GradientButton(
        _isEditing ? tr('Save changes') : tr('Record payment'),
        _canSubmit ? () => unawaited(_submit()) : null,
        busy: _saving,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          if (_generalError != null)
            Text(_generalError!, style: TextStyle(color: colors.error)),
          if (_isInvoiceLocked && _selectedInvoice != null)
            Surface(
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 2,
                      children: [
                        Text(
                          _selectedInvoice!.formattedNumber,
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                        if ((_selectedInvoice!.customerName ?? '').isNotEmpty)
                          Text(
                            _selectedInvoice!.customerName!,
                            style: theme.textTheme.bodySmall,
                          ),
                      ],
                    ),
                  ),
                  if (formattedDue != null)
                    Pill(tr('Due {0}', [formattedDue]), color: zoomViolet),
                ],
              ),
            )
          else
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 4,
              children: [
                InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: _saving ? null : _pickInvoice,
                  child: InputDecorator(
                    decoration: InputDecoration(
                      labelText: tr('Invoice *'),
                      errorText: _fieldErrors['invoice_id'],
                      suffixIcon: const Icon(Icons.chevron_right),
                    ),
                    child: _selectedInvoice == null
                        ? Text(
                            tr('Tap to select invoice'),
                            style: TextStyle(color: colors.onSurfaceVariant),
                          )
                        : Text(
                            [
                              _selectedInvoice!.formattedNumber,
                              if ((_selectedInvoice!.customerName ?? '')
                                  .isNotEmpty)
                                _selectedInvoice!.customerName!,
                              if (formattedDue != null)
                                tr('Due {0}', [formattedDue]),
                            ].join(' · '),
                          ),
                  ),
                ),
              ],
            ),
          TextField(
            controller: _amountController,
            textInputAction: TextInputAction.next,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: tr('Amount *'),
              prefixText: '$_currencySymbol ',
              helperText: formattedDue != null
                  ? tr('Max {0}', [formattedDue])
                  : null,
              errorText: _fieldErrors['amount'] ?? _localAmountValidation(),
              suffixIcon: (due != null && due > 0 && !_isEditing)
                  ? TextButton(
                      onPressed: _saving
                          ? null
                          : () => _amountController.text =
                                due == due.truncateToDouble()
                                ? due.toInt().toString()
                                : due.toStringAsFixed(2),
                      child: Text(tr('Full amount')),
                    )
                  : null,
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 4,
            children: [
              InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: _saving || _loadingMethods || _methods.isEmpty
                    ? null
                    : _pickPaymentMethod,
                child: InputDecorator(
                  decoration: InputDecoration(
                    labelText: tr('Payment method{0}', [
                      _methods.isNotEmpty ? ' *' : '',
                    ]),
                    errorText: _fieldErrors['payment_method_id'],
                    suffixIcon: _loadingMethods
                        ? const Padding(
                            padding: EdgeInsets.all(12),
                            child: SizedBox.square(
                              dimension: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          )
                        : const Icon(Icons.chevron_right),
                  ),
                  child: Text(
                    _paymentMethodName ??
                        (_loadingMethods
                            ? tr('Loading payment methods…')
                            : _methodsLoaded && _methods.isEmpty
                            ? tr('No active methods configured')
                            : tr('Select payment method')),
                    style: _paymentMethodName == null
                        ? TextStyle(color: colors.onSurfaceVariant)
                        : null,
                  ),
                ),
              ),
              if (_methodsLoaded && _methods.isEmpty)
                Text(
                  tr(
                    'No active payment methods configured. Add one on web in Billing Settings > Payment Methods.',
                  ),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
            ],
          ),
          InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: _saving
                ? null
                : () async {
                    final picked = await pickRecordDate(
                      context,
                      title: tr('Payment date'),
                      time: false,
                      value: _date,
                    );
                    if (picked != null && picked.isNotEmpty && mounted) {
                      setState(() {
                        _date = picked;
                        _fieldErrors.remove('payment_date');
                      });
                    }
                  },
            child: InputDecorator(
              decoration: InputDecoration(
                labelText: tr('Payment date'),
                errorText: _fieldErrors['payment_date'],
                suffixIcon: const Icon(Icons.calendar_today_outlined),
              ),
              child: Text(formatRecordDate(_date, false, null)),
            ),
          ),
          TextField(
            controller: _refController,
            textInputAction: TextInputAction.next,
            decoration: InputDecoration(
              labelText: tr('Reference'),
              errorText: _fieldErrors['reference'],
            ),
          ),
          TextField(
            controller: _notesController,
            maxLines: 2,
            textInputAction: TextInputAction.done,
            decoration: InputDecoration(
              labelText: tr('Notes'),
              errorText: _fieldErrors['notes'],
            ),
          ),
          if (!_isEditing)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(tr('Email receipt to customer')),
              value: _sendReceipt,
              onChanged: _saving
                  ? null
                  : (v) => setState(() => _sendReceipt = v),
            ),
        ],
      ),
    );
  }
}
