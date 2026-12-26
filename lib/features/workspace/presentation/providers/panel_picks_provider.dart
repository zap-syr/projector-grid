import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../domain/command_library/library_entry.dart';
import '../../domain/command_panel.dart';
import '../../domain/command_panel_edit.dart';
import '../../domain/panel_item_face.dart';
import '../../domain/panel_send.dart';
import '../../domain/panel_values.dart';
import 'command_panel_provider.dart';
import 'panel_reader_provider.dart';
import 'selection_provider.dart';
import 'workspace_provider.dart';

part 'panel_picks_provider.g.dart';

/// What the user picked or typed on the panel for the one selected projector,
/// by item id, while the projector does not have it.
///
/// Only the picks made on the bar are here: they show in place of the
/// projector's value. The panel's own `pick` and `value` are what is stored
/// and what the Web page, OSC and several selected projectors go by; a pick
/// made there changes nothing here.
///
/// A pick goes when the projector has it, when another projector is selected,
/// and, once it was sent, when the reader lets go of what was sent: the item
/// left the screen, or the signal, the input or the power changed. One that was
/// only shown in place of an unknown number ([fill]) goes when that is known.
@Riverpod(keepAlive: true)
class PanelPicksNotifier extends _$PanelPicksNotifier {
  String? _projectorId;

  /// The library entry of each item with a pick.
  final Map<String, String> _entries = {};

  /// The items being edited, each with the pick it had before; null for none.
  final Map<String, PanelPick?> _before = {};

  /// The sends that are under way, their questions included, each with its
  /// item. What such an item shows stays as it is.
  final Map<Object, String> _holds = {};

  @override
  Map<String, PanelPick> build() {
    _projectorId = _selected();
    ref.listen(selectionProvider, (_, _) => _onSelection());
    // A selected projector can be deleted or come back.
    ref.listen(workspaceProvider, (_, _) => _onSelection());
    ref.listen(panelReaderProvider, (_, _) => _reconcile());
    ref.listen(commandPanelProvider, (_, _) => _onPanel());
    return const {};
  }

  /// Items can go: deleted, or with the whole panel. So can the option that was
  /// picked, when the item no longer offers it.
  void _onPanel() {
    if (_entries.isEmpty) return;
    final items = {
      for (final i in ref.read(commandPanelProvider).items) i.id: i,
    };
    _before.removeWhere((id, _) => !items.containsKey(id));
    _reconcile({
      for (final MapEntry(key: id, value: pick) in state.entries)
        if (items[id] case final item?)
          if (_holds.containsValue(id) || _offers(item, pick.value)) id: pick,
    });
  }

  static bool _offers(PanelItem item, PanelReading value) =>
      switch ((item.libraryEntry?.kind, value)) {
        (final ChoiceKind kind, OptionReading(:final option)) => shownOptions(
          item,
          kind,
        ).contains(option),
        _ => true,
      };

  String? _selected() {
    final selected = ref.read(selectionProvider);
    if (selected.isEmpty) return null;
    final ids = [
      for (final n in ref.read(workspaceProvider))
        if (selected.contains(n.id)) n.id,
    ];
    return ids.length == 1 ? ids.single : null;
  }

  void _onSelection() {
    final id = _selected();
    if (id == _projectorId) return;
    _projectorId = id;
    _entries.clear();
    _before.clear();
    _holds.clear();
    if (state.isNotEmpty) state = const {};
  }

  /// The user chose [value] for [item] while the projector [projectorId] was
  /// the one selected. Another one by now: the choice was not for it.
  void set(String projectorId, PanelItem item, PanelReading value) =>
      _put(projectorId, item, PanelPick(value));

  /// [item] shows [value] until the projector [projectorId] says which number
  /// it has.
  void fill(String projectorId, PanelItem item, PanelReading value) =>
      _put(projectorId, item, PanelPick(value, filler: true));

  /// Drops the picks of the items [ids], and those from before their edits.
  void drop(Set<String> ids) {
    _before.removeWhere((id, _) => ids.contains(id));
    _reconcile({
      for (final MapEntry(key: id, value: pick) in state.entries)
        if (!ids.contains(id)) id: pick,
    });
  }

  void _put(String projectorId, PanelItem item, PanelPick? pick) {
    // A row that goes away reports its number after the frame, also when it
    // goes with its item.
    if (!ref.mounted ||
        projectorId != _projectorId ||
        findPanelItem(ref.read(commandPanelProvider), item.id) == null) {
      return;
    }
    _entries[item.id] = item.entry!;
    final picks = {...state};
    if (pick == null) {
      picks.remove(item.id);
    } else {
      picks[item.id] = pick;
    }
    _reconcile(picks);
  }

  /// The user starts to change [item], step by step: until [endEdit] the pick
  /// from before is kept beside the new ones. It goes when it would have gone
  /// without the edit, so [giveUpEdit] never brings back a pick that is done.
  void beginEdit(String projectorId, PanelItem item) {
    if (projectorId != _projectorId) return;
    _entries[item.id] = item.entry!;
    _before[item.id] = state[item.id];
  }

  /// The change of [item] is taken.
  void endEdit(PanelItem item) => _before.remove(item.id);

  /// [item] is as if the edit had never begun.
  void giveUpEdit(String projectorId, PanelItem item) {
    if (projectorId != _projectorId || !_before.containsKey(item.id)) return;
    _put(projectorId, item, _before.remove(item.id));
  }

  /// [value] of [item] is being sent, or asked about: it stays on the control
  /// whatever the projector answers meanwhile, until [release] of the returned
  /// token.
  Object hold(String projectorId, PanelItem item, PanelReading value) {
    final token = Object();
    // The selection can have changed right before this.
    _onSelection();
    if (projectorId != _projectorId) return token;
    _holds[token] = item.id;
    final pick = state[item.id];
    if (pick?.value != value || pick!.filler) set(projectorId, item, value);
    return token;
  }

  void release(Object token) {
    if (_holds.remove(token) != null && ref.mounted) _reconcile();
  }

  /// What [pick] of the item [id] is by now: marked once it was sent, null
  /// when it is done.
  PanelPick? _now(String id, PanelPick pick) {
    final readings = ref.read(panelReaderProvider);
    final value = readings.projectorId == _projectorId
        ? readings.values[_entries[id]]
        : null;
    if (pick.filler) return value?.reading is NumberReading ? null : pick;
    final sent = value?.sent?.value == pick.value;
    if (!_holds.containsValue(id) &&
        (panelPickIsCurrent(value, pick) || pick.sent && !sent)) {
      return null;
    }
    return sent ? PanelPick(pick.value, sent: true) : pick;
  }

  /// Marks the picks of [picks] that were sent and drops those that are done.
  void _reconcile([Map<String, PanelPick>? picks]) {
    final all = picks ?? state;
    if (all.isEmpty && state.isEmpty && _before.isEmpty) return;
    _before.updateAll((id, pick) => pick == null ? null : _now(id, pick));
    final next = <String, PanelPick>{
      for (final MapEntry(key: id, value: pick) in all.entries)
        id: ?_now(id, pick),
    };
    _entries.removeWhere(
      (id, _) => !next.containsKey(id) && !_before.containsKey(id),
    );
    if (next.length == state.length &&
        next.entries.every((e) => state[e.key] == e.value)) {
      return;
    }
    state = next;
  }
}
