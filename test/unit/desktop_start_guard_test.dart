import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/core/services/app_log_file.dart';
import 'package:projector_grid/core/services/desktop_process.dart';
import 'package:projector_grid/core/services/external_links.dart';
import 'package:projector_grid/core/services/update_installer.dart';
import 'package:projector_grid/features/workspace/domain/update_check.dart';
import 'package:projector_grid/features/workspace/presentation/providers/event_log_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/project_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/warp_diagnostics_provider.dart';

import '../helpers/desktop_start_guard.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/provider_harness.dart';
import '../helpers/test_config_dir.dart';

/// No program has this name, so a hole in the guard would open nothing.
const _noProgram = 'pgrid-no-such-program';

void main() {
  group('the guard', () {
    final refused = throwsA(
      isA<ProcessException>().having(
        (e) => e.message,
        'message',
        contains('desktop_start_guard'),
      ),
    );

    test('refuses both starters and records each attempt', () async {
      await expectLater(runProcess(_noProgram, ['a']), refused);
      await expectLater(
        startProcess(_noProgram, ['b'], mode: ProcessStartMode.detached),
        refused,
      );

      final starts = takeRefusedStarts();
      expect(
        [
          for (final s in starts) [s.executable, ...s.arguments],
        ],
        [
          [_noProgram, 'a'],
          [_noProgram, 'b'],
        ],
      );
      expect(
        refusedStartsFailure(starts),
        allOf(
          contains('$_noProgram a'),
          contains('projectSaveDialogProvider'),
          contains('projectOpenDialogProvider'),
        ),
      );
      expect(takeRefusedStarts(), isEmpty);
      expect(refusedStartsFailure([]), isNull);
    });

    test('a start nobody waits for is recorded at once', () {
      unawaited(runProcess(_noProgram, []).then((_) {}, onError: (_) {}));
      expect(takeRefusedStarts(), hasLength(1));
    });

    test('allowRealRun lets through only what it was given', () async {
      allowRealRun((executable, _) => executable == 'something else');
      await expectLater(runProcess(_noProgram, []), refused);
      expect(takeRefusedStarts(), hasLength(1));
    });

    group('after a test that put the real starters back', () {
      test('(the test)', () {
        debugRunProcess = runRealProcess;
        debugStartProcess = Process.start;
      });

      test('the next one is guarded again', () async {
        await expectLater(runProcess(_noProgram, []), refused);
        await expectLater(startProcess(_noProgram, []), refused);
        expect(takeRefusedStarts(), hasLength(2));
      });
    });

    group('an attempt', () {
      // Runs before the guard's own tear down, which would fail the test.
      tearDown(() => expect(takeRefusedStarts(), hasLength(1)));

      test('is still there when the tear downs run', () async {
        await expectLater(runProcess(_noProgram, []), refused);
      });
    });
  });

  group('every place that starts a program is refused:', () {
    final configDir = useTempConfigDir();

    /// The one attempt the guard would have failed this test with.
    RefusedStart theStart() {
      final start = takeRefusedStarts().single;
      expect(refusedStartsFailure([start]), contains(start.executable));
      return start;
    }

    final dialogProgram = Platform.isWindows ? 'powershell' : 'osascript';

    test('the save dialog, though the app catches the error', () async {
      final c = makeContainer(FakeProtocolService());
      expect(
        await c.read(projectStateProvider.notifier).saveProjectAs(),
        isFalse,
      );
      expect(
        c.read(eventLogProvider).single.message,
        contains('Failed to open the file picker'),
      );
      final start = theStart();
      expect(start.executable, dialogProgram);
      expect(start.arguments.last, contains('Save Project'));
      expect(
        refusedStartsFailure([start]),
        contains(
          'package:projector_grid/core/services/native_file_dialog.dart',
        ),
      );
    });

    test('the open dialog, though the app catches the error', () async {
      final c = makeContainer(FakeProtocolService());
      expect(
        await c
            .read(projectStateProvider.notifier)
            .pickAndOpenProject(confirmChanges: () async => true),
        isFalse,
      );
      final start = theStart();
      expect(start.executable, dialogProgram);
      expect(start.arguments.last, contains('Open Project'));
    });

    test('the save dialog of the warp diagnostics', () async {
      final c = makeContainer(FakeProtocolService());
      await expectLater(
        c.read(warpDiagnosticsSaveDialogProvider)(
          title: 'Save diagnostics',
          defaultName: 'a.txt',
          filterLabel: 'Text file',
          extension: 'txt',
        ),
        throwsA(isA<ProcessException>()),
      );
      final start = theStart();
      expect(start.executable, dialogProgram);
      expect(start.arguments.last, contains('Save diagnostics'));
    });

    test('the logs folder', () async {
      await expectLater(AppLog.openFolder(), throwsA(isA<ProcessException>()));
      final start = theStart();
      expect(start.executable, Platform.isWindows ? 'explorer' : 'open');
      expect(start.arguments, [logsFolderPath]);
    });

    test('a link', () async {
      const url = 'http://127.0.0.1/';
      final errors = <Object>[];
      runZonedGuarded(() => openInBrowser(url), (e, _) => errors.add(e));
      await pumpEventQueue();
      expect(errors.single, isA<ProcessException>());
      final start = theStart();
      expect(start.executable, Platform.isWindows ? 'cmd' : 'open');
      expect(start.arguments.last, url);
    });

    group('the update,', () {
      /// The installer step with its own starters, except where given.
      Future<InstallStartResult> install(
        UpdatePlatform platform, {
        ProcessRun? run,
      }) {
        final dir = configDir().path;
        // Not a program: a hole in the guard would start nothing.
        final file = File('$dir/update.bin')..writeAsStringSync('x');
        Directory('$dir/Applications').createSync();
        return SystemUpdateInstaller(
          platform: platform,
          updatesDir: '$dir/updates',
          run: run,
          resolvedExecutable: '$dir/Applications/PG.app/Contents/MacOS/pg',
          processId: 2147000,
          tempDir: configDir(),
        ).start(filePath: file.path, version: '9.9.9');
      }

      test('Setup on Windows', () async {
        expect(await install(UpdatePlatform.windows), isA<InstallFailed>());
        final start = theStart();
        expect(start.executable, endsWith('update.bin'));
        expect(start.arguments, contains('/SILENT'));
      });

      test('the disk image tools on macOS', () async {
        expect(await install(UpdatePlatform.macos), isA<InstallFailed>());
        final start = theStart();
        expect(start.executable, '/usr/bin/hdiutil');
        expect(start.arguments.first, 'attach');
      });

      test('the swap script on macOS', () async {
        final result = await install(
          UpdatePlatform.macos,
          run: (exe, args) async {
            if (args.first == 'attach') {
              final mount = args[args.indexOf('-mountpoint') + 1];
              Directory('$mount/PG.app').createSync();
            }
            return ProcessResult(0, 0, '', '');
          },
        );
        expect(result, isA<InstallFailed>());
        final start = theStart();
        expect(start.executable, '/bin/sh');
        expect(start.arguments.single, endsWith('swap.sh'));
      });
    });
  });

  test('only desktop_process.dart starts a process', () {
    final direct = RegExp(r'\bProcess\s*\.\s*(run|runSync|start)\b');
    final files = [
      for (final f in Directory('lib').listSync(recursive: true))
        if (f is File &&
            f.path.endsWith('.dart') &&
            direct.hasMatch(f.readAsStringSync()))
          f.uri.pathSegments.last,
    ];
    expect(
      files,
      ['desktop_process.dart'],
      reason:
          'use runProcess / startProcess: a start past them opens a real '
          'window when a test reaches it',
    );
  });
}
