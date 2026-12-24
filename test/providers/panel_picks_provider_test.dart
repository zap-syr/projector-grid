import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/features/workspace/domain/command_panel.dart';
import 'package:projector_grid/features/workspace/domain/panel_item_face.dart';
import 'package:projector_grid/features/workspace/domain/panel_values.dart';
import 'package:projector_grid/features/workspace/presentation/providers/command_panel_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/panel_picks_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/panel_reader_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/selection_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';

import '../helpers/fake_protocol_service.dart';
import '../helpers/panel_values_harness.dart';
import '../helpers/test_config_dir.dart';

/// Answers what the test says, when it says so.
class _Reader extends PanelReaderNotifier {
  @override
  PanelReadings build() => const PanelReadings();

  void say(String projectorId, Map<String, PanelValue> values) =>
      state = PanelReadings(projectorId: projectorId, values: values);
}

const _item = PanelItem(id: 'i', entry: 'contrast', osc: 'contrast', value: 32);
const _twin = PanelItem(id: 'j', entry: 'contrast', osc: 'twin');

CommandPanel _panelOf(List<PanelItem> items) => CommandPanel(
  page: 'p-1',
  pages: [
    PanelPage(
      id: 'p-1',
      name: 'Show',
      cards: [PanelCard(id: 'c-1', title: 'Picture', items: items)],
    ),
  ],
);

