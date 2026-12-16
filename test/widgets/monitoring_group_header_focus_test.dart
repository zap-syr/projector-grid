import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/features/workspace/domain/monitoring_view_settings.dart';
import 'package:projector_grid/features/workspace/domain/projector_group.dart';
import 'package:projector_grid/features/workspace/presentation/providers/monitoring_view_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/monitoring/monitoring_group_header.dart';

import '../helpers/app_fonts.dart';
import '../helpers/app_harness.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/focus_ring_probe.dart';
import '../helpers/provider_harness.dart';
import '../helpers/test_config_dir.dart';
import '../helpers/workspace_button_ring.dart';

void main() {
  useTempConfigDir();
  pinTraditionalHighlight();
  setUpAll(loadAppFonts);
  final windows = TargetPlatformVariant.only(TargetPlatform.windows);

  /// Monitoring in a [size] window with six projectors in Main stage and
  /// two ungrouped ones, so the Ungrouped header is half below the fold (the
  /// table builds only what is in view).
  Future<ProviderContainer> showMonitoring(
    WidgetTester tester, {
    Size size = const Size(800, 600),
    MonitoringViewMode mode = MonitoringViewMode.table,
  }) async {
    await pumpApp(tester, FakeProtocolService());
    tester.view.physicalSize = size;
    final c = appContainer(tester);
    c.read(workspaceProvider.notifier)
      ..setGroups(const [
        ProjectorGroup(id: 'g1', name: 'Main stage', color: 0xFF3B82F6),
      ])
      ..setNodes([
        for (var i = 1; i <= 6; i++) node('$i', groupId: 'g1'),
        node('11'),
        node('12'),
      ]);
    c.read(monitoringViewProvider.notifier).setMode(mode);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit2);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    return c;
  }

  Finder headerInk(String name) => find.descendant(
    of: find.byWidgetPredicate(
      (w) =>
          w is MonitoringGroupHeader &&
          (w.section.group?.name ?? 'Ungrouped') == name,
    ),
    matching: find.byType(InkWell),
  );

  Finder nameOf(String name) => find.descendant(
    of: find.byWidgetPredicate(
      (w) =>
          w is MonitoringGroupHeader &&
          (w.section.group?.name ?? 'Ungrouped') == name,
    ),
    matching: find.text(name),
  );

  ScrollPosition horizontal(WidgetTester tester) => tester
      .state<ScrollableState>(
        find
            .ancestor(
              of: headerInk('Main stage'),
              matching: find.byWidgetPredicate(
                (w) => w is Scrollable && w.axis == Axis.horizontal,
              ),
            )
            .first,
      )
      .position;

  ScrollPosition vertical(WidgetTester tester) => tester
      .state<ScrollableState>(
        find
            .ancestor(
              of: headerInk('Main stage'),
              matching: find.byWidgetPredicate(
                (w) => w is Scrollable && w.axis == Axis.vertical,
              ),
            )
            .first,
      )
      .position;

  /// With the header focused by Tab: the focus ring shows on all four sides
  /// inside the view, with the name inside it.
  void expectRingAroundWhatIsInView(
    WidgetTester tester,
    String name,
    ScrollPosition position,
  ) {
    final ink = headerInk(name);
    final ring = shownFocusRing(tester, ink);
    expect(ring, isNotNull, reason: '$name wears the ring');
    expect(ring!.outside, isFalse);
    final rect = tester.getRect(ink);
    final view = tester.getRect(
      find
          .ancestor(
            of: ink,
            matching: find.byWidgetPredicate(
              (w) => w is Scrollable && w.axis == Axis.horizontal,
            ),
          )
          .first,
    );
    // Every side of the ring is in view.
    expect(rect.left, greaterThanOrEqualTo(view.left - 0.01), reason: name);
    expect(rect.right, lessThanOrEqualTo(view.right + 0.01), reason: name);
    expect(rect.top, greaterThanOrEqualTo(view.top - 0.01), reason: name);
    expect(rect.bottom, lessThanOrEqualTo(view.bottom + 0.01), reason: name);
    // The name is inside it.
    final text = tester.getRect(nameOf(name));
    expect(rect.deflate(2).contains(text.topLeft), isTrue, reason: name);
    expect(rect.deflate(2).contains(text.bottomRight), isTrue, reason: name);
  }

  group('at 800 x 600, in a table wider than the window', () {
    testWidgets('the table really is wider than the view', (tester) async {
      await showMonitoring(tester);
      expect(horizontal(tester).maxScrollExtent, greaterThan(300));
    }, variant: windows);

    for (final offset in [0.0, 250.0]) {
      testWidgets('Tab onto the headers leaves the horizontal offset alone, '
          'offset ${offset.round()}', (tester) async {
        await showMonitoring(tester);
        horizontal(tester).jumpTo(offset);
        await tester.pumpAndSettle();
        final x = horizontal(tester).pixels;
        for (final name in ['Main stage', 'Ungrouped']) {
          expect(await tabOnto(tester, headerInk(name)), isTrue, reason: name);
          await tester.sendKeyEvent(LogicalKeyboardKey.shiftLeft);
          await tester.pumpAndSettle();
          expect(horizontal(tester).pixels, x, reason: '$name: no sideways');
          expectRingAroundWhatIsInView(tester, name, horizontal(tester));
        }
      }, variant: windows);
    }

    testWidgets('a header below the fold still scrolls into view', (
      tester,
    ) async {
      await showMonitoring(tester);
      final before = vertical(tester).pixels;
      final view = tester.getRect(
        find
            .ancestor(
              of: headerInk('Main stage'),
              matching: find.byWidgetPredicate(
                (w) => w is Scrollable && w.axis == Axis.horizontal,
              ),
            )
            .first,
      );
      expect(
        tester.getRect(headerInk('Ungrouped')).bottom,
        greaterThan(view.bottom),
        reason: 'Ungrouped starts below the view',
      );
      expect(await tabOnto(tester, headerInk('Ungrouped')), isTrue);
      await tester.pumpAndSettle();
      expect(vertical(tester).pixels, greaterThan(before));
      expect(
        tester.getRect(headerInk('Ungrouped')).bottom,
        lessThanOrEqualTo(view.bottom + 0.01),
      );
    }, variant: windows);

    testWidgets('the band keeps its full width and the control the view\'s', (
      tester,
    ) async {
      await showMonitoring(tester);
      final position = horizontal(tester);
      for (final offset in [0.0, 250.0, position.maxScrollExtent]) {
        position.jumpTo(offset);
        await tester.pumpAndSettle();
        final ink = tester.getRect(headerInk('Main stage'));
        expect(ink.width, closeTo(position.viewportDimension, 0.01));
        expect(
          ink.left,
          closeTo(
            tester.getTopLeft(find.byType(MonitoringGroupHeader).first).dx +
                offset,
            0.01,
          ),
        );
      }
    }, variant: windows);

    testWidgets('a click on the visible part still folds the group', (
      tester,
    ) async {
      final c = await showMonitoring(tester);
      horizontal(tester).jumpTo(250);
      await tester.pumpAndSettle();
      expect(c.read(monitoringViewProvider).collapsed, isEmpty);
      await tester.tap(nameOf('Main stage'), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(c.read(monitoringViewProvider).collapsed, hasLength(1));
    }, variant: windows);
  });

  testWidgets('a header keeps focus and its ring through Enter and Space', (
    tester,
  ) async {
    final c = await showMonitoring(tester);
    final ink = headerInk('Main stage');
    expect(await tabOnto(tester, ink), isTrue);
    for (final key in [LogicalKeyboardKey.enter, LogicalKeyboardKey.space]) {
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
      expect(hasFocusInside(tester, ink), isTrue, reason: 'after $key');
      expect(shownFocusRing(tester, ink), isNotNull);
    }
    expect(c.read(monitoringViewProvider).collapsed, isEmpty);
  }, variant: windows);

  group('the cards view', () {
    testWidgets('a header takes the whole band and rings', (tester) async {
      await showMonitoring(tester, mode: MonitoringViewMode.cards);
      final ink = headerInk('Main stage');
      expect(await tabOnto(tester, ink), isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();
      expect(shownFocusRing(tester, ink), isNotNull);
      final band = tester.getRect(find.byType(MonitoringGroupHeader).first);
      expect(tester.getRect(ink), band);
    }, variant: windows);
  });
}
