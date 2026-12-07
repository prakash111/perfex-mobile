import 'package:flutter/material.dart';

import '../../core/session.dart';
import '../../shared/app_scaffold.dart';
import 'mobile_parity_client.dart';

/// Modal sheet to create, edit, or delete a global Tax rate.
Future<Json?> showBillingTaxEditorSheet(
  BuildContext context,
  Session session, {
  Json? existing,
}) => showAppSheet<Json>(
  context: context,
  builder: (_) => _TaxEditorSheet(session: session, existing: existing),
);

/// Modal sheet to create, edit, or delete a composite Tax Group.
Future<Json?> showBillingTaxGroupEditorSheet(
  BuildContext context,
  Session session, {
  required List<Json> availableTaxes,
  Json? existing,
}) => showAppSheet<Json>(
  context: context,
  builder: (_) => _TaxGroupEditorSheet(
    session: session,
    availableTaxes: availableTaxes,
    existing: existing,
  ),
);

/// Modal sheet to add, edit, or delete a Payment Method.
Future<Json?> showBillingPaymentMethodEditorSheet(
  BuildContext context,
  Session session, {
  Json? existing,
}) => showAppSheet<Json>(
  context: context,
  builder: (_) =>
      _PaymentMethodEditorSheet(session: session, existing: existing),
);

/// Modal sheet to create a custom Payment Term (e.g. Net 90 / 90 days).
Future<Json?> showBillingPaymentTermEditorSheet(
  BuildContext context,
  Session session,
) => showAppSheet<Json>(
  context: context,
  builder: (_) => _PaymentTermEditorSheet(session: session),
);

class _TaxEditorSheet extends StatefulWidget {
  const _TaxEditorSheet({required this.session, this.existing});

  final Session session;
  final Json? existing;

  @override
  State<_TaxEditorSheet> createState() => _TaxEditorSheetState();
}

