// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'easynt_service_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The network-setup UDP client. A provider rather than a field so tests can
/// override it with a fake that never opens a socket.

@ProviderFor(easyntService)
final easyntServiceProvider = EasyntServiceProvider._();

/// The network-setup UDP client. A provider rather than a field so tests can
/// override it with a fake that never opens a socket.

final class EasyntServiceProvider
    extends $FunctionalProvider<EasyntService, EasyntService, EasyntService>
    with $Provider<EasyntService> {
  /// The network-setup UDP client. A provider rather than a field so tests can
  /// override it with a fake that never opens a socket.
  EasyntServiceProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'easyntServiceProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$easyntServiceHash();

  @$internal
  @override
  $ProviderElement<EasyntService> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  EasyntService create(Ref ref) {
    return easyntService(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(EasyntService value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<EasyntService>(value),
    );
  }
}

String _$easyntServiceHash() => r'0a657bdf2c16d07920787665b7c90fdcdba1d337';
