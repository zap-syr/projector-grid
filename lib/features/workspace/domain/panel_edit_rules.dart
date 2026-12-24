/// The rules Edit mode asks that are not edits of the panel itself: what a
/// Choice's Options may offer, what is said about an item's OSC name, which
/// deletes ask a question and what they say, and where a card or an item can be
/// moved to. Pure, so each is tested without a widget.
library;

import 'command_library/library_entry.dart';
import 'command_panel.dart';
import 'command_panel_edit.dart';
import 'custom_command.dart';
import 'panel_button_layout.dart';
import 'panel_osc.dart';
import 'panel_send.dart';

// ---- Options of a Choice item ----

/// Why Buttons is not offered for the ticked options, or [none] when it is.
enum PanelButtonsHint { none, tooMany, onePerRow, twoPerRow }

/// What stops [count] ticked options from being buttons when they fall
/// [perRow] to a row at the card's width: more than [kMaxPanelButtons], or
/// more than six that fit fewer than three a row (one or two).
PanelButtonsHint panelButtonsHint(int count, int perRow) {
  if (count > kMaxPanelButtons) return PanelButtonsHint.tooMany;
  if (panelButtonsOffered(count, perRow)) return PanelButtonsHint.none;
  return perRow == 1 ? PanelButtonsHint.onePerRow : PanelButtonsHint.twoPerRow;
}

/// The reserved line under the Options form, `null` while nothing is in the
/// way of Buttons. One short line at the form's width.
String? panelButtonsHintText(PanelButtonsHint hint) => switch (hint) {
  PanelButtonsHint.none => null,
  PanelButtonsHint.tooMany => 'At most $kMaxPanelButtons buttons.',
  PanelButtonsHint.onePerRow => 'Fits 1 per row: pick 6 or fewer.',
  PanelButtonsHint.twoPerRow => 'Fits 2 per row: pick 6 or fewer.',
};

/// What the Options form tells about Buttons, given how the item is shown.
///
/// Shown as Buttons, the ticks that would break the rule are off and the hint
/// says why ([PanelButtonsHint.none] while every tick is free): [wouldBreak]
/// is what ticking each unticked option would do; where the blocked ticks
/// differ, it names two in a row if any of them fits two. Shown as a Dropdown,
/// the hint says why Buttons is not offered for the ticked options ([ticked]).
PanelButtonsHint panelOptionsHint({
  required bool buttonsShown,
  required PanelButtonsHint ticked,
  required Iterable<PanelButtonsHint> wouldBreak,
}) {
  if (!buttonsShown) return ticked;
  final broken = [
    for (final h in wouldBreak)
      if (h != PanelButtonsHint.none) h,
  ];
  for (final hint in const [
    PanelButtonsHint.tooMany,
    PanelButtonsHint.twoPerRow,
    PanelButtonsHint.onePerRow,
  ]) {
    if (broken.contains(hint)) return hint;
  }
  return PanelButtonsHint.none;
}

/// The stored button subset after [optionId] is ticked or unticked: the
/// option ids in the entry's own order, or null when every option is ticked
/// (the item then follows the entry). The last ticked option stays ticked.
List<String>? tickButtonOption(
  PanelItem item,
  ChoiceKind kind,
  String optionId,
  bool ticked,
) {
  final current = {for (final o in buttonOptionsOf(item, kind)) o.id};
  if (ticked) {
    current.add(optionId);
  } else if (current.length > 1) {
    current.remove(optionId);
  }
  final ordered = [
    for (final o in kind.options)
      if (current.contains(o.id)) o.id,
  ];
  return ordered.length == kind.options.length ? null : ordered;
}

// ---- Options of a Value item ----

/// Why Slider is not offered for a number, in the Options and in the Library.
const String kSliderRangeHint = 'Range too long for a slider.';

/// What a number that sends at once does with the questions, in both places.
const String kAtOnceHint = 'Confirmations, if on, ask once per selection.';

// ---- OSC addresses ----

/// The OSC address a raw command answers on for every projector.
String rawOscAddress(CustomCommand command) =>
    '/pgrid/all/custom/${command.oscSlug}';

/// The OSC address [item] answers on for every projector, without a value.
/// Null for an item of an entry this version does not know: nothing answers
/// for it.
String? itemOscAddress(PanelItem item) {
  final raw = item.raw;
  if (raw != null) return rawOscAddress(raw);
  final name = item.osc;
  return name == null ? null : panelOscAddress(name);
}

