import 'dart:async';

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:projector_grid/core/services/update_installer.dart';
import 'package:projector_grid/core/services/update_service.dart';
import 'package:projector_grid/features/workspace/domain/update_check.dart';
import 'package:projector_grid/features/workspace/presentation/providers/update_provider.dart';

const fakeSha =
    'abababababababababababababababababababababababababababababababab';

/// The running version the widget tests use.
const fakeAppVersion = '2.1.0+14';

/// A release of the feed, `v2.2.0` unless told otherwise.
ReleaseInfo fakeRelease({
  String tag = 'v2.2.0',
  String body =
      '## Added\n- Check for Updates\n- A Lamp hours column\n\n'
      '## Fixed\n- The Offline count lags no more',
  DateTime? publishedAt,
  int size = 24600000,
  String sha = fakeSha,
}) => ReleaseInfo(
  tag: tag,
  name: 'Projector Grid $tag',
  body: body,
  htmlUrl: 'https://example.test/releases/$tag',
  // Local noon, so the date reads the same in every time zone.
  publishedAt: publishedAt ?? DateTime(2027, 1, 20, 12),
  prerelease: false,
  draft: false,
  assets: [
    ReleaseAsset(
      name: 'ProjectorGrid_Setup.exe',
      downloadUrl: 'https://example.test/ProjectorGrid_Setup.exe',
      size: size,
      digest: 'sha256:$sha',
    ),
    ReleaseAsset(
      name: 'ProjectorGrid-macOS.dmg',
      downloadUrl: 'https://example.test/ProjectorGrid-macOS.dmg',
      size: size,
      digest: 'sha256:$sha',
    ),
  ],
);

/// The offer a check makes of [release] for the Windows installer.
UpdateOffer fakeOffer({ReleaseInfo? release}) {
  final result = evaluateRelease(
    release: release ?? fakeRelease(),
    current: SemVer.tryParse(fakeAppVersion)!,
    platform: UpdatePlatform.windows,
  );
  return (result as UpdateCheckOffer).offer;
}

/// The checked time every fake state carries.
final fakeCheckedAt = DateTime(2027, 1, 20, 14, 32);

/// A state of [phase] with the data that phase has.
UpdateState fakeUpdateState(
  UpdatePhase phase, {
  UpdateFailure? failure,
  int received = 11200000,
  int? total,
}) {
  final offer = fakeOffer();
  final base = (currentVersion: fakeAppVersion, lastCheckedAt: fakeCheckedAt);
  return switch (phase) {
    UpdatePhase.idle => const UpdateState(phase: UpdatePhase.idle),
    UpdatePhase.checking => UpdateState(
      phase: phase,
      currentVersion: base.currentVersion,
    ),
    UpdatePhase.upToDate => UpdateState(
      phase: phase,
      currentVersion: base.currentVersion,
      lastCheckedAt: base.lastCheckedAt,
      release: fakeRelease(tag: 'v2.1.0'),
    ),
    UpdatePhase.available => UpdateState(
      phase: phase,
      currentVersion: base.currentVersion,
      lastCheckedAt: base.lastCheckedAt,
      offer: offer,
    ),
    UpdatePhase.downloading => UpdateState(
      phase: phase,
      currentVersion: base.currentVersion,
      lastCheckedAt: base.lastCheckedAt,
      offer: offer,
      received: received,
      total: total ?? offer.asset.size,
    ),
    UpdatePhase.ready || UpdatePhase.installing => UpdateState(
      phase: phase,
      currentVersion: base.currentVersion,
      lastCheckedAt: base.lastCheckedAt,
      offer: offer,
      filePath: '/updates/2.2.0/ProjectorGrid_Setup.exe',
    ),
    UpdatePhase.error => UpdateState(
      phase: phase,
      currentVersion: base.currentVersion,
      lastCheckedAt: base.lastCheckedAt,
      failure:
          failure ??
          const UpdateFailure(UpdateStage.check, UpdateFailureReason.noNetwork),
    ),
  };
}

