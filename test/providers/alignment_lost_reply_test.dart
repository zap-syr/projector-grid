import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/core/services/panasonic_protocol_service.dart';
import 'package:projector_grid/features/workspace/domain/command_source.dart';
import 'package:projector_grid/features/workspace/domain/projector_node.dart';
import 'package:projector_grid/features/workspace/presentation/providers/alignment_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/event_log_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';

import '../helpers/fake_protocol_service.dart';
import '../helpers/fake_shutters.dart';
import '../helpers/provider_harness.dart';
import '../helpers/test_config_dir.dart';

/// Commands of Alignment mode that did not get through: the projector may have
/// taken one and only its answer got lost. One row of three open projectors,
/// the focus on the first, so entry closes the other two.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  useTempConfigDir();

  const ip1 = '10.0.0.1';
  const ip2 = '10.0.0.2';
  const ip3 = '10.0.0.3';

  late FakeShutters fake;
  late ProviderContainer c;

  AlignmentNotifier mode() => c.read(alignmentProvider.notifier);
  WorkspaceNotifier workspace() => c.read(workspaceProvider.notifier);
  Future<void> settle() => pumpEventQueue();

  List<bool> open() => [
    for (final ip in [ip1, ip2, ip3]) fake.isOpen(ip),
  ];

  List<String> sentTo(String ip) => [
    for (final (i, cmd) in fake.sentCommands)
      if (i == ip) cmd,
  ];

  /// The line the exit ends with.
  String offLine() => c
      .read(eventLogProvider)
      .map((e) => e.message)
      .singleWhere((m) => m.startsWith('Alignment mode off'));

  const restored = 'Alignment mode off, projectors restored';

  Future<void> enter() async {
    workspace().setNodes([
      for (var i = 1; i <= 3; i++) node('$i', x: 40.0 + 140 * (i - 1)),
    ]);
    await mode().enter();
    await settle();
    expect(c.read(alignmentProvider).active, isTrue);
  }

  Future<void> step({bool back = false}) async {
    back ? mode().previous() : mode().next();
    await settle();
  }

  var changes = 0;

  /// What every poll and every card edit does to the mode, [times] over.
  Future<void> nodesChange([int times = 1]) async {
    for (var i = 0; i < times; i++) {
      workspace().applyPolledInput('1', 'HDMI ${changes++}');
      await settle();
    }
  }

  /// One round of polls, in which the projectors in [gone] do not answer.
  Future<void> poll({Set<String> gone = const {}}) async {
    for (final ip in [ip1, ip2, ip3]) {
      fake.pollResults[ip] = (ProbeResult.online, telemetry());
      if (gone.contains(ip)) fake.pollResults.remove(ip);
    }
    await workspace().refreshAll();
    await settle();
  }

  ConnectionStatus statusOf(String id) =>
      c.read(workspaceProvider).firstWhere((n) => n.id == id).connectionStatus;

  setUp(() {
    fake = FakeShutters()
      ..rawResponses.addAll({
        'QTS': '00',
        'QVX:SEFS1': 'SEFS1=0.0',
        'QVX:SEFS2': 'SEFS2=0.0',
      });
    c = makeContainer(fake);
  });

  for (final close in [false, true]) {
    final by = close ? 'the close of the app' : 'exit';
    Future<void> leave() => close ? mode().leaveForClose()! : mode().exit();

    test('the close on entry got no answer: $by opens the shutter', () async {
      fake.loseReplies.add(ip3);
      await enter();
      fake.loseReplies.clear();
      expect(open(), [true, false, false]);

      await leave();

      expect(open(), [true, true, true]);
      expect(sentTo(ip3), ['OSH:1', 'OSH:0']);
      expect(offLine(), restored);
    });

    test('the close at the last step got no answer: $by opens the '
        'shutter', () async {
      await enter();
      fake.loseReplies.add(ip1);
      await step();
      fake.loseReplies.clear();
      expect(fake.isOpen(ip1), isFalse);

      await leave();

      expect(open(), [true, true, true]);
      expect(offLine(), restored);
    });

    test('a pattern got no answer: $by sends the one from before', () async {
      await enter();
      fake.commandSucceeds[ip2] = false;
      await step();
      fake.commandSucceeds.clear();
      fake.sentCommands.clear();

      await leave();

      expect(sentTo(ip2), ['OTS:00', 'OSH:0']);
      expect(offLine(), restored);
    });
  }

  test('stepped back onto the projector whose close got no answer: it is '
      'told to open', () async {
    await enter();
    fake.loseReplies.add(ip1);
    await step();
    fake.loseReplies.clear();
    fake.sentCommands.clear();

    await step(back: true);

    expect(sentTo(ip1), ['OSH:0']);
    expect(fake.isOpen(ip1), isTrue);
  });

  test('gone at the exit: the others come back at once, one command and one '
      'query for it, and it is named as not restored', () async {
    await enter();
    // Its pattern and its shutter both have to go back.
    fake.commandSucceeds[ip2] = false;
    await step();
    fake
      ..ignores.add(ip2)
      ..unreadable.add(ip2)
      ..sentCommands.clear()
      ..sentQuick.clear();
    final held = fake.holdCommands[ip2] = Completer<void>();

    final leaving = mode().exit();
    await settle();
    expect(fake.isOpen(ip1), isTrue);
    expect(fake.isOpen(ip3), isTrue);
    held.complete();
    await leaving;

    expect(sentTo(ip2), ['OTS:00']);
    expect(fake.sentQuick, [(ip2, 'QSH')]);
    expect(offLine(), 'Alignment mode off, not restored: Proj 2 (10.0.0.2)');
  });

  group('while the mode stays on', () {
    /// The shutter of [ip] does not move and its commands get no success.
    void refuseShutter(String ip) {
      fake.ignores.add(ip);
      fake.loseReplies.add(ip);
    }

    void takeShutterAgain() {
      fake.ignores.clear();
      fake.loseReplies.clear();
    }

    test('a lost answer: the next change of the cards sends the command again, '
        'and no more once it got through', () async {
      fake.loseReplies.add(ip3);
      await enter();
      fake.loseReplies.clear();
      fake.sentCommands.clear();

      await nodesChange();
      expect(sentTo(ip3), ['OSH:1']);

      await nodesChange(3);
      expect(sentTo(ip3), ['OSH:1']);
    });

    test('stepped back after an open that failed: the close that failed too is '
        'sent again at the next change of the cards', () async {
      await enter();
      refuseShutter(ip2);
      await step();
      fake.sentCommands.clear();
      await step(back: true);
      expect(sentTo(ip2), contains('OSH:1'));
      takeShutterAgain();
      fake.sentCommands.clear();

      await nodesChange();
      expect(sentTo(ip2), ['OSH:1']);

      await nodesChange(3);
      expect(sentTo(ip2), ['OSH:1']);
    });

    test('projectors that keep refusing get one command per change of the '
        'cards, and none without one', () async {
      refuseShutter(ip2);
      refuseShutter(ip3);
      await enter();
      fake.sentCommands.clear();
      await pumpEventQueue(times: 200);
      expect(fake.sentCommands, isEmpty);

      for (var i = 1; i <= 5; i++) {
        await nodesChange();
        await pumpEventQueue(times: 200);
        expect(sentTo(ip2), List.filled(i, 'OSH:1'));
        expect(sentTo(ip3), List.filled(i, 'OSH:1'));
      }
    });

    test('a projector that answers again gets what it missed', () async {
      fake.commandSucceeds[ip3] = false;
      await enter();
      await poll(gone: {ip3});
      expect(statusOf('3'), ConnectionStatus.offline);

      fake.commandSucceeds.clear();
      fake.sentCommands.clear();
      fake.reachable[ip3] = true;
      await poll();
      expect(statusOf('3'), ConnectionStatus.connected);
      await nodesChange(3);

      expect(sentTo(ip3), ['OSH:1']);
    });
  });

  group('by hand after the lost answer', () {
    Future<void> byHand(String cmd) async {
      await workspace().sendCommandToNodes(
        ['3'],
        cmd,
        source: CommandSource.shortcut,
      );
      await settle();
    }

    Future<void> lostClose() async {
      fake.loseReplies.add(ip3);
      await enter();
      fake.loseReplies.clear();
    }

    test('opened: it stays open, and open after exit', () async {
      await lostClose();
      await byHand('OSH:0');
      fake.sentCommands.clear();
      await nodesChange(3);
      // The mode does not close it again.
      expect(sentTo(ip3), isEmpty);

      await mode().exit();

      expect(open(), [true, true, true]);
      expect(offLine(), restored);
    });

    test('closed: exit opens it all the same', () async {
      await lostClose();
      await byHand('OSH:1');
      await nodesChange(3);

      await mode().exit();

      expect(open(), [true, true, true]);
      expect(offLine(), restored);
    });
  });
}
