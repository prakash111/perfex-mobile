import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import '../core/session.dart';
import '../data/repository.dart';
import '../shared/widgets.dart';
import '../shared/form_wizard.dart';
import '../shared/record_inputs.dart';
import '../shared/surfaces.dart';

bool visible(Json field, Map values) {
  final rules = field['visible_when'] as Map? ?? {};
  return rules.entries.every(
    (e) => (e.value as List).any(
      (x) => x.toString() == optionValue(values[e.key])?.toString(),
    ),
  );
}

List<Json> childrenOf(Json f) => (f['properties'] as List? ?? []).cast<Json>();
dynamic inputValue(Json f, dynamic v) {
  if (v == null) return null;
  if (f['attribute'] == 'tags') return tagPayload(v);
  if (f['type'] == 'object' && v is Map && childrenOf(f).isNotEmpty) {
    return schemaValues(childrenOf(f), v);
  }
  if (f['type'] == 'list' && v is List) {
    return [
      for (final item in v)
        if (f['attribute'] != 'taxes' ||
            (item is Map && (item['id'] != null || item['rate'] != null)))
          inputValue(f['items'] ?? {}, item),
    ];
  }
  if ((['reference', 'select'].contains(f['type']) ||
          ['country', 'locale'].contains(f['format'])) &&
      v is Map) {
    return v['value'] ?? v['id'];
  }
  return v;
}

Json schemaValues(List<Json> fields, Map values) => {
  for (final f in fields)
    if (f['read_only'] != true &&
        visible(f, values) &&
        values.containsKey(f['attribute']))
      f['attribute'] as String: inputValue(f, values[f['attribute']]),
};

class RecordForm extends StatefulWidget {
  const RecordForm(
    this.repo,
    this.fields,
    this.row, {
    this.resourceLabel,
    this.prefill = const {},
    this.embedded = false,
    this.initialStep = 0,
    super.key,
  });
  final String? resourceLabel;
  final bool embedded;
  final int initialStep;
  final Json prefill;
  final GenericResourceRepository repo;
  final List<Json> fields;
  final Json? row;
  @override
  State<RecordForm> createState() => _FormState();
}

class _FormState extends State<RecordForm> {
  late final original = schemaValues(widget.fields, widget.row ?? {});
  late final Json values = jsonDecode(
    jsonEncode({
      if (creating && contact && session.bootstrap['staff'] != null)
        'user_id': session.bootstrap['staff'],
      ...?widget.row,
      ...widget.prefill,
    }),
  );
  late final sections = formSections();
  late final forms = [for (final _ in sections) GlobalKey<FormState>()];
  late final session = widget.repo.api.session;
  late final cache = session.cache;
  late final epoch = session.epoch;
  String get draftKey =>
      'draft/${widget.repo.name}/${widget.row?['id'] ?? (widget.prefill.isEmpty ? 'create' : jsonEncode(schemaValues(widget.fields, widget.prefill)))}';
  bool get contact => widget.repo.name == 'contacts';
  bool get drafts => true;
  bool get creating => widget.row == null;
  bool get invoice => widget.repo.name == 'invoices';
  bool dirty = false;
  bool closing = false;
  bool prompting = false;
  bool draftFailed = false;
  bool busy = false;
  int revision = 0;
  late int step = widget.initialStep.clamp(0, sections.length - 1);
  Timer? autosave, totalsTimer;
  Json? confirmedTotals;
  String? totalsRequestKey;
  int totalsRequestVersion = 0;
  final scroll = ScrollController();
  Json errors = {};
  final fieldAnchors = <String, GlobalKey>{};
  String? persistedId;
  Json invoiceOptions = {};
  final groupTaxes = <String, List<Map>>{};

  @override
  void initState() {
    super.initState();
    if (drafts && cache != null) unawaited(restoreDraft());
    if (invoice) {
      unawaited(loadInvoiceOptions());
      queueTotals();
    }
  }

  @override
  void dispose() {
    autosave?.cancel();
    totalsTimer?.cancel();
    if (drafts && dirty && !closing) unawaited(writeDraft());
    scroll.dispose();
    super.dispose();
  }

  Future<void> restoreDraft() async {
    try {
      final draft = await serialized(session, () => cache!.read(draftKey));
      if (!mounted || dirty || session.epoch != epoch || draft is! Map) return;
      setState(() {
        values.addAll(Json.from(draft));
        dirty = true;
        revision++;
      });
      if (invoice) queueTotals();
    } catch (_) {
      if (mounted) setState(() => draftFailed = true);
    }
  }

  Future<bool> writeDraft({bool clear = false}) async {
    autosave?.cancel();
    if (cache == null || session.epoch != epoch) return false;
    try {
      final snapshot = clear ? null : jsonDecode(jsonEncode(values));
      await serialized(session, () async {
        if (session.epoch != epoch) throw StateError('Session changed');
        await cache!.put(draftKey, snapshot);
      });
      if (mounted && draftFailed) setState(() => draftFailed = false);
      return true;
    } catch (_) {
      if (mounted) setState(() => draftFailed = true);
      return false;
    }
  }

  void changed() {
    setState(() => dirty = true);
    if (invoice) queueTotals();
    if (drafts) {
      autosave?.cancel();
      autosave = Timer(
        const Duration(milliseconds: 550),
        () => unawaited(writeDraft()),
      );
    }
  }

