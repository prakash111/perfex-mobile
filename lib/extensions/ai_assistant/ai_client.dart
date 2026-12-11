import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../../core/extension_registry.dart';
import '../../core/session.dart';
import 'ai_models.dart';
import '../../i18n/app_strings.dart';

class AiExtensionException implements Exception {
  const AiExtensionException(
    this.code,
    this.message, {
    this.statusCode,
    this.requestId,
    this.reason,
  });

  final String code;
  final String message;
  final int? statusCode;
  final String? requestId;
  final String? reason;

  bool get isPermissionOrDisabled => const {
    'extension_disabled',
    'kill_switch',
    'restricted',
    'forbidden_record',
    'unauthenticated',
    'disabled',
  }.contains(code);

  bool get isOffline => code == 'offline';

  @override
  String toString() => message;
}

String aiErrorMessage(Object error) =>
    error is AiExtensionException ? error.message : errorText(error);

/// Shared runtime flag holding the last known remote kill-switch state per session.
class AiExtensionState {
  static final AiExtensionState instance = AiExtensionState._();
  AiExtensionState._();

  AiStatusInfo? _cached;
  int? _epoch;
  bool _killed = false;

  AiStatusInfo? statusFor(Session session) =>
      _epoch == session.epoch ? _cached : null;

  bool isActive(Session session) {
    if (_killed) return false;
    if (!session.feature('ai')) return false;
    if (_epoch == session.epoch && _cached != null) {
      return _cached!.extensionEnabled;
    }
    return true;
  }

  void update(Session session, AiStatusInfo info) {
    final prev = _killed;
    _epoch = session.epoch;
    _cached = info;
    _killed = !info.extensionEnabled;
    if (prev != _killed) {
      AppExtensionRegistry.instance.notifyChanged();
    }
  }

  void reset() {
    _cached = null;
    _epoch = null;
    _killed = false;
  }
}

class AiAssistantClient {
  const AiAssistantClient(this.session);

  final Session session;

  Future<AiStatusInfo> fetchStatus({bool refresh = false}) async {
    final cacheKey = 'ai_ext/status/${session.epoch}';
    if (!refresh) {
      final cached = AiExtensionState.instance.statusFor(session);
      if (cached != null) return cached;
    }

    try {
      final capRaw = await session.callBackground('mobile/capabilities');
      if (capRaw is Map &&
          (capRaw.containsKey('active_extensions') ||
              capRaw.containsKey('capabilities'))) {
        final caps = capRaw['capabilities'];
        final activeList = capRaw['active_extensions'];
        final listedInMap = caps is Map && caps.containsKey('ai_assistant');
        final listedInArray =
            activeList is List &&
            activeList.any(
              (item) => item is Map && item['key'] == 'ai_assistant',
            );
        if (!listedInMap && !listedInArray) {
          const disabled = AiStatusInfo(
            extensionEnabled: false,
            status: 'extension_disabled',
            requireReview: true,
          );
          AiExtensionState.instance.update(session, disabled);
          return disabled;
        }
      }
    } catch (_) {
      // Older connector servers may not expose /mobile/capabilities yet.
    }

    try {
      final raw = await session.callBackground('mobile/ai/status');
      if (raw is Map) {
        final map = AiJson.from(raw);
        final info = AiStatusInfo.fromJson(map);
        AiExtensionState.instance.update(session, info);
        await session.cache?.put(cacheKey, map);
        return info;
      }
    } catch (error) {
      if (error is DioException &&
          (error.response?.statusCode == 404 ||
              error.response?.statusCode == 410)) {
        const disabled = AiStatusInfo(
          extensionEnabled: false,
          status: 'extension_disabled',
          requireReview: true,
        );
        AiExtensionState.instance.update(session, disabled);
        return disabled;
      }
      final rawCached = await session.cache?.read(cacheKey);
      if (rawCached is Map) {
        final info = AiStatusInfo.fromJson(AiJson.from(rawCached));
        AiExtensionState.instance.update(session, info);
        return info;
      }
      throw _mapError(error);
    }
    throw const AiExtensionException(
      'unavailable',
      'Assistant status unavailable.',
    );
  }

