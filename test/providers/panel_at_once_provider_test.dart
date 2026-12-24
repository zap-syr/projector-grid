import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/features/workspace/domain/command_panel.dart';
import 'package:projector_grid/features/workspace/domain/command_panel_edit.dart';
import 'package:projector_grid/features/workspace/domain/panel_values.dart';
import 'package:projector_grid/features/workspace/domain/selection_approval.dart';
import 'package:projector_grid/features/workspace/presentation/providers/command_panel_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/panel_at_once_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/panel_picks_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/selection_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';

import '../helpers/fake_protocol_service.dart';
import '../helpers/provider_harness.dart';
import '../helpers/test_config_dir.dart';

const _item = PanelItem(id: 'i', entry: 'contrast', send: PanelSend.atOnce);
const _twin = PanelItem(id: 't', entry: 'contrast', send: PanelSend.atOnce);
const _other = PanelItem(id: 'o', entry: 'brightness', send: PanelSend.atOnce);

void main() {
  useTempConfigDir();
  late ProviderContainer container;
  late PanelAtOnceNotifier sends;
  late WorkspaceNotifier workspace;

  /// What was sent, with the projectors it went to.
  late List<(int, String)> sent;

  /// The commands that wait for their answer, the first one first: whether a
  /// projector got it.
  late List<Completer<bool>> open;

  void select(Set<String> ids) =>
      container.read(selectionProvider.notifier).set(ids);

  PanelAtOnce now() => container.read(panelAtOnceProvider);

  setUp(() {
    container = ProviderContainer.test(
      overrides: [
        protocolServiceProvider.overrideWithValue(FakeProtocolService()),
      ],
    );
    workspace = container.read(workspaceProvider.notifier)
      ..setNodes([node('1'), node('2'), node('3')]);
    select({'1', '2'});
    container
        .read(commandPanelProvider.notifier)
        .edit(
          (_) => const CommandPanel(
            page: 'p-1',
            pages: [
              PanelPage(
                id: 'p-1',
                name: 'Show',
                cards: [
                  PanelCard(
                    id: 'c-1',
                    title: 'Picture',
                    items: [_item, _twin, _other],
                  ),
                ],
              ),
            ],
          ),
        );
    sends = container.read(panelAtOnceProvider.notifier);
    sent = [];
    open = [];
  });

  /// A press of [number] for the projectors that are selected now.
  Future<void> press(
    int number, {
    PanelItem item = _item,
    String? projectorId,
  }) => sends.send(
    item,
    number,
    projectorId: projectorId,
    project: workspace.projectGeneration(),
    projectors: {
      for (final n in container.read(workspaceProvider))
        if (container.read(selectionProvider).contains(n.id))
          n.id: projectorKey(n),
    },
    send: (ids) {
      sent.add((number, ids.join(',')));
      open.add(Completer());
      return open.last.future;
    },
  );

  Future<void> answer({bool got = true}) async {
    open.removeAt(0).complete(got);
    await pumpEventQueue();
  }

  test('one command of an item at a time, then the last number', () async {
    for (final n in [41, 42, 43]) {
      unawaited(press(n));
    }
    await pumpEventQueue();
    expect(sent, [(41, '1,2')]);
    expect(now().sending, {'i'});
    await answer();
    expect(sent, [(41, '1,2'), (43, '1,2')]);
    expect(now().sending, {'i'});
    await answer();
    expect(sent, hasLength(2));
    expect(now().sending, isEmpty);
  });

  test('a number is the panel\'s own only when it goes out', () async {
    int? stored() =>
        findPanelItem(container.read(commandPanelProvider), 'i')!.value;
    sends.show('i', 40, selection: sends.currentSelection());
    expect(stored(), isNull);
    unawaited(press(41));
    unawaited(press(42));
    await pumpEventQueue();
    expect(stored(), 41);
    await answer();
    expect(stored(), 42);
    await answer();
  });

  test('numbers for other projectors all go, each to its own', () async {
    unawaited(press(41));
    unawaited(press(42));
    select({'3'});
    unawaited(press(50));
    unawaited(press(51));
    await pumpEventQueue();
    for (var i = 0; i < 3; i++) {
      await answer();
    }
    expect(sent, [(41, '1,2'), (42, '1,2'), (51, '3')]);
  });

  test('a projector with another address by then is left out', () async {
    unawaited(press(41));
    unawaited(press(42));
    await pumpEventQueue();
    workspace.updateNode('2', '10.9.9.9', 1024, '', '');
    await answer();
    expect(sent, [(41, '1,2'), (42, '1')]);
    await answer();
  });

  test('another project drops what waits, with the same ids too', () async {
    unawaited(press(41));
    unawaited(press(42));
    await pumpEventQueue();
    workspace.setNodes([node('1'), node('2'), node('3')]);
    await answer();
    expect(sent, [(41, '1,2')]);
    expect(now().sending, isEmpty);
  });

  test('a removed item drops what waits', () async {
    unawaited(press(41));
    unawaited(press(42));
    await pumpEventQueue();
    container
        .read(commandPanelProvider.notifier)
        .edit((p) => removeItem(p, 'i'));
    await answer();
    expect(sent, [(41, '1,2')]);
  });

  test('a shown number goes with its selection, also when nothing watches', () {
    final selection = sends.currentSelection();
    sends.show('i', 40, selection: selection);
    expect(now().of('i').number, (value: 40, sent: false));
    select({'1'});
    expect(sends.currentSelection(), isNot(selection));
    expect(now().of('i').number, isNull);
    // One that comes late is not for the new selection.
    sends.show('i', 41, selection: selection);
    expect(now().of('i').number, isNull);
    select({});
    expect(sends.hasProjectors(), isFalse);
  });

  test('two items of one command wait for each other, others do not', () async {
    unawaited(press(41));
    unawaited(press(42));
    unawaited(press(39, item: _twin));
    unawaited(press(50, item: _other));
    await pumpEventQueue();
    expect(sent, [(41, '1,2'), (50, '1,2')]);
    expect(now().sending, {'i', 't', 'o'});
    await answer();
    await answer();
    expect(sent, [(41, '1,2'), (50, '1,2'), (39, '1,2')]);
    // The place of 42 was taken: nothing of its item is on the way.
    expect(now().sending, {'t'});
    await answer();
    expect(now().sending, isEmpty);
  });

  group('a number on its way', () {
    void show(int value) =>
        sends.show('i', value, selection: sends.currentSelection());

    test('shows again with its selection, the last one alone', () async {
      show(42);
      unawaited(press(41));
      unawaited(press(42));
      await pumpEventQueue();
      select({'3'});
      expect(now().of('i').number, isNull);
      expect(now().sending, isEmpty);
      select({'1', '2'});
      expect(now().of('i').number, (value: 42, sent: true));
      expect(now().sending, {'i'});
      await answer();
      await answer();
      expect(now().of('i').number, (value: 42, sent: true));
      expect(now().sending, isEmpty);
    });

    test('not for the same projector at another address', () async {
      unawaited(press(41));
      await pumpEventQueue();
      workspace.updateNode('2', '10.9.9.9', 1024, '', '');
      expect(now().of('i').number, isNull);
      expect(now().sending, isEmpty);
      await answer();
    });

    test(
      'of one projector it is its pick, as long as it is on its way',
      () async {
        PanelReading? pick() => container.read(panelPicksProvider)['i']?.value;
        select({'1'});
        unawaited(press(41, projectorId: '1'));
        await pumpEventQueue();
        select({'2'});
        expect(pick(), isNull);
        select({'1'});
        expect(pick(), const NumberReading(41));
        expect(now().of('i').number, isNull);
        expect(now().sending, {'i'});
        await answer();
        expect(now().sending, isEmpty);
      },
    );

    test('counts as not sent when no projector got it', () async {
      show(41);
      unawaited(press(41));
      await pumpEventQueue();
      await answer(got: false);
      expect(now().of('i').number, (value: 41, sent: false));
    });

    test('counts as not sent when none got it the second time', () async {
      unawaited(press(41));
      await pumpEventQueue();
      await answer();
      expect(now().of('i').number, (value: 41, sent: true));
      unawaited(press(41));
      await pumpEventQueue();
      await answer(got: false);
      expect(now().of('i').number, (value: 41, sent: false));
      // Nor does the first of two quick ones speak for the second.
      unawaited(press(41));
      unawaited(press(41));
      await pumpEventQueue();
      await answer();
      await answer(got: false);
      expect(now().of('i').number, (value: 41, sent: false));
    });

    test('says so alone when a later one follows it', () async {
      show(42);
      unawaited(press(41));
      unawaited(press(42));
      await pumpEventQueue();
      await answer(got: false);
      expect(now().of('i').number, (value: 42, sent: true));
      await answer();
      expect(now().of('i').number, (value: 42, sent: true));
    });

    test('that did not get there says nothing to another selection', () async {
      show(41);
      unawaited(press(41));
      await pumpEventQueue();
      select({'3'});
      show(20);
      await answer(got: false);
      expect(now().of('i').number, (value: 20, sent: false));
    });

    test('counts as not sent when another item took its place', () async {
      unawaited(press(41));
      unawaited(press(42));
      unawaited(press(39, item: _twin));
      await pumpEventQueue();
      // Something of the item is still on its way.
      expect(now().of('i').number, (value: 42, sent: true));
      await answer();
      expect(now().of('i').number, (value: 42, sent: false));
      expect(now().of('t').number, (value: 39, sent: true));
      await answer();
      expect(now().of('t').number, (value: 39, sent: true));
    });
  });

  group('a number that waits too long is not sent', () {
    var time = DateTime(2026);

    /// Presses for one projector after the other, as in [press].
    Future<void> pressAt(Set<String> ids, int number) async {
      select(ids);
      unawaited(withClock(Clock(() => time), () => press(number)));
      await pumpEventQueue();
    }

    setUp(() => time = DateTime(2026));

    test('behind projectors that do not answer', () async {
      await pressAt({'1'}, 41);
      await pressAt({'2'}, 42);
      await pressAt({'3'}, 43);
      time = time.add(const Duration(seconds: 14));
      await answer(got: false);
      expect(sent, [(41, '1'), (42, '2')]);
      time = time.add(const Duration(seconds: 14));
      await answer(got: false);
      expect(sent, hasLength(2));
      expect(now().sending, isEmpty);
      expect(now().of('i').number, (value: 43, sent: false));
      // The next press goes out at once.
      await pressAt({'3'}, 43);
      expect(sent.last, (43, '3'));
      await answer();
      expect(now().of('i').number, (value: 43, sent: true));
    });

    test('up to the longest time that one before it may need', () async {
      await pressAt({'1'}, 41);
      await pressAt({'2'}, 42);
      time = time.add(const Duration(seconds: 20));
      await answer(got: false);
      expect(sent.last, (42, '2'));
      await answer();
      await pressAt({'1'}, 41);
      await pressAt({'2'}, 43);
      time = time.add(const Duration(seconds: 20, milliseconds: 1));
      await answer(got: false);
      expect(sent.last, (41, '1'));
    });

    test('longer for more projectors than are sent to together', () async {
      final many = [for (var i = 1; i <= 101; i++) '$i'];
      workspace.setNodes([for (final id in many) node(id)]);
      await pressAt(many.toSet(), 41);
      unawaited(withClock(Clock(() => time), () => press(42)));
      await pumpEventQueue();
      time = time.add(const Duration(seconds: 39));
      await answer(got: false);
      expect(sent.last.$1, 42);
      await answer();
    });
  });

  test('the pick of an item that sends at once goes with the address, one '
      'with Set stays', () {
    const set = PanelItem(id: 's', entry: 'sharpness');
    container
        .read(commandPanelProvider.notifier)
        .edit(
          (p) => p.copyWith(
            pages: [
              p.pages.single.copyWith(
                cards: [
                  p.pages.single.cards.single.copyWith(items: [_item, set]),
                ],
              ),
            ],
          ),
        );
    select({'1'});
    // Someone looks at it, as a row does.
    container.listen(panelAtOnceProvider, (_, _) {});
    container.read(panelPicksProvider.notifier)
      ..set('1', _item, const NumberReading(41))
      ..set('1', set, const NumberReading(5));
    expect(container.read(panelPicksProvider).keys, {'i', 's'});
    workspace.updateNode('1', '10.9.9.9', 1024, '', '');
    expect(container.read(panelPicksProvider).keys, {'s'});
  });

  test('a poll is no other selection', () {
    final selection = sends.currentSelection();
    final before = container.read(workspaceProvider).first;
    workspace.applyPolledSignal('1', '1080/60p');
    expect(container.read(workspaceProvider).first, isNot(before));
    expect(sends.currentSelection(), selection);
  });
}
