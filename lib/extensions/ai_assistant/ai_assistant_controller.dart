import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../../core/extension_registry.dart';
import '../../core/session.dart';
import 'ai_client.dart';
import 'ai_models.dart';

enum AiRunStatus { idle, loading, error, cancelled }

class AiAssistantSessionController extends ChangeNotifier {
  AiAssistantSessionController._();

  static final AiAssistantSessionController instance =
      AiAssistantSessionController._();

  Session? _attachedSession;
  String _sessionKey = '';
  AiAssistantClient? _clientOverride;

  AiStatusInfo? _status;
  bool _bootstrapping = false;
  AiRunStatus _runStatus = AiRunStatus.idle;
  int _inFlightRequestId = 0;
  DateTime? _startedAt;
  String? _errorMessage;
  String? _retryPrompt;

  CancelToken? _activeCancel;
  StreamSubscription<AiStreamEvent>? _streamSub;

  int? _conversationId;
  AiRecordAttachment? _attachment;
  String? _selectedTemplate;
  String _tone = 'Professional';
  String _length = 'Medium';
  String _language = 'English';
  String _draftText = '';

  final List<AiMessageItem> _messages = [];
  String _streamBuffer = '';
  AiDraft? _streamDraft;
  List<String> _contextChips = const [];
  List<AiSaveTarget> _saveTargets = const [];

  bool _isScreenVisible = false;
  bool _hasUnreadReply = false;

  AiStatusInfo? get status => _status;
  bool get bootstrapping => _bootstrapping;
  AiRunStatus get runStatus => _runStatus;
  bool get isStreaming => _runStatus == AiRunStatus.loading;
  int get inFlightRequestId => _inFlightRequestId;
  DateTime? get startedAt => _startedAt;
  String? get errorMessage => _errorMessage;
  String? get retryPrompt => _retryPrompt;
  int? get conversationId => _conversationId;
  AiRecordAttachment? get attachment => _attachment;
  String? get selectedTemplate => _selectedTemplate;
  String get tone => _tone;
  String get length => _length;
  String get language => _language;
  String get draftText => _draftText;
  List<AiMessageItem> get messages => List.unmodifiable(_messages);
  String get streamBuffer => _streamBuffer;
  AiDraft? get streamDraft => _streamDraft;
  List<String> get contextChips => _contextChips;
  List<AiSaveTarget> get saveTargets => _saveTargets;
  bool get isScreenVisible => _isScreenVisible;
  bool get hasUnreadReply => _hasUnreadReply;

  @visibleForTesting
  void setClientForTesting(AiAssistantClient? client) {
    _clientOverride = client;
  }

  AiAssistantClient _clientFor(Session session) =>
      _clientOverride ?? AiAssistantClient(session);

  String _computeSessionKey(Session session) {
    final staff = session.bootstrap['staff'];
    final userId = staff is Map ? (staff['id']?.toString() ?? '') : '';
    return '${session.server}|${session.epoch}|$userId';
  }

  void _attachSession(Session session) {
    if (!identical(_attachedSession, session)) {
      final hadPrevious = _attachedSession != null;
      _attachedSession?.removeListener(_onSessionChanged);
      _attachedSession = session;
      session.addListener(_onSessionChanged);
      if (hadPrevious) {
        reset();
      }
    }
    _syncSession(session);
  }

  void _onSessionChanged() {
    final session = _attachedSession;
    if (session == null) return;
    _syncSession(session);
  }

  void _syncSession(Session session) {
    final nextKey = _computeSessionKey(session);
    final loggedOut =
        session.stage == Stage.login || session.stage == Stage.connect;
    if ((_sessionKey.isNotEmpty && nextKey != _sessionKey) || loggedOut) {
      reset();
    }
    if (!loggedOut) {
      _sessionKey = nextKey;
    }
  }

  void setScreenVisible(bool visible) {
    _isScreenVisible = visible;
    if (visible) {
      _hasUnreadReply = false;
      _syncBadge();
      notifyListeners();
    } else {
      _syncBadge();
    }
  }

