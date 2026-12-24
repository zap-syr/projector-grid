import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/services/panasonic_protocol_service.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/command_library/library_catalog.dart';
import 'package:projector_grid/features/workspace/domain/command_library/library_entry.dart';
import 'package:projector_grid/features/workspace/domain/command_panel.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/selection_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/control_bar/control_bar_parts.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/control_bar/panel_item_view.dart';

import '../helpers/app_fonts.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/panel_edit_harness.dart';
import '../helpers/provider_harness.dart';
import '../helpers/test_config_dir.dart';

/// The lens throw type as buttons: `Ultra short throw zoom` does not fit half
/// a card.
const _panel = CommandPanel(
  page: 'p-1',
  pages: [
    PanelPage(
      id: 'p-1',
      name: 'Show',
      cards: [
        PanelCard(
          id: 'c-1',
          title: 'Lens',
          icon: 'lens',
          items: [
            PanelItem(
              id: 'i',
              entry: 'lens-throw-type',
              show: PanelShow.buttons,
            ),
          ],
        ),
      ],
    ),
  ],
);

const _options = ['normal', 'ultra-short-throw', 'ultra-short-throw-zoom'];
const _commands = ['VXX:LNSI6=+00000', 'VXX:LNSI6=+00001', 'VXX:LNSI6=+00002'];

/// Items with a name that fits at two a row on the card and not in a narrower
/// place (Edit mode, the Library's narrow preview).
const _narrowItems = CommandPanel(
  page: 'p-1',
  pages: [
    PanelPage(
      id: 'p-1',
      name: 'Show',
      cards: [
        PanelCard(
          id: 'c-1',
          title: 'Card',
          items: [
            PanelItem(
              id: 'projection',
              entry: 'projection-method',
              show: PanelShow.buttons,
            ),
            PanelItem(
              id: 'marker',
              entry: 'screen-marker',
              show: PanelShow.buttons,
            ),
            PanelItem(
              id: 'throw',
              entry: 'lens-throw-type',
              show: PanelShow.buttons,
            ),
          ],
        ),
      ],
    ),
  ],
);

String _first(String entry) =>
    (libraryEntryById(entry)!.kind as ChoiceKind).options.first.id;

/// How many buttons stand in each row of item [id] of [entry], top to bottom.
List<int> _rows(WidgetTester tester, String id, String entry) {
  final kind = libraryEntryById(entry)!.kind as ChoiceKind;
  final rows = <double, int>{};
  for (final option in kind.options) {
    final top = tester
        .getTopLeft(find.byKey(ValueKey('panel-option-$id-${option.id}')))
        .dy;
    rows[top] = (rows[top] ?? 0) + 1;
  }
  return [for (final top in rows.keys.toList()..sort()) rows[top]!];
}

