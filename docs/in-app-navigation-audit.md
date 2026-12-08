# In-App Navigation & External Launch Audit

> Written before implementation changes under Part 4 ("Nothing opens outside the Flutter app").  
> Verified across `/home/zoomnearby-crm/perfex-mobile/lib/`, `android/`, and `ios/`.

---

## 1. Inventory of External Launch / Web Escape Points Found

| # | Current Location | Current Implementation | Target / Behavior | Replacement in This Task |
|---|---|---|---|---|
| 1 | `lib/app/auth.dart:119-122` (`_MobileAppState` forgot password) | `launchUrl(url, mode: LaunchMode.externalApplication)` for `forgot_password_url` / `/admin/forgot-password` | Opens password reset page in Chrome/Safari | Route through `AppLinkOpener.openWeb()` -> host-locked unauthenticated `InAppWebScreen` |
| 2 | `lib/app/contact.dart:104-110, 499, 1014, 1107, 1122, 1132` (`openLink`) | `launchUrl(url, mode: LaunchMode.externalApplication)` for `impersonate_url`, `?tab=billing`, `/admin/inbox?conversation_id=...`, `?tab=conversations`, `connect_url` | Leaves app for Chrome/Safari on `/admin/...` pages | Route through `AppLinkOpener.openCrmPath()` -> authenticated `InAppWebScreen` with single-use SSO login token |
| 3 | `lib/app/contact.dart:852-858` (`Open in maps`) | Direct `launchUrl(Uri.https('www.google.com', '/maps/search/', ...), mode: LaunchMode.externalApplication)` | Opens external Google Maps by URL | Keep allowed maps/directions OS handoff routed **exclusively** through `AppLinkOpener.openMaps(address)` |
| 4 | `lib/app/contact.dart:152-157` (`mailto:`) | Direct `launchUrl(Uri(scheme: 'mailto', path: email))` | Opens OS mail composer | Keep allowed `mailto:` OS handoff routed **exclusively** through `AppLinkOpener.openExternalScheme(...)` |
| 5 | `lib/app/workspace.dart:1296-1312` (`openInvoice`) | `launchUrl('${session.server}/admin/invoices/$id[/pdf]', mode: LaunchMode.externalApplication)` | Leaves app for browser | If `pdf: true`, download authenticated PDF bytes -> `InAppFileViewerScreen`; else `AppLinkOpener.openCrmPath('/admin/invoices/$id')` (`InAppWebScreen`) |
| 6 | `lib/app/workspace.dart:2199-2215` (`onViewPdf`) | `launchUrl('${session.server}/api/mobile/$seg/$recordId/actions/pdf', mode: LaunchMode.externalApplication)` | Unauthenticated browser hit (even fails session check or leaves app) | Download authenticated PDF via `Session` -> `InAppFileViewerScreen` (with in-app Share / Save / Print) |
| 7 | `lib/app/invoice_actions.dart:315-320` + `MainActivity.kt:37` (`preview` method channel) | Downloads PDF bytes, calls `_documents.invokeMethod('preview')`, which on Android fires `Intent(Intent.ACTION_VIEW)` launching an external PDF app | Leaves Flutter app on Android | Open downloaded bytes directly in `InAppFileViewerScreen`; remove `ACTION_VIEW` external launch from `MainActivity.kt` `'preview'` |
| 8 | `lib/app/invoice_actions.dart:411` (`publicLink`) | `launchUrl(url, mode: LaunchMode.externalApplication)` for invoice `public_url` | Leaves app to browser | Open `public_url` via `AppLinkOpener.openUrl()` inside `InAppWebScreen` |
| 9 | `lib/app/documents_screen.dart:848-866` (`_openPdf`) | Fallback calls `launchUrl('/api/mobile/documents/$id/actions/pdf', mode: LaunchMode.externalApplication)` | Leaves app to browser | Fetch authenticated PDF via `Session` -> `InAppFileViewerScreen` (Save / Share / Print inside viewer) |
| 10 | `lib/extensions/mobile_parity/payments_screens.dart:136, 385-390` (`View receipt`, `_openReceiptPdf`) | `launchUrl('/api/mobile/payments/$id/receipt', mode: LaunchMode.externalApplication)` | Unauthenticated browser launch leaving app | Download authenticated receipt PDF via `Session` -> `InAppFileViewerScreen` |
| 11 | `lib/extensions/mobile_parity/automations_screens.dart:244, 334-342` (`Edit on web`) | Shows `"Edit on web"` button with `launchUrl(edit_on_web_url, mode: LaunchMode.externalApplication)` | `"Edit on web"` badge & external launch | Remove `"Edit on web"` phrasing/external launch; open in `InAppWebScreen` as `"Edit Workflow"` (full-screen authenticated web editor inside app) |
| 12 | `lib/extensions/mobile_parity/p2_collaboration_and_modules.dart:602, 693` (Statements PDF & workflow PDF) | `launchUrl('/api/mobile/statements/...' / '/api/mobile/.../pdf', mode: LaunchMode.externalApplication)` | Leaves app to browser | Fetch authenticated PDF bytes via `Session` -> `InAppFileViewerScreen` |
| 13 | `lib/extensions/mobile_parity/more_and_search_screens.dart:754-802` (`Desktop / Web Only`) | Displays disabled cards with `"Desktop / Web Only"` + `"Web"` pills (`Web Forms`, `Roles & Permissions Matrix`, `Privacy & GDPR Requests`) | Dead-end non-tappable items claiming web-only | Remove `"Desktop / Web Only"` list completely; Core settings menu exposes interactive entries directly in `More → Settings` opening inside `InAppWebScreen` |
| 14 | `lib/main.dart` / `lib/app/push.dart` | Deep links / push notifications pointing to `/admin/*` or `/settings/*` fall into `GoRouter` `errorBuilder` (`"Could not open this page"`) | Navigation error screen | Register `/web`, `/admin/:path(.*)`, `/settings`, `/settings/:key` routes resolving via `InAppWebScreen` / `MoreSettingsScreen` |