  Stream<AiStreamEvent> sendMessage({
    required String message,
    int? conversationId,
    String? relType,
    int? relId,
    String? template,
    String? tone,
    String? length,
    String? language,
    bool stream = true,
    List<AiMessageItem> history = const [],
    CancelToken? cancelToken,
  }) async* {
    final payload = <String, dynamic>{
      'message': message,
      'conversation_id': ?conversationId,
      if (relType != null && relType.isNotEmpty) 'rel_type': relType,
      'rel_id': ?relId,
      if (template != null && template.isNotEmpty) 'template': template,
      if (tone != null && tone.isNotEmpty) 'tone': tone,
      if (length != null && length.isNotEmpty) 'length': length,
      if (language != null && language.isNotEmpty) 'language': language,
      'stream': stream,
      if (conversationId == null && history.isNotEmpty)
        'history': [
          for (final h in history.take(10))
            {'role': h.outgoing ? 'user' : 'assistant', 'text': h.text},
        ],
    };

    yield* _streamOrFallback(
      'mobile/ai/chat',
      payload,
      stream: stream,
      cancelToken: cancelToken,
    );
  }

  Stream<AiStreamEvent> regenerate({
    required int conversationId,
    String? tone,
    String? length,
    String? language,
    bool stream = true,
    CancelToken? cancelToken,
  }) async* {
    final payload = <String, dynamic>{
      'conversation_id': conversationId,
      if (tone != null && tone.isNotEmpty) 'tone': tone,
      if (length != null && length.isNotEmpty) 'length': length,
      if (language != null && language.isNotEmpty) 'language': language,
      'stream': stream,
    };

    yield* _streamOrFallback(
      'mobile/ai/chat/regenerate',
      payload,
      stream: stream,
      cancelToken: cancelToken,
    );
  }

  Stream<AiStreamEvent> _streamOrFallback(
    String path,
    AiJson payload, {
    required bool stream,
    CancelToken? cancelToken,
  }) async* {
    dynamic response;
    try {
      response = await session.call(
        path,
        method: 'POST',
        data: payload,
        cancelToken: cancelToken,
        options: stream
            ? Options(
                responseType: ResponseType.stream,
                headers: const {'Accept': 'text/event-stream'},
              )
            : null,
      );
    } catch (error) {
      if (error is DioException && CancelToken.isCancel(error)) {
        return;
      }
      // If streaming failed on proxy/protocol, transparently retry once non-streaming
      if (stream && error is DioException && error.response == null) {
        try {
          response = await session.call(
            path,
            method: 'POST',
            data: {...payload, 'stream': false},
            cancelToken: cancelToken,
          );
        } catch (fallbackErr) {
          throw _mapError(fallbackErr);
        }
      } else {
        throw _mapError(error);
      }
    }

    if (response is ResponseBody) {
      yield* _parseSseBody(response);
      return;
    }

    if (response is Map) {
      final map = AiJson.from(response);
      final conv = map['conversation'] is Map
          ? map['conversation'] as Map
          : null;
      final gen = map['generation'] is Map ? map['generation'] as Map : null;
      final chips = [
        for (final c in (map['context_chips'] as List? ?? const []))
          c.toString(),
      ];
      final targets = [
        for (final t
            in (map['save_targets'] as List? ?? const []).whereType<Map>())
          AiSaveTarget.fromJson(AiJson.from(t)),
      ];
      final draft = map['draft'] is Map
          ? AiDraft.fromJson(AiJson.from(map['draft'] as Map))
          : null;
      final reply = map['reply']?.toString() ?? '';

      yield AiStreamStart(
        conversationId: (conv?['id'] as num?)?.toInt(),
        contextChips: chips,
        saveTargets: targets,
      );
      if (reply.isNotEmpty) {
        yield AiStreamDelta(reply);
      }
      if (draft != null) {
        yield AiStreamDraftEvent(draft);
      }
      yield AiStreamDone(
        conversationId: (conv?['id'] as num?)?.toInt(),
        generationId: (gen?['id'] as num?)?.toInt(),
        reply: reply,
        draft: draft,
        contextChips: chips,
        saveTargets: targets,
      );
      return;
    }

    throw const AiExtensionException(
      'invalid_response',
      'Invalid AI response.',
    );
  }

  Stream<AiStreamEvent> _parseSseBody(ResponseBody body) async* {
    var currentEvent = 'message';
    final dataBuffer = StringBuffer();
    final lineStream = utf8.decoder
        .bind(body.stream.map((Uint8List chunk) => chunk))
        .transform(const LineSplitter());

    await for (final line in lineStream) {
      if (line.isEmpty) {
        final rawData = dataBuffer.toString().trim();
        dataBuffer.clear();
        if (rawData.isNotEmpty) {
          final parsed = _decodeSseFrame(currentEvent, rawData);
          if (parsed != null) yield parsed;
        }
        currentEvent = 'message';
        continue;
      }
      if (line.startsWith('event:')) {
        currentEvent = line.substring(6).trim();
      } else if (line.startsWith('data:')) {
        if (dataBuffer.isNotEmpty) dataBuffer.write('\n');
        dataBuffer.write(line.substring(5).trim());
      }
    }
    final remaining = dataBuffer.toString().trim();
    if (remaining.isNotEmpty) {
      final parsed = _decodeSseFrame(currentEvent, remaining);
      if (parsed != null) yield parsed;
    }
  }

