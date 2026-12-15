import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/alert_panel_parts.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/alert_scroll_area.dart';

import '../helpers/alert_panel_harness.dart';
import '../helpers/app_fonts.dart';
import '../helpers/focus_ring_probe.dart';
import '../helpers/test_config_dir.dart';
import '../helpers/workspace_button_ring.dart';

void main() {
  useTempConfigDir();
  pinTraditionalHighlight();
  setUpAll(loadAppFonts);
  final windows = TargetPlatformVariant.only(TargetPlatform.windows);

  Finder listView() => find.descendant(
    of: find.byType(AlertScrollArea),
    matching: find.byType(ListView),
  );

  ScrollPosition position(WidgetTester tester) => tester
      .state<ScrollableState>(
        find.descendant(of: listView(), matching: find.byType(Scrollable)),
      )
      .position;

  Finder headerInk() => find.descendant(
    of: find.byType(AcknowledgedHeader),
    matching: find.byType(InkWell),
  );

  /// Shift+Tab until the focus is on the Acknowledged header.
  Future<void> shiftTabOnto(WidgetTester tester) async {
    for (var i = 0; i < 60; i++) {
      if (headerInk().evaluate().isNotEmpty &&
          hasFocusInside(tester, headerInk())) {
        return;
      }
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pumpAndSettle();
    }
    fail('Shift+Tab never reached the Acknowledged header');
  }

  /// The header and its ring are out of the fades: the bottom one is 36 px
  /// and the top one 28 px, and a side that is not scrolled has none.
  void expectClearOfFades(WidgetTester tester, String when) {
    final list = tester.getRect(listView());
    final ring = tester.getRect(headerInk()).inflate(4);
    final p = position(tester);
    if (p.pixels < p.maxScrollExtent - 2) {
      expect(
        ring.bottom,
        lessThanOrEqualTo(list.bottom - 36),
        reason: '$when: the header ring is in the bottom fade',
      );
    }
    if (p.pixels > 2) {
      expect(
        ring.top,
        greaterThanOrEqualTo(list.top + 28),
        reason: '$when: the header ring is in the top fade',
      );
    }
    expect(ring.top, greaterThanOrEqualTo(list.top - 4), reason: when);
    expect(ring.bottom, lessThanOrEqualTo(list.bottom + 4), reason: when);
  }

  testWidgets('a focused Acknowledged header stays clear of the fades while '
      'its fold opens and closes', (tester) async {
    await pumpManyAlerts(tester, size: const Size(900, 900));
    // Every projector's rows open: a list that scrolls, the fold at its end.
    await tester.tap(find.byIcon(Icons.unfold_more));
    await tester.pumpAndSettle();
    expect(position(tester).maxScrollExtent, greaterThan(100));
    position(tester).jumpTo(position(tester).maxScrollExtent);
    await tester.pumpAndSettle();
    await shiftTabOnto(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pumpAndSettle();
    expectClearOfFades(tester, 'on focus');

    for (final (name, key) in [
      ('open', LogicalKeyboardKey.enter),
      ('close', LogicalKeyboardKey.space),
      ('open again', LogicalKeyboardKey.enter),
    ]) {
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
      expect(
        hasFocusInside(tester, headerInk()),
        isTrue,
        reason: '$name: the header keeps focus',
      );
      expectClearOfFades(tester, 'after $name');
      // One reveal, not a loop: a second settle moves nothing.
      final after = position(tester).pixels;
      await tester.pumpAndSettle();
      expect(position(tester).pixels, after, reason: name);
    }
  }, variant: windows);

  testWidgets('nothing scrolls when the focused row is already clear', (
    tester,
  ) async {
    await pumpManyAlerts(tester, size: const Size(900, 900));
    // Folded, the list fits: no scroll range at all.
    expect(position(tester).maxScrollExtent, 0);
    await tester.tap(headerInk(), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    await shiftTabOnto(tester);
    final before = position(tester).pixels;
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    expect(position(tester).pixels, before);
  }, variant: windows);
}
