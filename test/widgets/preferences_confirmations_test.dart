import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' hide testWidgets;
import 'package:flutter_test/flutter_test.dart' as flutter_test;
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/confirmation_policy.dart';
import 'package:projector_grid/features/workspace/presentation/providers/app_settings_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/app_scrollbar.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/app_switch.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/dialog_parts.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/scroll_fade.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/dialog_title_bar.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/preferences/confirmations_section.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/preferences_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/settings_dropdown.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/settings_rows.dart';

import '../helpers/app_fonts.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/focus_ring_probe.dart';
import '../helpers/test_config_dir.dart';

void main() {
  useTempConfigDir();
  setUpAll(loadAppFonts);

  // Every test runs with a desktop's focus highlight: a mouse click leaves
  // Flutter's mode on traditional there, which is what the focus rules have to
  // cope with (the test default switches to touch on a click).
  void testWidgets(String description, WidgetTesterCallback body) =>
      flutter_test.testWidgets(description, (tester) async {
        FocusManager.instance.highlightStrategy =
            FocusHighlightStrategy.alwaysTraditional;
        try {
          await body(tester);
        } finally {
          FocusManager.instance.highlightStrategy =
              FocusHighlightStrategy.automatic;
        }
      });

  // The smallest window, a little shorter: at rest the Input web cell is in
  // view, 28 px above the page's foot.
  const nearEdgeWindow = Size(800, 590);

  Key choiceKey(ConfirmGroup g, {required bool desktop}) =>
      ValueKey('confirm-${desktop ? 'desktop' : 'web'}-${g.name}');

  /// Every choice dropdown in reading order: row by row, desktop then web.
  final choiceKeys = [
    for (final g in ConfirmGroup.values) ...[
      choiceKey(g, desktop: true),
      choiceKey(g, desktop: false),
    ],
  ];

  // The app's minimum window; the dialog gets about 720 x 550 of it.
  Future<void> openPreferences(
    WidgetTester tester, {
    ThemeData? theme,
    Size size = const Size(800, 600),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          protocolServiceProvider.overrideWithValue(FakeProtocolService()),
        ],
        child: MaterialApp(
          theme: theme ?? AppTheme.darkTheme,
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) => const PreferencesDialog(),
                  ),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
  }

  Future<void> openTab(WidgetTester tester) async {
    await tester.tap(
      find.text('Confirmations').first,
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
  }

  ProviderContainer containerOf(WidgetTester tester) =>
      ProviderScope.containerOf(tester.element(find.byType(PreferencesDialog)));

  Future<void> showFully(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
  }

  /// Picks [when] in the dropdown under [key], as a user does with a mouse.
  Future<void> pick(WidgetTester tester, Key key, ConfirmWhen when) async {
    await showFully(tester, find.byKey(key));
    await tester.tap(find.byKey(key), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    await tester.tap(
      find.widgetWithText(MenuItemButton, when.label),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
  }

  ConfirmWhen valueOf(WidgetTester tester, Key key) =>
      tester.widget<SettingsDropdown<ConfirmWhen>>(find.byKey(key)).value!;

  /// The label a dropdown shows, read from what is painted.
  String shownIn(WidgetTester tester, Key key) {
    final label = valueOf(tester, key).label;
    expect(
      find.descendant(
        of: find.byKey(key),
        matching: find.text(label, findRichText: true),
      ),
      findsOneWidget,
    );
    return label;
  }

  testWidgets('the Confirmations tab sits between General and Alerts', (
    tester,
  ) async {
    expect(PreferencesSection.values.take(3), [
      PreferencesSection.general,
      PreferencesSection.confirmations,
      PreferencesSection.alerts,
    ]);
    await openPreferences(tester);
    // The section list (General is also the heading of the open tab).
    final general = tester.getTopLeft(find.text('General').first).dy;
    final confirmations = tester.getTopLeft(find.text('Confirmations')).dy;
    final alerts = tester.getTopLeft(find.text('Alerts')).dy;
    expect(general, lessThan(confirmations));
    expect(confirmations, lessThan(alerts));
    expect(find.byIcon(Icons.verified_user_outlined), findsOneWidget);

    await openTab(tester);
    // The nav item and the heading.
    expect(find.text('Confirmations'), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('it shows the defaults: desktop Never everywhere, web as today', (
    tester,
  ) async {
    await openPreferences(tester);
    await openTab(tester);

    expect(find.text('ASK BEFORE SENDING'), findsOneWidget);
    expect(find.text('DESKTOP APP'), findsOneWidget);
    expect(find.text('WEB PAGE'), findsOneWidget);
    expect(find.text('HIDDEN PROJECTORS'), findsOneWidget);
    for (final g in ConfirmGroup.values) {
      await showFully(tester, find.text(g.label));
      expect(find.text(g.label), findsOneWidget, reason: g.label);
      expect(find.text(g.hint), findsOneWidget, reason: g.hint);
    }

    const web = {
      ConfirmGroup.power: 'Always',
      ConfirmGroup.shutter: '2 or more',
      ConfirmGroup.lensHome: 'Always',
      ConfirmGroup.lensSteps: 'Never',
      ConfirmGroup.testPattern: '2 or more',
      ConfirmGroup.input: '2 or more',
      ConfirmGroup.customCommands: '2 or more',
    };
    for (final g in ConfirmGroup.values) {
      await showFully(tester, find.byKey(choiceKey(g, desktop: true)));
      expect(
        shownIn(tester, choiceKey(g, desktop: true)),
        'Never',
        reason: 'desktop ${g.name}',
      );
      expect(
        shownIn(tester, choiceKey(g, desktop: false)),
        web[g],
        reason: 'web ${g.name}',
      );
    }
    for (final line in const [
      '2 or more asks only when a command goes to more than one projector.',
      'OSC messages and scheduled tasks never ask.',
      'Lens steps and numbers sent at once ask once per selection, not on '
          'every press.',
    ]) {
      expect(find.text(line), findsOneWidget, reason: line);
    }
    expect(find.text(kHiddenProjectorsHint), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Save stores a changed choice; Cancel drops it', (tester) async {
    await openPreferences(tester);
    await openTab(tester);
    final container = containerOf(tester);

    await pick(
      tester,
      choiceKey(ConfirmGroup.power, desktop: true),
      ConfirmWhen.always,
    );
    await pick(
      tester,
      choiceKey(ConfirmGroup.lensSteps, desktop: false),
      ConfirmWhen.twoOrMore,
    );
    expect(
      valueOf(tester, choiceKey(ConfirmGroup.power, desktop: true)),
      ConfirmWhen.always,
    );
    // Not stored until Save.
    expect(
      container.read(appSettingsProvider).confirmations,
      const ConfirmationPolicy(),
    );

    await tester.tap(find.text('Cancel'), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(find.byType(PreferencesDialog), findsNothing);
    expect(
      container.read(appSettingsProvider).confirmations,
      const ConfirmationPolicy(),
    );

    // A fresh dialog starts from what is stored.
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await openTab(tester);
    expect(
      valueOf(tester, choiceKey(ConfirmGroup.power, desktop: true)),
      ConfirmWhen.never,
    );

    await pick(
      tester,
      choiceKey(ConfirmGroup.power, desktop: true),
      ConfirmWhen.always,
    );
    await pick(
      tester,
      choiceKey(ConfirmGroup.lensSteps, desktop: false),
      ConfirmWhen.twoOrMore,
    );
    await tester.tap(find.text('Save'), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(find.byType(PreferencesDialog), findsNothing);
    expect(
      container.read(appSettingsProvider).confirmations,
      const ConfirmationPolicy()
          .withDesktop(ConfirmGroup.power, ConfirmWhen.always)
          .withWeb(ConfirmGroup.lensSteps, ConfirmWhen.twoOrMore),
    );
  });

  testWidgets('the switch for hidden projectors is on by default and saves '
      'off', (tester) async {
    await openPreferences(tester);
    await openTab(tester);
    final container = containerOf(tester);
    final switchFinder = find.byType(Switch);

    await showFully(tester, switchFinder);
    expect(
      find.text('Ask when part of the selection is hidden'),
      findsOneWidget,
    );
    expect(tester.widget<Switch>(switchFinder).value, isTrue);

    await tester.tap(switchFinder, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(tester.widget<Switch>(switchFinder).value, isFalse);
    expect(
      container.read(appSettingsProvider).confirmations.askWhenHidden,
      true,
    );

    await tester.tap(find.text('Save'), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(
      container.read(appSettingsProvider).confirmations.askWhenHidden,
      isFalse,
    );
  });

  testWidgets('Panel commands has a desktop and a web control with their '
      'defaults', (tester) async {
    await openPreferences(tester);
    await openTab(tester);

    await showFully(tester, find.text('Panel commands'));
    expect(find.text('Clicked on the Panel'), findsOneWidget);
    expect(find.text('Custom commands'), findsNothing);
    expect(find.text('Desktop only'), findsNothing);
    expect(
      shownIn(tester, choiceKey(ConfirmGroup.customCommands, desktop: true)),
      'Never',
    );
    expect(
      shownIn(tester, choiceKey(ConfirmGroup.customCommands, desktop: false)),
      '2 or more',
    );
    expect(find.byType(SettingsDropdown<ConfirmWhen>), findsNWidgets(14));
  });

  testWidgets('a dropdown keeps its size when its value changes', (
    tester,
  ) async {
    await openPreferences(tester);
    await openTab(tester);

    final keys = [
      choiceKey(ConfirmGroup.power, desktop: true),
      choiceKey(ConfirmGroup.shutter, desktop: false),
    ];
    for (final key in keys) {
      await showFully(tester, find.byKey(key));
    }
    // Scrolling moves a cell, so the size is compared, and the position
    // after a change with the scroll left where it is.
    final before = {for (final k in keys) k: tester.getSize(find.byKey(k))};
    final offsets = {
      for (final k in keys) k: tester.getTopLeft(find.byKey(k)).dx,
    };
    for (final size in before.values) {
      expect(size, const Size(112, 32));
    }
    for (final when in [
      ConfirmWhen.twoOrMore,
      ConfirmWhen.always,
      ConfirmWhen.never,
    ]) {
      for (final k in keys) {
        await pick(tester, k, when);
        expect(tester.getSize(find.byKey(k)), before[k], reason: when.label);
        expect(
          tester.getTopLeft(find.byKey(k)).dx,
          offsets[k],
          reason: when.label,
        );
      }
    }

    // The longest entry fits its cell on one line with the real font.
    await pick(tester, keys.first, ConfirmWhen.twoOrMore);
    final paragraph = tester.renderObject<RenderParagraph>(
      find.descendant(
        of: find.byKey(keys.first),
        matching: find.text('2 or more', findRichText: true),
      ),
    );
    expect(paragraph.didExceedMaxLines, isFalse);
  });

  testWidgets('every row is one height', (tester) async {
    await openPreferences(tester);
    await openTab(tester);
    final heights = {
      for (final g in ConfirmGroup.values)
        g: tester
            .getSize(
              find.ancestor(
                of: find.text(g.label),
                matching: find.byType(SettingsRow),
              ),
            )
            .height,
    };
    expect(heights.values.toSet(), hasLength(1), reason: '$heights');
  });

  testWidgets('it fits the 800 x 600 window without overflow', (tester) async {
    await openPreferences(tester);
    await openTab(tester);
    expect(tester.takeException(), isNull);

    // The Dialog widget includes its insets; the card is the title bar's
    // width and runs from its top to the footer's bottom.
    final title = tester.getRect(find.byType(DialogTitleBar));
    final footer = tester.getRect(find.text('Save'));
    expect(title.width, lessThanOrEqualTo(720));
    expect(footer.bottom - title.top, lessThanOrEqualTo(550));
    expect(title.top, greaterThanOrEqualTo(0));
    expect(footer.bottom, lessThanOrEqualTo(600));

    final scroll = find.descendant(
      of: find.byType(DialogScrollBody),
      matching: find.byType(Scrollable),
    );
    final position = tester.state<ScrollableState>(scroll.first).position;
    expect(position.maxScrollExtent, greaterThan(0), reason: 'it scrolls');
    expect(position.pixels, 0);

    await tester.drag(scroll.first, const Offset(0, -2000));
    await tester.pumpAndSettle();
    expect(position.pixels, position.maxScrollExtent);
    // The last row ends inside the viewport.
    final viewport = tester.getRect(scroll.first);
    final panel = tester.getRect(find.byType(Switch));
    expect(panel.bottom, lessThanOrEqualTo(viewport.bottom));
    expect(tester.takeException(), isNull);
  });

  for (final (name, theme) in [
    ('light', AppTheme.lightTheme),
    ('dark', AppTheme.darkTheme),
  ]) {
    testWidgets('the tab builds in the $name theme without exceptions', (
      tester,
    ) async {
      await openPreferences(tester, theme: theme);
      await openTab(tester);
      await showFully(tester, find.byType(Switch));
      expect(find.byType(ConfirmationsSection), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Tab reaches every dropdown in reading order, then the switch '
      'and the footer', (tester) async {
    await openPreferences(tester);
    await openTab(tester);

    Object? focused() {
      final context = FocusManager.instance.primaryFocus?.context;
      if (context == null) return null;
      final dropdown = context
          .findAncestorWidgetOfExactType<SettingsDropdown<ConfirmWhen>>();
      if (dropdown != null) return dropdown.key;
      if (context.findAncestorWidgetOfExactType<Switch>() != null ||
          context.widget is Switch) {
        return 'switch';
      }
      return context.findAncestorWidgetOfExactType<TextButton>() != null
          ? 'Cancel'
          : context.findAncestorWidgetOfExactType<FilledButton>() != null
          ? 'Save'
          : null;
    }

    // Past the title bar and the section list.
    var guard = 0;
    while (focused() != choiceKeys.first && guard++ < 30) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
    }
    expect(focused(), choiceKeys.first);

    final order = <Object?>[focused()];
    for (var i = 0; i < choiceKeys.length + 2; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      order.add(focused());
    }
    expect(order, [...choiceKeys, 'switch', 'Cancel', 'Save']);
  });

  testWidgets('the switch wears the focus ring on Tab, none after a click', (
    tester,
  ) async {
    await openPreferences(tester);
    await openTab(tester);
    final target = find.byType(AppSwitch);
    var guard = 0;
    while (!hasFocusInside(tester, target) && guard++ < 30) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
    }
    expect(hasFocusInside(tester, target), isTrue);
    expect(shownFocusRing(tester, target), isNotNull);

    await tester.tap(find.byType(Switch), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(shownFocusRing(tester, target), isNull);
  });

  ScrollPosition pageOf(WidgetTester tester) => tester
      .state<ScrollableState>(
        find
            .descendant(
              of: find.byType(DialogScrollBody),
              matching: find.byType(Scrollable),
            )
            .first,
      )
      .position;

  testWidgets('a mouse click on a dropdown does not scroll the page', (
    tester,
  ) async {
    await openPreferences(tester, size: nearEdgeWindow);
    await openTab(tester);
    final page = pageOf(tester);
    expect(page.pixels, 0);
    final key = choiceKey(ConfirmGroup.input, desktop: false);
    final viewport = tester.getRect(find.byType(DialogScrollBody));
    // Fully in view, but inside the band a keyboard focus would clear.
    final gap = viewport.bottom - tester.getRect(find.byKey(key)).bottom;
    expect(gap, inExclusiveRange(0, 35));

    await tester.tap(find.byKey(key), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(find.byType(MenuItemButton), findsNWidgets(3));
    expect(page.pixels, 0);
  });

  /// Whether the cell under [key] wears its 2 px focus border.
  bool borderShown(WidgetTester tester, Key key) =>
      tester
          .widget<AnimatedContainer>(
            find.descendant(
              of: find.byKey(key),
              matching: find.byType(AnimatedContainer),
            ),
          )
          .foregroundDecoration !=
      null;

  testWidgets('the dropdown shows no focus border after a mouse pick', (
    tester,
  ) async {
    await openPreferences(tester);
    await openTab(tester);
    final key = choiceKey(ConfirmGroup.lensSteps, desktop: true);
    expect(borderShown(tester, key), isFalse);

    await tester.tap(find.byKey(key), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(borderShown(tester, key), isTrue, reason: 'open');
    await tester.tap(
      find.widgetWithText(MenuItemButton, ConfirmWhen.always.label),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    expect(valueOf(tester, key), ConfirmWhen.always);
    // The focus is on the cell, but the mouse put it there.
    expect(
      FocusManager.instance.primaryFocus?.context
          ?.findAncestorWidgetOfExactType<SettingsDropdown<ConfirmWhen>>()
          ?.key,
      key,
    );
    expect(borderShown(tester, key), isFalse);

    // A key press now brings it in.
    await tester.sendKeyEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    expect(borderShown(tester, key), isTrue);
  });

  testWidgets('the dropdown shows its focus border after Tab', (tester) async {
    await openPreferences(tester);
    await openTab(tester);
    final key = choiceKeys.first;
    while (FocusManager.instance.primaryFocus?.context
            ?.findAncestorWidgetOfExactType<SettingsDropdown<ConfirmWhen>>()
            ?.key !=
        key) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
    }
    expect(borderShown(tester, key), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    expect(borderShown(tester, key), isFalse);
  });

  testWidgets('holding Escape on an open menu closes only the menu', (
    tester,
  ) async {
    await openPreferences(tester);
    await openTab(tester);
    final key = choiceKey(ConfirmGroup.power, desktop: true);
    await tester.tap(find.byKey(key), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(find.byType(MenuItemButton), findsNWidgets(3));

    await tester.sendKeyDownEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(MenuItemButton), findsNothing);
    expect(find.byType(PreferencesDialog), findsOneWidget);

    for (var i = 0; i < 3; i++) {
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
    }
    expect(find.byType(PreferencesDialog), findsOneWidget);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(PreferencesDialog), findsOneWidget);

    // A new press closes it.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(PreferencesDialog), findsNothing);
  });

  Future<void> openSection(WidgetTester tester, PreferencesSection s) async {
    // The section list comes before the page, so its label is the first.
    await tester.tap(find.text(s.label).first, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
  }

  testWidgets('a tab that fits shows no fade or scrollbar', (tester) async {
    await openPreferences(tester, size: const Size(1280, 800));
    await openSection(tester, PreferencesSection.osc);
    final page = pageOf(tester);
    // The page scrolls, but only by its own bottom padding.
    expect(page.maxScrollExtent, inExclusiveRange(0, 24));
    expect(tester.state<ScrollFadeState>(find.byType(ScrollFade)).faded, (
      top: false,
      bottom: false,
    ));
    expect(
      tester.widget<AppScrollbar>(find.byType(AppScrollbar)).thumbVisibility,
      isFalse,
    );
    expect(find.text('Target port'), findsOneWidget);
  });

  testWidgets('a fade or a scrollbar shows only when more than padding is '
      'out of view', (tester) async {
    for (final size in const [Size(1280, 800), Size(800, 600)]) {
      await openPreferences(tester, size: size);
      for (final section in PreferencesSection.values) {
        await openSection(tester, section);
        final page = pageOf(tester);
        final fade = tester.state<ScrollFadeState>(find.byType(ScrollFade));
        final thumb = tester
            .widget<AppScrollbar>(find.byType(AppScrollbar))
            .thumbVisibility;
        final hidden = page.maxScrollExtent - page.pixels;
        final reason = '${section.name} at $size';
        expect(fade.faded.bottom, hidden > 24, reason: reason);
        expect(fade.faded.top, isFalse, reason: reason);
        expect(thumb, page.maxScrollExtent > 24, reason: reason);
      }
      // Back to a fresh dialog for the next size.
      await tester.tap(find.text('Cancel'), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
    }
  });

  testWidgets('Shift+Tab back to the first row shows the column titles', (
    tester,
  ) async {
    await openPreferences(tester);
    await openTab(tester);
    final page = pageOf(tester);
    Key? focusedCell() => FocusManager.instance.primaryFocus?.context
        ?.findAncestorWidgetOfExactType<SettingsDropdown<ConfirmWhen>>()
        ?.key;
    Future<void> tab({bool back = false}) async {
      if (back) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      if (back) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pumpAndSettle();
    }

    // Forward to the last cell, which scrolls the page down.
    final last = choiceKeys.last;
    for (var i = 0; i < 40 && focusedCell() != last; i++) {
      await tab();
    }
    expect(focusedCell(), last);
    expect(page.pixels, greaterThan(0));

    for (var i = 0; i < 40 && focusedCell() != choiceKeys.first; i++) {
      await tab(back: true);
    }
    expect(focusedCell(), choiceKeys.first);
    // The titles that name the cell are in view, clear of the top fade.
    final viewport = tester.getRect(find.byType(DialogScrollBody));
    for (final title in ['DESKTOP APP', 'WEB PAGE']) {
      expect(
        tester.getTopLeft(find.text(title)).dy,
        greaterThanOrEqualTo(viewport.top + ScrollFade.defaultExtent),
        reason: title,
      );
    }
    // Only the heading is left above, so the page is at the top and the
    // heading is whole, not cut by the fade.
    expect(page.pixels, 0);
    final heading = tester.getRect(find.text('Confirmations').last);
    expect(heading.top, greaterThanOrEqualTo(viewport.top));
  });

  testWidgets('Tab onto a dropdown near the edge still scrolls it clear', (
    tester,
  ) async {
    await openPreferences(tester, size: nearEdgeWindow);
    await openTab(tester);
    final page = pageOf(tester);
    final key = choiceKey(ConfirmGroup.input, desktop: false);
    while (FocusManager.instance.primaryFocus?.context
            ?.findAncestorWidgetOfExactType<SettingsDropdown<ConfirmWhen>>()
            ?.key !=
        key) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
    }
    expect(page.pixels, greaterThan(0));
    final viewport = tester.getRect(find.byType(DialogScrollBody));
    expect(
      viewport.bottom - tester.getRect(find.byKey(key)).bottom,
      greaterThanOrEqualTo(24),
    );
  });

  testWidgets('a dropdown opens with Enter, Escape closes it and leaves '
      'Preferences open', (tester) async {
    await openPreferences(tester);
    await openTab(tester);
    final key = choiceKey(ConfirmGroup.power, desktop: true);

    while (FocusManager.instance.primaryFocus?.context
            ?.findAncestorWidgetOfExactType<SettingsDropdown<ConfirmWhen>>()
            ?.key !=
        key) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.byType(MenuItemButton), findsNWidgets(3));

    // The menu opens on the current value; arrows move from there.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.byType(MenuItemButton), findsNothing);
    expect(valueOf(tester, key), ConfirmWhen.twoOrMore);

    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    expect(find.byType(MenuItemButton), findsNWidgets(3));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(MenuItemButton), findsNothing);
    expect(find.byType(PreferencesDialog), findsOneWidget);
    expect(valueOf(tester, key), ConfirmWhen.twoOrMore);
    // Focus came back to the dropdown, so the next Escape is not lost.
    expect(
      FocusManager.instance.primaryFocus?.context
          ?.findAncestorWidgetOfExactType<SettingsDropdown<ConfirmWhen>>()
          ?.key,
      key,
    );
  });
}
