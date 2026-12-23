import 'dart:convert';

import '../../../core/services/app_log_file.dart';
import '../../../core/services/lenient_json.dart';
import 'command_library/library_catalog.dart';
import 'command_library/library_entry.dart';
import 'command_library/library_osc.dart';
import 'custom_command.dart';
import 'panel_icons.dart';

/// How a Choice item is laid out on the panel.
enum PanelShow { dropdown, buttons }

/// The title of the card that holds the raw commands.
const String kCustomCardTitle = 'Custom';

/// One row of a card: a Library entry or a raw command of the user's own.
/// Immutable; an edit builds a new one (`command_panel_edit.dart`).
class PanelItem {
  final String id;

  /// The Library entry id; null for a raw item.
  final String? entry;

  /// The raw command; null for a Library item.
  final CustomCommand? raw;

  /// Replaces the entry's name on the card.
  final String? label;

  /// For a Choice entry: dropdown or buttons.
  final PanelShow show;

  /// For a Choice shown as buttons: the option ids that get a button; null
  /// means every option.
  final List<String>? options;

  /// The option last picked in the dropdown, so the panel opens on it.
  final String? pick;

  /// The number last shown in a Value item's field, in the steps of its
  /// [ValueKind]; null until it has one. The file holds it as a person reads
  /// it.
  final int? value;

  /// The item's OSC name: a slug made once, when the item is added, and kept
  /// when the label changes or the item moves; unique among the Library
  /// items of all pages. Null for a raw item, which is named by its own
  /// name.
  final String? osc;

  /// The item exactly as it was read, when its entry is one this version does
  /// not know (a panel saved by a newer version): it is written back
  /// unchanged and can only be moved or removed.
  final Map<String, dynamic>? unknownJson;

  const PanelItem({
    required this.id,
    this.entry,
    this.raw,
    this.label,
    this.show = PanelShow.dropdown,
    this.options,
    this.pick,
    this.value,
    this.osc,
    this.unknownJson,
  });

  bool get isRaw => raw != null;

  bool get isUnknownEntry => unknownJson != null;

  /// The Library entry of the item, or null for a raw item or an unknown id.
  LibraryEntry? get libraryEntry =>
      entry == null ? null : libraryEntryById(entry!);

  PanelItem copyWith({
    Object? label = _keep,
    PanelShow? show,
    Object? options = _keep,
    Object? pick = _keep,
    Object? value = _keep,
    String? osc,
    CustomCommand? raw,
  }) => PanelItem(
    id: id,
    entry: entry,
    raw: raw ?? this.raw,
    label: identical(label, _keep) ? this.label : label as String?,
    show: show ?? this.show,
    options: identical(options, _keep)
        ? this.options
        : options as List<String>?,
    pick: identical(pick, _keep) ? this.pick : pick as String?,
    value: identical(value, _keep) ? this.value : value as int?,
    osc: osc ?? this.osc,
    unknownJson: unknownJson,
  );

  static final RegExp _latinLetter = RegExp('[a-z]');

  /// The slug [osc] starts from when the item is first named: its label, or
  /// else the entry's name. A label that leaves no letter a to z (one in
  /// another alphabet) gives way to the entry's name too: `2` would be all
  /// that is left of it.
  String get oscBase {
    final own = CustomCommand.slugOf(label ?? '');
    return own.contains(_latinLetter)
        ? own
        : CustomCommand.slugOf(libraryEntry?.name ?? entry ?? '');
  }

  Map<String, dynamic> toJson() {
    if (unknownJson != null) return unknownJson!;
    return {
      'id': id,
      if (entry != null) 'entry': entry,
      if (osc != null) 'osc': osc,
      if (raw != null) 'raw': raw!.toJson(),
      if (label != null) 'label': label,
      if (libraryEntry?.kind is ChoiceKind) 'show': show.name,
      if (options != null) 'options': options,
      if (pick != null) 'pick': pick,
      if (libraryEntry?.kind case final ValueKind kind when value != null)
        'value': kind.toNumber(value!),
    };
  }
}

const Object _keep = Object();

/// A titled group of items with an icon.
class PanelCard {
  final String id;
  final String title;