void main() {
  useTempConfigDir();
  late ProviderContainer container;
  late PanelPicksNotifier picks;

  const forty = NumberReading(40);
  const other = NumberReading(45);

  void reading(PanelReading? reading, {SentValue? sent, String of = '1'}) =>
      (container.read(panelReaderProvider.notifier) as _Reader).say(of, {
        'contrast': PanelValue(reading: reading, sent: sent),
      });

  void select(Set<String> ids) =>
      container.read(selectionProvider.notifier).set(ids);

  Map<String, PanelPick> now() => container.read(panelPicksProvider);

  setUp(() {
    container = ProviderContainer.test(
      overrides: [
        protocolServiceProvider.overrideWithValue(FakeProtocolService()),
        panelReaderProvider.overrideWith(_Reader.new),
      ],
    );
    container.listen(workspaceProvider, (_, _) {});
    container.read(workspaceProvider.notifier).setNodes([
      valuesNode('1'),
      valuesNode('2'),
    ]);
    select({'1'});
    container
        .read(commandPanelProvider.notifier)
        .edit((_) => _panelOf([_item, _twin]));
    container.listen(panelPicksProvider, (_, _) {});
    picks = container.read(panelPicksProvider.notifier);
    reading(forty);
  });

  test('a pick is of its item, and the panel is left alone', () {
    final panel = container.read(commandPanelProvider);
    picks.set('1', _item, other);
    expect(now(), {'i': const PanelPick(other)});
    picks.set('1', _twin, const NumberReading(1));
    expect(now().keys, ['i', 'j']);
    reading(const NumberReading(41));
    expect(now()['i'], const PanelPick(other));
    expect(container.read(commandPanelProvider), same(panel));
  });

  test('a pick the projector has is none', () {
    picks.set('1', _item, forty);
    expect(now(), isEmpty);
    picks.set('1', _item, other);
    reading(other);
    expect(now(), isEmpty);
  });

  test('a pick for another projector than the selected one is dropped', () {
    picks.set('2', _item, other);
    expect(now(), isEmpty);
    select({'1', '2'});
    picks.set('1', _item, other);
    expect(now(), isEmpty);
  });

  test('picks go with the selection', () {
    for (final next in [
      {'2'},
      {'1', '2'},
      <String>{},
    ]) {
      select({'1'});
      picks.set('1', _item, other);
      expect(now(), hasLength(1));
      select(next);
      expect(now(), isEmpty, reason: '$next');
      select({'1'});
      expect(now(), isEmpty, reason: '$next and back');
    }
  });

  test('picks go with a projector that is deleted', () {
    picks.set('1', _item, other);
    container.read(workspaceProvider.notifier).setNodes([valuesNode('2')]);
    expect(now(), isEmpty);
  });

  test('a sent pick stays until its outcome is let go', () {
    picks.set('1', _item, other);
    reading(forty, sent: const SentValue(other, SentOutcome.awaited));
    expect(now()['i'], const PanelPick(other, sent: true));
    reading(forty, sent: const SentValue(other, SentOutcome.notTaken));
    expect(now()['i'], const PanelPick(other, sent: true));
    reading(forty);
    expect(now(), isEmpty);
  });

  test('a pick made after one that was sent stays not sent', () {
    picks.set('1', _item, other);
    reading(forty, sent: const SentValue(other, SentOutcome.awaited));
    picks.set('1', _item, const NumberReading(50));
    expect(now()['i'], const PanelPick(NumberReading(50)));
    reading(other);
    expect(now()['i'], const PanelPick(NumberReading(50)));
  });

  test('what is being sent stays whatever is answered meanwhile', () {
    final hold = picks.hold('1', _item, forty);
    expect(now()['i'], const PanelPick(forty));
    reading(const NumberReading(41));
    reading(forty);
    expect(now()['i'], const PanelPick(forty));
    picks.release(hold);
    expect(now(), isEmpty);
  });

  test('two sends under way: the first to end lets nothing go', () {
    final first = picks.hold('1', _item, forty);
    final second = picks.hold('1', _item, forty);
    picks.release(first);
    expect(now(), hasLength(1));
    picks.release(second);
    expect(now(), isEmpty);
    // Twice, or after another selection, is nothing.
    final third = picks.hold('1', _item, forty);
    select({'2'});
    picks
      ..release(third)
      ..release(third);
    expect(now(), isEmpty);
  });

  test('an edit given up puts back what was there', () {
    const fifty = NumberReading(50);
    picks
      ..set('1', _item, other)
      ..beginEdit('1', _item)
      ..set('1', _item, fifty)
      ..giveUpEdit('1', _item);
    expect(now()['i'], const PanelPick(other));
    // It is over: what is chosen then stays.
    picks
      ..set('1', _item, fifty)
      ..giveUpEdit('1', _item);
    expect(now()['i'], const PanelPick(fifty));
    // The same for an edit that was taken.
    picks
      ..beginEdit('1', _item)
      ..set('1', _item, other)
      ..endEdit(_item)
      ..giveUpEdit('1', _item);
    expect(now()['i'], const PanelPick(other));
  });

  test('an edit given up where nothing was picked before leaves no pick', () {
    picks
      ..beginEdit('1', _item)
      ..set('1', _item, other)
      ..giveUpEdit('1', _item);
    expect(now(), isEmpty);
  });

  test('a pick that is done during an edit does not come back with it', () {
    const fifty = NumberReading(50);
    // The projector took it and has moved on since.
    picks
      ..set('1', _item, other)
      ..beginEdit('1', _item)
      ..set('1', _item, fifty);
    reading(forty, sent: const SentValue(other, SentOutcome.awaited));
    reading(other);
    reading(forty);
    picks.giveUpEdit('1', _item);
    expect(now(), isEmpty);
    // Not taken: that is said again.
    picks
      ..set('1', _item, other)
      ..beginEdit('1', _item)
      ..set('1', _item, fifty);
    reading(forty, sent: const SentValue(other, SentOutcome.notTaken));
    picks.giveUpEdit('1', _item);
    expect(now()['i'], const PanelPick(other, sent: true));
  });

  test('an edit ends with the selection', () {
    picks
      ..set('1', _item, other)
      ..beginEdit('1', _item);
    select({'2'});
    picks
      ..giveUpEdit('1', _item)
      ..giveUpEdit('2', _item);
    expect(now(), isEmpty);
  });

  test('a pick goes with its item, and none comes for one that is gone', () {
    picks
      ..set('1', _item, other)
      ..set('1', _twin, other)
      ..beginEdit('1', _item);
    final panel = container.read(commandPanelProvider.notifier);
    panel.edit((_) => _panelOf([_twin]));
    expect(now(), {'j': const PanelPick(other)});
    // The row that went away with its item, and a send that ends late.
    picks
      ..giveUpEdit('1', _item)
      ..set('1', _item, other)
      ..release(picks.hold('1', _item, other));
    expect(now(), {'j': const PanelPick(other)});
    // An item that gets the same id later starts without a pick.
    panel.edit((_) => _panelOf([_item, _twin]));
    expect(now(), {'j': const PanelPick(other)});
  });

  test('answers about another projector say nothing', () {
    picks.set('1', _item, other);
    reading(other, of: '2');
    expect(now()['i'], const PanelPick(other));
  });
}
