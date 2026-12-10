import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/presentation/providers/device_setup_account_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/easynt_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/add_projector/discover_results.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/add_projector_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/scroll_fade.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/network_setup/network_setup_columns.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/projector_network_setup_dialog.dart';

import '../helpers/app_fonts.dart';
import '../helpers/easynt_fake_device.dart';
import '../helpers/fake_easynt_service.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/test_config_dir.dart';

const _windows = [Size(1280, 720), Size(800, 600)];
const _counts = [14, 40];

String _mac(int i) => 'B8208E${i.toRadixString(16).padLeft(6, '0')}';

Future<void> _openNetwork(WidgetTester tester, Size window, int count) async {
  tester.view.physicalSize = window;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final fake = FakeEasyntService(
    devices: [
      for (var i = 1; i <= count; i++)
        easyntFakeDevice(
          mac: _mac(i),
          name: 'FAKE$i',
          serial: 'FAKESN$i',
          ip: '192.168.0.${100 + i}',
        ),
    ],
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        easyntServiceProvider.overrideWithValue(fake),
        deviceSetupAccountProvider.overrideWithValue(fakeDeviceSetupAccount),
      ],
      child: MaterialApp(
        theme: AppTheme.darkTheme,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => ProjectorNetworkSetupDialog(
                  loadInterfaces: () async => [
                    (name: 'Ethernet', address: '192.168.0.5'),
                  ],
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

Future<void> _openDiscover(WidgetTester tester, Size window, int count) async {
  tester.view.physicalSize = window;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final fake = FakeProtocolService()
    ..scanResults.addAll([
      for (var i = 1; i <= count; i++)
        {'ip': '192.168.0.${100 + i}', 'name': 'RZ34K', 'status': 'online'},
    ]);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [protocolServiceProvider.overrideWithValue(fake)],
      child: MaterialApp(
        theme: AppTheme.darkTheme,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => AddProjectorDialog(
                  existingIps: const [],
                  onAddProjectors: (_) {},
                  loadInterfaces: () async => [
                    (name: 'Ethernet', address: '192.168.0.5'),
                  ],
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Discover'));
  await tester.pumpAndSettle();
  await tester.tap(find.widgetWithText(FilledButton, 'Scan'));
  await tester.pumpAndSettle();
}

/// The vertical scrollbar's thumb in global coordinates, as it paints now.
Rect _thumb(WidgetTester tester, Finder scope) {
  final bar = find
      .descendant(of: scope, matching: find.byType(CustomPaint))
      .evaluate()
      .map((e) => e.renderObject! as RenderCustomPaint)
      .firstWhere((r) => r.foregroundPainter is ScrollbarPainter);
  final painter = bar.foregroundPainter! as ScrollbarPainter;
  final canvas = TestRecordingCanvas();
  painter.paint(canvas, bar.size);
  final draws = canvas.invocations.where(
    (i) =>
        i.invocation.memberName == #drawRRect ||
        i.invocation.memberName == #drawRect,
  );
  expect(draws, isNotEmpty, reason: 'the scrollbar paints a thumb');
  final shape = draws.last.invocation.positionalArguments.first;
  final local = shape is RRect ? shape.outerRect : shape as Rect;
  return local.shift(bar.localToGlobal(Offset.zero));
}

ScrollPosition _position(WidgetTester tester, Finder list) =>
    tester.state<ScrollableState>(list).position;

Future<void> _hover(WidgetTester tester, Finder target) async {
  final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
  await mouse.addPointer(location: Offset.zero);
  addTearDown(mouse.removePointer);
  await mouse.moveTo(tester.getCenter(target));
  await tester.pump(const Duration(milliseconds: 300));
}

({bool top, bool bottom}) _faded(WidgetTester tester, Finder scope) => tester
    .state<ScrollFadeState>(
      find.descendant(of: scope, matching: find.byType(ScrollFade)),
    )
    .faded;

void main() {
  useTempConfigDir();
  setUpAll(loadAppFonts);

  group('network setup list', () {
    final table = find.byKey(const ValueKey('network-setup-table-content'));
    final bar = find.byKey(const ValueKey('network-setup-scrollbar-vertical'));
    final list = find.descendant(of: table, matching: find.byType(Scrollable));

    // The sideways Scrollable is above the table content; the list's is the
    // one inside it.
    for (final window in _windows) {
      for (final count in _counts) {
        final w = '${window.width.toInt()} x ${window.height.toInt()}';
        testWidgets('the thumb spans the rows only: $count units, $w', (
          tester,
        ) async {
          await _openNetwork(tester, window, count);
          final position = _position(tester, list.first);
          expect(position.maxScrollExtent, greaterThan(0));
          await _hover(tester, find.byKey(ValueKey('network-row-${_mac(1)}')));
          // A scroll shows the thumb; back to the top it stays for a while.
          position.jumpTo(10);
          await tester.pump();
          position.jumpTo(0);
          await tester.pump(const Duration(milliseconds: 300));
          final firstRow = tester.getRect(
            find.byKey(ValueKey('network-row-${_mac(1)}')),
          );
          expect(_thumb(tester, bar).top, closeTo(firstRow.top, 1));

          // The bottom edge of the table, less the sideways bar's own strip
          // when the table is wider than the card.
          final wide = tester.getSize(table).width > tester.getSize(bar).width;
          final bottom =
              tester.getRect(bar).bottom - (wide ? kNetworkScrollbarTrack : 0);
          position.jumpTo(position.maxScrollExtent);
          await tester.pump(const Duration(milliseconds: 300));
          expect(_thumb(tester, bar).bottom, closeTo(bottom, 1));
        });

        testWidgets('fades follow the scroll: $count units, $w', (
          tester,
        ) async {
          await _openNetwork(tester, window, count);
          final position = _position(tester, list.first);
          expect(_faded(tester, table), (top: false, bottom: true));
          position.jumpTo(position.maxScrollExtent / 2);
          await tester.pump();
          expect(_faded(tester, table), (top: true, bottom: true));
          position.jumpTo(position.maxScrollExtent);
          await tester.pump();
          expect(_faded(tester, table), (top: true, bottom: false));
        });
      }
    }

    testWidgets('no fade when the rows fit', (tester) async {
      await _openNetwork(tester, const Size(1280, 720), 3);
      expect(_faded(tester, table), (top: false, bottom: false));
    });
  });

  group('discover list', () {
    final results = find.byType(DiscoverResults);
    final list = find.descendant(of: results, matching: find.byType(ListView));

    // The list has no bar of its own: the platform's, which tests only get
    // on a desktop target.
    final desktop = TargetPlatformVariant.only(TargetPlatform.windows);

    for (final window in _windows) {
      for (final count in _counts) {
        final w = '${window.width.toInt()} x ${window.height.toInt()}';
        testWidgets('the thumb spans the rows only: $count found, $w', (
          tester,
        ) async {
          await _openDiscover(tester, window, count);
          final position = _position(
            tester,
            find.descendant(of: list, matching: find.byType(Scrollable)),
          );
          expect(position.maxScrollExtent, greaterThan(0));
          await _hover(tester, list);
          position.jumpTo(10);
          await tester.pump();
          position.jumpTo(0);
          await tester.pump(const Duration(milliseconds: 300));
          final firstRow = tester.getTopLeft(find.text('192.168.0.101')).dy;
          final listRect = tester.getRect(list);
          // The row's text sits inside its 40 px row: compare to the list's
          // top, which is the first row's top.
          expect(firstRow, greaterThanOrEqualTo(listRect.top));
          expect(_thumb(tester, results).top, closeTo(listRect.top, 1));
          position.jumpTo(position.maxScrollExtent);
          await tester.pump(const Duration(milliseconds: 300));
          expect(_thumb(tester, results).bottom, closeTo(listRect.bottom, 1));
        }, variant: desktop);

        testWidgets('fades follow the scroll: $count found, $w', (
          tester,
        ) async {
          await _openDiscover(tester, window, count);
          final position = _position(
            tester,
            find.descendant(of: list, matching: find.byType(Scrollable)),
          );
          expect(_faded(tester, results), (top: false, bottom: true));
          position.jumpTo(position.maxScrollExtent / 2);
          await tester.pump();
          expect(_faded(tester, results), (top: true, bottom: true));
          position.jumpTo(position.maxScrollExtent);
          await tester.pump();
          expect(_faded(tester, results), (top: true, bottom: false));
        }, variant: desktop);
      }
    }

    testWidgets('no fade when the rows fit', (tester) async {
      await _openDiscover(tester, const Size(1280, 720), 2);
      expect(_faded(tester, results), (top: false, bottom: false));
    }, variant: desktop);
  });

  group('fix round 1', () {
    final scroll = find.byKey(const ValueKey('network-setup-table-scroll'));
    final selectAll = find.byKey(const ValueKey('network-select-all'));
    ScrollPosition sideways(WidgetTester tester) => tester
        .state<ScrollableState>(
          // The first is the sideways one; the list's is inside it.
          find.descendant(of: scroll, matching: find.byType(Scrollable)).first,
        )
        .position;

    testWidgets('QA-117 Tab to the select-all box reveals it while the body '
        'is scrolled sideways', (tester) async {
      await _openNetwork(tester, const Size(800, 600), 14);
      final position = sideways(tester);
      expect(position.maxScrollExtent, greaterThan(0));
      position.jumpTo(position.maxScrollExtent);
      await tester.pump();
      expect(tester.getRect(selectAll).left, lessThan(0));
      for (var i = 0; i < 12; i++) {
        final focus = FocusManager.instance.primaryFocus?.context;
        final onBox =
            focus != null &&
            (find
                    .descendant(
                      of: selectAll,
                      matching: find.byElementPredicate((e) => e == focus),
                    )
                    .evaluate()
                    .isNotEmpty ||
                focus == tester.element(selectAll));
        if (onBox) break;
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        await tester.pump();
      }
      final box = tester.getRect(selectAll);
      final view = tester.getRect(scroll);
      expect(box.left, greaterThanOrEqualTo(view.left - 0.5));
      expect(box.right, lessThanOrEqualTo(view.right + 0.5));
    });

    testWidgets('UI-R-119 a sideways wheel over the header scrolls the '
        'table', (tester) async {
      await _openNetwork(tester, const Size(800, 600), 14);
      final position = sideways(tester);
      expect(position.pixels, 0);
      final mouse = TestPointer(1, PointerDeviceKind.mouse);
      final at = tester.getCenter(selectAll) + const Offset(200, 0);
      await tester.sendEventToBinding(mouse.hover(at));
      await tester.sendEventToBinding(mouse.scroll(const Offset(60, 0)));
      await tester.pump();
      expect(position.pixels, 60);
      // The header follows the body.
      expect(
        tester.getRect(selectAll).left,
        lessThan(tester.getRect(scroll).left),
      );
      // A plain vertical wheel does nothing there; Shift + wheel is sideways.
      await tester.sendEventToBinding(mouse.scroll(const Offset(0, 40)));
      await tester.pump();
      expect(position.pixels, 60);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendEventToBinding(mouse.scroll(const Offset(0, 40)));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();
      expect(position.pixels, 100);
    });

    testWidgets('UI-R-121 the discover thumb is outside the fade', (
      tester,
    ) async {
      await _openDiscover(tester, const Size(1280, 720), 40);
      final results = find.byType(DiscoverResults);
      final thumbPaint = find.descendant(
        of: results,
        matching: find.byWidgetPredicate(
          (w) => w is CustomPaint && w.foregroundPainter is ScrollbarPainter,
        ),
      );
      expect(thumbPaint, findsWidgets);
      final masks = find.descendant(
        of: results,
        matching: find.byType(ShaderMask),
      );
      expect(masks, findsOneWidget);
      expect(
        find.descendant(of: masks, matching: thumbPaint),
        findsNothing,
        reason: 'the bar must not sit inside the faded subtree',
      );
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
  });
}
