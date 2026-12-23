import 'dart:async';
import 'dart:io';

import '../../features/workspace/domain/update_check.dart';
import 'desktop_process.dart';
import 'update_service.dart';

/// How the installer step ended, as far as the app can tell before it closes.
sealed class InstallStartResult {
  const InstallStartResult();
}

/// The installer (Windows) or the swap script (macOS) is running; the app
/// closes next and the installer takes over.
class InstallStarted extends InstallStartResult {
  const InstallStarted();
}

/// Windows: the user refused the permission prompt Setup raised. Nothing was
/// installed.
class InstallDeclined extends InstallStartResult {
  const InstallDeclined();
}

/// macOS: the folder that holds the app cannot be written.
class InstallNotWritable extends InstallStartResult {
  const InstallNotWritable();
}

/// Anything else that kept the installer from starting; [detail] is the
/// system's own words, for the logs only.
class InstallFailed extends InstallStartResult {
  const InstallFailed(this.detail);

  final String detail;
}

/// Starts the downloaded installer. Process work only, no state and no
/// Riverpod; the update provider drives it and tests replace it with a fake.
abstract class UpdateInstaller {
  /// Starts the installer step for the file at [filePath] (the downloaded
  /// version [version]). Completes when the step is running, was refused or
  /// failed; it never closes the app.
  Future<InstallStartResult> start({
    required String filePath,
    required String version,
  });
}

/// Runs [exe] with [args] and returns what the process printed and exited
/// with. A parameter so tests never start a process.
typedef ProcessRun = Future<ProcessResult> Function(
  String exe,
  List<String> args,
);

/// Starts [exe] with [args] as a process that outlives the app.
typedef ProcessStartDetached = Future<void> Function(
  String exe,
  List<String> args,
);

/// A started process, as far as the installer step looks at it.
abstract class SpawnedProcess {
  /// Completes with the exit code when the process ends.
  Future<int> get exitCode;
}

/// Starts [exe] with [args] and returns while it runs. A parameter so tests
/// start no process.
typedef ProcessSpawn = Future<SpawnedProcess> Function(
  String exe,
  List<String> args,
);

class _SystemProcess implements SpawnedProcess {
  _SystemProcess(this._process);

  final Process _process;

  @override
  Future<int> get exitCode => _process.exitCode;
}

/// Normal mode (not detached) because the exit code is read. The child is not
/// in a job that ends with the app, so Setup outlives it. Its output pipes are
/// drained so it can never block on a full pipe.
Future<SpawnedProcess> _defaultSpawn(String exe, List<String> args) async {
  final process = await startProcess(exe, args);
  process.stdout.drain<void>();
  process.stderr.drain<void>();
  return _SystemProcess(process);
}

Future<ProcessResult> _defaultRun(String exe, List<String> args) =>
    runProcess(exe, args);

Future<void> _defaultStartDetached(String exe, List<String> args) =>
    startProcess(exe, args, mode: ProcessStartMode.detached);

/// The installer step of the running computer.
class SystemUpdateInstaller implements UpdateInstaller {
  SystemUpdateInstaller({
    required this.platform,
    this.configDir,
    String? updatesDir,
    ProcessRun? run,
    ProcessSpawn? spawn,
    this.pollInterval = const Duration(milliseconds: 250),
    ProcessStartDetached? startDetached,
    String? resolvedExecutable,
    int? processId,
    Directory? tempDir,
  }) : updatesDir = updatesDir ?? UpdateService.updatesDirPath,
       _run = run ?? _defaultRun,
       _spawn = spawn ?? _defaultSpawn,
       _startDetached = startDetached ?? _defaultStartDetached,
       _resolvedExecutable = resolvedExecutable ?? Platform.resolvedExecutable,
       _pid = processId ?? pid,
       _tempDir = tempDir ?? Directory.systemTemp;

  final UpdatePlatform platform;

  /// The `--config-dir` the app runs with, null for the real profile. The
  /// restarted app gets it back, so a launch on a scratch profile never falls
  /// back to the real one.
  final String? configDir;

  /// The folder of the downloads, where the installer's log goes.
  final String updatesDir;

  /// How often the Windows start looks for Setup's started marker.
  final Duration pollInterval;

  final ProcessRun _run;
  final ProcessSpawn _spawn;
  final ProcessStartDetached _startDetached;
  final String _resolvedExecutable;
  final int _pid;
  final Directory _tempDir;

  String get _logPath => '$updatesDir${Platform.pathSeparator}install.log';

