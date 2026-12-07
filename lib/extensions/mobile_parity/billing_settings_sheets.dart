import 'package:flutter/material.dart';

import '../../core/session.dart';
import '../../shared/app_scaffold.dart';
import 'mobile_parity_client.dart';

/// Modal sheet to create, edit, or delete a global Tax rate.
Future<Json?> showBillingTaxEditorSheet(
  BuildContext context,
  Session session, {
  Json? existing,
}) async {
  final isEdit = existing != null && existing['id'] != null;
  final nameCtrl = TextEditingController(
    text: existing?['name']?.toString() ?? '',
  );
  final rateCtrl = TextEditingController(
    text: existing?['rate']?.toString() ?? '',
  );
  var type = existing?['type']?.toString() == 'fixed' ? 'fixed' : 'percentage';
  var role = existing?['role']?.toString() == 'withheld'
      ? 'withheld'
      : 'charged';
  var isCompound = existing?['is_compound'] == true;
  var isDefault = existing?['is_default'] == true;
  var busy = false;
  String? error;

  try {
    return await showAppSheet<Json>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final isWithheld = role == 'withheld';
          if (isWithheld) {
            type = 'percentage';
            isCompound = false;
          }
          return AppSheetFrame(
            title: isEdit ? 'Edit Tax' : 'Add Tax',
            subtitle:
                'Configure percentage, fixed, compound, or withheld taxes.',
            icon: Icons.receipt_long_outlined,
            footer: Row(
              spacing: 10,
              children: [
                if (isEdit)
                  OutlinedButton(
                    onPressed: busy
                        ? null
                        : () async {
                            final confirmed = await showAppConfirmDialog(
                              ctx,
                              title: 'Delete tax?',
                              message:
                                  'Delete "${nameCtrl.text.trim()}"? Taxes used in a tax group must be removed from that group first.',
                              confirmLabel: 'Delete',
                              destructive: true,
                            );
                            if (confirmed != true || !ctx.mounted) return;
                            setSheetState(() {
                              busy = true;
                              error = null;
                            });
                            try {
                              final taxId =
                                  int.tryParse(existing['id'].toString()) ?? 0;
                              final res = await MobileParityClient(
                                session,
                              ).deleteBillingTax(taxId);
                              if (ctx.mounted) Navigator.of(ctx).pop(res);
                            } catch (exception) {
                              if (ctx.mounted) {
                                setSheetState(() {
                                  busy = false;
                                  error = errorText(exception);
                                });
                              }
                            }
                          },
                    child: const Text('Delete'),
                  ),
                Expanded(
                  child: FilledButton(
                    onPressed: busy
                        ? null
                        : () async {
                            final name = nameCtrl.text.trim();
                            final rate = double.tryParse(rateCtrl.text.trim());
                            if (name.isEmpty) {
                              setSheetState(() => error = 'Enter a tax name.');
                              return;
                            }
                            if (rate == null ||
                                rate < 0 ||
                                (type == 'percentage' && rate > 100)) {
                              setSheetState(
                                () => error = type == 'percentage'
                                    ? 'Enter a rate between 0 and 100.'
                                    : 'Enter a valid non-negative rate.',
                              );
                              return;
                            }
                            setSheetState(() {
                              busy = true;
                              error = null;
                            });
                            try {
                              final payload = <String, dynamic>{
                                'name': name,
                                'rate': rate,
                                'type': type,
                                'role': role,
                                'is_compound': isCompound,
                                'is_default': isDefault,
                              };
                              final client = MobileParityClient(session);
                              final res = isEdit
                                  ? await client.updateBillingTax(
                                      int.tryParse(existing['id'].toString()) ??
                                          0,
                                      payload,
                                    )
                                  : await client.createBillingTax(payload);
                              if (ctx.mounted) Navigator.of(ctx).pop(res);
                            } catch (exception) {
                              if (ctx.mounted) {
                                setSheetState(() {
                                  busy = false;
                                  error = errorText(exception);
                                });
                              }
                            }
                          },
                    child: busy
                        ? const SizedBox.square(
                            dimension: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Text(isEdit ? 'Save changes' : 'Add tax'),
                  ),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: [
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Tax name',
                    hintText: 'e.g. VAT, Sales Tax, State Tax',
                  ),
                ),
                TextField(
                  controller: rateCtrl,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    labelText: type == 'percentage'
                        ? 'Rate (%)'
                        : 'Fixed amount',
                    hintText: 'e.g. 10',
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 6,
                  children: [
                    const Text(
                      'Tax calculation type',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    Wrap(
                      spacing: 8,
                      children: [
                        ChoiceChip(
                          label: const Text('Percentage (%)'),
                          selected: type == 'percentage',
                          onSelected: busy
                              ? null
                              : (_) => setSheetState(() => type = 'percentage'),
                        ),
                        ChoiceChip(
                          label: const Text('Fixed amount'),
                          selected: type == 'fixed',
                          onSelected: busy || isWithheld
                              ? null
                              : (_) => setSheetState(() => type = 'fixed'),
                        ),
                      ],
                    ),
                  ],
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 6,
                  children: [
                    const Text(
                      'Role',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    Wrap(
                      spacing: 8,
                      children: [
                        ChoiceChip(
                          label: const Text('Charged'),
                          selected: role == 'charged',
                          onSelected: busy
                              ? null
                              : (_) => setSheetState(() => role = 'charged'),
                        ),
                        ChoiceChip(
                          label: const Text('Withheld'),
                          selected: role == 'withheld',
                          onSelected: busy
                              ? null
                              : (_) => setSheetState(() {
                                  role = 'withheld';
                                  type = 'percentage';
                                  isCompound = false;
                                }),
                        ),
                      ],
                    ),
                  ],
                ),
                if (!isWithheld)
                  _SheetSwitchRow(
                    label: 'Compound tax',
                    subtitle: 'Calculated on subtotal plus non-compound taxes.',
                    value: isCompound,
                    enabled: !busy,
                    onChanged: (v) => setSheetState(() => isCompound = v),
                  ),
                _SheetSwitchRow(
                  label: 'Set as default tax',
                  subtitle: 'Replaces any current default tax or tax group.',
                  value: isDefault,
                  enabled: !busy,
                  onChanged: (v) => setSheetState(() => isDefault = v),
                ),
                if (error != null)
                  Text(
                    error!,
                    style: TextStyle(
                      color: Theme.of(ctx).colorScheme.error,
                      fontSize: 12,
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  } finally {
    nameCtrl.dispose();
    rateCtrl.dispose();
  }
}

/// Modal sheet to create, edit, or delete a composite Tax Group.
Future<Json?> showBillingTaxGroupEditorSheet(
  BuildContext context,
  Session session, {
  required List<Json> availableTaxes,
  Json? existing,
}) async {
  final isEdit = existing != null && existing['id'] != null;
  final nameCtrl = TextEditingController(
    text: existing?['name']?.toString() ?? '',
  );
  final selectedIds = <int>[
    for (final id in (existing?['tax_ids'] as List? ?? const []))
      if (int.tryParse(id.toString()) != null) int.parse(id.toString()),
  ];
  var isDefault = existing?['is_default'] == true;
  var busy = false;
  String? error;

  try {
    return await showAppSheet<Json>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => AppSheetFrame(
          title: isEdit ? 'Edit Tax Group' : 'Add Tax Group',
          subtitle: 'Combine 2 or more existing taxes in application order.',
          icon: Icons.layers_outlined,
          footer: Row(
            spacing: 10,
            children: [
              if (isEdit)
                OutlinedButton(
                  onPressed: busy
                      ? null
                      : () async {
                          final confirmed = await showAppConfirmDialog(
                            ctx,
                            title: 'Delete tax group?',
                            message:
                                'Delete "${nameCtrl.text.trim()}"? Existing documents keep their saved tax snapshots.',
                            confirmLabel: 'Delete',
                            destructive: true,
                          );
                          if (confirmed != true || !ctx.mounted) return;
                          setSheetState(() {
                            busy = true;
                            error = null;
                          });
                          try {
                            final id =
                                int.tryParse(existing['id'].toString()) ?? 0;
                            final res = await MobileParityClient(
                              session,
                            ).deleteBillingTaxGroup(id);
                            if (ctx.mounted) Navigator.of(ctx).pop(res);
                          } catch (exception) {
                            if (ctx.mounted) {
                              setSheetState(() {
                                busy = false;
                                error = errorText(exception);
                              });
                            }
                          }
                        },
                  child: const Text('Delete'),
                ),
              Expanded(
                child: FilledButton(
                  onPressed: busy
                      ? null
                      : () async {
                          final name = nameCtrl.text.trim();
                          if (name.isEmpty) {
                            setSheetState(
                              () => error = 'Enter a tax group name.',
                            );
                            return;
                          }
                          if (selectedIds.length < 2) {
                            setSheetState(
                              () => error = 'Select at least 2 taxes.',
                            );
                            return;
                          }
                          setSheetState(() {
                            busy = true;
                            error = null;
                          });
                          try {
                            final payload = <String, dynamic>{
                              'name': name,
                              'tax_ids': selectedIds,
                              'is_default': isDefault,
                            };
                            final client = MobileParityClient(session);
                            final res = isEdit
                                ? await client.updateBillingTaxGroup(
                                    int.tryParse(existing['id'].toString()) ??
                                        0,
                                    payload,
                                  )
                                : await client.createBillingTaxGroup(payload);
                            if (ctx.mounted) Navigator.of(ctx).pop(res);
                          } catch (exception) {
                            if (ctx.mounted) {
                              setSheetState(() {
                                busy = false;
                                error = errorText(exception);
                              });
                            }
                          }
                        },
                  child: busy
                      ? const SizedBox.square(
                          dimension: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(isEdit ? 'Save changes' : 'Create group'),
                ),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(
                  labelText: 'Group name',
                  hintText: 'e.g. Combined Sales Tax',
                ),
              ),
              const Text(
                'Select member taxes (minimum 2)',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              if (availableTaxes.length < 2)
                Text(
                  'Create at least 2 tax rates first to combine them into a tax group.',
                  style: Theme.of(ctx).textTheme.bodySmall,
                )
              else
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    for (final tax in availableTaxes)
                      FilterChip(
                        label: Text(
                          tax['label']?.toString() ??
                              tax['name']?.toString() ??
                              'Tax',
                        ),
                        selected: selectedIds.contains(
                          int.tryParse((tax['id'] ?? tax['value']).toString()),
                        ),
                        onSelected: busy
                            ? null
                            : (selected) {
                                final id = int.tryParse(
                                  (tax['id'] ?? tax['value']).toString(),
                                );
                                if (id == null) return;
                                setSheetState(() {
                                  if (selected) {
                                    if (!selectedIds.contains(id)) {
                                      selectedIds.add(id);
                                    }
                                  } else {
                                    selectedIds.remove(id);
                                  }
                                });
                              },
                      ),
                  ],
                ),
              _SheetSwitchRow(
                label: 'Set as default tax group',
                subtitle: 'Applies this composite group by default.',
                value: isDefault,
                enabled: !busy,
                onChanged: (v) => setSheetState(() => isDefault = v),
              ),
              if (error != null)
                Text(
                  error!,
                  style: TextStyle(
                    color: Theme.of(ctx).colorScheme.error,
                    fontSize: 12,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  } finally {
    nameCtrl.dispose();
  }
}

/// Modal sheet to add, edit, or delete a Payment Method.
Future<Json?> showBillingPaymentMethodEditorSheet(
  BuildContext context,
  Session session, {
  Json? existing,
}) async {
  final isEdit = existing != null && existing['id'] != null;
  final nameCtrl = TextEditingController(
    text: existing?['name']?.toString() ?? '',
  );
  final instrCtrl = TextEditingController(
    text: existing?['instructions']?.toString() ?? '',
  );
  var busy = false;
  String? error;

  try {
    return await showAppSheet<Json>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => AppSheetFrame(
          title: isEdit ? 'Edit Payment Method' : 'Add Payment Method',
          subtitle: 'Payment methods available across invoices and receipts.',
          icon: Icons.payments_outlined,
          footer: Row(
            spacing: 10,
            children: [
              if (isEdit)
                OutlinedButton(
                  onPressed: busy
                      ? null
                      : () async {
                          final confirmed = await showAppConfirmDialog(
                            ctx,
                            title: 'Delete payment method?',
                            message: 'Delete "${nameCtrl.text.trim()}"?',
                            confirmLabel: 'Delete',
                            destructive: true,
                          );
                          if (confirmed != true || !ctx.mounted) return;
                          setSheetState(() {
                            busy = true;
                            error = null;
                          });
                          try {
                            final id =
                                int.tryParse(existing['id'].toString()) ?? 0;
                            final res = await MobileParityClient(
                              session,
                            ).deleteBillingPaymentMethod(id);
                            if (ctx.mounted) Navigator.of(ctx).pop(res);
                          } catch (exception) {
                            if (ctx.mounted) {
                              setSheetState(() {
                                busy = false;
                                error = errorText(exception);
                              });
                            }
                          }
                        },
                  child: const Text('Delete'),
                ),
              Expanded(
                child: FilledButton(
                  onPressed: busy
                      ? null
                      : () async {
                          final name = nameCtrl.text.trim();
                          if (name.isEmpty) {
                            setSheetState(
                              () => error = 'Enter a payment method name.',
                            );
                            return;
                          }
                          setSheetState(() {
                            busy = true;
                            error = null;
                          });
                          try {
                            final payload = <String, dynamic>{
                              'name': name,
                              'instructions': instrCtrl.text.trim(),
                            };
                            final client = MobileParityClient(session);
                            final res = isEdit
                                ? await client.updateBillingPaymentMethod(
                                    int.tryParse(existing['id'].toString()) ??
                                        0,
                                    payload,
                                  )
                                : await client.createBillingPaymentMethod(
                                    payload,
                                  );
                            if (ctx.mounted) Navigator.of(ctx).pop(res);
                          } catch (exception) {
                            if (ctx.mounted) {
                              setSheetState(() {
                                busy = false;
                                error = errorText(exception);
                              });
                            }
                          }
                        },
                  child: busy
                      ? const SizedBox.square(
                          dimension: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(isEdit ? 'Save changes' : 'Add method'),
                ),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(
                  labelText: 'Method name',
                  hintText: 'e.g. Bank Transfer, Card, Cash',
                ),
              ),
              TextField(
                controller: instrCtrl,
                maxLines: 3,
                minLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Payment instructions (optional)',
                  hintText: 'Account or remittance details...',
                ),
              ),
              if (error != null)
                Text(
                  error!,
                  style: TextStyle(
                    color: Theme.of(ctx).colorScheme.error,
                    fontSize: 12,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  } finally {
    nameCtrl.dispose();
    instrCtrl.dispose();
  }
}

/// Modal sheet to create a custom Payment Term (e.g. Net 90 / 90 days).
Future<Json?> showBillingPaymentTermEditorSheet(
  BuildContext context,
  Session session,
) async {
  final nameCtrl = TextEditingController();
  final daysCtrl = TextEditingController(text: '30');
  var setDefault = false;
  var busy = false;
  String? error;

  try {
    return await showAppSheet<Json>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => AppSheetFrame(
          title: 'Add Custom Payment Term',
          subtitle: 'Define due-date terms such as Net 90 or Due in 7 days.',
          icon: Icons.event_repeat_outlined,
          footer: FilledButton(
            onPressed: busy
                ? null
                : () async {
                    final name = nameCtrl.text.trim();
                    final days = int.tryParse(daysCtrl.text.trim());
                    if (name.isEmpty) {
                      setSheetState(() => error = 'Enter a term name.');
                      return;
                    }
                    if (days == null || days < 0) {
                      setSheetState(
                        () => error = 'Enter number of days (0 or higher).',
                      );
                      return;
                    }
                    setSheetState(() {
                      busy = true;
                      error = null;
                    });
                    try {
                      final res = await MobileParityClient(session)
                          .createBillingPaymentTerm({
                            'name': name,
                            'days': days,
                            'is_default': setDefault,
                          });
                      if (ctx.mounted) Navigator.of(ctx).pop(res);
                    } catch (exception) {
                      if (ctx.mounted) {
                        setSheetState(() {
                          busy = false;
                          error = errorText(exception);
                        });
                      }
                    }
                  },
            child: busy
                ? const SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('Add payment term'),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(
                  labelText: 'Term name',
                  hintText: 'e.g. Net 90',
                ),
              ),
              TextField(
                controller: daysCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Number of days',
                  hintText: 'e.g. 90',
                ),
              ),
              _SheetSwitchRow(
                label: 'Set as default payment term',
                value: setDefault,
                enabled: !busy,
                onChanged: (v) => setSheetState(() => setDefault = v),
              ),
              if (error != null)
                Text(
                  error!,
                  style: TextStyle(
                    color: Theme.of(ctx).colorScheme.error,
                    fontSize: 12,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  } finally {
    nameCtrl.dispose();
    daysCtrl.dispose();
  }
}

class _SheetSwitchRow extends StatelessWidget {
  const _SheetSwitchRow({
    required this.label,
    required this.value,
    required this.onChanged,
    this.subtitle,
    this.enabled = true,
  });

  final String label;
  final String? subtitle;
  final bool value;
  final bool enabled;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => InkWell(
    borderRadius: BorderRadius.circular(12),
    onTap: enabled ? () => onChanged(!value) : null,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        spacing: 12,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 2,
              children: [
                Text(
                  label,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                if (subtitle != null && subtitle!.isNotEmpty)
                  Text(subtitle!, style: Theme.of(context).textTheme.bodySmall),
              ],
            ),
          ),
          Switch.adaptive(value: value, onChanged: enabled ? onChanged : null),
        ],
      ),
    ),
  );
}
