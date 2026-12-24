import 'dart:convert';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/command_library/library_catalog.dart';
import 'package:projector_grid/features/workspace/domain/command_library/library_entry.dart';
import 'package:projector_grid/features/workspace/domain/command_panel.dart';
import 'package:projector_grid/features/workspace/domain/custom_command.dart';
import 'package:projector_grid/features/workspace/domain/library_search.dart';
import 'package:projector_grid/features/workspace/domain/projector_series.dart';
import 'package:projector_grid/features/workspace/presentation/providers/command_panel_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/selection_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/command_library/command_library_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/command_library/library_detail.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/command_library/library_list.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/command_library/library_rail.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/command_library/library_show_as.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/app_scrollbar.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/app_switch.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/confirm_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/focus_ring.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/scroll_fade.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/segmented_tabs.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/control_bar/control_bar_parts.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/custom_tooltip.dart';

import '../helpers/app_fonts.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/provider_harness.dart';
import '../helpers/test_config_dir.dart';

/// Two pages: `Show` with Picture (one item), Lens and Custom (one raw
/// command), `Setup` with Installation, and `Empty` with no card. The page
/// shown is `Show`.
const _panel = CommandPanel(
  page: 'p-1',
  pages: [
    PanelPage(
      id: 'p-1',
      name: 'Show',
      cards: [
        PanelCard(
          id: 'c-1',
          title: 'Picture',
          icon: 'image',
          items: [
            PanelItem(id: 'i-1', entry: 'picture-mode', osc: 'picture-mode'),
          ],
        ),
        PanelCard(id: 'c-2', title: 'Lens', icon: 'lens'),
        PanelCard(
          id: 'c-3',
          title: 'Custom',
          icon: 'code',
          items: [
            PanelItem(
              id: 'i-2',
              raw: CustomCommand(
                id: '100',
                name: 'House look',
                command: 'OSH:1',
              ),
            ),
          ],
        ),
      ],
    ),
    PanelPage(
      id: 'p-2',
      name: 'Setup',
      cards: [PanelCard(id: 'c-4', title: 'Installation', icon: 'settings')],
    ),
    PanelPage(id: 'p-3', name: 'Empty'),
  ],
);

/// Four RZ970 and eight RZ34K.
final _twelve = [
  for (var i = 0; i < 4; i++) 'PT-RZ970',
  for (var i = 0; i < 8; i++) 'PT-RZ34K',
];

