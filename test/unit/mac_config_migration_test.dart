import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/core/services/mac_config_migration.dart';

void main() {
  final sep = Platform.pathSeparator;

  late Directory root;
  late String oldDir;
  late String newDir;

  setUp(() {
    root = Directory.systemTemp.createTempSync('pgrid_migrate_');
    oldDir = '${root.path}${sep}old';
    newDir = '${root.path}${sep}new';
  });
  tearDown(() {
    if (root.existsSync()) root.deleteSync(recursive: true);
  });

  String at(String base, String rel) => '$base$sep${rel.replaceAll('/', sep)}';

  void write(String base, String rel, String text) {
    final file = File(at(base, rel));
    file.parent.createSync(recursive: true);
    file.writeAsStringSync(text);
  }

  /// Every file under [base] as relative path to text, `/` separated.
  Map<String, String> snapshot(String base) {
    final dir = Directory(base);
    if (!dir.existsSync()) return {};
    return {
      for (final f in dir.listSync(recursive: true).whereType<File>())
        f.path.substring(base.length + 1).replaceAll(sep, '/'): f
            .readAsStringSync(),
    };
  }

  void fillOld() {
    write(oldDir, 'app_settings.json', '{"theme":"dark"}');
    write(oldDir, 'window_prefs.json', '{"x":1}');
    write(oldDir, 'recent.json', '[]');
    write(oldDir, 'custom_commands.json', '[]');
    write(oldDir, 'monitoring_view.json', '{}');
    write(oldDir, 'test_pattern_favorites.json', '[]');
    write(oldDir, 'osc_reference.html', '<html></html>');
    write(oldDir, 'warp_backups/192.168.0.15/backup.json', '{"keep":true}');
    write(oldDir, 'logs/app-2026-12-01.log', 'old log');
  }

  bool noTempFolder() => !Directory('$newDir.migrating').existsSync();

  group('migrateConfigFolder', () {
    test(
      'migration copies the old config folder when the new one is absent',
      () async {
        fillOld();
        final before = snapshot(oldDir);

        final result = await migrateConfigFolder(
          oldDir: oldDir,
          newDir: newDir,
        );

        expect(result.outcome, ConfigMigrationOutcome.migrated);
        expect(result.files, 8);
        final copied = snapshot(newDir);
        expect(copied.keys, isNot(contains('logs/app-2026-12-01.log')));
        expect(Directory(at(newDir, 'logs')).existsSync(), isFalse);
        expect(
          copied,
          Map.of(before)..remove('logs/app-2026-12-01.log'),
          reason: 'every file but the logs, byte for byte',
        );
        expect(
          copied['warp_backups/192.168.0.15/backup.json'],
          '{"keep":true}',
        );
        expect(snapshot(oldDir), before, reason: 'the old folder is a backup');
        expect(noTempFolder(), isTrue);
      },
    );

    test('migration does nothing when the old folder is absent', () async {
      final result = await migrateConfigFolder(oldDir: oldDir, newDir: newDir);

      expect(result.outcome, ConfigMigrationOutcome.skipped);
      expect(result.skip, ConfigMigrationSkip.noOldFolder);
      expect(Directory(newDir).existsSync(), isFalse);
      expect(noTempFolder(), isTrue);
    });

    test('migration copies a partly filled old folder as it is', () async {
      write(oldDir, 'app_settings.json', '{"theme":"light"}');

      final result = await migrateConfigFolder(oldDir: oldDir, newDir: newDir);

      expect(result.outcome, ConfigMigrationOutcome.migrated);
      expect(result.files, 1);
      expect(snapshot(newDir), {'app_settings.json': '{"theme":"light"}'});
    });

    test('migration never overwrites an existing new folder', () async {
      fillOld();
      write(newDir, 'app_settings.json', '{"theme":"mine"}');

      final result = await migrateConfigFolder(oldDir: oldDir, newDir: newDir);

      expect(result.outcome, ConfigMigrationOutcome.skipped);
      expect(result.skip, ConfigMigrationSkip.newFolderExists);
      expect(snapshot(newDir), {'app_settings.json': '{"theme":"mine"}'});
      expect(noTempFolder(), isTrue);
    });

    test('migration does not fill an existing empty new folder', () async {
      fillOld();
      Directory(newDir).createSync();

      final result = await migrateConfigFolder(oldDir: oldDir, newDir: newDir);

      expect(result.skip, ConfigMigrationSkip.newFolderExists);
      expect(snapshot(newDir), isEmpty);
    });

    test(
      'migration leaves no temporary folder behind on a copy failure',
      () async {
        fillOld();
        var copies = 0;

        final result = await migrateConfigFolder(
          oldDir: oldDir,
          newDir: newDir,
          copyFile: (source, dest) async {
            if (++copies == 3) {
              throw const FileSystemException('Operation not permitted');
            }
            await source.copy(dest);
          },
        );

        expect(result.outcome, ConfigMigrationOutcome.failed);
        expect(result.isProblem, isTrue);
        expect(result.logLine, contains('Operation not permitted'));
        expect(Directory(newDir).existsSync(), isFalse);
        expect(noTempFolder(), isTrue);
        expect(snapshot(oldDir)['app_settings.json'], '{"theme":"dark"}');
      },
    );

    test('migration removes a stale temporary folder before copying', () async {
      write(oldDir, 'app_settings.json', '{"theme":"dark"}');
      write('$newDir.migrating', 'leftover.json', 'half a copy');

      final result = await migrateConfigFolder(oldDir: oldDir, newDir: newDir);

      expect(result.outcome, ConfigMigrationOutcome.migrated);
      expect(snapshot(newDir), {'app_settings.json': '{"theme":"dark"}'});
      expect(noTempFolder(), isTrue);
    });

    test(
      'migration times out and continues, and a late copy cannot land',
      () async {
        fillOld();
        final release = Completer<void>();

        final result = await migrateConfigFolder(
          oldDir: oldDir,
          newDir: newDir,
          timeout: const Duration(milliseconds: 50),
          copyFile: (source, dest) async {
            await release.future;
            await source.copy(dest);
          },
        );
        expect(result.outcome, ConfigMigrationOutcome.timedOut);
        expect(result.isProblem, isTrue);

        // The app goes on and starts using its own folder.
        write(newDir, 'app_settings.json', '{"theme":"fresh"}');
        release.complete();
        // Stays: gives the cancelled copy time to wake up, to prove it then
        // writes nothing into the folder the app has started using.
        await Future<void>.delayed(const Duration(milliseconds: 300));

        expect(snapshot(newDir), {'app_settings.json': '{"theme":"fresh"}'});
        expect(noTempFolder(), isTrue);
      },
    );

    test(
      'a timed out copy that wakes up late never creates the new folder',
      () async {
        fillOld();
        final release = Completer<void>();

        final result = await migrateConfigFolder(
          oldDir: oldDir,
          newDir: newDir,
          timeout: const Duration(milliseconds: 50),
          copyFile: (source, dest) async {
            await release.future;
            await source.copy(dest);
          },
        );
        expect(result.outcome, ConfigMigrationOutcome.timedOut);

        release.complete();
        // Stays: proves the late copy never creates the folder.
        await Future<void>.delayed(const Duration(milliseconds: 300));

        expect(Directory(newDir).existsSync(), isFalse);
        expect(noTempFolder(), isTrue);
      },
    );
  });

  group('migrateConfigAtStartup', () {
    test('migration is skipped with --config-dir', () async {
      fillOld();
      final result = await migrateConfigAtStartup(
        isMacOS: true,
        configDirFromArg: true,
        home: root.path,
        newDir: newDir,
      );

      expect(result.outcome, ConfigMigrationOutcome.skipped);
      expect(result.skip, ConfigMigrationSkip.configDirGiven);
      expect(Directory(newDir).existsSync(), isFalse);
    });

    test('migration is skipped off macOS', () async {
      final result = await migrateConfigAtStartup(
        isMacOS: false,
        configDirFromArg: false,
        home: root.path,
        newDir: newDir,
      );

      expect(result.outcome, ConfigMigrationOutcome.skipped);
      expect(result.skip, ConfigMigrationSkip.notMacOs);
      expect(Directory(newDir).existsSync(), isFalse);
    });

    test(
      'migration reads the 2.0.1 container folder under the home folder',
      () async {
        final legacy = macLegacyConfigDir(root.path);
        expect(
          legacy,
          '${root.path}/Library/Containers/com.projectorGrid.projectorGrid'
          '/Data/Library/Application Support/ProjectorGrid',
        );
        write(legacy.replaceAll('/', sep), 'app_settings.json', '{"a":1}');

        final result = await migrateConfigAtStartup(
          isMacOS: true,
          configDirFromArg: false,
          home: root.path,
          newDir: newDir,
        );

        expect(result.outcome, ConfigMigrationOutcome.migrated);
        expect(snapshot(newDir), {'app_settings.json': '{"a":1}'});
      },
    );
  });

  group('log line', () {
    test('is plain ASCII for every outcome', () {
      final lines = [
        const ConfigMigrationResult.migrated(3).logLine,
        for (final s in ConfigMigrationSkip.values)
          ConfigMigrationResult.skipped(s).logLine,
        const ConfigMigrationResult.failed('boom').logLine,
        const ConfigMigrationResult.timedOut().logLine,
      ];
      for (final line in lines) {
        expect(line, startsWith('Config migration: '));
        expect(line.codeUnits.every((c) => c < 128), isTrue, reason: line);
      }
    });
  });
}
