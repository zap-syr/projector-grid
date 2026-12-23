import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/projector_group.dart';
import 'package:projector_grid/features/workspace/domain/projector_node.dart';
import 'package:projector_grid/features/workspace/domain/scheduled_commands.dart';
import 'package:projector_grid/features/workspace/domain/scheduled_task.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/scheduled_tasks_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/color_correction/color_tile.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/color_correction/kelvin_card.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/color_correction_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/edge_blending/edge_blend_parts.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/edge_blending/edge_blending_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/geometry/corner_row.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/geometry_correction_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/preferences_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/app_switch.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/dialog_parts.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/focus_ring.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/scheduled_tasks/command_field.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/scheduled_tasks/command_picker_rail.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/scheduled_tasks/scheduled_tasks_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/scheduled_tasks/task_list.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/scheduled_tasks/task_parts.dart';

import '../helpers/app_fonts.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/focus_ring_probe.dart';
import '../helpers/ink_ring.dart';
import '../helpers/provider_harness.dart' show node;
import '../helpers/test_config_dir.dart';
import '../helpers/workspace_button_ring.dart';

/// The room a ring takes outside its control: the 2 px gap and the 2 px stroke.
const double _ringReach = 4;

/// The least air the owner wants between a ring and the text or icon next to
/// it where the layout allows.
const double _wantedAir = 4;

Finder _key(String k) => find.byKey(ValueKey(k));

/// [actual] is the rect [left], [top], [right], [bottom] to a text width's
/// rounding.
void _expectRect(
  Rect actual,
  double left,
  double top,
  double right,
  double bottom,
) {
  expect(actual.left, closeTo(left, 0.06), reason: '$actual left');
  expect(actual.top, closeTo(top, 0.06), reason: '$actual top');
  expect(actual.right, closeTo(right, 0.06), reason: '$actual right');
  expect(actual.bottom, closeTo(bottom, 0.06), reason: '$actual bottom');
}

