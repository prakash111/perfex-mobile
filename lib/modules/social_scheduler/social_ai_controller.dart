import 'package:flutter_riverpod/flutter_riverpod.dart';

enum SocialAiStatus { idle, loading, completed, error }

class SocialAiCaptionState {
  final SocialAiStatus status;
  final String prompt;
  final String tone;
  final String generatedText;
  final String? errorMessage;

  const SocialAiCaptionState({
    this.status = SocialAiStatus.idle,
    this.prompt = '',
    this.tone = 'professional',
    this.generatedText = '',
    this.errorMessage,
  });

  bool get isLoading => status == SocialAiStatus.loading;

  SocialAiCaptionState copyWith({
    SocialAiStatus? status,
    String? prompt,
    String? tone,
    String? generatedText,
    String? errorMessage,
    bool clearError = false,
  }) {
    return SocialAiCaptionState(
      status: status ?? this.status,
      prompt: prompt ?? this.prompt,
      tone: tone ?? this.tone,
      generatedText: generatedText ?? this.generatedText,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

typedef SocialAiFetcher = Future<String> Function(String prompt, String tone);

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

  Future<void> generate({
    required String prompt,
    required String tone,
    required SocialAiFetcher fetcher,
  }) async {
    final trimmed = prompt.trim();
    if (trimmed.isEmpty) {
      state = state.copyWith(
        status: SocialAiStatus.error,
        errorMessage: 'Please enter a prompt first.',
      );
      return;
    }

    final requestId = ++_activeRequestId;
    state = state.copyWith(
      status: SocialAiStatus.loading,
      prompt: trimmed,
      tone: tone,
      clearError: true,
    );

    try {
      final result = await fetcher(trimmed, tone);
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

  void reset() {
    _activeRequestId++;
    state = const SocialAiCaptionState();
  }
}

final socialAiCaptionProvider =
    NotifierProvider<SocialAiCaptionNotifier, SocialAiCaptionState>(
      SocialAiCaptionNotifier.new,
    );