  void _syncBadge() {
    if (_isScreenVisible) {
      AppExtensionRegistry.instance.setBadge('ai_assistant', null);
      return;
    }
    if (_runStatus == AiRunStatus.loading) {
      AppExtensionRegistry.instance.setBadge('ai_assistant', 'Thinking…');
    } else if (_hasUnreadReply && _runStatus == AiRunStatus.error) {
      AppExtensionRegistry.instance.setBadge('ai_assistant', 'Retry needed');
    } else if (_hasUnreadReply) {
      AppExtensionRegistry.instance.setBadge('ai_assistant', 'Reply ready');
    } else {
      AppExtensionRegistry.instance.setBadge('ai_assistant', null);
    }
  }

  void updateDraftText(String text) {
    _draftText = text;
  }

  void updateOptions({String? tone, String? length, String? language}) {
    if (tone != null) _tone = tone;
    if (length != null) _length = length;
    if (language != null) _language = language;
    notifyListeners();
  }

  void selectTemplate(String? template) {
    _selectedTemplate = template;
    notifyListeners();
  }

  void setAttachment(AiRecordAttachment? attachment) {
    _attachment = attachment;
    if (attachment != null && _contextChips.isEmpty) {
      _contextChips = const ['Record header'];
    } else if (attachment == null) {
      _contextChips = const [];
    }
    notifyListeners();
  }

  Future<void> ensureInitialized(
    Session session, {
    int? initialConversationId,
    AiRecordAttachment? initialAttachment,
    String? initialTemplate,
    String? initialPrompt,
  }) async {
    _attachSession(session);

    if (initialTemplate != null && !isStreaming) {
      _selectedTemplate = initialTemplate;
    }
    if (initialPrompt != null &&
        initialPrompt.isNotEmpty &&
        _draftText.isEmpty &&
        !isStreaming) {
      _draftText = initialPrompt;
    }
    if (initialAttachment != null &&
        !isStreaming &&
        (_attachment?.relType != initialAttachment.relType ||
            _attachment?.relId != initialAttachment.relId)) {
      _attachment = initialAttachment;
    }

    if (initialConversationId != null &&
        initialConversationId != _conversationId &&
        !isStreaming) {
      await openConversation(
        session,
        initialConversationId,
        refreshStatus: _status == null,
      );
      return;
    }

    final hasCachedState =
        _status != null || _messages.isNotEmpty || isStreaming;
    if (hasCachedState) {
      // Render cached/in-flight state immediately without flashing a spinner.
      unawaited(_refreshStatusSilently(session));
      if (_attachment != null && _contextChips.isEmpty && !isStreaming) {
        unawaited(_loadAttachmentContext(session));
      }
      notifyListeners();
      return;
    }

    _bootstrapping = true;
    _errorMessage = null;
    notifyListeners();

    final client = _clientFor(session);
    try {
      final info = await client.fetchStatus(refresh: true);
      _status = info;
      if (_attachment != null) {
        await _loadAttachmentContext(session);
      }
    } catch (err) {
      _errorMessage = aiErrorMessage(err);
    } finally {
      _bootstrapping = false;
      notifyListeners();
    }
  }

  Future<void> _loadAttachmentContext(Session session) async {
    final att = _attachment;
    if (att == null) return;
    try {
      final rec = await _clientFor(
        session,
      ).fetchRecordHistory(att.relType, att.relId.toString());
      _contextChips = rec.contextChips;
      _saveTargets = rec.saveTargets;
      notifyListeners();
    } catch (_) {}
  }

  Future<void> _refreshStatusSilently(Session session) async {
    try {
      final info = await _clientFor(session).fetchStatus();
      _status = info;
      notifyListeners();
    } catch (_) {}
  }

  Future<void> openConversation(
    Session session,
    int id, {
    bool refreshStatus = true,
  }) async {
    _attachSession(session);
    if (isStreaming) return;

    _bootstrapping = true;
    _errorMessage = null;
    _hasUnreadReply = false;
    notifyListeners();

    final client = _clientFor(session);
    try {
      final data = await client.loadConversation(id);
      _conversationId = id;
      _messages
        ..clear()
        ..addAll(data.messages);
      _attachment = data.attachment;
      _contextChips = data.contextChips;
      _saveTargets = data.saveTargets;
      if (refreshStatus && _status == null) {
        _status = await client.fetchStatus();
      }
    } catch (err) {
      _errorMessage = aiErrorMessage(err);
    } finally {
      _bootstrapping = false;
      _syncBadge();
      notifyListeners();
    }
  }

