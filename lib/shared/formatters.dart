import 'package:intl/intl.dart';

import '../core/session.dart';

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
