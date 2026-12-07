import 'package:intl/intl.dart';

import '../core/session.dart';

/// Maps server PHP date/time format tokens (`Y-m-d`, `H:i`, `h:i A`, etc.)
/// to Dart `intl` patterns and applies user preferences app-wide.
class AppDateTimeFormatter {
  AppDateTimeFormatter._();

  static String dateToken = 'd MMM yyyy';
  static String timeToken = 'H:i';

  static void configure({String? dateFormat, String? timeFormat}) {
    if (dateFormat != null && dateFormat.trim().isNotEmpty) {
      dateToken = dateFormat.trim();
    }
    if (timeFormat != null && timeFormat.trim().isNotEmpty) {
      timeToken = timeFormat.trim();
    }
  }

  static String toIntlDatePattern(String phpFormat) => switch (phpFormat) {
    'd-m-Y' => 'dd-MM-yyyy',
    'd/m/Y' => 'dd/MM/yyyy',
    'm-d-Y' => 'MM-dd-yyyy',
    'm.d.Y' => 'MM.dd.yyyy',
    'm/d/Y' => 'MM/dd/yyyy',
    'Y-m-d' => 'yyyy-MM-dd',
    'd.m.Y' => 'dd.MM.yyyy',
    'F j, Y' => 'MMMM d, yyyy',
    'j F, Y' => 'd MMMM, yyyy',
    'D, F j, Y' => 'EEE, MMMM d, yyyy',
    'l, F j, Y' => 'EEEE, MMMM d, yyyy',
    'M j, Y' => 'MMM d, yyyy',
    'd M, Y' || 'j M, Y' => 'd MMM, yyyy',
    'd M Y' || 'j M Y' || 'd MMM yyyy' => 'd MMM yyyy',
    _ => 'd MMM yyyy',
  };

  static String toIntlTimePattern(String phpFormat) => switch (phpFormat) {
    'H:i' => 'HH:mm',
    'h:i A' || 'g:i A' => 'h:mm a',
    'h:i a' || 'g:i a' => 'h:mm a',
    _ => 'HH:mm',
  };

  static String formatDate(DateTime date, {String? formatToken}) {
    final token = formatToken ?? dateToken;
    try {
      return DateFormat(toIntlDatePattern(token)).format(date);
    } catch (_) {
      return DateFormat('d MMM yyyy').format(date);
    }
  }

  static String formatTime(DateTime date, {String? formatToken}) {
    final token = formatToken ?? timeToken;
    try {
      final formatted = DateFormat(toIntlTimePattern(token)).format(date);
      if (token == 'h:i a' || token == 'g:i a') {
        return formatted.toLowerCase();
      }
      return formatted;
    } catch (_) {
      return DateFormat('HH:mm').format(date);
    }
  }

  static String formatDateTime(
    DateTime date, {
    String? dateFormatToken,
    String? timeFormatToken,
  }) =>
      '${formatDate(date, formatToken: dateFormatToken)} ${formatTime(date, formatToken: timeFormatToken)}';

  static String dateOptionLabel(String token, {DateTime? sample}) {
    final ref = sample ?? DateTime(2026, 12, 7, 14, 30);
    return '${formatDate(ref, formatToken: token)} ($token)';
  }

  /// Parses an ISO date or timestamp string and formats it using the active
  /// user preference (default `7 Dec 2026`). Returns `'—'` when empty.
  static String formatRawDate(String? raw, {bool withTime = false}) {
    final text = raw?.trim() ?? '';
    if (text.isEmpty) return '—';
    final parsed = DateTime.tryParse(text);
    if (parsed == null) return text;
    if (!withTime && !(text.contains('T') || text.contains(' '))) {
      return formatDate(parsed);
    }
    if (!withTime) return formatDate(parsed.toLocal());
    return formatDateTime(parsed.toLocal());
  }

  static String timeOptionLabel(String token, {DateTime? sample}) {
    final ref = sample ?? DateTime(2026, 12, 7, 14, 30);
    final is12h = token.contains('h') || token.contains('g');
    final prefix = is12h ? '12-hour' : '24-hour';
    return '$prefix · ${formatTime(ref, formatToken: token)}';
  }
}

