import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/segmented_tabs.dart';

void main() {
  Future<void> pumpTabs(WidgetTester tester, ThemeData theme) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: theme,
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SegmentedTabs<int>(
              tabs: const [
                SegmentedTab(value: 0, label: 'One'),
                SegmentedTab(value: 1, label: 'Two'),
                SegmentedTab(value: 2, label: 'Three'),
              ],
              selected: 0,
              onChanged: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  for (final (name, theme) in [
    ('dark', AppTheme.darkTheme),
    ('light', AppTheme.lightTheme),
  ]) {
    testWidgets('$name: an unselected tab hovers in the theme hover colour, '
        'nothing moves', (tester) async {
      await pumpTabs(tester, theme);
      final ink = find.ancestor(
        of: find.text('Two'),
        matching: find.byType(InkWell),
      );
      final rect = tester.getRect(ink);
      final label = tester.getTopLeft(find.text('Two'));
      // Null falls back to the theme's own hover colour, in full.
      expect(tester.widget<InkWell>(ink).hoverColor, isNull);

      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: Offset.zero);
      await mouse.moveTo(tester.getCenter(ink));
      await tester.pumpAndSettle();

      // The hover fill is painted in the full theme colour.
      expect(
        Material.of(tester.element(ink)),
        paints..rrect(color: theme.hoverColor),
      );
      expect(tester.getRect(ink), rect);
      expect(tester.getTopLeft(find.text('Two')), label);
    });
  }
}
