// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'models.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;

/// @nodoc
mixin _$MenuEntry {

 String get name; String get label; String? get icon;
/// Create a copy of MenuEntry
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$MenuEntryCopyWith<MenuEntry> get copyWith => _$MenuEntryCopyWithImpl<MenuEntry>(this as MenuEntry, _$identity);

  /// Serializes this MenuEntry to a JSON map.
  Map<String, dynamic> toJson();


@override
bool operator ==(Object other) {
  final _this = this as MenuEntry;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is MenuEntry&&(identical(other.name, _this.name) || other.name == _this.name)&&(identical(other.label, _this.label) || other.label == _this.label)&&(identical(other.icon, _this.icon) || other.icon == _this.icon));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
  final _this = this as MenuEntry;
  return Object.hash(runtimeType,_this.name,_this.label,_this.icon);
}

@override
String toString() {
  final _this = this as MenuEntry;
  return 'MenuEntry(name: ${_this.name}, label: ${_this.label}, icon: ${_this.icon})';
}


}

/// @nodoc
abstract mixin class $MenuEntryCopyWith<$Res>  {
  factory $MenuEntryCopyWith(MenuEntry value, $Res Function(MenuEntry) _then) = _$MenuEntryCopyWithImpl;
@useResult
$Res call({
 String name, String label, String? icon
});




}
/// @nodoc
class _$MenuEntryCopyWithImpl<$Res>
    implements $MenuEntryCopyWith<$Res> {
  _$MenuEntryCopyWithImpl(this._self, this._then);

  final MenuEntry _self;
  final $Res Function(MenuEntry) _then;

/// Create a copy of MenuEntry
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? name = null,Object? label = null,Object? icon = freezed,}) {
  return _then(MenuEntry(
name: null == name ? _self.name : name // ignore: cast_nullable_to_non_nullable
as String,label: null == label ? _self.label : label // ignore: cast_nullable_to_non_nullable
as String,icon: freezed == icon ? _self.icon : icon // ignore: cast_nullable_to_non_nullable
as String?,
  ));
}

}


/// Adds pattern-matching-related methods to [MenuEntry].
extension MenuEntryPatterns on MenuEntry {
/// A variant of `map` that fallback to returning `orElse`.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case _:
///     return orElse();
/// }
/// ```

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _MenuEntry value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _MenuEntry() when $default != null:
return $default(_that);case _:
  return orElse();

}
}
/// A `switch`-like method, using callbacks.
///
/// Callbacks receives the raw object, upcasted.
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case final Subclass2 value:
///     return ...;
/// }
/// ```

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _MenuEntry value)  $default,){
final _that = this;
switch (_that) {
case _MenuEntry():
return $default(_that);case _:
  throw StateError('Unexpected subclass');

}
}
/// A variant of `map` that fallback to returning `null`.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case _:
///     return null;
/// }
/// ```

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _MenuEntry value)?  $default,){
final _that = this;
switch (_that) {
case _MenuEntry() when $default != null:
return $default(_that);case _:
  return null;

}
}
/// A variant of `when` that fallback to an `orElse` callback.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case _:
///     return orElse();
/// }
/// ```

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String name,  String label,  String? icon)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _MenuEntry() when $default != null:
return $default(_that.name,_that.label,_that.icon);case _:
  return orElse();

}
}
/// A `switch`-like method, using callbacks.
///
/// As opposed to `map`, this offers destructuring.
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case Subclass2(:final field2):
///     return ...;
/// }
/// ```

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String name,  String label,  String? icon)  $default,) {final _that = this;
switch (_that) {
case _MenuEntry():
return $default(_that.name,_that.label,_that.icon);case _:
  throw StateError('Unexpected subclass');

}
}
/// A variant of `when` that fallback to returning `null`
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case _:
///     return null;
/// }
/// ```

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String name,  String label,  String? icon)?  $default,) {final _that = this;
switch (_that) {
case _MenuEntry() when $default != null:
return $default(_that.name,_that.label,_that.icon);case _:
  return null;

}
}

}

/// @nodoc
@JsonSerializable()

class _MenuEntry implements MenuEntry {
  const _MenuEntry({required this.name, required this.label, this.icon});
  factory _MenuEntry.fromJson(Map<String, dynamic> json) => _$MenuEntryFromJson(json);

@override final  String name;
@override final  String label;
@override final  String? icon;

/// Create a copy of MenuEntry
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$MenuEntryCopyWith<_MenuEntry> get copyWith => __$MenuEntryCopyWithImpl<_MenuEntry>(this, _$identity);

@override
Map<String, dynamic> toJson() {
  return _$MenuEntryToJson(this, );
}

@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _MenuEntry&&(identical(other.name, name) || other.name == name)&&(identical(other.label, label) || other.label == label)&&(identical(other.icon, icon) || other.icon == icon));
}

@JsonKey(includeFromJson: false, includeToJson: false)
@override
int get hashCode {
    return Object.hash(runtimeType,name,label,icon);
}

@override
String toString() {
    return 'MenuEntry(name: $name, label: $label, icon: $icon)';
}


}

/// @nodoc
abstract mixin class _$MenuEntryCopyWith<$Res> implements $MenuEntryCopyWith<$Res> {
  factory _$MenuEntryCopyWith(_MenuEntry value, $Res Function(_MenuEntry) _then) = __$MenuEntryCopyWithImpl;
@override @useResult
$Res call({
 String name, String label, String? icon
});




}
/// @nodoc
class __$MenuEntryCopyWithImpl<$Res>
    implements _$MenuEntryCopyWith<$Res> {
  __$MenuEntryCopyWithImpl(this._self, this._then);

  final _MenuEntry _self;
  final $Res Function(_MenuEntry) _then;

/// Create a copy of MenuEntry
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? name = null,Object? label = null,Object? icon = freezed,}) {
  return _then(_MenuEntry(
name: null == name ? _self.name : name // ignore: cast_nullable_to_non_nullable
as String,label: null == label ? _self.label : label // ignore: cast_nullable_to_non_nullable
as String,icon: freezed == icon ? _self.icon : icon // ignore: cast_nullable_to_non_nullable
as String?,
  ));
}


}

// dart format on
