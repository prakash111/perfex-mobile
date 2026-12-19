import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import '../core/extension_registry.dart';
import '../core/module_visibility.dart';
import '../core/session.dart';
import '../data/repository.dart';
import '../extensions/mobile_parity/mobile_parity_client.dart';
import '../shared/widgets.dart';
import '../shared/country_options.dart';
import '../shared/form_wizard.dart';
import '../shared/formatters.dart';
import '../shared/label_resolver.dart';
import '../shared/record_inputs.dart';
import '../shared/rich_text_field.dart';
import '../shared/surfaces.dart';
import 'draft_recovery.dart';
import 'navigation.dart';
import '../i18n/app_strings.dart';

bool visible(Json field, Map values) {
  final rules = field['visible_when'];
  if (rules is! Map) return true;
  return rules.entries.every(
    (e) =>
        e.value is List &&
        (e.value as List).any(
          (x) => x.toString() == optionValue(values[e.key])?.toString(),
        ),
  );
}

List<Json> childrenOf(Json f) => (f['properties'] is List)
    ? (f['properties'] as List).whereType<Map>().map(Json.from).toList()
    : const [];

Json jsonObjectValue(Object? value) {
  if (value is Map) return Json.from(value);
  if (value is String && value.trim().isNotEmpty) {
    try {
      final decoded = jsonDecode(value);
      if (decoded is Map) return Json.from(decoded);
    } catch (_) {}
  }
  return <String, dynamic>{};
}

int? intValue(Object? value) {
  final raw = optionValue(value);
  if (raw is int) return raw;
  if (raw is num) return raw.toInt();
  return int.tryParse(raw?.toString() ?? '');
}

List<int> paymentMethodIds(Object? value) {
  if (value is! List) return const [];
  final ids = <int>{};
  for (final item in value) {
    final id = intValue(item);
    if (id != null) ids.add(id);
  }
  return ids.toList();
}

num taxRateNumber(double rate) =>
    rate == rate.truncateToDouble() ? rate.toInt() : rate;

Json normalizedTaxRow(Map tax, int order) {
  final rate = double.tryParse(tax['rate']?.toString() ?? '') ?? 0;
  final type = optionValue(tax['type'])?.toString();
  final role = optionValue(tax['role'])?.toString();
  return <String, dynamic>{
    'name': (tax['name'] ?? '').toString(),
    'rate': taxRateNumber(rate),
    'type': type == 'fixed' ? 'fixed' : 'percentage',
    'is_compound': tax['is_compound'] == true,
    'order': order,
    'role': role == 'withheld' ? 'withheld' : 'charged',
    'classification': jsonObjectValue(tax['classification']),
  };
}

String formatTaxRate(Object? value) {
  final rate = double.tryParse(value?.toString() ?? '') ?? 0;
  if (rate == rate.truncateToDouble()) return rate.toInt().toString();
  return rate.toString();
}

String formatTaxLabel(Map tax, {NumberFormat? currencyFormatter}) =>
    LabelResolver.taxLabel(tax, currencyFormatter: currencyFormatter);

double roundMoney(double value, [int precision = 2]) {
  final clean = (value * 100000000).roundToDouble() / 100000000;
  final factor = math.pow(10, precision).toDouble();
  if (clean < 0) return -((-clean * factor).roundToDouble() / factor);
  return (clean * factor).roundToDouble() / factor;
}

double roundTaxExact(double value) =>
    (value * 100000000).roundToDouble() / 100000000;

typedef InvoiceTaxBreakdownRow = ({
  String name,
  num rate,
  String type,
  String role,
  bool isCompound,
  double amount,
});

typedef InvoiceDocumentTotals = ({
  double subtotal,
  double discountTotal,
  double taxTotal,
  double withholdingTotal,
  double totalBeforeWithholding,
  double total,
  List<InvoiceTaxBreakdownRow> taxBreakdown,
});

double _roundDocumentTax(double value, int precision, String taxRounding) {
  final clean = (value * 100000000).roundToDouble() / 100000000;
  final factor = math.pow(10, precision).toDouble();
  final scaled = clean * factor;
  return switch (taxRounding) {
    'per_document_down' =>
      (scaled < 0 ? scaled.ceilToDouble() : scaled.floorToDouble()) / factor,
    'per_document_up' =>
      (scaled < 0 ? scaled.floorToDouble() : scaled.ceilToDouble()) / factor,
    _ => roundMoney(clean, precision),
  };
}

/// Pure document calculator mirroring `Modules\Billing\BillingCalculator`.
InvoiceDocumentTotals computeInvoiceDocumentTotals(
  Iterable<Map> rows, {
  required String taxType,
  required String discountType,
  required int precision,
  String taxRounding = 'per_line',
  Map<String, List<Map>> groupTaxes = const {},
}) {
  final perDoc = taxRounding != 'per_line';
  var subtotal = 0.0;
  var discountTotal = 0.0;
  var chargedTaxTotal = 0.0;
  var withheldTaxTotal = 0.0;
  var runningTotal = 0.0;
  final chargedBuckets = <String, InvoiceTaxBreakdownRow>{};

  for (final line in rows) {
    if (line.containsKey('is_selected') && line['is_selected'] == false) {
      continue;
    }
    final explicit = (line['taxes'] as List? ?? const [])
        .whereType<Map>()
        .toList();
    final groupId = optionValue(line['tax_group_id'])?.toString();
    final selectedGroup = groupTaxes[groupId];
    final taxes = explicit.isEmpty ? [...?selectedGroup] : explicit;
    final calc = calculateInvoiceLine(
      {...line, 'taxes': taxes},
      taxType,
      discountType,
      precision,
      perDocumentTaxRounding: perDoc,
    );
    subtotal += calc.subtotal;
    discountTotal += calc.discount;
    chargedTaxTotal += calc.taxTotal;
    withheldTaxTotal += calc.withholdingTotal;
    runningTotal += calc.total;

    for (var i = 0; i < taxes.length; i++) {
      final tax = taxes[i];
      final role = optionValue(tax['role'])?.toString() ?? 'charged';
      final name = (tax['name'] ?? 'Tax').toString();
      final rate = taxRateNumber(
        double.tryParse(tax['rate']?.toString() ?? '') ?? 0,
      );
      final type = optionValue(tax['type'])?.toString() == 'fixed'
          ? 'fixed'
          : 'percentage';
      final isCompound = tax['is_compound'] == true;
      final key = '$role|$name|$rate|$type|${isCompound ? 1 : 0}';
      final prev = chargedBuckets[key];
      final amt = perDoc
          ? roundTaxExact((prev?.amount ?? 0.0) + calc.taxAmounts[i])
          : roundMoney((prev?.amount ?? 0.0) + calc.taxAmounts[i], precision);
      chargedBuckets[key] = (
        name: name,
        rate: rate,
        type: type,
        role: role,
        isCompound: isCompound,
        amount: amt,
      );
    }
  }

  final breakdown = <InvoiceTaxBreakdownRow>[];
  if (perDoc) {
    var docCharged = 0.0;
    var docWithheld = 0.0;
    for (final entry in chargedBuckets.values) {
      final rounded = _roundDocumentTax(entry.amount, precision, taxRounding);
      breakdown.add((
        name: entry.name,
        rate: entry.rate,
        type: entry.type,
        role: entry.role,
        isCompound: entry.isCompound,
        amount: rounded,
      ));
      if (entry.role == 'withheld') {
        docWithheld = roundMoney(docWithheld + rounded, precision);
      } else {
        docCharged = roundMoney(docCharged + rounded, precision);
      }
    }
    chargedTaxTotal = docCharged;
    withheldTaxTotal = docWithheld;
    if (taxType == 'tax_exclusive') {
      runningTotal = roundMoney(runningTotal + chargedTaxTotal, precision);
    }
  } else {
    breakdown.addAll(chargedBuckets.values);
  }

  final roundedSubtotal = roundMoney(subtotal, precision);
  final roundedDiscount = roundMoney(discountTotal, precision);
  final roundedTax = roundMoney(chargedTaxTotal, precision);
  final roundedWithholding = roundMoney(withheldTaxTotal, precision);
  final totalBeforeWithholding = roundMoney(runningTotal, precision);
  final finalTotal = roundMoney(
    totalBeforeWithholding - roundedWithholding,
    precision,
  );
  return (
    subtotal: roundedSubtotal,
    discountTotal: roundedDiscount,
    taxTotal: roundedTax,
    withholdingTotal: roundedWithholding,
    totalBeforeWithholding: totalBeforeWithholding,
    total: finalTotal,
    taxBreakdown: breakdown,
  );
}

({
  double subtotal,
  double discount,
  double taxable,
  double taxTotal,
  double withholdingTotal,
  double total,
  List<double> taxAmounts,
})
calculateInvoiceLine(
  Map line,
  String taxType,
  String discountType,
  int precision, {
  bool perDocumentTaxRounding = false,
}) {
  double number(Object? value) => double.tryParse(value?.toString() ?? '') ?? 0;
  final quantity = number(line['quantity']);
  final unitPrice = number(line['unit_price']);
  final lineDiscountType = discountType == 'no_discount'
      ? null
      : optionValue(line['discount_type'])?.toString();
  final lineDiscountValue = discountType == 'no_discount'
      ? 0.0
      : number(line['discount_value']);
  final rawTaxes = (line['taxes'] as List? ?? const [])
      .whereType<Map>()
      .toList();

  double calcDiscount(double subtotal) {
    if (lineDiscountType == null || lineDiscountValue <= 0) return 0.0;
    if (lineDiscountType == 'percentage') {
      return roundMoney(subtotal * (lineDiscountValue / 100), precision);
    }
    if (lineDiscountType == 'fixed') {
      return roundMoney(
        math.min(lineDiscountValue, subtotal.abs()) * (subtotal < 0 ? -1 : 1),
        precision,
      );
    }
    return 0.0;
  }

  final indexedTaxes = [
    for (var i = 0; i < rawTaxes.length; i++) (index: i, tax: rawTaxes[i]),
  ]..sort((a, b) => number(a.tax['order']).compareTo(number(b.tax['order'])));

  final taxAmounts = List<double>.filled(rawTaxes.length, 0.0);

  if (taxType == 'no_tax') {
    final subtotal = roundMoney(quantity * unitPrice, precision);
    final discount = calcDiscount(subtotal);
    final total = roundMoney(subtotal - discount, precision);
    return (
      subtotal: subtotal,
      discount: discount,
      taxable: total,
      taxTotal: 0.0,
      withholdingTotal: 0.0,
      total: total,
      taxAmounts: taxAmounts,
    );
  }

  double roundTaxLine(double raw) =>
      perDocumentTaxRounding ? roundTaxExact(raw) : roundMoney(raw, precision);

  ({double chargedTotal, double withheldTotal}) computeTaxes(double taxable) {
    var nonCompoundTotal = 0.0;
    var chargedTotal = 0.0;
    var withheldTotal = 0.0;
    for (final entry in indexedTaxes) {
      final tax = entry.tax;
      final rate = number(tax['rate']);
      final isCompound = tax['is_compound'] == true;
      final type = optionValue(tax['type'])?.toString() ?? 'percentage';
      final role = optionValue(tax['role'])?.toString() ?? 'charged';
      final double amount;
      if (type == 'fixed') {
        amount = roundTaxLine(rate);
      } else if (role == 'withheld') {
        amount = roundTaxLine(taxable * (rate / 100));
      } else if (isCompound) {
        amount = roundTaxLine((taxable + nonCompoundTotal) * (rate / 100));
      } else {
        amount = roundTaxLine(taxable * (rate / 100));
        nonCompoundTotal += amount;
      }
      taxAmounts[entry.index] = amount;
      if (role == 'withheld') {
        withheldTotal += amount;
      } else {
        chargedTotal += amount;
      }
    }
    return (
      chargedTotal: roundTaxLine(chargedTotal),
      withheldTotal: roundTaxLine(withheldTotal),
    );
  }

  if (taxType == 'tax_inclusive') {
    final inclusiveSubtotal = roundMoney(quantity * unitPrice, precision);
    var fixedTaxTotal = 0.0;
    var nonCompoundRate = 0.0;
    var compoundRateSum = 0.0;
    for (final entry in indexedTaxes) {
      final tax = entry.tax;
      if (optionValue(tax['role']) == 'withheld') continue;
      final rate = number(tax['rate']);
      if (optionValue(tax['type']) == 'fixed') {
        fixedTaxTotal += rate;
      } else if (tax['is_compound'] == true) {
        compoundRateSum += rate / 100;
      } else {
        nonCompoundRate += rate / 100;
      }
    }
    var discount = calcDiscount(inclusiveSubtotal);
    if (discountType != 'after_tax') {
      final discountable = roundMoney(
        inclusiveSubtotal - fixedTaxTotal,
        precision,
      );
      if (discount.abs() > discountable.abs()) discount = discountable;
    }
    final total = roundMoney(inclusiveSubtotal - discount, precision);
    final taxedInclusive = discountType == 'after_tax'
        ? inclusiveSubtotal
        : total;
    final combinedRate = (1 + nonCompoundRate) * (1 + compoundRateSum) - 1;
    final taxable = perDocumentTaxRounding
        ? roundTaxExact((taxedInclusive - fixedTaxTotal) / (1 + combinedRate))
        : roundMoney(
            (taxedInclusive - fixedTaxTotal) / (1 + combinedRate),
            precision,
          );
    var computed = computeTaxes(taxable);
    if (!perDocumentTaxRounding) {
      final residual = roundMoney(
        taxedInclusive - taxable - computed.chargedTotal,
        precision,
      );
      int? lastEligible;
      for (final entry in indexedTaxes) {
        final tax = entry.tax;
        if (optionValue(tax['role']) != 'withheld' &&
            optionValue(tax['type']) != 'fixed') {
          lastEligible = entry.index;
        }
      }
      if (residual != 0.0 && lastEligible != null) {
        taxAmounts[lastEligible] = roundMoney(
          taxAmounts[lastEligible] + residual,
          precision,
        );
        computed = (
          chargedTotal: roundMoney(computed.chargedTotal + residual, precision),
          withheldTotal: computed.withheldTotal,
        );
      }
    }
    return (
      subtotal: inclusiveSubtotal,
      discount: discount,
      taxable: taxable,
      taxTotal: computed.chargedTotal,
      withholdingTotal: computed.withheldTotal,
      total: total,
      taxAmounts: taxAmounts,
    );
  }

  final subtotal = roundMoney(quantity * unitPrice, precision);
  if (discountType == 'after_tax') {
    final computed = computeTaxes(subtotal);
    final discount = calcDiscount(subtotal);
    final lineTotal = perDocumentTaxRounding
        ? roundMoney(subtotal - discount, precision)
        : roundMoney(subtotal - discount + computed.chargedTotal, precision);
    return (
      subtotal: subtotal,
      discount: discount,
      taxable: subtotal,
      taxTotal: computed.chargedTotal,
      withholdingTotal: computed.withheldTotal,
      total: lineTotal,
      taxAmounts: taxAmounts,
    );
  }

  final discount = calcDiscount(subtotal);
  final taxable = roundMoney(subtotal - discount, precision);
  final computed = computeTaxes(taxable);
  final lineTotal = perDocumentTaxRounding
      ? roundMoney(taxable, precision)
      : roundMoney(taxable + computed.chargedTotal, precision);
  return (
    subtotal: subtotal,
    discount: discount,
    taxable: taxable,
    taxTotal: computed.chargedTotal,
    withholdingTotal: computed.withheldTotal,
    total: lineTotal,
    taxAmounts: taxAmounts,
  );
}

