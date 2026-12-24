import 'dart:convert';
import 'dart:io';

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/command_panel.dart';
import 'package:projector_grid/features/workspace/domain/command_panel_edit.dart';
import 'package:projector_grid/features/workspace/domain/custom_command.dart';
import 'package:projector_grid/features/workspace/domain/panel_file.dart';
import 'package:projector_grid/features/workspace/presentation/providers/command_panel_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/event_log_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/confirm_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/dialog_parts.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/file_failure_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/mode_tile.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/custom_tooltip.dart';

import '../helpers/app_fonts.dart';
import '../helpers/app_harness.dart';
import '../helpers/dialog_button_ring.dart';
import '../helpers/fake_panel_file_dialogs.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/focus_ring_probe.dart';
import '../helpers/panel_edit_harness.dart';
import '../helpers/panel_values_harness.dart';
import '../helpers/poll.dart';
import '../helpers/press_guard.dart';
import '../helpers/test_config_dir.dart';

const _copy = 'Command panel 2026-03-04 05-06.pgpanel';

/// A file with one page the panel of the harness has too, one it does not
/// have, two OSC names it has and two custom commands.
const _filePanel = CommandPanel(
  page: 'p-2',
  pages: [
    PanelPage(
      id: 'p-1',
      name: 'Show',
      cards: [
        PanelCard(
          id: 'c-1',
          title: 'Looks',
          icon: 'code',
          items: [
            PanelItem(
              id: 'i-1',
              raw: CustomCommand(id: '1', name: 'Night look', command: 'ABC:1'),
            ),
            PanelItem(
              id: 'i-2',
              raw: CustomCommand(
                id: '2',
                name: 'Lobby preset',
                command: 'XYZ:+10',
              ),
            ),
            PanelItem(id: 'i-3', entry: 'picture-mode', osc: 'picture-mode'),
          ],
        ),
      ],
    ),
    PanelPage(
      id: 'p-2',
      name: 'Lobby',
      cards: [
        PanelCard(
          id: 'c-2',
          title: 'Values',
          icon: 'tune',
          items: [
            PanelItem(id: 'i-4', entry: 'quad-pixel-drive', osc: 'qpd'),
            PanelItem(
              id: 'contrast',
              entry: 'contrast',
              value: 7,
              osc: 'level',
            ),
          ],
        ),
      ],
    ),
  ],
);

const _blank = CommandPanel(
  page: 'p-1',
  pages: [PanelPage(id: 'p-1', name: 'Page 1')],
);

final _add = find.widgetWithText(ModeTile, 'Add pages');
final _replace = find.widgetWithText(ModeTile, 'Replace panel');
final _button = find.byKey(const ValueKey('dialog-footer-action'));
final _dialog = find
    .descendant(of: find.byType(Dialog), matching: find.byType(Material))
    .first;