void main() {
  final configDir = useTempConfigDir();
  setUpAll(loadAppFonts);

  late FakeProtocolService fake;
  late ProviderContainer container;

  /// The tester of the running test, for the helpers that read the tree.
  late WidgetTester current;

  setUp(() => fake = FakeProtocolService());

  Future<void> open(
    WidgetTester tester, {
    List<String> models = const [],
    CommandPanel panel = _panel,
    String? cardId,
    String? initialQuery,
    Size size = const Size(1280, 900),
    ThemeData? theme,
  }) async {
    current = tester;
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [protocolServiceProvider.overrideWithValue(fake)],
        child: MaterialApp(
          theme: theme ?? AppTheme.darkTheme,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showCommandLibrary(
                  context,
                  cardId: cardId,
                  initialQuery: initialQuery,
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );
    container = ProviderScope.containerOf(tester.element(find.text('Open')));
    container.listen(workspaceProvider, (_, _) {});
    container.listen(commandPanelProvider, (_, _) {});
    container.read(workspaceProvider.notifier).setNodes([
      for (var i = 0; i < models.length; i++)
        node('${i + 1}').copyWith(name: models[i]),
    ]);
    container.read(selectionProvider.notifier).set({
      for (var i = 0; i < models.length; i++) '${i + 1}',
    });
    container.read(commandPanelProvider.notifier).edit((_) => panel);
    await tester.tap(find.text('Open'), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
  }

  CommandPanel panelNow() => container.read(commandPanelProvider);

  Finder byKey(String key) => find.byKey(ValueKey(key));
  Finder row(String id) => byKey('library-row-$id');

  Future<void> search(WidgetTester tester, String text) async {
    await tester.enterText(byKey('library-search'), text);
    await tester.pumpAndSettle();
  }

  Future<void> click(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
  }

  /// Finds the entry by searching for its name, then picks its row.
  Future<void> pickEntry(WidgetTester tester, String id, String query) async {
    await search(tester, query);
    await click(tester, row(id));
  }

  /// The text of [scope]: the Text itself when the key sits on one, else the
  /// first Text inside it.
  String textIn(Finder scope) {
    final widget = current.widget(scope);
    if (widget is Text) return widget.data!;
    return current
        .widget<Text>(
          find.descendant(of: scope, matching: find.byType(Text)).first,
        )
        .data!;
  }

  bool searchFocused() => current
      .widget<EditableText>(
        find.descendant(
          of: byKey('library-search'),
          matching: find.byType(EditableText),
        ),
      )
      .focusNode
      .hasFocus;

  String railCount(String key) => current
      .widget<Text>(
        find
            .descendant(
              of: byKey('library-rail-$key'),
              matching: find.byType(Text),
            )
            .last,
      )
      .data!;

  Map<String, String> railCounts() => {
    for (final key in [
      'all',
      'picture',
      'displayAndOsd',
      'shutter',
      'inputAndSignal',
      'lens',
      'lightOutputAndSync',
      'installationAndSystem',
      'audio',
      'threeD',
      'pictureInPicture',
      'advanced',
    ])
      key: railCount(key),
  };

  Future<void> add(WidgetTester tester) => click(tester, byKey('library-add'));

  Map<String, dynamic> savedFile() => jsonDecode(
    File('${configDir().path}/command_panel.json').readAsStringSync(),
  ) as Map<String, dynamic>;

  List<String> sent() => [for (final (_, cmd) in fake.sentCommands) cmd];

  group('the dialog', () {
    testWidgets('opens 980 x 660 with the search focused and the rail whole', (
      tester,
    ) async {
      await open(tester);
      final dialog = find.byType(CommandLibraryDialog);
      expect(find.text('Command Library'), findsOneWidget);
      final size = tester.getSize(
        find.descendant(of: dialog, matching: find.byType(SizedBox)).first,
      );
      expect(size, const Size(980, 660));
      expect(searchFocused(), isTrue);
      expect(find.text('Search commands'), findsOneWidget);
      expect(railCounts(), {
        'all': '116',
        'picture': '15',
        'displayAndOsd': '20',
        'shutter': '5',
        'inputAndSignal': '23',
        'lens': '7',
        'lightOutputAndSync': '3',
        'installationAndSystem': '10',
        'audio': '7',
        'threeD': '6',
        'pictureInPicture': '4',
        'advanced': '16',
      });
      expect(tester.takeException(), isNull);
    });

    testWidgets('Escape and the Close button close it', (tester) async {
      await open(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(CommandLibraryDialog), findsNothing);

      await tester.tap(find.text('Open'), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      await click(tester, byKey('library-close'));
      expect(find.byType(CommandLibraryDialog), findsNothing);
    });

    testWidgets('fits the 800 x 600 window in both themes', (tester) async {
      for (final theme in [AppTheme.darkTheme, AppTheme.lightTheme]) {
        await open(
          tester,
          models: _twelve,
          size: const Size(800, 600),
          theme: theme,
        );
        await pickEntry(tester, 'projection-method', 'projection');
        expect(tester.takeException(), isNull);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
      }
    });
  });

  group('search and the rail', () {
    testWidgets('memory finds four rows grouped by category, with a count', (
      tester,
    ) async {
      await open(tester);
      await search(tester, 'memory');
      expect(textIn(byKey('library-result-count')), '4 results');
      for (final id in [
        'osd-memory',
        'sub-memory-changeover',
        'lens-memory-load',
        'lens-memory-save',
      ]) {
        expect(row(id), findsOneWidget);
      }
      // Only the rows that match, under their categories' headers.
      expect(
        find.byKey(const ValueKey('library-row-picture-mode')),
        findsNothing,
      );
      expect(find.text('Display and OSD'), findsWidgets);
      expect(find.text('Lens'), findsWidgets);
    });

    testWidgets('the clear button empties the search and keeps the focus', (
      tester,
    ) async {
      await open(tester);
      await search(tester, 'memory');
      await tester.tap(
        find.byTooltip('Clear search'),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();
      expect(byKey('library-result-count'), findsNothing);
      expect(
        tester.widget<TextField>(byKey('library-search')).controller!.text,
        '',
      );
      expect(searchFocused(), isTrue);
    });

    testWidgets('no match says so', (tester) async {
      await open(tester);
      await search(tester, 'zzzz');
      expect(byKey('library-empty'), findsOneWidget);
      expect(textIn(byKey('library-result-count')), '0 results');
    });

    testWidgets('the rail counts never change, and the rail never moves', (
      tester,
    ) async {
      await open(tester, models: ['PT-RZ970', 'PT-RZ970']);
      final before = railCounts();
      final tops = {
        for (final k in ['all', 'picture', 'advanced'])
          k: tester.getTopLeft(byKey('library-rail-$k')),
      };
      // The switch, a search, a category and the switch off again.
      await click(tester, byKey('library-support-switch'));
      expect(railCounts(), before);
      await search(tester, 'memory');
      expect(railCounts(), before);
      await click(tester, byKey('library-rail-lens'));
      expect(railCounts(), before);
      expect(
        tester.widget<TextField>(byKey('library-search')).controller!.text,
        '',
      );
      for (final e in tops.entries) {
        expect(tester.getTopLeft(byKey('library-rail-${e.key}')), e.value);
      }
    });

    testWidgets('a category lists only its rows; a search selects All', (
      tester,
    ) async {
      await open(tester);
      await click(tester, byKey('library-rail-lens'));
      expect(row('lens-memory-load'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('library-row-picture-mode')),
        findsNothing,
      );
      await search(tester, 'memory');
      expect(row('osd-memory'), findsOneWidget);
    });
  });

  group('the best match of a search', () {
    String picked() => textIn(byKey('library-detail-name'));

    /// That the row of [id] stands between the two fades, or at the end the
    /// list is scrolled to.
    void expectClear(WidgetTester tester, String id, {String? reason}) {
      final list = tester.getRect(find.byType(LibraryList));
      final position = tester
          .state<ScrollableState>(
            find
                .descendant(
                  of: find.byType(LibraryList),
                  matching: find.byType(Scrollable),
                )
                .first,
          )
          .position;
      final box = tester.getRect(row(id));
      const fade = ScrollFade.defaultExtent;
      final atStart = position.pixels == 0;
      final atEnd = position.pixels == position.maxScrollExtent;
      expect(
        box.top,
        greaterThanOrEqualTo(list.top + (atStart ? 0 : fade)),
        reason: reason,
      );
      expect(
        box.bottom,
        lessThanOrEqualTo(list.bottom - (atEnd ? 0 : fade)),
        reason: reason,
      );
    }

    testWidgets('typing the whole name of any entry picks it, in view', (
      tester,
    ) async {
      await open(tester, size: const Size(800, 600));
      final others = <String, String>{};
      for (final e in kLibraryRows) {
        await search(tester, e.name);
        if (picked() != e.name) {
          others[e.name] = picked();
          continue;
        }
        expectClear(tester, e.id, reason: e.name);
      }
      expect(others, isEmpty);
    });

    testWidgets('leaves the rows in their order, and Enter adds it once', (
      tester,
    ) async {
      await open(tester);
      await search(tester, '  VOLUME ');
      expect(
        tester.getTopLeft(row('volume-step')).dy,
        lessThan(tester.getTopLeft(row('volume')).dy),
      );
      expect(picked(), 'Volume');
      await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(panelNow().pages.first.cards.first.items.map((i) => i.entry), [
        'picture-mode',
        'volume',
      ]);
      expect(byKey('library-added-volume'), findsOneWidget);
    });

    testWidgets('is in view with the next frame far down a long list, also '
        'when only the rows round it changed', (tester) async {
      await open(tester, size: const Size(800, 600));
      for (final query in ['uniformity', 'u', 'uniformity', 'u']) {
        await tester.enterText(byKey('library-search'), query);
        await tester.pump();
        expect(picked(), 'Uniformity correction', reason: query);
        expectClear(tester, 'uniformity-correction', reason: query);
      }
    });

    testWidgets('is in view when the dialog opens with a search', (
      tester,
    ) async {
      await open(tester, size: const Size(800, 600), initialQuery: 'u');
      expect(picked(), 'Uniformity correction');
      expectClear(tester, 'uniformity-correction');
    });

    testWidgets('gives way to an entry the user picked, as long as the '
        'search lists it', (tester) async {
      await open(tester);
      await search(tester, 'zoom');
      await click(tester, row('digital-zoom-mode'));
      await search(tester, 'digital zoom');
      expect(picked(), 'Digital zoom mode');
      await search(tester, 'volume');
      expect(picked(), 'Volume');
      await search(tester, '');
      expect(picked(), 'Digital zoom mode');
    });

    testWidgets('is only for a search: without one the first row is picked', (
      tester,
    ) async {
      await open(tester);
      final first = picked();
      await search(tester, 'volume');
      await search(tester, '');
      expect(picked(), first);
      await search(tester, 'volume');
      await click(tester, byKey('library-rail-audio'));
      expect(
        picked(),
        kLibraryRows
            .firstWhere((e) => e.category == LibraryCategory.audio)
            .name,
      );
    });
  });

  group('the support switch', () {
    testWidgets(
      'hides what no projector of the project supports, and says so',
      (tester) async {
        await open(tester, models: ['PT-DZ870', 'PT-DZ870']);
        await click(tester, byKey('library-rail-lens'));
        // Lens memory load and save are not on the DZ870.
        expect(row('lens-memory-load'), findsNothing);
        expect(row('lens-memory-save'), findsNothing);
        // All seven are hidden, so the category is the empty state: the tile,
        // the title, the hidden line as its second line and Show all.
        expect(textIn(byKey('library-empty')), 'No supported commands in Lens');
        expect(find.byIcon(Icons.search_off), findsOneWidget);
        expect(
          find.text('7 hidden: no projector in this project supports them'),
          findsOneWidget,
        );
        expect(byKey('library-hidden-line'), findsNothing);
        expect(byKey('library-clear-search'), findsNothing);
        await click(tester, byKey('library-show-all'));
        expect(row('lens-memory-load'), findsOneWidget);
        expect(byKey('library-empty'), findsNothing);
        expect(byKey('library-hidden-line'), findsNothing);
        expect(
          tester.widget<Switch>(byKey('library-support-switch')).value,
          isFalse,
        );
      },
    );

    testWidgets('an RZ970 beside a supported model hides nothing it lists', (
      tester,
    ) async {
      await open(tester, models: _twelve);
      await click(tester, byKey('library-rail-lens'));
      expect(row('lens-memory-load'), findsOneWidget);
      expect(row('lens-memory-save'), findsOneWidget);
      // Only what neither model lists is left out.
      final lens = kLibraryRows
          .where((e) => e.category == LibraryCategory.lens)
          .toList();
      final left = lens.where(
        (e) =>
            !entrySupportsModel(e, 'PT-RZ970') &&
            !entrySupportsModel(e, 'PT-RZ34K'),
      );
      expect(row('lens-memory-load'), findsOneWidget);
      expect(
        byKey('library-hidden-line'),
        left.isEmpty ? findsNothing : findsOneWidget,
      );
      for (final e in lens.where((e) => !left.contains(e))) {
        expect(row(e.id), findsOneWidget, reason: e.id);
      }
      expect(textIn(byKey('library-badge-lens-memory-load')), '8 of 12');
      expect(textIn(byKey('library-badge-lens-memory-save')), '8 of 12');
    });

    testWidgets('an empty project hides nothing and shows no badge', (
      tester,
    ) async {
      await open(tester);
      await click(tester, byKey('library-rail-lens'));
      expect(row('lens-memory-load'), findsOneWidget);
      expect(byKey('library-hidden-line'), findsNothing);
      expect(
        find.byKey(const ValueKey('library-badge-lens-memory-load')),
        findsNothing,
      );
      expect(byKey('library-detail-project'), findsNothing);
    });

    testWidgets('the badge reads All 12 where every projector lists it', (
      tester,
    ) async {
      await open(tester, models: _twelve);
      await search(tester, 'picture mode');
      expect(textIn(byKey('library-badge-picture-mode')), 'All 12');
    });
  });

  group('the detail', () {
    testWidgets('says how the project and the panel stand', (tester) async {
      await open(tester, models: _twelve);
      await pickEntry(tester, 'picture-mode', 'picture mode');
      expect(textIn(byKey('library-detail-name')), 'Picture mode');
      expect(textIn(byKey('library-detail-kind')), 'Picture, Choice');
      expect(
        textIn(byKey('library-detail-project')),
        'All 12 projectors in this project',
      );
      expect(byKey('library-detail-not-on'), findsNothing);
      expect(
        textIn(byKey('library-detail-panel')),
        'On the panel: Show / Picture',
      );
      expect(byKey('library-on-panel-picture-mode'), findsOneWidget);
      expect(byKey('library-detail-danger'), findsNothing);

      await pickEntry(tester, 'lens-memory-load', 'lens memory load');
      expect(
        textIn(byKey('library-detail-project')),
        '8 of 12 projectors in this project',
      );
      expect(
        textIn(byKey('library-detail-not-on')),
        'Not on RZ970 (4 projectors)',
      );
      expect(textIn(byKey('library-detail-panel')), 'Not on the panel yet');
      expect(byKey('library-on-panel-lens-memory-load'), findsNothing);
    });

    for (final (name, models, line, icon, ok) in [
      (
        'none',
        const ['PT-RZ970', 'PT-RZ970'],
        '0 of 2 projectors in this project',
        Icons.remove_circle_outline,
        false,
      ),
      (
        'some',
        const ['PT-RZ970', 'PT-RZ34K'],
        '1 of 2 projectors in this project',
        Icons.check_circle_outline,
        true,
      ),
      (
        'all',
        const ['PT-RZ34K', 'PT-RZ34K'],
        'All 2 projectors in this project',
        Icons.check_circle_outline,
        true,
      ),
    ]) {
      testWidgets('the project line when $name of them list the entry', (
        tester,
      ) async {
        await open(tester, models: models);
        await click(tester, byKey('library-support-switch'));
        await pickEntry(tester, 'lens-memory-load', 'lens memory load');

        expect(textIn(byKey('library-detail-project')), line);
        final shown = tester.widget<Icon>(
          find.descendant(
            of: byKey('library-detail-project'),
            matching: find.byType(Icon),
          ),
        );
        final context = tester.element(byKey('library-detail-project'));
        expect(shown.icon, icon);
        expect(shown.size, 16);
        expect(
          shown.color,
          ok
              ? AppStatusColors.of(context).success
              : Theme.of(context).colorScheme.outline,
        );
      });
    }

    testWidgets('a dangerous entry has the mark and the note', (tester) async {
      await open(tester, models: _twelve);
      await pickEntry(tester, 'projection-method', 'projection method');
      expect(byKey('library-danger-projection-method'), findsOneWidget);
      expect(
        find.text('Always asks before sending: it changes the installation.'),
        findsOneWidget,
      );
      await pickEntry(tester, 'picture-mode', 'picture mode');
      expect(byKey('library-danger-picture-mode'), findsNothing);
    });

    testWidgets('a raw command has no panel line', (tester) async {
      await open(tester);
      await pickEntry(tester, kRawCommandEntryId, 'raw');
      expect(textIn(byKey('library-detail-name')), 'Raw command');
      expect(byKey('library-detail-panel'), findsNothing);
      expect(byKey('library-show-as'), findsNothing);
    });
  });

  group('Show as', () {
    Finder buttonsTab() => find.descendant(
      of: byKey('library-show-as'),
      matching: find.text('Buttons'),
    );

    bool buttonsEnabled(WidgetTester tester) => tester
        .widget<SegmentedTabs<PanelShow>>(byKey('library-show-as'))
        .tabs
        .last
        .enabled;

    testWidgets('Buttons is off for Picture mode, with the reserved hint', (
      tester,
    ) async {
      await open(tester);
      await pickEntry(tester, 'picture-mode', 'picture mode');
      expect(buttonsEnabled(tester), isFalse);
      expect(
        textIn(byKey('library-show-as-hint')),
        'Too many options for buttons.',
      );
      // One caption line, even in the narrow window.
      expect(
        tester.getSize(byKey('library-show-as-hint')).height,
        lessThan(18),
      );
      await tester.tap(
        buttonsTab(),
        kind: PointerDeviceKind.mouse,
        warnIfMissed: false,
      );
      await tester.pumpAndSettle();
      expect(byKey('panel-choice-library-preview'), findsOneWidget);
    });

    testWidgets('Buttons is on for lens memory load and a short choice', (
      tester,
    ) async {
      await open(tester);
      for (final (id, query) in [
        ('lens-memory-load', 'lens memory load'),
        ('projection-method', 'projection method'),
      ]) {
        await pickEntry(tester, id, query);
        expect(buttonsEnabled(tester), isTrue, reason: id);
        expect(byKey('library-show-as-hint'), findsNothing, reason: id);
      }
    });

    testWidgets('Back color has eight word options at two a row: no Buttons', (
      tester,
    ) async {
      await open(tester);
      await pickEntry(tester, 'back-color', 'back color');
      expect(buttonsEnabled(tester), isFalse);
      expect(byKey('library-show-as-hint'), findsOneWidget);
    });

    testWidgets('the preview switches between the dropdown and the buttons', (
      tester,
    ) async {
      await open(tester);
      await pickEntry(tester, 'lens-memory-load', 'lens memory load');
      expect(byKey('panel-choice-library-preview'), findsOneWidget);
      expect(byKey('panel-option-library-preview-memory-1'), findsNothing);

      await click(tester, buttonsTab());
      expect(byKey('panel-option-library-preview-memory-1'), findsOneWidget);
      expect(byKey('panel-option-library-preview-memory-10'), findsOneWidget);
      expect(byKey('panel-choice-library-preview'), findsNothing);

      await click(tester, find.text('Dropdown'));
      expect(byKey('panel-choice-library-preview'), findsOneWidget);
    });

    testWidgets('the choice goes back to Dropdown with another entry', (
      tester,
    ) async {
      await open(tester);
      await pickEntry(tester, 'lens-memory-load', 'lens memory load');
      await click(tester, buttonsTab());
      await pickEntry(tester, 'back-color', 'back color');
      expect(byKey('panel-choice-library-preview'), findsOneWidget);
    });

    testWidgets('the preview keeps its place whether the hint shows or not', (
      tester,
    ) async {
      await open(tester);
      await pickEntry(tester, 'picture-mode', 'picture mode');
      double gap() =>
          tester.getTopLeft(byKey('library-preview')).dy -
          tester.getTopLeft(byKey('library-show-as')).dy;
      expect(byKey('library-show-as-hint'), findsOneWidget);
      final withHint = gap();
      await pickEntry(tester, 'lens-memory-load', 'lens memory load');
      expect(byKey('library-show-as-hint'), findsNothing);
      expect(gap(), withHint);
    });

    testWidgets('the preview card is the bar\'s 320 px with the target card', (
      tester,
    ) async {
      await open(tester);
      await pickEntry(tester, 'lens-memory-load', 'lens memory load');
      // The card the bar draws: its width less the border and the gutters.
      expect(
        tester.getSize(byKey('library-preview')).width,
        ControlBarMetrics.width - 1 - 2 * ControlBarMetrics.gutter,
      );
      expect(
        find.descendant(
          of: byKey('library-preview'),
          matching: find.text('Picture'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('a number starts as Number, and Slider changes only the look '
        'of the preview', (tester) async {
      await open(tester, cardId: 'c-2');
      await pickEntry(tester, 'contrast', 'contrast');
      PanelShow shown() => tester
          .widget<SegmentedTabs<PanelShow>>(byKey('library-show-as'))
          .selected;
      String number() => tester
          .widget<TextField>(byKey('panel-value-field-library-preview'))
          .controller!
          .text;
      final preview = tester.getRect(byKey('library-preview'));
      expect(shown(), PanelShow.number);
      expect(byKey('panel-value-minus-library-preview'), findsOneWidget);
      expect(number(), '32');

      await click(tester, find.text('Slider'));
      expect(shown(), PanelShow.slider);
      expect(byKey('panel-value-slider-library-preview'), findsOneWidget);
      expect(byKey('panel-value-minus-library-preview'), findsNothing);
      expect(number(), '32');
      expect(tester.getRect(byKey('library-preview')), preview);
      expect(byKey('library-show-as-hint'), findsNothing);
      // The preview does not answer.
      await tester.tap(
        byKey('panel-value-slider-library-preview'),
        kind: PointerDeviceKind.mouse,
        warnIfMissed: false,
      );
      await tester.pumpAndSettle();

      await add(tester);
      await pickEntry(tester, 'brightness', 'brightness');
      expect(shown(), PanelShow.number);
      await add(tester);
      final [contrast, brightness] = panelNow().pages.first.cards[1].items;
      expect((contrast.show, contrast.value), (PanelShow.slider, null));
      expect(brightness.toJson().containsKey('show'), isFalse);
      expect(fake.sentCommands, isEmpty);
    });

    testWidgets('a number is added with Set or at once, and the preview '
        'follows in its place', (tester) async {
      await open(tester, cardId: 'c-2');
      await pickEntry(tester, 'contrast', 'contrast');
      PanelSend shown() => tester
          .widget<SegmentedTabs<PanelSend>>(byKey('library-send'))
          .selected;
      String number() => tester
          .widget<TextField>(byKey('panel-value-field-library-preview'))
          .controller!
          .text;
      final set = byKey('panel-value-set-library-preview');
      final preview = tester.getRect(byKey('library-preview'));
      expect(shown(), PanelSend.withSet);
      expect(byKey('library-send-hint'), findsNothing);
      expect(set, findsOneWidget);

      await click(tester, find.text('At once'));
      expect(shown(), PanelSend.atOnce);
      expect(
        textIn(byKey('library-send-hint')),
        'Confirmations, if on, ask once per selection.',
      );
      expect(set, findsNothing);
      expect(number(), '32');
      expect(tester.getRect(byKey('library-preview')), preview);
      await click(tester, find.text('Slider'));
      expect(set, findsNothing);
      expect(number(), '32');
      expect(tester.getRect(byKey('library-preview')), preview);

      // The preview does not answer.
      for (final key in ['slider', 'field']) {
        await tester.tap(
          byKey('panel-value-$key-library-preview'),
          kind: PointerDeviceKind.mouse,
          warnIfMissed: false,
        );
        await tester.pumpAndSettle();
      }
      expect(number(), '32');
      expect(fake.sentCommands, isEmpty);

      await add(tester);
      await pickEntry(tester, 'brightness', 'brightness');
      expect(shown(), PanelSend.withSet);
      await add(tester);
      await pickEntry(tester, 'picture-mode', 'picture mode');
      expect(byKey('library-send'), findsNothing);
      final [contrast, brightness] = panelNow().pages.first.cards[1].items;
      expect((contrast.send, contrast.value), (PanelSend.atOnce, null));
      expect(brightness.toJson().containsKey('send'), isFalse);
    });

    testWidgets('Slider is off for a long range, with the reserved hint', (
      tester,
    ) async {
      await open(tester);
      await pickEntry(tester, 'contrast', 'contrast');
      double gap() =>
          tester.getTopLeft(byKey('library-preview')).dy -
          tester.getTopLeft(byKey('library-show-as')).dy;
      final without = gap();
      await click(tester, find.text('Slider'));
      await pickEntry(tester, 'digital-zoom', 'digital zoom');
      expect(buttonsEnabled(tester), isFalse);
      expect(
        textIn(byKey('library-show-as-hint')),
        'Range too long for a slider.',
      );
      expect(gap(), without);
      await tester.tap(
        find.text('Slider'),
        kind: PointerDeviceKind.mouse,
        warnIfMissed: false,
      );
      await tester.pumpAndSettle();
      expect(byKey('panel-value-minus-library-preview'), findsOneWidget);
    });

    testWidgets('a slider fits the narrow preview at 800 x 600', (
      tester,
    ) async {
      await open(tester, size: const Size(800, 600));
      for (final (id, query, track) in [
        ('contrast', 'contrast', 78.0),
        ('hlg-system-gamma', 'hlg system', 46.0),
      ]) {
        await pickEntry(tester, id, query);
        await tester.ensureVisible(find.text('Slider'));
        await click(tester, find.text('Slider'));
        expect(
          tester.getSize(byKey('panel-value-slider-library-preview')).width -
              12,
          moreOrLessEquals(track, epsilon: 1),
          reason: id,
        );
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('a number entry is previewed with its start number, a step '
        'entry with its two buttons, and neither answers', (tester) async {
      await open(tester);
      await pickEntry(tester, 'contrast', 'contrast');
      final field = tester.widget<TextField>(
        byKey('panel-value-field-library-preview'),
      );
      expect(field.controller!.text, '32');
      for (final key in ['minus', 'plus', 'set']) {
        await tester.tap(
          byKey('panel-value-$key-library-preview'),
          kind: PointerDeviceKind.mouse,
          warnIfMissed: false,
        );
        await tester.pumpAndSettle();
      }
      expect(field.controller!.text, '32');

      await pickEntry(tester, 'periphery-focus', 'periphery focus');
      expect(byKey('library-show-as'), findsNothing);
      for (final side in ['minus', 'plus']) {
        await tester.tap(
          byKey('panel-step-$side-library-preview'),
          kind: PointerDeviceKind.mouse,
          warnIfMissed: false,
        );
        await tester.pumpAndSettle();
      }
      expect(sent(), isEmpty);
    });

    testWidgets('the preview sends nothing and changes nothing', (
      tester,
    ) async {
      await open(tester, models: _twelve);
      await pickEntry(tester, 'lens-memory-load', 'lens memory load');
      await click(tester, buttonsTab());
      final before = panelNow().toJsonString();
      await tester.tap(
        byKey('panel-option-library-preview-memory-3'),
        kind: PointerDeviceKind.mouse,
        warnIfMissed: false,
      );
      await tester.pumpAndSettle();
      await click(tester, find.text('Dropdown'));
      await tester.tap(
        find.descendant(
          of: byKey('panel-choice-library-preview'),
          matching: find.text('Load'),
        ),
        kind: PointerDeviceKind.mouse,
        warnIfMissed: false,
      );
      await tester.pumpAndSettle();
      expect(sent(), isEmpty);
      expect(find.byType(ConfirmDialog<bool>), findsNothing);
      expect(panelNow().toJsonString(), before);

      await pickEntry(tester, 'status-key', 'status screen');
      await tester.tap(
        byKey('panel-action-library-preview'),
        kind: PointerDeviceKind.mouse,
        warnIfMissed: false,
      );
      await tester.pumpAndSettle();
      expect(sent(), isEmpty);
    });
  });

  group('the lens type entries', () {
    /// Where everything above the hint stands.
    Map<String, Rect> above(WidgetTester tester) => {
      for (final key in [
        'library-detail-name',
        'library-detail-kind',
        'library-detail-project',
        'library-detail-not-on',
        'library-detail-panel',
        'library-show-as',
        'library-preview',
      ])
        key: tester.getRect(byKey(key)),
      'show as': tester.getRect(find.text('Show as')),
      'preview label': tester.getRect(find.text('How it looks on the panel')),
    };

    testWidgets('the hint is the last thing of the pane, 12 px under the '
        'preview, and the pick moves nothing above it', (tester) async {
      await open(tester, models: _twelve);
      await pickEntry(tester, 'lens-throw-type', 'lens throw type');
      expect(byKey('library-detail-hint'), findsNothing);
      final without = above(tester);

      await pickEntry(tester, 'lens-type', 'lens type');
      expect(above(tester), without);
      final hint = byKey('library-detail-hint');
      expect(
        textIn(hint),
        'For ET-D75LE lenses. ET-D3LE lenses are detected automatically.',
      );
      expect(
        tester.getTopLeft(hint).dy -
            tester.getBottomLeft(byKey('library-preview')).dy,
        12,
      );
      final icon = tester.widget<Icon>(
        find.descendant(of: hint, matching: find.byType(Icon)),
      );
      expect((icon.icon, icon.size), (Icons.info_outline, 16));
      expect(
        tester.getSize(hint).width,
        tester.getSize(byKey('library-preview')).width,
      );
    });

    testWidgets('an entry without a hint ends with the preview', (
      tester,
    ) async {
      await open(tester);
      // The pane's content: the column its scroll view holds.
      double bottom() => tester
          .getBottomLeft(
            find
                .descendant(
                  of: find.byType(LibraryDetail),
                  matching: find.byType(Column),
                )
                .first,
          )
          .dy;

      await pickEntry(tester, 'lens-throw-type', 'lens throw type');
      expect(bottom(), tester.getBottomLeft(byKey('library-preview')).dy);
      await pickEntry(tester, 'lens-type', 'lens type');
      expect(bottom(), tester.getBottomLeft(byKey('library-detail-hint')).dy);
    });

    testWidgets('at 800 x 600 the pane scrolls to the hint', (tester) async {
      await open(tester, models: _twelve, size: const Size(800, 600));
      await pickEntry(tester, 'lens-type', 'lens type');
      final hint = byKey('library-detail-hint');
      final pane = find.byType(LibraryDetail);
      expect(
        tester.getBottomLeft(hint).dy,
        greaterThan(tester.getBottomLeft(pane).dy),
        reason: 'the window is low enough for the pane to scroll',
      );

      await tester.ensureVisible(hint);
      await tester.pumpAndSettle();
      expect(
        tester.getBottomLeft(hint).dy,
        lessThanOrEqualTo(tester.getBottomLeft(pane).dy),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('Lens type is a dropdown only', (tester) async {
      await open(tester);
      await pickEntry(tester, 'lens-type', 'lens type');
      expect(textIn(byKey('library-show-as-hint')), kLibraryTooManyOptionsHint);
      expect(byKey('panel-choice-library-preview'), findsOneWidget);
      expect(
        find.descendant(
          of: byKey('library-preview'),
          matching: find.text('ET-D75LE6'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('Lens throw type as buttons is previewed one to a row with '
        'every name whole', (tester) async {
      await open(tester);
      await pickEntry(tester, 'lens-throw-type', 'lens throw type');
      await click(
        tester,
        find.descendant(
          of: byKey('library-show-as'),
          matching: find.text('Buttons'),
        ),
      );
      final buttons = [
        for (final id in [
          'normal',
          'ultra-short-throw',
          'ultra-short-throw-zoom',
        ])
          tester.getRect(byKey('panel-option-library-preview-$id')),
      ];
      expect(buttons.map((r) => r.left).toSet(), hasLength(1));
      expect(buttons.map((r) => r.width).toSet(), hasLength(1));
      expect(buttons[1].top - buttons[0].bottom, 8);
      expect(buttons[2].top - buttons[1].bottom, 8);
      for (final text
          in find
              .descendant(
                of: byKey('library-preview'),
                matching: find.byType(RichText),
              )
              .evaluate()) {
        final paragraph = text.renderObject! as RenderParagraph;
        expect(
          paragraph.didExceedMaxLines,
          isFalse,
          reason: paragraph.text.toPlainText(),
        );
      }
    });
  });

  testWidgets('the narrow preview stacks the lens throw type as the bar does', (
    tester,
  ) async {
    await open(tester, size: const Size(800, 600));
    await pickEntry(tester, 'lens-throw-type', 'lens throw type');
    await click(
      tester,
      find.descendant(
        of: byKey('library-show-as'),
        matching: find.text('Buttons'),
      ),
    );
    final buttons = [
      for (final id in [
        'normal',
        'ultra-short-throw',
        'ultra-short-throw-zoom',
      ])
        tester.getRect(byKey('panel-option-library-preview-$id')),
    ];
    expect(buttons.map((r) => r.left).toSet(), hasLength(1));
    expect(buttons.map((r) => r.top).toSet(), hasLength(3));
    expect(buttons.first.width, lessThan(ControlBarMetrics.cardContentWidth));
  });

  group('Add to panel', () {
    testWidgets('adds to the shown page\'s first card and stays open', (
      tester,
    ) async {
      await open(tester);
      expect(textIn(byKey('library-target-label')), 'Show / Picture');
      await pickEntry(tester, 'status-key', 'status screen');
      await add(tester);

      final items = panelNow().pages.first.cards.first.items;
      expect(items.map((i) => i.entry), ['picture-mode', 'status-key']);
      expect(items.last.osc, 'status-screen');
      expect(find.byType(CommandLibraryDialog), findsOneWidget);
      expect(
        textIn(byKey('library-added-status-key')),
        'Added to Show / Picture',
      );
      expect(byKey('library-on-panel-status-key'), findsOneWidget);
      expect(
        textIn(byKey('library-detail-panel')),
        'On the panel: Show / Picture',
      );
      // Saved.
      final file = savedFile();
      final cards = (file['pages'] as List).first['cards'] as List;
      expect(
        [for (final i in cards.first['items'] as List) i['entry']],
        ['picture-mode', 'status-key'],
      );
    });

    testWidgets('the card the dialog was opened for is the target', (
      tester,
    ) async {
      await open(tester, cardId: 'c-2');
      expect(textIn(byKey('library-target-label')), 'Show / Lens');
      await pickEntry(tester, 'lens-memory-load', 'lens memory load');
      await add(tester);
      expect(
        panelNow().pages.first.cards[1].items.single.entry,
        'lens-memory-load',
      );
    });

    testWidgets('Show as is stored with the item', (tester) async {
      await open(tester, cardId: 'c-2');
      await pickEntry(tester, 'lens-memory-load', 'lens memory load');
      await click(
        tester,
        find.descendant(
          of: byKey('library-show-as'),
          matching: find.text('Buttons'),
        ),
      );
      await add(tester);
      expect(
        panelNow().pages.first.cards[1].items.single.show,
        PanelShow.buttons,
      );

      await pickEntry(tester, 'back-color', 'back color');
      await add(tester);
      expect(
        panelNow().pages.first.cards[1].items.last.show,
        PanelShow.dropdown,
      );
    });

    testWidgets('the Added line stays until another entry is picked', (
      tester,
    ) async {
      await open(tester);
      await pickEntry(tester, 'status-key', 'status screen');
      await add(tester);
      expect(byKey('library-added-status-key'), findsOneWidget);
      await search(tester, 'screen');
      expect(byKey('library-added-status-key'), findsOneWidget);
      await click(tester, row('screen-marker'));
      expect(byKey('library-added-status-key'), findsNothing);
    });

    testWidgets(
      'the target list groups cards under their pages and checks one',
      (tester) async {
        await open(tester);
        await click(tester, byKey('library-target-field'));
        expect(find.text('Show'), findsWidgets);
        expect(find.text('Setup'), findsWidgets);
        expect(find.text('Empty'), findsWidgets);
        expect(find.text('New card...'), findsNWidgets(3));
        expect(
          find.descendant(
            of: byKey('library-target-c-1'),
            matching: find.byIcon(Icons.check),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: byKey('library-target-c-2'),
            matching: find.byIcon(Icons.check),
          ),
          findsNothing,
        );
        // The item counts.
        expect(
          find.descendant(
            of: byKey('library-target-c-1'),
            matching: find.text('1'),
          ),
          findsOneWidget,
        );
        await click(tester, byKey('library-target-c-4'));
        expect(textIn(byKey('library-target-label')), 'Setup / Installation');
        await pickEntry(tester, 'projection-method', 'projection method');
        await add(tester);
        expect(
          panelNow().pages[1].cards.single.items.single.entry,
          'projection-method',
        );
      },
    );

    testWidgets(
      'New card... makes a card with the category icon and targets it',
      (tester) async {
        await open(tester);
        await pickEntry(tester, 'lens-memory-load', 'lens memory load');
        await click(tester, byKey('library-target-field'));
        await click(tester, byKey('library-new-card-p-2'));
        // The form opens named after the category, with its icon.
        expect(find.text('New Card'), findsOneWidget);
        expect(find.text('Goes to the end of Setup'), findsOneWidget);
        expect(
          tester.widget<TextField>(byKey('new-card-name')).controller!.text,
          'Lens',
        );
        await click(tester, find.text('Create card'));

        final card = panelNow().pages[1].cards.last;
        expect(card.title, 'Lens');
        expect(card.icon, 'lens');
        expect(card.items, isEmpty);
        expect(textIn(byKey('library-target-label')), 'Setup / Lens');
        expect(find.byType(CommandLibraryDialog), findsOneWidget);

        await add(tester);
        expect(
          panelNow().pages[1].cards.last.items.single.entry,
          'lens-memory-load',
        );
      },
    );

    testWidgets('cancelling New card... changes nothing', (tester) async {
      await open(tester);
      await click(tester, byKey('library-target-field'));
      await click(tester, byKey('library-new-card-p-2'));
      await click(tester, find.text('Cancel'));
      expect(panelNow().pages[1].cards, hasLength(1));
      expect(textIn(byKey('library-target-label')), 'Show / Picture');
    });

    testWidgets('a page without a card asks for one when adding', (
      tester,
    ) async {
      await open(tester, panel: _panel.copyWith(page: 'p-3'));
      expect(textIn(byKey('library-target-label')), 'Empty / New card...');
      await pickEntry(tester, 'projection-method', 'projection method');
      await add(tester);
      expect(find.text('New Card'), findsOneWidget);
      expect(find.text('Goes to the end of Empty'), findsOneWidget);
      expect(
        tester.widget<TextField>(byKey('new-card-name')).controller!.text,
        'Installation and system',
      );
      await click(tester, find.text('Create card'));
      final card = panelNow().pages[2].cards.single;
      expect(card.icon, 'settings');
      expect(card.items.single.entry, 'projection-method');
      expect(
        textIn(byKey('library-target-label')),
        'Empty / Installation and system',
      );
    });
  });

  group('Raw command', () {
    Future<void> openForm(WidgetTester tester) async {
      await open(tester, cardId: 'c-3');
      await pickEntry(tester, kRawCommandEntryId, 'raw command');
      await add(tester);
    }

    ButtonStyleButton addCommand(WidgetTester tester) =>
        tester.widget<ButtonStyleButton>(
          find.ancestor(
            of: find.text('Add command'),
            matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
          ),
        );

    testWidgets('opens the form over the Library, naming where it goes', (
      tester,
    ) async {
      await openForm(tester);
      expect(find.text('Add Command'), findsOneWidget);
      expect(textIn(byKey('custom-command-goes-to')), 'Goes to Show / Custom');
      expect(find.byType(CommandLibraryDialog), findsOneWidget);
    });

    testWidgets('adds the raw item to that card and leaves the Library open', (
      tester,
    ) async {
      await openForm(tester);
      await tester.enterText(find.byType(TextField).at(1), 'Dim');
      await tester.enterText(find.byType(TextField).at(2), 'VXX:LOPI2=+00500');
      await tester.pump();
      await click(tester, find.text('Add command'));

      expect(find.text('Add Command'), findsNothing);
      expect(find.byType(CommandLibraryDialog), findsOneWidget);
      final items = panelNow().pages.first.cards[2].items;
      expect(items.last.raw!.name, 'Dim');
      expect(items.last.raw!.command, 'VXX:LOPI2=+00500');
      expect(
        textIn(byKey('library-added-$kRawCommandEntryId')),
        'Added to Show / Custom',
      );
      expect(
        [
          for (final c
              in (savedFile()['pages'] as List).first['cards'][2]['items']
                  as List)
            c['raw']?['name'],
        ],
        ['House look', 'Dim'],
      );
    });

    testWidgets('refuses a name whose OSC address is taken', (tester) async {
      await openForm(tester);
      await tester.enterText(find.byType(TextField).at(1), 'house look!');
      await tester.enterText(find.byType(TextField).at(2), 'OSH:0');
      await tester.pump();
      expect(
        find.text('Another command already has this OSC address'),
        findsOneWidget,
      );
      expect(addCommand(tester).onPressed, isNull);
      expect(panelNow().rawCommands, hasLength(1));
    });

    testWidgets('a raw command added on another page counts for the slug', (
      tester,
    ) async {
      final panel = _panel.copyWith(
        pages: [
          _panel.pages[0],
          _panel.pages[1].copyWith(
            cards: [
              const PanelCard(
                id: 'c-4',
                title: 'Installation',
                items: [
                  PanelItem(
                    id: 'i-9',
                    raw: CustomCommand(
                      id: '200',
                      name: 'Dim',
                      command: 'OSH:0',
                    ),
                  ),
                ],
              ),
            ],
          ),
          _panel.pages[2],
        ],
      );
      await open(tester, panel: panel, cardId: 'c-3');
      await pickEntry(tester, kRawCommandEntryId, 'raw command');
      await add(tester);
      await tester.enterText(find.byType(TextField).at(1), 'DIM');
      await tester.enterText(find.byType(TextField).at(2), 'OSH:1');
      await tester.pump();
      expect(addCommand(tester).onPressed, isNull);
    });
  });

  group('the keyboard', () {
    testWidgets('Enter adds the picked entry; a held Enter adds once', (
      tester,
    ) async {
      await open(tester);
      await search(tester, 'status screen');
      await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(panelNow().pages.first.cards.first.items.map((i) => i.entry), [
        'picture-mode',
        'status-key',
      ]);
      expect(find.byType(CommandLibraryDialog), findsOneWidget);
    });

    testWidgets('Up and Down move through the list from the search field', (
      tester,
    ) async {
      await open(tester);
      await search(tester, 'memory');
      // The first row is picked at first.
      expect(textIn(byKey('library-detail-name')), 'OSD memory');
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(textIn(byKey('library-detail-name')), 'Sub memory changeover');
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(textIn(byKey('library-detail-name')), 'Lens memory load');
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(textIn(byKey('library-detail-name')), 'Lens memory save');
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();
      expect(textIn(byKey('library-detail-name')), 'Lens memory load');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(
        panelNow().pages.first.cards.first.items.last.entry,
        'lens-memory-load',
      );
    });

    testWidgets('the arrows move on from the best match, and Enter adds what '
        'they went to', (tester) async {
      await open(tester);
      await search(tester, 'volume');
      expect(textIn(byKey('library-detail-name')), 'Volume');
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();
      expect(textIn(byKey('library-detail-name')), 'Volume up / down');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(panelNow().pages.first.cards.first.items.map((i) => i.entry), [
        'picture-mode',
        'volume-step',
      ]);
    });

    testWidgets('Tab goes search, rail, switch, list, detail, footer', (
      tester,
    ) async {
      await open(tester);
      // Lens memory load: Buttons is on, so the detail has a stop.
      await pickEntry(tester, 'lens-memory-load', 'lens memory load');
      // No text: the search's clear button would be a stop of its own.
      await search(tester, '');
      await tester.tap(byKey('library-search'), kind: PointerDeviceKind.mouse);
      await tester.pump();

      String zone() {
        final focus = FocusManager.instance.primaryFocus!;
        if (focus.debugLabel == 'library list') return 'list';
        if (focus.debugLabel == 'library rail') return 'rail';
        var zone = 'other';
        focus.context!.visitAncestorElements((a) {
          final key = a.widget.key;
          if (key is ValueKey<String>) {
            final v = key.value;
            if (v == 'library-search') zone = 'search';
            if (v == 'library-support-switch') zone = 'switch';
            if (v == 'library-show-as') zone = 'detail';
            if (v == 'library-target-field' ||
                v == 'library-close' ||
                v == 'library-add') {
              zone = 'footer';
            }
            if (zone != 'other') return false;
          }
          return true;
        });
        return zone;
      }

      // One Tab from the search reaches the rail, one more the switch: the
      // rail is a single stop, not one per category.
      final stops = <String>[zone()];
      for (var i = 0; i < 2; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        stops.add(zone());
      }
      expect(stops, ['search', 'rail', 'switch']);

      final order = <String>[zone()];
      for (var i = 0; i < 40; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        final z = zone();
        if (z != order.last) order.add(z);
      }
      order.insertAll(0, ['search', 'rail']);
      expect(order.take(6), [
        'search',
        'rail',
        'switch',
        'list',
        'detail',
        'footer',
      ]);
    });
  });

  group('the Add to menu from the keyboard', () {
    FocusNode fieldFocus(WidgetTester tester) =>
        tester.widget<InkWell>(byKey('library-target-field')).focusNode!;

    String? focusLabel() => FocusManager.instance.primaryFocus?.debugLabel;

    testWidgets(
      'Enter opens it on the current row, Down stays inside, Escape closes '
      'only the menu',
      (tester) async {
        await open(tester);
        await search(tester, 'memory');
        final picked = textIn(byKey('library-detail-name'));
        fieldFocus(tester).requestFocus();
        await tester.pump();

        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(byKey('library-target-c-1'), findsOneWidget);
        expect(focusLabel(), 'library target card:c-1');

        // Down moves inside the menu, not through the list behind it.
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pump();
        expect(focusLabel(), 'library target card:c-2');
        expect(textIn(byKey('library-detail-name')), picked);

        // Escape closes the menu and the Library stays.
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(byKey('library-target-c-1'), findsNothing);
        expect(find.byType(CommandLibraryDialog), findsOneWidget);
        expect(focusLabel(), 'library target');

        // A second Escape, now with the menu shut, closes the Library.
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(find.byType(CommandLibraryDialog), findsNothing);
      },
    );

    testWidgets('Enter on a row picks it and the focus returns to the field', (
      tester,
    ) async {
      await open(tester);
      fieldFocus(tester).requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pumpAndSettle();
      expect(focusLabel(), 'library target card:c-1');
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(focusLabel(), 'library target card:c-2');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(byKey('library-target-c-1'), findsNothing);
      expect(find.byType(CommandLibraryDialog), findsOneWidget);
      expect(textIn(byKey('library-target-label')), 'Show / Lens');
      expect(focusLabel(), 'library target');
    });

    testWidgets('opened with the mouse, the arrows and Escape stay with it', (
      tester,
    ) async {
      await open(tester);
      await search(tester, 'memory');
      final picked = textIn(byKey('library-detail-name'));
      await click(tester, byKey('library-target-field'));
      expect(byKey('library-target-c-1'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(textIn(byKey('library-detail-name')), picked);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(byKey('library-target-c-1'), findsNothing);
      expect(find.byType(CommandLibraryDialog), findsOneWidget);
    });
  });

  group('the Add to menu looks', () {
    testWidgets('260 px wide, 36 px rows, counts at the right', (tester) async {
      await open(tester);
      await click(tester, byKey('library-target-field'));
      final row = byKey('library-target-c-1');
      expect(tester.getSize(row).height, 36);
      // 260 less the 6 px inset on each side.
      expect(tester.getSize(row).width, 248);
      // The menu itself is as wide as the field, to the pixel.
      final widths = find
          .ancestor(of: row, matching: find.byType(Material))
          .evaluate()
          .map(
            (e) => tester.getSize(find.byElementPredicate((x) => x == e)).width,
          )
          .toList();
      expect(widths, contains(260));
      expect(tester.getSize(byKey('library-target-field')).width, 260);
      // The count sits one row padding in from the row's right edge.
      final count = find.descendant(of: row, matching: find.text('1'));
      expect(
        tester.getTopRight(row).dx - tester.getTopRight(count).dx,
        closeTo(10, 0.01),
      );
      final countStyle = tester.widget<Text>(count).style!;
      expect(
        countStyle.fontSize,
        AppText.of(tester.element(row)).caption.fontSize,
      );
    });

    testWidgets('the current card is primary and bold, New card is quiet', (
      tester,
    ) async {
      await open(tester);
      await click(tester, byKey('library-target-field'));
      final ctx = tester.element(byKey('library-target-c-1'));
      final primary = Theme.of(ctx).colorScheme.primary;
      final t = AppText.of(ctx);

      Text label(String key, String text) => tester.widget<Text>(
        find.descendant(of: byKey(key), matching: find.text(text)),
      );
      final current = label('library-target-c-1', 'Picture');
      expect(current.style!.color, primary);
      expect(current.style!.fontWeight, FontWeight.w600);
      expect(
        tester
            .widget<Icon>(
              find.descendant(
                of: byKey('library-target-c-1'),
                matching: find.byIcon(Icons.check),
              ),
            )
            .color,
        primary,
      );
      final other = label('library-target-c-2', 'Lens');
      expect(other.style!.color, t.primary);
      expect(other.style!.fontWeight, FontWeight.w500);

      final newCard = label('library-new-card-p-1', 'New card...');
      expect(newCard.style!.color, t.secondary);
      expect(
        tester
            .widget<Icon>(
              find.descendant(
                of: byKey('library-new-card-p-1'),
                matching: find.byIcon(Icons.add),
              ),
            )
            .color,
        t.secondary,
      );
    });
  });

  group('the list and the rail look', () {
    testWidgets('a screen reader hears the name of the support switch', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      for (final size in [const Size(1280, 900), const Size(800, 600)]) {
        await open(tester, size: size);
        expect(
          tester.getSemantics(byKey('library-support-switch')),
          isSemantics(
            label: 'Show only commands my projectors support',
            hasToggledState: true,
            isToggled: true,
            hasTapAction: true,
          ),
        );
        await tester.tap(byKey('library-close'));
        await tester.pumpAndSettle();
      }
      semantics.dispose();
    });

    testWidgets('the support switch has a 39 x 24 track', (tester) async {
      await open(tester);
      final track = find.descendant(
        of: find.byType(AppSwitch),
        matching: find.byWidgetPredicate(
          (w) => w is SizedBox && w.width == 39 && w.height == 24,
        ),
      );
      expect(track, findsOneWidget);
    });

    testWidgets('the list has the app scrollbar with its thumb showing', (
      tester,
    ) async {
      await open(tester);
      final bar = find.ancestor(
        of: row('picture-mode'),
        matching: find.byType(AppScrollbar),
      );
      expect(bar, findsOneWidget);
      expect(tester.widget<AppScrollbar>(bar).thumbVisibility, isTrue);
      expect(
        find.ancestor(
          of: row('picture-mode'),
          matching: find.byType(Scrollbar),
        ),
        findsNothing,
      );
    });

    testWidgets(
      'a rail item keeps a 10 px gap before its count and its label',
      (tester) async {
        await open(tester);
        await click(tester, byKey('library-rail-installationAndSystem'));
        final item = byKey('library-rail-installationAndSystem');
        final label = find.descendant(
          of: item,
          matching: find.text('Installation and system'),
        );
        final count = find.descendant(of: item, matching: find.text('10'));
        expect(
          tester.getTopLeft(count).dx - tester.getTopRight(label).dx,
          closeTo(10, 0.01),
        );
        // The whole label shows, selected too.
        final natural = (TextPainter(
          text: TextSpan(
            text: 'Installation and system',
            style: tester.widget<Text>(label).style,
          ),
          textDirection: TextDirection.ltr,
        )..layout()).width;
        expect(
          natural,
          lessThanOrEqualTo(tester.getSize(label).width),
          reason: 'natural ${natural}px in ${tester.getSize(label).width}px',
        );
      },
    );

    testWidgets('a compact rail keeps the icon and the count apart and inside '
        'the focus ring', (tester) async {
      await open(tester, size: const Size(800, 600));
      expect(
        tester.getSize(find.byType(LibraryRail)).width,
        LibraryRail.compactWidth,
      );
      for (final (key, number) in [('all', '116'), ('picture', '15')]) {
        final item = byKey('library-rail-$key');
        final box = tester.getRect(item);
        final icon = tester.getRect(
          find.descendant(of: item, matching: find.byType(Icon)),
        );
        final count = tester.getRect(
          find.descendant(of: item, matching: find.text(number)),
        );
        expect(count.left - icon.right, greaterThanOrEqualTo(5), reason: key);
        // The ring is up to 4 px inside the pill.
        expect(icon.left - box.left, greaterThanOrEqualTo(6), reason: key);
        expect(box.right - count.right, greaterThanOrEqualTo(6), reason: key);
      }
    });

    testWidgets('a narrow preview shows the longest ranges whole', (
      tester,
    ) async {
      await open(tester, size: const Size(800, 600));
      for (final (id, query, hint) in [
        ('hlg-system-gamma', 'gamma', '1.00 to 1.62'),
        ('waveform-line', 'waveform line', '0 to 2399'),
        ('digital-zoom', 'digital zoom', '50 to 999'),
      ]) {
        await pickEntry(tester, id, query);
        final paragraph = tester.renderObject<RenderParagraph>(
          find.descendant(
            of: byKey('panel-value-field-library-preview'),
            matching: find.text(hint),
          ),
        );
        expect(paragraph.didExceedMaxLines, isFalse, reason: hint);
        expect(
          paragraph.getMaxIntrinsicWidth(double.infinity),
          lessThanOrEqualTo(paragraph.size.width + 0.01),
          reason: hint,
        );
        expect(
          tester.getSize(byKey('panel-value-minus-library-preview')),
          const Size.square(24),
          reason: hint,
        );
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('a rail click leaves no ink', (tester) async {
      await open(tester);
      final ink = tester.widget<InkWell>(
        find.descendant(
          of: byKey('library-rail-lens'),
          matching: find.byType(InkWell),
        ),
      );
      expect(ink.splashFactory, NoSplash.splashFactory);
      expect(ink.highlightColor, Colors.transparent);
    });

    for (final dark in [true, false]) {
      testWidgets(
        'the picked row and the marks tint by theme (${dark ? 'dark' : 'light'})',
        (tester) async {
          await open(
            tester,
            theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
          );
          await search(tester, 'memory');
          final primary = Theme.of(tester.element(row('osd-memory')))
              .colorScheme
              .primary;
          final decoration =
              tester.widget<Container>(row('osd-memory')).decoration!
                  as BoxDecoration;
          expect(
            decoration.color,
            primary.withValues(alpha: dark ? 0.12 : 0.08),
          );

          // A mark: 3 px corners, 1 px either side, not the whole line.
          final marks = find.descendant(
            of: row('osd-memory'),
            matching: find.byWidgetPredicate(
              (w) =>
                  w is Container &&
                  w.decoration is BoxDecoration &&
                  (w.decoration! as BoxDecoration).borderRadius ==
                      BorderRadius.circular(3),
            ),
          );
          expect(marks, findsWidgets);
          final mark = tester.widget<Container>(marks.first);
          expect(mark.padding, const EdgeInsets.symmetric(horizontal: 1));
          expect(
            (mark.decoration! as BoxDecoration).color,
            primary.withValues(alpha: dark ? 0.22 : 0.18),
          );
          expect(tester.getSize(marks.first).height, lessThanOrEqualTo(20));
        },
      );
    }

    testWidgets('the circled checks and the 14 px warning', (tester) async {
      await open(tester, models: _twelve);
      await pickEntry(tester, 'projection-method', 'projection method');
      final danger = tester.widget<Icon>(
        byKey('library-danger-projection-method'),
      );
      expect(danger.size, 14);

      Icon iconIn(String key) => tester.widget<Icon>(
        find.descendant(of: byKey(key), matching: find.byType(Icon)).first,
      );
      expect(iconIn('library-detail-project').icon, Icons.check_circle_outline);
      expect(iconIn('library-detail-project').size, 16);

      await add(tester);
      final added = tester.widget<Icon>(
        find.descendant(
          of: find
              .ancestor(
                of: byKey('library-added-projection-method'),
                matching: find.byType(Row),
              )
              .first,
          matching: find.byType(Icon),
        ),
      );
      expect(added.icon, Icons.check_circle_outline);
      expect(added.size, 14);
    });

    testWidgets(
      'the danger note: 12 px corners, 10 x 12 padding, 12 px above',
      (tester) async {
        await open(tester);
        await pickEntry(tester, 'projection-method', 'projection method');
        final note = byKey('library-detail-danger');
        final box = tester.widget<Container>(note);
        expect(
          box.padding,
          const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        );
        expect(
          (box.decoration! as BoxDecoration).borderRadius,
          BorderRadius.circular(12),
        );
        final above =
            tester.getTopLeft(note).dy -
            tester
                .getBottomLeft(
                  find.descendant(
                    of: find.byType(LibraryDetail),
                    matching: find.text(projectionMethodDescription()),
                  ),
                )
                .dy;
        expect(above, closeTo(12, 0.01));
        final icon = tester.widget<Icon>(
          find.descendant(of: note, matching: find.byType(Icon)),
        );
        expect(icon.size, 16);
      },
    );
  });

  group('the rail is one Tab stop', () {
    testWidgets('Up and Down move and select, and the ring follows', (
      tester,
    ) async {
      await open(tester);
      await tester.tap(byKey('library-search'), kind: PointerDeviceKind.mouse);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'library rail');

      bool selected(String key) =>
          tester
              .widget<Material>(
                find
                    .descendant(
                      of: byKey('library-rail-$key'),
                      matching: find.byType(Material),
                    )
                    .first,
              )
              .color ==
          Theme.of(tester.element(byKey('library-rail-$key')))
              .colorScheme
              .secondaryContainer;
      expect(selected('all'), isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(selected('picture'), isTrue);
      expect(row('picture-mode'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('library-row-osd-memory')),
        findsNothing,
      );

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(selected('displayAndOsd'), isTrue);
      expect(row('osd-memory'), findsOneWidget);

      // A frame between keys, as a person types them.
      for (var i = 0; i < 3; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
        await tester.pump();
      }
      await tester.pumpAndSettle();
      expect(selected('all'), isTrue);

      // The last category is the end of the rail.
      for (var i = 0; i < 14; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pump();
      }
      await tester.pumpAndSettle();
      expect(selected('advanced'), isTrue);
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'library rail');
    });

    testWidgets(
      'a click on an item selects it and leaves the focus on the rail',
      (tester) async {
        await open(tester);
        await click(tester, byKey('library-rail-lens'));
        expect(FocusManager.instance.primaryFocus?.debugLabel, 'library rail');
        expect(row('lens-memory-load'), findsOneWidget);
      },
    );
  });

  group('the narrow window (800 x 600)', () {
    const narrow = Size(800, 600);

    testWidgets('the rail is icons and counts, with the name in a tooltip', (
      tester,
    ) async {
      await open(tester, models: _twelve, size: narrow);
      expect(tester.getSize(find.byType(LibraryRail)).width, 76);
      expect(
        find.descendant(
          of: byKey('library-rail-picture'),
          matching: find.text('Picture'),
        ),
        findsNothing,
      );
      expect(
        find.descendant(
          of: byKey('library-rail-picture'),
          matching: find.text('15'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: byKey('library-rail-picture'),
          matching: find.byType(Icon),
        ),
        findsOneWidget,
      );

      // The name is in the item's tooltip.
      final tip = find.descendant(
        of: byKey('library-rail-picture'),
        matching: find.byType(CustomTooltip),
      );
      expect(tip, findsOneWidget);
      expect(tester.widget<CustomTooltip>(tip).message, 'Picture');
    });

    testWidgets('the icon and the count each keep one edge in every item', (
      tester,
    ) async {
      await open(tester, models: _twelve, size: narrow);
      final counts = railCounts();
      final one = counts.entries.firstWhere((e) => e.value.length == 1).key;
      final two = counts.entries.firstWhere((e) => e.value.length == 2).key;
      double iconX(String key) => tester
          .getTopLeft(
            find.descendant(
              of: byKey('library-rail-$key'),
              matching: find.byType(Icon),
            ),
          )
          .dx;
      double countRight(String key) => tester
          .getTopRight(
            find.descendant(
              of: byKey('library-rail-$key'),
              matching: find.byType(Text),
            ),
          )
          .dx;
      expect(iconX(one), iconX(two));
      expect(countRight(one), closeTo(countRight(two), 0.01));
      // The count sits at the pill's right, not next to the icon.
      expect(
        tester.getTopRight(byKey('library-rail-$one')).dx - countRight(one),
        lessThan(10),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('the switch reads the short label, the sentence in a tooltip', (
      tester,
    ) async {
      await open(tester, models: _twelve, size: narrow);
      final label = byKey('library-support-label');
      expect(textIn(label), 'Only supported commands');
      final text = tester.widget<Text>(label);
      final natural = (TextPainter(
        text: TextSpan(text: text.data, style: text.style),
        textDirection: TextDirection.ltr,
      )..layout()).width;
      expect(tester.getSize(label).width, greaterThanOrEqualTo(natural - 0.5));
      final tip = find.ancestor(
        of: label,
        matching: find.byType(CustomTooltip),
      );
      expect(tip, findsOneWidget);
      expect(
        tester.widget<CustomTooltip>(tip).message,
        'Show only commands my projectors support',
      );
    });

    testWidgets('the wide dialog keeps the full sentence, no tooltip', (
      tester,
    ) async {
      await open(tester, models: _twelve);
      final label = byKey('library-support-label');
      expect(textIn(label), 'Show only commands my projectors support');
      expect(
        find.ancestor(of: label, matching: find.byType(CustomTooltip)),
        findsNothing,
      );
    });

    testWidgets('the list keeps its room: no name is cut, nothing overflows', (
      tester,
    ) async {
      await open(tester, models: _twelve, size: narrow);
      expect(tester.getSize(find.byType(LibraryList)).width, greaterThan(340));
      await click(tester, byKey('library-rail-installationAndSystem'));

      // Every name shows whole: only the kind, after it, may be cut.
      for (final entry in kLibraryRows.where(
        (e) => e.category == LibraryCategory.installationAndSystem,
      )) {
        // What the switch hides is not in the list.
        if (!tester.any(row(entry.id))) continue;
        final line = find
            .descendant(of: row(entry.id), matching: find.byType(RichText))
            .first;
        final span = tester.widget<RichText>(line).text as TextSpan;
        final natural = (TextPainter(
          text: TextSpan(text: entry.name, style: span.style),
          textDirection: TextDirection.ltr,
        )..layout()).width;
        expect(
          tester.getSize(line).width,
          greaterThanOrEqualTo(natural - 0.5),
          reason: entry.name,
        );
      }
      expect(tester.takeException(), isNull);
    });
  });

  group('Raw command', () {
    testWidgets('has no badge, no project line, and the kind Command', (
      tester,
    ) async {
      await open(tester, models: _twelve);
      await click(tester, byKey('library-rail-advanced'));
      expect(row(kRawCommandEntryId), findsOneWidget);
      expect(byKey('library-badge-$kRawCommandEntryId'), findsNothing);
      // Another Advanced entry does have its badge.
      expect(
        find.byWidgetPredicate(
          (w) =>
              w.key is ValueKey<String> &&
              (w.key! as ValueKey<String>).value.startsWith('library-badge-'),
        ),
        findsWidgets,
      );
      await click(tester, row(kRawCommandEntryId));
      expect(byKey('library-detail-project'), findsNothing);
      expect(byKey('library-detail-not-on'), findsNothing);
      expect(textIn(byKey('library-detail-kind')), 'Advanced, Command');
      expect(
        find.descendant(
          of: row(kRawCommandEntryId),
          matching: find.byType(RichText),
        ),
        findsWidgets,
      );
    });
  });

  group('no match', () {
    testWidgets(
      'an empty state in the list, Clear search, and a line in the detail',
      (tester) async {
        await open(tester);
        await search(tester, 'zzzz');
        expect(byKey('library-empty'), findsOneWidget);
        expect(byKey('library-clear-search'), findsOneWidget);
        expect(byKey('library-show-all'), findsNothing);
        expect(find.byIcon(Icons.search_off), findsOneWidget);
        expect(
          textIn(byKey('library-detail-empty')),
          'Pick a command to see it here',
        );
        expect(
          tester.widget<FilledButton>(byKey('library-add')).onPressed,
          isNull,
        );

        await click(tester, byKey('library-clear-search'));
        expect(byKey('library-empty'), findsNothing);
        expect(byKey('library-detail-empty'), findsNothing);
        expect(
          tester.widget<TextField>(byKey('library-search')).controller!.text,
          '',
        );
        expect(searchFocused(), isTrue);
      },
    );

    testWidgets('Show all too when the switch hides every match', (
      tester,
    ) async {
      await open(tester, models: ['PT-RZ970', 'PT-RZ970']);
      await search(tester, 'lens memory');
      expect(byKey('library-empty'), findsOneWidget);
      expect(byKey('library-clear-search'), findsOneWidget);
      expect(byKey('library-show-all'), findsOneWidget);
      expect(
        find.text('2 hidden: no projector in this project supports them'),
        findsOneWidget,
      );
      // One line for it, not the list's own line as well.
      expect(byKey('library-hidden-line'), findsNothing);

      await click(tester, byKey('library-show-all'));
      expect(byKey('library-empty'), findsNothing);
      expect(row('lens-memory-load'), findsOneWidget);
    });
  });

  group('a button inside the list', () {
    /// Gives the button keyed [key] the focus, as a Tab would.
    Future<void> focusButton(WidgetTester tester, String key) async {
      final inner = find
          .descendant(of: byKey(key), matching: find.byType(Text))
          .first;
      Focus.of(tester.element(inner)).requestFocus();
      // One frame for the focus to move, one for the rings to follow.
      await tester.pump();
      await tester.pump();
    }

    int itemCount() => [
      for (final page in panelNow().pages)
        for (final card in page.cards) card.items.length,
    ].fold(0, (a, b) => a + b);

    final anyRow = find.byWidgetPredicate(
      (w) =>
          w.key is ValueKey<String> &&
          (w.key! as ValueKey<String>).value.startsWith('library-row-'),
    );
    final ringOn = find.byWidgetPredicate((w) => w is FocusRing && w.focused);

    testWidgets('Enter on the hidden line Show all turns the switch off', (
      tester,
    ) async {
      await open(tester, models: ['PT-RZ970', 'PT-RZ970']);
      await click(tester, byKey('library-rail-picture'));
      expect(byKey('library-hidden-line'), findsOneWidget);
      expect(anyRow, findsWidgets);
      final before = itemCount();

      await focusButton(tester, 'library-show-all');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(byKey('library-hidden-line'), findsNothing);
      expect(itemCount(), before);
    });

    testWidgets(
      'Enter on Show all of an emptied category turns the switch off',
      (tester) async {
        await open(tester, models: ['PT-DZ870', 'PT-DZ870']);
        await click(tester, byKey('library-rail-lens'));
        expect(byKey('library-empty'), findsOneWidget);
        expect(row('lens-memory-load'), findsNothing);
        final before = itemCount();

        await focusButton(tester, 'library-show-all');
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(byKey('library-empty'), findsNothing);
        expect(row('lens-memory-load'), findsOneWidget);
        expect(itemCount(), before);
      },
    );

    testWidgets('an emptied category has no Tab stop on the list either', (
      tester,
    ) async {
      await open(tester, models: ['PT-DZ870', 'PT-DZ870']);
      await click(tester, byKey('library-rail-lens'));
      final stops = <String?>[];
      for (var i = 0; i < 12; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        stops.add(FocusManager.instance.primaryFocus?.debugLabel);
      }
      expect(stops, isNot(contains('library list')));
    });

    testWidgets('Enter on Clear search clears the search', (tester) async {
      await open(tester);
      await search(tester, 'zzzz');
      expect(byKey('library-empty'), findsOneWidget);
      await focusButton(tester, 'library-clear-search');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(byKey('library-empty'), findsNothing);
      expect(
        tester.widget<TextField>(byKey('library-search')).controller!.text,
        '',
      );
      expect(itemCount(), 2);
    });

    testWidgets('the picked row keeps no ring and the arrows do nothing', (
      tester,
    ) async {
      await open(tester, models: ['PT-RZ970', 'PT-RZ970']);
      await click(tester, byKey('library-rail-picture'));
      expect(byKey('library-hidden-line'), findsOneWidget);
      expect(anyRow, findsWidgets);

      // The list itself focused (a click on a row), then a key: its ring is
      // on the picked row.
      await click(tester, anyRow.first);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      final picked = textIn(byKey('library-detail-name'));
      expect(
        find.ancestor(of: anyRow, matching: ringOn),
        findsOneWidget,
        reason: 'one ring on the picked row',
      );

      await focusButton(tester, 'library-show-all');
      expect(find.ancestor(of: anyRow, matching: ringOn), findsNothing);
      expect(
        find.ancestor(of: byKey('library-show-all'), matching: ringOn),
        findsOneWidget,
        reason: 'the button has the one ring',
      );
      // The arrow may move the focus, but never the pick.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(textIn(byKey('library-detail-name')), picked);
    });

    testWidgets('no rows, no Tab stop on the list', (tester) async {
      await open(tester);
      await search(tester, 'zzzz');
      final stops = <String?>[];
      for (var i = 0; i < 12; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        stops.add(FocusManager.instance.primaryFocus?.debugLabel);
      }
      expect(stops, isNot(contains('library list')));
      // The empty state's own button is still reached.
      final clear = tester.widget<TextButton>(byKey('library-clear-search'));
      expect(clear.onPressed, isNotNull);
    });
  });

  group('the Add to menu width', () {
    testWidgets('the menu is as wide as the 260 px field', (tester) async {
      await open(tester);
      await click(tester, byKey('library-target-field'));
      final menu = find
          .ancestor(
            of: byKey('library-target-c-1'),
            matching: find.byType(Material),
          )
          .evaluate()
          .map((e) => (e.renderObject! as RenderBox).size.width);
      expect(menu, contains(260));
    });
  });

  group('the picked row stays clear of the fade (800 x 600)', () {
    const narrow = Size(800, 600);

    testWidgets('arrowing down the list keeps the row and its ring whole', (
      tester,
    ) async {
      await open(tester, size: narrow);
      final list = find.byType(LibraryList);
      final scrollable = find.descendant(
        of: list,
        matching: find.byType(Scrollable),
      );
      final fade = ScrollFade.defaultExtent;
      for (var i = 0; i < 30; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pumpAndSettle();
        final name = textIn(byKey('library-detail-name'));
        final picked = find.ancestor(
          of: find.descendant(
            of: list,
            matching: find.textContaining(name, findRichText: true),
          ),
          matching: anyRowFinder(),
        );
        final bottom = tester.getBottomLeft(picked.first).dy;
        expect(
          bottom,
          lessThanOrEqualTo(tester.getBottomLeft(list).dy - fade + 0.5),
          reason: 'step $i: $name',
        );
      }
      // And back up: the top is clear of the top fade unless the list is at
      // its start.
      for (var i = 0; i < 15; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
        await tester.pumpAndSettle();
        final name = textIn(byKey('library-detail-name'));
        final picked = find.ancestor(
          of: find.descendant(
            of: list,
            matching: find.textContaining(name, findRichText: true),
          ),
          matching: anyRowFinder(),
        );
        final atStart =
            tester.state<ScrollableState>(scrollable.first).position.pixels ==
            0;
        if (!atStart) {
          expect(
            tester.getTopLeft(picked.first).dy,
            greaterThanOrEqualTo(tester.getTopLeft(list).dy + fade - 0.5),
            reason: 'step up $i: $name',
          );
        }
      }
    });

    testWidgets('the rail has a thumb and keeps the selected item clear', (
      tester,
    ) async {
      await open(tester, size: narrow);
      final rail = find.byType(LibraryRail);
      final bar = find.descendant(
        of: rail,
        matching: find.byType(AppScrollbar),
      );
      expect(bar, findsOneWidget);
      expect(tester.widget<AppScrollbar>(bar).thumbVisibility, isTrue);
      final scrollable = find.descendant(
        of: rail,
        matching: find.byType(Scrollable),
      );
      expect(
        tester
            .state<ScrollableState>(scrollable.first)
            .position
            .maxScrollExtent,
        greaterThan(0),
        reason: 'the rail is cut at this height',
      );

      await tester.tap(byKey('library-search'), kind: PointerDeviceKind.mouse);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'library rail');
      for (var i = 0; i < 9; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pump();
      }
      await tester.pumpAndSettle();
      final item = byKey('library-rail-threeD');
      expect(
        tester.getBottomLeft(item).dy,
        lessThanOrEqualTo(
          tester.getBottomLeft(rail).dy - ScrollFade.defaultExtent + 0.5,
        ),
      );
    });

    testWidgets('a tall window needs no scrolling in the rail', (tester) async {
      await open(tester);
      final scrollable = find.descendant(
        of: find.byType(LibraryRail),
        matching: find.byType(Scrollable),
      );
      expect(
        tester
            .state<ScrollableState>(scrollable.first)
            .position
            .maxScrollExtent,
        0,
      );
    });
  });
}

Finder anyRowFinder() => find.byWidgetPredicate(
  (w) =>
      w.key is ValueKey<String> &&
      (w.key! as ValueKey<String>).value.startsWith('library-row-'),
);

/// The description of the dangerous entry the detail tests use.
String projectionMethodDescription() =>
    libraryEntryById('projection-method')!.description;
