import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/features/workspace/domain/command_panel.dart';
import 'package:projector_grid/features/workspace/domain/command_panel_edit.dart';
import 'package:projector_grid/features/workspace/domain/custom_command.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/confirm_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/control_bar/panel_options_form.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/control_bar/panel_osc_form.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/custom_command_dialog.dart';

import '../helpers/app_fonts.dart';
import '../helpers/focus_ring_probe.dart';
import '../helpers/panel_edit_harness.dart';
import '../helpers/test_config_dir.dart';

/// [first] with [below] more commands under it, so that something else lies
/// under each row of its menu, and a second card to move to.
CommandPanel _panel(PanelItem first, int below) => CommandPanel(
  page: 'p-1',
  pages: [
    PanelPage(
      id: 'p-1',
      name: 'Show',
      cards: [
        PanelCard(
          id: 'c-1',
          title: 'All',
          items: [
            first,
            for (var i = 0; i < below; i++)
              PanelItem(id: 'more-$i', entry: 'freeze', osc: 'freeze-${i + 2}'),
          ],
        ),
        const PanelCard(id: 'c-2', title: 'Second'),
      ],
    ),
  ],
);

const _choice = PanelItem(
  id: 'first',
  entry: 'picture-mode',
  osc: 'picture-mode',
);
const _toggle = PanelItem(id: 'first', entry: 'freeze', osc: 'freeze');
const _raw = PanelItem(
  id: 'first',
  raw: CustomCommand(id: '1', name: 'House look', command: 'OSH:1'),
);

