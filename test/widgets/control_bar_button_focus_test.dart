import 'dart:convert';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/services/panasonic_protocol_service.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/lens_commands.dart';
import 'package:projector_grid/features/workspace/presentation/providers/active_alerts_request_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/custom_commands_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/event_log_request_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/selection_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/ring_focus.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/control_bar.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/control_bar/control_bar_parts.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/control_bar/lens_card.dart';

import '../helpers/app_harness.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/focus_ring_probe.dart';
import '../helpers/provider_harness.dart';
import '../helpers/test_config_dir.dart';
import '../helpers/workspace_button_ring.dart';

/// The Material button a [CommandButton] builds.
Finder _buttonOf(Finder command) => find.descendant(
  of: command,
  matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
);

Finder _command(String label, {bool? tonal}) => find.byWidgetPredicate(
  (w) =>
      w is CommandButton &&
      w.label == label &&
      (tonal == null || w.tonal == tonal),
);

void main() {
  final configDir = useTempConfigDir();
  pinTraditionalHighlight();

  late FakeProtocolService fake;

  setUp(() {
    fake = FakeProtocolService()
      ..pollResults['10.0.0.1'] = (ProbeResult.online, telemetry())
      ..pollResults['10.0.0.2'] = (ProbeResult.online, telemetry());
  });

  /// The bar on the right of a tall window, [lockedIds] lens-locked and every
  /// node in [selected] selected.
  Future<ProviderContainer> pumpBar(
    WidgetTester tester, {
    Set<String> selected = const {'1'},
    Set<String> lockedIds = const {},
    List<(String, String)> commands = const [],
    Size size = const Size(1280, 1600),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [protocolServiceProvider.overrideWithValue(fake)],
        child: MaterialApp(
          theme: AppTheme.darkTheme,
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
    for (final (name, command) in commands) {
      container.read(customCommandsProvider.notifier).add(name, command);
    }
    container.read(workspaceProvider.notifier).setNodes([
      for (final id in ['1', '2'])
        node(id).copyWith(lensLocked: lockedIds.contains(id)),
    ]);
    container.read(selectionProvider.notifier).set(selected);
    await tester.pumpAndSettle();
    return container;
  }

  group('command buttons', () {
    testWidgets('an outlined one wears the 10 px ring around its 36 px face', (
      tester,
    ) async {
      await pumpBar(tester);
      for (final label in ['On', 'Standby', 'Open', 'Close']) {
        final button = _buttonOf(_command(label).first);
        await expectRingedButton(
          tester,
          button,
          radius: commandButtonRadius,
          face: Size(tester.getSize(button).width, 36),
        );
      }
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

    testWidgets('a tonal send button wears the same ring', (tester) async {
      await pumpBar(tester);
      // The test pattern card's Show button is the family's send button.
      await tester.tap(find.byKey(const ValueKey('test-pattern-off')));
      await tester.pumpAndSettle();
      final send = _buttonOf(_command('Show', tonal: true).first);
      expect(send, findsOneWidget);
      await expectRingedButton(
        tester,
        send,
        radius: commandButtonRadius,
        face: Size(tester.getSize(send).width, 36),
      );
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

    testWidgets('the rows keep their rects with the ring on', (tester) async {
      await pumpBar(tester);
      final on = _buttonOf(_command('On').first);
      final standby = _buttonOf(_command('Standby').first);
      final onRect = tester.getRect(on);
      final standbyRect = tester.getRect(standby);
      await tabOnto(tester, on);
      await tabOnto(tester, standby);
      expect(tester.getRect(on), onRect);
      expect(tester.getRect(standby), standbyRect);
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

    testWidgets('Enter and Space press a focused button once each', (
      tester,
    ) async {
      await pumpBar(tester);
      final on = _buttonOf(_command('On').first);
      await tabOnto(tester, on);
      final before = fake.sentCommands.length;
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(fake.sentCommands.length, before + 1);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pumpAndSettle();
      expect(fake.sentCommands.length, before + 2);
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
  });

  group('lens buttons', () {
    testWidgets('a lens step button wears a circle ring', (tester) async {
      await pumpBar(tester);
      // The shift cross is 38 px, the Focus and Zoom rows 36 px.
      for (final (key, size) in [
        (lensButtonKey('lens', LensDirection.up, LensSpeed.fast), 38.0),
        (lensButtonKey('lens', LensDirection.left, LensSpeed.slow), 38.0),
        (lensButtonKey('focus', LensDirection.right, LensSpeed.normal), 36.0),
      ]) {
        final button = find.descendant(
          of: find.byKey(key),
          matching: find.byType(OutlinedButton),
        );
        await expectRingedButton(
          tester,
          button,
          radius: size / 2,
          face: Size.square(size),
          distance: 1,
        );
      }
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

    testWidgets('a step ring stops at its neighbours\' outlines', (
      tester,
    ) async {
      await pumpBar(tester);
      // The cross's row, left to right, and the Focus row: every pair is 3 px
      // apart, and a ring (3 px out) reaches the neighbour's edge, no further.
      for (final prefix in ['lens', 'focus', 'zoom']) {
        final row = [
          for (final speed in LensSpeed.values)
            for (final dir in [LensDirection.left, LensDirection.right])
              find.byKey(lensButtonKey(prefix, dir, speed)),
        ];
        final rects = [
          for (final f in row)
            if (f.evaluate().isNotEmpty) tester.getRect(f),
        ];
        for (final a in rects) {
          for (final b in rects) {
            if (identical(a, b) || a == b) continue;
            expect(a.inflate(3).overlaps(b), isFalse, reason: '$prefix $a $b');
          }
        }
      }
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

    testWidgets('Home position wears a circle ring around its 30 px face', (
      tester,
    ) async {
      await pumpBar(tester);
      await expectRingedButton(
        tester,
        find.byKey(const ValueKey('lens-home')),
        radius: 15,
        face: const Size(30, 30),
      );
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

    for (final (name, selected, locked) in [
      ('none locked', {'1'}, <String>{}),
      ('all locked', {'1'}, {'1'}),
      ('some locked', {'1', '2'}, {'1'}),
    ]) {
      testWidgets('the lens lock wears a circle ring, $name', (tester) async {
        await pumpBar(tester, selected: selected, lockedIds: locked);
        await expectRingedButton(
          tester,
          find.byKey(const ValueKey('lens-lock')),
          radius: 15,
          face: const Size(30, 30),
        );
      }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
    }

    testWidgets('the partial-lock dot keeps its place under the ring', (
      tester,
    ) async {
      await pumpBar(tester, selected: {'1', '2'}, lockedIds: {'1'});
      final lock = find.byKey(const ValueKey('lens-lock'));
      final dot = find.byKey(const ValueKey('lens-lock-partial'));
      final lockRect = tester.getRect(lock);
      final dotRect = tester.getRect(dot);
      await tabOnto(tester, lock);
      expect(tester.getRect(lock), lockRect);
      expect(tester.getRect(dot), dotRect);
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
  });

  testWidgets('a filled favourite slot wears the 10 px ring', (tester) async {
    File('${configDir().path}/test_pattern_favorites.json')
        .writeAsStringSync(jsonEncode(['OTS:87', null, null, null]));
    await pumpBar(tester);
    final slot = find.descendant(
      of: find.byKey(const ValueKey('favorite-slot-0')),
      matching: find.byType(OutlinedButton),
    );
    await expectRingedButton(
      tester,
      slot,
      radius: commandButtonRadius,
      face: Size(tester.getSize(slot).width, 36),
    );
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  // A bar that scrolls: every stop Tab (and Shift+Tab) makes inside it ends
  // with its whole ring in view, not under the viewport's edge.
  group('Tab through a scrolling bar', () {
    for (final size in const [Size(1280, 560), Size(1920, 1080)]) {
      for (final tab in ['General', 'System', 'Custom']) {
        for (final reverse in [false, true]) {
          testWidgets('$tab at ${size.width.toInt()} x ${size.height.toInt()}, '
              '${reverse ? 'Shift+Tab' : 'Tab'}: no ring cut', (tester) async {
            await pumpBar(
              tester,
              size: size,
              commands: [('Dynamic', 'OSH:1'), ('Second', 'OSH:0')],
            );
            await tester.tap(find.text(tab));
            await tester.pumpAndSettle();
            final walk = await tabWalkCuts(
              tester,
              find.byType(ControlBar),
              reverse: reverse,
            );
            expect(walk.stopsInside, greaterThan(3));
            expect(walk.cuts, isEmpty);
          }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
        }
      }
    }

    for (final size in const [
      Size(1920, 1080),
      Size(1280, 560),
      Size(800, 600),
    ]) {
      for (final tab in ['General', 'System']) {
        for (final reverse in [false, true]) {
          testWidgets('the main window at ${size.width.toInt()} x '
              '${size.height.toInt()}, $tab, '
              '${reverse ? 'Shift+Tab' : 'Tab'}: no ring cut', (tester) async {
            await pumpApp(tester, fake);
            tester.view.physicalSize = size;
            final c = appContainer(tester);
            c.read(workspaceProvider.notifier).setNodes([node('1')]);
            c.read(selectionProvider.notifier).set({'1'});
            await tester.pumpAndSettle();
            await tester.tap(find.text(tab));
            await tester.pumpAndSettle();
            final walk = await tabWalkCuts(
              tester,
              find.byType(ControlBar),
              steps: 120,
              reverse: reverse,
            );
            expect(walk.stopsInside, greaterThan(10));
            expect(walk.cuts, isEmpty);
          }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
        }
      }
    }

    // The whole bar (tab strip and cards) is one traversal group in build
    // order, the zoom buttons another: a full Tab cycle visits the tabs, every
    // bar stop and the zoom buttons once each, from the top of the bar and
    // from its bottom scroll offset, at any window size and with a panel open,
    // and Shift+Tab visits the same stops in exact reverse.
    for (final size in const [
      Size(1280, 560),
      Size(800, 600),
      Size(1920, 1080),
    ]) {
      for (final panel in ['no panel', 'event log', 'alerts']) {
        for (final fromBottom in [false, true]) {
          testWidgets(
            'Tab cycle at ${size.width.toInt()} x ${size.height.toInt()}, '
            '$panel, ${fromBottom ? 'bar scrolled down' : 'bar at the top'}',
            (tester) async {
              await pumpApp(tester, fake);
              tester.view.physicalSize = size;
              final c = appContainer(tester);
              c.read(workspaceProvider.notifier).setNodes([node('1')]);
              c.read(selectionProvider.notifier).set({'1'});
              switch (panel) {
                case 'event log':
                  c.read(eventLogRequestProvider.notifier).show();
                case 'alerts':
                  c.read(activeAlertsRequestProvider.notifier).open();
              }
              await tester.pumpAndSettle();
              if (fromBottom) {
                final scrollable = tester.state<ScrollableState>(
                  find
                      .descendant(
                        of: find.byType(ControlBar),
                        matching: find.byType(Scrollable),
                      )
                      .first,
                );
                scrollable.position.jumpTo(scrollable.position.maxScrollExtent);
                await tester.pumpAndSettle();
              }
              final bar = find.byType(ControlBar);
              final tabs = find.byKey(const ValueKey('control-bar-tabs'));
              final zoom = find.ancestor(
                of: find.byWidgetPredicate(
                  (w) =>
                      w is Icon &&
                      (w.icon == Icons.zoom_in || w.icon == Icons.zoom_out),
                ),
                matching: find.byType(IconButton),
              );
              String region() {
                if (hasFocusInside(tester, tabs)) return 'tabs';
                if (hasFocusInside(tester, bar)) return 'bar';
                for (var z = 0; z < zoom.evaluate().length; z++) {
                  if (hasFocusInside(tester, zoom.at(z))) return 'zoom';
                }
                return 'other';
              }

              // Forward until a stop comes round again: that is the cycle
              // (a popover may hold the first stops before it).
              final stops = <FocusNode>[];
              final regions = <String>[];
              var cycleStart = -1;
              for (var i = 0; i < 200 && cycleStart < 0; i++) {
                await tester.sendKeyEvent(LogicalKeyboardKey.tab);
                await tester.pump();
                final node = FocusManager.instance.primaryFocus!;
                final seen = stops.indexOf(node);
                if (seen >= 0) {
                  cycleStart = seen;
                } else {
                  stops.add(node);
                  regions.add(region());
                }
              }
              expect(cycleStart, greaterThanOrEqualTo(0), reason: 'a cycle');
              final cycle = stops.sublist(cycleStart);
              final cycleRegions = regions.sublist(cycleStart);
              expect(cycleRegions.where((r) => r == 'tabs').length, 2);
              expect(cycleRegions.where((r) => r == 'zoom').length, 2);
              expect(
                cycleRegions.where((r) => r == 'bar').length,
                greaterThan(35),
                reason: 'every bar stop, once',
              );
              // The tab strip leads straight into the first card, and the bar
              // is one unbroken run: build order, not geometry.
              final tabsAt = cycleRegions.indexOf('tabs');
              final barAt = cycleRegions.indexOf('bar');
              expect(barAt, tabsAt + 2);
              final barRun = cycleRegions
                  .sublist(barAt)
                  .takeWhile((r) => r == 'bar');
              expect(
                barRun.length,
                cycleRegions.where((r) => r == 'bar').length,
              );
              // Back from the first stop of the cycle: the same stops, last
              // first.
              final back = <FocusNode>[];
              for (var i = 0; i < cycle.length - 1; i++) {
                await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
                await tester.sendKeyEvent(LogicalKeyboardKey.tab);
                await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
                await tester.pump();
                back.add(FocusManager.instance.primaryFocus!);
              }
              expect(back, [...cycle.reversed].take(cycle.length - 1).toList());
            },
            variant: TargetPlatformVariant.only(TargetPlatform.windows),
          );
        }
      }
    }

    testWidgets('a click on a control near the edge does not scroll the bar', (
      tester,
    ) async {
      await pumpBar(tester, size: const Size(1280, 560));
      final up = find.byKey(
        lensButtonKey('lens', LensDirection.up, LensSpeed.normal),
      );
      await tester.ensureVisible(up);
      await tester.pumpAndSettle();
      final position = Scrollable.of(tester.element(up)).position;
      final before = position.pixels;
      await tester.tap(up, kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(position.pixels, before);
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
  });

  testWidgets('Run and more are 6 px apart, more has 4 px to the list edge', (
    tester,
  ) async {
    await pumpBar(tester, commands: [('Dynamic', 'OSH:1')]);
    await tester.tap(find.text('Custom'));
    await tester.pumpAndSettle();
    final run = tester.getRect(find.byType(CommandButton).first);
    final more = tester.getRect(
      find
          .ancestor(
            of: find.byIcon(Icons.more_vert),
            matching: find.byType(IconButton),
          )
          .first,
    );
    final list = tester.getRect(find.byType(ReorderableListView));
    expect(more.left - run.right, 6);
    // The ring reaches 4 px: 2 px of air before Run, and room to the list.
    expect(more.inflate(6).overlaps(run), isFalse);
    expect(list.right - more.right, greaterThanOrEqualTo(4));
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('a ringed button in a menu anchor opens the menu; Escape gives '
      'the focus and the ring back', (tester) async {
    await pumpBar(tester, commands: [('Dynamic', 'OSH:1')]);
    await tester.tap(find.text('Custom'));
    await tester.pumpAndSettle();
    final more = find
        .ancestor(
          of: find.byIcon(Icons.more_vert),
          matching: find.byType(IconButton),
        )
        .first;
    await tabOnto(tester, more);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text('Delete'), findsOneWidget, reason: 'the menu is open');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Delete'), findsNothing);
    expect(hasFocusInside(tester, more), isTrue);
    expect(shownFocusRing(tester, more), isNotNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('the more button of a custom command wears the pill ring', (
    tester,
  ) async {
    await pumpBar(tester, commands: [('Dynamic', 'OSH:1')]);
    await tester.tap(find.text('Custom'));
    await tester.pumpAndSettle();
    final more = find
        .ancestor(
          of: find.byIcon(Icons.more_vert),
          matching: find.byType(IconButton),
        )
        .first;
    await expectRingedButton(
      tester,
      more,
      radius: RingFocus.buttonRadius,
      face: const Size(34, 32),
    );
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
}