  void showStep(int index, {bool revealError = false}) {
    FocusScope.of(context).unfocus();
    HapticFeedback.selectionClick();
    setState(() => step = index);
    if (scroll.hasClients) scroll.jumpTo(0);
    if (revealError) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final root = forms[index].currentContext;
        BuildContext? target = errors.keys
            .map((path) => fieldAnchors[path]?.currentContext)
            .whereType<BuildContext>()
            .firstOrNull;
        void find(Element element) {
          if (target != null) return;
          if (element is StatefulElement &&
              element.state is FormFieldState &&
              (element.state as FormFieldState).hasError) {
            target = element;
          } else {
            element.visitChildElements(find);
          }
        }

        root?.visitChildElements(find);
        if (target != null) {
          unawaited(Scrollable.ensureVisible(target!, alignment: .16));
        }
      });
    }
  }

  void finish(Object result) {
    setState(() => closing = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.of(context).pop(result);
    });
  }

  Future<void> leave() async {
    if (busy || prompting) return;
    if (!dirty) {
      finish(false);
      return;
    }
    prompting = true;
    final choice = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(drafts ? 'Leave this draft?' : 'Discard these changes?'),
        content: Text(
          drafts
              ? 'Keep the draft to return to it later, or discard it.'
              : 'Your unsaved changes will be lost.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Keep editing'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, 'discard'),
            child: const Text('Discard'),
          ),
          if (drafts)
            FilledButton(
              onPressed: () => Navigator.pop(context, 'keep'),
              child: const Text('Keep draft'),
            ),
        ],
      ),
    );
    prompting = false;
    if (!mounted || choice == null) return;
    if (drafts &&
        cache != null &&
        !await writeDraft(clear: choice == 'discard')) {
      if (mounted) toast(context, 'Couldn’t update the draft on this device.');
      return;
    }
    if (!mounted) return;
    if (drafts && cache == null && choice == 'keep') {
      toast(context, 'Draft storage is unavailable.');
      return;
    }
    dirty = false;
    finish(false);
  }

  Future<void> save({bool send = false}) async {
    for (final (index, key) in forms.indexed) {
      if (key.currentState?.validate() == false) {
        showStep(index, revealError: true);
        return;
      }
    }
    FocusScope.of(context).unfocus();
    setState(() {
      busy = true;
      errors = {};
    });
    try {
      final body = schemaValues(widget.fields, values);
      if (!creating) {
        body.removeWhere((k, v) => jsonEncode(original[k]) == jsonEncode(v));
      }
      if (body.isNotEmpty || creating) {
        persistedId = await widget.repo.save(
          body,
          id: persistedId ?? widget.row?['id']?.toString(),
        );
      }
      if (send) {
        final id = persistedId ?? widget.row?['id']?.toString();
        if (id == null || session.offline) {
          throw const FormatException('Invoice saved. Connect to send it.');
        }
        if (!mounted) return;
        final recipients = await invoiceRecipients(id);
        if (recipients != null) {
          await session.call(
            'flutter/v1/invoices/${Uri.encodeComponent(id)}/send',
            method: 'POST',
            data: {'recipients': recipients, 'attach_pdf': true},
          );
        }
      }
      if (drafts) await writeDraft(clear: true);
      dirty = false;
      if (mounted) finish(true);
    } catch (e) {
      if (mounted) {
        if (e is DioException && e.response?.data is Map) {
          errors = Map.from(e.response?.data['errors'] ?? {});
          final names = errors.keys.map((key) => key.split('.').first).toSet();
          final invalid = sections.indexWhere(
            (section) =>
                section.$2.any((field) => names.contains(field['attribute'])),
          );
          if (invalid >= 0) showStep(invalid, revealError: true);
        }
        toast(context, errorText(e));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<List<String>?> invoiceRecipients(String id) async {
    final response =
        await session.call(
              'flutter/v1/invoices/${Uri.encodeComponent(id)}/recipients',
            )
            as Json;
    if (!mounted) return null;
    final rows = (response['recipients'] as List? ?? [])
        .whereType<Json>()
        .toList();
    if (rows.isEmpty) {
      toast(context, 'Invoice saved. The customer has no billing email.');
      return null;
    }
    final selected = <String>{};
    if (rows.length == 1) selected.add(rows.single['email'].toString());
    return showDialog<List<String>>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: const Text('Send invoice'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final row in rows)
                  CheckboxListTile(
                    title: Text((row['label'] ?? row['email']).toString()),
                    subtitle: Text(row['email'].toString()),
                    value: selected.contains(row['email']),
                    onChanged: (checked) => update(() {
                      final email = row['email'].toString();
                      if (checked == true) {
                        selected.add(email);
                      } else {
                        selected.remove(email);
                      }
                    }),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Keep invoice'),
            ),
            FilledButton(
              onPressed: selected.isEmpty
                  ? null
                  : () => Navigator.pop(context, selected.toList()),
              child: const Text('Send invoice'),
            ),
          ],
        ),
      ),
    );
  }

  void queueTotals() {
    double? number(Object? value) => double.tryParse(value?.toString() ?? '');
    final rows =
        (values['line_items'] as List? ?? values['items'] as List? ?? const [])
            .whereType<Map>();
    final items = [
      for (final row in rows)
        if (number(row['quantity']) != null &&
            number(row['unit_price']) != null)
          {
            'quantity': number(row['quantity']),
            'unit_price': number(row['unit_price']),
            'discount_type': optionValue(row['discount_type']),
            'discount_value': number(row['discount_value']),
            'tax_group_id': optionValue(row['tax_group_id']),
            'taxes': [
              for (final tax
                  in (row['taxes'] as List? ?? const []).whereType<Map>())
                if (tax['name'] is String && number(tax['rate']) != null)
                  {
                    'name': tax['name'],
                    'rate': number(tax['rate']),
                    'type': optionValue(tax['type']),
                    'order': tax['order'],
                    'role': optionValue(tax['role']),
                    'is_compound': tax['is_compound'] == true,
                  },
            ],
          },
    ];
    final payload = <String, dynamic>{
      'currency':
          optionValue(values['currency']) ?? session.bootstrap['currency'],
      'tax_type': optionValue(values['tax_type']),
      'discount_type': optionValue(values['discount_type']),
      'items': items,
    };
    final key = jsonEncode(payload);
    if (key == totalsRequestKey) return;
    totalsTimer?.cancel();
    totalsRequestKey = key;
    final request = ++totalsRequestVersion;
    confirmedTotals = null;
    if (items.isEmpty || session.offline) return;

    totalsTimer = Timer(const Duration(milliseconds: 500), () async {
      try {
        final result =
            await session.call(
                  'flutter/v1/invoice-totals',
                  method: 'POST',
                  data: payload,
                )
                as Json;
        if (!mounted ||
            request != totalsRequestVersion ||
            session.epoch != epoch) {
          return;
        }
        setState(() => confirmedTotals = result);
      } catch (_) {
        // The local estimate remains visible if the preview request fails.
      }
    });
  }

  Future<void> loadInvoiceOptions() async {
    try {
      final data =
          await session.call('flutter/v1/invoice-form-options') as Json;
      if (!mounted) return;
      setState(() {
        invoiceOptions = data;
        for (final group
            in (data['tax_groups'] as List? ?? []).whereType<Json>()) {
          groupTaxes[group['id'].toString()] = (group['taxes'] as List? ?? [])
              .whereType<Map>()
              .toList();
        }
      });
    } catch (_) {
      // Existing connector versions can still save the original form schema.
    }
  }

  Future<void> insertTerms() async {
    if (invoiceOptions.isEmpty) await loadInvoiceOptions();
    if (!mounted) return;
    if (invoiceOptions['terms'] case final String terms when terms.isNotEmpty) {
      values['terms'] = terms;
      revision++;
      changed();
    } else {
      toast(
        context,
        invoiceOptions.isEmpty
            ? 'Could not load saved invoice terms.'
            : 'No invoice terms template is configured.',
      );
    }
  }

  void nextStep() {
    if (busy || forms[step].currentState?.validate() != true) return;
    if (widget.embedded && invoice && step == 0) {
      unawaited(promoteInvoice());
    } else if (step + 1 < sections.length) {
      showStep(step + 1);
    }
  }

  Future<void> promoteInvoice() async {
    setState(() => busy = true);
    await writeDraft();
    if (mounted) finish(Json.from(values));
  }

  Widget repeatedField(
    Json schema,
    List<dynamic> items,
    int index,
    ValueChanged<dynamic> change,
    String path,
  ) => field(
    schema['items'],
    items[index],
    (value) {
      items[index] = value;
      change(items);
    },
    '$path.$index',
    {},
    [],
  );

  Widget field(
    Json f,
    dynamic value,
    ValueChanged<dynamic> change,
    String path,
    Map siblings,
    List<Json> schema,
  ) {
    final title = (f['label'] ?? pretty(f['attribute'] ?? 'Value')).toString();
    final dep = f['depends_on'], parent = optionValue(siblings[dep]);
    final choices = (f['options'] as List? ?? [])
        .where((o) => dep == null || o[dep]?.toString() == parent?.toString())
        .toList();
    final messages = [
      for (final entry in errors.entries)
        if (entry.key == path ||
            (f['attribute'] == 'tags' && entry.key.startsWith('$path.')))
          ...(entry.value is List ? entry.value as List : [entry.value]),
    ];
    final error = messages.isEmpty ? null : messages.join('\n');
    final decoration = InputDecoration(labelText: title, errorText: error);
    String? requiredValue(dynamic v) =>
        f['required'] == true && (v == null || v == '') ? 'Required' : null;
    Widget result;
    final itemsSchema = f['items'] as Json?;
    final itemChoices = (itemsSchema?['options'] as List? ?? [])
        .whereType<Json>()
        .toList();
    final chips = itemChoices.isEmpty ? choices : itemChoices;
    final format = f['format'];
    if (f['attribute'] == 'tags') {
      result = TagInput(
        values: tagPayload(value),
        options: (itemsSchema?['options'] as List? ?? [])
            .whereType<Json>()
            .toList(),
        onChanged: change,
        label: title,
        error: error,
      );
    } else if (format == 'country' || format == 'locale') {
      final options = choices.whereType<Json>().toList();
      result = pickerField(
        title,
        value,
        options,
        decoration,
        requiredValue,
        change,
        (query) async {
          if (format == 'country' && session.feature('contact_detail')) {
            final response = await widget.repo.api
                .watch(
                  'flutter/v1/contact-options/countries',
                  query: {'search': query},
                )
                .last;
            return (response as List).whereType<Json>().toList();
          }
          return options
              .where((option) => matchesOption(option, query))
              .toList();
        },
      );
    } else if (['date', 'datetime'].contains(f['type']) ||
        ['date', 'date-time', 'datetime'].contains(format)) {
      final withTime =
          f['type'] == 'datetime' ||
          format == 'date-time' ||
          format == 'datetime';
      result = FormField<dynamic>(
        initialValue: value,
        validator: requiredValue,
        builder: (state) => InkWell(
          onTap: () async {
            final selected = await pickRecordDate(
              context,
              title: title,
              time: withTime,
              value: value?.toString(),
              zone: session.bootstrap['timezone']?.toString(),
            );
            if (selected != null && state.mounted) {
              final next = selected.isEmpty ? null : selected;
              state.didChange(next);
              change(next);
            }
          },
          child: InputDecorator(
            decoration: decoration.copyWith(
              errorText: error ?? state.errorText,
              suffixIcon: const Icon(Icons.calendar_month_outlined),
            ),
            child: Text(
              value == null || value == ''
                  ? 'Set date'
                  : formatRecordDate(
                      value.toString(),
                      withTime,
                      session.bootstrap['timezone']?.toString(),
                    ),
            ),
          ),
        ),
      );
    } else if (f['type'] == 'list' && itemsSchema?['type'] == 'reference') {
      result = referenceList(title, itemsSchema!, value, error, change);
    } else if (f['type'] == 'boolean') {
      result = SwitchListTile(
        title: Text(title),
        subtitle: error == null ? null : Text(error),
        value: value == true,
        onChanged: change,
      );
    } else if (['source', 'source_id'].contains(f['attribute']) &&
        choices.isNotEmpty &&
        choices.length <= 6) {
      result = FormField<dynamic>(
        initialValue: value,
        validator: requiredValue,
        builder: (state) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 5,
          children: [
            Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
            Wrap(
              spacing: 8,
              children: [
                for (final option in choices)
                  ChoiceChip(
                    label: Text(optionLabel(option)),
                    selected: optionValue(value) == optionValue(option),
                    onSelected: (_) {
                      state.didChange(optionValue(option));
                      change(optionValue(option));
                    },
                  ),
              ],
            ),
            if (error != null || state.hasError)
              Text(error ?? state.errorText!),
          ],
        ),
      );
    } else if (f['type'] == 'list' &&
        itemsSchema?['type'] == 'select' &&
        chips.isNotEmpty) {
      final chosen = (value as List? ?? []).map(optionValue).toSet();
      result = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title),
          Wrap(
            spacing: 6,
            children: [
              for (final option in chips)
                FilterChip(
                  label: Text(optionLabel(option)),
                  selected: chosen.contains(optionValue(option)),
                  onSelected: (selected) {
                    if (selected) {
                      chosen.add(optionValue(option));
                    } else {
                      chosen.remove(optionValue(option));
                    }
                    change(chosen.toList());
                  },
                ),
            ],
          ),
          if (error != null) Text(error),
        ],
      );
    } else if (f['type'] == 'reference') {
      final resource = relationResource(f, schema, parent);
      final options = choices.whereType<Json>().toList();
      result = pickerField(
        title,
        value,
        options,
        decoration,
        requiredValue,
        change,
        (term) => resource == null
            ? Future.value(
                options.where((option) => matchesOption(option, term)).toList(),
              )
            : searchRecords(widget.repo.api, resource, term),
      );
    } else if (f['options'] is List) {
      final options = choices.whereType<Json>().toList();
      result = pickerField(
        title,
        value,
        options,
        decoration,
        requiredValue,
        change,
        (query) async =>
            options.where((option) => matchesOption(option, query)).toList(),
        storeLabel: false,
        accountCurrency: format == 'currency' || f['attribute'] == 'currency'
            ? (session.bootstrap['currency'] ?? '').toString()
            : null,
      );
    } else if (f['type'] == 'object' && childrenOf(f).isNotEmpty) {
      final map = Map<String, dynamic>.from(value as Map? ?? {});
      result = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title),
          ...group(childrenOf(f), map, () => change(map), path),
        ],
      );
    } else if (f['type'] == 'list') {
      final items = List<dynamic>.of(value as List? ?? []),
          min = f['min_items'] ?? 0,
          max = f['max_items'];
      result = FormField<int>(
        validator: (_) =>
            items.length < min ? 'At least $min items required' : null,
        builder: (state) => Surface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 6,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: max != null && items.length >= max
                        ? null
                        : () {
                            items.add(null);
                            change(items);
                          },
                    icon: const Icon(Icons.add, size: 18),
                    label: Text(
                      ['line_items', 'items'].contains(f['attribute'])
                          ? 'Add item'
                          : 'Add',
                    ),
                  ),
                ],
              ),
              if (error != null || state.hasError)
                Text(error ?? state.errorText!),
              for (int i = 0; i < items.length; i++) ...[
                if (i > 0) const Divider(height: 1),
                Row(
                  children: [
                    const Expanded(child: SizedBox.shrink()),
                    IconButton(
                      tooltip: 'Remove item ${i + 1}',
                      icon: const Icon(Icons.remove_circle_outline),
                      onPressed: items.length <= min
                          ? null
                          : () {
                              items.removeAt(i);
                              revision++;
                              change(items);
                            },
                    ),
                  ],
                ),
                if (['line_items', 'items'].contains(f['attribute']))
                  Dismissible(
                    key: ValueKey('$path.$i.$revision'),
                    direction: items.length > min
                        ? DismissDirection.endToStart
                        : DismissDirection.none,
                    onDismissed: (_) {
                      items.removeAt(i);
                      revision++;
                      change(items);
                    },
                    child: Surface(
                      child: repeatedField(f, items, i, change, path),
                    ),
                  )
                else
                  repeatedField(f, items, i, change, path),
              ],
            ],
          ),
        ),
      );
    } else {
      final type = f['type'], numeric = ['number', 'integer'].contains(type);
      result = TextFormField(
        initialValue: value is Map ? jsonEncode(value) : value?.toString(),
        decoration: decoration.copyWith(
          prefixText:
              numeric &&
                  (format == 'money' ||
                      [
                        'amount',
                        'value',
                        'unit_price',
                      ].contains(f['attribute']))
              ? '${NumberFormat.simpleCurrency(name: (optionValue(values['currency']) ?? session.bootstrap['currency'] ?? 'USD').toString()).currencySymbol} '
              : null,
        ),
        maxLines: type == 'text' ? 3 : 1,
        keyboardType: numeric
            ? const TextInputType.numberWithOptions(decimal: true, signed: true)
            : ['date', 'datetime'].contains(type)
            ? TextInputType.datetime
            : TextInputType.text,
        validator: (v) {
          final req = requiredValue(v?.trim());
          if (v != null &&
              v.trim().isNotEmpty &&
              (format == 'email' || f['attribute'] == 'email') &&
              !RegExp(r'^[^@\s]+@[^@\s]+$').hasMatch(v.trim())) {
            return 'Enter a valid email address';
          }
          if (req != null || v == null || v.isEmpty) return req;
          if (numeric) {
            final n = type == 'integer' ? int.tryParse(v) : num.tryParse(v);
            if (n == null || !n.isFinite) return 'Enter a valid $type';
            if (f['min'] != null && n < f['min'] ||
                f['max'] != null && n > f['max']) {
              return 'Outside allowed range';
            }
          }
          if (['date', 'datetime'].contains(type) &&
              DateTime.tryParse(v) == null) {
            return 'Enter an ISO date';
          }
          if (type == 'object') {
            try {
              if (jsonDecode(v) is Map) return null;
            } catch (_) {}
            return 'Enter a JSON object';
          }
          return null;
        },
        onChanged: (v) {
          dynamic val = v.isEmpty ? null : v;
          if (numeric) val = num.tryParse(v);
          if (type == 'object') {
            try {
              val = jsonDecode(v);
            } catch (_) {}
          }
          change(val);
        },
      );
    }
    return Padding(
      key: fieldAnchors.putIfAbsent(path, GlobalKey.new),
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: KeyedSubtree(
        key: ValueKey('$path/$parent/$revision'),
        child: result,
      ),
    );
  }

  Object? relationValue(Json field, Json values) {
    final attribute = field['attribute'].toString();
    final value = values[attribute];
    if (field['type'] != 'reference' ||
        value is Map ||
        !attribute.endsWith('_id')) {
      return value;
    }
    final related = values[attribute.substring(0, attribute.length - 3)];
    if (related is Map &&
        optionValue(related)?.toString() == optionValue(value)?.toString()) {
      return related;
    }
    return value;
  }

  String? relationResource(Json field, List<Json> schema, Object? parent) {
    String? resource = field['related_resource']?.toString();
    if (field['attribute'] == 'user_id' || field['attribute'] == 'owner_id') {
      return 'users';
    }
    for (final sibling in schema.where(
      (item) => item['attribute'] == field['depends_on'],
    )) {
      for (final option in sibling['options'] ?? []) {
        if (option['value']?.toString() == parent?.toString()) {
          resource = option['related_resource']?.toString() ?? resource;
        }
      }
    }
    return resource;
  }

  String resolvedLabel(Object? value, List<Json> options) {
    final match = options
        .where(
          (item) =>
              optionValue(item)?.toString() == optionValue(value)?.toString(),
        )
        .firstOrNull;
    if (match != null) return optionLabel(match);
    if (value is Map && optionLabel(value) != optionValue(value)?.toString()) {
      return optionLabel(value);
    }
    return value is String && int.tryParse(value) == null
        ? value
        : 'Select a record';
  }

  Widget pickerField(
    String title,
    Object? value,
    List<Json> options,
    InputDecoration decoration,
    String? Function(dynamic) validator,
    ValueChanged<dynamic> change,
    Future<List<Json>> Function(String) load, {
    bool storeLabel = true,
    String? accountCurrency,
  }) => FormField<dynamic>(
    initialValue: value,
    validator: validator,
    builder: (state) => InkWell(
      onTap: () async {
        final selected = await pickRecord(
          context,
          title: 'Select ${title.toLowerCase()}',
          selected: value,
          load: load,
          accountCurrency: accountCurrency,
          currencyOptions: accountCurrency == null ? const [] : options,
        );
        if (selected != null && state.mounted) {
          final next = selected.isEmpty
              ? null
              : !storeLabel
              ? optionValue(selected)
              : {
                  'value': optionValue(selected),
                  'label': optionLabel(selected),
                };
          state.didChange(next);
          change(next);
        }
      },
      child: InputDecorator(
        decoration: decoration.copyWith(
          errorText: decoration.errorText ?? state.errorText,
          suffixIcon: const Icon(Icons.expand_more),
        ),
        child: Text(resolvedLabel(value, options)),
      ),
    ),
  );

  Widget referenceList(
    String title,
    Json schema,
    Object? value,
    String? error,
    ValueChanged<dynamic> change,
  ) {
    final selected = value is List ? value : const [];
    final options = (schema['options'] as List? ?? [])
        .whereType<Json>()
        .toList();
    final resource =
        schema['related_resource']?.toString() ??
        (title == 'Companies' ? 'companies' : null);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(title, style: Theme.of(context).textTheme.titleSmall),
            ),
            TextButton.icon(
              onPressed: () async {
                final row = await pickRecord(
                  context,
                  title: 'Select ${title.toLowerCase()}',
                  allowClear: false,
                  load: (term) => resource == null
                      ? Future.value(
                          options
                              .where((option) => matchesOption(option, term))
                              .toList(),
                        )
                      : searchRecords(widget.repo.api, resource, term),
                );
                if (!mounted || row == null) return;
                final id = optionValue(row);
                if (!selected.any((item) => optionValue(item) == id)) {
                  change([
                    ...selected,
                    {'value': id, 'label': optionLabel(row)},
                  ]);
                }
              },
              icon: const Icon(Icons.add),
              label: const Text('Add'),
            ),
          ],
        ),
        Wrap(
          spacing: 8,
          children: [
            for (final (index, item) in selected.indexed)
              InputChip(
                label: Text(resolvedLabel(item, options)),
                onDeleted: () => change([...selected]..removeAt(index)),
              ),
          ],
        ),
        if (error != null)
          Text(
            error,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
      ],
    );
  }

  bool address(Json field) => RegExp(
    r'(^|_)(address|city|state|zip|postcode|postal|country)(_|$)',
  ).hasMatch(field['attribute'].toString());

  List<(String, List<Json>)> formSections() {
    final writable = widget.fields
        .where((field) => field['read_only'] != true)
        .toList();
    if (invoice) {
      final customer = <Json>[],
          items = <Json>[],
          details = <Json>[],
          notes = <Json>[];
      for (final field in writable) {
        final key = field['attribute'].toString();
        if ([
          'items',
          'line_items',
          'tax_type',
          'discount_type',
        ].contains(key)) {
          items.add(field);
        } else if (key.startsWith('bill') ||
            key.startsWith('linked') ||
            key == 'payment_terms' ||
            [
              'customer',
              'currency',
              'party',
              'contact_id',
              'company_id',
            ].contains(key) ||
            address(field)) {
          customer.add(field);
        } else if (['notes', 'customer_notes', 'terms'].contains(key)) {
          notes.add(field);
        } else {
          details.add(field);
        }
      }
      return [
        ('Customer', customer),
        ('Dates and settings', details),
        ('Items', items),
        ('Notes and review', notes),
      ];
    }
    bool repeats(Json field) =>
        field['type'] == 'list' &&
        (field['items']?['type'] == 'object' || childrenOf(field).any(repeats));
    if (writable.length <= 6 && !writable.any(repeats)) {
      return [('Details', writable)];
    }
    if (contact) {
      final addresses = writable.where(address).toList();
      final extras = writable
          .where(
            (field) =>
                ['locale', 'companies', 'tags'].contains(field['attribute']),
          )
          .toList();
      return [
        (
          'Contact',
          writable
              .where(
                (field) =>
                    !addresses.contains(field) && !extras.contains(field),
              )
              .toList(),
        ),
        if (addresses.isNotEmpty) ('Address', addresses),
        if (extras.isNotEmpty) ('Additional details', extras),
      ];
    }
    if (widget.repo.name == 'leads') {
      final basics = <Json>[], contact = <Json>[], details = <Json>[];
      for (final field in writable) {
        final key = field['attribute'];
        if ([
          'name',
          'first_name',
          'last_name',
          'description',
          'status',
          'status_id',
          'source',
          'source_id',
          'value',
          'currency',
        ].contains(key)) {
          basics.add(field);
        } else if ([
              'email',
              'phone',
              'website',
              'company',
              'job_title',
            ].contains(key) ||
            address(field)) {
          contact.add(field);
        } else {
          details.add(field);
        }
      }
      return [
        if (basics.isNotEmpty) ('Basics', basics),
        if (contact.isNotEmpty) ('Contact details', contact),
        if (details.isNotEmpty || writable.isEmpty) ('More details', details),
      ];
    }
    final named = <String, List<Json>>{
      'Basics': [],
      'Contact': [],
      'Address': [],
      'Pipeline': [],
      'Dates and settings': [],
      'Items': [],
      'Notes': [],
    };
    for (final field in writable) {
      final key = field['attribute'].toString();
      final type = field['type'];
      final section = address(field)
          ? 'Address'
          : repeats(field)
          ? 'Items'
          : [
              'email',
              'phone',
              'company',
              'contact',
              'company_id',
              'contact_id',
            ].contains(key)
          ? 'Contact'
          : [
              'status',
              'status_id',
              'stage',
              'stage_id',
              'pipeline_id',
              'source',
              'probability',
            ].contains(key)
          ? 'Pipeline'
          : ['date', 'datetime'].contains(type) ||
                [
                  'priority',
                  'assignees',
                  'project_id',
                  'due_date',
                ].contains(key)
          ? 'Dates and settings'
          : ['note', 'notes', 'terms'].contains(key)
          ? 'Notes'
          : 'Basics';
      named[section]!.add(field);
    }
    return [
      for (final entry in named.entries)
        for (var start = 0; start < entry.value.length; start += 6)
          (
            start == 0 ? entry.key : '${entry.key} continued',
            entry.value.skip(start).take(6).toList(),
          ),
    ];
  }

  List<Widget> group(
    List<Json> schema,
    Json map,
    VoidCallback changed,
    String prefix, {
    List<Json>? scope,
  }) => [
    for (final f in schema)
      if (visible(f, map) && f['read_only'] != true)
        field(
          f,
          relationValue(f, map),
          (v) {
            map[f['attribute']] = v;
            for (final sibling in scope ?? schema) {
              if (sibling['depends_on'] == f['attribute']) {
                map.remove(sibling['attribute']);
              }
            }
            changed();
          },
          prefix.isEmpty ? f['attribute'] : '$prefix.${f['attribute']}',
          map,
          scope ?? schema,
        ),
  ];

  Iterable<Widget> contactPairs(List<Json> fields) sync* {
    final inputs = group(fields, values, changed, '', scope: widget.fields);
    const paired = {
      'first_name': 'last_name',
      'city': 'state',
      'postal_code': 'country',
    };
    for (var index = 0; index < fields.length; index++) {
      if (index + 1 < fields.length &&
          paired[fields[index]['attribute']] ==
              fields[index + 1]['attribute']) {
        yield Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 8,
          children: [
            Expanded(child: inputs[index]),
            Expanded(child: inputs[++index]),
          ],
        );
      } else {
        yield inputs[index];
      }
    }
  }

  List<Widget> formLayout(List<Json> section, int index) {
    final active = section.where((field) => visible(field, values)).toList();
    if (contact) {
      final basics = active
          .where(
            (field) =>
                !address(field) &&
                !['locale', 'companies'].contains(field['attribute']),
          )
          .toList();
      final addresses = active.where(address).toList();
      final tail = active
          .where(
            (field) => ['locale', 'companies'].contains(field['attribute']),
          )
          .toList();
      return [
        Text('Basics', style: Theme.of(context).textTheme.titleMedium),
        ...contactPairs(basics),
        if (addresses.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text('Address', style: Theme.of(context).textTheme.titleMedium),
          ...contactPairs(addresses),
        ],
        ...group(tail, values, changed, '', scope: widget.fields),
      ];
    }
    final optional =
        creating && !contact && !invoice && sections[index].$1 != 'Address'
        ? active
              .where((field) => address(field) && field['required'] != true)
              .toList()
        : <Json>[];
    final main = active.where((field) => !optional.contains(field)).toList();
    final value = main
        .where((field) => field['attribute'] == 'value')
        .firstOrNull;
    final currency = main
        .where((field) => field['attribute'] == 'currency')
        .firstOrNull;
    if (value != null && currency != null) {
      main.remove(currency);
      main.insert(main.indexOf(value) + 1, currency);
    }
    final widgets = group(main, values, changed, '', scope: widget.fields);
    final result = <Widget>[];
    for (var index = 0; index < widgets.length; index++) {
      final pair =
          index + 1 < widgets.length &&
          ((main[index]['type'] == 'date' &&
                  main[index + 1]['type'] == 'date') ||
              (main[index] == value && main[index + 1] == currency));
      if (pair) {
        result.add(
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 8,
            children: [
              Expanded(child: widgets[index]),
              Expanded(child: widgets[index + 1]),
            ],
          ),
        );
        index++;
      } else {
        result.add(widgets[index]);
      }
    }
    if (optional.isNotEmpty) {
      final invalid = optional.any(
        (field) => errors.keys.any(
          (path) => path.split('.').first == field['attribute'],
        ),
      );
      result.add(
        Surface(
          padding: EdgeInsets.zero,
          child: ExpansionTile(
            key: ValueKey(('address', invalid)),
            initiallyExpanded: invalid,
            maintainState: true,
            shape: const Border(),
            title: const Text('Address'),
            subtitle: const Text('Optional'),
            childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
            children: group(
              optional,
              values,
              changed,
              '',
              scope: widget.fields,
            ),
          ),
        ),
      );
    }
    if (invoice && index == sections.length - 1) {
      if (section.any((field) => field['attribute'] == 'terms')) {
        result.add(
          TextButton(
            onPressed: insertTerms,
            child: const Text('Insert saved terms'),
          ),
        );
      }
      result.add(
        Surface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 6,
            children: [
              Text(
                'Review invoice',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              if ((values['billing_name'] ??
                      values['customer'] ??
                      (values['billing_party'] as Map?)?['id'])
                  case final Object customer)
                Text('Customer · ${optionLabel(customer)}'),
              for (final key in ['invoice_date', 'due_date'])
                if (values[key] is String)
                  Text(
                    '${pretty(key)} · ${formatRecordDate(values[key] as String, false, null)}',
                  ),
              Text(
                '${(values['line_items'] as List? ?? values['items'] as List? ?? []).length} items',
              ),
              invoiceTotal(context),
            ],
          ),
        ),
      );
    }
    if (result.isEmpty) {
      result.add(const Text('No additional fields for these selections.'));
    }
    return result;
  }

  Widget invoiceTotal(BuildContext context) {
    double number(Object? value) =>
        double.tryParse(value?.toString() ?? '') ?? 0;
    final rows =
        (values['line_items'] as List? ?? values['items'] as List? ?? const [])
            .whereType<Map>();
    var total = 0.0, billed = 0.0, discounted = 0.0, taxesTotal = 0.0;
    var groupTax = false;
    for (final line in rows) {
      final subtotal = number(line['quantity']) * number(line['unit_price']);
      final discount = number(line['discount_value']);
      final reduction = values['discount_type'] == 'no_discount'
          ? 0
          : line['discount_type'] == 'percentage'
          ? subtotal * discount / 100
          : line['discount_type'] == 'fixed'
          ? discount
          : 0;
      final net = subtotal - math.min(reduction, subtotal.abs());
      var taxTotal = 0.0;
      if (!['tax_inclusive', 'no_tax'].contains(values['tax_type'])) {
        final base = values['discount_type'] == 'after_tax' ? subtotal : net;
        final explicit = (line['taxes'] as List? ?? const [])
            .whereType<Map>()
            .toList();
        final groupId = optionValue(line['tax_group_id'])?.toString();
        final selectedGroup = groupTaxes[groupId];
        final taxes = explicit.isEmpty ? [...?selectedGroup] : explicit;
        taxes.sort((a, b) => number(a['order']).compareTo(number(b['order'])));
        groupTax |=
            explicit.isEmpty && groupId != null && selectedGroup == null;
        for (final tax in taxes) {
          if (tax['role'] == 'withheld') continue;
          final rate = number(tax['rate']);
          taxTotal += tax['type'] == 'fixed'
              ? rate
              : (base + (tax['is_compound'] == true ? taxTotal : 0)) *
                    rate /
                    100;
        }
      }
      billed += subtotal;
      discounted += subtotal - net;
      taxesTotal += taxTotal;
      total += net + taxTotal;
    }
    final currency =
        (optionValue(values['currency']) ?? session.bootstrap['currency'])
            ?.toString();
    final formatter = currency == null
        ? NumberFormat.decimalPattern()
        : NumberFormat.simpleCurrency(
            name: currency,
            locale: currency == 'INR'
                ? 'en_IN'
                : session.bootstrap['locale']?.toString(),
          );
    final preview = confirmedTotals;
    return Column(
      children: [
        for (final (label, value) in [
          ('Subtotal', preview?['subtotal'] as num? ?? billed),
          ('Discount', preview?['discount_total'] as num? ?? discounted),
          ('Tax', preview?['tax_total'] as num? ?? taxesTotal),
          if ((preview?['withholding_total'] as num? ?? 0) > 0)
            ('Withheld tax', preview!['withholding_total'] as num),
          (
            preview != null
                ? 'Total'
                : groupTax
                ? 'Total before tax group'
                : 'Estimated total',
            preview?['total'] as num? ?? total,
          ),
        ])
          Row(
            children: [
              Expanded(child: Text(label)),
              Text(formatter.format(value)),
            ],
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => PopScope<Object?>(
    canPop: closing,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) unawaited(leave());
    },
    child: Scaffold(
      resizeToAvoidBottomInset: true,
      appBar: AppBar(
        automaticallyImplyLeading: !widget.embedded,
        leading: BackButton(
          onPressed: busy
              ? null
              : () => step > 0 ? showStep(step - 1) : unawaited(leave()),
        ),
        title: Text(
          '${creating ? 'New' : 'Edit'} ${widget.resourceLabel ?? 'record'}',
        ),
      ),
      body: SafeArea(
        top: false,
        child: FormWizard(
          steps: sections.map((section) => section.$1).toList(),
          index: step,
          onBack: busy || step == 0 ? null : () => showStep(step - 1),
          onNext: step + 1 == sections.length ? null : nextStep,
          actions: Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: Surface(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 8,
                children: [
                  if (invoice && step == 2) invoiceTotal(context),
                  if (draftFailed)
                    Text(
                      'Couldn’t save the draft on this device.',
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  Row(
                    spacing: 8,
                    children: [
                      OutlinedButton(
                        onPressed: busy
                            ? null
                            : step > 0
                            ? () => showStep(step - 1)
                            : () => unawaited(leave()),
                        child: Text(step > 0 ? 'Back' : 'Cancel'),
                      ),
                      if (step + 1 == sections.length && sections.length > 1)
                        OutlinedButton(
                          onPressed: busy
                              ? null
                              : () async {
                                  final saved = await writeDraft();
                                  if (context.mounted) {
                                    toast(
                                      context,
                                      saved
                                          ? 'Draft saved on this device.'
                                          : 'Draft storage is unavailable.',
                                    );
                                  }
                                },
                          child: const Text('Save draft'),
                        ),
                      Expanded(
                        child: GradientButton(
                          step + 1 < sections.length ? 'Next' : 'Save',
                          () {
                            if (step + 1 == sections.length) {
                              unawaited(save());
                            } else {
                              nextStep();
                            }
                          },
                          busy: busy,
                        ),
                      ),
                    ],
                  ),
                  if (invoice &&
                      step + 1 == sections.length &&
                      session.feature('invoice_actions'))
                    OutlinedButton(
                      onPressed: busy
                          ? null
                          : () => unawaited(save(send: true)),
                      child: const Text('Save and send'),
                    ),
                ],
              ),
            ),
          ),
          child: SingleChildScrollView(
            controller: scroll,
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                for (final (index, section) in sections.indexed)
                  Offstage(
                    offstage: index != step,
                    child: ExcludeFocus(
                      excluding: index != step || busy,
                      child: AbsorbPointer(
                        absorbing: busy,
                        child: Form(
                          key: forms[index],
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            spacing: 4,
                            children: formLayout(section.$2, index),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
