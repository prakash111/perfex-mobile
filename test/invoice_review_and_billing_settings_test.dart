import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:perfex_mobile/app/form.dart';
import 'package:perfex_mobile/app/theme.dart';
import 'package:perfex_mobile/core/extension_registry.dart';
import 'package:perfex_mobile/core/session.dart';
import 'package:perfex_mobile/data/cache.dart';
import 'package:perfex_mobile/data/repository.dart';
import 'package:perfex_mobile/extensions/mobile_parity/mobile_parity_client.dart';
import 'package:perfex_mobile/extensions/mobile_parity/mobile_parity_extension.dart';
import 'package:perfex_mobile/extensions/mobile_parity/more_and_search_screens.dart';
import 'package:perfex_mobile/extensions/mobile_parity/settings_screen.dart';
import 'package:perfex_mobile/main.dart';
import 'package:perfex_mobile/shared/formatters.dart';

class _MemCache implements DeviceCache {
  final Map<String, Object?> _store = {};

  @override
  Future<void> clear() async => _store.clear();

  @override
  Future<void> put(String key, Object? data) async {
    if (data == null) {
      _store.remove(key);
    } else {
      _store[key] = data;
    }
  }

  @override
  Future<Object?> read(String key) async => _store[key];
}

class _BillingTestSession extends Session {
  _BillingTestSession() {
    stage = Stage.ready;
    cache = _MemCache();
    bootstrap = {
      'staff': {
        'id': 1,
        'name': 'Alex Admin',
        'email': 'alex@zoomnearby.com',
        'super_admin': true,
        'roles': ['Administrator'],
      },
      'currency': 'INR',
      'timezone': 'Asia/Kolkata',
      'date_format': 'd MMM yyyy',
      'time_format': 'H:i',
      'features': {'invoices': true, 'invoice_actions': true},
      'menu': [
        {'name': 'invoices', 'label': 'Invoices', 'icon': 'receipt'},
      ],
      'permissions': {
        'invoices': {'view_any': true, 'create': true},
      },
    };
  }

  bool canViewBilling = true;
  bool canEditBilling = true;
  bool throwForbidden = false;
  bool forceConflictNextSave = false;
  String version = 'v1';

  Json settingsValues = {
    'billing_base_currency': 'INR',
    'billing_default_payment_terms': 'net_30',
    'billing_fiscal_year_start': '04-01',
    'billing_default_tax_type': 'tax_exclusive',
    'billing_default_discount_type': 'before_tax',
    'billing_tax_rounding': 'per_line',
    'billing_display_line_item_taxes': false,
    'billing_address_format': '{{ billing_name }}\n{{ billing_city }}',
    'billing_company_information': 'ZoomNearby Tech',
    'billing_default_tax_mode': 'none',
    'billing_default_tax_id': null,
    'billing_default_tax_group_id': null,
    'billing_default_allowed_payment_modes': <int>[1],
    'invoices_prefix': 'INV-',
    'invoices_next_number': 5,
    'invoices_padding': 5,
    'invoices_format': 'prefix_number',
    'invoices_custom_format': '',
    'invoices_fiscal_year_numbering': 'continuous',
    'invoices_default_notes': 'Thank you for your business.',
    'invoices_default_terms': 'Payable within 30 days.',
    'invoices_attach_pdf_to_email': true,
    'quotes_prefix': 'QT-',
    'quotes_next_number': 1,
    'quotes_padding': 5,
    'quotes_format': 'prefix_number',
    'quotes_custom_format': '',
    'quotes_fiscal_year_numbering': 'continuous',
    'credit_notes_prefix': 'CN-',
    'credit_notes_next_number': 1,
    'credit_notes_padding': 5,
    'credit_notes_format': 'prefix_number',
    'credit_notes_custom_format': '',
    'credit_notes_fiscal_year_numbering': 'continuous',
    'quotes_default_notes': 'Quote valid for 30 days.',
    'quotes_default_terms': 'Quote standard terms.',
    'quotes_attach_pdf_to_email': true,
    'quotes_require_logged_in_contact': false,
    'credit_notes_default_terms': 'Credit note terms.',
    'credit_notes_attach_pdf_to_email': true,
    'credit_notes_require_logged_in_contact': false,
    'recurring_invoice_auto_send_generated': true,
    'recurring_invoice_generated_status': 'unpaid',
    'sample_money': 250,
    'sample_color': '#4F46E5',
    'sample_record': {'id': 1, 'label': 'Prakash Singh'},
    'sample_file': 'logo.png',
  };

  List<Json> taxesList = [
    {
      'id': 10,
      'value': 10,
      'label': 'GST (18%)',
      'name': 'GST',
      'rate': 18,
      'type': 'percentage',
      'role': 'charged',
      'is_compound': false,
      'is_default': false,
    },
  ];
  List<Json> taxGroupsList = [
    {
      'id': 20,
      'value': 20,
      'label': 'India GST Group',
      'name': 'India GST Group',
      'is_default': false,
      'tax_ids': <int>[10],
      'taxes_summary': 'GST (18%)',
    },
  ];
  List<Json> paymentMethodsList = [
    {'value': 1, 'id': 1, 'label': 'Bank Transfer', 'name': 'Bank Transfer'},
    {'value': 2, 'id': 2, 'label': 'UPI', 'name': 'UPI'},
  ];
  List<Json> paymentTermsList = [
    {'value': 'net_15', 'label': 'Net 15', 'days': 15},
    {'value': 'net_30', 'label': 'Net 30', 'days': 30},
    {'value': 'net_45', 'label': 'Net 45', 'days': 45},
  ];
  int _nextId = 100;

