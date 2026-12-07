# Billing Settings Parity & Text Formatting Audit

## Part 1 — Root Causes of Raw / Unformatted Text in Flutter

| Area | Symptom Observed | Root Cause in Code | Fix Applied |
| :--- | :--- | :--- | :--- |
| Invoice Wizard Step 4 (`buildInvoiceReviewCard`) | `Linked record · {id: 1, full_name: Prakash Singh, ... label: Prakash Singh}` | `values['billing_party']` stores `{type: 'contact', id: {id: 1, full_name: ..., label: ...}}`. `buildInvoiceReviewCard` passed the outer `partyObj` map directly to `recordOptionTitle(partyObj)`. `optionValue(partyObj)` returned `partyObj['id']` (a nested `Map`) and `recordOptionTitle` fell back to `.toString()` on that map. | Extract typed linked-record summary (`type`, `id`, `label`, `subtitle`) via `LabelResolver.linkedRecord(...)`, unwrapping nested maps in `optionValue`/`recordOptionTitle`. Render `Contact · Prakash Singh` with email/company subtitle. |
| Invoice Wizard Step 4 (`payment_terms`) | `Payment terms · net_30` | `pickerField` sets `storeLabel: false` for option-list fields, so `values['payment_terms']` holds `'net_30'`. `buildInvoiceReviewCard` called `optionLabel(values['payment_terms'])` without looking up the schema options or server payment terms list. | Resolve via `LabelResolver.paymentTerm(...)` using loaded schema/settings options (e.g. `Net 30`), falling back to humanized title-case only when absent. |
| Invoice Wizard Step 4 (`tax_type`, `discount_type`) | `Tax exclusive · After tax` | `buildInvoiceReviewCard` called `pretty(taxType)` and `pretty(discountType)` directly instead of server/humanized mode descriptions. | Resolve via `LabelResolver.taxMode(...)` (`Taxes excluded from prices`, `Taxes included in prices`, `No tax`) and `LabelResolver.discountMode(...)` (`Discount applied before tax`, `Discount applied after tax`, `No discount`), preferring server labels when present. |
| Invoice Wizard Step 4 & Line items (`taxes`) | `gst — 18%` | `formatTaxLabel` emitted `'$name — ${formatTaxRate(rate)}%'` using an em-dash and left raw lowercase names like `gst`. | Normalize tax display via `LabelResolver.taxLabel(...)` (`GST 18%` / `Tax · $10.00`), keeping fixed-amount currency formatting via `MoneyFormatter`. |
| Date formatting across app | `Invoice date · December 7, 2026` vs `7 Dec 2026` vs raw ISO dates | `modules/Core/config/config.php` defaults `date_format` to `F j, Y` (`December 7, 2026`), `invoices_screen.dart` hardcoded `DateFormat('d MMM yyyy')`, `profile_workspace_screen.dart` defaulted to `Y-m-d`, `formatters.dart` lacked `d M, Y` / `j M Y`, and several parity/inventory/automation/activity screens interpolated raw `created_at` / `effective_date` / `date` ISO strings. | Standardize all UI dates on `AppDateTimeFormatter` / `formatRecordDate` with `'d MMM yyyy'` (`7 Dec 2026`) default, support all PHP format tokens, and format all ISO date/timestamp strings in lists/logs/activity/sheets. |
| Lowercase statuses & raw errors / enum interpolations | Lowercase `'draft'`, `DioException [...]` in AI screens, `would_execute=true` | `documents_screen.dart`, `payments_screens.dart`, `schema_module_screen.dart` rendered raw `status` or `pretty(...)`; AI screens used `err.toString()` instead of `errorText(err)`; `automations_screens.dart` printed `would_execute=${...}`. | Resolve statuses, priorities, countries, currencies, units via `LabelResolver`; replace `err.toString()` with `errorText(err)`; disallow raw map/list/enum interpolation in UI via a Dart CI test. |

---

## Part 2 — Audit of Core Billing Settings (`/admin/settings/billing` & Finance Siblings)

### Web Source Files Audited
- **Billing Settings Page**: `modules/Billing/app/BillingModule.php`, `modules/Billing/app/Livewire/BillingSettings.php`, `modules/Billing/app/Livewire/Forms/GeneralSettings.php`, `modules/Billing/resources/views/livewire/partials/billing-settings-*.blade.php`
- **Billing Entities & Calculators**: `modules/Billing/app/Billing.php`, `modules/Billing/app/PaymentTerm.php`, `modules/Billing/app/FiscalYear.php`, `modules/Billing/app/BillingAddress.php`, `modules/Billing/app/BillingDocumentSettings.php`, `modules/Billing/app/NumberFormat.php`, `modules/Billing/app/Document/Numbering.php`, `modules/Billing/app/Models/{Tax,TaxGroup,PaymentMethod,BillingItem,BillingDocumentNumberCounter}.php`, `modules/Billing/app/Services/FxRateResolver.php`, `modules/Billing/app/Enums/{TaxType,DiscountType,TaxRounding,FiscalYearNumbering,TaxRole}.php`
- **Tax/Group/FX Dialogs**: `modules/Billing/app/Livewire/{TaxForm,TaxGroupForm,FxProviderForm}.php`, `modules/Billing/app/Livewire/Concerns/HasFxProviderSettings.php`
- **Finance Document & Numbering Siblings**: `modules/Invoices/app/Livewire/InvoiceSettings.php`, `modules/CreditNotes/app/Livewire/CreditNoteSettings.php`, `modules/Documents/app/Livewire/DocumentSettings.php`, `modules/Billing/app/Livewire/DocumentSettings.php`, `modules/Billing/resources/views/livewire/⚡number-format-settings.blade.php`, `modules/RecurringInvoices/resources/views/livewire/settings/⚡recurring-invoice-settings.blade.php`, `modules/EInvoicing/app/Livewire/Forms/GeneralSettings.php`

