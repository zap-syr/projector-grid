import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/panel_icons.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/dialog_parts.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/panel/new_card_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/panel/panel_icon_grid.dart';

import '../helpers/app_fonts.dart';

void main() {
  setUpAll(loadAppFonts);

  /// A button that opens the form; [result] gets what the form returns.
  Future<void> pumpOpener(
    WidgetTester tester, {
    required List<Object?> result,
    String pageName = 'Show',
    String initialTitle = '',
    String initialIcon = 'tune',
    String? suggestedFor,
    Size size = const Size(1280, 900),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async => result.add(
                await showNewCardDialog(
                  context,
                  pageName: pageName,
                  initialTitle: initialTitle,
                  initialIcon: initialIcon,
                  suggestedFor: suggestedFor,
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
  }

  Finder createButton() => find.byKey(const ValueKey('dialog-footer-action'));

  bool createEnabled(WidgetTester tester) =>
      tester.widget<ButtonStyleButton>(createButton()).onPressed != null;

  group('the New Card form', () {
    testWidgets('names the category its icon is suggested for, when given', (
      tester,
    ) async {
      await pumpOpener(tester, result: [], suggestedFor: 'Picture');
      expect(find.text('Suggested for Picture commands'), findsOneWidget);
    });

    testWidgets('shows the title, the name field with the focus, the grid and '
        'the footer', (tester) async {
      await pumpOpener(tester, result: []);
      expect(find.text('New Card'), findsOneWidget);
      expect(find.text('Name'), findsOneWidget);
      expect(find.text('Icon'), findsOneWidget);
      // Made in Edit mode, nothing is suggested: no line.
      expect(find.textContaining('Suggested for'), findsNothing);
      expect(find.text('Goes to the end of Show'), findsOneWidget);
      expect(find.text('Cancel'), findsOneWidget);
      expect(find.text('Create card'), findsOneWidget);
      final field = tester.widget<TextField>(
        find.byKey(const ValueKey('new-card-name')),
      );
      expect(field.autofocus, isTrue);
      expect(find.byType(PanelIconGrid), findsOneWidget);
    });

    testWidgets('Create card is off while the name is empty or blank', (
      tester,
    ) async {
      await pumpOpener(tester, result: []);
      expect(createEnabled(tester), isFalse);
      await tester.enterText(find.byKey(const ValueKey('new-card-name')), '  ');
      await tester.pump();
      expect(createEnabled(tester), isFalse);
      await tester.enterText(find.byKey(const ValueKey('new-card-name')), 'A');
      await tester.pump();
      expect(createEnabled(tester), isTrue);
    });

    testWidgets('Create card returns the trimmed name and the picked icon', (
      tester,
    ) async {
      final result = <Object?>[];
      await pumpOpener(tester, result: result);
      await tester.enterText(
        find.byKey(const ValueKey('new-card-name')),
        '  Rehearsal checks ',
      );
      await tester.tap(
        find.byKey(const ValueKey('panel-icon-star')),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      await tester.tap(createButton(), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      final r = result.single as NewCardResult;
      expect(r.title, 'Rehearsal checks');
      expect(r.icon, 'star');
      expect(find.text('New Card'), findsNothing);
    });

    testWidgets('Enter in the name field creates the card', (tester) async {
      final result = <Object?>[];
      await pumpOpener(tester, result: result, initialIcon: 'lens');
      await tester.enterText(find.byKey(const ValueKey('new-card-name')), 'X');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      final r = result.single as NewCardResult;
      expect(r.title, 'X');
      expect(r.icon, 'lens');
    });

    testWidgets('Enter with an empty name does nothing', (tester) async {
      final result = <Object?>[];
      await pumpOpener(tester, result: result);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(result, isEmpty);
      expect(find.text('New Card'), findsOneWidget);
    });

    testWidgets('Cancel and the cross return null', (tester) async {
      final result = <Object?>[];
      await pumpOpener(tester, result: result);
      await tester.tap(find.text('Cancel'), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(result, [null]);
      await tester.tap(find.text('open'), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Close'), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(result, [null, null]);
    });

    testWidgets('opens with the icon and the name it is given', (tester) async {
      await pumpOpener(
        tester,
        result: [],
        initialTitle: 'Lens',
        initialIcon: 'lens',
      );
      expect(
        tester
            .widget<TextField>(find.byKey(const ValueKey('new-card-name')))
            .controller!
            .text,
        'Lens',
      );
      expect(createEnabled(tester), isTrue);
    });

    testWidgets('a long page name is cut in the footer, not the buttons', (
      tester,
    ) async {
      await pumpOpener(
        tester,
        result: [],
        pageName: 'A very long page name ' * 6,
      );
      expect(tester.takeException(), isNull);
      expect(createButton(), findsOneWidget);
    });

    testWidgets('fits the 800 x 600 window and scrolls', (tester) async {
      await pumpOpener(tester, result: [], size: const Size(800, 600));
      expect(tester.takeException(), isNull);
      expect(find.text('Create card'), findsOneWidget);
      expect(find.byType(DialogScrollBody), findsOneWidget);
    });
  });

  group('the icon grid', () {
    Future<List<String>> pumpGrid(
      WidgetTester tester, {
      String selected = 'lens',
    }) async {
      final picked = <String>[];
      tester.view.physicalSize = const Size(600, 700);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: Scaffold(
            body: Center(
              child: PanelIconGrid(selected: selected, onPick: picked.add),
            ),
          ),
        ),
      );
      return picked;
    }

    testWidgets('has 48 round 40 px cells, six to a row', (tester) async {
      await pumpGrid(tester);
      expect(kPanelIcons, hasLength(48));
      final cells = [
        for (final i in kPanelIcons)
          tester.getRect(find.byKey(ValueKey('panel-icon-${i.key}'))),
      ];
      for (final r in cells) {
        expect(r.size, const Size(40, 40));
      }
      expect(cells.map((r) => r.top).toSet(), hasLength(8));
      expect(cells.take(6).map((r) => r.top).toSet(), hasLength(1));
      expect(cells[1].left - cells[0].right, 4);
      expect(cells[6].top - cells[0].bottom, 4);
      expect(tester.getSize(find.byType(PanelIconGrid)).width, 260);
    });

    testWidgets('the current icon sits in the primary container', (
      tester,
    ) async {
      await pumpGrid(tester, selected: 'lens');
      final cs = Theme.of(tester.element(find.byType(PanelIconGrid)));
      Color? fill(String key) {
        final b = tester.widget<IconButton>(
          find.byKey(ValueKey('panel-icon-$key')),
        );
        return b.style!.backgroundColor?.resolve({});
      }

      expect(fill('lens'), cs.colorScheme.primaryContainer);
      expect(fill('star'), isNull);
    });

    testWidgets('a click picks the icon', (tester) async {
      final picked = await pumpGrid(tester);
      await tester.tap(
        find.byKey(const ValueKey('panel-icon-code')),
        kind: PointerDeviceKind.mouse,
      );
      expect(picked, ['code']);
    });

    testWidgets('the arrows move the focus and Enter and Space pick', (
      tester,
    ) async {
      final picked = await pumpGrid(tester);
      // Tab lands on the first cell.
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(picked, ['palette']);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump();
      // One row down from `palette` is the eighth icon.
      expect(picked, ['palette', kPanelIcons[7].key]);
      // The first cell has no neighbour to its left: nothing moves.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      // Up goes back to `palette`, left to `image`, and a second left stays.
      expect(picked.last, 'image');
    });

    testWidgets('every cell names its icon in a tooltip', (tester) async {
      await pumpGrid(tester);
      final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await gesture.addPointer(location: Offset.zero);
      await gesture.moveTo(
        tester.getCenter(find.byKey(const ValueKey('panel-icon-focus'))),
      );
      await tester.pump(const Duration(milliseconds: 700));
      expect(find.text('Center focus'), findsOneWidget);
      await gesture.removePointer();
    });
  });
}
