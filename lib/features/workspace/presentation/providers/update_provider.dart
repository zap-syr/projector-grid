import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../../core/services/app_log_file.dart';
import '../../../../core/services/app_config_dir.dart';
import '../../../../core/services/launch_args.dart';
import '../../../../core/services/update_installer.dart';
import '../../../../core/services/update_service.dart';
import '../../domain/log_event.dart';
import '../../domain/update_check.dart';
import 'app_settings_provider.dart';
import 'event_log_provider.dart';

part 'update_provider.g.dart';

/// The version the app runs, `2.1.0+14`, as the platform reports it. A
/// provider so tests set it without asking the platform.
@Riverpod(keepAlive: true)
Future<String> appVersion(Ref ref) async {
  final info = await PackageInfo.fromPlatform();
  return '${info.version}+${info.buildNumber}';
}

/// The release feed client, on `--update-feed` when given. A provider so
/// tests replace it with a fake that never opens a socket.
@Riverpod(keepAlive: true)
UpdateService updateService(Ref ref) {
  final service = UpdateService(
    feed: Uri.parse(updateFeedOverride ?? defaultUpdateFeedUrl),
  );
  ref.onDispose(service.dispose);
  return service;
}

/// The installer this computer needs.
@Riverpod(keepAlive: true)
UpdatePlatform updatePlatform(Ref ref) =>
    defaultTargetPlatform == TargetPlatform.macOS
    ? UpdatePlatform.macos
    : UpdatePlatform.windows;

/// The installer step of this computer, on the `--config-dir` the app runs
/// with. A provider so tests replace it with a fake that starts no process.
@Riverpod(keepAlive: true)
UpdateInstaller updateInstaller(Ref ref) => SystemUpdateInstaller(
  platform: ref.watch(updatePlatformProvider),
  configDir: appConfigDirOverride,
);

/// How long after the first frame the startup check waits, so it never
/// competes with loading the project and the first poll.
@Riverpod(keepAlive: true)
Duration updateStartupDelay(Ref ref) => const Duration(seconds: 5);

enum UpdatePhase {
  /// Nothing known yet, or the user skipped the found version.
  idle,
  checking,
  upToDate,

  /// [UpdateState.offer] is set.
  available,

  /// [UpdateState.offer], [UpdateState.received] and [UpdateState.total].
  downloading,

  /// [UpdateState.offer] and [UpdateState.filePath]: downloaded and verified.
  ready,

  /// *Install and Restart* was pressed: the app is closing (the unsaved
  /// changes question first) and then starts the installer. Same fields as
  /// [ready]. Ends in `ready` (the question was cancelled), `error` (stage
  /// install) or with the app gone.
  installing,

  /// [UpdateState.failure] says where and why; [UpdateState.offer] is set
  /// when the release was found (a failed download or install; a failed
  /// install keeps [UpdateState.filePath] too), [UpdateState.release] when it
  /// was read at all.
  error,
}

/// What the update dialog and the status bar show. One immutable value;
/// which fields are set follows [phase].
class UpdateState {
  final UpdatePhase phase;

  /// The running version (`2.1.0+14`); null until the first check read it.
  final String? currentVersion;

  /// When the last check finished with any result, and whether it was the
  /// startup one. They survive the phases that follow.
  final DateTime? lastCheckedAt;
  final bool lastCheckWasStartup;

  final UpdateOffer? offer;
  final ReleaseInfo? release;
  final int received;
  final int? total;
  final String? filePath;
  final UpdateFailure? failure;

  const UpdateState({
    required this.phase,
    this.currentVersion,
    this.lastCheckedAt,
    this.lastCheckWasStartup = false,
    this.offer,
    this.release,
    this.received = 0,
    this.total,
    this.filePath,
    this.failure,
  });

  /// The download progress, 0 to 1; null when the size is unknown.
  double? get progress {
    final t = total;
    if (t == null || t <= 0) return null;
    return (received / t).clamp(0.0, 1.0);
  }
}

