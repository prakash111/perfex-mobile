# Quote & Documents Parity Audit (`create?type=quote`)

> **Status**: Implemented & Verified (Mirror — canonical specification in CRM repo [`docs/quote-parity.md`](file:///home/zoomnearby-crm/htdocs/crm.zoomnearby.com/docs/quote-parity.md))

See the full CRM core audit & gap table in [`crm.zoomnearby.com/docs/quote-parity.md`](file:///home/zoomnearby-crm/htdocs/crm.zoomnearby.com/docs/quote-parity.md).

## Flutter Entry Points & Parity Targets
1. **Documents List (`More → Documents`)**: Type picker on `+` (`Quote` first, then other creatable `DocumentType`s from server), `Quotes` quick chip & type/status/date/customer/agent filters, infinite scroll, per-currency aggregate summary, swipe/long-press actions.
2. **Dashboard Quick Actions & Global `+` Menu**: `Quote` tile / entry when user has `documents.create`.
3. **Entity Detail `"Create quote"`**: Available on Company, Contact, Lead, Deal, and Project detail screens; locks & prefills linked record, customer/address/currency, and copies Deal line items/value when launched from a Deal.
4. **AI Assistant `"Draft quote"`**: Draft opens prefilled inside the 5-step Quote Wizard for user review/confirmation (never auto-creates without confirmation).
5. **5-Step Quote Wizard (`QuoteWizardScreen` on `rootNavigatorKey`, bottom nav hidden)**:
   - Step 1: Customer (`company`/`contact`/`lead` searchable picker, Bill to, address lines, city, state, ZIP, searchable country, contact person, `"Reset from record"`, lock when entity-linked)
   - Step 2: Details (`formatted_number` preview, reference/PO no, issue date & valid-until date `"6 Dec 2026"` synced with payment terms, searchable currency, sale agent, Deal/Project link pickers, custom fields)
   - Step 3: Items (`LineItem` cards, unit/qty/price/discount/taxes, `"Pick from catalog"` for billing items & inventory, selectable toggle when `estimate`, swipe delete, live `computeInvoiceDocumentTotals` matching server)
   - Step 4: Content & Terms (`RichTextField` for `content`, `customer_notes`, `terms`, insert saved terms/template, attachments, preserving unknown ProseMirror content blocks read-only)
   - Step 5: Review (summary card with Edit shortcuts, `"Save"`, split `"Save as draft"` & `"Save and send"` dialog matching web send options).
6. **Quote Detail (`DocumentDetailScreen`)**: Formatted number (`Q-DRAFT`, `Q-00001`), status chip with icon, tabs (`Overview`, `Items`, `Signatures`, `Notes`, `Files`, `Activity`), single deduplicated action registry showing disallowed actions disabled with exact web reason.