/// Resolves document numbers using server-provided formatted strings first
/// (e.g. `INV-DRAFT`, `INV-00001`, `EST-00012`, `CN-00004`), avoiding bare DB IDs.
class DocumentNumberFormatter {
  DocumentNumberFormatter._();

  static String format(
    Json? row, {
    String? fallbackLabel,
    String? idPrefix = '#',
  }) {
    if (row == null) return fallbackLabel ?? '';

    for (final key in const [
      'formatted_number',
      'formatted_invoice_number',
      'display_name',
      'document_number',
      'invoice_number',
      'estimate_number',
      'proposal_number',
      'credit_note_number',
      'contract_number',
      'expense_number',
      'ticket_number',
      'quote_number',
    ]) {
      final raw = row[key]?.toString().trim();
      if (raw != null && raw.isNotEmpty) {
        return raw;
      }
    }

    final prefix = row['prefix']?.toString();
    final numVal = row['number']?.toString().trim();
    if (prefix != null && prefix.isNotEmpty) {
      if (numVal == null || numVal.isEmpty) {
        return '${prefix}DRAFT';
      }
      return '$prefix$numVal';
    }
    // Accept non-purely-numeric string numbers like "INV-2026-009" directly
    if (numVal != null &&
        numVal.isNotEmpty &&
        !RegExp(r'^\d+$').hasMatch(numVal)) {
      return numVal;
    }

    final fullName = row['full_name']?.toString().trim();
    if (fullName != null && fullName.isNotEmpty) return fullName;

    final first = row['first_name']?.toString().trim() ?? '';
    final last = row['last_name']?.toString().trim() ?? '';
    final combinedName = '$first $last'.trim();
    if (combinedName.isNotEmpty) return combinedName;

    for (final key in const ['name', 'title', 'subject']) {
      final raw = row[key]?.toString().trim();
      if (raw != null && raw.isNotEmpty) {
        return raw;
      }
    }

    final email = row['email']?.toString().trim();
    if (email != null && email.isNotEmpty) return email;

    final id = row['id']?.toString().trim();
    if (id != null && id.isNotEmpty) {
      return idPrefix == null ? id : '$idPrefix$id';
    }
    return fallbackLabel ?? '';
  }
}

/// Formats monetary amounts using the server's pre-formatted string first,
/// otherwise falling back to locale-grouped currency formatting (`₹475.00`).
class MoneyFormatter {
  MoneyFormatter._();

  static String? formattedFromRow(
    Json? row, {
    List<String> keys = const [
      'formatted_total',
      'formatted_amount',
      'formatted_unit_price',
      'formatted_amount_due',
    ],
  }) {
    if (row == null) return null;
    for (final key in keys) {
      final val = row[key]?.toString().trim();
      if (val != null && val.isNotEmpty) return val;
    }
    return null;
  }

  static String format(
    Object? raw, {
    String? currency,
    String? formatted,
    String? symbol,
  }) {
    if (formatted != null && formatted.trim().isNotEmpty) {
      return formatted.trim();
    }
    if (raw == null) return '';

    Object? extract = raw;
    var resolvedCurrency = currency?.trim() ?? '';
    if (raw is Map) {
      final mapFormatted = raw['formatted']?.toString().trim();
      if (mapFormatted != null && mapFormatted.isNotEmpty) {
        return mapFormatted;
      }
      extract = raw['amount'] ?? raw['value'];
      resolvedCurrency = raw['currency']?.toString().trim() ?? resolvedCurrency;
    }

    final numValue = extract is num
        ? extract
        : num.tryParse(extract?.toString().replaceAll(',', '').trim() ?? '');
    if (numValue == null) return extract?.toString() ?? '';

    final code = resolvedCurrency.toUpperCase();
    final effectiveSymbol = symbol?.trim().isNotEmpty == true
        ? symbol!.trim()
        : (code == 'INR' ? '₹' : null);

    if (code.isEmpty && effectiveSymbol == null) {
      return NumberFormat('#,##0.00', 'en_US').format(numValue);
    }

    try {
      // Match web Billing\Money grouping (3-digit thousands grouping with symbol)
      return NumberFormat.simpleCurrency(
            locale: code == 'INR' ? 'en_US' : null,
            name: code.isEmpty ? null : code,
            decimalDigits: 2,
          )
          .format(numValue)
          .replaceFirst(
            RegExp('^${RegExp.escape(code)}\\s*'),
            effectiveSymbol ?? '$code ',
          );
    } catch (_) {
      final numStr = NumberFormat('#,##0.00', 'en_US').format(numValue);
      final prefix = effectiveSymbol ?? (code.isNotEmpty ? '$code ' : '');
      return '$prefix$numStr';
    }
  }
}

