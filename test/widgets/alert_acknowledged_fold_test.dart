import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/alert_panel_parts.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/alert_row.dart';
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

  group('the Acknowledged fold', () {
    testWidgets('an open fold leaves 4 px of air under the header\'s ring', (
      tester,
    ) async {
      await pumpManyAlerts(tester);
      // Six acknowledged alerts: the fold starts closed.
      position(tester).jumpTo(position(tester).maxScrollExtent);
      await tester.pumpAndSettle();
      final closed = tester.getRect(find.byType(AcknowledgedHeader));
      expect(closed.height, AcknowledgedHeader.height);
      await tester.tap(headerInk(), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      position(tester).jumpTo(position(tester).maxScrollExtent);
      await tester.pumpAndSettle();

      final header = tester.getRect(find.byType(AcknowledgedHeader));
      expect(
        header.height,
        AcknowledgedHeader.height + AcknowledgedHeader.openExtra,
      );
      final ink = tester.getRect(headerInk());
      // The control itself keeps its 34 px; only the entry grew, below it.
      expect(ink.height, 34);
      final firstLine = find.byType(AcknowledgedAlertLine).first;
      final ringBottom = ink.bottom + 4;
      // The ring's edge was on the row's top edge (0 px); now 3 px above it,
      // so the row's icon, which starts 1 px inside the row, is 4 px clear.
      expect(
        tester.getTopLeft(firstLine).dy - ringBottom,
        3,
        reason: 'air between the ring and the first acknowledged row',
      );
      final icon = tester.getRect(
        find.descendant(of: firstLine, matching: find.byType(Icon)).first,
      );
      expect(icon.top - ringBottom, greaterThanOrEqualTo(4));
    }, variant: windows);

    testWidgets('only the rows below the open header move, by 3 px', (
      tester,
    ) async {
      await pumpManyAlerts(tester);
      final list = tester.getRect(listView());
      final before = tester.getRect(find.byType(AcknowledgedHeader));
      expect(before.height, AcknowledgedHeader.height);
      await tester.tap(headerInk(), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(tester.getRect(find.byType(AcknowledgedHeader)).top, before.top);
      expect(
        tester.getTopLeft(find.byType(AcknowledgedAlertLine).first).dy -
            tester.getRect(find.byType(AcknowledgedHeader)).bottom,
        4,
        reason: 'the usual gap between two entries',
      );
      expect(tester.getRect(listView()).topLeft, list.topLeft);
    }, variant: windows);

    testWidgets('a focused header rings with the same 4 px around it', (
      tester,
    ) async {
      await pumpManyAlerts(tester);
      await tester.tap(headerInk(), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(await tabOnto(tester, headerInk()), isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pumpAndSettle();
      expect(shownFocusRing(tester, headerInk()), isNotNull);
    }, variant: windows);
  });
}
