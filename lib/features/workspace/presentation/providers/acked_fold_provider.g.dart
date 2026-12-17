// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'acked_fold_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// What the user chose for each panel's Acknowledged fold, kept for the app
/// session only (never saved): a panel is rebuilt every time it opens, and
/// without this its fold fell back to the default rule each time. A panel
/// with no entry still follows that rule.

@ProviderFor(AckedFold)
final ackedFoldProvider = AckedFoldProvider._();

/// What the user chose for each panel's Acknowledged fold, kept for the app
/// session only (never saved): a panel is rebuilt every time it opens, and
/// without this its fold fell back to the default rule each time. A panel
/// with no entry still follows that rule.
final class AckedFoldProvider
    extends $NotifierProvider<AckedFold, Map<AckedFoldPanel, bool>> {
  /// What the user chose for each panel's Acknowledged fold, kept for the app
  /// session only (never saved): a panel is rebuilt every time it opens, and
  /// without this its fold fell back to the default rule each time. A panel
  /// with no entry still follows that rule.
  AckedFoldProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'ackedFoldProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$ackedFoldHash();

  @$internal
  @override
  AckedFold create() => AckedFold();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(Map<AckedFoldPanel, bool> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<Map<AckedFoldPanel, bool>>(value),
    );
  }
}

String _$ackedFoldHash() => r'16a027c5ea3a30738d33a125f5531efd4f110e12';

/// What the user chose for each panel's Acknowledged fold, kept for the app
/// session only (never saved): a panel is rebuilt every time it opens, and
/// without this its fold fell back to the default rule each time. A panel
/// with no entry still follows that rule.

abstract class _$AckedFold extends $Notifier<Map<AckedFoldPanel, bool>> {
  Map<AckedFoldPanel, bool> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref =
        this.ref as $Ref<Map<AckedFoldPanel, bool>, Map<AckedFoldPanel, bool>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<Map<AckedFoldPanel, bool>, Map<AckedFoldPanel, bool>>,
              Map<AckedFoldPanel, bool>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
