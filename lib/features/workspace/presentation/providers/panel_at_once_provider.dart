import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../domain/command_library/library_catalog.dart';
import '../../domain/command_library/library_entry.dart';
import '../../domain/command_panel.dart';
import '../../domain/command_panel_edit.dart';
import '../../domain/latest_queue.dart';
import '../../domain/panel_send.dart';
import '../../domain/panel_values.dart';
import '../../domain/selection_approval.dart';
import 'command_panel_provider.dart';
import 'panel_picks_provider.dart';
import 'selection_provider.dart';
import 'workspace_provider.dart';

part 'panel_at_once_provider.g.dart';

/// The number a row shows while no single projector's value stands behind it,
/// in the steps of its kind. Not [sent], it was only shown, or no projector got
/// it.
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
    this.reached = const {},
    this.sending = const {},
  });

  final int selection;

  /// What the items show, by id, for the present selection alone.
  final Map<String, int> numbers;

  /// The number that was sent last of each item, when a projector of that
  /// selection got it.
  final Map<String, int> reached;

  /// The ids of the items with a command on its way that was pressed for the
  /// present selection.
  final Set<String> sending;

  AtOnceRow of(String itemId) => (
    selection: selection,
    number: switch (numbers[itemId]) {
      final value? => (
        value: value,
        sent: sending.contains(itemId) || reached[itemId] == value,
      ),
      null => null,
    },
    sending: sending.contains(itemId),
  );
}

/// The selected projectors (their [projectorKey]s) and their project.
typedef _Selected = ({int project, Set<String> keys});

/// A number on its way, or waiting for the one before it.
class _Underway {
  _Underway(this.item, this.number, this.selected, this.projectorId);

  final PanelItem item;
  final int number;

  /// What it was pressed for.
  final _Selected selected;

  /// The projector whose value the row showed, or null.
  final String? projectorId;

  /// Keeps the number on the row once its projector is selected again.
  Object? hold;

  /// The ids of the projectors it went out to.
  Set<String> to = const {};
}

/// The number a projector got, with the command that carried it: null when it
/// came from elsewhere.
typedef _Got = ({int number, _Underway? from});

/// What happens to one library entry while commands of it are on their way.
class _Run {
  /// What each projector got last, by projector id.
  final Map<String, _Got> last = {};

  /// What went out, in that order: one command behind the other.
  final List<_Underway> sent = [];

  /// How many of [sent] each projector is past, by projector id.
  final Map<String, int> _past = {};

  /// A projector got [number]. It is the next own command to it with that
  /// number: one it is past already cannot report again, so the same number
  /// after a later one came from elsewhere.
  _Got got(String projectorId, int number) {
    final at = sent.indexWhere(
      (u) => u.number == number && u.to.contains(projectorId),
      _past[projectorId] ?? 0,
    );
    if (at >= 0) _past[projectorId] = at + 1;
    return last[projectorId] = (number: number, from: at < 0 ? null : sent[at]);
  }
}

/// The numbers of the panel that are sent at once, without Set: what they show
/// while several projectors are selected or the value cannot be asked, and
/// their commands on the way.
///
/// Kept here and not by the row: one built anew (another page, the find bar)
/// must not send a second command beside the first, and still shows the number.
/// With one projector selected its number is in `panelPicksProvider`, as with
/// Set.
///
/// A sent number is let go once another number of its entry gets through to a
/// selected projector, from whatever source; the earlier numbers the item sent
/// for the same selection are none.
@Riverpod(keepAlive: true)
class PanelAtOnceNotifier extends _$PanelAtOnceNotifier {
  /// A projector that does not answer is given up after 14.2 s: 4 s for the
  /// connection, 5 s for each of two replies, 0.2 s for the close. The web page
  /// has the same limit.
  static const _longestSend = Duration(seconds: 20);

  /// By library entry, while a command is on its way: two items of one entry
  /// send the same command.
  final Map<String, LatestQueue<String>> _queues = {};

  final List<_Underway> _underway = [];

  /// By library entry, while a command of it is on its way: an item is judged
  /// by it once its own numbers are through.
  final Map<String, _Run> _runs = {};

  /// Set while [_runs] waits for the reports of the commands that are through.
  Timer? _judging;

  /// The selected projectors as [state] knows them.
  _Selected? _selected;