/// Formats document number previews mirroring `Modules\Billing\NumberFormat`.
class BillingNumberingFormatter {
  BillingNumberingFormatter._();

  static const Map<String, String> presets = {
    'prefix_number': '{PREFIX}{NUMBER}',
    'prefix_year_number': '{PREFIX}{YEAR}-{NUMBER}',
    'prefix_fiscal_year_number': '{PREFIX}{FY}-{NUMBER}',
    'prefix_year_slash_number': '{PREFIX}{YEAR}/{NUMBER}',
    'prefix_year_month_number': '{PREFIX}{YEAR}{MONTH}-{NUMBER}',
    'prefix_number_short_year': '{PREFIX}{NUMBER}-{YY}',
    'number_only': '{NUMBER}',
  };

  static String preview({
    required String prefix,
    required int nextNumber,
    required int padding,
    required String format,
    String? customFormat,
    String? fiscalYear,
    DateTime? date,
  }) {
    final pattern = format == 'custom'
        ? ((customFormat ?? '').trim().isEmpty
              ? '{PREFIX}{NUMBER}'
              : customFormat!.trim())
        : (presets[format] ?? '{PREFIX}{NUMBER}');
    final d = date ?? DateTime.now();
    final fy = (fiscalYear ?? d.year.toString()).trim();
    final fyShort = fy.length >= 2 ? fy.substring(fy.length - 2) : fy;
    final padded = nextNumber.toString().padLeft(padding.clamp(1, 10), '0');
    return pattern
        .replaceAll('{PREFIX}', prefix)
        .replaceAll('{YEAR}', d.year.toString())
        .replaceAll('{YY}', d.year.toString().substring(2))
        .replaceAll('{MONTH}', d.month.toString().padLeft(2, '0'))
        .replaceAll('{FY}', fy)
        .replaceAll('{FY_YY}', fyShort)
        .replaceAll('{NUMBER}', padded);
  }

  static bool hasFiscalYearToken(String format, String? customFormat) {
    final pattern = format == 'custom'
        ? (customFormat ?? '')
        : (presets[format] ?? '');
    return pattern.contains('{FY}') || pattern.contains('{FY_YY}');
  }

  /// Computes `YYYY-MM-DD` due/expiry date from a document date and a payment-term key.
  static String? computeDueDateIso(
    String? documentDateIso,
    String? paymentTermsKey, {
    Iterable<Map> paymentTermsOptions = const [],
  }) {
    if (documentDateIso == null || documentDateIso.trim().isEmpty) return null;
    final parsed = DateTime.tryParse(documentDateIso.trim());
    if (parsed == null) return null;
    final key = paymentTermsKey?.trim().toLowerCase() ?? '';
    if (key.isEmpty || key == 'custom') return null;

    if (key == 'due_end_month') {
      final end = DateTime(parsed.year, parsed.month + 1, 0);
      return DateFormat('yyyy-MM-dd').format(end);
    }
    if (key == 'due_end_next_month') {
      final end = DateTime(parsed.year, parsed.month + 2, 0);
      return DateFormat('yyyy-MM-dd').format(end);
    }

    int? days;
    for (final opt in paymentTermsOptions) {
      final optKey = (opt['value'] ?? opt['key'])?.toString().toLowerCase();
      if (optKey == key && opt['days'] != null) {
        days = int.tryParse(opt['days'].toString());
        break;
      }
    }
    days ??= switch (key) {
      'due_on_receipt' => 0,
      'net_7' => 7,
      'net_15' => 15,
      'net_30' => 30,
      'net_45' => 45,
      'net_60' => 60,
      'net_90' => 90,
      _ => null,
    };
    if (days == null) return null;
    return DateFormat('yyyy-MM-dd').format(parsed.add(Duration(days: days)));
  }
}
