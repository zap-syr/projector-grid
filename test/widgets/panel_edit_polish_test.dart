import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/features/workspace/domain/command_panel.dart';
import 'package:projector_grid/features/workspace/domain/command_panel_edit.dart';
import 'package:projector_grid/features/workspace/domain/custom_command.dart';
import 'package:projector_grid/features/workspace/domain/panel_icons.dart';
import 'package:projector_grid/features/workspace/presentation/providers/command_panel_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/app_scrollbar.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/dashed_border.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/dialog_title_bar.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/panel/panel_icon_data.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/control_bar/panel_inline_field.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/control_bar/panel_options_form.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/control_bar/panel_popover.dart';

import '../helpers/app_fonts.dart';
import '../helpers/panel_edit_harness.dart';
import '../helpers/test_config_dir.dart';

void main() {
  final configDir = useTempConfigDir();
  setUpAll(loadAppFonts);
  late PanelEditHarness h;
  setUp(() => h = PanelEditHarness(configDir));

  Finder key(String k) => find.byKey(ValueKey(k));

  Future<void> editing(WidgetTester tester) async {
    await h.pump(tester);
    await h.edit(tester);
  }

  /// Whether the focused control is, or is inside, [where].
  bool focusInside(Finder where) {
    final focus = FocusManager.instance.primaryFocus?.context;
    if (focus == null) return false;
    final it = find.byElementPredicate((e) => identical(e, focus));
    return find.descendant(of: where, matching: it).evaluate().isNotEmpty ||
        find.ancestor(of: it, matching: where).evaluate().isNotEmpty;
  }

  bool focusIn(String k) => focusInside(key(k));

  group('a card header', () {
    testWidgets('the title field fills 32 px and sits level with the tile', (
      tester,
    ) async {
      await editing(tester);
      final field = tester.getRect(key('panel-card-title-c-1'));
      final tile = tester.getRect(key('panel-card-icon-c-1'));
      expect(field.height, 32);
      expect(field.center.dy, closeTo(tile.center.dy, 0.01));
      // The text is on the middle of the box, not at its top.
      final text = tester.getRect(
        find.descendant(
          of: key('panel-card-title-c-1'),
          matching: find.byType(EditableText),
        ),
      );
      expect(text.center.dy, closeTo(field.center.dy, 1.5));
    });

    testWidgets('the gaps are 4 px after the handle and 10 px after the tile', (
      tester,
    ) async {
      await editing(tester);
      final handle = tester.getRect(key('panel-card-handle-c-1'));
      final tile = tester.getRect(key('panel-card-icon-c-1'));
      final field = tester.getRect(key('panel-card-title-c-1'));
      expect(tile.left - handle.right, 4);
      expect(field.left - tile.right, 10);
    });

    testWidgets('the header is 30 px, so a folded card is as tall as outside '
        'Edit mode', (tester) async {
      await h.pump(tester);
      h.container
          .read(commandPanelProvider.notifier)
          .edit((p) => setAllCollapsed(p, 'p-1', true));
      await tester.pumpAndSettle();
      final outside = tester.getSize(key('panel-card-c-1'));
      await h.edit(tester);
      expect(tester.getSize(key('panel-card-c-1')), outside);
    });

    testWidgets('a folded card names how many items it holds', (tester) async {
      await h.pump(tester);
      h.container
          .read(commandPanelProvider.notifier)
          .edit((p) => setCardCollapsed(p, 'c-1', true));
      await h.edit(tester);
      final count = key('panel-card-count-c-1');
      expect(
        find.descendant(of: count, matching: find.text('3 items')),
        findsNothing,
      );
      expect(count, findsOneWidget);
      expect(tester.widget<Text>(count).data, '3 items');
      final field = tester.getRect(key('panel-card-title-c-1'));
      final chevron = tester.getRect(key('panel-chevron-c-1'));
      final caption = tester.getRect(count);
      expect(caption.left, greaterThanOrEqualTo(field.right));
      expect(caption.right, lessThanOrEqualTo(chevron.left));
    });

    testWidgets('the drag handle glyph is 16 px', (tester) async {
      await editing(tester);
      final icon = tester.widget<Icon>(
        find.descendant(
          of: key('panel-card-handle-c-1'),
          matching: find.byType(Icon),
        ),
      );
      expect(icon.size, 16);
    });
  });

  group('the buttons', () {
    testWidgets('a dashed button is a full pill', (tester) async {
      await editing(tester);
      double radius(String k) => tester
          .widget<DashedBorder>(
            find.descendant(of: key(k), matching: find.byType(DashedBorder)),
          )
          .radius;
      expect(radius('panel-new-card'), 20);
      expect(radius('panel-add-command-c-1'), 18);
    });

    testWidgets('an On / Off pair keeps 56 px or more for each button', (
      tester,
    ) async {
      await editing(tester);
      expect(
        tester.getSize(key('panel-on-i-2')).width,
        greaterThanOrEqualTo(56),
      );
      expect(
        tester.getSize(key('panel-off-i-2')).width,
        greaterThanOrEqualTo(56),
      );
    });

    testWidgets('the tooltip of the panel menu goes as it opens and stays '
        'away when a click there closes it', (tester) async {
      await h.pump(tester);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      final at = tester.getCenter(key('panel-menu'));
      await mouse.moveTo(at);
      await tester.pump(const Duration(seconds: 2));
      expect(find.text('Panel menu'), findsOneWidget);
      for (final open in [true, false]) {
        await mouse.down(at);
        await mouse.up();
        await tester.pumpAndSettle();
        await tester.pump(const Duration(seconds: 2));
        expect(key('panel-menu-edit').evaluate().isNotEmpty, open);
        expect(find.text('Panel menu'), findsNothing);
      }
    });
  });

  group('the keyboard', () {
    testWidgets(
      'Enter in a card title puts the focus on the card menu button',
      (tester) async {
        await editing(tester);
        await h.tap(tester, key('panel-card-title-c-1'));
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(focusIn('panel-card-menu-c-1'), isTrue);
      },
    );

    testWidgets('Escape in a card title does the same', (tester) async {
      await editing(tester);
      await h.tap(tester, key('panel-card-title-c-1'));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(focusIn('panel-card-menu-c-1'), isTrue);
    });

    testWidgets('Enter in an item rename puts the focus on the item menu '
        'button', (tester) async {
      await editing(tester);
      await h.menu(tester, 'panel-item-menu-i-4', 'rename');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(focusIn('panel-item-menu-i-4'), isTrue);
    });

    testWidgets('the icon picker gives the focus back to the tile on Escape '
        'and on a pick', (tester) async {
      await editing(tester);
      await h.tap(tester, key('panel-card-icon-c-1'));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(key('panel-icon-light'), findsNothing);
      expect(focusIn('panel-card-icon-c-1'), isTrue, reason: 'Escape');

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(key('panel-icon-light'), findsOneWidget);
      await h.tap(tester, key('panel-icon-light'));
      expect(key('panel-icon-light'), findsNothing);
      expect(focusIn('panel-card-icon-c-1'), isTrue, reason: 'a pick');
    });

    testWidgets('Options takes the focus in, Tab walks the ticks and Escape '
        'goes back to the menu button', (tester) async {
      await editing(tester);
      await h.menu(tester, 'panel-item-menu-i-1', 'options');
      expect(key('panel-options-show-i-1'), findsOneWidget);
      final first = FocusManager.instance.primaryFocus;
      expect(
        focusInside(find.byType(PanelOptionsForm)),
        isTrue,
        reason: 'the focus is in the form',
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      final next = FocusManager.instance.primaryFocus;
      expect(next, isNot(same(first)));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(key('panel-options-show-i-1'), findsNothing);
      expect(focusIn('panel-item-menu-i-1'), isTrue);
      // Escape closed the popover and stayed in Edit mode.
      expect(key('panel-card-handle-c-1'), findsOneWidget);
    });

    Future<List<String>> tabOrder(WidgetTester tester, List<String> of) async {
      final seen = <String>[];
      for (var i = 0; i < 16; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        for (final k in of) {
          if (focusIn(k) && !seen.contains(k)) seen.add(k);
        }
      }
      return seen;
    }

    testWidgets('Tab visits the page switcher before the cards', (
      tester,
    ) async {
      await h.pump(tester);
      expect(
        await tabOrder(tester, ['panel-page-switcher', 'panel-chevron-c-1']),
        ['panel-page-switcher', 'panel-chevron-c-1'],
        reason: 'outside Edit mode',
      );
    });

    testWidgets('Tab visits the page switcher before the cards in Edit mode', (
      tester,
    ) async {
      await editing(tester);
      expect(
        await tabOrder(tester, ['panel-page-switcher', 'panel-card-icon-c-1']),
        ['panel-page-switcher', 'panel-card-icon-c-1'],
      );
    });
  });

  group('the icon tile and picker', () {
    testWidgets('the tile has the outline of an outlined button, a primary '
        'ring while the picker is open', (tester) async {
      await editing(tester);
      final cs = Theme.of(tester.element(key('panel-card-icon-c-1')))
          .colorScheme;
      Border? border() => tester
          .widgetList<DecoratedBox>(
            find.descendant(
              of: key('panel-card-icon-c-1'),
              matching: find.byType(DecoratedBox),
            ),
          )
          .map((d) => d.decoration)
          .whereType<BoxDecoration>()
          .map((d) => d.border)
          .whereType<Border>()
          .firstOrNull;
      expect(border()!.top.color, cs.outline.withValues(alpha: 0.6));
      expect(border()!.top.width, 1);
      await h.tap(tester, key('panel-card-icon-c-1'));
      expect(border()!.top.color, cs.primary);
      expect(border()!.top.width, 2);
    });

    testWidgets('a cell names its icon beside it, not above', (tester) async {
      await editing(tester);
      await h.tap(tester, key('panel-card-icon-c-1'));
      final cell = key('panel-icon-${kPanelIcons[7].key}');
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.moveTo(tester.getCenter(cell));
      await tester.pump(const Duration(seconds: 2));
      final bubble = tester.getRect(find.text(kPanelIcons[7].tooltip).last);
      final rect = tester.getRect(cell);
      expect(
        bubble.left >= rect.right || bubble.right <= rect.left,
        isTrue,
        reason: '$bubble beside $rect',
      );
      expect(bubble.center.dy, closeTo(rect.center.dy, 2));
    });
  });

  group('the Options list', () {
    testWidgets('shows a scrollbar thumb when the ticks do not fit', (
      tester,
    ) async {
      await editing(tester);
      await h.menu(tester, 'panel-item-menu-i-1', 'options');
      final bar = tester.widget<AppScrollbar>(
        find.descendant(
          of: find.byType(PanelOptionsForm),
          matching: find.byType(AppScrollbar),
        ),
      );
      expect(bar.thumbVisibility, isTrue);
    });
  });

  group('the popovers keep the window margin', () {
    test('a popover is pulled inside 12 px of every edge', () {
      const window = Size(1000, 700);
      const size = Size(300, 400);
      expect(
        PanelPopover.clamp(const Offset(-50, -20), size, window),
        const Offset(12, 12),
      );
      expect(
        PanelPopover.clamp(const Offset(900, 600), size, window),
        const Offset(1000 - 12 - 300, 700 - 12 - 400),
      );
      expect(
        PanelPopover.clamp(const Offset(100, 100), size, window),
        const Offset(100, 100),
      );
    });

    testWidgets('the icon picker keeps clear of the window bottom', (
      tester,
    ) async {
      await editing(tester);
      // Shorter than the popover plus the tile's distance from the top.
      tester.view.physicalSize = const Size(1280, 430);
      await tester.pumpAndSettle();
      await h.tap(tester, key('panel-card-icon-c-1'));
      final first = tester.getRect(key('panel-icon-${kPanelIcons.first.key}'));
      final last = tester.getRect(key('panel-icon-${kPanelIcons.last.key}'));
      expect(
        last.bottom,
        lessThanOrEqualTo(430 - PanelPopover.edgeMargin - PanelPopover.padding),
      );
      expect(
        first.top,
        greaterThanOrEqualTo(PanelPopover.edgeMargin + PanelPopover.padding),
      );
    });
  });

  group('Manage Pages', () {
    Future<void> open(WidgetTester tester) async {
      await h.pump(tester);
      await h.menu(tester, 'panel-menu', 'manage-pages');
    }

    testWidgets('the Shown pill is soft grey and the round buttons 36 px', (
      tester,
    ) async {
      await open(tester);
      expect(tester.getSize(key('manage-page-edit-p-1')), const Size(36, 36));
      expect(tester.getSize(key('manage-page-delete-p-1')), const Size(36, 36));
      final pill = tester.widget<Container>(key('manage-page-shown-p-1'));
      final colors = Theme.of(tester.element(key('manage-page-shown-p-1')));
      expect(
        (pill.decoration! as BoxDecoration).color,
        isNot(colors.colorScheme.primaryContainer),
      );
    });

    testWidgets('New page is a 40 px pill', (tester) async {
      await open(tester);
      expect(tester.getSize(key('manage-page-new')).height, 40);
      final border = tester.widget<DashedBorder>(
        find.descendant(
          of: key('manage-page-new'),
          matching: find.byType(DashedBorder),
        ),
      );
      expect(border.radius, 20);
    });

    testWidgets('the rename field is 32 px with its text on the middle', (
      tester,
    ) async {
      await open(tester);
      await h.tap(tester, key('manage-page-edit-p-2'));
      final text = tester.getRect(
        find.descendant(
          of: key('manage-page-name-p-2'),
          matching: find.byType(EditableText),
        ),
      );
      final field = tester.getRect(
        find.ancestor(
          of: key('manage-page-name-p-2'),
          matching: find.byType(PanelFieldBox),
        ),
      );
      expect(field.height, 32);
      expect(text.center.dy, closeTo(field.center.dy, 1.5));
    });

    testWidgets('Enter in a row field puts the focus on that row\'s Rename '
        'button', (tester) async {
      await open(tester);
      await h.tap(tester, key('manage-page-edit-p-2'));
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(key('manage-page-name-p-2'), findsNothing);
      expect(focusIn('manage-page-edit-p-2'), isTrue);
    });

    testWidgets('Escape does the same', (tester) async {
      await open(tester);
      await h.tap(tester, key('manage-page-edit-p-2'));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(key('manage-page-name-p-2'), findsNothing);
      expect(focusIn('manage-page-edit-p-2'), isTrue);
    });

    testWidgets('the second click of a double click on Rename does not press '
        'Save', (tester) async {
      await open(tester);
      final at = tester.getCenter(key('manage-page-edit-p-2'));
      await tester.tapAt(at, kind: PointerDeviceKind.mouse);
      await tester.pump(const Duration(milliseconds: 80));
      await tester.tapAt(at, kind: PointerDeviceKind.mouse);
      await tester.pump(const Duration(milliseconds: 80));
      expect(key('manage-page-name-p-2'), findsOneWidget);
      // A later click is a real one.
      await tester.pump(const Duration(milliseconds: 600));
      await tester.tapAt(at, kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(key('manage-page-name-p-2'), findsNothing);
    });

    testWidgets('deleting a page with cards names them', (tester) async {
      await open(tester);
      await h.tap(tester, key('manage-page-delete-p-1'));
      expect(
        find.textContaining(
          '"Picture", "Utility" and "Empty"',
          findRichText: true,
        ),
        findsOneWidget,
      );
    });
  });

  group('the delete questions', () {
    testWidgets('a long OSC address stays on one line and is cut', (
      tester,
    ) async {
      await h.pump(
        tester,
        panel: const CommandPanel(
          page: 'p-1',
          pages: [
            PanelPage(
              id: 'p-1',
              name: 'Show',
              cards: [
                PanelCard(
                  id: 'c-1',
                  title: 'Long',
                  items: [
                    PanelItem(
                      id: 'i-1',
                      raw: CustomCommand(
                        id: '1',
                        name:
                            'A very long name for a command that is sent to '
                            'every projector in the rig at once',
                        command: 'VXX:LOPI2=+00500',
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
      );
      await h.edit(tester);
      await h.menu(tester, 'panel-card-menu-c-1', 'delete');
      final address = find.textContaining(
        RegExp('^/pgrid/all/custom/a-very-long'),
      );
      expect(address, findsOneWidget);
      expect(tester.getSize(address).height, lessThan(24));
      expect(tester.widget<Text>(address).overflow, TextOverflow.ellipsis);
    });
  });

  group('Rename Page', () {
    testWidgets('selects the whole name as the form opens', (tester) async {
      await h.pump(tester);
      await h.menu(tester, 'panel-menu', 'rename-page');
      final controller = tester.widget<TextField>(key('page-name')).controller!;
      expect(controller.text, 'Show');
      expect(
        controller.selection,
        const TextSelection(baseOffset: 0, extentOffset: 4),
      );
    });

    testWidgets('a page is drawn as two sheets in the menu, the list and the '
        'name form', (tester) async {
      await h.pump(tester);
      IconData iconOf(Finder row) => tester
          .widget<Icon>(
            find.descendant(of: row, matching: find.byType(Icon)).first,
          )
          .icon!;
      await h.tap(tester, key('panel-menu'));
      expect(iconOf(key('panel-menu-manage-pages')), kPanelPageIcon);
      await h.tap(tester, key('panel-menu-manage-pages'));
      expect(
        find.descendant(
          of: find.byType(DialogTitleBar),
          matching: find.byIcon(kPanelPageIcon),
        ),
        findsOneWidget,
        reason: 'Manage Pages',
      );
      expect(kPanelPageIcon, isNot(Icons.layers_outlined));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      await h.menu(tester, 'panel-menu', 'rename-page');
      expect(
        find.descendant(
          of: find.byType(DialogTitleBar),
          matching: find.byIcon(kPanelPageIcon),
        ),
        findsOneWidget,
        reason: 'Rename Page',
      );
    });
  });

  group('a long name', () {
    // Spaces let the old multi-line field wrap it.
    final long = '${List.filled(12, 'word').join(' ')} and more words here';

    void expectOneLine(WidgetTester tester, String fieldKey) {
      final editable = find.descendant(
        of: key(fieldKey),
        matching: find.byType(EditableText),
      );
      // The text field may sit inside the box or hold it: find the box either
      // way.
      final inside = find.descendant(
        of: key(fieldKey),
        matching: find.byType(PanelFieldBox),
      );
      final field = tester.getRect(
        inside.evaluate().isNotEmpty
            ? inside
            : find.ancestor(of: editable, matching: find.byType(PanelFieldBox)),
      );
      expect(long.length, greaterThanOrEqualTo(60));
      expect(field.height, 32, reason: 'the box stays 32 px');
      expect(tester.widget<EditableText>(editable).maxLines, 1);
      final text = tester.getRect(editable);
      expect(text.height, lessThanOrEqualTo(32));
      expect(text.center.dy, closeTo(field.center.dy, 1.5));
    }

    testWidgets('stays one line in a card title', (tester) async {
      await editing(tester);
      await h.tap(tester, key('panel-card-title-c-1'));
      await tester.enterText(key('panel-card-title-c-1'), long);
      await tester.pump();
      expectOneLine(tester, 'panel-card-title-c-1');
    });

    testWidgets('stays one line in an item rename', (tester) async {
      await editing(tester);
      await h.menu(tester, 'panel-item-menu-i-4', 'rename');
      await tester.enterText(key('panel-rename-i-4'), long);
      await tester.pump();
      expectOneLine(tester, 'panel-rename-i-4');
    });

    testWidgets('stays one line in a Manage Pages row', (tester) async {
      await h.pump(tester);
      await h.menu(tester, 'panel-menu', 'manage-pages');
      await h.tap(tester, key('manage-page-edit-p-2'));
      await tester.enterText(key('manage-page-name-p-2'), long);
      await tester.pump();
      expectOneLine(tester, 'manage-page-name-p-2');
    });
  });

  group('Escape in Edit mode', () {
    bool stillEditing() => key('panel-card-handle-c-1').evaluate().isNotEmpty;

    testWidgets('on the page switcher ends Edit mode and focuses the panel '
        'menu', (tester) async {
      await editing(tester);
      for (var i = 0; i < 8 && !focusIn('panel-page-switcher'); i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
      }
      expect(focusIn('panel-page-switcher'), isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(stillEditing(), isFalse);
      expect(focusIn('panel-menu'), isTrue);
    });

    testWidgets('outside Edit mode the page switcher keeps its own Escape', (
      tester,
    ) async {
      await h.pump(tester);
      for (var i = 0; i < 8 && !focusIn('panel-page-switcher'); i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
      }
      expect(focusIn('panel-page-switcher'), isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(focusIn('panel-page-switcher'), isFalse);
    });

    testWidgets('from inside a card puts the focus on the panel menu', (
      tester,
    ) async {
      await editing(tester);
      await h.tap(tester, key('panel-card-title-c-1'));
      // The first Escape leaves the name, the second ends Edit mode.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(stillEditing(), isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(stillEditing(), isFalse);
      expect(focusIn('panel-menu'), isTrue);
    });
  });

  group('a menu opened with the mouse', () {
    bool stillEditing() => key('panel-card-handle-c-1').evaluate().isNotEmpty;

    testWidgets('takes the arrows into its rows, and Escape closes only it', (
      tester,
    ) async {
      await editing(tester);
      await h.tap(tester, key('panel-item-menu-i-4'));
      expect(key('panel-item-menu-i-4-rename'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(focusIn('panel-item-menu-i-4-rename'), isTrue, reason: 'Down');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(key('panel-item-menu-i-4-rename'), findsNothing);
      expect(stillEditing(), isTrue, reason: 'Edit mode stays');
      expect(focusIn('panel-item-menu-i-4'), isTrue);
      // The next Escape is the bar's.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(stillEditing(), isFalse);
    });

    testWidgets('Up goes to the last row', (tester) async {
      await editing(tester);
      await h.tap(tester, key('panel-item-menu-i-4'));
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      expect(focusIn('panel-item-menu-i-4-remove'), isTrue);
    });

    testWidgets('Escape with nothing focused closes it and stays in Edit '
        'mode', (tester) async {
      await editing(tester);
      await h.tap(tester, key('panel-item-menu-i-4'));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(key('panel-item-menu-i-4-rename'), findsNothing);
      expect(stillEditing(), isTrue);
    });
  });
}