  /// A key of `kPanelIcons`; one this version does not know is kept as it is.
  final String icon;
  final bool collapsed;
  final List<PanelItem> items;

  const PanelCard({
    required this.id,
    required this.title,
    this.icon = kDefaultPanelIcon,
    this.collapsed = false,
    this.items = const [],
  });

  PanelCard copyWith({
    String? title,
    String? icon,
    bool? collapsed,
    List<PanelItem>? items,
  }) => PanelCard(
    id: id,
    title: title ?? this.title,
    icon: icon ?? this.icon,
    collapsed: collapsed ?? this.collapsed,
    items: items ?? this.items,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'icon': icon,
    'collapsed': collapsed,
    'items': [for (final i in items) i.toJson()],
  };
}

/// A named page: an ordered list of cards.
class PanelPage {
  final String id;
  final String name;
  final List<PanelCard> cards;

  const PanelPage({
    required this.id,
    required this.name,
    this.cards = const [],
  });

  PanelPage copyWith({String? name, List<PanelCard>? cards}) =>
      PanelPage(id: id, name: name ?? this.name, cards: cards ?? this.cards);

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'cards': [for (final c in cards) c.toJson()],
  };
}

/// The whole panel: pages of cards of items, and the page shown last.
class CommandPanel {
  static const int version = 1;
  static const String _what = 'Command panel';
  static const int _maxRawLogChars = 300;

  /// The id of the page shown last.
  final String page;
  final List<PanelPage> pages;

  const CommandPanel({required this.page, required this.pages});

  /// A panel with one empty page named `Panel`.
  factory CommandPanel.empty() => const CommandPanel(
    page: 'p-1',
    pages: [PanelPage(id: 'p-1', name: 'Panel')],
  );

  /// The page shown: the one [page] names, the first one when it is gone.
  PanelPage get currentPage =>
      pages.firstWhere((p) => p.id == page, orElse: () => pages.first);

  /// Every raw command in panel order: pages, cards, items.
  List<CustomCommand> get rawCommands => [
    for (final p in pages)
      for (final c in p.cards)
        for (final i in c.items)
          if (i.raw != null) i.raw!,
  ];

  CommandPanel copyWith({String? page, List<PanelPage>? pages}) =>
      CommandPanel(page: page ?? this.page, pages: pages ?? this.pages);

  String toJsonString() => jsonEncode(toJson());

  Map<String, dynamic> toJson() => {
    'version': version,
    'page': page,
    'pages': [for (final p in pages) p.toJson()],
  };

  /// Reads a panel, leniently: a page, card or item that cannot be read is
  /// dropped on its own and logged (position and raw JSON), the rest loads.
  /// [source] is the file, for the log. Only a root that is not an object
  /// throws, which quarantines the file.
  factory CommandPanel.fromJson(Object? json, {required String source}) {
    if (json is! Map) throw const FormatException('the root is not an object');
    final root = LenientJson(json.cast<String, dynamic>(), _what);
    final pageIds = root.readStringOrNull('page');
    final entries = root.readList('pages') ?? const [];
    final pages = <PanelPage>[];
    for (var i = 0; i < entries.length; i++) {
      final where = 'page ${i + 1} of ${entries.length}';
      try {
        pages.add(_readPage(entries[i], where, source));
      } catch (cause) {
        _logDropped(where, source, cause, entries[i]);
      }
    }
    if (pages.isEmpty) return CommandPanel.empty();
    final shown = pages.any((p) => p.id == pageIds) ? pageIds! : pages.first.id;
    return CommandPanel(page: shown, pages: _withOscNames(pages));
  }

  static PanelPage _readPage(Object? json, String where, String source) {
    final map = (json as Map).cast<String, dynamic>();
    final reader = LenientJson(map, _what, prefix: '$where.');
    final cards = <PanelCard>[];
    final entries = reader.readList('cards') ?? const [];
    for (var i = 0; i < entries.length; i++) {
      final at = 'card ${i + 1} of ${entries.length} on $where';
      try {
        cards.add(_readCard(entries[i], at, source));
      } catch (cause) {
        _logDropped(at, source, cause, entries[i]);
      }
    }
    return PanelPage(
      id: map['id'] as String,
      name: reader.readString('name', 'Panel'),
      cards: cards,
    );
  }