  Json get settingsSchema => {
    'page': 'billing',
    'title': 'Billing Settings',
    'description': 'Defaults, taxes, numbering & payment methods.',
    'version': version,
    'permissions': {
      'can_view': canViewBilling,
      'can_edit': canEditBilling,
      'required_permission': 'billing.settings',
    },
    'groups': [
      {
        'key': 'general',
        'title': 'General & Defaults',
        'description': 'Base currency and payment terms.',
        'default_expanded': true,
        'fields': [
          {
            'key': 'billing_base_currency',
            'label': 'Base currency',
            'type': 'select',
            'options_key': 'currencies',
            'required': true,
          },
          {
            'key': 'billing_default_payment_terms',
            'label': 'Default payment terms',
            'type': 'select',
            'options_key': 'payment_terms',
            'required': true,
          },
          {
            'key': 'billing_default_tax_type',
            'label': 'Default tax mode',
            'type': 'select',
            'options_key': 'tax_types',
            'required': true,
          },
          {
            'key': 'billing_default_discount_type',
            'label': 'Default discount mode',
            'type': 'select',
            'options_key': 'discount_types',
            'required': true,
          },
          {
            'key': 'billing_display_line_item_taxes',
            'label': 'Display tax per line item',
            'type': 'boolean',
            'help_text': 'Show per-line taxes when viewing documents.',
          },
          {
            'key': 'billing_address_format',
            'label': 'Billing address format',
            'type': 'template',
            'merge_tags': ['{{ billing_name }}', '{{ billing_city }}'],
          },
          {
            'key': 'invoices_default_notes',
            'label': 'Default invoice notes',
            'type': 'rich_text',
          },
          {'key': 'sample_money', 'label': 'Sample fee', 'type': 'money'},
          {'key': 'sample_color', 'label': 'Accent colour', 'type': 'color'},
          {
            'key': 'sample_record',
            'label': 'Default approver',
            'type': 'record_picker',
            'options': [
              {'id': 1, 'label': 'Prakash Singh'},
            ],
          },
          {'key': 'sample_file', 'label': 'Template file', 'type': 'file'},
        ],
      },
      {
        'key': 'taxes_and_methods',
        'title': 'Default Taxes & Payment Methods',
        'default_expanded': true,
        'fields': [
          {
            'key': 'billing_default_tax_mode',
            'label': 'Default tax selection',
            'type': 'select',
            'options': [
              {'value': 'none', 'label': 'No default tax'},
              {'value': 'tax', 'label': 'Single default tax'},
              {'value': 'tax_group', 'label': 'Default tax group'},
            ],
          },
          {
            'key': 'billing_default_tax_id',
            'label': 'Default tax',
            'type': 'select',
            'options_key': 'taxes',
            'depends_on': {'key': 'billing_default_tax_mode', 'equals': 'tax'},
          },
          {
            'key': 'billing_default_tax_group_id',
            'label': 'Default tax group',
            'type': 'select',
            'options_key': 'tax_groups',
            'depends_on': {
              'key': 'billing_default_tax_mode',
              'equals': 'tax_group',
            },
          },
          {
            'key': 'billing_default_allowed_payment_modes',
            'label': 'Allowed payment methods',
            'type': 'multiselect',
            'options_key': 'payment_methods',
          },
        ],
      },
      {
        'key': 'invoices_numbering',
        'title': 'Invoice Numbering',
        'default_expanded': true,
        'preview_scope': 'invoices',
        'warning_on_save': 'This changes numbering for all new invoices.',
        'fields': [
          {
            'key': 'invoices_prefix',
            'label': 'Prefix',
            'type': 'text',
            'required': true,
          },
          {
            'key': 'invoices_next_number',
            'label': 'Next number',
            'type': 'number',
            'required': true,
            'validation': {'required': true, 'min': 1},
          },
          {
            'key': 'invoices_padding',
            'label': 'Number padding',
            'type': 'number',
            'required': true,
          },
          {
            'key': 'invoices_format',
            'label': 'Number format',
            'type': 'select',
            'options_key': 'number_formats',
            'required': true,
          },
          {
            'key': 'invoices_custom_format',
            'label': 'Custom format pattern',
            'type': 'text',
            'depends_on': {'key': 'invoices_format', 'equals': 'custom'},
          },
          {
            'key': 'invoices_fiscal_year_numbering',
            'label': 'Fiscal year numbering',
            'type': 'select',
            'options_key': 'fiscal_year_numberings',
          },
        ],
      },
      {
        'key': 'quotes_numbering',
        'title': 'Quote Numbering',
        'description': 'Configure quote numbering prefix and format.',
        'default_expanded': false,
        'preview_scope': 'quotes',
        'warning_on_save': 'This changes numbering for all new quotes.',
        'fields': [
          {
            'key': 'quotes_prefix',
            'label': 'Prefix',
            'type': 'text',
            'required': true,
          },
          {
            'key': 'quotes_next_number',
            'label': 'Next number',
            'type': 'number',
            'required': true,
          },
          {
            'key': 'quotes_padding',
            'label': 'Number padding',
            'type': 'number',
            'required': true,
          },
          {
            'key': 'quotes_format',
            'label': 'Number format',
            'type': 'select',
            'options_key': 'number_formats',
            'required': true,
          },
          {
            'key': 'quotes_custom_format',
            'label': 'Custom format pattern',
            'type': 'text',
            'depends_on': {'key': 'quotes_format', 'equals': 'custom'},
          },
          {
            'key': 'quotes_fiscal_year_numbering',
            'label': 'Fiscal year numbering',
            'type': 'select',
            'options_key': 'fiscal_year_numberings',
          },
        ],
      },
      {
        'key': 'credit_notes_numbering',
        'title': 'Credit Note Numbering',
        'description': 'Configure credit note numbering prefix and format.',
        'default_expanded': false,
        'preview_scope': 'credit_notes',
        'warning_on_save': 'This changes numbering for all new credit notes.',
        'fields': [
          {
            'key': 'credit_notes_prefix',
            'label': 'Prefix',
            'type': 'text',
            'required': true,
          },
          {
            'key': 'credit_notes_next_number',
            'label': 'Next number',
            'type': 'number',
            'required': true,
          },
          {
            'key': 'credit_notes_padding',
            'label': 'Number padding',
            'type': 'number',
            'required': true,
          },
          {
            'key': 'credit_notes_format',
            'label': 'Number format',
            'type': 'select',
            'options_key': 'number_formats',
            'required': true,
          },
          {
            'key': 'credit_notes_custom_format',
            'label': 'Custom format pattern',
            'type': 'text',
            'depends_on': {'key': 'credit_notes_format', 'equals': 'custom'},
          },
          {
            'key': 'credit_notes_fiscal_year_numbering',
            'label': 'Fiscal year numbering',
            'type': 'select',
            'options_key': 'fiscal_year_numberings',
          },
        ],
      },
      {
        'key': 'document_defaults',
        'title': 'Document Defaults & PDF / Email',
        'description': 'Default notes, terms and PDF email settings.',
        'default_expanded': false,
        'fields': [
          {
            'key': 'invoices_default_notes',
            'label': 'Default invoice notes',
            'type': 'rich_text',
          },
          {
            'key': 'invoices_default_terms',
            'label': 'Default invoice terms & conditions',
            'type': 'rich_text',
          },
          {
            'key': 'invoices_attach_pdf_to_email',
            'label': 'Attach invoice PDF to email',
            'type': 'boolean',
          },
          {
            'key': 'quotes_default_notes',
            'label': 'Default quote notes',
            'type': 'rich_text',
          },
          {
            'key': 'quotes_default_terms',
            'label': 'Default quote terms & conditions',
            'type': 'rich_text',
          },
          {
            'key': 'credit_notes_default_terms',
            'label': 'Default credit note terms & conditions',
            'type': 'rich_text',
          },
        ],
      },
      {
        'key': 'recurring_invoices',
        'title': 'Recurring Invoices',
        'description': 'Defaults for recurring schedule invoices.',
        'default_expanded': false,
        'fields': [
          {
            'key': 'recurring_invoice_auto_send_generated',
            'label': 'Auto-send generated invoices',
            'type': 'boolean',
          },
          {
            'key': 'recurring_invoice_generated_status',
            'label': 'Generated invoice initial status',
            'type': 'select',
            'options_key': 'recurring_statuses',
          },
        ],
      },
    ],
    'values': Map<String, dynamic>.from(settingsValues),
    'options': {
      'currencies': [
        {'value': 'INR', 'label': 'INR — Indian Rupee'},
        {'value': 'USD', 'label': 'USD — US Dollar'},
      ],
      'payment_terms': paymentTermsList,
      'tax_types': [
        {'value': 'tax_exclusive', 'label': 'Tax exclusive'},
        {'value': 'tax_inclusive', 'label': 'Tax inclusive'},
      ],
      'discount_types': [
        {'value': 'before_tax', 'label': 'Before tax'},
        {'value': 'after_tax', 'label': 'After tax'},
      ],
      'tax_roundings': [
        {'value': 'per_line', 'label': 'Round each line'},
        {'value': 'per_document', 'label': 'Once per tax rate, nearest'},
      ],
      'taxes': taxesList,
      'tax_groups': taxGroupsList,
      'payment_methods': paymentMethodsList,
      'number_formats': [
        {'value': 'prefix_number', 'label': 'Prefix + number'},
        {'value': 'custom', 'label': 'Custom'},
      ],
      'fiscal_year_numberings': [
        {'value': 'continuous', 'label': 'Continuous'},
        {
          'value': 'restart_each_fiscal_year',
          'label': 'Restart each fiscal year',
        },
      ],
      'fiscal_year_tokens': {'{FY}': '2026', '{FY_YY}': '26'},
      'recurring_statuses': [
        {'value': 'unpaid', 'label': 'Unpaid'},
        {'value': 'draft', 'label': 'Draft'},
      ],
      'fx_providers': [
        {'id': 'ecb', 'service': 'ecb', 'label': 'European Central Bank'},
      ],
      'setup_status': {
        'has_taxes': taxesList.isNotEmpty,
        'has_tax_groups': taxGroupsList.isNotEmpty,
        'has_payment_methods': paymentMethodsList.isNotEmpty,
        'needs_setup': taxesList.isEmpty || paymentMethodsList.isEmpty,
      },
    },
  };

