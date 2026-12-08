# Core Perfex Next Settings & Billing Structure Audit

> Written before implementation changes under Part 1 ("Replace custom Billing settings with Perfex Next core's own settings structure").  
> Verified directly against `/home/zoomnearby-crm/htdocs/crm.zoomnearby.com/modules/`.

---

## 1. Settings Discovery Result — Mechanism A vs. Mechanism B

Core Perfex Next uses **Mechanism B (hand-written UI pages/dialogs, NOT a metadata field schema)**.

- **Sidebar & Navigation Registry (`Modules\Core\Admin::resolveSettingsMenu()` in `modules/Core/app/Admin.php`):**
  - Core builds the settings menu dynamically as an ordered tree of `MenuSection`, top-level `SettingsEntry`, and `SettingsEntry` (`MenuItem`) objects.
  - Each `SettingsEntry` provides: `id`, `label`, `description`, `icon`, `position`, optional `badge` (`resolveBadge()`), authorization (`authorizedToSee()`), and target: either a web route (`->path(...)`, defaulting to `route('admin.settings.show', $id)` -> `/admin/settings/{key}`) or an inline Livewire dialog on `/admin/settings` (`->dialog($component, $name)` -> `/admin/settings?dialog={name}`).
- **Web Page Rendering (`modules/Core/routes/admin.php`, `modules/Core/resources/views/livewire/settings/⚡index.blade.php`, `modules/Core/resources/views/livewire/settings/⚡show.blade.php`):**
  - `/admin/settings` renders the section directory plus any hosted `dialogTarget` components (`?dialog=<name>` opens the dialog immediately).
  - `/admin/settings/{key}` renders the entry's Livewire `SettingsPage` component (authorized via `AuthorizeSettingsEntry` middleware).
- **Billing Settings Page (`Modules\Billing\Livewire\BillingSettings extends SettingsPage`):**
  - Core `/admin/settings/billing` is a hand-written 6-tab Livewire component with Blade partials and modal Livewire dialogs (`tax`, `tax-group`, `payment-method-form` via `core::field-set-form`, `billing-item`, `fx-provider`), NOT generated from a declarative schema array.

Because Core does not publish a declarative schema descriptor for `/admin/settings/billing` (or other Livewire settings pages), **Mechanism B applies**:
1. Core Settings pages open inside the app in `InAppWebScreen` using an authenticated admin web session (short-lived single-use SSO token in `FlutterAppConnector`).
2. `More → Settings` mirrors `Admin::resolveSettingsMenu()` exactly (sections, entries, labels, descriptions, ordering, badges, permission filtering).
3. All custom Billing settings UI and custom `/api/mobile/settings/*` write schemas/controllers are removed.
4. One thin read-only Core defaults endpoint (`GET /api/mobile/core-settings/billing-defaults`) reads real Core models/settings so native invoice/quote/payment screens stay in sync after any Core WebView change or pull-to-refresh.

---

## 2. Exact Core Perfex Next Settings Sidebar Hierarchy (`Admin::resolveSettingsMenu()`)

Runtime-verified output (super-admin session; non-super-admin users receive only entries passing `$entry->authorizedToSee()`):

