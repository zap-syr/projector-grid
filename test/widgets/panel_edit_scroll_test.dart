import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/features/workspace/domain/command_panel.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/control_bar/panel_card_view.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/control_bar/panel_tab.dart';

import '../helpers/app_fonts.dart';
import '../helpers/panel_edit_harness.dart';
import '../helpers/test_config_dir.dart';

/// Six cards of three commands: more than the short window below shows.
final _tallPanel = CommandPanel(
  page: 'p-1',
  pages: [
    PanelPage(
      id: 'p-1',
      name: 'Show',
      cards: [
        for (var c = 1; c <= 6; c++)
          PanelCard(
            id: 'c-$c',
            title: 'Card $c',
            icon: 'tune',
            items: [
              for (var i = 1; i <= 3; i++)
                PanelItem(
                  id: 'i-$c-$i',
                  entry: 'picture-mode',
                  osc: 'picture-mode-$c-$i',
                ),
            ],
          ),
      ],
    ),
  ],
);

void main() {
  final configDir = useTempConfigDir();
  setUpAll(loadAppFonts);
  late PanelEditHarness h;
  setUp(() => h = PanelEditHarness(configDir));

  final body = find.descendant(
    of: find.byType(PanelTab),
    matching: find.byType(SingleChildScrollView),
  );

  Finder card(String id) => find.byWidgetPredicate(
    (w) => w is PanelCardView && w.card.id == id,
    skipOffstage: false,
  );

  /// The first card whose bottom is below the top of the scrolling body, and
  /// where its top is.
  (String, double) firstInView(WidgetTester tester) {
    final top = tester.getTopLeft(body).dy;
    for (final w in tester.widgetList<PanelCardView>(
      find.byType(PanelCardView),
    )) {
      final rect = tester.getRect(card(w.card.id));
      if (rect.bottom > top) return (w.card.id, rect.top);
    }
    throw StateError('no card in view');
  }

  group('scroll position', () {
    testWidgets('Edit mode starting and ending keeps the card in view put', (
      tester,
    ) async {
      await h.pump(tester, panel: _tallPanel);
      tester.view.physicalSize = const Size(1280, 560);
      await tester.pumpAndSettle();
      final scroll = tester.widget<SingleChildScrollView>(body).controller!;
      scroll.jumpTo(300);
      await tester.pumpAndSettle();
      expect(scroll.offset, 300, reason: 'the list is long enough to scroll');
      final (id, y) = firstInView(tester);
      // Not the first card: the ones above it are the ones that grow.
      expect(id, isNot('c-1'));

      await h.edit(tester);
      expect(
        tester.getTopLeft(card(id)).dy,
        closeTo(y, 1),
        reason: 'the cards above grew, the list did not jump',
      );
      expect(scroll.offset, greaterThan(300));

      await h.endEdit(tester);
      expect(tester.getTopLeft(card(id)).dy, closeTo(y, 1), reason: 'and back');
      expect(scroll.offset, closeTo(300, 1));
    });

    testWidgets('a list at the top stays at the top', (tester) async {
      await h.pump(tester, panel: _tallPanel);
      tester.view.physicalSize = const Size(1280, 560);
      await tester.pumpAndSettle();
      final scroll = tester.widget<SingleChildScrollView>(body).controller!;
      final (_, y) = firstInView(tester);
      await h.edit(tester);
      expect(scroll.offset, 0);
      expect(tester.getTopLeft(card('c-1')).dy, closeTo(y, 1));
      await h.endEdit(tester);
      expect(scroll.offset, 0);
    });

    testWidgets('from the end of the list Edit mode starts in place, and '
        'ending it goes back to the end', (tester) async {
      await h.pump(tester, panel: _tallPanel);
      tester.view.physicalSize = const Size(1280, 560);
      await tester.pumpAndSettle();
      final scroll = tester.widget<SingleChildScrollView>(body).controller!;
      final end = scroll.position.maxScrollExtent;
      scroll.jumpTo(end);
      await tester.pumpAndSettle();
      final (id, y) = firstInView(tester);

      await h.edit(tester);
      expect(tester.getTopLeft(card(id)).dy, closeTo(y, 1));
      await h.endEdit(tester);
      expect(scroll.offset, closeTo(end, 1));
      expect(tester.getTopLeft(card(id)).dy, closeTo(y, 1));

      // From the end of the longer list: the shorter one ends there too, at
      // once and not with a slide.
      await h.edit(tester);
      scroll.jumpTo(scroll.position.maxScrollExtent);
      await tester.pumpAndSettle();
      await tester.tap(panelEditDone, kind: PointerDeviceKind.mouse);
      await tester.pump();
      await tester.pump();
      expect(scroll.offset, scroll.position.maxScrollExtent);
      expect(scroll.position.maxScrollExtent, closeTo(end, 0.5));
      await tester.pumpAndSettle();
      expect(scroll.offset, closeTo(end, 0.5));
    });

    testWidgets('Escape ends Edit mode without a jump either', (tester) async {
      await h.pump(tester, panel: _tallPanel);
      tester.view.physicalSize = const Size(1280, 560);
      await tester.pumpAndSettle();
      final scroll = tester.widget<SingleChildScrollView>(body).controller!;
      await h.edit(tester);
      scroll.jumpTo(400);
      await tester.pumpAndSettle();
      final (id, y) = firstInView(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(card(id)).dy, closeTo(y, 1));
    });
  });
}
