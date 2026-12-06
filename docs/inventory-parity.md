# Inventory & Billing Items Parity Audit (`crm.zoomnearby.com` vs `perfex-mobile`)

Audited directly against Perfex Next server code in `modules/Inventory/` and `modules/Billing/` and Flutter app code in `lib/app/inventory.dart`, `lib/extensions/mobile_parity/`, and `modules/FlutterAppConnector/`.

(Mirrored from CRM repository [docs/inventory-parity.md](file:///home/zoomnearby-crm/htdocs/crm.zoomnearby.com/docs/inventory-parity.md) for cross-repo reference.)

- Full audit table covers: Inventory Stock On-Hand + KPIs, Low-Stock Alerts, Movements Ledger, Tracked Items Master + Billing Link, Warehouses + Default/Deactivate Guards, Warehouse Staff Access, Operations (`opening`, `receipt`, `issue`, `transfer`, `count`, `adjustment`, `shipment`, `return`, `reversal`) + Dispatch/Receive/Resolve/Reverse workflows, Cycle Counts, Barcode/SKU Search + Scan, CSV Export, Billing Items CRUD/Filters/Sorts/Tax & Tax Group assignment + Inventory link, and explicit web-only deferrals (`Purchase Orders`, `Batches`, `Serials`, `Cost Valuation` — not present in core web CRM; `CSV Bulk Import` / `License Activation` — desktop admin).
