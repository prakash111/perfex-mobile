import 'package:intl/intl.dart';

import '../core/session.dart';
import 'formatters.dart';
import 'record_inputs.dart';

/// Typed summary of a linked CRM record (`Contact`, `Company`, `Deal`, `Project`, etc.)
/// so review cards and headers never render raw maps or bare IDs.
class LinkedRecordSummary {
  const LinkedRecordSummary({
    required this.type,
    required this.typeLabel,
    required this.label,
    this.id,
    this.subtitle,
  });

  final String type;
  final String typeLabel;
  final Object? id;
  final String label;
  final String? subtitle;
}

/// Shared UI label resolver for payment terms, statuses, priorities, tax names,
/// tax/discount modes, countries, currencies, units, and linked records.
class LabelResolver {
  LabelResolver._();

  static const Map<String, String> _taxModes = {
    'tax_exclusive': 'Taxes excluded from prices',
    'tax_inclusive': 'Taxes included in prices',
    'no_tax': 'No tax',
  };

  static const Map<String, String> _discountModes = {
    'before_tax': 'Discount applied before tax',
    'after_tax': 'Discount applied after tax',
    'no_discount': 'No discount',
  };

  static const Map<String, String> _paymentTermFallbacks = {
    'due_on_receipt': 'Due on receipt',
    'due_end_month': 'Due end of the month',
    'due_end_next_month': 'Due end of next month',
    'net_7': 'Net 7',
    'net_15': 'Net 15',
    'net_30': 'Net 30',
    'net_45': 'Net 45',
    'net_60': 'Net 60',
    'net_90': 'Net 90',
    'custom': 'Custom',
  };

  static const Map<String, String> _statusFallbacks = {
    'draft': 'Draft',
    'sent': 'Sent',
    'unpaid': 'Unpaid',
    'paid': 'Paid',
    'partially_paid': 'Partially paid',
    'overdue': 'Overdue',
    'cancelled': 'Cancelled',
    'void': 'Void',
    'accepted': 'Accepted',
    'declined': 'Declined',
    'expired': 'Expired',
    'pending': 'Pending',
    'open': 'Open',
    'in_progress': 'In progress',
    'not_started': 'Not started',
    'completed': 'Completed',
    'closed': 'Closed',
    'active': 'Active',
    'inactive': 'Inactive',
    'available': 'Available',
    'posted': 'Posted',
    'refunded': 'Refunded',
  };

  static const Map<String, String> _priorityFallbacks = {
    'low': 'Low',
    'medium': 'Medium',
    'normal': 'Normal',
    'high': 'High',
    'urgent': 'Urgent',
  };

  static const Map<String, String> _countryFallbacks = {
    'IN': 'India',
    'US': 'United States',
    'GB': 'United Kingdom',
    'CA': 'Canada',
    'AU': 'Australia',
    'DE': 'Germany',
    'FR': 'France',
    'ES': 'Spain',
    'IT': 'Italy',
    'NL': 'Netherlands',
    'SG': 'Singapore',
    'AE': 'United Arab Emirates',
    'JP': 'Japan',
  };

  static const Set<String> _upperTaxAcronyms = {
    'gst',
    'cgst',
    'sgst',
    'igst',
    'ugst',
    'vat',
    'tds',
    'tcs',
    'hst',
    'pst',
    'qst',
  };

  /// Converts `net_30` or `in_progress` to `Net 30` / `In progress`.
  static String humanizeKey(String raw) {
    final cleaned = raw.trim().replaceAll(RegExp(r'[_-]+'), ' ');
    if (cleaned.isEmpty) return '';
    final words = cleaned.split(RegExp(r'\s+'));
    return [
      for (var i = 0; i < words.length; i++)
        if (words[i].isNotEmpty)
          i == 0 || RegExp(r'^\d+$').hasMatch(words[i]) || words[i] == 'net'
              ? '${words[i][0].toUpperCase()}${words[i].substring(1).toLowerCase()}'
              : words[i].toLowerCase(),
    ].join(' ');
  }

  static String _titleCaseWords(String raw) {
    final words = raw.trim().split(RegExp(r'[\s_]+'));
    return [
      for (final w in words)
        if (w.isNotEmpty)
          _upperTaxAcronyms.contains(w.toLowerCase())
              ? w.toUpperCase()
              : '${w[0].toUpperCase()}${w.substring(1)}',
    ].join(' ');
  }