/// The second click of a double click on a row of a panel menu lands where the
/// menu was: it must do nothing there.
void main() {
  final configDir = useTempConfigDir();
  setUpAll(loadAppFonts);
  late PanelEditHarness h;

  Finder key(String k) => find.byKey(ValueKey(k));
  Finder row(String name) => key('panel-item-menu-first-$name');

  Future<void> start(WidgetTester tester, CommandPanel panel) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (_) async => null,
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await tester.pumpWidget(const SizedBox());
    h = PanelEditHarness(configDir);
    await h.pump(tester, panel: panel);
    await h.edit(tester);
  }

  Future<void> click(WidgetTester tester, Offset at) =>
      tester.tapAt(at, kind: PointerDeviceKind.mouse);

  /// The frames of a real window between the two clicks.
  Future<void> doubleClick(WidgetTester tester, Offset at) async {
    await click(tester, at);
    for (var i = 0; i < 7; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    await click(tester, at);
    await tester.pumpAndSettle();
  }

  /// The menus that are open, by the item or card they belong to.
  List<String> openMenus() => [
    for (final id in ['first', for (var i = 0; i < 6; i++) 'more-$i'])
      if (key('panel-item-menu-$id-remove').evaluate().isNotEmpty) id,
    for (final id in ['c-1', 'c-2'])
      if (key('panel-card-menu-$id-delete').evaluate().isNotEmpty) id,
  ];

  /// Double clicks [name] of the first item's menu with every number of items
  /// under it, in the middle of the row and at its right end, and checks what
  /// is left with [expectAfter].
  Future<void> everywhere(
    WidgetTester tester,
    PanelItem first,
    String name,
    void Function(String reason) expectAfter, {
    int dialogs = 0,
  }) async {
    for (var below = 0; below < 6; below++) {
      for (final right in [false, true]) {
        final reason = '$name, $below below, ${right ? 'right' : 'middle'}';
        await start(tester, _panel(first, below));
        await h.menu(tester, 'panel-item-menu-first');
        final rect = tester.getRect(row(name));
        await doubleClick(
          tester,
          right ? Offset(rect.right - 14, rect.center.dy) : rect.center,
        );
        expect(tester.takeException(), isNull, reason: reason);
        expect(find.byType(Dialog), findsNWidgets(dialogs), reason: reason);
        expect(openMenus(), isEmpty, reason: reason);
        expect(h.sent(), isEmpty, reason: reason);
        expect(
          [
            for (final c in h.panel.pages.single.cards)
              for (final i in c.items)
                if (i.id != 'first') i.id,
          ],
          [for (var i = 0; i < below; i++) 'more-$i'],
          reason: reason,
        );
        expectAfter(reason);
        await tester.pump(const Duration(seconds: 1));
      }
    }
  }

  testWidgets('Rename: the name stays open for typing', (tester) async {
    await everywhere(tester, _choice, 'rename', (reason) {
      final field = key('panel-rename-first');
      expect(field, findsOneWidget, reason: reason);
      expect(hasFocusInside(tester, field), isTrue, reason: reason);
    });
  });

  testWidgets('Options: the popover stays, no option is ticked', (
    tester,
  ) async {
    await everywhere(tester, _choice, 'options', (reason) {
      expect(find.byType(PanelOptionsForm), findsOneWidget, reason: reason);
      expect(
        findPanelItem(h.panel, 'first')!.toJson(),
        _choice.toJson(),
        reason: reason,
      );
    });
  });

  testWidgets('Copy OSC Address', (tester) async {
    await everywhere(tester, _choice, 'copy-osc', (reason) {
      expect(
        find.descendant(
          of: key('panel-item-menu-first'),
          matching: find.byIcon(Icons.check),
        ),
        findsOneWidget,
        reason: reason,
      );
    });
  });

  testWidgets('OSC Address...: the popover stays, the name selected', (
    tester,
  ) async {
    await everywhere(tester, _choice, 'osc', (reason) {
      final field = tester.widget<TextField>(key('panel-osc-field-first'));
      expect(field.focusNode!.hasPrimaryFocus, isTrue, reason: reason);
      expect(
        field.controller!.selection,
        const TextSelection(baseOffset: 0, extentOffset: 12),
        reason: reason,
      );
    });
  });

  testWidgets('Remove takes one command', (tester) async {
    await everywhere(tester, _choice, 'remove', (reason) {
      expect(findPanelItem(h.panel, 'first'), isNull, reason: reason);
    });
  });

  testWidgets('Edit... and Remove of a raw command: the dialog stays, not '
      'answered', (tester) async {
    await everywhere(tester, _raw, 'edit', dialogs: 1, (reason) {
      expect(find.byType(CustomCommandDialog), findsOneWidget, reason: reason);
      expect(
        FocusManager.instance.primaryFocus!.context!.widget,
        isNot(isA<FocusScope>()),
        reason: '$reason: its first field keeps the focus',
      );
    });
    await everywhere(tester, _raw, 'remove', dialogs: 1, (reason) {
      expect(find.byType(ConfirmDialog<bool>), findsOneWidget, reason: reason);
      expect(findPanelItem(h.panel, 'first'), isNotNull, reason: reason);
    });
  });

  testWidgets('a card of Move to Card', (tester) async {
    for (var below = 0; below < 6; below++) {
      await start(tester, _panel(_choice, below));
      await h.menu(tester, 'panel-item-menu-first', 'move');
      await doubleClick(tester, tester.getCenter(row('move-c-2')));
      expect(find.byType(Dialog), findsNothing);
      expect(openMenus(), isEmpty);
      expect(
        [for (final i in h.panel.pages.single.cards.last.items) i.id],
        ['first'],
      );
      await tester.pump(const Duration(seconds: 1));
    }
  });

  testWidgets('OSC Address... of a low item, whose menu opens above the button '
      'and past the top of the popover', (tester) async {
    var outside = 0;
    // The item comes last, nearer each time to the lower edge of the list,
    // which is not scrolled: the bar of Edit mode is under it.
    final last = moveItem(_panel(_toggle, 5), 'first', 'c-1', 6);
    for (var height = 760.0; height > 460; height -= 20) {
      await start(tester, last);
      tester.view.physicalSize = Size(1280, height);
      await tester.pumpAndSettle();
      await click(tester, tester.getCenter(key('panel-item-menu-first')));
      await tester.pumpAndSettle();
      final at = tester.getCenter(row('osc'));
      await doubleClick(tester, at);
      final reason = 'window $height';
      expect(find.byType(PanelOscForm), findsOneWidget, reason: reason);
      if (!tester.getRect(find.byType(PanelOscForm)).inflate(12).contains(at)) {
        outside++;
      }
      await tester.pump(const Duration(seconds: 1));
    }
    expect(outside, isPositive, reason: 'the case this test is for');
  });

  testWidgets('what is no second click works at once: a click elsewhere, one '
      'after the interval, one after a key', (tester) async {
    await start(tester, _panel(_toggle, 5));
    // Elsewhere.
    await h.menu(tester, 'panel-item-menu-first');
    await click(tester, tester.getCenter(row('copy-osc')));
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 16));
    await click(tester, tester.getCenter(key('panel-card-menu-c-1')));
    await tester.pumpAndSettle();
    expect(openMenus(), ['c-1']);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 1));

    // On the same spot, a more button: after the interval, and at once when
    // the row was pressed with a key.
    for (final byKey in [false, true]) {
      await h.menu(tester, 'panel-item-menu-first');
      final under = tester.getCenter(key('panel-item-menu-more-0'));
      expect(tester.getRect(row('rename')).contains(under), isTrue);
      if (byKey) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pumpAndSettle();
        expect(hasFocusInside(tester, row('rename')), isTrue);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
      } else {
        await click(tester, under);
        await tester.pumpAndSettle();
        await tester.pump(const Duration(milliseconds: 510));
      }
      await click(tester, under);
      await tester.pumpAndSettle();
      expect(openMenus(), ['more-0'], reason: 'by key: $byKey');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 1));
    }
  });
}
