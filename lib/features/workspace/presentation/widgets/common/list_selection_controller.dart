import '../../../domain/list_selection.dart' as rules;
import '../network_setup/press_lock.dart';

/// The ticked rows and the Shift anchor of one list (Network Setup's table,
/// Discover's results), changed through the rules in
/// `domain/list_selection.dart`. A plain object: the owner calls its methods
/// inside `setState`.
///
/// Three double-click guards live here because the controls that cause them
/// do: the header checkbox changes what it does on the first click (select
/// all, then clear), a menu pick closes the menu so the second click of a
/// double click lands on the row under it, and a row click toggles, so the
/// second click of a double click (a Shift one would untick the whole range)
/// must not.
class ListSelectionController {
  var _value = rules.kNoSelection;
  final _headerLock = PressLock();
  final _pickLock = PressLock();
  final _rowLock = PressLock();
  String? _lastClickedId;

  // Set by every user change that really ran, cleared by [reset]. Rows that
  // arrive later ([addFound]) then stay unticked, so a Clear or a filter keeps
  // meaning what it said.
  var _userChanged = false;

  Set<String> get selected => _value.selected;
  String? get anchor => _value.anchor;

  /// A click or Space on a row; [range] for Shift. A second click on the
  /// same row inside the double-click interval does nothing, [byKey] presses
  /// (Space, Enter) are never held back.
  void tap({
    required List<String> order,
    required Set<String> tickable,
    required String id,
    required bool range,
    bool byKey = false,
  }) {
    if (_pickLock.locked) return;
    if (!byKey) {
      if (_rowLock.locked && _lastClickedId == id) return;
      _lastClickedId = id;
      _rowLock.lock();
    }
    _value = rules.tapRow(
      order: order,
      tickable: tickable,
      current: _value,
      clicked: id,
      range: range,
    );
    // A click on a row that cannot be ticked changed nothing.
    if (tickable.contains(id)) _userChanged = true;
  }

  /// The header checkbox's click.
  void toggleHeader(Set<String> tickable) {
    if (_headerLock.locked) return;
    _headerLock.lock();
    _userChanged = true;
    _value = rules.toggleHeader(tickable: tickable, selected: selected);
  }

  /// A quick filter or Select all: the selection becomes [matching].
  /// [fromMenu] is false for a shortcut that is not a menu line (the amber
  /// chip), which has no menu closing under the pointer.
  void pick(Set<String> matching, {bool fromMenu = true}) {
    if (fromMenu) _pickLock.lock();
    _userChanged = true;
    _value = rules.applyFilter(matching);
  }

  /// Ctrl+A (Cmd+A): every tickable row, no lock (no menu closed under the
  /// pointer).
  void selectAll(Set<String> tickable) {
    _userChanged = true;
    _value = rules.applyFilter(tickable);
  }

  /// The menu's Clear selection.
  void clear() {
    _pickLock.lock();
    _userChanged = true;
    _value = rules.kNoSelection;
  }

  /// A rescan: nothing ticked, no anchor, and the user has changed nothing yet.
  void reset() {
    _userChanged = false;
    _value = rules.kNoSelection;
  }

  /// Ticks [id], a row a scan has just found, without touching the anchor.
  /// Only while the user has not changed the selection since the last
  /// [reset]: after that a found row comes in unticked.
  void addFound(String id) {
    if (_userChanged) return;
    _value = (selected: {..._value.selected, id}, anchor: _value.anchor);
  }

  /// Unticks [ids] (units that went into the project); the anchor stays.
  void removeAll(Iterable<String> ids) {
    final next = Set<String>.of(_value.selected)..removeAll(ids);
    _value = (selected: next, anchor: _value.anchor);
  }

  void dispose() {
    _headerLock.dispose();
    _pickLock.dispose();
    _rowLock.dispose();
  }
}