/// The quiet status bar entry: a found version and how far it is.
class UpdateStatusEntry {
  final String version;
  final UpdatePhase phase;
  final double? progress;

  const UpdateStatusEntry({
    required this.version,
    required this.phase,
    required this.progress,
  });

  @override
  bool operator ==(Object other) =>
      other is UpdateStatusEntry &&
      other.version == version &&
      other.phase == phase &&
      other.progress == progress;

  @override
  int get hashCode => Object.hash(version, phase, progress);
}

/// The status bar entry, or null when nothing is to be announced: no found
/// version, or the user skipped it.
@Riverpod(keepAlive: true)
UpdateStatusEntry? updateStatusEntry(Ref ref) {
  final state = ref.watch(updateProvider);
  final skipped = ref.watch(
    appSettingsProvider.select((s) => s.skippedUpdateVersion),
  );
  final offer = state.offer;
  if (offer == null || state.phase == UpdatePhase.idle) return null;
  final version = '${offer.version}';
  if (!showsUpdateEntry(offeredVersion: version, skippedVersion: skipped)) {
    return null;
  }
  return UpdateStatusEntry(
    version: version,
    phase: state.phase,
    progress: state.phase == UpdatePhase.downloading ? state.progress : null,
  );
}

/// Looks for a newer release and downloads it on request. The download lives
/// here, not in a dialog: closing the dialog leaves it running.
@Riverpod(keepAlive: true)
class UpdateNotifier extends _$UpdateNotifier {
  String? _currentVersion;
  DateTime? _lastCheckedAt;
  bool _lastCheckWasStartup = false;

  bool _checking = false;
  Timer? _startupTimer;
  bool _startupRequested = false;
  final _startupDone = Completer<void>();

  UpdateCancelToken? _downloadCancel;
  int _downloadId = 0;

  /// The service call of the download that ran last, to wait for before a
  /// new one starts: a cancelled one is still deleting its part file.
  Future<void>? _running;

  String? _loggedFoundVersion;

  @override
  UpdateState build() {
    ref.onDispose(() {
      _startupTimer?.cancel();
      _downloadCancel?.cancel();
      if (!_startupDone.isCompleted) _startupDone.complete();
    });
    return const UpdateState(phase: UpdatePhase.idle);
  }

  UpdateState _emit(
    UpdatePhase phase, {
    UpdateOffer? offer,
    ReleaseInfo? release,
    int received = 0,
    int? total,
    String? filePath,
    UpdateFailure? failure,
  }) => state = UpdateState(
    phase: phase,
    currentVersion: _currentVersion,
    lastCheckedAt: _lastCheckedAt,
    lastCheckWasStartup: _lastCheckWasStartup,
    offer: offer,
    release: release,
    received: received,
    total: total,
    filePath: filePath,
    failure: failure,
  );

  void _log(LogSeverity severity, String message) {
    ref
        .read(eventLogProvider.notifier)
        .log(
          LogEvent(
            severity: severity,
            type: LogEventType.command,
            message: message,
          ),
        );
  }

  /// The check the app runs once after it starts, when Preferences allow it.
  /// Waits the startup delay, then only sets the state: it never opens a
  /// dialog, and a failure stays quiet (an event log row, state `error`).
  /// The future completes when it is over.
  Future<void> startupCheck() {
    if (_startupRequested) return _startupDone.future;
    _startupRequested = true;
    bool enabled() => ref.read(appSettingsProvider).checkForUpdatesAtStartup;
    if (!enabled()) {
      _startupDone.complete();
      return _startupDone.future;
    }
    _startupTimer = Timer(ref.read(updateStartupDelayProvider), () async {
      try {
        // A manual check that ran meanwhile has answered already.
        if (ref.mounted && enabled() && _lastCheckedAt == null) {
          await _check(startup: true);
        }
      } finally {
        if (!_startupDone.isCompleted) _startupDone.complete();
      }
    });
    return _startupDone.future;
  }