| Order / Pos | Group (`MenuSection`) | Entry `id` | Label | Target URL / Dialog |
|---|---|---|---|---|
| 10 | **Company** (`company`) | `general` | General | `/admin/settings/general` |
| 10 | Company | `appearance` | Brand colors | `/admin/settings/appearance` |
| 10 | Company | `locales` | Locales | `/admin/settings?dialog=locales` (`dialog:locales`) |
| 10 | Company | `translator` | Translator | `/admin/settings/translator` |
| 20 | **Sales** (`sales`) | `leads` | Leads | `/admin/settings/leads` |
| 20 | Sales | `lead-forms` | Lead forms | `/admin/web-forms/lead` |
| 20 | Sales | `deals` | Deals | `/admin/settings/deals` |
| *(top)* | *(Top-level entry)* | `web-forms` | Web forms | `/admin/web-forms` |
| 30 | **Finance** (`finance`) | `billing` | Billing | `/admin/settings/billing` |
| 30 | Finance | `payment-gateways` | Payment gateways | `/admin/settings/payment-gateways` |
| 30 | Finance | `invoices` | Invoices | `/admin/settings/invoices` |
| 30 | Finance | `recurring-invoices` | Recurring invoices | `/admin/settings?dialog=recurring-invoice-settings` |
| 30 | Finance | `credit-notes` | Credit notes | `/admin/settings/credit-notes` |
| 30 | Finance | `documents` | Documents | `/admin/settings/documents` |
| 30 | Finance | `expenses` | Expenses | `/admin/settings/expenses` |
| 30 | Finance | `einvoicing` | E-Invoicing | `/admin/settings/einvoicing` |
| 30 | Finance | `verifactu` | VeriFactu | `/admin/settings/verifactu` |
| 30 | Finance | `inventory` | Inventory | `/admin/inventory?tab=settings` |
| 40 | **Support** (`support`) | `tickets` | Tickets | `/admin/settings/tickets` |
| 40 | Support | `ticket-contact-forms` | Contact forms | `/admin/web-forms/ticket` |
| 40 | Support | `knowledge-base` | Knowledge base | `/admin/settings?dialog=knowledge-base` |
| 50 | **Projects and tasks** (`work`) | `projects` | Projects | `/admin/settings/projects` |
| 50 | Projects and tasks | `tasks` | Tasks | `/admin/settings/tasks` |
| 60 | **Customer portal** (`portal`) | `frontend` | Customer portal | `/admin/settings/frontend` |
| 60 | Customer portal | `frontend-menu` | Portal navigation | `/admin/settings/frontend-menu` |
| 70 | **Customization** (`customization`) | `fields` | Fields | `/admin/settings/fields` |
| 70 | Customization | `tags` | Tags | `/admin/settings?dialog=tags` |
| 70 | Customization | `menu` | Navigation | `/admin/settings/menu` |
| 70 | Customization | `pdf-templates` | PDF templates | `/admin/settings/pdf-templates` |
| 70 | Customization | `pdf` | PDF settings | `/admin/settings?dialog=pdf` |
| 80 | **Email and notifications** (`email`) | `mail` | Email | `/admin/settings/mail` |
| 80 | Email and notifications | `mail-templates` | Mail templates | `/admin/settings/mail-templates` |
| 80 | Email and notifications | `pusher` | Pusher | `/admin/settings?dialog=pusher` |
| 90 | **Integrations** (`integrations`) | `zapier` | Zapier | `/admin/settings?dialog=zapier` |
| 90 | Integrations | `webhooks` | Webhooks | `/admin/settings/webhooks` |
| 90 | Integrations | `ai` | AI | `/admin/settings/ai` |
| 90 | Integrations | `integration-google` | Google | `/admin/settings?dialog=integration-google` |
| 90 | Integrations | `integration-microsoft` | Microsoft | `/admin/settings?dialog=integration-microsoft` |
| 90 | Integrations | `flutter-app-connector` | Mobile app | `/admin/mobile-app` |
| 100 | **Security and privacy** (`security`) | `recaptcha` | reCaptcha | `/admin/settings?dialog=recaptcha` |
| 100 | Security and privacy | `privacy` | Privacy | `/admin/settings/privacy` |
| 110 | **System** (`system`) | `modules` | Modules | `/admin/settings/modules` |
| 110 | System | `file-storage` | File storage | `/admin/settings?dialog=file-storage` |
| 110 | System | `updater` | Update | `/admin/settings/updater` |

*Previously missing/misrepresented in Flutter:* `"Desktop / Web Only"` hardcoded non-tappable placeholders (Web Forms, Roles & Permissions Matrix, Privacy) and a flat custom list of 2 pages (`Billing Settings`, `Deals Settings`) instead of Core's full permission-filtered hierarchy.

---

