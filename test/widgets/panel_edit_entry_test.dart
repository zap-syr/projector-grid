import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/command_panel.dart';
import 'package:projector_grid/features/workspace/presentation/providers/app_settings_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/command_panel_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/selection_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/control_bar.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/control_bar/control_bar_tab_row.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/control_bar/panel_edit_bar.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/control_bar/panel_tab.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/dialog_parts.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/custom_tooltip.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/projector_card.dart';

import '../helpers/app_fonts.dart';
import '../helpers/app_harness.dart';
import '../helpers/fake_shutters.dart';
import '../helpers/focus_ring_probe.dart';
import '../helpers/panel_edit_harness.dart';
import '../helpers/provider_harness.dart';
import '../helpers/test_config_dir.dart';
import '../helpers/workspace_button_ring.dart';

/// [cards] cards of three commands that send when pressed.
CommandPanel _actions(int cards) => CommandPanel(
  page: 'p-1',
  pages: [
    PanelPage(
      id: 'p-1',
      name: 'Show',
      cards: [
        for (var c = 1; c <= cards; c++)
          PanelCard(
            id: 'c-$c',
            title: 'Card $c',
            icon: 'tune',
            items: [
              for (var i = 1; i <= 3; i++)
                PanelItem(
                  id: 'i-$c-$i',
                  entry: 'status-key',
                  osc: 'status-$c-$i',
                ),
            ],
          ),
      ],
    ),
    const PanelPage(id: 'p-2', name: 'Stage'),
  ],
);

/// An empty page in view, the only one or beside one with cards.
CommandPanel _emptyPage(int pages) => CommandPanel(
  page: 'p-new',
  pages: [
    if (pages > 1) _actions(1).pages.first,
    const PanelPage(id: 'p-new', name: 'Stage'),
  ],
);

