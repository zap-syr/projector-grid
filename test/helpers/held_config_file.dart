import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// A file another program holds, as a backup, sync or antivirus tool does: it
/// is there, but while [held] it cannot be renamed and, unless [readable],
/// cannot be read either. A real lock behaves differently on each system.
///
/// ```dart
/// final lock = HeldConfigFile(path);
/// lock.run(() => container.read(appSettingsProvider));
/// lock.release();
/// ```
base class HeldConfigFile extends IOOverrides {
  HeldConfigFile(this.path, {this.readable = false, this.failingReads});

  final String path;
  final bool readable;

  /// How many reads fail before the other program lets go, null for every one
  /// until [release].
  final int? failingReads;

  bool held = true;
  int reads = 0;

  void release() => held = false;

  T run<T>(T Function() body) => IOOverrides.runWithIOOverrides(body, this);

  @override
  File createFile(String path) {
    final file = super.createFile(path);
    return path == this.path ? _HeldFile(file, this) : file;
  }

  void _read() {
    reads++;
    if (failingReads case final n? when reads > n) release();
    if (held && !readable) _refuse();
  }

  Never _refuse() => throw FileSystemException(
    'Cannot open file',
    path,
    const OSError('The file is used by another process', 32),
  );
}

/// Only what reading and replacing a settings file does with it.
class _HeldFile implements File {
  _HeldFile(this._file, this._lock);

  final File _file;
  final HeldConfigFile _lock;

  @override
  String get path => _file.path;

  @override
  Directory get parent => _file.parent;

  @override
  bool existsSync() => _file.existsSync();

  @override
  Uint8List readAsBytesSync() {
    _lock._read();
    return _file.readAsBytesSync();
  }

  @override
  String readAsStringSync({Encoding encoding = utf8}) {
    _lock._read();
    return _file.readAsStringSync(encoding: encoding);
  }

  @override
  File renameSync(String newPath) {
    if (_lock.held) _lock._refuse();
    return _file.renameSync(newPath);
  }

  @override
  Future<File> rename(String newPath) async {
    if (_lock.held) _lock._refuse();
    return _file.rename(newPath);
  }

  // A held temp file of a save can still be written and deleted.
  @override
  void writeAsStringSync(
    String contents, {
    FileMode mode = FileMode.write,
    Encoding encoding = utf8,
    bool flush = false,
  }) => _file.writeAsStringSync(contents, flush: flush);

  @override
  Future<File> writeAsString(
    String contents, {
    FileMode mode = FileMode.write,
    Encoding encoding = utf8,
    bool flush = false,
  }) => _file.writeAsString(contents, flush: flush);

  @override
  void deleteSync({bool recursive = false}) => _file.deleteSync();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
