import 'dart:convert';
import 'dart:math';

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/features/workspace/domain/command_panel.dart';
import 'package:projector_grid/features/workspace/domain/command_panel_edit.dart';
import 'package:projector_grid/features/workspace/domain/custom_command.dart';
import 'package:projector_grid/features/workspace/domain/panel_file.dart';
import 'package:projector_grid/features/workspace/domain/panel_import.dart';
import 'package:projector_grid/features/workspace/domain/panel_osc.dart';

import '../helpers/sample_panel.dart';

/// [panel] as it is read back from its file.
PanelFile _fileOf(CommandPanel panel) =>
    readPanelFile(utf8.encode(panelFileText(panel))) as PanelFile;

PanelItem _entry(String osc, {String id = 'i-1'}) =>
    PanelItem(id: id, entry: 'contrast', osc: osc);

PanelItem _raw(String name, {String id = 'i-1', String rawId = '1'}) =>
    PanelItem(
      id: id,
      raw: CustomCommand(id: rawId, name: name, command: 'ABC:1'),
    );

PanelItem _unknown(String? osc, {String id = 'i-1'}) => PanelItem(
  id: id,
  entry: 'fan-boost',
  unknownJson: {
    'id': id,
    'entry': 'fan-boost',
    'osc': ?osc,
    'speed': {
      'low': [1, 2],
    },
  },
);

/// Pages by name, each with one card of these items.
CommandPanel _panel(List<(String, List<PanelItem>)> pages, {String? shown}) =>
    CommandPanel(
      page: shown ?? 'p-1',
      pages: [
        for (final (index, (name, items)) in pages.indexed)
          PanelPage(
            id: 'p-${index + 1}',
            name: name,
            cards: [
              PanelCard(id: 'c-${index + 1}', title: 'Card', items: items),
            ],
          ),
      ],
    );

String? _oscOf(PanelItem item) =>
    (item.isUnknownEntry ? item.unknownJson!['osc'] : item.osc) as String?;

List<String?> _oscNames(CommandPanel panel) => [
  for (final i in panel.items)
    if (!i.isRaw) _oscOf(i),
];

List<String> _ids(CommandPanel panel) => [
  for (final p in panel.pages) ...[
    p.id,
    for (final c in p.cards) ...[c.id, for (final i in c.items) i.id],
  ],
];

List<String> _pageNames(CommandPanel panel) => [
  for (final p in panel.pages) p.name,
];

/// The pages without what an import may change: ids, page names, OSC names and
/// the names of custom commands.
String _content(Iterable<PanelPage> pages) => jsonEncode([
  for (final p in pages)
    [
      for (final c in p.cards)
        {
          ...c.toJson()..remove('id'),
          'items': [
            for (final i in c.items)
              {
                ...i.toJson()
                  ..remove('id')
                  ..remove('osc')
                  ..remove('raw'),
                if (i.raw case final raw?) 'command': raw.command,
              },
          ],
        },
    ],
]);

/// A panel as a file may hold it: names and ids from small sets, so they
/// repeat within it and in the next one, and OSC names that are missing or no
/// slug.
CommandPanel _anyPanel(Random random) {
  T one<T>(List<T> of) => of[random.nextInt(of.length)];
  List<T> some<T>(int most, T Function() make) =>
      List.generate(random.nextInt(most + 1), (_) => make());
  String id(String prefix) => '$prefix-${1 + random.nextInt(12)}';
  const names = ['Look', 'look!', 'Look 2', 'House look', '\u0421', '\u042F'];
  const oscNames = ['contrast', 'contrast-2', 'contrast-3', 'qpd', 'fan', 'x'];

  PanelItem item() => switch (random.nextInt(5)) {
    0 => _raw(one(names), id: id('i'), rawId: '${random.nextInt(4)}'),
    1 => _unknown(one([...oscNames, null, '']), id: id('i')),
    2 => PanelItem(
      id: id('i'),
      entry: 'picture-mode',
      pick: 'cinema',
      show: one(PanelShow.values),
      options: one([
        null,
        ['cinema'],
      ]),
      osc: one([...oscNames, null, 'Not a slug']),
    ),
    _ => PanelItem(
      id: id('i'),
      entry: 'contrast',
      value: one([null, 40]),
      label: one([null, 'Fan', '\u042F']),
      osc: one([...oscNames, null]),
    ),
  };

  return CommandPanel(
    page: id('p'),
    pages: [
      for (var n = 1 + random.nextInt(4); n > 0; n--)
        PanelPage(
          id: id('p'),
          name: one(['Show', 'Show 2', 'Setup', '']),
          cards: some(
            3,
            () => PanelCard(
              id: id('c'),
              title: one(['Picture', 'Custom']),
              collapsed: random.nextBool(),
              items: some(5, item),
            ),
          ),
        ),
    ],
  );
}

