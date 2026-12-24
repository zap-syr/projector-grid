import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/core/services/app_log_file.dart';
import 'package:projector_grid/features/workspace/domain/command_panel.dart';
import 'package:projector_grid/features/workspace/domain/custom_command.dart';

const _source = 'command_panel.json';

CommandPanel _read(Object? json) =>
    CommandPanel.fromJson(json, source: _source);

Map<String, dynamic> _panelJson({List<dynamic>? pages, Object? page = 'p-1'}) =>
    {
      'version': 1,
      'page': page,
      'pages': pages ?? [_page()],
    };

Map<String, dynamic> _page({
  String id = 'p-1',
  String name = 'Show',
  List<dynamic>? cards,
}) => {
  'id': id,
  'name': name,
  'cards': cards ?? [_card()],
};

Map<String, dynamic> _card({
  String id = 'c-1',
  String title = 'Picture',
  List<dynamic>? items,
}) => {
  'id': id,
  'title': title,
  'icon': 'image',
  'collapsed': false,
  'items': items ?? [_item()],
};

/// A Library item with an OSC name of its own, so reading it leaves it be.
Map<String, dynamic> _item({
  String id = 'i-1',
  String entry = 'picture-mode',
  Map<String, dynamic> more = const {'show': 'dropdown', 'pick': 'standard'},
}) => {'id': id, 'entry': entry, 'osc': 'osc-$id', ...more};

Map<String, dynamic> _rawItem(String id) => {
  'id': 'i-$id',
  'raw': {'id': id, 'name': 'Cmd $id', 'command': 'OSH:1'},
};

List<Map<String, dynamic>> _itemsOf(CommandPanel panel) => [
  for (final i in panel.toJson()['pages'][0]['cards'][0]['items'] as List)
    i as Map<String, dynamic>,
];

CommandPanel _withItems(List<dynamic> items) => _read(
  _panelJson(
    pages: [
      _page(cards: [_card(items: items)]),
    ],
  ),
);