  static PanelCard _readCard(Object? json, String where, String source) {
    final map = (json as Map).cast<String, dynamic>();
    final reader = LenientJson(map, _what, prefix: '$where.');
    final items = <PanelItem>[];
    final entries = reader.readList('items') ?? const [];
    for (var i = 0; i < entries.length; i++) {
      final at = 'item ${i + 1} of ${entries.length} on $where';
      try {
        items.add(_readItem(entries[i], at));
      } catch (cause) {
        _logDropped(at, source, cause, entries[i]);
      }
    }
    return PanelCard(
      id: map['id'] as String,
      title: reader.readString('title', ''),
      icon: reader.readString('icon', kDefaultPanelIcon),
      collapsed: reader.readBool('collapsed', false),
      items: items,
    );
  }

  static PanelItem _readItem(Object? json, String where) {
    final map = (json as Map).cast<String, dynamic>();
    final id = map['id'] as String;
    final entry = map['entry'];
    final raw = map['raw'];
    if ((entry == null) == (raw == null)) {
      throw const FormatException('it needs exactly one of entry and raw');
    }
    if (raw != null) {
      return PanelItem(
        id: id,
        raw: CustomCommand.fromJson((raw as Map).cast<String, dynamic>()),
        label: LenientJson(
          map,
          _what,
          prefix: '$where.',
        ).readStringOrNull('label'),
      );
    }
    final entryId = entry as String;
    final known = libraryEntryById(entryId);
    if (known == null) {
      return PanelItem(id: id, entry: entryId, unknownJson: map);
    }
    final kind = known.kind;
    final reader = LenientJson(map, _what, prefix: '$where.');
    final options = reader.readList('options');
    return PanelItem(
      id: id,
      entry: entryId,
      label: reader.readStringOrNull('label'),
      show: reader.readEnum(PanelShow.values, 'show', PanelShow.dropdown),
      options: options == null
          ? null
          : LenientJson.stringsOf(options, _what, '$where.options'),
      pick: reader.readStringOrNull('pick'),
      // A number the entry does not have (a hand-edited file) is none.
      value: kind is ValueKind ? kind.stepsOf(map['value']) : null,
      osc: reader.readStringOrNull('osc'),
    );
  }

  /// Gives an OSC name to every Library item that has none (a hand-edited or
  /// older file) or whose name is not a slug or is taken by an earlier item.
  /// The first item to hold a name keeps it; the file is rewritten with the
  /// new names on the next save.
  static List<PanelPage> _withOscNames(List<PanelPage> pages) {
    final taken = <String>{};
    final keep = <String>{};
    for (final p in pages) {
      for (final c in p.cards) {
        for (final i in c.items) {
          final name = i.isUnknownEntry ? i.unknownJson!['osc'] : i.osc;
          if (name is String && name.isNotEmpty && taken.add(name)) {
            // An unknown item's name is never replaced, only reserved.
            if (!i.isUnknownEntry && CustomCommand.slugOf(name) == name) {
              keep.add(i.id);
            } else if (!i.isUnknownEntry) {
              taken.remove(name);
            }
          }
        }
      }
    }
    PanelItem named(PanelItem i) {
      if (i.isRaw || i.isUnknownEntry || keep.contains(i.id)) return i;
      final name = uniqueSlug(i.oscBase, taken);
      taken.add(name);
      return i.copyWith(osc: name);
    }

    return [
      for (final p in pages)
        p.copyWith(
          cards: [
            for (final c in p.cards)
              c.copyWith(items: [for (final i in c.items) named(i)]),
          ],
        ),
    ];
  }

  // The position is in the first line because the log collapses repeats by
  // that line, and two entries can fail with the same text. The dropped part
  // vanishes from the file on the next save, so the log keeps what the owner
  // needs to restore it.
  static void _logDropped(
    String where,
    String source,
    Object cause,
    Object? json,
  ) {
    var raw = jsonEncode(json);
    if (raw.length > _maxRawLogChars) {
      raw = '${raw.substring(0, _maxRawLogChars)}...';
    }
    AppLog.error(
      '$_what load',
      '$where in $source dropped ($cause), raw JSON: $raw',
      null,
    );
  }
}