/// A panel as the app has it: every id and OSC name once.
CommandPanel _ownPanel(Random random) => replaceWithPanelFile(
  CommandPanel.empty(),
  PanelFile(_anyPanel(random)),
).panel;

void _expectSound(CommandPanel panel, String reason) {
  void once(String what, List<String> all) =>
      expect(all.toSet().length, all.length, reason: '$what, $reason: $all');
  once('ids', _ids(panel));
  once('OSC names', [
    for (final name in _oscNames(panel))
      if (name != null && name.isNotEmpty) name,
  ]);
  once('ids of custom commands', [for (final r in panel.rawCommands) r.id]);
  once('custom addresses', [for (final r in panel.rawCommands) r.oscSlug]);
  for (final i in panel.items) {
    if (i.isUnknownEntry) {
      expect(i.unknownJson!['id'], i.id, reason: reason);
    } else if (!i.isRaw) {
      expect(CustomCommand.slugOf(i.osc!), i.osc, reason: reason);
      expect(i.osc, isNotEmpty, reason: reason);
    }
  }
  expect(panel.pages.map((p) => p.id), contains(panel.page), reason: reason);
  // The next start of the app finds nothing to put right.
  expect(
    CommandPanel.fromJson(
      jsonDecode(panel.toJsonString()),
      source: 'test',
    ).toJsonString(),
    panel.toJsonString(),
    reason: reason,
  );
}

