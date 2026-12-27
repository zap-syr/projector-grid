/// Which of the selected projectors a panel item reaches, and what the panel
/// says about the others. Pure: the line under an item, the state of its
/// controls, the question and the send all ask [projectorTakes].
library;

import 'package:flutter/foundation.dart';

import 'command_library/library_entry.dart';
import 'command_panel.dart';
import 'panel_send.dart';
import 'projector_series.dart';

/// Whether a command of [entry] goes to the projector named [model]: its
/// series has the entry and, for a Choice, [option], listed or as one it may
/// work on (`maySeries`). A model that is not in the series table takes
/// everything: "not checked" is never "unsupported".
///
/// With `maySeries` the answer differs from [entrySupportsModel]: the Library
/// tells what is listed for a model, this decides what is not sent.
bool projectorTakes(LibraryEntry entry, String model, [LibraryOption? option]) {
  final series = seriesOf(model);
  if (series == null) return true;
  return (entry.supportsSeries(series) || entry.maySeries.contains(series)) &&
      (option == null ||
          option.supportsSeries(series) ||
          option.maySeries.contains(series));
}

/// A selected projector as the panel's items see it.
typedef PanelTarget = ({String id, String model, String address});

/// The selected projectors in workspace order, equal while their ids, models
/// and addresses are.
@immutable
class PanelTargets {
  const PanelTargets(this.list);

  final List<PanelTarget> list;

  /// The id of the only selected projector, whose values the panel shows; null
  /// with none or several.
  String? get single => list.length == 1 ? list.single.id : null;

  @override
  bool operator ==(Object other) =>
      other is PanelTargets && listEquals(other.list, list);

  @override
  int get hashCode => Object.hashAll(list);
}

/// How many projectors a tooltip names before it counts the rest.
const int kPanelSkippedListed = 10;

/// The line under an item and what its tooltip lists.
@immutable
class PanelSupportNote {
  const PanelSupportNote({
    required this.line,
    required this.heading,
    required this.listed,
    this.more = 0,
  });

  /// The note of an item [skipped] of [selected] projectors do not take.
  factory PanelSupportNote.notSupported(
    List<PanelTarget> skipped,
    int selected,
  ) {
    final all = skipped.length == selected;
    return PanelSupportNote._capped(
      line: !all
          ? 'Not supported by ${skipped.length} of $selected projectors'
          : selected == 1
          ? 'Not supported by the selected projector'
          : 'Not supported by the selected projectors',
      heading: all
          ? 'Skipped on:'
          : 'Sent to ${selected - skipped.length}; skipped on:',
      skipped: skipped,
    );
  }

  /// The note of a scheduled task whose target is [reached] projectors, of
  /// which [skipped] do not take its command: nothing is selected there.
  factory PanelSupportNote.taskNotSupported(
    List<PanelTarget> skipped,
    int reached,
  ) => skipped.length < reached
      ? PanelSupportNote.notSupported(skipped, reached)
      : PanelSupportNote._capped(
          line: reached == 1
              ? 'Not supported by the projector'
              : 'Not supported by any of $reached projectors',
          heading: 'Skipped on:',
          skipped: skipped,
        );

  /// The note of buttons that every projector has, while [lacking] of
  /// [selected] miss some of them.
  factory PanelSupportNote.someOptions(
    List<PanelTarget> lacking,
    int selected,
  ) => PanelSupportNote._capped(
    line: lacking.length < selected
        ? 'Some options not on ${lacking.length} of $selected projectors'
        : selected == 1
        ? 'Some options not on the selected projector'
        : 'Some options not on the selected projectors',
    heading: 'Some options skipped on:',
    skipped: lacking,
  );

  factory PanelSupportNote._capped({
    required String line,
    required String heading,
    required List<PanelTarget> skipped,
  }) => PanelSupportNote(
    line: line,
    heading: heading,
    listed: skipped.take(kPanelSkippedListed).toList(),
    more: skipped.length > kPanelSkippedListed
        ? skipped.length - kPanelSkippedListed
        : 0,
  );

  final String line;

  /// The tooltip's first line, above the projectors.
  final String heading;

