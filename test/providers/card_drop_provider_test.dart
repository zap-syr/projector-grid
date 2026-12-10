import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/core/services/panasonic_protocol_service.dart';
import 'package:projector_grid/features/workspace/domain/projector_node.dart';
import 'package:projector_grid/features/workspace/presentation/providers/project_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/selection_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';

import '../helpers/fake_protocol_service.dart';
import '../helpers/provider_harness.dart';
import '../helpers/test_config_dir.dart';

// The unit of a polled temperature (the degree sign, kept out of the source).
final _degreeC = '${String.fromCharCode(0xb0)}C';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final configDir = useTempConfigDir();

  late FakeProtocolService fake;
  setUp(() => fake = FakeProtocolService());

  Offset at(ProviderContainer c, String id) {
    final n = c.read(workspaceProvider).firstWhere((n) => n.id == id);
    return Offset(n.x, n.y);
  }

  test('a drop onto another card settles it and leaves one undo step', () {
    final c = makeContainer(fake);
    final ws = c.read(workspaceProvider.notifier);
    ws.setNodes([node('1', x: 40, y: 40), node('2', x: 400, y: 40)]);

    drag(c, '1', const Offset(360, 0)); // lands exactly on card 2

    // Up does not exist at the top edge: 20 px below card 2 is the nearest.
    expect(at(c, '1'), const Offset(400, 160));
    expect(at(c, '2'), const Offset(400, 40), reason: 'others never move');
    expect(ws.canUndo, isTrue);

    ws.undo();
    expect(at(c, '1'), const Offset(40, 40));
    expect(ws.canUndo, isFalse, reason: 'one step only');

    ws.redo();
    expect(at(c, '1'), const Offset(400, 160));
  });

  test('a drop back on its start leaves no undo step', () {
    final c = makeContainer(fake);
    final ws = c.read(workspaceProvider.notifier);
    ws.setNodes([node('1', x: 40, y: 40)]);

    drag(c, '1', const Offset(3, 2)); // snaps back to 40, 40

    expect(at(c, '1'), const Offset(40, 40));
    expect(ws.canUndo, isFalse);
  });

  test('a drop that moves nothing keeps the redo stack', () {
    final c = makeContainer(fake);
    final ws = c.read(workspaceProvider.notifier);
    ws.setNodes([node('1', x: 40, y: 40)]);
    drag(c, '1', const Offset(100, 0));
    ws.undo();
    expect(ws.canRedo, isTrue);

    drag(c, '1', const Offset(2, 2));

    expect(ws.canRedo, isTrue);
  });

  test('a group drop moves only the selected cards', () {
    final c = makeContainer(fake);
    final ws = c.read(workspaceProvider.notifier);
    ws.setNodes([
      node('1', x: 40, y: 40),
      node('2', x: 200, y: 40),
      node('3', x: 40, y: 300),
      node('4', x: 400, y: 40),
    ]);
    c.read(selectionProvider.notifier).set({'1', '2'});

    drag(c, '1', const Offset(360, 0)); // card 1 onto card 4, card 2 beside it

    // The block keeps its layout and sits 20 px below card 4.
    expect(at(c, '1'), const Offset(400, 160));
    expect(at(c, '2'), const Offset(560, 160));
    expect(at(c, '3'), const Offset(40, 300));
    expect(at(c, '4'), const Offset(400, 40));
    expect(ws.canUndo, isTrue);
    ws.undo();
    expect(at(c, '1'), const Offset(40, 40));
    expect(at(c, '2'), const Offset(200, 40));
  });

  test('a group drop at the edge keeps the layout of the block', () {
    final c = makeContainer(fake);
    c.read(workspaceProvider.notifier).setNodes([
      node('1', x: 100, y: 100),
      node('2', x: 300, y: 100),
    ]);
    c.read(selectionProvider.notifier).set({'1', '2'});

    drag(c, '1', const Offset(-200, 0));

    expect(at(c, '1'), const Offset(0, 100));
    expect(at(c, '2'), const Offset(200, 100));
  });

  test('a drop 10 px from another card stays where it is', () {
    final c = makeContainer(fake);
    final ws = c.read(workspaceProvider.notifier);
    // Card 2 is off the grid (an old project): 10 px between the edges.
    ws.setNodes([node('1', x: 40, y: 40), node('2', x: 410, y: 40)]);

    drag(c, '1', const Offset(220, 0));

    expect(at(c, '1'), const Offset(260, 40));
    expect(at(c, '2'), const Offset(410, 40));
  });

  test('opening a project with overlapping cards changes nothing', () async {
    final c = makeContainer(fake);
    c.listen(projectStateProvider, (_, _) {});
    final file = File('${configDir().path}${Platform.pathSeparator}o.pgrid')
      ..writeAsStringSync(
        jsonEncode({
          'version': 2,
          'groups': <Object>[],
          'nodes': [
            for (final (i, p) in [
              (40.0, 40.0),
              (100.0, 60.0),
              (103.0, 47.0),
            ].indexed)
              {
                'id': 'n$i',
                'name': 'P$i',
                'ipAddress': '10.0.0.${i + 1}',
                'port': 1024,
                'login': '',
                'password': '',
                'x': p.$1,
                'y': p.$2,
              },
          ],
          'scheduledTasks': <Object>[],
        }),
      );

    await c.read(projectStateProvider.notifier).openProject(file.path);

    expect(c.read(workspaceProvider).map((n) => (n.x, n.y)), [
      (40.0, 40.0),
      (100.0, 60.0),
      (103.0, 47.0),
    ]);
    expect(c.read(workspaceProvider.notifier).canUndo, isFalse);
  });

  test('undo of a drop keeps live telemetry', () async {
    final c = makeContainer(fake);
    final ws = c.read(workspaceProvider.notifier);
    fake.pollResults['10.0.0.1'] = (ProbeResult.online, telemetry());
    ws.setNodes([node('1', x: 40, y: 40), node('2', x: 400, y: 40)]);
    await ws.refreshAll();
    drag(c, '1', const Offset(360, 0));

    fake.pollResults['10.0.0.1'] = (
      ProbeResult.online,
      telemetry(power: 'POWI1=+00001', shutter: '1', intakeTemp: '0045/0113'),
    );
    await ws.refreshAll();

    ws.undo();
    final n = c.read(workspaceProvider).first;
    expect(
      Offset(n.x, n.y),
      const Offset(40, 40),
      reason: 'layout rolled back',
    );
    expect(n.connectionStatus, ConnectionStatus.connected);
    expect(n.powerStatus, PowerStatus.standby);
    expect(n.intakeTemp, '45$_degreeC');
    expect(n.runtime, '2,185H');

    ws.redo();
    final r = c.read(workspaceProvider).first;
    expect(Offset(r.x, r.y), const Offset(400, 160));
    expect(r.intakeTemp, '45$_degreeC');
  });
}