void main() {
  group('any two panels', () {
    const seeds = 400;

    test('added: the own one is as it was, nothing is there twice', () {
      for (var seed = 0; seed < seeds; seed++) {
        final random = Random(seed);
        final own = _ownPanel(random);
        final before = own.toJsonString();
        final file = _fileOf(_anyPanel(random));
        final result = addPanelFile(own, file);
        final reason = 'seed $seed';

        final kept = own.isBlank ? 0 : own.pages.length;
        _expectSound(result.panel, reason);
        expect(own.toJsonString(), before, reason: reason);
        expect(
          jsonEncode(result.panel.pages.take(kept).toList()),
          jsonEncode(own.pages.take(kept).toList()),
          reason: reason,
        );
        final added = result.panel.pages.skip(kept).toList();
        expect(_content(added), _content(file.panel.pages), reason: reason);
        expect(result.pageCount, added.length, reason: reason);
        expect(result.panel.page, added.first.id, reason: reason);
        final ownNames = {for (final p in own.pages.take(kept)) p.name};
        for (final (index, page) in added.indexed) {
          final was = file.panel.pages[index].name;
          expect(ownNames, isNot(contains(page.name)), reason: reason);
          expect(page.name == was, !ownNames.contains(was), reason: reason);
        }
      }
    });

    test('replaced: nothing of the old one is left, nor an id of it', () {
      for (var seed = 0; seed < seeds; seed++) {
        final random = Random(seed);
        final own = _ownPanel(random);
        final before = own.toJsonString();
        final file = _fileOf(_anyPanel(random));
        final result = replaceWithPanelFile(own, file);
        final reason = 'seed $seed';

        _expectSound(result.panel, reason);
        expect(own.toJsonString(), before, reason: reason);
        expect(
          _content(result.panel.pages),
          _content(file.panel.pages),
          reason: reason,
        );
        expect(
          _ids(result.panel).toSet().intersection(_ids(own).toSet()),
          isEmpty,
          reason: reason,
        );
        Set<String> rawIds(CommandPanel p) => {
          for (final r in p.rawCommands) r.id,
        };
        expect(
          rawIds(result.panel).intersection(rawIds(own)),
          isEmpty,
          reason: reason,
        );
        expect(
          _pageNames(result.panel),
          _pageNames(file.panel),
          reason: reason,
        );
        final shown = file.panel.pages.indexOf(file.panel.currentPage);
        expect(result.panel.page, result.panel.pages[shown].id, reason: reason);
      }
    });

    test('the numbers it gives are the changes it makes', () {
      for (var seed = 0; seed < seeds; seed++) {
        final random = Random(seed);
        final own = _ownPanel(random);
        final file = _fileOf(_anyPanel(random));
        for (final (result, kept) in [
          (addPanelFile(own, file), own.isBlank ? 0 : own.pages.length),
          (replaceWithPanelFile(own, file), 0),
        ]) {
          final pages = result.panel.pages.skip(kept).toList();
          final now = [for (final p in pages) ...p.items];
          var osc = 0;
          for (final (index, was) in file.panel.items.indexed) {
            if (was.isRaw) {
              if (was.raw!.name != now[index].raw!.name) osc++;
              continue;
            }
            final name = _oscOf(was);
            final counts =
                name != null &&
                name.isNotEmpty &&
                (was.isUnknownEntry || CustomCommand.slugOf(name) == name);
            if (counts && name != _oscOf(now[index])) osc++;
          }
          expect(result.renamedOscCount, osc, reason: 'seed $seed');
          expect(result.renamedPages, [
            for (final (index, p) in file.panel.pages.indexed)
              if (p.name != pages[index].name)
                (from: p.name, to: pages[index].name),
          ], reason: 'seed $seed');
        }
      }
    });
  });

  group('names that are taken', () {
    test('get the next free number, own ones never change', () {
      final own = _panel([
        ('Show', [_entry('contrast'), _raw('House look', id: 'i-2')]),
        ('Show 2', [_unknown('fan', id: 'i-3')]),
      ]);
      final result = addPanelFile(
        own,
        _fileOf(
          _panel([
            (
              'Show',
              [
                _entry('contrast'),
                _entry('fan'),
                _unknown('contrast'),
                _raw('House-Look!'),
              ],
            ),
            ('Lobby', [_entry('free')]),
          ]),
        ),
      );
      expect(_pageNames(result.panel), ['Show', 'Show 2', 'Show 3', 'Lobby']);
      expect(_oscNames(result.panel), [
        'contrast',
        'fan',
        'contrast-2',
        'fan-2',
        'contrast-3',
        'free',
      ]);
      expect(
        [for (final r in result.panel.rawCommands) (r.name, r.oscSlug)],
        [('House look', 'house-look'), ('House-Look! 2', 'house-look-2')],
      );
      expect(result.renamedPages, [(from: 'Show', to: 'Show 3')]);
      expect(result.renamedOscCount, 4);
    });

    test('a name of the file that is free is not given to another one', () {
      final result = addPanelFile(
        _panel([
          ('Show', [_entry('fan'), _raw('Look', id: 'i-2')]),
        ]),
        _fileOf(
          _panel([
            ('Show', [_entry('fan'), _raw('Look')]),
            ('Show 2', [_entry('fan-2'), _raw('Look 2')]),
          ]),
        ),
      );
      expect(_pageNames(result.panel), ['Show', 'Show 3', 'Show 2']);
      expect(_oscNames(result.panel), ['fan', 'fan-3', 'fan-2']);
      expect(
        [for (final r in result.panel.rawCommands) r.name],
        ['Look', 'Look 3', 'Look 2'],
      );
    });

    test('a command without a usable name takes none from the others', () {
      final result = replaceWithPanelFile(
        CommandPanel.empty(),
        PanelFile(
          _panel([
            (
              'Show',
              [
                const PanelItem(id: 'i-1', entry: 'contrast'),
                _entry('Contrast!'),
                _entry('contrast'),
              ],
            ),
          ]),
        ),
      );
      expect(_oscNames(result.panel), ['contrast-2', 'contrast-3', 'contrast']);
      expect(result.renamedOscCount, 0);
    });

    test('two pages of one name in the file stay so beside other pages', () {
      final file = _fileOf(
        _panel([('Lobby', []), ('Show', []), ('Lobby', []), ('Show', [])]),
      );
      expect(_pageNames(addPanelFile(_panel([('Show', [])]), file).panel), [
        'Show',
        'Lobby',
        'Show 2',
        'Lobby',
        'Show 3',
      ]);
    });

    test('a replace keeps the page names, and other names it has once', () {
      final own = _panel([
        ('Show', [_entry('contrast'), _raw('Look', id: 'i-2')]),
      ]);
      final result = replaceWithPanelFile(
        own,
        _fileOf(
          _panel([
            ('Show', [_entry('contrast'), _raw('Look')]),
            ('Show', [_entry('contrast'), _raw('Look')]),
          ]),
        ),
      );
      expect(_pageNames(result.panel), ['Show', 'Show']);
      expect(_oscNames(result.panel), ['contrast', 'contrast-2']);
      expect(
        [for (final r in result.panel.rawCommands) r.name],
        ['Look', 'Look 2'],
      );
    });

    test('an OSC name is lost or taken, never both', () {
      final own = _panel([
        ('Mine', [_entry('contrast')]),
      ]);
      final file = _fileOf(
        _panel([
          (
            'Show',
            [
              // Not a name: the new one is made from the command's own, which
              // is taken.
              _entry('My Contrast'),
              // Good, and taken.
              _entry('contrast', id: 'i-2'),
              // Good, and free.
              _entry('level', id: 'i-3'),
            ],
          ),
        ]),
      );
      expect([for (final u in file.unread) u.what], ['OSC name of command 1']);
      final result = addPanelFile(own, file);
      expect(_oscNames(result.panel), [
        'contrast',
        'contrast-3',
        'contrast-2',
        'level',
      ]);
      expect(result.renamedOscCount, 1);
    });

    test('a saved copy brings back names with characters not seen', () {
      final names = [
        // An emoji made of two, a Persian word, a flag, a right-to-left mark
        // and a soft hyphen.
        'Crew \u{1F469}\u200D\u{1F4BB}',
        'Light \u0645\u06CC\u200C\u062E\u0648\u0627\u0647\u0645',
        'Flag \u{1F3F4}\u{E0067}\u{E0062}\u{E007F}',
        '\u200FHall',
        'Soft\u00ADhyphen',
      ];
      final own = _panel([
        (
          'Show',
          [
            for (final (n, name) in names.indexed)
              _raw(name, id: 'i-$n', rawId: '$n'),
          ],
        ),
      ]);
      final file = _fileOf(own);
      expect(file.unread, isEmpty);
      final result = replaceWithPanelFile(own, file);
      expect([for (final r in result.panel.rawCommands) r.name], names);
      expect([
        for (final r in result.panel.rawCommands) r.command,
      ], everyElement('ABC:1'));
    });

    test('custom commands without a Latin letter get addresses too', () {
      final result = addPanelFile(
        _panel([
          ('Show', [_raw('\u0421\u0432\u0435\u0442')]),
        ]),
        _fileOf(
          _panel([
            ('Two', [_raw('\u0417\u0432\u0443\u043A'), _raw('2')]),
          ]),
        ),
      );
      expect(
        [for (final r in result.panel.rawCommands) r.oscSlug],
        ['', '3', '2'],
      );
    });
  });

  test('a command this version does not know keeps all the rest', () {
    final file = _fileOf(
      _panel([
        ('Show', [_unknown('fan')]),
      ]),
    );
    final own = _panel([
      ('Mine', [_entry('fan')]),
    ]);
    final added = addPanelFile(own, file).panel.items.last;
    expect(added.id, isNot(own.items.single.id));
    expect(added.toJson(), {
      'id': added.id,
      'entry': 'fan-boost',
      'osc': 'fan-2',
      'speed': {
        'low': [1, 2],
      },
    });
    // The file is still what was read, for a second look at it.
    expect(file.panel.items.single.unknownJson!['osc'], 'fan');
    final nameless = _fileOf(
      _panel([
        ('Show', [_unknown(null)]),
      ]),
    );
    expect(
      addPanelFile(own, nameless).panel.items.last.toJson(),
      isNot(contains('osc')),
    );
  });

  test('an id that was given never comes again', () {
    // One moment for all of it: the clock of a PC can stand still between two
    // imports.
    withClock(Clock.fixed(DateTime(2026, 3, 4)), () {
      final file = _fileOf(samplePanel);
      var own = CommandPanel.empty();
      final seen = <String>{};
      void allNew(CommandPanel panel, Iterable<PanelPage> pages) {
        final added = panel.copyWith(pages: pages.toList());
        for (final id in [
          ..._ids(added),
          for (final r in added.rawCommands) 'raw ${r.id}',
        ]) {
          expect(seen.add(id), isTrue, reason: '$id again');
        }
      }

      for (var i = 0; i < 3; i++) {
        final added = addPanelFile(own, file).panel;
        allNew(added, own.isBlank ? added.pages : added.pages.skip(1));
        // All of it is deleted by hand, but for one empty page.
        own = addPage(added, 'Mine');
        for (final p in added.pages) {
          own = deletePage(own, p.id);
        }
        allNew(own, own.pages);
        final replaced = replaceWithPanelFile(own, file).panel;
        allNew(replaced, replaced.pages);
      }
    });
  });

  test('an own address reaches its own command after an add', () {
    final own = _panel([
      ('Mine', [_entry('contrast', id: 'i-7')]),
    ]);
    final panel = addPanelFile(own, _fileOf(own)).panel;
    expect(resolvePanelOsc(panel, 'contrast', [40])!.itemId, 'i-7');
    expect(
      resolvePanelOsc(panel, 'contrast-2', [40])!.itemId,
      panel.items.last.id,
    );
  });

  group('a blank panel', () {
    test('gives its place to the pages of the file', () {
      final blank = CommandPanel.empty();
      final result = addPanelFile(
        blank,
        _fileOf(
          _panel([
            ('Panel', []),
            ('Setup', [_entry('fan')]),
          ]),
        ),
      );
      expect(_pageNames(result.panel), ['Panel', 'Setup']);
      expect(result.renamedPages, isEmpty);
      expect(result.panel.page, result.panel.pages.first.id);
      expect(_ids(result.panel), isNot(contains(blank.page)));
    });

    test('is one page without a card, nothing else', () {
      expect(CommandPanel.empty().isBlank, isTrue);
      expect(addPage(CommandPanel.empty(), 'Two').isBlank, isFalse);
      expect(addCard(CommandPanel.empty(), 'p-1', 'Card').isBlank, isFalse);
    });
  });

  test('the page shown is the first added one, or the one the file names', () {
    final file = _fileOf(samplePanel);
    final added = addPanelFile(samplePanel, file).panel;
    expect(added.currentPage, added.pages[2]);
    final replaced = replaceWithPanelFile(samplePanel, file).panel;
    expect(replaced.currentPage.name, 'Setup');
    final gone = replaceWithPanelFile(
      samplePanel,
      _fileOf(samplePanel.copyWith(page: 'p-9')),
    ).panel;
    expect(gone.currentPage, gone.pages.first);
  });

  test('a file with thousands of the same names is no wait', () {
    final many = _panel([
      (
        'Show',
        [
          for (var n = 0; n < 8000; n++) ...[
            _entry('fan', id: 'i-$n'),
            _raw('\u0421', id: 'i-$n'),
          ],
        ],
      ),
    ]);
    final watch = Stopwatch()..start();
    final panel = addPanelFile(samplePanel, PanelFile(many)).panel;
    expect(watch.elapsed, lessThan(const Duration(seconds: 5)));
    expect(_oscNames(panel).last, 'fan-8000');
  });
}