### 1. Permissions & Access Control
- `/admin/settings/billing` uses `SettingsEntry::make('billing', ...)` without `->can(...)`, so Core's `AdminPage` / `SettingsEntry` restricts web access to **super admins** (`user->super_admin === true`). Confirmed by `BillingSettingsTest::test_billing_settings_page_is_forbidden_for_regular_users`.
- `BillingModule` also defines granular flags under section `Finance`:
  - `billing.settings` — Manage settings
  - `billing.taxes` — Manage taxes
  - `billing.items` — Manage billing items
  - `billing.payment_methods` — Manage payment methods
  - `billing.payment_gateways` — Manage payment gateways
  - `billing.ai` — Use billing AI (default)
  - `invoices.recurring` — Manage recurring invoice settings
- Mobile policy: permitted staff (`super_admin` or `billing.settings`) can view & edit; staff with read-only finance permissions (e.g. `billing.taxes` / `invoices.view` without `billing.settings` / `super_admin`) can view read-only or are denied based on server `can_edit` / `can_view` capability flags.

### 2. Groups & Fields Inventory

#### Group 1: `general` — Billing General (`Modules\Billing\Livewire\Forms\GeneralSettings`)
| Field Key (`settings` key) | Web Label | Type | Default | Validation Rules | Dependencies / Locks | Help Text / Side Effects |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| `billing_base_currency` | Base currency | `select` (currency) | `'USD'` | `required`, `string`, `size:3`, valid currency code | None | Used by `Billing::baseCurrency()`, FX conversions, and default document currency. |
| `billing_default_payment_terms` | Default payment terms | `select` | `PaymentTerm::default()->key` (`'net_30'`) | `required`, `string`, valid configured payment term key | Options come from `PaymentTerm::all()` (`due_end_next_month`, `due_end_month`, `due_on_receipt`, `net_15`, `net_30`, `net_45`, `net_60`, or custom terms). | Applied to new invoices/quotes when party has no override; determines due/expiry date calculation. |
| `billing_fiscal_year_start` | Fiscal year start (MM-DD) | `text` | `'01-01'` | `required`, `date_format:m-d`, locked if `FiscalYear::startIsLocked()` | Read-only / rejected on server once any document has been numbered. | Changing fiscal year affects `{FY}`/`{FY_YY}` number tokens and fiscal year resets. |
| `billing_default_tax_type` | Default tax type | `select` | `'tax_exclusive'` | `required`, `Rule::enum(TaxType::class)` (`tax_exclusive`, `tax_inclusive`, `no_tax`) | None | Applied as default `tax_type` for new invoices, quotes, and billing calculations. |
| `billing_default_discount_type` | Default discount type | `select` | `'before_tax'` | `required`, `Rule::enum(DiscountType::class)` (`before_tax`, `after_tax`, `no_discount`) | None | Applied as default `discount_type` for new invoices, quotes, and `BillingCalculator`. |
| `billing_tax_rounding` | Tax rounding | `select` | `'per_line'` | `required`, `Rule::enum(TaxRounding::class)` (`per_line`, `per_document`, `per_document_down`, `per_document_up`) | None | Controls line-by-line vs per-rate document rounding in `BillingCalculator`. |
| `billing_display_line_item_taxes` | Display tax per line item | `boolean` | `false` | `boolean` | None | Controls whether per-line taxes are shown when viewing documents. |
| `billing_address_format` | Billing address format | `template` (multiline) | `BillingAddress::defaultFormat()` | `nullable`, `string`, `max:65535` | Supports Mustache merge tags (`{{ billing_name }}`, custom party fields). | Formats customer Bill-To blocks on documents and PDFs. |
| `billing_company_information` | Company information | `template` (multiline) | `''` | `nullable`, `string`, `max:65535` | None | Draft documents snapshot this issuer text until issued. |

#### Group 2: `payment_terms` — Payment Terms Registry (`billing_payment_terms` setting via `PaymentTerm`)
- Stores array of `{key, lang_key, name, days, is_default, system}`.
- Built-in terms: `due_end_next_month` (system), `due_end_month` (system), `due_on_receipt` (0 days), `net_15` (15 days), `net_30` (30 days, default), `net_45` (45 days), `net_60` (60 days).
- Side effect: updating `billing_default_payment_terms` syncs the `is_default` marker in `PaymentTerm` options and updates default due-date offsets.