void main() {
  final configDir = useTempConfigDir();
  setUpAll(loadAppFonts);
  late PanelEditHarness h;
  setUp(() => h = PanelEditHarness(configDir));

  Finder key(String k) => find.byKey(ValueKey(k));

  String inDir(String name) =>
      '${configDir().path}${Platform.pathSeparator}$name';

  /// A file that cannot be written: its temp file is a folder.
  Directory block(String name) => Directory(inDir('$name.tmp'))..createSync();

  List<String> pageNames() => [for (final p in h.panel.pages) p.name];

  List<String> events() => [
    for (final e in h.container.read(eventLogProvider)) e.message,
  ];

  /// What the text widgets on screen say, rich text included.
  bool says(String text) =>
      find.textContaining(text, findRichText: true).evaluate().isNotEmpty;

  /// A widget test at the time in the name of the copy.
  void test(String name, Future<void> Function(WidgetTester tester) body) =>
      testWidgets(
        name,
        (tester) => withClock(
          Clock.fixed(DateTime(2026, 3, 4, 5, 6, 7)),
          () => body(tester),
        ),
      );

  /// The user has chosen the file at [path] in the open window.
  Future<void> choose(WidgetTester tester, String path) async {
    h.fileDialogs.opened.last.answer(path);
    await pollUntilPumped(
      tester,
      () => find.byType(Dialog).evaluate().isNotEmpty,
      reason: 'the dialog for $path',
    );
    await tester.pumpAndSettle();
  }

  String write(String text, [String name = 'Main Stage.pgpanel']) {
    File(inDir(name)).writeAsStringSync(text);
    return inDir(name);
  }

  /// `Import Panel...` and a file with [text], up to the open dialog. With
  /// [wait] the time in which it takes no press is over.
  Future<void> open(
    WidgetTester tester, {
    String? text,
    String name = 'Main Stage.pgpanel',
    bool wait = true,
  }) async {
    await h.menu(tester, 'panel-menu', 'import');
    await choose(tester, write(text ?? panelFileText(_filePanel), name));
    if (wait) await passPressGuard(tester);
  }

  Future<void> click(WidgetTester tester, Finder target) async {
    await tester.tap(target, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
  }

  Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyEvent(key);
    await tester.pumpAndSettle();
  }

  group('the menu', () {
    test('has the two rows between the pages and the delete', (tester) async {
      await h.pump(tester);
      await h.menu(tester, 'panel-menu');
      final rows = [
        for (final id in ['manage-pages', 'import', 'export', 'delete-page'])
          tester.getRect(key('panel-menu-$id')),
      ];
      expect(rows[1].top - rows[0].bottom, 13, reason: 'a divider');
      expect(rows[2].top, rows[1].bottom);
      expect(rows[3].top - rows[2].bottom, 13, reason: 'a divider');
      expect(find.text('Import Panel...'), findsOneWidget);
      expect(find.text('Export Panel...'), findsOneWidget);
    });

    bool on(WidgetTester tester, String row) =>
        tester
            .widget<MenuItemButton>(
              find.descendant(
                of: key('panel-menu-$row'),
                matching: find.byType(MenuItemButton),
              ),
            )
            .onPressed !=
        null;

    test('an empty panel can be imported into, not exported', (tester) async {
      await h.pump(tester, panel: _blank);
      await h.menu(tester, 'panel-menu');
      expect(on(tester, 'import'), isTrue);
      expect(on(tester, 'export'), isFalse);
    });

    test('no second file window opens beside the first', (tester) async {
      await h.pump(tester);
      await h.menu(tester, 'panel-menu', 'import');
      await h.menu(tester, 'panel-menu');
      expect(on(tester, 'import'), isFalse);
      expect(on(tester, 'export'), isFalse);
      h.fileDialogs.opened.single.answer(null);
      await tester.pumpAndSettle();
      expect(on(tester, 'import'), isTrue);
      expect(on(tester, 'export'), isTrue);
      expect(find.byType(Dialog), findsNothing);
    });

    // 800 x 600 with the title bar and the frame of the window taken off.
    for (final scale in [1.0, 1.3]) {
      test('is all in sight in the smallest window, text $scale', (
        tester,
      ) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.windows;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await pumpApp(
          tester,
          FakeProtocolService(),
          overrides: FakePanelFileDialogs().overrides,
        );
        tester.view.physicalSize = const Size(784, 561);
        await tester.pumpAndSettle();
        await click(tester, key('panel-menu'));
        final button = tester.getRect(key('panel-menu'));
        final first = tester.getRect(key('panel-menu-edit'));
        final last = tester.getRect(key('panel-menu-delete-page'));
        // Too tall to go under the button: it opens beside it, as the second
        // click of a double click on the button must not press a row.
        expect(first.right, lessThan(button.left));
        expect(first.top, greaterThan(0));
        expect(last.bottom, 561 - 12 - 6, reason: 'the margin of the window');
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        // Under it as soon as it fits.
        final fits = button.bottom + 4 + 424 + 12;
        for (final (height, under) in [(fits, true), (fits - 1, false)]) {
          tester.view.physicalSize = Size(784, height);
          await tester.pumpAndSettle();
          await click(tester, key('panel-menu'));
          final row = tester.getRect(key('panel-menu-edit'));
          expect(row.top == button.bottom + 4 + 6, under, reason: '$height');
          expect(row.right < button.left, !under, reason: '$height');
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await tester.pumpAndSettle();
        }
        debugDefaultTargetPlatformOverride = null;
      });
    }

    test('from General both show the Panel', (tester) async {
      for (final row in ['import', 'export']) {
        await tester.pumpWidget(const SizedBox());
        h = PanelEditHarness(configDir);
        await h.pump(tester, openPanelTab: false);
        expect(key('panel-page-switcher'), findsNothing);
        await h.menu(tester, 'panel-menu', row);
        expect(key('panel-page-switcher'), findsOneWidget);
        h.fileDialogs.opened.single.answer(null);
        await tester.pumpAndSettle();
      }
    });
  });

  group('the import dialog', () {
    for (final dark in [true, false]) {
      test('says what is in the file, ${dark ? 'dark' : 'light'}', (
        tester,
      ) async {
        await h.pump(
          tester,
          theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
        );
        await open(tester);
        expect(find.text('Main Stage.pgpanel'), findsOneWidget);
        expect(
          find.text('2 pages, 5 commands, 2 of them custom'),
          findsOneWidget,
        );
        expect(find.text('1 card, 3 commands'), findsOneWidget);
        expect(find.text('1 card, 2 commands'), findsOneWidget);
        expect(find.text('2 custom commands'), findsOneWidget);
        expect(find.text('Night look'), findsOneWidget);
        expect(find.text('ABC:1'), findsOneWidget);
        expect(find.text('XYZ:+10'), findsOneWidget);
        expect(find.text('Nothing is sent to a projector'), findsOneWidget);
        expect(tester.widget<ModeTile>(_add).selected, isTrue);
        expect(tester.widget<ModeTile>(_replace).selected, isFalse);
        expect(
          says('2 pages come after your own 2, Show is added as Show 2'),
          isTrue,
        );
        expect(says('2 OSC names are taken, the added ones'), isTrue);
        expect(tester.takeException(), isNull);
      });
    }

    test('has the measures of the design', (tester) async {
      await h.pump(tester);
      await open(tester);
      expect(tester.getSize(_dialog).width, 600);
      expect(tester.getSize(_add), const Size(272, 54));
      expect(tester.getSize(find.byType(WhatChangesBox)).height, 124);
      expect(tester.getSize(find.byType(DialogFooter)).height, 61);
      // 11 + 30 + 6 + 2 x 28 + 11, and the border.
      expect(tester.getSize(key('panel-import-pages')).height, 116);
    });

    test('Add pages adds, shows the first one and sends nothing', (
      tester,
    ) async {
      await h.pump(tester);
      final own = [for (final p in h.panel.pages) p.toJson()];
      await open(tester);
      await click(tester, _button);
      expect(find.byType(Dialog), findsNothing);
      expect(pageNames(), ['Show', 'Stage', 'Show 2', 'Lobby']);
      expect(h.panel.currentPage.name, 'Show 2');
      expect([for (final p in h.panel.pages.take(2)) p.toJson()], own);
      expect(find.text('Night look'), findsOneWidget);
      expect(h.saved()['pages'], hasLength(4));
      expect(events(), [
        '2 pages added to the command panel from Main Stage.pgpanel',
      ]);
      expect(h.fake.sentCommands, isEmpty);
    });

    test('Replace panel replaces after the copy it named', (tester) async {
      await h.pump(tester);
      final before = h.panel.toJsonString();
      await open(tester);
      await click(tester, _replace);
      expect(
        says('Your 2 pages, 6 commands and their OSC names are removed'),
        isTrue,
      );
      expect(find.text(_copy, findRichText: true), findsOneWidget);
      await click(tester, _button);
      expect(find.byType(Dialog), findsNothing);
      expect(pageNames(), ['Show', 'Lobby']);
      expect(h.panel.currentPage.name, 'Lobby');
      final copy = readPanelFile(File(inDir(_copy)).readAsBytesSync());
      expect((copy as PanelFile).panel.toJsonString(), before);
      expect(events(), ['Command panel replaced, copy: $_copy']);
      expect(h.fake.sentCommands, isEmpty);
    });

    for (final scale in [1.0, 1.3, 2.0]) {
      for (final long in [false, true]) {
        test('another pick moves nothing, text $scale'
            '${long ? ', long names' : ''}', (tester) async {
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
          final name = long ? 'The big stage of the second hall ' * 6 : 'Show';
          await h.pump(tester, panel: renamePage(editPanel, 'p-1', name));
          // What the panel behind it does with this text is not looked at.
          tester.takeException();
          await open(
            tester,
            text: panelFileText(renamePage(_filePanel, 'p-1', name)),
          );
          List<Rect> places() => [
            for (final f in [
              _dialog,
              key('panel-import-custom'),
              _add,
              _replace,
              find.byType(WhatChangesBox),
              find.byType(DialogFooter),
              find.text('Cancel'),
              _button,
            ])
              tester.getRect(f),
          ];
          final before = places();
          await click(tester, _replace);
          expect(places(), before);
          // Nor does the failure.
          block(_copy);
          await click(tester, _button);
          expect(says('The copy could not be saved'), isTrue);
          expect(places(), before);
          await click(tester, _add);
          expect(places(), before);
          expect(tester.takeException(), isNull);
        });
      }
    }

    test('an empty panel is filled without a choice', (tester) async {
      await h.pump(tester, panel: _blank);
      await open(tester);
      expect(find.byType(ModeTile), findsNothing);
      expect(find.byType(WhatChangesBox), findsNothing);
      expect(
        find.text('Your panel is empty, these pages fill it'),
        findsOneWidget,
      );
      expect(hasFocusInside(tester, _button), isTrue);
      await click(tester, _button);
      expect(pageNames(), ['Show', 'Lobby']);
      expect(File(inDir(_copy)).existsSync(), isFalse);
    });

    test('what is wrong with the file comes first', (tester) async {
      final json = jsonDecode(panelFileText(_filePanel)) as Map;
      final pages = (json['panel'] as Map)['pages'] as List;
      final items = ((pages[1] as Map)['cards'] as List).first['items'] as List;
      items
        ..add({'id': 'x', 'entry': 'stage-dimmer', 'label': 'Stage dimmer'})
        ..addAll(List<int>.filled(11, 1));
      pages.add('broken');
      await h.pump(tester);
      await open(tester, text: jsonEncode(json));
      expect(find.text('12 parts cannot be read'), findsOneWidget);
      expect(find.text('Command 4'), findsOneWidget);
      expect(find.text('Command 8'), findsOneWidget);
      expect(find.text('card Values, page Lobby'), findsNWidgets(6));
      expect(find.text('Command 9'), findsNothing);
      expect(find.text('and 7 more'), findsOneWidget);
      expect(
        find.text('1 command is not available in this version'),
        findsOneWidget,
      );
      expect(find.text('Stage dimmer'), findsOneWidget);
      final amber = AppStatusColors.of(tester.element(_dialog)).warning;
      final tops = [
        for (final card in ['unread', 'unknown', 'pages', 'custom'])
          tester.getTopLeft(key('panel-import-$card')).dy,
      ];
      expect(tops, [...tops]..sort());
      for (final (card, warns) in [
        ('unread', true),
        ('unknown', true),
        ('pages', false),
      ]) {
        final border = tester
            .widget<DialogCard>(
              find.descendant(
                of: key('panel-import-$card'),
                matching: find.byType(DialogCard),
              ),
            )
            .borderColor;
        expect(border, warns ? amber : isNull, reason: card);
      }
    });

    test('a long list scrolls under what stays, also by key', (tester) async {
      final big = CommandPanel(
        page: 'p-1',
        pages: [
          for (var p = 1; p <= 7; p++)
            PanelPage(
              id: 'p-$p',
              name: 'Page number $p',
              cards: [
                PanelCard(
                  id: 'c-$p',
                  title: 'Card',
                  items: [
                    if (p == 1)
                      for (var i = 1; i <= 20; i++)
                        PanelItem(
                          id: 'i-$i',
                          raw: CustomCommand(
                            id: '$i',
                            name: 'Look $i',
                            command: 'ABC:$i',
                          ),
                        ),
                  ],
                ),
              ],
            ),
        ],
      );
      for (final scale in [1.0, 1.3]) {
        await tester.pumpWidget(const SizedBox());
        h = PanelEditHarness(configDir);
        await h.pump(tester);
        tester.view.physicalSize = const Size(800, 600);
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await tester.pumpAndSettle();
        tester.takeException();
        await open(tester, text: panelFileText(big));
        const window = Rect.fromLTWH(0, 0, 800, 600);
        for (final f in [_add, _replace, _button, find.text('Cancel')]) {
          final rect = tester.getRect(f);
          expect(window.expandToInclude(rect), window, reason: '$scale');
        }
        final list = tester.getRect(find.byType(DialogScrollBody).last);
        expect(list.height, greaterThan(scale == 1 ? 180 : 90));
        final last = find.text('Look 20');
        expect(list.contains(tester.getCenter(last)), isFalse);
        for (var i = 0; i < 20; i++) {
          await press(tester, LogicalKeyboardKey.pageDown);
        }
        expect(list.contains(tester.getCenter(last)), isTrue);
        expect(tester.takeException(), isNull);
      }
    });

    test('long names are cut and said in a tooltip', (tester) async {
      final long = 'A name that somebody typed for the second hall ' * 4;
      final command = 'ABC:${'1234567890' * 12}';
      final panel = CommandPanel(
        page: 'p-1',
        pages: [
          PanelPage(
            id: 'p-1',
            name: long,
            cards: [
              PanelCard(
                id: 'c-1',
                title: long,
                items: [
                  PanelItem(
                    id: 'i-1',
                    raw: CustomCommand(id: '1', name: long, command: command),
                  ),
                  PanelItem(
                    id: 'i-2',
                    raw: CustomCommand(id: '2', name: 'B', command: 'ABC:2'),
                  ),
                ],
              ),
            ],
          ),
        ],
      );
      await h.pump(tester);
      await open(tester, text: panelFileText(panel));
      expect(tester.takeException(), isNull);
      bool cut(String text) => tester
          .widget<CustomTooltip>(
            find
                .ancestor(
                  of: find.text(text).last,
                  matching: find.byType(CustomTooltip),
                )
                .first,
          )
          .enabled;
      expect(cut(long), isTrue);
      expect(cut(command), isTrue);
      expect(cut('ABC:2'), isFalse);
      // The name keeps its part of the row beside a long command.
      expect(tester.getSize(find.text(long).last).width, greaterThan(150));
    });
  });

  group('no accident', () {
    test('what the file window leaves behind presses nothing', (tester) async {
      await h.pump(tester);
      final before = h.panel;
      await open(tester, wait: false);
      // The second click of a double click, wherever it falls.
      for (final f in [
        _replace,
        _button,
        find.text('Cancel'),
        find.byTooltip('Close'),
      ]) {
        await tester.tap(f, kind: PointerDeviceKind.mouse);
        await tester.pump(const Duration(milliseconds: 10));
      }
      await tester.tapAt(const Offset(20, 700), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsOneWidget);
      expect(tester.widget<ModeTile>(_add).selected, isTrue);
      expect(h.panel, same(before));
    });

    test('nor does the Enter that is still down', (tester) async {
      await h.pump(tester);
      final before = h.panel;
      await h.menu(tester, 'panel-menu', 'import');
      await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
      await choose(tester, write(panelFileText(_filePanel)));
      await passPressGuard(tester);
      for (final target in [_add, _replace, _button]) {
        expect(await tabOnto(tester, target), isTrue);
        for (var i = 0; i < 5; i++) {
          await tester.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
          await tester.pumpAndSettle();
        }
      }
      expect(find.byType(Dialog), findsOneWidget);
      expect(tester.widget<ModeTile>(_add).selected, isTrue);
      expect(h.panel, same(before));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
      await press(tester, LogicalKeyboardKey.enter);
      expect(find.byType(Dialog), findsNothing);
    });

    // The key goes on in the app once the file window has closed, on the menu's
    // button.
    for (final held in [LogicalKeyboardKey.enter, LogicalKeyboardKey.space]) {
      for (final (name, text, title) in [
        ('the dialog', panelFileText(_filePanel), 'Import Panel'),
        ('the error dialog', '{}', 'Panel not imported'),
      ]) {
        for (final (moment, repeats) in [
          ('as it is on its way', null),
          ('just before it', 0),
          ('long before it', 6),
        ]) {
          test('nor does ${held.debugName} open a menu behind $name, '
              '$moment', (tester) async {
            await h.pump(tester);
            final before = h.panel;
            await h.menu(tester, 'panel-menu', 'import');
            final path = write(text);
            if (repeats == null) {
              h.fileDialogs.opened.last.answer(path);
              await tester.sendKeyDownEvent(held);
            } else {
              await tester.sendKeyDownEvent(held);
              await tester.pump();
              for (var i = 0; i < repeats; i++) {
                await tester.pump(const Duration(milliseconds: 33));
                await tester.sendKeyRepeatEvent(held);
              }
              expect(key('panel-menu-import'), findsOneWidget);
              h.fileDialogs.opened.last.answer(path);
            }
            await pollUntilPumped(
              tester,
              () => find.byType(Dialog).evaluate().isNotEmpty,
              reason: 'the dialog',
            );
            for (var i = 0; i < 20; i++) {
              await tester.pump(const Duration(milliseconds: 33));
              await tester.sendKeyRepeatEvent(held);
            }
            await tester.sendKeyUpEvent(held);
            await tester.pumpAndSettle();
            expect(find.text(title), findsOneWidget);
            expect(find.byType(MenuItemButton), findsNothing);
            expect(hasFocusInside(tester, find.byType(Dialog)), isTrue);
            await passPressGuard(tester);
            await press(tester, LogicalKeyboardKey.escape);
            expect(find.byType(Dialog), findsNothing);
            expect(find.byType(MenuItemButton), findsNothing);
            expect(hasFocusInside(tester, key('panel-menu')), isTrue);
            expect(h.panel, same(before));
            expect(h.fake.sentCommands, isEmpty);
          });
        }
      }
    }

    test('a menu opened under the file window closes', (tester) async {
      await h.pump(tester);
      await h.edit(tester);
      for (final menu in ['panel-menu', 'panel-item-menu-i-1']) {
        await h.menu(tester, 'panel-menu', 'import');
        await h.menu(tester, menu);
        expect(find.byType(MenuItemButton), findsWidgets);
        await choose(tester, write(panelFileText(_filePanel)));
        expect(find.byType(MenuItemButton), findsNothing);
        await passPressGuard(tester);
        await press(tester, LogicalKeyboardKey.escape);
        expect(find.byType(MenuItemButton), findsNothing);
        expect(panelIsEditing(), isTrue);
      }
    });

    test('Enter on a tile only picks', (tester) async {
      await h.pump(tester);
      final before = h.panel;
      await open(tester);
      expect(hasFocusInside(tester, _add), isTrue);
      await press(tester, LogicalKeyboardKey.enter);
      await press(tester, LogicalKeyboardKey.arrowRight);
      expect(hasFocusInside(tester, _replace), isTrue);
      expect(tester.widget<ModeTile>(_replace).selected, isFalse);
      await press(tester, LogicalKeyboardKey.enter);
      expect(tester.widget<ModeTile>(_replace).selected, isTrue);
      await press(tester, LogicalKeyboardKey.enter);
      expect(find.byType(Dialog), findsOneWidget);
      expect(h.panel, same(before));
      expect(await tabOnto(tester, _button, limit: 3), isTrue);
      await press(tester, LogicalKeyboardKey.enter);
      expect(pageNames(), ['Show', 'Lobby']);
    });

    test('the second click on the button hits nothing under it', (
      tester,
    ) async {
      await h.pump(tester);
      await open(tester);
      final at = tester.getCenter(_button);
      await click(tester, _button);
      final after = h.panel;
      await tester.tapAt(at, kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(h.panel, same(after));
      expect(h.fake.sentCommands, isEmpty);
    });
  });

  group('leaving it', () {
    final ways = <String, Future<void> Function(WidgetTester)>{
      'Cancel': (tester) => click(tester, find.text('Cancel')),
      'the cross': (tester) => click(tester, find.byTooltip('Close')),
      'Esc': (tester) => press(tester, LogicalKeyboardKey.escape),
      'a click beside it': (tester) async {
        await tester.tapAt(
          const Offset(20, 700),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pumpAndSettle();
      },
    };
    for (final MapEntry(key: name, value: leave) in ways.entries) {
      test('$name changes nothing and gives the focus back', (tester) async {
        await h.pump(tester);
        final before = h.panel;
        final files = configDir().listSync().length;
        // By key: the focus is on the menu's button then.
        expect(await tabOnto(tester, key('panel-menu')), isTrue);
        await press(tester, LogicalKeyboardKey.enter);
        for (var i = 0; i < 7; i++) {
          await press(tester, LogicalKeyboardKey.arrowDown);
        }
        expect(hasFocusInside(tester, key('panel-menu-import')), isTrue);
        await press(tester, LogicalKeyboardKey.enter);
        await choose(tester, write(panelFileText(_filePanel)));
        await passPressGuard(tester);
        await click(tester, _replace);
        await leave(tester);
        expect(find.byType(Dialog), findsNothing);
        expect(h.panel, same(before));
        expect(configDir().listSync().length, files + 1, reason: 'the file');
        expect(hasFocusInside(tester, key('panel-menu')), isTrue);
        expect(events(), isEmpty);
      });
    }

    test('a held Esc does not end Edit mode behind it', (tester) async {
      await h.pump(tester);
      await h.edit(tester);
      await open(tester);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
      for (var i = 0; i < 3; i++) {
        await tester.sendKeyRepeatEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
      }
      await tester.sendKeyUpEvent(LogicalKeyboardKey.escape);
      expect(panelIsEditing(), isTrue);
    });
  });

  group('a failure', () {
    test('of the copy is said in the footer until it works', (tester) async {
      final semantics = tester.ensureSemantics();
      await h.pump(tester);
      final before = h.panel;
      await open(tester);
      await click(tester, _replace);
      final blocker = block(_copy);
      expect(await tabOnto(tester, _button), isTrue);
      await press(tester, LogicalKeyboardKey.enter);
      expect(h.panel, same(before));
      expect(events(), isEmpty);
      final note = tester.getSemantics(key('panel-import-note'));
      expect(
        note.label,
        'The copy could not be saved,\nso your panel was not replaced',
      );
      expect(note.flagsCollection.isLiveRegion, isTrue);
      expect(hasFocusInside(tester, _button), isTrue);

      blocker.deleteSync();
      await passPressGuard(tester);
      await press(tester, LogicalKeyboardKey.enter);
      expect(find.byType(Dialog), findsNothing);
      expect(pageNames(), ['Show', 'Lobby']);
      semantics.dispose();
    });

    test('is over with another pick', (tester) async {
      await h.pump(tester);
      await open(tester);
      await click(tester, _replace);
      block(_copy);
      await click(tester, _button);
      expect(says('The copy could not be saved'), isTrue);
      await passPressGuard(tester);
      await click(tester, _add);
      expect(find.text('Nothing is sent to a projector'), findsOneWidget);
      await click(tester, _button);
      expect(pageNames(), hasLength(4));
    });

    test('of the panel itself leaves it as it was', (tester) async {
      await h.pump(tester);
      final before = h.panel;
      await open(tester);
      block('command_panel.json');
      for (final way in [_add, _replace]) {
        await click(tester, way);
        await click(tester, _button);
        expect(says('The new panel could not be saved'), isTrue);
        await passPressGuard(tester);
      }
      expect(h.panel, same(before));
      expect(File(inDir(_copy)).existsSync(), isFalse);
      expect(events(), isEmpty);
    });
  });

  group('while it is open', () {
    void change(CommandPanel Function(CommandPanel) edit) =>
        h.container.read(commandPanelProvider.notifier).edit(edit);

    test('it follows the panel', (tester) async {
      await h.pump(tester);
      await open(tester);
      change((p) => renamePage(p, 'p-1', 'Front'));
      change((p) => setItemOsc(p, 'i-1', 'mode')!);
      await tester.pumpAndSettle();
      expect(says('2 pages come after your own 2'), isTrue);
      expect(says('Show is added as'), isFalse);
      expect(says('1 OSC name is taken'), isTrue);
      await click(tester, _replace);
      change((p) => deletePage(p, 'p-2'));
      await tester.pumpAndSettle();
      expect(says('Your page, 5 commands'), isTrue);
      // A file of that name appeared.
      File(inDir(_copy)).writeAsStringSync('mine');
      change((p) => renamePage(p, 'p-1', 'Rear'));
      await tester.pumpAndSettle();
      final second = _copy.replaceFirst('.pgpanel', ' (2).pgpanel');
      expect(find.text(second, findRichText: true), findsOneWidget);
      await click(tester, _button);
      expect(File(inDir(_copy)).readAsStringSync(), 'mine');
      expect(events(), ['Command panel replaced, copy: $second']);
    });

    test('a panel that is emptied leaves the button its focus', (tester) async {
      await h.pump(tester);
      await open(tester);
      await click(tester, _replace);
      expect(find.byType(ModeTile), findsNWidgets(2));
      change((_) => _blank);
      await tester.pumpAndSettle();
      expect(find.byType(ModeTile), findsNothing);
      expect(hasFocusInside(tester, _button), isTrue);
      await press(tester, LogicalKeyboardKey.enter);
      expect(pageNames(), ['Show', 'Lobby']);
      expect(File(inDir(_copy)).existsSync(), isFalse);
    });
  });

  test('a screen reader hears the choice and the cards', (tester) async {
    final semantics = tester.ensureSemantics();
    final json = jsonDecode(panelFileText(_filePanel)) as Map;
    ((json['panel'] as Map)['pages'] as List).add('broken');
    await h.pump(tester);
    await open(tester, text: jsonEncode(json));
    for (final (tile, selected) in [(_add, true), (_replace, false)]) {
      final node = tester.getSemantics(
        find.descendant(of: tile, matching: find.byType(InkWell)),
      );
      expect(node.flagsCollection.isButton, isTrue);
      expect(node.flagsCollection.isSelected.toBoolOrNull(), selected);
    }
    expect(
      find.bySemanticsLabel(RegExp('^Add pages\nAfter your own pages')),
      findsOneWidget,
    );
    expect(
      find.bySemanticsLabel(
        '1 part cannot be read\nIt is left out, everything else is imported',
      ),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel('Page 3\nthe whole page'), findsOneWidget);
    expect(find.bySemanticsLabel('Night look\nABC:1'), findsOneWidget);
    semantics.dispose();
  });

  group('a file that cannot be imported', () {
    for (final (name, text, reason) in [
      (
        'something else',
        '{}',
        'The file is not a command panel of Projector Grid. '
            'Nothing was changed.',
      ),
      (
        'a newer version',
        '{"type":"projector-grid-command-panel","version":9,"panel":{}}',
        'The file was made by a newer version of Projector Grid. Update the '
            'app, then import it again. Nothing was changed.',
      ),
      (
        'no page',
        '{"type":"projector-grid-command-panel","version":1,'
            '"panel":{"version":1,"page":"p-1","pages":[1]}}',
        'No page in the file could be read.',
      ),
      (
        'nothing there',
        null,
        'The file could not be read. '
            'Nothing was changed.',
      ),
    ]) {
      test('$name gets the error dialog', (tester) async {
        await h.pump(tester);
        final before = h.panel;
        await h.menu(tester, 'panel-menu', 'import');
        final path = inDir('Main Stage.pgpanel');
        if (text != null) write(text);
        await choose(tester, path);
        expect(find.text('Panel not imported'), findsOneWidget);
        expect(find.text('Import Panel'), findsNothing);
        expect(find.text(pathBreakingAtSeparators(path)), findsOneWidget);
        expect(find.text(reason), findsOneWidget);
        // The second click of the file window does not take it away unread.
        await tester.tapAt(
          const Offset(20, 700),
          kind: PointerDeviceKind.mouse,
        );
        await click(tester, find.text('OK'));
        expect(find.byType(Dialog), findsOneWidget);
        await passPressGuard(tester);
        await click(tester, find.text('OK'));
        expect(find.byType(Dialog), findsNothing);
        expect(h.panel, same(before));
        expect(events(), isEmpty);
      });
    }
  });

  group('the export', () {
    test('writes the file and shows no message', (tester) async {
      await h.pump(tester);
      await h.menu(tester, 'panel-menu', 'export');
      h.fileDialogs.opened.single.answer(inDir('Show.pgpanel'));
      await pollUntilPumped(
        tester,
        () => events().isNotEmpty,
        reason: 'the export',
      );
      await tester.pumpAndSettle();
      expect(events(), ['Command panel exported to Show.pgpanel']);
      expect(find.byType(Dialog), findsNothing);
      final file = readPanelFile(File(inDir('Show.pgpanel')).readAsBytesSync());
      expect((file as PanelFile).panel.toJsonString(), h.panel.toJsonString());
      expect(h.fake.sentCommands, isEmpty);
    });

    test('one that fails offers another place', (tester) async {
      await h.pump(tester);
      File(inDir('blocker')).writeAsStringSync('x');
      final path = '${inDir('blocker')}${Platform.pathSeparator}a.pgpanel';
      await h.menu(tester, 'panel-menu', 'export');
      await choose(tester, path);
      expect(find.text('Panel not exported'), findsOneWidget);
      expect(find.text(pathBreakingAtSeparators(path)), findsOneWidget);
      expect(
        find.text(
          'The file could not be written. Choose another folder or name.',
        ),
        findsOneWidget,
      );
      await passPressGuard(tester);
      await click(tester, find.text('Save As...'));
      expect(h.fileDialogs.opened, hasLength(2));
      h.fileDialogs.opened.last.answer(inDir('a.pgpanel'));
      await pollUntilPumped(
        tester,
        () => events().isNotEmpty,
        reason: 'the export',
      );
      expect(File(inDir('a.pgpanel')).existsSync(), isTrue);
    });

    test('and is over with Cancel', (tester) async {
      await h.pump(tester);
      File(inDir('blocker')).writeAsStringSync('x');
      await h.menu(tester, 'panel-menu', 'export');
      await choose(
        tester,
        '${inDir('blocker')}${Platform.pathSeparator}a.pgpanel',
      );
      await passPressGuard(tester);
      await click(tester, find.text('Cancel'));
      expect(find.byType(Dialog), findsNothing);
      expect(h.fileDialogs.opened, hasLength(1));
      expect(events(), isEmpty);
    });
  });

  group('what is open in the panel', () {
    /// Imports by [way], from the open file window on.
    Future<void> finish(WidgetTester tester, Finder way) async {
      await choose(tester, write(panelFileText(_filePanel)));
      await passPressGuard(tester);
      await click(tester, way);
      await click(tester, _button);
      expect(find.byType(Dialog), findsNothing);
      expect(tester.takeException(), isNull);
    }

    for (final (name, way) in [('an add', _add), ('a replace', _replace)]) {
      PanelItem? renamedOf(CommandPanel panel) =>
          panel.items.where((i) => i.label == 'Mode of the show').firstOrNull;

      test('Edit mode goes on after $name', (tester) async {
        await h.pump(tester);
        await h.edit(tester);
        await h.menu(tester, 'panel-menu', 'import');
        await finish(tester, way);
        expect(panelIsEditing(), isTrue);
        final card = h.panel.currentPage.cards.single.id;
        expect(key('panel-card-handle-$card'), findsOneWidget);
      });

      test('the find bar closes with $name', (tester) async {
        await h.pump(tester);
        await h.menu(tester, 'panel-menu', 'search');
        await tester.enterText(key('panel-find-field'), 'status');
        await tester.pumpAndSettle();
        await h.menu(tester, 'panel-menu', 'import');
        await finish(tester, way);
        expect(key('panel-find-field'), findsNothing);
        expect(key('panel-page-switcher'), findsOneWidget);
        expect(hasFocusInside(tester, key('panel-menu')), isTrue);
      });

      test('a rename begun under the file window is kept by $name', (
        tester,
      ) async {
        await h.pump(tester);
        await h.edit(tester);
        await h.menu(tester, 'panel-menu', 'import');
        await h.menu(tester, 'panel-item-menu-i-1', 'rename');
        await tester.enterText(key('panel-rename-i-1'), 'Mode of the show');
        await tester.pump();
        await finish(tester, way);
        expect(key('panel-rename-i-1'), findsNothing);
        // In the own panel, or in the copy of it.
        final own = way == _add
            ? h.panel
            : (readPanelFile(
                File(inDir(_copy)).readAsBytesSync(),
              ) as PanelFile).panel;
        expect(renamedOf(own)?.id, 'i-1');
        if (way == _replace) expect(renamedOf(h.panel), isNull);
      });

      test('an open OSC name is kept by $name', (tester) async {
        await h.pump(tester);
        await h.edit(tester);
        await h.menu(tester, 'panel-menu', 'import');
        await h.menu(tester, 'panel-item-menu-i-1', 'osc');
        await tester.enterText(key('panel-osc-field-i-1'), 'mode-of-show');
        await tester.pump();
        await finish(tester, way);
        expect(key('panel-osc-field-i-1'), findsNothing);
        final own = way == _add
            ? h.panel
            : (readPanelFile(
                File(inDir(_copy)).readAsBytesSync(),
              ) as PanelFile).panel;
        expect(findPanelItem(own, 'i-1')!.osc, 'mode-of-show');
        final oscs = [for (final i in h.panel.items) i.osc];
        expect(
          oscs.where((o) => o == 'mode-of-show'),
          hasLength(way == _add ? 1 : 0),
        );
      });

      test('open options are gone after $name', (tester) async {
        await h.pump(tester);
        await h.edit(tester);
        await h.menu(tester, 'panel-menu', 'import');
        await h.menu(tester, 'panel-item-menu-i-3', 'options');
        expect(key('panel-options-tick-i-3-memory-1'), findsOneWidget);
        await finish(tester, way);
        expect(key('panel-options-tick-i-3-memory-1'), findsNothing);
      });

      // On the running clock: the reading of the values goes by it.
      testWidgets('a typed number stays with its own command in $name', (
        tester,
      ) async {
        final values = PanelValuesHarness(configDir);
        h = values;
        await values.open(tester);
        expect(values.field('contrast'), '40', reason: 'the projector has it');
        await values.type(tester, 'contrast', '50');
        await h.menu(tester, 'panel-menu', 'import');
        final sent = h.fake.sentCommands.length;
        await finish(tester, way);
        await values.read(tester);
        expect(h.fake.sentCommands.length, sent, reason: 'nothing is sent');
        // The added command with the same id in the file reads the projector.
        h.container
            .read(commandPanelProvider.notifier)
            .edit((p) => showPage(p, p.pages.last.id));
        await values.read(tester);
        final added = h.panel.pages.last.items.last;
        expect(added.entry, 'contrast');
        expect(added.id, isNot('contrast'));
        expect(values.field(added.id), '40');
        if (way != _add) return;
        h.container
            .read(commandPanelProvider.notifier)
            .edit((p) => showPage(p, 'p-1'));
        await values.read(tester);
        expect(values.field('contrast'), '50');
      });
    }
  });
}
