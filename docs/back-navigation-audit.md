# Back Navigation & Routing Audit (`perfex-mobile`)

Audit of every route in [lib/main.dart](file:///home/zoomnearby-crm/perfex-mobile/lib/main.dart), [lib/app/workspace.dart](file:///home/zoomnearby-crm/perfex-mobile/lib/app/workspace.dart), [lib/extensions/mobile_parity/mobile_parity_extension.dart](file:///home/zoomnearby-crm/perfex-mobile/lib/extensions/mobile_parity/mobile_parity_extension.dart), and [lib/extensions/ai_assistant/ai_assistant_extension.dart](file:///home/zoomnearby-crm/perfex-mobile/lib/extensions/ai_assistant/ai_assistant_extension.dart), plus target architecture with a shared `AppScaffold` / `AppBar`, root-aware navigation under `More`, system back handling, scroll/filter state preservation, and unsaved-change confirmation.

## Root Causes Found

1. **`openParityModule` bypassed `/more/:section`**: In `lib/extensions/mobile_parity/more_and_search_screens.dart`, tapping menu modules (`inventory`, `billing_items`, `deals`, `contacts`, `companies`, `projects`, `tickets`, `documents`, `credit_notes`, `knowledge_articles`, `calendar`, `reports`, etc.) called `context.go('/$encoded')`. That jumped to the top-level `GoRoute(path: '/:section')` outside `StatefulShellRoute`, clearing the navigation stack (`Navigator.of(context).canPop() == false`) and hiding the docked bottom navigation bar.
2. **`Workspace` `AppBar` only set a leading back control for `record != null` or `contacts`**: In `lib/app/workspace.dart`, `leading: record != null && Navigator.of(context).canPop() ? const BackButton() : null` omitted the back arrow whenever `record == null` on non-tab-root screens (e.g., `/inventory`, `/billing_items`, `/more/:section` when deep-linked or switched via `context.go`), causing the screen title to sit at the left edge with NO back arrow.
3. **Extension routes sat outside `/more`**: `/ext/parity/*` (`payments`, `users`, `automations`, `onboarding`, `profile`, `inbox`, `schema`) and `/ext/ai*` were registered only at top-level `GoRouter`, so navigating from `More` hid the docked bottom nav bar and lost the highlighted `More` tab.
4. **No tab-root system back guard**: Pressing hardware/system Back on `Leads`, `Tasks`, `Invoices`, or `More` exited or failed to return to `Home`, and pressing Back on `Home` had no confirmation dialog before exit/minimize.
5. **Modal sheets omitted `useRootNavigator: true`**: `WorkspaceSwitcherSheet`, `GlobalQuickCreateSheet`, schema sheets, and statement/workflow sheets rendered inside the shell navigator instead of the root overlay, clipping controls behind `DockedWorkspaceNav`.
6. **AppBar truncation & duplicate Search / Add actions**: `appBarTheme.titleTextStyle.fontSize: 24` paired with up to 4 trailing `SquareIcon`s caused titles like `"Billing items"` to truncate (`"Billing ite…"`), even though list screens already had an inline search box.
7. **List scroll/search/filter loss on detail return**: Returning from detail could recreate state or lose scroll offset unless `ScrollController` / `PageStorageKey` and search/filter state are preserved per section.

## Route-by-Route Audit Table

| Route Pattern | Tab Root? | Current Back Arrow | Target Back Arrow (`AppScaffold`) | System Back Behavior | Edge Swipe | Fallback Parent Route (`parentRoute`) | Bottom Nav Visible & Active Tab |
|---|---|---|---|---|---|---|---|
| `/splash` | Auth flow | None | None | System default | No | None | Hidden |
| `/server` | Auth flow | None | None | System default | No | None | Hidden |
| `/auth` | Auth flow | None | None | Confirm exit if needed | No | None | Hidden |
| `/forgot-password` | Auth flow | Yes (`c.pop()` / `c.go('/auth')`) | Yes (Semantic `Back`, 48px) | Pop to `/auth` or fallback `/auth` | Yes (`EdgeBack`) | `/auth` | Hidden |
| `/push` | Onboarding/Auth | None | None | Defer/skip prompt | No | `/` | Hidden |
| `/` (`dashboard`) | **Yes (`Home`)** | None | **None** | Confirm exit / minimize app | No | `null` (tab root) | Visible (`Home`) |
| `/leads` | **Yes (`Leads`)** | None | **None** | Switch to `Home` (`/`) | No | `null` (tab root) | Visible (`Leads`) |
| `/tasks` | **Yes (`Tasks`)** | None | **None** | Switch to `Home` (`/`) | No | `null` (tab root) | Visible (`Tasks`) |
| `/invoices` | **Yes (`Invoices`)** | None | **None** | Switch to `Home` (`/`) | No | `null` (tab root) | Visible (`Invoices`) |
| `/more` | **Yes (`More`)** | None | **None** | Switch to `Home` (`/`) | No | `null` (tab root) | Visible (`More`) |
| `/more/:section` (deals, contacts, companies, projects, tickets, expenses, documents, credit_notes, knowledge_articles, billing_items, inventory, calendar, reports, settings, inbox, ai, etc.) | No | Only if `canPop` on record | **Always Yes** (48px `"Back"` button) | Pop stack or fallback to `/more` | Yes (`EdgeBack` / fallback swipe) | `/more` | **Visible (`More` selected)** |
| `/more/ext/parity/:sub` (payments, users, automations, onboarding, profile, inbox, schema, search) | No | Varied by `AppBar` | **Always Yes** via `AppScaffold` | Pop stack or fallback to `/more` | Yes (`EdgeBack`) | `/more` (or module list for detail) | **Visible (`More` selected)** |
| `/resources/:resource/:id` (record detail from tab, More child, deep link, notification) | No | Only if `canPop()` | **Always Yes** via `AppScaffold` | Pop stack or fallback to `/resources_list` or `/more/$resource` or tab root (`/$resource` for leads/tasks/invoices) | Yes (`EdgeBack`) | Resource list route (`/leads`, `/tasks`, `/invoices`, or `/more/$resource`) | Hidden if pushed full-screen over shell OR stays above safely; bottom bar hidden on forms/sheets |
| `/report/:id` | No | `workspace_tools` custom | **Yes** via `AppScaffold` | Pop to `/more/reports` or `/` | Yes (`EdgeBack`) | `/more/reports` | Visible under `/more/report/:id` or full pushed |
| `/ext/parity/payments`, `/ext/parity/users`, `/ext/parity/automations`, `/ext/parity/onboarding`, `/ext/parity/profile`, `/ext/parity/inbox`, `/ext/parity/schema`, `/ext/parity/search` | No (deep-link alias) | Inconsistent / none on deep link | **Always Yes** (`parentRoute: '/more'`) | Pop stack or `context.go('/more')` | Yes (`EdgeBack`) | `/more` | When opened from More, routed to `/more/ext/parity/...` (bar visible, `More` selected) |
| `/ext/ai`, `/ext/ai/history` | No | Pop only | **Always Yes** (`parentRoute: '/more'`) | Pop stack or `context.go('/more')` | Yes (`EdgeBack`) | `/more` (`/ext/ai` for history) | Visible when opened inside `/more/ai`; deep link uses `parentRoute: '/more'` |
| `/:section` (deep-link / direct alias for `/inventory`, `/billing_items`, `/deals`, `/calendar`, `/reports`, `/settings`, `/notifications`, `/search`, `/ai`) | No | Missing when `record == null` & `!canPop` | **Always Yes** (`parentRoute: section == 'search' \|\| section == 'notifications' ? '/' : '/more'`) | Pop stack or `context.go(parentRoute)` | Yes (`EdgeBack`) | `/` for search/notifications, `/more` for all other sections | Deep link works safely without exiting app |
| Wizards / Record Forms (`RecordForm`, `UserFormWizard`, `AutomationWizardScreen`, `SchemaRecordFormWizard`, `CreateInventoryOperationWizard`) | No (Modal/Wizard) | Custom Back / Cancel | **Always Yes** with unsaved-edits confirm dialog | Prompt `"Discard unsaved changes?"` if dirty | Disabled when dirty (intercepted by `PopScope`) | Declared parent route | **Hidden** (bottom nav hidden during wizards/forms) |
| Modal Bottom Sheets (`WorkspaceSwitcherSheet`, `GlobalQuickCreateSheet`, `RecordPaymentSheet`, Invoice action sheets, Pickers, Statement sheet) | Overlay sheet | Close button + drag handle | N/A (`useRootNavigator: true`) | Dismiss sheet (or prompt if unsaved edit) | Drag down to dismiss | Underlying route | **Covers bottom nav** (`useRootNavigator: true`, top radius `30`, drag handle, `SafeArea` footer) |

## Target Implementation Requirements

1. **ONE shared `AppScaffold` & `AppTopBar`** (`lib/shared/app_scaffold.dart`):
   - Tab roots (`['dashboard', 'leads', 'tasks', 'invoices', 'more']` when `isTabRoot: true`) show NO back arrow and wrap in `PopScope`:
     - Non-Home tab root system Back calls `onNavigateHome` (`context.go('/')`).
     - Home tab root system Back prompts `"Exit ZoomCRM?"` before `SystemNavigator.pop()`.
   - Non-tab-root screens ALWAYS show a 48x48px semantic `"Back"` icon button when `context.canPop()` OR `parentRoute != null`. Pressing Back pops if `context.canPop()`, otherwise navigates to `parentRoute` (`context.go(parentRoute!)`), never exiting the app.
   - `AppTopBar` allocates title priority with `maxLines: 1`, `overflow: TextOverflow.ellipsis`, responsive title sizing so `"Billing items"` and `"AI Assistant"` never clip prematurely, hides the redundant AppBar `Search` icon when `hasInlineSearch: true`, and visually distinguishes module `+ Add` (`FilledButton.tonalIcon` / FAB) from global Quick Create (`⊕`).
2. **State Preservation**:
   - Preserve `ScrollController` + `PageStorageKey` + active `search` + `filter` + `page` state in `Workspace` lists and parity module screens when pushing/popping detail views.
3. **All `More`-originated navigation stays under `/more`**:
   - Clicking any item in `More` (including `inventory`, `billing_items`, `payments`, `users`, `automations`, `onboarding`, `profile`, `inbox`, `reports`, `calendar`, etc.) navigates inside `/more/...` so `More` remains selected in `DockedWorkspaceNav` and the bottom bar remains visible.
