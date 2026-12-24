import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/core/services/web_api.dart';
import 'package:projector_grid/core/services/web_auth.dart';
import 'package:projector_grid/core/services/web_event_hub.dart';
import 'package:projector_grid/features/workspace/domain/command_library/library_catalog.dart';
import 'package:projector_grid/features/workspace/domain/command_panel_edit.dart';
import 'package:projector_grid/features/workspace/domain/log_event.dart';
import 'package:projector_grid/features/workspace/domain/panel_file.dart';
import 'package:projector_grid/features/workspace/presentation/providers/command_panel_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/event_log_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/panel_file_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/web_server_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';

import '../helpers/fake_protocol_service.dart';
import '../helpers/provider_harness.dart';
import '../helpers/sample_panel.dart';
import '../helpers/test_config_dir.dart';

/// The event names one open page has received.
class _Page {
  _Page(WebServerNotifier web, [Iterable<WebEvent> initial = const []]) {
    _sub = web.hub
        .subscribe('token', initial)
        .listen((bytes) => _text.write(utf8.decode(bytes)));
  }

  late final StreamSubscription<List<int>> _sub;
  final _text = StringBuffer();

  int get panelEvents => _text
      .toString()
      .split('\n')
      .where((line) => line == 'event: panel')
      .length;

  /// The `data:` line of every `panel` event.
  List<String> get panelData {
    final lines = _text.toString().split('\n');
    return [
      for (var i = 0; i < lines.length - 1; i++)
        if (lines[i] == 'event: panel') lines[i + 1],
    ];
  }

  Future<void> close() => _sub.cancel();
}

final _operator = WebSession('t', WebRole.operator, '10.0.0.9', DateTime(0));