class _TaxEditorSheetState extends State<_TaxEditorSheet> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _rateCtrl;
  late String _type;
  late String _role;
  late bool _isCompound;
  late bool _isDefault;
  bool _busy = false;
  String? _error;

  bool get _isEdit => widget.existing != null && widget.existing!['id'] != null;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(
      text: widget.existing?['name']?.toString() ?? '',
    );
    _rateCtrl = TextEditingController(
      text: widget.existing?['rate']?.toString() ?? '',
    );
    _type = widget.existing?['type']?.toString() == 'fixed'
        ? 'fixed'
        : 'percentage';
    _role = widget.existing?['role']?.toString() == 'withheld'
        ? 'withheld'
        : 'charged';
    _isCompound = widget.existing?['is_compound'] == true;
    _isDefault = widget.existing?['is_default'] == true;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _rateCtrl.dispose();
    super.dispose();
  }

  Future<void> _delete() async {
    final confirmed = await showAppConfirmDialog(
      context,
      title: 'Delete tax?',
      message:
          'Delete "${_nameCtrl.text.trim()}"? Taxes used in a tax group must be removed from that group first.',
      confirmLabel: 'Delete',
      destructive: true,
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final taxId = int.tryParse(widget.existing!['id'].toString()) ?? 0;
      final res = await MobileParityClient(
        widget.session,
      ).deleteBillingTax(taxId);
      if (mounted) Navigator.of(context).pop(res);
    } catch (exception) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = errorText(exception);
        });
      }
    }
  }

  Future<void> _submit() async {
    final name = _nameCtrl.text.trim();
    final rate = double.tryParse(_rateCtrl.text.trim());
    if (name.isEmpty) {
      setState(() => _error = 'Enter a tax name.');
      return;
    }
    if (rate == null || rate < 0 || (_type == 'percentage' && rate > 100)) {
      setState(
        () => _error = _type == 'percentage'
            ? 'Enter a rate between 0 and 100.'
            : 'Enter a valid non-negative rate.',
      );
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final payload = <String, dynamic>{
        'name': name,
        'rate': rate,
        'type': _type,
        'role': _role,
        'is_compound': _isCompound,
        'is_default': _isDefault,
      };
      final client = MobileParityClient(widget.session);
      final res = _isEdit
          ? await client.updateBillingTax(
              int.tryParse(widget.existing!['id'].toString()) ?? 0,
              payload,
            )
          : await client.createBillingTax(payload);
      if (mounted) Navigator.of(context).pop(res);
    } catch (exception) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = errorText(exception);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isWithheld = _role == 'withheld';
    return AppSheetFrame(
      title: _isEdit ? 'Edit Tax' : 'Add Tax',
      subtitle: 'Configure percentage, fixed, compound, or withheld taxes.',
      icon: Icons.receipt_long_outlined,
      footer: Row(
        spacing: 10,
        children: [
          if (_isEdit)
            OutlinedButton(
              onPressed: _busy ? null : _delete,
              child: const Text('Delete'),
            ),
          Expanded(
            child: FilledButton(
              onPressed: _busy ? null : _submit,
              child: _busy
                  ? const SizedBox.square(
                      dimension: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text(_isEdit ? 'Save changes' : 'Add tax'),
            ),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          TextField(
            controller: _nameCtrl,
            decoration: const InputDecoration(
              labelText: 'Tax name',
              hintText: 'e.g. VAT, Sales Tax, State Tax',
            ),
          ),
          TextField(
            controller: _rateCtrl,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: _type == 'percentage' ? 'Rate (%)' : 'Fixed amount',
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
                    selected: _type == 'percentage',
                    onSelected: _busy
                        ? null
                        : (_) => setState(() => _type = 'percentage'),
                  ),
                  ChoiceChip(
                    label: const Text('Fixed amount'),
                    selected: _type == 'fixed',
                    onSelected: _busy || isWithheld
                        ? null
                        : (_) => setState(() => _type = 'fixed'),
                  ),
                ],
              ),
            ],
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 6,
            children: [
              const Text('Role', style: TextStyle(fontWeight: FontWeight.w600)),
              Wrap(
                spacing: 8,
                children: [
                  ChoiceChip(
                    label: const Text('Charged'),
                    selected: _role == 'charged',
                    onSelected: _busy
                        ? null
                        : (_) => setState(() => _role = 'charged'),
                  ),
                  ChoiceChip(
                    label: const Text('Withheld'),
                    selected: _role == 'withheld',
                    onSelected: _busy
                        ? null
                        : (_) => setState(() {
                            _role = 'withheld';
                            _type = 'percentage';
                            _isCompound = false;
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
              value: _isCompound,
              enabled: !_busy,
              onChanged: (v) => setState(() => _isCompound = v),
            ),
          _SheetSwitchRow(
            label: 'Set as default tax',
            subtitle: 'Replaces any current default tax or tax group.',
            value: _isDefault,
            enabled: !_busy,
            onChanged: (v) => setState(() => _isDefault = v),
          ),
          if (_error != null)
            Text(
              _error!,
              style: TextStyle(
                color: Theme.of(context).colorScheme.error,
                fontSize: 12,
              ),
            ),
        ],
      ),
    );
  }
}

class _TaxGroupEditorSheet extends StatefulWidget {
  const _TaxGroupEditorSheet({
    required this.session,
    required this.availableTaxes,
    this.existing,
  });

  final Session session;
  final List<Json> availableTaxes;
  final Json? existing;

  @override
  State<_TaxGroupEditorSheet> createState() => _TaxGroupEditorSheetState();
}

class _TaxGroupEditorSheetState extends State<_TaxGroupEditorSheet> {
  late final TextEditingController _nameCtrl;
  late final List<int> _selectedIds;
  late bool _isDefault;
  bool _busy = false;
  String? _error;

  bool get _isEdit => widget.existing != null && widget.existing!['id'] != null;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(
      text: widget.existing?['name']?.toString() ?? '',
    );
    _selectedIds = <int>[
      for (final id in (widget.existing?['tax_ids'] as List? ?? const []))
        if (int.tryParse(id.toString()) != null) int.parse(id.toString()),
    ];
    _isDefault = widget.existing?['is_default'] == true;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  Future<void> _delete() async {
    final confirmed = await showAppConfirmDialog(
      context,
      title: 'Delete tax group?',
      message:
          'Delete "${_nameCtrl.text.trim()}"? Existing documents keep their saved tax snapshots.',
      confirmLabel: 'Delete',
      destructive: true,
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final id = int.tryParse(widget.existing!['id'].toString()) ?? 0;
      final res = await MobileParityClient(
        widget.session,
      ).deleteBillingTaxGroup(id);
      if (mounted) Navigator.of(context).pop(res);
    } catch (exception) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = errorText(exception);
        });
      }
    }
  }

  Future<void> _submit() async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Enter a tax group name.');
      return;
    }
    if (_selectedIds.length < 2) {
      setState(() => _error = 'Select at least 2 taxes.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final payload = <String, dynamic>{
        'name': name,
        'tax_ids': _selectedIds,
        'is_default': _isDefault,
      };
      final client = MobileParityClient(widget.session);
      final res = _isEdit
          ? await client.updateBillingTaxGroup(
              int.tryParse(widget.existing!['id'].toString()) ?? 0,
              payload,
            )
          : await client.createBillingTaxGroup(payload);
      if (mounted) Navigator.of(context).pop(res);
    } catch (exception) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = errorText(exception);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => AppSheetFrame(
    title: _isEdit ? 'Edit Tax Group' : 'Add Tax Group',
    subtitle: 'Combine 2 or more existing taxes in application order.',
    icon: Icons.layers_outlined,
    footer: Row(
      spacing: 10,
      children: [
        if (_isEdit)
          OutlinedButton(
            onPressed: _busy ? null : _delete,
            child: const Text('Delete'),
          ),
        Expanded(
          child: FilledButton(
            onPressed: _busy ? null : _submit,
            child: _busy
                ? const SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(_isEdit ? 'Save changes' : 'Create group'),
          ),
        ),
      ],
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        TextField(
          controller: _nameCtrl,
          decoration: const InputDecoration(
            labelText: 'Group name',
            hintText: 'e.g. Combined Sales Tax',
          ),
        ),
        const Text(
          'Select member taxes (minimum 2)',
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
        if (widget.availableTaxes.length < 2)
          Text(
            'Create at least 2 tax rates first to combine them into a tax group.',
            style: Theme.of(context).textTheme.bodySmall,
          )
        else
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final tax in widget.availableTaxes)
                FilterChip(
                  label: Text(
                    tax['label']?.toString() ??
                        tax['name']?.toString() ??
                        'Tax',
                  ),
                  selected: _selectedIds.contains(
                    int.tryParse((tax['id'] ?? tax['value']).toString()),
                  ),
                  onSelected: _busy
                      ? null
                      : (selected) {
                          final id = int.tryParse(
                            (tax['id'] ?? tax['value']).toString(),
                          );
                          if (id == null) return;
                          setState(() {
                            if (selected) {
                              if (!_selectedIds.contains(id)) {
                                _selectedIds.add(id);
                              }
                            } else {
                              _selectedIds.remove(id);
                            }
                          });
                        },
                ),
            ],
          ),
        _SheetSwitchRow(
          label: 'Set as default tax group',
          subtitle: 'Applies this composite group by default.',
          value: _isDefault,
          enabled: !_busy,
          onChanged: (v) => setState(() => _isDefault = v),
        ),
        if (_error != null)
          Text(
            _error!,
            style: TextStyle(
              color: Theme.of(context).colorScheme.error,
              fontSize: 12,
            ),
          ),
      ],
    ),
  );
}