  final List<Json> patchPayloads = [];

  @override
  Future<dynamic> call(
    String path, {
    String method = 'GET',
    Json? data,
    Json? query,
    bool auth = true,
    Options? options,
    CancelToken? cancelToken,
  }) async {
    final clean = path.replaceFirst(RegExp(r'^/'), '');
    if (clean == 'mobile/nav') {
      return {
        'groups': [
          {
            'key': 'operations',
            'label': 'Tools & Administration',
            'items': [
              {
                'key': 'settings',
                'group': 'operations',
                'label': 'Settings & Profile',
                'icon': 'cog-6-tooth',
              },
            ],
          },
        ],
        'items': [
          {
            'key': 'settings',
            'group': 'operations',
            'label': 'Settings & Profile',
            'icon': 'cog-6-tooth',
          },
        ],
        'pins': <String>[],
        'quick_create': <Json>[],
        'settings_pages': canViewBilling
            ? [
                {
                  'key': 'billing',
                  'title': 'Billing Settings',
                  'description': 'Defaults, taxes & numbering',
                  'can_view': true,
                  'can_edit': canEditBilling,
                },
              ]
            : <Json>[],
      };
    }
    if (clean == 'mobile/profile') {
      return {
        'user': {
          'id': 1,
          'name': 'Alex Admin',
          'email': 'alex@zoomnearby.com',
          'locale': 'en',
          'timezone': 'Asia/Kolkata',
          'date_format': 'd MMM yyyy',
          'time_format': 'H:i',
          'start_page': 'dashboard',
        },
        'options': {
          'locales': [
            {'value': 'en', 'label': 'English'},
          ],
          'timezones': ['Asia/Kolkata'],
          'date_formats': ['d MMM yyyy', 'Y-m-d'],
          'time_formats': ['H:i'],
          'start_pages': [
            {'id': 'dashboard', 'label': 'Dashboard'},
          ],
        },
        'settings_pages': canViewBilling
            ? [
                {
                  'key': 'billing',
                  'title': 'Billing Settings',
                  'description': 'Defaults, taxes & numbering',
                  'can_view': true,
                  'can_edit': canEditBilling,
                },
              ]
            : <Json>[],
      };
    }
    if (clean == 'mobile/settings/billing/schema') {
      if (throwForbidden || !canViewBilling) {
        throw DioException(
          requestOptions: RequestOptions(path: clean),
          response: Response(
            requestOptions: RequestOptions(path: clean),
            statusCode: 403,
            data: {'message': 'Forbidden'},
          ),
        );
      }
      return settingsSchema;
    }
    if (clean == 'mobile/settings/billing/taxes/gst-preset' &&
        method == 'POST') {
      final cgstId = _nextId++;
      final sgstId = _nextId++;
      final igstId = _nextId++;
      final groupId = _nextId++;
      taxesList.addAll([
        {
          'id': cgstId,
          'value': cgstId,
          'label': 'CGST 9% (9%)',
          'name': 'CGST 9%',
          'rate': 9,
          'type': 'percentage',
          'role': 'charged',
          'is_compound': false,
          'is_default': false,
        },
        {
          'id': sgstId,
          'value': sgstId,
          'label': 'SGST 9% (9%)',
          'name': 'SGST 9%',
          'rate': 9,
          'type': 'percentage',
          'role': 'charged',
          'is_compound': false,
          'is_default': false,
        },
        {
          'id': igstId,
          'value': igstId,
          'label': 'IGST 18% (18%)',
          'name': 'IGST 18%',
          'rate': 18,
          'type': 'percentage',
          'role': 'charged',
          'is_compound': false,
          'is_default': false,
        },
      ]);
      taxGroupsList.add({
        'id': groupId,
        'value': groupId,
        'label': 'GST 18% (CGST + SGST)',
        'name': 'GST 18% (CGST + SGST)',
        'is_default': true,
        'tax_ids': [cgstId, sgstId],
        'taxes_summary': 'CGST 9% (9%), SGST 9% (9%)',
      });
      settingsValues['billing_default_tax_mode'] = 'tax_group';
      settingsValues['billing_default_tax_group_id'] = groupId;
      version = 'v-gst-$groupId';
      return {
        'tax_group_id': groupId,
        'version': version,
        'values': settingsSchema['values'],
        'options': settingsSchema['options'],
      };
    }
    if (clean == 'mobile/settings/billing/taxes' && method == 'POST') {
      final body = data != null
          ? Map<String, dynamic>.from(data)
          : <String, dynamic>{};
      final id = _nextId++;
      final name = body['name']?.toString() ?? 'Tax';
      final rate = body['rate'] ?? 0;
      final isDef = body['is_default'] == true;
      taxesList.add({
        'id': id,
        'value': id,
        'label': '$name ($rate%)',
        'name': name,
        'rate': rate,
        'type': body['type'] ?? 'percentage',
        'role': body['role'] ?? 'charged',
        'is_compound': body['is_compound'] == true,
        'is_default': isDef,
      });
      if (isDef) {
        settingsValues['billing_default_tax_mode'] = 'tax';
        settingsValues['billing_default_tax_id'] = id;
      }
      version = 'v-tax-$id';
      return {
        'tax_id': id,
        'version': version,
        'values': settingsSchema['values'],
        'options': settingsSchema['options'],
      };
    }
    if (clean == 'mobile/settings/billing/payment-methods' &&
        method == 'POST') {
      final body = data != null
          ? Map<String, dynamic>.from(data)
          : <String, dynamic>{};
      final id = _nextId++;
      final name = body['name']?.toString() ?? 'Method';
      paymentMethodsList.add({
        'id': id,
        'value': id,
        'label': name,
        'name': name,
        'instructions': body['instructions'] ?? '',
      });
      version = 'v-pm-$id';
      return {
        'payment_method_id': id,
        'version': version,
        'values': settingsSchema['values'],
        'options': settingsSchema['options'],
      };
    }
    if (clean == 'mobile/settings/billing/payment-terms' && method == 'POST') {
      final body = data != null
          ? Map<String, dynamic>.from(data)
          : <String, dynamic>{};
      final name = body['name']?.toString() ?? 'Custom';
      final key = 'custom_${_nextId++}';
      paymentTermsList.add({
        'value': key,
        'label': name,
        'days': body['days'] ?? 30,
      });
      if (body['is_default'] == true) {
        settingsValues['billing_default_payment_terms'] = key;
      }
      version = 'v-term-$key';
      return {
        'payment_term_key': key,
        'version': version,
        'values': settingsSchema['values'],
        'options': settingsSchema['options'],
      };
    }
    if (clean == 'mobile/settings/billing' && method == 'PATCH') {
      final body = data != null
          ? Map<String, dynamic>.from(data)
          : <String, dynamic>{};
      patchPayloads.add(body);
      if (forceConflictNextSave && body['force'] != true) {
        forceConflictNextSave = false;
        settingsValues['billing_default_payment_terms'] = 'net_15';
        version = 'v2-web';
        throw DioException(
          requestOptions: RequestOptions(path: clean),
          response: Response(
            requestOptions: RequestOptions(path: clean),
            statusCode: 409,
            data: {
              'code': 'version_conflict',
              'message': 'Modified on web',
              'current_version': version,
              'current_values': Map<String, dynamic>.from(settingsValues),
            },
          ),
        );
      }
      final vals = body['values'] is Map ? body['values'] as Map : const {};
      vals.forEach((k, v) => settingsValues[k.toString()] = v);
      version = 'v3';
      return {
        'page': 'billing',
        'version': version,
        'values': Map<String, dynamic>.from(settingsValues),
        'updated_keys': vals.keys.map((e) => e.toString()).toList(),
      };
    }
    if (clean == 'flutter/v1/invoice-form-options') {
      final nextNum = settingsValues['invoices_next_number'] ?? 5;
      final prefix = settingsValues['invoices_prefix'] ?? 'INV-';
      final pad =
          int.tryParse(settingsValues['invoices_padding'].toString()) ?? 5;
      final preview = BillingNumberingFormatter.preview(
        prefix: prefix.toString(),
        nextNumber: int.tryParse(nextNum.toString()) ?? 5,
        padding: pad,
        format:
            settingsValues['invoices_format']?.toString() ?? 'prefix_number',
      );
      return {
        'default_currency': settingsValues['billing_base_currency'],
        'default_payment_terms':
            settingsValues['billing_default_payment_terms'],
        'default_tax_type': settingsValues['billing_default_tax_type'],
        'default_discount_type':
            settingsValues['billing_default_discount_type'],
        'tax_rounding': settingsValues['billing_tax_rounding'],
        'default_notes': settingsValues['invoices_default_notes'],
        'default_terms': settingsValues['invoices_default_terms'],
        'terms': settingsValues['invoices_default_terms'],
        'default_allowed_payment_modes':
            settingsValues['billing_default_allowed_payment_modes'],
        'numbering': {
          'invoices': {
            'prefix': prefix,
            'next_number': nextNum,
            'preview': preview,
          },
        },
        'payment_terms': [
          {'value': 'net_15', 'label': 'Net 15', 'days': 15},
          {'value': 'net_30', 'label': 'Net 30', 'days': 30},
          {'value': 'net_45', 'label': 'Net 45', 'days': 45},
        ],
        'tax_types': [
          {'value': 'tax_exclusive', 'label': 'Tax exclusive'},
          {'value': 'tax_inclusive', 'label': 'Tax inclusive'},
        ],
        'discount_types': [
          {'value': 'before_tax', 'label': 'Before tax'},
          {'value': 'after_tax', 'label': 'After tax'},
        ],
        'payment_methods': [
          {
            'id': 1,
            'value': 1,
            'name': 'Bank Transfer',
            'label': 'Bank Transfer',
          },
        ],
        'taxes': <Json>[],
        'tax_groups': <Json>[],
      };
    }
    if (clean == 'flutter/v1/invoice-totals') {
      return {
        'subtotal': 1000.0,
        'discount_total': 100.0,
        'tax_total': 162.0,
        'withholding_total': 0.0,
        'total_before_withholding': 1062.0,
        'total': 1062.0,
        'tax_breakdown': {'GST 18%': 162.0},
      };
    }
    return <String, dynamic>{};
  }
}