  /// Unwraps a linked record (`billing_party`, `contact`, `company`, etc.)
  /// into a typed [LinkedRecordSummary] without ever serializing a raw Map.
  static LinkedRecordSummary? linkedRecord(
    Object? raw, {
    String? fallbackType,
    Map<String, dynamic>? details,
  }) {
    if (raw == null && details == null) return null;

    var resolvedType = (fallbackType ?? '').trim().toLowerCase();
    Map? recordMap;

    if (raw is Map) {
      final rawType = raw['type']?.toString().trim().toLowerCase();
      if (rawType != null && rawType.isNotEmpty) {
        resolvedType = rawType;
      }
      if (raw['id'] is Map) {
        recordMap = raw['id'] as Map;
      } else if (raw['raw'] is Map) {
        recordMap = raw['raw'] as Map;
      } else {
        recordMap = raw;
      }
    }

    if (details != null && details.isNotEmpty) {
      final dType = details['type']?.toString().trim().toLowerCase();
      if (dType != null && dType.isNotEmpty && resolvedType.isEmpty) {
        resolvedType = dType;
      }
      recordMap ??= details;
    }

    if (resolvedType.contains('contact')) {
      resolvedType = 'contact';
    } else if (resolvedType.contains('company')) {
      resolvedType = 'company';
    } else if (resolvedType.contains('deal')) {
      resolvedType = 'deal';
    } else if (resolvedType.contains('project')) {
      resolvedType = 'project';
    } else if (resolvedType.isEmpty) {
      resolvedType = 'customer';
    }

    final typeLabel = switch (resolvedType) {
      'contact' => 'Contact',
      'company' => 'Company',
      'deal' => 'Deal',
      'project' => 'Project',
      'lead' => 'Lead',
      _ => 'Customer',
    };

    final resource = switch (resolvedType) {
      'contact' => 'contacts',
      'company' => 'companies',
      'deal' => 'deals',
      'project' => 'projects',
      'lead' => 'leads',
      _ => null,
    };

    final id = optionValue(recordMap ?? raw);
    var label = '';
    if (recordMap != null) {
      label = recordOptionTitle(recordMap, resource: resource).trim();
    }
    if ((label.isEmpty || label.startsWith('Record #')) && details != null) {
      final detailLabel = recordOptionTitle(details, resource: resource).trim();
      if (detailLabel.isNotEmpty && !detailLabel.startsWith('Record #')) {
        label = detailLabel;
      }
    }
    if ((label.isEmpty || label.startsWith('Record #')) &&
        raw is Map &&
        raw['label'] is String) {
      final explicit = (raw['label'] as String).trim();
      if (explicit.isNotEmpty) label = explicit;
    }
    if (label.isEmpty || label.startsWith('{')) {
      final fallbackName =
          details?['display_name']?.toString().trim() ??
          details?['billing_name']?.toString().trim() ??
          '';
      if (fallbackName.isNotEmpty) {
        label = fallbackName;
      } else if (id != null &&
          id is! Map &&
          id.toString().trim().isNotEmpty &&
          !id.toString().trim().startsWith('{')) {
        label = '$typeLabel #$id';
      }
    }
    if (label.isEmpty) return null;

    final subParts = <String>[];
    void addSub(Object? candidate) {
      final s = safeText(candidate, fallback: '').trim();
      if (s.isNotEmpty &&
          s.toLowerCase() != label.toLowerCase() &&
          !subParts.contains(s)) {
        subParts.add(s);
      }
    }

    addSub(details?['email'] ?? recordMap?['email']);
    addSub(
      details?['company_name'] ??
          recordMap?['company_name'] ??
          (recordMap?['company'] is Map
              ? recordOptionTitle(recordMap!['company'])
              : recordMap?['company']),
    );

    return LinkedRecordSummary(
      type: resolvedType,
      typeLabel: typeLabel,
      id: id is Map ? null : id,
      label: label,
      subtitle: subParts.isEmpty ? null : subParts.join(' · '),
    );
  }

