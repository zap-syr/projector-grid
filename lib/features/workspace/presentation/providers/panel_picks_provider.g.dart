// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'panel_picks_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// What the user picked or typed on the panel for the one selected projector,
/// by item id, while the projector does not have it.
///
/// Only the picks made on the bar are here: they show in place of the
/// projector's value. The panel's own `pick` and `value` are what is stored
/// and what the Web page, OSC and several selected projectors go by; a pick
/// made there changes nothing here.
///
/// A pick goes when the projector has it, when another projector is selected,
/// and, once it was sent, when the reader lets go of what was sent: the item
/// left the screen, or the signal, the input or the power changed. One that was
/// only shown in place of an unknown number ([fill]) goes when that is known.

@ProviderFor(PanelPicksNotifier)
final panelPicksProvider = PanelPicksNotifierProvider._();

/// What the user picked or typed on the panel for the one selected projector,
/// by item id, while the projector does not have it.
///
/// Only the picks made on the bar are here: they show in place of the
/// projector's value. The panel's own `pick` and `value` are what is stored
/// and what the Web page, OSC and several selected projectors go by; a pick
/// made there changes nothing here.
///
/// A pick goes when the projector has it, when another projector is selected,
/// and, once it was sent, when the reader lets go of what was sent: the item
/// left the screen, or the signal, the input or the power changed. One that was
/// only shown in place of an unknown number ([fill]) goes when that is known.
final class PanelPicksNotifierProvider
    extends $NotifierProvider<PanelPicksNotifier, Map<String, PanelPick>> {
  /// What the user picked or typed on the panel for the one selected projector,
  /// by item id, while the projector does not have it.
  ///
  /// Only the picks made on the bar are here: they show in place of the
  /// projector's value. The panel's own `pick` and `value` are what is stored
  /// and what the Web page, OSC and several selected projectors go by; a pick
  /// made there changes nothing here.
  ///
  /// A pick goes when the projector has it, when another projector is selected,
  /// and, once it was sent, when the reader lets go of what was sent: the item
  /// left the screen, or the signal, the input or the power changed. One that was
  /// only shown in place of an unknown number ([fill]) goes when that is known.
  PanelPicksNotifierProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'panelPicksProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$panelPicksNotifierHash();

  @$internal
  @override
  PanelPicksNotifier create() => PanelPicksNotifier();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(Map<String, PanelPick> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<Map<String, PanelPick>>(value),
    );
  }
}

String _$panelPicksNotifierHash() =>
    r'ed231e6f8c4ed335f0f42c1596e7f5b7837dede4';

/// What the user picked or typed on the panel for the one selected projector,
/// by item id, while the projector does not have it.
///
/// Only the picks made on the bar are here: they show in place of the
/// projector's value. The panel's own `pick` and `value` are what is stored
/// and what the Web page, OSC and several selected projectors go by; a pick
/// made there changes nothing here.
///
/// A pick goes when the projector has it, when another projector is selected,
/// and, once it was sent, when the reader lets go of what was sent: the item
/// left the screen, or the signal, the input or the power changed. One that was
/// only shown in place of an unknown number ([fill]) goes when that is known.

abstract class _$PanelPicksNotifier extends $Notifier<Map<String, PanelPick>> {
  Map<String, PanelPick> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref =
        this.ref as $Ref<Map<String, PanelPick>, Map<String, PanelPick>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<Map<String, PanelPick>, Map<String, PanelPick>>,
              Map<String, PanelPick>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
