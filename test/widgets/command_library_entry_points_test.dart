import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/features/workspace/domain/command_panel.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/command_library/command_library_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/control_bar/panel_dashed_button.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/panel/panel_icon_grid.dart';

import '../helpers/app_fonts.dart';
import '../helpers/panel_edit_harness.dart';
import '../helpers/test_config_dir.dart';

/// The two places the control bar opens the command library from: the dashed
/// `Add command` of a card in Edit mode, and the empty panel's button.
void main() {
  final configDir = useTempConfigDir();
  setUpAll(loadAppFonts);
  late PanelEditHarness h;
  setUp(() => h = PanelEditHarness(configDir));

  Finder key(String k) => find.byKey(ValueKey(k));

  String target(WidgetTester tester) =>
      tester.widget<Text>(key('library-target-label')).data!;

  Future<void> pickAndAdd(WidgetTester tester, String id, String query) async {
    await tester.enterText(key('library-search'), query);
    await tester.pumpAndSettle();
    await h.tap(tester, key('library-row-$id'));
    await h.tap(tester, key('library-add'));
  }

  const emptyPanel = CommandPanel(
    page: 'p-1',
    pages: [PanelPage(id: 'p-1', name: 'Panel')],
  );

  group('Add command in Edit mode', () {
    testWidgets('opens the library on that card', (tester) async {
      await h.pump(tester);
      await h.edit(tester);
      for (final (card, label) in [
        ('c-1', 'Show / Picture'),
        ('c-2', 'Show / Utility'),
        ('c-5', 'Show / Empty'),
      ]) {
        expect(
          tester
              .widget<PanelDashedButton>(key('panel-add-command-$card'))
              .onPressed,
          isNotNull,
          reason: card,
        );
        await h.tap(tester, key('panel-add-command-$card'));
        expect(find.byType(CommandLibraryDialog), findsOneWidget, reason: card);
        expect(target(tester), label, reason: card);
        await h.tap(tester, key('library-close'));
        expect(find.byType(CommandLibraryDialog), findsNothing);
      }
    });

    testWidgets('an add from it lands in that card and nothing is sent', (
      tester,
    ) async {
      await h.pump(tester);
      await h.edit(tester);
      await h.tap(tester, key('panel-add-command-c-5'));
      await pickAndAdd(tester, 'freeze', 'freeze');
      expect(find.byType(CommandLibraryDialog), findsOneWidget);
      await h.tap(tester, key('library-close'));

      expect(
        [for (final i in h.panel.pages.first.cards[2].items) i.entry],
        ['freeze'],
      );
      expect(
        [for (final i in h.panel.pages.first.cards[0].items) i.entry],
        ['picture-mode', 'quad-pixel-drive', 'lens-memory-load'],
      );
      // Saved, and still in Edit mode: nothing went to the projector.
      expect(
        [
          for (final i in h.saved()['pages'][0]['cards'][2]['items'])
            i['entry'],
        ],
        ['freeze'],
      );
      expect(h.sent(), isEmpty);
      expect(key('panel-add-command-c-5'), findsOneWidget);
    });
  });

  group('the empty panel', () {
    testWidgets('Open command library opens it with no card yet', (
      tester,
    ) async {
      await h.pump(tester, panel: emptyPanel);
      expect(key('panel-empty'), findsOneWidget);
      await h.tap(tester, key('panel-empty-open-library'));
      expect(find.byType(CommandLibraryDialog), findsOneWidget);
      expect(target(tester), 'Panel / New card...');
      await h.tap(tester, key('library-close'));
      expect(find.byType(CommandLibraryDialog), findsNothing);
    });

    testWidgets('an add makes the card from the category and puts it there', (
      tester,
    ) async {
      await h.pump(tester, panel: emptyPanel);
      await h.tap(tester, key('panel-empty-open-library'));
      await pickAndAdd(tester, 'freeze', 'freeze');
      // The New Card form asks first, named after the category.
      expect(find.text('New Card'), findsOneWidget);
      expect(
        find.text('Suggested for Display and OSD commands'),
        findsOneWidget,
      );
      expect(
        tester.getSize(find.byType(PanelIconGrid)),
        Size(tester.getSize(key('new-card-name')).width, 6 * 40 + 5 * 4),
        reason: '8 x 6 over the form',
      );
      await h.tap(tester, find.text('Create card'));

      final cards = h.panel.pages.single.cards;
      expect(cards, hasLength(1));
      expect(cards.single.title, 'Display and OSD');
      expect([for (final i in cards.single.items) i.entry], ['freeze']);
      expect(h.sent(), isEmpty);
    });
  });
}
