import 'package:flutter_riverpod/flutter_riverpod.dart';

enum SocialAiStatus { idle, loading, completed, error }

class SocialAiCaptionState {
  final SocialAiStatus status;
  final String action;
  final String prompt;
  final String tone;
  final String generatedText;
  final String? previousContent;
  final String? errorMessage;

  const SocialAiCaptionState({
    this.status = SocialAiStatus.idle,
    this.action = 'generate',
    this.prompt = '',
    this.tone = 'professional',
    this.generatedText = '',
    this.previousContent,
    this.errorMessage,
  });

  bool get isLoading => status == SocialAiStatus.loading;

  SocialAiCaptionState copyWith({
    SocialAiStatus? status,
    String? action,
    String? prompt,
    String? tone,
    String? generatedText,
    String? previousContent,
    bool clearPrevious = false,
    String? errorMessage,
    bool clearError = false,
  }) {
    return SocialAiCaptionState(
      status: status ?? this.status,
      action: action ?? this.action,
      prompt: prompt ?? this.prompt,
      tone: tone ?? this.tone,
      generatedText: generatedText ?? this.generatedText,
      previousContent: clearPrevious
          ? null
          : (previousContent ?? this.previousContent),
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

typedef SocialAiFetcher =
    Future<String> Function(
      String prompt,
      String tone, {
      String action,
      String content,
      List<String> networks,
      int? maxChars,
    });

class SocialAiCaptionNotifier extends Notifier<SocialAiCaptionState> {
  int _activeRequestId = 0;

  @override
  SocialAiCaptionState build() => const SocialAiCaptionState();

  void updatePrompt(String prompt) {
    state = state.copyWith(prompt: prompt, clearError: true);
  }

  void updateTone(String tone) {
    state = state.copyWith(tone: tone);
  }

  void recordPreviousContent(String content) {
    state = state.copyWith(previousContent: content);
  }

  Future<void> run({
    required String action,
    required String prompt,
    required String content,
    required String tone,
    required SocialAiFetcher fetcher,
    List<String> networks = const [],
    int? maxChars,
  }) async {
    final trimmedPrompt = prompt.trim();
    final trimmedContent = content.trim();
    if (action == 'generate' &&
        trimmedPrompt.isEmpty &&
        trimmedContent.isEmpty) {
      state = state.copyWith(
        status: SocialAiStatus.error,
        errorMessage: 'Please enter a topic or prompt first.',
      );
      return;
    }
    if (action != 'generate' &&
        trimmedContent.isEmpty &&
        trimmedPrompt.isEmpty) {
      state = state.copyWith(
        status: SocialAiStatus.error,
        errorMessage: 'Please write some post content first.',
      );
      return;
    }

    final requestId = ++_activeRequestId;
    state = state.copyWith(
      status: SocialAiStatus.loading,
      action: action,
      prompt: trimmedPrompt,
      tone: tone,
      clearError: true,
    );

    try {
      final result = await fetcher(
        trimmedPrompt,
        tone,
        action: action,
        content: trimmedContent,
        networks: networks,
        maxChars: maxChars,
      );
      if (requestId != _activeRequestId) return;
      state = state.copyWith(
        status: SocialAiStatus.completed,
        generatedText: result.trim(),
        clearError: true,
      );
    } catch (_) {
      if (requestId != _activeRequestId) return;
      state = state.copyWith(
        status: SocialAiStatus.error,
        errorMessage: 'Could not generate AI content. Please try again.',
      );
    }
  }

  Future<void> generate({
    required String prompt,
    required String tone,
    required SocialAiFetcher fetcher,
  }) => run(
    action: 'generate',
    prompt: prompt,
    content: '',
    tone: tone,
    fetcher: fetcher,
  );

  void clearPreview() {
    state = state.copyWith(
      status: SocialAiStatus.idle,
      generatedText: '',
      clearError: true,
    );
  }

  void reset() {
    _activeRequestId++;
    state = const SocialAiCaptionState();
  }
}

final socialAiCaptionProvider =
    NotifierProvider<SocialAiCaptionNotifier, SocialAiCaptionState>(
      SocialAiCaptionNotifier.new,
    );
