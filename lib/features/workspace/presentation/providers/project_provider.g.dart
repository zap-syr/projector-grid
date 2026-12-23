// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'project_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The open dialog, as a provider so tests never open a real one.

@ProviderFor(projectOpenDialog)
final projectOpenDialogProvider = ProjectOpenDialogProvider._();

/// The open dialog, as a provider so tests never open a real one.

final class ProjectOpenDialogProvider
    extends
        $FunctionalProvider<
          NativeOpenDialog,
          NativeOpenDialog,
          NativeOpenDialog
        >
    with $Provider<NativeOpenDialog> {
  /// The open dialog, as a provider so tests never open a real one.
  ProjectOpenDialogProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'projectOpenDialogProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$projectOpenDialogHash();

  @$internal
  @override
  $ProviderElement<NativeOpenDialog> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  NativeOpenDialog create(Ref ref) {
    return projectOpenDialog(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(NativeOpenDialog value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<NativeOpenDialog>(value),
    );
  }
}

String _$projectOpenDialogHash() => r'd50c4edaaa3c61d002a38584f627cefecf328e56';

/// The save dialog of Save As, as a provider so tests never open a real one.

@ProviderFor(projectSaveDialog)
final projectSaveDialogProvider = ProjectSaveDialogProvider._();

/// The save dialog of Save As, as a provider so tests never open a real one.

final class ProjectSaveDialogProvider
    extends
        $FunctionalProvider<
          NativeSaveDialog,
          NativeSaveDialog,
          NativeSaveDialog
        >
    with $Provider<NativeSaveDialog> {
  /// The save dialog of Save As, as a provider so tests never open a real one.
  ProjectSaveDialogProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'projectSaveDialogProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$projectSaveDialogHash();

  @$internal
  @override
  $ProviderElement<NativeSaveDialog> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  NativeSaveDialog create(Ref ref) {
    return projectSaveDialog(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(NativeSaveDialog value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<NativeSaveDialog>(value),
    );
  }
}

String _$projectSaveDialogHash() => r'5c5bfb85963b7ce8b7d08ca1f34cfd71c915a927';

@ProviderFor(ProjectStateNotifier)
final projectStateProvider = ProjectStateNotifierProvider._();

final class ProjectStateNotifierProvider
    extends $NotifierProvider<ProjectStateNotifier, ProjectState> {
  ProjectStateNotifierProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'projectStateProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$projectStateNotifierHash();

  @$internal
  @override
  ProjectStateNotifier create() => ProjectStateNotifier();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(ProjectState value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<ProjectState>(value),
    );
  }
}

String _$projectStateNotifierHash() =>
    r'425891859746786e038c88f6c4df59f7afb07728';

abstract class _$ProjectStateNotifier extends $Notifier<ProjectState> {
  ProjectState build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<ProjectState, ProjectState>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<ProjectState, ProjectState>,
              ProjectState,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
