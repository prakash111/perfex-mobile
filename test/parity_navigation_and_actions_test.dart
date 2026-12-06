import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:perfex_mobile/app/inventory.dart';
import 'package:perfex_mobile/app/invoice_actions.dart';
import 'package:perfex_mobile/app/navigation.dart';
import 'package:perfex_mobile/app/theme.dart';
import 'package:perfex_mobile/app/workspace.dart';
import 'package:perfex_mobile/core/session.dart';
import 'package:perfex_mobile/extensions/mobile_parity/billing_items_screen.dart';
import 'package:perfex_mobile/shared/app_scaffold.dart';
import 'package:perfex_mobile/shared/record_action_registry.dart';

class _ParityMockSession extends Session {
  _ParityMockSession() {
    stage = Stage.ready;
    bootstrap = {
      'user': {
        'id': 1,
        'name': 'Alex Admin',
        'email': 'alex@zoomnearby.com',
        'super_admin': true,
      },
      'company_name': 'ZooM CRM',
      'currency': 'INR',
      'timezone': 'Asia/Kolkata',
      'features': {
        'inventory': true,
        'invoice_actions': true,
        'calendar': true,
        'reports': true,
      },
      'menu': [
        {'name': 'leads', 'label': 'Leads', 'icon': 'users'},
        {'name': 'tasks', 'label': 'Tasks', 'icon': 'check-square'},
        {'name': 'invoices', 'label': 'Invoices', 'icon': 'receipt'},
        {'name': 'documents', 'label': 'Documents', 'icon': 'file-text'},
        {'name': 'inventory', 'label': 'Inventory', 'icon': 'archive-box'},
        {'name': 'billing_items', 'label': 'Billing items', 'icon': 'tag'},
      ],
    };
  }

  final List<({String method, String path, Json? data, Json? query})> requests =
      [];
  bool inventoryForbidden = false;
  bool billingForbidden = false;
  bool billingEmpty = false;
  String invoiceStatus = 'unpaid';
  double invoiceAmountDue = 475;
  bool invoiceRecordPaymentAllowed = true;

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
    requests.add((method: method, path: path, data: data, query: query));
    if (path == 'flutter/v1/bootstrap') return bootstrap;

    // Leads list + detail + fields for scroll/search/filter restoration test
    if (path == 'resources/leads' || path == 'flutter/v1/resources/leads') {
      final q = query?['search']?.toString().trim().toLowerCase() ?? '';
      final rows =
          [
                for (var i = 1; i <= 24; i++)
                  {
                    'id': i,
                    'name': 'Lead Alpha $i',
                    'company': 'Acme $i',
                    'status': i.isEven ? 'Qualified' : 'Contacted',
                  },
              ]
              .where(
                (r) =>
                    q.isEmpty || r['name'].toString().toLowerCase().contains(q),
              )
              .toList();
      return {'data': rows, 'next_page': null};
    }
    if (path == 'resources/leads/20' ||
        path == 'flutter/v1/resources/leads/20') {
      return {
        'id': 20,
        'name': 'Lead Alpha 20',
        'company': 'Acme 20',
        'status': 'Qualified',
        'email': 'lead20@acme.test',
      };
    }
    if (path == 'resources/leads/fields' ||
        path == 'flutter/v1/resources/leads/fields') {
      return {'data': <Json>[]};
    }

    // Invoice Actions & Invoice detail
    if (path == 'flutter/v1/invoices/1/actions') {
      return {
        'id': 1,
        'number': 1,
        'formatted_number': 'INV-00001',
        'status': invoiceStatus,
        'status_label': invoiceStatus.toUpperCase(),
        'currency': 'INR',
        'total': 475,
        'formatted_total': '₹475.00',
        'amount_paid': invoiceAmountDue == 0 ? 475 : 0,
        'formatted_amount_paid': invoiceAmountDue == 0 ? '₹475.00' : '₹0.00',
        'amount_due': invoiceAmountDue,
        'formatted_amount_due': '₹${invoiceAmountDue.toStringAsFixed(2)}',
        'payments': <Json>[],
        'emails': <Json>[],
        'view_log': <Json>[],
        'credit_notes': <Json>[],
        'payment_methods': [
          {'id': 1, 'name': 'Bank Transfer'},
        ],
        'actions': {
          'record-payment': invoiceRecordPaymentAllowed,
          'send': true,
          'pdf': true,
          'public-view': true,
          'edit': true,
          'copy': true,
          'mark-as-sent': invoiceStatus == 'draft',
          'cancel': invoiceStatus != 'cancelled',
          'delete': true,
        },
        'permissions': {'view': true, 'edit': true, 'delete': true},
      };
    }

