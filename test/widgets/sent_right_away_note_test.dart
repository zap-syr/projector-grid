import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/dialog_parts.dart';

void main() {
  Future<Offset> textLeft(WidgetTester tester, {required bool loading}) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: Scaffold(body: SentRightAwayNote(loading: loading)),
      ),
    );
    return tester.getTopLeft(find.byType(Text));
  }

  testWidgets('the text stays put when loading ends', (tester) async {
    final loading = await textLeft(tester, loading: true);
    final loaded = await textLeft(tester, loading: false);
    expect(loaded, loading);
  });

  // UI-R-144: the multi-select dialog says its own lines through this widget
  // instead of a copy of it.
  group('a line and a tone of its own', () {
    Future<void> pumpNote(WidgetTester tester, Widget note) =>
        tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.darkTheme,
            home: Scaffold(body: note),
          ),
        );

    testWidgets('every tone keeps the text where it is', (tester) async {
      Offset? first;
      for (final tone in FooterTone.values) {
        await pumpNote(
          tester,
          SentRightAwayNote(text: 'Sent to 4', tone: tone),
        );
        expect(find.text('Sent to 4'), findsOneWidget);
        final at = tester.getTopLeft(find.text('Sent to 4'));
        first ??= at;
        expect(at, first, reason: '$tone');
      }
    });

    testWidgets('the tones are told apart by icon and colour', (tester) async {
      final cs = AppTheme.darkTheme.colorScheme;
      await pumpNote(
        tester,
        const SentRightAwayNote(text: 'x', tone: FooterTone.failed),
      );
      expect(tester.widget<Icon>(find.byType(Icon)).icon, Icons.error_outline);
      expect(tester.widget<Icon>(find.byType(Icon)).color, cs.error);
      await pumpNote(
        tester,
        const SentRightAwayNote(text: 'x', tone: FooterTone.done),
      );
      expect(
        tester.widget<Icon>(find.byType(Icon)).icon,
        Icons.check_circle_outline,
      );
      await pumpNote(
        tester,
        const SentRightAwayNote(text: 'x', tone: FooterTone.working),
      );
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.byType(Icon), findsNothing);
      await pumpNote(
        tester,
        const SentRightAwayNote(text: 'x', tone: FooterTone.note),
      );
      expect(tester.widget<Icon>(find.byType(Icon)).icon, Icons.info_outline);
      expect(tester.widget<Icon>(find.byType(Icon)).color, cs.onSurfaceVariant);
    });

    testWidgets('without a text it is the one-projector note', (tester) async {
      await pumpNote(tester, const SentRightAwayNote());
      expect(
        find.text('Changes are sent to the projector right away'),
        findsOneWidget,
      );
      await pumpNote(tester, const SentRightAwayNote(loading: true));
      expect(
        find.text('Reading current values from the projector'),
        findsOneWidget,
      );
    });
  });
}
