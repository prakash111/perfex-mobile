import '../../i18n/app_strings.dart';

typedef AiJson = Map<String, dynamic>;

class AiTemplateOption {
  const AiTemplateOption({
    required this.key,
    required this.label,
    required this.description,
    required this.prompt,
  });

  final String key, label, description, prompt;

  factory AiTemplateOption.fromJson(AiJson json) => AiTemplateOption(
    key: json['key']?.toString() ?? '',
    label: json['label']?.toString() ?? '',
    description: json['description']?.toString() ?? '',
    prompt: json['prompt']?.toString() ?? '',
  );
}

class AiSaveTarget {
  const AiSaveTarget({
    required this.field,
    required this.label,
    required this.richText,
  });

  final String field, label;
  final bool richText;

  factory AiSaveTarget.fromJson(AiJson json) => AiSaveTarget(
    field: json['field']?.toString() ?? '',
    label: json['label']?.toString() ?? '',
    richText: json['rich_text'] == true,
  );
}

class AiRecordAttachment {
  const AiRecordAttachment({
    required this.relType,
    required this.relId,
    required this.label,
  });

  final String relType;
  final int relId;
  final String label;

  String get displayType => switch (relType) {
    'invoices' => tr('Invoice'),
    'documents' => tr('Quotation'),
    'companies' => tr('Company'),
    'contacts' => tr('Contact'),
    'leads' => tr('Lead'),
    'deals' => tr('Deal'),
    'tasks' => tr('Task'),
    'projects' => tr('Project'),
    'tickets' => tr('Ticket'),
    _ => relType,
  };
}

class AiStatusInfo {
  const AiStatusInfo({
    required this.extensionEnabled,
    required this.status,
    required this.requireReview,
    this.allowedCreateTypes = const [],
    this.canUse = false,
    this.canCreateRecords = false,
    this.canViewAllHistory = false,
    this.templates = const [],
    this.dailyUsed = 0,
    this.dailyLimit = 100,
    this.model,
  });

  final bool extensionEnabled;
  final String status;
  final bool requireReview;
  final List<String> allowedCreateTypes;
  final bool canUse;
  final bool canCreateRecords;
  final bool canViewAllHistory;
  final List<AiTemplateOption> templates;
  final int dailyUsed, dailyLimit;
  final String? model;

  bool get isReady => extensionEnabled && status == 'ready';

  factory AiStatusInfo.fromJson(AiJson json) {
    final perms = json['permissions'] is Map
        ? json['permissions'] as Map
        : const {};
    final usage = json['usage'] is Map ? json['usage'] as Map : const {};
    final rawTemplates = json['templates'] is List
        ? json['templates'] as List
        : const [];
    final rawTypes = json['allowed_create_types'] is List
        ? json['allowed_create_types'] as List
        : const [];

    return AiStatusInfo(
      extensionEnabled: json['extension_enabled'] == true,
      status: json['status']?.toString() ?? 'disabled',
      requireReview: json['require_review'] != false,
      allowedCreateTypes: [for (final t in rawTypes) t.toString()],
      canUse: perms['use'] == true,
      canCreateRecords: perms['create_records'] == true,
      canViewAllHistory: perms['view_all_history'] == true,
      templates: [
        for (final tpl in rawTemplates.whereType<Map>())
          AiTemplateOption.fromJson(AiJson.from(tpl)),
      ],
      dailyUsed: (usage['daily_used'] as num?)?.toInt() ?? 0,
      dailyLimit: (usage['daily_limit'] as num?)?.toInt() ?? 100,
      model: json['model']?.toString(),
    );
  }
}

class AiDraft {
  const AiDraft({
    required this.valid,
    required this.resourceType,
    required this.title,
    required this.fields,
    this.missingRequired = const [],
    this.duplicates = const [],
    this.validationErrors = const [],
    this.createdRecordId,
    this.createdRecordNumber,
    this.discarded = false,
  });

  final bool valid;
  final String resourceType;
  final String title;
  final AiJson fields;
  final List<String> missingRequired;
  final List<AiJson> duplicates;
  final List<String> validationErrors;
  final int? createdRecordId;
  final String? createdRecordNumber;
  final bool discarded;

  bool get isCreated => createdRecordId != null;

  AiDraft copyWith({
    bool? valid,
    AiJson? fields,
    List<String>? missingRequired,
    List<AiJson>? duplicates,
    List<String>? validationErrors,
    int? createdRecordId,
    String? createdRecordNumber,
    bool? discarded,
  }) => AiDraft(
    valid: valid ?? this.valid,
    resourceType: resourceType,
    title: title,
    fields: fields ?? this.fields,
    missingRequired: missingRequired ?? this.missingRequired,
    duplicates: duplicates ?? this.duplicates,
    validationErrors: validationErrors ?? this.validationErrors,
    createdRecordId: createdRecordId ?? this.createdRecordId,
    createdRecordNumber: createdRecordNumber ?? this.createdRecordNumber,
    discarded: discarded ?? this.discarded,
  );

  factory AiDraft.fromJson(AiJson json) => AiDraft(
    valid: json['valid'] == true,
    resourceType: json['resource_type']?.toString() ?? '',
    title: json['title']?.toString() ?? tr('Draft record'),
    fields: json['fields'] is Map
        ? AiJson.from(json['fields'] as Map)
        : <String, dynamic>{},
    missingRequired: [
      for (final x in (json['missing_required'] as List? ?? const []))
        x.toString(),
    ],
    duplicates: [
      for (final d
          in (json['duplicates'] as List? ?? const []).whereType<Map>())
        AiJson.from(d),
    ],
    validationErrors: [
      for (final e in (json['validation_errors'] as List? ?? const []))
        e.toString(),
    ],
    createdRecordId: (json['created_record_id'] as num?)?.toInt(),
    createdRecordNumber: json['created_record_number']?.toString(),
    discarded: json['discarded'] == true,
  );
}