    // Inventory parity endpoints
    if (path.startsWith('mobile/inventory')) {
      if (inventoryForbidden) {
        final req = RequestOptions(path: path);
        throw DioException.badResponse(
          statusCode: 403,
          requestOptions: req,
          response: Response(requestOptions: req, statusCode: 403),
        );
      }
      if (path == 'mobile/inventory/meta') {
        return {
          'available': true,
          'default_warehouse_id': 1,
          'units': ['pcs', 'box', 'kg'],
          'permissions': {
            'view': true,
            'draft': true,
            'post': true,
            'approve': true,
            'manage': true,
            'reverse': true,
          },
          'warehouses': [
            {'id': 1, 'code': 'MAIN', 'name': 'Main Hub', 'active': true},
            {'id': 2, 'code': 'SEC', 'name': 'Secondary Hub', 'active': true},
          ],
          'counts': {
            'warehouses': 2,
            'tracked_items': 1,
            'low_stock': 1,
            'in_transit': 0,
            'awaiting_shipments': 0,
          },
        };
      }
      if (path == 'mobile/inventory/stock') {
        return {
          'data': [
            {
              'item_id': 10,
              'item': 'Steel Valve',
              'sku': 'VAL-10',
              'barcode': '890123',
              'warehouse_id': 1,
              'warehouse': 'Main Hub',
              'bucket': 'available',
              'quantity': '12',
              'unit': 'pcs',
              'reorder_level': '15',
              'is_low_stock': true,
            },
          ],
          'next_page': null,
        };
      }
      if (path == 'mobile/inventory/items') {
        return {
          'data': [
            {
              'id': 10,
              'billing_item_id': 50,
              'name': 'Steel Valve',
              'sku': 'VAL-10',
              'barcode': '890123',
              'unit': 'pcs',
              'active': true,
            },
          ],
          'untracked_billing_items': <Json>[],
          'next_page': null,
        };
      }
      if (path == 'mobile/inventory/operations' && method == 'POST') {
        return {'id': 901};
      }
      if (path == 'mobile/inventory/operations') {
        return {'data': <Json>[], 'next_page': null};
      }
      if (path == 'mobile/inventory/movements') {
        return {
          'data': [
            {
              'id': 1,
              'type': 'adjustment',
              'item': 'Steel Valve',
              'sku': 'VAL-10',
              'warehouse': 'Main Hub',
              'quantity': '12',
              'unit': 'pcs',
              'created_at': '2026-12-06',
            },
          ],
          'next_page': null,
        };
      }
      if (path == 'mobile/inventory/warehouses') {
        return {
          'data': [
            {'id': 1, 'code': 'MAIN', 'name': 'Main Hub', 'active': true},
          ],
        };
      }
      return {'data': <Json>[]};
    }

    // Billing items parity endpoints
    if (path.startsWith('mobile/billing-items')) {
      if (billingForbidden) {
        final req = RequestOptions(path: path);
        throw DioException.badResponse(
          statusCode: 403,
          requestOptions: req,
          response: Response(requestOptions: req, statusCode: 403),
        );
      }
      if (path == 'mobile/billing-items/options') {
        return {
          'currency': 'INR',
          'unit_types': ['pcs', 'box', 'hr'],
          'taxes': [
            {'id': 1, 'name': 'GST 18%', 'rate': 18},
          ],
          'tax_groups': [
            {'id': 2, 'name': 'Standard GST'},
          ],
          'permissions': {
            'view': true,
            'create': true,
            'edit': true,
            'delete': true,
          },
        };
      }
      if (path == 'mobile/billing-items' && method == 'POST') {
        return {
          'data': {'id': 77, ...(data ?? {})},
        };
      }
      if (path == 'mobile/billing-items') {
        return {
          'currency': 'INR',
          'summary': {
            'total': billingEmpty ? 0 : 1,
            'active': billingEmpty ? 0 : 1,
            'inventory_linked': billingEmpty ? 0 : 1,
          },
          'permissions': {
            'view': true,
            'create': true,
            'edit': true,
            'delete': true,
          },
          'data': billingEmpty
              ? <Json>[]
              : [
                  {
                    'id': 50,
                    'name': 'Industrial Widget',
                    'sku': 'WID-100',
                    'type': 'product',
                    'unit_price': 450,
                    'formatted_unit_price': '₹450.00',
                    'unit_type': 'pcs',
                    'is_active': true,
                    'tax_label': 'GST 18%',
                    'taxes': [
                      {'id': 1, 'name': 'GST 18%', 'rate': 18},
                    ],
                    'inventory_tracked': true,
                    'inventory_item_id': 10,
                  },
                ],
          'next_page': null,
        };
      }
    }

