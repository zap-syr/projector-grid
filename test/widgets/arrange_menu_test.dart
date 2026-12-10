import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/features/workspace/domain/arrange_rules.dart';
import 'package:projector_grid/features/workspace/presentation/providers/alignment_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/app_settings_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/selection_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/arrange/arrange_grid_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/custom_tooltip.dart';

import '../helpers/app_fonts.dart';
import '../helpers/app_harness.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/provider_harness.dart';
import '../helpers/test_config_dir.dart';

class _FakeAlignment extends AlignmentNotifier {
  void show() => state = state.copyWith(active: true);
}

final _labels = [for (final c in ArrangeCommand.values) c.label];

void main() {
  // The real font: a label that fits its 200 px slot must not wrap.
  setUpAll(loadAppFonts);
  useTempConfigDir();

  late ProviderContainer c;

  /// The app with four projectors in a loose column (card 4 apart from the
  /// others) and [selected] of the first three selected.
  Future<void> pump(
    WidgetTester tester, {
    int selected = 3,
    bool alignmentMode = false,
  }) async {
    await pumpApp(
      tester,
      FakeProtocolService(),
      overrides: [alignmentProvider.overrideWith(_FakeAlignment.new)],
    );
    c = appContainer(tester);
    c.read(workspaceProvider.notifier).setNodes([
      node('1', x: 100, y: 40),
      node('2', x: 160, y: 200),
      node('3', x: 60, y: 360),
      node('4', x: 700, y: 360),
    ]);
    c.read(selectionProvider.notifier).set({
      for (var i = 1; i <= selected; i++) '$i',
    });
    if (alignmentMode) {
      (c.read(alignmentProvider.notifier) as _FakeAlignment).show();
    }
    await tester.pumpAndSettle();
  }

  Offset at(String id) {
    final n = c.read(workspaceProvider).firstWhere((n) => n.id == id);
    return Offset(n.x, n.y);
  }

  /// A mouse click on [target], the pointer gone again afterwards so that a
  /// later hover can add its own.
  Future<void> click(
    WidgetTester tester,
    Finder target, {
    int buttons = kPrimaryButton,
  }) async {
    final mouse = await tester.startGesture(
      tester.getCenter(target),
      kind: PointerDeviceKind.mouse,
      buttons: buttons,
    );
    await mouse.up();
    await mouse.removePointer();
    await tester.pumpAndSettle();
  }

  Future<void> openArrangeMenu(WidgetTester tester) =>
      click(tester, find.text('Arrange'));

  Finder item(String label) => find.widgetWithText(MenuItemButton, label);

  bool enabled(WidgetTester tester, String label) =>
      tester.widget<MenuItemButton>(item(label)).onPressed != null;

  /// What the tooltip says while the pointer is over [target], or null.
  Future<String?> tooltipOver(WidgetTester tester, Finder target) async {
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getCenter(target));
    await tester.pump(const Duration(milliseconds: 800));
    final bubble = find.byType(TooltipBubble);
    final String? said = bubble.evaluate().isEmpty
        ? null
        : tester
              .widget<Text>(
                find.descendant(of: bubble, matching: find.byType(Text)).first,
              )
              .data;
    // The pointer leaves, so the next call starts from no tooltip.
    await mouse.moveTo(Offset.zero);
    await mouse.removePointer();
    await tester.pump(const Duration(milliseconds: 100));
    return said;
  }

  testWidgets('the arrange menu sits between edit and tools with nine '
      'commands', (tester) async {
    await pump(tester);

    final bar = find.descendant(
      of: find.byType(MenuBar),
      matching: find.byType(SubmenuButton),
    );
    final tops = <String>[];
    for (final button in tester.widgetList<SubmenuButton>(bar)) {
      tops.add((button.child! as Text).data!);
    }
    expect(tops, ['File', 'Edit', 'Arrange', 'Tools', 'View', 'Help']);

    await openArrangeMenu(tester);
    final ys = [for (final l in _labels) tester.getTopLeft(find.text(l)).dy];
    expect(ys, orderedEquals([...ys]..sort()), reason: 'in order');
    // Dividers between the four groups: a wider step after 3, 6 and 8.
    final steps = [for (var i = 1; i < ys.length; i++) ys[i] - ys[i - 1]];
    final plain = steps.first;
    for (final i in [0, 1, 3, 4, 6]) {
      expect(steps[i], plain, reason: 'inside a group, step $i');
    }
    for (final i in [2, 5, 7]) {
      expect(steps[i], greaterThan(plain), reason: 'after a group, step $i');
    }
    // The icons sit in the gutter.
    for (final icon in [
      Icons.align_horizontal_left,
      Icons.align_horizontal_center,
      Icons.align_horizontal_right,
      Icons.align_vertical_top,
      Icons.align_vertical_center,
      Icons.align_vertical_bottom,
      Icons.horizontal_distribute,
      Icons.vertical_distribute,
      Icons.grid_view,
    ]) {
      expect(find.byIcon(icon), findsWidgets, reason: '$icon');
    }
    // No shortcut is shown or bound.
    expect(find.textContaining('Ctrl'), findsNothing);
    for (final l in _labels) {
      expect(find.text(l), findsOneWidget, reason: l);
    }
  });

  testWidgets('arrange items are enabled for a selection of three', (
    tester,
  ) async {
    await pump(tester);
    await openArrangeMenu(tester);
    for (final l in _labels) {
      expect(enabled(tester, l), isTrue, reason: l);
    }
  });

  testWidgets('arrange items are disabled with the right tooltip', (
    tester,
  ) async {
    // One selected: everything needs 2 or more (Distribute 3).
    await pump(tester, selected: 1);
    await openArrangeMenu(tester);
    for (final l in _labels) {
      expect(enabled(tester, l), isFalse, reason: l);
    }
    expect(
      await tooltipOver(tester, find.text('Align Left')),
      'Select 2 or more projectors',
    );
    expect(
      await tooltipOver(tester, find.text('Arrange in Grid...')),
      'Select 2 or more projectors',
    );
    expect(
      await tooltipOver(tester, find.text('Distribute Vertically')),
      'Select 3 or more projectors',
    );

    // Two selected: Align and the grid work, Distribute needs three.
    c.read(selectionProvider.notifier).set({'1', '2'});
    await tester.pumpAndSettle();
    expect(enabled(tester, 'Align Top'), isTrue);
    expect(enabled(tester, 'Arrange in Grid...'), isTrue);
    expect(enabled(tester, 'Distribute Horizontally'), isFalse);
    expect(
      await tooltipOver(tester, find.text('Distribute Horizontally')),
      'Select 3 or more projectors',
    );
    expect(await tooltipOver(tester, find.text('Align Top')), isNull);
  });

  testWidgets('arrange items are disabled in Alignment mode', (tester) async {
    await pump(tester, alignmentMode: true);
    await openArrangeMenu(tester);
    for (final l in _labels) {
      expect(enabled(tester, l), isFalse, reason: l);
    }
    expect(
      await tooltipOver(tester, find.text('Align Left')),
      'Not available in Alignment mode',
    );
  });

  testWidgets('arrange items are disabled in the Monitoring view', (
    tester,
  ) async {
    await pump(tester);
    c.read(appSettingsProvider.notifier).setMonitoringView(true);
    await tester.pumpAndSettle();
    await openArrangeMenu(tester);
    for (final l in _labels) {
      expect(enabled(tester, l), isFalse, reason: l);
    }
    expect(
      await tooltipOver(tester, find.text('Distribute Horizontally')),
      'Only in the Controls view',
    );
  });

  testWidgets('an align command moves the selection and closes the menu', (
    tester,
  ) async {
    await pump(tester);

    await openArrangeMenu(tester);
    await click(tester, find.text('Align Left'));

    expect(at('1').dx, 60);
    expect(at('2').dx, 60);
    expect(at('3').dx, 60);
    expect(at('4'), const Offset(700, 360), reason: 'not selected');
    expect(find.text('Align Left'), findsNothing, reason: 'menu closed');
    expect(c.read(workspaceProvider.notifier).canUndo, isTrue);
    c.read(workspaceProvider.notifier).undo();
    expect(at('1').dx, 100);
  });

  testWidgets('arranged cards slide to their new places', (tester) async {
    await pump(tester);
    final before = tester.getTopLeft(find.text('Proj 1'));

    c.read(workspaceProvider.notifier).arrangeCards({
      '1',
      '2',
      '3',
    }, ArrangeCommand.alignLeft);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 65));
    final midway = tester.getTopLeft(find.text('Proj 1'));
    await tester.pumpAndSettle();
    final after = tester.getTopLeft(find.text('Proj 1'));

    // Card 1 goes 40 px left: it is neither still nor there at half time.
    expect(after.dx, before.dx - 40);
    expect(midway.dx, lessThan(before.dx));
    expect(midway.dx, greaterThan(after.dx));
  });

  testWidgets('arrange in grid... opens the dialog for the selection', (
    tester,
  ) async {
    await pump(tester);
    await openArrangeMenu(tester);

    await click(tester, find.text('Arrange in Grid...'));

    expect(find.byType(ArrangeGridDialog), findsOneWidget);
    expect(find.text('3 selected projectors'), findsOneWidget);
  });

  group('card menu', () {
    // The menu bar has an Arrange too; the card's menu opens above it.
    final cardArrange = find.text('Arrange').last;

    Future<void> openCardMenu(WidgetTester tester, String name) =>
        click(tester, find.text(name), buttons: kSecondaryButton);

    testWidgets('the card menu arrange submenu is disabled with one card '
        'selected and keeps the menu height', (tester) async {
      await pump(tester, selected: 3);
      await openCardMenu(tester, 'Proj 1');
      final withThree = [
        tester.getTopLeft(find.text('Select in Group')).dy,
        tester.getTopLeft(cardArrange).dy,
        tester.getTopLeft(find.text('Delete')).dy,
      ];
      expect(withThree[0], lessThan(withThree[1]));
      expect(withThree[1], lessThan(withThree[2]));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      c.read(selectionProvider.notifier).set({'1'});
      await tester.pumpAndSettle();
      await openCardMenu(tester, 'Proj 1');
      final withOne = [
        tester.getTopLeft(find.text('Select in Group')).dy,
        tester.getTopLeft(cardArrange).dy,
        tester.getTopLeft(find.text('Delete')).dy,
      ];
      // The same distances: Delete never moves between one and several.
      expect(withOne[1] - withOne[0], withThree[1] - withThree[0]);
      expect(withOne[2] - withOne[1], withThree[2] - withThree[1]);

      final submenu = tester.widget<SubmenuButton>(
        find.widgetWithText(SubmenuButton, 'Arrange').last,
      );
      expect(submenu.menuChildren, isEmpty, reason: 'disabled');
      expect(
        await tooltipOver(tester, cardArrange),
        'Select 2 or more projectors',
      );
    });

    testWidgets('the card menu arrange submenu acts on the whole selection', (
      tester,
    ) async {
      await pump(tester, selected: 3);
      await openCardMenu(tester, 'Proj 1');

      await click(tester, cardArrange);
      for (final l in _labels) {
        expect(find.text(l), findsOneWidget, reason: l);
      }
      await click(tester, find.text('Align Left'));

      expect([at('1').dx, at('2').dx, at('3').dx], [60, 60, 60]);
      expect(at('4'), const Offset(700, 360));
      expect(find.text('Delete'), findsNothing, reason: 'menu closed');
    });

    testWidgets('the card menu arrange submenu follows Alignment mode', (
      tester,
    ) async {
      await pump(tester, selected: 3, alignmentMode: true);
      await openCardMenu(tester, 'Proj 1');
      expect(
        await tooltipOver(tester, cardArrange),
        'Not available in Alignment mode',
      );
    });
  });

  group('macOS menu bar', () {
    testWidgets('the mac menu bar has arrange between edit and tools', (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      try {
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          const MethodChannel('flutter/menu'),
          (_) async => null,
        );
        addTearDown(
          () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            const MethodChannel('flutter/menu'),
            null,
          ),
        );
        await pump(tester, selected: 2);

        final bar = tester.widget<PlatformMenuBar>(
          find.byType(PlatformMenuBar),
        );
        final labels = [
          for (final m in bar.menus)
            if (m is PlatformMenu) m.label,
        ];
        final arrange = labels.indexOf('Arrange');
        expect(arrange, greaterThan(0));
        expect(labels[arrange - 1], 'Edit');
        expect(labels[arrange + 1], 'Tools');

        final menu = bar.menus.whereType<PlatformMenu>().firstWhere(
          (m) => m.label == 'Arrange',
        );
        final groups = menu.menus.whereType<PlatformMenuItemGroup>().toList();
        expect([for (final g in groups) g.members.length], [3, 3, 2, 1]);
        final items = [
          for (final g in groups) ...g.members.whereType<PlatformMenuItem>(),
        ];
        expect([for (final i in items) i.label], _labels);
        // Two selected: Distribute is disabled, the rest can run.
        expect(
          [for (final i in items) i.onSelected != null],
          [
            true, true, true, true, true, true, false, false, true, //
          ],
        );
        expect(items.every((i) => i.shortcut == null), isTrue);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });

    testWidgets('the mac menu disables every item in Alignment mode', (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      try {
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          const MethodChannel('flutter/menu'),
          (_) async => null,
        );
        addTearDown(
          () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            const MethodChannel('flutter/menu'),
            null,
          ),
        );
        await pump(tester, selected: 3, alignmentMode: true);
        final bar = tester.widget<PlatformMenuBar>(
          find.byType(PlatformMenuBar),
        );
        final menu = bar.menus.whereType<PlatformMenu>().firstWhere(
          (m) => m.label == 'Arrange',
        );
        final items = [
          for (final g in menu.menus.whereType<PlatformMenuItemGroup>())
            ...g.members.whereType<PlatformMenuItem>(),
        ];
        expect(items.every((i) => i.onSelected == null), isTrue);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  });
}