  @override
  Future<InstallStartResult> start({
    required String filePath,
    required String version,
  }) async {
    try {
      if (!File(filePath).existsSync()) {
        return const InstallFailed('the downloaded file is missing');
      }
      return switch (platform) {
        UpdatePlatform.windows => await _startWindows(filePath),
        UpdatePlatform.macos => await _startMac(filePath),
      };
    } on Exception catch (e) {
      return InstallFailed('$e');
    }
  }

  String get _startedMarkerPath =>
      '$updatesDir${Platform.pathSeparator}install-started';

  /// Starts Setup itself, not through an elevating launcher: Setup carries an
  /// `asInvoker` manifest and raises its own permission prompt, which leaves
  /// the user's normal token for the relaunched app (`runasoriginaluser`); a
  /// Setup started elevated would relaunch it elevated.
  ///
  /// Setup writes the marker file once the prompt is accepted. The start
  /// waits for the marker, or for Setup to end first (exit 2: the prompt was
  /// refused). While Setup runs without a marker there is no timeout: the
  /// prompt waits for the user, and Setup is never ended from here.
  Future<InstallStartResult> _startWindows(String filePath) async {
    final marker = File(_startedMarkerPath);
    _deleteFileQuietly(marker);
    final process = await _spawn(
      filePath,
      windowsInstallerArguments(
        logPath: _logPath,
        startedPath: marker.path,
        configDir: configDir,
      ),
    );
    int? exited;
    unawaited(process.exitCode.then((code) => exited = code));
    while (true) {
      if (marker.existsSync()) {
        _deleteFileQuietly(marker);
        return const InstallStarted();
      }
      final code = exited;
      if (code != null) {
        // The marker may have been written just before Setup ended.
        if (marker.existsSync()) {
          _deleteFileQuietly(marker);
          return const InstallStarted();
        }
        return code == windowsSetupDeclinedExit
            ? const InstallDeclined()
            : InstallFailed('Setup exited with code $code');
      }
      await Future<void>.delayed(pollInterval);
    }
  }

  static void _deleteFileQuietly(File f) {
    try {
      if (f.existsSync()) f.deleteSync();
    } on FileSystemException {
      // A stale marker is replaced by the next start anyway.
    }
  }

  Future<InstallStartResult> _startMac(String dmgPath) async {
    final bundle = macAppBundleOf(_resolvedExecutable);
    if (bundle == null) {
      return const InstallFailed('the app does not run from an app bundle');
    }
    final parent = File(bundle).parent.path;
    if (!_isWritable(parent)) return const InstallNotWritable();

    final staging = Directory('$parent/${macStagingName(_pid)}');
    final mount = await _tempDir.createTemp('pgrid_update_mount');
    var attached = false;
    try {
      final attach = await _run('/usr/bin/hdiutil', [
        'attach',
        '-nobrowse',
        '-readonly',
        // The download was checked against its SHA-256 already.
        '-noverify',
        '-noautoopen',
        '-mountpoint',
        mount.path,
        dmgPath,
      ]);
      if (attach.exitCode != 0) {
        return InstallFailed(
          'hdiutil attach failed: ${'${attach.stderr}'.trim()}',
        );
      }
      attached = true;

      final apps = mount
          .listSync()
          .whereType<Directory>()
          .where((d) => d.path.endsWith('.app'))
          .toList();
      if (apps.length != 1) {
        return InstallFailed(
          'the disk image holds ${apps.length} apps, expected one',
        );
      }
      staging.createSync(recursive: true);
      final appName = apps.single.uri.pathSegments.lastWhere(
        (s) => s.isNotEmpty,
      );
      final newBundle = '${staging.path}/$appName';
      final copy = await _run('/usr/bin/ditto', [apps.single.path, newBundle]);
      if (copy.exitCode != 0) {
        _deleteQuietly(staging);
        return InstallFailed('ditto failed: ${'${copy.stderr}'.trim()}');
      }
      await _detach(mount.path);
      attached = false;

      final script = File('${staging.path}/swap.sh');
      script.writeAsStringSync(
        macSwapScript(
          pid: _pid,
          bundle: bundle,
          newBundle: newBundle,
          stagingDir: staging.path,
          configDir: configDir,
          logPath: _logPath,
        ),
      );
      await _startDetached('/bin/sh', [script.path]);
      return const InstallStarted();
    } on Exception {
      _deleteQuietly(staging);
      rethrow;
    } finally {
      if (attached) await _detach(mount.path);
      _deleteQuietly(mount);
    }
  }

  Future<void> _detach(String mountPath) async {
    final r = await _run('/usr/bin/hdiutil', ['detach', mountPath]);
    if (r.exitCode != 0) {
      await _run('/usr/bin/hdiutil', ['detach', '-force', mountPath]);
    }
  }

