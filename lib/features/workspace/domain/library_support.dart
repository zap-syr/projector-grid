/// What the Command Library says about an entry against the open project and
/// the panel: pure, so the lines are tested without a widget.
library;

import 'command_library/library_entry.dart';
import 'command_panel.dart';
import 'projector_series.dart';

/// The Library's view of one entry against the models of the open project.
/// A model that is not in the series table counts as supported, so only a
/// known model can make an entry "not supported".
class LibrarySupport {
  const LibrarySupport._({
    required this.total,
    required this.supported,
    required this.known,
    required this.notOn,
  });

  /// [models] are the model names of the project's projectors, one per
  /// projector.
  factory LibrarySupport.of(LibraryEntry entry, Iterable<String> models) {
    final all = models.toList();
    final missing = <String, int>{};
    for (final m in all) {
      if (!entrySupportsModel(entry, m)) {
        final name = libraryModelLabel(m);
        missing[name] = (missing[name] ?? 0) + 1;
      }
    }
    return LibrarySupport._(
      total: all.length,
      supported: supportCount(entry, all),
      known: all.any((m) => seriesOf(m) != null),
      notOn: [for (final e in missing.entries) (e.key, e.value)],
    );
  }

  /// Projectors in the project.
  final int total;

  /// Projectors that list the entry.
  final int supported;

  /// At least one projector's model is in the series table. Without one there
  /// is nothing to compare, so no badge and no line is shown.
  final bool known;

  /// The models that do not list the entry, with how many projectors each
  /// stands for, in the order they appear in the project.
  final List<(String, int)> notOn;

  /// The badge and the project line are shown.
  bool get hasBadge => total > 0 && known;

  /// No projector of the project lists the entry: the switch hides it.
  bool get hiddenBySwitch => known && supported == 0;

  bool get isAll => supported == total;

  /// `All 12` or `8 of 12`; null when there is nothing to compare.
  String? get badge => !hasBadge
      ? null
      : isAll
      ? 'All $total'
      : '$supported of $total';

  /// `All 12 projectors in this project` or `8 of 12 projectors in this
  /// project`; null when there is nothing to compare.
  String? get projectLine {
    if (!hasBadge) return null;
    final unit = total == 1 ? 'projector' : 'projectors';
    return isAll
        ? 'All $total $unit in this project'
        : '$supported of $total $unit in this project';
  }

  /// `Not on RZ970 (4 projectors)`, the models joined by commas; null when
  /// every projector lists the entry.
  String? get notOnLine {
    if (!hasBadge || notOn.isEmpty) return null;
    return 'Not on ${[for (final (m, n) in notOn) '$m ($n ${n == 1 ? 'projector' : 'projectors'})'].join(', ')}';
  }
}

/// A model as the Library names it: the `PT-` the projector answers with is
/// left off, as on the cards.
String libraryModelLabel(String model) {
  final text = model.trim();
  return text.toUpperCase().startsWith('PT-') ? text.substring(3) : text;
}

/// Where the panel already shows [entryId], as `Page / Card` in panel order.
List<String> entryPlacements(CommandPanel panel, String entryId) => [
  for (final p in panel.pages)
    for (final c in p.cards)
      if (c.items.any((i) => i.entry == entryId)) '${p.name} / ${c.title}',
];

/// The ids of the Library entries any card of the panel holds.
Set<String> entryIdsOnPanel(CommandPanel panel) => {
  for (final p in panel.pages)
    for (final c in p.cards)
      for (final i in c.items)
        if (i.entry != null) i.entry!,
};

/// The card the Library adds to: one page and, when the page has a card, the
/// card; a page without one means `Add to panel` asks for a new card first.
class LibraryTarget {
  const LibraryTarget(this.pageId, this.cardId);

  final String pageId;
  final String? cardId;

  @override
  bool operator ==(Object other) =>
      other is LibraryTarget &&
      other.pageId == pageId &&
      other.cardId == cardId;

  @override
  int get hashCode => Object.hash(pageId, cardId);
}

/// The target the dialog opens on: the card [cardId] when the panel has it,
/// else the first card of the shown page (and no card when it has none).
LibraryTarget defaultLibraryTarget(CommandPanel panel, {String? cardId}) {
  if (cardId != null) {
    for (final p in panel.pages) {
      if (p.cards.any((c) => c.id == cardId)) {
        return LibraryTarget(p.id, cardId);
      }
    }
  }
  final page = panel.currentPage;
  return LibraryTarget(
    page.id,
    page.cards.isEmpty ? null : page.cards.first.id,
  );
}

/// Whether the panel still has the target's page and card; a target that
/// went away (a card deleted from another window of the app) falls back to
/// [defaultLibraryTarget].
LibraryTarget validLibraryTarget(CommandPanel panel, LibraryTarget target) {
  final page = panel.pages.where((p) => p.id == target.pageId).firstOrNull;
  if (page == null) return defaultLibraryTarget(panel);
  final cardId = target.cardId;
  if (cardId != null && !page.cards.any((c) => c.id == cardId)) {
    return LibraryTarget(page.id, page.cards.firstOrNull?.id);
  }
  return target;
}

/// The page and card names of [target] as `Show / Picture`; a page without
/// cards reads `Show / New card...`, which is what adding to it does.
String libraryTargetLabel(CommandPanel panel, LibraryTarget target) {
  final page = panel.pages.firstWhere((p) => p.id == target.pageId);
  final card = page.cards.where((c) => c.id == target.cardId).firstOrNull;
  return '${page.name} / ${card?.title ?? 'New card...'}';
}
