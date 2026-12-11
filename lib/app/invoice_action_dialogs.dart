part of 'invoice_actions.dart';

class _SendInvoiceDialog extends StatefulWidget {
  const _SendInvoiceDialog({
    required this.label,
    required this.config,
    required this.invoice,
    required this.submit,
  });

  final String label;
  final Json config;
  final bool invoice;
  final Future<void> Function(Json) submit;

  @override
  State<_SendInvoiceDialog> createState() => _SendInvoiceDialogState();
}

class _SendInvoiceDialogState extends State<_SendInvoiceDialog> {
  late final recipients = _rows(widget.config['recipients']);
  late final selected = {for (final row in recipients) row['email'].toString()};
  final attachments = <Object>{};
  late bool attachPdf = widget.config['attach_pdf'] != false;
  late bool attachEInvoice = widget.config['e_invoice']?['default'] == true;
  late Object? language = widget.config['locale'];
  bool submitting = false;
  String? failure;

  Future<void> submit() async {
    setState(() {
      submitting = true;
      failure = null;
    });
    try {
      await widget.submit({
        'recipients': selected.toList(),
        if (widget.invoice) ...{
          'attach_pdf': attachPdf,
          'attach_e_invoice': attachEInvoice,
          'attachment_ids': attachments.toList(),
          if (language != null) 'locale': language,
        },
      });
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) setState(() => failure = errorText(error));
    } finally {
      if (mounted) setState(() => submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final languages = _rows(widget.config['locales']);
    final electronic = widget.config['e_invoice'] as Map?;
    final blocked = (electronic?['blocked'] as List?) ?? const [];
    return AlertDialog(
      scrollable: true,
      title: Text(widget.label),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final row in recipients)
            CheckboxListTile(
              title: Text((row['label'] ?? row['email']).toString()),
              subtitle: Text(row['email'].toString()),
              value: selected.contains(row['email']),
              onChanged: submitting
                  ? null
                  : (checked) => setState(() {
                      final email = row['email'].toString();
                      if (checked == true) {
                        selected.add(email);
                      } else {
                        selected.remove(email);
                      }
                    }),
            ),
          if (widget.invoice) ...[
            if (languages.length > 1)
              ListTile(
                title: Text(tr('Language')),
                subtitle: Text(
                  optionLabel(
                    languages
                            .where((row) => optionValue(row) == language)
                            .firstOrNull ??
                        language,
                  ),
                ),
                trailing: const Icon(Icons.expand_more),
                onTap: submitting
                    ? null
                    : () async {
                        final chosen = await pickRecord(
                          context,
                          title: tr('Email language'),
                          allowClear: false,
                          selected: language,
                          load: (term) async => languages
                              .where((row) => matchesOption(row, term))
                              .toList(),
                        );
                        if (chosen != null && mounted) {
                          setState(() => language = optionValue(chosen));
                        }
                      },
              ),
            SwitchListTile(
              title: Text(tr('Attach PDF')),
              value: attachPdf,
              onChanged: submitting
                  ? null
                  : (value) => setState(() => attachPdf = value),
            ),
            if (electronic != null)
              SwitchListTile(
                title: Text(tr('Attach e-invoice')),
                subtitle: blocked.isEmpty ? null : Text(blocked.join(' ')),
                value: attachEInvoice,
                onChanged: submitting || blocked.isNotEmpty
                    ? null
                    : (value) => setState(() => attachEInvoice = value),
              ),
            for (final row in _rows(widget.config['attachments']))
              if (row['id'] case final Object id)
                CheckboxListTile(
                  title: Text(row['name'].toString()),
                  value: attachments.contains(id),
                  onChanged: submitting
                      ? null
                      : (checked) => setState(() {
                          if (checked == true) {
                            attachments.add(id);
                          } else {
                            attachments.remove(id);
                          }
                        }),
                ),
          ],
          if (failure case final String message) _ActionError(message),
        ],
      ),
      actions: [
        TextButton(
          onPressed: submitting ? null : () => Navigator.pop(context),
          child: Text(tr('Cancel')),
        ),
        FilledButton(
          onPressed: submitting || selected.isEmpty ? null : submit,
          child: Text(submitting ? tr('Sending…') : widget.label),
        ),
      ],
    );
  }
}

class _PaymentDialog extends StatefulWidget {
  const _PaymentDialog({
    required this.label,
    required this.facts,
    required this.existing,
    required this.refund,
    required this.zone,
    required this.submit,
  });

  final String label;
  final Json facts;
  final Json? existing;
  final bool refund;
  final String? zone;
  final Future<void> Function(Json) submit;

  @override
  State<_PaymentDialog> createState() => _PaymentDialogState();
}

