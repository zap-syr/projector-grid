import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/app_checkbox.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/focus_ring.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/edge_blending/black_level_panel.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/edge_blending/black_level_state.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/edge_blending/edge_blend_parts.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/edge_blending/edge_blend_state.dart';

import '../helpers/focus_ring_probe.dart';
import '../helpers/test_config_dir.dart';

const _before = ValueKey('before');
const _after = ValueKey('after');

/// The ring of the [AppCheckbox] [box] (its own, not one further out).
Finder _ring(Finder box) =>
    find.descendant(of: box, matching: find.byType(FocusRing)).first;

Future<void> _tab(WidgetTester tester) async {
  await tester.sendKeyEvent(LogicalKeyboardKey.tab);
  await tester.pump();
}

/// [InterlockedCheck] between two buttons: Tab goes before, check, after.
class _InterlockedHarness extends StatefulWidget {
  const _InterlockedHarness();

  @override
  State<_InterlockedHarness> createState() => _InterlockedHarnessState();
}

class _InterlockedHarnessState extends State<_InterlockedHarness> {
  var on = false;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    spacing: 12,
    children: [
      TextButton(key: _before, onPressed: () {}, child: const Text('Before')),
      InterlockedCheck(value: on, onChanged: (v) => setState(() => on = v)),
      TextButton(key: _after, onPressed: () {}, child: const Text('After')),
    ],
  );
}

Future<void> _pumpInterlocked(WidgetTester tester) => tester.pumpWidget(
  MaterialApp(
    theme: AppTheme.darkTheme,
    home: const Scaffold(body: Center(child: _InterlockedHarness())),
  ),
);

/// The black level controls: one checkbox in each edge row.
Future<List<(LevelSlot, bool)>> _pumpControls(WidgetTester tester) async {
  final calls = <(LevelSlot, bool)>[];
  final black = parseBlackLevelState(
    List.filled(blackLevelQueries().length, null),
  );
  final blend = parseEdgeBlendState(
    List.filled(edgeBlendQueries().length, null),
  ).$1.copyWith(mode: EdgeBlendMode.on);
  tester.view.physicalSize = const Size(1200, 1600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.darkTheme,
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 420,
            height: 1400,
            child: BlackLevelControls(
              black: black,
              blend: blend,
              raster: (h: 3840, v: 2400),
              selectedEdge: null,
              title: 'Edges',
              linked: null,
              onModeChanged: (_) {},
              onLevelChanged: (_, _, _) {},
              onLevelCommitted: (_) {},
              onInterlockedChanged: (slot, on) => calls.add((slot, on)),
              onBorderWidthChanged: (_, _) {},
              onBorderWidthCommitted: (_) {},
            ),
          ),
        ),
      ),
    ),
  );
  return calls;
}

