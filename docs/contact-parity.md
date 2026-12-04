# Contact parity audit

The web page is `Contacts/Livewire/ContactShow`. Its form is built from `ContactResource`, extensions registered by enabled CRM modules, and the workspace's custom fields. The PDF in the CRM's `read` directory supplies the mobile layout. It is an example, so none of its sample contact, amounts, or records are used in the app.

## Fields and payload

| Field | Contract in the staff CRM |
| --- | --- |
| First name | `first_name` is required and must be a string. |
| Last name | `last_name` is a nullable string. The resource computes the display name. |
| Email | Nullable string, valid email, unique across contacts except the record being edited. The customer-facing form requires email. |
| Owner | The `user_id` relation defaults to the current staff member in the web form. Existing ownership changes require `contacts.reassign`. |
| Phone and job title | `phone` and `job_title` are nullable strings. |
| Address | `street`, `city`, `state`, and `postal_code` are nullable strings. `country` is nullable and stores a valid ISO alpha-2 code. |
| Locale | A supported locale code or null to inherit the workspace default. Display uses the localized language name. |
| Tags | `tags` is nullable or an array of integer IDs and nonempty names for the customers tag type. Existing IDs link tags, new names are resolved or created on save, and an empty array clears the list. |
| Companies | With Companies enabled, `companies` is a nullable list of company references. Web also offers to create and link a company. Linking and detaching use record permissions. |
| Custom fields | Use the resource's create and update schemas for this installation, including options, required and conditional fields, and server validation. |
| System fields | ID, created and updated timestamps, and module-provided counts are not editable. No built-in Contact status field is defined by `ContactResource`. Portal approval, password and permissions are separate actions. |

## Detail, tabs and actions

- Contact header shows name, email, Contacts back link and contextual actions. The PDF adds a Bookmark shortcut and an Email shortcut. Web header actions include Edit, Delete, Create deal with the contact selected, Portal access, permitted Login as contact, and Customize page.
- Overview shows linked Companies with create and confirmed detach, the Activity timeline with custom messages, Notes with private visibility and edit/delete permissions, Details with editing and map link, and the customer portal summary. The PDF also surfaces linked conversations in Overview and labels activity entry shortcuts. The contact web activity feed stores custom messages, with no distinct call or meeting record type there.
- Tasks lists contact-related tasks and quick add. Sales includes Deals plus sales documents exposed by enabled modules. Billing includes invoices, payments, credit notes and recurring documents when enabled. Support lists contact tickets. Files lists, uploads and deletes attachments and can toggle customer visibility. Conversations shows the contact's permitted threads and inbox account setup. Installed extensions can add sections, including scheduled messages.
- The installed statistics are the web `OutstandingStat`, `PaidThisYearStat`, `OpenDealsStat` and `OpenTicketsStat`. The monetary stats use their respective CRM base currency and authorization rules.
- Portal access includes approve, revoke, send a password setup/reset link, set a password (required when selected, configured password rule, confirmation), customize contact permission grants and restore defaults. The web also offers conditional signed impersonation. Customize page reorders tabs, sections and stats, toggles stat and section visibility, and restores default layout.
- Core API provides resource discovery, create/update field schemas, resource list/search/detail/create/update/delete, and the staff search under `users`. The Flutter connector's existing file download is authenticated and uses the media model's visibility policy. The web's module-specific related sections require additional contact-scoped bindings.

## Mobile bindings and review scope

- Staff Contact details use the licensed connector at `flutter/v1/contacts/{id}`. Requests for data, actions and related records recheck the web policies; the generic API still owns resource saves and deletion. The live connector exposes the new route alongside the existing public bootstrap. There is no database migration for this change.
- Company links, Activity, Notes, Tasks, Deals, Proposals, Estimates, Invoices, Payments, Credit notes, recurring invoices, Tickets, Files and linked Conversations use scoped data. Tabs use paging. Notes include private visibility and pinning. The native layout editor saves the web layout keys.
- File picking and export use the Android and iOS document pickers. The native mobile picker caps buffered documents at 25 MB and applies the CRM's configured upload cap if lower. The header bookmark is stored in the encrypted mobile account cache.
- Opening a conversation thread, connecting a messaging account, editing a recurring invoice, and signing in as a portal contact hand off to the web CRM. Web extension controls beyond the fields, sections and actions listed here still use the web UI.
- The PHP suite `ContactParityTest.php` runs against isolated test data. Flutter widget, screen baseline and connector-fixture integration tests run in GitHub Actions.