---

## 2. Central `AppLinkOpener`, Host Allow-List & Exception Policy

All link/file navigation must go through `AppLinkOpener` (`lib/shared/app_link_opener.dart`):

1. **Authenticated CRM paths (`/admin/...`, same-origin `https://<crm-host>/...`):**
   - Opened in `InAppWebScreen` (pushed onto root navigator, hides bottom bar, shows loading indicator, Back/Reload toolbar, error + Retry + Go Back panel).
   - Requests a short-lived (~60s) single-use token from `POST flutter/v1/webview/session` bound to `(user_id, device_id, target_path)`, loading `/flutter/webview/login?token=...`.
   - Navigation inside the WebView enforces a **host allow-list**: CRM host only stays in the authenticated session; navigating to a disallowed external host intercepts and shows an in-app confirmation modal before opening an unauthenticated secondary `InAppWebScreen`; `file://` and `intent://` schemes are always blocked.
2. **File/PDF/Image/Text previews:**
   - Opened via `InAppFileViewerScreen` (`lib/shared/in_app_file_viewer.dart`):
     - PDF: rendered page-by-page inside Flutter using native platform bitmap renderer (`PdfRenderer` on Android via `zoomcrm/documents` `'renderPdfPage'`, `PDFDocument` on iOS) with zoom/pan, page indicator (`1 / N`), error retry, plus **Save** (OS storage picker), **Print**, and **Share** (OS share sheet) actions.
     - Images (`png`, `jpg`, `jpeg`, `gif`, `webp`, `bmp`): `InteractiveViewer` + `Image.memory`.
     - Text/JSON/CSV: scrollable selectable text card.
3. **Allowed Intentional OS Handoffs (User-Tapped Only, Inside `AppLinkOpener`):**
   - `tel:`, `mailto:`, `sms:` -> delegated via `url_launcher` only after explicit user tap.
   - Maps/directions (`geo:` or explicit `AppLinkOpener.openMaps(address)`).
   - Native OS Share / Save-to-Files sheet (`zoomcrm/documents` `'save'` / `'share'`, `PrintManager`).
4. **External `http(s)` Links Inside Records / Emails:**
   - Prompt user with host confirmation dialog (`"Open link in app?"` showing destination host); on confirm, open inside unauthenticated `InAppWebScreen` (`External` mode, stripped of CRM session cookies/token), never leaving the app.
5. **Documented Platform OAuth Exception:**
   - `flutter_appauth` (`13.1.0` in `pubspec.yaml`, used by external IdP OIDC providers when enabled) uses OS Custom Tabs / `ASWebAuthenticationSession` as mandated by OAuth 2.0 / RFC 8252 (`flutter_appauth` does not use `url_launcher` and is exempt by browser-engine security standard when IdP OIDC is active).

---

## 3. Enforcement (CI Static Guard)

- Add `test/no_external_http_launch_lint_test.dart`: scans all `.dart` files under `lib/` and fails if `launchUrl`, `launchUrlString`, `canLaunchUrl`, or `LaunchMode.externalApplication` appears outside `lib/shared/app_link_opener.dart`. Also fails if `"Desktop / Web Only"` or `"Edit on web"` appears in UI code.