class AiMessageItem {
  const AiMessageItem({
    required this.outgoing,
    required this.text,
    this.id,
    this.generationId,
    this.draft,
    this.contextChips = const [],
    this.saveTargets = const [],
    this.template,
    this.tone,
    this.length,
    this.language,
  });

  final int? id, generationId;
  final bool outgoing;
  final String text;
  final AiDraft? draft;
  final List<String> contextChips;
  final List<AiSaveTarget> saveTargets;
  final String? template, tone, length, language;

  AiMessageItem copyWith({String? text, AiDraft? draft, int? generationId}) =>
      AiMessageItem(
        id: id,
        generationId: generationId ?? this.generationId,
        outgoing: outgoing,
        text: text ?? this.text,
        draft: draft ?? this.draft,
        contextChips: contextChips,
        saveTargets: saveTargets,
        template: template,
        tone: tone,
        length: length,
        language: language,
      );

  factory AiMessageItem.fromJson(AiJson json) => AiMessageItem(
    id: (json['id'] as num?)?.toInt(),
    outgoing: json['role']?.toString() == 'user',
    text:
        json['markdown_content']?.toString() ??
        json['content']?.toString() ??
        '',
    draft: json['draft_json'] is Map
        ? AiDraft.fromJson(AiJson.from(json['draft_json'] as Map))
        : null,
    contextChips: [
      for (final c in (json['context_chips'] as List? ?? const []))
        c.toString(),
    ],
    template: json['template']?.toString(),
    tone: json['tone']?.toString(),
    length: json['length']?.toString(),
    language: json['language']?.toString(),
  );
}

class AiConversationSummary {
  const AiConversationSummary({
    required this.id,
    required this.title,
    required this.relType,
    required this.pinned,
    required this.dateGroup,
    this.relId,
    this.relLabel,
    this.lastMessageAt,
    this.preview,
  });

  final int id;
  final String title, relType, dateGroup;
  final bool pinned;
  final int? relId;
  final String? relLabel, lastMessageAt, preview;

  factory AiConversationSummary.fromJson(AiJson json) => AiConversationSummary(
    id: (json['id'] as num?)?.toInt() ?? 0,
    title: json['title']?.toString() ?? tr('Untitled conversation'),
    relType: json['rel_type']?.toString() ?? 'none',
    relId: (json['rel_id'] as num?)?.toInt(),
    relLabel: json['rel_label']?.toString(),
    pinned: json['pinned'] == true,
    dateGroup: json['date_group']?.toString() ?? 'Older',
    lastMessageAt: json['last_message_at']?.toString(),
    preview: json['preview']?.toString(),
  );
}

class AiGenerationItem {
  const AiGenerationItem({
    required this.id,
    required this.prompt,
    required this.response,
    this.conversationId,
    this.relType,
    this.relId,
    this.template,
    this.tone,
    this.language,
    this.model,
    this.createdRecordType,
    this.createdRecordId,
    this.createdRecordNumber,
    this.createdAt,
  });

  final int id;
  final String prompt, response;
  final int? conversationId, relId, createdRecordId;
  final String? relType,
      template,
      tone,
      language,
      model,
      createdRecordType,
      createdRecordNumber,
      createdAt;

  factory AiGenerationItem.fromJson(AiJson json) => AiGenerationItem(
    id: (json['id'] as num?)?.toInt() ?? 0,
    conversationId: (json['conversation_id'] as num?)?.toInt(),
    relType: json['rel_type']?.toString(),
    relId: (json['rel_id'] as num?)?.toInt(),
    prompt: json['prompt']?.toString() ?? '',
    response: json['response']?.toString() ?? '',
    template: json['template']?.toString(),
    tone: json['tone']?.toString(),
    language: json['language']?.toString(),
    model: json['model']?.toString(),
    createdRecordType: json['created_record_type']?.toString(),
    createdRecordId: (json['created_record_id'] as num?)?.toInt(),
    createdRecordNumber: json['created_record_number']?.toString(),
    createdAt: json['created_at']?.toString(),
  );
}

sealed class AiStreamEvent {}

class AiStreamStart extends AiStreamEvent {
  AiStreamStart({
    this.conversationId,
    this.contextChips = const [],
    this.saveTargets = const [],
  });
  final int? conversationId;
  final List<String> contextChips;
  final List<AiSaveTarget> saveTargets;
}

class AiStreamDelta extends AiStreamEvent {
  AiStreamDelta(this.text);
  final String text;
}

class AiStreamDraftEvent extends AiStreamEvent {
  AiStreamDraftEvent(this.draft);
  final AiDraft draft;
}

class AiStreamDone extends AiStreamEvent {
  AiStreamDone({
    required this.conversationId,
    required this.reply,
    this.generationId,
    this.draft,
    this.contextChips = const [],
    this.saveTargets = const [],
  });
  final int? conversationId, generationId;
  final String reply;
  final AiDraft? draft;
  final List<String> contextChips;
  final List<AiSaveTarget> saveTargets;
}

class AiStreamFailure extends AiStreamEvent {
  AiStreamFailure({required this.code, required this.message});
  final String code, message;
}
