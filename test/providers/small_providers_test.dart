import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/features/workspace/domain/event_log_store.dart';
import 'package:projector_grid/features/workspace/domain/log_event.dart';
import 'package:projector_grid/features/workspace/domain/projector_node.dart';
import 'package:projector_grid/features/workspace/presentation/providers/app_settings_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/custom_commands_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/event_log_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/status_summary_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';

import '../helpers/fake_protocol_service.dart';
import '../helpers/provider_harness.dart';
import '../helpers/test_config_dir.dart';

/// An event that counts how often any such event's batch is read.
class _CountedEvent extends LogEvent {
  _CountedEvent(String message, {super.batch, super.nodeId, super.outcome})
    : super(
        severity: LogSeverity.info,
        type: LogEventType.command,
        message: message,
      );

  static int batchReads = 0;

  @override
  CommandBatch? get batch {
    batchReads++;
    return super.batch;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final configDir = useTempConfigDir();

  test('the Web Access link address survives a restart', () {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    c.read(appSettingsProvider.notifier).setWebUrlIp('10.1.2.3');

    final restarted = ProviderContainer();
    addTearDown(restarted.dispose);
    expect(restarted.read(appSettingsProvider).webUrlIp, '10.1.2.3');
  });

  group('statusSummaryProvider', () {
    test('counts online and offline', () {
      final c = makeContainer(FakeProtocolService());
      c.read(workspaceProvider.notifier).setNodes([
        node('1'),
        node('2', status: ConnectionStatus.unprotected),
        node('3', status: ConnectionStatus.offline),
        node('4', status: ConnectionStatus.unauthorized),
        node('5').copyWith(errors: 'U200'),
      ]);
      expect(c.read(statusSummaryProvider), (
        total: 5,
        online: 3,
        offline: 1,
        wrongLogin: 1,
      ));
    });

    test('does not notify when the counts are unchanged', () {
      final c = makeContainer(FakeProtocolService());
      final ws = c.read(workspaceProvider.notifier);
      ws.setNodes([node('1'), node('2', status: ConnectionStatus.offline)]);

      var notifications = 0;
      c.listen(statusSummaryProvider, (_, _) => notifications++);

      // A telemetry-style change that leaves every count the same.
      ws.setNodes([
        node('1').copyWith(intakeTemp: '31°C', powerStatus: PowerStatus.on),
        node('2', status: ConnectionStatus.offline),
      ]);
      c.read(statusSummaryProvider);
      expect(notifications, 0);

      ws.setNodes([node('1'), node('2')]);
      c.read(statusSummaryProvider);
      expect(notifications, 1);
    });
  });

  group('eventLogProvider', () {
    LogEvent event(int i) => LogEvent(
      severity: LogSeverity.info,
      type: LogEventType.command,
      message: 'e$i',
    );

    test('newest first, capped at about maxRows', () {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      final log = c.read(eventLogProvider.notifier);
      const max = EventLogNotifier.maxRows;
      const count = max * 2;
      for (var i = 0; i < count; i++) {
        log.log(event(i));
      }
      final events = c.read(eventLogProvider);
      expect(
        events.length,
        inInclusiveRange(max, max + EventLogStore.slack - 1),
      );
      expect(events.map((e) => e.message), [
        for (var i = 0; i < events.length; i++) 'e${count - 1 - i}',
      ]);
    });

    test('clear empties it, and the cap starts over', () {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      final log = c.read(eventLogProvider.notifier);
      const max = EventLogNotifier.maxRows;
      for (var i = 0; i < max + 10; i++) {
        log.log(event(i));
      }
      log.clear();
      expect(c.read(eventLogProvider), isEmpty);
      for (var i = 0; i < max; i++) {
        log.log(event(i));
      }
      expect(c.read(eventLogProvider), hasLength(max));
      expect(c.read(eventLogProvider).last.message, 'e0');
    });

    // Every pass over the log (building the rows, picking the kept ones)
    // reads each event's batch, so the reads count the passes.
    void logAll(Iterable<_CountedEvent> events) {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      final log = c.read(eventLogProvider.notifier);
      _CountedEvent.batchReads = 0;
      var logged = 0;
      for (final e in events) {
        log.log(e);
        logged++;
        // Checked on the way: rows built for every event take minutes.
        if (_CountedEvent.batchReads > logged * 20) {
          fail('$logged events took ${_CountedEvent.batchReads} reads');
        }
      }
      expect(logged, greaterThanOrEqualTo(20000));
      expect(_CountedEvent.batchReads, greaterThan(logged));
    }

    test('20000 events of one row each are read a few times each', () {
      logAll([for (var i = 0; i < 20000; i++) _CountedEvent('e$i')]);
    });

    test('20000 events of commands to 40 projectors are read a few times '
        'each', () {
      final nodeIds = [for (var i = 0; i < 40; i++) '$i'];
      logAll([
        for (var b = 0; b < 500; b++)
          for (final batch in [
            CommandBatch(
              id: 'b$b',
              command: 'OSH:0',
              source: CommandSource.controlBar,
              target: '40 projectors',
              nodeIds: nodeIds,
            ),
          ]) ...[
            for (final id in nodeIds)
              _CountedEvent(
                'Sent',
                batch: batch,
                nodeId: id,
                outcome: CommandOutcome.sent,
              ),
            _CountedEvent('Shutter Open', batch: batch),
          ],
      ]);
    });
  });

  group('customCommandsProvider', () {
    ProviderContainer container() {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      c.listen(customCommandsProvider, (_, _) {});
      return c;
    }

    test('rejects a name whose slug is already taken', () {
      final c = container();
      final cmds = c.read(customCommandsProvider.notifier);
      expect(cmds.add('Dynamic Contrast', 'VXX:DCNI0=+00001'), isTrue);
      expect(cmds.add('dynamic contrast!', 'OSH:1'), isFalse);
      expect(cmds.add('Dynamic-Contrast', 'OSH:1'), isFalse);
      expect(cmds.add('Dynamic Contrast 2', 'OSH:1'), isTrue);
      expect(c.read(customCommandsProvider), hasLength(2));
    });

    test('update may keep its own slug but not take another', () {
      final c = container();
      final cmds = c.read(customCommandsProvider.notifier);
      cmds.add('Alpha', 'A');
      // Ids are microsecondsSinceEpoch; Windows' clock is coarse enough that
      // back-to-back adds would otherwise share one.
      sleep(const Duration(milliseconds: 5));
      cmds.add('Beta', 'B');
      final alpha = c.read(customCommandsProvider).first;
      expect(cmds.update(alpha.id, 'ALPHA', 'A2'), isTrue);
      expect(cmds.update(alpha.id, 'beta', 'A3'), isFalse);
      expect(c.read(customCommandsProvider).first.command, 'A2');
    });

    test('resolveBySlug', () {
      final c = container();
      final cmds = c.read(customCommandsProvider.notifier);
      cmds.add('House Lights', 'OSH:1');
      expect(cmds.resolveBySlug('house-lights'), 'OSH:1');
      expect(cmds.resolveBySlug('nope'), isNull);
    });

    test('persists and reloads; a malformed entry is dropped alone', () {
      final c = container();
      c.read(customCommandsProvider.notifier)
        ..add('One', '1')
        ..add('Two', '2');

      // The commands live in the panel's Custom card: a broken item there is
      // dropped alone.
      final file = File(
        '${configDir().path}${Platform.pathSeparator}command_panel.json',
      );
      final json = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
      final cards = (json['pages'] as List).first['cards'] as List;
      final custom = cards.firstWhere((c) => c['title'] == 'Custom') as Map;
      (custom['items'] as List).add({'id': 1});
      file.writeAsStringSync(jsonEncode(json));

      final reloaded = container();
      expect(reloaded.read(customCommandsProvider).map((c) => c.name), [
        'One',
        'Two',
      ]);
    });
  });
}
