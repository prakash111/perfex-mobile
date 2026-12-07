import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/navigation.dart';
import '../../app/theme.dart';
import '../../core/session.dart';
import '../../shared/app_scaffold.dart';
import '../../shared/form_wizard.dart';
import '../../shared/formatters.dart';
import '../../shared/label_resolver.dart';
import '../../shared/record_inputs.dart';
import '../../shared/surfaces.dart';
import '../../shared/widgets.dart';
import 'mobile_parity_client.dart';

/// Shared helper to apply a one-tap India GST pack (`CGST`, `SGST`, `IGST` + composite `GST` group).
Future<Json?> showBillingGstPresetSheet(
  BuildContext context,
  Session session,
) async {
  num selectedRate = 18;
  bool setDefault = true;
  bool busy = false;
  String? error;

  return showAppSheet<Json>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setSheetState) {
        final half = selectedRate / 2;
        final halfText = half == half.truncateToDouble()
            ? half.toInt().toString()
            : half.toString();
        return AppSheetFrame(
          title: 'Add India GST Pack',
          subtitle:
              'Creates CGST $halfText%, SGST $halfText%, IGST $selectedRate%, and a composite GST $selectedRate% tax group.',
          icon: Icons.percent_rounded,
          footer: FilledButton(
            onPressed: busy
                ? null
                : () async {
                    setSheetState(() {
                      busy = true;
                      error = null;
                    });
                    try {
                      final res = await MobileParityClient(
                        session,
                      ).applyBillingGstPreset(
                        rate: selectedRate,
                        setDefault: setDefault,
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
                : const Text('Create GST Rates & Group'),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              const Text(
                'Choose GST slab rate',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final rate in const [5, 12, 18, 28])
                    ChoiceChip(
                      label: Text('GST $rate%'),
                      selected: selectedRate == rate,
                      onSelected: busy
                          ? null
                          : (_) => setSheetState(() => selectedRate = rate),
                    ),
                ],
              ),
              Surface(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 4,
                  children: [
                    Text(
                      'Will create / sync:',
                      style: Theme.of(ctx).textTheme.labelMedium,
                    ),
                    Text('• CGST $halfText% ($halfText%)'),
                    Text('• SGST $halfText% ($halfText%)'),
                    Text('• IGST $selectedRate% ($selectedRate%)'),
                    Text(
                      '• Group: GST $selectedRate% (CGST + SGST)',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              ),
              _SwitchRow(
                label: 'Set GST $selectedRate% group as default tax',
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
        );
      },
    ),
  );
}

/// Modal sheet to create, edit, or delete an individual Tax / GST rate.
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
            title: isEdit ? 'Edit Tax / GST Rate' : 'Add Tax / GST Rate',
            subtitle:
                'Configure CGST, SGST, IGST, VAT, fixed fees, or withholding taxes.',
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
                              title: 'Delete tax rate?',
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
                    hintText: 'e.g. CGST 9%, SGST 9%, IGST 18%',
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
                    hintText: 'e.g. 18',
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
                          label: const Text('Withheld (TDS)'),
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
                  _SwitchRow(
                    label: 'Compound tax',
                    subtitle: 'Calculated on subtotal plus non-compound taxes.',
                    value: isCompound,
                    enabled: !busy,
                    onChanged: (v) => setSheetState(() => isCompound = v),
                  ),
                _SwitchRow(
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

/// Modal sheet to create, edit, or delete a composite Tax Group (e.g. CGST + SGST).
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
          subtitle:
              'Combine 2 or more taxes in order (e.g. CGST 9% + SGST 9% = GST 18%).',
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
                  hintText: 'e.g. GST 18% (CGST + SGST)',
                ),
              ),
              const Text(
                'Select member taxes (minimum 2)',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              if (availableTaxes.length < 2)
                Text(
                  'Create at least 2 tax rates first to combine them into a group.',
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
                          int.tryParse(
                            (tax['id'] ?? tax['value']).toString(),
                          ),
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
              _SwitchRow(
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
          subtitle: 'Payment modes available across invoices and receipts.',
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
                  hintText: 'e.g. UPI, Bank Transfer, Card',
                ),
              ),
              TextField(
                controller: instrCtrl,
                maxLines: 3,
                minLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Payment instructions (optional)',
                  hintText: 'Bank account details or UPI handle...',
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
          title: 'Add Payment Term',
          subtitle: 'Define custom due-date terms such as Net 90 or Net 7.',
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
                      final res = await MobileParityClient(
                        session,
                      ).createBillingPaymentTerm({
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
              _SwitchRow(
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

/// Guided 4-step Billing & GST Setup Wizard reusing `FormWizard`.
class BillingSetupWizardScreen extends StatefulWidget {
  const BillingSetupWizardScreen({
    required this.session,
    required this.initialSchema,
    required this.initialValues,
    required this.initialOptions,
    required this.initialVersion,
    super.key,
  });

  final Session session;
  final Json initialSchema;
  final Json initialValues;
  final Json initialOptions;
  final String initialVersion;

  @override
  State<BillingSetupWizardScreen> createState() =>
      _BillingSetupWizardScreenState();
}

class _BillingSetupWizardScreenState extends State<BillingSetupWizardScreen> {
  static const List<String> _stepTitles = [
    'Currency & Tax Mode',
    'GST & Tax Rates',
    'Payment Methods & Terms',
    'Numbering & Defaults',
  ];

  int _step = 0;
  bool _saving = false;
  String? _error;
  late Json _values = Map<String, dynamic>.from(widget.initialValues);
  late Json _options = Map<String, dynamic>.from(widget.initialOptions);
  late String _version = widget.initialVersion;
  VoidCallback? _releaseBottomNav;

  late final TextEditingController _fiscalCtrl = TextEditingController(
    text: _values['billing_fiscal_year_start']?.toString() ?? '01-01',
  );
  late final TextEditingController _invPrefixCtrl = TextEditingController(
    text: _values['invoices_prefix']?.toString() ?? 'INV-',
  );
  late final TextEditingController _invNextCtrl = TextEditingController(
    text: (_values['invoices_next_number'] ?? 1).toString(),
  );
  late final TextEditingController _qtPrefixCtrl = TextEditingController(
    text: _values['quotes_prefix']?.toString() ?? 'QT-',
  );
  late final TextEditingController _qtNextCtrl = TextEditingController(
    text: (_values['quotes_next_number'] ?? 1).toString(),
  );
  late final TextEditingController _cnPrefixCtrl = TextEditingController(
    text: _values['credit_notes_prefix']?.toString() ?? 'CN-',
  );
  late final TextEditingController _cnNextCtrl = TextEditingController(
    text: (_values['credit_notes_next_number'] ?? 1).toString(),
  );
  late final TextEditingController _invNotesCtrl = TextEditingController(
    text: _values['invoices_default_notes']?.toString() ?? '',
  );
  late final TextEditingController _invTermsCtrl = TextEditingController(
    text: _values['invoices_default_terms']?.toString() ?? '',
  );
  late final TextEditingController _qtTermsCtrl = TextEditingController(
    text: _values['quotes_default_terms']?.toString() ?? '',
  );

  @override
  void initState() {
    super.initState();
    _releaseBottomNav = bottomNavVisibility.acquire();
  }

  @override
  void dispose() {
    _releaseBottomNav?.call();
    _fiscalCtrl.dispose();
    _invPrefixCtrl.dispose();
    _invNextCtrl.dispose();
    _qtPrefixCtrl.dispose();
    _qtNextCtrl.dispose();
    _cnPrefixCtrl.dispose();
    _cnNextCtrl.dispose();
    _invNotesCtrl.dispose();
    _invTermsCtrl.dispose();
    _qtTermsCtrl.dispose();
    super.dispose();
  }

  List<Json> _optionList(String key) => [
    for (final item in (_options[key] as List? ?? const []))
      if (item is Map) Map<String, dynamic>.from(item),
  ];

  bool get _fiscalLocked {
    for (final g in (widget.initialSchema['groups'] as List? ?? const [])) {
      if (g is! Map) continue;
      for (final f in (g['fields'] as List? ?? const [])) {
        if (f is Map && f['key'] == 'billing_fiscal_year_start') {
          return f['read_only'] == true;
        }
      }
    }
    return false;
  }

  void _applySnapshot(Json snapshot) {
    setState(() {
      if (snapshot['version'] != null) {
        _version = snapshot['version'].toString();
      }
      if (snapshot['options'] is Map) {
        _options = Map<String, dynamic>.from(snapshot['options'] as Map);
      }
      if (snapshot['values'] is Map) {
        final next = Map<String, dynamic>.from(snapshot['values'] as Map);
        for (final taxKey in const [
          'billing_default_tax_mode',
          'billing_default_tax_id',
          'billing_default_tax_group_id',
          'billing_default_payment_terms',
          'billing_default_allowed_payment_modes',
        ]) {
          if (next.containsKey(taxKey)) {
            _values[taxKey] = next[taxKey];
          }
        }
      }
    });
    MobileParityState.instance.updateCachedBillingSettings(widget.session, {
      ...widget.initialSchema,
      'version': _version,
      'values': _values,
      'options': _options,
    });
  }

  Future<void> _pickOption(String key, String title, String optionKey) async {
    final options = _optionList(optionKey);
    final isCurrency = optionKey == 'currencies';
    final picked = await pickRecord(
      context,
      title: title,
      selected: _values[key],
      accountCurrency: isCurrency ? _values[key]?.toString() : null,
      currencyOptions: isCurrency ? options : const [],
      load: (q) async => options
          .where(
            (o) =>
                q.trim().isEmpty ||
                (o['label'] ?? '').toString().toLowerCase().contains(
                  q.trim().toLowerCase(),
                ) ||
                (o['value'] ?? '').toString().toLowerCase().contains(
                  q.trim().toLowerCase(),
                ),
          )
          .toList(),
    );
    if (picked != null && mounted) {
      setState(() => _values[key] = optionValue(picked));
    }
  }

  String _optionLabel(String key, String optionKey, {String fallback = '—'}) {
    final val = _values[key];
    if (val == null || val.toString().isEmpty) return fallback;
    final opts = _optionList(optionKey);
    for (final o in opts) {
      if (optionValue(o)?.toString() == val.toString()) {
        return o['label']?.toString() ?? val.toString();
      }
    }
    return LabelResolver.humanizeKey(val.toString());
  }

  Future<void> _finish() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final fiscal = _fiscalCtrl.text.trim();
      final invNext = int.tryParse(_invNextCtrl.text.trim()) ?? 1;
      final qtNext = int.tryParse(_qtNextCtrl.text.trim()) ?? 1;
      final cnNext = int.tryParse(_cnNextCtrl.text.trim()) ?? 1;
      final payload = <String, dynamic>{
        'billing_base_currency':
            optionValue(_values['billing_base_currency']) ?? 'USD',
        if (!_fiscalLocked && fiscal.isNotEmpty)
          'billing_fiscal_year_start': fiscal,
        'billing_default_tax_type':
            optionValue(_values['billing_default_tax_type']) ?? 'tax_exclusive',
        'billing_default_discount_type':
            optionValue(_values['billing_default_discount_type']) ??
            'before_tax',
        'billing_tax_rounding':
            optionValue(_values['billing_tax_rounding']) ?? 'per_line',
        'billing_default_tax_mode':
            optionValue(_values['billing_default_tax_mode']) ?? 'none',
        if (_values['billing_default_tax_mode'] == 'tax')
          'billing_default_tax_id': _values['billing_default_tax_id'],
        if (_values['billing_default_tax_mode'] == 'tax_group')
          'billing_default_tax_group_id':
              _values['billing_default_tax_group_id'],
        'billing_default_payment_terms':
            optionValue(_values['billing_default_payment_terms']) ?? 'net_30',
        'billing_default_allowed_payment_modes':
            (_values['billing_default_allowed_payment_modes'] as List? ??
                    const [])
                .map((m) => int.tryParse(m.toString()))
                .whereType<int>()
                .toList(),
        'invoices_prefix': _invPrefixCtrl.text.trim().isEmpty
            ? 'INV-'
            : _invPrefixCtrl.text.trim(),
        'invoices_next_number': invNext < 1 ? 1 : invNext,
        'quotes_prefix': _qtPrefixCtrl.text.trim().isEmpty
            ? 'QT-'
            : _qtPrefixCtrl.text.trim(),
        'quotes_next_number': qtNext < 1 ? 1 : qtNext,
        'credit_notes_prefix': _cnPrefixCtrl.text.trim().isEmpty
            ? 'CN-'
            : _cnPrefixCtrl.text.trim(),
        'credit_notes_next_number': cnNext < 1 ? 1 : cnNext,
        'invoices_default_notes': _invNotesCtrl.text.trim(),
        'invoices_default_terms': _invTermsCtrl.text.trim(),
        'quotes_default_terms': _qtTermsCtrl.text.trim(),
        'invoices_attach_pdf_to_email':
            _values['invoices_attach_pdf_to_email'] != false,
      };

      final res = await MobileParityClient(widget.session).saveSettings(
        'billing',
        values: payload,
        version: _version,
        force: true,
      );
      final updatedPayload = <String, dynamic>{
        ...widget.initialSchema,
        'version': res['version'] ?? _version,
        'values': res['values'] is Map
            ? Map<String, dynamic>.from(res['values'] as Map)
            : {..._values, ...payload},
        'options': _options,
      };
      MobileParityState.instance.updateCachedBillingSettings(
        widget.session,
        updatedPayload,
      );
      widget.session.invalidateResources('billing_settings');
      if (!mounted) return;
      Navigator.of(context).pop(updatedPayload);
    } catch (exception) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = errorText(exception);
      });
    }
  }

  Widget _buildStepContent() {
    switch (_step) {
      case 0:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            _WizardPickerField(
              label: 'Base currency',
              value: _optionLabel('billing_base_currency', 'currencies'),
              onTap: () => _pickOption(
                'billing_base_currency',
                'Select base currency',
                'currencies',
              ),
            ),
            TextField(
              controller: _fiscalCtrl,
              readOnly: _fiscalLocked,
              decoration: InputDecoration(
                labelText: 'Fiscal year start (MM-DD)',
                helperText: _fiscalLocked
                    ? 'Locked because documents have already been numbered.'
                    : 'Choose Jan 1 (01-01) or Apr 1 (04-01 for India/UK GST).',
              ),
              onChanged: (v) => _values['billing_fiscal_year_start'] = v,
            ),
            if (!_fiscalLocked)
              Wrap(
                spacing: 8,
                children: [
                  ChoiceChip(
                    label: const Text('01-01 (Jan 1)'),
                    selected: _fiscalCtrl.text.trim() == '01-01',
                    onSelected: (_) => setState(() {
                      _fiscalCtrl.text = '01-01';
                      _values['billing_fiscal_year_start'] = '01-01';
                    }),
                  ),
                  ChoiceChip(
                    label: const Text('04-01 (Apr 1 · India)'),
                    selected: _fiscalCtrl.text.trim() == '04-01',
                    onSelected: (_) => setState(() {
                      _fiscalCtrl.text = '04-01';
                      _values['billing_fiscal_year_start'] = '04-01';
                    }),
                  ),
                ],
              ),
            _WizardPickerField(
              label: 'Default tax mode',
              value: _optionLabel('billing_default_tax_type', 'tax_types'),
              onTap: () => _pickOption(
                'billing_default_tax_type',
                'Select tax mode',
                'tax_types',
              ),
            ),
            _WizardPickerField(
              label: 'Default discount mode',
              value: _optionLabel(
                'billing_default_discount_type',
                'discount_types',
              ),
              onTap: () => _pickOption(
                'billing_default_discount_type',
                'Select discount mode',
                'discount_types',
              ),
            ),
            _WizardPickerField(
              label: 'Tax rounding',
              value: _optionLabel('billing_tax_rounding', 'tax_roundings'),
              onTap: () => _pickOption(
                'billing_tax_rounding',
                'Select tax rounding',
                'tax_roundings',
              ),
            ),
          ],
        );

      case 1:
        final taxes = _optionList('taxes');
        final groups = _optionList('tax_groups');
        final taxMode = _values['billing_default_tax_mode']?.toString() ?? 'none';
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            Surface(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 10,
                children: [
                  const Text(
                    'Taxes & GST Slabs',
                    style: TextStyle(fontWeight: FontWeight.w800),
                  ),
                  const Text(
                    'Quickly create India GST rates (CGST, SGST, IGST + group) or add custom taxes.',
                  ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      FilledButton.tonalIcon(
                        onPressed: () async {
                          final res = await showBillingGstPresetSheet(
                            context,
                            widget.session,
                          );
                          if (res != null && mounted) _applySnapshot(res);
                        },
                        icon: const Icon(Icons.auto_awesome_outlined, size: 18),
                        label: const Text('India GST Pack'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () async {
                          final res = await showBillingTaxEditorSheet(
                            context,
                            widget.session,
                          );
                          if (res != null && mounted) _applySnapshot(res);
                        },
                        icon: const Icon(Icons.add, size: 18),
                        label: const Text('Add Tax'),
                      ),
                      OutlinedButton.icon(
                        onPressed: taxes.length < 2
                            ? null
                            : () async {
                                final res =
                                    await showBillingTaxGroupEditorSheet(
                                      context,
                                      widget.session,
                                      availableTaxes: taxes,
                                    );
                                if (res != null && mounted) {
                                  _applySnapshot(res);
                                }
                              },
                        icon: const Icon(Icons.layers_outlined, size: 18),
                        label: const Text('Add Group'),
                      ),
                    ],
                  ),
                  if (taxes.isEmpty)
                    Text(
                      'No taxes created yet.',
                      style: Theme.of(context).textTheme.bodySmall,
                    )
                  else
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final t in taxes)
                          InputChip(
                            label: Text(
                              t['label']?.toString() ??
                                  t['name']?.toString() ??
                                  'Tax',
                            ),
                            onPressed: () async {
                              final res = await showBillingTaxEditorSheet(
                                context,
                                widget.session,
                                existing: t,
                              );
                              if (res != null && mounted) _applySnapshot(res);
                            },
                          ),
                      ],
                    ),
                  if (groups.isNotEmpty) ...[
                    const Divider(height: 8),
                    Text(
                      'Tax Groups',
                      style: Theme.of(context).textTheme.labelMedium,
                    ),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final g in groups)
                          InputChip(
                            label: Text(g['label']?.toString() ?? 'Group'),
                            onPressed: () async {
                              final res = await showBillingTaxGroupEditorSheet(
                                context,
                                widget.session,
                                availableTaxes: taxes,
                                existing: g,
                              );
                              if (res != null && mounted) _applySnapshot(res);
                            },
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            const Text(
              'Default tax selection',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            Wrap(
              spacing: 8,
              children: [
                for (final mode in const [
                  ('none', 'No default'),
                  ('tax', 'Single tax'),
                  ('tax_group', 'Tax group'),
                ])
                  ChoiceChip(
                    label: Text(mode.$2),
                    selected: taxMode == mode.$1,
                    onSelected: (_) => setState(
                      () => _values['billing_default_tax_mode'] = mode.$1,
                    ),
                  ),
              ],
            ),
            if (taxMode == 'tax')
              _WizardPickerField(
                label: 'Default tax',
                value: _optionLabel(
                  'billing_default_tax_id',
                  'taxes',
                  fallback: 'Select tax...',
                ),
                onTap: () => _pickOption(
                  'billing_default_tax_id',
                  'Select default tax',
                  'taxes',
                ),
              ),
            if (taxMode == 'tax_group')
              _WizardPickerField(
                label: 'Default tax group',
                value: _optionLabel(
                  'billing_default_tax_group_id',
                  'tax_groups',
                  fallback: 'Select tax group...',
                ),
                onTap: () => _pickOption(
                  'billing_default_tax_group_id',
                  'Select default tax group',
                  'tax_groups',
                ),
              ),
          ],
        );

      case 2:
        final methods = _optionList('payment_methods');
        final selectedModes = {
          for (final id
              in (_values['billing_default_allowed_payment_modes'] as List? ??
                  const []))
            if (optionValue(id) != null) optionValue(id).toString(),
        };
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            Surface(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 10,
                children: [
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Allowed Payment Methods',
                          style: TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ),
                      TextButton.icon(
                        onPressed: () async {
                          final res = await showBillingPaymentMethodEditorSheet(
                            context,
                            widget.session,
                          );
                          if (res != null && mounted) _applySnapshot(res);
                        },
                        icon: const Icon(Icons.add, size: 18),
                        label: const Text('Add'),
                      ),
                    ],
                  ),
                  if (methods.isEmpty)
                    Text(
                      'No payment methods configured. Add methods such as Bank Transfer or UPI.',
                      style: Theme.of(context).textTheme.bodySmall,
                    )
                  else
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        for (final m in methods)
                          FilterChip(
                            label: Text(
                              m['label']?.toString() ??
                                  m['name']?.toString() ??
                                  'Method',
                            ),
                            selected: selectedModes.contains(
                              optionValue(m)?.toString(),
                            ),
                            onSelected: (checked) {
                              final raw = optionValue(m);
                              final list = List<dynamic>.from(
                                _values['billing_default_allowed_payment_modes']
                                        as List? ??
                                    const [],
                              );
                              if (checked) {
                                if (!list.any(
                                  (x) => x.toString() == raw.toString(),
                                )) {
                                  list.add(raw);
                                }
                              } else {
                                list.removeWhere(
                                  (x) => x.toString() == raw.toString(),
                                );
                              }
                              setState(
                                () =>
                                    _values['billing_default_allowed_payment_modes'] =
                                        list,
                              );
                            },
                          ),
                      ],
                    ),
                ],
              ),
            ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              spacing: 8,
              children: [
                Expanded(
                  child: _WizardPickerField(
                    label: 'Default payment terms',
                    value: _optionLabel(
                      'billing_default_payment_terms',
                      'payment_terms',
                    ),
                    onTap: () => _pickOption(
                      'billing_default_payment_terms',
                      'Select default payment terms',
                      'payment_terms',
                    ),
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: () async {
                    final res = await showBillingPaymentTermEditorSheet(
                      context,
                      widget.session,
                    );
                    if (res != null && mounted) _applySnapshot(res);
                  },
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('New'),
                ),
              ],
            ),
          ],
        );

      default:
        final invPreview = BillingNumberingFormatter.preview(
          prefix: _invPrefixCtrl.text,
          nextNumber: int.tryParse(_invNextCtrl.text.trim()) ?? 1,
          padding:
              int.tryParse((_values['invoices_padding'] ?? 5).toString()) ?? 5,
          format: _values['invoices_format']?.toString() ?? 'prefix_number',
        );
        final qtPreview = BillingNumberingFormatter.preview(
          prefix: _qtPrefixCtrl.text,
          nextNumber: int.tryParse(_qtNextCtrl.text.trim()) ?? 1,
          padding:
              int.tryParse((_values['quotes_padding'] ?? 5).toString()) ?? 5,
          format: _values['quotes_format']?.toString() ?? 'prefix_number',
        );
        final cnPreview = BillingNumberingFormatter.preview(
          prefix: _cnPrefixCtrl.text,
          nextNumber: int.tryParse(_cnNextCtrl.text.trim()) ?? 1,
          padding:
              int.tryParse((_values['credit_notes_padding'] ?? 5).toString()) ??
              5,
          format:
              _values['credit_notes_format']?.toString() ?? 'prefix_number',
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            Surface(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 4,
                children: [
                  const Text(
                    'Numbering previews',
                    style: TextStyle(fontWeight: FontWeight.w800),
                  ),
                  Text('Next invoice: $invPreview'),
                  Text('Next quote: $qtPreview'),
                  Text('Next credit note: $cnPreview'),
                ],
              ),
            ),
            Row(
              spacing: 10,
              children: [
                Expanded(
                  child: TextField(
                    controller: _invPrefixCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Invoice prefix',
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                Expanded(
                  child: TextField(
                    controller: _invNextCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Invoice next #',
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
              ],
            ),
            Row(
              spacing: 10,
              children: [
                Expanded(
                  child: TextField(
                    controller: _qtPrefixCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Quote prefix',
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                Expanded(
                  child: TextField(
                    controller: _qtNextCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Quote next #',
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
              ],
            ),
            Row(
              spacing: 10,
              children: [
                Expanded(
                  child: TextField(
                    controller: _cnPrefixCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Credit note prefix',
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                Expanded(
                  child: TextField(
                    controller: _cnNextCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Credit note next #',
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
              ],
            ),
            TextField(
              controller: _invNotesCtrl,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Default invoice notes',
              ),
            ),
            TextField(
              controller: _invTermsCtrl,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Default invoice terms & conditions',
              ),
            ),
            TextField(
              controller: _qtTermsCtrl,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Default quote terms & conditions',
              ),
            ),
            _SwitchRow(
              label: 'Attach invoice PDF to email',
              value: _values['invoices_attach_pdf_to_email'] != false,
              onChanged: (v) =>
                  setState(() => _values['invoices_attach_pdf_to_email'] = v),
            ),
          ],
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final isLast = _step >= _stepTitles.length - 1;
    return Scaffold(
      resizeToAvoidBottomInset: true,
      appBar: AppBar(title: const Text('Billing & GST Setup Wizard')),
      body: SafeArea(
        top: false,
        child: FormWizard(
          steps: _stepTitles,
          index: _step,
          onBack: _step > 0 && !_saving ? () => setState(() => _step--) : null,
          onNext: !isLast && !_saving ? () => setState(() => _step++) : null,
          actions: Container(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
            decoration: BoxDecoration(
              color: colors.surface,
              border: Border(
                top: BorderSide(color: colors.outline.withValues(alpha: .45)),
              ),
            ),
            child: Row(
              spacing: 10,
              children: [
                if (_step > 0)
                  OutlinedButton(
                    onPressed: _saving ? null : () => setState(() => _step--),
                    child: const Text('Back'),
                  ),
                Expanded(
                  child: GradientButton(
                    isLast ? 'Finish Setup' : 'Continue',
                    _saving
                        ? null
                        : isLast
                        ? _finish
                        : () => setState(() => _step++),
                    busy: _saving,
                  ),
                ),
              ],
            ),
          ),
          child: SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: [
                if (_error != null)
                  Surface(
                    child: Text(
                      _error!,
                      style: TextStyle(color: colors.error),
                    ),
                  ),
                _buildStepContent(),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _WizardPickerField extends StatelessWidget {
  const _WizardPickerField({
    required this.label,
    required this.value,
    required this.onTap,
  });

  final String label;
  final String value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: InputDecorator(
      decoration: InputDecoration(
        labelText: label,
        suffixIcon: const Icon(Icons.chevron_right),
      ),
      child: Text(value),
    ),
  );
}

class _SwitchRow extends StatelessWidget {
  const _SwitchRow({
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
          Switch.adaptive(
            value: value,
            onChanged: enabled ? onChanged : null,
          ),
        ],
      ),
    ),
  );
}
