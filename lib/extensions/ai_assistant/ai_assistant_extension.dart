import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/extension_registry.dart';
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

String _titleOfRow(Map row) {
  for (final k in const [
    'display_name',
    'name',
    'title',
    'subject',
    'number',
    'invoice_number',
  ]) {
    final v = row[k]?.toString();
    if (v != null && v.trim().isNotEmpty) return v.trim();
  }
  return '#${row['id'] ?? ''}';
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
                            label: _titleOfRow(row),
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
                recordLabel: _titleOfRow(row),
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
