import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/core/services/app_log_file.dart';
import 'package:projector_grid/core/services/atomic_file.dart';
import 'package:projector_grid/core/services/window_prefs_service.dart';

import '../helpers/held_config_file.dart';
import '../helpers/test_config_dir.dart';

/// A settings file that is there but cannot be read is never overwritten by
/// defaults: it stays where it is, and a later write moves it aside first.
void main() {
  final configDir = useTempConfigDir();

  final logged = <String>[];
  setUp(() {
    logged.clear();
    AppLog.debugOnError = (source, error, stack) =>
        logged.add('$source: $error');
    AppLog.debugOnWarn = logged.add;
  });
  tearDown(() {
    AppLog.debugOnError = null;
    AppLog.debugOnWarn = null;
  });

  const user = '{"mine":"PASSWORD-hunter2"}';

  String path(String name) =>
      '${configDir().path}${Platform.pathSeparator}$name';

  List<String> copies(String name) => [
    for (final e in configDir().listSync())
      if (e is File && e.path.contains('$name.bad-')) e.readAsStringSync(),
  ];

  Object? read(String target) => readJsonConfigOrQuarantine<Object?>(
    target,
    'App settings',
    (json) => json,
  );

  group('a file that could not be read', () {
    late String target;
    late HeldConfigFile lock;

    setUp(() {
      target = path('a.json');
      File(target).writeAsStringSync(user);
      lock = HeldConfigFile(target);
    });

    test('is left in place and the log says so without its text', () {
      expect(lock.run(() => read(target)), isNull);

      expect(File(target).readAsStringSync(), user);
      expect(copies('a.json'), isEmpty);
      expect(logged, hasLength(1));
      expect(logged.single, contains(target));
      expect(logged.single, contains('could not be read'));
      expect(logged.single, isNot(contains('hunter2')));
      expect(lock.reads, 3);
    });

    test('a lock that ends before the last try costs nothing', () {
      final short = HeldConfigFile(target, failingReads: 2);

      expect(short.run(() => read(target)), {'mine': 'PASSWORD-hunter2'});
      expect(logged, isEmpty);
      expect(copies('a.json'), isEmpty);
    });

    test('is moved aside by the first write after it, and only that one', () {
      lock.run(() => read(target));
      lock.release();

      saveConfigFileSync(target, 'App settings', '{"new":1}');
      saveConfigFileSync(target, 'App settings', '{"new":2}');

      expect(File(target).readAsStringSync(), '{"new":2}');
      expect(copies('a.json'), [user]);
      expect(logged.last, contains(target));
      expect(logged.last, contains('.bad-'));
    });

    test('is moved aside by an async write too', () async {
      lock.run(() => read(target));
      lock.release();

      await writeFileAtomic(target, '{"new":1}');

      expect(File(target).readAsStringSync(), '{"new":1}');
      expect(copies('a.json'), [user]);
    });

    test('is not written over while it cannot be moved aside', () {
      lock.run(() {
        read(target);
        saveConfigFileSync(target, 'App settings', '{"new":1}');
        expect(
          () => writeFileAtomicSync(target, '{"new":1}'),
          throwsA(isA<FileSystemException>()),
        );
      });

      expect(File(target).readAsStringSync(), user);
      expect(File('$target.tmp').existsSync(), isFalse);

      // The next save tries again.
      lock.release();
      saveConfigFileSync(target, 'App settings', '{"new":2}');
      expect(File(target).readAsStringSync(), '{"new":2}');
      expect(copies('a.json'), [user]);
    });

    // The new text cannot take its place, as while an antivirus scans it.
    HeldConfigFile tmpHeld() => HeldConfigFile('$target.tmp', readable: true);

    test('keeps its name when the new text cannot take its place', () {
      lock.run(() => read(target));
      lock.release();

      expect(
        () => tmpHeld().run(() => writeFileAtomicSync(target, '{"new":1}')),
        throwsA(
          isA<FileSystemException>().having(
            (e) => e.path,
            'path',
            '$target.tmp',
          ),
        ),
      );

      expect(File(target).readAsStringSync(), user);
      expect(copies('a.json'), isEmpty);
      expect(File('$target.tmp').existsSync(), isFalse);
      expect(configFileUnread(target), isTrue);

      // The next save does the same again.
      saveConfigFileSync(target, 'App settings', '{"new":2}');
      expect(File(target).readAsStringSync(), '{"new":2}');
      expect(copies('a.json'), [user]);
    });

    test('keeps its name in an async write too', () async {
      lock.run(() => read(target));
      lock.release();

      await expectLater(
        tmpHeld().run(() => writeFileAtomic(target, '{"new":1}')),
        throwsA(isA<FileSystemException>()),
      );

      expect(File(target).readAsStringSync(), user);
      expect(copies('a.json'), isEmpty);
      expect(configFileUnread(target), isTrue);
    });

    test('that cannot be moved back either is named where it is', () {
      lock.run(() => read(target));
      lock.release();

      expect(
        () => IOOverrides.runWithIOOverrides(
          () => writeFileAtomicSync(target, '{"new":1}'),
          _SaveAndCopyHeld('$target.tmp'),
        ),
        throwsA(
          isA<FileSystemException>().having(
            (e) => e.path,
            'path',
            '$target.tmp',
          ),
        ),
      );

      expect(copies('a.json'), [user]);
      final bad = configDir()
          .listSync()
          .map((e) => e.path)
          .singleWhere((p) => p.contains('a.json.bad-'));
      expect(logged.last, contains('could not be replaced'));
      expect(logged.last, contains(bad));
      expect(logged.last, isNot(contains('hunter2')));
    });

    test('read on a later try leaves nothing to move aside', () {
      lock.run(() => read(target));
      lock.release();
      expect(read(target), isNotNull);

      saveConfigFileSync(target, 'App settings', '{"new":1}');

      expect(copies('a.json'), isEmpty);
    });
  });

  test('a broken file that could not be moved aside is moved before the first '
      'write', () {
    final target = path('a.json');
    File(target).writeAsStringSync('{"width": 12');
    final lock = HeldConfigFile(target, readable: true);
    expect(lock.run(() => read(target)), isNull);
    lock.release();

    saveConfigFileSync(target, 'App settings', '{"new":1}');

    expect(File(target).readAsStringSync(), '{"new":1}');
    expect(copies('a.json'), ['{"width": 12']);
  });

  group('window_prefs.json that could not be read', () {
    test('is not written by the app, which saves it without being asked', () {
      final target = path('window_prefs.json');
      final mine = jsonEncode({
        'width': 1500,
        'height': 900,
        'x': 5,
        'y': 5,
        'isMaximized': true,
      });
      File(target).writeAsStringSync(mine);
      final lock = HeldConfigFile(target);
      expect(lock.run(WindowPrefsService.load), isNull);
      lock.release();

      // What the window does on its own as it opens and closes.
      WindowPrefsService.save(
        const WindowPrefs(
          width: 1280,
          height: 720,
          x: 0,
          y: 0,
          isMaximized: false,
        ),
      );

      expect(File(target).readAsStringSync(), mine);
      expect(copies('window_prefs.json'), isEmpty);
    });
  });
}

/// Neither [tmp] nor a file that was moved aside can be renamed.
base class _SaveAndCopyHeld extends IOOverrides {
  _SaveAndCopyHeld(this.tmp);

  final String tmp;

  @override
  File createFile(String path) => path == tmp || path.contains('.bad-')
      ? HeldConfigFile(path, readable: true).createFile(path)
      : super.createFile(path);
}
