import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/command_source.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/name_value_text.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/custom_tooltip.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/event_log/event_log_row.dart';

import '../helpers/app_fonts.dart';

const _name = 'Backup automatic switching';

void main() {
  setUpAll(loadAppFonts);

  Future<void> pump(WidgetTester tester, double width, Widget child) =>
      tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(width: width, child: child),
            ),
          ),
        ),
      );

  bool cut(WidgetTester tester, String text) =>
      tester.renderObject<RenderParagraph>(find.text(text)).didExceedMaxLines;

  group('a name and its value', () {
    const line = NameValueText(
      name: _name,
      tail: ': On',
      style: TextStyle(fontSize: 14),
    );

    testWidgets('are one text while they fit', (tester) async {
      await pump(tester, 400, line);
      expect(find.text('$_name: On'), findsOneWidget);
      expect(
        tester.widget<CustomTooltip>(find.byType(CustomTooltip)).enabled,
        isFalse,
      );
    });

    testWidgets('lose the end of the name and never the value', (tester) async {
      await pump(tester, 120, line);
      expect(cut(tester, _name), isTrue);
      expect(cut(tester, ': On'), isFalse);
      expect(tester.takeException(), isNull);
      // Said whole to a screen reader and in the tooltip.
      expect(find.bySemanticsLabel('$_name: On'), findsOneWidget);
      expect(
        tester.widget<CustomTooltip>(find.byType(CustomTooltip)).message,
        '$_name: On',
      );
    });

    testWidgets('fit a width of almost nothing', (tester) async {
      for (final width in [0.0, 20.0, 45.0]) {
        await pump(tester, width, line);
        expect(tester.takeException(), isNull, reason: '$width');
      }
    });
  });

  group('the event log row of a scheduled task', () {
    const task = EventLogCommandText(
      message: '$_name: On',
      source: CommandSource.schedule('$_name: On, 22:30'),
      query: '',
    );

    testWidgets('keeps the value of the command and of the task', (
      tester,
    ) async {
      await pump(tester, 330, task);
      expect(cut(tester, ': On'), isFalse);
      expect(cut(tester, ': On, 22:30"'), isFalse);
      expect(tester.takeException(), isNull);
    });

    testWidgets('is plain text with room', (tester) async {
      await pump(tester, 900, task);
      expect(find.text('$_name: On'), findsOneWidget);
      expect(
        find.text('from scheduled task "$_name: On, 22:30"'),
        findsOneWidget,
      );
    });

    testWidgets('of another source stays one text', (tester) async {
      await pump(
        tester,
        200,
        const EventLogCommandText(
          message: '$_name: On',
          source: CommandSource.controlBar,
          query: '',
        ),
      );
      expect(find.byType(NameValueText), findsNothing);
    });
  });
}
