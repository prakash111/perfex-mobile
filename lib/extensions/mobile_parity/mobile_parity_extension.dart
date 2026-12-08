import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/documents_screen.dart';
import '../../core/extension_registry.dart';
import '../../data/repository.dart';
import '../../shared/in_app_web_screen.dart';
import 'automations_screens.dart';
import 'billing_items_screen.dart';
import 'core_settings_menu_screen.dart';
import 'mobile_parity_client.dart';
import 'more_and_search_screens.dart';
import 'onboarding_screens.dart';
import 'p2_collaboration_and_modules.dart';
import 'payments_screens.dart';
import 'profile_workspace_screen.dart';
import 'schema_module_screen.dart';
import 'settings_screen.dart';
import 'users_screens.dart';

const _collabResources = {
  'leads',
  'deals',
  'contacts',
  'companies',
  'projects',
  'tasks',
  'tickets',
  'documents',
  'invoices',
  'credit_notes',
  'expenses',
};

const _workflowResources = {
  'leads',
  'deals',
  'tasks',
  'invoices',
  'documents',
  'expenses',
  'contacts',
  'companies',
};

void registerMobileParityExtension() {
  AppExtensionRegistry.instance.register(
    AppExtension(
      id: 'mobile_parity',
      isEnabled: (session) =>
          MobileParityState.instance.isExtensionEnabled(session),
      onSessionChanged: (session) async {
        await MobileParityState.instance.sync(session, refresh: true);
        if (MobileParityState.instance.settingsPages.any(
          (p) => p['key'] == 'billing',
        )) {
          await MobileParityState.instance.loadBillingSettings(
            session,
            refresh: true,
          );
        }
        AppExtensionRegistry.instance.notifyChanged();
        final creatable = MobileParityState.instance
            .resolvedQuickCreateItems(session)
            .map((e) => e['key']?.toString() ?? '')
            .where(
              (k) => const {
                'leads',
                'deals',
                'tasks',
                'expenses',
                'invoices',
                'contacts',
                'companies',
                'tickets',
                'projects',
              }.contains(k),
            );
        if (creatable.isNotEmpty) {
          unawaited(
            GenericResourceRepository.prefetchCreateSchemas(
              CrmRepository(session),
              creatable,
            ),
          );
        }
      },
      routes: [
        ExtensionRoute(
          path: '/ext/parity/documents',
          builder: (context, session, uri, params) => DocumentsScreen(
            session: session,
            initialType: uri.queryParameters['type'],
            inTab: false,
          ),
        ),
        ExtensionRoute(
          path: '/ext/parity/payments',
          builder: (context, session, uri, params) => PaymentsListScreen(
            session: session,
            initialPaymentId: int.tryParse(uri.queryParameters['id'] ?? ''),
            openCreateOnLaunch: uri.queryParameters['create'] == '1',
          ),
        ),
        ExtensionRoute(
          path: '/ext/parity/users',
          builder: (context, session, uri, params) => UsersListScreen(
            session: session,
            initialUserId: int.tryParse(uri.queryParameters['id'] ?? ''),
            openCreateOnLaunch: uri.queryParameters['create'] == '1',
          ),
        ),
        ExtensionRoute(
          path: '/ext/parity/automations',
          builder: (context, session, uri, params) => AutomationsListScreen(
            session: session,
            initialAutomationId: int.tryParse(uri.queryParameters['id'] ?? ''),
            openCreateOnLaunch: uri.queryParameters['create'] == '1',
          ),
        ),
        ExtensionRoute(
          path: '/ext/parity/onboarding',
          builder: (context, session, uri, params) =>
              OnboardingChecklistScreen(session: session),
        ),
        ExtensionRoute(
          path: '/ext/parity/profile',
          builder: (context, session, uri, params) =>
              ProfilePreferencesScreen(session: session),
        ),
        ExtensionRoute(
          path: '/ext/parity/settings/billing',
          builder: (context, session, uri, params) => InAppWebScreen(
            session: session,
            targetPathOrUrl: '/admin/settings/billing',
            title: 'Billing',
          ),
        ),
        ExtensionRoute(
          path: '/ext/parity/settings/deals',
          builder: (context, session, uri, params) =>
              SchemaSettingsScreen(session: session, pageKey: 'deals'),
        ),
        ExtensionRoute(
          path: '/ext/parity/settings',
          builder: (context, session, uri, params) {
            final item = params['item'] ?? uri.queryParameters['page'];
            if (item == 'deals') {
              return SchemaSettingsScreen(session: session, pageKey: 'deals');
            }
            if (item != null && item.isNotEmpty) {
              return InAppWebScreen(
                session: session,
                targetPathOrUrl: '/admin/settings/$item',
                title: item,
              );
            }
            return CoreSettingsMenuScreen(session: session);
          },
        ),
        ExtensionRoute(
          path: '/ext/parity/search',
          builder: (context, session, uri, params) =>
              ParityGlobalSearchScreen(session: session),
        ),
        ExtensionRoute(
          path: '/ext/parity/inbox',
          builder: (context, session, uri, params) =>
              P2InboxScreen(session: session),
        ),
        ExtensionRoute(
          path: '/ext/parity/schema',
          builder: (context, session, uri, params) => SchemaModuleScreen(
            session: session,
            moduleKey: uri.queryParameters['module'] ?? 'leads',
            openCreateOnLaunch: uri.queryParameters['create'] == '1',
          ),
        ),
      ],
      sectionOverrides: [
        ExtensionSectionOverride(
          section: 'documents',
          builder: (context, session) => DocumentsScreen(
            session: session,
            inTab:
                GoRouter.maybeOf(context)
                    ?.routeInformationProvider
                    .value
                    .uri
                    .path
                    .startsWith('/more') ??
                false,
          ),
        ),
        ExtensionSectionOverride(
          section: 'more',
          builder: (context, session) => ParityMoreScreen(session: session),
        ),
        ExtensionSectionOverride(
          section: 'billing_items',
          builder: (context, session) => BillingItemsScreen(
            session: session,
            inTab:
                GoRouter.maybeOf(context)
                    ?.routeInformationProvider
                    .value
                    .uri
                    .path
                    .startsWith('/more') ??
                false,
          ),
        ),
        ExtensionSectionOverride(
          section: 'billing-items',
          builder: (context, session) => BillingItemsScreen(
            session: session,
            inTab:
                GoRouter.maybeOf(context)
                    ?.routeInformationProvider
                    .value
                    .uri
                    .path
                    .startsWith('/more') ??
                false,
          ),
        ),
      ],
      widgetSlots: [
        ExtensionWidgetSlot(
          id: 'parity-workspace-switcher',
          location: 'dashboard_header_title',
          priority: 10,
          builder: (context, session) =>
              WorkspaceSwitcherButton(session: session, compact: true),
        ),
        ExtensionWidgetSlot(
          id: 'parity-hero-quick-create',
          location: 'dashboard_header_action',
          priority: 10,
          supports: (session) {
            final state = MobileParityState.instance;
            if (!state.isExtensionEnabled(session)) return false;
            if (state.nav == null) return true;
            return state.resolvedQuickCreateItems(session).isNotEmpty;
          },
          builder: (context, session) =>
              GlobalQuickCreateButton(session: session, heroStyle: true),
        ),
        ExtensionWidgetSlot(
          id: 'parity-appbar-quick-create',
          location: 'appbar_action',
          priority: 10,
          supports: (session) {
            final state = MobileParityState.instance;
            if (!state.isExtensionEnabled(session)) return false;
            if (state.nav == null) return true;
            return state.resolvedQuickCreateItems(session).isNotEmpty;
          },
          builder: (context, session) =>
              GlobalQuickCreateButton(session: session),
        ),
        ExtensionWidgetSlot(
          id: 'parity-onboarding-card',
          location: 'dashboard_top',
          priority: 10,
          supports: (session) =>
              MobileParityState.instance.nav?['items'] is List &&
              (MobileParityState.instance.nav!['items'] as List).any(
                (e) => e is Map && e['key'] == 'onboarding',
              ),
          builder: (context, session) =>
              OnboardingDashboardCard(session: session),
        ),
      ],
      recordSlots: [
        ExtensionRecordSlot(
          id: 'parity-collab',
          title: 'Notes & Activity',
          supports: (session, resource) => _collabResources.contains(resource),
          builder: (context, host, resource, recordId, row) => RecordCollabSlot(
            session: host.session,
            resource: resource,
            recordId: recordId,
          ),
        ),
      ],
      recordActions: [
        ExtensionRecordAction(
          id: 'parity-workflow-actions',
          label: 'Actions',
          icon: Icons.bolt_outlined,
          supports: (session, resource) =>
              _workflowResources.contains(resource),
          onTap: (context, host, resource, recordId, row) {
            final id = int.tryParse(recordId);
            if (id == null) return;
            unawaited(
              runWorkflowActionSheet(context, host.session, resource, id, row),
            );
          },
        ),
      ],
    ),
  );
}