class _PaymentMethodEditorSheet extends StatefulWidget {
  const _PaymentMethodEditorSheet({required this.session, this.existing});

  final Session session;
  final Json? existing;

  @override
  State<_PaymentMethodEditorSheet> createState() =>
      _PaymentMethodEditorSheetState();
}

class _PaymentMethodEditorSheetState extends State<_PaymentMethodEditorSheet> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _instrCtrl;
  bool _busy = false;
  String? _error;

  bool get _isEdit => widget.existing != null && widget.existing!['id'] != null;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(
      text: widget.existing?['name']?.toString() ?? '',
    );
    _instrCtrl = TextEditingController(
      text: widget.existing?['instructions']?.toString() ?? '',
    );
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _instrCtrl.dispose();
    super.dispose();
  }

  Future<void> _delete() async {
    final confirmed = await showAppConfirmDialog(
      context,
      title: 'Delete payment method?',
      message: 'Delete "${_nameCtrl.text.trim()}"?',
      confirmLabel: 'Delete',
      destructive: true,
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final id = int.tryParse(widget.existing!['id'].toString()) ?? 0;
      final res = await MobileParityClient(
        widget.session,
      ).deleteBillingPaymentMethod(id);
      if (mounted) Navigator.of(context).pop(res);
    } catch (exception) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = errorText(exception);
        });
      }
    }
  }

  Future<void> _submit() async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Enter a payment method name.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final payload = <String, dynamic>{
        'name': name,
        'instructions': _instrCtrl.text.trim(),
      };
      final client = MobileParityClient(widget.session);
      final res = _isEdit
          ? await client.updateBillingPaymentMethod(
              int.tryParse(widget.existing!['id'].toString()) ?? 0,
              payload,
            )
          : await client.createBillingPaymentMethod(payload);
      if (mounted) Navigator.of(context).pop(res);
    } catch (exception) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = errorText(exception);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => AppSheetFrame(
    title: _isEdit ? 'Edit Payment Method' : 'Add Payment Method',
    subtitle: 'Payment methods available across invoices and receipts.',
    icon: Icons.payments_outlined,
    footer: Row(
      spacing: 10,
      children: [
        if (_isEdit)
          OutlinedButton(
            onPressed: _busy ? null : _delete,
            child: const Text('Delete'),
          ),
        Expanded(
          child: FilledButton(
            onPressed: _busy ? null : _submit,
            child: _busy
                ? const SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(_isEdit ? 'Save changes' : 'Add method'),
          ),
        ),
      ],
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        TextField(
          controller: _nameCtrl,
          decoration: const InputDecoration(
            labelText: 'Method name',
            hintText: 'e.g. Bank Transfer, Card, Cash',
          ),
        ),
        TextField(
          controller: _instrCtrl,
          maxLines: 3,
          minLines: 2,
          decoration: const InputDecoration(
            labelText: 'Payment instructions (optional)',
            hintText: 'Account or remittance details...',
          ),
        ),
        if (_error != null)
          Text(
            _error!,
            style: TextStyle(
              color: Theme.of(context).colorScheme.error,
              fontSize: 12,
            ),
          ),
      ],
    ),
  );
}

