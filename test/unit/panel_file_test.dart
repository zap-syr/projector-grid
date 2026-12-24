import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/core/services/app_log_file.dart';
import 'package:projector_grid/features/workspace/domain/command_panel.dart';
import 'package:projector_grid/features/workspace/domain/panel_file.dart';

import '../helpers/sample_panel.dart';

PanelFileContent _readText(String text) => readPanelFile(utf8.encode(text));

Map<String, dynamic> _decoded([CommandPanel panel = samplePanel]) =>
    jsonDecode(panelFileText(panel)) as Map<String, dynamic>;

PanelFileProblem? _problem(PanelFileContent content) =>
    content is PanelFileRefusal ? content.problem : null;

/// The places of what cannot be read in a file whose pages are [pages].
List<String> _unread(List<Object?> pages) => [
  for (final part in _file(pages).unread) part.place,
];

PanelFile _file(List<Object?> pages) => _readText(
  jsonEncode(
    _decoded()..['panel'] = {'version': 1, 'page': '', 'pages': pages},
  ),
) as PanelFile;

Map<String, Object?> _page(List<Object?> cards, {Object? name = 'Show'}) => {
  'id': 'p-1',
  'name': name,
  'cards': cards,
};

Map<String, Object?> _card(List<Object?> items, {Object? title = 'Picture'}) =>
    {'id': 'c-1', 'title': title, 'items': items};

const _item = {'id': 'i-1', 'entry': 'contrast', 'osc': 'contrast'};

Map<String, Object?> _rawItem(String name, String command) => {
  'id': 'i-1',
  'raw': {'id': '1', 'name': name, 'command': command},
};

/// Control characters and the ends of a line or paragraph.
const _lineOrControl = [
  '\r',
  '\n',
  '\t',
  '\u0000',
  '\u001B',
  '\u007F',
  '\u0085',
  '\u2028',
  '\u2029',
];

/// Characters that only steer how text is drawn.
const _drawing = [
  '\u00AD',
  '\u200B',
  '\u200C',
  '\u200D',
  '\u200E',
  '\u202E',
  '\u2066',
  '\uFEFF',
  '\u{E0041}',
];

