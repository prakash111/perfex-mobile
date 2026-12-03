// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'models.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

_MenuEntry _$MenuEntryFromJson(Map<String, dynamic> json) => _MenuEntry(
  name: json['name'] as String,
  label: json['label'] as String,
  icon: json['icon'] as String?,
);

Map<String, dynamic> _$MenuEntryToJson(_MenuEntry instance) =>
    <String, dynamic>{
      'name': instance.name,
      'label': instance.label,
      'icon': instance.icon,
    };