  @override
  PanelAtOnce build() {
    _selected = _read();
    ref.listen(selectionProvider, (_, _) => _follow());
    // A selected projector can be deleted, come back or move to another
    // address.
    ref.listen(workspaceProvider, (_, _) => _follow());
    final commands = ref
        .read(workspaceProvider.notifier)
        .commandsSent
        .listen(_onCommand);
    ref.onDispose(commands.cancel);
    ref.onDispose(() => _judging?.cancel());
    return const PanelAtOnce();
  }

  Set<String> _selectedIds() => {
    for (final n in ref.read(workspaceProvider))
      if (_selected!.keys.contains(projectorKey(n))) n.id,
  };

  /// A command got through to a projector.
  void _onCommand(({String nodeId, String cmd}) sent) {
    _Underway? from;
    for (final MapEntry(key: entry, value: run) in _runs.entries) {
      final kind = libraryEntryById(entry)!.kind as ValueKind;
      if (kind.numberIn(sent.cmd) case final number?) {
        from = run.got(sent.nodeId, number).from;
      }
    }
    if (state.reached.isEmpty) return;
    _follow();
    if (!_selectedIds().contains(sent.nodeId)) return;
    final panel = ref.read(commandPanelProvider);
    _letGo({
      for (final MapEntry(key: id, value: number) in state.reached.entries)
        // One with a number on its way waits for it, see [_end].
        if (!state.sending.contains(id))
          if (findPanelItem(panel, id) case final item?)
            if (item.libraryEntry?.kind case final ValueKind kind)
              if (kind.numberIn(sent.cmd) case final other?
                  when _isForeign((number: other, from: from), id, number))
                id,
    });
  }

  /// Whether [got] is another number than the [shown] one of the item [id], and
  /// not one the item sent for the present selection itself.
  bool _isForeign(_Got got, String id, int shown) {
    if (got.number == shown) return false;
    final from = got.from;
    return from == null || from.item.id != id || !_isSelected(from.selected);
  }

  /// The items [ids] no longer show the number that was sent: another one has
  /// replaced it. A number that is only shown stays.
  void _letGo(Set<String> ids) {
    if (ids.isEmpty) return;
    _set(
      {
        for (final MapEntry(:key, :value) in state.numbers.entries)
          if (!ids.contains(key) || state.reached[key] != value) key: value,
      },
      reached: {
        for (final MapEntry(:key, :value) in state.reached.entries)
          if (!ids.contains(key)) key: value,
      },
    );
  }