String _scheduleDateString(Object? value) {
  if (value is Map) {
    final date = value['date']?.toString().trim() ?? '';
    final time = value['time']?.toString().trim() ?? '';
    if (date.isEmpty) return '';
    return time.isNotEmpty ? '${date}T$time' : date;
  }
  return value?.toString().trim() ?? '';
}

dynamic inputValue(Json f, dynamic v, {String parentAttr = ''}) {
  if (f['type'] == 'object' && childrenOf(f).isEmpty) {
    return jsonObjectValue(v);
  }
  if (RichTextDocument.isRichTextField(f, v, parentAttr: parentAttr)) {
    return RichTextDocument.toDocument(v);
  }
  if (v == null) return null;
  if (f['attribute'] == 'tags') return tagPayload(v);
  if (f['attribute'] == 'allowed_payment_modes') {
    return paymentMethodIds(v);
  }
  if (f['type'] == 'object' && v is Map && childrenOf(f).isNotEmpty) {
    final children = childrenOf(f);
    final isMorphRef =
        children.any((c) => c['attribute'] == 'type') &&
        children.any((c) => c['attribute'] == 'id');
    if (isMorphRef && (v['id'] == null || v['id'].toString().trim().isEmpty)) {
      return null;
    }
    return schemaValues(
      children,
      v,
      parentAttr: f['attribute']?.toString() ?? '',
    );
  }
  if (f['type'] == 'list' && v is List) {
    if (f['attribute'] == 'taxes') {
      final valid = <Json>[];
      for (final item in v) {
        if (item is Map &&
            (item['id'] != null ||
                (item['name'] is String &&
                    (item['name'] as String).isNotEmpty &&
                    item['rate'] != null))) {
          valid.add(normalizedTaxRow(item, valid.length));
        }
      }
      return valid;
    }
    return [
      for (final item in v)
        inputValue((f['items'] as Json?) ?? <String, dynamic>{}, item),
    ];
  }
  final attr = f['attribute']?.toString() ?? '';
  if ((['reference', 'select', 'integer', 'number'].contains(f['type']) ||
          ['country', 'locale'].contains(f['format']) ||
          f['related_resource'] != null ||
          attr == 'project_phase_id' ||
          (parentAttr == 'taskable' && attr == 'id')) &&
      v is Map) {
    final raw = v['value'] ?? v['id'];
    if (f['type'] == 'integer' ||
        attr == 'project_phase_id' ||
        (parentAttr == 'taskable' && attr == 'id')) {
      if (raw == null || raw.toString().trim().isEmpty) return null;
      return raw is int ? raw : (int.tryParse(raw.toString()) ?? raw);
    }
    return raw;
  }
  if ((f['type'] == 'integer' ||
          attr == 'project_phase_id' ||
          (parentAttr == 'taskable' && attr == 'id')) &&
      v is String) {
    final trimmed = v.trim();
    if (trimmed.isEmpty) return null;
    return int.tryParse(trimmed) ?? v;
  }
  return v;
}

Json schemaValues(List<Json> fields, Map values, {String parentAttr = ''}) {
  final result = <String, dynamic>{
    for (final f in fields)
      if (f['read_only'] != true &&
          visible(f, values) &&
          (values.containsKey(f['attribute']) ||
              f['attribute'] == 'metadata' ||
              f['attribute'] == 'classification'))
        f['attribute'] as String: inputValue(
          f,
          values[f['attribute']],
          parentAttr: parentAttr,
        ),
  };
  final taskable = result['taskable'];
  final taskableType = taskable is Map
      ? (taskable['type']?.toString() ?? '')
      : '';
  if (taskableType.isNotEmpty &&
      taskableType != 'projects' &&
      taskableType != 'project' &&
      result.containsKey('project_phase_id')) {
    result['project_phase_id'] = null;
  }
  return result;
}

/// Root-navigator wizard route that opens immediately without an intermediate
/// bottom sheet, rendering field-level skeletons only if the schema is not yet cached.
class RecordWizardScreen extends StatefulWidget {
  const RecordWizardScreen({
    required this.repo,
    required this.resourceLabel,
    this.row,
    this.prefill = const {},
    this.initialStep = 0,
    this.resumeDraft = false,
    this.draftKeyOverride,
    this.timeout = const Duration(seconds: 8),
    super.key,
  });

  final GenericResourceRepository repo;
  final String resourceLabel;
  final Json? row;
  final Json prefill;
  final int initialStep;
  final bool resumeDraft;
  final String? draftKeyOverride;
  final Duration timeout;

  @override
  State<RecordWizardScreen> createState() => _RecordWizardScreenState();
}

class _RecordWizardScreenState extends State<RecordWizardScreen> {
  List<Json>? _fields;
  Object? _error;
  bool _loading = true;
  VoidCallback? _releaseBottomNav;

  @override
  void initState() {
    super.initState();
    _releaseBottomNav = bottomNavVisibility.acquire();
    unawaited(_load());
  }

  @override
  void dispose() {
    _releaseBottomNav?.call();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final loaded = await widget.repo
          .fields(widget.row != null)
          .timeout(widget.timeout);
      if (!mounted) return;
      setState(() {
        _fields = loaded;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_fields != null) {
      return RecordForm(
        widget.repo,
        _fields!,
        widget.row,
        resourceLabel: widget.resourceLabel,
        prefill: widget.prefill,
        initialStep: widget.initialStep,
        resumeDraft: widget.resumeDraft,
        draftKeyOverride: widget.draftKeyOverride,
      );
    }
    final creating = widget.row == null;
    return Scaffold(
      resizeToAvoidBottomInset: true,
      appBar: AppBar(
        leading: BackButton(onPressed: () => Navigator.of(context).pop(false)),
        title: Text(
          tr(creating ? 'New {0}' : 'Edit {0}', [
            trLabel(widget.resourceLabel),
          ]),
        ),
      ),
      body: SafeArea(
        top: false,
        child: _loading
            ? const Padding(padding: EdgeInsets.all(16), child: SkeletonList())
            : StatePanel(
                tr('Couldn’t load form'),
                message: _error is TimeoutException
                    ? tr('Loading timed out after {0} seconds.', [
                        widget.timeout.inSeconds,
                      ])
                    : errorText(_error!),
                icon: Icons.warning_amber_outlined,
                action: _load,
              ),
      ),
    );
  }
}

class RecordForm extends StatefulWidget {
  const RecordForm(
    this.repo,
    this.fields,
    this.row, {
    this.resourceLabel,
    this.prefill = const {},
    this.embedded = false,
    this.initialStep = 0,
    this.resumeDraft = false,
    this.draftKeyOverride,
    super.key,
  });
  final String? resourceLabel;
  final bool embedded;
  final int initialStep;
  final bool resumeDraft;
  final String? draftKeyOverride;
  final Json prefill;
  final GenericResourceRepository repo;
  final List<Json> fields;
  final Json? row;
  @override
  State<RecordForm> createState() => _FormState();
}

class _FormState extends State<RecordForm> {
  static const int draftSchemaVersion = 2;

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
      widget.draftKeyOverride ??
      'draft/${widget.repo.name}/${widget.row?['id'] ?? (widget.prefill.isEmpty ? 'create' : jsonEncode(schemaValues(widget.fields, widget.prefill)))}';
  bool get contact => widget.repo.name == 'contacts';
  bool get drafts => true;
  bool get creating => widget.row == null;
  bool get deal => widget.repo.name == 'deals';
  bool get invoice => widget.repo.name == 'invoices';
  bool get creditNote => widget.repo.name == 'credit_notes';
  bool get isBillingDoc => invoice || creditNote;
  bool dirty = false;
  bool closing = false;
  bool prompting = false;
  bool draftFailed = false;
  bool corruptDraft = false;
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
  VoidCallback? _releaseBottomNav;
  final Set<String> _userEditedBillingFields = <String>{};
  Json? _lastAppliedPartyDetails;
  bool _loadingBillingParty = false;
  bool _paymentMethodsLoaded = false;
  bool _dealPipelinesLoaded = false;
  int? _dealDefaultPipelineId;
  List<Json> _dealPipelineOptions = const [];
  List<Json> _dealStageOptions = const [];
  final Set<int> _dealOverridePipelineIds = <int>{};
  final Set<String> _userEditedDealFields = <String>{};

  static const Set<String> _billingPartyAttrs = {
    'billing_party',
    'billing_party_id',
    'linked_id',
    'contact_id',
    'company_id',
  };

  static bool _isBillingPartyField(String path, String? attr) =>
      (attr != null && _billingPartyAttrs.contains(attr)) ||
      path == 'billing_party.id';

  static const Set<String> _billingPrefillAttrs = {
    'billing_name',
    'billing_address_line_1',
    'billing_address_line_2',
    'billing_city',
    'billing_state',
    'billing_zip',
    'billing_country',
    'currency',
    'payment_terms',
    'customer_notes',
  };

  @override
  void initState() {
    super.initState();
    _releaseBottomNav = bottomNavVisibility.acquire();
    if (isBillingDoc) {
      MobileParityState.instance.billingSettingsRevision.addListener(
        _onBillingSettingsChanged,
      );
    }
    if (deal) {
      MobileParityState.instance.dealsSettingsRevision.addListener(
        _onDealSettingsChanged,
      );
      _seedDealOptionsFromSchema();
      if (values['pipeline_id'] == null && values['pipeline'] is Map) {
        values['pipeline_id'] = optionValue(values['pipeline']);
      }
      final stageAttr = _dealStageAttr();
      if (values[stageAttr] == null && values['stage'] is Map) {
        values[stageAttr] = optionValue(values['stage']);
      }
      if (!creating) {
        _syncDealPipelineAndStageDefaults();
      }
    }
    if (creating) {
      _applyDefaultFieldValues();
    }
    if (deal) {
      unawaited(_loadDealDefaultsAndPipelines());
    }
    if (invoice) {
      normalizeInvoiceValues();
      unawaited(hydrateInitialBillingParty());
    }
    if (drafts && cache != null && (widget.resumeDraft || !creating)) {
      unawaited(restoreDraft());
    }
    if (isBillingDoc) {
      unawaited(loadInvoiceOptions());
      if (invoice) queueTotals();
    }
  }

  void _onBillingSettingsChanged() {
    if (!mounted || !isBillingDoc) return;
    unawaited(loadInvoiceOptions());
  }

  void _onDealSettingsChanged() {
    if (!mounted || !deal) return;
    unawaited(_loadDealDefaultsAndPipelines());
  }

  String _dealStageAttr() {
    for (final f in widget.fields) {
      final attr = f['attribute']?.toString();
      if (attr == 'deal_stage_id' || attr == 'stage_id' || attr == 'stage') {
        return attr!;
      }
    }
    return 'deal_stage_id';
  }

  void _seedDealOptionsFromSchema() {
    List<Json> schemaOpts(String attr) {
      for (final f in widget.fields) {
        if (f['attribute']?.toString() == attr && f['options'] is List) {
          return [
            for (final o in f['options'] as List)
              if (o is Map) Json.from(o),
          ];
        }
      }
      return const [];
    }

    final pipelines = schemaOpts('pipeline_id');
    final stages = schemaOpts(_dealStageAttr());
    if (pipelines.isNotEmpty) {
      _dealPipelineOptions = pipelines;
      final defOpt =
          pipelines.where((p) => p['is_default'] == true).firstOrNull ??
          pipelines.first;
      _dealDefaultPipelineId = int.tryParse(
        optionValue(defOpt)?.toString() ?? '',
      );
    }
    if (stages.isNotEmpty) {
      _dealStageOptions = stages;
    }
    for (final f in widget.fields) {
      if (f['attribute']?.toString() == 'probability_override' &&
          f['visible_when'] is Map &&
          (f['visible_when'] as Map)['pipeline_id'] is List) {
        for (final id in (f['visible_when'] as Map)['pipeline_id'] as List) {
          final parsed = int.tryParse(id.toString());
          if (parsed != null) _dealOverridePipelineIds.add(parsed);
        }
      }
    }
  }

