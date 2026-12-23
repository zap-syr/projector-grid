/// A part of a panel that could not be read, by its place in the file. The
/// numbers count from 1 and count the unreadable parts too.
class PanelUnreadPart {
  const PanelUnreadPart({
    required this.page,
    this.pageName,
    this.card,
    this.cardTitle,
    this.item,
    this.field,
  });

  final int page;

  /// The name of the page as it is in the file; null when it cannot be read.
  final String? pageName;

  /// The card, or the card the command is on; null for a page.
  final int? card;

  /// The title of the card as it is in the file; null when it cannot be read.
  final String? cardTitle;

  /// The command; null for a page or a card.
  final int? item;

  /// The one property that is lost (`label`), when the rest of the part could
  /// be read; null when all of it is left out.
  final String? field;

  PanelUnreadPart only(String field) => PanelUnreadPart(
    page: page,
    pageName: pageName,
    card: card,
    cardTitle: cardTitle,
    item: item,
    field: field,
  );

  /// Whether this is all of a page, card or command and [other] is a part of
  /// it.
  bool covers(PanelUnreadPart other) =>
      field == null &&
      page == other.page &&
      (card == null || card == other.card) &&
      (item == null || item == other.item);

  /// The place in numbers alone, for the app log: a name is the user's own
  /// text.
  String get place => [
    if (item != null) 'command $item',
    if (card != null) 'card $card',
    'page $page',
    if (field != null) '"$field"',
  ].join(', ');
}