  _Selected _read() {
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

  bool _isSelected(_Selected s) =>
      s.project == _selected!.project && setEquals(s.keys, _selected!.keys);

  void _follow() {
    final now = _read();
    if (_isSelected(now)) return;
    _selected = now;
    // What is still on its way for these projectors shows again.
    final back = [
      for (final u in _underway)
        if (_isSelected(u.selected)) u,
    ];
    state = PanelAtOnce(
      selection: state.selection + 1,
      numbers: _numbersOf(back),
      sending: {for (final u in back) u.item.id},
    );
    // The one projector may be the same card at another address.
    ref.read(panelPicksProvider.notifier).drop({
      for (final item in ref.read(commandPanelProvider).items)
        if (effectivePanelSend(item) == PanelSend.atOnce) item.id,
    });
    back.forEach(_hold);
  }

  static Map<String, int> _numbersOf(Iterable<_Underway> underway) => {
    for (final u in underway)
      if (u.projectorId == null) u.item.id: u.number,
  };

  /// The number stays on the row of its one projector until it is through.
  void _hold(_Underway u) {
    final picks = ref.read(panelPicksProvider.notifier);
    if (u.hold case final hold?) picks.release(hold);
    if (u.projectorId case final id?) {
      u.hold = picks.hold(id, u.item, NumberReading(u.number));
    }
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
  void show(String itemId, int? number, {required int selection}) {
    if (!ref.mounted || selection != currentSelection()) return;
    _set({
      for (final MapEntry(:key, :value) in state.numbers.entries)
        if (key != itemId) key: value,
      itemId: ?number,
    });
  }

  void _set(Map<String, int> numbers, {Map<String, int>? reached}) =>
      state = PanelAtOnce(
        selection: state.selection,
        numbers: numbers,
        reached: reached ?? state.reached,
        sending: {
          for (final u in _underway)
            if (_isSelected(u.selected)) u.item.id,
        },
      );

  /// Sends [number] of [item] to [projectors] (their [projectorKey]s by id),
  /// the ones selected at the press, of the [project] that was open then, with
  /// [send], which gets the ids and says whether any of them got it.
  /// [projectorId] is the one whose value the row shows, or null.
  ///
  /// The row shows it as sent from now on, and as not sent if none got it.
  ///
  /// One command of an entry is on its way at a time; of those that wait only
  /// the last for the same projectors follows.
  ///
  /// It goes to the projectors it was pressed for, whatever is selected by
  /// then, and is dropped when their project or the item is gone, or when it
  /// waited for longer than the one before it can need ([_longestSend]). A
  /// projector that has another address by now is left out.
  Future<void> send(
    PanelItem item,
    int number, {
    required int project,
    required Map<String, String> projectors,
    required String? projectorId,
    required Future<bool> Function(Iterable<String> ids) send,
  }) async {
    final workspace = ref.read(workspaceProvider.notifier);
    final panel = ref.read(commandPanelProvider.notifier);
    final entry = item.entry!;
    final queue = _queues.putIfAbsent(entry, LatestQueue.new);
    _runs.putIfAbsent(entry, _Run.new);
    final pressed = _Underway(item, number, (
      project: project,
      keys: projectors.values.toSet(),
    ), projectorId);
    _follow();
    _underway.add(pressed);
    // Else others were selected while it was asked about.
    if (_isSelected(pressed.selected)) {
      _set({
        ...state.numbers,
        ..._numbersOf([pressed]),
      });
      _hold(pressed);
    }
    // The time of day, which goes on while the computer sleeps.
    final since = clock.now();
    final within =
        _longestSend *
        (projectors.length / WorkspaceNotifier.networkBatchSize).ceil();
    var got = false;
    try {
      await queue.add((projectors.values.toList()..sort()).join(' '), () async {
        if (!ref.mounted ||
            clock.now().difference(since) > within ||
            workspace.projectGeneration() != project ||
            findPanelItem(ref.read(commandPanelProvider), item.id)?.entry !=
                entry) {
          return;
        }
        final ids = [
          for (final n in ref.read(workspaceProvider))
            if (projectors[n.id] == projectorKey(n)) n.id,
        ];
        if (ids.isEmpty) return;
        // It is the panel's own number from now on.
        panel.setValue(item.id, number);
        _runs[entry]!.sent.add(pressed..to = ids.toSet());
        got = await send(ids);
      });
    } finally {
      _underway.remove(pressed);
      if (!queue.isBusy) _queues.remove(entry);
      if (ref.mounted) _end(pressed, got: got);
    }
  }

  void _end(_Underway pressed, {required bool got}) {
    _follow();
    final reached = {...state.reached};
    if (_isSelected(pressed.selected)) {
      if (got) {
        reached[pressed.item.id] = pressed.number;
      } else {
        reached.remove(pressed.item.id);
      }
    }
    _set(state.numbers, reached: reached);
    if (pressed.hold case final hold?) {
      ref.read(panelPicksProvider.notifier).release(hold);
    }
    // The reports of the last commands can still be on their way; they are all
    // in before a timer fires.
    if (_replaced().isNotEmpty) {
      _judging ??= Timer(Duration.zero, _judge);
    } else if (_judging == null) {
      _forget();
    }
  }

  /// The items with nothing on their way of which a selected projector got a
  /// foreign number last.
  Set<String> _replaced() {
    final panel = ref.read(commandPanelProvider);
    final selected = _selectedIds();
    return {
      for (final MapEntry(key: id, value: number) in state.reached.entries)
        if (!state.sending.contains(id))
          if (_runs[findPanelItem(panel, id)?.entry]?.last case final last?)
            if (selected.any(
              (n) => switch (last[n]) {
                final got? => _isForeign(got, id, number),
                null => false,
              },
            ))
              id,
    };
  }

  void _judge() {
    _judging = null;
    _follow();
    _letGo(_replaced());
    _forget();
  }

  void _forget() =>
      _runs.removeWhere((entry, _) => !_queues.containsKey(entry));
}
