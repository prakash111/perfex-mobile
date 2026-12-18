import 'dart:async';

import '../core/extension_registry.dart';
import '../core/session.dart';
import 'ai_assistant/ai_assistant_extension.dart' deferred as ai_ext;
import 'mobile_parity/mobile_parity_extension.dart' deferred as parity_ext;
import '../modules/social_scheduler/social_scheduler_extension.dart'
    deferred as social_ext;

/// Lazily loads registered optional extensions without core screens importing
/// any extension implementation directly.
Future<void> registerAppExtensions({Session? session}) async {
  await AppExtensionRegistry.instance.ensureLoaded('ai_assistant', () async {
    await ai_ext.loadLibrary();
    ai_ext.registerAiAssistantExtension();
  }, session: session);
  await AppExtensionRegistry.instance.ensureLoaded('mobile_parity', () async {
    await parity_ext.loadLibrary();
    parity_ext.registerMobileParityExtension();
  }, session: session);
  await AppExtensionRegistry.instance.ensureLoaded(
    'social_scheduler',
    () async {
      await social_ext.loadLibrary();
      social_ext.registerSocialSchedulerExtension(session: session);
    },
    session: session,
  );
}
