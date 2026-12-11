// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'arrange_availability_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// What decides whether the Arrange commands can run: the view, Alignment
/// mode and the size of the selection. The Windows menu bar, the macOS menu
/// bar and the card menu all read it, and [ArrangeAvailability] compares by
/// value, so a menu rebuilds only when one of the three changes.

@ProviderFor(arrangeAvailability)
final arrangeAvailabilityProvider = ArrangeAvailabilityProvider._();

/// What decides whether the Arrange commands can run: the view, Alignment
/// mode and the size of the selection. The Windows menu bar, the macOS menu
/// bar and the card menu all read it, and [ArrangeAvailability] compares by
/// value, so a menu rebuilds only when one of the three changes.

final class ArrangeAvailabilityProvider
    extends
        $FunctionalProvider<
          ArrangeAvailability,
          ArrangeAvailability,
          ArrangeAvailability
        >
    with $Provider<ArrangeAvailability> {
  /// What decides whether the Arrange commands can run: the view, Alignment
  /// mode and the size of the selection. The Windows menu bar, the macOS menu
  /// bar and the card menu all read it, and [ArrangeAvailability] compares by
  /// value, so a menu rebuilds only when one of the three changes.
  ArrangeAvailabilityProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'arrangeAvailabilityProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$arrangeAvailabilityHash();

  @$internal
  @override
  $ProviderElement<ArrangeAvailability> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  ArrangeAvailability create(Ref ref) {
    return arrangeAvailability(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(ArrangeAvailability value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<ArrangeAvailability>(value),
    );
  }
}

String _$arrangeAvailabilityHash() =>
    r'58482a3efa3f4a18d1d42abb62ec5f9db248ad7d';
