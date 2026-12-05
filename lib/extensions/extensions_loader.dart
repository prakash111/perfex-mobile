import 'dart:async';

import '../core/extension_registry.dart';
import '../core/session.dart';
import 'ai_assistant/ai_assistant_extension.dart' deferred as ai_ext;

/// Lazily loads registered optional extensions without core screens importing
/// any extension implementation directly.
Future<void> registerAppExtensions({Session? session}) async {
  await AppExtensionRegistry.instance.ensureLoaded('ai_assistant', () async {
    await ai_ext.loadLibrary();
    ai_ext.registerAiAssistantExtension();
  }, session: session);
}
