import 'dart:io';

import 'app_config_dir.dart';

const _configDirPrefix = '--config-dir=';

/// The config folder given as `--config-dir=<path>`, as an absolute path, or
/// null when the argument is absent or empty.
///
/// Everything else in [args] is ignored: macOS and Xcode add their own
/// (`-NSDocumentRevisionsDebugMode YES`), and a launcher must never be able
/// to stop the app with an argument it does not know. The last occurrence
/// wins. A relative path is resolved once here, so a later change of the
/// working directory cannot move the profile.
String? configDirFromArgs(List<String> args) {
  String? value;
  for (final arg in args) {
    if (arg.startsWith(_configDirPrefix)) {
      value = arg.substring(_configDirPrefix.length);
    }
  }
  if (value == null || value.isEmpty) return null;
  return Directory(value).absolute.path;
}

const _updateFeedPrefix = '--update-feed=';

/// The release feed URL given as `--update-feed=<url>`, or null when the
/// argument is absent or empty. Same rules as [configDirFromArgs]: the last
/// occurrence wins and unknown arguments are ignored. Tests and live checks
/// point the update check at a local server with it.
String? updateFeedFromArgs(List<String> args) {
  String? value;
  for (final arg in args) {
    if (arg.startsWith(_updateFeedPrefix)) {
      value = arg.substring(_updateFeedPrefix.length);
    }
  }
  if (value == null || value.isEmpty) return null;
  return value;
}

/// Set once at startup from `--update-feed=<url>`; the update check reads the
/// default feed when it is null.
String? updateFeedOverride;

/// Creates [path] and its parents when missing. A failure is not caught: the
/// app must not start on a different profile than the one that was asked for.
void ensureConfigDir(String path) {
  Directory(path).createSync(recursive: true);
}

/// The `--config-dir` folder cannot be created or written to. The app must
/// not start: it would run without saving anything.
class ConfigDirNotWritable implements Exception {
  final String path;
  final String reason;
  const ConfigDirNotWritable(this.path, this.reason);

  /// The line for stderr.
  String get message =>
      'Projector Grid: the config dir is not writable: $path ($reason)';

  @override
  String toString() => message;
}

/// Creates [path] when missing and proves it can be written to by creating
/// and deleting a small file in it. Returns null when it can, else the OS
/// reason.
String? configDirWriteError(String path) {
  try {
    ensureConfigDir(path);
    final probe = File('$path${Platform.pathSeparator}.write_probe_$pid');
    probe.writeAsStringSync('probe', flush: true);
    probe.deleteSync();
    return null;
  } on FileSystemException catch (e) {
    final os = e.osError;
    return os == null ? e.message : '${os.message}, errno = ${os.errorCode}';
  }
}

/// Applies `--update-feed` from [args] to [updateFeedOverride], and
/// `--config-dir` to [appConfigDirOverride], and returns
/// the config folder now in use, with whether it came from the argument.
/// Must run before anything reads or writes a per-user file, the log
/// included. Throws [ConfigDirNotWritable] when the folder is not usable.
({String path, bool fromArg}) applyLaunchArgs(List<String> args) {
  updateFeedOverride = updateFeedFromArgs(args);
  final dir = configDirFromArgs(args);
  if (dir == null) return (path: appConfigDirPath, fromArg: false);
  final error = configDirWriteError(dir);
  if (error != null) throw ConfigDirNotWritable(dir, error);
  appConfigDirOverride = dir;
  return (path: dir, fromArg: true);
}