void _useWindow(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

/// A page whose `open` text opens the dialog [dialog] builds.
Widget _opener(Widget Function(BuildContext) dialog) => MaterialApp(
  theme: AppTheme.darkTheme,
  home: Scaffold(
    body: Builder(
      builder: (context) => GestureDetector(
        onTap: () =>
            showDialog<void>(context: context, builder: (c) => dialog(c)),
        child: const Text('open'),
      ),
    ),
  ),
);

/// The air in px between the ring of [control] (its box grown by the ring's
/// reach) and the nearest text or icon that is not part of [control]: 0 when
/// the ring paints over one.
double _airToContent(WidgetTester tester, Finder control) {
  final ring = tester.getRect(inkOf(control)).inflate(_ringReach);
  final own = <Element>{
    ...find.descendant(of: control, matching: find.byType(Text)).evaluate(),
    ...find.descendant(of: control, matching: find.byType(Icon)).evaluate(),
  };
  var least = double.infinity;
  for (final finder in [find.byType(Text), find.byType(Icon)]) {
    for (final element in finder.evaluate()) {
      if (own.contains(element)) continue;
      final box = element.renderObject;
      if (box is! RenderBox || !box.attached || !box.hasSize) continue;
      final rect = box.localToGlobal(Offset.zero) & box.size;
      final dx = rect.left > ring.right
          ? rect.left - ring.right
          : ring.left > rect.right
          ? ring.left - rect.right
          : 0.0;
      final dy = rect.top > ring.bottom
          ? rect.top - ring.bottom
          : ring.top > rect.bottom
          ? ring.top - rect.bottom
          : 0.0;
      final air = dx > dy ? dx : dy;
      if (air < least) least = air;
    }
  }
  return least;
}

/// Enter and Space on the focused [control], twice in a row each: the focus
/// stays on it, exactly one ring shows, and the control was not rebuilt
/// under the key (its [InkWell] is the same element).
Future<void> _expectKeepsFocusOnKeys(
  WidgetTester tester,
  Finder control, {
  bool viaTab = true,
}) async {
  final ink = inkOf(control);
  if (viaTab) {
    expect(await tabOnto(tester, ink), isTrue, reason: 'Tab reaches it');
  } else {
    expect(focusInside(tester, ink), isTrue);
    await tester.pump();
  }
  final element = ink.evaluate().first;
  for (final key in [
    LogicalKeyboardKey.enter,
    LogicalKeyboardKey.enter,
    LogicalKeyboardKey.space,
    LogicalKeyboardKey.space,
  ]) {
    await tester.sendKeyEvent(key);
    await tester.pumpAndSettle();
    expect(
      hasFocusInside(tester, ink),
      isTrue,
      reason: '${key.keyLabel} keeps the focus on the control',
    );
    expect(shownRingCount(tester), 1, reason: 'one ring after the key');
    expect(
      ink.evaluate().first,
      same(element),
      reason: 'the control is not rebuilt under the key',
    );
  }
}

void main() {
  useTempConfigDir();
  pinTraditionalHighlight();
  setUpAll(loadAppFonts);
  final windows = TargetPlatformVariant.only(TargetPlatform.windows);

  group('Color Correction', () {
    const projector = ProjectorNode(
      id: '1',
      name: 'P',
      ipAddress: '10.0.0.1',
      x: 0,
      y: 0,
    );

    /// The dialog open on Color Matching with [method] (1 three colors, 2
    /// seven colors), or on the Color Temperature tab with a custom Kelvin
    /// value ([kelvin]).
    Future<void> openColor(
      WidgetTester tester, {
      int method = 1,
      bool kelvin = false,
    }) async {
      _useWindow(tester, const Size(1280, 900));
      final fake = FakeProtocolService()
        ..rawResponses.addAll({
          'QVX:CMAI0': 'CMAI0=+0000${kelvin ? 0 : method}',
          'QTE': kelvin ? '6500' : 'ER401',
          'QMR': '2048,0000,0000',
          'QMG': '0000,2048,0000',
          'QMB': '0000,0000,2048',
          for (var i = 0; i < 7; i++) 'QVX:C7CS$i': 'C7CS$i=2048,0000,2000',
          'QHR': '138',
          'QHG': '128',
          'QHB': '117',
          'QOR': '113',
          'QOG': '128',
          'QOB': '148',
        });
      await tester.pumpWidget(
        ProviderScope(
          overrides: [protocolServiceProvider.overrideWithValue(fake)],
          child: _opener((_) => const ColorCorrectionDialog(node: projector)),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      if (kelvin) {
        await tester.tap(find.text('Color Temperature').first);
        await tester.pumpAndSettle();
      }
    }

    Finder tile(String name) => _key('color-tile-$name');

    for (final (name, method) in [('3 colors', 1), ('7 colors', 2)]) {
      testWidgets('a color tile wears a 10 px ring 2 px out, $name', (
        tester,
      ) async {
        await openColor(tester, method: method);
        await expectRingedInk(
          tester,
          tile('green'),
          radius: ColorTile.radius,
          reach: _ringReach,
        );
        expect(
          _airToContent(tester, tile('green')),
          greaterThanOrEqualTo(_wantedAir),
        );
      }, variant: windows);
    }

    testWidgets('a color tile takes the color on Enter and Space', (
      tester,
    ) async {
      await openColor(tester);
      bool selected() => tester.widget<ColorTile>(tile('green')).selected;
      expect(selected(), isFalse);
      // The key that selected it is the only one that acts: Space on the
      // selected tile does nothing.
      await expectActivatedByKeys(
        tester,
        tile('green'),
        state: selected,
        spaceToo: false,
      );
    }, variant: windows);

    testWidgets('a color tile shows no ring after a mouse click', (
      tester,
    ) async {
      await openColor(tester);
      await expectNoRingAfterClick(tester, tile('blue'));
    }, variant: windows);

    /// The preset chip of [k] K, found by its text in the card (the tab's
    /// pill shows the current value too).
    Finder chip(int k) => find.descendant(
      of: find.byType(KelvinCard),
      matching: find.widgetWithText(InkWell, '$k K'),
    );

    testWidgets('a Kelvin preset chip wears a stadium ring 2 px out', (
      tester,
    ) async {
      await openColor(tester, kelvin: true);
      // The unselected chips (6500 K is the current value).
      for (final k in [3200, 5400, 9300]) {
        await expectRingedInk(tester, chip(k), reach: _ringReach);
        expect(tester.getSize(chip(k)).height, 28);
        // The chips are 6 px apart: the ring reaches 4 px of that.
        expect(
          _airToContent(tester, chip(k)),
          greaterThanOrEqualTo(_wantedAir),
        );
      }
    }, variant: windows);

    testWidgets('a Kelvin preset chip keeps the focus and one ring on keys', (
      tester,
    ) async {
      await openColor(tester, kelvin: true);
      await _expectKeepsFocusOnKeys(tester, chip(5400));
    }, variant: windows);

    testWidgets('a Kelvin preset chip acts on Enter and Space', (tester) async {
      await openColor(tester, kelvin: true);
      // The slider follows the chip. The chip is the same value again on
      // Space, so only Enter is checked for a change.
      await expectActivatedByKeys(
        tester,
        chip(5400),
        state: () => tester.widget<Slider>(find.byType(Slider)).value,
        spaceToo: false,
      );
    }, variant: windows);

    testWidgets('a Kelvin preset chip shows no ring after a mouse click', (
      tester,
    ) async {
      await openColor(tester, kelvin: true);
      await expectNoRingAfterClick(tester, chip(9300));
    }, variant: windows);

    testWidgets('the selected color tile stays a Tab stop', (tester) async {
      await openColor(tester);
      final selected = find.byWidgetPredicate(
        (w) => w is ColorTile && w.selected,
      );
      expect(selected, findsOneWidget);
      expect(tester.widget<InkWell>(inkOf(selected)).onTap, isNotNull);
      expect(await tabOnto(tester, inkOf(selected), limit: 40), isTrue);
    }, variant: windows);
  });

  group('Geometry corner rows', () {
    const projector = ProjectorNode(
      id: '1',
      name: 'P',
      ipAddress: '10.0.0.1',
      x: 0,
      y: 0,
    );

    /// Corner Correction open at [size]: wide enough for one line per row,
    /// or narrow for two.
    Future<void> openCorner(WidgetTester tester, Size size) async {
      _useWindow(tester, size);
      final fake = FakeProtocolService()
        ..rawResponses.addAll({'QVX:GMMI0': 'GMMI0=+00010', 'QID': 'PT-RQ25K'});
      await tester.pumpWidget(
        ProviderScope(
          overrides: [protocolServiceProvider.overrideWithValue(fake)],
          child: _opener(
            (_) => const GeometryCorrectionDialog(node: projector),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
    }

    Finder row(String corner) => _key('corner-row-$corner');

    for (final (name, size) in [
      ('one line', const Size(1920, 1080)),
      ('two lines', const Size(800, 600)),
    ]) {
      testWidgets('a corner row wears a 10 px ring 2 px out, $name', (
        tester,
      ) async {
        await openCorner(tester, size);
        for (final corner in ['ur', 'll']) {
          await expectRingedInk(
            tester,
            row(corner),
            radius: CornerRow.radius,
            reach: _ringReach,
          );
          // The rows are 6 px apart: the ring reaches 4 px of that, and the
          // neighbour's text sits well inside its own face.
          expect(
            _airToContent(tester, row(corner)),
            greaterThanOrEqualTo(_wantedAir),
          );
        }
      }, variant: windows);
    }

    testWidgets('a corner row selects its corner on Enter and Space', (
      tester,
    ) async {
      await openCorner(tester, const Size(1920, 1080));
      bool selected() => tester
          .widget<CornerRow>(
            find.ancestor(of: row('ll'), matching: find.byType(CornerRow)),
          )
          .selected;
      // The key hands the focus to the canvas (the arrow keys then move the
      // corner), as a click does, so only the first key acts on the row.
      await expectActivatedByKeys(
        tester,
        row('ll'),
        state: selected,
        spaceToo: false,
      );
    }, variant: windows);

    testWidgets('a corner row gives up its ring to its H and V fields', (
      tester,
    ) async {
      await openCorner(tester, const Size(1920, 1080));
      final ink = inkOf(row('ur'));
      final h = _key('corner-h-ur');
      final v = _key('corner-v-ur');
      expect(await tabOnto(tester, ink), isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();
      expect(shownFocusRingOrNull(tester, ink), isNotNull);
      expect(shownRingCount(tester), 1);
      for (final field in [h, v]) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        expect(hasFocusInside(tester, field), isTrue);
        expect(
          shownFocusRingOrNull(tester, ink),
          isNull,
          reason: 'the row rings only while it is itself the focus',
        );
        expect(shownRingCount(tester), lessThanOrEqualTo(1));
      }
      // Back through V, H and onto the row.
      for (var i = 0; i < 2; i++) {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        await tester.pump();
        expect(shownRingCount(tester), lessThanOrEqualTo(1));
      }
      expect(hasFocusInside(tester, ink), isTrue);
      expect(shownFocusRingOrNull(tester, ink), isNotNull);
      expect(shownRingCount(tester), 1);
    }, variant: windows);

    testWidgets('a corner row shows no ring after a mouse click', (
      tester,
    ) async {
      await openCorner(tester, const Size(1920, 1080));
      // At the row's left end: the name, not a field.
      final rect = tester.getRect(row('ul'));
      await tester.tapAt(
        rect.centerLeft + const Offset(30, 0),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();
      expect(shownRingCount(tester), 0);
    }, variant: windows);
  });

  group('Scheduled tasks', () {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final ranAt = today.subtract(const Duration(days: 2, hours: -18));

    /// The dialog with a daily task `a`, a one-time group task `o`, a weekly
    /// task `w` and a finished one `ran`, on [size].
    Future<void> openTasks(
      WidgetTester tester, {
      Size size = const Size(1280, 900),
    }) async {
      _useWindow(tester, size);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            protocolServiceProvider.overrideWithValue(FakeProtocolService()),
          ],
          child: _opener((_) => const ScheduledTasksDialog()),
        ),
      );
      final c = ProviderScope.containerOf(tester.element(find.text('open')));
      c.listen(workspaceProvider, (_, _) {});
      c.read(workspaceProvider.notifier)
        ..setGroups(const [
          ProjectorGroup(id: 'g1', name: 'Main stage', color: 0xFF3B82F6),
          ProjectorGroup(id: 'g2', name: 'Back wall', color: 0xFFF97316),
        ])
        ..setNodes([for (var i = 1; i <= 3; i++) node('$i')]);
      c.read(scheduledTasksProvider.notifier).loadTasks([
        const ScheduledTask(
          id: 'a',
          name: 'Power on, 08:00',
          command: 'PON',
          commandLabel: 'Power on',
          target: ScheduleTarget.all,
          scheduleType: ScheduleType.daily,
          timeOfDay: '08:00',
        ),
        ScheduledTask(
          id: 'o',
          name: 'HDMI 1',
          command: 'IIS:HD1',
          commandLabel: 'HDMI 1',
          target: ScheduleTarget.group,
          targetGroupIds: const ['g1'],
          scheduleType: ScheduleType.once,
          oneTimeAt: today.add(const Duration(days: 3, hours: 9)),
        ),
        const ScheduledTask(
          id: 'w',
          name: 'Shutter close, 22:00',
          command: 'OSH:1',
          commandLabel: 'Shutter close',
          target: ScheduleTarget.all,
          scheduleType: ScheduleType.weekly,
          timeOfDay: '22:00',
          weekdays: [1, 2, 3, 4, 5],
        ),
        ScheduledTask(
          id: 'ran',
          name: 'HDMI 1',
          command: 'IIS:HD1',
          commandLabel: 'HDMI 1',
          target: ScheduleTarget.all,
          scheduleType: ScheduleType.once,
          oneTimeAt: ranAt,
          lastRunAt: ranAt,
          enabled: false,
        ),
      ]);
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    /// Opens task [id] in the editor with a mouse click on its card.
    Future<void> editTask(WidgetTester tester, String id) async {
      await tester.tap(_key('task-card-$id'), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
    }

    Finder card(String id) => _key('task-card-$id');
    Finder completed() => find.widgetWithText(InkWell, 'Completed');
    Finder day(String label) =>
        find.byWidgetPredicate((w) => w is DayToggle && w.label == label);
    Finder preset(String label) =>
        find.byWidgetPredicate((w) => w is TaskToggleChip && w.label == label);

    testWidgets('a task card wears a 14 px ring around its whole face', (
      tester,
    ) async {
      await openTasks(tester);
      // The first card sits at the list's top and left edges: its ring is
      // not cut there.
      for (final id in ['a', 'o', 'w']) {
        await expectRingedInk(
          tester,
          card(id),
          radius: DialogCard.radius,
          faceInset: DialogCard.borderInset,
          reach: _ringReach,
        );
      }
      expect(
        _airToContent(tester, card('o')),
        greaterThanOrEqualTo(_wantedAir),
      );
    }, variant: windows);

    testWidgets('the first card of the list keeps its whole ring', (
      tester,
    ) async {
      await openTasks(tester);
      final first = ['a', 'o', 'w']
          .map(card)
          .reduce(
            (p, c) =>
                tester.getTopLeft(p).dy <= tester.getTopLeft(c).dy ? p : c,
          );
      expect(await tabOnto(tester, inkOf(first)), isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();
      final list = tester.getRect(
        find.ancestor(of: first, matching: find.byType(ListView)).first,
      );
      final face = tester.getRect(first);
      // The ring is 4 px out; the list's own box starts at the card's left
      // and top, so only the painted room above and left of it holds the ring.
      expect(face.left, list.left);
      expect(face.top, list.top);
      final cut = clipCuttingRing(
        tester,
        find.ancestor(of: inkOf(first), matching: find.byType(FocusRing)),
      );
      expect(cut, isNull);
    }, variant: windows);

    testWidgets('a task card opens its task on Enter', (tester) async {
      await openTasks(tester);
      expect(_key('command-field'), findsNothing);
      await expectActivatedByKeys(
        tester,
        card('o'),
        state: () => _key('command-field').evaluate().length,
        spaceToo: false,
      );
    }, variant: windows);

    testWidgets('a task card hands the focus and the one ring to the editor on '
        'keys', (tester) async {
      await openTasks(tester);
      for (final (id, key) in [
        ('o', LogicalKeyboardKey.enter),
        ('w', LogicalKeyboardKey.space),
      ]) {
        expect(await tabOnto(tester, inkOf(card(id))), isTrue);
        await tester.sendKeyEvent(key);
        await tester.pumpAndSettle();
        expect(hasFocusInside(tester, _key('command-field')), isTrue);
        expect(shownFocusRingOrNull(tester, inkOf(card(id))), isNull);
        expect(shownRingCount(tester), 1, reason: 'the command field alone');
      }
    }, variant: windows);

    testWidgets('a task card and its Active switch never ring together', (
      tester,
    ) async {
      await openTasks(tester);
      final ink = inkOf(card('a'));
      final toggle = find.descendant(
        of: card('a'),
        matching: find.byType(AppSwitch),
      );
      expect(await tabOnto(tester, ink), isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();
      expect(shownFocusRingOrNull(tester, ink), isNotNull);
      expect(shownRingCount(tester), 1);
      // Tab onto the switch: its ring only, the card's is off.
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(hasFocusInside(tester, toggle), isTrue);
      expect(shownFocusRingOrNull(tester, ink), isNull);
      expect(shownRingCount(tester), 1, reason: 'the switch alone');
      // And back with Shift+Tab: the card's ring only.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();
      expect(hasFocusInside(tester, toggle), isFalse);
      expect(shownFocusRingOrNull(tester, ink), isNotNull);
      expect(shownRingCount(tester), 1, reason: 'the card alone');
    }, variant: windows);

    testWidgets(
      'the cards end 14 px before the list edge, clear of the thumb',
      (tester) async {
        // 800 x 600: the cards scroll, and a scroll shows the thumb.
        await openTasks(tester, size: const Size(800, 600));
        final list = find.byType(TaskList);
        final bar = find
            .descendant(of: list, matching: find.byType(Scrollbar))
            .first;
        final view = find.descendant(of: list, matching: find.byType(ListView));
        final listRect = tester.getRect(view);
        final face = tester.getRect(card('a'));
        // The cards end 14 px before the list's right edge.
        expect(face.right, listRect.right - 14);
        // Where the thumb is drawn: its thickness and margin from the right
        // edge of the bar (it is only painted while it shows). Thumb 8 px and
        // 2 px margin: it starts 10 px in, 4 px past the card, where the ring
        // ends: clear of the ring, with no surface between.
        final painter =
            tester
                    .widget<CustomPaint>(
                      find
                          .descendant(
                            of: bar,
                            matching: find.byWidgetPredicate(
                              (w) =>
                                  w is CustomPaint &&
                                  w.foregroundPainter is ScrollbarPainter,
                            ),
                          )
                          .first,
                    )
                    .foregroundPainter!
                as ScrollbarPainter;
        final thumbLeft =
            tester.getRect(bar).right -
            painter.thickness -
            painter.crossAxisMargin -
            painter.padding.resolve(TextDirection.ltr).right;
        // The ring reaches 4 px past the card and does not touch the thumb.
        expect(thumbLeft - (face.right + _ringReach), greaterThanOrEqualTo(0));
      },
      variant: windows,
    );

    testWidgets('a task card shows no ring after a mouse click', (
      tester,
    ) async {
      await openTasks(tester);
      await expectNoRingAfterClick(tester, card('w'));
    }, variant: windows);

    testWidgets('the Completed header wears an 8 px ring and toggles', (
      tester,
    ) async {
      await openTasks(tester);
      await expectRingedInk(tester, completed(), reach: _ringReach);
      expect(
        _airToContent(tester, completed()),
        greaterThanOrEqualTo(_wantedAir),
      );
      await _expectKeepsFocusOnKeys(tester, completed());
    }, variant: windows);

    testWidgets('the Completed header opens and closes on Enter and Space', (
      tester,
    ) async {
      await openTasks(tester);
      expect(card('ran'), findsNothing);
      await expectActivatedByKeys(
        tester,
        completed(),
        state: () => card('ran').evaluate().isNotEmpty,
      );
    }, variant: windows);

    testWidgets('the Completed header shows no ring after a click', (
      tester,
    ) async {
      await openTasks(tester);
      await expectNoRingAfterClick(tester, completed());
    }, variant: windows);

    testWidgets('the command field wears a 10 px ring and opens the picker', (
      tester,
    ) async {
      await openTasks(tester);
      await editTask(tester, 'o');
      await expectRingedInk(
        tester,
        _key('command-field'),
        radius: CommandField.radius,
        reach: _ringReach,
      );
      expect(
        _airToContent(tester, _key('command-field')),
        greaterThanOrEqualTo(_wantedAir),
      );
      // The picker takes the focus for its search field, so only the first
      // key acts on the field.
      await expectActivatedByKeys(
        tester,
        _key('command-field'),
        state: () => _key('command-search').evaluate().length,
        spaceToo: false,
      );
    }, variant: windows);

    testWidgets('the command field shows no ring after a click', (
      tester,
    ) async {
      await openTasks(tester);
      await editTask(tester, 'o');
      await expectNoRingAfterClick(tester, _key('command-field'));
    }, variant: windows);

    testWidgets('the target tiles wear a 12 px ring and select on keys', (
      tester,
    ) async {
      await openTasks(tester);
      await editTask(tester, 'a');
      for (final k in ['target-all', 'target-groups']) {
        await expectRingedInk(
          tester,
          _key(k),
          radius: TaskOptionTile.radius,
          reach: _ringReach,
        );
        expect(
          _airToContent(tester, _key(k)),
          greaterThanOrEqualTo(_wantedAir),
        );
      }
      await _expectKeepsFocusOnKeys(tester, _key('target-groups'));
      await expectNoRingAfterClick(tester, _key('target-all'));
    }, variant: windows);

    testWidgets('the target tile selects on Enter', (tester) async {
      await openTasks(tester);
      await editTask(tester, 'a');
      bool groups() =>
          tester.widget<TaskOptionTile>(_key('target-groups')).selected;
      await expectActivatedByKeys(
        tester,
        _key('target-groups'),
        state: groups,
        spaceToo: false,
      );
    }, variant: windows);

    testWidgets('a group chip wears a stadium ring and toggles on keys', (
      tester,
    ) async {
      await openTasks(tester);
      await editTask(tester, 'o');
      for (final id in ['g1', 'g2']) {
        final chip = _key('target-group-$id');
        await expectRingedInk(tester, chip, reach: _ringReach);
        expect(_airToContent(tester, chip), greaterThanOrEqualTo(_wantedAir));
      }
      bool on() =>
          tester.widget<TaskToggleChip>(_key('target-group-g2')).selected;
      await expectActivatedByKeys(tester, _key('target-group-g2'), state: on);
      await _expectKeepsFocusOnKeys(tester, _key('target-group-g2'));
      await expectNoRingAfterClick(tester, _key('target-group-g1'));
    }, variant: windows);

    testWidgets('a weekday toggle wears a round ring and toggles on keys', (
      tester,
    ) async {
      await openTasks(tester);
      await editTask(tester, 'w');
      for (final d in ['Mo', 'Sa']) {
        await expectRingedInk(
          tester,
          day(d),
          radius: DayToggle.size / 2,
          reach: _ringReach,
          scrollsOnFocus: true,
        );
        expect(tester.getSize(day(d)), const Size.square(DayToggle.size));
        // The Days label sits 6 px over the toggles (its line box, the glyphs
        // are further off): the ring is 2 px from it, and the toggles' place
        // is not moved for that.
        expect(_airToContent(tester, day(d)), greaterThanOrEqualTo(2));
      }
      bool on() => tester.widget<DayToggle>(day('Sa')).selected;
      await expectActivatedByKeys(tester, day('Sa'), state: on);
      await _expectKeepsFocusOnKeys(tester, day('Sa'));
      await expectNoRingAfterClick(tester, day('Tu'));
    }, variant: windows);

    testWidgets('a day preset chip wears a stadium ring and acts on keys', (
      tester,
    ) async {
      await openTasks(tester);
      await editTask(tester, 'w');
      for (final label in ['Weekdays', 'Weekend', 'Every day']) {
        // Below the fold of the editor: focus scrolls it clear of the fade.
        await expectRingedInk(
          tester,
          preset(label),
          reach: _ringReach,
          scrollsOnFocus: true,
        );
        expect(tester.getSize(preset(label)).height, 28);
        expect(
          _airToContent(tester, preset(label)),
          greaterThanOrEqualTo(_wantedAir),
        );
      }
      bool every() =>
          tester.widget<TaskToggleChip>(preset('Every day')).selected;
      await expectActivatedByKeys(
        tester,
        preset('Every day'),
        state: every,
        spaceToo: false,
      );
      await _expectKeepsFocusOnKeys(tester, preset('Every day'));
      await expectNoRingAfterClick(tester, preset('Weekend'));
    }, variant: windows);

    /// A command category in the open picker's rail, found by its label.
    Finder rail(String label) => find.descendant(
      of: find.byType(CommandPickerRail),
      matching: find.widgetWithText(InkWell, label),
    );

    /// The rail, as the one Tab stop it is.
    bool railFocused() =>
        FocusManager.instance.primaryFocus?.debugLabel == 'command picker rail';

    Future<void> tabToRail(WidgetTester tester) async {
      for (var i = 0; i < 10 && !railFocused(); i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
      }
      expect(railFocused(), isTrue, reason: 'Tab reaches the rail');
    }

    testWidgets('the rail is one Tab stop: its selected item wears an 8 px '
        'ring, which Up and Down move', (tester) async {
      await openTasks(tester);
      await editTask(tester, 'o');
      await tester.tap(_key('command-field'), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      await tabToRail(tester);

      void expectRing(String label) {
        final ring = shownFocusRingOrNull(tester, rail(label));
        expect(ring, isNotNull, reason: label);
        expect(shownRingCount(tester), 1);
        expect((ring!.radius, ring.distance, ring.outside), (8, 2, true));
        expect(
          _airToContent(tester, rail(label)),
          greaterThanOrEqualTo(_wantedAir),
        );
        expect(
          clipCuttingRing(tester, find.byWidget(ring), reach: _ringReach),
          isNull,
        );
      }

      expectRing('All');
      for (final label in ['Power', 'Shutter', 'Input and Signal']) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pumpAndSettle();
        expectRing(label);
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();
      expectRing('Shutter');
      // The next Tab leaves it.
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(railFocused(), isFalse);
    }, variant: windows);

    testWidgets('Up and Down stop at the ends of the rail and keep the '
        'selected item in view', (tester) async {
      await openTasks(tester);
      await editTask(tester, 'o');
      await tester.tap(_key('command-field'), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      await tabToRail(tester);
      final view = tester.getRect(find.byType(CommandPickerRail));
      for (final (key, last) in [
        (LogicalKeyboardKey.arrowDown, 'Custom'),
        (LogicalKeyboardKey.arrowUp, 'All'),
      ]) {
        for (var i = 0; i < CommandCategory.values.length + 2; i++) {
          await tester.sendKeyEvent(key);
          await tester.pumpAndSettle();
        }
        expect(railFocused(), isTrue);
        expect(shownFocusRingOrNull(tester, rail(last)), isNotNull);
        final item = tester.getRect(rail(last)).inflate(_ringReach);
        expect(item.top, greaterThanOrEqualTo(view.top));
        expect(item.bottom, lessThanOrEqualTo(view.bottom));
      }
    }, variant: windows);

    testWidgets('a click on a rail item leaves the focus in the search', (
      tester,
    ) async {
      await openTasks(tester);
      await editTask(tester, 'o');
      await tester.tap(_key('command-field'), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      await expectNoRingAfterClick(tester, rail('Shutter'));
      expect(
        tester.widget<TextField>(_key('command-search')).focusNode!.hasFocus,
        isTrue,
      );
    }, variant: windows);

    testWidgets('the rail items are 30 px with 6 px between, whichever is '
        'selected', (tester) async {
      await openTasks(tester);
      await editTask(tester, 'o');
      await tester.tap(_key('command-field'), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      final labels = ['All', for (final c in CommandCategory.values) c.label];
      List<Rect> rects() => [for (final l in labels) tester.getRect(rail(l))];
      final items = rects();
      for (final (i, item) in items.indexed) {
        expect(item.height, 30);
        if (i > 0) expect(item.top - items[i - 1].bottom, 6);
      }
      await tester.tap(rail('Shutter'), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(rects(), items);
    }, variant: windows);
  });

  group('Edge blending pair', () {
    const a = ProjectorNode(
      id: 'a',
      name: 'PRJ-01',
      ipAddress: '10.0.0.1',
      x: 0,
      y: 0,
      connectionStatus: ConnectionStatus.connected,
    );
    const b = ProjectorNode(
      id: 'b',
      name: 'PRJ-02',
      ipAddress: '10.0.0.2',
      x: 200,
      y: 0,
      connectionStatus: ConnectionStatus.connected,
    );

    Future<void> openPair(WidgetTester tester, Size size) async {
      _useWindow(tester, size);
      final fake = FakeProtocolService()
        ..rawResponses.addAll({
          'QVX:EDBI0': 'EDBI0=+00001',
          'QID': 'PT-RQ35K',
          'QGL': '1',
          'QGR': '1',
          'QVX:ELWI0': 'ELWI0=+00192',
          'QVX:ERWI0': 'ERWI0=+00192',
          'QJI': '000,000,000,000',
        });
      await tester.pumpWidget(
        ProviderScope(
          overrides: [protocolServiceProvider.overrideWithValue(fake)],
          child: _opener((_) => EdgeBlendingDialog(nodes: [a, b])),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    /// The letter pill of side [letter] over the canvas (a private widget).
    Finder pill(String letter) => find.descendant(
      of: find.byWidgetPredicate(
        (w) =>
            w.runtimeType.toString() == '_ProjectorPill' &&
            (w as dynamic).letter == letter,
      ),
      matching: find.byType(InkWell),
    );

    Finder link() => find.byType(LinkChip);

    for (final (name, size) in [
      ('wide', const Size(1920, 1080)),
      ('narrow', const Size(800, 600)),
    ]) {
      testWidgets('the projector pill wears a stadium ring 2 px out, $name', (
        tester,
      ) async {
        await openPair(tester, size);
        // B is the inactive one at the start.
        await expectRingedInk(tester, pill('B'), reach: _ringReach);
        expect(tester.getSize(pill('B')).height, 24);
        expect(
          _airToContent(tester, pill('B')),
          greaterThanOrEqualTo(_wantedAir),
        );
        await expectRingedInk(tester, pill('A'), reach: _ringReach);
        expect(
          _airToContent(tester, pill('A')),
          greaterThanOrEqualTo(_wantedAir),
        );
      }, variant: windows);
    }

    testWidgets('the projector pill picks its projector on Enter', (
      tester,
    ) async {
      await openPair(tester, const Size(1920, 1080));
      // The Link chip names the partner of the active projector.
      String label() => tester
          .widget<Text>(
            find.descendant(of: link(), matching: find.byType(Text)),
          )
          .data!;
      expect(label(), 'Linked with B Left');
      await expectActivatedByKeys(
        tester,
        pill('B'),
        state: label,
        spaceToo: false,
      );
      expect(label(), 'Linked with A Right');
    }, variant: windows);

    testWidgets('the projector pill keeps the focus and one ring on keys', (
      tester,
    ) async {
      await openPair(tester, const Size(1920, 1080));
      await _expectKeepsFocusOnKeys(tester, pill('B'));
    }, variant: windows);

    testWidgets('the projector pill shows no ring after a mouse click', (
      tester,
    ) async {
      await openPair(tester, const Size(1920, 1080));
      await expectNoRingAfterClick(tester, pill('B'));
    }, variant: windows);

    testWidgets('the Link chip wears a stadium ring and toggles on keys', (
      tester,
    ) async {
      await openPair(tester, const Size(1920, 1080));
      await expectRingedInk(tester, link(), reach: _ringReach);
      expect(tester.getSize(inkOf(link())).height, 24);
      expect(_airToContent(tester, link()), greaterThanOrEqualTo(_wantedAir));
      String label() => tester
          .widget<Text>(
            find.descendant(of: link(), matching: find.byType(Text)),
          )
          .data!;
      await expectActivatedByKeys(tester, link(), state: label);
      await _expectKeepsFocusOnKeys(tester, link());
    }, variant: windows);

    testWidgets('the Link chip shows no ring after a mouse click', (
      tester,
    ) async {
      await openPair(tester, const Size(1920, 1080));
      await expectNoRingAfterClick(tester, link());
    }, variant: windows);
  });

  group('Preferences', () {
    Future<void> openPrefs(WidgetTester tester, {Size? size}) async {
      _useWindow(tester, size ?? const Size(800, 600));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            protocolServiceProvider.overrideWithValue(FakeProtocolService()),
          ],
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: const Scaffold(body: PreferencesDialog()),
          ),
        ),
      );
      // Stays: the dialog lists the OS network interfaces on the real clock
      // and shows no signal when done, so there is no condition to poll.
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 300)),
      );
      await tester.pumpAndSettle();
    }

    /// The navigation item of section [label] (a private widget).
    Finder nav(String label) => find.descendant(
      of: find.byWidgetPredicate(
        (w) =>
            w.runtimeType.toString() == '_NavItem' &&
            (w as dynamic).label == label,
      ),
      matching: find.byType(InkWell),
    );

    const sections = [
      'General',
      'Confirmations',
      'Alerts',
      'OSC',
      'Web Access',
    ];

    testWidgets('the section items are 34 px with 6 px between, labels and '
        'icons where they were with 38 px items 2 px apart', (tester) async {
      await openPrefs(tester);
      // The label's right edge, per item, as it was (800 x 600 window).
      const labelRight = [215.0, 215.0, 215.0, 195.0, 195.0];
      final items = [for (final s in sections) tester.getRect(nav(s))];
      for (final (i, label) in sections.indexed) {
        final item = nav(label);
        final icon = find.descendant(of: item, matching: find.byType(Icon));
        final text = find.descendant(of: item, matching: find.byType(Text));
        final top = 106.0 + 40 * i;
        // Recorded with 38 px items 2 px apart (the 40 px pitch).
        _expectRect(tester.getRect(icon), 60, top, 80, top + 20);
        _expectRect(tester.getRect(text), 92, top, labelRight[i], top + 20);
        expect(items[i].height, 34);
        if (i > 0) expect(items[i].top - items[i - 1].bottom, 6);
      }
    }, variant: windows);

    testWidgets('a section item ring clears the items around it', (
      tester,
    ) async {
      await openPrefs(tester);
      // Under the selected General, between two others, and the last.
      for (final label in ['Confirmations', 'OSC', 'Web Access']) {
        await expectRingedInk(tester, nav(label), reach: _ringReach);
        final ring = tester.getRect(nav(label)).inflate(_ringReach);
        for (final other in sections) {
          if (other == label) continue;
          expect(
            ring.overlaps(tester.getRect(nav(other))),
            isFalse,
            reason: 'the ring of $label over the item $other',
          );
        }
      }
    }, variant: windows);

    testWidgets('a section item wears a stadium ring 2 px out', (tester) async {
      await openPrefs(tester);
      for (final label in ['Alerts', 'General', 'Web Access']) {
        expect(tester.getSize(nav(label)).height, 34);
        await expectRingedInk(tester, nav(label), reach: _ringReach);
        expect(
          _airToContent(tester, nav(label)),
          greaterThanOrEqualTo(_wantedAir),
        );
      }
    }, variant: windows);

    testWidgets('a section item opens its section on Enter', (tester) async {
      await openPrefs(tester);
      // The item and the page heading both say the name.
      await expectActivatedByKeys(
        tester,
        nav('Alerts'),
        state: () => find.text('Alerts').evaluate().length,
        spaceToo: false,
      );
    }, variant: windows);

    testWidgets('a section item keeps the focus and one ring on keys', (
      tester,
    ) async {
      await openPrefs(tester);
      await _expectKeepsFocusOnKeys(tester, nav('Alerts'));
    }, variant: windows);

    testWidgets('a section item shows no ring after a mouse click', (
      tester,
    ) async {
      await openPrefs(tester);
      await expectNoRingAfterClick(tester, nav('OSC'));
    }, variant: windows);
  });
}
