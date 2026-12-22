import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/features/workspace/domain/command_library/library_catalog.dart';
import 'package:projector_grid/features/workspace/domain/command_library/library_entry.dart';
import 'package:projector_grid/features/workspace/domain/log_event.dart';
import 'package:projector_grid/features/workspace/domain/panel_support.dart';
import 'package:projector_grid/features/workspace/domain/projector_node.dart';
import 'package:projector_grid/features/workspace/presentation/providers/event_log_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';

import '../helpers/fake_protocol_service.dart';
import '../helpers/provider_harness.dart';
import '../helpers/test_config_dir.dart';

const _bar = CommandSource.controlBar;
const _qpdOn = 'VXX:QPDI1=+00001';
const _memory1 = 'VXX:LNMI1=+00000';
const _rq = 'PT-RQ35K';
const _rz = 'PT-RZ570';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  useTempConfigDir();

  late FakeProtocolService fake;
  setUp(() => fake = FakeProtocolService());

  bool Function(String model) takes(String entry) =>
      (model) => projectorTakes(libraryEntryById(entry)!, model);

  ProjectorNode projector(
    String id,
    String model, {
    ConnectionStatus status = ConnectionStatus.connected,
    bool lensLocked = false,
  }) => node(id, status: status).copyWith(name: model, lensLocked: lensLocked);

  /// Each projector's line of the log, by id.
  Map<String, String> lines(List<LogEvent> events) => {
    for (final e in events)
      if (e.nodeId != null && e.type == LogEventType.command)
        e.nodeId!: e.message,
  };

  testWidgets('a mixed batch sends to those that take it, logs the others', (
    tester,
  ) async {
    final c = makeContainer(fake);
    final ws = c.read(workspaceProvider.notifier);
    ws.setNodes([
      projector('1', _rq),
      projector('2', _rz),
      projector('3', 'PT-ZZ9999'),
      projector('4', _rz),
    ]);

    final result = await ws.sendCommandToNodes(
      ['1', '2', '3', '4'],
      _qpdOn,
      source: _bar,
      takes: takes('quad-pixel-drive'),
    );

    // An unknown model is sent to.
    expect(fake.sentCommands, [('10.0.0.1', _qpdOn), ('10.0.0.3', _qpdOn)]);
    expect(result.ok, 2);
    expect(result.skipped.map((n) => n.id), ['2', '4']);
    expect(result.failed, isEmpty);
    expect(lines(c.read(eventLogProvider)), {
      '1': 'Sent',
      '2': 'Skipped: not supported',
      '3': 'Sent',
      '4': 'Skipped: not supported',
    });
    c.dispose();
  });

  testWidgets('the reason is not supported, then lens locked, then offline', (
    tester,
  ) async {
    final c = makeContainer(fake);
    final ws = c.read(workspaceProvider.notifier);
    const off = ConnectionStatus.offline;
    ws.setNodes([
      projector('1', _rz, status: off, lensLocked: true),
      projector('2', _rz, status: off),
      projector('3', _rq, status: off, lensLocked: true),
      projector('4', _rq, status: off),
      projector('5', _rq, lensLocked: true),
      projector('6', _rq),
    ]);

    final result = await ws.sendCommandToNodes(
      ['1', '2', '3', '4', '5', '6'],
      _memory1,
      source: _bar,
      takes: takes('lens-memory-load'),
    );

    expect(fake.sentCommands, [('10.0.0.6', _memory1)]);
    // Only those whose reason it is, not every locked one among the skipped.
    expect(result.lensLocked.map((n) => n.id), ['3', '5']);
    expect(lines(c.read(eventLogProvider)), {
      '1': 'Skipped: not supported',
      '2': 'Skipped: not supported',
      '3': 'Skipped: lens locked',
      '4': 'Skipped: offline',
      '5': 'Skipped: lens locked',
      '6': 'Sent',
    });
    c.dispose();
  });

  testWidgets('a single projector that does not take it says why', (
    tester,
  ) async {
    final c = makeContainer(fake);
    final ws = c.read(workspaceProvider.notifier);
    ws.setNodes([projector('1', _rz)]);

    await ws.sendCommandToNodes(
      ['1'],
      _qpdOn,
      source: _bar,
      takes: takes('quad-pixel-drive'),
    );

    expect(fake.sentCommands, isEmpty);
    final row = c.read(eventLogProvider).single;
    // The log's own name for the command.
    expect(row.message, 'Quad Pixel On skipped: not supported');
    expect(row.outcome, CommandOutcome.skipped);
    c.dispose();
  });

  testWidgets('an option decides for a Choice', (tester) async {
    final c = makeContainer(fake);
    final ws = c.read(workspaceProvider.notifier);
    ws.setNodes([projector('1', _rq), projector('2', _rz)]);
    final mode = libraryEntryById('picture-mode')!;
    final user = (mode.kind as ChoiceKind).optionById('user')!;

    await ws.sendCommandToNodes(
      ['1', '2'],
      user.command,
      source: _bar,
      takes: (model) => projectorTakes(mode, model, user),
    );

    expect(fake.sentCommands, [('10.0.0.1', user.command)]);
    c.dispose();
  });

  testWidgets('Picture mode User is sent to a PT-RZ770', (tester) async {
    final c = makeContainer(fake);
    final ws = c.read(workspaceProvider.notifier);
    ws.setNodes([projector('1', 'PT-RZ770'), projector('2', _rz)]);
    final mode = libraryEntryById('picture-mode')!;
    final user = (mode.kind as ChoiceKind).optionById('user')!;

    await ws.sendCommandToNodes(
      ['1', '2'],
      user.command,
      source: _bar,
      takes: (model) => projectorTakes(mode, model, user),
    );

    expect(fake.sentCommands, [('10.0.0.1', user.command)]);
    c.dispose();
  });

  testWidgets(
    'a series with a partial list is sent what nothing names it for',
    (tester) async {
      final c = makeContainer(fake);
      final ws = c.read(workspaceProvider.notifier);
      ws.setNodes([projector('1', 'PT-RZ990'), projector('2', 'PT-RZ34K')]);
      final mode = libraryEntryById('picture-mode')!;
      final graphic = (mode.kind as ChoiceKind).optionById('graphic')!;

      final result = await ws.sendCommandToNodes(
        ['1', '2'],
        graphic.command,
        source: _bar,
        takes: (model) => projectorTakes(mode, model, graphic),
      );

      expect(fake.sentCommands, [
        ('10.0.0.1', graphic.command),
        ('10.0.0.2', graphic.command),
      ]);
      expect(result.skipped, isEmpty);
      c.dispose();
    },
  );

  testWidgets('Retry after a mixed batch goes only to the failed ones', (
    tester,
  ) async {
    final c = makeContainer(fake);
    final ws = c.read(workspaceProvider.notifier);
    ws.setNodes([
      projector('1', _rq),
      projector('2', _rz),
      projector('3', _rq),
    ]);
    fake.commandSucceeds['10.0.0.3'] = false;
    final result = await ws.sendCommandToNodes(
      ['1', '2', '3'],
      _qpdOn,
      source: _bar,
      takes: takes('quad-pixel-drive'),
    );
    expect(result.failed.map((n) => n.id), ['3']);

    fake.sentCommands.clear();
    await ws.retryFailed([for (final n in result.failed) n.id], _qpdOn);

    expect(fake.sentCommands, [('10.0.0.3', _qpdOn)]);
    c.dispose();
  });

  testWidgets('without a check the same string goes to every model', (
    tester,
  ) async {
    final c = makeContainer(fake);
    final ws = c.read(workspaceProvider.notifier);
    ws.setNodes([projector('1', _rq), projector('2', _rz)]);

    // General, OSC, schedules and raw commands pass no check.
    await ws.sendCommandToNodes(['1', '2'], _qpdOn, source: _bar);
    await ws.sendCommandToAll(_qpdOn, source: _bar);

    expect(fake.sentCommands, [
      ('10.0.0.1', _qpdOn),
      ('10.0.0.2', _qpdOn),
      ('10.0.0.1', _qpdOn),
      ('10.0.0.2', _qpdOn),
    ]);
    c.dispose();
  });
}
