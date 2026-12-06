import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';
import '../core/session.dart';
import '../shared/app_scaffold.dart';
import '../shared/formatters.dart';
import '../shared/record_action_registry.dart';
import '../shared/record_inputs.dart';
import '../shared/widgets.dart';

part 'invoice_action_dialogs.dart';

typedef InvoicePanels = ({
  Widget footer,
  Map<String, Widget> tabs,
  Map<String, Object?> overview,
  String? formattedNumber,
  String? formattedTotal,
  String? currency,
});

List<Json> _rows(Object? value) =>
    value is List ? value.whereType<Json>().toList() : [];

bool _allowed(Json? row, String action) => row?['actions']?[action] == true;

const _documents = MethodChannel('zoomcrm/documents');

class InvoiceActions extends StatefulWidget {
  const InvoiceActions({
    required this.session,
    required this.id,
    required this.edit,
    required this.reload,
    required this.builder,
    this.createTask,
    super.key,
  });

  final Session session;
  final String id;
  final VoidCallback edit, reload;
  final Widget Function(InvoicePanels) builder;
  final void Function(String type, VoidCallback refresh)? createTask;

  @override
  State<InvoiceActions> createState() => _InvoiceActionsState();
}

class _InvoiceActionsState extends State<InvoiceActions> {
  Json? details;
  Object? failure;
  bool loading = true, busy = false, formOpen = false;

  Session get session => widget.session;
  String get path => 'flutter/v1/invoices/${Uri.encodeComponent(widget.id)}';
  String get currency => details?['currency']?.toString() ?? '';
  String? get zone => session.bootstrap['timezone']?.toString();

  @override
  void initState() {
    super.initState();
    unawaited(load());
  }

  Future<void> load() async {
    if (mounted) setState(() => loading = true);
    try {
      final data = await session.call('$path/actions') as Json;
      if (!mounted) return;
      setState(() {
        details = data;
        failure = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        details = null;
        failure = error;
      });
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> run(
    Future<void> Function() action, {
    String? success,
    bool refresh = true,
  }) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await action();
      if (!mounted) return;
      if (success != null) toast(context, success);
      if (refresh) {
        session.invalidateReports();
        await load();
        if (mounted) widget.reload();
      }
    } catch (error) {
      if (mounted) toast(context, errorText(error));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<bool?> actionForm(WidgetBuilder builder) async {
    setState(() => formOpen = true);
    try {
      return await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: builder,
      );
    } finally {
      if (mounted) setState(() => formOpen = false);
    }
  }

  Future<bool> confirm(String title, {String? details}) async =>
      await showAppConfirmDialog(
        context,
        title: title,
        message: details ?? 'Please confirm this action.',
        confirmLabel: 'Confirm',
        destructive:
            title.toLowerCase().contains('delete') ||
            title.toLowerCase().contains('cancel'),
      ) ??
      false;

  Future<void> send({Json? payment}) => run(() async {
    final config = payment == null
        ? await session.call('$path/recipients') as Json
        : {'recipients': details?['receipt_recipients']};
    if (!mounted) return;
    if (_rows(config['recipients']).isEmpty) {
      toast(context, 'The customer has no billing email.');
      return;
    }
    final label = payment == null ? 'Send invoice' : 'Email payment receipt';
    final sent = await actionForm(
      (context) => _SendInvoiceDialog(
        label: label,
        config: config,
        invoice: payment == null,
        submit: (data) async {
          if (payment != null) {
            await session.call(
              '$path/payments/${payment['id']}/email-receipt',
              method: 'POST',
              data: data,
            );
          } else {
            await session.call('$path/send', method: 'POST', data: data);
          }
        },
      ),
    );
    if (sent == true && mounted) {
      toast(context, payment == null ? 'Invoice sent' : 'Payment receipt sent');
      session.invalidateReports();
      await load();
      if (mounted) widget.reload();
    }
  }, refresh: false);

  Future<void> payment({Json? existing, bool refund = false}) => run(() async {
    final label = refund
        ? 'Record refund'
        : existing != null
        ? 'Edit payment'
        : 'Record payment';
    final saved = await actionForm(
      (context) => _PaymentDialog(
        label: label,
        facts: details ?? {},
        existing: existing,
        refund: refund,
        zone: zone,
        submit: (data) async {
          if (existing != null) {
            final action = refund ? 'record-refund' : 'edit';
            await session.call(
              '$path/payments/${existing['id']}/$action',
              method: 'POST',
              data: data,
            );
          } else {
            await recordPayment(data);
          }
        },
      ),
    );
    if (saved == true && mounted) {
      toast(context, refund ? 'Refund recorded' : 'Payment saved');
      await load();
      if (mounted) widget.reload();
    }
  }, refresh: false);

  String newRequestId() {
    final random = Random.secure();
    final bytes = List.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 15) | 64;
    bytes[8] = (bytes[8] & 63) | 128;
    final hex = bytes.map((value) => value.toRadixString(16).padLeft(2, '0'));
    final id = hex.join();
    return '${id.substring(0, 8)}-${id.substring(8, 12)}-'
        '${id.substring(12, 16)}-${id.substring(16, 20)}-${id.substring(20)}';
  }

