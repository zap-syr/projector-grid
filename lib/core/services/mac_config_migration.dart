import 'dart:async';
import 'dart:io';

/// The bundle id the macOS app has been built with since 2.0.1. Releases up
/// to 2.0.1 ran inside the App Sandbox, so their config folder is inside the
/// app container under this id.
const macLegacyBundleId = 'com.projectorGrid.projectorGrid';

/// Where those releases kept their config folder, for the user whose home
/// folder is [home].
String macLegacyConfigDir(String home) =>
    '$home/Library/Containers/$macLegacyBundleId/Data'
    '/Library/Application Support/ProjectorGrid';

/// How long the startup waits for the copy before it goes on with defaults.
/// Reading another app's container can sit behind a system prompt.
const configMigrationTimeout = Duration(seconds: 5);

/// The top-level folder that is not copied: the logs are history, not
/// settings, and can be large.
const _skippedFolder = 'logs';

/// Why nothing was copied, when that is not an error.
enum ConfigMigrationSkip {
  notMacOs('not macOS'),
  configDirGiven('--config-dir given'),
  noOldFolder('no old folder'),
  newFolderExists('new folder exists');

  const ConfigMigrationSkip(this.label);
  final String label;
}

enum ConfigMigrationOutcome { migrated, skipped, failed, timedOut }

/// What [migrateConfigFolder] did, small enough to log in one line.
class ConfigMigrationResult {
  final ConfigMigrationOutcome outcome;

  /// Files copied, for [ConfigMigrationOutcome.migrated].
  final int files;
  final ConfigMigrationSkip? skip;
  final Object? error;

  const ConfigMigrationResult._(
    this.outcome, {
    this.files = 0,
    this.skip,
    this.error,
  });

  const ConfigMigrationResult.migrated(int files)
    : this._(ConfigMigrationOutcome.migrated, files: files);
  const ConfigMigrationResult.skipped(ConfigMigrationSkip skip)
    : this._(ConfigMigrationOutcome.skipped, skip: skip);
  const ConfigMigrationResult.failed(Object error)
    : this._(ConfigMigrationOutcome.failed, error: error);
  const ConfigMigrationResult.timedOut()
    : this._(ConfigMigrationOutcome.timedOut);

  /// A result the log should show as a warning.
  bool get isProblem =>
      outcome == ConfigMigrationOutcome.failed ||
      outcome == ConfigMigrationOutcome.timedOut;

  /// The app log line, plain ASCII.
  String get logLine => switch (outcome) {
    ConfigMigrationOutcome.migrated =>
      'Config migration: migrated $files files from the 2.0.1 container',
    ConfigMigrationOutcome.skipped =>
      'Config migration: skipped (${skip!.label})',
    ConfigMigrationOutcome.failed =>
      'Config migration: failed, started with defaults ($error)',
    ConfigMigrationOutcome.timedOut =>
      'Config migration: timed out, started with defaults',
  };
}

/// Copies one file; a parameter so a test can make it fail or wait.
typedef ConfigCopyFile = Future<void> Function(File source, String destPath);

Future<void> _copyFile(File source, String destPath) async {
  await source.copy(destPath);
}

/// The startup decision: migrate only on macOS, only for the default config
/// folder. [newDir] is the folder the app is about to use and [home] the
/// user's home folder. Never throws.
Future<ConfigMigrationResult> migrateConfigAtStartup({
  required bool isMacOS,
  required bool configDirFromArg,
  required String home,
  required String newDir,
  Duration timeout = configMigrationTimeout,
  ConfigCopyFile copyFile = _copyFile,
}) {
  if (!isMacOS) {
    return Future.value(
      const ConfigMigrationResult.skipped(ConfigMigrationSkip.notMacOs),
    );
  }
  if (configDirFromArg) {
    return Future.value(
      const ConfigMigrationResult.skipped(ConfigMigrationSkip.configDirGiven),
    );
  }
  return migrateConfigFolder(
    oldDir: macLegacyConfigDir(home),
    newDir: newDir,
    timeout: timeout,
    copyFile: copyFile,
  );
}