/// Edit mode is started from the panel menu and ended there or with Done in
/// the bar under the cards.
void main() {
  final configDir = useTempConfigDir();
  setUpAll(loadAppFonts);
  late PanelEditHarness h;
  setUp(() => h = PanelEditHarness(configDir));

  Finder key(String k) => find.byKey(ValueKey(k));

  final bar = find.byType(PanelEditBar);
  final menu = key('panel-menu');
  final row = key('panel-menu-edit');
  final list = find.descendant(
    of: find.byType(PanelTab),
    matching: find.byType(SingleChildScrollView),
  );

  ScrollPosition position(WidgetTester tester) =>
      tester.widget<SingleChildScrollView>(list).controller!.position;

  Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyEvent(key);
    await tester.pumpAndSettle();
  }

  Future<void> click(WidgetTester tester, Finder finder) async {
    await tester.tap(finder, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
  }

  /// A window too short for the panel of [_actions].
  Future<void> short(WidgetTester tester, {double height = 560}) async {
    await h.pump(tester, panel: _actions(6));
    tester.view.physicalSize = Size(1280, height);
    await tester.pumpAndSettle();
  }

  group('the bar', () {
    for (final (name, theme) in [
      ('dark', AppTheme.darkTheme),
      ('light', AppTheme.lightTheme),
    ]) {
      testWidgets('has the sizes and colors of the mockup, $name', (
        tester,
      ) async {
        await h.pump(tester, theme: theme);
        await h.edit(tester);
        final cs = theme.colorScheme;
        final rect = tester.getRect(bar);
        expect(rect.height, 56);
        expect(rect.bottom, tester.getRect(find.byType(ControlBar)).bottom);
        final side =
            (tester
                        .widget<DecoratedBox>(
                          find
                              .descendant(
                                of: bar,
                                matching: find.byType(DecoratedBox),
                              )
                              .first,
                        )
                        .decoration
                    as BoxDecoration)
                .border!
                .top;
        expect((side.width, side.color), (1.0, cs.outlineVariant));

        final text = find.text('Nothing is sent while editing');
        expect(tester.getRect(text).left, rect.left + 12);
        expect(tester.widget<Text>(text).style!.fontSize, 12.5);
        expect(tester.widget<Text>(text).style!.color, cs.onSurfaceVariant);

        final done = tester.getRect(panelEditDone);
        expect((done.top, done.bottom), (rect.top + 10, rect.bottom - 10));
        expect(done.right, rect.right - 12);
        final check = tester.getRect(
          find.descendant(of: bar, matching: find.byIcon(Icons.check)),
        );
        final label = tester.getRect(find.text('Done'));
        expect(check.size, const Size.square(18));
        expect(check.left - done.left, 14);
        expect(label.left - check.right, 6);
        expect(done.right - label.right, closeTo(18, 0.01));
        final style = tester.widget<FilledButton>(panelEditDone).style!;
        expect(style.backgroundColor!.resolve({}), cs.primary);
        expect(style.foregroundColor!.resolve({}), cs.onPrimary);
        expect(style.iconColor!.resolve({}), cs.onPrimary);
      });
    }

    testWidgets('is there only while the panel is edited', (tester) async {
      await h.pump(tester);
      expect(bar, findsNothing);
      await h.tap(tester, find.text('General'));
      expect(bar, findsNothing);
      await h.edit(tester);
      expect(bar, findsOneWidget);
      await h.tap(tester, find.text('General'));
      expect(bar, findsNothing);
    });

    testWidgets('stays in place under the list while the cards scroll', (
      tester,
    ) async {
      await short(tester);
      await h.edit(tester);
      final before = tester.getRect(bar);
      expect(tester.getRect(list).bottom, before.top);
      final scroll = position(tester);
      expect(scroll.maxScrollExtent, greaterThan(300));
      for (final offset in [200.0, scroll.maxScrollExtent]) {
        scroll.jumpTo(offset);
        await tester.pumpAndSettle();
        expect(tester.getRect(bar), before, reason: '$offset');
      }
    });

    testWidgets('cuts its text for a larger text scale, with a tooltip, never '
        'Done', (tester) async {
      await h.pump(tester, panel: _actions(2));
      await h.edit(tester);
      final text = find.text('Nothing is sent while editing');
      bool cut() => tester
          .widget<CustomTooltip>(
            find.ancestor(of: text, matching: find.byType(CustomTooltip)).first,
          )
          .enabled;
      expect(cut(), isFalse, reason: 'the text fits at 1.0');
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      for (final scale in [1.3, 2.0]) {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        await tester.pumpAndSettle();
        expect(tester.getSize(bar).height, 56, reason: '$scale');
        final label = tester.renderObject<RenderBox>(find.text('Done'));
        expect(
          label.size.width,
          greaterThanOrEqualTo(label.getMaxIntrinsicWidth(double.infinity)),
          reason: '$scale',
        );
        expect(tester.takeException(), isNull);
      }
      expect(cut(), isTrue);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.moveTo(tester.getCenter(text));
      await tester.pump(const Duration(seconds: 2));
      expect(text, findsNWidgets(2), reason: 'the whole text in the tooltip');
      await mouse.removePointer();
    });

    testWidgets('says to a screen reader what Done and the menu row do', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await h.pump(tester);
      await h.menu(tester, 'panel-menu');
      expect(find.bySemanticsLabel('Edit Panel'), findsOneWidget);
      await press(tester, LogicalKeyboardKey.escape);
      await h.edit(tester);
      expect(
        tester.getSemantics(find.bySemanticsLabel('Done editing the panel')),
        isSemantics(isButton: true, hasTapAction: true, isFocused: true),
      );
      expect(
        find.bySemanticsLabel('Nothing is sent while editing'),
        findsOneWidget,
      );
      await h.menu(tester, 'panel-menu');
      expect(find.bySemanticsLabel('Done Editing'), findsOneWidget);
      semantics.dispose();
    });
  });

  group('the menu', () {
    testWidgets('has the same rows in the same places while editing', (
      tester,
    ) async {
      await h.pump(tester);
      final ids = [
        'edit',
        'search',
        'collapse',
        'expand',
        'new-page',
        'rename-page',
        'manage-pages',
        'import',
        'export',
        'delete-page',
      ];
      Future<List<Rect>> rows() async {
        await h.menu(tester, 'panel-menu');
        final rects = [
          for (final id in ids) tester.getRect(key('panel-menu-$id')),
        ];
        await press(tester, LogicalKeyboardKey.escape);
        return rects;
      }

      final normal = await rows();
      expect(normal[1].top - normal[0].bottom, 13, reason: 'a divider');
      expect(normal[2].top, normal[1].bottom);
      await h.edit(tester);
      expect(await rows(), normal);
    });

    testWidgets('open while editing: Escape closes only the menu', (
      tester,
    ) async {
      await h.pump(tester);
      await h.edit(tester);
      // Opened with the mouse, then with a key.
      await click(tester, menu);
      await press(tester, LogicalKeyboardKey.escape);
      expect(row, findsNothing);
      expect(panelIsEditing(), isTrue);
      expect(hasFocusInside(tester, menu), isTrue);

      await press(tester, LogicalKeyboardKey.enter);
      expect(hasFocusInside(tester, row), isTrue);
      await press(tester, LogicalKeyboardKey.escape);
      expect(row, findsNothing);
      expect(panelIsEditing(), isTrue);
      await press(tester, LogicalKeyboardKey.escape);
      expect(panelIsEditing(), isFalse);
    });

    testWidgets('is closed before Edit mode starts', (tester) async {
      await h.pump(tester);
      await click(tester, menu);
      await tester.tap(row, kind: PointerDeviceKind.mouse);
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 10));
        expect(
          panelIsEditing() && row.evaluate().isNotEmpty,
          isFalse,
          reason: 'frame $i',
        );
      }
      expect(panelIsEditing(), isTrue);
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('a double click on Edit Panel or on Done Editing counts once', (
      tester,
    ) async {
      await h.pump(tester);
      for (final editing in [true, false]) {
        await click(tester, menu);
        final at = tester.getCenter(row);
        for (var i = 0; i < 2; i++) {
          await tester.tapAt(at, kind: PointerDeviceKind.mouse);
          await tester.pump(const Duration(milliseconds: 60));
          await tester.pump(const Duration(milliseconds: 60));
        }
        await tester.pumpAndSettle();
        expect(panelIsEditing(), editing);
        expect(row, findsNothing);
        expect(find.byType(MenuItemButton), findsNothing);
        expect(h.sent(), isEmpty);
        await tester.pump(const Duration(seconds: 1));
      }
    });
  });

  group('the focus at the start', () {
    for (final tab in ['General', 'Panel']) {
      testWidgets('with the mouse from $tab: Done has it, without a ring, and '
          'Escape works at once', (tester) async {
        await h.pump(tester, openPanelTab: tab == 'Panel');
        await h.edit(tester);
        expect(hasFocusInside(tester, panelEditDone), isTrue);
        expect(shownRingCount(tester), 0);
        await press(tester, LogicalKeyboardKey.escape);
        expect(panelIsEditing(), isFalse);
        expect(hasFocusInside(tester, menu), isTrue);
      });
    }

    for (final held in [LogicalKeyboardKey.enter, LogicalKeyboardKey.space]) {
      testWidgets('with a held ${held.keyLabel} on the row: Done has it with '
          'its ring and is not pressed until the next press', (tester) async {
        await h.pump(tester);
        expect(await tabOnto(tester, menu), isTrue);
        await press(tester, LogicalKeyboardKey.enter);
        expect(hasFocusInside(tester, row), isTrue);
        await tester.sendKeyDownEvent(held);
        for (var i = 0; i < 12; i++) {
          await tester.pump(const Duration(milliseconds: 40));
          await tester.sendKeyRepeatEvent(held);
        }
        await tester.pumpAndSettle();
        expect(panelIsEditing(), isTrue);
        expect(hasFocusInside(tester, panelEditDone), isTrue);
        expect(shownFocusRing(tester, panelEditDone), isNotNull);
        expect(shownRingCount(tester), 1);
        await tester.sendKeyUpEvent(held);

        // Held on Done it ends the mode once and does not open the menu.
        await tester.sendKeyDownEvent(held);
        for (var i = 0; i < 12; i++) {
          await tester.pump(const Duration(milliseconds: 40));
          await tester.sendKeyRepeatEvent(held);
        }
        await tester.pumpAndSettle();
        expect(panelIsEditing(), isFalse);
        expect(row, findsNothing);
        expect(hasFocusInside(tester, menu), isTrue);
        await tester.sendKeyUpEvent(held);
        await press(tester, held);
        expect(row, findsOneWidget, reason: 'a press of its own opens it');
      });
    }

    testWidgets('Tab walks from the menu over the page and the cards to Done', (
      tester,
    ) async {
      await h.pump(tester, panel: _actions(1));
      await h.edit(tester);
      menuNode(tester).requestFocus();
      await tester.pump();
      final stops = [
        key('panel-page-switcher'),
        key('panel-card-c-1'),
        key('panel-new-card'),
        panelEditDone,
      ];
      var at = 0;
      for (var i = 0; i < 40 && at < stops.length; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        if (at + 1 < stops.length && hasFocusInside(tester, stops[at + 1])) {
          at++;
        }
        expect(hasFocusInside(tester, stops[at]), isTrue, reason: 'Tab $i');
        if (at == stops.length - 1) break;
      }
      expect(at, stops.length - 1);
    });
  });

  group('the focus at the end', () {
    late FakeShutters fake;

    /// The whole app in Edit mode with two projectors, the first selected.
    Future<void> openApp(WidgetTester tester) async {
      fake = FakeShutters()
        ..rawResponses.addAll({
          'QTS': '00',
          'QVX:SEFS1': 'SEFS1=0.0',
          'QVX:SEFS2': 'SEFS2=0.0',
        });
      await pumpApp(tester, fake);
      final c = appContainer(tester);
      c.read(commandPanelProvider.notifier).edit((_) => _actions(2));
      c.read(workspaceProvider.notifier).setNodes([
        node('1'),
        node('2', x: 400),
      ]);
      c.read(selectionProvider.notifier).set({'1'});
      await tester.pumpAndSettle();
      await startPanelEditing(tester);
    }

    Future<void> ctrl(WidgetTester tester, LogicalKeyboardKey key) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(key);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
    }

    final ways = <String, Future<void> Function(WidgetTester)>{
      'Done': (tester) => click(tester, panelEditDone),
      'Done with a key': (tester) => press(tester, LogicalKeyboardKey.enter),
      'the menu row': endPanelEditing,
      'the menu row with keys': (tester) async {
        await click(tester, menu);
        await press(tester, LogicalKeyboardKey.arrowDown);
        await press(tester, LogicalKeyboardKey.enter);
      },
      'Escape': (tester) => press(tester, LogicalKeyboardKey.escape),
      // The focus was on Done, which goes.
      'the General tab': (tester) => click(tester, find.text('General')),
    };
    for (final MapEntry(key: name, value: end) in ways.entries) {
      testWidgets('$name leaves it on the panel menu: the shortcuts of the app '
          'work, those of the canvas after a click on it', (tester) async {
        await openApp(tester);
        await end(tester);
        expect(panelIsEditing(), isFalse);
        expect(hasFocusInside(tester, menu), isTrue);

        final c = appContainer(tester);
        bool monitoring() => c.read(appSettingsProvider).isMonitoringView;
        await ctrl(tester, LogicalKeyboardKey.digit2);
        expect(monitoring(), isTrue);
        await ctrl(tester, LogicalKeyboardKey.digit1);
        expect(monitoring(), isFalse);

        await tester.tapAt(
          const Offset(900, 700),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pumpAndSettle();
        await ctrl(tester, LogicalKeyboardKey.keyA);
        expect(c.read(selectionProvider), {'1', '2'});
        for (final letter in [
          LogicalKeyboardKey.keyO,
          LogicalKeyboardKey.keyI,
          LogicalKeyboardKey.keyP,
        ]) {
          await press(tester, letter);
        }
        expect(
          [
            for (final (ip, cmd) in fake.sentCommands)
              if (ip == '10.0.0.1') cmd,
          ],
          ['OSH:0', 'OSH:1', 'OSH'],
        );
        c.read(workspaceProvider.notifier).deleteNode('2');
        await tester.pumpAndSettle();
        await ctrl(tester, LogicalKeyboardKey.keyZ);
        expect(c.read(workspaceProvider), hasLength(2));
      });
    }

    String? focused() => FocusManager.instance.primaryFocus?.debugLabel;

    /// Clicks [target] with a pointer that moves there first, as a mouse does:
    /// a menu row takes the focus from the hover.
    Future<void> hoverClick(
      WidgetTester tester,
      TestGesture mouse,
      Finder target,
    ) async {
      final at = tester.getCenter(target);
      await mouse.moveTo(at - const Offset(3, 3));
      await tester.pump();
      await mouse.moveTo(at);
      await tester.pump(const Duration(milliseconds: 100));
      await mouse.down(at);
      await tester.pump(const Duration(milliseconds: 50));
      await mouse.up();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
    }

    /// The mouse that the clicks of [openApp] have brought in already.
    Future<TestGesture> newMouse(WidgetTester tester) =>
        tester.createGesture(kind: PointerDeviceKind.mouse);

    testWidgets('the menu row leaves it on the panel menu also after a click '
        'on a projector: the menu takes it there as it opens', (tester) async {
      await openApp(tester);
      final mouse = await newMouse(tester);
      await hoverClick(tester, mouse, find.byType(ProjectorCard).first);
      expect(focused(), 'canvas');
      await hoverClick(tester, mouse, menu);
      expect(hasFocusInside(tester, menu), isTrue);
      await hoverClick(tester, mouse, row);
      expect(panelIsEditing(), isFalse);
      expect(hasFocusInside(tester, menu), isTrue);
    });

    for (final (name, target) in [
      ('Done', panelEditDone),
      ('the General tab', find.text('General')),
    ]) {
      testWidgets('$name with the mouse leaves it on the canvas after a click '
          'on a projector', (tester) async {
        await openApp(tester);
        final mouse = await newMouse(tester);
        await hoverClick(tester, mouse, find.byType(ProjectorCard).first);
        expect(focused(), 'canvas');
        expect(panelIsEditing(), isTrue);
        await hoverClick(tester, mouse, target);
        expect(panelIsEditing(), isFalse);
        expect(focused(), 'canvas');

        await press(tester, LogicalKeyboardKey.keyO);
        expect(
          [
            for (final (_, cmd) in fake.sentCommands)
              if (cmd.startsWith('OSH')) cmd,
          ],
          ['OSH:0'],
        );
        await ctrl(tester, LogicalKeyboardKey.keyA);
        expect(appContainer(tester).read(selectionProvider), {'1', '2'});
      });
    }

    testWidgets('Done with a key leaves it on the panel menu also when the '
        'canvas had it before', (tester) async {
      await openApp(tester);
      await click(tester, find.byType(ProjectorCard).first);
      expect(focused(), 'canvas');
      expect(focusInside(tester, panelEditDone), isTrue);
      await tester.pump();
      await press(tester, LogicalKeyboardKey.enter);
      expect(panelIsEditing(), isFalse);
      expect(hasFocusInside(tester, menu), isTrue);
    });

    testWidgets('Done leaves it on the panel menu when nothing had it', (
      tester,
    ) async {
      await openApp(tester);
      FocusManager.instance.primaryFocus!.unfocus();
      await tester.pumpAndSettle();
      expect(FocusManager.instance.primaryFocus, isA<FocusScopeNode>());
      await click(tester, panelEditDone);
      expect(hasFocusInside(tester, menu), isTrue);
    });

    // The drag handle takes no focus: the keyboard moves a card with its menu.
    for (final (name, control) in [
      ('the name field of a card', 'panel-card-title-c-1'),
      ('the menu button of a card', 'panel-card-menu-c-1'),
    ]) {
      for (final byKey in [false, true]) {
        testWidgets('the General tab ${byKey ? 'by keyboard' : 'clicked'} with '
            'the focus on $name leaves it where the shortcuts of the app '
            'work', (tester) async {
          await openApp(tester);
          expect(focusInside(tester, key(control)), isTrue);
          await tester.pumpAndSettle();
          expect(hasFocusInside(tester, key(control)), isTrue);

          final general = find.ancestor(
            of: find.text('General'),
            matching: find.byType(InkWell),
          );
          if (byKey) {
            await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
            for (var i = 0; i < 20 && !hasFocusInside(tester, general); i++) {
              await press(tester, LogicalKeyboardKey.tab);
            }
            await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
            // Held: its repeats do not press the button the focus goes to.
            await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
            await tester.pumpAndSettle();
            await tester.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
            await tester.pumpAndSettle();
            await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
            await tester.pumpAndSettle();
          } else {
            await hoverClick(tester, await newMouse(tester), general);
          }
          expect(panelIsEditing(), isFalse);
          // The chosen tab takes no focus itself.
          expect(hasFocusInside(tester, menu), isTrue);
          expect(row, findsNothing, reason: 'the menu stays closed');

          final c = appContainer(tester);
          bool monitoring() => c.read(appSettingsProvider).isMonitoringView;
          await ctrl(tester, LogicalKeyboardKey.digit2);
          expect(monitoring(), isTrue);
          await ctrl(tester, LogicalKeyboardKey.digit1);
          expect(monitoring(), isFalse);
        });
      }
    }
  });

  testWidgets('the second click of a double click on Done presses nothing of '
      'the card that takes its place', (tester) async {
    await short(tester);
    // A button of a card is under Done once the bar is gone.
    Finder? under(Offset at) {
      for (var c = 1; c <= 6; c++) {
        for (var i = 1; i <= 3; i++) {
          final button = key('panel-action-i-$c-$i');
          if (tester.getRect(button).deflate(4).contains(at)) return button;
        }
      }
      return null;
    }

    await h.edit(tester);
    final at = tester.getCenter(panelEditDone);
    await h.endEdit(tester);
    final scroll = position(tester);
    while (under(at) == null) {
      scroll.jumpTo(scroll.pixels + 5);
      await tester.pump();
    }
    await h.edit(tester);
    for (var i = 0; i < 2; i++) {
      await tester.tapAt(at, kind: PointerDeviceKind.mouse);
      await tester.pump(const Duration(milliseconds: 60));
      await tester.pump(const Duration(milliseconds: 60));
    }
    await tester.pumpAndSettle();
    expect(panelIsEditing(), isFalse);
    expect(under(at), isNotNull, reason: 'the case this test is for');
    expect(h.sent(), isEmpty);

    await tester.pump(const Duration(seconds: 1));
    await tester.tapAt(at, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(h.sent(), isNotEmpty, reason: 'a click of its own does');
  });

  group('the end of the list', () {
    testWidgets('is clear of the bar: the last card, New card, and the menu '
        'and the popover of the last command', (tester) async {
      await short(tester);
      await h.edit(tester);
      final scroll = position(tester);
      scroll.jumpTo(scroll.maxScrollExtent);
      await tester.pumpAndSettle();
      final top = tester.getRect(bar).top;
      final newCard = tester.getRect(key('panel-new-card'));
      expect(newCard.bottom, top - 12);
      expect(tester.getRect(key('panel-card-c-6')).bottom, newCard.top - 10);

      await click(tester, key('panel-item-menu-i-6-3'));
      for (final id in ['rename', 'copy-osc', 'osc', 'move', 'remove']) {
        final item = key('panel-item-menu-i-6-3-$id');
        expect(item.hitTestable(), findsOneWidget, reason: id);
        expect(tester.getRect(item).bottom, lessThanOrEqualTo(560 - 12));
      }
      await click(tester, key('panel-item-menu-i-6-3-osc'));
      final field = key('panel-osc-field-i-6-3');
      expect(field.hitTestable(), findsOneWidget);
      await press(tester, LogicalKeyboardKey.escape);
      expect(field, findsNothing);
      expect(panelIsEditing(), isTrue);

      await tester.pump(const Duration(seconds: 1));
      await click(tester, key('panel-new-card'));
      expect(find.byType(Dialog), findsOneWidget);
    });

    testWidgets('by keyboard the last control comes clear of the bar', (
      tester,
    ) async {
      await short(tester);
      await h.edit(tester);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pumpAndSettle();
      expect(hasFocusInside(tester, key('panel-new-card')), isTrue);
      expect(
        tester.getRect(key('panel-new-card')).bottom,
        lessThanOrEqualTo(tester.getRect(bar).top - 4),
        reason: 'its ring too',
      );
    });

    for (final (what, handle, last) in [
      ('a card', 'panel-card-handle-c-1', 'panel-card-c-6'),
      ('a command', 'panel-item-handle-i-1-1', 'panel-item-i-6-3'),
    ]) {
      testWidgets('$what dragged to the lower edge of the list scrolls it and '
          'drops at the very end', (tester) async {
        await short(tester);
        await h.edit(tester);
        final scroll = position(tester);
        final edge = tester.getRect(bar).top;
        final gesture = await tester.startGesture(
          tester.getCenter(key(handle)),
          kind: PointerDeviceKind.mouse,
        );
        Future<void> frames(int count) async {
          for (var i = 0; i < count; i++) {
            await tester.pump(const Duration(milliseconds: 16));
          }
        }

        await gesture.moveBy(const Offset(0, 12));
        await frames(2);
        // Above the zone nothing scrolls.
        await gesture.moveTo(Offset(1100, edge - 60));
        await frames(20);
        expect(scroll.pixels, 0);
        // The zone is above the bar. Every move of the pointer scrolls on.
        for (var i = 0; scroll.pixels < scroll.maxScrollExtent; i++) {
          expect(i, lessThan(300), reason: 'stuck at ${scroll.pixels}');
          await gesture.moveTo(Offset(1100, edge - 20 - i % 2));
          await frames(4);
        }

        final target = tester.getRect(key(last));
        expect(target.bottom, lessThan(edge));
        await gesture.moveTo(Offset(1100, target.bottom - 3));
        await frames(2);
        expect(key('panel-drop-line'), findsOneWidget);
        await gesture.up();
        await tester.pumpAndSettle();
        final cards = h.panel.currentPage.cards;
        if (what == 'a card') {
          expect([for (final c in cards) c.id].last, 'c-1');
        } else {
          expect([for (final i in cards.last.items) i.id].last, 'i-1-1');
        }
        expect(h.sent(), isEmpty);
      });
    }
  });

  group('the smallest window', () {
    // 800 x 600 with the title bar and the frame of the window taken off.
    for (final scale in [1.0, 1.3, 2.0]) {
      // The event log takes height from it: closed, as it opens, and drawn up
      // as far as it goes, where not even the page row fits.
      for (final log in ['closed', 'open', 'drawn up']) {
        testWidgets('shows the top row, a card and the bar, text $scale, '
            'log $log', (tester) async {
          debugDefaultTargetPlatformOverride = TargetPlatform.windows;
          addTearDown(() => debugDefaultTargetPlatformOverride = null);
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
          await pumpApp(tester, FakeShutters());
          final c = appContainer(tester);
          c.read(commandPanelProvider.notifier).edit((_) => _actions(3));
          final settings = c.read(appSettingsProvider.notifier)
            ..setShowLogs(log != 'closed');
          if (log == 'drawn up') settings.setEventLogHeight(1000);
          tester.view.physicalSize = const Size(784, 561);
          await tester.pumpAndSettle();
          await startPanelEditing(tester);
          expect(tester.takeException(), isNull);
          final whole = tester.getRect(find.byType(ControlBar));
          final top = tester.getRect(find.byType(ControlBarTabRow));
          final view = tester.getRect(list);
          final foot = tester.getRect(bar);
          expect((top.top, top.height), (whole.top + 12, 40));
          expect((foot.height, foot.bottom), (56, whole.bottom));
          switch (log) {
            case 'closed':
              // The header of the first card and its first command.
              expect(view.bottom, foot.top);
              expect(
                tester.getRect(key('panel-item-i-1-1')).bottom,
                lessThan(view.bottom),
              );
            case 'open':
              // The name of the first card.
              expect(view.bottom, foot.top);
              expect(
                tester.getCenter(key('panel-card-title-c-1')).dy,
                lessThan(view.bottom),
              );
          }
          await click(tester, panelEditDone);
          expect(panelIsEditing(), isFalse);
          expect(tester.takeException(), isNull);
          debugDefaultTargetPlatformOverride = null;
        });

        for (final pages in [1, 2]) {
          testWidgets('an empty page, $pages in the panel, has New card within '
              'reach, text $scale, log $log', (tester) async {
            debugDefaultTargetPlatformOverride = TargetPlatform.windows;
            addTearDown(() => debugDefaultTargetPlatformOverride = null);
            tester.platformDispatcher.textScaleFactorTestValue = scale;
            addTearDown(
              tester.platformDispatcher.clearTextScaleFactorTestValue,
            );
            await pumpApp(tester, FakeShutters());
            final c = appContainer(tester);
            c
                .read(commandPanelProvider.notifier)
                .edit((_) => _emptyPage(pages));
            final settings = c.read(appSettingsProvider.notifier)
              ..setShowLogs(log != 'closed');
            if (log == 'drawn up') settings.setEventLogHeight(1000);
            tester.view.physicalSize = const Size(784, 561);
            await tester.pumpAndSettle();
            await startPanelEditing(tester);
            expect(tester.takeException(), isNull);

            // Drawn up, the log leaves no room for a control of the page.
            if (log != 'drawn up') {
              final newCard = key('panel-new-card');
              await tester.ensureVisible(newCard);
              await tester.pumpAndSettle();
              final button = tester.getRect(newCard);
              final view = tester.getRect(list);
              expect(view.bottom, tester.getRect(bar).top);
              expect(button.height, 40);
              expect(button.top, greaterThanOrEqualTo(view.top));
              expect(button.bottom, lessThanOrEqualTo(view.bottom));
              await click(tester, newCard);
              expect(key('new-card-name'), findsOneWidget);
            }
            debugDefaultTargetPlatformOverride = null;
          });
        }
      }
    }
  });

  testWidgets('an empty page stands where it stood outside Edit mode, and '
      'scrolls only when it does not fit', (tester) async {
    await h.pump(tester, panel: _emptyPage(2));
    final parts = [
      find.byType(DialogIconTile),
      find.text('This page is empty'),
      key('panel-empty-open-library'),
      key('panel-new-card'),
    ];
    List<Rect> rects() => [for (final part in parts) tester.getRect(part)];
    final before = rects();
    final body = tester.getRect(key('panel-empty'));
    expect([for (final r in before) r.top - body.top], [64, 126, 209, 259]);
    expect(
      [for (final r in before) r.center.dx - body.center.dx],
      [0, 0, 0, 0],
    );
    await h.edit(tester);
    expect(rects(), before);
    expect(position(tester).maxScrollExtent, 0);

    tester.view.physicalSize = const Size(1280, 340);
    await tester.pumpAndSettle();
    expect(rects(), before);
    expect(position(tester).maxScrollExtent, greaterThan(0));
    // By keyboard too.
    expect(await tabOnto(tester, key('panel-new-card')), isTrue);
    await tester.pumpAndSettle();
    expect(
      tester.getRect(key('panel-new-card')).bottom,
      lessThanOrEqualTo(tester.getRect(bar).top),
    );
  });

  testWidgets('on a Mac: from the menu with the mouse, Escape, the focus back '
      'on the menu', (tester) async {
    await h.pump(tester, openPanelTab: false);
    await h.edit(tester);
    expect(tester.getSize(bar).height, 56);
    expect(tester.getSize(panelEditDone).height, 36);
    expect(hasFocusInside(tester, panelEditDone), isTrue);
    await press(tester, LogicalKeyboardKey.escape);
    expect(panelIsEditing(), isFalse);
    expect(hasFocusInside(tester, menu), isTrue);
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWidgets('a panel without a card can be edited', (tester) async {
    await h.pump(tester, panel: CommandPanel.empty());
    await h.edit(tester);
    expect(bar, findsOneWidget);
    expect(key('panel-empty'), findsOneWidget);
    expect(tester.getRect(key('panel-empty')).bottom, tester.getRect(bar).top);
    await h.endEdit(tester);
    expect(bar, findsNothing);
  });
}

/// The focus node of the panel menu's button.
FocusNode menuNode(WidgetTester tester) => tester
    .widget<PanelRoundButton>(find.byKey(const ValueKey('panel-menu')))
    .focusNode!;
