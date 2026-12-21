import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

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

  List<String> cardIds() => [for (final c in h.panel.currentPage.cards) c.id];
  List<String> savedCardIds() => [
    for (final c in h.saved()['pages'][0]['cards']) c['id'] as String,
  ];
  List<String> itemIds(String card) => [
    for (final c in h.panel.pages.expand((p) => p.cards))
      if (c.id == card)
        for (final i in c.items) i.id,
  ];
  List<String> savedItemIds(int page, int card) => [
    for (final i in h.saved()['pages'][page]['cards'][card]['items'])
      i['id'] as String,
  ];

  group('cards', () {
    testWidgets('a handle drags a card up and the order is saved', (
      tester,
    ) async {
      await editing(tester);
      await h.drag(
        tester,
        key('panel-card-handle-c-2'),
        key('panel-card-c-1'),
        lowerHalf: false,
      );
      expect(cardIds(), ['c-2', 'c-1', 'c-5']);
      expect(savedCardIds(), ['c-2', 'c-1', 'c-5']);
    });

    testWidgets('a handle drags a card to the end', (tester) async {
      await editing(tester);
      await h.drag(tester, key('panel-card-handle-c-1'), key('panel-card-c-5'));
      expect(cardIds(), ['c-2', 'c-5', 'c-1']);
      expect(savedCardIds(), ['c-2', 'c-5', 'c-1']);
    });

    testWidgets('a card dropped where it stands changes nothing', (
      tester,
    ) async {
      await editing(tester);
      await h.drag(tester, key('panel-card-handle-c-2'), key('panel-card-c-2'));
      expect(cardIds(), ['c-1', 'c-2', 'c-5']);
    });

    testWidgets('the card keeps its folded state and sends nothing', (
      tester,
    ) async {
      await editing(tester);
      await h.tap(tester, key('panel-chevron-c-2'));
      await h.drag(
        tester,
        key('panel-card-handle-c-2'),
        key('panel-card-c-1'),
        lowerHalf: false,
      );
      expect(h.panel.currentPage.cards.first.collapsed, isTrue);
      expect(h.sent(), isEmpty);
    });
  });

  group('items', () {
    testWidgets('a handle reorders the items of a card and saves', (
      tester,
    ) async {
      await editing(tester);
      await h.drag(
        tester,
        key('panel-item-handle-i-3'),
        key('panel-item-i-1'),
        lowerHalf: false,
      );
      expect(itemIds('c-1'), ['i-3', 'i-1', 'i-2']);
      expect(savedItemIds(0, 0), ['i-3', 'i-1', 'i-2']);
    });

    testWidgets('an item drags to another card of the page', (tester) async {
      await editing(tester);
      await h.drag(
        tester,
        key('panel-item-handle-i-1'),
        key('panel-item-i-4'),
        lowerHalf: false,
      );
      expect(itemIds('c-1'), ['i-2', 'i-3']);
      expect(itemIds('c-2'), ['i-1', 'i-4', 'i-5']);
      expect(savedItemIds(0, 0), ['i-2', 'i-3']);
      expect(savedItemIds(0, 1), ['i-1', 'i-4', 'i-5']);
    });

    testWidgets('an item drags to the end of another card', (tester) async {
      await editing(tester);
      await h.drag(tester, key('panel-item-handle-i-1'), key('panel-item-i-5'));
      expect(itemIds('c-2'), ['i-4', 'i-5', 'i-1']);
    });

    testWidgets('an item drags into an empty card', (tester) async {
      await editing(tester);
      await h.drag(
        tester,
        key('panel-item-handle-i-4'),
        key('panel-card-drop-c-5'),
      );
      expect(itemIds('c-5'), ['i-4']);
      expect(itemIds('c-2'), ['i-5']);
    });

    testWidgets('a drop sends nothing and keeps Edit mode', (tester) async {
      await editing(tester);
      await h.drag(tester, key('panel-item-handle-i-1'), key('panel-item-i-5'));
      expect(h.sent(), isEmpty);
      expect(key('panel-item-handle-i-1'), findsOneWidget);
    });
  });

  group('while a card or an item is carried', () {
    // The card's key sits on the card, inside its Opacity; the item's key sits
    // on the item, which holds its Opacity.
    double opacityOf(WidgetTester tester, Finder of, {bool inside = false}) {
      final opacity = inside
          ? find.descendant(of: of, matching: find.byType(Opacity)).first
          : find.ancestor(of: of, matching: find.byType(Opacity)).first;
      return tester.widget<Opacity>(opacity).opacity;
    }

    Future<TestGesture> pick(WidgetTester tester, Finder handle) async {
      final gesture = await tester.startGesture(
        tester.getCenter(handle),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump(const Duration(milliseconds: 50));
      await gesture.moveBy(const Offset(0, 40));
      await tester.pump(const Duration(milliseconds: 50));
      return gesture;
    }

    testWidgets('the card stays in place at 40 percent and comes back', (
      tester,
    ) async {
      await editing(tester);
      final before = tester.getRect(key('panel-card-c-2'));
      final gesture = await pick(tester, key('panel-card-handle-c-2'));
      expect(opacityOf(tester, key('panel-card-c-2')), 0.4);
      expect(tester.getRect(key('panel-card-c-2')), before);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(opacityOf(tester, key('panel-card-c-2')), 1);
    });

    testWidgets('the item stays in place at 40 percent and comes back', (
      tester,
    ) async {
      await editing(tester);
      final before = tester.getRect(key('panel-item-i-1'));
      final gesture = await pick(tester, key('panel-item-handle-i-1'));
      expect(opacityOf(tester, key('panel-item-i-1'), inside: true), 0.4);
      expect(tester.getRect(key('panel-item-i-1')), before);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(opacityOf(tester, key('panel-item-i-1'), inside: true), 1);
    });

    testWidgets('the carried label is a pill in the menu surface', (
      tester,
    ) async {
      await editing(tester);
      final gesture = await pick(tester, key('panel-card-handle-c-2'));
      final pill = find
          .ancestor(of: find.text('Utility'), matching: find.byType(Material))
          .evaluate()
          .map((e) => e.widget as Material)
          .firstWhere((m) => m.elevation == 4);
      expect(pill.shape, isA<StadiumBorder>());
      final cs = Theme.of(tester.element(key('panel-card-c-2'))).colorScheme;
      expect(pill.color, cs.surfaceContainerHigh);
      await gesture.up();
      await tester.pumpAndSettle();
    });
  });
}