    return {'data': <Json>[]};
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Issue 1: AppScaffold, Back Navigation & Restoration', () {
    testWidgets(
      'non-tab-root screen shows 48px Semantic Back button even without stack and falls back to parentRoute',
      (tester) async {
        final router = GoRouter(
          initialLocation: '/inventory',
          routes: [
            GoRoute(
              path: '/more',
              builder: (_, _) => const AppScaffold(
                title: 'More',
                isTabRoot: true,
                body: Center(child: Text('More hub')),
              ),
            ),
            GoRoute(
              path: '/inventory',
              builder: (_, _) => const AppScaffold(
                title: 'Billing items',
                parentRoute: '/more',
                hasInlineSearch: true,
                body: Center(child: Text('Deep linked screen')),
              ),
            ),
          ],
        );

        await tester.pumpWidget(
          MaterialApp.router(
            theme: appTheme(zoomViolet, Brightness.light),
            routerConfig: router,
          ),
        );
        await tester.pumpAndSettle();

        final backBtn = find.byTooltip('Back');
        expect(backBtn, findsOneWidget);
        expect(find.bySemanticsLabel('Back'), findsWidgets);
        final backSize = tester.getSize(backBtn);
        expect(backSize.width, greaterThanOrEqualTo(48));
        expect(backSize.height, greaterThanOrEqualTo(48));

        // Full title visible cleanly
        expect(find.text('Billing items'), findsOneWidget);

        await tester.tap(backBtn);
        await tester.pumpAndSettle();
        expect(find.text('More hub'), findsOneWidget);
      },
    );