void main() {
  final logged = <String>[];
  setUp(() {
    logged.clear();
    AppLog.debugOnWarn = logged.add;
    AppLog.debugOnError = (source, error, _) => logged.add('$source $error');
  });
  tearDown(() {
    AppLog.debugOnWarn = null;
    AppLog.debugOnError = null;
  });

  group('the file', () {
    test('says what it is and holds the panel as it is saved', () {
      final json = _decoded();
      expect(json.keys, ['type', 'version', 'panel']);
      expect(json['type'], 'projector-grid-command-panel');
      expect(json['version'], 1);
      expect(jsonEncode(json['panel']), samplePanel.toJsonString());
    });

    test('a panel with every kind of item comes back as it was', () {
      final file = _readText(panelFileText(samplePanel)) as PanelFile;
      expect(file.panel.toJsonString(), samplePanel.toJsonString());
      expect(file.unread, isEmpty);
    });

    test('a slider comes back as one, on an imported and a copied panel', () {
      final file = _file([
        _page([
          _card([
            {..._item, 'show': 'slider'},
          ]),
        ]),
      ]);
      expect(file.unread, isEmpty);
      final text = panelFileText(file.panel);
      expect(text, contains('slider'));
      final again = _readText(text) as PanelFile;
      final item = again.panel.pages.single.cards.single.items.single;
      expect(item.show, PanelShow.slider);
      expect(item.renewed(id: 'i-9').show, PanelShow.slider);
      expect(again.panel.toJsonString(), file.panel.toJsonString());
    });

    test('a number sent at once comes back as one, on an imported and a '
        'copied panel', () {
      final file = _file([
        _page([
          _card([
            {'id': 'i-1', 'entry': 'contrast', 'send': 'atOnce'},
            {'id': 'i-2', 'entry': 'contrast', 'send': 'twice'},
          ]),
        ]),
      ]);
      // The panel still reads, and the user is told what is lost.
      expect(
        [for (final u in file.unread) u.what],
        ['Send choice of command 2'],
      );
      final again = _readText(panelFileText(file.panel)) as PanelFile;
      final [first, second] = again.panel.pages.single.cards.single.items;
      expect((first.send, second.send), (PanelSend.atOnce, PanelSend.withSet));
      expect(first.renewed(id: 'i-9').send, PanelSend.atOnce);
      expect(again.unread, isEmpty);
    });

    test('a byte order mark from a text editor is no harm', () {
      final content = readPanelFile([
        0xEF, 0xBB, 0xBF, //
        ...utf8.encode(panelFileText(samplePanel)),
      ]);
      expect(content, isA<PanelFile>());
    });
  });

  group('what is in it', () {
    test('commands, custom commands and those this version does not know', () {
      final file = _readText(panelFileText(samplePanel)) as PanelFile;
      expect(file.commandCount, 12);
      expect(
        [
          for (final p in file.panel.pages)
            (p.name, p.cards.length, p.items.length),
        ],
        [('Show', 3, 6), ('Setup', 3, 6)],
      );
      expect(
        [for (final c in file.customCommands) (c.name, c.command)],
        [('House look', 'VXX:LOPI2=+00500')],
      );
      expect(file.unknown, [
        (name: 'Newer thing', card: 'Display', page: 'Setup'),
      ]);
    });

    test('an unknown command without a label is named by its id', () {
      for (final label in [null, '  ', 7]) {
        final file = _file([
          _page([
            _card([
              {'id': 'i-1', 'entry': 'fan-boost', 'label': label},
            ]),
          ]),
        ]);
        expect(file.unknown.single.name, 'fan-boost', reason: '$label');
      }
    });
  });

  group('a file that is refused', () {
    void refused(String what, PanelFileContent content, PanelFileProblem why) =>
        expect(_problem(content), why, reason: what);

    test('everything that is no panel file', () {
      final whole = panelFileText(samplePanel);
      final others = {
        'a project': jsonEncode({
          'version': 1,
          'nodes': <Object>[],
          'groups': <Object>[],
        }),
        'the saved panel itself': samplePanel.toJsonString(),
        'an empty object': '{}',
        'a list': '[]',
        'null': 'null',
        'a number': '1',
        'an empty file': '',
        'text': 'Command panel',
        'cut off in the middle': whole.substring(0, whole.length ~/ 2),
        'cut off by one character': whole.substring(0, whole.length - 1),
        'another type': jsonEncode(_decoded()..['type'] = 'projector-grid'),
        'no version': jsonEncode(_decoded()..remove('version')),
        'version 0': jsonEncode(_decoded()..['version'] = 0),
        'a version as text': jsonEncode(_decoded()..['version'] = '1'),
        'no panel': jsonEncode(_decoded()..remove('panel')),
        'a list for the panel': jsonEncode(_decoded()..['panel'] = <int>[]),
        'nested too deep': '${'[' * 200000}${']' * 200000}',
      };
      for (final MapEntry(key: what, value: text) in others.entries) {
        refused(what, _readText(text), PanelFileProblem.notAPanel);
      }
      refused(
        'binary',
        readPanelFile([for (var i = 0; i < 4096; i++) (i * 37) & 0xFF]),
        PanelFileProblem.notAPanel,
      );
      refused(
        'huge',
        readPanelFile(Uint8List(kPanelFileMaxBytes + 1)),
        PanelFileProblem.notAPanel,
      );
      expect(logged, isEmpty);
    });

    test('one of a newer version, of the file or of the panel in it', () {
      refused(
        'the file',
        _readText(
          jsonEncode({
            'type': 'projector-grid-command-panel',
            'version': 2,
            'something': 'else',
          }),
        ),
        PanelFileProblem.newerVersion,
      );
      final panel = _decoded();
      (panel['panel'] as Map)['version'] = CommandPanel.version + 1;
      refused(
        'the panel',
        _readText(jsonEncode(panel)),
        PanelFileProblem.newerVersion,
      );
    });

    test('one without a page that can be read', () {
      for (final pages in <Object?>[
        null,
        <Object>[],
        'pages',
        [1, null, 'p'],
        [
          {'name': 'no id', 'cards': <Object>[]},
        ],
      ]) {
        final json = _decoded();
        (json['panel'] as Map)['pages'] = pages;
        refused('$pages', _readText(jsonEncode(json)), PanelFileProblem.noPage);
      }
      expect(logged, isEmpty);
    });
  });

  group('what cannot be read', () {
    test('a page, a card and a command, each by its place', () {
      final file = _file([
        _page([
          _card([_item]),
          'no card',
        ]),
        'no page',
        _page([
          _card([
            _item,
            {'id': 'i-2'},
          ], title: 'Levels'),
        ], name: 'Lobby'),
      ]);
      expect(
        [
          for (final u in file.unread)
            (u.page, u.pageName, u.card, u.cardTitle, u.item, u.field),
        ],
        [
          (1, 'Show', 2, null, null, null),
          (2, null, null, null, null, null),
          (3, 'Lobby', 1, 'Levels', 2, null),
        ],
      );
      expect(file.panel.pages, hasLength(2));
      expect(file.commandCount, 2);
      expect(logged, isEmpty);
    });

    test('a part that is lost as a whole is named once', () {
      final broken = _card([1, _item, 2])..remove('id');
      expect(
        _unread([
          _page([broken]),
          _page([
            _card([3]),
            _card([_item]),
          ])..remove('id'),
          _page([
            _card([4]),
          ]),
        ]),
        ['card 1, page 1', 'page 2', 'command 1, card 1, page 3'],
      );
    });

    test('one property of a part that is there otherwise', () {
      expect(
        _unread([
          _page([], name: 5),
          {'id': 'p-2', 'name': 'Two', 'cards': 'none'},
          _page([
            {'id': 'c-1', 'title': 1, 'items': 2},
            _card([
              {..._item, 'label': 3, 'value': 9999},
              {
                'id': 'i-2',
                'entry': 'lens-memory-load',
                'options': ['memory-1', 4],
                'show': 'grid',
              },
              {
                'id': 'i-3',
                'raw': {'id': '1', 'name': 'Look', 'command': 5},
              },
            ]),
          ]),
        ]),
        [
          'page 1, "name"',
          'page 2, "cards"',
          'card 1, page 3, "items"',
          'card 1, page 3, "title"',
          'command 1, card 2, page 3, "value"',
          'command 1, card 2, page 3, "label"',
          'command 2, card 2, page 3, "options"',
          'command 2, card 2, page 3, "show"',
          'command 3, card 2, page 3',
        ],
      );
      expect(logged, isEmpty);
    });

    test('is named by what it is and where, each property in words', () {
      final broken = {
        'id': 'i-1',
        'entry': 'lens-memory-load',
        for (final key in ['label', 'options', 'pick', 'show', 'osc']) key: 1,
      };
      final file = _file([
        _page([
          _card([
            _item,
            1,
            broken,
            {..._item, 'value': 'much'},
          ]),
          1,
          {'id': 'c-2', 'title': 2, 'icon': 3, 'collapsed': 4, 'items': 5},
          _card([1], title: ' '),
        ], name: 'Lobby'),
        1,
        {'id': 'p-3', 'name': 5, 'cards': 6},
        {'id': 'p-4', 'name': 'Bar', 'cards': 6},
      ]);
      expect(
        {for (final u in file.unread) u.what: u.where},
        {
          'Command 2': 'card Picture, page Lobby',
          'Options of command 3': 'card Picture, page Lobby',
          'Label of command 3': 'card Picture, page Lobby',
          'Layout of command 3': 'card Picture, page Lobby',
          'Last pick of command 3': 'card Picture, page Lobby',
          'OSC name of command 3': 'card Picture, page Lobby',
          'Last number of command 4': 'card Picture, page Lobby',
          'Card 2': 'page Lobby',
          'Title of card 3': 'page Lobby',
          'Icon of card 3': 'page Lobby',
          'Fold state of card 3': 'page Lobby',
          'Commands of card 3': 'page Lobby',
          'Command 1': 'card 4, page Lobby',
          'Page 2': 'the whole page',
          'Name of page 3': 'page 3',
          'Cards of page 3': 'page 3',
          'Cards of page 4': 'page Bar',
        },
      );
    });

    test('a custom command with something in it that is not seen', () {
      final items = [
        for (final c in [..._lineOrControl, ..._drawing])
          _rawItem('L', 'A${c}B'),
      ];
      expect(
        _unread([
          _page([_card(items)]),
        ]),
        [for (var n = 1; n <= items.length; n++) 'command $n, card 1, page 1'],
      );

      final seen = [
        _rawItem('House look, 2nd (left)', 'VXX:LOPI2=+00500'),
        _rawItem(
          '\u0421\u0432\u0435\u0442 \u00E9 \u4E2D \u{1F4A1}',
          '#%&/ [x]',
        ),
        _rawItem('No-break\u00A0space', ''),
      ];
      expect(
        _file([
          _page([_card(seen)]),
        ]).customCommands,
        hasLength(3),
      );
      // The panel of the app itself is read as ever.
      final own = CommandPanel.fromJson({
        'pages': [
          _page([_card(items)]),
        ],
      }, source: 'command_panel.json');
      expect(own.rawCommands, hasLength(items.length));
    });

    test('the name of a custom command is one line, the rest of it stays', () {
      List<String> read(List<String> names) {
        final file = _file([
          _page([
            _card([for (final n in names) _rawItem(n, 'ABC:1')]),
          ]),
        ]);
        expect(file.unread, isEmpty);
        return [for (final c in file.customCommands) c.name];
      }

      for (final c in _lineOrControl) {
        final reason = c.codeUnits.toString();
        expect(read(['${c}House${c}look$c']), ['House look'], reason: reason);
      }
      final kept = [for (final c in _drawing) 'House${c}look'];
      expect(read(kept), kept);
    });

    test('a label of a custom command: its name is what is listed', () {
      final file = _file([
        _page([
          _card([
            _item,
            {..._rawItem('Look', 'ABC:1'), 'label': 'Shutter'},
            {..._rawItem('Hall', 'ABC:2'), 'label': 5},
            {..._rawItem('Door', 'ABC:3'), 'label': null},
          ]),
        ]),
      ]);
      expect(
        [for (final c in file.customCommands) c.name],
        ['Look', 'Hall', 'Door'],
      );
      expect([for (final i in file.panel.items) i.label], everyElement(isNull));
      expect(
        [for (final u in file.unread) u.what],
        ['Label of command 2', 'Label of command 3'],
      );
    });

    test('an OSC name that cannot be one', () {
      final file = _file([
        _page([
          _card([
            for (final osc in ['My Contrast!', 'a--b', '-a', 'Fan', ' '])
              {..._item, 'osc': osc},
            // One that is only missing, or there and good, or of a command
            // this version does not know: nothing is lost.
            for (final osc in [null, '', 'main-look']) {..._item, 'osc': osc},
            {'id': 'i-1', 'entry': 'contrast'},
            {'id': 'i-1', 'entry': 'fan-boost', 'osc': 'Fan Boost'},
          ]),
        ]),
      ]);
      expect(file.commandCount, 10);
      expect(
        [for (final u in file.unread) u.what],
        [for (var n = 1; n <= 5; n++) 'OSC name of command $n'],
      );
    });

    test('a custom command without a name', () {
      expect(
        _unread([
          _page([
            _card([
              _rawItem('Look', 'ABC:1'),
              for (final name in ['', ' ', '\t', '\n \u2028'])
                _rawItem(name, 'ABC:1'),
            ]),
          ]),
        ]),
        [for (var n = 2; n <= 5; n++) 'command $n, card 1, page 1'],
      );
    });

    test('the start of the app reads the same pages out of it', () {
      final pages = [
        _page([
          _card([_item, 'x']),
          7,
        ]),
        null,
      ];
      final atStart = CommandPanel.fromJson({
        'version': 1,
        'page': '',
        'pages': pages,
      }, source: 'command_panel.json');
      expect(atStart.toJsonString(), _file(pages).panel.toJsonString());
      // It still tells the log, with what was dropped.
      expect(logged, hasLength(3));
      expect(logged.first, contains('item 2 of 2 on card 1 of 2 on page 1'));
      expect(logged.first, contains('raw JSON: "x"'));
    });
  });
}