/// Copies [oldDir] to [newDir] once, when [newDir] does not exist and
/// [oldDir] does. Everything but the top-level `logs` folder is copied, the
/// old folder is left as it was, and an existing [newDir] is never touched.
///
/// The copy goes into `<newDir>.migrating` first and that folder is renamed
/// to [newDir] at the end, so [newDir] is either absent or complete. Any
/// failure removes the temporary folder and returns
/// [ConfigMigrationOutcome.failed]; the caller starts with defaults.
///
/// The copy uses async file calls, so a read stuck behind a system prompt
/// never blocks the UI thread. After [timeout] the result is
/// [ConfigMigrationOutcome.timedOut] and the copy is cancelled; if it is
/// still running it stops at the next file and removes its temporary folder.
/// Its last step, the check that [newDir] is still absent and the rename,
/// has no await in between, so a copy that wakes up late cannot land in a
/// folder the app has started to use.
Future<ConfigMigrationResult> migrateConfigFolder({
  required String oldDir,
  required String newDir,
  Duration timeout = configMigrationTimeout,
  ConfigCopyFile copyFile = _copyFile,
}) async {
  final cancel = _Cancel();
  final run = _migrate(oldDir, newDir, copyFile, cancel);
  try {
    return await run.timeout(timeout);
  } on TimeoutException {
    cancel.cancelled = true;
    return const ConfigMigrationResult.timedOut();
  }
}

class _Cancel {
  bool cancelled = false;
}

class _Cancelled implements Exception {
  const _Cancelled();
}

/// Never throws.
Future<ConfigMigrationResult> _migrate(
  String oldDir,
  String newDir,
  ConfigCopyFile copyFile,
  _Cancel cancel,
) async {
  // The new folder first: it is a local check, so once the app has its own
  // folder the old container is never touched again.
  if (FileSystemEntity.typeSync(newDir) != FileSystemEntityType.notFound) {
    return const ConfigMigrationResult.skipped(
      ConfigMigrationSkip.newFolderExists,
    );
  }
  final temp = Directory('$newDir.migrating');
  var moved = false;
  try {
    if (!await Directory(oldDir).exists()) {
      return const ConfigMigrationResult.skipped(
        ConfigMigrationSkip.noOldFolder,
      );
    }
    if (await temp.exists()) await temp.delete(recursive: true);
    final files = await _copyTree(
      Directory(oldDir),
      temp.path,
      copyFile,
      cancel,
      top: true,
    );
    // No await from here to the rename: nothing can create newDir in between.
    if (cancel.cancelled) throw const _Cancelled();
    if (FileSystemEntity.typeSync(newDir) != FileSystemEntityType.notFound) {
      return const ConfigMigrationResult.skipped(
        ConfigMigrationSkip.newFolderExists,
      );
    }
    temp.renameSync(newDir);
    moved = true;
    return ConfigMigrationResult.migrated(files);
  } on _Cancelled {
    return const ConfigMigrationResult.timedOut();
  } catch (e) {
    return ConfigMigrationResult.failed(e);
  } finally {
    if (!moved) {
      try {
        if (temp.existsSync()) temp.deleteSync(recursive: true);
      } catch (_) {
        // Best effort: a leftover temporary folder is removed before the
        // next copy and never read as settings.
      }
    }
  }
}

Future<int> _copyTree(
  Directory source,
  String destPath,
  ConfigCopyFile copyFile,
  _Cancel cancel, {
  required bool top,
}) async {
  await Directory(destPath).create(recursive: true);
  var files = 0;
  await for (final entity in source.list(followLinks: false)) {
    if (cancel.cancelled) throw const _Cancelled();
    // A listed path is the folder's own path plus one separator and the name.
    final name = entity.path.substring(source.path.length + 1);
    final dest = '$destPath${Platform.pathSeparator}$name';
    if (entity is Directory) {
      if (top && name == _skippedFolder) continue;
      files += await _copyTree(entity, dest, copyFile, cancel, top: false);
    } else if (entity is File) {
      await copyFile(entity, dest);
      files++;
    }
  }
  return files;
}