  AiStreamEvent? _decodeSseFrame(String eventName, String rawData) {
    try {
      final decoded = jsonDecode(rawData);
      if (decoded is! Map) return null;
      final map = AiJson.from(decoded);
      switch (eventName) {
        case 'start':
          return AiStreamStart(
            conversationId: (map['conversation_id'] as num?)?.toInt(),
            contextChips: [
              for (final c in (map['context_chips'] as List? ?? const []))
                c.toString(),
            ],
            saveTargets: [
              for (final t
                  in (map['save_targets'] as List? ?? const [])
                      .whereType<Map>())
                AiSaveTarget.fromJson(AiJson.from(t)),
            ],
          );
        case 'delta':
          return AiStreamDelta(map['text']?.toString() ?? '');
        case 'draft':
          return AiStreamDraftEvent(AiDraft.fromJson(map));
        case 'error':
          return AiStreamFailure(
            code: map['code']?.toString() ?? 'provider_error',
            message: map['message']?.toString() ?? tr('AI request failed.'),
          );
        case 'done':
          final conv = map['conversation'] is Map
              ? map['conversation'] as Map
              : null;
          final msg = map['message'] is Map ? map['message'] as Map : null;
          final gen = map['generation'] is Map
              ? map['generation'] as Map
              : null;
          final draft = map['draft'] is Map
              ? AiDraft.fromJson(AiJson.from(map['draft'] as Map))
              : null;
          return AiStreamDone(
            conversationId: (conv?['id'] as num?)?.toInt(),
            generationId: (gen?['id'] as num?)?.toInt(),
            reply: msg?['content']?.toString() ?? '',
            draft: draft,
            contextChips: [
              for (final c in (map['context_chips'] as List? ?? const []))
                c.toString(),
            ],
            saveTargets: [
              for (final t
                  in (map['save_targets'] as List? ?? const [])
                      .whereType<Map>())
                AiSaveTarget.fromJson(AiJson.from(t)),
            ],
          );
      }
    } catch (_) {}
    return null;
  }

  Future<
    ({
      List<AiConversationSummary> items,
      int currentPage,
      int lastPage,
      bool fromCache,
    })
  >
  fetchHistory({
    String? search,
    String? relType,
    int? relId,
    int page = 1,
  }) async {
    final query = <String, dynamic>{
      'page': page,
      if (search != null && search.trim().isNotEmpty) 'search': search.trim(),
      if (relType != null && relType.isNotEmpty && relType != 'all')
        'rel_type': relType,
      'rel_id': ?relId,
    };
    final cacheKey = 'ai_ext/history/$page/${relType ?? 'all'}/${search ?? ''}';

    try {
      final raw = await session.call('mobile/ai/history', query: query);
      if (raw is Map) {
        final map = AiJson.from(raw);
        await session.cache?.put(cacheKey, map);
        final pag = map['pagination'] is Map
            ? map['pagination'] as Map
            : const {};
        return (
          items: [
            for (final row
                in (map['items'] as List? ?? const []).whereType<Map>())
              AiConversationSummary.fromJson(AiJson.from(row)),
          ],
          currentPage: (pag['current_page'] as num?)?.toInt() ?? page,
          lastPage: (pag['last_page'] as num?)?.toInt() ?? 1,
          fromCache: false,
        );
      }
    } catch (error) {
      final rawCached = await session.cache?.read(cacheKey);
      if (rawCached is Map) {
        final map = AiJson.from(rawCached);
        return (
          items: [
            for (final row
                in (map['items'] as List? ?? const []).whereType<Map>())
              AiConversationSummary.fromJson(AiJson.from(row)),
          ],
          currentPage: 1,
          lastPage: 1,
          fromCache: true,
        );
      }
      throw _mapError(error);
    }
    return (
      items: <AiConversationSummary>[],
      currentPage: 1,
      lastPage: 1,
      fromCache: false,
    );
  }