/// The error state of a failed install: the offer and the downloaded file
/// are still there.
UpdateState installFailureState(UpdateFailureReason reason) => UpdateState(
  phase: UpdatePhase.error,
  currentVersion: fakeAppVersion,
  lastCheckedAt: fakeCheckedAt,
  offer: fakeOffer(),
  filePath: '/updates/2.2.0/ProjectorGrid_Setup.exe',
  failure: UpdateFailure(UpdateStage.install, reason),
);

/// The notifier with its state set by the test, and the calls it got
/// recorded: it never reaches a service.
class FakeUpdateNotifier extends UpdateNotifier {
  FakeUpdateNotifier(this.initial);

  final UpdateState initial;
  final calls = <String>[];

  @override
  UpdateState build() => initial;

  void set(UpdateState s) => state = s;

  @override
  Future<void> checkNow() async => calls.add('checkNow');

  @override
  Future<void> download() async => calls.add('download');

  @override
  void cancelDownload() => calls.add('cancelDownload');

  @override
  void skipVersion() => calls.add('skipVersion');

  @override
  void dismiss() => calls.add('dismiss');

  @override
  void requestInstall() => calls.add('requestInstall');

  @override
  void cancelInstall() => calls.add('cancelInstall');

  @override
  Future<bool> reopenAfterInstallError() async {
    calls.add('reopenAfterInstallError');
    return true;
  }

  @override
  Future<bool> startInstaller() async {
    calls.add('startInstaller');
    return true;
  }
}

/// An installer step the test steers: no process, no file.
class FakeUpdateInstaller implements UpdateInstaller {
  InstallStartResult result = const InstallStarted();
  Completer<void>? gate;
  final starts = <({String filePath, String version})>[];

  /// Runs when a start begins, to see what had happened by then.
  void Function()? onStart;

  @override
  Future<InstallStartResult> start({
    required String filePath,
    required String version,
  }) async {
    starts.add((filePath: filePath, version: version));
    onStart?.call();
    await gate?.future;
    return result;
  }
}

/// A feed and downloader the test steers: no socket, no file.
class FakeUpdateService implements UpdateService {
  Future<ReleaseInfo> Function() onFetch = () async => fakeRelease();
  Future<String> Function(
    UpdateAsset asset,
    String version,
    UpdateProgress onProgress,
    UpdateCancelToken token,
  )?
  onDownload;
  String? existing;

  /// Answers the check for an earlier download instead of [existing], e.g.
  /// with the real file check.
  Future<String?> Function(UpdateAsset asset, String version)? onExisting;

  int fetchCalls = 0;
  final downloads = <String>[];

  @override
  Future<ReleaseInfo> fetchLatest({required String appVersion}) {
    fetchCalls++;
    return onFetch();
  }

  @override
  Future<String> download({
    required UpdateAsset asset,
    required String version,
    required String appVersion,
    required UpdateProgress onProgress,
    required UpdateCancelToken cancelToken,
  }) {
    downloads.add(version);
    final handler = onDownload;
    return handler == null
        ? Future.value('/updates/$version/${asset.name}')
        : handler(asset, version, onProgress, cancelToken);
  }

  @override
  Future<String?> existingVerifiedDownload({
    required UpdateAsset asset,
    required String version,
  }) async => onExisting == null ? existing : onExisting!(asset, version);

  @override
  void dispose() {}

  @override
  Uri get feed => Uri();
  @override
  Duration get connectTimeout => Duration.zero;
  @override
  Duration get checkTimeout => Duration.zero;
  @override
  Duration get idleTimeout => Duration.zero;
}

/// The overrides every update widget test needs: the running version, the
/// platform's installer and a service that never opens a socket.
List<Override> updateBaseOverrides(
  FakeUpdateService service, {
  UpdatePlatform platform = UpdatePlatform.windows,
  UpdateInstaller? installer,
}) => [
  updateServiceProvider.overrideWithValue(service),
  updateInstallerProvider.overrideWithValue(installer ?? FakeUpdateInstaller()),
  appVersionProvider.overrideWith((ref) async => fakeAppVersion),
  updatePlatformProvider.overrideWithValue(platform),
];
