import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/features/workspace/domain/command_panel.dart';
import 'package:projector_grid/features/workspace/domain/command_panel_edit.dart';
import 'package:projector_grid/features/workspace/domain/selection_approval.dart';
import 'package:projector_grid/features/workspace/presentation/providers/command_panel_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/panel_at_once_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/selection_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';

import '../helpers/fake_protocol_service.dart';
import '../helpers/provider_harness.dart';
import '../helpers/test_config_dir.dart';

const _item = PanelItem(id: 'i', entry: 'contrast', send: PanelSend.atOnce);

void main() {
  useTempConfigDir();
  late ProviderContainer container;
  late PanelAtOnceNotifier sends;
  late WorkspaceNotifier workspace;

  /// What was sent, with the projectors it went to.
  late List<(int, String)> sent;

  /// The commands that wait for their answer, the first one first.
  late List<Completer<void>> open;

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
                  PanelCard(id: 'c-1', title: 'Picture', items: [_item]),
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
  Future<void> press(int number) => sends.send(
    _item,
    number,
    selection: sends.currentSelection(),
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

  Future<void> answer() async {
    open.removeAt(0).complete();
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
    sends.show('i', (
      value: 40,
      sent: false,
    ), selection: sends.currentSelection());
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
    sends.show('i', (value: 40, sent: false), selection: selection);
    expect(now().of('i').number, (value: 40, sent: false));
    select({'1'});
    expect(sends.currentSelection(), isNot(selection));
    expect(now().of('i').number, isNull);
    // One that comes late is not for the new selection.
    sends.show('i', (value: 41, sent: true), selection: selection);
    expect(now().of('i').number, isNull);
    select({});
    expect(sends.hasProjectors(), isFalse);
  });

  test('a poll is no other selection', () {
    final selection = sends.currentSelection();
    final before = container.read(workspaceProvider).first;
    workspace.applyPolledSignal('1', '1080/60p');
    expect(container.read(workspaceProvider).first, isNot(before));
    expect(sends.currentSelection(), selection);
  });
}
