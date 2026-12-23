import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/services/panasonic_protocol_service.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/command_panel.dart';
import 'package:projector_grid/features/workspace/presentation/providers/command_panel_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/selection_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/app_dropdown.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/control_bar.dart';

import '../helpers/app_fonts.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/provider_harness.dart';
import '../helpers/test_config_dir.dart';

const _long = 'Cross Hatch Magenta';

Finder _editable(Finder dropdown) =>
    find.descendant(of: dropdown, matching: find.byType(EditableText));

/// The ellipsis overlay: a one-line [Text] that ends in an ellipsis.
Finder _overlay(Finder dropdown) => find.descendant(
  of: dropdown,
  matching: find.byWidgetPredicate(
    (w) => w is Text && w.overflow == TextOverflow.ellipsis && w.maxLines == 1,
  ),
);

bool _exceeds(WidgetTester tester, Finder overlay) {
  final render = tester.renderObject<RenderParagraph>(
    find.descendant(of: overlay, matching: find.byType(RichText)).first,
  );
  return render.didExceedMaxLines;
}

void main() {
  setUpAll(loadAppFonts);
  useTempConfigDir();

  late FakeProtocolService fake;

  setUp(() {
    fake = FakeProtocolService()
      ..pollResults['10.0.0.1'] = (ProbeResult.online, telemetry());
  });

  Future<void> pumpBar(
    WidgetTester tester, {
    required ThemeData theme,
    Size size = const Size(1280, 800),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [protocolServiceProvider.overrideWithValue(fake)],
        child: MaterialApp(
          theme: theme,
          home: const Scaffold(
            body: Row(
              children: [
                Expanded(child: SizedBox()),
                ControlBar(),
              ],
            ),
          ),
        ),
      ),
    );
    final container = ProviderScope.containerOf(
      tester.element(find.byType(ControlBar)),
    );
    container.listen(workspaceProvider, (_, _) {});
    container.listen(selectionProvider, (_, _) {});
    container.read(workspaceProvider.notifier).setNodes([node('1')]);
    container.read(selectionProvider.notifier).set({'1'});
    await tester.pumpAndSettle();
  }

  Finder patternDropdown() => find.byType(AppDropdown<String>).last;

  Future<void> pick(WidgetTester tester, Finder dropdown, String label) async {
    await tester.ensureVisible(dropdown);
    await tester.pumpAndSettle();
    await tester.tap(dropdown, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    final row = find.widgetWithText(MenuItemButton, label);
    await tester.ensureVisible(row.last);
    await tester.pumpAndSettle();
    await tester.tap(row.last, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
  }

  final themes = {'dark': AppTheme.darkTheme, 'light': AppTheme.lightTheme};
  final sizes = {
    '1280 x 800': const Size(1280, 800),
    '800 x 600': const Size(800, 600),
  };

  for (final themeEntry in themes.entries) {
    for (final sizeEntry in sizes.entries) {
      testWidgets('a long test pattern name ends in an ellipsis '
          '(${themeEntry.key}, ${sizeEntry.key})', (tester) async {
        await pumpBar(tester, theme: themeEntry.value, size: sizeEntry.value);
        await pick(tester, patternDropdown(), _long);

        final overlay = _overlay(patternDropdown());
        expect(overlay, findsOneWidget);
        expect(tester.widget<Text>(overlay).data, _long);
        expect(_exceeds(tester, overlay), isTrue);

        // The overlay sits exactly where the field's text does, so nothing
        // paints under the arrow.
        final field = tester.getRect(_editable(patternDropdown()));
        final text = tester.getRect(overlay);
        expect(text.right, lessThanOrEqualTo(field.right));
        expect(text.left, field.left);
        final arrow = tester.getRect(find.byIcon(Icons.expand_more).last);
        expect(text.right, lessThanOrEqualTo(arrow.left));

        // The field's own text is hidden under it.
        final style = tester
            .widget<EditableText>(_editable(patternDropdown()))
            .style;
        expect(style.color, Colors.transparent);
      });
    }
  }

  testWidgets('values that fit keep the field text and rect', (tester) async {
    await pumpBar(tester, theme: AppTheme.darkTheme);
    final field = patternDropdown();
    final inputField = find.byType(AppDropdown<String>).first;

    // The value's rect from the field's own top left corner, which does not
    // depend on how far the bar is scrolled.
    Rect inside(Finder dropdown) {
      final f = tester.getRect(dropdown);
      return tester.getRect(_editable(dropdown)).shift(-f.topLeft);
    }

    // Recorded on the base (no overlay existed, the field drew the text).
    expect(_overlay(field), findsNothing);
    expect(_overlay(inputField), findsNothing);
    expect(inside(field).left, 44);
    expect(inside(field).top, 7.5);
    expect(inside(field).height, 21);
    expect(inside(inputField).left, 18);
    expect(inside(inputField).top, 7.5);

    await pick(tester, field, 'White');
    await pick(tester, inputField, 'HDMI 1');
    expect(_overlay(field), findsNothing);
    expect(_overlay(inputField), findsNothing);
    expect(inside(field).topLeft, const Offset(44, 7.5));
    expect(inside(inputField).topLeft, const Offset(18, 7.5));
    expect(tester.getSize(field), const Size(222.69878768920898, 36));
    expect(tester.getSize(inputField), const Size(222.69878768920898, 36));
    // The colour the overlay borrows is the one the field draws.
    expect(
      tester.widget<EditableText>(_editable(field)).style.color,
      AppText.of(tester.element(field)).primary,
    );
  });

  testWidgets('the field and the open list keep their rects', (tester) async {
    await pumpBar(tester, theme: AppTheme.darkTheme);
    await tester.ensureVisible(patternDropdown());
    await tester.pumpAndSettle();
    final fieldBefore = tester.getRect(patternDropdown());

    Future<Rect> openFirstRow() async {
      await tester.tap(patternDropdown(), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      // The list's own box: the rows inside it scroll to the picked one.
      final row = tester.getRect(
        find
            .ancestor(
              of: find.byType(MenuItemButton).first,
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.tapAt(const Offset(5, 5), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      return row;
    }

    final rowBefore = await openFirstRow();
    await pick(tester, patternDropdown(), _long);
    expect(tester.getRect(patternDropdown()), fieldBefore);
    expect(await openFirstRow(), rowBefore);
    expect(tester.getRect(patternDropdown()), fieldBefore);
  });

  testWidgets('a disabled dropdown ends a long value in an ellipsis too', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: const Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 150,
              child: AppDropdown<String>(
                items: [AppDropdownItem(value: 'a', label: _long)],
                value: 'a',
                onChanged: null,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final overlay = _overlay(find.byType(AppDropdown<String>));
    expect(overlay, findsOneWidget);
    expect(_exceeds(tester, overlay), isTrue);
    expect(
      tester.widget<Text>(overlay).style!.color,
      AppText.of(tester.element(overlay)).disabled,
    );
  });

  testWidgets('keyboard type-ahead still picks by the label', (tester) async {
    String? picked;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 150,
              child: StatefulBuilder(
                builder: (context, setState) => AppDropdown<String>(
                  items: const [
                    AppDropdownItem(value: 'w', label: 'White'),
                    AppDropdownItem(value: 'c', label: _long),
                  ],
                  value: picked ?? 'w',
                  onChanged: (v) => setState(() => picked = v),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(picked, 'c');
    expect(_overlay(find.byType(AppDropdown<String>)), findsOneWidget);
  });

  /// The overlay sits where the field's own text does: same left, same
  /// vertical centre, and it ends no further right.
  void expectOverlayOnFieldText(WidgetTester tester, Finder dropdown) {
    final field = tester.getRect(_editable(dropdown));
    final text = tester.getRect(_overlay(dropdown));
    expect(text.left, closeTo(field.left, 0.01));
    expect(text.right, lessThanOrEqualTo(field.right + 0.01));
    expect(text.center.dy, closeTo(field.center.dy, 0.01));
  }

  testWidgets('the overlay rect matches the field text rect, with a picture', (
    tester,
  ) async {
    await pumpBar(tester, theme: AppTheme.darkTheme);
    await pick(tester, patternDropdown(), _long);
    expectOverlayOnFieldText(tester, patternDropdown());
  });

  for (final width in [150.0, 222.0]) {
    testWidgets('the overlay rect matches the field text rect, no picture, '
        '$width px', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: width,
                child: const AppDropdown<String>(
                  items: [
                    AppDropdownItem(
                      value: 'a',
                      label: 'A rather long value that never fits',
                    ),
                  ],
                  value: 'a',
                  onChanged: null,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expectOverlayOnFieldText(tester, find.byType(AppDropdown<String>));
    });
  }

  testWidgets('a picked long value shows its ellipsis in the first frame', (
    tester,
  ) async {
    await pumpBar(tester, theme: AppTheme.darkTheme);
    await tester.ensureVisible(patternDropdown());
    await tester.pumpAndSettle();
    await tester.tap(patternDropdown(), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    final row = find.widgetWithText(MenuItemButton, _long);
    await tester.ensureVisible(row.last);
    await tester.pumpAndSettle();
    await tester.tap(row.last, kind: PointerDeviceKind.mouse);
    // One frame at a time until the dropdown is given the new value (the
    // list's own close animation comes first): the very frame that has it
    // already draws the ellipsis.
    final before = tester.widget<AppDropdown<String>>(patternDropdown()).value;
    var frames = 0;
    while (tester.widget<AppDropdown<String>>(patternDropdown()).value ==
            before &&
        frames++ < 10) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(frames, lessThan(10));
    expect(_overlay(patternDropdown()), findsOneWidget);
    expect(
      tester.widget<EditableText>(_editable(patternDropdown())).style.color,
      Colors.transparent,
    );
  });

  /// The width of the field's text as the field itself styles it.
  double textWidth(WidgetTester tester, Finder dropdown) {
    final editable = tester.widget<EditableText>(_editable(dropdown));
    final painter = TextPainter(
      text: TextSpan(text: editable.controller.text, style: editable.style),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width;
  }

  /// Where the value starts, where the arrow ends and how far its button
  /// reaches, all from the field's edges.
  (double, double, double, double) insets(
    WidgetTester tester,
    Finder dropdown,
  ) {
    final field = tester.getRect(dropdown);
    final icon = find.descendant(
      of: dropdown,
      matching: find.byIcon(Icons.expand_more),
    );
    final button = tester.getRect(
      find.ancestor(of: icon, matching: find.byType(IconButton)),
    );
    return (
      tester.getRect(_editable(dropdown)).left - field.left,
      field.right - tester.getRect(icon).right,
      field.right - button.right,
      button.width,
    );
  }

  testWidgets('the longest lens throw type is whole on a panel card', (
    tester,
  ) async {
    await pumpBar(tester, theme: AppTheme.darkTheme);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(ControlBar)),
    );
    container.listen(commandPanelProvider, (_, _) {});
    // The pick the panel remembers shows while not one projector is selected.
    container.read(selectionProvider.notifier).clear();
    container
        .read(commandPanelProvider.notifier)
        .edit(
          (_) => const CommandPanel(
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
                        id: 'throw',
                        entry: 'lens-throw-type',
                        pick: 'ultra-short-throw-zoom',
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        );
    await tester.tap(find.text('Panel'), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();

    final dropdown = find.descendant(
      of: find.byKey(const ValueKey('panel-choice-throw')),
      matching: find.byType(AppDropdown<String>),
    );
    expect(_overlay(dropdown), findsNothing);
    expect(
      tester.widget<EditableText>(_editable(dropdown)).controller.text,
      'Ultra short throw zoom',
    );
    expect(
      tester.getSize(_editable(dropdown)).width,
      greaterThanOrEqualTo(textWidth(tester, dropdown)),
    );
    expect(insets(tester, dropdown), (18, 12, 4, 36));
  });

  for (final (inset, start, name) in [
    (fieldDropdownValueInset, 16.0, 'field'),
    (pillDropdownValueInset, 18.0, 'pill'),
  ]) {
    testWidgets('a $name dropdown ends a value in an ellipsis when it is wider '
        'than the text box, and not before', (tester) async {
      Future<Finder> pumpAt(double width) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.darkTheme,
            home: Scaffold(
              body: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: width,
                  child: AppDropdown<String>(
                    valueInset: inset,
                    items: const [
                      AppDropdownItem(
                        value: 'a',
                        label: 'Ultra short throw zoom lens',
                      ),
                    ],
                    value: 'a',
                    onChanged: (_) {},
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        return find.byType(AppDropdown<String>);
      }

      var dropdown = await pumpAt(400);
      final text = textWidth(tester, dropdown);
      // The start of the value and the 48 px the arrow takes beside it.
      final around = start + 48;

      dropdown = await pumpAt(text + around + 0.5);
      expect(_overlay(dropdown), findsNothing);
      expect(
        tester.getSize(_editable(dropdown)).width,
        greaterThanOrEqualTo(text),
      );

      dropdown = await pumpAt(text + around - 0.5);
      expect(_exceeds(tester, _overlay(dropdown)), isTrue);
      expect(
        tester.getRect(_overlay(dropdown)).right,
        lessThanOrEqualTo(tester.getRect(_editable(dropdown)).right + 0.01),
      );
      expect(insets(tester, dropdown), (start, 12, 4, 36));
    });
  }

  for (final (mode, theme) in [
    ('dark', AppTheme.darkTheme),
    ('light', AppTheme.lightTheme),
  ]) {
    testWidgets('a dropdown that is off paints its value once, in the disabled '
        'colour, $mode', (tester) async {
      const long = 'Ultra short throw zoom lens';
      const items = <String, AppDropdownItem<String>>{
        'ellipsis': AppDropdownItem(value: 'a', label: long),
        'picture': AppDropdownItem(
          value: 'a',
          label: long,
          leading: SizedBox(width: 20, height: 12),
          leadingWidth: 20,
        ),
        'detail': AppDropdownItem(value: 'a', label: long, detail: '10.0.0.1'),
        'prefix': AppDropdownItem(
          value: 'a',
          label: 'Page: Show',
          fieldPrefix: 'Page: ',
        ),
        'short': AppDropdownItem(value: 'a', label: 'Short'),
      };
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: Scaffold(
            body: Column(
              children: [
                for (final entry in items.entries)
                  SizedBox(
                    key: ValueKey(entry.key),
                    width: 222,
                    child: AppDropdown<String>(
                      items: [entry.value],
                      value: 'a',
                      onChanged: null,
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      for (final name in items.keys) {
        final dropdown = find.byKey(ValueKey(name));
        final off = AppText.of(tester.element(dropdown)).disabled;
        final field = tester.widget<EditableText>(_editable(dropdown));
        final drawn = tester
            .widgetList<Text>(
              find.descendant(
                of: find.descendant(
                  of: dropdown,
                  matching: find.byType(Positioned),
                ),
                matching: find.byType(Text),
              ),
            )
            .toList();
        if (name == 'short') {
          expect(drawn, isEmpty);
          expect(field.style.color!.a, greaterThan(0));
          continue;
        }
        expect(field.style.color!.a, 0, reason: name);
        final colors = <Color?>[];
        for (final text in drawn) {
          if (text.textSpan case final span?) {
            span.visitChildren((s) {
              colors.add(s.style?.color);
              return true;
            });
          } else {
            colors.add(text.style?.color);
          }
        }
        expect(colors, isNotEmpty, reason: name);
        expect(colors.whereType<Color>().toSet(), {off}, reason: name);
      }
    });
  }

  testWidgets('a window resize flips the ellipsis in the same frame', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: Builder(
              builder: (context) => SizedBox(
                width: MediaQuery.sizeOf(context).width * 0.25,
                child: const AppDropdown<String>(
                  items: [AppDropdownItem(value: 'a', label: _long)],
                  value: 'a',
                  onChanged: null,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final dropdown = find.byType(AppDropdown<String>);
    expect(_overlay(dropdown), findsNothing);

    tester.view.physicalSize = const Size(800, 600);
    await tester.pump();
    expect(_overlay(dropdown), findsOneWidget);

    tester.view.physicalSize = const Size(1280, 800);
    await tester.pump();
    expect(_overlay(dropdown), findsNothing);
  });
}
