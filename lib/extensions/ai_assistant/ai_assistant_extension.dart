import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/extension_registry.dart';
import '../../shared/record_inputs.dart';
import 'ai_assistant_screen.dart';
import 'ai_client.dart';
import 'ai_history_screen.dart';
import 'ai_models.dart';
import 'ai_record_slot.dart';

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

/// Registers the isolated AI Assistant extension into [AppExtensionRegistry].
void registerAiAssistantExtension() {
  AppExtensionRegistry.instance.register(
    AppExtension(
      id: 'ai_assistant',
      isEnabled: (session) => AiExtensionState.instance.isActive(session),
      onSessionChanged: (session) async {
        try {
          await AiAssistantClient(session).fetchStatus(refresh: true);
          AppExtensionRegistry.instance.notifyChanged();
        } catch (_) {}
      },
      routes: [
        ExtensionRoute(
          path: '/ext/ai/history',
          builder: (context, session, uri, params) => AiHistoryScreen(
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
            final convId = int.tryParse(
              uri.queryParameters['conversation_id'] ?? '',
            );
            final relType = uri.queryParameters['rel_type'];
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
          builder: (context, session) => AiAssistantScreen(
            key: ValueKey(('ai_ext', session.server, session.epoch)),
            session: session,
          ),
        ),
        ExtensionSectionOverride(
          section: 'ai-history',
          builder: (context, session) => AiHistoryScreen(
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
          visible: (session) => AiExtensionState.instance.isActive(session),
        ),
      ],
      quickActions: [
        ExtensionQuickAction(
          key: 'ai-ask',
          label: 'Ask AI',
          icon: Icons.auto_awesome_outlined,
          visible: (session) => AiExtensionState.instance.isActive(session),
          onTap: (context, session) => context.push('/ai'),
        ),
      ],
      recordActions: [
        ExtensionRecordAction(
          id: 'ai-assist',
          label: 'AI Assistant',
          icon: Icons.auto_awesome_outlined,
          supports: (session, resource) =>
              AiExtensionState.instance.isActive(session) &&
              _aiSupportedRecordTypes.contains(resource),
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
          title: 'AI history',
          supports: (session, resource) =>
              AiExtensionState.instance.isActive(session) &&
              _aiSupportedRecordTypes.contains(resource),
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
          tooltip: 'Draft with AI',
          icon: Icons.auto_awesome_outlined,
          supports: (session, resource, attribute, fieldType) =>
              AiExtensionState.instance.isActive(session) &&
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
