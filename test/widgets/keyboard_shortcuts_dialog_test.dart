import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/keyboard_shortcuts.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/key_caps.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/keyboard_shortcuts_dialog.dart';

void main() {
  Future<void> pumpDialog(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: const Scaffold(body: KeyboardShortcutsDialog()),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('lays out in the minimum window and a large one', (tester) async {
    for (final size in const [Size(800, 600), Size(1600, 1000)]) {
      await pumpDialog(tester, size);
      expect(find.text('40 shortcuts'), findsOneWidget);
      expect(find.text('Project'), findsOneWidget);
      expect(find.text('Selection'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('a key combination sits on one line, caps as wide as their key', (
    tester,
  ) async {
    await pumpDialog(tester, const Size(1600, 1000));
    // Ctrl N, "New project". (The test font is far wider than IBM Plex
    // Mono, so a three-key combination may wrap here but not in the app.)
    final row = find.ancestor(
      of: find.text('New project'),
      matching: find.byType(Row),
    );
    Rect cap(String key) => tester.getRect(
      find.descendant(of: row.first, matching: find.text(key)),
    );
    final ctrl = cap('Ctrl');
    final n = cap('N');
    expect(n.center.dy, ctrl.center.dy);
    expect(ctrl.right, lessThan(n.left));
    final sCap = tester.getSize(
      find
          .ancestor(
            of: find.descendant(of: row.first, matching: find.text('N')),
            matching: find.byType(KeyCap),
          )
          .first,
    );
    expect(sCap.width, lessThan(40), reason: 'a one-letter cap stays small');
  });

  testWidgets('the two columns end close together', (tester) async {
    await pumpDialog(tester, const Size(1600, 1000));
    final rects = [
      for (final id in ShortcutSectionId.values)
        tester.getRect(find.byKey(ValueKey(id))),
    ];
    final split = rects.first.left;
    final left = rects.where((r) => r.left == split).toList();
    final right = rects.where((r) => r.left != split).toList();
    expect(left, isNotEmpty);
    expect(right, isNotEmpty);
    double bottom(List<Rect> col) =>
        col.map((r) => r.bottom).reduce((a, b) => a > b ? a : b);
    final taller = bottom(left) > bottom(right) ? left : right;
    final lastOfTaller = taller.reduce((a, b) => a.bottom > b.bottom ? a : b);
    // Each card went to the shorter column, so the gap between the bottoms
    // is never more than the last card that tipped it, with the 10 px gap
    // above that card.
    expect(
      (bottom(left) - bottom(right)).abs(),
      lessThanOrEqualTo(lastOfTaller.height + 10),
    );
  });

  testWidgets('the count sits 4 px left of the clear slot, which keeps its '
      'place', (tester) async {
    await pumpDialog(tester, const Size(1600, 1000));
    final field = tester.getRect(find.byType(TextField));
    final count = tester.getRect(find.text('40 shortcuts'));
    final slot = tester.getRect(
      find
          .descendant(
            of: find.ancestor(
              of: find.text('40 shortcuts'),
              matching: find.byType(Row),
            ),
            matching: find.byWidgetPredicate(
              (w) => w is SizedBox && w.width == 32 && w.height == 32,
            ),
          )
          .first,
    );
    expect(slot.size, const Size(32, 32));
    expect(slot.left - count.right, 4);
    // Only the suffix's 4 px right padding separates the slot from the
    // field's border, which centres the clear button 20 px from the pill's
    // end.
    expect(field.right - slot.right, 4);
    // Typing fills the slot and moves nothing.
    await tester.enterText(find.byType(TextField), 'sel');
    await tester.pump();
    expect(tester.getRect(find.byType(TextField)), field);
    expect(tester.getRect(find.byTooltip('Clear search')).center, slot.center);
  });

  testWidgets('search filters by description and key, hiding empty sections', (
    tester,
  ) async {
    await pumpDialog(tester, const Size(800, 600));

    await tester.enterText(find.byType(TextField), 'sel');
    await tester.pump();
    expect(find.text('Selection'), findsOneWidget);
    expect(find.text('Canvas navigation'), findsOneWidget);
    expect(find.text('Project'), findsNothing);
    expect(find.text('Alignment'), findsNothing);
    expect(find.text('6 of 7'), findsOneWidget);
    expect(find.text('2 of 5'), findsOneWidget);
    // Edge Blending: the two "selected handle" rows and "Clear the
    // selection".
    expect(find.text('3 of 4'), findsOneWidget);
    expect(find.text('11 of 40'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'ctrl g');
    await tester.pump();
    expect(find.text('1 of 40'), findsOneWidget);
    expect(find.text('Selection'), findsOneWidget);
    expect(find.text('Canvas navigation'), findsNothing);

    await tester.tap(find.byTooltip('Clear search'));
    await tester.pump();
    expect(find.text('40 shortcuts'), findsOneWidget);
    expect(find.text('Project'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