  String? pendingRequest, pendingPayload;

  Future<void> recordPayment(
    Json data, {
    String action = 'record-payment',
  }) async {
    final cacheKey = '$path/$action/submission';
    final payload = jsonEncode([action, data]);
    final cache = session.cache;
    final saved = await cache?.read(cacheKey);
    final previous = saved is Map && saved['payload'] == payload
        ? saved['id'] as String?
        : null;
    final request =
        previous ??
        (pendingPayload == payload ? pendingRequest : null) ??
        newRequestId();
    pendingPayload = payload;
    pendingRequest = request;
    await cache?.put(cacheKey, {'id': request, 'payload': payload});
    await session.call(
      '$path/$action',
      method: 'POST',
      options: Options(headers: {'Idempotency-Key': request}),
      data: data,
    );
    pendingPayload = null;
    pendingRequest = null;
    // A cache failure after payment confirmation must not look like a payment
    // failure. The server still recognises the cached key if it is retried.
    await cache?.put(cacheKey, null).catchError((Object _) {});
  }

  Future<void> document(
    String source,
    String name, {
    String mime = 'application/pdf',
    String? language,
    bool preview = false,
  }) => run(() async {
    final result = await session.call(
      source,
      query: language == null ? null : {'locale': language},
      options: Options(responseType: ResponseType.bytes),
    );
    if (!mounted) return;
    final opened = await _documents
        .invokeMethod<bool>(preview ? 'preview' : 'save', {
          'name': name,
          'mime': mime,
          'bytes': Uint8List.fromList((result as List).cast<int>()),
        });
    if (opened == true && mounted && !preview) toast(context, 'File saved');
  }, refresh: false);

  Future<void> pdfIn() async {
    final locale = await pickRecord(
      context,
      title: 'PDF language',
      selected: details?['staff_locale'],
      allowClear: false,
      load: (term) async => _rows(
        details?['locales'],
      ).where((row) => matchesOption(row, term)).toList(),
    );
    if (locale != null && mounted) {
      await document(
        '$path/pdf',
        'invoice-${widget.id}.pdf',
        language: optionValue(locale).toString(),
      );
    }
  }

  Future<void> applyCredit() async {
    final credit = await pickRecord(
      context,
      title: 'Apply credit note',
      allowClear: false,
      load: (term) async => _rows(
        details?['credit_notes'],
      ).where((row) => matchesOption(row, term)).toList(),
    );
    if (!mounted || credit == null) return;
    await run(() async {
      final applied = await actionForm(
        (_) => _CreditDialog(
          title: optionLabel(credit),
          maximum: num.tryParse(credit['amount'].toString()) ?? 0,
          currency: currency,
          submit: (amount) => recordPayment({
            'credit_note_id': optionValue(credit),
            'amount': amount,
          }, action: 'actions/apply-credit'),
        ),
      );
      if (applied == true && mounted) {
        toast(context, 'Credit applied');
        await load();
        if (mounted) widget.reload();
      }
    }, refresh: false);
  }

