import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/services/panasonic_protocol_service.dart';
import 'package:projector_grid/features/workspace/presentation/providers/selection_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/app_dropdown.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/control_bar/control_bar_parts.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/control_bar/general_tab.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/control_bar/input_card.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/control_bar/lens_card.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/control_bar/power_card.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/control_bar/test_pattern_card.dart';

import '../helpers/app_fonts.dart';
import '../helpers/app_harness.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/provider_harness.dart';
import '../helpers/test_config_dir.dart';

/// One Tab stop of the General tab: its name, its card and where it sits
/// inside the card.
typedef _Stop = ({String name, String card, Rect rect});

const _power = [
  'Power: Power On',
  'Power: Power Standby',
  'Power: Shutter Open',
  'Power: Shutter Close',
  'Power: OSD On',
  'Power: OSD Off',
];

const _input = ['Input: list', 'Input: Set'];

List<String> _steps(String prefix) => [
  for (final side in ['left-fast', 'left-normal', 'left-slow'])
    'Lens: $prefix-$side',
  for (final side in ['right-slow', 'right-normal', 'right-fast'])
    'Lens: $prefix-$side',
];

/// Header, then the cross from top to bottom with its middle row from left to
/// right, Focus, Zoom and the Lens setup row.
final _lens = [
  'Lens: lens-lock',
  'Lens: lens-home',
  'Lens: lens-up-fast',
  'Lens: lens-up-normal',
  'Lens: lens-up-slow',
  ..._steps('lens'),
  'Lens: lens-down-slow',
  'Lens: lens-down-normal',
  'Lens: lens-down-fast',
  ..._steps('focus'),
  ..._steps('zoom'),
  'Lens: lens-setup-toggle',
];

const _setup = [
  'Lens: Calibration list',
  'Lens: Calibration Set',
  'Lens: Lens type list',
  'Lens: Lens type Set',
];

/// The Test pattern card with [slots] favourite slots that are Tab stops.
List<String> _pattern([int slots = 4]) => [
  'Pattern: test-pattern-off',
  for (var i = 0; i < slots; i++) 'Pattern: favorite-slot-$i',
  'Pattern: list',
  'Pattern: Show',
];

List<String> _tabOrder({int slots = 4, bool setup = false}) => [
  ..._power,
  ..._input,
  ..._lens,
  if (setup) ..._setup,
  ..._pattern(slots),
];

const _cards = <Type, String>{
  PowerCard: 'Power',
  InputCard: 'Input',
  LensCard: 'Lens',
  TestPatternCard: 'Pattern',
};

bool _namingKey(String key) =>
    key.startsWith('lens-') ||
    key.startsWith('focus-') ||
    key.startsWith('zoom-') ||
    key.startsWith('favorite-slot-') ||
    key == 'test-pattern-off';

/// The focused control when it is one of the General tab's, else null.
_Stop? _focused() {
  final node = FocusManager.instance.primaryFocus;
  String? name;
  String? row;
  Element? card;
  var inTab = false;
  node?.context?.visitAncestorElements((e) {
    final widget = e.widget;
    final key = widget.key;
    if (key is ValueKey<String> && _namingKey(key.value)) name ??= key.value;
    if (widget is CommandButton) name ??= widget.label;
    if (widget is AppDropdown) name ??= 'list';
    if (widget is CommandRow) row ??= widget.label;
    if (widget is DropdownSendRow) row ??= widget.label;
    if (_cards.containsKey(widget.runtimeType)) card ??= e;
    if (widget is GeneralTab) inTab = true;
    return !inTab;
  });
  if (!inTab) return null;
  final cardName = _cards[card!.widget.runtimeType]!;
  final box = card!.renderObject! as RenderBox;
  return (
    name: '$cardName: ${row == null ? '' : '$row '}$name',
    card: cardName,
    rect: node!.rect.shift(-box.localToGlobal(Offset.zero)),
  );
}

