// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'panel_at_once_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The numbers of the panel that are sent at once, without Set: what they show
/// while several projectors are selected or the value cannot be asked, and
/// their commands on the way.
///
/// Kept here and not by the row: one built anew (another page, the find bar)
/// must not send a second command beside the first, and still shows the number.
/// With one projector selected its number is in `panelPicksProvider`, as with
/// Set.
///
/// A sent number is let go once another number of its entry gets through to a
/// selected projector, from whatever source; the earlier numbers the item sent
/// for the same selection are none.

@ProviderFor(PanelAtOnceNotifier)
final panelAtOnceProvider = PanelAtOnceNotifierProvider._();

/// The numbers of the panel that are sent at once, without Set: what they show
/// while several projectors are selected or the value cannot be asked, and
/// their commands on the way.
///
/// Kept here and not by the row: one built anew (another page, the find bar)
/// must not send a second command beside the first, and still shows the number.
/// With one projector selected its number is in `panelPicksProvider`, as with
/// Set.
///
/// A sent number is let go once another number of its entry gets through to a
/// selected projector, from whatever source; the earlier numbers the item sent
/// for the same selection are none.
final class PanelAtOnceNotifierProvider
    extends $NotifierProvider<PanelAtOnceNotifier, PanelAtOnce> {
  /// The numbers of the panel that are sent at once, without Set: what they show
  /// while several projectors are selected or the value cannot be asked, and
  /// their commands on the way.
  ///
  /// Kept here and not by the row: one built anew (another page, the find bar)
  /// must not send a second command beside the first, and still shows the number.
  /// With one projector selected its number is in `panelPicksProvider`, as with
  /// Set.
  ///
  /// A sent number is let go once another number of its entry gets through to a
  /// selected projector, from whatever source; the earlier numbers the item sent
  /// for the same selection are none.
  PanelAtOnceNotifierProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'panelAtOnceProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$panelAtOnceNotifierHash();

  @$internal
  @override
  PanelAtOnceNotifier create() => PanelAtOnceNotifier();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(PanelAtOnce value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<PanelAtOnce>(value),
    );
  }
}

String _$panelAtOnceNotifierHash() =>
    r'ba7d16d5601c88d4de0b15e4e9bedcc682386a47';

/// The numbers of the panel that are sent at once, without Set: what they show
/// while several projectors are selected or the value cannot be asked, and
/// their commands on the way.
///
/// Kept here and not by the row: one built anew (another page, the find bar)
/// must not send a second command beside the first, and still shows the number.
/// With one projector selected its number is in `panelPicksProvider`, as with
/// Set.
///
/// A sent number is let go once another number of its entry gets through to a
/// selected projector, from whatever source; the earlier numbers the item sent
/// for the same selection are none.

abstract class _$PanelAtOnceNotifier extends $Notifier<PanelAtOnce> {
  PanelAtOnce build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<PanelAtOnce, PanelAtOnce>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<PanelAtOnce, PanelAtOnce>,
              PanelAtOnce,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
