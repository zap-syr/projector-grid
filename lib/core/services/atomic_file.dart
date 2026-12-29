import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'app_log_file.dart';

/// Writes [contents] to [path] so a crash or power loss never leaves a
/// truncated file: the full text goes to `<path>.tmp` in the same folder
/// (same volume, so the rename is one filesystem operation) and the temp file
/// then replaces [path]. A stale `.tmp` from an earlier crash is simply
/// overwritten. Throws when the write or the rename fails; the temp file is
/// removed and [path] keeps its old contents. A settings file that could not
/// be used when it was loaded is moved aside first, see
/// [readJsonConfigOrQuarantine], and moved back if the write then fails.
void writeFileAtomicSync(String path, String contents) {
  File(path).parent.createSync(recursive: true);
  final tmp = File('$path.tmp');
  String? aside;
  try {
    tmp.writeAsStringSync(contents, flush: true);
    aside = _moveUnreadAside(path);
    tmp.renameSync(path);
  } catch (_) {
    _moveBack(aside, path);
    _deleteQuietly(tmp);
    rethrow;
  }
  _logMovedAside(aside, path);
}

/// [writeFileAtomicSync] for callers that are already async.
Future<void> writeFileAtomic(String path, String contents) async {
  await File(path).parent.create(recursive: true);
  final tmp = File('$path.tmp');
  String? aside;
  try {
    await tmp.writeAsString(contents, flush: true);
    aside = _moveUnreadAside(path);
    await tmp.rename(path);
  } catch (_) {
    _moveBack(aside, path);
    _deleteQuietly(tmp);
    rethrow;
  }
  _logMovedAside(aside, path);
}

/// Saves a settings-type file atomically. A failure goes to the app log and
/// is not thrown: these files are rewritten on every change and a full or
/// locked disk must not break the action that triggered the save. [what]
/// names the file in the log, for example `App settings`.
void saveConfigFileSync(String path, String what, String contents) {
  try {
    writeFileAtomicSync(path, contents);
  } catch (e) {
    // No stack: the exception text names the path and the OS error, and the
    // stack only shows the caller's widget tree.
    AppLog.error('$what save', e, null);
  }
}

/// Files that were there when loaded, were not used and are still in their
/// place. Each is still the only copy of what the user had.
final _stillUnread = <String>{};

/// Whether [path] was there but could not be used when it was loaded, and is
/// still in its place. What the app would write there without a change by the
/// user has to wait then.
bool configFileUnread(String path) => _stillUnread.contains(path);

@visibleForTesting
void debugForgetUnreadConfigFiles() => _stillUnread.clear();

/// Reads a settings-type JSON file and hands the decoded value to [parse].
///
/// Returns null when there is nothing to use, and the caller falls back to
/// defaults:
/// - The file does not exist (the normal first run, nothing logged).
/// - It cannot be read, also after a few tries. It is probably fine, so it
///   stays where it is for the next start to read.
/// - It is broken: not UTF-8, not valid JSON, or [parse] throws. It is renamed
///   to `<name>.bad-<timestamp>` so the next save does not overwrite what the
///   user had.
///
/// The log names the file and the reason. A file that is left in place
/// although it was not used is renamed like a broken one before the first
/// write over it; while that fails, nothing is written there.
///
/// With [keepInPlace], for a file that has no defaults to take its place, a
/// broken one stays where it is too, until the first write over it.
///
/// A [parse] that returns normally is trusted, even if it dropped some
/// values.
T? readJsonConfigOrQuarantine<T>(
  String path,
  String what,
  T Function(Object? json) parse, {
  bool keepInPlace = false,
}) {
  final file = File(path);
  final List<int>? bytes;
  try {
    bytes = _readIfThere(file);
  } on FileSystemException catch (e) {
    _stillUnread.add(path);
    final instead = keepInPlace ? '' : ' and defaults are used for now';
    AppLog.error(
      '$what load',
      '$path could not be read (${describeConfigError(e)}), it is left as it '
          'is$instead',
      null,
    );
    return null;
  }
  _stillUnread.remove(path);
  if (bytes == null) return null;
  try {
    // Decoded here: reading the file as text reports bytes that are not UTF-8
    // as a file system error, the same as a file that is held.
    return parse(jsonDecode(utf8.decode(bytes)));
  } catch (e) {
    if (keepInPlace) {
      _stillUnread.add(path);
      AppLog.error(
        '$what load',
        '$path is unusable (${describeConfigError(e)}), it is left as it is',
        null,
      );
    } else {
      _quarantine(file, what, e);
    }
    return null;
  }
}

