// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'panel_targets_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The selected projectors as the panel's items check them. Its value equality
/// dedupes the telemetry ticks and card drags, so no item is asked again over
/// them; each item then `select`s its own answer, so a change of selection
/// rebuilds only the items it changes something for.

@ProviderFor(panelTargets)
final panelTargetsProvider = PanelTargetsProvider._();

/// The selected projectors as the panel's items check them. Its value equality
/// dedupes the telemetry ticks and card drags, so no item is asked again over
/// them; each item then `select`s its own answer, so a change of selection
/// rebuilds only the items it changes something for.

final class PanelTargetsProvider
    extends $FunctionalProvider<PanelTargets, PanelTargets, PanelTargets>
    with $Provider<PanelTargets> {
  /// The selected projectors as the panel's items check them. Its value equality
  /// dedupes the telemetry ticks and card drags, so no item is asked again over
  /// them; each item then `select`s its own answer, so a change of selection
  /// rebuilds only the items it changes something for.
  PanelTargetsProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'panelTargetsProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$panelTargetsHash();

  @$internal
  @override
  $ProviderElement<PanelTargets> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  PanelTargets create(Ref ref) {
    return panelTargets(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(PanelTargets value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<PanelTargets>(value),
    );
  }
}

String _$panelTargetsHash() => r'a4ced35f81cb46e113bde5f4c9f395fcab695c04';