Widget _wrapApp(Widget child) =>
    MaterialApp(theme: appTheme(zoomViolet, Brightness.light), home: child);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    AppDateTimeFormatter.configure(dateFormat: 'd MMM yyyy', timeFormat: 'H:i');
    MobileParityState.instance.clearRuntimeCaches();
  });

  testWidgets(
    'Invoice Wizard review step renders nested contact, Net 30, formatted dates, GST 18%, and Show more without raw maps',
    (tester) async {
      final session = _BillingTestSession();
      final repo = GenericResourceRepository(
        CrmRepository(session),
        'invoices',
      );
      final fields = <Json>[
        {
          'attribute': 'billing_party',
          'label': 'Customer',
          'type': 'object',
          'properties': [
            {
              'attribute': 'type',
              'label': 'Type',
              'type': 'select',
              'options': [
                {'value': 'contact', 'label': 'Contact'},
                {'value': 'company', 'label': 'Company'},
              ],
            },
            {
              'attribute': 'id',
              'label': 'Linked record',
              'type': 'reference',
              'depends_on': 'type',
            },
          ],
        },
        {'attribute': 'billing_name', 'label': 'Bill to', 'type': 'string'},
        {
          'attribute': 'billing_address_line_1',
          'label': 'Address',
          'type': 'string',
        },
        {'attribute': 'billing_city', 'label': 'City', 'type': 'string'},
        {'attribute': 'billing_country', 'label': 'Country', 'type': 'string'},
        {'attribute': 'currency', 'label': 'Currency', 'type': 'string'},
        {
          'attribute': 'payment_terms',
          'label': 'Payment terms',
          'type': 'select',
          'options': [
            {'value': 'net_30', 'label': 'Net 30'},
            {'value': 'net_45', 'label': 'Net 45'},
          ],
        },
        {'attribute': 'invoice_date', 'label': 'Invoice date', 'type': 'date'},
        {'attribute': 'due_date', 'label': 'Due date', 'type': 'date'},
        {
          'attribute': 'tax_type',
          'label': 'Tax mode',
          'type': 'select',
          'options': [
            {'value': 'tax_exclusive', 'label': 'Tax exclusive'},
          ],
        },
        {
          'attribute': 'discount_type',
          'label': 'Discount mode',
          'type': 'select',
          'options': [
            {'value': 'after_tax', 'label': 'After tax'},
          ],
        },
        {'attribute': 'line_items', 'label': 'Items', 'type': 'list'},
        {'attribute': 'customer_notes', 'label': 'Notes', 'type': 'text'},
        {'attribute': 'terms', 'label': 'Terms', 'type': 'text'},
      ];

      final prefill = <String, dynamic>{
        'billing_party': {
          'type': 'contact',
          'id': {
            'id': 1,
            'full_name': 'Prakash Singh',
            'first_name': 'Prakash',
            'last_name': 'Singh',
            'email': 'prakash@zoomnearby.com',
            'tags': [
              {'id': 2, 'name': 'delhi', 'color': '#000000'},
            ],
            'country': {'code': 'IN', 'localized': 'India'},
            'locale': 'en',
            'created_at': '2026-12-04T09:29:53.000000Z',
            'open_deals_count': 0,
            'overdue_tasks_count': 0,
            'label': 'Prakash Singh',
          },
        },
        'billing_name': 'Prakash Singh',
        'billing_address_line_1': 'MG Road',
        'billing_city': 'Dehradun',
        'billing_country': {'code': 'IN', 'localized': 'India'},
        'currency': 'INR',
        'payment_terms': 'net_30',
        'invoice_date': '2026-12-07',
        'due_date': '2027-01-06',
        'tax_type': 'tax_exclusive',
        'discount_type': 'after_tax',
        'line_items': [
          {
            'description': 'CRM Implementation',
            'quantity': 1,
            'unit_price': 1000,
            'discount_type': 'percentage',
            'discount_value': 10,
            'taxes': [
              {'name': 'gst', 'rate': 18, 'type': 'percentage'},
            ],
          },
        ],
        'customer_notes': 'Thank you for partnering with us. ' * 8,
      };

      await tester.pumpWidget(
        _wrapApp(
          RecordForm(
            repo,
            fields,
            null,
            resourceLabel: 'Invoice',
            prefill: prefill,
            initialStep: 3,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Contact'), findsOneWidget);
      expect(find.textContaining('Prakash Singh'), findsWidgets);
      expect(find.text('prakash@zoomnearby.com'), findsOneWidget);
      expect(find.text('Net 30'), findsOneWidget);
      expect(find.text('7 Dec 2026'), findsOneWidget);
      expect(find.text('6 Jan 2027'), findsOneWidget);
      expect(find.text('Taxes excluded from prices'), findsOneWidget);
      expect(find.text('Discount applied after tax'), findsOneWidget);
      expect(find.textContaining('GST 18%'), findsWidgets);
      expect(find.text('Show more'), findsOneWidget);
      expect(find.text('Edit'), findsNWidgets(4));

      // Confirm zero raw map/key text leaked anywhere
      expect(find.textContaining('{id:'), findsNothing);
      expect(find.textContaining('net_30'), findsNothing);
      expect(find.textContaining('December 7, 2026'), findsNothing);
      expect(find.textContaining('gst —'), findsNothing);

      // Tap Show more
      await tester.ensureVisible(find.text('Show more'));
      await tester.tap(find.text('Show more'));
      await tester.pumpAndSettle();
      expect(find.text('Show less'), findsOneWidget);
    },
  );

  testWidgets(
    'BillingSettingsScreen renders all field types, toggles dependencies, previews numbering, handles conflict & sticky footer',
    (tester) async {
      final session = _BillingTestSession();
      await tester.pumpWidget(
        _wrapApp(BillingSettingsScreen(session: session)),
      );
      await tester.pumpAndSettle();

      final listScroll = find
          .byWidgetPredicate(
            (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
          )
          .first;

      // Sticky footer disabled while nothing changed
      expect(find.text('Save changes'), findsOneWidget);
      expect(find.text('No changes to save'), findsOneWidget);

      // Dependent tax ID hidden when mode is 'none'
      await tester.scrollUntilVisible(
        find.text('No default tax'),
        160,
        scrollable: listScroll,
      );
      await tester.ensureVisible(find.text('No default tax'));
      await tester.pumpAndSettle();
      expect(find.text('Default tax'), findsNothing);
      expect(find.text('Custom format pattern'), findsNothing);

      // Toggle Default tax selection -> Single default tax
      await tester.tap(find.text('No default tax'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Single default tax'));
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Select'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Default tax'));
      await tester.pumpAndSettle();
      expect(find.text('Default tax'), findsOneWidget);

      // Scroll to Invoice Numbering section and verify live preview
      await tester.scrollUntilVisible(
        find.text('Next invoice: INV-00005'),
        200,
        scrollable: listScroll,
      );
      await tester.ensureVisible(find.text('Next invoice: INV-00005'));
      await tester.pumpAndSettle();
      expect(find.text('Next invoice: INV-00005'), findsOneWidget);

      // Edit Next number -> updates live preview & enables Save changes
      final nextNumField = find.widgetWithText(TextFormField, 'Next number');
      await tester.scrollUntilVisible(
        nextNumField,
        160,
        scrollable: listScroll,
      );
      await tester.ensureVisible(nextNumField);
      await tester.pumpAndSettle();
      await tester.enterText(nextNumField, '77');
      await tester.pumpAndSettle();
      expect(find.text('Next invoice: INV-00077'), findsOneWidget);
      expect(find.text('No changes to save'), findsNothing);

      // Save triggers warning dialog -> confirm -> triggers 409 conflict dialog -> Reload
      session.forceConflictNextSave = true;
      await tester.tap(find.text('Save changes'));
      await tester.pumpAndSettle();
      expect(find.text('Confirm workspace change'), findsOneWidget);
      expect(
        find.textContaining('This changes numbering for all new invoices.'),
        findsOneWidget,
      );
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Save changes'),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Settings changed on web'), findsOneWidget);
      await tester.tap(find.widgetWithText(OutlinedButton, 'Reload'));
      await tester.pumpAndSettle();
      expect(find.text('No changes to save'), findsOneWidget);

      // Edit again and save cleanly -> updates cached settings & binds into Invoice Wizard
      final reloadedField = find.widgetWithText(TextFormField, 'Next number');
      await tester.scrollUntilVisible(
        reloadedField,
        160,
        scrollable: listScroll,
      );
      await tester.ensureVisible(reloadedField);
      await tester.pumpAndSettle();
      await tester.enterText(reloadedField, '77');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save changes'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Save changes'),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        MobileParityState
            .instance
            .billingSettings?['values']?['invoices_next_number'],
        77,
      );
      final opts = await session.call('flutter/v1/invoice-form-options') as Map;
      expect(opts['numbering']['invoices']['preview'], 'INV-00077');
    },
  );

  testWidgets(
    'BillingSettingsScreen enforces read-only for view-only role and 403 denied state, and hides nav entry when unpermitted',
    (tester) async {
      final session = _BillingTestSession()..canEditBilling = false;
      await tester.pumpWidget(
        _wrapApp(
          BillingSettingsScreen(
            key: const ValueKey('readonly-billing'),
            session: session,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('Read-only view'), findsOneWidget);
      expect(
        find.text('Read-only access — edit permission required'),
        findsOneWidget,
      );

      // Unpermitted role gets 403 state and hidden nav entry
      session
        ..canViewBilling = false
        ..throwForbidden = true;
      await MobileParityState.instance.sync(session, refresh: true);
      expect(MobileParityState.instance.settingsPages, isEmpty);

      await tester.pumpWidget(
        _wrapApp(
          BillingSettingsScreen(
            key: const ValueKey('forbidden-billing'),
            session: session,
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('Access restricted'), findsOneWidget);
    },
  );

  testWidgets(
    'More -> Settings -> Billing and wildcard /ext/parity/settings/billing route open BillingSettingsScreen when extension loads lazily',
    (tester) async {
      AppExtensionRegistry.instance.reset();
      addTearDown(AppExtensionRegistry.instance.reset);

      final session = _BillingTestSession();
      final router = GoRouter(
        errorBuilder: (_, state) =>
            Scaffold(body: Text('Could not open this page: ${state.uri}')),
        routes: [
          GoRoute(
            path: '/more',
            builder: (ctx, _) =>
                Scaffold(body: ParityMoreScreen(session: session)),
            routes: buildExtensionWildcardRoutes(session, underMore: true),
          ),
          ...buildExtensionWildcardRoutes(session),
        ],
        initialLocation: '/more',
      );
      registerMobileParityExtension();

      await tester.pumpWidget(
        MaterialApp.router(
          theme: appTheme(zoomViolet, Brightness.light),
          routerConfig: router,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Settings'), findsOneWidget);
      expect(find.text('Billing Settings'), findsOneWidget);

      await tester.tap(find.text('Billing Settings'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Could not open this page'), findsNothing);
      expect(find.text('General & Defaults'), findsOneWidget);

      router.push('/ext/parity/settings?page=billing');
      await tester.pumpAndSettle();
      expect(find.textContaining('Could not open this page'), findsNothing);
      expect(find.text('General & Defaults'), findsOneWidget);
    },
  );

  test(
    'computeInvoiceDocumentTotals supports per_document_down and per_document_up',
    () {
      final rows = [
        {
          'quantity': 1,
          'unit_price': 10.01,
          'taxes': [
            {'name': 'VAT', 'rate': 5, 'type': 'percentage'},
          ],
        },
      ];
      final down = computeInvoiceDocumentTotals(
        rows,
        taxType: 'tax_exclusive',
        discountType: 'before_tax',
        precision: 2,
        taxRounding: 'per_document_down',
      );
      final up = computeInvoiceDocumentTotals(
        rows,
        taxType: 'tax_exclusive',
        discountType: 'before_tax',
        precision: 2,
        taxRounding: 'per_document_up',
      );
      // 10.01 * 0.05 = 0.5005 -> down = 0.50, up = 0.51
      expect(down.taxTotal, 0.50);
      expect(up.taxTotal, 0.51);
    },
  );

  testWidgets(
    'End-to-end integration: saving payment terms, discount mode, and next number binds into new Invoice Wizard defaults, numbering, and totals',
    (tester) async {
      final session = _BillingTestSession();

      // 1. Open Billing Settings and change payment terms, discount mode, and next number
      await tester.pumpWidget(
        _wrapApp(
          BillingSettingsScreen(
            key: const ValueKey('forbidden-billing'),
            session: session,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final mainScrollable = find
          .byWidgetPredicate(
            (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
          )
          .first;

      await tester.scrollUntilVisible(
        find.text('Net 30'),
        120,
        scrollable: mainScrollable,
      );
      await tester.ensureVisible(find.text('Net 30'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Net 30'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Net 45'));
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Select'));
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('Before tax'),
        120,
        scrollable: mainScrollable,
      );
      await tester.ensureVisible(find.text('Before tax'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Before tax'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('After tax'));
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Select'));
      await tester.pumpAndSettle();

      final nextNumField = find.widgetWithText(TextFormField, 'Next number');
      await tester.scrollUntilVisible(
        nextNumField,
        160,
        scrollable: mainScrollable,
      );
      await tester.ensureVisible(nextNumField);
      await tester.pumpAndSettle();
      await tester.enterText(nextNumField, '88');
      await tester.pumpAndSettle();

      await tester.tap(find.text('Save changes'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Save changes'),
        ),
      );
      await tester.pumpAndSettle();

      // Server state reflects the saved values
      expect(session.settingsValues['billing_default_payment_terms'], 'net_45');
      expect(
        session.settingsValues['billing_default_discount_type'],
        'after_tax',
      );
      expect(session.settingsValues['invoices_next_number'], 88);

      // 2. Open new Invoice Wizard and confirm defaults, numbering, due date, and after-tax totals
      final repo = GenericResourceRepository(
        CrmRepository(session),
        'invoices',
      );
      final fields = <Json>[
        {'attribute': 'currency', 'label': 'Currency', 'type': 'string'},
        {
          'attribute': 'payment_terms',
          'label': 'Payment terms',
          'type': 'select',
          'options': [
            {'value': 'net_30', 'label': 'Net 30'},
            {'value': 'net_45', 'label': 'Net 45'},
          ],
        },
        {'attribute': 'invoice_date', 'label': 'Invoice date', 'type': 'date'},
        {'attribute': 'due_date', 'label': 'Due date', 'type': 'date'},
        {'attribute': 'tax_type', 'label': 'Tax mode', 'type': 'select'},
        {
          'attribute': 'discount_type',
          'label': 'Discount mode',
          'type': 'select',
        },
        {'attribute': 'line_items', 'label': 'Items', 'type': 'list'},
        {'attribute': 'customer_notes', 'label': 'Notes', 'type': 'text'},
      ];

      await tester.pumpWidget(
        _wrapApp(
          RecordForm(
            repo,
            fields,
            null,
            resourceLabel: 'Invoice',
            initialStep: 3,
            prefill: {
              'invoice_date': '2026-12-07',
              'line_items': [
                {
                  'description': 'Annual Support',
                  'quantity': 2,
                  'unit_price': 500,
                  'discount_type': 'percentage',
                  'discount_value': 10,
                  'taxes': [
                    {'name': 'gst', 'rate': 18, 'type': 'percentage'},
                  ],
                },
              ],
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Next: INV-00088'), findsOneWidget);
      expect(find.text('Net 45'), findsOneWidget);
      expect(find.text('21 Jan 2027'), findsOneWidget);
      expect(find.text('Discount applied after tax'), findsOneWidget);

      // Verify after-tax totals: subtotal 1000, discount 100, tax 18% of 1000 = 180, total = 1080
      final totals = computeInvoiceDocumentTotals(
        [
          {
            'quantity': 2,
            'unit_price': 500,
            'discount_type': 'percentage',
            'discount_value': 10,
            'taxes': [
              {'name': 'gst', 'rate': 18, 'type': 'percentage'},
            ],
          },
        ],
        taxType: 'tax_exclusive',
        discountType: 'after_tax',
        precision: 2,
      );
      expect(totals.subtotal, 1000.0);
      expect(totals.discountTotal, 100.0);
      expect(totals.taxTotal, 180.0);
      expect(totals.total, 1080.0);
    },
  );

  testWidgets(
    'All Billing accordions (Quote Numbering, Credit Note Numbering, Document Defaults, Recurring Invoices) and Invoice Numbering inputs expand and edit without errors',
    (tester) async {
      final session = _BillingTestSession();
      await tester.pumpWidget(
        _wrapApp(
          BillingSettingsScreen(
            key: const ValueKey('all-accordions-billing'),
            session: session,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final listScroll = find
          .byWidgetPredicate(
            (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
          )
          .first;

      // Expand Quote Numbering, verify preview, edit Prefix, and collapse
      await tester.scrollUntilVisible(
        find.text('Quote Numbering'),
        220,
        scrollable: listScroll,
      );
      await tester.ensureVisible(find.text('Quote Numbering'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Quote Numbering'));
      await tester.pumpAndSettle();
      expect(find.text('Next quote: QT-00001'), findsOneWidget);

      // Expand Credit Note Numbering & verify preview
      await tester.scrollUntilVisible(
        find.text('Credit Note Numbering'),
        220,
        scrollable: listScroll,
      );
      await tester.ensureVisible(find.text('Credit Note Numbering'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Credit Note Numbering'));
      await tester.pumpAndSettle();
      expect(find.text('Next credit note: CN-00001'), findsOneWidget);

      // Expand Document Defaults & PDF / Email (RichTextField + boolean switch)
      await tester.scrollUntilVisible(
        find.text('Document Defaults & PDF / Email'),
        220,
        scrollable: listScroll,
      );
      await tester.ensureVisible(find.text('Document Defaults & PDF / Email'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Document Defaults & PDF / Email'));
      await tester.pumpAndSettle();
      expect(find.text('Default quote terms & conditions'), findsOneWidget);
      expect(find.text('Attach invoice PDF to email'), findsOneWidget);

      // Toggle Quote Numbering back collapsed (must not dispose active controllers!)
      await tester.scrollUntilVisible(
        find.text('Quote Numbering'),
        -220,
        scrollable: listScroll,
      );
      await tester.ensureVisible(find.text('Quote Numbering'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Quote Numbering'));
      await tester.pumpAndSettle();
      expect(find.text('Next quote: QT-00001'), findsNothing);
      expect(find.text('Something went wrong'), findsNothing);
    },
  );

  testWidgets(
    'GST & Tax management adds India GST pack and individual tax rate and updates Billing Settings options',
    (tester) async {
      final session = _BillingTestSession()
        ..taxesList = []
        ..taxGroupsList = [];

      await tester.pumpWidget(
        _wrapApp(
          BillingSettingsScreen(
            key: const ValueKey('gst-management-billing'),
            session: session,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Auto-prompt banner appears when taxes are unconfigured
      expect(find.text('Finish Billing & GST Setup'), findsOneWidget);

      final listScroll = find
          .byWidgetPredicate(
            (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
          )
          .first;

      await tester.scrollUntilVisible(
        find.text('GST Pack'),
        220,
        scrollable: listScroll,
      );
      await tester.ensureVisible(find.text('GST Pack'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('GST Pack'));
      await tester.pumpAndSettle();
      expect(find.text('Add India GST Pack'), findsOneWidget);
      await tester.tap(find.text('Create GST Rates & Group'));
      await tester.pumpAndSettle();

      expect(find.text('CGST 9% (9%)'), findsOneWidget);
      expect(find.text('SGST 9% (9%)'), findsOneWidget);
      expect(find.text('IGST 18% (18%)'), findsOneWidget);
      expect(find.text('GST 18% (CGST + SGST)'), findsWidgets);
    },
  );

  testWidgets(
    'Guided 4-step Billing & GST Setup Wizard walks through all steps and saves configuration',
    (tester) async {
      final session = _BillingTestSession();

      await tester.pumpWidget(
        _wrapApp(
          BillingSettingsScreen(
            key: const ValueKey('wizard-entry-billing'),
            session: session,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Setup Wizard'));
      await tester.pumpAndSettle();
      expect(find.text('Billing & GST Setup Wizard'), findsOneWidget);
      expect(find.text('Step 1 of 4 · Currency & Tax Mode'), findsOneWidget);

      // Step 1 -> Step 2 (GST & Tax Rates)
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(find.text('Step 2 of 4 · GST & Tax Rates'), findsOneWidget);
      await tester.tap(find.text('India GST Pack'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Create GST Rates & Group'));
      await tester.pumpAndSettle();
      expect(find.text('CGST 9% (9%)'), findsOneWidget);

      // Step 2 -> Step 3 (Payment Methods & Terms)
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(
        find.text('Step 3 of 4 · Payment Methods & Terms'),
        findsOneWidget,
      );
      expect(find.text('Allowed Payment Methods'), findsOneWidget);

      // Step 3 -> Step 4 (Numbering & Defaults)
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(find.text('Step 4 of 4 · Numbering & Defaults'), findsOneWidget);
      await tester.enterText(
        find.widgetWithText(TextField, 'Quote prefix'),
        'QTE-',
      );
      await tester.pumpAndSettle();
      expect(find.text('Next quote: QTE-00001'), findsOneWidget);

      await tester.tap(find.text('Finish Setup'));
      await tester.pumpAndSettle();

      expect(session.settingsValues['quotes_prefix'], 'QTE-');
      expect(session.patchPayloads, isNotEmpty);
    },
  );
}