void main() {
  useTempConfigDir();

  // A desktop's focus highlight: a mouse click leaves the mode on traditional
  // there, so only the ring's own pointer rule hides it after a click.
  setUp(() {
    FocusManager.instance.highlightStrategy =
        FocusHighlightStrategy.alwaysTraditional;
  });
  tearDown(() {
    FocusManager.instance.highlightStrategy = FocusHighlightStrategy.automatic;
  });

  group('Interlocked', () {
    testWidgets('one Tab stop: before, the check, after', (tester) async {
      await _pumpInterlocked(tester);
      final check = find.byType(AppCheckbox);
      await _tab(tester);
      expect(hasFocusInside(tester, find.byKey(_before)), isTrue);
      await _tab(tester);
      expect(hasFocusInside(tester, check), isTrue);
      await _tab(tester);
      expect(hasFocusInside(tester, check), isFalse);
      expect(hasFocusInside(tester, find.byKey(_after)), isTrue);
    });

    testWidgets('the ring shows on Tab, around the 24 px box, none on click', (
      tester,
    ) async {
      await _pumpInterlocked(tester);
      final check = find.byType(AppCheckbox);
      expect(shownFocusRing(tester, _ring(check)), isNull);
      await _tab(tester);
      await _tab(tester);
      final ring = shownFocusRing(tester, _ring(check))!;
      expect(ring.outside, isFalse);
      expect(ring.radius, 8);
      expect(tester.getSize(_ring(check)), const Size(24, 24));

      await tester.tap(check, kind: PointerDeviceKind.mouse);
      await tester.pump();
      expect(shownFocusRing(tester, _ring(check)), isNull);
    });

    testWidgets('the label toggles it, the box does, Space does', (
      tester,
    ) async {
      await _pumpInterlocked(tester);
      bool on() => tester.widget<Checkbox>(find.byType(Checkbox)).value!;

      await tester.tap(find.text('Interlocked'), kind: PointerDeviceKind.mouse);
      await tester.pump();
      expect(on(), isTrue);
      await tester.tap(find.text('Interlocked'), kind: PointerDeviceKind.mouse);
      await tester.pump();
      expect(on(), isFalse);

      await tester.tap(find.byType(Checkbox), kind: PointerDeviceKind.mouse);
      await tester.pump();
      expect(on(), isTrue, reason: 'the box itself, once');

      // Space on the focused box, no second stop to take it twice.
      await tester.tapAt(const Offset(2, 2), kind: PointerDeviceKind.mouse);
      await _tab(tester);
      await _tab(tester);
      expect(hasFocusInside(tester, find.byType(AppCheckbox)), isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump();
      expect(on(), isFalse);
    });

    testWidgets('the InkWell takes no focus of its own', (tester) async {
      await _pumpInterlocked(tester);
      final ink = tester.widget<InkWell>(
        find
            .descendant(
              of: find.byType(InterlockedCheck),
              matching: find.byType(InkWell),
            )
            .first,
      );
      expect(ink.canRequestFocus, isFalse);
    });

    testWidgets('the Material focus tint is off, hover and press stay', (
      tester,
    ) async {
      await _pumpInterlocked(tester);
      final overlay = tester
          .widget<Checkbox>(find.byType(Checkbox))
          .overlayColor!;
      expect(overlay.resolve({WidgetState.focused}), Colors.transparent);
      expect(overlay.resolve({WidgetState.hovered}), isNull);
      expect(overlay.resolve({WidgetState.pressed}), isNull);
      expect(
        overlay.resolve({WidgetState.focused, WidgetState.hovered}),
        isNull,
      );
    });
  });

  group('keys', () {
    bool on(WidgetTester tester) =>
        tester.widget<Checkbox>(find.byType(Checkbox)).value!;

    Future<void> focusBox(WidgetTester tester) async {
      await _pumpInterlocked(tester);
      await _tab(tester);
      await _tab(tester);
      expect(hasFocusInside(tester, find.byType(AppCheckbox)), isTrue);
    }

    testWidgets('Enter toggles it, as a plain checkbox does', (tester) async {
      await focusBox(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(on(tester), isTrue);
    });

    testWidgets('a held Space toggles once, not with every repeat', (
      tester,
    ) async {
      await focusBox(tester);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.space);
      for (var i = 0; i < 5; i++) {
        await tester.sendKeyRepeatEvent(LogicalKeyboardKey.space);
      }
      await tester.sendKeyUpEvent(LogicalKeyboardKey.space);
      await tester.pump();
      expect(on(tester), isTrue);
    });

    testWidgets('a disabled checkbox takes no focus', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: const Scaffold(
            body: Center(child: AppCheckbox(value: false, onChanged: null)),
          ),
        ),
      );
      await _tab(tester);
      expect(hasFocusInside(tester, find.byType(AppCheckbox)), isFalse);
      expect(shownFocusRing(tester, _ring(find.byType(AppCheckbox))), isNull);
    });
  });

  group('the edge rows', () {
    testWidgets('each checkbox is one Tab stop, and takes the ring', (
      tester,
    ) async {
      await _pumpControls(tester);
      final boxes = find.byType(AppCheckbox);
      final count = boxes.evaluate().length;
      expect(count, greaterThan(0));

      int? owner() {
        for (var i = 0; i < count; i++) {
          if (hasFocusInside(tester, boxes.at(i))) return i;
        }
        return null;
      }

      final seen = <int?>[];
      for (var i = 0; i < 60; i++) {
        await _tab(tester);
        final now = owner();
        if (now != null) {
          expect(shownFocusRing(tester, _ring(boxes.at(now))), isNotNull);
        }
        seen.add(now);
      }
      for (var i = 1; i < seen.length; i++) {
        expect(
          seen[i] != null && seen[i] == seen[i - 1],
          isFalse,
          reason: 'two stops in checkbox ${seen[i]}',
        );
      }
      for (var i = 0; i < count; i++) {
        expect(seen, contains(i), reason: 'checkbox $i is reached');
      }
    });

    testWidgets('Space toggles it, a click shows no ring, the box is square', (
      tester,
    ) async {
      final calls = await _pumpControls(tester);
      final box = find.byType(AppCheckbox).first;
      var guard = 0;
      while (!hasFocusInside(tester, box) && guard++ < 60) {
        await _tab(tester);
      }
      expect(hasFocusInside(tester, box), isTrue);
      expect(tester.getSize(_ring(box)), const Size(24, 24));
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump();
      expect(calls, hasLength(1));
      expect(calls.single.$2, isTrue);

      await tester.tap(box, kind: PointerDeviceKind.mouse);
      await tester.pump();
      expect(calls, hasLength(2));
      expect(shownFocusRing(tester, _ring(box)), isNull);
    });
  });
}