  static String? _lookupOptionLabel(Object? raw, Iterable<Map>? options) {
    if (raw == null || options == null) return null;
    final target = (raw is Map ? optionValue(raw) : raw)?.toString().trim();
    if (target == null || target.isEmpty) return null;
    for (final opt in options) {
      final val = (opt['value'] ?? opt['key'] ?? opt['id'] ?? opt['code'])
          ?.toString()
          .trim();
      if (val != null && val.toLowerCase() == target.toLowerCase()) {
        final lbl = (opt['label'] ?? opt['name'] ?? opt['title'])
            ?.toString()
            .trim();
        if (lbl != null && lbl.isNotEmpty) return lbl;
      }
    }
    return null;
  }

  static String paymentTerm(Object? raw, {Iterable<Map>? serverOptions}) {
    if (raw is Map && raw['label'] is String) {
      final l = (raw['label'] as String).trim();
      if (l.isNotEmpty && !l.contains('_')) return l;
    }
    final fromServer = _lookupOptionLabel(raw, serverOptions);
    if (fromServer != null && !fromServer.contains('_')) return fromServer;

    final key = (raw is Map ? optionValue(raw) : raw)?.toString().trim() ?? '';
    if (key.isEmpty) return '—';
    final lower = key.toLowerCase();
    if (_paymentTermFallbacks.containsKey(lower)) {
      return _paymentTermFallbacks[lower]!;
    }
    if (lower.contains('_') || lower == key) {
      return humanizeKey(key);
    }
    return key;
  }

  static String taxMode(Object? raw, {Iterable<Map>? serverOptions}) {
    final key = (raw is Map ? optionValue(raw) : raw)?.toString().trim() ?? '';
    if (key.isEmpty) return '—';
    final lower = key.toLowerCase();
    if (_taxModes.containsKey(lower)) return _taxModes[lower]!;
    final fromServer = _lookupOptionLabel(raw, serverOptions);
    if (fromServer != null) return fromServer;
    return humanizeKey(key);
  }

  static String discountMode(Object? raw, {Iterable<Map>? serverOptions}) {
    final key = (raw is Map ? optionValue(raw) : raw)?.toString().trim() ?? '';
    if (key.isEmpty) return '—';
    final lower = key.toLowerCase();
    if (_discountModes.containsKey(lower)) return _discountModes[lower]!;
    final fromServer = _lookupOptionLabel(raw, serverOptions);
    if (fromServer != null) return fromServer;
    return humanizeKey(key);
  }

  static String taxLabel(
    Map tax, {
    NumberFormat? currencyFormatter,
    String? currency,
  }) {
    final rawName = (tax['name'] ?? 'Tax').toString().trim();
    final name = rawName.isEmpty ? 'Tax' : _titleCaseWords(rawName);
    final rate = double.tryParse(tax['rate']?.toString() ?? '') ?? 0;
    if (optionValue(tax['type']) == 'fixed') {
      final amount = currencyFormatter != null
          ? currencyFormatter.format(rate)
          : MoneyFormatter.format(rate, currency: currency);
      return '$name $amount';
    }
    final rateText = rate == rate.truncateToDouble()
        ? rate.toInt().toString()
        : rate.toString();
    return '$name $rateText%';
  }

  static String status(Object? raw, {Iterable<Map>? serverOptions}) {
    if (raw is Map) {
      final explicit = (raw['status_label'] ?? raw['label'] ?? raw['name'])
          ?.toString()
          .trim();
      if (explicit != null && explicit.isNotEmpty && !explicit.contains('_')) {
        return explicit;
      }
    }
    final fromServer = _lookupOptionLabel(raw, serverOptions);
    if (fromServer != null) return fromServer;
    final key = (raw is Map ? optionValue(raw) : raw)?.toString().trim() ?? '';
    if (key.isEmpty) return '—';
    final lower = key.toLowerCase();
    return _statusFallbacks[lower] ?? humanizeKey(key);
  }

  static String priority(Object? raw, {Iterable<Map>? serverOptions}) {
    if (raw is Map) {
      final explicit = (raw['priority_label'] ?? raw['label'] ?? raw['name'])
          ?.toString()
          .trim();
      if (explicit != null && explicit.isNotEmpty && !explicit.contains('_')) {
        return explicit;
      }
    }
    final fromServer = _lookupOptionLabel(raw, serverOptions);
    if (fromServer != null) return fromServer;
    final key = (raw is Map ? optionValue(raw) : raw)?.toString().trim() ?? '';
    if (key.isEmpty) return '—';
    final lower = key.toLowerCase();
    return _priorityFallbacks[lower] ?? humanizeKey(key);
  }