  /// Whether a file can be created in [dir]: more reliable than the
  /// permission bits (ACLs, read-only volumes, locked folders).
  bool _isWritable(String dir) {
    try {
      final probe = File('$dir/.pgrid_write_probe_$_pid');
      probe.writeAsStringSync('probe', flush: true);
      probe.deleteSync();
      return true;
    } on FileSystemException {
      return false;
    }
  }

  static void _deleteQuietly(Directory d) {
    try {
      if (d.existsSync()) d.deleteSync(recursive: true);
    } on FileSystemException {
      // A leftover temp folder is not worth failing over.
    }
  }
}

/// What Setup exits with when the user refuses the permission prompt it
/// raises for itself (measured: about 2 s after the start, nothing installed).
const windowsSetupDeclinedExit = 2;

/// The installer's arguments, one list item each (the process start quotes
/// them for Windows): silent, no message boxes, no restart, no closing of
/// other programs (the app waits for itself to exit), the app started again
/// afterwards, a log and the marker file Setup writes once it runs, both in
/// the updates folder, and, only when the app runs on a `--config-dir`, that
/// folder again for the restarted app.
List<String> windowsInstallerArguments({
  required String logPath,
  required String startedPath,
  String? configDir,
}) => [
  '/SILENT',
  '/SUPPRESSMSGBOXES',
  '/NORESTART',
  '/NOCLOSEAPPLICATIONS',
  '/RELAUNCH=1',
  '/LOG=${_trimTrailingSeparators(logPath)}',
  '/STARTED=${_trimTrailingSeparators(startedPath)}',
  if (configDir != null && configDir.isNotEmpty)
    '/CONFIGDIR=${_trimTrailingSeparators(configDir)}',
];

/// A path without its trailing separators (a root such as `C:\` keeps its
/// one): a trailing backslash before the closing quote of a quoted argument
/// would escape the quote.
String _trimTrailingSeparators(String path) {
  var end = path.length;
  while (end > 3 && (path[end - 1] == '\\' || path[end - 1] == '/')) {
    end--;
  }
  return path.substring(0, end);
}

/// The app bundle that holds [resolvedExecutable]
/// (`/Applications/Projector Grid.app/Contents/MacOS/projector_grid`), or null
/// when it is not inside one.
String? macAppBundleOf(String resolvedExecutable) {
  final m = RegExp(r'^(.*\.app)/Contents/MacOS/[^/]+$')
      .firstMatch(resolvedExecutable);
  return m?.group(1);
}

/// The hidden folder next to the installed app that holds the new copy while
/// the app still runs.
String macStagingName(int pid) => '.Projector Grid.update-$pid';

/// [value] as one POSIX shell word: single quotes around it, a quote inside
/// closed, escaped and opened again.
String shellQuote(String value) => "'${value.replaceAll("'", "'\\''")}'";

/// How long the swap script waits for the app to exit, in 0.2 s steps (120 s).
const macWaitSteps = 600;

/// The script that replaces the installed app once it has exited: waits for
/// [pid] (and gives up, touching nothing, after [macWaitSteps] steps), moves
/// the old bundle aside and the new one in (the old one goes back when the
/// second move fails), removes the old one and the staging folder, clears the
/// quarantine flag and starts the app again, on [configDir] when it was given.
String macSwapScript({
  required int pid,
  required String bundle,
  required String newBundle,
  required String stagingDir,
  required String? configDir,
  required String logPath,
}) {
  final restartArgs = configDir == null || configDir.isEmpty
      ? ''
      : ' --args ${shellQuote('--config-dir=$configDir')}';
  return '''
#!/bin/sh
exec >> ${shellQuote(logPath)} 2>&1
echo "update: waiting for process $pid"
APP=${shellQuote(bundle)}
NEW=${shellQuote(newBundle)}
STAGE=${shellQuote(stagingDir)}
OLD="\$STAGE/previous.app"
i=0
while kill -0 $pid 2>/dev/null; do
  i=\$((i + 1))
  if [ "\$i" -gt $macWaitSteps ]; then
    echo "update: the app did not exit, nothing was changed"
    rm -rf "\$STAGE"
    exit 0
  fi
  sleep 0.2
done
if mv "\$APP" "\$OLD"; then
  if mv "\$NEW" "\$APP"; then
    echo "update: swapped"
    rm -rf "\$OLD"
    xattr -dr com.apple.quarantine "\$APP"
  else
    echo "update: moving the new app in failed, putting the old one back"
    mv "\$OLD" "\$APP"
  fi
else
  echo "update: moving the old app aside failed, nothing was changed"
fi
rm -rf "\$STAGE"
open -n "\$APP"$restartArgs
''';
}
