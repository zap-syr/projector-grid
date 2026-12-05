/// Pure rules of the row selection in Projector Network Setup and in
/// Add Projectors > Discover: the same clicks, the same header checkbox and
/// the same quick filters in both lists. Rows are named by an id (a MAC, an
/// IP); [order] is the rows as they are on screen, [tickable] the ids that
/// can be ticked at all (a row that cannot is never ticked by anything).
library;

/// What the header checkbox shows.
enum SelectionLevel {
  /// No tickable row is ticked.
  none,

  /// Some are, not all: the dash.
  partial,

  /// Every tickable row is ticked, whatever rows cannot be.
  all,
}

/// The ticked ids and the anchor of the next Shift range (the last plain
/// click), null when there is none.
typedef ListSelection = ({Set<String> selected, String? anchor});

/// Nothing ticked, no anchor.
const ListSelection kNoSelection = (selected: <String>{}, anchor: null);

/// The header checkbox's state: [tickable] rows that are in [selected].
SelectionLevel selectionLevel({
  required Set<String> tickable,
  required Set<String> selected,
}) {
  final ticked = tickable.where(selected.contains).length;
  if (ticked == 0) return SelectionLevel.none;
  return ticked == tickable.length
      ? SelectionLevel.all
      : SelectionLevel.partial;
}

/// A click on the row [clicked].
///
/// Plain ([range] false): toggles it and makes it the anchor. A row that
/// cannot be ticked does nothing.
///
/// Shift ([range] true): from the anchor to the clicked row, every tickable
/// row takes the state the clicked row is about to have (ticked if it is
/// not, else unticked); rows outside the range keep theirs and the anchor
/// stays. With no anchor (or one that is no longer listed) it is a plain
/// click.
ListSelection tapRow({
  required List<String> order,
  required Set<String> tickable,
  required ListSelection current,
  required String clicked,
  required bool range,
}) {
  if (!tickable.contains(clicked)) return current;
  final selected = current.selected;
  final anchor = current.anchor;
  final to = order.indexOf(clicked);
  final from = anchor == null ? -1 : order.indexOf(anchor);
  if (!range || from < 0 || to < 0) {
    final next = Set<String>.of(selected);
    if (!next.remove(clicked)) next.add(clicked);
    return (selected: next, anchor: clicked);
  }
  final on = !selected.contains(clicked);
  final next = Set<String>.of(selected);
  final lo = from < to ? from : to;
  final hi = from < to ? to : from;
  for (var i = lo; i <= hi; i++) {
    final id = order[i];
    if (!tickable.contains(id)) continue;
    on ? next.add(id) : next.remove(id);
  }
  return (selected: next, anchor: anchor);
}

/// The header checkbox's click: nothing ticked ticks every tickable row;
/// a dash or all clears. The anchor goes either way.
ListSelection toggleHeader({
  required Set<String> tickable,
  required Set<String> selected,
}) =>
    selectionLevel(tickable: tickable, selected: selected) ==
        SelectionLevel.none
    ? (selected: Set<String>.of(tickable), anchor: null)
    : kNoSelection;

/// A quick filter: the selection becomes exactly [matching] (never a union
/// with what was ticked), and the anchor goes.
ListSelection applyFilter(Set<String> matching) =>
    (selected: Set<String>.of(matching), anchor: null);

/// The menu entry whose set is exactly the selection, the first when two
/// are; null when nothing is ticked or no set matches. [sets] is in menu
/// order.
K? currentFilter<K>(Map<K, Set<String>> sets, Set<String> selected) {
  if (selected.isEmpty) return null;
  for (final e in sets.entries) {
    if (e.value.length == selected.length && e.value.containsAll(selected)) {
      return e.key;
    }
  }
  return null;
}
