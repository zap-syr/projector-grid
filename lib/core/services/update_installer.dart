import 'dart:convert';
import 'dart:io';

import '../../features/workspace/domain/update_check.dart';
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

/// Windows: the user refused the permission prompt. Nothing was started.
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

Future<ProcessResult> _defaultRun(String exe, List<String> args) =>
    Process.run(exe, args);

Future<void> _defaultStartDetached(String exe, List<String> args) =>
    Process.start(exe, args, mode: ProcessStartMode.detached);

/// The installer step of the running computer.
class SystemUpdateInstaller implements UpdateInstaller {
  SystemUpdateInstaller({
    required this.platform,
    this.configDir,
    String? updatesDir,
    ProcessRun? run,
    ProcessStartDetached? startDetached,
    String? resolvedExecutable,
    int? processId,
    Directory? tempDir,
  }) : updatesDir = updatesDir ?? UpdateService.updatesDirPath,
       _run = run ?? _defaultRun,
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

  final ProcessRun _run;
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

  Future<InstallStartResult> _startWindows(String filePath) async {
    final script = windowsLaunchScript(
      installerPath: filePath,
      arguments: windowsInstallerArguments(
        logPath: _logPath,
        configDir: configDir,
      ),
    );
    final result = await _run(windowsPowerShellPath(), [
      '-NoProfile',
      '-NonInteractive',
      '-WindowStyle',
      'Hidden',
      // Plain text on stderr, not the XML PowerShell wraps it in otherwise.
      '-OutputFormat',
      'Text',
      '-EncodedCommand',
      encodePowerShellCommand(script),
    ]);
    return switch (result.exitCode) {
      0 => const InstallStarted(),
      windowsUserCancelledExit => const InstallDeclined(),
      final code => InstallFailed(
        'the launcher exited with code $code: ${'${result.stderr}'.trim()}',
      ),
    };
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

/// PowerShell's own exit code for "the user cancelled the permission prompt"
/// (ERROR_CANCELLED).
const windowsUserCancelledExit = 1223;

/// The Windows PowerShell that ships with every supported Windows, by its
/// full path so a program of the same name earlier on the PATH is not run.
String windowsPowerShellPath() {
  final root = Platform.environment['SystemRoot'];
  return root == null
      ? 'powershell.exe'
      : '$root\\System32\\WindowsPowerShell\\v1.0\\powershell.exe';
}

/// The installer's command line, as one string, in the quoting Setup reads:
/// silent, no message boxes, no restart, no closing of other programs (the
/// app waits for itself to exit), the app started again afterwards, a log in
/// the updates folder and, only when the app runs on a `--config-dir`, that
/// folder again for the restarted app.
String windowsInstallerArguments({required String logPath, String? configDir}) {
  final args = [
    '/SILENT',
    '/SUPPRESSMSGBOXES',
    '/NORESTART',
    '/NOCLOSEAPPLICATIONS',
    '/RELAUNCH=1',
    '/LOG="${_trimTrailingSeparators(logPath)}"',
    if (configDir != null && configDir.isNotEmpty)
      '/CONFIGDIR="${_trimTrailingSeparators(configDir)}"',
  ];
  return args.join(' ');
}

/// A path as it goes inside quotes on a Windows command line: a trailing
/// backslash would escape the closing quote.
String _trimTrailingSeparators(String path) {
  var end = path.length;
  while (end > 3 && (path[end - 1] == '\\' || path[end - 1] == '/')) {
    end--;
  }
  return path.substring(0, end);
}

/// A PowerShell single-quoted string literal: nothing inside is expanded and
/// only a quote needs doubling. PowerShell reads the typographic single
/// quotes as quotes too, so they are doubled as well.
String powerShellQuote(String value) {
  final escaped = StringBuffer();
  for (final unit in value.codeUnits) {
    final char = String.fromCharCode(unit);
    escaped.write(_powerShellQuoteUnits.contains(unit) ? '$char$char' : char);
  }
  return "'$escaped'";
}

/// The apostrophe and the four typographic single quotes (U+2018 to U+201B).
const _powerShellQuoteUnits = {0x27, 0x2018, 0x2019, 0x201A, 0x201B};

/// The script that starts the installer with the Windows permission prompt
/// and returns at once, while it runs (no wait). Exit code 0: started, 1223:
/// the user refused the prompt, 1: anything else (the reason goes to the error
/// output).
String windowsLaunchScript({
  required String installerPath,
  required String arguments,
}) =>
    '''
\$ErrorActionPreference = 'Stop'
try {
  Start-Process -FilePath ${powerShellQuote(installerPath)} -ArgumentList ${powerShellQuote(arguments)} -Verb RunAs -PassThru | Out-Null
} catch {
  \$e = \$_.Exception
  while (\$null -ne \$e) {
    if (\$e -is [System.ComponentModel.Win32Exception] -and \$e.NativeErrorCode -eq $windowsUserCancelledExit) { exit $windowsUserCancelledExit }
    \$e = \$e.InnerException
  }
  [Console]::Error.WriteLine(\$_.Exception.Message)
  exit 1
}
exit 0
''';

/// [script] as the value of `powershell -EncodedCommand`: base64 of its
/// UTF-16LE bytes, so paths with spaces, quotes or non-ASCII letters need no
/// shell quoting.
String encodePowerShellCommand(String script) {
  final bytes = <int>[];
  for (final unit in script.codeUnits) {
    bytes
      ..add(unit & 0xff)
      ..add(unit >> 8);
  }
  return base64.encode(bytes);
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