#### Group 3: `taxes` & `tax_groups` — Taxes & Tax Groups (`taxes`, `tax_groups` tables; `HasSimpleCache`)
- **Taxes (`Tax`)**: `name` (`required|string|max:100`), `rate` (`required|numeric|min:0|max:100` for percentage or `max:99999999999.9999` for fixed), `type` (`percentage|fixed`), `role` (`charged|withheld`; withheld must be `percentage` and `is_compound=false`), `is_compound` (`boolean`), `is_default` (`boolean`; setting default clears other default taxes & tax groups).
- **Tax Groups (`TaxGroup`)**: `name`, ordered `tax_ids` (`list<int>`), `is_default` (`boolean`; setting default clears default taxes & other groups).
- Cache invalidation: `Tax` / `TaxGroup` use `HasSimpleCache` (`flushCache()` on save/delete).

#### Group 4: `payment_methods` — Allowed Payment Methods (`payment_methods` table; `HasSimpleCache`)
- **PaymentMethod**: `name` (`required|string|max:100`), `instructions` (`nullable|string`).
- Used by invoices (`allowed_payment_modes`) and payment recording (`InvoiceController::paymentMethods`, `PaymentsController`).
- Also `billing_default_allowed_payment_modes` (optional default selection for new invoices, validated against existing `payment_methods.id` integers) can restrict/preselect accepted payment methods on new documents.

#### Group 5: `numbering` — Document Numbering (`billing_document_number_counters` table via `NumberFormat` & `number-format-settings`)
Per scope (`invoices`, `credit_notes`, `quotes`, etc.):
| Field | Web Label | Type | Default (`invoices` / `credit_notes` / `quotes`) | Validation | Dependency |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `{scope}_prefix` | Prefix | `text` | `INV-` / `CN-` / `QT-` (per `billingConfiguration()`) | `required`, `string`, `max:20` | Affects numbering for all new issued documents in scope. |
| `{scope}_next_number` | Next number | `number` | `1` | `required`, `integer`, `min:1` | Updates `fiscal_year_start` when `fiscal_year_numbering = restart_each_fiscal_year`. |
| `{scope}_padding` | Padding | `number` | `5` | `required`, `integer`, `min:1`, `max:10` | Zero-pads `{NUMBER}`. |
| `{scope}_format` | Format | `select` | `'prefix_number'` | `required`, `Rule::in(array_keys(NumberFormat::presets()))` | Live preview uses `NumberFormat::format(...)`. |
| `{scope}_custom_format` | Custom format | `text` | `null` | `nullable`, required if `format === 'custom'`, `string`, `max:100` | Visible only when `format === 'custom'`. |
| `{scope}_fiscal_year_numbering` | Fiscal year numbering | `select` | `'continuous'` | `required`, `Rule::enum(FiscalYearNumbering::class)` (`continuous`, `restart_each_fiscal_year`) | Warns if `restart_each_fiscal_year` and pattern lacks `{FY}`/`{FY_YY}`. |

#### Group 6: `document_defaults` — Document Defaults (`BillingDocumentSettings` per scope: `invoices`, `credit_notes`, `quotes`)
- `{scope}_default_notes` (`nullable|string|max:65535`, `rich_text`/multiline; credit notes may not support notes depending on `supportsDefaultNotes`)
- `{scope}_default_terms` (`nullable|string|max:65535`)
- `{scope}_attach_pdf_to_email` (`boolean`, default `true`)
- `{scope}_require_logged_in_contact` (`boolean`, default `false`)

#### Group 7: `recurring_invoices` — Recurring Invoice Defaults (`RecurringInvoices`)
- `recurring_invoice_auto_send_generated` (`boolean`, default `true`)
- `recurring_invoice_generated_status` (`select`: `'unpaid'` | `'draft'`, default `'unpaid'`)

#### Group 8: `exchange_rates` — Exchange Rate Providers (`billing_fx_providers` via `FxRateResolver`)
- Read-only summary / ordered provider list (`id`, `service`, `label`, `currencies`) and runtime FX cache invalidation on currency change.

---

## Part 3 — Mobile Settings Engine Endpoints (`MobileParity` Extension)

All endpoints live in `modules/FlutterAppConnector/Extensions/MobileParity`:
- `GET /api/mobile/settings/{page}/schema` (e.g. `/api/mobile/settings/billing/schema`) — Generic schema + values + options + dependencies + permissions + optimistic concurrency `version`.
- `GET /api/mobile/settings/{page}` (e.g. `/api/mobile/settings/billing`) — Current typed values + `version` + `ETag`.
- `PATCH /api/mobile/settings/{page}` (e.g. `/api/mobile/settings/billing`) — Section or batch save with Laravel validation matching web rules, optimistic concurrency `version` check (`409 Conflict` with `current_version` and `current_values` if stale, unless `force: true`), `Settings::refresh()` + model cache flush, and Spatie `Activity` audit log (`who`, `what`, `old`, `new`).
- `GET /api/mobile/nav` — Exposes `settings_pages` (including `billing` with `can_view` / `can_edit`).
