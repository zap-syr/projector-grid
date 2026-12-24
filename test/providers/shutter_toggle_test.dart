import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/core/services/panasonic_protocol_service.dart';
import 'package:projector_grid/features/workspace/domain/command_source.dart';
import 'package:projector_grid/features/workspace/domain/dispatch_result.dart';
import 'package:projector_grid/features/workspace/domain/event_log_rows.dart';
import 'package:projector_grid/features/workspace/domain/projector_node.dart';
import 'package:projector_grid/features/workspace/presentation/providers/event_log_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';

import '../helpers/fake_protocol_service.dart';
import '../helpers/fake_shutters.dart';
import '../helpers/provider_harness.dart';
import '../helpers/test_config_dir.dart';

/// The shutter toggle (`OSH`): what is sent, and that the state shown after it
/// is the one read from the projector.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  useTempConfigDir();

  const ip1 = '10.0.0.1';
  const ip2 = '10.0.0.2';

  late FakeShutters fake;
  late ProviderContainer c;

  WorkspaceNotifier workspace() => c.read(workspaceProvider.notifier);
  ShutterStatus shown(String id) =>
      c.read(workspaceProvider).firstWhere((n) => n.id == id).shutterStatus;
  BatchLogRow batchRow() =>
      buildLogRows(c.read(eventLogProvider)).whereType<BatchLogRow>().first;

  Future<DispatchResult> send(String cmd, [List<String> ids = const ['1']]) =>
      workspace().sendCommandToNodes(ids, cmd, source: CommandSource.shortcut);

  /// Projector 1 open, projector 2 closed, both shown as they are.
  setUp(() {
    fake = FakeShutters()..closed.add(ip2);
    c = makeContainer(fake);
    workspace().setNodes([
      node('1').copyWith(shutterStatus: ShutterStatus.open),
      node('2', x: 200),
    ]);
  });

  test('a mixed selection: each flips its own shutter, one command '
      'each', () async {
    final result = await send('OSH', ['1', '2']);
    expect(result.allOk, isTrue);
    expect(fake.sentCommands, [(ip1, 'OSH'), (ip2, 'OSH')]);
    expect((fake.isOpen(ip1), fake.isOpen(ip2)), (false, true));
    expect(
      (shown('1'), shown('2')),
      (ShutterStatus.closed, ShutterStatus.open),
    );
    expect((fake.readsOf(ip1), fake.readsOf(ip2)), (1, 1));
  });

  test('the state comes from the projector, not from the one shown', () async {
    // Closed at the projector since the last poll.
    fake.closed.add(ip1);
    await send('OSH');
    expect(fake.isOpen(ip1), isTrue);
    expect(shown('1'), ShutterStatus.open);
  });

  test('the listeners hear of the state that was read', () async {
    var told = 0;
    workspace().onStateChanged = () => told++;
    await send('OSH');
    expect(told, 1);
  });

  test('the reply is lost after the shutter moved: the state is right, one '
      'command, no retry', () async {
    fake.loseReplies.addAll({ip1, ip2});
    final result = await send('OSH', ['1', '2']);
    expect(result.failed, hasLength(2));
    expect(fake.sentCommands, hasLength(2));
    expect(
      (shown('1'), shown('2')),
      (ShutterStatus.closed, ShutterStatus.open),
    );
    expect((batchRow().failed, batchRow().canRetry), (2, false));

    await send('OSH:1', ['1', '2']);
    expect((batchRow().failed, batchRow().canRetry), (2, true));
  });

  test('a read that fails leaves the state, the next poll has it', () async {
    fake.unreadable.add(ip1);
    await send('OSH');
    expect(fake.isOpen(ip1), isFalse);
    expect(shown('1'), ShutterStatus.open);
    expect(workspace().isNodeBusy('1'), isFalse);

    fake.pollResults[ip1] = (ProbeResult.online, telemetry(shutter: '1'));
    await workspace().refreshNode('1');
    expect(shown('1'), ShutterStatus.closed);
  });

  test('the projector is busy until its state is read', () async {
    final hold = fake.holdRaw[ip1] = Completer<void>();
    final sending = send('OSH');
    await pumpEventQueue();
    expect(fake.readsOf(ip1), 1);
    expect(workspace().isNodeBusy('1'), isTrue);
    hold.complete();
    await sending;
    expect(workspace().isNodeBusy('1'), isFalse);
  });

  test('two quick toggles: the first answer, come last, is dropped', () async {
    final hold = fake.holdRaw[ip1] = Completer<void>();
    final first = send('OSH');
    await pumpEventQueue();
    fake.holdRaw.clear();
    await send('OSH');
    expect(shown('1'), ShutterStatus.open);
    hold.complete();
    await first;
    expect(fake.isOpen(ip1), isTrue);
    expect(shown('1'), ShutterStatus.open);
  });

  test('a read answered after a later Close does not show it open', () async {
    fake.closed.add(ip1);
    final hold = fake.holdRaw[ip1] = Completer<void>();
    final first = send('OSH');
    await pumpEventQueue();
    await send('OSH:1');
    hold.complete();
    await first;
    expect(shown('1'), ShutterStatus.closed);
  });

  test('a poll from before the toggle does not bring the old state '
      'back', () async {
    fake.pollResults[ip1] = (ProbeResult.online, telemetry(shutter: '0'));
    final hold = fake.holdPolls[ip1] = Completer<void>();
    final poll = workspace().refreshNode('1');
    await pumpEventQueue();
    await send('OSH');
    expect(shown('1'), ShutterStatus.closed);
    hold.complete();
    await poll;
    expect(shown('1'), ShutterStatus.closed);
  });

  test('the project is replaced during the read', () async {
    final hold = fake.holdRaw[ip1] = Completer<void>();
    final sending = send('OSH');
    await pumpEventQueue();
    final copy = node(
      '1',
      ip: '10.0.9.1',
    ).copyWith(shutterStatus: ShutterStatus.open);
    workspace().setNodes([copy]);
    hold.complete();
    await sending;
    expect(c.read(workspaceProvider).single, copy);
  });

  test('the project is replaced during the toggle: nothing is read', () async {
    final hold = fake.holdCommands[ip1] = Completer<void>();
    final sending = send('OSH');
    await pumpEventQueue();
    workspace().setNodes([node('1', ip: '10.0.9.1')]);
    hold.complete();
    await sending;
    expect(fake.sentRaw, isEmpty);
  });

  test('the app closes during the read', () async {
    final hold = fake.holdRaw[ip1] = Completer<void>();
    final sending = send('OSH');
    await pumpEventQueue();
    c.dispose();
    hold.complete();
    await sending;
  });

  test('Open and Close are shown at once and read nothing', () async {
    await send('OSH:1');
    expect(shown('1'), ShutterStatus.closed);
    await send('OSH:0');
    expect(shown('1'), ShutterStatus.open);
    expect(fake.sentRaw, isEmpty);
  });

  test('from any source, as the text of a custom command is sent', () async {
    await workspace().sendCommandToAll('OSH', source: CommandSource.osc);
    expect(
      (shown('1'), shown('2')),
      (ShutterStatus.closed, ShutterStatus.open),
    );
  });
}
