/// The panel's find bar: which items a query finds across every page. Pure,
/// so the rules are tested without a widget, and the results view and the
/// count read the same list.
library;

import 'command_panel.dart';
import 'library_search.dart' show libraryQueryWords;

/// The matches inside one card of one page.
class PanelSearchResult {
  const PanelSearchResult({
    required this.page,
    required this.card,
    required this.items,
  });

  final PanelPage page;
  final PanelCard card;

  /// The items to show: all of the card's when its title with its page's name
  /// finds the query alone, else only the matching ones. Never empty.
  final List<PanelItem> items;
}

/// The words of a find bar query: lower case, split on white space. Empty
/// while the query holds only spaces, which is when the bar filters nothing.
List<String> panelSearchWords(String query) => libraryQueryWords(query);

/// The name an item is shown and found under: a raw item's own name (never
/// its command string), else the label set on the panel, else the entry's.
String panelItemName(PanelItem item) {
  final raw = item.raw;
  if (raw != null) return raw.name;
  final label = item.label ?? item.libraryEntry?.name;
  if (label != null) return label;
  final saved = item.unknownJson?['label'];
  return saved is String && saved.isNotEmpty ? saved : item.entry ?? '';
}

/// The results of [query], in page order then card order, each card with the
/// items it shows. An item matches when every word of the query is found in
/// its name, its card's title or its page's name taken together, so a card
/// that the title and the page name find alone shows all its items, folded or
/// not, and any other card only the items that match. A card with no item
/// that matches, or with no items at all, is left out. A query of spaces
/// filters nothing: every card comes back whole.
List<PanelSearchResult> searchPanel(CommandPanel panel, String query) {
  final words = panelSearchWords(query);
  final results = <PanelSearchResult>[];
  for (final page in panel.pages) {
    for (final card in page.cards) {
      final cardText = '${page.name} ${card.title}'.toLowerCase();
      final wholeCard = words.every(cardText.contains);
      final items = [
        for (final item in card.items)
          if (wholeCard || _itemMatches(item, cardText, words)) item,
      ];
      if (items.isNotEmpty) {
        results.add(PanelSearchResult(page: page, card: card, items: items));
      }
    }
  }
  return results;
}

bool _itemMatches(PanelItem item, String cardText, List<String> words) {
  final text = '${panelItemName(item)} $cardText'.toLowerCase();
  return words.every(text.contains);
}

/// How many items [results] show: the number the find bar counts.
int panelSearchCount(List<PanelSearchResult> results) =>
    results.fold(0, (n, r) => n + r.items.length);

/// `1 result`, `4 results`, `No results`: the count inside the find bar.
String panelSearchCountLabel(int count) => switch (count) {
  0 => 'No results',
  1 => '1 result',
  _ => '$count results',
};
