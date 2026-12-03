// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'repository.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(mobileSession)
final mobileSessionProvider = MobileSessionProvider._();

final class MobileSessionProvider
    extends $FunctionalProvider<Session, Session, Session>
    with $Provider<Session> {
  MobileSessionProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'mobileSessionProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$mobileSessionHash();

  @$internal
  @override
  $ProviderElement<Session> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  Session create(Ref ref) {
    return mobileSession(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(Session value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<Session>(value),
    );
  }
}

String _$mobileSessionHash() => r'c97a6234731a2b8ac22cac88713d9f72b069aea9';
