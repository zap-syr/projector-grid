// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'update_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The version the app runs, `2.1.0+14`, as the platform reports it. A
/// provider so tests set it without asking the platform.

@ProviderFor(appVersion)
final appVersionProvider = AppVersionProvider._();

/// The version the app runs, `2.1.0+14`, as the platform reports it. A
/// provider so tests set it without asking the platform.

final class AppVersionProvider
    extends $FunctionalProvider<AsyncValue<String>, String, FutureOr<String>>
    with $FutureModifier<String>, $FutureProvider<String> {
  /// The version the app runs, `2.1.0+14`, as the platform reports it. A
  /// provider so tests set it without asking the platform.
  AppVersionProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'appVersionProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$appVersionHash();

  @$internal
  @override
  $FutureProviderElement<String> $createElement($ProviderPointer pointer) =>
      $FutureProviderElement(pointer);

  @override
  FutureOr<String> create(Ref ref) {
    return appVersion(ref);
  }
}

String _$appVersionHash() => r'2f5c5c53592b347dbf146ca22f92fde2babd4332';

/// The release feed client, on `--update-feed` when given. A provider so
/// tests replace it with a fake that never opens a socket.

@ProviderFor(updateService)
final updateServiceProvider = UpdateServiceProvider._();

/// The release feed client, on `--update-feed` when given. A provider so
/// tests replace it with a fake that never opens a socket.

final class UpdateServiceProvider
    extends $FunctionalProvider<UpdateService, UpdateService, UpdateService>
    with $Provider<UpdateService> {
  /// The release feed client, on `--update-feed` when given. A provider so
  /// tests replace it with a fake that never opens a socket.
  UpdateServiceProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'updateServiceProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$updateServiceHash();

  @$internal
  @override
  $ProviderElement<UpdateService> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  UpdateService create(Ref ref) {
    return updateService(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(UpdateService value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<UpdateService>(value),
    );
  }
}

String _$updateServiceHash() => r'32608dea40c146cc1cec83f5416c6d4227164e23';

/// The installer this computer needs.

@ProviderFor(updatePlatform)
final updatePlatformProvider = UpdatePlatformProvider._();

/// The installer this computer needs.

final class UpdatePlatformProvider
    extends $FunctionalProvider<UpdatePlatform, UpdatePlatform, UpdatePlatform>
    with $Provider<UpdatePlatform> {
  /// The installer this computer needs.
  UpdatePlatformProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'updatePlatformProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$updatePlatformHash();

  @$internal
  @override
  $ProviderElement<UpdatePlatform> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  UpdatePlatform create(Ref ref) {
    return updatePlatform(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(UpdatePlatform value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<UpdatePlatform>(value),
    );
  }
}

String _$updatePlatformHash() => r'b82afff57f28ba7f038f125fa40920e7386c4477';

/// The installer step of this computer, on the `--config-dir` the app runs
/// with. A provider so tests replace it with a fake that starts no process.

@ProviderFor(updateInstaller)
final updateInstallerProvider = UpdateInstallerProvider._();

/// The installer step of this computer, on the `--config-dir` the app runs
/// with. A provider so tests replace it with a fake that starts no process.

final class UpdateInstallerProvider
    extends
        $FunctionalProvider<UpdateInstaller, UpdateInstaller, UpdateInstaller>
    with $Provider<UpdateInstaller> {
  /// The installer step of this computer, on the `--config-dir` the app runs
  /// with. A provider so tests replace it with a fake that starts no process.
  UpdateInstallerProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'updateInstallerProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$updateInstallerHash();

  @$internal
  @override
  $ProviderElement<UpdateInstaller> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  UpdateInstaller create(Ref ref) {
    return updateInstaller(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(UpdateInstaller value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<UpdateInstaller>(value),
    );
  }
}

String _$updateInstallerHash() => r'd4870b76d3c8dddbe767118810e6c8639517f12b';

/// How long after the first frame the startup check waits, so it never
/// competes with loading the project and the first poll.

@ProviderFor(updateStartupDelay)
final updateStartupDelayProvider = UpdateStartupDelayProvider._();

/// How long after the first frame the startup check waits, so it never
/// competes with loading the project and the first poll.

final class UpdateStartupDelayProvider
    extends $FunctionalProvider<Duration, Duration, Duration>
    with $Provider<Duration> {
  /// How long after the first frame the startup check waits, so it never
  /// competes with loading the project and the first poll.
  UpdateStartupDelayProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'updateStartupDelayProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$updateStartupDelayHash();

  @$internal
  @override
  $ProviderElement<Duration> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  Duration create(Ref ref) {
    return updateStartupDelay(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(Duration value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<Duration>(value),
    );
  }
}

String _$updateStartupDelayHash() =>
    r'894091c8b91b19faa6f988c43d12415f8c6cbc60';

/// The status bar entry, or null when nothing is to be announced: no found
/// version, or the user skipped it.

@ProviderFor(updateStatusEntry)
final updateStatusEntryProvider = UpdateStatusEntryProvider._();

/// The status bar entry, or null when nothing is to be announced: no found
/// version, or the user skipped it.

final class UpdateStatusEntryProvider
    extends
        $FunctionalProvider<
          UpdateStatusEntry?,
          UpdateStatusEntry?,
          UpdateStatusEntry?
        >
    with $Provider<UpdateStatusEntry?> {
  /// The status bar entry, or null when nothing is to be announced: no found
  /// version, or the user skipped it.
  UpdateStatusEntryProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'updateStatusEntryProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$updateStatusEntryHash();

  @$internal
  @override
  $ProviderElement<UpdateStatusEntry?> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  UpdateStatusEntry? create(Ref ref) {
    return updateStatusEntry(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(UpdateStatusEntry? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<UpdateStatusEntry?>(value),
    );
  }
}

String _$updateStatusEntryHash() => r'4d7e60ece5eccf7701353bf1bef17f47a27ed7f0';

/// Looks for a newer release and downloads it on request. The download lives
/// here, not in a dialog: closing the dialog leaves it running.

@ProviderFor(UpdateNotifier)
final updateProvider = UpdateNotifierProvider._();

/// Looks for a newer release and downloads it on request. The download lives
/// here, not in a dialog: closing the dialog leaves it running.
final class UpdateNotifierProvider
    extends $NotifierProvider<UpdateNotifier, UpdateState> {
  /// Looks for a newer release and downloads it on request. The download lives
  /// here, not in a dialog: closing the dialog leaves it running.
  UpdateNotifierProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'updateProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$updateNotifierHash();

  @$internal
  @override
  UpdateNotifier create() => UpdateNotifier();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(UpdateState value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<UpdateState>(value),
    );
  }
}

String _$updateNotifierHash() => r'd5d0d3dcd39d0982c2e5f1a0e96a44a5065e6af9';

/// Looks for a newer release and downloads it on request. The download lives
/// here, not in a dialog: closing the dialog leaves it running.

abstract class _$UpdateNotifier extends $Notifier<UpdateState> {
  UpdateState build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<UpdateState, UpdateState>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<UpdateState, UpdateState>,
              UpdateState,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