  Future<void> sendPrompt(
    Session session,
    String rawText, {
    bool clearDraft = true,
  }) async {
    _attachSession(session);
    final text = rawText.trim();
    if (text.isEmpty || isStreaming || !(_status?.isReady ?? false)) return;

    if (clearDraft) _draftText = '';
    final requestId = ++_inFlightRequestId;
    final cancel = CancelToken();
    _activeCancel = cancel;

    _messages.add(AiMessageItem(outgoing: true, text: text));
    _runStatus = AiRunStatus.loading;
    _startedAt = DateTime.now();
    _streamBuffer = '';
    _streamDraft = null;
    _errorMessage = null;
    _retryPrompt = null;
    _hasUnreadReply = false;
    _syncBadge();
    notifyListeners();

    await _consumeStream(
      requestId,
      _clientFor(session).sendMessage(
        message: text,
        conversationId: _conversationId,
        relType: _attachment?.relType,
        relId: _attachment?.relId,
        template: _selectedTemplate,
        tone: _tone,
        length: _length,
        language: _language,
        history: _messages,
        cancelToken: cancel,
      ),
      retryPrompt: text,
    );
  }

  Future<void> regenerateLast(Session session) async {
    _attachSession(session);
    if (isStreaming || _conversationId == null) return;

    final requestId = ++_inFlightRequestId;
    final cancel = CancelToken();
    _activeCancel = cancel;

    _runStatus = AiRunStatus.loading;
    _startedAt = DateTime.now();
    _streamBuffer = '';
    _streamDraft = null;
    _errorMessage = null;
    _hasUnreadReply = false;
    _syncBadge();
    notifyListeners();

    await _consumeStream(
      requestId,
      _clientFor(session).regenerate(
        conversationId: _conversationId!,
        tone: _tone,
        length: _length,
        language: _language,
        cancelToken: cancel,
      ),
    );
  }