  /// A check the user asked for. While a download runs or is ready it
  /// changes nothing, and while a check runs it starts no second request.
  Future<void> checkNow() => _check(startup: false);

  Future<void> _check({required bool startup}) async {
    if (_checking) return;
    if (state.phase == UpdatePhase.downloading ||
        state.phase == UpdatePhase.ready ||
        state.phase == UpdatePhase.installing) {
      return;
    }
    _checking = true;
    try {
      final version = await ref.read(appVersionProvider.future);
      if (!ref.mounted) return;
      _currentVersion = version;
      _emit(UpdatePhase.checking);
      final current = SemVer.tryParse(version)!;
      final label = startup ? 'startup' : 'manual';

      final ReleaseInfo release;
      try {
        release = await ref
            .read(updateServiceProvider)
            .fetchLatest(appVersion: '$current');
      } on UpdateFailure catch (failure) {
        if (!ref.mounted) return;
        _finishCheck(startup);
        _emit(UpdatePhase.error, failure: failure);
        _logCheckFailure(label, failure, null);
        return;
      }
      if (!ref.mounted) return;

      final result = evaluateRelease(
        release: release,
        current: current,
        platform: ref.read(updatePlatformProvider),
      );
      _finishCheck(startup);
      switch (result) {
        case UpdateCheckUpToDate(:final latestTag):
          _emit(UpdatePhase.upToDate, release: release);
          AppLog.info(
            'Update check ($label): up to date, latest release is $latestTag, '
            'running $version',
          );
        case UpdateCheckFailed(:final failure):
          _emit(UpdatePhase.error, release: release, failure: failure);
          _logCheckFailure(label, failure, release);
        case UpdateCheckOffer(:final offer):
          await _offerFound(offer, label);
      }
    } catch (e, stack) {
      // Whatever it was, the dialog must not stay on "Checking".
      AppLog.error('Update check', e, stack);
      if (ref.mounted) {
        final failure = UpdateFailure(
          UpdateStage.check,
          UpdateFailureReason.badResponse,
          detail: '$e',
        );
        _emit(UpdatePhase.error, failure: failure);
        _logCheckFailure(startup ? 'startup' : 'manual', failure, null);
      }
    } finally {
      _checking = false;
    }
  }

  void _finishCheck(bool startup) {
    _lastCheckedAt = clock.now();
    _lastCheckWasStartup = startup;
  }

  void _logCheckFailure(
    String label,
    UpdateFailure failure,
    ReleaseInfo? release,
  ) {
    final subject = release == null ? '' : ' for ${release.tag}';
    _log(
      LogSeverity.warning,
      'Update check failed$subject: ${updateFailureText(failure)}',
    );
    AppLog.warn(
      'Update check ($label) failed: ${failure.reason.name}'
      '${failure.httpStatus == null ? '' : ', HTTP ${failure.httpStatus}'}'
      '${failure.detail == null ? '' : ', ${failure.detail}'}',
    );
  }

  Future<void> _offerFound(UpdateOffer offer, String label) async {
    final existing = await ref
        .read(updateServiceProvider)
        .existingVerifiedDownload(
          asset: offer.asset,
          version: '${offer.version}',
        );
    if (!ref.mounted) return;
    final version = '${offer.version}';
    final note = existing == null
        ? ''
        : ', already downloaded and verified: $existing';
    if (_loggedFoundVersion != version || existing != null) {
      _loggedFoundVersion = version;
      _log(LogSeverity.info, 'Update $version available$note');
    }
    AppLog.info(
      'Update check ($label): $version available, running $_currentVersion',
    );
    if (existing != null) {
      _emit(UpdatePhase.ready, offer: offer, filePath: existing);
    } else {
      _emit(UpdatePhase.available, offer: offer);
    }
  }

