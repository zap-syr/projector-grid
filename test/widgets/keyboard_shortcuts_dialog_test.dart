import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/keyboard_shortcuts.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/key_caps.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/keyboard_shortcuts_dialog.dart';

import '../helpers/app_fonts.dart';

void main() {
  Future<void> pumpDialog(
    WidgetTester tester,
    Size size, {
    ThemeData? theme,
    double textScale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        // A new dialog each time, with the labels of the platform of now.
        key: UniqueKey(),
        theme: theme ?? AppTheme.darkTheme,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: const Scaffold(body: KeyboardShortcutsDialog()),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('lays out in the minimum window and a large one', (tester) async {
    for (final size in const [Size(800, 600), Size(1600, 1000)]) {
      await pumpDialog(tester, size);
      expect(find.text('41 shortcuts'), findsOneWidget);
      expect(find.text('Project and edit'), findsOneWidget);
      expect(find.text('Selection'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('a key combination sits on one line, caps as wide as their key', (
    tester,
  ) async {
    await pumpDialog(tester, const Size(1600, 1000));
    // Ctrl N, "New project". (The test font is far wider than IBM Plex
    // Mono, so a three-key combination may wrap here but not in the app.)
    final row = find.ancestor(
      of: find.text('New project'),
      matching: find.byType(Row),
    );
    Rect cap(String key) => tester.getRect(
      find.descendant(of: row.first, matching: find.text(key)),
    );
    final ctrl = cap('Ctrl');
    final n = cap('N');
    expect(n.center.dy, ctrl.center.dy);
    expect(ctrl.right, lessThan(n.left));
    final sCap = tester.getSize(
      find
          .ancestor(
            of: find.descendant(of: row.first, matching: find.text('N')),
            matching: find.byType(KeyCap),
          )
          .first,
    );
    expect(sCap.width, lessThan(40), reason: 'a one-letter cap stays small');
  });

  group('the panels', () {
    Finder panel(ShortcutSectionId id) => find.byKey(ValueKey(id));

    /// The panels on screen, in list order.
    List<ShortcutSectionId> shown() => [
      for (final id in ShortcutSectionId.values)
        if (panel(id).evaluate().isNotEmpty) id,
    ];

    /// The rows of a panel: each has its text after its keys.
    List<Rect> rowsOf(WidgetTester tester, ShortcutSectionId id) => [
      for (final e
          in find
              .descendant(
                of: panel(id),
                matching: find.byWidgetPredicate(
                  (w) =>
                      w is Container &&
                      w.constraints == const BoxConstraints(minHeight: 30),
                ),
              )
              .evaluate())
        tester.getRect(find.byElementPredicate((x) => x == e)),
    ];

    /// How high the panel is without being stretched: its last row, the 7 px
    /// under it and the 1 px of the border.
    double ownHeight(WidgetTester tester, ShortcutSectionId id) =>
        rowsOf(tester, id).last.bottom - tester.getRect(panel(id)).top + 8;

    void expectPairs(WidgetTester tester) {
      final ids = shown();
      final rects = [for (final id in ids) tester.getRect(panel(id))];
      final first = rects.first;
      double? above;
      for (var i = 0; i < ids.length; i += 2) {
        final left = rects[i];
        final reason = ids[i].name;
        expect(left.left, first.left, reason: reason);
        expect(left.width, first.width, reason: reason);
        if (above != null) expect(left.top, above + 10, reason: reason);
        above = left.bottom;
        if (i + 1 == ids.length) {
          expect(left.height, closeTo(ownHeight(tester, ids[i]), 0.01));
          break;
        }
        final right = rects[i + 1];
        expect(right.top, left.top, reason: reason);
        expect(right.bottom, left.bottom, reason: reason);
        expect(right.width, left.width, reason: reason);
        expect(right.left, first.right + 14, reason: reason);
        final own = [
          for (final id in [ids[i], ids[i + 1]]) ownHeight(tester, id),
        ];
        expect(
          left.height,
          closeTo(own[0] > own[1] ? own[0] : own[1], 0.01),
          reason: reason,
        );
      }
    }

    void expectRowsUnderHeaders(WidgetTester tester) {
      for (final id in shown()) {
        // The border, the padding, the 30 px header and the 2 px under it.
        expect(
          rowsOf(tester, id).first.top - tester.getRect(panel(id)).top,
          1 + 9 + 30 + 2,
          reason: id.name,
        );
      }
    }

    testWidgets('stand in rows of two, both as high as the taller one', (
      tester,
    ) async {
      for (final size in const [Size(1600, 1000), Size(800, 600)]) {
        await pumpDialog(tester, size);
        expect(shown(), ShortcutSectionId.values);
        expectPairs(tester);
        expectRowsUnderHeaders(tester);
      }
    });

    testWidgets('pair up again in list order in a search', (tester) async {
      await pumpDialog(tester, const Size(1600, 1000));
      Future<List<ShortcutSectionId>> search(String query) async {
        await tester.enterText(find.byType(TextField), query);
        await tester.pump();
        expectPairs(tester);
        expectRowsUnderHeaders(tester);
        return shown();
      }

      expect(await search('projectors'), hasLength(4));
      // An odd last one: the left half, at its own height.
      expect(await search('esc'), [
        ShortcutSectionId.alignment,
        ShortcutSectionId.view,
        ShortcutSectionId.edgeBlending,
      ]);
      expect(await search('undo'), [ShortcutSectionId.project]);
      expect(await search(''), ShortcutSectionId.values);
    });

    testWidgets('stand one under the other in a narrow window, each at its '
        'own height', (tester) async {
      await pumpDialog(tester, const Size(700, 600));
      final ids = shown();
      expect(ids, ShortcutSectionId.values);
      Rect? above;
      for (final id in ids) {
        final rect = tester.getRect(panel(id));
        expect(rect.height, closeTo(ownHeight(tester, id), 0.01));
        if (above != null) {
          expect(rect.top, above.bottom + 10);
          expect((rect.left, rect.right), (above.left, above.right));
        }
        above = rect;
      }
    });

    testWidgets('have pairs of about the same height with the fonts of the '
        'app', (tester) async {
      await tester.runAsync(loadAppFonts);
      for (final platform in [TargetPlatform.windows, TargetPlatform.macOS]) {
        debugDefaultTargetPlatformOverride = platform;
        try {
          await pumpDialog(tester, const Size(1600, 1000));
          final own = [
            for (final id in ShortcutSectionId.values) ownHeight(tester, id),
          ];
          printOnFailure('$platform: $own');
          for (var i = 0; i < own.length; i += 2) {
            expect(
              (own[i] - own[i + 1]).abs(),
              lessThanOrEqualTo(40),
              reason: '$platform ${ShortcutSectionId.values[i].name}',
            );
          }
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      }
    });
  });

  testWidgets('nothing overflows: both platforms, both themes, larger text, '
      'down to the smallest window', (tester) async {
    await tester.runAsync(loadAppFonts);
    for (final platform in [TargetPlatform.windows, TargetPlatform.macOS]) {
      debugDefaultTargetPlatformOverride = platform;
      try {
        for (final theme in [AppTheme.darkTheme, AppTheme.lightTheme]) {
          for (final scale in [1.0, 1.3, 1.5]) {
            for (final size in const [Size(800, 600), Size(1600, 1000)]) {
              await pumpDialog(tester, size, theme: theme, textScale: scale);
              expect(
                tester.takeException(),
                isNull,
                reason: '$platform ${theme.brightness} $scale $size',
              );
            }
          }
        }
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    }
  });

  testWidgets('the count sits 4 px left of the clear slot, which keeps its '
      'place', (tester) async {
    await pumpDialog(tester, const Size(1600, 1000));
    final field = tester.getRect(find.byType(TextField));
    final count = tester.getRect(find.text('41 shortcuts'));
    final slot = tester.getRect(
      find
          .descendant(
            of: find.ancestor(
              of: find.text('41 shortcuts'),
              matching: find.byType(Row),
            ),
            matching: find.byWidgetPredicate(
              (w) => w is SizedBox && w.width == 32 && w.height == 32,
            ),
          )
          .first,
    );
    expect(slot.size, const Size(32, 32));
    expect(slot.left - count.right, 4);
    // Only the suffix's 4 px right padding separates the slot from the
    // field's border, which centres the clear button 20 px from the pill's
    // end.
    expect(field.right - slot.right, 4);
    // Typing fills the slot and moves nothing.
    await tester.enterText(find.byType(TextField), 'sel');
    await tester.pump();
    expect(tester.getRect(find.byType(TextField)), field);
    expect(tester.getRect(find.byTooltip('Clear search')).center, slot.center);
  });

  testWidgets('search filters by description and key, hiding empty sections', (
    tester,
  ) async {
    await pumpDialog(tester, const Size(800, 600));

    await tester.enterText(find.byType(TextField), 'sel');
    await tester.pump();
    expect(find.text('Selection'), findsOneWidget);
    expect(find.text('Canvas navigation'), findsOneWidget);
    expect(find.text('Project and edit'), findsNothing);
    expect(find.text('Alignment'), findsNothing);
    expect(find.text('6 of 7'), findsOneWidget);
    expect(find.text('2 of 5'), findsOneWidget);
    // Edge Blending: the two "selected handle" rows and "Clear the
    // selection".
    expect(find.text('3 of 4'), findsOneWidget);
    expect(find.text('11 of 41'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'ctrl g');
    await tester.pump();
    expect(find.text('1 of 41'), findsOneWidget);
    expect(find.text('Selection'), findsOneWidget);
    expect(find.text('Canvas navigation'), findsNothing);

    await tester.tap(find.byTooltip('Clear search'));
    await tester.pump();
    expect(find.text('41 shortcuts'), findsOneWidget);
    expect(find.text('Project and edit'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
