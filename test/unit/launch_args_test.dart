import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/core/services/app_config_dir.dart';
import 'package:projector_grid/core/services/app_log_file.dart';
import 'package:projector_grid/core/services/launch_args.dart';

void main() {
  final sep = Platform.pathSeparator;
  final abs = Platform.isWindows ? r'C:\a b\c' : '/a b/c';

  group('configDirFromArgs', () {
    test('returns the path of --config-dir, spaces kept', () {
      expect(configDirFromArgs(['--config-dir=$abs']), abs);
    });

    test('no argument gives null', () {
      expect(configDirFromArgs([]), isNull);
    });

    test('an empty value counts as not given', () {
      expect(configDirFromArgs(['--config-dir=']), isNull);
    });

    test('other arguments are ignored', () {
      expect(
        configDirFromArgs([
          '-NSDocumentRevisionsDebugMode',
          'YES',
          '--config-dir=$abs',
          '--other=1',
        ]),
        abs,
      );
      expect(configDirFromArgs(['-NSDocumentRevisionsDebugMode', 'YES']), null);
    });

    test('only the exact --config-dir= form counts', () {
      expect(configDirFromArgs(['--config-dir', abs]), isNull);
      expect(configDirFromArgs(['--config-dirs=$abs']), isNull);
    });

    test('the last one wins', () {
      expect(
        configDirFromArgs(['--config-dir=$abs/1', '--config-dir=$abs/2']),
        '$abs/2',
      );
    });

    test('a later empty value overrides an earlier one', () {
      expect(configDirFromArgs(['--config-dir=$abs', '--config-dir=']), isNull);
    });

    test('a relative path becomes absolute', () {
      final result = configDirFromArgs(['--config-dir=profile${sep}x'])!;
      expect(result, Directory('profile${sep}x').absolute.path);
      expect(Directory(result).isAbsolute, isTrue);
      expect(result, startsWith(Directory.current.path));
    });

    test('non-Latin characters are kept as is', () {
      // Escapes keep the source ASCII: "Projects" in Russian, plus Japanese.
      const name = '\u041F\u0440\u043E\u0435\u043A\u0442\u044B \u65E5\u672C';
      final path = Platform.isWindows ? 'C:\\$name\\x y' : '/$name/x y';
      expect(configDirFromArgs(['--config-dir=$path']), path);
    });
  });

  group('updateFeedFromArgs', () {
    test('returns the URL of --update-feed', () {
      expect(
        updateFeedFromArgs(['--update-feed=http://127.0.0.1:9/latest']),
        'http://127.0.0.1:9/latest',
      );
    });

    test('no argument or an empty value gives null', () {
      expect(updateFeedFromArgs([]), isNull);
      expect(updateFeedFromArgs(['--update-feed=']), isNull);
    });

    test('other arguments are ignored, the exact form only', () {
      expect(
        updateFeedFromArgs([
          '-NSDocumentRevisionsDebugMode',
          'YES',
          '--config-dir=/x',
          '--update-feed=http://a/b',
          '--other=1',
        ]),
        'http://a/b',
      );
      expect(updateFeedFromArgs(['--update-feed', 'http://a/b']), isNull);
      expect(updateFeedFromArgs(['--update-feeds=http://a/b']), isNull);
    });

    test('the last one wins, a later empty one clears it', () {
      expect(
        updateFeedFromArgs([
          '--update-feed=http://a',
          '--update-feed=http://b',
        ]),
        'http://b',
      );
      expect(
        updateFeedFromArgs(['--update-feed=http://a', '--update-feed=']),
        isNull,
      );
    });
  });

  group('config dir override', () {
    late Directory temp;

    setUp(() {
      temp = Directory.systemTemp.createTempSync('pgrid_args_');
    });
    tearDown(() {
      updateFeedOverride = null;
      appConfigDirOverride = null;
      debugAppConfigDirOverride = null;
      if (temp.existsSync()) temp.deleteSync(recursive: true);
    });

    test('per-user files and the logs folder land in the override', () {
      appConfigDirOverride = temp.path;
      expect(
        appConfigFilePath('app_settings.json'),
        '${temp.path}${sep}app_settings.json',
      );
      expect(
        appConfigFilePath('window_prefs.json'),
        '${temp.path}${sep}window_prefs.json',
      );
      expect(logsFolderPath, '${temp.path}${sep}logs');
      expect(appConfigDirPath, temp.path);
    });

    test('the test override still wins when both are set', () {
      appConfigDirOverride = '${temp.path}${sep}runtime';
      debugAppConfigDirOverride = '${temp.path}${sep}test';
      expect(
        appConfigFilePath('app_settings.json'),
        '${temp.path}${sep}test${sep}app_settings.json',
      );
    });

    test('ensureConfigDir creates a missing nested folder', () {
      final nested = '${temp.path}${sep}a${sep}b c${sep}d';
      ensureConfigDir(nested);
      expect(Directory(nested).existsSync(), isTrue);
      ensureConfigDir(nested);
    });

    test('ensureConfigDir lets a failure propagate', () {
      final file = File('${temp.path}${sep}file')..writeAsStringSync('x');
      expect(
        () => ensureConfigDir('${file.path}${sep}sub'),
        throwsA(isA<FileSystemException>()),
      );
    });

    test('applyLaunchArgs sets the override before the log can start', () {
      final dir = '${temp.path}${sep}profile';
      final result = applyLaunchArgs(['--config-dir=$dir']);
      expect(result.fromArg, isTrue);
      expect(result.path, dir);
      expect(Directory(dir).existsSync(), isTrue);
      expect(logsFolderPath, '$dir${sep}logs');
    });

    test('applyLaunchArgs without the argument changes nothing', () {
      debugAppConfigDirOverride = temp.path;
      final result = applyLaunchArgs(['-NSDocumentRevisionsDebugMode', 'YES']);
      expect(result.fromArg, isFalse);
      expect(result.path, temp.path);
      expect(appConfigDirOverride, isNull);
    });

    test('applyLaunchArgs sets the update feed, also without --config-dir', () {
      debugAppConfigDirOverride = temp.path;
      applyLaunchArgs(['--update-feed=http://127.0.0.1:9/latest']);
      expect(updateFeedOverride, 'http://127.0.0.1:9/latest');
      applyLaunchArgs([]);
      expect(updateFeedOverride, isNull);
    });

    test('applyLaunchArgs fails without falling back to the default', () {
      final file = File('${temp.path}${sep}file')..writeAsStringSync('x');
      expect(
        () => applyLaunchArgs(['--config-dir=${file.path}${sep}sub']),
        throwsA(isA<ConfigDirNotWritable>()),
      );
      expect(appConfigDirOverride, isNull);
    });

    test('config dir probe accepts a writable folder', () {
      final dir = '${temp.path}${sep}new profile';
      expect(configDirWriteError(dir), isNull);
      expect(Directory(dir).existsSync(), isTrue);
      expect(Directory(dir).listSync(), isEmpty, reason: 'probe removed');
      expect(configDirWriteError(dir), isNull);
    });

    test('config dir probe rejects a folder that cannot be created', () {
      final file = File('${temp.path}${sep}file')..writeAsStringSync('x');
      final error = configDirWriteError('${file.path}${sep}sub');
      expect(error, isNotNull);
      expect(error, isNotEmpty);
    });

    test('the unwritable config dir message names the path and the reason', () {
      const failure = ConfigDirNotWritable('/p q', 'Operation not permitted');
      expect(
        failure.message,
        'Projector Grid: the config dir is not writable: /p q '
        '(Operation not permitted)',
      );
    });
  });
}