class _PaymentDialogState extends State<_PaymentDialog> {
  final form = GlobalKey<FormState>();
  late final amount = TextEditingController(
    text:
        (widget.refund
                ? (widget.existing?['remaining_refund'])
                : widget.existing?['amount'] ?? widget.facts['amount_due'])
            ?.toString(),
  );
  late final reference = TextEditingController(
    text: widget.existing?['reference']?.toString(),
  );
  late final notes = TextEditingController(
    text: widget.existing?['notes']?.toString(),
  );
  late String date =
      (widget.refund
              ? widget.facts['today']
              : widget.existing?['date'] ?? widget.facts['today'])
          ?.toString() ??
      '';
  late final methods = {
    ...?((widget.facts['payment_methods'] as List?)?.whereType<String>()),
    if (widget.existing?['method'] case final String method) method,
  };
  late String? method =
      widget.existing?['method']?.toString() ??
      (methods.length == 1 ? methods.single : null);
  late bool receipt = widget.facts['receipt_enabled'] == true;
  bool busy = false;
  String? failure;
  Json errors = {};

  num get limit {
    num amountOf(Object? input) => num.tryParse(input?.toString() ?? '') ?? 0;
    if (widget.refund) return amountOf(widget.existing?['remaining_refund']);
    return amountOf(widget.facts['amount_due']) +
        amountOf(widget.existing?['amount']);
  }

  @override
  void dispose() {
    amount.dispose();
    reference.dispose();
    notes.dispose();
    super.dispose();
  }

  String? issue(String key) {
    final value = errors[key];
    return value is List ? value.join(' ') : value?.toString();
  }

  double? parsedAmount(String? input) {
    final raw = input?.trim().replaceAll(',', '.') ?? '';
    return double.tryParse(raw);
  }

  Future<void> submit() async {
    if (form.currentState?.validate() != true) return;
    setState(() {
      busy = true;
      failure = null;
      errors = {};
    });
    try {
      await widget.submit({
        'amount': amount.text.trim().replaceAll(',', '.'),
        if (widget.refund)
          'refund_date': date
        else ...{
          'payment_date': date,
          'payment_method': method,
          'reference': reference.text.trim(),
          'notes': notes.text.trim(),
          if (widget.existing == null) 'send_receipt': receipt,
        },
      });
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        failure = errorText(error);
        final response = error is DioException ? error.response?.data : null;
        if (response is Map && response['errors'] is Map) {
          errors = Json.from(response['errors'] as Map);
        }
      });
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final currency = widget.facts['currency']?.toString() ?? '';
    final formattedLimit = currency.isEmpty
        ? NumberFormat.decimalPattern().format(limit)
        : NumberFormat.simpleCurrency(
            name: currency,
            locale: currency == 'INR' ? 'en_IN' : null,
          ).format(limit);
    final dateLabel = widget.refund ? 'Refund date' : 'Payment date';
    return AlertDialog(
      title: Text(widget.label),
      scrollable: true,
      content: Form(
        key: form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 12,
          children: [
            TextFormField(
              controller: amount,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              enabled:
                  !busy &&
                  (widget.refund ||
                      widget.existing?['amount_editable'] != false),
              decoration: InputDecoration(
                labelText: tr('Amount'),
                prefixText: currency.isEmpty
                    ? null
                    : '${currency.toUpperCase() == 'INR' ? '₹' : currency} ',
                helperText: tr('Maximum {0}', [formattedLimit]),
                errorText: issue('amount'),
              ),
              validator: (text) {
                final value = parsedAmount(text);
                if (value == null || !value.isFinite || value <= 0) {
                  return tr('Enter an amount greater than zero.');
                }
                return value > limit ? 'Maximum is $formattedLimit.' : null;
              },
            ),
            FormField<String>(
              initialValue: date,
              validator: (_) => date.isEmpty ? 'Choose a date.' : null,
              builder: (field) => ListTile(
                title: Text(dateLabel),
                subtitle: Text(
                  field.errorText ??
                      (date.isEmpty
                          ? tr('Choose a date')
                          : formatRecordDate(date, false, widget.zone)),
                ),
                trailing: const Icon(Icons.calendar_month_outlined),
                onTap: busy
                    ? null
                    : () async {
                        final selected = await pickRecordDate(
                          context,
                          title: dateLabel,
                          time: false,
                          value: date,
                          zone: widget.zone,
                        );
                        if (selected != null && mounted && field.mounted) {
                          field.didChange(selected);
                          setState(() => date = selected);
                        }
                      },
              ),
            ),
            if (issue(widget.refund ? 'refund_date' : 'payment_date')
                case final String message)
              _ActionError(message),
            if (!widget.refund) ...[
              FormField<String>(
                initialValue: method,
                validator: (_) =>
                    method == null ? 'Choose a payment method.' : null,
                builder: (field) => ListTile(
                  title: Text(tr('Payment method')),
                  subtitle: Text(
                    field.errorText ?? method ?? tr('Choose a method'),
                  ),
                  trailing: const Icon(Icons.expand_more),
                  onTap: busy || widget.existing?['method_editable'] == false
                      ? null
                      : () async {
                          final selected = await pickRecord(
                            context,
                            title: tr('Payment method'),
                            selected: method,
                            allowClear: false,
                            load: (term) async => [
                              for (final name in methods)
                                if (name.toLowerCase().contains(
                                  term.toLowerCase(),
                                ))
                                  {'value': name, 'label': name},
                            ],
                          );
                          if (selected != null && mounted && field.mounted) {
                            final value = optionValue(selected).toString();
                            field.didChange(value);
                            setState(() => method = value);
                          }
                        },
                ),
              ),
              if (issue('payment_method') case final String message)
                _ActionError(message),
              TextFormField(
                controller: reference,
                enabled: !busy,
                decoration: InputDecoration(
                  labelText: tr('Reference'),
                  errorText: issue('reference'),
                ),
              ),
              TextFormField(
                controller: notes,
                enabled: !busy,
                maxLines: 2,
                decoration: InputDecoration(
                  labelText: tr('Notes'),
                  errorText: issue('notes'),
                ),
              ),
              if (widget.existing == null &&
                  widget.facts['receipt_enabled'] == true)
                SwitchListTile(
                  title: Text(tr('Email payment receipt')),
                  value: receipt,
                  onChanged: busy
                      ? null
                      : (value) => setState(() => receipt = value),
                ),
            ],
            if (failure case final String message) _ActionError(message),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: busy ? null : () => Navigator.pop(context),
          child: Text(tr('Cancel')),
        ),
        FilledButton(
          onPressed: busy ? null : submit,
          child: Text(busy ? tr('Saving…') : widget.label),
        ),
      ],
    );
  }
}

