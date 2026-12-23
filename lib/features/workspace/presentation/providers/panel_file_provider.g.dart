// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'panel_file_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The save dialog of the export, as a provider so tests never open a real
/// one.

@ProviderFor(panelSaveDialog)
final panelSaveDialogProvider = PanelSaveDialogProvider._();

/// The save dialog of the export, as a provider so tests never open a real
/// one.

final class PanelSaveDialogProvider
    extends
        $FunctionalProvider<
          NativeSaveDialog,
          NativeSaveDialog,
          NativeSaveDialog
        >
    with $Provider<NativeSaveDialog> {
  /// The save dialog of the export, as a provider so tests never open a real
  /// one.
  PanelSaveDialogProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'panelSaveDialogProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$panelSaveDialogHash();

  @$internal
  @override
  $ProviderElement<NativeSaveDialog> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  NativeSaveDialog create(Ref ref) {
    return panelSaveDialog(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(NativeSaveDialog value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<NativeSaveDialog>(value),
    );
  }
}

String _$panelSaveDialogHash() => r'597e50970e5fbaf42717bf83fa1ca2d6bc5adc4d';

/// The open dialog of the import, for the same reason.

@ProviderFor(panelOpenDialog)
final panelOpenDialogProvider = PanelOpenDialogProvider._();

/// The open dialog of the import, for the same reason.

final class PanelOpenDialogProvider
    extends
        $FunctionalProvider<
          NativeOpenDialog,
          NativeOpenDialog,
          NativeOpenDialog
        >
    with $Provider<NativeOpenDialog> {
  /// The open dialog of the import, for the same reason.
  PanelOpenDialogProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'panelOpenDialogProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$panelOpenDialogHash();

  @$internal
  @override
  $ProviderElement<NativeOpenDialog> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  NativeOpenDialog create(Ref ref) {
    return panelOpenDialog(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(NativeOpenDialog value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<NativeOpenDialog>(value),
    );
  }
}

String _$panelOpenDialogHash() => r'a81fd61c5241bf00a23802b9e7be34b8b04cc054';

/// The export of the panel to a file and the import of one. The state is
/// whether one of the two has its file dialog open or its file at work; a
/// second one is not started then.
///
/// Nothing here sends to a projector or knows the open project.

@ProviderFor(PanelFileNotifier)
final panelFileProvider = PanelFileNotifierProvider._();

/// The export of the panel to a file and the import of one. The state is
/// whether one of the two has its file dialog open or its file at work; a
/// second one is not started then.
///
/// Nothing here sends to a projector or knows the open project.
final class PanelFileNotifierProvider
    extends $NotifierProvider<PanelFileNotifier, bool> {
  /// The export of the panel to a file and the import of one. The state is
  /// whether one of the two has its file dialog open or its file at work; a
  /// second one is not started then.
  ///
  /// Nothing here sends to a projector or knows the open project.
  PanelFileNotifierProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'panelFileProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$panelFileNotifierHash();

  @$internal
  @override
  PanelFileNotifier create() => PanelFileNotifier();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(bool value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<bool>(value),
    );
  }
}

String _$panelFileNotifierHash() => r'e02746a0e7cbd5ce3a4bc87d19cbbf241019a889';

/// The export of the panel to a file and the import of one. The state is
/// whether one of the two has its file dialog open or its file at work; a
/// second one is not started then.
///
/// Nothing here sends to a projector or knows the open project.

abstract class _$PanelFileNotifier extends $Notifier<bool> {
  bool build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<bool, bool>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<bool, bool>,
              bool,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
