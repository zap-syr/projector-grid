import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/core/services/panasonic_protocol_service.dart';
import 'package:projector_grid/features/workspace/domain/arrange_rules.dart';
import 'package:projector_grid/features/workspace/domain/card_arrange.dart';
import 'package:projector_grid/features/workspace/domain/card_layout.dart';
import 'package:projector_grid/features/workspace/domain/projector_node.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';

import '../helpers/fake_protocol_service.dart';
import '../helpers/provider_harness.dart';
import '../helpers/test_config_dir.dart';

// The unit of a polled temperature (the degree sign, kept out of the source).
final _degreeC = '${String.fromCharCode(0xb0)}C';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  useTempConfigDir();

  late FakeProtocolService fake;
  setUp(() => fake = FakeProtocolService());

  Offset at(ProviderContainer c, String id) {
    final n = c.read(workspaceProvider).firstWhere((n) => n.id == id);
    return Offset(n.x, n.y);
  }

  ProviderContainer loaded(List<ProjectorNode> nodes) {
    final c = makeContainer(fake);
    c.read(workspaceProvider.notifier).setNodes(nodes);
    return c;
  }

  test('an arrange command is one undo step and undo restores every card', () {
    final c = loaded([
      node('1', x: 100, y: 40),
      node('2', x: 160, y: 200),
      node('3', x: 60, y: 360),
    ]);
    final ws = c.read(workspaceProvider.notifier);

    expect(ws.arrangeCards({'1', '2', '3'}, ArrangeCommand.alignLeft), isTrue);

    expect(at(c, '1'), const Offset(60, 40));
    expect(at(c, '2'), const Offset(60, 200));
    expect(at(c, '3'), const Offset(60, 360));

    ws.undo();
    expect(at(c, '1'), const Offset(100, 40));
    expect(at(c, '2'), const Offset(160, 200));
    expect(at(c, '3'), const Offset(60, 360));
    expect(ws.canUndo, isFalse, reason: 'one step only');

    ws.redo();
    expect(at(c, '2'), const Offset(60, 200));
  });

  test('a spread is part of the same undo step', () {
    final c = loaded([
      node('1', x: 60, y: 40),
      node('2', x: 70, y: 180),
      node('3', x: 50, y: 320),
    ]);
    final ws = c.read(workspaceProvider.notifier);

    ws.arrangeCards({'1', '2', '3'}, ArrangeCommand.alignTop);
    expect(at(c, '3'), const Offset(380, 40));

    ws.undo();
    expect(at(c, '3'), const Offset(50, 320));
    expect(ws.canUndo, isFalse);
  });

  test('an arrange command that changes nothing leaves no undo step', () {
    final c = loaded([node('1', x: 40, y: 40), node('2', x: 40, y: 200)]);
    final ws = c.read(workspaceProvider.notifier);

    expect(ws.arrangeCards({'1', '2'}, ArrangeCommand.alignLeft), isFalse);

    expect(ws.canUndo, isFalse);
    expect(at(c, '2'), const Offset(40, 200));
  });

  test('a command that changes nothing keeps the redo stack', () {
    final c = loaded([
      node('1', x: 100, y: 40),
      node('2', x: 40, y: 200),
      node('3', x: 40, y: 600),
    ]);
    final ws = c.read(workspaceProvider.notifier);
    ws.arrangeCards({'1', '2'}, ArrangeCommand.alignLeft);
    ws.undo();
    expect(ws.canRedo, isTrue);

    // Cards 2 and 3 already share a left edge.
    expect(ws.arrangeCards({'2', '3'}, ArrangeCommand.alignLeft), isFalse);

    expect(ws.canRedo, isTrue);
  });

  test('too few selected cards change nothing', () {
    final c = loaded([node('1', x: 100), node('2', x: 400), node('3', x: 900)]);
    final ws = c.read(workspaceProvider.notifier);

    expect(ws.arrangeCards({'1'}, ArrangeCommand.alignTop), isFalse);
    expect(
      ws.arrangeCards({'1', '2'}, ArrangeCommand.distributeHorizontally),
      isFalse,
    );
    expect(ws.canUndo, isFalse);
  });

  test('an arrange result over an unselected card settles as one block 20 px '
      'clear', () {
    final c = loaded([
      node('1', x: 100, y: 40),
      node('2', x: 500, y: 300),
      // Unselected, sitting where Align Left would put card 2 (x 100).
      node('9', x: 100, y: 300),
    ]);
    final ws = c.read(workspaceProvider.notifier);

    expect(ws.arrangeCards({'1', '2'}, ArrangeCommand.alignLeft), isTrue);

    final placed = [
      cardRect(at(c, '1').dx, at(c, '1').dy),
      cardRect(at(c, '2').dx, at(c, '2').dy),
    ];
    final wall = cardRect(100, 300).inflate(kCardClearGap);
    expect(blockHitsOtherCard(placed, [wall]), isFalse);
    expect(at(c, '2').dx, at(c, '1').dx, reason: 'still aligned');
    expect(at(c, '2').dy - at(c, '1').dy, 260, reason: 'layout kept');
  });

  test('unselected cards never move', () {
    final c = loaded([
      node('1', x: 100, y: 40),
      node('2', x: 160, y: 300),
      node('3', x: 100, y: 300),
      node('4', x: 900, y: 40),
    ]);
    final ws = c.read(workspaceProvider.notifier);

    ws.arrangeCards({'1', '2'}, ArrangeCommand.alignRight);

    expect(at(c, '3'), const Offset(100, 300));
    expect(at(c, '4'), const Offset(900, 40));
  });

  test('a full canvas changes nothing and leaves no undo step', () {
    final c = makeContainer(fake);
    final ws = c.read(workspaceProvider.notifier);
    ws.setNodes([
      node('1', x: 40, y: 40),
      node('2', x: 300, y: 40),
      // A grid of unselected cards that leaves no spot 20 px clear.
      for (var r = 0; r < 14; r++)
        for (var col = 0; col < 14; col++)
          node('w$r-$col', ip: '10.1.$r.$col', x: col * 215.0, y: r * 215.0),
    ]);
    // The wall cards overlap the block wherever it goes only if every
    // clear spot is taken: 215 px pitch leaves 75 px between cards, too
    // narrow for a 140 px card with 20 px clearances.
    final before = at(c, '1');

    final moved = ws.arrangeCards({'1', '2'}, ArrangeCommand.alignTop);

    expect(moved, isFalse);
    expect(at(c, '1'), before);
    expect(ws.canUndo, isFalse);
  });

  test('arrange in grid writes every position in one step', () {
    final c = loaded([
      node('1', x: 40, y: 40),
      node('2', x: 400, y: 200),
      node('3', x: 100, y: 500),
      node('4', x: 700, y: 60),
    ]);
    final ws = c.read(workspaceProvider.notifier);

    ws.arrangeCards(
      {'1', '2', '3', '4'},
      ArrangeCommand.arrangeInGrid,
      grid: const ArrangeGridOptions(
        columns: 2,
        horizontalGap: 20,
        verticalGap: 40,
        order: GridOrder.ipAddress,
      ),
    );

    expect(at(c, '1'), const Offset(40, 40));
    expect(at(c, '2'), const Offset(200, 40));
    expect(at(c, '3'), const Offset(40, 180));
    expect(at(c, '4'), const Offset(200, 180));
    ws.undo();
    expect(ws.canUndo, isFalse);
    expect(at(c, '4'), const Offset(700, 60));
  });

  test('undo of an arrange keeps live telemetry', () async {
    final c = makeContainer(fake);
    final ws = c.read(workspaceProvider.notifier);
    fake.pollResults['10.0.0.1'] = (ProbeResult.online, telemetry());
    ws.setNodes([node('1', x: 100, y: 40), node('2', x: 160, y: 200)]);
    await ws.refreshAll();
    ws.arrangeCards({'1', '2'}, ArrangeCommand.alignLeft);

    // A poll lands after the command.
    fake.pollResults['10.0.0.1'] = (
      ProbeResult.online,
      telemetry(power: 'POWI1=+00001', shutter: '1', intakeTemp: '0045/0113'),
    );
    await ws.refreshAll();

    ws.undo();
    final n = c.read(workspaceProvider).first;
    expect(Offset(n.x, n.y), const Offset(100, 40), reason: 'layout back');
    expect(n.connectionStatus, ConnectionStatus.connected);
    expect(n.powerStatus, PowerStatus.standby);
    expect(n.intakeTemp, '45$_degreeC');
  });
}
