import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/features/workspace/domain/command_panel.dart';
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
  });
}
