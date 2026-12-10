// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'arrange_grid_settings_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The gaps and the order of the last Arrange in Grid, kept while the app
/// runs (not saved): the next dialog opens with them. Rows and Columns are
/// not kept, they always start from the number of selected projectors.

@ProviderFor(ArrangeGridSettingsNotifier)
final arrangeGridSettingsProvider = ArrangeGridSettingsNotifierProvider._();

/// The gaps and the order of the last Arrange in Grid, kept while the app
/// runs (not saved): the next dialog opens with them. Rows and Columns are
/// not kept, they always start from the number of selected projectors.
final class ArrangeGridSettingsNotifierProvider
    extends
        $NotifierProvider<ArrangeGridSettingsNotifier, ArrangeGridSettings> {
  /// The gaps and the order of the last Arrange in Grid, kept while the app
  /// runs (not saved): the next dialog opens with them. Rows and Columns are
  /// not kept, they always start from the number of selected projectors.
  ArrangeGridSettingsNotifierProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'arrangeGridSettingsProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$arrangeGridSettingsNotifierHash();

  @$internal
  @override
  ArrangeGridSettingsNotifier create() => ArrangeGridSettingsNotifier();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(ArrangeGridSettings value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<ArrangeGridSettings>(value),
    );
  }
}

String _$arrangeGridSettingsNotifierHash() =>
    r'6a1578d523ce908d7348a2796f4003e4f7fc41c4';

/// The gaps and the order of the last Arrange in Grid, kept while the app
/// runs (not saved): the next dialog opens with them. Rows and Columns are
/// not kept, they always start from the number of selected projectors.

abstract class _$ArrangeGridSettingsNotifier
    extends $Notifier<ArrangeGridSettings> {
  ArrangeGridSettings build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<ArrangeGridSettings, ArrangeGridSettings>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<ArrangeGridSettings, ArrangeGridSettings>,
              ArrangeGridSettings,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