## 3. Core `/admin/settings/billing` Complete Inventory

Component: `Modules\Billing\Livewire\BillingSettings` (guarded by `Admin::settingsEntry('billing')->authorizedToSee()`, using permission flags under `billing.*`).

### Tabs (6 exact tabs)
1. **`general` (pos 10)** — `Modules\Billing\Livewire\Forms\GeneralSettings` -> stored via `settings([...])` (`#[Setting]` attributes, `HoldsSettings::save()`):
   - `billing_base_currency` (`baseCurrency`): `required|string|size:3`, default `'USD'`
   - `billing_default_payment_terms` (`defaultPaymentTerms`): `required|string`, default `PaymentTerm::default()->key ?? ''`
   - `billing_fiscal_year_start` (`fiscalYearStart`): `required|date_format:m-d`, locked when `FiscalYear::startIsLocked()`
   - `billing_default_tax_type` (`defaultTaxType`): `required|Enum(TaxType)` (`tax_exclusive`, `tax_inclusive`, `no_tax`)
   - `billing_default_discount_type` (`defaultDiscountType`): `required|Enum(DiscountType)` (`before_tax`, `after_tax`)
   - `billing_tax_rounding` (`taxRounding`): `required|Enum(TaxRounding)` (`per_line`, etc.)
   - `billing_display_line_item_taxes` (`displayLineItemTaxes`): `boolean`, default `false`
   - `billing_address_format` (`billingAddressFormat`): `nullable|string|max:65535`, default `BillingAddress::defaultFormat()`
   - `billing_company_information` (`companyInformation`): `nullable|string|max:65535`
2. **`taxes` (pos 20)** — `Tax::allCached()`, `deleteTax($id)`, dialog `TaxForm` (`dialog:tax`):
   - Fields: `name` (`required|string|max:100`), `rate` (`required|numeric|min:0|max:100` for percentage else `99999999999.9999`), `type` (`percentage|fixed`), `isCompound` (`boolean`, declined if withheld), `isDefault` (`boolean`; clears any default `TaxGroup`), `role` (`Enum(TaxRole)`), `classification.*` via `TaxClassifier`
   - Events dispatched: `RecordCreated::for($tax)` / `RecordUpdated::for($tax)` (`tax-created`, `tax-updated`)
3. **`tax-groups` (pos 30)** — `TaxGroup::with('taxes')`, `deleteGroup($id)`, dialog `TaxGroupForm` (`dialog:tax-group`):
   - Fields: `name` (`required|string|max:100`), `isDefault` (`boolean`; clears any default `Tax`), `taxIds` (`required|array|min:2`, ordered pivot `order`, `exists:taxes,id`)
   - Events dispatched: `RecordCreated::for($group)` / `RecordUpdated::for($group)`
4. **`payment-methods` (pos 40)** — `PaymentMethod::allCached()`, `deletePaymentMethod($id)`, dialog `core::field-set-form` (`payment-method-form` for fieldSet `payment-methods`):
   - Model fields (`PaymentMethod`): `name`, `instructions`
5. **`billing-items` (pos 50)** — `core::resource.table` (`billing_items`), Import action (`/admin/import/billing_items`), dialog `BillingItemForm` (`billing-item`):
   - Model `BillingItem`: `name`, `description`, `unit_price` (`decimal:4`), `unit_type`, `type`, `sku`, `is_active`, `tax_group_id`, pivot `taxes` (`billing_item_taxes`)
6. **`exchange-rates` (pos 60)** — `HasFxProviderSettings` + `FxProviderForm` (`fx-provider`) -> stored in `billing_fx_providers`:
   - Fields: `service` (from `FxRateResolver::fxServices()`), `label` (`required|StringRule`), `apiKey`, `currencies` (comma-separated uppercase ISO), custom HTTP `urlTemplate`, `responsePath`
   - Events dispatched: `fx-provider-saved`