/// What the OSC name's field says under it while the name has [issue].
String oscNameIssueText(OscNameIssue issue) => switch (issue.problem) {
  OscNameProblem.character => 'Only a to z, 0 to 9 and hyphens',
  OscNameProblem.doubleHyphen => 'No two hyphens in a row',
  OscNameProblem.taken =>
    'Taken by "${panelItemLabel(issue.item!)}", page ${issue.page!.name}',
  OscNameProblem.empty => 'Type a name',
  OscNameProblem.edgeHyphen => 'Start and end with a letter or a digit',
};

/// Where the value of an item of [kind] goes in an OSC message.
String panelOscValuePlace(LibraryKind kind) => switch (kind) {
  ToggleKind() ||
  ChoiceKind() ||
  StepKind() => 'At the end after a slash, or as the argument',
  ValueKind() => 'A number, only as the argument',
  ActionKind() => 'The address alone runs the command',
};

// ---- Deleting ----

/// The question a delete asks before it goes through; [addresses] are the OSC
/// addresses that stop answering with it.
class PanelDeleteQuestion {
  final String title;
  final String subtitle;
  final List<String> addresses;

  const PanelDeleteQuestion({
    required this.title,
    required this.subtitle,
    this.addresses = const [],
  });
}

String _commands(int n) => n == 1 ? '1 command' : '$n commands';

List<String> _addressesOf(Iterable<PanelItem> items) => [
  for (final i in items) ?itemOscAddress(i),
];

/// Deleting a card asks only when it holds commands.
PanelDeleteQuestion? deleteCardQuestion(PanelCard card) {
  if (card.items.isEmpty) return null;
  return PanelDeleteQuestion(
    title: 'Delete "${card.title}"?',
    subtitle: '${_commands(card.items.length)} will be deleted.',
    addresses: _addressesOf(card.items),
  );
}

/// Deleting a page asks only when it holds cards.
PanelDeleteQuestion? deletePageQuestion(PanelPage page) {
  if (page.cards.isEmpty) return null;
  final items = [for (final c in page.cards) ...c.items];
  final cards = page.cards.length == 1
      ? '1 card'
      : '${page.cards.length} cards';
  return PanelDeleteQuestion(
    title: 'Delete "${page.name}"?',
    subtitle:
        '$cards with ${_commands(items.length)} will be deleted. '
        '${_cardTitles(page.cards)}',
    addresses: _addressesOf(items),
  );
}

/// How many card titles a delete question names before it says `and N more`.
const int kNamedCardTitles = 4;

/// The cards a page delete takes with it, by title, as a sentence.
String _cardTitles(List<PanelCard> cards) {
  final named = [for (final c in cards.take(kNamedCardTitles)) '"${c.title}"'];
  final more = cards.length - named.length;
  final list = more > 0
      ? '${named.join(', ')} and $more more'
      : named.length > 1
      ? '${named.sublist(0, named.length - 1).join(', ')} and ${named.last}'
      : named.single;
  return 'Cards: $list.';
}

/// Removing a raw command asks, because its OSC address stops answering.
PanelDeleteQuestion removeRawQuestion(PanelItem raw) => PanelDeleteQuestion(
  title: 'Remove "${raw.raw!.name}"?',
  subtitle: 'The command will be removed from the panel.',
  addresses: [rawOscAddress(raw.raw!)],
);

// ---- Moving ----

/// A card an item can be moved to, with the page it is on.
class PanelMoveTarget {
  final PanelPage page;
  final PanelCard card;

  const PanelMoveTarget(this.page, this.card);
}

/// Every card of every page but [exceptCardId], in panel order.
List<PanelMoveTarget> cardMoveTargets(
  CommandPanel panel, {
  required String exceptCardId,
}) => [
  for (final p in panel.pages)
    for (final c in p.cards)
      if (c.id != exceptCardId) PanelMoveTarget(p, c),
];

/// The pages a card on [pageId] can be moved to: all the others.
List<PanelPage> pageMoveTargets(CommandPanel panel, String pageId) => [
  for (final p in panel.pages)
    if (p.id != pageId) p,
];

/// The number of commands on [page].
int pageItemCount(PanelPage page) =>
    [for (final c in page.cards) c.items.length].fold(0, (a, b) => a + b);

/// `5 cards, 11 items`: what a page holds, for the Manage Pages list.
String pageCountsText(PanelPage page) {
  final cards = page.cards.length;
  final items = pageItemCount(page);
  return '$cards ${cards == 1 ? 'card' : 'cards'}, '
      '$items ${items == 1 ? 'item' : 'items'}';
}