void main() {
  useTempConfigDir();
  setUpAll(loadAppFonts);

  /// The app with projector 1 selected.
  Future<void> pumpBar(WidgetTester tester) async {
    final fake = FakeProtocolService()
      ..pollResults['10.0.0.1'] = (ProbeResult.online, telemetry());
    await pumpApp(tester, fake);
    final container = appContainer(tester);
    container.read(workspaceProvider.notifier).setNodes([node('1')]);
    container.read(selectionProvider.notifier).set({'1'});
    await tester.pumpAndSettle();
  }

  ScrollPosition scroll(WidgetTester tester) => tester
      .state<ScrollableState>(
        find
            .descendant(
              of: find.byType(GeneralTab),
              matching: find.byType(Scrollable),
            )
            .first,
      )
      .position;

  Future<void> click(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder, kind: PointerDeviceKind.mouse);
    // Past the favourite slot's double-click lock.
    await tester.pumpAndSettle(const Duration(seconds: 1));
  }

  /// Every stop of the General tab, from where Tab (Shift+Tab with [back])
  /// enters it to where it leaves. [before] runs before each key press.
  Future<List<_Stop>> walk(
    WidgetTester tester, {
    bool back = false,
    VoidCallback? before,
  }) async {
    Future<void> press() async {
      before?.call();
      await tester.pumpAndSettle();
      if (back) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      if (back) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pumpAndSettle();
    }

    for (var i = 0; i < 100 && _focused() != null; i++) {
      await press();
    }
    for (var i = 0; i < 100 && _focused() == null; i++) {
      await press();
    }
    final stops = <_Stop>[];
    for (var stop = _focused(); stop != null && stops.length < 100;) {
      stops.add(stop);
      await press();
      stop = _focused();
    }
    return stops;
  }

  /// Inside a card every stop is right of the one before it, or below it.
  void expectReadsAsDrawn(List<_Stop> stops) {
    for (var i = 1; i < stops.length; i++) {
      final a = stops[i - 1];
      final b = stops[i];
      if (a.card != b.card) continue;
      final sameRow = (b.rect.center.dy - a.rect.center.dy).abs() < 4;
      expect(
        sameRow
            ? b.rect.center.dx > a.rect.center.dx
            : b.rect.center.dy > a.rect.center.dy,
        isTrue,
        reason: '${b.name} comes after ${a.name}',
      );
    }
  }

  Future<void> expectOrder(
    WidgetTester tester,
    List<String> order, {
    VoidCallback? beforeTab,
    VoidCallback? beforeShiftTab,
  }) async {
    final forth = await walk(tester, before: beforeTab);
    expect([for (final s in forth) s.name], order);
    expectReadsAsDrawn(forth);
    final back = await walk(tester, back: true, before: beforeShiftTab);
    expect([for (final s in back) s.name], order.reversed.toList());
  }

  Future<void> fillFirstSlot(WidgetTester tester) =>
      click(tester, find.byKey(const ValueKey('favorite-slot-0')));

  Future<void> pickRed(WidgetTester tester) async {
    await click(
      tester,
      find
          .descendant(
            of: find.byType(TestPatternCard),
            matching: find.text('White'),
          )
          .last,
    );
    await tester.tap(find.text('Red').last, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
  }

  testWidgets('Tab walks the tab as drawn with nothing picked', (tester) async {
    await pumpBar(tester);
    await expectOrder(tester, _tabOrder());
  });

  testWidgets('Tab walks the tab as drawn after the first slot is filled', (
    tester,
  ) async {
    await pumpBar(tester);
    await fillFirstSlot(tester);
    // The picked pattern is a favourite now: the empty slots cannot add it.
    await expectOrder(tester, _tabOrder(slots: 1));
  });

  testWidgets('Tab walks the tab as drawn after another pattern is picked', (
    tester,
  ) async {
    await pumpBar(tester);
    await fillFirstSlot(tester);
    await pickRed(tester);
    await expectOrder(tester, _tabOrder());
  });

  testWidgets('Tab walks the tab as drawn at any scroll offset', (
    tester,
  ) async {
    await pumpBar(tester);
    tester.view.physicalSize = const Size(1280, 700);
    await tester.pumpAndSettle();
    final position = scroll(tester);
    expect(position.maxScrollExtent, greaterThan(0));
    await expectOrder(
      tester,
      _tabOrder(),
      beforeTab: () => position.jumpTo(position.maxScrollExtent),
      beforeShiftTab: () => position.jumpTo(0),
    );
  });

  testWidgets(
    'Tab walks the open Lens setup between its row and the next card',
    (tester) async {
      await pumpBar(tester);
      await click(tester, find.byKey(const ValueKey('lens-setup-toggle')));
      await expectOrder(tester, _tabOrder(setup: true));
    },
  );

  testWidgets('Tab walks what a lens lock leaves of the Lens card', (
    tester,
  ) async {
    await pumpBar(tester);
    await click(tester, find.byKey(const ValueKey('lens-setup-toggle')));
    await click(tester, find.byKey(const ValueKey('lens-lock')));
    await expectOrder(tester, [
      ..._power,
      ..._input,
      'Lens: lens-lock',
      'Lens: lens-setup-toggle',
      'Lens: Calibration list',
      'Lens: Lens type list',
      'Lens: Lens type Set',
      ..._pattern(),
    ]);
  });
}