  Future<
    ({
      List<AiMessageItem> messages,
      AiRecordAttachment? attachment,
      List<String> contextChips,
      List<AiSaveTarget> saveTargets,
    })
  >
  loadConversation(int id) async {
    final cacheKey = 'ai_ext/conv/$id';
    try {
      final raw = await session.call('mobile/ai/history/$id');
      if (raw is Map) {
        await session.cache?.put(cacheKey, raw);
        return _parseConversationPayload(AiJson.from(raw));
      }
    } catch (error) {
      final rawCached = await session.cache?.read(cacheKey);
      if (rawCached is Map) {
        return _parseConversationPayload(AiJson.from(rawCached));
      }
      throw _mapError(error);
    }
    throw const AiExtensionException('not_found', 'Conversation not found.');
  }

  ({
    List<AiMessageItem> messages,
    AiRecordAttachment? attachment,
    List<String> contextChips,
    List<AiSaveTarget> saveTargets,
  })
  _parseConversationPayload(AiJson map) {
    final conv = map['conversation'] is Map
        ? map['conversation'] as Map
        : const {};
    final relType = conv['rel_type']?.toString();
    final relId = (conv['rel_id'] as num?)?.toInt();
    final relLabel = conv['rel_label']?.toString();
    final chips = [
      for (final c in (map['context_chips'] as List? ?? const [])) c.toString(),
    ];
    final targets = [
      for (final t
          in (map['save_targets'] as List? ?? const []).whereType<Map>())
        AiSaveTarget.fromJson(AiJson.from(t)),
    ];
    final rawMsgs = [
      for (final m in (map['messages'] as List? ?? const []).whereType<Map>())
        AiMessageItem.fromJson(AiJson.from(m)),
    ];
    final enriched = [
      for (final m in rawMsgs)
        if (!m.outgoing)
          AiMessageItem(
            id: m.id,
            generationId: m.generationId,
            outgoing: false,
            text: m.text,
            draft: m.draft,
            contextChips: m.contextChips.isNotEmpty ? m.contextChips : chips,
            saveTargets: targets,
            template: m.template,
            tone: m.tone,
            length: m.length,
            language: m.language,
          )
        else
          m,
    ];
    return (
      messages: enriched,
      attachment: relType != null && relType != 'none' && relId != null
          ? AiRecordAttachment(
              relType: relType,
              relId: relId,
              label: relLabel ?? '$relType #$relId',
            )
          : null,
      contextChips: chips,
      saveTargets: targets,
    );
  }

  Future<void> updateConversation(int id, {String? title, bool? pinned}) async {
    await session.call(
      'mobile/ai/history/$id',
      method: 'PATCH',
      data: {'title': ?title, 'pinned': ?pinned},
    );
  }

  Future<void> deleteConversation(int id) async {
    await session.call('mobile/ai/history/$id', method: 'DELETE');
  }

  Future<void> clearHistory({bool includePinned = false}) async {
    await session.call(
      'mobile/ai/history',
      method: 'DELETE',
      query: {'include_pinned': includePinned ? '1' : '0'},
    );
  }

  Future<
    ({
      List<AiGenerationItem> items,
      List<String> contextChips,
      List<AiSaveTarget> saveTargets,
      String? relLabel,
      bool fromCache,
    })
  >
  fetchRecordHistory(String relType, String relId) async {
    final cacheKey = 'ai_ext/rec_history/$relType/$relId';
    if (session.offline) {
      final cached = await session.cache?.read(cacheKey);
      if (cached is Map) {
        final map = AiJson.from(cached);
        return (
          items: [
            for (final item
                in (map['items'] as List? ?? const []).whereType<Map>())
              AiGenerationItem.fromJson(AiJson.from(item)),
          ],
          contextChips: const <String>[],
          saveTargets: const <AiSaveTarget>[],
          relLabel: map['rel_label']?.toString(),
          fromCache: true,
        );
      }
      throw const AiExtensionException(
        'offline',
        'You are offline. Connect to load AI history.',
      );
    }

    try {
      final raw = await session.call(
        'mobile/ai/records/$relType/$relId/history',
      );
      if (raw is Map) {
        await session.cache?.put(cacheKey, raw);
        final map = AiJson.from(raw);
        return (
          items: [
            for (final item
                in (map['items'] as List? ?? const []).whereType<Map>())
              AiGenerationItem.fromJson(AiJson.from(item)),
          ],
          contextChips: [
            for (final c in (map['context_chips'] as List? ?? const []))
              c.toString(),
          ],
          saveTargets: [
            for (final t
                in (map['save_targets'] as List? ?? const []).whereType<Map>())
              AiSaveTarget.fromJson(AiJson.from(t)),
          ],
          relLabel: map['rel_label']?.toString(),
          fromCache: false,
        );
      }
    } catch (error) {
      final mapped = _mapError(error);
      if (mapped.code == 'extension_disabled' || mapped.code == 'kill_switch') {
        AiExtensionState.instance.update(
          session,
          const AiStatusInfo(
            extensionEnabled: false,
            status: 'extension_disabled',
            requireReview: true,
          ),
        );
      }
      if (mapped.isOffline) {
        final cached = await session.cache?.read(cacheKey);
        if (cached is Map) {
          final map = AiJson.from(cached);
          return (
            items: [
              for (final item
                  in (map['items'] as List? ?? const []).whereType<Map>())
                AiGenerationItem.fromJson(AiJson.from(item)),
            ],
            contextChips: const <String>[],
            saveTargets: const <AiSaveTarget>[],
            relLabel: map['rel_label']?.toString(),
            fromCache: true,
          );
        }
      }
      throw mapped;
    }
    return (
      items: <AiGenerationItem>[],
      contextChips: <String>[],
      saveTargets: <AiSaveTarget>[],
      relLabel: null,
      fromCache: false,
    );
  }