  /// Downloads the offered installer and checks its SHA-256. The state goes
  /// downloading, then ready, or error (stage download) with the reason.
  Future<void> download() async {
    final offer = state.offer;
    if (offer == null ||
        (state.phase != UpdatePhase.available &&
            state.phase != UpdatePhase.error)) {
      return;
    }
    final version = '${offer.version}';
    // Choosing to download a version that was skipped takes the skip back.
    if (ref.read(appSettingsProvider).skippedUpdateVersion == version) {
      ref.read(appSettingsProvider.notifier).setSkippedUpdateVersion(null);
    }
    final id = ++_downloadId;
    final cancel = _downloadCancel = UpdateCancelToken();
    final total = offer.asset.size;
    _emit(UpdatePhase.downloading, offer: offer, total: total);

    final previous = _running;
    final run = Completer<void>();
    _running = run.future;
    try {
      await previous;
      if (!ref.mounted || id != _downloadId) return;
      final throttle = ProgressThrottle();
      final path = await ref
          .read(updateServiceProvider)
          .download(
            asset: offer.asset,
            version: version,
            appVersion: '${SemVer.tryParse(_currentVersion!)!}',
            cancelToken: cancel,
            onProgress: (received, total) {
              if (!ref.mounted || id != _downloadId) return;
              if (throttle.shouldEmit(clock.now(), received, total)) {
                _emit(
                  UpdatePhase.downloading,
                  offer: offer,
                  received: received,
                  total: total,
                );
              }
            },
          );
      if (!ref.mounted || id != _downloadId) return;
      _emit(UpdatePhase.ready, offer: offer, filePath: path);
      _log(
        LogSeverity.success,
        'Update $version downloaded and verified: $path',
      );
    } on UpdateCancelled {
      // cancelDownload() already put the state back.
    } on UpdateFailure catch (failure) {
      if (!ref.mounted || id != _downloadId) return;
      _emit(UpdatePhase.error, offer: offer, failure: failure);
      _log(
        LogSeverity.error,
        'Update $version download failed: ${updateFailureText(failure)}',
      );
      AppLog.warn(
        'Update download failed: ${failure.reason.name}'
        '${failure.detail == null ? '' : ', ${failure.detail}'}',
      );
    } catch (e, stack) {
      AppLog.error('Update download', e, stack);
      if (ref.mounted && id == _downloadId) {
        final failure = UpdateFailure(
          UpdateStage.download,
          UpdateFailureReason.noNetwork,
          detail: '$e',
        );
        _emit(UpdatePhase.error, offer: offer, failure: failure);
        _log(
          LogSeverity.error,
          'Update $version download failed: ${updateFailureText(failure)}',
        );
      }
    } finally {
      run.complete();
    }
  }

  /// *Install and Restart*: only from `ready`. Sets `installing`, which the
  /// main screen answers with the close sequence (the unsaved changes
  /// question, then [startInstaller]); a second press while installing finds
  /// another phase and does nothing.
  void requestInstall() {
    final offer = state.offer;
    final path = state.filePath;
    if (state.phase != UpdatePhase.ready || offer == null || path == null) {
      return;
    }
    _emit(UpdatePhase.installing, offer: offer, filePath: path);
  }

  /// The unsaved changes question was cancelled: back to `ready`, nothing
  /// was started and nothing is logged.
  void cancelInstall() {
    final offer = state.offer;
    final path = state.filePath;
    if (state.phase != UpdatePhase.installing ||
        _installerStarted ||
        offer == null ||
        path == null) {
      return;
    }
    _emit(UpdatePhase.ready, offer: offer, filePath: path);
  }

  bool _installerStarted = false;
  bool _reopening = false;