  Future<void> _consumeStream(
    int requestId,
    Stream<AiStreamEvent> stream, {
    String? retryPrompt,
  }) async {
    var completed = false;
    final completer = Completer<void>();

    await _streamSub?.cancel();
    _streamSub = stream.listen(
      (event) {
        if (requestId != _inFlightRequestId) return;
        switch (event) {
          case AiStreamStart(
            :final conversationId,
            :final contextChips,
            :final saveTargets,
          ):
            _conversationId ??= conversationId;
            if (contextChips.isNotEmpty) _contextChips = contextChips;
            if (saveTargets.isNotEmpty) _saveTargets = saveTargets;
            notifyListeners();
          case AiStreamDelta(:final text):
            _streamBuffer += text;
            notifyListeners();
          case AiStreamDraftEvent(:final draft):
            _streamDraft = draft;
            notifyListeners();
          case AiStreamFailure(:final message):
            _errorMessage = message;
            _retryPrompt = retryPrompt;
            _runStatus = AiRunStatus.error;
            if (!_isScreenVisible) _hasUnreadReply = true;
            _syncBadge();
            notifyListeners();
          case AiStreamDone(
            :final conversationId,
            :final generationId,
            :final reply,
            :final draft,
            :final contextChips,
            :final saveTargets,
          ):
            completed = true;
            final finalText = reply.isNotEmpty ? reply : _streamBuffer;
            _conversationId ??= conversationId;
            if (contextChips.isNotEmpty) _contextChips = contextChips;
            if (saveTargets.isNotEmpty) _saveTargets = saveTargets;
            _messages.add(
              AiMessageItem(
                outgoing: false,
                text: finalText,
                generationId: generationId,
                draft: draft ?? _streamDraft,
                contextChips: _contextChips,
                saveTargets: _saveTargets,
                template: _selectedTemplate,
                tone: _tone,
                length: _length,
                language: _language,
              ),
            );
            _runStatus = AiRunStatus.idle;
            _streamBuffer = '';
            _streamDraft = null;
            _activeCancel = null;
            if (!_isScreenVisible) _hasUnreadReply = true;
            _syncBadge();
            notifyListeners();
        }
      },
      onError: (Object err) {
        if (requestId != _inFlightRequestId) {
          if (!completer.isCompleted) completer.complete();
          return;
        }
        _runStatus = AiRunStatus.error;
        if (_streamBuffer.trim().isNotEmpty) {
          _messages.add(
            AiMessageItem(
              outgoing: false,
              text: _streamBuffer.trim(),
              draft: _streamDraft,
              contextChips: _contextChips,
              saveTargets: _saveTargets,
            ),
          );
          _streamBuffer = '';
        }
        _errorMessage = aiErrorMessage(err);
        _retryPrompt = retryPrompt;
        _activeCancel = null;
        if (!_isScreenVisible) _hasUnreadReply = true;
        _syncBadge();
        notifyListeners();
        if (!completer.isCompleted) completer.complete();
      },
      onDone: () {
        if (requestId == _inFlightRequestId && !completed) {
          if (_streamBuffer.trim().isNotEmpty) {
            _messages.add(
              AiMessageItem(
                outgoing: false,
                text: _streamBuffer.trim(),
                draft: _streamDraft,
                contextChips: _contextChips,
                saveTargets: _saveTargets,
              ),
            );
          }
          if (_runStatus == AiRunStatus.loading) {
            _runStatus = AiRunStatus.idle;
          }
          _streamBuffer = '';
          _streamDraft = null;
          _activeCancel = null;
          if (!_isScreenVisible && _messages.isNotEmpty) {
            _hasUnreadReply = true;
          }
          _syncBadge();
          notifyListeners();
        }
        if (!completer.isCompleted) completer.complete();
      },
      cancelOnError: true,
    );

    await completer.future;
  }

  void stopStreaming() {
    if (!isStreaming) return;
    _inFlightRequestId++;
    _activeCancel?.cancel('user_stopped');
    _activeCancel = null;
    unawaited(_streamSub?.cancel());
    _streamSub = null;
    if (_streamBuffer.trim().isNotEmpty) {
      _messages.add(
        AiMessageItem(
          outgoing: false,
          text: _streamBuffer.trim(),
          draft: _streamDraft,
          contextChips: _contextChips,
          saveTargets: _saveTargets,
        ),
      );
    }
    _runStatus = AiRunStatus.cancelled;
    _streamBuffer = '';
    _streamDraft = null;
    _syncBadge();
    notifyListeners();
  }

  void newConversation() {
    if (isStreaming) {
      stopStreaming();
    }
    _conversationId = null;
    _messages.clear();
    _errorMessage = null;
    _retryPrompt = null;
    _streamBuffer = '';
    _streamDraft = null;
    _contextChips = const [];
    _runStatus = AiRunStatus.idle;
    _hasUnreadReply = false;
    _syncBadge();
    notifyListeners();
  }

  Future<void> handleAppResumed(Session session) async {
    _attachSession(session);
    if (!isStreaming && _status == null) {
      await _refreshStatusSilently(session);
    }
    notifyListeners();
  }

  void reset() {
    _inFlightRequestId++;
    _activeCancel?.cancel('session_reset');
    _activeCancel = null;
    unawaited(_streamSub?.cancel());
    _streamSub = null;
    _sessionKey = '';
    _status = null;
    _bootstrapping = false;
    _runStatus = AiRunStatus.idle;
    _startedAt = null;
    _errorMessage = null;
    _retryPrompt = null;
    _conversationId = null;
    _attachment = null;
    _selectedTemplate = null;
    _tone = 'Professional';
    _length = 'Medium';
    _language = 'English';
    _draftText = '';
    _messages.clear();
    _streamBuffer = '';
    _streamDraft = null;
    _contextChips = const [];
    _saveTargets = const [];
    _hasUnreadReply = false;
    AppExtensionRegistry.instance.setBadge('ai_assistant', null);
    notifyListeners();
  }
}