  Future<void> execute(String action, String label, {Json? data}) async {
    final warning = switch (action) {
      'delete' => 'Delete this invoice?',
      'cancel' => 'Cancel this invoice?',
      'copy-to-credit' => 'Copy this invoice to a draft credit note?',
      'send-overdue-notice' => 'Send an overdue notice to the customer?',
      _ => null,
    };
    if (warning != null && (!await confirm(warning) || !mounted)) return;
    await run(() async {
      final result = await session.call(
        '$path/actions/$action',
        method: 'POST',
        data: data,
      );
      if (!mounted) return;
      if ((action == 'copy' || action == 'copy-to-credit') && result is Map) {
        final id = Uri.encodeComponent(result['id'].toString());
        final resource = action == 'copy' ? 'invoices' : 'credit_notes';
        context.push('/resources/$resource/$id');
      } else if (action == 'delete') {
        context.go('/invoices');
      }
      toast(context, label);
    }, refresh: !const {'delete', 'copy', 'copy-to-credit'}.contains(action));
  }

  Future<void> publicLink({bool copy = false}) => run(() async {
    final fresh = await session.call('$path/actions') as Json;
    final url = Uri.tryParse(fresh['public_url']?.toString() ?? '');
    if (url == null ||
        url.scheme != 'https' ||
        url.origin != Uri.parse(session.server).origin) {
      throw const FormatException('This invoice has no public link.');
    }
    if (copy) {
      await Clipboard.setData(ClipboardData(text: url.toString()));
      if (mounted) toast(context, 'Public invoice link copied');
    } else if (!await launchUrl(url, mode: LaunchMode.externalApplication)) {
      throw const FormatException('Couldn’t open the public invoice.');
    }
  }, refresh: false);

  Widget gaps(List<Widget> children) => ListView(
    padding: const EdgeInsets.fromLTRB(0, 8, 0, 12),
    children: children,
  );

  Widget payments() => gaps([
    if (_rows(details?['payments']).isEmpty)
      const ListTile(title: Text('No payments recorded')),
    for (final row in _rows(details?['payments']))
      ListTile(
        leading: const Icon(Icons.payments_outlined),
        title: Text(
          '${MoneyFormatter.format(row['amount'], currency: currency, formatted: row['formatted_amount']?.toString())} · ${row['status'] ?? ''}',
        ),
        subtitle: Text(
          [
            if (row['date'] is String)
              formatRecordDate(row['date'] as String, false, zone),
            if (row['method_label'] != null) row['method_label'],
            if (row['reference'] != null) row['reference'],
          ].join(' · '),
        ),
        onTap: busy ? null : () => paymentDetails(row),
        trailing: const Icon(Icons.chevron_right),
      ),
    if (details?['amount_paid'] != null)
      ListTile(
        title: const Text('Paid'),
        trailing: Text(
          MoneyFormatter.format(
            details!['amount_paid'],
            currency: currency,
            formatted: details!['formatted_amount_paid']?.toString(),
          ),
        ),
      ),
    if (details?['balance'] != null || details?['amount_due'] != null)
      ListTile(
        title: const Text('Amount due'),
        trailing: Text(
          MoneyFormatter.format(
            details!['amount_due'] ?? details!['balance'],
            currency: currency,
            formatted: details!['formatted_amount_due']?.toString(),
          ),
        ),
      ),
  ]);

