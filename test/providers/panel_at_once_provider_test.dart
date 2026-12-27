import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/features/workspace/domain/command_library/library_entry.dart';
import 'package:projector_grid/features/workspace/domain/command_panel.dart';
import 'package:projector_grid/features/workspace/domain/command_panel_edit.dart';
import 'package:projector_grid/features/workspace/domain/command_source.dart';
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
  late FakeProtocolService fake;

  /// What was sent, with the projectors it went to.
  late List<(int, String)> sent;

  /// The commands that wait for their answer, the first one first: whether a
  /// projector got it.
  late List<Completer<bool>> open;

  void select(Set<String> ids) =>
      container.read(selectionProvider.notifier).set(ids);

  PanelAtOnce now() => container.read(panelAtOnceProvider);

  setUp(() {
    fake = FakeProtocolService();
    container = ProviderContainer.test(
      overrides: [protocolServiceProvider.overrideWithValue(fake)],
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

  String command(int number, [PanelItem item = _item]) =>
      (item.libraryEntry!.kind as ValueKind).command(number);

  /// Another source (OSC, a task, the web page) sends [number] of [item]'s
  /// entry to the projectors [ids].
  Future<void> elsewhere(
    int number, {
    List<String> ids = const ['1', '2'],
    PanelItem item = _item,
  }) async {
    await workspace.sendCommandToNodes(
      ids,
      command(number, item),
      source: CommandSource.osc,
    );
    await pumpEventQueue();
  }

  /// As [press], with a command that really goes out: it is reported by the
  /// workspace like any other.
  Future<void> pressOut(int number, {PanelItem item = _item}) => sends.send(
    item,
    number,
    projectorId: null,
    project: workspace.projectGeneration(),
    projectors: {
      for (final n in container.read(workspaceProvider))
        if (container.read(selectionProvider).contains(n.id))
          n.id: projectorKey(n),
    },
    send: (ids) async =>
        (await workspace.sendCommandToNodes(
          ids,
          command(number, item),
          source: CommandSource.controlBar,
        )).ok >
        0,
  );

  group('a number that another source replaced', () {
    Future<void> sentByItem(int number, {PanelItem item = _item}) async {
      await pressOut(number, item: item);
      await pumpEventQueue();
      expect(now().of(item.id).number, (value: number, sent: true));
    }

    test('is let go, also when one selected projector got the other', () async {
      await sentByItem(40);
      await elsewhere(60, ids: ['2']);
      expect(now().of('i').number, isNull);
    });

    test('stays for the same number, another entry and a projector that is '
        'not selected', () async {
      await sentByItem(40);
      await elsewhere(40);
      await elsewhere(60, ids: ['3']);
      await elsewhere(8, item: _other);
      expect(now().of('i').number, (value: 40, sent: true));
    });

    test('that was only shown, or that no projector got, stays', () async {
      sends.show('o', 40, selection: sends.currentSelection());
      fake.commandSucceeds['10.0.0.1'] = false;
      fake.commandSucceeds['10.0.0.2'] = false;
      await pressOut(41);
      fake.commandSucceeds.clear();
      await elsewhere(60);
      await elsewhere(50, item: _other);
      expect(now().of('i').number, (value: 41, sent: false));
      expect(now().of('o').number, (value: 40, sent: false));
    });

    test('is not the earlier one of the item\'s own numbers', () async {
      // Each command is held until it is its turn to be answered.
      Completer<void> hold() =>
          fake.holdCommands['10.0.0.1'] = Completer<void>();
      final first = hold();
      unawaited(pressOut(41));
      await pumpEventQueue();
      final second = hold();
      unawaited(pressOut(42));
      unawaited(pressOut(43));
      first.complete();
      await pumpEventQueue();
      expect(now().of('i').number, (value: 43, sent: true));
      second.complete();
      await pumpEventQueue();
      expect(now().of('i').number, (value: 43, sent: true));
    });

    test('while its own one is on its way, when a projector got the other '
        'last', () async {
      final held = fake.holdCommands['10.0.0.1'] = Completer<void>();
      unawaited(pressOut(40));
      await pumpEventQueue();
      // Projector 2 has the item's number by now, then another one.
      await elsewhere(60, ids: ['2']);
      expect(now().of('i').number, (value: 40, sent: true));
      held.complete();
      await pumpEventQueue();
      expect(now().of('i').number, isNull);
    });

    test('while its own one is on its way, but not when the own one came '
        'last', () async {
      final held = fake.holdCommands['10.0.0.1'] = Completer<void>();
      unawaited(pressOut(40));
      await pumpEventQueue();
      fake.holdCommands.clear();
      await elsewhere(60, ids: ['1']);
      held.complete();
      await pumpEventQueue();
      expect(now().of('i').number, (value: 40, sent: true));
    });

    /// Sends 41, which both get, and 42 behind it, which projector 2 does not
    /// take. Returns with 42 under way to projector 1; completing the result
    /// lets it through.
    Future<Completer<void>> missedByOne() async {
      Completer<void> hold() =>
          fake.holdCommands['10.0.0.1'] = Completer<void>();
      final first = hold();
      unawaited(pressOut(41));
      await pumpEventQueue();
      final second = hold();
      unawaited(pressOut(42));
      fake.commandSucceeds['10.0.0.2'] = false;
      first.complete();
      await pumpEventQueue();
      fake.commandSucceeds.clear();
      return second;
    }

    test('is not an earlier own number on a projector that missed the last '
        'one', () async {
      (await missedByOne()).complete();
      await pumpEventQueue();
      expect(now().of('i').number, (value: 42, sent: true));
    });

    test('is let go when the projector that missed the last own one got '
        'another', () async {
      final last = await missedByOne();
      await elsewhere(60, ids: ['2']);
      last.complete();
      await pumpEventQueue();
      expect(now().of('i').number, isNull);
    });

    test('can be a number the item sent for another selection', () async {
      select({'1'});
      final first = fake.holdCommands['10.0.0.1'] = Completer<void>();
      unawaited(pressOut(41));
      await pumpEventQueue();
      // 60 for projector 2 waits behind 41.
      select({'2'});
      final second = fake.holdCommands['10.0.0.2'] = Completer<void>();
      unawaited(pressOut(60));
      await pumpEventQueue();
      select({'1'});
      first.complete();
      await pumpEventQueue();
      expect(now().of('i').number, (value: 41, sent: true));
      fake.holdCommands.remove('10.0.0.1');
      await elsewhere(60, ids: ['1']);
      expect(now().of('i').number, isNull);
      second.complete();
      await pumpEventQueue();
      expect(now().of('i').number, isNull);
    });

    test(
      'is one the item sent for a selection that shares a projector',
      () async {
        final first = fake.holdCommands['10.0.0.1'] = Completer<void>();
        unawaited(pressOut(40));
        await pumpEventQueue();
        // 50 for projectors 2 and 3 waits behind 40.
        select({'2', '3'});
        final second = fake.holdCommands['10.0.0.3'] = Completer<void>();
        unawaited(pressOut(50));
        await pumpEventQueue();
        select({'1', '2'});
        expect(now().of('i').number, (value: 40, sent: true));
        // 40 is through, then projector 2 takes 50.
        first.complete();
        await pumpEventQueue();
        expect(now().of('i').number, isNull);
        second.complete();
        await pumpEventQueue();
        expect(now().of('i').number, isNull);
      },
    );

    test(
      'is an earlier own one a projector gets again after a later one',
      () async {
        final first = fake.holdCommands['10.0.0.1'] = Completer<void>();
        unawaited(pressOut(41));
        await pumpEventQueue();
        unawaited(pressOut(42));
        // 50 for projector 3, which stays under way behind 42.
        select({'3'});
        final other = fake.holdCommands['10.0.0.3'] = Completer<void>();
        unawaited(pressOut(50));
        select({'1', '2'});
        fake.holdCommands.remove('10.0.0.1');
        first.complete();
        await pumpEventQueue();
        expect(now().of('i').number, (value: 42, sent: true));
        await elsewhere(41);
        expect(now().of('i').number, isNull);
        other.complete();
        await pumpEventQueue();
        expect(now().of('i').number, isNull);
      },
    );

    test('is not the item\'s own number sent once more', () async {
      Completer<void> hold() =>
          fake.holdCommands['10.0.0.1'] = Completer<void>();
      final first = hold();
      unawaited(pressOut(41));
      await pumpEventQueue();
      final second = hold();
      unawaited(pressOut(42));
      first.complete();
      await pumpEventQueue();
      final third = hold();
      unawaited(pressOut(41));
      second.complete();
      await pumpEventQueue();
      third.complete();
      await pumpEventQueue();
      expect(now().of('i').number, (value: 41, sent: true));
    });

    test('is not an own number sent for another selection before', () async {
      Completer<void> hold(int projector) =>
          fake.holdCommands['10.0.0.$projector'] = Completer<void>();
      select({'3'});
      final other = hold(3);
      unawaited(pressOut(41));
      await pumpEventQueue();
      select({'1', '2'});
      final first = hold(1);
      unawaited(pressOut(41));
      other.complete();
      await pumpEventQueue();
      // Both take 41, projector 2 does not take the 42 behind it.
      unawaited(pressOut(42));
      fake.commandSucceeds['10.0.0.2'] = false;
      fake.holdCommands.remove('10.0.0.1');
      first.complete();
      await pumpEventQueue();
      expect(now().of('i').number, (value: 42, sent: true));
    });

    test('can be a number the item sent before its present ones', () async {
      await sentByItem(41);
      await sentByItem(42);
      await elsewhere(41);
      expect(now().of('i').number, isNull);
    });

    test(
      'lets go of a value with no query, with one projector selected',
      () async {
        const memory = PanelItem(
          id: 'm',
          entry: 'sub-memory-changeover',
          send: PanelSend.atOnce,
        );
        container
            .read(commandPanelProvider.notifier)
            .edit(
              (p) => p.copyWith(
                pages: [
                  p.pages.single.copyWith(
                    cards: [
                      p.pages.single.cards.single.copyWith(items: [memory]),
                    ],
                  ),
                ],
              ),
            );
        select({'1'});
        await sentByItem(5, item: memory);
        await elsewhere(7, ids: ['1'], item: memory);
        expect(now().of('m').number, isNull);
      },
    );

    test('by another item of the entry, which keeps its own', () async {
      await sentByItem(40);
      await sentByItem(60, item: _twin);
      expect(now().of('i').number, isNull);
      expect(now().of('t').number, (value: 60, sent: true));
    });

    test('while another selection was on the screen', () async {
      final held = fake.holdCommands['10.0.0.1'] = Completer<void>();
      unawaited(pressOut(40));
      await pumpEventQueue();
      select({'3'});
      await elsewhere(60, ids: ['2']);
      select({'1', '2'});
      held.complete();
      await pumpEventQueue();
      expect(now().of('i').number, isNull);
    });
  });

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
