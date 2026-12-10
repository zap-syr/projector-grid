// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'device_setup_account_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The device setup account this build carries, or null when it was built
/// without one (network setup of new projectors is then unavailable). A
/// provider rather than the global so widgets and tests decide per scope.

@ProviderFor(deviceSetupAccount)
final deviceSetupAccountProvider = DeviceSetupAccountProvider._();

/// The device setup account this build carries, or null when it was built
/// without one (network setup of new projectors is then unavailable). A
/// provider rather than the global so widgets and tests decide per scope.

final class DeviceSetupAccountProvider
    extends $FunctionalProvider<EasyntAccount?, EasyntAccount?, EasyntAccount?>
    with $Provider<EasyntAccount?> {
  /// The device setup account this build carries, or null when it was built
  /// without one (network setup of new projectors is then unavailable). A
  /// provider rather than the global so widgets and tests decide per scope.
  DeviceSetupAccountProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'deviceSetupAccountProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$deviceSetupAccountHash();

  @$internal
  @override
  $ProviderElement<EasyntAccount?> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  EasyntAccount? create(Ref ref) {
    return deviceSetupAccount(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(EasyntAccount? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<EasyntAccount?>(value),
    );
  }
}

String _$deviceSetupAccountHash() =>
    r'8a95386ad18b24aab88c8c6eb763521f12a2eea7';
