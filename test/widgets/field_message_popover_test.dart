import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/network_setup/field_message_popover.dart';

import '../helpers/app_fonts.dart';

void main() {
  setUpAll(loadAppFonts);

  group('UI-R-106 where a popover goes', () {
    const viewport = Rect.fromLTWH(0, 100, 560, 400);
    const popover = Size(231, 40);

    /// A field 64 high in the left column.
    Rect field(double top) => Rect.fromLTWH(24, top, 231, 64);

    test('above the label, 6 px clear of the field, when it fits', () {
      expect(
        choosePopoverSide(
          field: field(300),
          popover: popover,
          viewport: viewport,
          alignEnd: false,
        ),
        PopoverSide.above,
      );
    });

    test('below when above would leave the body', () {
      expect(
        choosePopoverSide(
          field: field(110),
          popover: popover,
          viewport: viewport,
          alignEnd: false,
        ),
        PopoverSide.below,
      );
    });

    test('below when above would cover the focused field', () {
      final focused = field(220);
      expect(
        choosePopoverSide(
          field: field(296),
          popover: popover,
          viewport: viewport,
          alignEnd: false,
          focused: focused,
        ),
        PopoverSide.below,
      );
      // The focus is a row further up: above is clear.
      expect(
        choosePopoverSide(
          field: field(296),
          popover: popover,
          viewport: viewport,
          alignEnd: false,
          focused: field(100),
        ),
        PopoverSide.above,
      );
    });

    test('a hover popover with no room on either side does not open', () {
      final tight = Rect.fromLTWH(0, 100, 560, 100);
      expect(
        choosePopoverSide(
          field: field(120),
          popover: const Size(231, 60),
          viewport: tight,
          alignEnd: false,
        ),
        isNull,
      );
    });

    test('the focused field\'s own popover takes the side with more room', () {
      final tight = Rect.fromLTWH(0, 100, 560, 150);
      expect(
        choosePopoverSide(
          field: field(110),
          popover: const Size(231, 90),
          viewport: tight,
          alignEnd: false,
          ownFocus: true,
        ),
        PopoverSide.below,
      );
    });

    test('a field in the right column lines up on its right edge', () {
      // 320 wide, right edge on 519: the left edge is 199, inside the body.
      final right = Rect.fromLTWH(288, 300, 231, 64);
      expect(
        choosePopoverSide(
          field: right,
          popover: const Size(320, 40),
          viewport: viewport,
          alignEnd: true,
        ),
        PopoverSide.above,
      );
      // Left-aligned it would run past the body's right edge (288 + 320 is
      // over 560), on either side.
      expect(
        choosePopoverSide(
          field: right,
          popover: const Size(320, 40),
          viewport: viewport,
          alignEnd: false,
        ),
        isNull,
      );
    });

    test('a field out of the body has no popover', () {
      expect(
        choosePopoverSide(
          field: field(600),
          popover: popover,
          viewport: viewport,
          alignEnd: false,
          ownFocus: true,
        ),
        isNull,
      );
    });
  });

  group('UI-R-106 how big a popover is', () {
    Future<Size> sizeOf(
      WidgetTester tester,
      List<FieldMessage> messages,
    ) async {
      late Size size;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          // A Material, as in a dialog: it gives the text its theme font.
          home: Scaffold(
            body: Builder(
              builder: (context) {
                size = popoverSize(context, messages);
                return const SizedBox();
              },
            ),
          ),
        ),
      );
      return size;
    }

    testWidgets('a short message takes the field\'s width, a line high', (
      tester,
    ) async {
      final size = await sizeOf(tester, const [
        FieldMessage('Enter a valid subnet mask', FieldMessageTone.error),
      ]);
      expect(size.width, 231);
      // Border, padding and one 18 px line.
      expect(size.height, 2 + 16 + 18);
    });

    testWidgets('a long one wraps at 320 and every row is whole', (
      tester,
    ) async {
      final size = await sizeOf(tester, const [
        FieldMessage(
          'Also used by PT-FAKE2 (10.0.0.50)',
          FieldMessageTone.warning,
        ),
        FieldMessage(
          'This projector will be on another subnet than this PC',
          FieldMessageTone.warning,
        ),
      ]);
      expect(size.width, 320);
      // One line, a 4 px gap, two lines.
      expect(size.height, 2 + 16 + 18 + 4 + 36);
    });
  });

  test('Esc has nothing to close while no popover is open', () {
    final controller = FieldMessageController();
    expect(controller.dismissOpen(), isFalse);
    controller.dispose();
  });
}
