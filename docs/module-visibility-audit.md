# Module Visibility Audit & Single-Source-of-Truth Gate

This document maps every mobile surface, navigation entry point, form picker, AI tool, notification path, and API route to its single-source-of-truth gate (`ModuleVisibility` on Flutter, `MobileVisibilityService` + `EnforceMobileModuleVisibility` on the server).

## 1. Architecture Summary

- **Web Configuration UI (`/admin/mobile-app?tab=menu`):** Dynamically generated in `Modules\FlutterAppConnector\Livewire\MobileSettings` using `MobileModuleRegistry::discover()`, rendered with core `<vibe:*>` components and Vibe modal dialog (`mobile-module-visibility`), supporting drag sorting, visible switch, 8-section granular toggles (`bottomBar`, `more`, `dashboard`, `quickCreate`, `search`, `relatedTabs`, `notifications`, `ai`), locked shell indicators, dependency cascade warnings, separate `Bottom bar (up to 4 modules + More)` picker + auto-replacement, live phone preview, audit history (`flutter_menu_audit_logs`), and Reset/Save.
- **Single Source of Truth Manifest:**
  - `GET /api/mobile/nav` (`NavController` / `NavService::buildForUser`)
  - `GET /api/flutter/v1/bootstrap` (`BootstrapController::show`)
  - Returns `modules`, `bottom_bar`, `dependency_map`, `quick_create`, `version` / `manifest_version` hash, `ETag` (supports `304 Not Modified`), and `Cache-Control: private, no-cache, must-revalidate`.
- **Fast Config Sync:** Saving Mobile Menu broadcasts silent `mobile_config_changed` FCM data messages to signed-in mobile devices; Flutter also refreshes manifest on launch, foreground resume (`AppLifecycleListener`), login, and Dashboard/More pull-to-refresh, with offline cache fallback (`bootstrap` + `mobile_parity_nav`).
- **Central Flutter Gate (`lib/core/module_visibility.dart`):** `ModuleVisibility` (and Riverpod `moduleVisibilityProvider`) exposes `isVisible(moduleKey, section)`, `bottomBarModules()`, `isSettingsPageVisible(pageKey)`, `fallbackStartRoute(...)`, and `moduleKeyForLocation(uri)`.

---

## 2. Flutter UI Entry Points & Gates

