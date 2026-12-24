import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/features/workspace/domain/command_source.dart';
import 'package:projector_grid/features/workspace/domain/projector_node.dart';
import 'package:projector_grid/features/workspace/presentation/providers/alignment_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';

import '../helpers/fake_shutters.dart';
import '../helpers/provider_harness.dart';
import '../helpers/test_config_dir.dart';

/// Shutters changed by hand (keys, buttons, OSC, the Web page) while Alignment
/// mode is on. One row of three open projectors, the focus on the first.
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

  List<ProjectorNode> row() => [
    for (var i = 1; i <= 3; i++) node('$i', x: 40.0 + 140 * (i - 1)),
  ];

  Future<void> enter({Set<String> closed = const {}}) async {
    fake.closed.addAll(closed);
    workspace().setNodes(row());
    await mode().enter();
    await settle();
    expect(c.read(alignmentProvider).active, isTrue);
    fake.sentCommands.clear();
  }

  Future<void> byHand(String cmd, {String id = '1'}) =>
      workspace().sendCommandToNodes([id], cmd, source: CommandSource.shortcut);

  /// What every poll and every card edit does to the mode.
  Future<void> nodesChange() async {
    workspace().applyPolledInput('3', 'HDMI ${fake.sentCommands.length}');
    await settle();
  }

  setUp(() {
    fake = FakeShutters()
      ..rawResponses.addAll({
        'QTS': '00',
        'QVX:SEFS1': 'SEFS1=0.0',
        'QVX:SEFS2': 'SEFS2=0.0',
      });
    c = makeContainer(fake);
  });

  test('closed by hand, then exit: open as on entry', () async {
    await enter();
    await byHand('OSH:1');
    await settle();
    await mode().exit();
    expect(open(), [true, true, true]);
    expect(fake.shuttersSentTo(ip1), ['OSH:1', 'OSH:0']);
  });

  test('opened by hand, then exit: closed as on entry', () async {
    await enter(closed: {ip2});
    await byHand('OSH:0', id: '2');
    await settle();
    await mode().exit();
    expect(open(), [true, false, true]);
    expect(fake.shuttersSentTo(ip2), ['OSH:0', 'OSH:1']);
  });

  test('the change stays while only the cards change', () async {
    await enter();
    await byHand('OSH:1');
    await byHand('OSH:0', id: '2');
    await nodesChange();
    await nodesChange();
    expect(open(), [false, true, false]);
    expect(fake.sentCommands, hasLength(2));
  });

  test('the next step puts every shutter where its role says', () async {
    await enter();
    await byHand('OSH:1');
    await byHand('OSH:0', id: '3');
    await settle();

    mode().next();
    await settle();
    expect(open(), [false, true, false]);
    // 1 is closed already.
    expect(fake.shuttersSentTo(ip1), ['OSH:1']);

    mode().previous();
    await settle();
    expect(open(), [true, false, false]);

    await mode().exit();
    expect(open(), [true, true, true]);
  });

  test('so do Show All and another pattern', () async {
    await enter();
    await byHand('OSH:1');
    mode().toggleShowAll();
    await settle();
    expect(open(), [true, true, true]);

    await byHand('OSH:1', id: '2');
    mode().setFocusedPattern('OTS:71');
    await settle();
    expect(open(), [true, true, true]);
  });

  test('a card moved away gives up the change only where it gets another '
      'role', () async {
    mode().toggleNeighbours();
    await enter();
    expect(open(), [true, true, false]);
    await byHand('OSH:1');
    await byHand('OSH:1', id: '2');
    await byHand('OSH:0', id: '3');

    // 2 leaves the row, so 1 has no neighbour any more; 3 stays closed by role.
    drag(c, '2', const Offset(0, 800));
    await settle();
    expect(open(), [false, false, true]);
    expect(fake.sentCommands, hasLength(3));

    await mode().exit();
    expect(open(), [true, true, true]);
  });

  test('a command that got no answer leaves the shutter unknown', () async {
    await enter();
    fake.loseReplies.add(ip1);
    await byHand('OSH:1');
    await settle();
    fake.loseReplies.clear();
    await mode().exit();
    expect(fake.isOpen(ip1), isTrue);
  });

  test('the project is replaced while the command is under way', () async {
    await enter();
    final hold = fake.holdCommands[ip1] = Completer<void>();
    final sending = byHand('OSH:1');
    await settle();
    fake.holdCommands.clear();
    workspace().setNodes([node('1', ip: '10.0.9.1')]);
    await settle();
    expect(c.read(alignmentProvider).active, isFalse);
    hold.complete();
    await sending;
    await settle();
    expect(open(), [true, true, true]);
    expect(fake.sentCommands.where((s) => s.$1 == '10.0.9.1'), isEmpty);
  });

  group('while a command of the mode waits for its answer', () {
    test('a change by hand to that shutter is the last word', () async {
      await enter();
      final hold = fake.holdCommands[ip2] = Completer<void>();
      mode().next();
      await settle();
      // The pattern goes first.
      expect(fake.sentCommands, contains((ip2, 'OTS:07')));
      expect(fake.shuttersSentTo(ip2), isEmpty);
      fake.holdCommands.clear();
      await byHand('OSH:0', id: '2');
      await byHand('OSH:1', id: '2');
      hold.complete();
      await settle();
      expect(open(), [false, false, false]);

      await mode().exit();
      expect(open(), [true, true, true]);
    });

    test('its late answer does not hide the change', () async {
      await enter();
      // The mode closes 1; until the answer comes 1 is opened by hand, which
      // waits for it, and the mode has changed again.
      final hold = fake.holdCommands[ip1] = Completer<void>();
      mode().next();
      await settle();
      expect(fake.sentCommands.last, (ip2, 'OSH:0'));
      expect(fake.shuttersSentTo(ip1), ['OSH:1']);
      fake.holdCommands.clear();
      final sending = byHand('OSH:0');
      await settle();
      expect(fake.shuttersSentTo(ip1), ['OSH:1']);
      mode().toggleShowAll();
      mode().toggleShowAll();
      hold.complete();
      await sending;
      await settle();
      expect(open(), [false, true, false]);

      await mode().exit();
      expect(open(), [true, true, true]);
    });
  });

  group('a toggle', () {
    test('of an open and of a closed one, then a step, then exit', () async {
      await enter(closed: {ip3});
      expect(open(), [true, false, false]);
      await byHand('OSH');
      await byHand('OSH', id: '3');
      await nodesChange();
      expect(open(), [false, false, true]);

      mode().next();
      await settle();
      expect(open(), [false, true, false]);
      // 1 is closed already, and the mode itself sends no toggle.
      expect(fake.shuttersSentTo(ip1), ['OSH']);
      expect(fake.shuttersSentTo(ip3), ['OSH', 'OSH:1']);

      await mode().exit();
      expect(open(), [true, true, false]);
    });

    test('and back by hand, then exit: told all the same while it may still '
        'move', () async {
      await enter();
      await byHand('OSH');
      await byHand('OSH');
      await mode().exit();
      expect(fake.shuttersSentTo(ip1), ['OSH', 'OSH', 'OSH:0']);
      expect(open(), [true, true, true]);
    });

    test('whose state can not be read, then exit: told explicitly', () async {
      await enter();
      fake.unreadable.add(ip1);
      await byHand('OSH');
      await settle();
      await mode().exit();
      expect(fake.shuttersSentTo(ip1), ['OSH', 'OSH:0']);
      expect(open(), [true, true, true]);
    });

    test('whose state can not be read, then a step', () async {
      await enter();
      fake.unreadable.add(ip1);
      await byHand('OSH');
      await nodesChange();
      expect(fake.sentCommands, hasLength(1));
      mode().next();
      await settle();
      expect(fake.shuttersSentTo(ip1), ['OSH', 'OSH:1']);
      expect(open(), [false, true, false]);
    });

    test('whose reply is lost counts by the state that was read', () async {
      await enter();
      fake.loseReplies.add(ip1);
      await byHand('OSH');
      fake.loseReplies.clear();
      await mode().exit();
      expect(fake.shuttersSentTo(ip1), ['OSH', 'OSH:0']);
      expect(open(), [true, true, true]);
    });

    test('and an exit before its state is read', () async {
      await enter();
      final hold = fake.holdRaw[ip1] = Completer<void>();
      final sending = byHand('OSH');
      await settle();
      // The exit waits for the toggle to be out, else that would come last.
      final leaving = mode().exit();
      await settle();
      hold.complete();
      await Future.wait([sending, leaving]);
      expect(open(), [true, true, true]);
      expect(c.read(workspaceProvider).first.shutterStatus, ShutterStatus.open);
    });

    test('and a step before its state is read', () async {
      await enter();
      final hold = fake.holdRaw[ip1] = Completer<void>();
      final sending = byHand('OSH');
      await settle();
      mode().toggleShowAll();
      await settle();
      hold.complete();
      await sending;
      await settle();
      expect(open(), [true, true, true]);
      expect(c.read(workspaceProvider).first.shutterStatus, ShutterStatus.open);
    });

    test('and the project replaced before its state is read', () async {
      await enter();
      final hold = fake.holdRaw[ip1] = Completer<void>();
      final sending = byHand('OSH');
      await settle();
      workspace().setNodes([node('1', ip: '10.0.9.1')]);
      await settle();
      hold.complete();
      await sending;
      expect(open(), [true, true, true]);
      expect(fake.shuttersSentTo('10.0.9.1'), isEmpty);
    });
  });

  test('the commands of the mode are no change from outside', () async {
    final seen = <String>[];
    final sub = workspace().shutterCommands.listen((e) => seen.add(e.nodeId));
    addTearDown(sub.cancel);
    await enter();
    mode().next();
    await settle();
    await mode().exit();
    expect(seen, isEmpty);
    await byHand('OSH:1');
    expect(seen, ['1', '1']);
  });
}
