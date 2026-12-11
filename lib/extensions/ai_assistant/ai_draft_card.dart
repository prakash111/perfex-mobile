import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/extension_registry.dart';
import '../../core/module_visibility.dart';
import '../../app/quote_wizard_screen.dart';
import '../../shared/formatters.dart';
import '../../shared/surfaces.dart';
import '../../shared/widgets.dart';
import 'ai_client.dart';
import 'ai_models.dart';
import '../../i18n/app_strings.dart';

class AiDraftReviewCard extends StatefulWidget {
  const AiDraftReviewCard({
    required this.draft,
    required this.client,
    required this.canCreate,
    this.generationId,
    this.prompt,
    this.host,
    this.onUpdated,
    super.key,
  });

  final AiDraft draft;
  final AiAssistantClient client;
  final bool canCreate;
  final int? generationId;
  final String? prompt;
  final ExtensionHostContext? host;
  final ValueChanged<AiDraft>? onUpdated;

  @override
  State<AiDraftReviewCard> createState() => _AiDraftReviewCardState();
}

class _AiDraftReviewCardState extends State<AiDraftReviewCard> {
  late AiDraft _draft = widget.draft;
  late final String _idempotencyKey =
      'ai_${DateTime.now().microsecondsSinceEpoch}_${widget.draft.resourceType}_${widget.draft.hashCode}';

  bool _creating = false;
  bool _loadingLookups = false;
  String? _error;
  AiJson _lookups = const {};