Map<String, Object?> _request(
  String item, {
  String? option,
  num? value,
  String? step,
  Object targets = 'all',
}) => {
  'targets': targets,
  'action': {
    'panel': {'item': item, 'option': ?option, 'value': ?value, 'step': ?step},
  },
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  useTempConfigDir();

  late FakeProtocolService fake;
  late ProviderContainer c;
  late WebServerNotifier web;

  setUp(() {
    fake = FakeProtocolService();
    c = makeContainer(fake);
    web = c.read(webServerProvider.notifier);
    c.read(commandPanelProvider.notifier).edit((_) => samplePanel);
    c.read(workspaceProvider.notifier).setNodes([node('1'), node('2')]);
  });

  group('the panel the page reads', () {
    test('it comes from the stored panel, counted over the project', () {
      final json = web.panel();
      expect(json['page'], 'p-2');
      expect((json['pages']! as List).length, 2);
      final text = jsonEncode(json);
      // No command string, whichever way it was stored.
      expect(text, isNot(contains('VXX:LOPI2')));
      expect(text, isNot(contains('VPM:CIN')));
      // The nodes of the harness are named `Proj n`, models the table does not
      // know: no series, and everything is sent to them.
      expect(json['series'], {'1': null, '2': null});
      expect(text, contains('"notOn":[]'));
    });

    test('the snapshot of a new page carries the panel event', () {
      expect(web.snapshotEvents().map((e) => e.name), contains('panel'));
    });
  });

  group('the panel event', () {
    test('an edit sends it, with no data', () async {
      final page = _Page(web, web.snapshotEvents());
      addTearDown(page.close);
      await pumpEventQueue();
      final before = page.panelEvents;

      c
          .read(commandPanelProvider.notifier)
          .edit((p) => renamePage(p, 'p-1', 'Opening'));
      await pumpEventQueue();

      expect(page.panelEvents, before + 1);
      expect(page.panelData.last, 'data: {}');
    });

    test('a pick the app remembers sends it too', () async {
      final page = _Page(web, web.snapshotEvents());
      addTearDown(page.close);
      await pumpEventQueue();
      final before = page.panelEvents;

      c.read(commandPanelProvider.notifier).setPick('i-1', 'natural');
      await pumpEventQueue();

      expect(page.panelEvents, before + 1);
    });

    test('a changed model sends it', () async {
      final page = _Page(web, web.snapshotEvents());
      addTearDown(page.close);
      await pumpEventQueue();
      final before = page.panelEvents;

      c.read(workspaceProvider.notifier).setNodes([
        node('1').copyWith(name: 'PT-RZ970'),
        node('2'),
      ]);
      await pumpEventQueue();

      expect(page.panelEvents, before + 1);
      expect(web.panel()['series'], {'1': 'RZ970', '2': null});
    });

    test('a removed projector sends it', () async {
      final page = _Page(web, web.snapshotEvents());
      addTearDown(page.close);
      await pumpEventQueue();
      final before = page.panelEvents;

      c.read(workspaceProvider.notifier).setNodes([node('1')]);
      await pumpEventQueue();

      expect(page.panelEvents, before + 1);
    });

    test('an added projector sends it', () async {
      final page = _Page(web, web.snapshotEvents());
      addTearDown(page.close);
      await pumpEventQueue();
      final before = page.panelEvents;

      c.read(workspaceProvider.notifier).setNodes([
        node('1'),
        node('2'),
        node('3'),
      ]);
      await pumpEventQueue();

      expect(page.panelEvents, before + 1);
    });

    test('a project change that moves none sends nothing', () async {
      final page = _Page(web, web.snapshotEvents());
      addTearDown(page.close);
      await pumpEventQueue();
      final before = page.panelEvents;

      // The same two projectors, moved on the canvas: a poll tick is such a
      // change as far as the panel is concerned.
      c.read(workspaceProvider.notifier).setNodes([
        node('1', x: 90),
        node('2', x: 140),
      ]);
      await pumpEventQueue();

      expect(page.panelEvents, before);
    });

    test('a replaced panel sends it, and what the page still shows of the old '
        'one reaches nothing', () async {
      final page = _Page(web, web.snapshotEvents());
      addTearDown(page.close);
      await pumpEventQueue();
      final before = page.panelEvents;

      final file = readPanelFile(utf8.encode(panelFileText(samplePanel)));
      c
          .read(panelFileProvider.notifier)
          .replacePanel(file as PanelFile, at: DateTime(2026));
      await pumpEventQueue();

      expect(page.panelEvents, before + 1);
      for (final item in samplePanel.items) {
        await expectLater(
          web.dispatch(_request(item.id, option: 'on'), _operator),
          throwsA(isA<WebConflict>()),
          reason: item.id,
        );
      }
      expect(fake.sentCommands, isEmpty);
    });

    test('with no page connected nothing is built or sent', () async {
      // Nobody listens: the edit must not fail for want of a client.
      c
          .read(commandPanelProvider.notifier)
          .edit((p) => renamePage(p, 'p-1', 'Opening'));
      await pumpEventQueue();
      expect(web.hub.clientCount, 0);
    });
  });

  group('the panel action', () {
    Future<Json?> dispatch(Object? body) => web.dispatch(body, _operator);

    test(
      'a dropdown choice sends the option\'s command to every target',
      () async {
        final result = await dispatch(_request('i-1', option: 'cinema'));
        expect(fake.sentCommands, [
          ('10.0.0.1', 'VPM:CIN'),
          ('10.0.0.2', 'VPM:CIN'),
        ]);
        expect(result, containsPair('label', 'Picture mode: Cinema'));
        expect(result, containsPair('ok', 2));
      },
    );

    test('the event log names a web send as the panel on the desktop does', () async {
      List<String> lines() => [
        for (final e in c.read(eventLogProvider))
          // The batch's own line; the per-projector lines under it read `Sent`.
          if (e.type == LogEventType.command && e.outcome == null) e.message,
      ];

      await dispatch(_request('i-1', option: 'cinema'));
      final fromWeb = lines();
      await c
          .read(workspaceProvider.notifier)
          .sendCommandToNodes(
            ['1', '2'],
            'VPM:CIN',
            source: CommandSource.controlBar,
          );

      expect(fromWeb, ['Picture mode: Cinema']);
      // The desktop send of the same command adds the very same line.
      expect(lines(), ['Picture mode: Cinema', 'Picture mode: Cinema']);
    });

    test(
      'a projector that does not take the item is skipped, as on the desktop',
      () async {
        // Quad Pixel Drive is not on the RZ570; `Proj 2` is not checked.
        c.read(workspaceProvider.notifier).setNodes([
          node('1').copyWith(name: 'PT-RZ570', lensLocked: true),
          node('2'),
        ]);

        final result = await dispatch(_request('i-2', option: 'on'));

        expect(fake.sentCommands, [('10.0.0.2', 'VXX:QPDI1=+00001')]);
        expect(result, containsPair('ok', 1));
        expect(result, containsPair('total', 2));
        expect((result!['skipped']! as List).single, containsPair('id', '1'));
        // Its lens is locked, which is not why it was left out.
        expect(result, isNot(contains('lensLocked')));
      },
    );

    test('only the targets the page\'s question named get it', () async {
      // Both take it, but the question was about the second alone.
      final result = await dispatch({
        ..._request('i-2', option: 'on'),
        'named': ['2'],
      });

      expect(fake.sentCommands, [('10.0.0.2', 'VXX:QPDI1=+00001')]);
      expect(result, containsPair('total', 2));
      expect((result!['skipped']! as List).single, containsPair('id', '1'));
      expect(
        [
          for (final e in c.read(eventLogProvider))
            if (e.message == 'Skipped: not supported') e.nodeId,
        ],
        ['1'],
      );
    });

    test('a choice is checked by the option pressed', () async {
      c.read(workspaceProvider.notifier).setNodes([
        node('1').copyWith(name: 'PT-RQ35K'),
        node('2').copyWith(name: 'PT-RZ770'),
      ]);
      final rec709 = await dispatch(_request('i-1', option: 'rec-709'));
      expect(fake.sentCommands, [('10.0.0.2', 'VPM:709')]);
      expect((rec709!['skipped']! as List).single, containsPair('id', '1'));

      fake.sentCommands.clear();
      await dispatch(_request('i-1', option: 'user'));
      expect(fake.sentCommands, [
        ('10.0.0.1', 'VPM:USR'),
        ('10.0.0.2', 'VPM:USR'),
      ]);
    });

    test('a toggle sends on and off', () async {
      await dispatch(_request('i-2', option: 'on', targets: ['1']));
      await dispatch(_request('i-2', option: 'off', targets: ['1']));
      expect(fake.sentCommands, [
        ('10.0.0.1', 'VXX:QPDI1=+00001'),
        ('10.0.0.1', 'VXX:QPDI1=+00000'),
      ]);
    });

    test(
      'an action and a raw item send theirs, to a group or to ids',
      () async {
        await dispatch(_request('i-3', targets: ['2']));
        await dispatch(_request('i-8', targets: ['1']));
        expect(fake.sentCommands, [
          ('10.0.0.2', 'STS'),
          ('10.0.0.1', 'VXX:LOPI2=+00500'),
        ]);
      },
    );

    test('the result does not carry the command of a raw item', () async {
      final result = await dispatch(_request('i-8'));
      expect(jsonEncode(result), isNot(contains('LOPI2')));
      expect(result, containsPair('command', 'i-8'));
    });

    test(
      'an item or option the panel does not have: 409, nothing sent',
      () async {
        await expectLater(
          dispatch(_request('i-99', option: 'on')),
          throwsA(isA<WebConflict>()),
        );
        await expectLater(
          dispatch(_request('i-1', option: 'no-such-mode')),
          throwsA(isA<WebConflict>()),
        );
        expect(fake.sentCommands, isEmpty);
      },
    );

    test('an item the app removed since the page drew it', () async {
      c.read(commandPanelProvider.notifier).edit((p) => removeItem(p, 'i-1'));
      await expectLater(
        dispatch(_request('i-1', option: 'cinema')),
        throwsA(isA<WebConflict>()),
      );
    });

    test('a malformed request is refused, nothing sent', () async {
      expect(await dispatch(_request('i-1')), isNull);
      expect(await dispatch(_request('i-3', option: 'on')), isNull);
      expect(await dispatch(_request('i-2', option: 'toggle')), isNull);
      expect(fake.sentCommands, isEmpty);
    });

    test('a lens memory load skips a locked lens, a save does not', () async {
      c
          .read(workspaceProvider.notifier)
          .setLensLocked(['1'], true, source: CommandSource.controlBar);

      final load = await dispatch(_request('i-4', option: 'memory-2'));
      expect(fake.sentCommands, [('10.0.0.2', 'VXX:LNMI1=+00001')]);
      expect(load, containsPair('ok', 1));
      expect((load!['skipped']! as List).single, containsPair('id', '1'));
      expect(load, containsPair('lensLocked', ['1']));

      fake.sentCommands.clear();
      await dispatch(_request('i-5', option: 'memory-9', targets: ['1']));
      expect(fake.sentCommands, [('10.0.0.1', 'VXX:LNMI2=+00008')]);
    });

    test('a value sends its command and leaves the app\'s number', () async {
      final result = await dispatch(_request('i-10', value: 5, targets: ['1']));
      await dispatch(_request('i-11', value: 1.25, targets: ['1']));

      expect(fake.sentCommands, [
        ('10.0.0.1', 'VCN:005'),
        ('10.0.0.1', 'VXX:HLGS1=1.25'),
      ]);
      expect(result, containsPair('label', 'Contrast: 5'));
      final panel = c.read(commandPanelProvider);
      expect(
        [
          for (final id in ['i-10', 'i-11']) findPanelItem(panel, id)!.value,
        ],
        [40, null],
      );
    });

    test('a step sends one command of its direction', () async {
      final near = await dispatch(_request('i-12', step: '-', targets: ['1']));
      final far = await dispatch(_request('i-12', step: '+', targets: ['1']));

      expect(fake.sentCommands, [('10.0.0.1', 'LPN'), ('10.0.0.1', 'LPF')]);
      expect(near, containsPair('label', 'Periphery focus: Near'));
      expect(far, containsPair('label', 'Periphery focus: Far'));
    });

    test(
      'a number that is not the item\'s, or the wrong kind: refused',
      () async {
        for (final bad in [
          _request('i-10', value: 64),
          _request('i-10', value: -1),
          _request('i-10', value: 1.5),
          _request('i-11', value: 1.005),
          _request('i-11', value: 1e307),
          _request('i-11', value: -1e308),
          _request('i-10'),
          _request('i-10', option: 'on'),
          _request('i-10', step: '+'),
          _request('i-12'),
          _request('i-12', value: 1),
          _request('i-3', value: 1),
          _request('i-3', step: '+'),
          _request('i-1', value: 1),
          _request('i-1', option: 'cinema', step: '+'),
        ]) {
          expect(await dispatch(bad), isNull, reason: '$bad');
        }
        expect(fake.sentCommands, isEmpty);
      },
    );

    test('a value or step item that is gone: 409', () async {
      await expectLater(
        dispatch(_request('i-99', value: 1)),
        throwsA(isA<WebConflict>()),
      );
      c.read(commandPanelProvider.notifier).edit((p) => removeItem(p, 'i-12'));
      await expectLater(
        dispatch(_request('i-12', step: '+')),
        throwsA(isA<WebConflict>()),
      );
      expect(fake.sentCommands, isEmpty);
    });

    test('a step is dropped per projector while its last is going', () async {
      final held = fake.holdCommands['10.0.0.1'] = Completer<void>();
      final first = dispatch(_request('i-12', step: '+', targets: ['1']));
      await pumpEventQueue();

      // Projector 1 is still busy: only 2 gets this one.
      final both = await dispatch(_request('i-12', step: '-'));
      // With every target busy nothing goes, and the reply keeps its shape.
      final none = await dispatch(_request('i-12', step: '+', targets: ['1']));
      expect(fake.sentCommands, [('10.0.0.1', 'LPF'), ('10.0.0.2', 'LPN')]);
      expect(both, containsPair('total', 1));
      expect(none, containsPair('ok', 0));
      expect(none, containsPair('total', 0));
      expect(none, containsPair('command', 'i-12'));
      expect(none, containsPair('label', 'Periphery focus: Far'));

      held.complete();
      await first;
      fake.holdCommands.clear();
      fake.sentCommands.clear();
      await dispatch(_request('i-12', step: '+', targets: ['1']));
      expect(fake.sentCommands, [('10.0.0.1', 'LPF')]);
    });

    test('a value or another step item is not held back by a step', () async {
      c
          .read(commandPanelProvider.notifier)
          .edit(
            (p) => addEntryItem(
              p,
              'c-6',
              libraryEntryById('volume-step')!,
              id: 'i-13',
            ),
          );
      final held = fake.holdCommands['10.0.0.1'] = Completer<void>();
      final first = dispatch(_request('i-12', step: '+', targets: ['1']));
      await pumpEventQueue();
      final volume = dispatch(_request('i-13', step: '+', targets: ['1']));
      final value = dispatch(_request('i-10', value: 5, targets: ['1']));
      await pumpEventQueue();

      expect(fake.sentCommands, [
        ('10.0.0.1', 'LPF'),
        ('10.0.0.1', 'AUU'),
        ('10.0.0.1', 'VCN:005'),
      ]);
      held.complete();
      await Future.wait([first, volume, value]);
    });
  });
}
