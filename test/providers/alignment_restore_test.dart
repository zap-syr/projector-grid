import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/features/workspace/domain/log_event.dart';
import 'package:projector_grid/features/workspace/domain/projector_node.dart';
import 'package:projector_grid/features/workspace/presentation/providers/alignment_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/app_settings_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/event_log_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';

import '../helpers/fake_protocol_service.dart';
import '../helpers/provider_harness.dart';
import '../helpers/test_config_dir.dart';

/// Refuses the commands in [refused], by projector.
class _Fake extends FakeProtocolService {
  final refused = <(String ip, String cmd)>{};

  @override
  Future<bool> sendCommand(
    String ip,
    int port,
    String login,
    String password,
    String cmd,
  ) async {
    final ok = await super.sendCommand(ip, port, login, password, cmd);
    return ok && !refused.contains((ip, cmd));
  }
}

/// What entry has to know about a projector to take it into Alignment mode,
/// and what exit does and reports when it cannot put it back.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  useTempConfigDir();

  const ip1 = '10.0.0.1';
  const ip2 = '10.0.0.2';

  late _Fake fake;
  setUp(() {
    fake = _Fake()
      ..rawResponses.addAll({
        'QSH': '0',
        'QTS': '00',
        'QVX:SEFS1': 'SEFS1=0.0',
        'QVX:SEFS2': 'SEFS2=0.0',
      });
  });

  ProviderContainer setUpRow({int count = 2}) {
    final c = makeContainer(fake);
    c.read(workspaceProvider.notifier).setNodes([
      // A card's name is the model the projector reports.
      node('1', x: 40).copyWith(name: 'PT-RZ34K'),
      if (count > 1) node('2', x: 180).copyWith(name: 'PT-RQ25K'),
    ]);
    return c;
  }

  AlignmentNotifier mode(ProviderContainer c) =>
      c.read(alignmentProvider.notifier);

  Future<void> settle() => pumpEventQueue();

  List<String> sentTo(String ip) => [
    for (final (i, cmd) in fake.sentCommands)
      if (i == ip) cmd,
  ];

  /// The line the exit ends with.
  (LogSeverity, String) offLine(ProviderContainer c) => c
      .read(eventLogProvider)
      .where((e) => e.message.startsWith('Alignment mode off'))
      .map((e) => (e.severity, e.message))
      .single;

  const restored = (
    LogSeverity.info,
    'Alignment mode off, projectors restored',
  );

  group('entry', () {
    test('a projector whose pattern cannot be read stays out', () async {
      final c = setUpRow();
      fake.rawResponsesByIp[ip1] = {'QTS': null};
      await mode(c).enter();
      await settle();

      expect(c.read(alignmentProvider).scope, {'2'});
      expect(sentTo(ip1), isEmpty);
      expect(fake.sentQuick, [(ip1, 'QTS')], reason: 'asked once more');
    });

    test('a pattern read at the second ask is put back at exit', () async {
      final c = setUpRow(count: 1);
      fake.replyQueue['QTS'] = [null, '08'];
      await mode(c).enter();
      await settle();
      expect(c.read(alignmentProvider).scope, {'1'});
      fake.sentCommands.clear();

      await mode(c).exit();
      expect(sentTo(ip1), ['OTS:08']);
    });

    test('a user test pattern is captured and put back', () async {
      final c = setUpRow(count: 1);
      fake.rawResponses['QTS'] = 'A1';
      await mode(c).enter();
      await settle();
      expect(c.read(alignmentProvider).scope, {'1'});
      fake.sentCommands.clear();

      await mode(c).exit();
      expect(sentTo(ip1), ['OTS:A1']);
    });
  });

  group('exit', () {
    // Projector 1 had the focus and is now closed, so it needs its pattern
    // and its shutter back; projector 2 needs its pattern.
    Future<ProviderContainer> onSecond() async {
      final c = setUpRow();
      await mode(c).enter();
      await settle();
      mode(c).next();
      await settle();
      fake.sentCommands.clear();
      return c;
    }

    test('everything put back is logged as restored', () async {
      final c = await onSecond();
      await mode(c).exit();

      expect(sentTo(ip1), ['OTS:00', 'OSH:0']);
      expect(offLine(c), restored);
      expect(fake.sentQuick, isEmpty);
    });

    test('the shutter is still tried after a refused pattern', () async {
      final c = await onSecond();
      fake.refused.add((ip1, 'OTS:00'));
      await mode(c).exit();

      expect(sentTo(ip1), ['OTS:00', 'OSH:0']);
      expect(fake.sentQuick, [(ip1, 'QSH')]);
      expect(offLine(c), (
        LogSeverity.warning,
        'Alignment mode off, not restored: PT-RZ34K (10.0.0.1)',
      ));
    });

    test('a projector that is gone gets no second command', () async {
      final c = await onSecond();
      fake.refused.add((ip1, 'OTS:00'));
      fake.rawResponsesByIp[ip1] = {'QSH': null};
      await mode(c).exit();

      expect(sentTo(ip1), ['OTS:00']);
      expect(fake.sentQuick, [(ip1, 'QSH')]);
      expect(offLine(c).$2, endsWith('not restored: PT-RZ34K (10.0.0.1)'));
    });

    test('the fade of a projector that is gone is not tried, and is written '
        'once the projector is back', () async {
      fake.rawResponses['QVX:SEFS1'] = 'SEFS1=2.0';
      final c = await onSecond();
      fake.refused.add((ip1, 'OTS:00'));
      fake.rawResponsesByIp[ip1] = {'QSH': null};
      await mode(c).exit();

      expect(sentTo(ip1), ['OTS:00']);
      expect(fake.sentQuick, [(ip1, 'QSH')]);
      expect(offLine(c).$2, endsWith('not restored: PT-RZ34K (10.0.0.1)'));
      Iterable<String> pending() =>
          c.read(appSettingsProvider).pendingFadeRestores.keys;
      expect(pending(), [ip1]);

      // Offline and online again, as the poll reports it.
      fake.refused.clear();
      fake.rawResponsesByIp.clear();
      fake.sentCommands.clear();
      final nodes = c.read(workspaceProvider);
      final workspace = c.read(workspaceProvider.notifier);
      workspace.setNodes([
        nodes.first.copyWith(connectionStatus: ConnectionStatus.offline),
        nodes.last,
      ]);
      await settle();
      expect(sentTo(ip1), isEmpty);
      workspace.setNodes(nodes);
      await settle();

      expect(sentTo(ip1), ['VXX:SEFS1=2.0', 'VXX:SEFS2=0.0']);
      expect(pending(), isEmpty);
    });

    test('a projector that still answers gets its fade after a refused '
        'command', () async {
      fake.rawResponses['QVX:SEFS1'] = 'SEFS1=2.0';
      final c = await onSecond();
      fake.refused.add((ip1, 'OSH:0'));
      await mode(c).exit();

      expect(sentTo(ip1), [
        'OTS:00',
        'OSH:0',
        'VXX:SEFS1=2.0',
        'VXX:SEFS2=0.0',
      ]);
    });

    test('a refused shutter is logged', () async {
      final c = await onSecond();
      fake.refused.add((ip1, 'OSH:0'));
      await mode(c).exit();

      expect(offLine(c).$2, endsWith('not restored: PT-RZ34K (10.0.0.1)'));
    });

    test('a fade that did not go back is logged', () async {
      fake.rawResponses['QVX:SEFS1'] = 'SEFS1=2.0';
      final c = await onSecond();
      fake.refused.add((ip2, 'VXX:SEFS1=2.0'));
      await mode(c).exit();

      expect(offLine(c).$2, endsWith('not restored: PT-RQ25K (10.0.0.2)'));
    });

    test('one line names every projector that was not restored', () async {
      final c = await onSecond();
      fake.refused.addAll({(ip1, 'OSH:0'), (ip2, 'OTS:00')});
      await mode(c).exit();

      expect(offLine(c), (
        LogSeverity.warning,
        'Alignment mode off, not restored: PT-RZ34K (10.0.0.1), '
            'PT-RQ25K (10.0.0.2)',
      ));
    });
  });
}
