import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/core/services/update_installer.dart';
import 'package:projector_grid/features/workspace/domain/update_check.dart';

import '../helpers/poll.dart';

ProcessResult _result(int exitCode, {String stderr = ''}) =>
    ProcessResult(0, exitCode, '', stderr);

/// A Setup process the test ends when it wants.
class _FakeSetup implements SpawnedProcess {
  final _exit = Completer<int>();

  void end(int code) => _exit.complete(code);

  @override
  Future<int> get exitCode => _exit.future;
}

void main() {
  group('windowsInstallerArguments', () {
    test('is silent, never closes other programs and relaunches', () {
      final args = windowsInstallerArguments(
        logPath: r'C:\cfg\updates\install.log',
        startedPath: r'C:\cfg\updates\install-started',
      );
      expect(args, [
        '/SILENT',
        '/SUPPRESSMSGBOXES',
        '/NORESTART',
        '/NOCLOSEAPPLICATIONS',
        '/RELAUNCH=1',
        r'/LOG=C:\cfg\updates\install.log',
        r'/STARTED=C:\cfg\updates\install-started',
      ]);
    });

    test('passes the config folder on only when the app runs with one', () {
      final args = windowsInstallerArguments(
        logPath: r'C:\Users\Alexey Vlasov\cfg\updates\install.log',
        startedPath: r'C:\Users\Alexey Vlasov\cfg\updates\install-started',
        configDir: r'C:\Users\Alexey Vlasov\cfg',
      );
      // Paths with spaces stay one item each: the process start quotes them.
      expect(args.length, 8);
      expect(args.last, r'/CONFIGDIR=C:\Users\Alexey Vlasov\cfg');
      expect(args[5], r'/LOG=C:\Users\Alexey Vlasov\cfg\updates\install.log');
    });

    test('a path with an exclamation mark is kept as it is', () {
      final args = windowsInstallerArguments(
        logPath: r'E:\!Dev\cfg\install.log',
        startedPath: r'E:\!Dev\cfg\install-started',
        configDir: r'E:\!Dev\cfg',
      );
      expect(args.last, r'/CONFIGDIR=E:\!Dev\cfg');
      expect(args[5], r'/LOG=E:\!Dev\cfg\install.log');
    });

    test('a trailing backslash is dropped, a drive root keeps its one', () {
      final args = windowsInstallerArguments(
        logPath: r'C:\cfg\install.log',
        startedPath: r'C:\cfg\started',
        configDir: r'C:\cfg\',
      );
      expect(args.last, r'/CONFIGDIR=C:\cfg');
      expect(
        windowsInstallerArguments(
          logPath: r'C:\l.log',
          startedPath: r'C:\s',
          configDir: r'C:\',
        ).last,
        r'/CONFIGDIR=C:\',
      );
    });

    test('an empty config folder counts as none', () {
      final args = windowsInstallerArguments(
        logPath: r'C:\l.log',
        startedPath: r'C:\s',
        configDir: '',
      );
      expect(args.where((a) => a.startsWith('/CONFIGDIR')), isEmpty);
    });
  });

  group('SystemUpdateInstaller on Windows', () {
    late Directory dir;
    late File setup;
    late String marker;
    late _FakeSetup process;
    String? spawnedExe;
    List<String>? spawnedArgs;
    var spawns = 0;

    setUp(() {
      dir = Directory.systemTemp.createTempSync('pgrid_installer_test');
      Directory('${dir.path}/updates').createSync();
      setup = File('${dir.path}/Setup.exe')..writeAsStringSync('x');
      marker = '${dir.path}/updates${Platform.pathSeparator}install-started';
      process = _FakeSetup();
      spawnedExe = null;
      spawnedArgs = null;
      spawns = 0;
    });
    tearDown(() => dir.deleteSync(recursive: true));

    SystemUpdateInstaller installer({
      String? configDir,
      void Function()? onSpawn,
    }) => SystemUpdateInstaller(
      platform: UpdatePlatform.windows,
      configDir: configDir,
      updatesDir: '${dir.path}/updates',
      pollInterval: const Duration(milliseconds: 5),
      spawn: (exe, args) async {
        spawns++;
        spawnedExe = exe;
        spawnedArgs = args;
        onSpawn?.call();
        return process;
      },
    );

    Future<InstallStartResult> start(SystemUpdateInstaller i) =>
        i.start(filePath: setup.path, version: '2.2.0');

    /// Whether [future] has completed after [wait].
    Future<bool> completesWithin(Future<Object?> future, Duration wait) async {
      var done = false;
      unawaited(future.then((_) => done = true));
      await Future<void>.delayed(wait);
      return done;
    }

    test('starts Setup itself with the argument list, no launcher', () async {
      final future = start(installer(configDir: '${dir.path}/cfg'));
      await pollUntil(() => spawns > 0, reason: 'Setup to be spawned');
      File(marker).writeAsStringSync('started');
      expect(await future, isA<InstallStarted>());
      expect(spawnedExe, setup.path);
      expect(spawnedArgs, contains('/RELAUNCH=1'));
      expect(spawnedArgs, contains('/STARTED=$marker'));
      expect(spawnedArgs, contains('/CONFIGDIR=${dir.path}/cfg'));
      expect(spawnedArgs!.where((a) => a.startsWith('/LOG=')), hasLength(1));
    });

    test('the marker is started even while Setup is still running', () async {
      final future = start(installer());
      await pollUntil(() => spawns > 0, reason: 'Setup to be spawned');
      File(marker).writeAsStringSync('started');
      // Setup never ends in this test: the answer cannot wait for it.
      expect(await future, isA<InstallStarted>());
      expect(File(marker).existsSync(), isFalse, reason: 'the marker is taken');
    });

    test('a stale marker is deleted before Setup starts', () async {
      File(marker).writeAsStringSync('old run');
      var existedAtSpawn = true;
      final future = start(
        installer(onSpawn: () => existedAtSpawn = File(marker).existsSync()),
      );
      await pollUntil(() => spawns > 0, reason: 'Setup to be spawned');
      // The old marker did not count as a start. The wait stays: it proves
      // that no poll takes the stale marker for a start.
      expect(
        await completesWithin(future, const Duration(milliseconds: 30)),
        isFalse,
      );
      process.end(2);
      expect(await future, isA<InstallDeclined>());
      expect(existedAtSpawn, isFalse);
    });

    test('exit 2 before the marker is a refused prompt', () async {
      final future = start(installer());
      process.end(2);
      expect(await future, isA<InstallDeclined>());
    });

    test(
      'any other exit before the marker is a failure with the code',
      () async {
        final future = start(installer());
        process.end(1);
        final failed = await future as InstallFailed;
        expect(failed.detail, 'Setup exited with code 1');
      },
    );

    test('it waits as long as Setup runs without a marker', () async {
      final future = start(installer());
      // The wait stays: it proves the call does not end while Setup runs.
      expect(
        await completesWithin(future, const Duration(milliseconds: 200)),
        isFalse,
        reason: 'the prompt can wait for the user',
      );
      process.end(2);
      expect(await future, isA<InstallDeclined>());
    });

    test('a marker written just before Setup ended still counts', () async {
      final future = start(installer());
      File(marker).writeAsStringSync('started');
      process.end(0);
      expect(await future, isA<InstallStarted>());
    });

    test('a missing file or a spawn that throws is a failed start', () async {
      final missing = await installer().start(
        filePath: '${dir.path}/gone.exe',
        version: '2.2.0',
      );
      expect(missing, isA<InstallFailed>());
      expect(spawns, 0);

      final thrown = await SystemUpdateInstaller(
        platform: UpdatePlatform.windows,
        updatesDir: '${dir.path}/updates',
        spawn: (_, _) async => throw const ProcessException('Setup', []),
      ).start(filePath: setup.path, version: '2.2.0');
      expect(thrown, isA<InstallFailed>());
    });
  });

  group('macAppBundleOf', () {
    test('finds the bundle that holds the executable', () {
      expect(
        macAppBundleOf(
          '/Applications/Projector Grid.app/Contents/MacOS/projector_grid',
        ),
        '/Applications/Projector Grid.app',
      );
      expect(
        macAppBundleOf('/Users/me/Apps/PG.app/Contents/MacOS/projector_grid'),
        '/Users/me/Apps/PG.app',
      );
    });

    test('is null outside a bundle', () {
      expect(macAppBundleOf('/usr/local/bin/projector_grid'), isNull);
      expect(macAppBundleOf('/Applications/PG.app/projector_grid'), isNull);
      expect(macAppBundleOf(r'C:\Program Files\PG\projector_grid.exe'), isNull);
    });
  });

  group('shellQuote', () {
    test('wraps in single quotes and closes, escapes and reopens a quote', () {
      expect(
        shellQuote('/Applications/Projector Grid.app'),
        "'/Applications/Projector Grid.app'",
      );
      expect(shellQuote("/Users/o'neil/PG.app"), r"'/Users/o'\''neil/PG.app'");
    });
  });

  group('macSwapScript', () {
    String script({
      String? configDir,
      String bundle = '/Applications/Projector Grid.app',
    }) => macSwapScript(
      pid: 4321,
      bundle: bundle,
      newBundle: '/Applications/.Projector Grid.update-4321/Projector Grid.app',
      stagingDir: '/Applications/.Projector Grid.update-4321',
      configDir: configDir,
      logPath: '/Users/me/cfg/updates/install.log',
    );

    test('waits for the pid, at most 120 s, then leaves everything alone', () {
      final s = script();
      expect(s, contains('kill -0 4321 2>/dev/null'));
      expect(s, contains('sleep 0.2'));
      expect(macWaitSteps * 0.2, 120);
      expect(s, contains('-gt $macWaitSteps'));
      // The give-up branch exits before any move.
      expect(s.indexOf('exit 0'), lessThan(s.indexOf(r'mv "$APP"')));
    });

    test('moves the old app aside, the new one in, and rolls back', () {
      final s = script();
      expect(s, contains(r'mv "$APP" "$OLD"'));
      expect(s, contains(r'mv "$NEW" "$APP"'));
      // The rollback is the move of the old one back.
      expect(s, contains(r'mv "$OLD" "$APP"'));
      expect(s, contains(r'rm -rf "$OLD"'));
      expect(s, contains(r'rm -rf "$STAGE"'));
      expect(s, contains(r'xattr -dr com.apple.quarantine "$APP"'));
      expect(s.trimRight(), endsWith(r'open -n "$APP"'));
    });

    test('quotes paths with spaces and single quotes', () {
      final s = script(bundle: "/Users/o'neil/My Apps/PG.app");
      expect(s, contains(r"APP='/Users/o'\''neil/My Apps/PG.app'"));
      expect(s, contains("STAGE='/Applications/.Projector Grid.update-4321'"));
    });

    test('restarts on the config folder only when the app had one', () {
      expect(script(), isNot(contains('config-dir')));
      final s = script(configDir: "/tmp/my cfg/o'neil");
      expect(
        s.trimRight(),
        endsWith(
          "open -n \"\$APP\" --args '--config-dir=/tmp/my cfg/o'\\''neil'",
        ),
      );
    });

    test('logs to the updates folder', () {
      expect(
        script(),
        contains("exec >> '/Users/me/cfg/updates/install.log' 2>&1"),
      );
    });
  });

  group('SystemUpdateInstaller on macOS', () {
    late Directory root;
    late Directory apps;
    late Directory temp;
    late File dmg;
    late String executable;
    final calls = <List<String>>[];
    final detached = <List<String>>[];

    setUp(() {
      calls.clear();
      detached.clear();
      root = Directory.systemTemp.createTempSync('pgrid_mac_test');
      apps = Directory('${root.path}/Applications')..createSync();
      temp = Directory('${root.path}/tmp')..createSync();
      dmg = File('${root.path}/ProjectorGrid-macOS.dmg')
        ..writeAsStringSync('x');
      executable =
          '${apps.path}/Projector Grid.app/Contents/MacOS/projector_grid';
    });
    tearDown(() => root.deleteSync(recursive: true));

    /// A `hdiutil` and `ditto` that behave: attach shows one app at the mount
    /// point, ditto creates the copy.
    Future<ProcessResult> well(String exe, List<String> args) async {
      calls.add([exe.split('/').last, ...args]);
      if (exe.endsWith('hdiutil') && args.first == 'attach') {
        final mount = args[args.indexOf('-mountpoint') + 1];
        Directory('$mount/Projector Grid.app/Contents')
            .createSync(recursive: true);
      } else if (exe.endsWith('ditto')) {
        Directory(args.last).createSync(recursive: true);
      }
      return _result(0);
    }

    SystemUpdateInstaller installer(ProcessRun run, {String? configDir}) =>
        SystemUpdateInstaller(
          platform: UpdatePlatform.macos,
          configDir: configDir,
          updatesDir: '${root.path}/updates',
          run: run,
          startDetached: (exe, args) async => detached.add([exe, ...args]),
          resolvedExecutable: executable,
          processId: 777,
          tempDir: temp,
        );

    List<String> names() => [for (final c in calls) '${c[0]} ${c[1]}'];

    test(
      'mounts, copies next to the app, detaches, then runs the script',
      () async {
        final result = await installer(
          well,
          configDir: '${root.path}/cfg',
        ).start(filePath: dmg.path, version: '2.2.0');
        expect(result, isA<InstallStarted>());
        expect(names()[0], 'hdiutil attach');
        expect(calls[0], containsAllInOrder(['-nobrowse', '-readonly']));
        expect(names()[1], startsWith('ditto '));
        expect(names()[2], 'hdiutil detach');
        expect(
          calls[1][2],
          endsWith('/.Projector Grid.update-777/Projector Grid.app'),
        );

        expect(detached, hasLength(1));
        expect(detached.single[0], '/bin/sh');
        final script = File(detached.single[1]).readAsStringSync();
        expect(script, contains('kill -0 777'));
        expect(script, contains("--config-dir=${root.path}/cfg"));
        // The mount point folder is gone.
        expect(temp.listSync(), isEmpty);
      },
    );

    test(
      'a folder that cannot be written is notWritable, nothing mounted',
      () async {
        apps.deleteSync(recursive: true);
        final result = await installer(well)
            .start(filePath: dmg.path, version: '2.2.0');
        expect(result, isA<InstallNotWritable>());
        expect(calls, isEmpty);
      },
    );

    test('outside an app bundle is a failed start', () async {
      executable = '/usr/local/bin/projector_grid';
      final result = await installer(well)
          .start(filePath: dmg.path, version: '2.2.0');
      expect(result, isA<InstallFailed>());
      expect(calls, isEmpty);
    });

    test('a failed attach is a failed start with the tool message', () async {
      final result = await installer((exe, args) async {
        calls.add([exe.split('/').last, ...args]);
        return _result(1, stderr: 'no mountable file systems');
      }).start(filePath: dmg.path, version: '2.2.0') as InstallFailed;
      expect(result.detail, contains('no mountable file systems'));
      expect(detached, isEmpty);
      expect(temp.listSync(), isEmpty);
    });

    test(
      'a failed copy detaches, removes the staging folder and fails',
      () async {
        final result = await installer((exe, args) async {
          if (exe.endsWith('ditto')) {
            calls.add(['ditto', ...args]);
            return _result(1, stderr: 'No space left on device');
          }
          return well(exe, args);
        }).start(filePath: dmg.path, version: '2.2.0') as InstallFailed;
        expect(result.detail, contains('No space left'));
        expect(names(), contains('hdiutil detach'));
        expect(detached, isEmpty);
        expect(apps.listSync(), isEmpty);
        expect(temp.listSync(), isEmpty);
      },
    );

    test('a disk image with two apps is a failed start', () async {
      final result = await installer((exe, args) async {
        final r = await well(exe, args);
        if (exe.endsWith('hdiutil') && args.first == 'attach') {
          final mount = args[args.indexOf('-mountpoint') + 1];
          Directory('$mount/Other.app').createSync();
        }
        return r;
      }).start(filePath: dmg.path, version: '2.2.0');
      expect(result, isA<InstallFailed>());
      expect(names(), contains('hdiutil detach'));
      expect(detached, isEmpty);
    });
  });

  group('macSwapScript run by a shell', () {
    late Directory root;
    late String base;

    setUp(() {
      root = Directory.systemTemp.createTempSync('pgrid_swap_test');
      // Forward slashes: a POSIX shell reads them on every host.
      base = root.path.replaceAll(r'\', '/');
      for (final d in ['bin', 'Apps/PG.app', 'Apps/.stage/New.app']) {
        Directory('$base/$d').createSync(recursive: true);
      }
      File('$base/Apps/PG.app/version').writeAsStringSync('old');
      File('$base/Apps/.stage/New.app/version').writeAsStringSync('new');
      // `open` and `xattr` only write down how they were called.
      for (final tool in ['open', 'xattr']) {
        File('$base/bin/$tool').writeAsStringSync(
          '#!/bin/sh\necho "$tool \$@" >> "$base/calls.log"\n',
        );
      }
    });
    tearDown(() => root.deleteSync(recursive: true));

    Future<List<String>> run(String script) async {
      final file = File('$base/swap.sh')..writeAsStringSync(script);
      await Process.run('sh', ['-c', 'chmod +x "$base"/bin/*']);
      final separator = Platform.isWindows ? ';' : ':';
      final result = await Process.run(
        'sh',
        [file.path],
        environment: {
          'PATH':
              '${root.path}${Platform.pathSeparator}bin$separator'
              '${Platform.environment['PATH']}',
        },
      );
      expect(result.exitCode, 0, reason: '${result.stderr}');
      final log = File('$base/calls.log');
      return log.existsSync() ? log.readAsLinesSync() : [];
    }

    String script({required String newBundle, String? configDir}) =>
        macSwapScript(
          // A process that does not exist: the wait ends at once.
          pid: 2147000,
          bundle: '$base/Apps/PG.app',
          newBundle: newBundle,
          stagingDir: '$base/Apps/.stage',
          configDir: configDir,
          logPath: '$base/install.log',
        );

    test('swaps the bundle, cleans up and starts the new app', () async {
      final calls = await run(
        script(
          newBundle: '$base/Apps/.stage/New.app',
          configDir: '$base/my cfg',
        ),
      );
      expect(File('$base/Apps/PG.app/version').readAsStringSync(), 'new');
      expect(Directory('$base/Apps/.stage').existsSync(), isFalse);
      expect(calls, [
        'xattr -dr com.apple.quarantine $base/Apps/PG.app',
        'open -n $base/Apps/PG.app --args --config-dir=$base/my cfg',
      ]);
    }, skip: !hasShellSync() ? 'no POSIX shell on this host' : false);

    test('puts the old app back when the new one cannot be moved in', () async {
      final calls = await run(
        script(newBundle: '$base/Apps/.stage/Missing.app'),
      );
      expect(File('$base/Apps/PG.app/version').readAsStringSync(), 'old');
      expect(Directory('$base/Apps/.stage').existsSync(), isFalse);
      expect(calls, ['open -n $base/Apps/PG.app']);
    }, skip: !hasShellSync() ? 'no POSIX shell on this host' : false);
  });
}

/// Whether a POSIX shell can be started here (macOS and Linux always, a
/// Windows host with Git's `sh` on the PATH).
bool hasShellSync() {
  try {
    return Process.runSync('sh', ['-c', 'true']).exitCode == 0;
  } on ProcessException {
    return false;
  }
}