/// The bytes of [file], null when there is none. A backup, sync or antivirus
/// tool holds a file only for a moment, so a failed read is tried again.
List<int>? _readIfThere(File file) {
  for (var attempt = 1; ; attempt++) {
    try {
      return file.existsSync() ? file.readAsBytesSync() : null;
    } on FileSystemException {
      if (attempt == 3) rethrow;
      sleep(const Duration(milliseconds: 100));
    }
  }
}

// Returns where the file went, null when there was none to move. Throws when it
// cannot be renamed, so that nothing is written over it and the next save tries
// again.
String? _moveUnreadAside(String path) {
  if (!_stillUnread.contains(path)) return null;
  final file = File(path);
  String? bad;
  if (file.existsSync()) {
    bad = _badCopyPath(path, DateTime.now());
    file.renameSync(bad);
  }
  _stillUnread.remove(path);
  return bad;
}

// Nothing took its place: without the file under its name the next start would
// use defaults.
void _moveBack(String? aside, String path) {
  if (aside == null) return;
  try {
    File(aside).renameSync(path);
    _stillUnread.add(path);
  } on FileSystemException catch (e) {
    AppLog.error(
      'Settings save',
      '$path could not be replaced, and what it held is now in $aside '
          '(${describeConfigError(e)})',
      null,
    );
  }
}

void _logMovedAside(String? aside, String path) {
  if (aside == null) return;
  AppLog.warn('$path was not used when loaded, moved to $aside before a save');
}

/// Why a file could not be used, for the log, without any of its text: the
/// app log may be attached to a bug report and the file may hold PIN hashes
/// and passwords. A [FormatException] from the JSON decoder carries the text
/// around the error in its `toString`, so only its message and offset are
/// named. A file system error names the path and the system's reason, which
/// is not file content. Anything else (a cast that failed in the parser, an
/// error of the caller's) is named by its type alone, as its text may quote
/// a value.
String describeConfigError(Object cause) => switch (cause) {
  FormatException(:final message, :final offset) =>
    offset == null
        ? 'not valid JSON: $message'
        : 'not valid JSON: $message, at character $offset',
  FileSystemException() => cause.toString(),
  _ => 'a ${cause.runtimeType} while reading it',
};

// Logged without a stack: the message names the file, the reason and the new
// path, and the stack of a provider build runs to hundreds of lines. The
// file name is in the message because the log collapses a repeated error by
// its first line, and two bad files can fail with the same text.
void _quarantine(File file, String what, Object cause) {
  final String outcome;
  try {
    final bad = _badCopyPath(file.path, DateTime.now());
    file.renameSync(bad);
    outcome = 'moved to $bad';
  } catch (renameError) {
    _stillUnread.add(file.path);
    AppLog.error(
      '$what load',
      '${file.path} is unusable (${describeConfigError(cause)}), and it could '
          'not be moved aside (${describeConfigError(renameError)})',
      null,
    );
    return;
  }
  AppLog.error(
    '$what load',
    '${file.path} is unusable (${describeConfigError(cause)}), $outcome, '
        'defaults are used',
    null,
  );
}

// Two loads in the same second must not overwrite each other's copy.
String _badCopyPath(String path, DateTime now) {
  String two(int n) => n.toString().padLeft(2, '0');
  final stamp =
      '${now.year}${two(now.month)}${two(now.day)}-'
      '${two(now.hour)}${two(now.minute)}${two(now.second)}';
  var candidate = '$path.bad-$stamp';
  for (var n = 2; File(candidate).existsSync(); n++) {
    candidate = '$path.bad-$stamp-$n';
  }
  return candidate;
}

void _deleteQuietly(File file) {
  try {
    file.deleteSync();
  } on FileSystemException {
    // The temp file is already gone or locked; the write error is the one
    // worth reporting.
  }
}
