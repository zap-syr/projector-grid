import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/features/workspace/domain/command_panel.dart';
import 'package:projector_grid/features/workspace/presentation/providers/command_panel_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/confirm_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/dialog_title_bar.dart';

import '../helpers/app_fonts.dart';
import '../helpers/panel_edit_harness.dart';
import '../helpers/test_config_dir.dart';

void main() {
  final configDir = useTempConfigDir();
  setUpAll(loadAppFonts);
  late PanelEditHarness h;
  setUp(() => h = PanelEditHarness(configDir));

  Finder key(String k) => find.byKey(ValueKey(k));

  List<String> pageNames() => [for (final p in h.panel.pages) p.name];
  List<String> savedPageNames() => [
    for (final p in h.saved()['pages']) p['name'] as String,
  ];

  bool menuRowOn(WidgetTester tester, String row) =>
      tester
          .widget<MenuItemButton>(
            find.descendant(
              of: key('panel-menu-$row'),
              matching: find.byType(MenuItemButton),
            ),
          )
          .onPressed !=
      null;

  group('New Page and Rename Page', () {
    testWidgets('New Page asks for a name and shows the new page', (
      tester,
    ) async {
      await h.pump(tester);
      await h.menu(tester, 'panel-menu', 'new-page');
      expect(find.text('New Page'), findsWidgets);
      expect(find.text('Name'), findsOneWidget);
      // Create page is off while the name is empty.
      expect(
        tester.widget<FilledButton>(key('dialog-footer-action')).onPressed,
        isNull,
      );
      expect(find.text('Create page'), findsOneWidget);
      await tester.enterText(key('page-name'), 'Rear');
      await tester.pump();
      await h.tap(tester, key('dialog-footer-action'));
      expect(pageNames(), ['Show', 'Stage', 'Rear']);
      expect(h.panel.currentPage.name, 'Rear');
      expect(savedPageNames(), ['Show', 'Stage', 'Rear']);
    });

    testWidgets('Cancel makes no page', (tester) async {
      await h.pump(tester);
      await h.menu(tester, 'panel-menu', 'new-page');
      await h.tap(tester, find.text('Cancel'));
      expect(pageNames(), ['Show', 'Stage']);
    });

    testWidgets('Rename Page starts from the shown name', (tester) async {
      await h.pump(tester);
      await h.menu(tester, 'panel-menu', 'rename-page');
      expect(find.text('Rename Page'), findsWidgets);
      expect(find.text('Rename'), findsOneWidget);
      expect(
        tester.widget<TextField>(key('page-name')).controller!.text,
        'Show',
      );
      await tester.enterText(key('page-name'), 'Front');
      await tester.pump();
      await h.tap(tester, key('dialog-footer-action'));
      expect(pageNames(), ['Front', 'Stage']);
      expect(savedPageNames(), ['Front', 'Stage']);
    });

    testWidgets('both work from the General tab and show the Panel', (
      tester,
    ) async {
      await h.pump(tester, openPanelTab: false);
      await h.menu(tester, 'panel-menu', 'new-page');
      expect(key('panel-card-c-1'), findsOneWidget);
    });
  });

  group('Delete Page', () {
    testWidgets('is off with one page', (tester) async {
      await h.pump(
        tester,
        panel: CommandPanel(page: 'p-1', pages: [editPanel.pages.first]),
      );
      await h.tap(tester, key('panel-menu'));
      expect(menuRowOn(tester, 'delete-page'), isFalse);
    });

    testWidgets('asks when the page holds cards', (tester) async {
      await h.pump(tester);
      await h.menu(tester, 'panel-menu', 'delete-page');
      expect(find.byType(ConfirmDialog<bool>), findsOneWidget);
      expect(find.text('Delete "Show"?'), findsOneWidget);
      // The OSC addresses that go are named in the order of the panel, four of
      // them.
      final shown = tester
          .widgetList<RichText>(
            find.descendant(
              of: find.byType(ConfirmDialog<bool>),
              matching: find.byType(RichText),
            ),
          )
          .map((t) => t.text.toPlainText())
          .where((t) => t.startsWith('/pgrid/') || t.startsWith('and '));
      expect(shown, [
        for (final name in [
          'picture-mode',
          'qpd',
          'lens-memory-load',
          'status-screen',
        ])
          '/pgrid/all/panel/$name',
        'and 1 more',
      ]);
      await h.tap(tester, find.text('Cancel'));
      expect(pageNames(), ['Show', 'Stage']);

      await h.menu(tester, 'panel-menu', 'delete-page');
      await h.tap(tester, find.widgetWithText(FilledButton, 'Delete'));
      expect(pageNames(), ['Stage']);
      expect(h.panel.currentPage.name, 'Stage');
      expect(savedPageNames(), ['Stage']);
    });

    testWidgets('asks nothing for a page without cards', (tester) async {
      await h.pump(
        tester,
        panel: CommandPanel(
          page: 'p-3',
          pages: [
            ...editPanel.pages,
            const PanelPage(id: 'p-3', name: 'Blank'),
          ],
        ),
      );
      await h.menu(tester, 'panel-menu', 'delete-page');
      expect(find.byType(ConfirmDialog<bool>), findsNothing);
      expect(pageNames(), ['Show', 'Stage']);
    });
  });

  group('Manage Pages', () {
    Future<void> open(WidgetTester tester) async {
      await h.pump(tester);
      await h.menu(tester, 'panel-menu', 'manage-pages');
    }

    testWidgets('lists every page with what it holds and marks the shown '
        'one', (tester) async {
      await open(tester);
      expect(find.text('Manage Pages'), findsOneWidget);
      expect(find.text('3 cards, 5 items'), findsOneWidget);
      expect(find.text('1 card, 1 item'), findsOneWidget);
      expect(key('manage-page-shown-p-1'), findsOneWidget);
      expect(key('manage-page-shown-p-2'), findsNothing);
      expect(tester.getSize(find.byType(DialogTitleBar)).width, 440);
      expect(
        find.text(
          'Drag the handles to reorder. A page that holds cards asks before '
          'it is deleted; the last page cannot be deleted.',
        ),
        findsOneWidget,
      );
      expect(find.text('Changes are saved right away'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Done'), findsOneWidget);
      expect(key('manage-page-new'), findsOneWidget);
    });

    testWidgets('a handle reorders the pages and saves', (tester) async {
      await open(tester);
      await h.drag(
        tester,
        key('manage-page-handle-p-2'),
        key('manage-page-p-1'),
        lowerHalf: false,
      );
      expect(pageNames(), ['Stage', 'Show']);
      expect(savedPageNames(), ['Stage', 'Show']);
    });

    testWidgets('rename in place: check keeps, close restores', (tester) async {
      await open(tester);
      await h.tap(tester, key('manage-page-edit-p-2'));
      // Past the double click window of the button that was just pressed.
      await tester.pump(const Duration(milliseconds: 600));
      await tester.enterText(key('manage-page-name-p-2'), 'Back');
      await h.tap(tester, key('manage-page-save-p-2'));
      expect(pageNames(), ['Show', 'Back']);
      expect(savedPageNames(), ['Show', 'Back']);

      await h.tap(tester, key('manage-page-edit-p-2'));
      await tester.pump(const Duration(milliseconds: 600));
      await tester.enterText(key('manage-page-name-p-2'), 'Nope');
      await h.tap(tester, key('manage-page-cancel-p-2'));
      expect(pageNames(), ['Show', 'Back']);
      expect(key('manage-page-name-p-2'), findsNothing);
    });

    testWidgets('Escape in the name field restores it', (tester) async {
      await open(tester);
      await h.tap(tester, key('manage-page-edit-p-2'));
      await tester.enterText(key('manage-page-name-p-2'), 'Nope');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(pageNames(), ['Show', 'Stage']);
      // The dialog is still open.
      expect(find.text('Manage Pages'), findsOneWidget);
    });

    testWidgets('delete asks for a page with cards, and the last page cannot '
        'be deleted', (tester) async {
      await open(tester);
      await h.tap(tester, key('manage-page-delete-p-2'));
      expect(find.byType(ConfirmDialog<bool>), findsOneWidget);
      await h.tap(tester, find.widgetWithText(FilledButton, 'Delete'));
      expect(pageNames(), ['Show']);
      expect(
        tester
            .widget<IconButton>(
              find.descendant(
                of: key('manage-page-delete-p-1'),
                matching: find.byType(IconButton),
              ),
            )
            .onPressed,
        isNull,
      );
    });

    testWidgets('New page adds a page in rename mode and keeps the shown '
        'page', (tester) async {
      await open(tester);
      await h.tap(tester, key('manage-page-new'));
      expect(h.panel.pages.length, 3);
      expect(h.panel.page, 'p-1');
      final id = h.panel.pages.last.id;
      expect(key('manage-page-name-$id'), findsOneWidget);
      await tester.enterText(key('manage-page-name-$id'), 'Rear');
      await h.tap(tester, key('manage-page-save-$id'));
      expect(pageNames(), ['Show', 'Stage', 'Rear']);
    });

    testWidgets('Done closes the dialog', (tester) async {
      await open(tester);
      await h.tap(tester, key('manage-pages-done'));
      expect(find.text('Manage Pages'), findsNothing);
    });

    /// Types [name] for the page [id], without ending the rename.
    Future<void> type(WidgetTester tester, String id, String name) async {
      await tester.enterText(key('manage-page-name-$id'), name);
      await tester.pump();
    }

    Future<void> rename(WidgetTester tester, String id, String name) async {
      await h.tap(tester, key('manage-page-edit-$id'));
      // Past the double click window of the button that was just pressed.
      await tester.pump(const Duration(milliseconds: 600));
      await type(tester, id, name);
    }

    String fieldText(WidgetTester tester, String id) =>
        tester.widget<TextField>(key('manage-page-name-$id')).controller!.text;

    final leaving = <String, Future<void> Function(WidgetTester)>{
      'Done': (tester) => h.tap(tester, key('manage-pages-done')),
      'the cross of the title bar': (tester) => h.tap(
        tester,
        find.descendant(
          of: find.byType(DialogTitleBar),
          matching: find.byIcon(Icons.close),
        ),
      ),
      'a click outside the dialog': (tester) async {
        await tester.tapAt(const Offset(20, 20), kind: PointerDeviceKind.mouse);
        await tester.pumpAndSettle();
      },
      'Rename on another row': (tester) =>
          h.tap(tester, key('manage-page-edit-p-1')),
      'New page': (tester) => h.tap(tester, key('manage-page-new')),
    };

    for (final MapEntry(key: way, value: leave) in leaving.entries) {
      testWidgets('$way keeps the typed name', (tester) async {
        await open(tester);
        await rename(tester, 'p-2', '  Back ');
        await leave(tester);
        expect(pageNames().take(2), ['Show', 'Back']);
        expect(savedPageNames().take(2), ['Show', 'Back']);
        expect(key('manage-page-name-p-2'), findsNothing);
      });

      testWidgets('$way keeps the old name for a blank one', (tester) async {
        await open(tester);
        await rename(tester, 'p-2', '   ');
        await leave(tester);
        expect(pageNames().take(2), ['Show', 'Stage']);
      });
    }

    testWidgets('the name of the other row is the one its field starts with', (
      tester,
    ) async {
      await open(tester);
      await rename(tester, 'p-2', 'Back');
      await h.tap(tester, key('manage-page-edit-p-1'));
      expect(fieldText(tester, 'p-1'), 'Show');
    });

    /// Whether the keyboard is on the Rename button of the page [id].
    bool onRename(String id) {
      var found = false;
      FocusManager.instance.primaryFocus?.context?.visitAncestorElements((e) {
        found = e.widget.key == ValueKey('manage-page-edit-$id');
        return !found;
      });
      return found;
    }

    final elsewhere = <String, Future<void> Function(WidgetTester)>{
      'a click on a blank spot': (tester) async {
        await tester.tap(
          find.textContaining('Drag the handles'),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pumpAndSettle();
      },
      'a focus on Done': (tester) async {
        Focus.of(tester.element(find.text('Done'))).requestFocus();
        await tester.pump();
      },
    };

    for (final MapEntry(key: how, value: go) in elsewhere.entries) {
      testWidgets('Escape drops the name after $how, and the next one closes '
          'the dialog', (tester) async {
        await open(tester);
        await rename(tester, 'p-2', 'Nope');
        await go(tester);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(find.text('Manage Pages'), findsOneWidget);
        expect(key('manage-page-name-p-2'), findsNothing);
        expect(onRename('p-2'), isTrue);
        expect(pageNames(), ['Show', 'Stage']);

        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(find.text('Manage Pages'), findsNothing);
        expect(pageNames(), ['Show', 'Stage']);
      });
    }

    testWidgets('a held Escape ends only the rename', (tester) async {
      await open(tester);
      await rename(tester, 'p-2', 'Nope');
      await tester.sendKeyDownEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      for (var i = 0; i < 3; i++) {
        await tester.sendKeyRepeatEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
      }
      await tester.sendKeyUpEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('Manage Pages'), findsOneWidget);
      expect(pageNames(), ['Show', 'Stage']);
    });

    testWidgets('Enter saves once and goes back to Rename', (tester) async {
      await open(tester);
      var changes = 0;
      h.container.listen(commandPanelProvider, (_, _) => changes++);
      await rename(tester, 'p-2', 'Back');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(pageNames(), ['Show', 'Back']);
      expect(changes, 1);
      expect(onRename('p-2'), isTrue);
    });

    testWidgets('a double click on Rename leaves the field open', (
      tester,
    ) async {
      await open(tester);
      final at = tester.getCenter(key('manage-page-edit-p-2'));
      await tester.tapAt(at, kind: PointerDeviceKind.mouse);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tapAt(at, kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(key('manage-page-name-p-2'), findsOneWidget);
    });

    testWidgets('New page twice keeps what was typed for the first', (
      tester,
    ) async {
      await open(tester);
      await h.tap(tester, key('manage-page-new'));
      final first = h.panel.pages.last.id;
      await type(tester, first, 'Page 4');
      await h.tap(tester, key('manage-page-new'));
      // The second is not named as the first now is.
      expect(pageNames(), ['Show', 'Stage', 'Page 4', 'Page 5']);
      expect(fieldText(tester, h.panel.pages.last.id), 'Page 5');
    });

    testWidgets('Delete on another row keeps the field, and a question it '
        'asks has its own Escape', (tester) async {
      await open(tester);
      await rename(tester, 'p-2', 'Back');
      await h.tap(tester, key('manage-page-delete-p-1'));
      expect(find.byType(ConfirmDialog<bool>), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(ConfirmDialog<bool>), findsNothing);
      expect(fieldText(tester, 'p-2'), 'Back');

      await h.tap(tester, key('manage-page-delete-p-1'));
      await h.tap(tester, find.widgetWithText(FilledButton, 'Delete'));
      // The only page left is the one being renamed.
      expect(fieldText(tester, 'p-2'), 'Back');
      await h.tap(tester, key('manage-pages-done'));
      expect(pageNames(), ['Back']);
      expect(savedPageNames(), ['Back']);
    });

    for (final dragged in ['p-1', 'p-2']) {
      testWidgets('a drag of the handle of $dragged keeps the name with its '
          'page', (tester) async {
        await open(tester);
        await rename(tester, 'p-2', 'Back');
        await h.drag(
          tester,
          key('manage-page-handle-$dragged'),
          key('manage-page-${dragged == 'p-1' ? 'p-2' : 'p-1'}'),
          lowerHalf: dragged == 'p-1',
        );
        expect(fieldText(tester, 'p-2'), 'Back');
        await h.tap(tester, key('manage-pages-done'));
        expect(pageNames(), ['Back', 'Show']);
      });
    }
  });
}
