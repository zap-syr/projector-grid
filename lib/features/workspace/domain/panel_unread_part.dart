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

  /// The properties as the user knows them.
  static const Map<String, String> _fieldNames = {
    'name': 'Name',
    'cards': 'Cards',
    'title': 'Title',
    'icon': 'Icon',
    'collapsed': 'Fold state',
    'items': 'Commands',
    'label': 'Label',
    'options': 'Options',
    'pick': 'Last pick',
    'value': 'Last number',
    'show': 'Layout',
    'send': 'Send choice',
    'osc': 'OSC name',
  };

  /// What is lost, by its number: `Command 5`, `Label of command 5`.
  String get what {
    final (kind, number) = item != null
        ? ('command', item)
        : card != null
        ? ('card', card)
        : ('page', page);
    return field == null
        ? '${kind[0].toUpperCase()}${kind.substring(1)} $number'
        : '${_fieldNames[field]} of $kind $number';
  }

  /// Where that is, by name, or by number without one: `card Picture, page
  /// Lobby`.
  String get where {
    String named(String? name, int number) =>
        name == null || name.trim().isEmpty ? '$number' : name;
    final onPage = 'page ${named(pageName, page)}';
    if (item != null) return 'card ${named(cardTitle, card!)}, $onPage';
    return card == null && field == null ? 'the whole page' : onPage;
  }

  /// The place in numbers alone, for the app log: a name is the user's own
  /// text.
  String get place => [
    if (item != null) 'command $item',
    if (card != null) 'card $card',
    'page $page',
    if (field != null) '"$field"',
  ].join(', ');
}
