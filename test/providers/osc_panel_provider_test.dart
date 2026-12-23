import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/core/services/app_config_dir.dart';
import 'package:projector_grid/core/services/osc_service.dart';
import 'package:projector_grid/core/services/panasonic_protocol_service.dart';
import 'package:projector_grid/features/workspace/domain/command_library/library_catalog.dart';
import 'package:projector_grid/features/workspace/domain/command_panel.dart';
import 'package:projector_grid/features/workspace/domain/command_panel_edit.dart';
import 'package:projector_grid/features/workspace/domain/event_log_rows.dart';
import 'package:projector_grid/features/workspace/domain/log_event.dart';
import 'package:projector_grid/features/workspace/domain/osc_status.dart';
import 'package:projector_grid/features/workspace/domain/projector_group.dart';
import 'package:projector_grid/features/workspace/presentation/providers/app_settings_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/command_panel_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/event_log_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/osc_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';

import '../helpers/fake_protocol_service.dart';
import '../helpers/osc_panel.dart';
import '../helpers/poll.dart';
import '../helpers/provider_harness.dart';
import '../helpers/test_config_dir.dart';

// `panel/` addresses from a real loopback datagram to the protocol service.
void main() {
  useTempConfigDir();

  late ProviderContainer c;
  late FakeProtocolService fake;
  late RawDatagramSocket sender;
  late int port;

  /// Projector 1 is a model that has Quad Pixel Drive, 2 one that does not, 3
  /// one the series table does not know, which takes everything. 3 is in the
  /// group `stage`.
  const models = {'1': 'PT-RQ35K', '2': 'PT-RZ570', '3': 'PT-ZZ9999'};

  setUp(() async {
    fake = FakeProtocolService();
    for (final MapEntry(key: id, value: model) in models.entries) {
      fake.pollResults['10.0.0.$id'] = (
        ProbeResult.online,
        telemetry(modelName: model),
      );
    }
    c = makeContainer(fake);
    c.read(workspaceProvider.notifier)
      ..addGroup(
        const ProjectorGroup(
          id: 'g1',
          name: 'Stage',
          color: 0,
          oscAddress: '/group/stage',
        ),
      )
      ..setNodes([
        for (final MapEntry(key: id, value: model) in models.entries)
          node(id, groupId: id == '3' ? 'g1' : null).copyWith(name: model),
      ]);
    c.read(commandPanelProvider.notifier).edit((_) => oscPanel());
    c.read(appSettingsProvider.notifier)
      ..setOscNetworkDevice('127.0.0.1')
      ..setOscReceivePort(0);
    await c.read(oscProvider.notifier).start();
    port = (c.read(oscProvider) as OscListening).port;
    sender = await RawDatagramSocket.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(sender.close);
    addTearDown(() => c.read(oscProvider.notifier).stop());
  });

  /// `send` returns 0, and nothing leaves, when the socket cannot take the
  /// datagram yet (on Windows most back-to-back sends), so it is retried.
  Future<void> send(String address, [List<Object> args = const []]) {
    final bytes = encodeOscMessage(address, args);
    return pollUntil(
      () => sender.send(bytes, InternetAddress.loopbackIPv4, port) != 0,
      reason: 'the datagram to $address to leave',
    );
  }

  Set<(String, String)> sent() => {...fake.sentCommands};

  Future<void> sentCount(int count) => pollUntil(
    () => fake.sentCommands.length >= count,
    reason: '$count commands at the fake service',
  );

  List<LogEvent> oscRows() => [
    for (final e in c.read(eventLogProvider).reversed)
      if (e.type == LogEventType.osc) e,
  ];

  /// Each projector's line of the newest batch, by id.
  Map<String, String> lines() => {
    for (final e in c.read(eventLogProvider).reversed)
      if (e.type == LogEventType.command && e.nodeId != null)
        e.nodeId!: e.message,
  };

  test('each kind reaches the fake with its exact string', () async {
    for (final (address, args, command) in <(String, List<Object>, String)>[
      ('status-screen', [], 'STS'),
      ('qpd', ['on'], 'VXX:QPDI1=+00001'),
      ('qpd/off', [], 'VXX:QPDI1=+00000'),
      ('lens-memory-load/memory-7', [], 'VXX:LNMI1=+00006'),
      ('contrast', [40], 'VCN:040'),
      ('hdr-hlg-system-gamma', [1.2], 'VXX:HLGS1=1.20'),
      ('periphery-focus/up', [], 'LPF'),
      ('volume-up-down', ['-'], 'AUD'),
    ]) {
      fake.sentCommands.clear();
      await send('/pgrid/group/stage/panel/$address', args);
      await sentCount(1);
      expect(fake.sentCommands, [('10.0.0.3', command)], reason: address);
    }
  });

  test('a projector that does not take the item is skipped, as on a '
      'click', () async {
    await send('/pgrid/all/panel/qpd', [1]);
    await sentCount(2);
    await pollUntil(() => lines().length == 3, reason: 'all three lines');
    expect(sent(), {
      ('10.0.0.1', 'VXX:QPDI1=+00001'),
      ('10.0.0.3', 'VXX:QPDI1=+00001'),
    });
    expect(lines(), {'1': 'Sent', '2': 'Skipped: not supported', '3': 'Sent'});
  });

  test('Lens lock holds back a lens command from the panel', () async {
    c
        .read(workspaceProvider.notifier)
        .setLensLocked(['3'], true, source: CommandSource.controlBar);
    await send('/pgrid/all/panel/periphery-focus/up');
    await pollUntil(() => lines().length == 3, reason: 'all three lines');
    // 1 and 2 do not take it, 3 is locked.
    expect(fake.sentCommands, isEmpty);
    expect(lines(), {
      '1': 'Skipped: not supported',
      '2': 'Skipped: not supported',
      '3': 'Skipped: lens locked',
    });
  });

  test('a raw command answers under custom/ only', () async {
    await send('/pgrid/all/panel/house-look');
    await send('/pgrid/group/stage/custom/house-look');
    await sentCount(1);
    expect(fake.sentCommands, [('10.0.0.3', 'VXX:LOPI2=+00500')]);
  });

  test('a renamed label keeps the address, a second item of one name gets '
      '-2', () async {
    final panel = c.read(commandPanelProvider.notifier);
    final contrast = c.read(commandPanelProvider).pages.first.cards.first;
    panel.edit((p) => renameItem(p, contrast.items[3].id, 'White level'));
    panel.edit(
      (p) => addEntryItem(p, contrast.id, libraryEntryById('contrast')!),
    );
    await send('/pgrid/group/stage/panel/contrast', [11]);
    await sentCount(1);
    await send('/pgrid/group/stage/panel/contrast-2', [12]);
    await sentCount(2);
    await send('/pgrid/group/stage/panel/white-level', [13]);
    await send('/pgrid/group/stage/panel/contrast-2/x', [14]);
    await send('/pgrid/group/stage/shutter/open');
    await sentCount(3);
    expect(
      [for (final (_, cmd) in fake.sentCommands) cmd],
      ['VCN:011', 'VCN:012', 'OSH:0'],
    );
  });

  test('a changed OSC name answers at once, the old one no more, and a refused '
      'one changes nothing', () async {
    final panel = c.read(commandPanelProvider.notifier);
    final contrast = c
        .read(commandPanelProvider)
        .pages
        .first
        .cards
        .first
        .items[3];
    String saved() =>
        File(appConfigFilePath('command_panel.json')).readAsStringSync();
    panel.setOsc(contrast.id, 'white-level');
    expect(saved(), contains('"osc":"white-level"'));
    for (final refused in ['volume', 'White', 'a--b', '-a', '']) {
      panel.setOsc(contrast.id, refused);
    }
    await send('/pgrid/group/stage/panel/contrast', [11]);
    await send('/pgrid/group/stage/panel/white-level', [12]);
    await sentCount(1);
    await send('/pgrid/group/stage/shutter/open');
    await sentCount(2);
    expect(
      [for (final (_, cmd) in fake.sentCommands) cmd],
      ['VCN:012', 'OSH:0'],
    );
    expect(saved(), contains('"osc":"white-level"'));
  });

  Future<void> pause() =>
      Future<void>.delayed(const Duration(milliseconds: 100));

  /// Sends 10 to the group's projector, which does not answer, then 20 and 30;
  /// [meanwhile] runs before it does.
  Future<List<String>> heldSweep(
    String target, {
    String item = 'contrast',
    void Function()? meanwhile,
  }) async {
    final hold = fake.holdCommands['10.0.0.3'] = Completer<void>();
    for (final value in [10, 20, 30]) {
      await send('/pgrid/$target/panel/$item', [value]);
      await pause();
    }
    expect([for (final (_, cmd) in fake.sentCommands) cmd], ['VCN:010']);
    meanwhile?.call();
    fake.holdCommands.clear();
    hold.complete();
    await pause();
    return [for (final (_, cmd) in fake.sentCommands) cmd];
  }

  test('a slow projector gets the newest value once it has answered', () async {
    expect(await heldSweep('group/stage'), ['VCN:010', 'VCN:030']);
    expect(oscRows(), hasLength(2));
  });

  test('a waiting value is dropped, unlogged, when its item is gone', () async {
    final sent = await heldSweep(
      'group/stage',
      meanwhile: () => c
          .read(commandPanelProvider.notifier)
          .edit((p) => removeItem(p, p.pages.first.cards.first.items[3].id)),
    );
    expect(sent, ['VCN:010']);
    expect(oscRows(), hasLength(1));
  });

  test('or when another command has taken its address, even with its '
      'id', () async {
    final panel = c.read(commandPanelProvider.notifier);
    final card = c.read(commandPanelProvider).pages.first.cards.first.id;
    PanelItem last() =>
        c.read(commandPanelProvider).pages.first.cards.first.items.last;
    panel.edit((p) => addEntryItem(p, card, libraryEntryById('contrast')!));
    final first = last();
    final sent = await heldSweep(
      'group/stage',
      item: first.osc!,
      meanwhile: () {
        panel
          ..edit((p) => removeItem(p, first.id))
          ..edit(
            (p) => addEntryItem(
              p,
              card,
              libraryEntryById('brightness')!,
              label: 'Contrast 2',
              id: first.id,
            ),
          );
        expect((last().id, last().osc), (first.id, first.osc));
      },
    );
    expect(sent, ['VCN:010']);
    expect(oscRows(), hasLength(1));
  });

  test('or when its item has another OSC name now', () async {
    final sent = await heldSweep(
      'group/stage',
      meanwhile: () {
        final panel = c.read(commandPanelProvider.notifier);
        final items = c.read(commandPanelProvider).pages.first.cards.first;
        panel.setOsc(items.items[3].id, 'white-level');
      },
    );
    expect(sent, ['VCN:010']);
    expect(oscRows(), hasLength(1));
  });

  test('or when another item has been given its name', () async {
    final sent = await heldSweep(
      'group/stage',
      meanwhile: () {
        final panel = c.read(commandPanelProvider.notifier);
        final items = c.read(commandPanelProvider).pages.first.cards.first;
        panel
          ..setOsc(items.items[3].id, 'white-level')
          // Volume takes 30 too.
          ..setOsc(items.items[4].id, 'contrast');
        expect(
          findPanelItem(c.read(commandPanelProvider), items.items[4].id)!.osc,
          'contrast',
        );
      },
    );
    expect(sent, ['VCN:010']);
    expect(oscRows(), hasLength(1));
  });

  test('or when another project has been opened', () async {
    final ws = c.read(workspaceProvider.notifier);
    final sent = await heldSweep(
      'group/stage',
      meanwhile: () => ws.setNodes(c.read(workspaceProvider)),
    );
    expect(sent, ['VCN:010']);
    expect(oscRows(), hasLength(1));
  });

  test('or when OSC has been turned off', () async {
    final sent = await heldSweep(
      'group/stage',
      meanwhile: () => unawaited(c.read(oscProvider.notifier).stop()),
    );
    expect(sent, ['VCN:010']);
  });

  test('the log shows the address, the argument where one was used, the '
      'sender and the command, and repeats still fold', () async {
    await send('/pgrid/group/stage/panel/contrast', [40]);
    await sentCount(1);
    await pollUntil(() => lines().isNotEmpty, reason: 'the command line');
    // Past the cooldown, so the same message runs again.
    await Future<void>.delayed(const Duration(milliseconds: 80));
    await send('/pgrid/group/stage/panel/contrast', [40]);
    await sentCount(2);
    await Future<void>.delayed(const Duration(milliseconds: 80));
    await send('/pgrid/group/stage/panel/qpd/on');
    await sentCount(3);

    expect(
      [for (final e in oscRows()) (e.message, e.command, e.oscSender)],
      [
        ('/pgrid/group/stage/panel/contrast 40', 'VCN:040', '127.0.0.1'),
        ('/pgrid/group/stage/panel/contrast 40', 'VCN:040', '127.0.0.1'),
        ('/pgrid/group/stage/panel/qpd/on', 'VXX:QPDI1=+00001', '127.0.0.1'),
      ],
    );
    await pollUntil(
      () => c
          .read(eventLogProvider)
          .any((e) => e.command == 'VXX:QPDI1=+00001' && e.nodeId == '3'),
      reason: 'the third command line',
    );
    final folded = buildLogRows(c.read(eventLogProvider))
        .whereType<RepeatLogRow>();
    expect(folded.single.events.map((e) => e.command), ['VCN:040', 'VCN:040']);
  });
}