  List<Json> _dealStagesForPipeline(Object? pipelineId) {
    final pid = optionValue(pipelineId)?.toString();
    if (pid == null || pid.isEmpty) return const [];
    return [
      for (final stage in _dealStageOptions)
        if (stage['pipeline_id']?.toString() == pid ||
            !stage.containsKey('pipeline_id'))
          stage,
    ];
  }

  void _syncDealPipelineAndStageDefaults({
    bool overwriteIfInvalid = false,
    bool preferDefaultPipeline = false,
  }) {
    final stageAttr = _dealStageAttr();
    var currentPipelineId = optionValue(values['pipeline_id']);
    var currentStageId = optionValue(values[stageAttr]);

    if (currentPipelineId == null && currentStageId != null) {
      final matchedStage = _dealStageOptions
          .where((s) => optionValue(s)?.toString() == currentStageId.toString())
          .firstOrNull;
      if (matchedStage != null && matchedStage['pipeline_id'] != null) {
        currentPipelineId = matchedStage['pipeline_id'];
        values['pipeline_id'] = currentPipelineId;
      }
    }

    if (overwriteIfInvalid &&
        _dealPipelineOptions.isEmpty &&
        !_userEditedDealFields.contains('pipeline_id') &&
        !widget.prefill.containsKey('pipeline_id')) {
      values.remove('pipeline_id');
      if (!_userEditedDealFields.contains(stageAttr) &&
          !widget.prefill.containsKey(stageAttr)) {
        values.remove(stageAttr);
      }
      return;
    }

    final pipelineStillValid =
        currentPipelineId != null &&
        _dealPipelineOptions.any(
          (p) => optionValue(p)?.toString() == currentPipelineId.toString(),
        );

    final shouldPreferDefault =
        preferDefaultPipeline &&
        _dealDefaultPipelineId != null &&
        !widget.prefill.containsKey('pipeline_id') &&
        !widget.prefill.containsKey(stageAttr) &&
        !_userEditedDealFields.contains('pipeline_id') &&
        !_userEditedDealFields.contains(stageAttr) &&
        currentPipelineId?.toString() != _dealDefaultPipelineId.toString();

    if ((currentPipelineId == null ||
            shouldPreferDefault ||
            (!pipelineStillValid && overwriteIfInvalid)) &&
        _dealPipelineOptions.isNotEmpty &&
        !_userEditedDealFields.contains('pipeline_id')) {
      final defOpt =
          _dealPipelineOptions
              .where(
                (p) =>
                    p['is_default'] == true ||
                    (_dealDefaultPipelineId != null &&
                        optionValue(p)?.toString() ==
                            _dealDefaultPipelineId.toString()),
              )
              .firstOrNull ??
          _dealPipelineOptions.first;
      currentPipelineId = optionValue(defOpt);
      values['pipeline_id'] = currentPipelineId;
      if (shouldPreferDefault) {
        values.remove(stageAttr);
        currentStageId = null;
      }
    }

    if (currentPipelineId != null) {
      final validStages = _dealStagesForPipeline(currentPipelineId);
      final stageStillValid =
          currentStageId != null &&
          validStages.any(
            (s) => optionValue(s)?.toString() == currentStageId.toString(),
          );
      if ((currentStageId == null ||
              (!stageStillValid && overwriteIfInvalid)) &&
          validStages.isNotEmpty &&
          !_userEditedDealFields.contains(stageAttr)) {
        values[stageAttr] = optionValue(validStages.first);
      }
    }
  }

  void _applyDealBillingDefaults() {
    final cachedBilling = MobileParityState.instance.billingSettings;
    final cachedValues = cachedBilling?['values'] is Map
        ? Json.from(cachedBilling!['values'] as Map)
        : const <String, dynamic>{};

    bool hasOption(String attr, Object? candidate) {
      if (candidate == null) return false;
      for (final f in widget.fields) {
        if (f['attribute']?.toString() == attr && f['options'] is List) {
          final opts = (f['options'] as List).whereType<Map>();
          if (opts.isEmpty) return true;
          return opts.any(
            (o) => optionValue(o)?.toString() == candidate.toString(),
          );
        }
      }
      return true;
    }

    if (optionValue(values['tax_type']) == null &&
        !widget.prefill.containsKey('tax_type') &&
        !_userEditedDealFields.contains('tax_type')) {
      final defTax =
          cachedValues['billing_default_tax_type'] ?? 'tax_exclusive';
      if (hasOption('tax_type', defTax)) {
        values['tax_type'] = defTax;
      }
    }

    if (optionValue(values['discount_type']) == null &&
        !widget.prefill.containsKey('discount_type') &&
        !_userEditedDealFields.contains('discount_type')) {
      final defDiscount =
          cachedValues['billing_default_discount_type'] ?? 'before_tax';
      if (hasOption('discount_type', defDiscount)) {
        values['discount_type'] = defDiscount;
      }
    }

    final baseCurrency = cachedValues['billing_base_currency']
        ?.toString()
        .trim();
    if (baseCurrency != null &&
        baseCurrency.isNotEmpty &&
        values['value'] is Map &&
        ((values['value'] as Map)['currency'] == null ||
            (values['value'] as Map)['currency'].toString().isEmpty)) {
      values['value'] = Json.from(values['value'] as Map)
        ..['currency'] = baseCurrency;
    }
  }

  Future<void> _loadDealDefaultsAndPipelines() async {
    try {
      final client = MobileParityClient(session);
      final futures = <Future<dynamic>>[
        client.dealPipelines(),
        if (creating && MobileParityState.instance.billingSettings == null)
          MobileParityState.instance.loadBillingSettings(session),
      ];
      final res = await futures.first as Json;
      if (futures.length > 1) {
        try {
          await futures[1];
        } catch (_) {}
      }
      if (!mounted) return;

      final rawPipelines = (res['data'] as List? ?? const [])
          .whereType<Map>()
          .map(Json.from)
          .toList();
      final nextPipelines = <Json>[];
      final nextStages = <Json>[];
      final nextOverrides = <int>{};
      int? defaultId = int.tryParse(
        (res['default_pipeline_id'] ?? '').toString(),
      );

      for (final p in rawPipelines) {
        final pid = int.tryParse((p['id'] ?? p['value'] ?? '').toString());
        if (pid == null) continue;
        final isDef = p['is_default'] == true || (defaultId == pid);
        if (isDef) defaultId ??= pid;
        if (p['allow_probability_override'] == true) {
          nextOverrides.add(pid);
        }
        nextPipelines.add({
          'value': pid,
          'label': (p['name'] ?? p['label'] ?? tr('Pipeline {0}', [pid]))
              .toString(),
          'is_default': isDef,
          'allow_probability_override': p['allow_probability_override'] == true,
        });
        for (final rawStage
            in (p['stages'] as List? ?? const []).whereType<Map>()) {
          final sid = int.tryParse(
            (rawStage['id'] ?? rawStage['value'] ?? '').toString(),
          );
          if (sid == null) continue;
          nextStages.add({
            'value': sid,
            'label':
                (rawStage['name'] ??
                        rawStage['label'] ??
                        tr('Stage {0}', [sid]))
                    .toString(),
            'pipeline_id': pid,
            'probability':
                rawStage['probability'] ?? rawStage['win_probability'],
            'rotting_days': rawStage['rotting_days'],
          });
        }
      }

      for (final f in widget.fields) {
        if (f['attribute']?.toString() == 'probability_override') {
          f['visible_when'] = {'pipeline_id': nextOverrides.toList()};
        }
      }

      setState(() {
        _dealPipelinesLoaded = true;
        _dealPipelineOptions = nextPipelines;
        _dealStageOptions = nextStages;
        _dealDefaultPipelineId = defaultId;
        _dealOverridePipelineIds
          ..clear()
          ..addAll(nextOverrides);
        if (creating) {
          _syncDealPipelineAndStageDefaults(
            overwriteIfInvalid: true,
            preferDefaultPipeline: true,
          );
          _applyDealBillingDefaults();
        }
        revision++;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _dealPipelinesLoaded = true;
      });
    }
  }

  void _applyDefaultFieldValues() {
    final accountCurrency =
        session.bootstrap['currency']?.toString().trim() ?? '';
    if (accountCurrency.isNotEmpty) {
      for (final f in widget.fields) {
        final attr = f['attribute']?.toString() ?? '';
        if ((attr == 'currency' || f['format'] == 'currency') &&
            !widget.prefill.containsKey(attr) &&
            (values[attr] == null || values[attr].toString().isEmpty)) {
          values[attr] = accountCurrency;
        }
        if (f['type'] == 'object' &&
            childrenOf(f).isNotEmpty &&
            !widget.prefill.containsKey(attr)) {
          for (final child in childrenOf(f)) {
            final childAttr = child['attribute']?.toString() ?? '';
            if (childAttr == 'currency' || child['format'] == 'currency') {
              final rawMap = values[attr];
              final map = rawMap is Map
                  ? Json.from(rawMap)
                  : <String, dynamic>{};
              if (map[childAttr] == null || map[childAttr].toString().isEmpty) {
                map[childAttr] = accountCurrency;
                values[attr] = map;
              }
            }
          }
        }
      }
    }
    if (deal && creating) {
      _syncDealPipelineAndStageDefaults();
      _applyDealBillingDefaults();
    }
    if (widget.repo.name == 'expenses' &&
        !widget.prefill.containsKey('billing_party') &&
        !widget.prefill.containsKey('linked_id')) {
      values.remove('billing_party');
    }
  }

  void normalizeInvoiceValues() {
    final rows = values['line_items'];
    if (rows is! List) return;
    for (var i = 0; i < rows.length; i++) {
      final row = rows[i];
      if (row is! Map) continue;
      final normalized = Json.from(row);
      normalized['metadata'] = jsonObjectValue(row['metadata']);
      if (row['taxes'] is List) {
        final rawTaxes = (row['taxes'] as List).whereType<Map>().toList();
        normalized['taxes'] = [
          for (var j = 0; j < rawTaxes.length; j++)
            normalizedTaxRow(rawTaxes[j], j),
        ];
      }
      rows[i] = normalized;
    }
  }

  @override
  void dispose() {
    if (isBillingDoc) {
      MobileParityState.instance.billingSettingsRevision.removeListener(
        _onBillingSettingsChanged,
      );
    }
    if (deal) {
      MobileParityState.instance.dealsSettingsRevision.removeListener(
        _onDealSettingsChanged,
      );
    }
    _releaseBottomNav?.call();
    autosave?.cancel();
    totalsTimer?.cancel();
    if (drafts && dirty && !closing) unawaited(writeDraft());
    scroll.dispose();
    super.dispose();
  }

  Json? _migrateDraft(dynamic raw) {
    if (raw is! Map) return null;
    final map = Json.from(raw);
    if (map['schema_version'] == draftSchemaVersion && map['values'] is Map) {
      return Json.from(map['values'] as Map);
    }
    if (map.containsKey('values') && map['values'] is Map) {
      return Json.from(map['values'] as Map);
    }
    // Legacy v1 unversioned map
    return map;
  }

  Json _sanitizeRestoredDraft(Json rawValues) {
    final fieldsByAttr = <String, Json>{
      for (final f in widget.fields)
        if (f['attribute'] != null) f['attribute'].toString(): f,
    };
    final sanitized = <String, dynamic>{};
    for (final entry in rawValues.entries) {
      final f = fieldsByAttr[entry.key];
      if (f == null) {
        sanitized[entry.key] = entry.value;
        continue;
      }
      final v = entry.value;
      if (v == null) continue;
      final type = f['type']?.toString();
      if (type == 'list' && v is! List) continue;
      if (type == 'object' && childrenOf(f).isNotEmpty && v is! Map) continue;
      if ((type == 'number' || type == 'integer') &&
          v is! num &&
          num.tryParse(v.toString()) == null) {
        continue;
      }
      sanitized[entry.key] = v;
    }
    return sanitized;
  }

  Future<void> restoreDraft() async {
    try {
      final raw = await serialized(session, () => cache!.read(draftKey));
      if (!mounted || dirty || session.epoch != epoch || raw == null) return;
      final migrated = _migrateDraft(raw);
      if (migrated == null) {
        setState(() => corruptDraft = true);
        return;
      }
      final restored = _sanitizeRestoredDraft(migrated);
      setState(() {
        values.addAll(restored);
        if (invoice) normalizeInvoiceValues();
        corruptDraft = false;
        dirty = true;
        revision++;
      });
      if (invoice) queueTotals();
    } catch (_) {
      if (mounted) setState(() => corruptDraft = true);
    }
  }

  Future<void> _discardCorruptDraftAndReset() async {
    await writeDraft(clear: true);
    if (!mounted) return;
    setState(() {
      corruptDraft = false;
      dirty = false;
      values
        ..clear()
        ..addAll(
          jsonDecode(
                jsonEncode({
                  if (creating && contact && session.bootstrap['staff'] != null)
                    'user_id': session.bootstrap['staff'],
                  ...?widget.row,
                  ...widget.prefill,
                }),
              )
              as Json,
        );
      if (creating) _applyDefaultFieldValues();
      revision++;
    });
  }

  String? _draftTitle() {
    for (final candidate in [
      values['billing_name'],
      values['name'],
      values['title'],
      values['subject'],
      if (values['billing_party'] is Map)
        LabelResolver.linkedRecord(values['billing_party'])?.label,
    ]) {
      final text = candidate?.toString().trim() ?? '';
      if (text.isNotEmpty && text != 'Select a record') return text;
    }
    return null;
  }

