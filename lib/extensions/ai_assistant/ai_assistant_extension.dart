import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/extension_registry.dart';
import '../../core/module_visibility.dart';
import '../../core/session.dart';
import '../../shared/module_unavailable_screen.dart';
import '../../shared/record_inputs.dart';
import 'ai_assistant_screen.dart';
import 'ai_client.dart';
import 'ai_history_screen.dart';
import 'ai_models.dart';
import 'ai_record_slot.dart';
import '../../i18n/app_strings.dart';

const _aiSupportedRecordTypes = {
  'invoices',
  'documents',
  'companies',
  'contacts',
  'leads',
  'deals',
  'tasks',
  'projects',
  'tickets',
};

const _aiInsertableAttributes = {
  'customer_notes',
  'terms',
  'description',
  'content',
  'body',
};

String singularAiRecordNoun(String? resource) {
  final mod = (resource ?? '').toLowerCase().trim();
  return switch (mod) {
    'leads' || 'lead' => 'lead',
    'contacts' || 'contact' => 'contact',
    'companies' || 'company' => 'company',
    'invoices' || 'invoice' => 'invoice',
    'documents' || 'document' || 'quotes' || 'quote' => 'quote',
    'deals' || 'deal' => 'deal',
    'tasks' || 'task' => 'task',
    'projects' || 'project' => 'project',
    'tickets' || 'ticket' => 'ticket',
    _ => 'record',
  };
}

/// Shared display-name resolver for `"Ask AI about <name>"` across every record type.
/// Uses `first_name + last_name` -> `display_name` / `formatted_number` / `name` /
/// `title` / `subject` -> `company` -> `email` -> `'this <type>'` (never raw `#3`).
String resolveAiRecordLabel(Map row, {String? resource}) {
  final map = Map<String, dynamic>.from(row);
  final resolved = recordOptionTitle(map, resource: resource).trim();
  final idStr = map['id']?.toString().trim();
  final looksLikeRawId =
      resolved.isEmpty ||
      resolved == '#$idStr' ||
      resolved == 'Record #$idStr' ||
      resolved == idStr ||
      RegExp(r'^#?\d+$').hasMatch(resolved);
  if (!looksLikeRawId) return resolved;

  for (final key in const [
    'company',
    'company_name',
    'customer_name',
    'billing_name',
    'email',
  ]) {
    final val = map[key]?.toString().trim() ?? '';
    if (val.isNotEmpty && val != '—') return val;
  }
  return 'this ${singularAiRecordNoun(resource)}';
}

bool _aiRouteVisible(Session session) =>
    session.moduleVisibility.isVisible('ai_assistant', ModuleSection.any);

bool _aiModuleVisible(Session session) =>
    _aiRouteVisible(session) &&
    session.moduleVisibility.isVisible('ai_assistant', ModuleSection.ai);

bool _aiResourceVisible(Session session, String resource) =>
    _aiModuleVisible(session) &&
    session.moduleVisibility.isVisible(resource, ModuleSection.any) &&
    session.moduleVisibility.isVisible(resource, ModuleSection.ai);

