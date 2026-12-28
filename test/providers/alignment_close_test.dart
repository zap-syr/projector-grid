import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/features/workspace/domain/command_source.dart';
import 'package:projector_grid/features/workspace/presentation/providers/alignment_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/app_settings_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/event_log_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';

import '../helpers/fake_protocol_service.dart';
import '../helpers/provider_harness.dart';
import '../helpers/test_config_dir.dart';

/// Holds single commands.
class _Fake extends FakeProtocolService {
  final hold = <(String, String), Completer<void>>{};

  @override
  Future<bool> sendCommand(
    String ip,
    int port,
    String login,
    String password,
    String cmd,
  ) async {
    final ok = await super.sendCommand(ip, port, login, password, cmd);
    await hold[(ip, cmd)]?.future;
    return ok;
  }
}

/// Leaving Alignment mode for the closing of the app, however far the mode
/// got.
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
        'QVX:SEFS1': 'SEFS1=2.0',
        'QVX:SEFS2': 'SEFS2=1.5',
      });
  });

  ProviderContainer setUpRow({int count = 2}) {
    final c = makeContainer(fake);
    c.read(workspaceProvider.notifier).setNodes([
      for (var i = 1; i <= count; i++) node('$i', x: 140.0 * i),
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

  Iterable<String> pending(ProviderContainer c) =>
      c.read(appSettingsProvider).pendingFadeRestores.keys;

  test('with nothing to do it sends nothing', () async {
    final c = setUpRow();
    expect(mode(c).leaveForClose(), isNull);
    await settle();
    expect(fake.sentCommands, isEmpty);
    expect(fake.sentRaw, isEmpty);
  });

  test('an entry that still reads ends at once, sends nothing, and the mode '
      'can be entered later', () async {
    final c = setUpRow();
    final held = fake.holdRaw[ip1] = Completer<void>();
    final entering = mode(c).enter();
    await settle();

    expect(mode(c).leaveForClose(), isNull);
    expect(c.read(alignmentProvider).busy, isFalse);
    fake.holdRaw.remove(ip1);
    held.complete();
    await entering;
    await settle();
    expect(fake.sentCommands, isEmpty);
    expect(pending(c), isEmpty);
    expect(c.read(alignmentProvider).active, isFalse);

    await mode(c).enter();
    expect(c.read(alignmentProvider).active, isTrue);
  });

  test('a stopped entry reads no further projectors', () async {
    final c = setUpRow(count: 10);
    final held = fake.holdRaw[ip1] = Completer<void>();
    final entering = mode(c).enter();
    await settle();
    mode(c).leaveForClose();
    held.complete();
    await entering;
    await settle();

    expect(fake.sentRaw.where((r) => r.$1 == '10.0.0.9'), isEmpty);
  });

  test('an entry that writes the fades writes no further one to 0 and puts '
      'them back', () async {
    final c = setUpRow();
    final held = fake.hold[(ip1, 'VXX:SEFS1=0.0')] = Completer<void>();
    var wasActive = false;
    c.listen(alignmentProvider, (_, s) => wasActive |= s.active);
    final entering = mode(c).enter();
    await settle();

    final leave = mode(c).leaveForClose();
    expect(leave, isNotNull);
    expect(mode(c).leaveForClose(), same(leave));
    held.complete();
    await leave;
    await entering;

    expect(sentTo(ip1), ['VXX:SEFS1=0.0', 'VXX:SEFS1=2.0', 'VXX:SEFS2=1.5']);
    expect(wasActive, isFalse);
    expect(c.read(alignmentProvider).busy, isFalse);
    expect(pending(c), isEmpty);

    fake.sentCommands.clear();
    await mode(c).enter();
    expect(c.read(alignmentProvider).active, isTrue);
    expect(sentTo(ip1), contains('VXX:SEFS2=0.0'));
  });

  test('a stopped entry puts each fade back after that projector\'s own write, '
      'not after all of them', () async {
    final c = setUpRow(count: 3);
    const ip3 = '10.0.0.3';
    final first = fake.hold[(ip1, 'VXX:SEFS1=0.0')] = Completer<void>();
    final second = fake.hold[(ip2, 'VXX:SEFS1=0.0')] = Completer<void>();
    final entering = mode(c).enter();
    await settle();
    fake.sentCommands.clear();

    const back = ['VXX:SEFS1=2.0', 'VXX:SEFS2=1.5'];
    final leave = mode(c).leaveForClose()!;
    await settle();
    expect(sentTo(ip3), back, reason: 'its write had returned');
    expect(sentTo(ip1), isEmpty);

    first.complete();
    await settle();
    expect(sentTo(ip1), back);
    expect(sentTo(ip2), isEmpty);
    expect(pending(c), [ip2]);

    second.complete();
    await leave;
    await entering;

    expect([sentTo(ip1), sentTo(ip2), sentTo(ip3)], [back, back, back]);
    expect(pending(c), isEmpty);
    expect(
      [
        for (final e in c.read(eventLogProvider))
          if (e.message.startsWith('Alignment mode off')) e.message,
      ],
      ['Alignment mode off, projectors restored'],
    );
  });

  test(
    'a shutter changed by hand during a stopped entry stays as it is',
    () async {
      final c = setUpRow();
      final held = fake.hold[(ip1, 'VXX:SEFS1=0.0')] = Completer<void>();
      mode(c).enter();
      await settle();
      final workspace = c.read(workspaceProvider.notifier);
      await workspace.sendCommandToNodes(
        ['2'],
        'OSH:1',
        source: CommandSource.controlBar,
      );

      final leave = mode(c).leaveForClose();
      held.complete();
      await leave;

      expect(sentTo(ip2).where((cmd) => cmd.startsWith('O')), ['OSH:1']);
      // Cancels the shutter's timers.
      c.dispose();
    },
  );

  test('a projector that refuses keeps its fade to be put back', () async {
    final c = setUpRow();
    final held = fake.hold[(ip1, 'VXX:SEFS1=0.0')] = Completer<void>();
    mode(c).enter();
    await settle();

    final leave = mode(c).leaveForClose();
    fake.commandSucceeds[ip1] = false;
    held.complete();
    await leave;

    expect(pending(c), [ip1]);
    expect(c.read(alignmentProvider).busy, isFalse);
  });

  test('an exit under way is waited for', () async {
    final c = setUpRow();
    await mode(c).enter();
    await settle();
    final held = fake.hold[(ip2, 'OSH:0')] = Completer<void>();
    final exiting = mode(c).exit();
    await settle();

    final leave = mode(c).leaveForClose();
    expect(leave, same(exiting));
    var done = false;
    unawaited(leave!.then((_) => done = true));
    await settle();
    expect(done, isFalse);
    held.complete();
    await settle();
    expect(done, isTrue);
    expect(sentTo(ip2), contains('OSH:0'));
  });

  test('at exit a command still out to one projector holds back that '
      'projector only', () async {
    final c = setUpRow(count: 3);
    const ip3 = '10.0.0.3';
    // Closed before the mode.
    fake.rawResponsesByIp[ip3] = {'QSH': '1'};
    List<String> off() => [
      for (final e in c.read(eventLogProvider))
        if (e.message.startsWith('Alignment mode off')) e.message,
    ];
    await mode(c).enter();
    await settle();
    final held = fake.hold[(ip2, 'OSH:0')] = Completer<void>();
    mode(c).next();
    await settle();
    fake.sentCommands.clear();

    final exiting = mode(c).exit();
    // A change of the mode's settings meanwhile sends nothing.
    mode(c).setFocusedPattern('OTS:02');
    await settle();
    const fades = ['VXX:SEFS1=2.0', 'VXX:SEFS2=1.5'];
    expect(sentTo(ip1), ['OTS:00', 'OSH:0', ...fades]);
    expect(sentTo(ip3), fades);
    expect(sentTo(ip2), isEmpty, reason: 'a command to it is still out');
    expect(c.read(alignmentProvider).busy, isTrue);
    expect(off(), isEmpty);

    held.complete();
    await exiting;
    await settle();

    // Its shutter has only just moved, so it is told to open again.
    expect(sentTo(ip2), ['OTS:00', 'OSH:0', ...fades]);
    expect(sentTo(ip1), hasLength(4), reason: 'put back once');
    expect(c.read(alignmentProvider).busy, isFalse);
    expect(off(), ['Alignment mode off, projectors restored']);
    expect(pending(c), isEmpty);

    fake.sentCommands.clear();
    await mode(c).enter();
    await settle();
    expect(c.read(alignmentProvider).active, isTrue);
    // Still the selected card, so the focused one again.
    expect(sentTo(ip2), contains('OTS:02'));
    expect(sentTo(ip1), contains('OSH:1'));
  });

  test('an active mode is left as by exit', () async {
    final c = setUpRow();
    fake.rawResponsesByIp[ip2] = {'QSH': '1'};
    await mode(c).enter();
    await settle();
    fake.sentCommands.clear();

    await mode(c).leaveForClose();

    expect(sentTo(ip1), ['OTS:00', 'VXX:SEFS1=2.0', 'VXX:SEFS2=1.5']);
    // Closed before the mode: stays closed.
    expect(sentTo(ip2), ['VXX:SEFS1=2.0', 'VXX:SEFS2=1.5']);
    expect(c.read(alignmentProvider).active, isFalse);
  });
}
