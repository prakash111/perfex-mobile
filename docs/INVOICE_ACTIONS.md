# Invoice detail actions

The connector evaluates permissions and invoice state through the same models, policies and services as `InvoiceShow`, `ShowsBillingDocument`, `SendDocumentForm` and `InvoicePaymentShow`. Flutter uses the returned actions for display. The routes check access again when staff submit an action.

| Web invoice detail | Flutter |
| --- | --- |
| Edit, send email, mark as sent, cancel, copy, delete | Invoice action bar and overflow menu |
| Send to billing recipients, choose language, include the PDF or invoice attachments, include an e-invoice when allowed | Send invoice dialog |
| Record payment with date, method, reference, notes and optional receipt | Record payment dialog with an idempotency key |
| Edit or delete payment, email receipt, view or download receipt PDF, gateway refund, record an external refund | Payments tab and payment detail |
| View and download invoice PDF, including a chosen language | Authenticated PDF actions |
| View the public invoice | Available only when guest access is enabled for the invoice. Staff can also copy that link. |
| Send an overdue notice, toggle reminders, refresh an unlocked stale exchange rate | Overflow menu |
| Create a credit note from the invoice or apply an available credit | Shown when Credit Notes and the relevant permissions are available. Credit application reuses an idempotency key when retried. |
| Notes, attachments, and related tasks | Detail tabs with note pinning, file visibility, and linked task creation |
| Linked quote, expense or credit note | Related tab for sources the staff member may view |

The web CRM remains the place to review and post Inventory shipments under the read-only Inventory mobile scope. Optional tax transmission consoles are web-only. The invoice send dialog supports the e-invoice attachment option when the CRM exposes it. Device PDF viewing uses the platform viewer.

## Connector and checks

Deploy the matching Flutter App Connector update before distributing the APK. The capability endpoint is `GET /api/flutter/v1/invoices/{invoice}/actions`. The update uses the connector's existing payment request table.

Run the connector tests in the Laravel staging copy with `php8.4 vendor/bin/phpunit modules/FlutterAppConnector/tests/Feature/StaffEndpointsTest.php --filter=test_invoice`. Use the staging application's test configuration. Flutter checks run in GitHub Actions.