  Future<void> saveToRecord({
    required String relType,
    required int relId,
    required String field,
    required String text,
    int? generationId,
  }) async {
    try {
      await session.call(
        'mobile/ai/records/$relType/$relId/save',
        method: 'POST',
        data: {'field': field, 'text': text, 'generation_id': ?generationId},
      );
    } catch (error) {
      throw _mapError(error);
    }
  }

  Future<AiJson> fetchLookups({String? resourceType, String? search}) async {
    final raw = await session.call(
      'mobile/ai/lookups',
      query: {'resource_type': ?resourceType, 'search': ?search},
    );
    return raw is Map ? AiJson.from(raw) : <String, dynamic>{};
  }

  Future<AiDraft> validateDraft(String resourceType, AiJson fields) async {
    final raw = await session.call(
      'mobile/ai/drafts/validate',
      method: 'POST',
      data: {'resource_type': resourceType, 'fields': fields},
    );
    return raw is Map
        ? AiDraft.fromJson(AiJson.from(raw))
        : AiDraft(
            valid: false,
            resourceType: resourceType,
            title: tr('Draft'),
            fields: fields,
          );
  }

  Future<AiJson> createRecord({
    required String resourceType,
    required AiJson fields,
    required String idempotencyKey,
    int? generationId,
    String? prompt,
  }) async {
    try {
      final raw = await session.call(
        'mobile/ai/drafts/create',
        method: 'POST',
        data: {
          'resource_type': resourceType,
          'fields': fields,
          'idempotency_key': idempotencyKey,
          'generation_id': ?generationId,
          'prompt': ?prompt,
        },
      );
      return raw is Map ? AiJson.from(raw) : <String, dynamic>{};
    } catch (error) {
      throw _mapError(error);
    }
  }

  AiExtensionException _mapError(Object error) {
    if (error is AiExtensionException) return error;
    if (error is DioException) {
      final statusCode = error.response?.statusCode;
      final data = error.response?.data;
      if (data is Map) {
        final code =
            data['code']?.toString() ??
            (statusCode == 401
                ? 'unauthenticated'
                : statusCode == 403
                ? 'restricted'
                : 'server_error');
        final reason = data['reason']?.toString();
        final reqId = data['request_id']?.toString();
        final rawMsg = data['message']?.toString().trim() ?? '';
        final friendly =
            rawMsg.isEmpty ||
                rawMsg == 'Server Error' ||
                (statusCode != null && statusCode >= 500 && rawMsg.length > 120)
            ? 'Something went wrong reaching the AI service. Please try again.'
            : rawMsg;
        return AiExtensionException(
          code,
          friendly,
          statusCode: statusCode,
          requestId: reqId,
          reason: reason,
        );
      }
      if (error.type == DioExceptionType.receiveTimeout ||
          error.type == DioExceptionType.connectionTimeout) {
        return AiExtensionException(
          'timeout',
          'The AI service took too long to respond.',
          statusCode: statusCode,
        );
      }
      if (error.type == DioExceptionType.connectionError) {
        return AiExtensionException(
          'offline',
          'You appear to be offline.',
          statusCode: statusCode,
        );
      }
      if (statusCode != null && statusCode >= 500) {
        return AiExtensionException(
          'server_error',
          'Something went wrong reaching the AI service. Please try again.',
          statusCode: statusCode,
        );
      }
    }
    final text = errorText(error);
    if (text.trim() == 'Server Error') {
      return const AiExtensionException(
        'server_error',
        'Something went wrong reaching the AI service. Please try again.',
      );
    }
    return AiExtensionException('error', text);
  }
}
