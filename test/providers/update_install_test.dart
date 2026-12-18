import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/core/services/update_installer.dart';
import 'package:projector_grid/features/workspace/domain/log_event.dart';
import 'package:projector_grid/features/workspace/domain/update_check.dart';
import 'package:projector_grid/features/workspace/presentation/providers/event_log_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/update_provider.dart';

import '../helpers/test_config_dir.dart';
import '../helpers/update_fakes.dart';

void main() {
  useTempConfigDir();

  late FakeUpdateService service;
  late FakeUpdateInstaller installer;

  /// A container whose check found the release with its installer already
  /// downloaded and verified, so the state is `ready`.
  Future<ProviderContainer> readyContainer() async {
    final c = ProviderContainer(
      overrides: [
        ...updateBaseOverrides(service, installer: installer),
        updateStartupDelayProvider.overrideWithValue(Duration.zero),
      ],
    );
    addTearDown(c.dispose);
    await c.read(updateProvider.notifier).checkNow();
    expect(c.read(updateProvider).phase, UpdatePhase.ready);
    return c;
  }

  List<LogEvent> log(ProviderContainer c) => c.read(eventLogProvider);

  /// The rows added since the log had [before] rows (newest first).
  List<LogEvent> newRows(ProviderContainer c, int before) =>
      log(c).take(log(c).length - before).toList();

  UpdateNotifier notifier(ProviderContainer c) =>
      c.read(updateProvider.notifier);

  setUp(() {
    service = FakeUpdateService()..existing = '/updates/2.2.0/Setup.exe';
    installer = FakeUpdateInstaller();
  });

  group('requestInstall and cancelInstall', () {
    test(
      'requestInstall sets installing from ready and keeps the file',
      () async {
        final c = await readyContainer();
        notifier(c).requestInstall();
        final state = c.read(updateProvider);
        expect(state.phase, UpdatePhase.installing);
        expect(state.filePath, '/updates/2.2.0/Setup.exe');
        expect(state.offer, isNotNull);
        expect(installer.starts, isEmpty, reason: 'the screen starts it');
      },
    );

    test('requestInstall does nothing outside ready', () async {
      final c = ProviderContainer(
        overrides: updateBaseOverrides(service, installer: installer),
      );
      addTearDown(c.dispose);
      notifier(c).requestInstall();
      expect(c.read(updateProvider).phase, UpdatePhase.idle);

      service.existing = null;
      await notifier(c).checkNow();
      expect(c.read(updateProvider).phase, UpdatePhase.available);
      notifier(c).requestInstall();
      expect(c.read(updateProvider).phase, UpdatePhase.available);
    });

    test('a second requestInstall while installing changes nothing', () async {
      final c = await readyContainer();
      final phases = <UpdatePhase>[];
      c.listen(updateProvider.select((s) => s.phase), (_, p) => phases.add(p));
      notifier(c)
        ..requestInstall()
        ..requestInstall();
      expect(phases, [UpdatePhase.installing]);
    });

    test('cancelInstall goes back to ready without a log row', () async {
      final c = await readyContainer();
      final rows = log(c).length;
      notifier(c).requestInstall();
      notifier(c).cancelInstall();
      final state = c.read(updateProvider);
      expect(state.phase, UpdatePhase.ready);
      expect(state.filePath, '/updates/2.2.0/Setup.exe');
      expect(log(c), hasLength(rows));
      expect(installer.starts, isEmpty);
    });

    test('cancelInstall outside installing does nothing', () async {
      final c = await readyContainer();
      notifier(c).cancelInstall();
      expect(c.read(updateProvider).phase, UpdatePhase.ready);
    });

    test('a check changes nothing while installing', () async {
      final c = await readyContainer();
      notifier(c).requestInstall();
      final fetches = service.fetchCalls;
      await notifier(c).checkNow();
      expect(service.fetchCalls, fetches);
      expect(c.read(updateProvider).phase, UpdatePhase.installing);
    });
  });

  group('startInstaller', () {
    test('started: true, one row that names the version', () async {
      final c = await readyContainer();
      notifier(c).requestInstall();
      final rows = log(c).length;

      expect(await notifier(c).startInstaller(), isTrue);
      expect(installer.starts, [
        (filePath: '/updates/2.2.0/Setup.exe', version: '2.2.0'),
      ]);
      expect(c.read(updateProvider).phase, UpdatePhase.installing);
      final added = newRows(c, rows);
      expect(added, hasLength(1));
      expect(added.single.type, LogEventType.command);
      expect(added.single.severity, LogSeverity.info);
      expect(added.single.message, startsWith('Installing update 2.2.0'));
    });

    test('it starts the installer once, whatever calls it again', () async {
      final c = await readyContainer();
      notifier(c).requestInstall();
      installer.gate = Completer<void>();
      final first = notifier(c).startInstaller();
      expect(await notifier(c).startInstaller(), isFalse);
      installer.gate!.complete();
      expect(await first, isTrue);
      expect(await notifier(c).startInstaller(), isFalse);
      expect(installer.starts, hasLength(1));
    });

    test('only installing may start it', () async {
      final c = await readyContainer();
      expect(await notifier(c).startInstaller(), isFalse);
      expect(installer.starts, isEmpty);
    });

    test(
      'declined: error at stage install, offer and file kept, a row',
      () async {
        installer.result = const InstallDeclined();
        final c = await readyContainer();
        notifier(c).requestInstall();
        final rows = log(c).length;

        expect(await notifier(c).startInstaller(), isFalse);
        final state = c.read(updateProvider);
        expect(state.phase, UpdatePhase.error);
        expect(state.failure!.stage, UpdateStage.install);
        expect(state.failure!.reason, UpdateFailureReason.installDeclined);
        expect(state.offer, isNotNull);
        expect(state.filePath, '/updates/2.2.0/Setup.exe');

        final added = newRows(c, rows);
        expect(added, hasLength(1));
        expect(added.single.severity, LogSeverity.error);
        expect(
          added.single.message,
          'Update 2.2.0 install failed: Windows did not allow the installer to run',
        );
      },
    );

    test('notWritable: error with that reason', () async {
      installer.result = const InstallNotWritable();
      final c = await readyContainer();
      notifier(c).requestInstall();
      expect(await notifier(c).startInstaller(), isFalse);
      final state = c.read(updateProvider);
      expect(state.phase, UpdatePhase.error);
      expect(state.failure!.reason, UpdateFailureReason.notWritable);
      expect(state.filePath, isNotNull);
    });

    test('failed: error installFailed, the detail stays in the log', () async {
      installer.result = const InstallFailed('hdiutil attach failed: busy');
      final c = await readyContainer();
      notifier(c).requestInstall();
      expect(await notifier(c).startInstaller(), isFalse);
      final state = c.read(updateProvider);
      expect(state.failure!.reason, UpdateFailureReason.installFailed);
      expect(state.failure!.detail, contains('busy'));
      expect(log(c).first.message, contains('hdiutil attach failed: busy'));
      expect(
        updateFailureSentence(state.failure!),
        'The installer could not be started.',
      );
    });

    test('an installer that throws is a failed start, not a crash', () async {
      final c = ProviderContainer(
        overrides: updateBaseOverrides(
          service,
          installer: _ThrowingInstaller(),
        ),
      );
      addTearDown(c.dispose);
      await notifier(c).checkNow();
      notifier(c).requestInstall();
      expect(await notifier(c).startInstaller(), isFalse);
      expect(
        c.read(updateProvider).failure!.reason,
        UpdateFailureReason.installFailed,
      );
    });

    test(
      'after an error the download is kept and a check offers it again',
      () async {
        installer.result = const InstallDeclined();
        final c = await readyContainer();
        notifier(c).requestInstall();
        await notifier(c).startInstaller();
        expect(
          service.downloads,
          isEmpty,
          reason: 'nothing is downloaded again',
        );

        // The status entry still announces the version.
        final entry = c.read(updateStatusEntryProvider);
        expect(entry!.version, '2.2.0');

        await notifier(c).checkNow();
        expect(c.read(updateProvider).phase, UpdatePhase.ready);
        installer.result = const InstallStarted();
        notifier(c).requestInstall();
        expect(await notifier(c).startInstaller(), isTrue);
        expect(installer.starts, hasLength(2));
      },
    );
  });

  group('failure wording', () {
    test('every install reason has a plain ASCII sentence and log text', () {
      for (final reason in [
        UpdateFailureReason.installDeclined,
        UpdateFailureReason.installFailed,
        UpdateFailureReason.notWritable,
      ]) {
        final f = UpdateFailure(UpdateStage.install, reason);
        for (final text in [updateFailureSentence(f), updateFailureText(f)]) {
          expect(text, isNotEmpty);
          expect(text.codeUnits.every((c) => c < 128), isTrue, reason: text);
          expect(text, isNot(contains(' - ')));
        }
      }
    });
  });
}

class _ThrowingInstaller implements UpdateInstaller {
  @override
  Future<InstallStartResult> start({
    required String filePath,
    required String version,
  }) => throw StateError('boom');
}