  static String country(Object? raw, {Iterable<Map>? serverOptions}) {
    if (raw is Map) {
      final localized = (raw['localized'] ?? raw['label'] ?? raw['name'])
          ?.toString()
          .trim();
      if (localized != null && localized.isNotEmpty) return localized;
    }
    final fromServer = _lookupOptionLabel(raw, serverOptions);
    if (fromServer != null) return fromServer;
    final key = (raw is Map ? optionValue(raw) : raw)?.toString().trim() ?? '';
    if (key.isEmpty) return '';
    return _countryFallbacks[key.toUpperCase()] ?? key;
  }

  static String currency(Object? raw, {Iterable<Map>? serverOptions}) {
    if (raw is Map) {
      final code = (raw['code'] ?? raw['value'] ?? raw['id'])
          ?.toString()
          .trim();
      final name = (raw['name'] ?? raw['label'])?.toString().trim();
      if (code != null && code.isNotEmpty) {
        return code.toUpperCase();
      }
      if (name != null && name.isNotEmpty) return name;
    }
    final fromServer = _lookupOptionLabel(raw, serverOptions);
    if (fromServer != null) return fromServer;
    final code = raw?.toString().trim() ?? '';
    return code.isEmpty ? '—' : code.toUpperCase();
  }

  static String unit(Object? raw, {Iterable<Map>? serverOptions}) {
    final fromServer = _lookupOptionLabel(raw, serverOptions);
    if (fromServer != null) return fromServer;
    final key = (raw is Map ? optionValue(raw) : raw)?.toString().trim() ?? '';
    if (key.isEmpty) return '';
    if (key.contains('_') || key == key.toLowerCase()) {
      return humanizeKey(key);
    }
    return key;
  }

  static final RegExp _isoPattern = RegExp(
    r'^\d{4}-\d{2}-\d{2}(?:[T ]\d{2}:\d{2}(?::\d{2}(?:\.\d+)?)?(?:Z|[+-]\d{2}:?\d{2})?)?$',
  );

  /// Formats arbitrary dynamic values safely for UI display; never emits
  /// raw `{...}` maps, `[...]` lists, `Instance of`, `Enum.value`, or ISO dates.
  static String safeText(Object? value, {String fallback = '—'}) {
    if (value == null) return fallback;
    if (value is Enum) return humanizeKey(value.name);
    if (value is DateTime) return AppDateTimeFormatter.formatDate(value);
    if (value is Map) {
      if (value['localized'] is String &&
          (value['localized'] as String).trim().isNotEmpty) {
        return (value['localized'] as String).trim();
      }
      final title = recordOptionTitle(value).trim();
      if (title.isNotEmpty &&
          !title.startsWith('{') &&
          !title.startsWith('Record #{')) {
        return title;
      }
      for (final key in const [
        'label',
        'display_name',
        'full_name',
        'name',
        'title',
        'subject',
        'formatted',
        'email',
      ]) {
        final candidate = value[key];
        if (candidate != null && candidate is! Map && candidate is! List) {
          final text = safeText(candidate, fallback: '');
          if (text.isNotEmpty) return text;
        }
      }
      final unwrapped = optionValue(value);
      if (unwrapped != null && unwrapped is! Map && unwrapped is! List) {
        return safeText(unwrapped, fallback: fallback);
      }
      return fallback;
    }
    if (value is List) {
      final parts = [
        for (final item in value)
          if (safeText(item, fallback: '').isNotEmpty)
            safeText(item, fallback: ''),
      ];
      return parts.isEmpty ? fallback : parts.join(', ');
    }
    final text = value.toString().trim();
    if (text.isEmpty || text == 'null') return fallback;
    if (_isoPattern.hasMatch(text)) {
      final parsed = DateTime.tryParse(text);
      if (parsed != null) {
        return text.contains('T') || text.contains(' ')
            ? AppDateTimeFormatter.formatDateTime(parsed.toLocal())
            : AppDateTimeFormatter.formatDate(parsed);
      }
    }
    if (text.startsWith('{') ||
        text.startsWith('[') ||
        text.startsWith('Instance of ')) {
      return fallback;
    }
    return text;
  }
}