  @override
  void didUpdateWidget(covariant AiDraftReviewCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.draft != widget.draft) {
      _draft = widget.draft;
    }
  }

  @override
  void initState() {
    super.initState();
    _loadLookups();
  }

  Future<void> _loadLookups() async {
    setState(() => _loadingLookups = true);
    try {
      final data = await widget.client.fetchLookups();
      if (mounted) setState(() => _lookups = data);
    } catch (_) {
      // Card can still edit and submit existing IDs if lookup refresh fails.
    } finally {
      if (mounted) setState(() => _loadingLookups = false);
    }
  }

  void _updateField(String key, dynamic value) {
    final nextFields = AiJson.from(_draft.fields)..[key] = value;
    final next = _draft.copyWith(
      fields: nextFields,
      validationErrors: const [],
    );
    setState(() {
      _draft = next;
      _error = null;
    });
    widget.onUpdated?.call(next);
  }

  Future<void> _pickBillingCustomer() async {
    final visibility = widget.client.session.moduleVisibility;
    final types = [
      if (visibility.isVisible('companies', ModuleSection.any)) 'companies',
      if (visibility.isVisible('contacts', ModuleSection.any)) 'contacts',
    ];
    if (types.isEmpty) return;
    final matches = await showModalBottomSheet<AiJson>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (ctx) => _LookupPickerSheet(
        client: widget.client,
        title: tr('Select customer or contact'),
        resourceTypes: types,
      ),
    );
    if (matches == null || !mounted) return;
    _updateField('billing_party', {
      'type': matches['resource_type'] == 'contacts' ? 'contact' : 'company',
      'id': matches['id'],
      'name': matches['label'],
    });
  }

  Future<void> _createRecord() async {
    if (_creating || _draft.isCreated || _draft.discarded) return;
    setState(() {
      _creating = true;
      _error = null;
    });

    try {
      final result = await widget.client.createRecord(
        resourceType: _draft.resourceType,
        fields: _draft.fields,
        idempotencyKey: _idempotencyKey,
        generationId: widget.generationId,
        prompt: widget.prompt,
      );
      if (!mounted) return;
      final createdId = (result['id'] as num?)?.toInt();
      final createdNumber = DocumentNumberFormatter.format(
        result,
        fallbackLabel: createdId != null ? '#$createdId' : 'Created',
      );
      final next = _draft.copyWith(
        createdRecordId: createdId,
        createdRecordNumber: createdNumber,
      );
      setState(() => _draft = next);
      widget.onUpdated?.call(next);
      toast(
        context,
        tr('Created {0} {1}', [
          _draft.title.replaceFirst("Draft ", ""),
          createdNumber,
        ]),
      );
    } catch (err) {
      if (!mounted) return;
      setState(() => _error = aiErrorMessage(err));
    } finally {
      if (mounted) setState(() => _creating = false);
    }
  }

  Future<void> _editInForm() async {
    if (_draft.resourceType == 'documents') {
      final session = widget.host?.session ?? widget.client.session;
      final saved = await openQuoteWizard(
        context,
        session,
        initialType: _draft.fields['type']?.toString() ?? 'quote',
        initialPrefill: AiJson.from(_draft.fields),
        lockBillingParty: false,
      );
      if (saved != null && mounted) {
        final createdId = (saved['id'] as num?)?.toInt();
        final createdNumber = DocumentNumberFormatter.format(
          saved,
          fallbackLabel: createdId != null ? '#$createdId' : 'Created',
        );
        final next = _draft.copyWith(
          createdRecordId: createdId,
          createdRecordNumber: createdNumber,
        );
        setState(() => _draft = next);
        widget.onUpdated?.call(next);
        toast(context, tr('Created {0}', [createdNumber]));
      }
      return;
    }
    final openForm =
        widget.host?.openForm ??
        ((res, {prefill = const {}, initialStep = 0}) async {
          final actions = AppExtensionRegistry.instance.hostActions;
          if (actions != null) {
            await actions.openForm(
              context,
              res,
              prefill: prefill,
              initialStep: initialStep,
            );
          }
        });
    await openForm(
      _draft.resourceType,
      prefill: AiJson.from(_draft.fields),
      initialStep: 0,
    );
  }

  void _discard() {
    final next = _draft.copyWith(discarded: true);
    setState(() => _draft = next);
    widget.onUpdated?.call(next);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    if (_draft.discarded) {
      return Surface(
        child: Row(
          children: [
            Icon(
              Icons.delete_outline,
              color: colors.onSurfaceVariant,
              size: 18,
            ),
            const SizedBox(width: 8),
            Text(
              tr('{0} discarded', [_draft.title]),
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ],
        ),
      );
    }

    if (_draft.isCreated) {
      return Surface(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 10,
          children: [
            Row(
              spacing: 8,
              children: [
                Icon(Icons.check_circle_outline, color: colors.primary),
                Expanded(
                  child: Text(
                    tr('Created {0}', [
                      _draft.createdRecordNumber ??
                          "#${_draft.createdRecordId}",
                    ]),
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
            SizedBox(
              height: 44,
              child: FilledButton.icon(
                onPressed: () {
                  final open =
                      widget.host?.openRecord ??
                      (AppExtensionRegistry.instance.hostActions == null
                          ? null
                          : (res, id) => AppExtensionRegistry
                                .instance
                                .hostActions!
                                .openRecord(context, res, id));
                  open?.call(_draft.resourceType, _draft.createdRecordId);
                },
                icon: const Icon(Icons.open_in_new),
                label: Text(tr('Open')),
              ),
            ),
          ],
        ),
      );
    }

    final paymentMethods = (_lookups['payment_methods'] as List? ?? const [])
        .whereType<Map>()
        .toList();
    final availableTaxes = (_lookups['taxes'] as List? ?? const [])
        .whereType<Map>()
        .toList();
    final selectedPmIds = {
      for (final id
          in (_draft.fields['allowed_payment_modes'] as List? ?? const []))
        int.tryParse(id.toString()),
    }.whereType<int>().toSet();

    final billingParty = _draft.fields['billing_party'] is Map
        ? _draft.fields['billing_party'] as Map
        : null;
    final items = (_draft.fields['line_items'] as List? ?? const [])
        .whereType<Map>()
        .map((m) => AiJson.from(m))
        .toList();
    final currency =
        _draft.fields['currency']?.toString() ??
        _lookups['currency']?.toString() ??
        'USD';

    return Surface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          Row(
            spacing: 8,
            children: [
              Icon(Icons.auto_awesome, color: colors.primary, size: 18),
              Expanded(
                child: Text(
                  _draft.title,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              if (_loadingLookups)
                const SizedBox.square(
                  dimension: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
            ],
          ),

          if (_draft.duplicates.isNotEmpty)
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: colors.errorContainer.withValues(alpha: .35),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: colors.error.withValues(alpha: .5)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 6,
                children: [
                  Text(
                    tr('Possible existing record found'),
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: colors.error,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  for (final dup in _draft.duplicates)
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${dup['label']} (${dup['reason'] ?? 'match'})',
                            style: theme.textTheme.bodySmall,
                          ),
                        ),
                        TextButton(
                          onPressed: () {
                            final open =
                                widget.host?.openRecord ??
                                (AppExtensionRegistry.instance.hostActions ==
                                        null
                                    ? null
                                    : (res, id) => AppExtensionRegistry
                                          .instance
                                          .hostActions!
                                          .openRecord(context, res, id));
                            open?.call(
                              dup['resource_type']?.toString() ??
                                  _draft.resourceType,
                              dup['id'],
                            );
                          },
                          child: Text(tr('Open')),
                        ),
                      ],
                    ),
                ],
              ),
            ),

          if ([
            'invoices',
            'documents',
            'projects',
          ].contains(_draft.resourceType))
            InkWell(
              onTap: _pickBillingCustomer,
              borderRadius: BorderRadius.circular(12),
              child: InputDecorator(
                decoration: InputDecoration(
                  labelText: tr('Customer'),
                  suffixIcon: const Icon(Icons.search),
                ),
                child: Text(
                  billingParty?['name']?.toString() ??
                      (billingParty?['id'] != null
                          ? '${billingParty!['type'] ?? 'company'} #${billingParty['id']}'
                          : tr('Tap to select customer')),
                ),
              ),
            ),

          for (final spec in _editableTextFields(_draft.resourceType))
            TextFormField(
              key: ValueKey(
                'draft_${_draft.resourceType}_${spec.$1}_${_draft.fields[spec.$1]}',
              ),
              initialValue: _draft.fields[spec.$1]?.toString() ?? '',
              decoration: InputDecoration(labelText: spec.$2),
              maxLines: spec.$3 ? 3 : 1,
              onChanged: (v) => _updateField(spec.$1, v),
            ),

          if (_draft.resourceType == 'invoices' &&
              paymentMethods.isNotEmpty) ...[
            Text(tr('Payment methods'), style: theme.textTheme.labelLarge),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final pm in paymentMethods)
                  FilterChip(
                    label: Text(pm['name']?.toString() ?? ''),
                    selected: selectedPmIds.contains(
                      (pm['id'] as num?)?.toInt(),
                    ),
                    onSelected: (checked) {
                      final id = (pm['id'] as num?)?.toInt();
                      if (id == null) return;
                      final next = {...selectedPmIds};
                      if (checked) {
                        next.add(id);
                      } else {
                        next.remove(id);
                      }
                      _updateField('allowed_payment_modes', next.toList());
                    },
                  ),
              ],
            ),
          ],

          if (items.isNotEmpty) ...[
            Text(
              tr('Line items ({0})', [currency]),
              style: theme.textTheme.labelLarge,
            ),
            for (final (idx, item) in items.indexed)
              _DraftLineItemTile(
                index: idx,
                item: item,
                currency: currency,
                availableTaxes: availableTaxes,
                onChanged: (updated) {
                  final nextItems = [...items];
                  nextItems[idx] = updated;
                  _updateField('line_items', nextItems);
                },
              ),
          ],

          if (_draft.validationErrors.isNotEmpty || _error != null)
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: colors.errorContainer.withValues(alpha: .35),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                _error ?? _draft.validationErrors.join('\n'),
                style: TextStyle(color: colors.error, fontSize: 12.5),
              ),
            ),

          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (!widget.client.session.moduleVisibility.isVisible(
                    _draft.resourceType,
                    ModuleSection.any,
                  ) ||
                  !widget.client.session.moduleVisibility.isVisible(
                    _draft.resourceType,
                    ModuleSection.ai,
                  ) ||
                  !widget.client.session.moduleVisibility.isVisible(
                    _draft.resourceType,
                    ModuleSection.quickCreate,
                  ))
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Text(
                    tr('This record type is hidden in Mobile Menu settings.'),
                    style: TextStyle(color: colors.onSurfaceVariant),
                  ),
                )
              else if (_draft.resourceType == 'documents')
                SizedBox(
                  height: 44,
                  child: FilledButton.icon(
                    onPressed: (widget.canCreate && !_creating)
                        ? _editInForm
                        : null,
                    icon: const Icon(Icons.rate_review_outlined),
                    label: Text(tr('Review in Quote Wizard')),
                  ),
                )
              else ...[
                SizedBox(
                  height: 44,
                  child: FilledButton.icon(
                    onPressed: widget.canCreate && !_creating
                        ? _createRecord
                        : null,
                    icon: _creating
                        ? const SizedBox.square(
                            dimension: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.check),
                    label: Text(tr('Create')),
                  ),
                ),
                SizedBox(
                  height: 44,
                  child: OutlinedButton.icon(
                    onPressed: _creating ? null : _editInForm,
                    icon: const Icon(Icons.edit_outlined),
                    label: Text(tr('Edit in form')),
                  ),
                ),
              ],
              SizedBox(
                height: 44,
                child: TextButton(
                  onPressed: _creating ? null : _discard,
                  child: Text(tr('Discard')),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  List<(String, String, bool)> _editableTextFields(String resource) =>
      switch (resource) {
        'invoices' => const [
          ('invoice_date', 'Invoice date (YYYY-MM-DD)', false),
          ('due_date', 'Due date (YYYY-MM-DD)', false),
          ('customer_notes', 'Customer notes', true),
        ],
        'documents' => const [
          ('document_date', 'Date (YYYY-MM-DD)', false),
          ('expiry_date', 'Expiry date (YYYY-MM-DD)', false),
          ('customer_notes', 'Customer notes', true),
        ],
        'contacts' => const [
          ('first_name', 'First name', false),
          ('last_name', 'Last name', false),
          ('email', 'Email', false),
          ('phone', 'Phone', false),
          ('job_title', 'Job title', false),
        ],
        'companies' => const [
          ('name', 'Company name', false),
          ('email', 'Email', false),
          ('vat_number', 'VAT / Tax ID', false),
          ('city', 'City', false),
        ],
        'leads' => const [
          ('first_name', 'First name', false),
          ('last_name', 'Last name', false),
          ('company', 'Company', false),
          ('email', 'Email', false),
          ('phone', 'Phone', false),
          ('description', 'Description', true),
        ],
        'tasks' => const [
          ('title', 'Title', false),
          ('priority', 'Priority (low/medium/high/urgent)', false),
          ('description', 'Description', true),
        ],
        'deals' => const [
          ('title', 'Deal title', false),
          ('expected_close_date', 'Expected close date (YYYY-MM-DD)', false),
        ],
        'projects' => const [
          ('name', 'Project name', false),
          ('status', 'Status', false),
          ('start_date', 'Start date (YYYY-MM-DD)', false),
          ('due_date', 'Due date (YYYY-MM-DD)', false),
          ('description', 'Description', true),
        ],
        'tickets' => const [
          ('subject', 'Subject', false),
          ('priority', 'Priority (low/medium/high/urgent)', false),
        ],
        _ => const [],
      };
}

class _DraftLineItemTile extends StatelessWidget {
  const _DraftLineItemTile({
    required this.index,
    required this.item,
    required this.currency,
    required this.availableTaxes,
    required this.onChanged,
  });

  final int index;
  final AiJson item;
  final String currency;
  final List<Map> availableTaxes;
  final ValueChanged<AiJson> onChanged;

  @override
  Widget build(BuildContext context) {
    final qty = num.tryParse(item['quantity']?.toString() ?? '1') ?? 1;
    final price = num.tryParse(item['unit_price']?.toString() ?? '0') ?? 0;
    final taxes = (item['taxes'] as List? ?? const [])
        .whereType<Map>()
        .toList();
    final lineSub = qty * price;
    final taxTotal = taxes.fold<double>(0, (sum, t) {
      final rate = num.tryParse(t['rate']?.toString() ?? '0') ?? 0;
      return sum +
          (t['type'] == 'fixed' ? rate.toDouble() : lineSub * rate / 100);
    });
    final fmt = NumberFormat.simpleCurrency(name: currency);

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          Row(
            children: [
              Expanded(
                child: TextFormField(
                  initialValue: item['name']?.toString() ?? '',
                  decoration: InputDecoration(
                    labelText: tr('Item {0}', [index + 1]),
                  ),
                  onChanged: (v) => onChanged({...item, 'name': v}),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                fmt.format(lineSub + taxTotal),
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ],
          ),
          Row(
            spacing: 8,
            children: [
              Expanded(
                child: TextFormField(
                  initialValue: qty.toString(),
                  decoration: InputDecoration(labelText: tr('Qty')),
                  keyboardType: TextInputType.number,
                  onChanged: (v) =>
                      onChanged({...item, 'quantity': num.tryParse(v) ?? 1}),
                ),
              ),
              Expanded(
                child: TextFormField(
                  initialValue: price.toString(),
                  decoration: InputDecoration(labelText: tr('Unit price')),
                  keyboardType: TextInputType.number,
                  onChanged: (v) =>
                      onChanged({...item, 'unit_price': num.tryParse(v) ?? 0}),
                ),
              ),
            ],
          ),
          if (availableTaxes.isNotEmpty)
            Wrap(
              spacing: 6,
              children: [
                for (final tax in availableTaxes)
                  FilterChip(
                    label: Text(
                      '${tax['name']} — ${tax['rate']}${tax['type'] == 'fixed' ? '' : '%'}',
                    ),
                    selected: taxes.any(
                      (t) =>
                          t['tax_id']?.toString() == tax['id']?.toString() ||
                          t['name'] == tax['name'],
                    ),
                    onSelected: (selected) {
                      final nextTaxes = [...taxes];
                      if (selected) {
                        nextTaxes.add({
                          'tax_id': tax['id'],
                          'name': tax['name'],
                          'rate': tax['rate'],
                          'type': tax['type'] ?? 'percentage',
                          'is_compound': tax['is_compound'] ?? false,
                          'order': nextTaxes.length,
                          'role': tax['role'] ?? 'charged',
                          'classification': tax['classification'],
                          'metadata': null,
                        });
                      } else {
                        nextTaxes.removeWhere(
                          (t) =>
                              t['tax_id']?.toString() ==
                                  tax['id']?.toString() ||
                              t['name'] == tax['name'],
                        );
                      }
                      onChanged({...item, 'taxes': nextTaxes});
                    },
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

class _LookupPickerSheet extends StatefulWidget {
  const _LookupPickerSheet({
    required this.client,
    required this.title,
    required this.resourceTypes,
  });

  final AiAssistantClient client;
  final String title;
  final List<String> resourceTypes;

  @override
  State<_LookupPickerSheet> createState() => _LookupPickerSheetState();
}

class _LookupPickerSheetState extends State<_LookupPickerSheet> {
  final _controller = TextEditingController();
  late String _type = widget.resourceTypes.first;
  List<AiJson> _rows = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final res = await widget.client.fetchLookups(
        resourceType: _type,
        search: _controller.text,
      );
      if (mounted) {
        setState(() {
          _rows = (res['results'] as List? ?? const [])
              .whereType<Map>()
              .map((m) => AiJson.from(m))
              .toList();
        });
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        0,
        16,
        24 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: SizedBox(
        height: 440,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 10,
          children: [
            Text(widget.title, style: Theme.of(context).textTheme.titleLarge),
            if (widget.resourceTypes.length > 1)
              Wrap(
                spacing: 8,
                children: [
                  for (final t in widget.resourceTypes)
                    ChoiceChip(
                      label: Text(
                        t == 'companies' ? tr('Companies') : tr('Contacts'),
                      ),
                      selected: _type == t,
                      onSelected: (_) {
                        setState(() => _type = t);
                        _load();
                      },
                    ),
                ],
              ),
            TextField(
              controller: _controller,
              decoration: InputDecoration(
                hintText: tr('Search…'),
                prefixIcon: const Icon(Icons.search),
              ),
              onSubmitted: (_) => _load(),
              onChanged: (_) => _load(),
            ),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _rows.isEmpty
                  ? Center(child: Text(tr('No matches found.')))
                  : ListView.builder(
                      itemCount: _rows.length,
                      itemBuilder: (_, idx) {
                        final r = _rows[idx];
                        return ListTile(
                          title: Text(r['label']?.toString() ?? ''),
                          subtitle: r['email'] != null
                              ? Text(r['email'].toString())
                              : null,
                          onTap: () => Navigator.of(context).pop(r),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