/// Registers the isolated AI Assistant extension into [AppExtensionRegistry].
void registerAiAssistantExtension() {
  AppExtensionRegistry.instance.register(
    AppExtension(
      id: 'ai_assistant',
      isEnabled: (session) =>
          AiExtensionState.instance.isActive(session) &&
          _aiRouteVisible(session),
      onSessionChanged: (session) async {
        try {
          await AiAssistantClient(session).fetchStatus(refresh: true);
          AppExtensionRegistry.instance.notifyChanged();
        } catch (_) {}
      },
      routes: [
        ExtensionRoute(
          path: '/ext/ai/history',
          builder: (context, session, uri, params) => !_aiRouteVisible(session)
              ? const ModuleUnavailableScreen()
              : AiHistoryScreen(
                  session: session,
                  onOpenConversation: (convId) {
                    Navigator.of(context).pushReplacement(
                      MaterialPageRoute<void>(
                        builder: (_) => AiAssistantScreen(
                          session: session,
                          initialConversationId: convId,
                        ),
                      ),
                    );
                  },
                ),
        ),
        ExtensionRoute(
          path: '/ext/ai',
          builder: (context, session, uri, params) {
            if (!_aiRouteVisible(session)) {
              return const ModuleUnavailableScreen();
            }
            final convId = int.tryParse(
              uri.queryParameters['conversation_id'] ?? '',
            );
            final relType = uri.queryParameters['rel_type'];
            if (relType != null &&
                relType.isNotEmpty &&
                !session.moduleVisibility.isVisible(
                  relType,
                  ModuleSection.any,
                )) {
              return const ModuleUnavailableScreen();
            }
            final relId = int.tryParse(uri.queryParameters['rel_id'] ?? '');
            final relLabel = uri.queryParameters['rel_label'];
            return AiAssistantScreen(
              session: session,
              initialConversationId: convId,
              initialAttachment: relType != null && relId != null
                  ? AiRecordAttachment(
                      relType: relType,
                      relId: relId,
                      label: relLabel ?? '$relType #$relId',
                    )
                  : null,
            );
          },
        ),
      ],
      sectionOverrides: [
        ExtensionSectionOverride(
          section: 'ai',
          builder: (context, session) => !_aiRouteVisible(session)
              ? const ModuleUnavailableView()
              : AiAssistantScreen(
                  key: ValueKey(('ai_ext', session.server, session.epoch)),
                  session: session,
                ),
        ),
        ExtensionSectionOverride(
          section: 'ai-history',
          builder: (context, session) => !_aiRouteVisible(session)
              ? const ModuleUnavailableView()
              : AiHistoryScreen(
                  session: session,
                  onOpenConversation: (convId) {
                    Navigator.of(context).pushReplacement(
                      MaterialPageRoute<void>(
                        builder: (_) => AiAssistantScreen(
                          session: session,
                          initialConversationId: convId,
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
      menuEntries: [
        ExtensionMenuEntry(
          key: 'ai-history',
          label: 'AI history',
          icon: Icons.history,
          group: 'Insights',
          visible: (session) =>
              AiExtensionState.instance.isActive(session) &&
              _aiRouteVisible(session) &&
              session.moduleVisibility.isVisible(
                'ai_assistant',
                ModuleSection.more,
              ),
        ),
      ],
      quickActions: [
        ExtensionQuickAction(
          key: 'ai-ask',
          label: 'Ask AI',
          icon: Icons.auto_awesome_outlined,
          visible: (session) =>
              AiExtensionState.instance.isActive(session) &&
              _aiModuleVisible(session) &&
              session.moduleVisibility.isVisible(
                'ai_assistant',
                ModuleSection.dashboard,
              ),
          onTap: (context, session) => context.push('/ai'),
        ),
      ],
      recordActions: [
        ExtensionRecordAction(
          id: 'ai-assist',
          label: tr('AI Assistant'),
          icon: Icons.auto_awesome_outlined,
          supports: (session, resource) =>
              AiExtensionState.instance.isActive(session) &&
              _aiSupportedRecordTypes.contains(resource) &&
              _aiResourceVisible(session, resource),
          onTap: (context, host, resource, recordId, row) {
            final id = int.tryParse(recordId);
            unawaited(
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => AiAssistantScreen(
                    session: host.session,
                    host: host,
                    initialAttachment: id == null
                        ? null
                        : AiRecordAttachment(
                            relType: resource,
                            relId: id,
                            label: resolveAiRecordLabel(
                              row,
                              resource: resource,
                            ),
                          ),
                  ),
                ),
              ),
            );
          },
        ),
      ],
      recordSlots: [
        ExtensionRecordSlot(
          id: 'ai-history',
          title: tr('AI history'),
          supports: (session, resource) =>
              AiExtensionState.instance.isActive(session) &&
              _aiSupportedRecordTypes.contains(resource) &&
              _aiResourceVisible(session, resource),
          builder: (context, host, resource, recordId, row) =>
              AiRecordHistorySlot(
                host: host,
                relType: resource,
                relId: recordId,
                recordLabel: resolveAiRecordLabel(row, resource: resource),
                shrinkWrap: resource == 'contacts',
              ),
        ),
      ],
      fieldHelpers: [
        ExtensionFieldHelper(
          id: 'ai-insert',
          tooltip: tr('Draft with AI'),
          icon: Icons.auto_awesome_outlined,
          supports: (session, resource, attribute, fieldType) =>
              AiExtensionState.instance.isActive(session) &&
              _aiResourceVisible(session, resource) &&
              (_aiInsertableAttributes.contains(attribute) ||
                  fieldType == 'text'),
          pickText: (context, session, resource, attribute, currentText) async {
            return Navigator.of(context).push<String>(
              MaterialPageRoute<String>(
                builder: (_) => AiAssistantScreen(
                  session: session,
                  pickMode: true,
                  targetFieldLabel: attribute.replaceAll('_', ' '),
                  initialTemplate:
                      attribute == 'terms' || attribute == 'customer_notes'
                      ? 'invoice_notes_terms'
                      : null,
                  initialPrompt:
                      currentText != null && currentText.trim().isNotEmpty
                      ? 'Improve this ${attribute.replaceAll('_', ' ')}: ${currentText.trim()}'
                      : null,
                ),
              ),
            );
          },
        ),
      ],
    ),
  );
}
