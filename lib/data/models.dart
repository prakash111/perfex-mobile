import 'package:freezed_annotation/freezed_annotation.dart';
part 'models.freezed.dart';
part 'models.g.dart';

@freezed
abstract class MenuEntry with _$MenuEntry {
  const factory MenuEntry({
    required String name,
    required String label,
    String? icon,
  }) = _MenuEntry;
  factory MenuEntry.fromJson(Map<String, dynamic> json) =>
      _$MenuEntryFromJson(json);
}
