import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// A project save that stops before its last step, the rename of the written
/// temp file, until [finish] completes; with [error] the rename then fails.
/// One instance holds one save:
///
/// ```dart
/// final hold = HeldProjectWrite();
/// final saving = hold.run(() => project.saveProject());
/// await hold.written.future;
/// ```
base class HeldProjectWrite extends IOOverrides {
  HeldProjectWrite({this.error});

  final FileSystemException? error;
  final written = Completer<void>();
  final finish = Completer<void>();

  Future<T> run<T>(Future<T> Function() save) =>
      IOOverrides.runWithIOOverrides(save, this);

  @override
  File createFile(String path) {
    final file = super.createFile(path);
    return path.endsWith('.pgrid.tmp') ? _HeldFile(file, this) : file;
  }
}

/// Only what an atomic write does with its temp file.
class _HeldFile implements File {
  _HeldFile(this._file, this._hold);

  final File _file;
  final HeldProjectWrite _hold;

  @override
  Future<File> writeAsString(
    String contents, {
    FileMode mode = FileMode.write,
    Encoding encoding = utf8,
    bool flush = false,
  }) => _file.writeAsString(
    contents,
    mode: mode,
    encoding: encoding,
    flush: flush,
  );

  @override
  Future<File> rename(String newPath) async {
    _hold.written.complete();
    await _hold.finish.future;
    if (_hold.error case final error?) throw error;
    return _file.rename(newPath);
  }

  @override
  bool existsSync() => _file.existsSync();

  @override
  void deleteSync({bool recursive = false}) => _file.deleteSync();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
