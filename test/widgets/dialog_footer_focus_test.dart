import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/dialog_parts.dart';

import '../helpers/app_fonts.dart';
import '../helpers/focus_ring_probe.dart';
import '../helpers/test_config_dir.dart';

Finder _cancel() => find.widgetWithText(TextButton, 'Cancel');
Finder _action() => find.byKey(const ValueKey('dialog-footer-action'));

Widget _app(Widget footer, {ThemeData? theme}) => MaterialApp(
  theme: theme ?? AppTheme.darkTheme,
  home: Scaffold(
    body: Align(
      alignment: Alignment.bottomCenter,
      child: SizedBox(width: 480, child: footer),
    ),
  ),
);

Future<void> _tab(WidgetTester tester) async {
  await tester.sendKeyEvent(LogicalKeyboardKey.tab);
  await tester.pump();
}

void main() {
  useTempConfigDir();

  setUpAll(loadAppFonts);

  final footers = <String, Widget Function()>{
    'text primary': () => DialogFooter(actionLabel: 'Save', onAction: () {}),
    'icon primary': () => DialogFooter(
      actionLabel: 'Add',
      actionIcon: Icons.add,
      onAction: () {},
    ),
    'widest label': () => DialogFooter(
      actionLabel: 'Add',
      widestActionLabel: 'Add projectors',
      onAction: () {},
    ),
  };

  for (final theme in [AppTheme.darkTheme, AppTheme.lightTheme]) {
    for (final entry in footers.entries) {
      group('footer with a ${entry.key}, ${theme.brightness.name}', () {
        testWidgets('Tab goes through Cancel and the primary, one ring each', (
          tester,
        ) async {
          await tester.pumpWidget(_app(entry.value(), theme: theme));
          expect(shownFocusRing(tester, _cancel()), isNull);
          expect(shownFocusRing(tester, _action()), isNull);

          await _tab(tester);
          expect(hasFocusInside(tester, _cancel()), isTrue);
          expect(shownFocusRing(tester, _cancel()), isNotNull);
          expect(shownFocusRing(tester, _action()), isNull);

          await _tab(tester);
          expect(hasFocusInside(tester, _action()), isTrue);
          expect(shownFocusRing(tester, _cancel()), isNull);
          expect(shownFocusRing(tester, _action()), isNotNull);
        });

        testWidgets('a mouse click on a button leaves no ring', (tester) async {
          await tester.pumpWidget(_app(entry.value(), theme: theme));
          await _tab(tester);
          expect(shownFocusRing(tester, _cancel()), isNotNull);
          await tester.tap(_action(), kind: PointerDeviceKind.mouse);
          await tester.pump();
          expect(shownFocusRing(tester, _cancel()), isNull);
          expect(shownFocusRing(tester, _action()), isNull);
        });

        testWidgets('the focus tint is off on both buttons', (tester) async {
          await tester.pumpWidget(_app(entry.value(), theme: theme));
          for (final button in [_cancel(), _action()]) {
            final ink = tester.widget<InkWell>(
              find.descendant(of: button, matching: find.byType(InkWell)),
            );
            expect(
              ink.overlayColor!.resolve({WidgetState.focused}),
              Colors.transparent,
            );
          }
        });
      });
    }
  }

  testWidgets('the footer keeps its height and the buttons keep their rects', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(DialogFooter(actionLabel: 'Save', onAction: () {})),
    );
    final footer = tester.getRect(find.byType(DialogFooter));
    final cancel = tester.getRect(_cancel());
    final action = tester.getRect(_action());
    expect(footer.height, DialogFooter.heightWithButton);
    // The 40 px buttons sit under the 1 px border and the 10 px padding, 20 px
    // from the end.
    expect(cancel.height, 40);
    expect(action.height, 40);
    expect(footer.right - action.right, 20);
    expect(action.left - cancel.right, 8);
    expect(cancel.top - footer.top, 11);

    await _tab(tester);
    expect(shownFocusRing(tester, _cancel()), isNotNull);
    expect(tester.getRect(find.byType(DialogFooter)), footer);
    expect(tester.getRect(_cancel()), cancel);
    expect(tester.getRect(_action()), action);
  });

  testWidgets('a disabled primary takes no focus and shows no ring', (
    tester,
  ) async {
    await tester.pumpWidget(_app(const DialogFooter(actionLabel: 'Save')));
    await _tab(tester);
    expect(shownFocusRing(tester, _cancel()), isNotNull);
    await _tab(tester);
    // Only Cancel can take the focus: Tab comes back to it.
    expect(shownFocusRing(tester, _cancel()), isNotNull);
    expect(shownFocusRing(tester, _action()), isNull);
  });
}
