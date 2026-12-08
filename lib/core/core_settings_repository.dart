import 'dart:async';

import 'package:flutter/foundation.dart';

import 'session.dart';

/// Thin read-only repository exposing Core Perfex Next billing defaults synced
/// directly from `/api/mobile/core-settings/billing-defaults` without custom
/// mobile settings forms or duplicate business logic.
class CoreBillingDefaults {
  const CoreBillingDefaults({
    required this.baseCurrency,
    required this.defaultPaymentTerms,
    required this.defaultTaxType,
    required this.defaultDiscountType,
    required this.taxRounding,
    required this.displayLineItemTaxes,
    required this.paymentTerms,
    required this.taxes,
    required this.taxGroups,
    required this.paymentMethods,
  });

  factory CoreBillingDefaults.fromJson(Map<String, dynamic> json) =>
      CoreBillingDefaults(
        baseCurrency: (json['base_currency'] ?? 'USD').toString(),
        defaultPaymentTerms:
            (json['default_payment_terms'] ?? '').toString(),
        defaultTaxType:
            (json['default_tax_type'] ?? 'tax_exclusive').toString(),
        defaultDiscountType:
            (json['default_discount_type'] ?? 'before_tax').toString(),
        taxRounding: (json['tax_rounding'] ?? 'per_line').toString(),
        displayLineItemTaxes: json['display_line_item_taxes'] == true,
        paymentTerms: _listOfMaps(json['payment_terms']),
        taxes: _listOfMaps(json['taxes']),
        taxGroups: _listOfMaps(json['tax_groups']),
        paymentMethods: _listOfMaps(json['payment_methods']),
      );

  static List<Map<String, dynamic>> _listOfMaps(Object? raw) {
    if (raw is! List) return const [];
    return [
      for (final item in raw)
        if (item is Map) Map<String, dynamic>.from(item),
    ];
  }

  final String baseCurrency;
  final String defaultPaymentTerms;
  final String defaultTaxType;
  final String defaultDiscountType;
  final String taxRounding;
  final bool displayLineItemTaxes;
  final List<Map<String, dynamic>> paymentTerms;
  final List<Map<String, dynamic>> taxes;
  final List<Map<String, dynamic>> taxGroups;
  final List<Map<String, dynamic>> paymentMethods;
}

class CoreSettingsRepository extends ChangeNotifier {
  CoreSettingsRepository._();

  static final CoreSettingsRepository instance = CoreSettingsRepository._();

  CoreBillingDefaults? _billingDefaults;
  DateTime? _lastFetchedAt;
  Future<CoreBillingDefaults?>? _inFlight;

  CoreBillingDefaults? get billingDefaults => _billingDefaults;
  DateTime? get lastFetchedAt => _lastFetchedAt;

  Future<CoreBillingDefaults?> refresh(Session session) {
    return _inFlight ??= _load(session).whenComplete(() => _inFlight = null);
  }

  Future<CoreBillingDefaults?> _load(Session session) async {
    if (session.server.isEmpty || session.stage != Stage.ready) return null;
    try {
      final raw = await session.call('mobile/core-settings/billing-defaults');
      if (raw is Map<String, dynamic>) {
        _billingDefaults = CoreBillingDefaults.fromJson(raw);
      } else if (raw is Map) {
        _billingDefaults = CoreBillingDefaults.fromJson(
          Map<String, dynamic>.from(raw),
        );
      }
      _lastFetchedAt = DateTime.now();
      notifyListeners();
      return _billingDefaults;
    } catch (_) {
      return _billingDefaults;
    }
  }

  void clear() {
    _billingDefaults = null;
    _lastFetchedAt = null;
    notifyListeners();
  }
}