  Future<void> paymentDetails(Json row) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      useRootNavigator: true,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => SafeArea(
        top: false,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                title: Text(
                  'Payment · ${MoneyFormatter.format(row['amount'], currency: currency, formatted: row['formatted_amount']?.toString())}',
                ),
                subtitle: Text(row['status']?.toString() ?? ''),
              ),
              for (final (label, field) in [
                ('Reference', 'reference'),
                ('Transaction ID', 'transaction_id'),
                ('Processing fee', 'fee'),
                ('Notes', 'notes'),
              ])
                if (row[field] case final Object value)
                  ListTile(
                    title: Text(label),
                    subtitle: Text(
                      field == 'fee'
                          ? MoneyFormatter.format(value, currency: currency)
                          : value.toString(),
                    ),
                  ),
              for (final refund in _rows(row['refunds']))
                ListTile(
                  title: Text(
                    'Refund · ${MoneyFormatter.format(refund['amount'], currency: currency, formatted: refund['formatted_amount']?.toString())}',
                  ),
                  subtitle: Text(refund['status']?.toString() ?? ''),
                ),
              for (final (key, label) in [
                ('edit', 'Edit payment'),
                ('email-receipt', 'Email receipt'),
                ('preview', 'View receipt PDF'),
                ('pdf', 'Download receipt PDF'),
                ('refund', 'Refund through gateway'),
                ('record-refund', 'Record external refund'),
                ('delete', 'Delete payment'),
              ])
                if (_allowed(row, key == 'preview' ? 'pdf' : key))
                  ListTile(
                    title: Text(label),
                    onTap: () => Navigator.pop(context, key),
                  ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || action == null) return;
    final paymentPath = '$path/payments/${row['id']}';
    switch (action) {
      case 'edit':
        await payment(existing: row);
      case 'record-refund':
        await payment(existing: row, refund: true);
      case 'email-receipt':
        await send(payment: row);
      case 'preview':
      case 'pdf':
        await document(
          '$paymentPath/receipt',
          'payment-${row['id']}.pdf',
          preview: action == 'preview',
        );
      case 'refund':
      case 'delete':
        if (!await confirm(
              action == 'refund'
                  ? 'Refund this payment through the gateway?'
                  : 'Delete this payment?',
            ) ||
            !mounted) {
          return;
        }
        await run(
          () async {
            await session.call('$paymentPath/$action', method: 'POST');
          },
          success: action == 'refund'
              ? 'Refund request submitted'
              : 'Payment deleted',
        );
    }
  }

  Future<void> upload() => run(() async {
    final file = await _documents.invokeMapMethod<String, Object?>('pick');
    if (file == null) return;
    await session.call(
      '$path/attachments',
      method: 'POST',
      data: {
        'uploads[]': MultipartFile.fromBytes(
          file['bytes'] as Uint8List,
          filename: file['name'] as String,
        ),
      },
      options: Options(contentType: 'multipart/form-data'),
    );
    if (mounted) toast(context, 'File uploaded');
  });

  Widget files() => gaps([
    if (_allowed(details, 'upload-file'))
      ListTile(
        leading: const Icon(Icons.attach_file),
        title: const Text('Upload file'),
        onTap: busy ? null : upload,
      ),
    if (_rows(details?['files']).isEmpty)
      const ListTile(title: Text('No attachments')),
    for (final row in _rows(details?['files']))
      ListTile(
        title: Text(row['name'].toString()),
        subtitle: Text(
          row['visible'] == true ? 'Visible to customer' : 'Staff only',
        ),
        trailing: PopupMenuButton<String>(
          enabled: !busy,
          tooltip: 'Attachment options',
          onSelected: (value) => fileAction(row, value),
          itemBuilder: (_) => [
            if (row['download'] == true)
              const PopupMenuItem(value: 'download', child: Text('Download')),
            if (row['change-visibility'] == true)
              PopupMenuItem(
                value: 'visibility',
                child: Text(
                  row['visible'] == true
                      ? 'Hide from customer'
                      : 'Show to customer',
                ),
              ),
            if (row['delete'] == true)
              const PopupMenuItem(value: 'delete', child: Text('Delete')),
          ],
        ),
      ),
  ]);

  Future<void> fileAction(Json row, String action) async {
    if (action == 'download') {
      await document(
        'flutter/v1/files/${row['id']}',
        row['name'].toString(),
        mime: row['mime']?.toString() ?? 'application/octet-stream',
      );
      return;
    }
    if (action == 'delete' &&
        (!await confirm('Delete this attachment?') || !mounted)) {
      return;
    }
    await run(
      () async {
        await session.call(
          '$path/attachments/${row['id']}',
          method: action == 'delete' ? 'DELETE' : 'PATCH',
          data: action == 'delete' ? null : {'visible': row['visible'] != true},
        );
      },
      success: action == 'delete' ? 'File deleted' : 'File visibility updated',
    );
  }

  Widget notes() => gaps([
    if (_allowed(details, 'add-note'))
      ListTile(
        leading: const Icon(Icons.note_add_outlined),
        title: const Text('Add note'),
        onTap: busy ? null : () => editNote(),
      ),
    if (_rows(details?['notes']).isEmpty)
      const ListTile(title: Text('No notes')),
    for (final row in _rows(details?['notes']))
      ListTile(
        leading: row['pinned'] == true
            ? const Icon(Icons.push_pin_outlined)
            : null,
        title: Text(row['body'].toString()),
        subtitle: row['private'] == true ? const Text('Private note') : null,
        trailing: PopupMenuButton<String>(
          enabled: !busy,
          tooltip: 'Note options',
          onSelected: (value) => noteAction(row, value),
          itemBuilder: (_) => [
            if (row['edit'] == true)
              const PopupMenuItem(value: 'edit', child: Text('Edit')),
            if (row['pin'] == true)
              PopupMenuItem(
                value: 'pin',
                child: Text(row['pinned'] == true ? 'Unpin' : 'Pin'),
              ),
            if (row['delete'] == true)
              const PopupMenuItem(value: 'delete', child: Text('Delete')),
          ],
        ),
      ),
  ]);

  Future<void> editNote([Json? row]) async {
    final data = await showDialog<Json>(
      context: context,
      builder: (context) => _NoteDialog(row: row),
    );
    if (data == null || !mounted) return;
    await run(() async {
      await session.call(
        row == null ? '$path/notes' : '$path/notes/${row['id']}',
        method: row == null ? 'POST' : 'PATCH',
        data: data,
      );
    }, success: 'Note saved');
  }

  Future<void> noteAction(Json row, String action) async {
    if (action == 'edit') {
      await editNote(row);
      return;
    }
    if (action == 'delete' &&
        (!await confirm('Delete this note?') || !mounted)) {
      return;
    }
    await run(() async {
      await session.call(
        '$path/notes/${row['id']}',
        method: action == 'delete' ? 'DELETE' : 'PATCH',
        data: action == 'delete' ? null : {'pinned': row['pinned'] != true},
      );
    }, success: action == 'delete' ? 'Note deleted' : 'Note updated');
  }

  @override
  Widget build(BuildContext context) {
    final resolved = RecordActionRegistry.resolveInvoice(
      row: details ?? const {},
      details: details,
      onRecordPayment: () => unawaited(payment()),
      onSend: () => unawaited(send()),
      onEdit: widget.edit,
      onMarkAsSent: () =>
          unawaited(execute('mark-as-sent', 'Invoice marked as sent')),
      onSendOverdueNotice: () =>
          unawaited(execute('send-overdue-notice', 'Overdue notice sent')),
      onCancel: () => unawaited(execute('cancel', 'Invoice cancelled')),
      onCopy: () => unawaited(execute('copy', 'Invoice copied')),
      onCopyToCredit: () =>
          unawaited(execute('copy-to-credit', 'Draft credit note created')),
      onApplyCredit: () => unawaited(applyCredit()),
      onViewPdf: () => unawaited(
        document('$path/pdf', 'invoice-${widget.id}.pdf', preview: true),
      ),
      onDownloadPdf: () =>
          unawaited(document('$path/pdf', 'invoice-${widget.id}.pdf')),
      onPdfIn: () => unawaited(pdfIn()),
      onViewPublic: () => unawaited(publicLink()),
      onCopyPublic: () => unawaited(publicLink(copy: true)),
      onRefreshRate: () =>
          unawaited(execute('refresh-rate', 'Exchange rate updated')),
      onToggleReminders: () => unawaited(
        execute(
          'reminders',
          'Invoice reminders updated',
          data: {'enabled': details?['reminders'] != true},
        ),
      ),
      onDelete: () => unawaited(execute('delete', 'Invoice deleted')),
    );

    final primary = resolved.primaryFooter;
    final secondary = resolved.secondaryFooter;
    final overflow = resolved.overflowActions;

    final footer = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (loading || (busy && !formOpen)) const LinearProgressIndicator(),
        if (failure != null)
          TextButton.icon(
            onPressed: loading ? null : load,
            icon: const Icon(Icons.refresh),
            label: const Text('Retry loading invoice actions'),
          ),
        Row(
          spacing: 8,
          children: [
            if (primary != null)
              Expanded(
                child: FilledButton(
                  onPressed: busy ? null : primary.onTap,
                  child: Text(primary.label),
                ),
              ),
            if (secondary != null)
              Expanded(
                child: OutlinedButton(
                  onPressed: busy ? null : secondary.onTap,
                  child: Text(secondary.label),
                ),
              ),
            if (overflow.isNotEmpty)
              PopupMenuButton<int>(
                enabled: !busy,
                tooltip: 'Invoice actions',
                onSelected: (index) => overflow[index].onTap(),
                itemBuilder: (_) => [
                  for (final (index, item) in overflow.indexed)
                    PopupMenuItem(
                      value: index,
                      child: Row(
                        spacing: 10,
                        children: [
                          Icon(
                            item.icon,
                            size: 18,
                            color: item.destructive
                                ? Theme.of(context).colorScheme.error
                                : null,
                          ),
                          Text(
                            item.label,
                            style: item.destructive
                                ? TextStyle(
                                    color: Theme.of(context).colorScheme.error,
                                  )
                                : null,
                          ),
                        ],
                      ),
                    ),
                ],
              ),
          ],
        ),
      ],
    );
    return widget.builder((
      footer: footer,
      formattedNumber: details?['formatted_number']?.toString(),
      formattedTotal: details?['formatted_total']?.toString(),
      currency: details?['currency']?.toString(),
      tabs: {
        if (details != null) ...{
          'Payments': payments(),
          'Files': files(),
          'Notes': notes(),
          if (_rows(details?['sources']).isNotEmpty)
            'Related': gaps([
              for (final row in _rows(details?['sources']))
                ListTile(
                  title: Text(row['label'].toString()),
                  subtitle: Text(pretty(row['resource'].toString())),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => context.push(
                    '/resources/${Uri.encodeComponent(row['resource'].toString())}/${Uri.encodeComponent(row['id'].toString())}',
                  ),
                ),
            ]),
          if (details?['tasks'] is List || details?['task_link_type'] is String)
            'Tasks': gaps([
              if (details?['task_link_type'] case final String type)
                ListTile(
                  title: const Text('Add linked task'),
                  leading: const Icon(Icons.add_task),
                  onTap: busy
                      ? null
                      : () => widget.createTask?.call(type, () {
                          unawaited(load());
                        }),
                ),
              if (_rows(details?['tasks']).isEmpty)
                const ListTile(title: Text('No linked tasks')),
              for (final row in _rows(details?['tasks']))
                ListTile(
                  title: Text(row['title'].toString()),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => context.push(
                    '/resources/tasks/${Uri.encodeComponent(row['id'].toString())}',
                  ),
                ),
            ]),
        },
      },
      overview: {
        if (details?['payment_on_cancelled'] == true)
          'Payment notice': 'A payment was received on this cancelled invoice.',
        if (details?['allowed_payment_methods'] case final List methods)
          if (methods.isNotEmpty) 'Payment methods': methods.join(', '),
        if (details?['customer_notes'] case final String value)
          'Customer notes': value,
        if (details?['terms'] case final String value) 'Terms': value,
        if (details?['exchange_rate'] case final Object value)
          'Exchange rate': value,
        if (details?['last_viewed'] case final String value)
          'Last viewed': formatRecordDate(value, false, zone),
      },
    ));
  }
}