### Separate Core Finance Pages (NOT tabs inside `/admin/settings/billing`)
- **Invoices** (`/admin/settings/invoices`): Invoice numbering, defaults, PDF options.
- **Documents & Estimates** (`/admin/settings/documents`): Quote/Estimate numbering & defaults.
- **Credit Notes** (`/admin/settings/credit-notes`): Credit note defaults & numbering.
- **Recurring Invoices** (`/admin/settings?dialog=recurring-invoice-settings`): Recurring invoice generation defaults.
- **Payment Gateways** (`/admin/settings/payment-gateways`): Stripe, PayPal, Mollie gateway configs.

---

## 4. Custom App/Connector Elements vs. Core (Marked for Removal)

| Custom Element Currently in Codebase | Status vs. Core | Disposition |
|---|---|---|
| `BillingSettingsProvider` (`modules/FlutterAppConnector/.../BillingSettingsProvider.php`) | Invents custom mobile-only groups (`taxes_and_methods`, `invoices_numbering`, `quotes_numbering`, `estimates_numbering`, `credit_notes_numbering`, `documents_pdf_email`, `recurring_invoices`, `exchange_rates_catalog`), custom keys (`billing_default_tax_mode`, `billing_default_tax_id`, `billing_default_tax_group_id`, `billing_default_allowed_payment_modes`), and pulls separate Core settings pages into Billing | **DELETE** |
| `BillingSettingsResourcesController` (`/api/mobile/settings/billing/*`) | Duplicates Livewire `TaxForm`, `TaxGroupForm`, `FieldSetForm`, `PaymentTerm` writes | **DELETE** |
| `SettingsController` & `SettingsEngine` & `SettingsPageProvider` write engine (`/api/mobile/settings/{page}`) | Custom schema-driven settings write engine not backed by Core | **DELETE / REPLACE** with read-only `CoreSettingsController` + `Admin::resolveSettingsMenu()` tree endpoint |
| Custom Billing Settings UI (`BillingSettingsScreen`, `SchemaSettingsScreen` in `lib/extensions/mobile_parity/settings_screen.dart`, `billing_settings_sheets.dart`) | Custom 5-step Billing wizard, search bar, numbering preview & custom catalog cards | **DELETE** |
| `"Desktop / Web Only"` & `"Web"` pills in `more_and_search_screens.dart` & `NavService::deferredWebModules` | Artificially blocks Core features instead of opening in-app | **DELETE** |
| `"Workspace Settings"` inside `ProfilePreferencesScreen` (`profile_workspace_screen.dart`) | Mixes workspace admin settings into personal profile screen | **REMOVE** from Profile & Preferences |

---

## 5. Thin Read-Only Settings Sync Design

To ensure native screens (Invoice/Quote creation, Item pricing, Payment recording, Number preview/validation) always reflect live Core configuration without maintaining separate mobile settings forms:
- **Backend endpoint (`GET /api/mobile/core-settings/billing-defaults`)**: Read-only endpoint in `FlutterAppConnector/Extensions/MobileParity` reading directly from Core (`settings()` keys from `GeneralSettings`, `Tax::allCached()`, `TaxGroup::with('taxes')`, `PaymentMethod::allCached()`, `PaymentTerm::all()`, `BillingDocumentNumberCounter`, `FxRateResolver`).
- **Flutter repository (`CoreSettingsRepository`)**: Holds reactive cached billing defaults in memory (`ChangeNotifier`), hydrated at bootstrap and refreshed automatically whenever `InAppWebScreen` closes after visiting a settings URL or on pull-to-refresh.
- **Root-Cause Fix for `"Could not open this page"` (`_NavigationError`)**:
  - Previously, `More → Billing Settings` or `/admin/...` links broke when GoRouter received `/admin/settings/...`, >4-segment `/ext/...` paths, or unmounted extension routes (throwing `GoException` -> `_NavigationError`).
  - Now `/admin/*`, `/settings/*`, and `/web` are first-class registered GoRouter routes resolving inside the app (`InAppWebScreen` or native destination) — `GoRouter` never falls through to `"Could not open this page"` for any workspace/settings route.
