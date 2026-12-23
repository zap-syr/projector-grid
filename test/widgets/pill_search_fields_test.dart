import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/monitoring_search_hint.dart';
import 'package:projector_grid/features/workspace/domain/scheduled_commands.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/dialog_parts.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/event_log_panel.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/keyboard_shortcuts_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/scheduled_tasks/command_picker.dart';

import '../helpers/app_fonts.dart';
import '../helpers/app_harness.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/provider_harness.dart';
import '../helpers/test_config_dir.dart';

/// On a square form field the 18 px icon is centred in a 40 px slot and the
/// placeholder starts 44 px in (the slot and 4 px of padding).
const _squareIconCentre = 20.0;
const _squareTextInset = 44.0;

/// A pill's 44 px slot: the icon 2 px further in, the text 4 px.
const _pillIconCentre = 22.0;
const _pillTextInset = 48.0;

/// Where the parts of a search field sit and how its border is drawn.
class _Probe {
  _Probe(WidgetTester tester, Finder field, this.hint)
    : rect = tester.getRect(field),
      iconCentre = tester.getCenter(
        find.descendant(of: field, matching: find.byIcon(Icons.search)),
      ),
      hintLeft = tester
          .getTopLeft(find.descendant(of: field, matching: find.text(hint)))
          .dx,
      textLeft = tester
          .getTopLeft(
            find.descendant(of: field, matching: find.byType(EditableText)),
          )
          .dx,
      textWidth = tester
          .getSize(
            find.descendant(of: field, matching: find.byType(EditableText)),
          )
          .width,
      hintNeed = tester
          .renderObject<RenderParagraph>(
            find.descendant(of: field, matching: find.text(hint)),
          )
          .getMaxIntrinsicWidth(double.infinity),
      decoration = tester
          .widget<InputDecorator>(
            find.descendant(of: field, matching: find.byType(InputDecorator)),
          )
          .decoration;

  final String hint;
  final Rect rect;
  final Offset iconCentre;
  final double hintLeft;
  final double textLeft;

  /// The room the field gives its text, and the width its placeholder needs.
  final double textWidth;
  final double hintNeed;
  final InputDecoration decoration;

  /// The radius of every border state the field draws.
  Set<double> get radii => {
    for (final b in [
      decoration.enabledBorder,
      decoration.focusedBorder,
      decoration.border,
    ])
      (b! as OutlineInputBorder).borderRadius.topLeft.x,
  };

  double get iconMinWidth => decoration.prefixIconConstraints!.minWidth;

  /// The look of a pill search field: the radius 20 in every border state,
  /// the 44 px icon slot, the icon 2 px and the text 4 px further in than on
  /// a square field. [rect] is the field's rect on the base, which a pill
  /// keeps.
  void expectPill(Rect rect) {
    for (final (name, actual, wanted) in [
      ('left', this.rect.left, rect.left),
      ('top', this.rect.top, rect.top),
      ('right', this.rect.right, rect.right),
      ('bottom', this.rect.bottom, rect.bottom),
    ]) {
      expect(
        actual,
        closeTo(wanted, 0.01),
        reason: 'the field keeps its $name edge',
      );
    }
    expect(radii, {20.0}, reason: 'every border state is a pill');
    expect(iconMinWidth, 44);
    expect(iconCentre.dx, closeTo(rect.left + _pillIconCentre, 0.01));
    expect(iconCentre.dy, closeTo(rect.center.dy, 0.01));
    expect(hintLeft, closeTo(rect.left + _pillTextInset, 0.01));
    expect(textLeft, hintLeft, reason: 'typed text starts where the hint does');
  }
}