  /// The first [kPanelSkippedListed] projectors, in workspace order.
  final List<PanelTarget> listed;

  /// How many more there are.
  final int more;

  @override
  bool operator ==(Object other) =>
      other is PanelSupportNote &&
      other.line == line &&
      other.heading == heading &&
      other.more == more &&
      listEquals(other.listed, listed);

  @override
  int get hashCode => Object.hash(line, heading, more, Object.hashAll(listed));
}

/// How a panel item stands with the selected projectors.
@immutable
class PanelItemSupport {
  const PanelItemSupport({
    this.note,
    this.disabled = false,
    this.deadOptions = const {},
  });

  /// Every projector takes the item, or there is nothing to check.
  static const supported = PanelItemSupport();

  /// Null while every selected projector takes what the item would send.
  final PanelSupportNote? note;

  /// No selected projector has the entry, or takes any of the offered options:
  /// the whole control is disabled and its label dims.
  final bool disabled;

  /// The ids of the options no selected projector takes.
  final Set<String> deadOptions;

  @override
  bool operator ==(Object other) =>
      other is PanelItemSupport &&
      other.note == note &&
      other.disabled == disabled &&
      setEquals(other.deadOptions, deadOptions);

  @override
  int get hashCode =>
      Object.hash(note, disabled, Object.hashAllUnordered(deadOptions));
}

/// The items of [page] whose controls are on the bar: those of its open cards,
/// in the order of the page.
List<PanelItem> openItemsOf(PanelPage page) => [
  for (final c in page.cards)
    if (!c.collapsed) ...c.items,
];

/// The option a dropdown shows: the stored pick while the item offers it, else
/// the first offered one that some selected projector takes (the first of all
/// when none does).
LibraryOption panelPickedOption(
  PanelItem item,
  ChoiceKind kind,
  Set<String> deadOptions,
) {
  final offered = shownOptions(item, kind);
  return offered.firstWhere(
    (o) => o.id == item.pick,
    orElse: () => offered.firstWhere(
      (o) => !deadOptions.contains(o.id),
      orElse: () => offered.first,
    ),
  );
}

/// How [item] stands with [targets]. A raw item and an item of an entry this
/// version does not have are never checked.
PanelItemSupport panelItemSupport(PanelItem item, PanelTargets targets) {
  final entry = item.libraryEntry;
  final selected = targets.list;
  if (entry == null || selected.isEmpty) return PanelItemSupport.supported;

  List<PanelTarget> without([LibraryOption? option]) => [
    for (final t in selected)
      if (!projectorTakes(entry, t.model, option)) t,
  ];
  PanelSupportNote? noteOf(List<PanelTarget> skipped) => skipped.isEmpty
      ? null
      : PanelSupportNote.notSupported(skipped, selected.length);

  final lacking = without();
  final disabled = lacking.length == selected.length;
  final kind = entry.kind;
  if (kind is! ChoiceKind) {
    return PanelItemSupport(note: noteOf(lacking), disabled: disabled);
  }

  final shown = shownOptions(item, kind);
  final dead = {
    for (final o in shown)
      if (without(o).length == selected.length) o.id,
  };
  // With no button or listed option left that works, nothing of the item
  // reaches anyone: the same answer as for a missing entry, not "some
  // options".
  if (dead.length == shown.length) {
    return PanelItemSupport(
      note: noteOf(selected),
      disabled: true,
      deadOptions: dead,
    );
  }
  if (effectivePanelShow(item, kind) == PanelShow.dropdown) {
    // The line is about what the send button would send.
    return PanelItemSupport(
      note: noteOf(without(panelPickedOption(item, kind, dead))),
      disabled: disabled,
      deadOptions: dead,
    );
  }
  var note = noteOf(lacking);
  if (note == null) {
    final some = [
      for (final t in selected)
        if (shown.any((o) => !projectorTakes(entry, t.model, o))) t,
    ];
    if (some.isNotEmpty) {
      note = PanelSupportNote.someOptions(some, selected.length);
    }
  }
  return PanelItemSupport(note: note, disabled: disabled, deadOptions: dead);
}