void main() {
  late List<String> errors;
  late List<String> warnings;

  setUp(() {
    errors = [];
    warnings = [];
    AppLog.debugOnError = (source, error, stack) =>
        errors.add('$source: $error');
    AppLog.debugOnWarn = warnings.add;
  });

  tearDown(() {
    AppLog.debugOnError = null;
    AppLog.debugOnWarn = null;
  });

  group('reading and writing', () {
    test('reads the shape of a saved panel', () {
      final panel = _read({
        'version': 1,
        'page': 'p-2',
        'pages': [
          _page(
            cards: [
              {
                'id': 'c-1',
                'title': 'Picture',
                'icon': 'image',
                'collapsed': true,
                'items': [
                  _item(),
                  _item(
                    id: 'i-2',
                    more: {
                      'show': 'buttons',
                      'options': ['standard', 'cinema'],
                    },
                  ),
                  _item(
                    id: 'i-3',
                    entry: 'quad-pixel-drive',
                    more: {'label': 'QPD'},
                  ),
                  {
                    'id': 'i-4',
                    'raw': {
                      'id': '1734',
                      'name': 'House look',
                      'command': 'VXX:LOPI2=+00500',
                    },
                  },
                ],
              },
            ],
          ),
          _page(id: 'p-2', name: 'Rehearsal', cards: const []),
        ],
      });
      expect(panel.pages.map((p) => p.name), ['Show', 'Rehearsal']);
      expect(panel.page, 'p-2');
      expect(panel.currentPage.name, 'Rehearsal');
      final card = panel.pages.first.cards.single;
      expect(card.title, 'Picture');
      expect(card.icon, 'image');
      expect(card.collapsed, isTrue);
      final [dropdown, buttons, labelled, raw] = card.items;
      expect(dropdown.entry, 'picture-mode');
      expect(dropdown.show, PanelShow.dropdown);
      expect(dropdown.pick, 'standard');
      expect(dropdown.osc, 'osc-i-1');
      expect(buttons.show, PanelShow.buttons);
      expect(buttons.options, ['standard', 'cinema']);
      expect(labelled.label, 'QPD');
      expect(raw.raw!.id, '1734');
      expect(raw.raw!.name, 'House look');
      expect(raw.raw!.command, 'VXX:LOPI2=+00500');
      expect(raw.entry, isNull);
      expect(errors, isEmpty);
      expect(warnings, isEmpty);
    });

    test('writes what it read, in the same shape', () {
      final json = _panelJson(
        pages: [
          _page(
            cards: [
              _card(
                items: [
                  _item(),
                  _item(
                    id: 'i-2',
                    more: {
                      'show': 'buttons',
                      'options': ['standard', 'cinema'],
                    },
                  ),
                  _item(
                    id: 'i-3',
                    entry: 'quad-pixel-drive',
                    more: {'label': 'QPD'},
                  ),
                  _rawItem('1'),
                ],
              ),
            ],
          ),
        ],
      );
      expect(_read(json).toJson(), json);
    });

    test('writes the version, the page shown and the pages in order', () {
      final json = _read(
        _panelJson(
          pages: [
            _page(id: 'p-1', name: 'B'),
            _page(id: 'p-2', name: 'A'),
          ],
          page: 'p-2',
        ),
      ).toJson();
      expect(json['version'], 1);
      expect(json['page'], 'p-2');
      expect(
        [for (final p in json['pages'] as List) (p as Map)['id']],
        ['p-1', 'p-2'],
      );
    });

    test('goes through jsonEncode and back', () {
      final panel = _read(_panelJson());
      final again = _read(jsonDecode(panel.toJsonString()));
      expect(again.toJsonString(), panel.toJsonString());
    });

    test('writes show only for a Choice entry', () {
      final items = _itemsOf(
        _withItems([
          _item(entry: 'quad-pixel-drive', more: const {}),
          _item(id: 'i-2', more: {'show': 'buttons'}),
          _rawItem('1'),
        ]),
      );
      expect(items[0].containsKey('show'), isFalse);
      expect(items[1]['show'], 'buttons');
      expect(items[2].containsKey('show'), isFalse);
    });

    test('writes show for a number only when it is a slider', () {
      final panel = _withItems([
        _item(entry: 'contrast', more: {'show': 'slider', 'value': 40}),
        _item(id: 'i-2', entry: 'contrast', more: {'value': 40}),
      ]);
      expect(
        [for (final i in panel.pages.single.cards.single.items) i.show],
        [PanelShow.slider, PanelShow.number],
      );
      final items = _itemsOf(panel);
      expect(items[0]['show'], 'slider');
      expect(items[1].containsKey('show'), isFalse);
      expect(panel.toJson()['version'], 1);
      final again = _read(jsonDecode(panel.toJsonString()));
      expect(again.toJsonString(), panel.toJsonString());
      expect(errors, isEmpty);
      expect(warnings, isEmpty);
    });

    test('writes send for a number only when it is sent at once', () {
      final panel = _withItems([
        _item(entry: 'contrast', more: {'send': 'atOnce', 'value': 40}),
        _item(id: 'i-2', entry: 'contrast', more: {'send': 'withSet'}),
        _item(id: 'i-3', entry: 'contrast'),
        // A word of a newer version, and one that is none.
        _item(id: 'i-4', entry: 'contrast', more: {'send': 'twice'}),
        _item(id: 'i-5', entry: 'contrast', more: {'send': 7}),
        // Not a number.
        _item(id: 'i-6', more: {'send': 'atOnce'}),
      ]);
      expect(
        [for (final i in panel.pages.single.cards.single.items) i.send],
        [PanelSend.atOnce, for (var i = 0; i < 5; i++) PanelSend.withSet],
      );
      final items = _itemsOf(panel);
      expect(items[0]['send'], 'atOnce');
      expect(items.skip(1).any((i) => i.containsKey('send')), isFalse);
      expect(panel.toJson()['version'], 1);
      expect(
        _read(jsonDecode(panel.toJsonString())).toJsonString(),
        panel.toJsonString(),
      );
      expect(errors, isEmpty);
    });

    test('a panel of before sliders is written back as it was', () {
      final text = jsonEncode({
        'version': 1,
        'page': 'p-1',
        'pages': [
          {
            'id': 'p-1',
            'name': 'Show',
            'cards': [
              {
                'id': 'c-1',
                'title': 'Picture',
                'icon': 'image',
                'collapsed': false,
                'items': [
                  {
                    'id': 'i-1',
                    'entry': 'picture-mode',
                    'osc': 'picture-mode',
                    'show': 'dropdown',
                  },
                  {
                    'id': 'i-2',
                    'entry': 'contrast',
                    'osc': 'contrast',
                    'value': 40,
                  },
                ],
              },
            ],
          },
        ],
      });
      expect(_read(jsonDecode(text)).toJsonString(), text);
    });

    test('a look of another kind of item is the first of its own', () {
      final panel = _withItems([
        _item(more: {'show': 'slider'}),
        _item(id: 'i-2', more: {'show': 'number'}),
        _item(id: 'i-3', entry: 'contrast', more: {'show': 'buttons'}),
        _item(id: 'i-4', entry: 'contrast', more: {'show': 'dropdown'}),
        _item(id: 'i-5', entry: 'contrast', more: {'show': 'dial'}),
        _item(id: 'i-6', entry: 'contrast', more: {'show': 7}),
      ]);
      expect(
        [for (final i in panel.pages.single.cards.single.items) i.show],
        [
          PanelShow.dropdown,
          PanelShow.dropdown,
          for (var i = 0; i < 4; i++) PanelShow.number,
        ],
      );
      expect(
        [for (final i in _itemsOf(panel)) i['show']],
        ['dropdown', 'dropdown', null, null, null, null],
      );
    });

    test('keeps the number of a Value item as a person reads it', () {
      final panel = _withItems([
        _item(entry: 'contrast', more: {'value': 40}),
        _item(id: 'i-2', entry: 'hlg-system-gamma', more: {'value': 1.2}),
        _item(id: 'i-3', entry: 'balance', more: {'value': -5}),
        _item(id: 'i-4', entry: 'contrast', more: const {}),
      ]);
      // In memory the number is in the steps of its kind.
      expect(
        [for (final i in panel.pages.single.cards.single.items) i.value],
        [40, 120, -5, null],
      );
      final items = _itemsOf(panel);
      expect([for (final i in items) i['value']], [40, 1.2, -5, null]);
      expect(items[3].containsKey('value'), isFalse);
      final again = _read(jsonDecode(panel.toJsonString()));
      expect(again.toJsonString(), panel.toJsonString());
    });

    test('a stored value that is not a number of the entry reads as none', () {
      final panel = _withItems([
        _item(entry: 'contrast', more: {'value': '40'}),
        _item(id: 'i-2', entry: 'contrast', more: {'value': 99}),
        _item(id: 'i-3', entry: 'contrast', more: {'value': 4.5}),
        _item(id: 'i-4', entry: 'hlg-system-gamma', more: {'value': 1.205}),
        _item(id: 'i-5', entry: 'contrast', more: {'value': true}),
        // Infinite once scaled to the entry's steps.
        _item(id: 'i-6', entry: 'hlg-system-gamma', more: {'value': 1e307}),
      ]);
      final items = panel.pages.single.cards.single.items;
      expect(items, hasLength(6));
      for (final item in items) {
        expect(item.value, isNull, reason: item.id);
      }
    });

    test('writes a value only for a Value entry', () {
      final items = _itemsOf(
        _withItems([
          _item(more: {'value': 4}),
          _item(id: 'i-2', entry: 'periphery-focus', more: {'value': 4}),
          _rawItem('1'),
        ]),
      );
      for (final item in items) {
        expect(item.containsKey('value'), isFalse, reason: '$item');
      }
    });

    test('lists the raw commands in panel order across pages', () {
      final panel = _read(
        _panelJson(
          pages: [
            _page(
              cards: [
                _card(items: [_rawItem('1'), _item(), _rawItem('2')]),
                _card(id: 'c-2', items: [_rawItem('3')]),
              ],
            ),
            _page(
              id: 'p-2',
              cards: [
                _card(id: 'c-3', items: [_rawItem('4')]),
              ],
            ),
          ],
        ),
      );
      expect([for (final c in panel.rawCommands) c.id], ['1', '2', '3', '4']);
    });
  });

  group('the OSC name of an item', () {
    test('is written for a Library item and not for a raw one', () {
      final items = _itemsOf(_withItems([_item(), _rawItem('1')]));
      expect(items[0]['osc'], 'osc-i-1');
      expect(items[1].containsKey('osc'), isFalse);
    });

    test('a Library item without one gets one from its entry name', () {
      final panel = _withItems([
        {'id': 'i-1', 'entry': 'picture-mode'},
      ]);
      expect(panel.pages.single.cards.single.items.single.osc, 'picture-mode');
      expect(_itemsOf(panel).single['osc'], 'picture-mode');
    });

    test('a missing name comes from the label when there is one', () {
      final panel = _withItems([
        {'id': 'i-1', 'entry': 'picture-mode', 'label': 'Look!'},
      ]);
      expect(panel.pages.single.cards.single.items.single.osc, 'look');
    });

    test(
      'a stored name without a letter stays, only a missing one is made from '
      'the entry name',
      () {
        const label = '\u042f\u0440\u043a\u043e\u0441\u0442\u044c 2';
        final panel = _withItems([
          {'id': 'i-1', 'entry': 'picture-mode', 'label': label, 'osc': '2'},
          {'id': 'i-2', 'entry': 'picture-mode', 'label': label},
        ]);
        expect(
          [for (final i in panel.pages.single.cards.single.items) i.osc],
          ['2', 'picture-mode'],
        );
      },
    );

    test('two items that need the same name get -2 and -3 in order', () {
      final panel = _withItems([
        {'id': 'i-1', 'entry': 'picture-mode'},
        {'id': 'i-2', 'entry': 'picture-mode'},
        {'id': 'i-3', 'entry': 'picture-mode'},
      ]);
      expect(
        [for (final i in panel.pages.single.cards.single.items) i.osc],
        ['picture-mode', 'picture-mode-2', 'picture-mode-3'],
      );
    });

    test('a generated name avoids one that a later item already holds', () {
      final panel = _withItems([
        {'id': 'i-1', 'entry': 'picture-mode'},
        {'id': 'i-2', 'entry': 'picture-mode', 'osc': 'picture-mode'},
      ]);
      expect(
        [for (final i in panel.pages.single.cards.single.items) i.osc],
        ['picture-mode-2', 'picture-mode'],
      );
    });

    test('a name held twice stays with the first item', () {
      final panel = _withItems([
        _item(more: const {'osc': 'same'}),
        _item(id: 'i-2', more: const {'osc': 'same'}),
      ]);
      expect(
        [for (final i in panel.pages.single.cards.single.items) i.osc],
        ['same', 'picture-mode'],
      );
    });

    test('names are unique across pages', () {
      final panel = _read(
        _panelJson(
          pages: [
            _page(
              cards: [
                _card(
                  items: [
                    {'id': 'i-1', 'entry': 'gamma'},
                  ],
                ),
              ],
            ),
            _page(
              id: 'p-2',
              cards: [
                _card(
                  id: 'c-2',
                  items: [
                    {'id': 'i-2', 'entry': 'gamma'},
                  ],
                ),
              ],
            ),
          ],
        ),
      );
      expect(
        [
          for (final p in panel.pages)
            for (final c in p.cards)
              for (final i in c.items) i.osc,
        ],
        ['gamma', 'gamma-2'],
      );
    });

    test('a name that is not a slug is made again', () {
      final panel = _withItems([
        {'id': 'i-1', 'entry': 'picture-mode', 'osc': 'Not A Slug!'},
      ]);
      expect(panel.pages.single.cards.single.items.single.osc, 'picture-mode');
    });

    test('one that was filled in is written and reads back the same', () {
      final first = _withItems([
        {'id': 'i-1', 'entry': 'picture-mode'},
        {'id': 'i-2', 'entry': 'picture-mode'},
      ]);
      final second = _read(jsonDecode(first.toJsonString()));
      expect(second.toJsonString(), first.toJsonString());
    });

    test('an unknown item keeps its name and nothing else takes it', () {
      final panel = _withItems([
        {'id': 'i-1', 'entry': 'from-later', 'osc': 'picture-mode'},
        {'id': 'i-2', 'entry': 'picture-mode'},
      ]);
      final [unknown, known] = panel.pages.single.cards.single.items;
      expect(unknown.toJson()['osc'], 'picture-mode');
      expect(known.osc, 'picture-mode-2');
    });
  });

  group('what this version does not know', () {
    test('keeps an unknown entry and writes it back unchanged', () {
      final unknown = {
        'id': 'i-9',
        'entry': 'from-a-newer-version',
        'show': 'sliders',
        'pick': 'x',
        'future': {'a': 1},
      };
      final panel = _withItems([_item(), unknown]);
      final item = panel.pages.single.cards.single.items.last;
      expect(item.entry, 'from-a-newer-version');
      expect(item.isUnknownEntry, isTrue);
      expect(item.libraryEntry, isNull);
      expect(item.osc, isNull);
      expect(item.toJson(), unknown);
      expect(_itemsOf(panel)[1], unknown);
      expect(errors, isEmpty);
      expect(warnings, isEmpty);
    });

    test('an unknown entry keeps its json through a change', () {
      final unknown = {'id': 'i-9', 'entry': 'later', 'extra': true};
      final item = _withItems([unknown]).pages.single.cards.single.items.single;
      expect(
        item.copyWith(label: 'x', pick: 'y', show: PanelShow.buttons).toJson(),
        unknown,
      );
    });

    test('keeps an icon key it does not know', () {
      final card = _read(
        _panelJson(
          pages: [
            _page(
              cards: [
                {..._card(), 'icon': 'future-icon'},
              ],
            ),
          ],
        ),
      ).pages.single.cards.single;
      expect(card.icon, 'future-icon');
      expect(card.toJson()['icon'], 'future-icon');
    });

    test('keeps a pick and options of an option it does not know', () {
      final item = _withItems([
        _item(
          more: {
            'show': 'buttons',
            'options': ['standard', 'later-option'],
            'pick': 'later-option',
          },
        ),
      ]).pages.single.cards.single.items.single;
      expect(item.options, ['standard', 'later-option']);
      expect(item.pick, 'later-option');
      expect(item.toJson()['pick'], 'later-option');
    });
  });

  group('a part that cannot be read', () {
    test('a root that is not an object quarantines the file', () {
      expect(() => _read([1, 2]), throwsFormatException);
      expect(() => _read('text'), throwsFormatException);
      expect(() => _read(null), throwsFormatException);
    });

    test('a bad page is dropped alone and logged with its position', () {
      final panel = _read(
        _panelJson(
          pages: [
            _page(id: 'p-1', name: 'One'),
            {'name': 'no id'},
            _page(id: 'p-3', name: 'Three'),
          ],
        ),
      );
      expect(panel.pages.map((p) => p.name), ['One', 'Three']);
      expect(errors, hasLength(1));
      expect(errors.single, contains('Command panel load: page 2 of 3'));
      expect(errors.single, contains(_source));
      expect(errors.single, contains('raw JSON: {"name":"no id"}'));
    });

    test('a bad card is dropped alone', () {
      final panel = _read(
        _panelJson(
          pages: [
            _page(
              cards: [
                _card(id: 'c-1', title: 'One'),
                'not a card',
                _card(id: 'c-3', title: 'Three'),
              ],
            ),
          ],
        ),
      );
      expect(panel.pages.single.cards.map((c) => c.title), ['One', 'Three']);
      expect(errors, hasLength(1));
      expect(errors.single, contains('card 2 of 3 on page 1 of 1'));
      expect(errors.single, contains('raw JSON: "not a card"'));
    });

    test('a bad item is dropped alone', () {
      final panel = _withItems([
        _item(),
        {'id': 1},
        _item(id: 'i-3'),
      ]);
      expect(panel.pages.single.cards.single.items.map((i) => i.id), [
        'i-1',
        'i-3',
      ]);
      expect(errors, hasLength(1));
      expect(errors.single, contains('item 2 of 3 on card 1 of 1 on page 1'));
      expect(errors.single, contains('raw JSON: {"id":1}'));
    });

    test('an item with both an entry and a raw command is dropped', () {
      final panel = _withItems([
        {
          'id': 'i-1',
          'entry': 'picture-mode',
          'raw': {'id': '1', 'name': 'A', 'command': 'OSH:1'},
        },
        {'id': 'i-2'},
      ]);
      expect(panel.pages.single.cards.single.items, isEmpty);
      expect(errors, hasLength(2));
    });

    test('a raw command without a name is dropped', () {
      final panel = _withItems([
        {
          'id': 'i-1',
          'raw': {'id': '1', 'command': 'OSH:1'},
        },
      ]);
      expect(panel.rawCommands, isEmpty);
      expect(errors, hasLength(1));
    });

    test('the raw json in the log stops at 300 characters', () {
      _withItems([
        {'id': 1, 'pad': 'x' * 500},
      ]);
      final line = errors.single;
      final raw = line.substring(
        line.indexOf('raw JSON: ') + 'raw JSON: '.length,
      );
      expect(raw.length, 303);
      expect(raw, endsWith('...'));
    });

    test('two bad items differ in the first line of their log', () {
      _withItems([
        {'id': 1},
        {'id': 2},
      ]);
      expect(errors, hasLength(2));
      expect(errors[0].split('\n').first, isNot(errors[1].split('\n').first));
    });

    test('a value of the wrong type falls back and is logged without it', () {
      final panel = _read(
        _panelJson(
          pages: [
            _page(
              cards: [
                {
                  'id': 'c-1',
                  'title': 7,
                  'icon': 3,
                  'collapsed': 'yes',
                  'items': [
                    {
                      'id': 'i-1',
                      'entry': 'picture-mode',
                      'osc': 'picture-mode',
                      'show': 'sliders',
                      'label': 5,
                      'pick': 6,
                    },
                  ],
                },
              ],
            ),
          ],
        ),
      );
      final card = panel.pages.single.cards.single;
      expect(card.title, '');
      expect(card.icon, 'tune');
      expect(card.collapsed, isFalse);
      final item = card.items.single;
      expect(item.show, PanelShow.dropdown);
      expect(item.label, isNull);
      expect(item.pick, isNull);
      expect(errors, isEmpty);
      expect(warnings, isNotEmpty);
      expect(warnings.join(), isNot(contains('sliders')));
    });
  });

  group('the shape of the whole panel', () {
    test('a file without pages is one empty page named Panel', () {
      final panel = _read({'version': 1, 'page': 'p-9', 'pages': []});
      expect(panel.pages, hasLength(1));
      expect(panel.pages.single.name, 'Panel');
      expect(panel.pages.single.cards, isEmpty);
      expect(panel.page, panel.pages.single.id);
    });

    test('every page unreadable is one empty page named Panel', () {
      final panel = _read({
        'pages': [
          1,
          {'x': 1},
        ],
      });
      expect(panel.pages.single.name, 'Panel');
      expect(errors, hasLength(2));
    });

    test('a page that is gone shows the first one', () {
      final panel = _read(
        _panelJson(
          pages: [
            _page(id: 'p-1', name: 'One'),
            _page(id: 'p-2', name: 'Two'),
          ],
          page: 'p-7',
        ),
      );
      expect(panel.page, 'p-1');
      expect(panel.currentPage.name, 'One');
    });

    test('a missing page key shows the first page', () {
      final panel = _read({
        'pages': [_page(id: 'p-4', name: 'Four')],
      });
      expect(panel.page, 'p-4');
    });

    test('an empty panel has one page', () {
      final panel = CommandPanel.empty();
      expect(panel.pages.single.name, 'Panel');
      expect(panel.currentPage, same(panel.pages.single));
      expect(panel.rawCommands, isEmpty);
    });

    test('a raw command is a custom command', () {
      final panel = _withItems([
        {
          'id': 'i-1',
          'raw': {'id': '5', 'name': 'House Lights!', 'command': 'OSH:1'},
        },
      ]);
      expect(panel.rawCommands.single, isA<CustomCommand>());
      expect(panel.rawCommands.single.oscSlug, 'house-lights');
    });
  });
}
