import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// The open of a project whose first read stops, with the content in hand,
/// until [finish] completes. Later reads of the same open run through. With
/// [error] the held read then fails.
///
/// ```dart
/// final hold = HeldProjectRead();
/// final opening = hold.run(() => project.openProject(path));
/// await hold.read.future;
/// ```
base class HeldProjectRead extends IOOverrides {
  HeldProjectRead({this.error});

  final FileSystemException? error;
  final read = Completer<void>();
  final finish = Completer<void>();

  Future<T> run<T>(Future<T> Function() open) =>
      IOOverrides.runWithIOOverrides(open, this);

  @override
  File createFile(String path) {
    final file = super.createFile(path);
    return path.endsWith('.pgrid') ? _HeldFile(file, this) : file;
  }
}

/// Only what opening a project does with its file.
class _HeldFile implements File {
  _HeldFile(this._file, this._hold);

  final File _file;
  final HeldProjectRead _hold;

  @override
  Future<bool> exists() => _file.exists();

  @override
  bool existsSync() => _file.existsSync();

  @override
  Future<String> readAsString({Encoding encoding = utf8}) async {
    final content = await _file.readAsString(encoding: encoding);
    if (_hold.read.isCompleted) return content;
    _hold.read.complete();
    await _hold.finish.future;
    if (_hold.error case final error?) throw error;
    return content;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
