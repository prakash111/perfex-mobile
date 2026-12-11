import 'dart:async';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../core/module_visibility.dart';
import '../core/session.dart';
import '../data/repository.dart';
import '../extensions/mobile_parity/mobile_parity_client.dart';
import '../shared/app_scaffold.dart';
import '../shared/country_options.dart';
import '../shared/form_wizard.dart';
import '../shared/formatters.dart';
import '../shared/label_resolver.dart';
import '../shared/record_inputs.dart';
import '../shared/rich_text_field.dart';
import '../shared/surfaces.dart';
import '../shared/widgets.dart';
import 'form.dart';
import 'navigation.dart';
import '../i18n/app_strings.dart';

String _newUuidV4() {
  final random = Random.secure();
  final bytes = List<int>.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
      '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}

/// Opens a themed bottom sheet listing available document types (`Quote` first)
/// and returns the selected document type key, or `null` when dismissed.
Future<String?> showDocumentTypePickerSheet(
  BuildContext context,
  Session session, {
  List<Json>? types,
}) async {
  var candidates = types;
  if (candidates == null || candidates.isEmpty) {
    final fromNav = MobileParityState.instance.documentTypesFromNav
        .where((t) => t['can_create'] != false)
        .toList();
    if (fromNav.isNotEmpty) {
      candidates = fromNav;
    } else {
      try {
        final res = await MobileParityClient(session).fetchDocumentTypes();
        candidates = (res['types'] as List? ?? const [])
            .whereType<Map>()
            .map((m) => Json.from(m))
            .where((t) => t['can_create'] != false)
            .toList();
      } catch (_) {
        candidates = [
          {
            'key': 'quote',
            'label': tr('Quote'),
            'plural_label': 'Quotes',
            'formatted_draft_preview': 'Q-DRAFT',
            'can_create': true,
          },
        ];
      }
    }
  }
  if (!context.mounted) return null;
  final ordered = [...candidates]
    ..sort((a, b) {
      final ak = a['key'] == 'quote' ? '0' : '1';
      final bk = b['key'] == 'quote' ? '0' : '1';
      return '$ak${a['label']}'.compareTo('$bk${b['label']}');
    });

  return showAppSheet<String>(
    context: context,
    builder: (ctx) => AppSheetFrame(
      title: tr('Create document'),
      subtitle: tr('Choose the type you want to draft'),
      icon: Icons.description_outlined,
      footer: OutlinedButton(
        onPressed: () => Navigator.of(ctx).pop(),
        child: Text(tr('Cancel')),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 8,
        children: [
          for (final t in ordered)
            ListTile(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: BorderSide(
                  color: Theme.of(
                    ctx,
                  ).colorScheme.outlineVariant.withValues(alpha: .4),
                ),
              ),
              leading: CircleAvatar(
                backgroundColor: Theme.of(ctx).colorScheme.primaryContainer,
                child: Icon(
                  t['key'] == 'quote'
                      ? Icons.request_quote_outlined
                      : Icons.calculate_outlined,
                  color: Theme.of(ctx).colorScheme.primary,
                ),
              ),
              title: Text(
                t['label']?.toString() ?? tr('Quote'),
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: Text(
                t['formatted_draft_preview']?.toString() ??
                    (t['key'] == 'estimate' ? tr('EST-DRAFT') : tr('Q-DRAFT')),
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () =>
                  Navigator.of(ctx).pop(t['key']?.toString() ?? 'quote'),
            ),
        ],
      ),
    ),
  );
}

/// Pushes the full-screen 5-step Quote/Document wizard on the ROOT navigator
/// with the bottom navigation bar hidden. Returns the saved document JSON map
/// if saved/created, or `null` if cancelled/discarded.
Future<Json?> openQuoteWizard(
  BuildContext context,
  Session session, {
  String initialType = 'quote',
  int? documentId,
  String? entityType,
  int? entityId,
  Json? initialPrefill,
  bool lockBillingParty = false,
}) async {
  final nav =
      rootNavigatorKey.currentState ??
      Navigator.of(context, rootNavigator: true);
  return nav.push<Json?>(
    MaterialPageRoute<Json?>(
      settings: RouteSettings(
        name: '/wizard/documents/${documentId == null ? 'new' : 'edit'}',
      ),
      builder: (_) => QuoteWizardScreen(
        session: session,
        initialType: initialType,
        documentId: documentId,
        entityType: entityType,
        entityId: entityId,
        initialPrefill: initialPrefill,
        lockBillingParty: lockBillingParty,
      ),
    ),
  );
}

class QuoteWizardScreen extends StatefulWidget {
  const QuoteWizardScreen({
    required this.session,
    this.initialType = 'quote',
    this.documentId,
    this.entityType,
    this.entityId,
    this.initialPrefill,
    this.lockBillingParty = false,
    super.key,
  });

  final Session session;
  final String initialType;
  final int? documentId;
  final String? entityType;
  final int? entityId;
  final Json? initialPrefill;
  final bool lockBillingParty;

  @override
  State<QuoteWizardScreen> createState() => _QuoteWizardScreenState();
}

class _QuoteWizardScreenState extends State<QuoteWizardScreen> {
  static const _steps = [
    'Customer',
    'Details',
    'Items',
    'Content & terms',
    'Review',
  ];

  late final CrmRepository _api = CrmRepository(widget.session);
  late final MobileParityClient _client = MobileParityClient(widget.session);
  VoidCallback? _navLock;

  int _step = 0;
  bool _loading = true;
  bool _saving = false;
  bool _dirty = false;
  bool _expiryTouchedManually = false;
  bool _billingPartyLocked = false;
  String? _loadError;
  Map<String, String> _fieldErrors = {};
  String _submitIdempotencyKey = _newUuidV4();
  DateTime? _lastSavedDraftAt;

  // Server schema metadata
  String _docType = 'quote';
  String _docTypeLabel = 'Quote';
  bool _supportsSelectableItems = false;
  bool _requiresLineItems = true;
  String _formattedNumberPreview = 'Q-DRAFT';
  int _nonMobileBlocksCount = 0;

  List<Json> _typeOptions = const [];
  List<Json> _partyTypeOptions = const [];
  List<Json> _paymentTermsOptions = const [];
  List<Json> _taxTypeOptions = const [];
  List<Json> _discountTypeOptions = const [];
  List<Json> _currencyOptions = const [];
  List<Json> _countryOptions = const [];
  List<Json> _availableTaxes = const [];
  List<Json> _taxGroups = const [];
  List<Json> _saleAgents = const [];
  List<Json> _pdfTemplates = const [];
  List<Json> _customFieldDefs = const [];
  List<Json> _availableTags = const [];
  List<Json> _savedTerms = const [];
  List<Json> _contentTemplates = const [];
  bool _dealsEnabled = false;
  bool _projectsEnabled = false;
  String _taxRounding = 'per_line';

  // Form state — Step 1 Customer
  String _billingPartyType = 'company';
  Json? _billingParty; // {'id': ..., 'label': ...}
  final _billNameCtrl = TextEditingController();
  final _addr1Ctrl = TextEditingController();
  final _addr2Ctrl = TextEditingController();
  final _cityCtrl = TextEditingController();
  final _stateCtrl = TextEditingController();
  final _zipCtrl = TextEditingController();
  String _country = '';

  // Form state — Step 2 Details
  String _documentDate = DateFormat('yyyy-MM-dd').format(DateTime.now());
  String? _expiryDate;
  String _paymentTerms = 'net_30';
  String _currency = 'USD';
  String _taxType = 'tax_exclusive';
  String _discountType = 'before_tax';
  final _custRefCtrl = TextEditingController();
  final _poNumberCtrl = TextEditingController();
  bool _sendReminders = true;
  int? _pdfTemplateId;
  Json? _saleAgent;
  Json? _deal;
  Json? _project;
  List<String> _tags = [];
  final Map<String, dynamic> _customFieldValues = {};

  // Form state — Step 3 Items
  List<Json> _lineItems = [];

  // Form state — Step 4 Content & Terms
  Object? _contentDoc;
  final _notesCtrl = TextEditingController();
  final _termsCtrl = TextEditingController();

  bool get _isEdit => widget.documentId != null;

  String get _draftCacheKey =>
      'quote_wizard_draft_${widget.session.server}_${widget.documentId ?? widget.initialType}';

  @override
  void initState() {
    super.initState();
    _docType = widget.initialType;
    _billingPartyLocked = widget.lockBillingParty;
    _navLock = bottomNavVisibility.acquire();
    MobileParityState.instance.billingSettingsRevision.addListener(
      _onBillingSettingsChanged,
    );
    unawaited(_initialize());
  }

  void _onBillingSettingsChanged() {
    if (!mounted || _isEdit) return;
    unawaited(_refreshBillingDefaults());
  }

  Future<void> _refreshBillingDefaults() async {
    try {
      final schema = await _client.fetchDocumentSchema(type: _docType);
      if (mounted) {
        setState(() => _applySchema(schema));
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    MobileParityState.instance.billingSettingsRevision.removeListener(
      _onBillingSettingsChanged,
    );
    _navLock?.call();
    _billNameCtrl.dispose();
    _addr1Ctrl.dispose();
    _addr2Ctrl.dispose();
    _cityCtrl.dispose();
    _stateCtrl.dispose();
    _zipCtrl.dispose();
    _custRefCtrl.dispose();
    _poNumberCtrl.dispose();
    _notesCtrl.dispose();
    _termsCtrl.dispose();
    super.dispose();
  }

  Future<void> _initialize() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });

    try {
      final schema = await _client.fetchDocumentSchema(
        type: _docType,
        id: widget.documentId,
      );
      _applySchema(schema);

      if (_isEdit) {
        final detailRes = await _client.getDocument(widget.documentId!);
        final row = detailRes['data'] is Map
            ? Json.from(detailRes['data'] as Map)
            : Json.from(detailRes);
        _applyDocumentRecord(row);
      } else if (widget.entityType != null && widget.entityId != null) {
        final prefill = await _client.fetchDocumentPrefill(
          entityType: widget.entityType!,
          entityId: widget.entityId!,
          type: _docType,
        );
        _applyPrefill(
          prefill,
          lockParty:
              widget.lockBillingParty ||
              prefill['billing_party_locked'] == true,
        );
      }

      if (widget.initialPrefill != null && widget.initialPrefill!.isNotEmpty) {
        _applyPrefill(
          widget.initialPrefill!,
          lockParty: widget.lockBillingParty,
        );
      }

      if (!_isEdit &&
          widget.entityId == null &&
          (widget.initialPrefill?.isEmpty ?? true)) {
        await _tryOfferLocalDraftRestore();
      }
    } catch (e) {
      if (mounted) {
        setState(() => _loadError = errorText(e));
      }
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  void _applySchema(Json schema) {
    final typeInfo = schema['type'] is Map
        ? Json.from(schema['type'] as Map)
        : const <String, dynamic>{};
    final defaults = schema['defaults'] is Map
        ? Json.from(schema['defaults'] as Map)
        : const <String, dynamic>{};
    final options = schema['options'] is Map
        ? Json.from(schema['options'] as Map)
        : const <String, dynamic>{};
    final templates = options['templates'] is Map
        ? Json.from(options['templates'] as Map)
        : const <String, dynamic>{};
    final links = options['billing_links'] is Map
        ? Json.from(options['billing_links'] as Map)
        : const <String, dynamic>{};

    _docType = typeInfo['key']?.toString() ?? _docType;
    _docTypeLabel = typeInfo['label']?.toString() ?? 'Quote';
    _supportsSelectableItems = typeInfo['supports_selectable_items'] == true;
    _requiresLineItems = typeInfo['requires_line_items'] != false;
    _formattedNumberPreview =
        defaults['next_number_preview']?.toString() ??
        defaults['formatted_number_preview']?.toString() ??
        'Q-DRAFT';
    _taxRounding = defaults['tax_rounding']?.toString() ?? 'per_line';

    final visibility = _api.session.moduleVisibility;
    _typeOptions = _mapList(schema['types']);
    _partyTypeOptions = _mapList(options['billing_party_types']).where((pt) {
      final res = _partyResource((pt['key'] ?? '').toString());
      return visibility.isVisible(res, ModuleSection.any);
    }).toList();
    if (_partyTypeOptions.isNotEmpty &&
        !_partyTypeOptions.any((pt) => pt['key'] == _billingPartyType)) {
      _billingPartyType =
          _partyTypeOptions.first['key']?.toString() ?? _billingPartyType;
    }
    _paymentTermsOptions = _mapList(options['payment_terms']);
    _taxTypeOptions = _mapList(options['tax_types']);
    _discountTypeOptions = _mapList(options['discount_types']);
    _currencyOptions = _mapList(options['currencies']);
    if (_currencyOptions.isEmpty) {
      _currencyOptions = const [
        {'code': 'USD', 'name': 'US Dollar', 'precision': 2},
        {'code': 'INR', 'name': 'Indian Rupee', 'precision': 2},
        {'code': 'EUR', 'name': 'Euro', 'precision': 2},
        {'code': 'GBP', 'name': 'British Pound', 'precision': 2},
        {'code': 'AUD', 'name': 'Australian Dollar', 'precision': 2},
        {'code': 'CAD', 'name': 'Canadian Dollar', 'precision': 2},
      ];
    }
    _countryOptions = normalizeCountryOptions(options['countries']);
    _availableTaxes = _mapList(options['taxes']);
    _taxGroups = _mapList(options['tax_groups']);
    _saleAgents = _mapList(options['sale_agents']);
    _pdfTemplates = _mapList(options['pdf_templates']);
    _customFieldDefs = _mapList(options['custom_fields']);
    _availableTags = _mapList(options['tags']);
    _savedTerms = _mapList(templates['saved_terms']);
    _contentTemplates = _mapList(templates['content_templates']);
    _dealsEnabled =
        links['deals_enabled'] == true &&
        visibility.isVisible('deals', ModuleSection.relatedTabs);
    _projectsEnabled =
        links['projects_enabled'] == true &&
        visibility.isVisible('projects', ModuleSection.relatedTabs);

    if (!_isEdit) {
      _documentDate = defaults['document_date']?.toString() ?? _documentDate;
      _paymentTerms = defaults['payment_terms']?.toString() ?? _paymentTerms;
      _expiryDate =
          defaults['expiry_date']?.toString() ??
          _computeExpiry(_documentDate, _paymentTerms);
      _currency =
          defaults['currency']?.toString() ??
          widget.session.bootstrap['currency']?.toString() ??
          'USD';
      _taxType = defaults['tax_type']?.toString() ?? _taxType;
      _discountType = defaults['discount_type']?.toString() ?? _discountType;
      if (_notesCtrl.text.isEmpty &&
          (defaults['customer_notes']?.toString() ?? '').isNotEmpty) {
        _notesCtrl.text = defaults['customer_notes'].toString();
      }
      if (_termsCtrl.text.isEmpty &&
          (defaults['terms']?.toString() ?? '').isNotEmpty) {
        _termsCtrl.text = defaults['terms'].toString();
      }
      final defAgentId = intValue(defaults['sale_agent_id']);
      if (defAgentId != null && _saleAgent == null) {
        _saleAgent = _saleAgents
            .where((u) => intValue(u['id']) == defAgentId)
            .firstOrNull;
      }
    }
  }

  void _applyPrefill(Json data, {bool lockParty = false}) {
    final partyMap = data['billing_party'] is Map
        ? Json.from(data['billing_party'] as Map)
        : null;
    final rawPartyType =
        data['billing_party_type']?.toString() ?? partyMap?['type']?.toString();
    if (rawPartyType != null && rawPartyType.isNotEmpty) {
      _billingPartyType = _normalizePartyType(rawPartyType);
    }

    final partyId = intValue(data['billing_party_id'] ?? partyMap?['id']);
    if (partyId != null) {
      final partyLabel =
          partyMap?['name']?.toString() ??
          data['billing_name']?.toString() ??
          data['customer_name']?.toString() ??
          'Record #$partyId';
      _billingParty = {
        'id': partyId,
        'value': partyId,
        'label': partyLabel,
        'name': partyLabel,
        'type': _billingPartyType,
      };
      if (lockParty) _billingPartyLocked = true;
    }

    void fillText(TextEditingController c, Object? val) {
      if (val != null && val.toString().trim().isNotEmpty) {
        c.text = val.toString();
      }
    }

    fillText(_billNameCtrl, data['billing_name']);
    fillText(_addr1Ctrl, data['billing_address_line_1']);
    fillText(_addr2Ctrl, data['billing_address_line_2']);
    fillText(_cityCtrl, data['billing_city']);
    fillText(_stateCtrl, data['billing_state']);
    fillText(_zipCtrl, data['billing_zip']);
    if ((data['billing_country']?.toString() ?? '').isNotEmpty) {
      _country = LabelResolver.countryCode(
        data['billing_country'],
        serverOptions: _countryOptions,
      );
    }
    if ((data['currency']?.toString() ?? '').isNotEmpty) {
      _currency = data['currency'].toString().toUpperCase();
    }
    if ((data['payment_terms']?.toString() ?? '').isNotEmpty) {
      _paymentTerms = data['payment_terms'].toString();
    }
    if ((data['document_date']?.toString() ?? '').isNotEmpty) {
      _documentDate = data['document_date'].toString();
    }
    if ((data['expiry_date']?.toString() ?? '').isNotEmpty) {
      _expiryDate = data['expiry_date'].toString();
    } else {
      _expiryDate = _computeExpiry(_documentDate, _paymentTerms);
    }
    if ((data['tax_type']?.toString() ?? '').isNotEmpty) {
      _taxType = data['tax_type'].toString();
    }
    if ((data['discount_type']?.toString() ?? '').isNotEmpty) {
      _discountType = data['discount_type'].toString();
    }
    fillText(_custRefCtrl, data['customer_reference']);
    fillText(_poNumberCtrl, data['purchase_order_number']);
    fillText(_notesCtrl, data['customer_notes']);
    fillText(_termsCtrl, data['terms']);
    if (data['content'] != null) {
      _contentDoc = data['content'];
    }

    final dealId = intValue(data['deal_id']);
    if (dealId != null) {
      _deal = {
        'id': dealId,
        'value': dealId,
        'label': data['deal_name']?.toString() ?? tr('Deal #{0}', [dealId]),
      };
    }
    final projId = intValue(data['project_id']);
    if (projId != null) {
      _project = {
        'id': projId,
        'value': projId,
        'label':
            data['project_name']?.toString() ?? tr('Project #{0}', [projId]),
      };
    }
    final agentId = intValue(data['sale_agent_id']);
    if (agentId != null) {
      _saleAgent =
          _saleAgents.where((u) => intValue(u['id']) == agentId).firstOrNull ??
          {
            'id': agentId,
            'label': tr('User #{0}', [agentId]),
          };
    }
    if (data['line_items'] is List && (data['line_items'] as List).isNotEmpty) {
      _lineItems = _normalizeLineItems(_mapList(data['line_items']));
    }
    if (data['tags'] is List) {
      _tags = [
        for (final t in data['tags'] as List)
          if (t is Map && (t['name']?.toString().trim() ?? '').isNotEmpty)
            t['name'].toString().trim()
          else if (t != null && t.toString().trim().isNotEmpty)
            t.toString().trim(),
      ];
    }
  }

  void _applyDocumentRecord(Json doc) {
    _docType = doc['type']?.toString() ?? _docType;
    _docTypeLabel = doc['type_label']?.toString() ?? _docTypeLabel;
    _formattedNumberPreview = DocumentNumberFormatter.format(
      doc,
      fallbackLabel: _formattedNumberPreview,
    );
    _supportsSelectableItems = doc['supports_selectable_items'] == true;
    _nonMobileBlocksCount =
        (doc['non_mobile_blocks_count'] as num?)?.toInt() ?? 0;

    _applyPrefill(doc, lockParty: false);
    _expiryTouchedManually = true;
    _sendReminders = doc['send_reminders'] != false;
    _pdfTemplateId = intValue(doc['pdf_template_id']);

    final cfs = doc['custom_fields'];
    if (cfs is List) {
      for (final f in cfs) {
        if (f is Map && f['field_id'] != null) {
          _customFieldValues[f['field_id'].toString()] = f['value'];
        }
      }
    }
  }

  List<Json> _mapList(Object? raw) => [
    for (final item in (raw as List? ?? const []))
      if (item is Map) Json.from(item),
  ];

  List<Json> _normalizeLineItems(List<Json> raw) => [
    for (final item in raw)
      {
        'name': (item['name'] ?? item['description'] ?? 'Item').toString(),
        'description': (item['description'] ?? '').toString(),
        'quantity': double.tryParse(item['quantity']?.toString() ?? '') ?? 1.0,
        'unit_type': item['unit_type']?.toString(),
        'unit_price':
            double.tryParse(item['unit_price']?.toString() ?? '') ?? 0.0,
        'discount_type': item['discount_type']?.toString() == 'fixed'
            ? 'fixed'
            : 'percentage',
        'discount_value':
            double.tryParse(item['discount_value']?.toString() ?? '') ?? 0.0,
        'is_selected': item['is_selected'] != false,
        'taxes': [
          for (final (idx, tax)
              in ((item['taxes'] as List? ?? const []).whereType<Map>())
                  .indexed)
            normalizedTaxRow(tax, idx),
        ],
      },
  ];

  String _normalizePartyType(String raw) {
    final lower = raw.toLowerCase();
    if (lower.contains('contact')) return 'contact';
    if (lower.contains('lead')) return 'lead';
    return 'company';
  }

  String _computeExpiry(String issueYmd, String termsKey) {
    final parsed = DateTime.tryParse(issueYmd);
    if (parsed == null) return issueYmd;
    final term = _paymentTermsOptions
        .where((t) => t['key']?.toString() == termsKey)
        .firstOrNull;
    final days = intValue(term?['days']);
    if (days != null) {
      return DateFormat('yyyy-MM-dd').format(parsed.add(Duration(days: days)));
    }
    if (termsKey == 'due_end_month') {
      final end = DateTime(parsed.year, parsed.month + 1, 0);
      return DateFormat('yyyy-MM-dd').format(end);
    }
    if (termsKey == 'due_end_next_month') {
      final end = DateTime(parsed.year, parsed.month + 2, 0);
      return DateFormat('yyyy-MM-dd').format(end);
    }
    return DateFormat(
      'yyyy-MM-dd',
    ).format(parsed.add(const Duration(days: 30)));
  }

  void _markDirty() {
    _dirty = true;
    unawaited(_autosaveLocalDraft());
  }

  Future<void> _autosaveLocalDraft() async {
    try {
      await widget.session.cache?.put(_draftCacheKey, {
        'saved_at': DateTime.now().toIso8601String(),
        'payload': _buildSubmitPayload(),
        'billing_party': _billingParty,
        'deal': _deal,
        'project': _project,
        'sale_agent': _saleAgent,
      });
      if (mounted) setState(() => _lastSavedDraftAt = DateTime.now());
    } catch (_) {}
  }

  Future<void> _clearLocalDraft() async {
    try {
      await widget.session.cache?.put(_draftCacheKey, null);
    } catch (_) {}
  }

  Future<void> _tryOfferLocalDraftRestore() async {
    try {
      final raw = await widget.session.cache?.read(_draftCacheKey);
      if (raw is! Map || raw['payload'] is! Map || !mounted) return;
      final savedAt = raw['saved_at']?.toString();
      final when = savedAt != null
          ? formatRecordDate(savedAt, true, null)
          : 'earlier';
      final restore = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(tr('Resume saved draft?')),
          content: Text(
            tr('You have an unsaved {0} draft from {1}.', [
              _docTypeLabel,
              when,
            ]),
          ),
          actions: [
            TextButton(
              onPressed: () {
                unawaited(_clearLocalDraft());
                Navigator.of(ctx).pop(false);
              },
              child: Text(tr('Discard')),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(tr('Resume draft')),
            ),
          ],
        ),
      );
      if (restore == true && mounted) {
        final payload = Json.from(raw['payload'] as Map);
        setState(() {
          _applyPrefill({
            ...payload,
            if (raw['billing_party'] is Map)
              'billing_party': raw['billing_party'],
            if (raw['deal'] is Map) ...{
              'deal_id': (raw['deal'] as Map)['id'],
              'deal_name': (raw['deal'] as Map)['label'],
            },
            if (raw['project'] is Map) ...{
              'project_id': (raw['project'] as Map)['id'],
              'project_name': (raw['project'] as Map)['label'],
            },
          });
        });
      }
    } catch (_) {}
  }

  Future<bool> _confirmDiscard() async {
    if (!_dirty) return true;
    final leave = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Discard changes?')),
        content: Text(
          tr(
            'Your unsaved changes will be kept in local draft storage, or you can discard them.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(tr('Keep editing')),
          ),
          TextButton(
            onPressed: () {
              unawaited(_clearLocalDraft());
              Navigator.of(ctx).pop(true);
            },
            child: Text(
              tr('Discard draft'),
              style: TextStyle(color: Theme.of(ctx).colorScheme.error),
            ),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(tr('Save draft & exit')),
          ),
        ],
      ),
    );
    return leave == true;
  }

  void _showFloatingNotice(String message, {bool isError = false}) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger?.clearSnackBars();
    messenger?.showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 84),
        backgroundColor: isError ? Theme.of(context).colorScheme.error : null,
        content: Text(message),
      ),
    );
  }

  Future<void> _switchType(String nextType) async {
    if (_isEdit || nextType == _docType) return;
    setState(() {
      _docType = nextType;
      _loading = true;
    });
    try {
      final schema = await _client.fetchDocumentSchema(type: nextType);
      if (mounted) {
        setState(() {
          _applySchema(schema);
        });
      }
    } catch (e) {
      _showFloatingNotice(errorText(e), isError: true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String _partyResource(String partyType) => switch (partyType) {
    'contact' => 'contacts',
    'lead' => 'leads',
    _ => 'companies',
  };

  Future<void> _pickBillingParty() async {
    if (_billingPartyLocked) return;
    final resource = _partyResource(_billingPartyType);
    final label =
        _partyTypeOptions
            .where((t) => t['key'] == _billingPartyType)
            .firstOrNull?['label']
            ?.toString() ??
        pretty(_billingPartyType);

    final picked = await pickRecord(
      context,
      title: tr('Select {0}', [label]),
      resource: resource,
      selected: _billingParty,
      load: (q) => searchRecords(_api, resource, q),
    );
    if (picked == null || !mounted) return;
    if (picked.isEmpty) {
      setState(() {
        _billingParty = null;
        _fieldErrors.remove('billing_party_id');
      });
      _markDirty();
      return;
    }

    final option = toSelectedRecordOption(picked, resource: resource);
    setState(() {
      _billingParty = option;
      _fieldErrors.remove('billing_party_id');
    });
    _markDirty();
    await _resetBillToFromParty(silentIfMissing: true);
  }

  Future<void> _resetBillToFromParty({bool silentIfMissing = false}) async {
    final pid = intValue(_billingParty?['id']);
    if (pid == null) {
      if (!silentIfMissing) {
        _showFloatingNotice('Select a record first.', isError: true);
      }
      return;
    }
    try {
      final prefill = await _client.fetchDocumentPrefill(
        entityType: _billingPartyType,
        entityId: pid,
        type: _docType,
      );
      if (!mounted) return;
      setState(() {
        _billNameCtrl.text =
            prefill['billing_name']?.toString() ??
            _billingParty?['label']?.toString() ??
            '';
        _addr1Ctrl.text = prefill['billing_address_line_1']?.toString() ?? '';
        _addr2Ctrl.text = prefill['billing_address_line_2']?.toString() ?? '';
        _cityCtrl.text = prefill['billing_city']?.toString() ?? '';
        _stateCtrl.text = prefill['billing_state']?.toString() ?? '';
        _zipCtrl.text = prefill['billing_zip']?.toString() ?? '';
        _country = LabelResolver.countryCode(
          prefill['billing_country'],
          serverOptions: _countryOptions,
        );
        if ((prefill['currency']?.toString() ?? '').isNotEmpty) {
          _currency = prefill['currency'].toString().toUpperCase();
        }
        if ((prefill['payment_terms']?.toString() ?? '').isNotEmpty) {
          _paymentTerms = prefill['payment_terms'].toString();
          if (!_expiryTouchedManually) {
            _expiryDate = _computeExpiry(_documentDate, _paymentTerms);
          }
        }
      });
      _markDirty();
      if (!silentIfMissing) {
        _showFloatingNotice(
          'Address & defaults reset from $_billingPartyType.',
        );
      }
    } catch (e) {
      if (!silentIfMissing) _showFloatingNotice(errorText(e), isError: true);
    }
  }

  int _currencyPrecision() {
    final c = _currencyOptions
        .where(
          (e) => e['code']?.toString().toUpperCase() == _currency.toUpperCase(),
        )
        .firstOrNull;
    return intValue(c?['precision']) ?? 2;
  }

  InvoiceDocumentTotals _totals() => computeInvoiceDocumentTotals(
    _lineItems,
    taxType: _taxType,
    discountType: _discountType,
    precision: _currencyPrecision(),
    taxRounding: _taxRounding,
  );

  bool _validateCurrentStep(int stepIdx) {
    final errs = <String, String>{};
    if (stepIdx == 0) {
      if (intValue(_billingParty?['id']) == null) {
        errs['billing_party_id'] = 'Please select a customer record.';
      }
      if (_billNameCtrl.text.trim().isEmpty) {
        errs['billing_name'] = 'Bill to name is required.';
      }
    } else if (stepIdx == 1) {
      if (_documentDate.trim().isEmpty) {
        errs['document_date'] = 'Issue date is required.';
      }
      if (_expiryDate != null && _expiryDate!.isNotEmpty) {
        final d1 = DateTime.tryParse(_documentDate);
        final d2 = DateTime.tryParse(_expiryDate!);
        if (d1 != null && d2 != null && d2.isBefore(d1)) {
          errs['expiry_date'] = 'Valid until must be on or after issue date.';
        }
      }
    } else if (stepIdx == 2) {
      if (_requiresLineItems && _lineItems.isEmpty) {
        errs['line_items'] = 'Add at least one item to this $_docTypeLabel.';
      }
    }
    setState(() => _fieldErrors = errs);
    if (errs.isNotEmpty) {
      _showFloatingNotice(errs.values.first, isError: true);
      return false;
    }
    return true;
  }

  Json _buildSubmitPayload() {
    final customFields = <String, dynamic>{};
    for (final def in _customFieldDefs) {
      final fid = def['field_id']?.toString();
      if (fid != null && _customFieldValues.containsKey(fid)) {
        customFields[fid] = _customFieldValues[fid];
      }
    }

    return {
      if (!_isEdit) 'type': _docType,
      'billing_party_type': _billingPartyType,
      'billing_party_id': intValue(_billingParty?['id']),
      'billing_name': _billNameCtrl.text.trim(),
      'billing_address_line_1': _addr1Ctrl.text.trim(),
      'billing_address_line_2': _addr2Ctrl.text.trim(),
      'billing_city': _cityCtrl.text.trim(),
      'billing_state': _stateCtrl.text.trim(),
      'billing_zip': _zipCtrl.text.trim(),
      'billing_country': LabelResolver.countryCode(
        _country,
        serverOptions: _countryOptions,
      ),
      'document_date': _documentDate,
      'expiry_date': (_expiryDate ?? '').isEmpty ? null : _expiryDate,
      'payment_terms': _paymentTerms,
      'currency': _currency,
      'tax_type': _taxType,
      'discount_type': _discountType,
      'sale_agent_id': intValue(_saleAgent?['id']),
      'deal_id': intValue(_deal?['id']),
      'project_id': intValue(_project?['id']),
      'customer_reference': _custRefCtrl.text.trim(),
      'purchase_order_number': _poNumberCtrl.text.trim(),
      'send_reminders': _sendReminders,
      if (_pdfTemplateId != null) 'pdf_template_id': _pdfTemplateId,
      'customer_notes': _notesCtrl.text.trim(),
      'terms': _termsCtrl.text.trim(),
      if (_contentDoc is Map) 'content': _contentDoc,
      'tags': _tags,
      if (customFields.isNotEmpty) 'custom_fields': customFields,
      'line_items': [
        for (final item in _lineItems)
          {
            'name': item['name'],
            'description': item['description'] ?? '',
            'quantity': item['quantity'] ?? 1,
            'unit_type': item['unit_type'],
            'unit_price': item['unit_price'] ?? 0,
            'discount_type': item['discount_type'] ?? 'percentage',
            'discount_value': item['discount_value'] ?? 0,
            'is_selected': item['is_selected'] != false,
            'taxes': [
              for (final (idx, tax)
                  in ((item['taxes'] as List? ?? const []).whereType<Map>())
                      .indexed)
                {
                  'name': tax['name'],
                  'rate': tax['rate'],
                  'type': tax['type'] ?? 'percentage',
                  'order': idx,
                  'role': tax['role'] ?? 'charged',
                  'is_compound': tax['is_compound'] == true,
                },
            ],
          },
      ],
    };
  }

  int _stepForErrorKey(String key) {
    if (key.startsWith('billing_') || key == 'customer_id') return 0;
    if (const {
          'document_date',
          'expiry_date',
          'payment_terms',
          'currency',
          'sale_agent_id',
          'deal_id',
          'project_id',
          'customer_reference',
          'purchase_order_number',
        }.contains(key) ||
        key.startsWith('cf_')) {
      return 1;
    }
    if (key.startsWith('line_items') ||
        key == 'tax_type' ||
        key == 'discount_type') {
      return 2;
    }
    if (key == 'content' || key == 'customer_notes' || key == 'terms') {
      return 3;
    }
    return 4;
  }

  Future<void> _submit({required bool andSend}) async {
    if (_saving) return;
    for (var s = 0; s < 3; s++) {
      if (!_validateCurrentStep(s)) {
        setState(() => _step = s);
        return;
      }
    }

    if (widget.session.offline) {
      _showFloatingNotice(
        'Offline — connect to the internet to save this $_docTypeLabel.',
        isError: true,
      );
      return;
    }

    setState(() => _saving = true);
    try {
      final payload = _buildSubmitPayload();
      final res = _isEdit
          ? await _client.updateDocument(widget.documentId!, payload)
          : await _client.createDocument(
              payload,
              idempotencyKey: _submitIdempotencyKey,
            );
      var saved = res['data'] is Map
          ? Json.from(res['data'] as Map)
          : Json.from(res);

      // Verify server totals against calculator
      final serverTotal = double.tryParse(saved['total']?.toString() ?? '');
      final localTotal = _totals().total;
      if (serverTotal != null && (serverTotal - localTotal).abs() > 0.05) {
        _submitIdempotencyKey = _newUuidV4();
      }

      if (andSend && mounted) {
        final docId = intValue(saved['id']);
        if (docId != null) {
          final sent = await showSendDocumentSheet(
            context,
            widget.session,
            docId,
            formattedNumber: saved['formatted_number']?.toString(),
          );
          if (sent != null) saved = sent;
        }
      }

      await _clearLocalDraft();
      _dirty = false;
      if (mounted) {
        Navigator.of(context).pop(saved);
      }
    } on DioException catch (e) {
      final body = e.response?.data;
      if (e.response?.statusCode == 422 &&
          body is Map &&
          body['errors'] is Map) {
        final errs = <String, String>{};
        var targetStep = _step;
        var minStep = 99;
        (body['errors'] as Map).forEach((k, v) {
          final key = k.toString();
          final msg = v is List && v.isNotEmpty
              ? v.first.toString()
              : v.toString();
          errs[key] = msg;
          final mapped = _stepForErrorKey(key);
          if (mapped < minStep) minStep = mapped;
        });
        if (minStep < 99) targetStep = minStep;
        if (mounted) {
          setState(() {
            _fieldErrors = errs;
            _step = targetStep;
          });
          _showFloatingNotice(
            errs.values.firstOrNull ??
                body['message']?.toString() ??
                'Please fix highlighted fields.',
            isError: true,
          );
        }
      } else {
        _showFloatingNotice(errorText(e), isError: true);
      }
    } catch (e) {
      _showFloatingNotice(errorText(e), isError: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = _isEdit
        ? tr('Edit {0}', [_formattedNumberPreview])
        : tr('New {0}', [_docTypeLabel]);
    return PopScope<Json?>(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (await _confirmDiscard() && context.mounted) {
          Navigator.of(context).pop();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title),
              if (_lastSavedDraftAt != null)
                Text(
                  tr('Draft saved locally'),
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
            ],
          ),
          actions: [
            if (_dirty)
              IconButton(
                tooltip: tr('Save draft locally'),
                icon: const Icon(Icons.save_outlined),
                onPressed: () {
                  unawaited(_autosaveLocalDraft());
                  _showFloatingNotice('Draft saved locally.');
                },
              ),
          ],
        ),
        body: _loading
            ? const SkeletonList()
            : _loadError != null
            ? StatePanel(
                tr('Unable to open {0} wizard', [_docTypeLabel]),
                message: _loadError,
                action: _initialize,
              )
            : FormWizard(
                steps: _steps,
                index: _step,
                onBack: _step > 0 ? () => setState(() => _step--) : null,
                onNext: _step < _steps.length - 1
                    ? () {
                        if (_validateCurrentStep(_step)) {
                          setState(() => _step++);
                        }
                      }
                    : null,
                actions: _buildBottomBar(context),
                child: IndexedStack(
                  index: _step,
                  children: [
                    ExcludeFocus(
                      excluding: _step != 0,
                      child: _buildStep1Customer(context),
                    ),
                    ExcludeFocus(
                      excluding: _step != 1,
                      child: _buildStep2Details(context),
                    ),
                    ExcludeFocus(
                      excluding: _step != 2,
                      child: _buildStep3Items(context),
                    ),
                    ExcludeFocus(
                      excluding: _step != 3,
                      child: _buildStep4ContentTerms(context),
                    ),
                    ExcludeFocus(
                      excluding: _step != 4,
                      child: _buildStep5Review(context),
                    ),
                  ],
                ),
              ),
      ),
    );
  }

  Widget _buildBottomBar(BuildContext context) {
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    return Container(
      padding: EdgeInsets.fromLTRB(
        16,
        10,
        16,
        keyboardOpen ? 10 : 12 + MediaQuery.viewPaddingOf(context).bottom,
      ),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        border: Border(
          top: BorderSide(
            color: Theme.of(
              context,
            ).colorScheme.outlineVariant.withValues(alpha: .4),
          ),
        ),
      ),
      child: Row(
        spacing: 10,
        children: [
          if (_step == 0)
            OutlinedButton(
              onPressed: _saving
                  ? null
                  : () async {
                      if (await _confirmDiscard() && context.mounted) {
                        Navigator.of(context).pop();
                      }
                    },
              child: Text(tr('Cancel')),
            )
          else
            OutlinedButton(
              onPressed: _saving ? null : () => setState(() => _step--),
              child: Text(tr('Back')),
            ),
          if (_step < _steps.length - 1)
            Expanded(
              child: FilledButton(
                onPressed: _saving
                    ? null
                    : () {
                        if (_validateCurrentStep(_step)) {
                          setState(() => _step++);
                        }
                      },
                child: Text(tr('Next')),
              ),
            )
          else ...[
            Expanded(
              child: OutlinedButton(
                onPressed: _saving ? null : () => _submit(andSend: false),
                child: Text(_isEdit ? tr('Save') : tr('Save as draft')),
              ),
            ),
            Expanded(
              child: FilledButton.icon(
                onPressed: _saving ? null : () => _submit(andSend: true),
                icon: _saving
                    ? const SizedBox.square(
                        dimension: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.send_outlined, size: 18),
                label: Text(_isEdit ? tr('Save & Send') : tr('Save & send')),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildStep1Customer(BuildContext context) {
    final partyId = intValue(_billingParty?['id']);
    final partyLabel = _billingParty != null
        ? recordOptionTitle(
            _billingParty,
            resource: _partyResource(_billingPartyType),
          )
        : null;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (!_isEdit && _typeOptions.length > 1 && !_billingPartyLocked) ...[
          Text(
            tr('Document type'),
            style: Theme.of(context).textTheme.labelLarge,
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            children: [
              for (final t in _typeOptions)
                ChoiceChip(
                  label: Text(t['label']?.toString() ?? ''),
                  selected: t['key'] == _docType,
                  onSelected: (_) => _switchType(t['key'].toString()),
                ),
            ],
          ),
          const SizedBox(height: 16),
        ],
        Row(
          children: [
            Text(tr('Bill to'), style: Theme.of(context).textTheme.titleSmall),
            const Spacer(),
            if (_billingPartyLocked)
              Pill(tr('Linked record locked'), icon: Icons.lock_outline)
            else if (partyId != null)
              TextButton.icon(
                onPressed: () => unawaited(_resetBillToFromParty()),
                icon: const Icon(Icons.refresh, size: 16),
                label: Text(tr('Reset from record')),
              ),
          ],
        ),
        const SizedBox(height: 8),
        if (_partyTypeOptions.isNotEmpty) ...[
          Wrap(
            spacing: 8,
            children: [
              for (final pt in _partyTypeOptions)
                ChoiceChip(
                  label: Text(pt['label']?.toString() ?? ''),
                  selected: _billingPartyType == pt['key'],
                  onSelected: _billingPartyLocked
                      ? null
                      : (_) {
                          setState(() {
                            _billingPartyType = pt['key'].toString();
                            _billingParty = null;
                          });
                          _markDirty();
                        },
                ),
            ],
          ),
          const SizedBox(height: 8),
        ],
        if (_billingPartyType == 'lead') ...[
          Surface(
            padding: const EdgeInsets.all(10),
            child: Row(
              spacing: 8,
              children: [
                Icon(
                  Icons.info_outline,
                  size: 18,
                  color: Theme.of(context).colorScheme.primary,
                ),
                Expanded(
                  child: Text(
                    tr(
                      'Quotes for Leads cannot convert directly to an invoice until reassigned to a Company or Contact.',
                    ),
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
        ],
        InkWell(
          onTap: _billingPartyLocked ? null : _pickBillingParty,
          borderRadius: BorderRadius.circular(12),
          child: InputDecorator(
            decoration: InputDecoration(
              labelText: tr('Linked {0} *', [
                _partyTypeOptions
                        .where((e) => e['key'] == _billingPartyType)
                        .firstOrNull?['label'] ??
                    pretty(_billingPartyType),
              ]),
              errorText: _fieldErrors['billing_party_id'],
              suffixIcon: Icon(
                _billingPartyLocked ? Icons.lock_outline : Icons.search,
              ),
            ),
            child: Text(
              partyLabel?.isNotEmpty == true
                  ? partyLabel!
                  : tr('Tap to select a record'),
              style: TextStyle(
                color: partyLabel == null
                    ? Theme.of(context).colorScheme.onSurfaceVariant
                    : null,
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        TextFormField(
          controller: _billNameCtrl,
          onChanged: (_) => _markDirty(),
          decoration: InputDecoration(
            labelText: tr('Bill to name *'),
            errorText: _fieldErrors['billing_name'],
          ),
        ),
        const SizedBox(height: 12),
        TextFormField(
          controller: _addr1Ctrl,
          onChanged: (_) => _markDirty(),
          decoration: InputDecoration(labelText: tr('Address line 1')),
        ),
        const SizedBox(height: 12),
        TextFormField(
          controller: _addr2Ctrl,
          onChanged: (_) => _markDirty(),
          decoration: InputDecoration(labelText: tr('Address line 2')),
        ),
        const SizedBox(height: 12),
        Row(
          spacing: 10,
          children: [
            Expanded(
              child: TextFormField(
                controller: _cityCtrl,
                onChanged: (_) => _markDirty(),
                decoration: InputDecoration(labelText: tr('City')),
              ),
            ),
            Expanded(
              child: TextFormField(
                controller: _stateCtrl,
                onChanged: (_) => _markDirty(),
                decoration: InputDecoration(labelText: tr('State')),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          spacing: 10,
          children: [
            Expanded(
              child: TextFormField(
                controller: _zipCtrl,
                onChanged: (_) => _markDirty(),
                decoration: InputDecoration(labelText: tr('ZIP / Postal code')),
              ),
            ),
            Expanded(
              child: InkWell(
                onTap: () async {
                  final picked = await pickRecord(
                    context,
                    title: tr('Select country'),
                    selected: _country,
                    load: (q) => searchCountryOptions(
                      api: _api,
                      query: q,
                      preloaded: _countryOptions,
                      tryRemote: true,
                    ),
                  );
                  if (picked == null || !mounted) return;
                  setState(() {
                    _country = picked.isEmpty
                        ? ''
                        : LabelResolver.countryCode(
                            picked,
                            serverOptions: _countryOptions,
                          );
                  });
                  _markDirty();
                },
                borderRadius: BorderRadius.circular(12),
                child: InputDecorator(
                  decoration: InputDecoration(
                    labelText: tr('Country'),
                    suffixIcon: const Icon(Icons.search),
                  ),
                  child: Text(
                    _country.isEmpty
                        ? tr('Select')
                        : LabelResolver.country(
                            _country,
                            serverOptions: _countryOptions,
                          ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildStep2Details(BuildContext context) {
    final saleAgentLabel = _saleAgent != null
        ? recordOptionTitle(_saleAgent, resource: 'users')
        : null;
    final dealLabel = _deal != null
        ? recordOptionTitle(_deal, resource: 'deals')
        : null;
    final projectLabel = _project != null
        ? recordOptionTitle(_project, resource: 'projects')
        : null;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Surface(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Icon(
                Icons.tag,
                size: 18,
                color: Theme.of(context).colorScheme.primary,
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tr('{0} number', [_docTypeLabel]),
                    style: Theme.of(context).textTheme.labelSmall,
                  ),
                  Text(
                    _formattedNumberPreview,
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 15,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Row(
          spacing: 10,
          children: [
            Expanded(
              child: InkWell(
                onTap: () async {
                  final current =
                      DateTime.tryParse(_documentDate) ?? DateTime.now();
                  final picked = await showDatePicker(
                    context: context,
                    initialDate: current,
                    firstDate: DateTime(2000),
                    lastDate: DateTime(2100),
                  );
                  if (picked == null || !mounted) return;
                  final ymd = DateFormat('yyyy-MM-dd').format(picked);
                  setState(() {
                    _documentDate = ymd;
                    _fieldErrors.remove('document_date');
                    if (!_expiryTouchedManually) {
                      _expiryDate = _computeExpiry(ymd, _paymentTerms);
                    }
                  });
                  _markDirty();
                },
                borderRadius: BorderRadius.circular(12),
                child: InputDecorator(
                  decoration: InputDecoration(
                    labelText: tr('Issue date *'),
                    errorText: _fieldErrors['document_date'],
                    suffixIcon: const Icon(
                      Icons.calendar_today_outlined,
                      size: 18,
                    ),
                  ),
                  child: Text(formatRecordDate(_documentDate, false, null)),
                ),
              ),
            ),
            Expanded(
              child: InkWell(
                onTap: () async {
                  final base =
                      DateTime.tryParse(_expiryDate ?? _documentDate) ??
                      DateTime.now();
                  final picked = await showDatePicker(
                    context: context,
                    initialDate: base,
                    firstDate: DateTime(2000),
                    lastDate: DateTime(2100),
                  );
                  if (picked == null || !mounted) return;
                  setState(() {
                    _expiryTouchedManually = true;
                    _expiryDate = DateFormat('yyyy-MM-dd').format(picked);
                    _fieldErrors.remove('expiry_date');
                  });
                  _markDirty();
                },
                borderRadius: BorderRadius.circular(12),
                child: InputDecorator(
                  decoration: InputDecoration(
                    labelText: tr('Valid until'),
                    errorText: _fieldErrors['expiry_date'],
                    suffixIcon: const Icon(Icons.event_outlined, size: 18),
                  ),
                  child: Text(
                    (_expiryDate ?? '').isEmpty
                        ? tr('None')
                        : formatRecordDate(_expiryDate ?? '', false, null),
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          spacing: 10,
          children: [
            Expanded(
              child: DropdownButtonFormField<String>(
                initialValue:
                    _paymentTermsOptions.any((t) => t['key'] == _paymentTerms)
                    ? _paymentTerms
                    : null,
                decoration: InputDecoration(labelText: tr('Payment terms')),
                items: [
                  for (final t in _paymentTermsOptions)
                    DropdownMenuItem(
                      value: t['key'].toString(),
                      child: Text(
                        t['label']?.toString() ?? t['key'].toString(),
                      ),
                    ),
                ],
                onChanged: (v) {
                  if (v == null) return;
                  setState(() {
                    _paymentTerms = v;
                    if (!_expiryTouchedManually) {
                      _expiryDate = _computeExpiry(_documentDate, v);
                    }
                  });
                  _markDirty();
                },
              ),
            ),
            Expanded(
              child: InkWell(
                onTap: () async {
                  final picked = await pickRecord(
                    context,
                    title: tr('Select currency'),
                    allowClear: false,
                    accountCurrency: widget.session.bootstrap['currency']
                        ?.toString(),
                    currencyOptions: [
                      for (final c in _currencyOptions)
                        {
                          'value': c['code'],
                          'id': c['code'],
                          'label': '${c['code']} · ${c['name']}',
                        },
                    ],
                    selected: _currency,
                    load: (q) async {
                      final lower = q.trim().toLowerCase();
                      return [
                        for (final c in _currencyOptions)
                          if (lower.isEmpty ||
                              c['code'].toString().toLowerCase().contains(
                                lower,
                              ) ||
                              c['name'].toString().toLowerCase().contains(
                                lower,
                              ))
                            {
                              'value': c['code'],
                              'id': c['code'],
                              'label': '${c['code']} — ${c['name']}',
                            },
                      ];
                    },
                  );
                  if (picked == null || !mounted) return;
                  final code = optionValue(picked)?.toString();
                  if (code != null && code.isNotEmpty) {
                    setState(() => _currency = code.toUpperCase());
                    _markDirty();
                  }
                },
                borderRadius: BorderRadius.circular(12),
                child: InputDecorator(
                  decoration: InputDecoration(
                    labelText: tr('Currency'),
                    suffixIcon: const Icon(Icons.search),
                  ),
                  child: Text(_currency),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          spacing: 10,
          children: [
            Expanded(
              child: TextFormField(
                controller: _custRefCtrl,
                onChanged: (_) => _markDirty(),
                decoration: InputDecoration(labelText: tr('Reference')),
              ),
            ),
            Expanded(
              child: TextFormField(
                controller: _poNumberCtrl,
                onChanged: (_) => _markDirty(),
                decoration: InputDecoration(labelText: tr('PO number')),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        InkWell(
          onTap: () async {
            final picked = await pickRecord(
              context,
              title: tr('Select sale agent'),
              resource: 'users',
              selected: _saleAgent,
              load: (q) async {
                final lower = q.trim().toLowerCase();
                return [
                  for (final u in _saleAgents)
                    if (lower.isEmpty ||
                        u['name'].toString().toLowerCase().contains(lower) ||
                        u['email'].toString().toLowerCase().contains(lower))
                      u,
                ];
              },
            );
            if (picked == null || !mounted) return;
            setState(() {
              _saleAgent = picked.isEmpty
                  ? null
                  : toSelectedRecordOption(picked, resource: 'users');
            });
            _markDirty();
          },
          borderRadius: BorderRadius.circular(12),
          child: InputDecorator(
            decoration: InputDecoration(
              labelText: tr('Sale agent'),
              suffixIcon: const Icon(Icons.search),
            ),
            child: Text(saleAgentLabel ?? tr('Select sale agent')),
          ),
        ),
        if (_dealsEnabled) ...[
          const SizedBox(height: 12),
          InkWell(
            onTap: () async {
              final picked = await pickRecord(
                context,
                title: tr('Link deal'),
                resource: 'deals',
                selected: _deal,
                load: (q) => searchRecords(_api, 'deals', q),
              );
              if (picked == null || !mounted) return;
              setState(() {
                _deal = picked.isEmpty
                    ? null
                    : toSelectedRecordOption(picked, resource: 'deals');
              });
              _markDirty();
            },
            borderRadius: BorderRadius.circular(12),
            child: InputDecorator(
              decoration: InputDecoration(
                labelText: tr('Deal (optional)'),
                suffixIcon: const Icon(Icons.search),
              ),
              child: Text(dealLabel ?? tr('Select deal')),
            ),
          ),
        ],
        if (_projectsEnabled) ...[
          const SizedBox(height: 12),
          InkWell(
            onTap: () async {
              final picked = await pickRecord(
                context,
                title: tr('Link project'),
                resource: 'projects',
                selected: _project,
                load: (q) => searchRecords(_api, 'projects', q),
              );
              if (picked == null || !mounted) return;
              setState(() {
                _project = picked.isEmpty
                    ? null
                    : toSelectedRecordOption(picked, resource: 'projects');
              });
              _markDirty();
            },
            borderRadius: BorderRadius.circular(12),
            child: InputDecorator(
              decoration: InputDecoration(
                labelText: tr('Project (optional)'),
                suffixIcon: const Icon(Icons.search),
              ),
              child: Text(projectLabel ?? tr('Select project')),
            ),
          ),
        ],
        if (_pdfTemplates.isNotEmpty) ...[
          const SizedBox(height: 12),
          DropdownButtonFormField<int?>(
            initialValue:
                _pdfTemplates.any((t) => intValue(t['id']) == _pdfTemplateId)
                ? _pdfTemplateId
                : null,
            decoration: InputDecoration(labelText: tr('PDF template')),
            items: [
              DropdownMenuItem<int?>(
                value: null,
                child: Text(tr('Default template')),
              ),
              for (final tpl in _pdfTemplates)
                DropdownMenuItem<int?>(
                  value: intValue(tpl['id']),
                  child: Text(tpl['name']?.toString() ?? tr('Template')),
                ),
            ],
            onChanged: (v) {
              setState(() => _pdfTemplateId = v);
              _markDirty();
            },
          ),
        ],
        const SizedBox(height: 8),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(tr('Send automated reminders')),
          value: _sendReminders,
          onChanged: (v) {
            setState(() => _sendReminders = v);
            _markDirty();
          },
        ),
        const SizedBox(height: 8),
        _buildTagsField(context),
        if (_customFieldDefs.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(
            tr('Custom fields'),
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 8),
          for (final cf in _customFieldDefs) ...[
            TextFormField(
              initialValue:
                  _customFieldValues[cf['field_id']?.toString()]?.toString() ??
                  '',
              onChanged: (v) {
                final fid = cf['field_id']?.toString();
                if (fid != null) _customFieldValues[fid] = v;
                _markDirty();
              },
              decoration: InputDecoration(
                labelText:
                    '${cf['label']}${cf['is_required'] == true ? ' *' : ''}',
                helperText: cf['help_text']?.toString(),
              ),
            ),
            const SizedBox(height: 10),
          ],
        ],
      ],
    );
  }

  Future<void> _openTagsPicker() async {
    final customCtrl = TextEditingController();
    final selected = List<String>.from(_tags);
    final saved = await showAppSheet<List<String>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final allNames = <String>{
            for (final t in _availableTags)
              if ((t['name']?.toString().trim() ?? '').isNotEmpty)
                t['name'].toString().trim(),
            ...selected,
          }.toList();
          allNames.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));

          void addTag(String raw) {
            final clean = raw.trim();
            if (clean.isEmpty) return;
            if (!selected.any((s) => s.toLowerCase() == clean.toLowerCase())) {
              setModalState(() => selected.add(clean));
            }
            customCtrl.clear();
          }

          return AppSheetFrame(
            title: tr('Tags'),
            subtitle: tr('Select or add tags for this {0}', [_docTypeLabel]),
            icon: Icons.label_outline,
            footer: Row(
              spacing: 10,
              children: [
                OutlinedButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: Text(tr('Cancel')),
                ),
                Expanded(
                  child: FilledButton(
                    onPressed: () => Navigator.of(ctx).pop(selected),
                    child: Text(tr('Done')),
                  ),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: [
                Row(
                  spacing: 8,
                  children: [
                    Expanded(
                      child: TextField(
                        controller: customCtrl,
                        decoration: InputDecoration(
                          labelText: tr('Add tag'),
                          hintText: tr('e.g. Priority, Q4'),
                        ),
                        onSubmitted: addTag,
                      ),
                    ),
                    FilledButton.tonal(
                      onPressed: () => addTag(customCtrl.text),
                      child: Text(tr('Add')),
                    ),
                  ],
                ),
                if (allNames.isEmpty)
                  Text(
                    tr('No existing tags yet. Add one above.'),
                    style: Theme.of(ctx).textTheme.bodySmall,
                  )
                else
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      for (final name in allNames)
                        FilterChip(
                          label: Text(name),
                          selected: selected.any(
                            (s) => s.toLowerCase() == name.toLowerCase(),
                          ),
                          onSelected: (checked) {
                            setModalState(() {
                              selected.removeWhere(
                                (s) => s.toLowerCase() == name.toLowerCase(),
                              );
                              if (checked) selected.add(name);
                            });
                          },
                        ),
                    ],
                  ),
              ],
            ),
          );
        },
      ),
    );
    customCtrl.dispose();
    if (saved == null || !mounted) return;
    setState(() => _tags = saved);
    _markDirty();
  }

  Widget _buildTagsField(BuildContext context) => InkWell(
    onTap: _openTagsPicker,
    borderRadius: BorderRadius.circular(12),
    child: InputDecorator(
      decoration: InputDecoration(
        labelText: tr('Tags'),
        suffixIcon: const Icon(Icons.label_outline),
      ),
      child: _tags.isEmpty
          ? Text(
              tr('Select or add tags'),
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            )
          : Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [for (final tag in _tags) Pill(tag)],
            ),
    ),
  );

  Widget _buildStep3Items(BuildContext context) {
    final totals = _totals();

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Row(
          spacing: 10,
          children: [
            Expanded(
              child: DropdownButtonFormField<String>(
                initialValue: _taxTypeOptions.any((t) => t['value'] == _taxType)
                    ? _taxType
                    : null,
                decoration: InputDecoration(labelText: tr('Tax mode')),
                items: [
                  for (final t in _taxTypeOptions)
                    DropdownMenuItem(
                      value: t['value'].toString(),
                      child: Text(
                        t['label']?.toString() ?? t['value'].toString(),
                      ),
                    ),
                ],
                onChanged: (v) {
                  if (v == null) return;
                  setState(() => _taxType = v);
                  _markDirty();
                },
              ),
            ),
            Expanded(
              child: DropdownButtonFormField<String>(
                initialValue:
                    _discountTypeOptions.any((d) => d['value'] == _discountType)
                    ? _discountType
                    : null,
                decoration: InputDecoration(labelText: tr('Discount mode')),
                items: [
                  for (final d in _discountTypeOptions)
                    DropdownMenuItem(
                      value: d['value'].toString(),
                      child: Text(
                        d['label']?.toString() ?? d['value'].toString(),
                      ),
                    ),
                ],
                onChanged: (v) {
                  if (v == null) return;
                  setState(() => _discountType = v);
                  _markDirty();
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.tonalIcon(
              onPressed: () => _openItemEditor(null),
              icon: const Icon(Icons.add, size: 18),
              label: Text(tr('Add item')),
            ),
            if (_api.session.moduleVisibility.isVisible(
              'billing_items',
              ModuleSection.any,
            ))
              OutlinedButton.icon(
                onPressed: _pickCatalogItem,
                icon: const Icon(Icons.inventory_2_outlined, size: 18),
                label: Text(tr('Pick from catalog')),
              ),
          ],
        ),
        const SizedBox(height: 12),
        if (_fieldErrors['line_items'] != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              _fieldErrors['line_items']!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        if (_lineItems.isEmpty)
          Surface(
            padding: const EdgeInsets.all(20),
            child: Center(
              child: Text(
                tr('No items added yet. Tap Add item or Pick from catalog.'),
              ),
            ),
          )
        else
          for (final (idx, item) in _lineItems.indexed)
            Dismissible(
              key: ValueKey('quote_item_${idx}_${item['name']}'),
              direction: DismissDirection.endToStart,
              background: Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.symmetric(horizontal: 16),
                alignment: Alignment.centerRight,
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.errorContainer,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(
                  Icons.delete_outline,
                  color: Theme.of(context).colorScheme.error,
                ),
              ),
              onDismissed: (_) {
                setState(() => _lineItems.removeAt(idx));
                _markDirty();
              },
              child: Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Surface(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 6,
                    children: [
                      Row(
                        children: [
                          if (_supportsSelectableItems)
                            Checkbox(
                              value: item['is_selected'] != false,
                              onChanged: (v) {
                                setState(() {
                                  _lineItems[idx] = {
                                    ...item,
                                    'is_selected': v == true,
                                  };
                                });
                                _markDirty();
                              },
                            ),
                          Expanded(
                            child: Text(
                              item['name']?.toString() ?? tr('Item'),
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          Text(
                            MoneyFormatter.format(
                              calculateInvoiceLine(
                                item,
                                _taxType,
                                _discountType,
                                _currencyPrecision(),
                              ).total,
                              currency: _currency,
                            ),
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                          IconButton(
                            tooltip: tr('Edit item'),
                            icon: const Icon(Icons.edit_outlined, size: 18),
                            onPressed: () => _openItemEditor(idx),
                          ),
                        ],
                      ),
                      if ((item['description']?.toString() ?? '').isNotEmpty)
                        Text(
                          item['description'].toString(),
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      Text(
                        tr('Qty {0}{1} × {2}{3}', [
                          item['quantity'],
                          item['unit_type'] != null
                              ? ' ${item['unit_type']}'
                              : '',
                          MoneyFormatter.format(
                            item['unit_price'],
                            currency: _currency,
                          ),
                          (double.tryParse(
                                        item['discount_value']?.toString() ??
                                            '',
                                      ) ??
                                      0) >
                                  0
                              ? ' · Disc ${item['discount_value']}${item['discount_type'] == 'fixed' ? ' $_currency' : '%'}'
                              : '',
                        ]),
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                      if (item['taxes'] is List &&
                          (item['taxes'] as List).isNotEmpty)
                        Wrap(
                          spacing: 6,
                          children: [
                            for (final t
                                in (item['taxes'] as List).whereType<Map>())
                              Pill(formatTaxLabel(t)),
                          ],
                        ),
                    ],
                  ),
                ),
              ),
            ),
        const SizedBox(height: 12),
        _TotalsSummaryCard(currency: _currency, totals: totals),
      ],
    );
  }

  Future<void> _openItemEditor(int? index) async {
    final existing = index == null ? null : _lineItems[index];
    final edited = await showAppSheet<Json>(
      context: context,
      builder: (ctx) => _LineItemEditorSheet(
        currency: _currency,
        availableTaxes: _availableTaxes,
        taxGroups: _taxGroups,
        initial: existing,
      ),
    );
    if (edited == null || !mounted) return;
    setState(() {
      if (index == null) {
        _lineItems.add(edited);
      } else {
        _lineItems[index] = edited;
      }
      _fieldErrors.remove('line_items');
    });
    _markDirty();
  }

  Future<void> _pickCatalogItem() async {
    final picked = await pickRecord(
      context,
      title: tr('Pick from catalog'),
      resource: 'billing_items',
      load: (q) async {
        final billingRows = await searchRecords(_api, 'billing_items', q);
        return billingRows.map((row) {
          final price = row['rate'] ?? row['unit_price'] ?? row['price'] ?? 0;
          return {
            ...row,
            'subtitle': MoneyFormatter.format(price, currency: _currency),
          };
        }).toList();
      },
    );
    if (picked == null || picked.isEmpty || !mounted) return;
    final price =
        double.tryParse(
          (picked['rate'] ?? picked['unit_price'] ?? picked['price'] ?? 0)
              .toString(),
        ) ??
        0.0;
    final item = <String, dynamic>{
      'name':
          picked['name']?.toString() ??
          picked['description']?.toString() ??
          recordOptionTitle(picked),
      'description': picked['description']?.toString() ?? '',
      'quantity': 1.0,
      'unit_type':
          picked['unit_type']?.toString() ?? picked['unit']?.toString(),
      'unit_price': price,
      'discount_type': 'percentage',
      'discount_value': 0.0,
      'is_selected': true,
      'taxes': [
        for (final (idx, t)
            in ((picked['taxes'] as List? ?? const []).whereType<Map>())
                .indexed)
          normalizedTaxRow(t, idx),
      ],
    };
    setState(() {
      _lineItems.add(item);
      _fieldErrors.remove('line_items');
    });
    _markDirty();
  }

  Widget _buildStep4ContentTerms(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (_nonMobileBlocksCount > 0) ...[
          Surface(
            padding: const EdgeInsets.all(12),
            child: Row(
              spacing: 8,
              children: [
                Icon(
                  Icons.layers_outlined,
                  size: 18,
                  color: Theme.of(context).colorScheme.primary,
                ),
                Expanded(
                  child: Text(
                    tr(
                      'Preserving {0} web content block(s) (tables/images/signatures) when saving.',
                      [_nonMobileBlocksCount],
                    ),
                    style: const TextStyle(fontSize: 12.5),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
        Row(
          children: [
            Text(
              tr('Proposal / Scope content'),
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const Spacer(),
            if (_contentTemplates.isNotEmpty)
              TextButton.icon(
                onPressed: _insertContentTemplate,
                icon: const Icon(Icons.auto_awesome_mosaic_outlined, size: 16),
                label: Text(tr('Insert template')),
              ),
          ],
        ),
        const SizedBox(height: 6),
        RichTextField(
          value: _contentDoc,
          decoration: InputDecoration(
            labelText: tr('Content'),
            hintText: tr('Add executive summary, scope, or deliverables…'),
          ),
          onChanged: (doc) {
            _contentDoc = doc;
            _markDirty();
          },
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Text(
              tr('Notes & Terms'),
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const Spacer(),
            if (_savedTerms.isNotEmpty)
              TextButton.icon(
                onPressed: _insertSavedTerm,
                icon: const Icon(Icons.playlist_add_outlined, size: 16),
                label: Text(tr('Insert saved terms')),
              ),
          ],
        ),
        const SizedBox(height: 6),
        TextFormField(
          controller: _notesCtrl,
          maxLines: 3,
          onChanged: (_) => _markDirty(),
          decoration: InputDecoration(labelText: tr('Customer notes')),
        ),
        const SizedBox(height: 12),
        TextFormField(
          controller: _termsCtrl,
          maxLines: 4,
          onChanged: (_) => _markDirty(),
          decoration: InputDecoration(labelText: tr('Terms & conditions')),
        ),
      ],
    );
  }

  Future<void> _insertContentTemplate() async {
    final chosen = await showAppSheet<Json>(
      context: context,
      builder: (ctx) => AppSheetFrame(
        title: tr('Insert content template'),
        icon: Icons.auto_awesome_mosaic_outlined,
        footer: OutlinedButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: Text(tr('Cancel')),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final tpl in _contentTemplates)
              ListTile(
                title: Text(tpl['title']?.toString() ?? tr('Template')),
                subtitle: tpl['description'] != null
                    ? Text(tpl['description'].toString())
                    : null,
                trailing: const Icon(Icons.add),
                onTap: () => Navigator.of(ctx).pop(tpl),
              ),
          ],
        ),
      ),
    );
    if (chosen == null || !mounted) return;
    setState(() => _contentDoc = chosen['content']);
    _markDirty();
  }

  Future<void> _insertSavedTerm() async {
    final chosen = await showAppSheet<Json>(
      context: context,
      builder: (ctx) => AppSheetFrame(
        title: tr('Insert saved terms'),
        icon: Icons.playlist_add_outlined,
        footer: OutlinedButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: Text(tr('Cancel')),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final item in _savedTerms)
              ListTile(
                title: Text(item['title']?.toString() ?? tr('Saved term')),
                subtitle: Text(
                  item['body']?.toString() ?? '',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                onTap: () => Navigator.of(ctx).pop(item),
              ),
          ],
        ),
      ),
    );
    if (chosen == null || !mounted) return;
    final body = chosen['body']?.toString() ?? '';
    final target = chosen['target']?.toString();
    setState(() {
      if (target == 'customer_notes') {
        _notesCtrl.text = _notesCtrl.text.trim().isEmpty
            ? body
            : '${_notesCtrl.text.trim()}\n\n$body';
      } else {
        _termsCtrl.text = _termsCtrl.text.trim().isEmpty
            ? body
            : '${_termsCtrl.text.trim()}\n\n$body';
      }
    });
    _markDirty();
  }

  Widget _buildStep5Review(BuildContext context) {
    final totals = _totals();
    final contentText = RichTextDocument.toPlainText(_contentDoc);

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (widget.session.offline) ...[
          Surface(
            padding: const EdgeInsets.all(12),
            child: Row(
              spacing: 8,
              children: [
                Icon(
                  Icons.wifi_off_outlined,
                  color: Theme.of(context).colorScheme.error,
                ),
                Expanded(
                  child: Text(
                    tr(
                      'You are offline. Reconnect to save or send this {0}; your draft stays saved locally.',
                      [_docTypeLabel],
                    ),
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
        _ReviewSectionCard(
          title: tr('Customer & Address'),
          onEdit: () => setState(() => _step = 0),
          lines: [
            if (_billingParty != null)
              '${LabelResolver.humanizeKey(_billingPartyType)} · ${recordOptionTitle(_billingParty, resource: _billingPartyType == 'contact' ? 'contacts' : 'companies')}',
            if (_billNameCtrl.text.trim().isNotEmpty)
              'Bill to: ${_billNameCtrl.text.trim()}',
            if (_addr1Ctrl.text.trim().isNotEmpty) _addr1Ctrl.text.trim(),
            [
              _cityCtrl.text.trim(),
              _stateCtrl.text.trim(),
              _zipCtrl.text.trim(),
              LabelResolver.country(_country, serverOptions: _countryOptions),
            ].where((s) => s.isNotEmpty).join(', '),
          ].where((s) => s.isNotEmpty).toList(),
        ),
        const SizedBox(height: 10),
        _ReviewSectionCard(
          title: tr('Details'),
          onEdit: () => setState(() => _step = 1),
          lines: [
            'Number: $_formattedNumberPreview',
            'Issue date: ${formatRecordDate(_documentDate, false, null)}',
            if ((_expiryDate ?? '').isNotEmpty)
              'Valid until: ${formatRecordDate(_expiryDate ?? '', false, null)}',
            'Payment terms: ${LabelResolver.paymentTerm(_paymentTerms, serverOptions: _paymentTermsOptions)}',
            'Tax mode: ${LabelResolver.taxMode(_taxType, serverOptions: _taxTypeOptions)}',
            'Discount mode: ${LabelResolver.discountMode(_discountType, serverOptions: _discountTypeOptions)}',
            'Currency: $_currency',
            if (_deal != null)
              'Deal: ${recordOptionTitle(_deal, resource: 'deals')}',
            if (_project != null)
              'Project: ${recordOptionTitle(_project, resource: 'projects')}',
            if (_tags.isNotEmpty) 'Tags: ${_tags.join(', ')}',
          ],
        ),
        const SizedBox(height: 10),
        _ReviewSectionCard(
          title: tr('Items ({0})', [_lineItems.length]),
          onEdit: () => setState(() => _step = 2),
          lines: [
            for (final i in _lineItems)
              '${i['name']} · Qty ${i['quantity']} × ${MoneyFormatter.format(i['unit_price'], currency: _currency)}',
          ],
        ),
        const SizedBox(height: 10),
        _TotalsSummaryCard(currency: _currency, totals: totals),
        const SizedBox(height: 10),
        _ReviewSectionCard(
          title: tr('Content & Terms'),
          onEdit: () => setState(() => _step = 3),
          lines: [
            if (contentText.isNotEmpty) 'Content: $contentText',
            if (_notesCtrl.text.trim().isNotEmpty)
              'Notes: ${_notesCtrl.text.trim()}',
            if (_termsCtrl.text.trim().isNotEmpty)
              'Terms: ${_termsCtrl.text.trim()}',
          ],
        ),
      ],
    );
  }
}

class _TotalsSummaryCard extends StatelessWidget {
  const _TotalsSummaryCard({required this.currency, required this.totals});

  final String currency;
  final InvoiceDocumentTotals totals;

  @override
  Widget build(BuildContext context) {
    Widget row(String label, double val, {bool bold = false}) => Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: bold
                ? const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)
                : null,
          ),
        ),
        Text(
          MoneyFormatter.format(val, currency: currency),
          style: bold
              ? const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)
              : const TextStyle(fontWeight: FontWeight.w600),
        ),
      ],
    );

    return Surface(
      padding: const EdgeInsets.all(14),
      child: Column(
        spacing: 6,
        children: [
          row('Subtotal', totals.subtotal),
          if (totals.discountTotal > 0) row('Discount', -totals.discountTotal),
          for (final tax in totals.taxBreakdown)
            row(
              LabelResolver.taxLabel({
                'name': tax.name,
                'rate': tax.rate,
                'type': tax.type,
              }, currency: currency),
              tax.amount,
            ),
          if (totals.taxBreakdown.isEmpty && totals.taxTotal > 0)
            row('Tax total', totals.taxTotal),
          const Divider(height: 10),
          row('Total', totals.total, bold: true),
        ],
      ),
    );
  }
}

class _ReviewSectionCard extends StatelessWidget {
  const _ReviewSectionCard({
    required this.title,
    required this.onEdit,
    required this.lines,
  });

  final String title;
  final VoidCallback onEdit;
  final List<String> lines;

  @override
  Widget build(BuildContext context) {
    return Surface(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 4,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
              TextButton(onPressed: onEdit, child: Text(tr('Edit'))),
            ],
          ),
          if (lines.isEmpty)
            Text(
              tr('None'),
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            )
          else
            for (final l in lines)
              Text(l, maxLines: 3, overflow: TextOverflow.ellipsis),
        ],
      ),
    );
  }
}

class _LineItemEditorSheet extends StatefulWidget {
  const _LineItemEditorSheet({
    required this.currency,
    required this.availableTaxes,
    required this.taxGroups,
    this.initial,
  });

  final String currency;
  final List<Json> availableTaxes;
  final List<Json> taxGroups;
  final Json? initial;

  @override
  State<_LineItemEditorSheet> createState() => _LineItemEditorSheetState();
}

class _LineItemEditorSheetState extends State<_LineItemEditorSheet> {
  late final _nameCtrl = TextEditingController(
    text: widget.initial?['name']?.toString() ?? '',
  );
  late final _descCtrl = TextEditingController(
    text: widget.initial?['description']?.toString() ?? '',
  );
  late final _qtyCtrl = TextEditingController(
    text: (widget.initial?['quantity'] ?? 1).toString(),
  );
  late final _unitCtrl = TextEditingController(
    text: widget.initial?['unit_type']?.toString() ?? '',
  );
  late final _priceCtrl = TextEditingController(
    text: (widget.initial?['unit_price'] ?? 0).toString(),
  );
  late final _discCtrl = TextEditingController(
    text: (widget.initial?['discount_value'] ?? 0).toString(),
  );
  late String _discType =
      widget.initial?['discount_type']?.toString() == 'fixed'
      ? 'fixed'
      : 'percentage';
  late final List<Json> _taxes = [
    for (final t
        in (widget.initial?['taxes'] as List? ?? const []).whereType<Map>())
      Json.from(t),
  ];

  @override
  void dispose() {
    _nameCtrl.dispose();
    _descCtrl.dispose();
    _qtyCtrl.dispose();
    _unitCtrl.dispose();
    _priceCtrl.dispose();
    _discCtrl.dispose();
    super.dispose();
  }

  bool _hasTax(Map t) => _taxes.any(
    (e) =>
        e['name']?.toString() == t['name']?.toString() &&
        (double.tryParse(e['rate']?.toString() ?? '') ?? 0) ==
            (double.tryParse(t['rate']?.toString() ?? '') ?? 0),
  );

  void _toggleTax(Map t) {
    setState(() {
      if (_hasTax(t)) {
        _taxes.removeWhere(
          (e) =>
              e['name']?.toString() == t['name']?.toString() &&
              (double.tryParse(e['rate']?.toString() ?? '') ?? 0) ==
                  (double.tryParse(t['rate']?.toString() ?? '') ?? 0),
        );
      } else {
        _taxes.add(normalizedTaxRow(t, _taxes.length));
      }
    });
  }

  void _applyTaxGroup(Json group) {
    setState(() {
      for (final t in (group['taxes'] as List? ?? const []).whereType<Map>()) {
        if (!_hasTax(t)) _taxes.add(normalizedTaxRow(t, _taxes.length));
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return AppSheetFrame(
      title: widget.initial == null ? tr('Add item') : tr('Edit item'),
      icon: Icons.shopping_bag_outlined,
      footer: Row(
        spacing: 10,
        children: [
          Expanded(
            child: OutlinedButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(tr('Cancel')),
            ),
          ),
          Expanded(
            child: FilledButton(
              onPressed: () {
                if (_nameCtrl.text.trim().isEmpty) return;
                Navigator.of(context).pop({
                  'name': _nameCtrl.text.trim(),
                  'description': _descCtrl.text.trim(),
                  'quantity': double.tryParse(_qtyCtrl.text.trim()) ?? 1.0,
                  'unit_type': _unitCtrl.text.trim().isEmpty
                      ? null
                      : _unitCtrl.text.trim(),
                  'unit_price': double.tryParse(_priceCtrl.text.trim()) ?? 0.0,
                  'discount_type': _discType,
                  'discount_value':
                      double.tryParse(_discCtrl.text.trim()) ?? 0.0,
                  'is_selected': widget.initial?['is_selected'] != false,
                  'taxes': _taxes,
                });
              },
              child: Text(tr('Done')),
            ),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          TextFormField(
            controller: _nameCtrl,
            decoration: InputDecoration(labelText: tr('Item name *')),
          ),
          TextFormField(
            controller: _descCtrl,
            maxLines: 2,
            decoration: InputDecoration(labelText: tr('Description')),
          ),
          Row(
            spacing: 10,
            children: [
              Expanded(
                child: TextFormField(
                  controller: _qtyCtrl,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                  ],
                  decoration: InputDecoration(labelText: tr('Quantity *')),
                ),
              ),
              Expanded(
                child: TextFormField(
                  controller: _unitCtrl,
                  decoration: InputDecoration(labelText: tr('Unit')),
                ),
              ),
            ],
          ),
          Row(
            spacing: 10,
            children: [
              Expanded(
                child: TextFormField(
                  controller: _priceCtrl,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    labelText: tr('Unit price ({0}) *', [widget.currency]),
                  ),
                ),
              ),
              Expanded(
                child: DropdownButtonFormField<String>(
                  initialValue: _discType,
                  decoration: InputDecoration(labelText: tr('Discount type')),
                  items: [
                    const DropdownMenuItem(
                      value: 'percentage',
                      child: const Text('%'),
                    ),
                    DropdownMenuItem(value: 'fixed', child: Text(tr('Fixed'))),
                  ],
                  onChanged: (v) =>
                      setState(() => _discType = v ?? 'percentage'),
                ),
              ),
            ],
          ),
          TextFormField(
            controller: _discCtrl,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: tr('Discount {0}', [
                _discType == 'fixed' ? widget.currency : '%',
              ]),
            ),
          ),
          if (widget.taxGroups.isNotEmpty) ...[
            Text(
              tr('Tax groups'),
              style: Theme.of(context).textTheme.labelMedium,
            ),
            Wrap(
              spacing: 6,
              children: [
                for (final g in widget.taxGroups)
                  ActionChip(
                    label: Text(g['name']?.toString() ?? tr('Group')),
                    onPressed: () => _applyTaxGroup(g),
                  ),
              ],
            ),
          ],
          if (widget.availableTaxes.isNotEmpty) ...[
            Text(tr('Taxes'), style: Theme.of(context).textTheme.labelMedium),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final t in widget.availableTaxes)
                  FilterChip(
                    label: Text(formatTaxLabel(t)),
                    selected: _hasTax(t),
                    onSelected: (_) => _toggleTax(t),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// Shared Send Document modal matching web `SendDocumentForm`: selectable recipients,
/// attach PDF switch, locale picker, optional subject/message, and UUID idempotency.
Future<Json?> showSendDocumentSheet(
  BuildContext context,
  Session session,
  int documentId, {
  String? formattedNumber,
}) async {
  return showAppSheet<Json>(
    context: context,
    builder: (ctx) => _SendDocumentSheet(
      session: session,
      documentId: documentId,
      formattedNumber: formattedNumber,
    ),
  );
}

class _SendDocumentSheet extends StatefulWidget {
  const _SendDocumentSheet({
    required this.session,
    required this.documentId,
    this.formattedNumber,
  });

  final Session session;
  final int documentId;
  final String? formattedNumber;

  @override
  State<_SendDocumentSheet> createState() => _SendDocumentSheetState();
}

class _SendDocumentSheetState extends State<_SendDocumentSheet> {
  late final MobileParityClient _client = MobileParityClient(widget.session);
  late final String _sendKey = _newUuidV4();
  final _subjectCtrl = TextEditingController();
  final _messageCtrl = TextEditingController();

  bool _loading = true;
  bool _sending = false;
  String? _error;
  List<Json> _recipients = const [];
  final Set<String> _selectedEmails = {};
  bool _attachPdf = true;
  String _locale = 'en';
  List<Json> _locales = const [];

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _subjectCtrl.dispose();
    _messageCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await _client.documentRecipients(widget.documentId);
      if (!mounted) return;
      final recips = [
        for (final r in (res['recipients'] as List? ?? const []))
          if (r is Map) Json.from(r),
      ];
      setState(() {
        _recipients = recips;
        _selectedEmails
          ..clear()
          ..addAll([
            for (final r in recips)
              if ((r['email']?.toString() ?? '').isNotEmpty)
                r['email'].toString(),
          ]);
        _attachPdf = res['attach_pdf'] != false;
        _locale = res['locale']?.toString() ?? 'en';
        _locales = [
          for (final l in (res['locales'] as List? ?? const []))
            if (l is Map) Json.from(l),
        ];
        _subjectCtrl.text =
            res['subject']?.toString() ?? widget.formattedNumber ?? 'Quote';
      });
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _send() async {
    if (_sending || _selectedEmails.isEmpty) return;
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      final res = await _client.sendDocument(widget.documentId, {
        'recipients': _selectedEmails.toList(),
        'attach_pdf': _attachPdf,
        'locale': _locale,
        if (_subjectCtrl.text.trim().isNotEmpty)
          'subject': _subjectCtrl.text.trim(),
        if (_messageCtrl.text.trim().isNotEmpty)
          'message': _messageCtrl.text.trim(),
      }, idempotencyKey: _sendKey);
      final updated = res['data'] is Map
          ? Json.from(res['data'] as Map)
          : Json.from(res);
      if (mounted) Navigator.of(context).pop(updated);
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppSheetFrame(
      title: tr('Send {0}', [widget.formattedNumber ?? 'Quote']),
      subtitle: tr('Email customer with PDF & public link'),
      icon: Icons.send_outlined,
      footer: Row(
        spacing: 10,
        children: [
          Expanded(
            child: OutlinedButton(
              onPressed: _sending ? null : () => Navigator.of(context).pop(),
              child: Text(tr('Cancel')),
            ),
          ),
          Expanded(
            child: FilledButton.icon(
              onPressed: (_sending || _loading || _selectedEmails.isEmpty)
                  ? null
                  : _send,
              icon: _sending
                  ? const SizedBox.square(
                      dimension: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.send_outlined, size: 18),
              label: Text(tr('Send')),
            ),
          ),
        ],
      ),
      child: _loading
          ? const SkeletonList(shrinkWrap: true, count: 3)
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 10,
              children: [
                if (_error != null)
                  Text(
                    _error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                Text(
                  tr('Recipients'),
                  style: Theme.of(context).textTheme.labelLarge,
                ),
                if (_recipients.isEmpty)
                  Text(
                    tr(
                      'No email recipients available on this customer record.',
                    ),
                  )
                else
                  for (final r in _recipients)
                    CheckboxListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        r['label']?.toString() ?? r['email']?.toString() ?? '',
                      ),
                      subtitle: Text(r['email']?.toString() ?? ''),
                      value: _selectedEmails.contains(r['email']?.toString()),
                      onChanged: (checked) {
                        final email = r['email']?.toString() ?? '';
                        if (email.isEmpty) return;
                        setState(() {
                          if (checked == true) {
                            _selectedEmails.add(email);
                          } else {
                            _selectedEmails.remove(email);
                          }
                        });
                      },
                    ),
                TextFormField(
                  controller: _subjectCtrl,
                  decoration: InputDecoration(labelText: tr('Email subject')),
                ),
                TextFormField(
                  controller: _messageCtrl,
                  maxLines: 3,
                  decoration: InputDecoration(
                    labelText: tr('Personal note (optional)'),
                  ),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(tr('Attach PDF')),
                  value: _attachPdf,
                  onChanged: (v) => setState(() => _attachPdf = v),
                ),
                if (_locales.length > 1)
                  DropdownButtonFormField<String>(
                    initialValue: _locales.any((l) => l['value'] == _locale)
                        ? _locale
                        : null,
                    decoration: InputDecoration(
                      labelText: tr('Language / locale'),
                    ),
                    items: [
                      for (final l in _locales)
                        DropdownMenuItem(
                          value: l['value'].toString(),
                          child: Text(
                            l['label']?.toString() ?? l['value'].toString(),
                          ),
                        ),
                    ],
                    onChanged: (v) => setState(() => _locale = v ?? _locale),
                  ),
              ],
            ),
    );
  }
}