class _NoteDialog extends StatefulWidget {
  const _NoteDialog({this.row});

  final Json? row;

  @override
  State<_NoteDialog> createState() => _NoteDialogState();
}

class _NoteDialogState extends State<_NoteDialog> {
  late final body = TextEditingController(
    text: widget.row?['body']?.toString(),
  );
  late bool private = widget.row?['private'] == true;

  @override
  void dispose() {
    body.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: Text(widget.row == null ? tr('Add note') : tr('Edit note')),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          controller: body,
          onChanged: (_) => setState(() {}),
          maxLength: 10000,
          minLines: 3,
          maxLines: 5,
          decoration: InputDecoration(labelText: tr('Note')),
        ),
        if (widget.row == null || widget.row?['private'] == true)
          SwitchListTile(
            title: Text(tr('Private note')),
            value: private,
            onChanged: (value) => setState(() => private = value),
          ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(tr('Cancel')),
      ),
      FilledButton(
        onPressed: body.text.trim().isEmpty
            ? null
            : () => Navigator.pop(context, {
                'body': body.text.trim(),
                'private': private,
              }),
        child: Text(tr('Save note')),
      ),
    ],
  );
}

class _ActionError extends StatelessWidget {
  const _ActionError(this.message);

  final String message;

  @override
  Widget build(BuildContext context) => Text(
    message,
    style: TextStyle(color: Theme.of(context).colorScheme.error),
  );
}

class _CreditDialog extends StatefulWidget {
  const _CreditDialog({
    required this.title,
    required this.maximum,
    required this.currency,
    required this.submit,
  });

  final String title, currency;
  final num maximum;
  final Future<void> Function(String) submit;

  @override
  State<_CreditDialog> createState() => _CreditDialogState();
}

class _CreditDialogState extends State<_CreditDialog> {
  late final amount = TextEditingController(text: widget.maximum.toString());
  bool busy = false;
  String? error;

  @override
  void dispose() {
    amount.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    final text = amount.text.trim().replaceAll(',', '.');
    final value = double.tryParse(text);
    if (value == null ||
        !value.isFinite ||
        value <= 0 ||
        value > widget.maximum) {
      setState(
        () => error = tr(
          'Enter an amount above zero up to the available credit.',
        ),
      );
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.submit(text);
      if (mounted) Navigator.pop(context, true);
    } catch (failure) {
      if (mounted) setState(() => error = errorText(failure));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: Text(tr('Apply {0}', [widget.title])),
    content: TextFormField(
      controller: amount,
      enabled: !busy,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: InputDecoration(
        labelText: tr('Amount to apply'),
        prefixText: widget.currency.isEmpty
            ? null
            : '${widget.currency.toUpperCase() == 'INR' ? '₹' : widget.currency} ',
        errorText: error,
      ),
    ),
    actions: [
      TextButton(
        onPressed: busy ? null : () => Navigator.pop(context),
        child: Text(tr('Cancel')),
      ),
      FilledButton(
        onPressed: busy ? null : submit,
        child: Text(busy ? tr('Applying…') : tr('Apply credit')),
      ),
    ],
  );
}