  Future<bool> writeDraft({bool clear = false}) async {
    autosave?.cancel();
    if (cache == null || session.epoch != epoch) return false;
    try {
      final snapshot = clear
          ? null
          : {
              'schema_version': draftSchemaVersion,
              'resource': widget.repo.name,
              'values': jsonDecode(jsonEncode(values)),
              'updated_at': DateTime.now().toIso8601String(),
            };
      await serialized(session, () async {
        if (session.epoch != epoch) throw StateError('Session changed');
        await cache!.put(draftKey, snapshot);
        if (clear) {
          await ActiveDraftStore.clearIfMatching(cache, draftKey: draftKey);
        } else if (creating) {
          await ActiveDraftStore.mark(
            cache,
            resource: widget.repo.name,
            label: widget.resourceLabel ?? widget.repo.name,
            draftKey: draftKey,
            title: _draftTitle(),
          );
        }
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
        title: Text(
          drafts ? tr('Leave this draft?') : tr('Discard these changes?'),
        ),
        content: Text(
          drafts
              ? tr('Keep the draft to return to it later, or discard it.')
              : tr('Your unsaved changes will be lost.'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(tr('Keep editing')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, 'discard'),
            child: Text(tr('Discard')),
          ),
          if (drafts)
            FilledButton(
              onPressed: () => Navigator.pop(context, 'keep'),
              child: Text(tr('Keep draft')),
            ),
        ],
      ),
    );
    prompting = false;
    if (!mounted || choice == null) return;
    if (drafts &&
        cache != null &&
        !await writeDraft(clear: choice == 'discard')) {
      if (mounted) {
        toast(context, tr('Couldn’t update the draft on this device.'));
      }
      return;
    }
    if (!mounted) return;
    if (drafts && cache == null && choice == 'keep') {
      toast(context, tr('Draft storage is unavailable.'));
      return;
    }
    dirty = false;
    finish(false);
  }

  Future<void> save({bool send = false, bool force = false}) async {
    for (final (index, key) in forms.indexed) {
      if (key.currentState?.validate() == false) {
        final jumped = index != step;
        showStep(index, revealError: true);
        if (jumped) {
          toast(
            context,
            tr('Please check required fields in {0}.', [sections[index].$1]),
          );
        }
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
      if (creating) {
        body.removeWhere((_, v) => v == null);
      } else {
        body.removeWhere((k, v) => jsonEncode(original[k]) == jsonEncode(v));
      }
      if (body.isNotEmpty || creating) {
        persistedId = await widget.repo.save(
          body,
          id: persistedId ?? widget.row?['id']?.toString(),
          force: force,
        );
      }
      if (send) {
        final id = persistedId ?? widget.row?['id']?.toString();
        if (id == null || session.offline) {
          throw FormatException(tr('Invoice saved. Connect to send it.'));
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
    } on FormatException catch (e) {
      if (mounted) {
        if (!force &&
            e.message == 'Check the server record before trying again.') {
          setState(() => busy = false);
          final retry = await showDialog<bool>(
            context: context,
            builder: (context) => AlertDialog(
              title: Text(
                tr('Confirm {0} save', [
                  widget.resourceLabel?.toLowerCase() ?? 'record',
                ]),
              ),
              content: Text(
                tr(
                  'An earlier save timed out before a response was received. Please verify it was not already created before submitting again.',
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: Text(tr('Cancel')),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(context, true),
                  child: Text(tr('Save anyway')),
                ),
              ],
            ),
          );
          if (retry == true) {
            if (!mounted) return;
            setState(() => busy = false);
            await save(send: send, force: true);
            return;
          }
        }
        if (mounted) toast(context, errorText(e));
      }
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
      toast(context, tr('Invoice saved. The customer has no billing email.'));
      return null;
    }
    final selected = <String>{};
    if (rows.length == 1) selected.add(rows.single['email'].toString());
    return showDialog<List<String>>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: Text(tr('Send invoice')),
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
              child: Text(tr('Keep invoice')),
            ),
            FilledButton(
              onPressed: selected.isEmpty
                  ? null
                  : () => Navigator.pop(context, selected.toList()),
              child: Text(tr('Send invoice')),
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
              for (final (index, tax)
                  in (row['taxes'] as List? ?? const [])
                      .whereType<Map>()
                      .indexed)
                if (tax['name'] is String && number(tax['rate']) != null)
                  {
                    'name': tax['name'],
                    'rate': number(tax['rate']),
                    'type': optionValue(tax['type']) ?? 'percentage',
                    'order': tax['order'] ?? index,
                    'role': optionValue(tax['role']) ?? 'charged',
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
      List<dynamic> methods = (data['payment_methods'] as List? ?? const []);
      if (methods.isEmpty) {
        try {
          final pm = await session.call('flutter/v1/payment-methods') as Json;
          methods =
              (pm['data'] as List? ??
              pm['payment_methods'] as List? ??
              const []);
        } catch (_) {}
      }
      if (!mounted) return;
      final cachedBilling = MobileParityState.instance.billingSettings;
      final cachedValues = cachedBilling?['values'] is Map
          ? Map<String, dynamic>.from(cachedBilling!['values'] as Map)
          : const <String, dynamic>{};
      setState(() {
        invoiceOptions = {
          ...data,
          if (methods.isNotEmpty) 'payment_methods': methods,
        };
        _paymentMethodsLoaded = true;
        if (creating) {
          final defaultCurrency =
              (data['default_currency'] ??
                      cachedValues['billing_base_currency'])
                  ?.toString()
                  .trim();
          if (optionValue(values['currency']) == null &&
              defaultCurrency != null &&
              defaultCurrency.isNotEmpty &&
              !_userEditedBillingFields.contains('currency')) {
            values['currency'] = defaultCurrency;
          }
          final defaultTermsKey =
              (data['default_payment_terms'] ??
                      cachedValues['billing_default_payment_terms'])
                  ?.toString()
                  .trim();
          if (optionValue(values['payment_terms']) == null &&
              defaultTermsKey != null &&
              defaultTermsKey.isNotEmpty &&
              !_userEditedBillingFields.contains('payment_terms')) {
            values['payment_terms'] = defaultTermsKey;
          }
          final invDate = values['invoice_date']?.toString();
          if ((values['due_date'] == null ||
                  values['due_date'].toString().isEmpty) &&
              !_userEditedBillingFields.contains('due_date')) {
            final computedDue =
                BillingNumberingFormatter.computeDueDateIso(
                  invDate,
                  optionValue(values['payment_terms'])?.toString(),
                  paymentTermsOptions:
                      (data['payment_terms'] as List? ?? const [])
                          .whereType<Map>(),
                ) ??
                data['default_due_date']?.toString();
            if (computedDue != null && computedDue.isNotEmpty) {
              values['due_date'] = computedDue;
            }
          }
          final defTaxType =
              data['default_tax_type'] ??
              cachedValues['billing_default_tax_type'];
          if (optionValue(values['tax_type']) == null && defTaxType != null) {
            values['tax_type'] = defTaxType;
          }
          final defDiscountType =
              data['default_discount_type'] ??
              cachedValues['billing_default_discount_type'];
          if (optionValue(values['discount_type']) == null &&
              defDiscountType != null) {
            values['discount_type'] = defDiscountType;
          }
          final defaultNotes = invoice
              ? (data['default_notes'] ??
                        cachedValues['invoices_default_notes'])
                    ?.toString()
              : null;
          if (defaultNotes != null &&
              defaultNotes.isNotEmpty &&
              (values['customer_notes'] == null ||
                  values['customer_notes'].toString().trim().isEmpty) &&
              !_userEditedBillingFields.contains('customer_notes')) {
            values['customer_notes'] = defaultNotes;
          }
          final cnNumbering = data['numbering'] is Map
              ? (data['numbering'] as Map)['credit_notes']
              : null;
          final defaultTerms = creditNote
              ? ((cnNumbering is Map ? cnNumbering['default_terms'] : null) ??
                        cachedValues['credit_notes_default_terms'])
                    ?.toString()
              : (data['default_terms'] ??
                        data['terms'] ??
                        cachedValues['invoices_default_terms'])
                    ?.toString();
          if (defaultTerms != null &&
              defaultTerms.isNotEmpty &&
              (values['terms'] == null ||
                  values['terms'].toString().trim().isEmpty)) {
            values['terms'] = defaultTerms;
          }
          final defModes =
              (data['default_allowed_payment_modes'] as List? ??
                      cachedValues['billing_default_allowed_payment_modes']
                          as List? ??
                      const [])
                  .map((modeId) => int.tryParse(modeId.toString()))
                  .whereType<int>()
                  .toList();
          if (invoice &&
              defModes.isNotEmpty &&
              (values['allowed_payment_modes'] == null ||
                  (values['allowed_payment_modes'] as List).isEmpty)) {
            values['allowed_payment_modes'] = defModes;
          }
          final defTaxes = (data['default_taxes'] as List? ?? const [])
              .whereType<Map>()
              .toList();
          if (defTaxes.isNotEmpty && values['line_items'] is List) {
            final lineRows = values['line_items'] as List;
            for (var i = 0; i < lineRows.length; i++) {
              final r = lineRows[i];
              if (r is Map &&
                  (r['taxes'] == null || (r['taxes'] as List).isEmpty) &&
                  r['tax_group_id'] == null) {
                lineRows[i] = {
                  ...r,
                  'taxes': [
                    for (var j = 0; j < defTaxes.length; j++)
                      normalizedTaxRow(defTaxes[j], j),
                  ],
                  if (data['default_tax_group_id'] != null)
                    'tax_group_id': data['default_tax_group_id'],
                };
              }
            }
          }
          revision++;
        }
        for (final group
            in (data['tax_groups'] as List? ?? []).whereType<Json>()) {
          groupTaxes[group['id'].toString()] = (group['taxes'] as List? ?? [])
              .whereType<Map>()
              .toList();
        }
      });
      if (invoice) queueTotals();
    } catch (_) {
      if (mounted) setState(() => _paymentMethodsLoaded = true);
    }
  }

  String? _resolvePartyType(
    Json fieldSchema,
    String? resource, {
    Json? siblings,
  }) {
    if (resource == 'contacts') return 'contact';
    if (resource == 'companies') return 'company';
    final depAttr = fieldSchema['depends_on']?.toString();
    if (depAttr != null) {
      final depRaw = siblings?[depAttr] ?? values[depAttr];
      final depVal = optionValue(depRaw)?.toString().toLowerCase();
      if (depVal != null && depVal.contains('contact')) return 'contact';
      if (depVal != null && depVal.contains('company')) return 'company';
    }
    final nestedType = values['billing_party'] is Map
        ? optionValue((values['billing_party'] as Map)['type'])
        : null;
    final rawType =
        (nestedType ??
                values['billing_party_type'] ??
                values['linked_type'] ??
                values['rel_type'])
            ?.toString()
            .toLowerCase();
    if (rawType != null && rawType.contains('contact')) return 'contact';
    if (rawType != null && rawType.contains('company')) return 'company';
    if (fieldSchema['attribute'] == 'contact_id') return 'contact';
    if (fieldSchema['attribute'] == 'company_id') return 'company';
    return null;
  }

  ({Json schemaField, Map targetMap, String valueKey, Json? siblings})?
  _findBillingPartyBinding() {
    for (final f in widget.fields) {
      final attr = f['attribute']?.toString();
      if (attr != null && _billingPartyAttrs.contains(attr)) {
        if (f['type'] == 'object') {
          final children = childrenOf(f);
          final idChild = children.cast<Json?>().firstWhere(
            (c) => c?['attribute'] == 'id',
            orElse: () => null,
          );
          final nestedMap = values[attr];
          if (idChild != null && nestedMap is Map) {
            return (
              schemaField: idChild,
              targetMap: nestedMap,
              valueKey: 'id',
              siblings: Json.from(nestedMap),
            );
          }
        } else {
          return (
            schemaField: f,
            targetMap: values,
            valueKey: attr,
            siblings: null,
          );
        }
      }
    }
    return null;
  }

  Future<void> hydrateInitialBillingParty() async {
    if (creating) return;
    final binding = _findBillingPartyBinding();
    if (binding == null) return;
    final rawVal = binding.targetMap[binding.valueKey];
    final id = intValue(rawVal);
    if (id == null) return;
    final schemaField = binding.schemaField;
    final depAttr = schemaField['depends_on']?.toString();
    final res = relationResource(
      schemaField,
      widget.fields,
      depAttr == null
          ? null
          : optionValue(binding.siblings?[depAttr] ?? values[depAttr]),
    );
    final partyType = _resolvePartyType(
      schemaField,
      res,
      siblings: binding.siblings,
    );
    if (rawVal is Map &&
        optionLabel(rawVal, resource: res).isNotEmpty &&
        !RegExp(r'^\d+$').hasMatch(optionLabel(rawVal, resource: res)) &&
        optionLabel(rawVal, resource: res) != 'Record #$id') {
      return;
    }
    final fallbackName = (values['billing_name'] ?? values['customer_name'])
        ?.toString()
        .trim();
    if (fallbackName != null && fallbackName.isNotEmpty) {
      binding.targetMap[binding.valueKey] = {
        'value': id,
        'id': id,
        'label': fallbackName,
      };
    }
    if (partyType == null) return;
    try {
      final details =
          await session.call('flutter/v1/billing-parties/$partyType/$id')
              as Json;
      if (!mounted) return;
      final label = recordOptionTitle(details, resource: res);
      setState(() {
        _lastAppliedPartyDetails = details;
        binding.targetMap[binding.valueKey] = {
          'value': id,
          'id': id,
          'label': label,
          'raw': details,
        };
        revision++;
      });
    } catch (_) {}
  }

  void _applyBillingDetails(Json details, {bool force = false}) {
    for (final attr in _billingPrefillAttrs) {
      if (!force && _userEditedBillingFields.contains(attr)) continue;
      if (details.containsKey(attr)) {
        values[attr] = details[attr];
      }
    }
    if (force) {
      _userEditedBillingFields.clear();
    }
    _lastAppliedPartyDetails = details;
    revision++;
    changed();
  }

  Future<void> onBillingPartySelected(
    Json selected,
    Json fieldSchema,
    String? resource, {
    Json? siblings,
  }) async {
    if (!invoice || selected.isEmpty) return;
    final id = intValue(selected);
    if (id == null) return;
    final partyType = _resolvePartyType(
      fieldSchema,
      resource,
      siblings: siblings,
    );
    final rawFallback = selected['raw'] is Map
        ? Json.from(selected['raw'] as Map)
        : Json.from(selected);
    if (partyType == null) {
      setState(() {
        _applyBillingDetails(rawFallback);
      });
      return;
    }
    setState(() => _loadingBillingParty = true);
    try {
      final details =
          await session.call('flutter/v1/billing-parties/$partyType/$id')
              as Json;
      if (!mounted) return;
      setState(() {
        _loadingBillingParty = false;
        _applyBillingDetails(details);
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loadingBillingParty = false;
        _applyBillingDetails(rawFallback);
      });
    }
  }

  double get _snackBarBottomMargin => step + 1 == sections.length ? 96.0 : 86.0;

  void _toast(String message) {
    if (!mounted) return;
    toast(context, message, bottomMargin: _snackBarBottomMargin);
  }

  Future<void> resetBillingFromRecord() async {
    final details = _lastAppliedPartyDetails;
    if (details == null) return;
    setState(() => _applyBillingDetails(details, force: true));
    _toast('Billing details reset from selected record.');
  }

  void _clearDependentBilling(Map map, List<Json> dependents) {
    for (final dep in dependents) {
      map.remove(dep['attribute']);
    }
    if (invoice &&
        (_lastAppliedPartyDetails != null ||
            _userEditedBillingFields.isNotEmpty)) {
      for (final attr in _billingPrefillAttrs) {
        if (attr != 'currency') map.remove(attr);
      }
      _userEditedBillingFields.clear();
      _lastAppliedPartyDetails = null;
    }
  }

  Future<bool> _confirmClearDependentBilling(
    Map map,
    Json parentField,
    List<Json> dependents,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Switch customer type?')),
        content: Text(
          tr(
            'Switching types clears the linked record and resets billing fields you edited.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(tr('Keep current')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(tr('Clear & switch')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return false;
    _clearDependentBilling(map, dependents);
    return true;
  }

  Future<void> insertTerms() async {
    if (invoiceOptions.isEmpty) await loadInvoiceOptions();
    if (!mounted) return;
    if (invoiceOptions['terms'] case final String terms when terms.isNotEmpty) {
      values['terms'] = terms;
      revision++;
      changed();
    } else {
      _toast(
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
    await writeDraft(clear: true);
    if (mounted) finish(Json.from(values));
  }

  Widget repeatedField(
    Json schema,
    List<dynamic> items,
    int index,
    ValueChanged<dynamic> change,
    String path,
  ) => field(
    (schema['items'] as Json?) ?? <String, dynamic>{},
    items[index],
    (value) {
      items[index] = value;
      change(items);
    },
    '$path.$index',
    {},
    [],
  );

  List<dynamic> _resolvedFieldChoices(Json f, Map siblings) {
    final attr = f['attribute']?.toString() ?? '';
    if (deal && attr == 'pipeline_id' && _dealPipelineOptions.isNotEmpty) {
      return _dealPipelineOptions;
    }
    if (deal &&
        (attr == 'deal_stage_id' || attr == 'stage_id' || attr == 'stage')) {
      final parentId =
          optionValue(siblings['pipeline_id']) ??
          optionValue(values['pipeline_id']) ??
          _dealDefaultPipelineId;
      final source = _dealStageOptions.isNotEmpty
          ? _dealStageOptions
          : (f['options'] as List? ?? const []).whereType<Json>().toList();
      if (parentId == null) return source;
      return [
        for (final stage in source)
          if (stage['pipeline_id']?.toString() == parentId.toString() ||
              !stage.containsKey('pipeline_id'))
            stage,
      ];
    }
    final dep = f['depends_on'], parent = optionValue(siblings[dep]);
    return (f['options'] as List? ?? [])
        .where((o) => dep == null || o[dep]?.toString() == parent?.toString())
        .toList();
  }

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
    final choices = _resolvedFieldChoices(f, siblings);
    final itemsSchema = f['items'] as Json?;
    final isTaxList = invoice && f['attribute'] == 'taxes';
    final isChipList =
        f['attribute'] == 'tags' ||
        f['attribute'] == 'allowed_payment_modes' ||
        (f['type'] == 'list' && itemsSchema?['type'] == 'select');
    final messages = [
      for (final entry in errors.entries)
        if (entry.key == path ||
            ((isChipList || isTaxList) && entry.key.startsWith('$path.')))
          ...(entry.value is List ? entry.value as List : [entry.value]),
    ];
    final error = messages.isEmpty ? null : messages.join('\n');
    final decoration = InputDecoration(labelText: title, errorText: error);
    String? requiredValue(dynamic v) =>
        f['required'] == true && (v == null || v == '') ? 'Required' : null;
    Widget result;
    final itemChoices = (itemsSchema?['options'] as List? ?? [])
        .whereType<Json>()
        .toList();
    final chips = itemChoices.isEmpty ? choices : itemChoices;
    final format = f['format'];
    if (f['attribute'] == 'tags') {
      final rawOpts = (itemsSchema?['options'] as List? ?? [])
          .whereType<Json>()
          .toList();
      final rowTags = widget.row?['tags'];
      final tagOpts = <Json>[
        ...rawOpts,
        if (rowTags is List)
          for (final t in rowTags)
            if (t is Map)
              <String, dynamic>{
                'value': t['id'] ?? t['value'],
                'label': (t['name'] ?? t['label'] ?? '').toString(),
              },
      ];
      result = TagInput(
        values: tagPayload(value),
        options: tagOpts,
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
          if (format == 'country') {
            return searchCountryOptions(
              api: widget.repo.api,
              query: query,
              preloaded: options,
              tryRemote: session.feature('contact_detail'),
            );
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
      final rawDateStr = _scheduleDateString(value);
      result = FormField<dynamic>(
        initialValue: value,
        validator: requiredValue,
        builder: (state) => InkWell(
          onTap: () async {
            final selected = await pickRecordDate(
              context,
              title: title,
              time: withTime,
              value: rawDateStr.isEmpty ? null : rawDateStr,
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
              rawDateStr.isEmpty
                  ? tr('Set date')
                  : formatRecordDate(
                      rawDateStr,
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
    } else if (f['attribute'] == 'allowed_payment_modes') {
      final availableOptions = paymentMethodOptions(chips);
      result = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 4,
        children: [
          multiSelectChipField(
            title,
            value,
            availableOptions,
            error,
            change,
            required: f['required'] == true,
            integerIds: true,
            emptyText: 'No payment methods available.',
          ),
          if (_paymentMethodsLoaded && availableOptions.isEmpty)
            Text(
              tr('Add on web in Billing Settings > Payment Methods.'),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
        ],
      );
    } else if (f['type'] == 'list' && itemsSchema?['type'] == 'select') {
      final availableOptions = chips.whereType<Json>().toList();
      result = multiSelectChipField(
        title,
        value,
        availableOptions,
        error,
        change,
        required: f['required'] == true,
        integerIds: false,
        emptyText: 'No options available.',
      );
    } else if (isTaxList) {
      result = invoiceTaxesField(title, value, change, siblings, error);
    } else if (f['type'] == 'reference') {
      final resource = relationResource(f, schema, parent);
      final visibility = session.moduleVisibility;
      if (f['required'] != true &&
          resource != null &&
          resource != 'users' &&
          !visibility.isVisible(resource, ModuleSection.relatedTabs)) {
        return const SizedBox.shrink();
      }
      final options = choices.whereType<Json>().toList();
      final isPartyAttr = _isBillingPartyField(
        path,
        f['attribute']?.toString(),
      );
      result = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 4,
        children: [
          pickerField(
            title,
            value,
            options,
            decoration,
            requiredValue,
            (next) {
              change(next);
              if (isPartyAttr && next is Json) {
                unawaited(
                  onBillingPartySelected(
                    next,
                    f,
                    resource,
                    siblings: Json.from(siblings),
                  ),
                );
              }
            },
            (term) => resource == null
                ? Future.value(
                    options
                        .where((option) => matchesOption(option, term))
                        .toList(),
                  )
                : searchRecords(widget.repo.api, resource, term),
            resource: resource,
            loading: isPartyAttr && _loadingBillingParty,
          ),
          if (isPartyAttr && _lastAppliedPartyDetails != null)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: _loadingBillingParty
                    ? null
                    : () => unawaited(resetBillingFromRecord()),
                icon: const Icon(Icons.restart_alt, size: 16),
                label: Text(tr('Reset from record')),
              ),
            ),
        ],
      );
    } else if (f['options'] is List) {
      final visibility = session.moduleVisibility;
      final options = choices.whereType<Json>().where((opt) {
        final related = opt['related_resource']?.toString() ?? '';
        if (related.isNotEmpty && related != 'users') {
          return visibility.isVisible(related, ModuleSection.any);
        }
        return true;
      }).toList();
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
      final children = childrenOf(f);
      final map = value is Map
          ? Map<String, dynamic>.from(value)
          : <String, dynamic>{};
      final hidesDuplicateHeading =
          children.isNotEmpty &&
          ((children.length == 2 &&
                  children.any(
                    (c) =>
                        c['format'] == 'currency' ||
                        c['attribute'] == 'currency',
                  )) ||
              (children.first['label']?.toString() == title));
      result = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!hidesDuplicateHeading) Text(title),
          ...group(children, map, () => change(map), path),
        ],
      );
    } else if (f['type'] == 'list') {
      final items = value is List ? List<dynamic>.of(value) : <dynamic>[],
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
                            final defTaxes =
                                (invoiceOptions['default_taxes'] as List? ??
                                        const [])
                                    .whereType<Map>()
                                    .toList();
                            items.add(
                              f['attribute'] == 'line_items'
                                  ? <String, dynamic>{
                                      'taxes': [
                                        for (
                                          var j = 0;
                                          j < defTaxes.length;
                                          j++
                                        )
                                          normalizedTaxRow(defTaxes[j], j),
                                      ],
                                      if (invoiceOptions['default_tax_group_id'] !=
                                          null)
                                        'tax_group_id':
                                            invoiceOptions['default_tax_group_id'],
                                      'metadata': <String, dynamic>{},
                                    }
                                  : null,
                            );
                            change(items);
                          },
                    icon: const Icon(Icons.add, size: 18),
                    label: Text(
                      ['line_items', 'items'].contains(f['attribute'])
                          ? tr('Add item')
                          : tr('Add'),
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
                      tooltip: tr('Remove item {0}', [i + 1]),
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
      final attr = f['attribute']?.toString() ?? '';
      final isRichText = RichTextDocument.isRichTextField(
        f,
        value,
        parentAttr: parent.toString(),
      );
      final extHelper = AppExtensionRegistry.instance.fieldHelper(
        session,
        widget.repo.name,
        attr,
        type?.toString() ?? '',
      );
      final suffixIcon = extHelper == null
          ? null
          : IconButton(
              tooltip: extHelper.tooltip,
              icon: Icon(extHelper.icon),
              onPressed: () async {
                final picked = await extHelper.pickText(
                  context,
                  session,
                  widget.repo.name,
                  attr,
                  isRichText
                      ? RichTextDocument.toEditableText(value)
                      : value?.toString(),
                );
                if (picked != null && mounted) {
                  change(
                    isRichText
                        ? RichTextDocument.toDocument(picked, original: value)
                        : picked,
                  );
                  revision++;
                  changed();
                }
              },
            );
      if (isRichText) {
        result = RichTextField(
          value: value,
          decoration: decoration.copyWith(suffixIcon: suffixIcon),
          validator: (v) => requiredValue(v?.trim()),
          onChanged: change,
        );
      } else {
        final currencyCode =
            (optionValue(siblings['currency']) ??
                    optionValue(values['currency']) ??
                    session.bootstrap['currency'] ??
                    'USD')
                .toString();
        String? moneyPrefix() {
          if (!numeric ||
              (format != 'money' &&
                  ![
                    'amount',
                    'value',
                    'unit_price',
                  ].contains(f['attribute']))) {
            return null;
          }
          if (currencyCode.toUpperCase() == 'INR') return '₹ ';
          try {
            return '${NumberFormat.simpleCurrency(name: currencyCode).currencySymbol} ';
          } catch (_) {
            return currencyCode.isEmpty ? null : '$currencyCode ';
          }
        }

        result = TextFormField(
          initialValue: value is Map ? jsonEncode(value) : value?.toString(),
          scrollPadding: const EdgeInsets.only(bottom: 108),
          decoration: decoration.copyWith(
            suffixIcon: suffixIcon,
            prefixText: moneyPrefix(),
          ),
          maxLines: type == 'text' ? 3 : 1,
          textInputAction: type == 'text'
              ? TextInputAction.newline
              : TextInputAction.next,
          keyboardType: numeric
              ? const TextInputType.numberWithOptions(
                  decimal: true,
                  signed: true,
                )
              : ['date', 'datetime'].contains(type)
              ? TextInputType.datetime
              : type == 'text'
              ? TextInputType.multiline
              : TextInputType.text,
          validator: (v) {
            final req = requiredValue(v?.trim());
            if (v != null &&
                v.trim().isNotEmpty &&
                (format == 'email' || f['attribute'] == 'email') &&
                !RegExp(r'^[^@\s]+@[^@\s]+$').hasMatch(v.trim())) {
              return tr('Enter a valid email address');
            }
            if (req != null || v == null || v.isEmpty) return req;
            if (numeric) {
              final n = type == 'integer' ? int.tryParse(v) : num.tryParse(v);
              if (n == null || !n.isFinite) {
                return tr('Enter a valid {0}', [tr(type)]);
              }
              if (f['min'] != null && n < f['min'] ||
                  f['max'] != null && n > f['max']) {
                return tr('Outside allowed range');
              }
            }
            if (['date', 'datetime'].contains(type) &&
                DateTime.tryParse(v) == null) {
              return tr('Enter an ISO date');
            }
            if (type == 'object') {
              try {
                if (jsonDecode(v) is Map) return null;
              } catch (_) {}
              return tr('Enter a JSON object');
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
    }
    final anchorKey = fieldAnchors.putIfAbsent(path, GlobalKey.new);
    return Padding(
      key: anchorKey,
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Focus(
        skipTraversal: true,
        onFocusChange: (hasFocus) {
          if (!hasFocus) return;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            final ctx = anchorKey.currentContext;
            if (ctx != null && ctx.mounted) {
              unawaited(
                Scrollable.ensureVisible(
                  ctx,
                  alignment: 0.22,
                  duration: const Duration(milliseconds: 180),
                  curve: Curves.easeOutCubic,
                ),
              );
            }
          });
        },
        child: KeyedSubtree(
          key: ValueKey('$path/$parent/$revision'),
          child: result,
        ),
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

  String resolvedLabel(Object? value, List<Json> options, {String? resource}) {
    if (value == null || (value is String && value.trim().isEmpty)) {
      return 'Select a record';
    }
    final match = options
        .where((item) => recordIdsEqual(item, value))
        .firstOrNull;
    if (match != null) {
      return recordOptionTitle(match, resource: resource);
    }
    if (value is Map) {
      final title = recordOptionTitle(value, resource: resource);
      if (title.isNotEmpty) return title;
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
    String? resource,
    bool loading = false,
  }) => FormField<dynamic>(
    initialValue: value,
    validator: (_) => validator(value),
    builder: (state) {
      final label = resolvedLabel(value, options, resource: resource);
      final placeholder = label == 'Select a record';
      return InkWell(
        onTap: () async {
          final selected = await pickRecord(
            context,
            title: tr('Select {0}', [title.toLowerCase()]),
            selected: value,
            load: load,
            accountCurrency: accountCurrency,
            currencyOptions: accountCurrency == null ? const [] : options,
            resource: resource,
          );
          if (selected != null && mounted) {
            final next = selected.isEmpty
                ? null
                : !storeLabel
                ? optionValue(selected)
                : toSelectedRecordOption(selected, resource: resource);
            if (state.mounted) state.didChange(next);
            change(next);
          }
        },
        child: InputDecorator(
          decoration: decoration.copyWith(
            errorText: decoration.errorText ?? state.errorText,
            suffixIcon: loading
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
            loading
                ? tr('Loading details…')
                : placeholder
                ? tr('Select a record')
                : label,
            style: placeholder
                ? TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  )
                : null,
          ),
        ),
      );
    },
  );

  Widget referenceList(
    String title,
    Json schema,
    Object? value,
    String? error,
    ValueChanged<dynamic> change,
  ) {
    final rawSelected = value is List ? value : const [];
    final detailKey = switch (schema['attribute']?.toString()) {
      'assignees' => 'assignee_details',
      'followers' => 'follower_details',
      _ => null,
    };
    final detailOpts = detailKey != null && widget.row?[detailKey] is List
        ? (widget.row![detailKey] as List)
              .whereType<Map>()
              .map(
                (u) => <String, dynamic>{
                  'value': u['id'] ?? u['value'],
                  'label': (u['name'] ?? u['label'] ?? '').toString(),
                },
              )
              .toList()
        : const <Json>[];
    final options = <Json>[
      ...(schema['options'] as List? ?? []).whereType<Json>(),
      ...detailOpts,
    ];
    final resource =
        schema['related_resource']?.toString() ??
        (schema['attribute'] == 'companies' || title == 'Companies'
            ? 'companies'
            : null);
    final selected = rawSelected.where((item) {
      if (item == null) return false;
      if (item is String &&
          (item.trim().isEmpty || item.trim() == 'Select a record')) {
        return false;
      }
      final lbl = resolvedLabel(item, options, resource: resource);
      return lbl != 'Select a record' && lbl.trim().isNotEmpty;
    }).toList();
    if (resource != null &&
        resource != 'users' &&
        !session.moduleVisibility.isVisible(
          resource,
          ModuleSection.relatedTabs,
        )) {
      return const SizedBox.shrink();
    }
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
                  title: tr('Select {0}', [title.toLowerCase()]),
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
              label: Text(tr('Add')),
            ),
          ],
        ),
        Wrap(
          spacing: 8,
          children: [
            for (final (index, item) in selected.indexed)
              InputChip(
                label: Text(resolvedLabel(item, options, resource: resource)),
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
    if (deal) {
      final byAttr = <String, Json>{
        for (final f in writable)
          if (f['attribute'] != null) f['attribute'].toString(): f,
      };
      final basicsOrder = [
        'title',
        'pipeline_id',
        'deal_stage_id',
        'stage_id',
        'stage',
        'probability_override',
        'value',
        'tax_type',
        'discount_type',
      ];
      final basics = <Json>[
        for (final key in basicsOrder)
          if (byAttr.containsKey(key)) byAttr[key]!,
      ];
      final contactFields = <Json>[
        for (final f in writable)
          if (const {
            'company_id',
            'contact_id',
            'contacts',
          }.contains(f['attribute']?.toString()))
            f,
      ];
      final placed = {
        for (final f in basics) f['attribute']?.toString(),
        for (final f in contactFields) f['attribute']?.toString(),
      };
      final details = <Json>[
        for (final f in writable)
          if (!placed.contains(f['attribute']?.toString())) f,
      ];
      return [
        if (basics.isNotEmpty) ('Basics', basics),
        if (contactFields.isNotEmpty) ('Contact', contactFields),
        if (details.isNotEmpty || writable.isEmpty)
          ('Dates & settings', details),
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
      if (visible(f, map) &&
          f['read_only'] != true &&
          !(invoice &&
              prefix.startsWith('line_items.') &&
              const {'metadata', 'tax_group_id'}.contains(f['attribute'])))
        field(
          f,
          relationValue(f, map),
          (v) {
            final attr = f['attribute']?.toString() ?? '';
            if (deal && prefix.isEmpty) {
              _userEditedDealFields.add(attr);
            }
            if (deal && attr == 'pipeline_id') {
              final nextPipelineId = optionValue(v);
              map['pipeline_id'] = v;
              final stageAttr = _dealStageAttr();
              final validStages = _dealStagesForPipeline(nextPipelineId);
              final currentStageId = optionValue(map[stageAttr])?.toString();
              final keepsCurrent =
                  currentStageId != null &&
                  validStages.any(
                    (s) => optionValue(s)?.toString() == currentStageId,
                  );
              if (!keepsCurrent) {
                map[stageAttr] = validStages.isNotEmpty
                    ? optionValue(validStages.first)
                    : null;
              }
              final parsedPid = int.tryParse(nextPipelineId?.toString() ?? '');
              if (parsedPid == null ||
                  !_dealOverridePipelineIds.contains(parsedPid)) {
                map.remove('probability_override');
              }
              revision++;
              changed();
              return;
            }
            final fieldPath = prefix.isEmpty ? attr : '$prefix.$attr';
            final dependents = (scope ?? schema)
                .where((sibling) => sibling['depends_on'] == f['attribute'])
                .toList();
            if (dependents.isNotEmpty &&
                optionValue(map[attr])?.toString() !=
                    optionValue(v)?.toString()) {
              if (_isBillingPartyField(fieldPath, attr) &&
                  _userEditedBillingFields.isNotEmpty) {
                unawaited(
                  _confirmClearDependentBilling(map, f, dependents).then((ok) {
                    if (!mounted) return;
                    if (ok) map[attr] = v;
                    revision++;
                    changed();
                  }),
                );
              } else {
                _clearDependentBilling(map, dependents);
                map[attr] = v;
                revision++;
                changed();
              }
              return;
            }
            if (prefix.isEmpty && _billingPrefillAttrs.contains(attr)) {
              _userEditedBillingFields.add(attr);
            }
            map[attr] = v;
            if (prefix.isEmpty &&
                isBillingDoc &&
                (attr == 'payment_terms' || attr == 'invoice_date')) {
              final nextTerm = optionValue(map['payment_terms'])?.toString();
              if (nextTerm != null && nextTerm != 'custom') {
                final computedDue = BillingNumberingFormatter.computeDueDateIso(
                  map['invoice_date']?.toString(),
                  nextTerm,
                  paymentTermsOptions:
                      (invoiceOptions['payment_terms'] as List? ?? const [])
                          .whereType<Map>(),
                );
                if (computedDue != null) {
                  map['due_date'] = computedDue;
                  revision++;
                }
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
        Text(tr('Basics'), style: Theme.of(context).textTheme.titleMedium),
        ...contactPairs(basics),
        if (addresses.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text(tr('Address'), style: Theme.of(context).textTheme.titleMedium),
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
    if (deal &&
        main.any(
          (f) =>
              f['attribute'] == 'pipeline_id' ||
              f['attribute'] == _dealStageAttr(),
        )) {
      final selectedPid = optionValue(values['pipeline_id']);
      final stagesForSelected = _dealStagesForPipeline(selectedPid);
      final missingPipeline =
          _dealPipelinesLoaded && _dealPipelineOptions.isEmpty;
      final missingStage =
          _dealPipelinesLoaded &&
          selectedPid != null &&
          stagesForSelected.isEmpty;
      if (missingPipeline || missingStage) {
        result.add(
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Surface(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 8,
                children: [
                  Row(
                    spacing: 8,
                    children: [
                      Icon(
                        Icons.view_kanban_outlined,
                        size: 20,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                      Expanded(
                        child: Text(
                          missingPipeline
                              ? tr('No deal pipelines configured')
                              : tr('No stages in this pipeline'),
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ),
                    ],
                  ),
                  Text(
                    missingPipeline
                        ? tr(
                            'Create a pipeline with stages in Deals Settings to organize your deals.',
                          )
                        : tr(
                            'Add at least one stage to this pipeline in Deals Settings.',
                          ),
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: FilledButton.icon(
                      onPressed: () async {
                        await context.push('/ext/parity/settings/deals');
                        if (mounted) {
                          await _loadDealDefaultsAndPipelines();
                        }
                      },
                      icon: const Icon(Icons.settings_outlined, size: 18),
                      label: Text(tr('Configure Pipelines & Stages')),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      }
    }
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
            title: Text(tr('Address')),
            subtitle: Text(tr('Optional')),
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
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: insertTerms,
              icon: const Icon(Icons.description_outlined, size: 18),
              label: Text(tr('Insert saved terms')),
            ),
          ),
        );
      }
      result.add(buildInvoiceReviewCard(context));
    }
    if (result.isEmpty) {
      result.add(Text(tr('No additional fields for these selections.')));
    }
    return result;
  }

  NumberFormat invoiceCurrencyFormatter() {
    final currency =
        (optionValue(values['currency']) ?? session.bootstrap['currency'])
            ?.toString();
    if (currency == null || currency.trim().isEmpty) {
      return NumberFormat.decimalPattern();
    }
    try {
      return NumberFormat.simpleCurrency(
        name: currency,
        locale: currency == 'INR'
            ? 'en_IN'
            : session.bootstrap['locale']?.toString(),
      );
    } catch (_) {
      return NumberFormat.decimalPattern();
    }
  }

  List<Json> paymentMethodOptions(List<dynamic> schemaChoices) {
    final byId = <String, Json>{};
    for (final raw
        in (invoiceOptions['payment_methods'] as List? ?? const [])
            .whereType<Map>()) {
      final id = intValue(raw['id'] ?? raw['value']);
      final name = (raw['name'] ?? raw['label'] ?? '').toString();
      if (id != null && name.isNotEmpty) {
        byId[id.toString()] = {'value': id, 'label': name};
      }
    }
    for (final raw in schemaChoices.whereType<Map>()) {
      final id = intValue(optionValue(raw));
      final name = optionLabel(raw);
      if (id != null && name.isNotEmpty) {
        byId.putIfAbsent(id.toString(), () => {'value': id, 'label': name});
      }
    }
    return byId.values.toList();
  }

  Widget multiSelectChipField(
    String title,
    Object? value,
    List<Json> options,
    String? error,
    ValueChanged<dynamic> change, {
    bool required = false,
    bool integerIds = false,
    String emptyText = 'No options available.',
  }) {
    List<Object> selectedList(Object? raw) {
      if (integerIds) return paymentMethodIds(raw);
      return [
        for (final item in (raw as List? ?? const []))
          if (optionValue(item) != null) optionValue(item)!,
      ];
    }

    return FormField<List<Object>>(
      initialValue: selectedList(value),
      validator: (_) =>
          required && selectedList(value).isEmpty ? 'Required' : null,
      builder: (state) {
        final chosen = selectedList(value);
        final chosenKeys = chosen.map((item) => item.toString()).toSet();
        final knownKeys = {
          for (final option in options) optionValue(option)?.toString(): option,
        };
        final displayOptions = <Json>[
          ...options,
          for (final id in chosen)
            if (!knownKeys.containsKey(id.toString()))
              {
                'value': id,
                'label': tr('Method #{0}', [id]),
              },
        ];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 6,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleSmall),
            if (displayOptions.isEmpty)
              Text(
                emptyText,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              )
            else
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  for (final option in displayOptions)
                    FilterChip(
                      label: Text(optionLabel(option)),
                      selected: chosenKeys.contains(
                        optionValue(option)?.toString(),
                      ),
                      onSelected: (selected) {
                        final rawId = optionValue(option);
                        final id = integerIds ? intValue(rawId) : rawId;
                        if (id == null) return;
                        final next = [...chosen];
                        if (selected) {
                          if (!next.any(
                            (existing) => existing.toString() == id.toString(),
                          )) {
                            next.add(id);
                          }
                        } else {
                          next.removeWhere(
                            (existing) => existing.toString() == id.toString(),
                          );
                        }
                        state.didChange(next);
                        change(next);
                      },
                    ),
                ],
              ),
            if (error != null || state.hasError)
              Text(
                error ?? state.errorText!,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.error,
                  fontSize: 12,
                ),
              ),
          ],
        );
      },
    );
  }

  List<Json> availableTaxDefinitions() => [
    for (final raw
        in (invoiceOptions['taxes'] as List? ?? const []).whereType<Map>())
      if (raw['name'] != null && raw['rate'] != null) Json.from(raw),
  ];

  List<Json> availableTaxGroups() => [
    for (final raw
        in (invoiceOptions['tax_groups'] as List? ?? const []).whereType<Map>())
      if (raw['id'] != null) Json.from(raw),
  ];

  String taxDefinitionKey(Map tax) => [
    tax['name'],
    double.tryParse(tax['rate']?.toString() ?? '') ?? 0,
    optionValue(tax['type']) ?? 'percentage',
    tax['is_compound'] == true ? '1' : '0',
    optionValue(tax['role']) ?? 'charged',
  ].join('|');

  Future<void> ensureInvoiceOptionsLoaded() async {
    if (invoiceOptions.isEmpty) {
      await loadInvoiceOptions();
    }
  }

  Future<void> pickTaxForRow(
    Map lineItem,
    List<Json> currentTaxes,
    ValueChanged<dynamic> change, {
    int? replaceIndex,
  }) async {
    await ensureInvoiceOptionsLoaded();
    if (!mounted) return;
    final formatter = invoiceCurrencyFormatter();
    final definitions = availableTaxDefinitions();
    final current = replaceIndex != null && replaceIndex < currentTaxes.length
        ? currentTaxes[replaceIndex]
        : null;
    final optionsByKey = <String, Json>{
      for (final tax in definitions)
        taxDefinitionKey(tax): {
          'value': taxDefinitionKey(tax),
          'label': formatTaxLabel(tax, currencyFormatter: formatter),
          'tax': tax,
        },
    };
    if (current != null) {
      optionsByKey.putIfAbsent(
        taxDefinitionKey(current),
        () => {
          'value': taxDefinitionKey(current),
          'label': formatTaxLabel(current, currencyFormatter: formatter),
          'tax': current,
        },
      );
    }
    final options = optionsByKey.values.toList();
    if (options.isEmpty) {
      _toast('No taxes are configured.');
      return;
    }
    final selected = await pickRecord(
      context,
      title: tr('Select tax'),
      selected: current == null ? null : taxDefinitionKey(current),
      allowClear: false,
      load: (query) async =>
          options.where((option) => matchesOption(option, query)).toList(),
    );
    if (!mounted || selected == null || selected['tax'] is! Map) return;
    final picked = selected['tax'] as Map;
    final next = [for (final row in currentTaxes) Json.from(row)];
    if (replaceIndex != null && replaceIndex < next.length) {
      final preserved = jsonObjectValue(picked['classification']);
      next[replaceIndex] = normalizedTaxRow({
        ...picked,
        'classification': preserved.isNotEmpty
            ? preserved
            : jsonObjectValue(next[replaceIndex]['classification']),
      }, replaceIndex);
    } else {
      next.add(normalizedTaxRow(picked, next.length));
    }
    for (var i = 0; i < next.length; i++) {
      next[i] = normalizedTaxRow(next[i], i);
    }
    lineItem['tax_group_id'] = null;
    lineItem['tax_group_name'] = null;
    change(next);
  }

  Future<void> pickTaxGroupForLine(
    Map lineItem,
    ValueChanged<dynamic> change,
  ) async {
    await ensureInvoiceOptionsLoaded();
    if (!mounted) return;
    final groups = availableTaxGroups();
    if (groups.isEmpty && lineItem['tax_group_id'] == null) {
      _toast('No tax groups are configured.');
      return;
    }
    final options = [
      for (final group in groups)
        {
          'value': group['id'],
          'label': (group['name'] ?? tr('Tax group #{0}', [group['id']]))
              .toString(),
          'group': group,
        },
    ];
    final selected = await pickRecord(
      context,
      title: tr('Select tax group'),
      selected: optionValue(lineItem['tax_group_id']),
      allowClear: true,
      load: (query) async =>
          options.where((option) => matchesOption(option, query)).toList(),
    );
    if (!mounted || selected == null) return;
    if (selected.isEmpty) {
      lineItem['tax_group_id'] = null;
      lineItem['tax_group_name'] = null;
      change(<Json>[]);
      return;
    }
    final group = selected['group'] as Map? ?? const {};
    final rawTaxes = (group['taxes'] as List? ?? const [])
        .whereType<Map>()
        .toList();
    lineItem['tax_group_id'] = selected['value'];
    lineItem['tax_group_name'] = selected['label'];
    change([
      for (var i = 0; i < rawTaxes.length; i++)
        normalizedTaxRow(rawTaxes[i], i),
    ]);
  }

  Widget invoiceTaxesField(
    String title,
    dynamic value,
    ValueChanged<dynamic> change,
    Map lineItem,
    String? error,
  ) {
    final taxes = <Json>[];
    if (value is List) {
      for (final raw in value.whereType<Map>()) {
        if (raw['name'] != null && raw['rate'] != null) {
          taxes.add(normalizedTaxRow(raw, taxes.length));
        }
      }
    }
    final formatter = invoiceCurrencyFormatter();
    final taxType =
        optionValue(values['tax_type'])?.toString() ?? 'tax_exclusive';
    final discountType =
        optionValue(values['discount_type'])?.toString() ?? 'before_tax';
    final calc = calculateInvoiceLine(
      {...lineItem, 'taxes': taxes},
      taxType,
      discountType,
      formatter.decimalDigits ?? 2,
    );
    final groups = availableTaxGroups();
    final selectedGroupId = optionValue(lineItem['tax_group_id']);
    final selectedGroupName = selectedGroupId == null
        ? null
        : (groups
                      .where(
                        (g) =>
                            g['id']?.toString() == selectedGroupId.toString(),
                      )
                      .firstOrNull?['name'] ??
                  lineItem['tax_group_name'] ??
                  'Tax group #$selectedGroupId')
              .toString();

    return Surface(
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
              if (groups.isNotEmpty || selectedGroupId != null)
                TextButton.icon(
                  onPressed: () =>
                      unawaited(pickTaxGroupForLine(lineItem, change)),
                  icon: const Icon(Icons.layers_outlined, size: 18),
                  label: Text(selectedGroupName ?? tr('Tax group')),
                ),
              TextButton.icon(
                onPressed: () =>
                    unawaited(pickTaxForRow(lineItem, taxes, change)),
                icon: const Icon(Icons.add, size: 18),
                label: Text(tr('Add tax')),
              ),
            ],
          ),
          if (error != null)
            Text(
              error,
              style: TextStyle(
                color: Theme.of(context).colorScheme.error,
                fontSize: 12,
              ),
            ),
          for (var i = 0; i < taxes.length; i++) ...[
            if (i > 0) const Divider(height: 1),
            Row(
              children: [
                Expanded(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => unawaited(
                      pickTaxForRow(lineItem, taxes, change, replaceIndex: i),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              formatTaxLabel(
                                taxes[i],
                                currencyFormatter: formatter,
                              ),
                              style: Theme.of(context).textTheme.bodyMedium,
                            ),
                          ),
                          const Icon(Icons.expand_more, size: 18),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  taxes[i]['role'] == 'withheld'
                      ? '-${formatter.format(calc.taxAmounts[i])}'
                      : formatter.format(calc.taxAmounts[i]),
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                IconButton(
                  tooltip: tr('Remove tax {0}', [i + 1]),
                  icon: const Icon(Icons.remove_circle_outline),
                  onPressed: () {
                    final next = [...taxes]..removeAt(i);
                    for (var j = 0; j < next.length; j++) {
                      next[j] = normalizedTaxRow(next[j], j);
                    }
                    lineItem['tax_group_id'] = null;
                    lineItem['tax_group_name'] = null;
                    change(next);
                  },
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  List<Map> _schemaOptionsFor(String attr) {
    final collected = <Map>[];
    void visit(List<Json> list) {
      for (final f in list) {
        if (f['attribute']?.toString() == attr && f['options'] is List) {
          collected.addAll((f['options'] as List).whereType<Map>());
        }
        final nested = childrenOf(f);
        if (nested.isNotEmpty) visit(nested);
      }
    }

    visit(widget.fields);
    return collected;
  }

  Widget _reviewRow(String label, String value) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: 12,
    children: [
      SizedBox(
        width: 112,
        child: Text(
          label,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ),
      Expanded(
        child: Text(value, style: const TextStyle(fontWeight: FontWeight.w600)),
      ),
    ],
  );

  Widget _reviewSectionHeader(String title, int targetStep) => Row(
    children: [
      Expanded(
        child: Text(
          title,
          style: Theme.of(
            context,
          ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
        ),
      ),
      if (targetStep < sections.length)
        TextButton(
          onPressed: busy ? null : () => showStep(targetStep),
          child: Text(tr('Edit')),
        ),
    ],
  );

  String? _numberingPreviewText() {
    final numbering = invoiceOptions['numbering'];
    final scope = creditNote ? 'credit_notes' : 'invoices';
    if (numbering is Map && numbering[scope] is Map) {
      final scopeMap = numbering[scope] as Map;
      final preview = scopeMap['preview']?.toString().trim();
      if (preview != null && preview.isNotEmpty) return preview;
    }
    final cachedValues = MobileParityState.instance.billingSettings?['values'];
    if (cachedValues is Map) {
      final prefix = cachedValues['${scope}_prefix']?.toString();
      if (prefix != null) {
        return BillingNumberingFormatter.preview(
          prefix: prefix,
          nextNumber:
              int.tryParse(
                cachedValues['${scope}_next_number']?.toString() ?? '1',
              ) ??
              1,
          padding:
              int.tryParse(
                cachedValues['${scope}_padding']?.toString() ?? '5',
              ) ??
              5,
          format:
              cachedValues['${scope}_format']?.toString() ?? 'prefix_number',
          customFormat: cachedValues['${scope}_custom_format']?.toString(),
        );
      }
    }
    return null;
  }

  Widget buildInvoiceReviewCard(BuildContext context) {
    final rows =
        (values['line_items'] as List? ?? values['items'] as List? ?? const [])
            .whereType<Map>()
            .toList();
    final formatter = invoiceCurrencyFormatter();
    final precision = formatter.decimalDigits ?? 2;
    final taxType =
        optionValue(values['tax_type'])?.toString() ?? 'tax_exclusive';
    final discountType =
        optionValue(values['discount_type'])?.toString() ?? 'before_tax';
    final currencyCode = LabelResolver.currency(
      optionValue(values['currency']) ?? session.bootstrap['currency'] ?? '',
      serverOptions: _schemaOptionsFor('currency'),
    );

    final partyObj =
        values['billing_party'] ??
        values['linked_id'] ??
        values['customer'] ??
        values['contact_id'] ??
        values['company_id'];
    final party = LabelResolver.linkedRecord(
      partyObj,
      fallbackType:
          (values['billing_party'] is Map
              ? (values['billing_party'] as Map)['type']?.toString()
              : null) ??
          values['billing_party_type']?.toString(),
      details: _lastAppliedPartyDetails,
    );
    final billTo = LabelResolver.safeText(
      values['billing_name'],
      fallback: '',
    ).trim();
    final countryName = LabelResolver.country(
      values['billing_country'],
      serverOptions: _schemaOptionsFor('billing_country'),
    );
    final addressLines = [
      for (final k in const [
        'billing_address_line_1',
        'billing_address_line_2',
      ])
        if (LabelResolver.safeText(values[k], fallback: '').trim().isNotEmpty)
          LabelResolver.safeText(values[k], fallback: '').trim(),
      [
        for (final k in const ['billing_city', 'billing_state', 'billing_zip'])
          if (LabelResolver.safeText(values[k], fallback: '').trim().isNotEmpty)
            LabelResolver.safeText(values[k], fallback: '').trim(),
      ].join(', '),
      if (countryName.trim().isNotEmpty) countryName.trim(),
    ].where((line) => line.isNotEmpty).toList();

    final paymentTermsOptions = [
      ...(invoiceOptions['payment_terms'] as List? ?? const [])
          .whereType<Map>(),
      ..._schemaOptionsFor('payment_terms'),
    ];
    final termsText = values['payment_terms'] == null
        ? ''
        : LabelResolver.paymentTerm(
            values['payment_terms'],
            serverOptions: paymentTermsOptions,
          );
    final taxModeLabel = LabelResolver.taxMode(
      taxType,
      serverOptions: [
        ...(invoiceOptions['tax_types'] as List? ?? const []).whereType<Map>(),
        ..._schemaOptionsFor('tax_type'),
      ],
    );
    final discountModeLabel = LabelResolver.discountMode(
      discountType,
      serverOptions: [
        ...(invoiceOptions['discount_types'] as List? ?? const [])
            .whereType<Map>(),
        ..._schemaOptionsFor('discount_type'),
      ],
    );
    final notesPreview =
        RichTextDocument.isDocumentValue(values['customer_notes'])
        ? RichTextDocument.toPlainText(values['customer_notes']).trim()
        : LabelResolver.safeText(
            values['customer_notes'] ?? values['notes'],
            fallback: '',
          ).trim();
    final termsPreview = RichTextDocument.isDocumentValue(values['terms'])
        ? RichTextDocument.toPlainText(values['terms']).trim()
        : LabelResolver.safeText(values['terms'], fallback: '').trim();

    final numberPreview = _numberingPreviewText();
    return Surface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  tr('Review invoice'),
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              if (numberPreview != null)
                Pill(
                  tr('Next: {0}', [numberPreview]),
                  icon: Icons.tag_outlined,
                ),
            ],
          ),
          _reviewSectionHeader('Customer & billing', 0),
          if (party != null)
            MergeSemantics(
              child: Semantics(
                label: '${party.typeLabel} · ${party.label}',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 4,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      spacing: 8,
                      children: [
                        Pill(
                          party.typeLabel,
                          icon: party.type == 'contact'
                              ? Icons.person_outline
                              : Icons.business_outlined,
                        ),
                        Expanded(
                          child: Text(
                            party.label,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                      ],
                    ),
                    if (party.subtitle != null)
                      Text(
                        party.subtitle!,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          if (billTo.isNotEmpty || addressLines.isNotEmpty)
            _reviewRow(
              'Bill to',
              [if (billTo.isNotEmpty) billTo, ...addressLines].join('\n'),
            ),
          if (currencyCode.isNotEmpty && currencyCode != '—')
            _reviewRow('Currency', currencyCode),
          if (termsText.isNotEmpty && termsText != '—')
            _reviewRow('Payment terms', termsText),
          const Divider(height: 8),
          _reviewSectionHeader('Dates & settings', 1),
          if (values['invoice_date'] is String &&
              (values['invoice_date'] as String).isNotEmpty)
            _reviewRow(
              'Invoice date',
              formatRecordDate(values['invoice_date'] as String, false, null),
            ),
          if (values['due_date'] is String &&
              (values['due_date'] as String).isNotEmpty)
            _reviewRow(
              'Due date',
              formatRecordDate(values['due_date'] as String, false, null),
            ),
          _reviewRow('Tax mode', taxModeLabel),
          _reviewRow('Discount mode', discountModeLabel),
          const Divider(height: 8),
          _reviewSectionHeader('Items (${rows.length})', 2),
          for (final line in rows) ...[
            Builder(
              builder: (_) {
                final explicit = (line['taxes'] as List? ?? const [])
                    .whereType<Map>()
                    .toList();
                final groupId = optionValue(line['tax_group_id'])?.toString();
                final selectedGroup = groupTaxes[groupId];
                final lineTaxes = explicit.isEmpty
                    ? [...?selectedGroup]
                    : explicit;
                final calc = calculateInvoiceLine(
                  {...line, 'taxes': lineTaxes},
                  taxType,
                  discountType,
                  precision,
                  perDocumentTaxRounding:
                      invoiceOptions['tax_rounding'] != null &&
                      invoiceOptions['tax_rounding'] != 'per_line',
                );
                final desc = LabelResolver.safeText(
                  line['description'] ?? line['name'],
                  fallback: 'Item',
                );
                final qtyNum =
                    double.tryParse(line['quantity']?.toString() ?? '1') ?? 1;
                final qty = qtyNum == qtyNum.truncateToDouble()
                    ? qtyNum.toInt().toString()
                    : qtyNum.toString();
                final price = formatter.format(
                  double.tryParse(line['unit_price']?.toString() ?? '') ?? 0,
                );
                final taxStr = lineTaxes
                    .map(
                      (t) => LabelResolver.taxLabel(
                        t,
                        currencyFormatter: formatter,
                      ),
                    )
                    .join(', ');
                return Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: 2,
                          children: [
                            Text(
                              desc,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              '$qty × $price'
                              '${calc.discount > 0 ? ' · Discount ${formatter.format(calc.discount)}' : ''}'
                              '${taxStr.isNotEmpty ? ' · $taxStr' : ''}',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        formatter.format(calc.total),
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                );
              },
            ),
          ],
          const Divider(height: 8),
          invoiceTotal(context, detailedTaxes: true),
          if (notesPreview.isNotEmpty || termsPreview.isNotEmpty) ...[
            const Divider(height: 8),
            _reviewSectionHeader('Notes & terms', 3),
            if (notesPreview.isNotEmpty)
              _ExpandableReviewText(label: tr('Notes'), text: notesPreview),
            if (termsPreview.isNotEmpty)
              _ExpandableReviewText(label: tr('Terms'), text: termsPreview),
          ],
        ],
      ),
    );
  }

  Widget invoiceTotal(BuildContext context, {bool detailedTaxes = false}) {
    final rows =
        (values['line_items'] as List? ?? values['items'] as List? ?? const [])
            .whereType<Map>();
    final formatter = invoiceCurrencyFormatter();
    final precision = formatter.decimalDigits ?? 2;
    final taxType =
        optionValue(values['tax_type'])?.toString() ?? 'tax_exclusive';
    final discountType =
        optionValue(values['discount_type'])?.toString() ?? 'before_tax';
    final taxRounding =
        invoiceOptions['tax_rounding']?.toString() ?? 'per_line';

    var groupTax = false;
    for (final line in rows) {
      final explicit = (line['taxes'] as List? ?? const []).whereType<Map>();
      final groupId = optionValue(line['tax_group_id'])?.toString();
      groupTax |=
          explicit.isEmpty && groupId != null && groupTaxes[groupId] == null;
    }

    final localTotals = computeInvoiceDocumentTotals(
      rows,
      taxType: taxType,
      discountType: discountType,
      precision: precision,
      taxRounding: taxRounding,
      groupTaxes: groupTaxes,
    );

    final preview = confirmedTotals;
    final shownWithheld =
        preview?['withholding_total'] as num? ?? localTotals.withholdingTotal;
    final rawBreakdown = preview?['tax_breakdown'];
    final serverBreakdown = rawBreakdown is Map ? rawBreakdown : null;
    return Column(
      spacing: 4,
      children: [
        Row(
          children: [
            Expanded(child: Text(tr('Subtotal'))),
            Text(
              formatter.format(
                preview?['subtotal'] as num? ?? localTotals.subtotal,
              ),
            ),
          ],
        ),
        Row(
          children: [
            Expanded(child: Text(tr('Discount'))),
            Text(
              formatter.format(
                preview?['discount_total'] as num? ?? localTotals.discountTotal,
              ),
            ),
          ],
        ),
        if (detailedTaxes &&
            serverBreakdown != null &&
            serverBreakdown.isNotEmpty)
          for (final entry in serverBreakdown.entries)
            Row(
              children: [
                Expanded(
                  child: Text(
                    LabelResolver.safeText(entry.key, fallback: 'Tax'),
                  ),
                ),
                Text(
                  formatter.format(num.tryParse(entry.value.toString()) ?? 0),
                ),
              ],
            )
        else if (detailedTaxes &&
            localTotals.taxBreakdown.any((t) => t.role != 'withheld'))
          for (final t in localTotals.taxBreakdown.where(
            (t) => t.role != 'withheld',
          ))
            Row(
              children: [
                Expanded(
                  child: Text(
                    LabelResolver.taxLabel({
                      'name': t.name,
                      'rate': t.rate,
                      'type': t.type,
                    }, currencyFormatter: formatter),
                  ),
                ),
                Text(formatter.format(t.amount)),
              ],
            )
        else
          Row(
            children: [
              Expanded(child: Text(tr('Tax'))),
              Text(
                formatter.format(
                  preview?['tax_total'] as num? ?? localTotals.taxTotal,
                ),
              ),
            ],
          ),
        if (shownWithheld > 0)
          Row(
            children: [
              Expanded(child: Text(tr('Withheld tax'))),
              Text('-${formatter.format(shownWithheld)}'),
            ],
          ),
        const Divider(height: 6),
        Row(
          children: [
            Expanded(
              child: Text(
                preview != null
                    ? tr('Total')
                    : groupTax
                    ? tr('Total before tax group')
                    : tr('Total'),
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
            Text(
              formatter.format(preview?['total'] as num? ?? localTotals.total),
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildWizardBody(BuildContext context) {
    final scrollBody = SingleChildScrollView(
      physics: isBillingDoc ? const AlwaysScrollableScrollPhysics() : null,
      controller: scroll,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (corruptDraft)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Surface(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 8,
                  children: [
                    Text(
                      tr('This draft couldn’t be restored'),
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    Text(
                      tr(
                        'Saved draft data was outdated or incomplete. You can start fresh or discard it.',
                      ),
                    ),
                    Row(
                      spacing: 8,
                      children: [
                        OutlinedButton(
                          onPressed: () =>
                              unawaited(_discardCorruptDraftAndReset()),
                          child: Text(tr('Start fresh')),
                        ),
                        TextButton(
                          onPressed: () =>
                              unawaited(_discardCorruptDraftAndReset()),
                          child: Text(tr('Discard')),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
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
    );
    final wizard = FormWizard(
      embedded: widget.embedded,
      steps: sections.map((section) => section.$1).toList(),
      index: step,
      onBack: busy || step == 0 ? null : () => showStep(step - 1),
      onNext: step + 1 == sections.length ? null : nextStep,
      actions: Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
        child: Surface(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 8,
            children: [
              if (invoice && step == 2) invoiceTotal(context),
              if (draftFailed)
                Text(
                  tr('Couldn’t save the draft on this device.'),
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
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
                    child: Text(step > 0 ? tr('Back') : tr('Cancel')),
                  ),
                  Expanded(
                    child: GradientButton(
                      step + 1 < sections.length ? tr('Next') : tr('Save'),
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
                  if (step + 1 == sections.length)
                    PopupMenuButton<String>(
                      tooltip: tr('More save options'),
                      enabled: !busy,
                      icon: const Icon(Icons.more_vert),
                      onSelected: (choice) {
                        if (choice == 'draft') {
                          unawaited(
                            writeDraft().then((saved) {
                              if (context.mounted) {
                                _toast(
                                  saved
                                      ? 'Draft saved on this device.'
                                      : 'Draft storage is unavailable.',
                                );
                              }
                            }),
                          );
                        } else if (choice == 'send') {
                          unawaited(save(send: true));
                        }
                      },
                      itemBuilder: (_) => [
                        if (sections.length > 1)
                          PopupMenuItem(
                            value: 'draft',
                            child: ListTile(
                              dense: true,
                              leading: const Icon(Icons.save_outlined),
                              title: Text(tr('Save as draft (device)')),
                            ),
                          ),
                        if (invoice && session.feature('invoice_actions'))
                          PopupMenuItem(
                            value: 'send',
                            child: ListTile(
                              dense: true,
                              leading: const Icon(Icons.send_outlined),
                              title: Text(tr('Save and send')),
                            ),
                          ),
                      ],
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
      child: isBillingDoc
          ? RefreshIndicator(
              onRefresh: () async {
                await MobileParityState.instance.loadBillingSettings(
                  session,
                  refresh: true,
                );
                await loadInvoiceOptions();
              },
              child: scrollBody,
            )
          : scrollBody,
    );
    return widget.embedded ? wizard : SafeArea(top: false, child: wizard);
  }

  @override
  Widget build(BuildContext context) {
    final titleText = tr(creating ? 'New {0}' : 'Edit {0}', [
      trLabel(widget.resourceLabel ?? tr('record')),
    ]);
    return PopScope<Object?>(
      canPop: closing,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(leave());
      },
      child: widget.embedded
          ? Material(
              type: MaterialType.transparency,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            titleText,
                            style: Theme.of(context).textTheme.titleMedium
                                ?.copyWith(fontWeight: FontWeight.w800),
                          ),
                        ),
                        IconButton(
                          tooltip: tr('Close'),
                          icon: const Icon(Icons.close),
                          onPressed: busy ? null : () => unawaited(leave()),
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1),
                  Flexible(child: _buildWizardBody(context)),
                ],
              ),
            )
          : Scaffold(
              resizeToAvoidBottomInset: true,
              appBar: AppBar(
                automaticallyImplyLeading: false,
                leading: BackButton(
                  onPressed: busy
                      ? null
                      : () =>
                            step > 0 ? showStep(step - 1) : unawaited(leave()),
                ),
                title: Text(titleText),
              ),
              body: _buildWizardBody(context),
            ),
    );
  }
}

class _ExpandableReviewText extends StatefulWidget {
  const _ExpandableReviewText({required this.label, required this.text});

  final String label;
  final String text;

  @override
  State<_ExpandableReviewText> createState() => _ExpandableReviewTextState();
}

class _ExpandableReviewTextState extends State<_ExpandableReviewText> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final long = widget.text.length > 140 || widget.text.contains('\n');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 2,
      children: [
        Text(
          widget.label,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
        Text(
          widget.text,
          maxLines: _expanded || !long ? null : 3,
          overflow: _expanded || !long ? null : TextOverflow.ellipsis,
        ),
        if (long)
          TextButton(
            style: TextButton.styleFrom(
              padding: EdgeInsets.zero,
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            onPressed: () => setState(() => _expanded = !_expanded),
            child: Text(_expanded ? tr('Show less') : tr('Show more')),
          ),
      ],
    );
  }
}