void main() {
  final configDir = useTempConfigDir();
  setUpAll(loadAppFonts);

  late PanelEditHarness h;
  setUp(() => h = PanelEditHarness(configDir));

  Finder byKey(String key) => find.byKey(ValueKey(key));
  Finder option(String id) => byKey('panel-option-i-$id');

  /// The Panel tab with one selected projector that takes every option.
  Future<void> open(WidgetTester tester) async {
    await h.pump(tester, panel: _panel);
    h.fake.pollResults['10.0.0.1'] = (
      ProbeResult.online,
      telemetry(modelName: 'PT-RZ970'),
    );
    h.container.read(workspaceProvider.notifier).setNodes([
      node('1').copyWith(name: 'PT-RZ970'),
    ]);
    h.container.read(selectionProvider.notifier).set({'1'});
    await tester.pumpAndSettle();
  }

  Future<void> findCard(WidgetTester tester) async {
    await h.tap(tester, byKey('panel-menu'));
    await h.tap(tester, byKey('panel-menu-search'));
    await tester.enterText(byKey('panel-find-field'), 'throw');
    await tester.pumpAndSettle();
    expect(byKey('panel-result-c-1'), findsOneWidget);
  }

  /// One button to a row, 8 px apart, each as wide as the others.
  void expectStacked(WidgetTester tester) {
    final rects = [for (final id in _options) tester.getRect(option(id))];
    expect(rects.map((r) => r.left).toSet(), hasLength(1));
    expect(rects.map((r) => r.width).toSet(), hasLength(1));
    expect(rects[1].top - rects[0].bottom, 8);
    expect(rects[2].top - rects[1].bottom, 8);
    for (final id in _options) {
      final text = find.descendant(
        of: option(id),
        matching: find.byType(RichText),
      );
      for (final element in text.evaluate()) {
        final paragraph = element.renderObject! as RenderParagraph;
        expect(paragraph.didExceedMaxLines, isFalse, reason: id);
      }
    }
  }

  bool focused(String id) {
    final context = FocusManager.instance.primaryFocus?.context;
    var inside = false;
    context?.visitAncestorElements((e) {
      inside = e.widget.key == ValueKey('panel-option-i-$id');
      return !inside;
    });
    return inside;
  }

  /// Walks the three buttons with Tab, top to bottom, holding Enter on each.
  Future<void> tabAndHold(WidgetTester tester) async {
    for (var i = 0; i < 40 && !focused(_options.first); i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
    }
    for (var i = 0; i < _options.length; i++) {
      expect(focused(_options[i]), isTrue, reason: _options[i]);
      h.fake.sentCommands.clear();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      for (var r = 0; r < 3; r++) {
        await tester.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
      }
      await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(h.sent(), [_commands[i]], reason: _options[i]);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
    }
  }

  testWidgets('a name that does not fit at two a row puts every button on its '
      'own, on the panel', (tester) async {
    await open(tester);
    expectStacked(tester);
    // The label line and three rows of 36 px with 8 px between them.
    expect(tester.getSize(byKey('panel-item-i')).height, 148);
    await tabAndHold(tester);
  });

  testWidgets('Edit mode restacks no item', (tester) async {
    await h.pump(tester, panel: _narrowItems);
    final marker = byKey('panel-option-marker-${_first('screen-marker')}');
    void expectRows() {
      expect(_rows(tester, 'projection', 'projection-method'), [2, 2, 2]);
      expect(_rows(tester, 'marker', 'screen-marker'), [2, 1]);
      expect(_rows(tester, 'throw', 'lens-throw-type'), [1, 1, 1]);
    }

    expectRows();
    final width = tester.getSize(marker).width;

    await h.edit(tester);
    expect(
      tester.getSize(marker).width,
      lessThan(width),
      reason: 'the item is narrower in Edit mode',
    );
    expectRows();

    await h.endEdit(tester);
    expect(tester.getSize(marker).width, width);
    expectRows();
  });

  testWidgets('a place narrower than the card draws the card\'s rows', (
    tester,
  ) async {
    for (final (entry, expected) in [
      ('digital-cinema-reality', [2, 1]),
      ('3d-input-format', [2, 2, 2, 1]),
      ('lens-throw-type', [1, 1, 1]),
    ]) {
      // The bar's card, the narrow Library preview and an item in Edit mode.
      for (final width in [ControlBarMetrics.cardContentWidth, 242.0, 229.0]) {
        await tester.pumpWidget(
          ProviderScope(
            key: UniqueKey(),
            overrides: [protocolServiceProvider.overrideWithValue(h.fake)],
            child: MaterialApp(
              theme: AppTheme.darkTheme,
              home: Scaffold(
                body: Align(
                  alignment: Alignment.topLeft,
                  child: SizedBox(
                    width: width,
                    child: PanelItemView(
                      item: PanelItem(
                        id: 'x',
                        entry: entry,
                        show: PanelShow.buttons,
                      ),
                      preview: true,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(_rows(tester, 'x', entry), expected, reason: '$entry, $width');
      }
    }
  });

  testWidgets('and on a card the find bar found', (tester) async {
    await open(tester);
    await findCard(tester);
    expectStacked(tester);
    await tabAndHold(tester);
    await tester.tap(option('normal'), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(h.sent().last, _commands.first);
  });
}