  /// Opening the dialog after a failed install (declined, failed, not
  /// writable): when the downloaded file is still there and its checksum
  /// holds, the state is `ready` again, so the user can press *Install and
  /// Restart* again. A file that is gone or no longer matches puts it back to
  /// `available` (a mismatching file is deleted by the check), to download
  /// again. No log row: the install failure was logged when it happened.
  ///
  /// Returns false when nothing was done: another call is checking the file
  /// right now, or the state is not a failed install. Hashing the file takes
  /// a moment, so the dialog opens after this completes and never shows the
  /// error card first. Other errors and phases are left as they are.
  Future<bool> reopenAfterInstallError() async {
    final offer = state.offer;
    if (_reopening ||
        state.phase != UpdatePhase.error ||
        state.failure?.stage != UpdateStage.install ||
        offer == null ||
        state.filePath == null) {
      return false;
    }
    _reopening = true;
    try {
      final verified = await ref
          .read(updateServiceProvider)
          .existingVerifiedDownload(
            asset: offer.asset,
            version: '${offer.version}',
          );
      if (!ref.mounted || state.phase != UpdatePhase.error) return true;
      if (verified == null) {
        _emit(UpdatePhase.available, offer: offer);
      } else {
        _emit(UpdatePhase.ready, offer: offer, filePath: verified);
      }
      return true;
    } finally {
      _reopening = false;
    }
  }

  /// Starts the downloaded installer, the last step before the app closes.
  /// Returns true when it is running (the caller closes the app now), false
  /// after it set the error state (stage install) with the reason; the
  /// download stays where it is. Runs once per install request.
  Future<bool> startInstaller() async {
    final offer = state.offer;
    final path = state.filePath;
    if (state.phase != UpdatePhase.installing ||
        _installerStarted ||
        offer == null ||
        path == null) {
      return false;
    }
    _installerStarted = true;
    final version = '${offer.version}';
    InstallStartResult result;
    try {
      result = await ref
          .read(updateInstallerProvider)
          .start(filePath: path, version: version);
    } catch (e, stack) {
      AppLog.error('Update install', e, stack);
      result = InstallFailed('$e');
    }
    if (result is InstallStarted) {
      // The app closes now; the flag stays set so nothing starts twice.
      if (ref.mounted) {
        _log(
          LogSeverity.info,
          'Installing update $version: installer started, the app closes now',
        );
      }
      AppLog.info('Update $version: installer started, the app closes now');
      return true;
    }
    _installerStarted = false;
    if (!ref.mounted) return false;
    final (reason, detail) = switch (result) {
      InstallDeclined() => (UpdateFailureReason.installDeclined, null),
      InstallNotWritable() => (UpdateFailureReason.notWritable, null),
      InstallFailed(detail: final why) => (
        UpdateFailureReason.installFailed,
        why,
      ),
      InstallStarted() => throw StateError('handled above'),
    };
    final failure = UpdateFailure(UpdateStage.install, reason, detail: detail);
    _emit(UpdatePhase.error, offer: offer, filePath: path, failure: failure);
    _log(
      LogSeverity.error,
      'Update $version install failed: ${updateFailureText(failure)}',
    );
    AppLog.warn(
      'Update install failed: ${reason.name}'
      '${detail == null ? '' : ', $detail'}',
    );
    return false;
  }

  /// Stops the download and goes back to `available`; the part file is
  /// deleted.
  void cancelDownload() {
    final offer = state.offer;
    if (state.phase != UpdatePhase.downloading || offer == null) return;
    _downloadId++;
    _downloadCancel?.cancel();
    _emit(UpdatePhase.available, offer: offer);
  }

  /// *Skip This Version*: remembers the version, the status entry goes, and
  /// the state returns to idle. A later release is announced again.
  void skipVersion() {
    final offer = state.offer;
    if (offer == null ||
        (state.phase != UpdatePhase.available &&
            state.phase != UpdatePhase.error)) {
      return;
    }
    ref
        .read(appSettingsProvider.notifier)
        .setSkippedUpdateVersion('${offer.version}');
    _emit(UpdatePhase.idle);
  }

  /// *Later* or closing the dialog. A found update stays (state and status
  /// entry); a result nobody needs any more (up to date, a failed check)
  /// clears to idle.
  void dismiss() {
    if (state.phase == UpdatePhase.upToDate ||
        (state.phase == UpdatePhase.error && state.offer == null)) {
      _emit(UpdatePhase.idle);
    }
  }
}
