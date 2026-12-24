import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/services/panasonic_protocol_service.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/command_panel.dart';
import 'package:projector_grid/features/workspace/domain/command_panel_edit.dart';
import 'package:projector_grid/features/workspace/presentation/providers/command_panel_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/panel_search_request_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/selection_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/command_library/command_library_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/app_dropdown.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/focus_ring.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/control_bar.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/control_bar/control_bar_parts.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/control_bar/panel_cut_text.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/control_bar/panel_find_bar.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/custom_tooltip.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/projector_workspace.dart';

import '../helpers/app_fonts.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/focus_ring_probe.dart';
import '../helpers/panel_edit_harness.dart';
import '../helpers/provider_harness.dart';
import '../helpers/sample_panel.dart';
import '../helpers/test_config_dir.dart';

void main() {
  useTempConfigDir();
  setUpAll(loadAppFonts);

  late FakeProtocolService fake;
  late ProviderContainer container;

  setUp(() => fake = FakeProtocolService());

  Future<void> click(WidgetTester tester, Finder finder) async {
    await tester.tap(finder, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
  }

  /// The canvas and the control bar side by side, as in the app, on a window
  /// [size] big, the sample panel loaded and the Panel tab shown (its page
  /// Setup, the second of two) unless [panelTab] is off.
  Future<void> pump(
    WidgetTester tester, {
    CommandPanel panel = samplePanel,
    ThemeData? theme,
    bool panelTab = true,
    Size size = const Size(1280, 1400),
    List<KeyEvent>? sink,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    fake.pollResults['10.0.0.1'] = (ProbeResult.online, telemetry());
    await tester.pumpWidget(
      ProviderScope(
        overrides: [protocolServiceProvider.overrideWithValue(fake)],
        child: MaterialApp(
          theme: theme ?? AppTheme.darkTheme,
          home: Focus(
            canRequestFocus: false,
            skipTraversal: true,
            onKeyEvent: (_, event) {
              sink?.add(event);
              return KeyEventResult.ignored;
            },
            child: const Scaffold(
              body: Row(
                children: [
                  Expanded(child: ProjectorWorkspace()),
                  ControlBar(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    container = ProviderScope.containerOf(
      tester.element(find.byType(ControlBar)),
    );
    container.listen(workspaceProvider, (_, _) {});
    container.listen(selectionProvider, (_, _) {});
    container.listen(commandPanelProvider, (_, _) {});
    container.read(workspaceProvider.notifier).setNodes([node('1')]);
    container.read(selectionProvider.notifier).set({'1'});
    container.read(commandPanelProvider.notifier).edit((_) => panel);
    await tester.pumpAndSettle();
    if (panelTab) await click(tester, find.text('Panel'));
  }

  final field = find.byKey(const ValueKey('panel-find-field'));
  final close = find.byKey(const ValueKey('panel-find-close'));
  final count = find.byKey(const ValueKey('panel-find-count'));
  final menu = find.byKey(const ValueKey('panel-menu'));
  final searchRow = find.byKey(const ValueKey('panel-menu-search'));
  final tabs = find.byKey(const ValueKey('control-bar-tabs'));
  final switcher = find.byKey(const ValueKey('panel-page-switcher'));
  Finder found(String cardId) => find.byKey(ValueKey('panel-result-$cardId'));
  Finder card(String cardId) => find.byKey(ValueKey('panel-card-$cardId'));

  TextField fieldWidget(WidgetTester tester) => tester.widget<TextField>(field);

  bool fieldFocused(WidgetTester tester) =>
      fieldWidget(tester).focusNode!.hasPrimaryFocus;

  String countText(WidgetTester tester) => tester.widget<Text>(count).data!;

  Future<void> openFromMenu(WidgetTester tester) async {
    await click(tester, menu);
    await click(tester, searchRow);
  }

  Future<void> sendCtrlF(WidgetTester tester) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  }

  Future<void> ctrlF(WidgetTester tester) async {
    await sendCtrlF(tester);
    await tester.pumpAndSettle();
  }

  Future<void> typeQuery(WidgetTester tester, String query) async {
    await tester.enterText(field, query);
    await tester.pumpAndSettle();
  }

  Future<void> escape(WidgetTester tester) async {
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
  }

  Future<void> tab(WidgetTester tester) async {
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
  }

  /// The key of the ancestor of the focused widget that is one of [keys].
  String? focusIn(Iterable<String> keys) {
    final focus = FocusManager.instance.primaryFocus;
    final context = focus?.context;
    if (context == null) return null;
    String? hit;
    context.visitAncestorElements((e) {
      final key = e.widget.key;
      if (key is ValueKey<String> && keys.contains(key.value)) {
        hit = key.value;
        return false;
      }
      return true;
    });
    return hit;
  }

  CommandPanel panelNow() => container.read(commandPanelProvider);

  String titleOf(WidgetTester tester, String cardId) {
    final title = tester.widget<PanelCutText>(
      find.byKey(ValueKey('panel-found-title-$cardId')),
    );
    return '${title.lead}${title.text}';
  }

  group('opening', () {
    testWidgets('the Search Panel row opens the bar with the focus in the '
        'field', (tester) async {
      await pump(tester);
      expect(field, findsNothing);
      await openFromMenu(tester);
      expect(field, findsOneWidget);
      expect(find.text('Search all pages'), findsOneWidget);
      expect(fieldFocused(tester), isTrue);
      expect(close, findsOneWidget);
    });

    testWidgets('Ctrl+F opens it from the canvas', (tester) async {
      await pump(tester);
      await ctrlF(tester);
      expect(field, findsOneWidget);
      expect(fieldFocused(tester), isTrue);
    });

    testWidgets('Cmd+F opens it on a Mac', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      await pump(tester);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
      await tester.pumpAndSettle();
      expect(field, findsOneWidget);
    });

    testWidgets('Ctrl+F on General switches to Panel first', (tester) async {
      await pump(tester, panelTab: false);
      expect(card('c-4').hitTestable(), findsNothing);
      await ctrlF(tester);
      expect(field, findsOneWidget);
      expect(card('c-4').hitTestable(), findsOneWidget);
    });

    testWidgets('Ctrl+F from a control of the bar opens it too', (
      tester,
    ) async {
      await pump(tester);
      await tab(tester);
      expect(FocusManager.instance.primaryFocus, isNotNull);
      await ctrlF(tester);
      expect(field, findsOneWidget);
      expect(fieldFocused(tester), isTrue);
    });

    testWidgets('a held Ctrl+F opens it once', (tester) async {
      await pump(tester);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.keyF);
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.keyF);
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.keyF);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyF);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(field, findsOneWidget);
    });

    testWidgets('Ctrl+F while it is open puts the focus back and selects the '
        'query', (tester) async {
      await pump(tester);
      await openFromMenu(tester);
      await typeQuery(tester, 'lens');
      await tab(tester);
      await tab(tester);
      expect(fieldFocused(tester), isFalse);
      await ctrlF(tester);
      expect(fieldFocused(tester), isTrue);
      final selection = fieldWidget(tester).controller!.selection;
      expect((selection.start, selection.end), (0, 4));
      expect(field, findsOneWidget);
    });

    testWidgets('does nothing in Edit mode, and the menu row is off', (
      tester,
    ) async {
      await pump(tester);
      await startPanelEditing(tester);
      await ctrlF(tester);
      expect(field, findsNothing);
      expect(panelIsEditing(), isTrue);
      container.read(panelSearchRequestProvider.notifier).request();
      await tester.pumpAndSettle();
      expect(field, findsNothing);
      await click(tester, menu);
      expect(
        tester
            .widget<MenuItemButton>(
              find.descendant(
                of: searchRow,
                matching: find.byType(MenuItemButton),
              ),
            )
            .onPressed,
        isNull,
      );
    });

    testWidgets('starting Edit mode closes it first', (tester) async {
      await pump(tester);
      await openFromMenu(tester);
      await typeQuery(tester, 'lens');
      await startPanelEditing(tester);
      expect(field, findsNothing);
      // The page is back under the cards of Edit mode.
      expect(card('c-4'), findsOneWidget);
      // The focus is on Done, not back on what opened the bar.
      expect(focusIn(['panel-edit-done']), 'panel-edit-done');
      await escape(tester);
      expect(panelIsEditing(), isFalse);
      expect(field, findsNothing);
      expect(focusIn(['panel-menu']), 'panel-menu');
    });

    testWidgets('does nothing with an empty panel, and the menu row is off', (
      tester,
    ) async {
      await pump(tester, panel: CommandPanel.empty());
      await ctrlF(tester);
      expect(field, findsNothing);
      await click(tester, menu);
      expect(
        tester
            .widget<MenuItemButton>(
              find.descendant(
                of: searchRow,
                matching: find.byType(MenuItemButton),
              ),
            )
            .onPressed,
        isNull,
      );
    });
  });

  group('the polish', () {
    testWidgets('the close button\'s focus ring stays inside the field and '
        'clear of the count', (tester) async {
      await pump(tester);
      await ctrlF(tester);
      await typeQuery(tester, 'lens');
      await tab(tester);
      final ring = shownFocusRing(tester, close);
      expect(ring, isNotNull, reason: 'keyboard focus on the close button');
      expect(ring!.outside, isFalse);
      final box = tester.getRect(
        find.descendant(of: close, matching: find.byType(FocusRing)),
      );
      final painted = ring.outside
          ? box.inflate(ring.distance + FocusRing.width)
          : box;
      final fieldBox = tester.getRect(field);
      expect(fieldBox.contains(painted.topLeft), isTrue);
      expect(fieldBox.contains(painted.bottomRight), isTrue);
      expect(painted.left, greaterThanOrEqualTo(tester.getRect(count).right));
    });

    testWidgets('a long page name is cut before the card name', (tester) async {
      await pump(tester);
      const longPage = 'Stage left projection wing, north';
      container
          .read(commandPanelProvider.notifier)
          .edit((p) => renamePage(p, 'p-1', longPage));
      await tester.pumpAndSettle();
      await ctrlF(tester);
      await typeQuery(tester, 'lens');
      final title = find.byKey(const ValueKey('panel-found-title-c-2'));
      final lead = tester.widget<PanelCutText>(title).lead;
      expect(lead, '$longPage / ');
      final texts = find.descendant(of: title, matching: find.byType(Text));
      final leadBox = tester.getRect(texts.first);
      final cardBox = tester.getRect(texts.last);
      final whole = tester.getRect(title);
      expect(leadBox.width, lessThanOrEqualTo(whole.width * 0.4 + 0.5));
      // The card name fits in full: no ellipsis, and it takes its own width.
      final cardText = tester.renderObject<RenderParagraph>(texts.last);
      expect(cardText.didExceedMaxLines, isFalse);
      expect(cardBox.width, greaterThanOrEqualTo(cardText.size.width - 0.5));
      final tip = tester.widget<CustomTooltip>(
        find.descendant(of: title, matching: find.byType(CustomTooltip)),
      );
      expect(tip.enabled, isTrue);
      expect(tip.message, '$longPage / Lens');
    });

    testWidgets('the query stays in the field while the bar slides out', (
      tester,
    ) async {
      await pump(tester);
      await ctrlF(tester);
      await typeQuery(tester, 'lens');
      await tester.tap(close, kind: PointerDeviceKind.mouse);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 90));
      expect(field, findsOneWidget);
      expect(fieldWidget(tester).controller!.text, 'lens');
      // The page is back at once.
      expect(find.byKey(const ValueKey('panel-found-card-c-2')), findsNothing);
      await tester.pumpAndSettle();
      expect(field, findsNothing);
      await ctrlF(tester);
      expect(fieldWidget(tester).controller!.text, isEmpty);
    });

    testWidgets('the tooltip of a result title opens below it', (tester) async {
      await pump(tester);
      const longPage = 'Stage left projection wing, north';
      container
          .read(commandPanelProvider.notifier)
          .edit((p) => renamePage(p, 'p-1', longPage));
      await tester.pumpAndSettle();
      await ctrlF(tester);
      await typeQuery(tester, 'lens');
      final title = find.byKey(const ValueKey('panel-found-title-c-2'));
      final tip = tester.widget<CustomTooltip>(
        find.descendant(of: title, matching: find.byType(CustomTooltip)),
      );
      expect(tip.placement, TooltipPlacement.bottom);
      // The mouse is already on the screen from the earlier clicks.
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.moveTo(tester.getCenter(title));
      await tester.pump(const Duration(seconds: 2));
      final bubble = find.text('$longPage / Lens');
      expect(bubble, findsOneWidget);
      expect(
        tester.getRect(bubble).top,
        greaterThanOrEqualTo(tester.getRect(title).bottom),
      );
    });
  });

  group('the band', () {
    testWidgets('the field is built to the board: icon slot, close face, '
        'count', (tester) async {
      await pump(tester);
      await ctrlF(tester);
      final box = tester.getRect(field);
      expect(box.height, 36);
      final icon = find.descendant(
        of: field,
        matching: find.byIcon(Icons.search),
      );
      // An 18 px glyph in a 39 px slot at the field's left edge.
      expect(tester.widget<Icon>(icon).size, 18);
      expect(tester.getSize(icon).width, 39);
      expect(tester.getRect(icon).left - box.left, closeTo(0, 0.5));
      final face = find.descendant(
        of: close,
        matching: find.byType(IconButton),
      );
      expect(tester.getSize(face), const Size(32, 32));
      expect(
        tester.getSize(
          find.descendant(of: close, matching: find.byIcon(Icons.close)),
        ),
        const Size(18, 18),
      );
      // 1 px from the field's right edge; the count ends 2 px before it.
      expect(box.right - tester.getRect(face).right, closeTo(1, 0.5));
      expect(
        tester.getRect(face).left - tester.getRect(count).right,
        closeTo(2, 0.5),
      );
      // Caption role: 11.5, w500, tertiary.
      final style = tester.widget<Text>(count).style!;
      expect(style.fontSize, 11.5);
      expect(style.fontWeight, FontWeight.w500);
      expect(style.color, Theme.of(tester.element(field)).colorScheme.outline);
    });

    testWidgets('a result title keeps the page in secondary w500 and the '
        'card in primary w600, a found word in primary', (tester) async {
      await pump(tester);
      await ctrlF(tester);
      await typeQuery(tester, 'show lens');
      final cs = Theme.of(tester.element(field)).colorScheme;
      final title = tester.widget<PanelCutText>(
        find.byKey(const ValueKey('panel-found-title-c-2')),
      );
      expect(title.leadStyle!.fontWeight, FontWeight.w500);
      expect(title.leadStyle!.color, cs.onSurfaceVariant);
      expect(title.style.fontWeight, FontWeight.w600);
      expect(title.style.color, cs.onSurface);
      final marked = find.descendant(
        of: find.byKey(const ValueKey('panel-found-title-c-2')),
        matching: find.byType(DecoratedBox),
      );
      expect(marked, findsWidgets);
      final text = tester.widget<Text>(
        find.descendant(of: marked.first, matching: find.byType(Text)),
      );
      expect(text.style!.color, cs.onSurface);
    });

    testWidgets('the tab row never moves while the bar opens and closes', (
      tester,
    ) async {
      await pump(tester);
      List<Rect> row() => [
        for (final f in [tabs, menu]) tester.getRect(f),
      ];
      final before = row();
      await sendCtrlF(tester);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 90));
      expect(row(), before, reason: 'mid-animation, opening');
      await tester.pumpAndSettle();
      expect(row(), before);
      await tester.tap(close, kind: PointerDeviceKind.mouse);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 90));
      expect(row(), before, reason: 'mid-animation, closing');
      await tester.pumpAndSettle();
      expect(row(), before);
    });

    testWidgets('pushes the list down by the band and back', (tester) async {
      await pump(tester);
      final top = tester.getTopLeft(card('c-4')).dy;
      final switcherTop = tester.getTopLeft(switcher).dy;
      await sendCtrlF(tester);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 90));
      final mid = tester.getTopLeft(card('c-4')).dy;
      expect(mid, greaterThan(top));
      expect(mid, lessThan(top + PanelFindBar.height));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(card('c-4')).dy, top + PanelFindBar.height);
      expect(tester.getTopLeft(switcher).dy, switcherTop + PanelFindBar.height);
      // The band is 8 px of air and a 36 px field, pinned under the tab row.
      expect(tester.getSize(field).height, PanelFindBar.fieldHeight);
      expect(
        tester.getTopLeft(field).dy - tester.getBottomLeft(tabs).dy,
        PanelFindBar.height - PanelFindBar.fieldHeight,
      );
      await click(tester, close);
      expect(field, findsNothing);
      expect(tester.getTopLeft(card('c-4')).dy, top);
      expect(tester.getTopLeft(switcher).dy, switcherTop);
    });

    testWidgets('with one page the cards are pushed down the same', (
      tester,
    ) async {
      await pump(
        tester,
        panel: CommandPanel(page: 'p-1', pages: [samplePanel.pages.first]),
      );
      expect(switcher, findsNothing);
      final top = tester.getTopLeft(card('c-1')).dy;
      await openFromMenu(tester);
      expect(tester.getTopLeft(card('c-1')).dy, top + PanelFindBar.height);
    });

    testWidgets('the field has a primary ring while focused', (tester) async {
      await pump(tester);
      await openFromMenu(tester);
      final decoration = fieldWidget(tester).decoration!;
      final scheme = Theme.of(tester.element(field)).colorScheme;
      final border = decoration.focusedBorder! as OutlineInputBorder;
      expect(border.borderSide.width, 2);
      expect(border.borderSide.color, scheme.primary);
      expect(border.borderRadius, BorderRadius.circular(18));
    });
  });

  group('the query', () {
    testWidgets('just opened, it filters nothing and counts nothing', (
      tester,
    ) async {
      await pump(tester);
      await openFromMenu(tester);
      expect(countText(tester), '');
      expect(switcher, findsOneWidget);
      expect(card('c-4'), findsOneWidget);
      await typeQuery(tester, '   ');
      expect(countText(tester), '');
      expect(switcher, findsOneWidget);
      expect(card('c-4'), findsOneWidget);
      expect(found('c-4'), findsNothing);
    });

    testWidgets('shows the matches of every page as Page / Card, in order', (
      tester,
    ) async {
      await pump(tester);
      await openFromMenu(tester);
      await typeQuery(tester, 'setup');
      expect(switcher, findsNothing, reason: 'the results span every page');
      expect(found('c-3'), findsOneWidget);
      expect(found('c-4'), findsOneWidget);
      expect(titleOf(tester, 'c-3'), 'Show / Signal');
      expect(titleOf(tester, 'c-4'), 'Setup / Display');
      expect(
        tester.getTopLeft(found('c-3')).dy,
        lessThan(tester.getTopLeft(found('c-4')).dy),
      );
      // The page itself is still there, hidden, for when the bar closes.
      expect(card('c-4').hitTestable(), findsNothing);
      // No fold chevrons.
      expect(find.byKey(const ValueKey('panel-chevron-c-3')), findsNothing);
      // Each item is a live control of its own card.
      expect(
        find.descendant(
          of: found('c-3'),
          matching: find.byKey(const ValueKey('panel-action-i-6')),
        ),
        findsOneWidget,
      );
    });

    testWidgets('the title reads the page in the secondary colour and the '
        'card in the primary one', (tester) async {
      await pump(tester);
      await openFromMenu(tester);
      await typeQuery(tester, 'lens memory');
      final title = tester.widget<PanelCutText>(
        find.byKey(const ValueKey('panel-found-title-c-2')),
      );
      expect(title.lead, 'Show / ');
      expect(title.text, 'Lens');
      final scheme = Theme.of(tester.element(field)).colorScheme;
      expect(title.leadStyle!.color, isNot(scheme.onSurface));
      expect(title.leadStyle!.fontWeight, FontWeight.w500);
      expect(title.style.fontWeight, FontWeight.w600);
    });

    testWidgets('a card the title matches shows all its items, folded or '
        'not', (tester) async {
      await pump(tester);
      await openFromMenu(tester);
      await typeQuery(tester, 'signal');
      expect(found('c-3'), findsOneWidget);
      expect(find.byKey(const ValueKey('panel-item-i-6')), findsOneWidget);
      // Nothing about folding is touched.
      expect(
        panelNow().pages.first.cards.firstWhere((c) => c.id == 'c-3').collapsed,
        isTrue,
      );
    });

    testWidgets('tints the matched text in the names and the title, not in '
        'a command', (tester) async {
      await pump(tester);
      await openFromMenu(tester);
      final tint = find.byWidgetPredicate(
        (w) =>
            w is DecoratedBox &&
            w.decoration is BoxDecoration &&
            (w.decoration as BoxDecoration).borderRadius ==
                BorderRadius.circular(3),
      );
      await typeQuery(tester, 'lens');
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('panel-item-i-4')),
          matching: tint,
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('panel-found-title-c-2')),
          matching: tint,
        ),
        findsOneWidget,
      );
      final color =
          (tester.widget<DecoratedBox>(tint.first).decoration as BoxDecoration)
              .color;
      expect(color, isNotNull);
      expect(color!.a, closeTo(0.22, 0.01), reason: 'dark theme');
      // A raw item: the name is tinted, the command string is not.
      await typeQuery(tester, 'house');
      final raw = find.byKey(const ValueKey('panel-item-i-8'));
      expect(find.descendant(of: raw, matching: tint), findsOneWidget);
      // `l` is in the name once and in the command (LOPI2) once: only the
      // name wears a tint, one per word.
      await typeQuery(tester, 'house l');
      expect(find.descendant(of: raw, matching: tint), findsNWidgets(2));
    });

    testWidgets('the tint is softer on the light theme', (tester) async {
      await pump(tester, theme: AppTheme.lightTheme);
      await openFromMenu(tester);
      await typeQuery(tester, 'lens');
      final tint = find.byWidgetPredicate(
        (w) =>
            w is DecoratedBox &&
            w.decoration is BoxDecoration &&
            (w.decoration as BoxDecoration).borderRadius ==
                BorderRadius.circular(3),
      );
      final color =
          (tester.widget<DecoratedBox>(tint.first).decoration as BoxDecoration)
              .color!;
      expect(color.a, closeTo(0.18, 0.01));
    });

    testWidgets('follows the panel while it is open', (tester) async {
      await pump(tester);
      await openFromMenu(tester);
      await typeQuery(tester, 'save');
      expect(countText(tester), '1 result');
      final renamed = CommandPanel(
        page: samplePanel.page,
        pages: [
          for (final p in samplePanel.pages)
            p.copyWith(
              cards: [
                for (final c in p.cards)
                  c.copyWith(
                    items: [
                      for (final i in c.items)
                        i.id == 'i-5' ? i.copyWith(label: 'Store') : i,
                    ],
                  ),
              ],
            ),
        ],
      );
      container.read(commandPanelProvider.notifier).edit((_) => renamed);
      await tester.pumpAndSettle();
      expect(countText(tester), 'No results');
      await typeQuery(tester, 'store');
      expect(countText(tester), '1 result');
    });
  });

  group('the count', () {
    testWidgets('says 1 result, 2 results, No results, nothing when empty', (
      tester,
    ) async {
      await pump(tester);
      await openFromMenu(tester);
      expect(countText(tester), '');
      await typeQuery(tester, 'save');
      expect(countText(tester), '1 result');
      await typeQuery(tester, 'lens memory');
      expect(countText(tester), '2 results');
      await typeQuery(tester, 'zoom');
      expect(countText(tester), 'No results');
      await typeQuery(tester, '');
      expect(countText(tester), '');
    });

    testWidgets('keeps the room of its widest label, so the text area does '
        'not change width', (tester) async {
      await pump(tester);
      await openFromMenu(tester);
      final slot = tester.getSize(count).width;
      final text = find.descendant(
        of: field,
        matching: find.byType(EditableText),
      );
      final textArea = tester.getSize(text).width;
      for (final q in ['save', 'lens memory', 'zoom', '']) {
        await typeQuery(tester, q);
        expect(tester.getSize(count).width, slot, reason: q);
        expect(tester.getSize(text).width, textArea, reason: q);
      }
      // The count sits inside the field, before the close button.
      expect(
        tester.getTopRight(count).dx,
        lessThan(tester.getTopLeft(close).dx),
      );
      expect(
        tester.getTopLeft(count).dx,
        greaterThan(tester.getTopLeft(field).dx),
      );
      expect(
        tester.getTopRight(close).dx,
        lessThan(tester.getTopRight(field).dx),
      );
    });
  });

  group('no results', () {
    testWidgets('shows the empty state and the way to the command library', (
      tester,
    ) async {
      await pump(tester);
      await openFromMenu(tester);
      await typeQuery(tester, 'zoom');
      expect(find.text('No commands match "zoom"'), findsOneWidget);
      expect(
        find.text(
          'The search looks at command, card and page names on every page '
          'of the panel.',
        ),
        findsOneWidget,
      );
      expect(find.text('Search the command library'), findsOneWidget);
      final button = find.byKey(const ValueKey('panel-find-library'));
      expect(tester.widget<CommandButton>(button).tonal, isTrue);

      await click(tester, button);
      expect(find.byType(CommandLibraryDialog), findsOneWidget);
      final library = tester.widget<TextField>(
        find.byKey(const ValueKey('library-search')),
      );
      expect(library.controller!.text, 'zoom');

      // Escape closes the dialog and nothing else: the bar stays.
      await escape(tester);
      expect(find.byType(CommandLibraryDialog), findsNothing);
      expect(field, findsOneWidget);
      expect(fieldWidget(tester).controller!.text, 'zoom');
    });

    testWidgets('cuts a long query and says all of it in a tooltip', (
      tester,
    ) async {
      await pump(tester);
      await openFromMenu(tester);
      final long = 'q' * 60;
      await typeQuery(tester, long);
      final tooltip = tester.widget<CustomTooltip>(
        find.descendant(
          of: find.byKey(const ValueKey('panel-no-results')),
          matching: find.byType(CustomTooltip),
        ),
      );
      expect(tooltip.enabled, isTrue);
      expect(tooltip.message, 'No commands match "$long"');
      expect(
        tester.getSize(find.byKey(const ValueKey('panel-no-results'))).width,
        lessThanOrEqualTo(ControlBarMetrics.width),
      );
    });
  });

  group('closing', () {
    /// Everything the panel shows and stores that closing must put back.
    String stored() => panelNow().toJsonString();

    testWidgets('Escape from the field closes the bar, clears the query and '
        'puts back the page, the folds and the scroll offset', (tester) async {
      await pump(tester, size: const Size(1280, 330));
      final scrollable = tester.state<ScrollableState>(
        find.ancestor(of: card('c-4'), matching: find.byType(Scrollable)).first,
      );
      expect(scrollable.position.maxScrollExtent, greaterThan(20));
      scrollable.position.jumpTo(20);
      await tester.pumpAndSettle();
      final top = tester.getTopLeft(card('c-4')).dy;
      final before = stored();

      await openFromMenu(tester);
      await typeQuery(tester, 'lens');
      expect(found('c-2'), findsOneWidget);
      await escape(tester);

      expect(field, findsNothing);
      expect(found('c-2'), findsNothing);
      expect(switcher, findsOneWidget);
      expect(stored(), before, reason: 'the search stores nothing');
      expect(scrollable.position.pixels, 20);
      expect(tester.getTopLeft(card('c-4')).dy, top);
      // The query is gone: opening again starts empty.
      await openFromMenu(tester);
      expect(fieldWidget(tester).controller!.text, '');
      expect(countText(tester), '');
    });

    testWidgets('Escape from a control in the results closes it too', (
      tester,
    ) async {
      await pump(tester);
      await openFromMenu(tester);
      await typeQuery(tester, 'lens memory');
      // Field, close button, then the first control of the first card.
      await tab(tester);
      await tab(tester);
      expect(focusIn(['panel-result-c-2']), 'panel-result-c-2');
      await escape(tester);
      expect(field, findsNothing);
    });

    testWidgets('an open dropdown takes the Escape first', (tester) async {
      await pump(tester);
      await openFromMenu(tester);
      await typeQuery(tester, 'picture');
      await click(
        tester,
        find.descendant(
          of: find.byKey(const ValueKey('panel-choice-i-1')),
          matching: find.byType(AppDropdown<String>),
        ),
      );
      expect(find.byType(MenuItemButton), findsWidgets);
      await escape(tester);
      expect(find.byType(MenuItemButton), findsNothing);
      expect(field, findsOneWidget, reason: 'only the menu closed');
      await escape(tester);
      expect(field, findsNothing);
    });

    testWidgets('the close button closes it and the focus is not lost', (
      tester,
    ) async {
      await pump(tester);
      await openFromMenu(tester);
      await typeQuery(tester, 'lens');
      await click(tester, close);
      expect(field, findsNothing);
      expect(FocusManager.instance.primaryFocus, isNotNull);
    });

    testWidgets('after Escape the focus goes back to the menu button that '
        'opened it', (tester) async {
      await pump(tester);
      await openFromMenu(tester);
      await escape(tester);
      expect(focusIn(['panel-menu']), 'panel-menu');
    });

    testWidgets('after Escape the focus goes back to what had it when Ctrl+F '
        'opened it, the canvas', (tester) async {
      await pump(tester);
      final before = FocusManager.instance.primaryFocus;
      expect(before, isNotNull);
      await ctrlF(tester);
      await escape(tester);
      expect(FocusManager.instance.primaryFocus, before);
      // The canvas shortcuts work again.
      await ctrlF(tester);
      expect(field, findsOneWidget);
    });

    testWidgets('a held Escape closes it once and its repeats go nowhere '
        'else', (tester) async {
      final seen = <KeyEvent>[];
      // Above the bar and the canvas: whatever reaches it was not used by
      // either.
      await pump(tester, sink: seen);
      await ctrlF(tester);
      seen.clear();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(field, findsNothing);
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.escape);
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(seen, isEmpty);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.escape);
      // A new press is nobody's business now that the bar is closed.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      expect(seen.whereType<KeyDownEvent>(), hasLength(1));
      expect(seen.whereType<KeyRepeatEvent>(), isEmpty);
    });

    testWidgets('leaving for the General tab closes it', (tester) async {
      await pump(tester);
      await openFromMenu(tester);
      await click(tester, find.text('General'));
      expect(field, findsNothing);
    });
  });

  group('the focus order', () {
    testWidgets('goes field, close button, then the results card by card', (
      tester,
    ) async {
      await pump(tester);
      await openFromMenu(tester);
      await typeQuery(tester, 'setup');
      expect(fieldFocused(tester), isTrue);
      final order = <String?>[];
      for (var i = 0; i < 4; i++) {
        await tab(tester);
        order.add(
          focusIn(['panel-find-close', 'panel-result-c-3', 'panel-result-c-4']),
        );
      }
      expect(order, [
        'panel-find-close',
        'panel-result-c-3',
        'panel-result-c-4',
        'panel-result-c-4',
      ]);
    });
  });

  group('sending from the results', () {
    testWidgets('goes through the panel\'s own path and keeps the bar open', (
      tester,
    ) async {
      await pump(tester);
      await openFromMenu(tester);
      await typeQuery(tester, 'status');
      await click(tester, find.byKey(const ValueKey('panel-action-i-3')));
      final fromResults = [for (final (_, c) in fake.sentCommands) c];
      expect(fromResults, isNotEmpty);
      expect(field, findsOneWidget);
      expect(fieldWidget(tester).controller!.text, 'status');
      expect(countText(tester), '1 result');

      // The same item on the panel sends the same thing.
      fake.sentCommands.clear();
      await click(tester, close);
      container
          .read(commandPanelProvider.notifier)
          .edit((p) => showPage(p, 'p-1'));
      await tester.pumpAndSettle();
      await click(tester, find.byKey(const ValueKey('panel-action-i-3')));
      expect([for (final (_, c) in fake.sentCommands) c], fromResults);
    });

    testWidgets('a number item and a step item are found and send from there', (
      tester,
    ) async {
      const numbers = CommandPanel(
        page: 'p-1',
        pages: [
          PanelPage(
            id: 'p-1',
            name: 'Show',
            cards: [
              PanelCard(
                id: 'c-1',
                title: 'Levels',
                items: [
                  PanelItem(id: 'v', entry: 'contrast', value: 40),
                  PanelItem(id: 's', entry: 'periphery-focus'),
                ],
              ),
            ],
          ),
        ],
      );
      await pump(tester, panel: numbers);
      // Two projectors: the number is the one the panel remembers.
      final container = ProviderScope.containerOf(
        tester.element(find.byType(ControlBar)),
      );
      container.read(workspaceProvider.notifier).setNodes([
        node('1'),
        node('2'),
      ]);
      container.read(selectionProvider.notifier).set({'1', '2'});
      await tester.pumpAndSettle();
      await openFromMenu(tester);
      await typeQuery(tester, 'contrast');
      expect(countText(tester), '1 result');
      await click(tester, find.byKey(const ValueKey('panel-value-set-v')));

      await typeQuery(tester, 'periphery');
      expect(countText(tester), '1 result');
      await click(tester, find.byKey(const ValueKey('panel-step-plus-s')));
      expect(
        [
          for (final (ip, c) in fake.sentCommands)
            if (ip == '10.0.0.1') c,
        ],
        ['VCN:040', 'LPF'],
      );
      expect(field, findsOneWidget);
    });
  });
}
