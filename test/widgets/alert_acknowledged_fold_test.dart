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

  Finder inHeader(Finder part) =>
      find.descendant(of: find.byType(AcknowledgedHeader), matching: part);

  /// Where the header's parts sit, from the header's own top left.
  ({double height, Offset divider, Offset chevron, Offset text, Rect ink})
  parts(WidgetTester tester) {
    final origin = tester.getTopLeft(find.byType(AcknowledgedHeader));
    return (
      height: tester.getSize(find.byType(AcknowledgedHeader)).height,
      divider: tester.getTopLeft(inHeader(find.byType(Divider))) - origin,
      chevron: tester.getTopLeft(inHeader(find.byType(AlertChevron))) - origin,
      text:
          tester.getTopLeft(
            inHeader(find.textContaining('Acknowledged', findRichText: true)),
          ) -
          origin,
      ink: tester.getRect(headerInk()).shift(-origin),
    );
  }

  /// Both panels, the fold closed and then open.
  Future<void> inBothPanels(
    WidgetTester tester,
    void Function(String where, bool open) check,
  ) async {
    await pumpManyAlerts(tester);
    check('Active alerts, closed', false);
    await tester.tap(headerInk(), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    check('Active alerts, open', true);
    // A new scope, not the first one with other overrides.
    await tester.pumpWidget(const SizedBox());
    await pumpOneProjectorPanel(tester);
    check('projector panel, closed', false);
    await tester.tap(headerInk(), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    check('projector panel, open', true);
  }

  group('the Acknowledged header', () {
    testWidgets('the acknowledged header\'s hover keeps clear of the divider', (
      tester,
    ) async {
      await inBothPanels(tester, (where, open) {
        final p = parts(tester);
        final dividerBottom = p.divider.dy + 1;
        expect(
          p.ink.top - dividerBottom,
          AcknowledgedHeader.hoverGap,
          reason: '$where: gap under the divider',
        );
        // The same gap below, so the centred row stays centred.
        expect(
          AcknowledgedHeader.height - p.ink.bottom,
          AcknowledgedHeader.hoverGap,
          reason: '$where: gap under the fill',
        );
      });
    }, variant: windows);

    testWidgets('the acknowledged header\'s text and chevron stay put', (
      tester,
    ) async {
      // Measured on the base, from the header's own top left.
      await inBothPanels(tester, (where, open) {
        final p = parts(tester);
        expect(p.height, open ? 43 : 40, reason: where);
        expect(p.divider, const Offset(0, 5), reason: where);
        expect(p.chevron, const Offset(6, 15), reason: where);
        expect(p.text, const Offset(30, 14), reason: where);
      });
    }, variant: windows);
  });

  group('the Acknowledged fold', () {
    testWidgets('an open fold leaves 7 px of air under the header\'s ring', (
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
      // The 34 px of room less the gap above and below; only the entry grew,
      // below it.
      expect(ink.height, 34 - 2 * AcknowledgedHeader.hoverGap);
      final firstLine = find.byType(AcknowledgedAlertLine).first;
      final ringBottom = ink.bottom + 4;
      // The ring ends where the room ends: the 3 px of the entry and the 4 px
      // between entries are clear below it, the row's icon one more.
      expect(
        tester.getTopLeft(firstLine).dy - ringBottom,
        7,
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
