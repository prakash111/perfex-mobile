import 'package:flutter/foundation.dart';

import '../data/cache.dart';

/// Shared registry for active device-cached wizard drafts.
class ActiveDraftStore {
  ActiveDraftStore._();

  static const String indexKey = 'draft/active';

  /// Bumps whenever an active draft entry is saved or cleared.
  static final ValueNotifier<int> revision = ValueNotifier<int>(0);

  /// Records the latest active create draft so Home can offer "Resume draft".
  static Future<void> mark(
    DeviceCache? cache, {
    required String resource,
    required String label,
    required String draftKey,
    String? title,
  }) async {
    if (cache == null) return;
    await cache.put(indexKey, {
      'resource': resource,
      'label': label,
      'draft_key': draftKey,
      if (title != null && title.isNotEmpty) 'title': title,
      'updated_at': DateTime.now().toIso8601String(),
    });
    revision.value++;
  }

  /// Clears the active-draft pointer if it refers to [draftKey] (or unconditionally when null).
  static Future<void> clearIfMatching(
    DeviceCache? cache, {
    String? draftKey,
  }) async {
    if (cache == null) return;
    final current = await cache.read(indexKey);
    if (current is! Map) return;
    if (draftKey == null || current['draft_key']?.toString() == draftKey) {
      await cache.put(indexKey, null);
      revision.value++;
    }
  }

  /// Clears both the draft payload and its active pointer.
  static Future<void> discard(DeviceCache? cache, String draftKey) async {
    if (cache == null) return;
    await cache.put(draftKey, null);
    await clearIfMatching(cache, draftKey: draftKey);
  }

  /// Reads the active create draft only if both the index entry and draft payload exist.
  static Future<Map<String, dynamic>?> readActive(DeviceCache? cache) async {
    if (cache == null) return null;
    final index = await cache.read(indexKey);
    if (index is! Map) return null;
    final draftKey = index['draft_key']?.toString();
    final resource = index['resource']?.toString();
    if (draftKey == null ||
        draftKey.isEmpty ||
        resource == null ||
        resource.isEmpty) {
      return null;
    }
    final payload = await cache.read(draftKey);
    if (payload is! Map || payload.isEmpty) return null;
    return Map<String, dynamic>.from(index);
  }
}