void main() {
  useTempConfigDir();

  setUpAll(loadAppFonts);

  Future<void> useWindow(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
  }

  Future<void> showMonitoring(WidgetTester tester, [Size? size]) async {
    await pumpApp(tester, FakeProtocolService());
    final c = appContainer(tester);
    c.read(workspaceProvider.notifier).setNodes([node('1'), node('2')]);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit2);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    if (size != null) {
      tester.view.physicalSize = size;
      await tester.pumpAndSettle();
    }
  }

  Future<void> showEventLog(WidgetTester tester, Size size) async {
    await useWindow(tester, size);
    final container = makeContainer(FakeProtocolService());
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          home: Scaffold(
            body: Column(
              children: [
                const Spacer(),
                EventLogPanel(maxHeight: size.height - 150),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> showShortcuts(WidgetTester tester, Size size) async {
    await useWindow(tester, size);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: const Scaffold(body: KeyboardShortcutsDialog()),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> showPicker(WidgetTester tester) async {
    await useWindow(tester, const Size(1280, 900));
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 700,
              child: CommandPicker(
                catalog: builtInScheduledCommands,
                models: const [],
                selected: null,
                onlySupported: true,
                onOnlySupported: (_) {},
                onPick: (_) {},
                onCommandString: () {},
                onClose: () {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  final monitoring = find.byKey(const ValueKey('monitoring-search'));
  final eventLog = find.byKey(const ValueKey('event-log-search'));
  final shortcuts = find.byType(TextField);
  final picker = find.byKey(const ValueKey('command-search'));

  group('Monitoring search', () {
    testWidgets('is a pill at 1920 x 1080', (tester) async {
      await showMonitoring(tester);
      _Probe(tester, monitoring, 'Search IP, model, serial').expectPill(
        // The rect the clear button test records on the base.
        const Rect.fromLTRB(16, 135.5, 276, 175.5),
      );
    });

    testWidgets('keeps its placeholder uncut at 800 x 600', (tester) async {
      await showMonitoring(tester, const Size(800, 600));
      final p = _Probe(tester, monitoring, 'Search');
      // The base's rect, 198.25 px wide.
      p.expectPill(const Rect.fromLTRB(16, 135.5, 214.2521, 175.5));
      // The compact step uses the short hint. Room left after the 4 px the
      // pill takes: 54.96 px (58.96 on the base).
      expect(p.textWidth - p.hintNeed, closeTo(54.96, 0.01));
    });

    testWidgets('keeps its placeholder uncut with a quick filter on', (
      tester,
    ) async {
      await showMonitoring(tester, const Size(800, 600));
      await tester.tap(
        find.byKey(const ValueKey('monitoring-filter-online')),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();
      // The shown count takes room in the field's end.
      expect(
        find.byKey(const ValueKey('monitoring-shown-count')),
        findsOneWidget,
      );
      final p = _Probe(tester, monitoring, 'Search');
      // 63.10 px of room for the 47.30 px hint (67.10 on the base).
      expect(p.textWidth, closeTo(63.10, 0.01));
      expect(p.textWidth, greaterThanOrEqualTo(p.hintNeed));
    });

    // The bar's steps promise the search only 160 px (icon filters) or 220
    // px (names), which the long hint does not fit; the hint is chosen by
    // the room the field has, whatever the step.
    for (final quick in [false, true]) {
      testWidgets('the placeholder is never cut from 800 to 1920 px wide'
          '${quick ? ', with a quick filter on' : ''}', (tester) async {
        await showMonitoring(tester, const Size(800, 600));
        if (quick) {
          await tester.tap(
            find.byKey(const ValueKey('monitoring-filter-online')),
            kind: PointerDeviceKind.mouse,
          );
          await tester.pumpAndSettle();
        }
        final hints = find.descendant(
          of: monitoring,
          matching: find.byWidgetPredicate(
            (w) =>
                w is Text &&
                (w.data == monitoringSearchHintLong ||
                    w.data == monitoringSearchHintShort),
          ),
        );
        final used = <String>{};
        final cut = <double>[];
        for (var w = 800.0; w <= 1920; w += 2) {
          tester.view.physicalSize = Size(w, 600);
          await tester.pump();
          expect(hints, findsOneWidget, reason: 'at $w');
          final shown = tester.widget<Text>(hints).data!;
          used.add(shown);
          final paragraph = tester.renderObject<RenderParagraph>(hints);
          if (paragraph.didExceedMaxLines) {
            cut.add(w);
            // The long hint is only ever chosen when it fits.
            expect(shown, monitoringSearchHintShort, reason: 'at $w');
          }
        }
        // With a quick filter the "n of m" count takes 35 px of the field;
        // the icon filters step waits until the short hint (47.3 px) fits
        // beside it, so it is never cut.
        expect(cut, isEmpty);
        // The 260 px field never has 158 px of room beside the count.
        expect(used, {
          if (!quick) monitoringSearchHintLong,
          monitoringSearchHintShort,
        });
      });
    }
  });

  test(
    'the long hint is chosen only when it fits, then the short, then none',
    () {
      String hint(double room) => monitoringSearchHint(
        textRoom: room,
        longWidth: 158.2,
        shortWidth: 47.3,
      );
      expect(hint(158.3), monitoringSearchHintLong);
      expect(hint(158.2), monitoringSearchHintLong);
      expect(hint(158.1), monitoringSearchHintShort);
      expect(hint(47.3), monitoringSearchHintShort);
      expect(hint(47.2), isEmpty);
    },
  );

  group('Event log search', () {
    // The rects below are the base's, measured with the app fonts.
    testWidgets('is a pill at 1600 x 900', (tester) async {
      await showEventLog(tester, const Size(1600, 900));
      _Probe(
        tester,
        eventLog,
        'Search log',
      ).expectPill(const Rect.fromLTRB(1161, 673.5, 1365, 713.5));
    });

    testWidgets('is a pill at 800 x 600 (the narrow header)', (tester) async {
      await showEventLog(tester, const Size(800, 600));
      // The narrow header has no room for "Search log" (72.17 px needed, 72
      // px of room with the pill), so it says "Search".
      final p = _Probe(tester, eventLog, 'Search');
      p.expectPill(const Rect.fromLTRB(411, 373.5, 571, 413.5));
      expect(p.textWidth - p.hintNeed, closeTo(24.70, 0.01));
      expect(find.text('Search log'), findsNothing);
    });
  });

  group('Keyboard Shortcuts search', () {
    testWidgets('is a pill at 1600 x 1000', (tester) async {
      await showShortcuts(tester, const Size(1600, 1000));
      _Probe(
        tester,
        shortcuts,
        'Search shortcuts',
      ).expectPill(const Rect.fromLTRB(394, 241, 1206, 281));
    });

    testWidgets('is a pill at 800 x 600', (tester) async {
      await showShortcuts(tester, const Size(800, 600));
      _Probe(
        tester,
        shortcuts,
        'Search shortcuts',
      ).expectPill(const Rect.fromLTRB(64, 105, 736, 145));
    });

    testWidgets('the clear button is concentric with the pill end', (
      tester,
    ) async {
      await showShortcuts(tester, const Size(1600, 1000));
      final field = tester.getRect(shortcuts);
      Rect countRect() => tester.getRect(
        find.descendant(
          of: shortcuts,
          matching: find.textContaining(RegExp(r'^\d+ (shortcuts|of \d+)$')),
        ),
      );
      // The count sits left of the clear button's 32 px slot and a 4 px gap.
      expect(countRect().right, closeTo(field.right - 20 - 16 - 4, 0.01));
      final textLeft = tester
          .getTopLeft(
            find.descendant(of: shortcuts, matching: find.byType(EditableText)),
          )
          .dx;
      await tester.enterText(shortcuts, 'ctrl');
      await tester.pumpAndSettle();
      final clear = tester.getRect(find.byType(FieldSlotButton));
      expect(field.right - clear.center.dx, closeTo(20, 0.01));
      expect(clear.center.dy, closeTo(field.center.dy, 0.01));
      expect(countRect().right, closeTo(field.right - 20 - 16 - 4, 0.01));
      expect(tester.getRect(shortcuts), field, reason: 'the rect stays');
      expect(
        tester
            .getTopLeft(
              find.descendant(
                of: shortcuts,
                matching: find.byType(EditableText),
              ),
            )
            .dx,
        textLeft,
        reason: 'the text starts where it did',
      );
    });
  });

  group('Command picker search', () {
    testWidgets('is a pill', (tester) async {
      await showPicker(tester);
      final p = _Probe(tester, picker, 'Search commands');
      // The picker's 10 px padding inside a 700 px card with a 1 px border.
      p.expectPill(const Rect.fromLTRB(11, 11, 689, 51));
    });
  });

  group('a form field', () {
    testWidgets('keeps its radius 10, 44 px text inset and 40 px icon slot', (
      tester,
    ) async {
      await useWindow(tester, const Size(800, 600));
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 300,
                child: Builder(
                  builder: (context) => TextField(
                    key: const ValueKey('form'),
                    style: plainFieldStyle,
                    decoration: dialogFieldDecoration(
                      context,
                      hintText: 'Name',
                      prefixIcon: Icons.search,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      final p = _Probe(tester, find.byKey(const ValueKey('form')), 'Name');
      expect(p.radii, {10.0});
      expect(p.iconMinWidth, 40);
      expect(p.rect.height, 40);
      expect(p.iconCentre.dx - p.rect.left, _squareIconCentre);
      expect(p.hintLeft - p.rect.left, _squareTextInset);
    });
  });
}
