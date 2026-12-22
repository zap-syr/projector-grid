// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'panel_search_request_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// Counts the asks to open the panel's find bar from outside the control bar
/// (Ctrl+F on the canvas). The control bar listens and opens the bar; the
/// number itself means nothing.

@ProviderFor(PanelSearchRequestNotifier)
final panelSearchRequestProvider = PanelSearchRequestNotifierProvider._();

/// Counts the asks to open the panel's find bar from outside the control bar
/// (Ctrl+F on the canvas). The control bar listens and opens the bar; the
/// number itself means nothing.
final class PanelSearchRequestNotifierProvider
    extends $NotifierProvider<PanelSearchRequestNotifier, int> {
  /// Counts the asks to open the panel's find bar from outside the control bar
  /// (Ctrl+F on the canvas). The control bar listens and opens the bar; the
  /// number itself means nothing.
  PanelSearchRequestNotifierProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'panelSearchRequestProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$panelSearchRequestNotifierHash();

  @$internal
  @override
  PanelSearchRequestNotifier create() => PanelSearchRequestNotifier();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(int value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<int>(value),
    );
  }
}

String _$panelSearchRequestNotifierHash() =>
    r'bfabc3fef2f7497b8ab5d1e5070ff2ae4d6314e2';

/// Counts the asks to open the panel's find bar from outside the control bar
/// (Ctrl+F on the canvas). The control bar listens and opens the bar; the
/// number itself means nothing.

abstract class _$PanelSearchRequestNotifier extends $Notifier<int> {
  int build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<int, int>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<int, int>,
              int,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