    testWidgets(
      'tab roots show no back arrow; system back on Leads returns to Home; Home asks before exiting',
      (tester) async {
        final session = _ParityMockSession();
        final router = GoRouter(
          initialLocation: '/leads',
          routes: [
            StatefulShellRoute.indexedStack(
              builder: (_, _, shell) =>
                  WorkspaceShell(session: session, shell: shell),
              branches: [
                StatefulShellBranch(
                  routes: [
                    GoRoute(
                      path: '/',
                      builder: (_, _) => const AppScaffold(
                        title: 'ZooM CRM',
                        isTabRoot: true,
                        hideAppBar: true,
                        body: Center(child: Text('Home Root')),
                      ),
                    ),
                  ],
                ),
                StatefulShellBranch(
                  routes: [
                    GoRoute(
                      path: '/leads',
                      builder: (_, _) => const AppScaffold(
                        title: 'Leads',
                        isTabRoot: true,
                        inTab: true,
                        body: Center(child: Text('Leads Root')),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ],
        );

        await tester.pumpWidget(
          MaterialApp.router(
            theme: appTheme(zoomViolet, Brightness.light),
            routerConfig: router,
          ),
        );
        await tester.pumpAndSettle();

        expect(find.bySemanticsLabel('Back'), findsNothing);
        expect(find.text('Leads Root'), findsOneWidget);

        // Simulate Android system back from Leads tab -> switches to Home
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.text('Home Root'), findsOneWidget);

        // System back on Home tab -> asks before exiting
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.text('Exit app?'), findsOneWidget);
        expect(find.text('Exit'), findsOneWidget);
      },
    );

    testWidgets(
      'showAppSheet opens above docked bottom nav with drag handle and footer',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: appTheme(zoomViolet, Brightness.light),
            home: Builder(
              builder: (context) => AppScaffold(
                title: 'Inventory',
                parentRoute: '/more',
                inTab: true,
                bottomNavigationBar: DockedWorkspaceNav(
                  selected: 4,
                  taskCount: 0,
                  onTap: (_) {},
                ),
                body: Center(
                  child: FilledButton(
                    onPressed: () {
                      showAppSheet<void>(
                        context: context,
                        builder: (_) => AppSheetFrame(
                          title: 'Filter stock',
                          footer: FilledButton(
                            onPressed: () {},
                            child: const Text('Apply filter'),
                          ),
                          child: const Text('Body option'),
                        ),
                      );
                    },
                    child: const Text('Open filter'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Open filter'));
        await tester.pumpAndSettle();
        expect(find.text('Filter stock'), findsOneWidget);
        expect(find.text('Apply filter'), findsOneWidget);
        // Bottom sheet should sit at very bottom (not obstructed behind nav bar)
        final footerBottom = tester.getBottomLeft(find.text('Apply filter')).dy;
        expect(footerBottom, greaterThan(500));
      },
    );

    testWidgets(
      'Workspace restores scroll offset, search query and filter chip after opening record detail',
      (tester) async {
        final session = _ParityMockSession();
        late GoRouter router;
        router = GoRouter(
          initialLocation: '/leads',
          routes: [
            GoRoute(
              path: '/leads',
              builder: (_, _) =>
                  Workspace(session: session, section: 'leads', inTab: true),
            ),
            GoRoute(
              path: '/resources/:resource/:id',
              builder: (_, state) => Workspace(
                session: session,
                section: state.pathParameters['resource'],
                record: state.pathParameters['id'],
                parentRoute: '/leads',
              ),
            ),
          ],
        );

        await tester.pumpWidget(
          MaterialApp.router(
            theme: appTheme(zoomViolet, Brightness.light),
            routerConfig: router,
          ),
        );
        await tester.pumpAndSettle();

        // Submit search query + apply filter chip + scroll to item 20
        await tester.enterText(find.byType(TextFormField).first, 'Alpha');
        await tester.testTextInput.receiveAction(TextInputAction.search);
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(ChoiceChip, 'Qualified'));
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.text('Lead Alpha 20'),
          100,
          scrollable: find
              .descendant(
                of: find.byKey(const PageStorageKey('workspace-list-leads')),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        // Nudge slightly so the tile clears the top clip edge cleanly.
        await tester.drag(
          find.byKey(const PageStorageKey('workspace-list-leads')),
          const Offset(0, 100),
        );
        await tester.pumpAndSettle();
        expect(find.text('Lead Alpha 20'), findsOneWidget);

        // Open record detail
        await tester.tap(find.text('Lead Alpha 20'));
        await tester.pumpAndSettle();
        expect(find.text('lead20@acme.test'), findsOneWidget);

        // Return to list and verify scroll position, search text & filter restored
        await tester.tap(find.byTooltip('Back'));
        await tester.pumpAndSettle();

        final textField = tester.widget<TextFormField>(
          find.byType(TextFormField).first,
        );
        expect(textField.initialValue, 'Alpha');
        final restoredList = tester.widget<ListView>(
          find.byKey(const PageStorageKey('workspace-list-leads')),
        );
        expect(restoredList.controller!.offset, greaterThan(0));
        expect(find.text('Lead Alpha 20'), findsOneWidget);

        // Jump back to top of list to verify the Qualified filter chip is still selected
        restoredList.controller!.jumpTo(0);
        await tester.pumpAndSettle();
        final chip = tester.widget<ChoiceChip>(
          find.widgetWithText(ChoiceChip, 'Qualified'),
        );
        expect(chip.selected, isTrue);
      },
    );
  });

  group('Issue 2: Single RecordActionRegistry & Invoice Display', () {
    void noop() {}

    ResolvedRecordActions callResolveInvoice({
      required Json row,
      required Json details,
      List<RecordActionDef> extras = const [],
    }) => RecordActionRegistry.resolveInvoice(
      row: row,
      details: details,
      onRecordPayment: noop,
      onSend: noop,
      onEdit: noop,
      onMarkAsSent: noop,
      onSendOverdueNotice: noop,
      onCancel: noop,
      onCopy: noop,
      onCopyToCredit: noop,
      onApplyCredit: noop,
      onViewPdf: noop,
      onDownloadPdf: noop,
      onPdfIn: noop,
      onViewPublic: noop,
      onCopyPublic: noop,
      onRefreshRate: noop,
      onToggleReminders: noop,
      onDelete: noop,
      appBarExtras: extras,
    );

    test(
      'resolveInvoice enables Record payment on draft/unpaid, disables on paid & cancelled with reason, and deduplicates IDs',
      () {
        for (final status in ['paid', 'cancelled']) {
          final due = status == 'paid' ? 0 : 100;
          final resolved = callResolveInvoice(
            row: {'status': status, 'amount_due': due},
            details: {
              'status': status,
              'amount_due': due,
              'actions': {'record-payment': false, 'send': true, 'edit': true},
            },
          );
          expect(resolved.primaryFooter?.id, 'record-payment');
          expect(resolved.primaryFooter?.enabled, isFalse);
          expect(resolved.primaryFooter?.disabledReason, isNotEmpty);
          expect(
            resolved.allIds.toSet().length,
            resolved.allIds.length,
            reason: 'Zero duplicates allowed',
          );
        }

        // Draft with amount_due > 0 allows Record payment (CRM web issues draft on payment)
        final draft = callResolveInvoice(
          row: {'status': 'draft', 'amount_due': 475},
          details: {
            'status': 'draft',
            'amount_due': 475,
            'actions': {'record-payment': true, 'send': true, 'edit': true},
          },
        );
        expect(draft.primaryFooter?.id, 'record-payment');
        expect(draft.primaryFooter?.enabled, isTrue);

        // Unpaid with amount_due > 0 puts record-payment ONLY in primaryFooter
        final active = callResolveInvoice(
          row: {'status': 'unpaid', 'amount_due': 475},
          details: {
            'status': 'unpaid',
            'amount_due': 475,
            'actions': {
              'record-payment': true,
              'send': true,
              'edit': true,
              'pdf': true,
              'delete': true,
            },
          },
          extras: [
            RecordActionDef(
              id: 'payment', // synonym duplicate!
              label: 'Record Payment',
              icon: Icons.payments_outlined,
              placement: RecordActionPlacement.overflowMenu,
              onTap: noop,
            ),
          ],
        );
        expect(active.primaryFooter?.id, 'record-payment');
        expect(active.secondaryFooter?.id, 'send');
        expect(
          active.overflowActions.where((a) => a.id == 'record-payment'),
          isEmpty,
        );
        expect(active.allIds.toSet().length, active.allIds.length);
      },
    );

    testWidgets(
      'Invoice detail renders INV-00001 and ₹475.00, single Record payment footer, single menu, no "Workflow Actions" or "Actions" button',
      (tester) async {
        final session = _ParityMockSession();
        await tester.pumpWidget(
          MaterialApp(
            theme: appTheme(zoomViolet, Brightness.light),
            home: AppScaffold(
              title: 'Invoices',
              parentRoute: '/invoices',
              body: InvoiceActions(
                session: session,
                id: '1',
                edit: () {},
                reload: () {},
                builder: (invoice) => RecordDetail(
                  resource: 'invoices',
                  row: const {
                    'id': 1,
                    'number': 1,
                    'formatted_number': 'INV-00001',
                    'status': 'unpaid',
                    'total': 475,
                    'formatted_total': '₹475.00',
                    'currency': 'INR',
                    'customer': 'Acme Corp',
                  },
                  onEdit: () {},
                  onReload: () {},
                  session: session,
                  invoice: invoice,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Formatted number & currency with 2 decimals
        expect(find.textContaining('INV-00001'), findsWidgets);
        expect(find.text('₹475.00'), findsWidgets);
        // Header metric shows formatted number, NOT bare '1'
        expect(find.text('1'), findsNothing);

        // Footer shows Record payment once + Send invoice once, no separate Actions button
        expect(find.text('Record payment'), findsOneWidget);
        expect(find.text('Send invoice'), findsOneWidget);
        expect(find.text('Actions'), findsNothing);
        expect(find.textContaining('Workflow Actions'), findsNothing);

        // Overflow menu has "Invoice actions" tooltip and does NOT duplicate Record payment
        await tester.tap(find.byTooltip('Invoice actions'));
        await tester.pumpAndSettle();
        expect(find.text('Record payment'), findsOneWidget);
        expect(find.text('Record Payment'), findsNothing);
        expect(find.text('Edit invoice'), findsOneWidget);
      },
    );
  });

  group('Issue 3: Inventory & Billing Items Parity', () {
    testWidgets(
      'InventoryView shows full tabs, barcode fallback, adjustment wizard & 403 handling',
      (tester) async {
        final session = _ParityMockSession();
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          const MethodChannel('zoomcrm/barcode'),
          (_) async => throw MissingPluginException('no camera plugin in test'),
        );
        addTearDown(
          () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            const MethodChannel('zoomcrm/barcode'),
            null,
          ),
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: appTheme(zoomViolet, Brightness.light),
            home: InventoryView(session: session),
          ),
        );
        await tester.pumpAndSettle();

        // All 6 web parity tabs rendered
        expect(find.text('Stock'), findsOneWidget);
        expect(find.text('Movements'), findsOneWidget);
        expect(find.text('Operations'), findsOneWidget);
        expect(find.text('Items'), findsOneWidget);
        expect(find.text('Warehouses'), findsOneWidget);
        expect(find.text('Cycle count'), findsOneWidget);

        // Stock item displays SKU, low stock badge & qty
        expect(find.text('Steel Valve'), findsOneWidget);
        expect(find.textContaining('VAL-10'), findsWidgets);

        // Barcode scan gracefully opens manual barcode sheet when camera channel missing
        await tester.tap(find.byTooltip('Scan barcode'));
        await tester.pumpAndSettle();
        expect(find.text('Scan or enter barcode'), findsOneWidget);
        await tester.enterText(find.byType(TextField).last, 'VAL-10');
        await tester.tap(find.text('Lookup'));
        await tester.pumpAndSettle();

        // Switch to Operations (empty state shows OrbitArtwork, so pump fixed duration)
        await tester.tap(find.text('Operations'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.text('New operation'), findsWidgets);
        await tester.tap(find.text('New operation').first);
        await tester.pumpAndSettle();
        expect(find.text('New stock operation'), findsOneWidget);
        expect(find.text('Operation type'), findsOneWidget);
        await tester.tap(find.byTooltip('Back').last);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        // 403 permission-denied state
        session.inventoryForbidden = true;
        await tester.pumpWidget(
          MaterialApp(
            key: const ValueKey('app-inv-403'),
            theme: appTheme(zoomViolet, Brightness.light),
            home: InventoryView(
              key: const ValueKey('inv-403'),
              session: session,
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.text('Access restricted'), findsOneWidget);
        expect(find.textContaining('warehouse access'), findsOneWidget);
      },
    );

    testWidgets(
      'BillingItemsScreen covers loaded, empty, 403, wizard >6 fields and dirty discard confirm',
      (tester) async {
        final session = _ParityMockSession();

        // Loaded state
        await tester.pumpWidget(
          MaterialApp(
            theme: appTheme(zoomViolet, Brightness.light),
            home: BillingItemsScreen(
              key: const ValueKey('billing-loaded'),
              session: session,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Industrial Widget'), findsOneWidget);
        expect(find.text('₹450.00'), findsWidgets);
        expect(find.textContaining('WID-100'), findsWidgets);
        expect(find.textContaining('GST 18%'), findsWidgets);

        // Open Create wizard (>6 fields -> multi-step), enter text, try Back -> confirm discard
        await tester.tap(find.text('Add item'));
        await tester.pumpAndSettle();
        expect(find.text('Step 1 · Basic Info'), findsOneWidget);
        await tester.enterText(find.byType(TextFormField).first, 'New Bolt');
        await tester.tap(find.byTooltip('Back').last);
        await tester.pumpAndSettle();
        expect(find.text('Discard changes?'), findsOneWidget);
        await tester.tap(find.text('Discard'));
        await tester.pumpAndSettle();

        // Empty state + 403 restricted state (StatePanel embeds animated OrbitArtwork)
        session.billingEmpty = true;
        await tester.pumpWidget(
          MaterialApp(
            theme: appTheme(zoomViolet, Brightness.light),
            home: BillingItemsScreen(
              key: const ValueKey('billing-empty'),
              session: session,
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.text('No billing items yet'), findsOneWidget);

        session.billingForbidden = true;
        await tester.pumpWidget(
          MaterialApp(
            theme: appTheme(zoomViolet, Brightness.light),
            home: BillingItemsScreen(
              key: const ValueKey('billing-403'),
              session: session,
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.text('Access restricted'), findsOneWidget);
        expect(
          find.textContaining('permission to view billing items'),
          findsOneWidget,
        );
      },
    );
  });
}
