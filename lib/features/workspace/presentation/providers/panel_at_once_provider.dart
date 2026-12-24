import 'package:flutter/foundation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../domain/command_panel.dart';
import '../../domain/command_panel_edit.dart';
import '../../domain/latest_queue.dart';
import '../../domain/selection_approval.dart';
import 'command_panel_provider.dart';
import 'selection_provider.dart';
import 'workspace_provider.dart';

part 'panel_at_once_provider.g.dart';

/// The number a row shows while no single projector's value stands behind it,
/// in the steps of its kind. Not [sent], it was only shown.
typedef AtOnceNumber = ({int value, bool sent});

/// What the row of one number that sends at once goes by.
typedef AtOnceRow = ({
  /// Another number for every change of the selection.
  int selection,
  AtOnceNumber? number,

  /// A command of the item is on its way.
  bool sending,
});

@immutable
class PanelAtOnce {
  const PanelAtOnce({
    this.selection = 0,
    this.numbers = const {},
    this.sending = const {},
  });

  final int selection;

  /// By item id, for the present selection alone.
  final Map<String, AtOnceNumber> numbers;

  /// The ids of the items with a command on its way that was pressed for the
  /// present selection.
  final Set<String> sending;

  AtOnceRow of(String itemId) => (
    selection: selection,
    number: numbers[itemId],
    sending: sending.contains(itemId),
  );
}

/// The numbers of the panel that are sent at once, without Set: what they show
/// while several projectors are selected or the value cannot be asked, and
/// their commands on the way.
///
/// Kept here and not by the row: one built anew (another page, the find bar)
/// must not send a second command beside the first, and still shows the number.
/// With one projector selected its number is in `panelPicksProvider`, as with
/// Set.
@Riverpod(keepAlive: true)
class PanelAtOnceNotifier extends _$PanelAtOnceNotifier {
  /// By item id, while a command is on its way.
  final Map<String, LatestQueue<String>> _queues = {};

  /// The selected projectors as [state] knows them, and their project.
  ({int project, Set<String> keys})? _selected;

  @override
  PanelAtOnce build() {
    _selected = _read();
    ref.listen(selectionProvider, (_, _) => _follow());
    // A selected projector can be deleted, come back or move to another
    // address.
    ref.listen(workspaceProvider, (_, _) => _follow());
    return const PanelAtOnce();
  }

  ({int project, Set<String> keys}) _read() {
    final selected = ref.read(selectionProvider);
    return (
      project: ref.read(workspaceProvider.notifier).projectGeneration(),
      keys: {
        if (selected.isNotEmpty)
          for (final n in ref.read(workspaceProvider))
            if (selected.contains(n.id)) projectorKey(n),
      },
    );
  }

  void _follow() {
    final now = _read();
    final before = _selected!;
    if (now.project == before.project && setEquals(now.keys, before.keys)) {
      return;
    }
    _selected = now;
    state = PanelAtOnce(selection: state.selection + 1);
  }

  /// The selection right now. The row on screen can be a frame behind it: a
  /// press on it was then meant for the projectors before.
  int currentSelection() {
    _follow();
    return state.selection;
  }

  bool hasProjectors() {
    _follow();
    return _selected!.keys.isNotEmpty;
  }

  /// Shows [number] on the item [itemId], or nothing, while [selection] is the
  /// present one.
  void show(String itemId, AtOnceNumber? number, {required int selection}) {
    if (!ref.mounted || selection != currentSelection()) return;
    state = PanelAtOnce(
      selection: state.selection,
      numbers: {
        for (final MapEntry(:key, :value) in state.numbers.entries)
          if (key != itemId) key: value,
        itemId: ?number,
      },
      sending: state.sending,
    );
  }

  /// Sends [number] of [item] to [projectors] (their [projectorKey]s by id),
  /// the [selection] at the press, of the [project] that was open then, with
  /// [send], which gets the ids.
  ///
  /// One command of an item is on its way at a time; of those that wait only
  /// the last for the same projectors follows.
  ///
  /// It goes to the projectors it was pressed for, whatever is selected by
  /// then, and is dropped when their project or the item is gone. A projector
  /// that has another address by now is left out.
  Future<void> send(
    PanelItem item,
    int number, {
    required int selection,
    required int project,
    required Map<String, String> projectors,
    required Future<void> Function(Iterable<String> ids) send,
  }) async {
    final workspace = ref.read(workspaceProvider.notifier);
    final panel = ref.read(commandPanelProvider.notifier);
    final queue = _queues.putIfAbsent(item.id, LatestQueue.new);
    if (selection == currentSelection()) _setSending(item.id, on: true);
    try {
      await queue.add((projectors.values.toList()..sort()).join(' '), () async {
        if (!ref.mounted ||
            workspace.projectGeneration() != project ||
            findPanelItem(ref.read(commandPanelProvider), item.id)?.entry !=
                item.entry) {
          return;
        }
        final ids = [
          for (final n in ref.read(workspaceProvider))
            if (projectors[n.id] == projectorKey(n)) n.id,
        ];
        if (ids.isEmpty) return;
        // It is the panel's own number from now on.
        panel.setValue(item.id, number);
        await send(ids);
      });
    } finally {
      if (!queue.isBusy && ref.mounted) {
        _queues.remove(item.id);
        _setSending(item.id, on: false);
      }
    }
  }

  void _setSending(String itemId, {required bool on}) {
    if (state.sending.contains(itemId) == on) return;
    state = PanelAtOnce(
      selection: state.selection,
      numbers: state.numbers,
      sending: {
        for (final id in state.sending)
          if (id != itemId) id,
        if (on) itemId,
      },
    );
  }
}