| Destination / Surface | File(s) | Section / Gate Checked | Behaviour When Hidden |
|---|---|---|---|
| **Bottom navigation bar & active tab** | `lib/app/navigation.dart` (`WorkspaceShell`, `DockedWorkspaceNav`) | `bottomBarModules()` (`ModuleSection.bottomBar`, `0..4` middle tabs) | Pinned hidden module removed and auto-replaced by next eligible module; minimum 2 tabs (`Home` + `More`). |
| **GoRouter redirects & start page** | `lib/main.dart`, `lib/core/bootstrap_navigation.dart` | `ModuleVisibility.moduleKeyForLocation`, `fallbackStartRoute` | Start page falls back to `/`; deep links/bookmarks redirect to `/unavailable` (`ModuleUnavailableScreen`); live hide while open returns gracefully to `/` preserving drafts. |
| **Unavailable vs Access Restricted** | `lib/shared/module_unavailable_screen.dart`, `lib/shared/widgets.dart`, `lib/app/workspace.dart` | `!isVisible(mod, any)` & `isModuleHiddenInMobileError(err)` | Hidden modules render `"This section isn't available in the mobile app"` + `Home` button; `"Access restricted"` is reserved strictly for permission denials on enabled modules. |
| **Push notification & deep link routing** | `lib/app/push.dart` | `ModuleSection.any` + `mobile_config_changed` | Silent `mobile_config_changed` refreshes manifest without toast; push deep links to hidden modules open `/unavailable`. |
| **More menu, Favorites pins & Search** | `lib/extensions/mobile_parity/more_and_search_screens.dart`, `lib/app/workspace.dart` | `ModuleSection.more` | Hidden modules excluded from More groups, pinned favourites, and More search results; neutral empty state when none enabled. |
| **Dashboard hero, KPIs & Welcome card** | `lib/app/dashboard.dart`, `lib/app/dashboard_widgets.dart` | `dashboard_widgets`, `invoices`, `payments`, `reports` (`ModuleSection.dashboard`) | Replaces Invoice Revenue hero + KPI cards with neutral `Workspace overview` summary of visible metrics (never `"Invoice revenue is unavailable for this account."`); empty dashboard shows Welcome + `Open More` card. |
| **Dashboard quick actions, Agenda, Insights, Onboarding & Draft resume** | `lib/app/dashboard.dart`, `lib/app/workspace.dart`, `lib/extensions/mobile_parity/mobile_parity_extension.dart` | `ModuleSection.dashboard` + `ModuleSection.quickCreate` | Hides hidden tiles/cards (`Lead`, `Quote`, `Invoice`, `Task`, `Expense`, `Add deal`, `Add task`, `Onboarding`, `Ask AI`); `_ResumeDraftBanner` hides drafts for hidden modules while keeping them stored in `ActiveDraftStore`. |
| **Global Quick Create (`⚡`, `+`) & FAB / Empty CTAs** | `lib/extensions/mobile_parity/more_and_search_screens.dart`, `lib/extensions/mobile_parity/mobile_parity_client.dart`, `lib/app/workspace.dart` | `ModuleSection.quickCreate` | `resolvedQuickCreateItems` excludes hidden modules; section FAB and empty-state `"Add ..."` buttons suppressed when `quickCreate` is off. |
| **Global Search & Search pickers** | `lib/extensions/mobile_parity/more_and_search_screens.dart`, `lib/app/workspace_tools.dart`, `lib/shared/record_inputs.dart` | `ModuleSection.search` + `ModuleSection.any` | Filter chips & search result groups exclude hidden modules; `searchRecords` returns empty for hidden resources. |
| **Contact Detail tabs, stats & quick actions** | `lib/app/contact.dart` | `ModuleSection.relatedTabs` + `ModuleSection.quickCreate` | Filters `Tasks`, `Sales`, `Billing`, `Support`, `Conversations` tabs, sub-options (`Deals`, `Quotes`, `Estimates`, `Invoices`, `Payments`, `Credit notes`, `Recurring invoices`), KPI stats (`outstanding`, `paid`, `deals`, `tickets`), and popup actions (`Create deal`, `Create quote`). |
| **Record Detail tabs, Quote/Credit/Payment actions** | `lib/app/workspace.dart`, `lib/app/invoice_actions.dart`, `lib/extensions/mobile_parity/payments_screens.dart`, `lib/extensions/mobile_parity/mobile_parity_extension.dart` | `ModuleSection.relatedTabs` | Hides related tabs (`Payments`, `Tasks`, `Tickets`, `Invoices`, `Deals`, `Projects`, etc.), `"Create quote"` button, `record-payment`, `copy-to-credit`, `apply-credit`, `reminders`, and `parity-collab`/`parity-workflow-actions`. |
| **Forms, Wizards & Line-Item Catalogs** | `lib/app/form.dart`, `lib/app/quote_wizard_screen.dart`, `lib/extensions/mobile_parity/billing_items_screen.dart` | `ModuleSection.relatedTabs` / `ModuleSection.any` | Filters `billing_party_types` and `related_resource` options (`deals`, `projects`, morph options), hides optional hidden relations, and hides `"Pick from catalog"` (`billing_items`) & Inventory tracking link (`inventory`). |
| **Settings sub-pages & Core Settings Menu** | `lib/core/module_visibility.dart` (`isSettingsPageVisible`), `lib/extensions/mobile_parity/core_settings_menu_screen.dart`, `more_and_search_screens.dart` | Module-specific settings check | Hides module-specific settings pages (`deals`, `billing`, `taxes`, `payment_methods`, `lead_forms`, `web_forms`, `tickets`, `projects`, `ai`, `inventory`, `automations`) when their owning module is hidden. |
| **AI Assistant, Prompts, Templates, History & Drafts** | `lib/extensions/ai_assistant/ai_assistant_extension.dart`, `ai_assistant_screen.dart`, `ai_history_screen.dart`, `ai_draft_card.dart` | `ModuleSection.ai` + `ModuleSection.quickCreate` | Gates `"Ask AI"`, `AI history`, inline field helper, `"AI Assistant"` record action, contextual prompt chips (`Draft quote`, `Create an invoice`, `Payment reminder`), template sheet items, `_AttachmentPickerSheet` record types, AI history filter chips/items, and draft creation (`AiDraftReviewCard`). |
| **Notifications feed & Reports list/detail** | `lib/app/workspace_tools.dart`, `lib/app/dashboard.dart` | `ModuleSection.notifications`, `reports` (`ModuleSection.any`) | Excludes notifications linking to hidden modules from in-app notifications list; guards Reports index & `ReportScreen` by `reports` and report source module visibility. |

---

## 3. Server Enforcement & Endpoints Changed

- **`EnforceMobileModuleVisibility` middleware (`modules/FlutterAppConnector/app/Http/Middleware/EnforceMobileModuleVisibility.php`):**
  - Pushed to the `api` group; runs **only** on mobile requests (`/api/flutter/v1/*`, `/api/mobile/*`, Passport OAuth client matching `flutter_oauth_id`, or `X-Perfex-Mobile-Capabilities`). Web requests are never affected.
  - Returns HTTP `403` JSON `{ "message": "This section isn't available in the mobile app.", "reason": "module_hidden_in_mobile", "module": "<key>" }` for disabled modules across `/api/resources/{resourceName}`, `/api/mobile/*`, `/api/flutter/v1/*`, contact tabs (`/api/flutter/v1/contacts/{id}/tabs/{section}`), and AI record routes.
- **Manifest & Read Controllers:**
  - `GET /api/mobile/nav` (`NavController`, `NavService`)
  - `GET /api/flutter/v1/bootstrap` (`BootstrapController`)
  - `GET /api/flutter/v1/dashboard` (`MobileReadController`, `DashboardSections`: omits hidden KPIs/revenue hero with `hidden_in_mobile: true, reason: 'module_hidden_in_mobile'`, skips hidden agenda/insight sources)
  - `GET /api/flutter/v1/search` & `GET /api/mobile/search` (`MobileReadController`, `GlobalSearchService`)
  - `GET /api/flutter/v1/notifications` (`MobileReadController` filters hidden resources) & `DeliverPush` (`module_hidden_in_mobile` skip on FCM queue)
  - `GET /api/mobile/settings/menu` (`CoreSettingsMenuService` excludes hidden module settings pages)
  - `GET /api/flutter/v1/contacts/{id}` (`ContactController` filters contact tabs/stats)
  - `GET /api/mobile/schemas/{resource}` (`SchemaService` strips hidden related resources & morph types)
  - `Extensions/AiAssistant` (`AiExtensionConfig`, `AiStatusController`, `AiDraftController`, `AiHistoryController`, `ProposeRecordDraftTool`, `LookupRecordsTool`, `LookupBillingOptionsTool`, `CheckDuplicateTool`) excludes hidden modules from AI tools, lookups, history, and status.