class _PaymentTermEditorSheet extends StatefulWidget {
  const _PaymentTermEditorSheet({required this.session});

  final Session session;

  @override
  State<_PaymentTermEditorSheet> createState() =>
      _PaymentTermEditorSheetState();
}

class _PaymentTermEditorSheetState extends State<_PaymentTermEditorSheet> {
  final TextEditingController _nameCtrl = TextEditingController();
  final TextEditingController _daysCtrl = TextEditingController(text: '30');
  bool _setDefault = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _daysCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final name = _nameCtrl.text.trim();
    final days = int.tryParse(_daysCtrl.text.trim());
    if (name.isEmpty) {
      setState(() => _error = 'Enter a term name.');
      return;
    }
    if (days == null || days < 0) {
      setState(() => _error = 'Enter number of days (0 or higher).');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final res = await MobileParityClient(widget.session)
          .createBillingPaymentTerm({
            'name': name,
            'days': days,
            'is_default': _setDefault,
          });
      if (mounted) Navigator.of(context).pop(res);
    } catch (exception) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = errorText(exception);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => AppSheetFrame(
    title: 'Add Custom Payment Term',
    subtitle: 'Define due-date terms such as Net 90 or Due in 7 days.',
    icon: Icons.event_repeat_outlined,
    footer: FilledButton(
      onPressed: _busy ? null : _submit,
      child: _busy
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
          controller: _nameCtrl,
          decoration: const InputDecoration(
            labelText: 'Term name',
            hintText: 'e.g. Net 90',
          ),
        ),
        TextField(
          controller: _daysCtrl,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            labelText: 'Number of days',
            hintText: 'e.g. 90',
          ),
        ),
        _SheetSwitchRow(
          label: 'Set as default payment term',
          value: _setDefault,
          enabled: !_busy,
          onChanged: (v) => setState(() => _setDefault = v),
        ),
        if (_error != null)
          Text(
            _error!,
            style: TextStyle(
              color: Theme.of(context).colorScheme.error,
              fontSize: 12,
            ),
          ),
      ],
    ),
  );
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
