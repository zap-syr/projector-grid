import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/app_scrollbar.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/confirm_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/dialog_parts.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/projector_workspace.dart';

import '../helpers/fake_protocol_service.dart';
import '../helpers/provider_harness.dart';
import '../helpers/scrollbar_probe.dart';
import '../helpers/test_config_dir.dart';

/// The thumb painted by the [n]th AppScrollbar in the tree (document order).
PaintedThumb? _thumbN(WidgetTester tester, int n) =>
    paintedThumb(tester, find.byType(AppScrollbar).at(n));

ColorScheme _scheme(Brightness b) => windowsTheme(b).colorScheme;

Widget _confirmApp({required ThemeMode mode}) => MaterialApp(
  theme: windowsTheme(Brightness.light),
  darkTheme: windowsTheme(Brightness.dark),
  themeMode: mode,
  home: Builder(
    builder: (context) => TextButton(
      onPressed: () => showDialog<void>(
        context: context,
        builder: (_) => ConfirmDialog<String>(
          icon: Icons.tune,
          title: 'Apply?',
          targets: [
            for (var i = 0; i < 12; i++)
              ConfirmTarget(model: 'RZ34K', address: '192.168.0.${10 + i}'),
          ],
          actions: const [ConfirmAction(label: 'OK', value: 'ok')],
        ),
      ),
      child: const Text('open'),
    ),
  ),
);

void main() {
  useTempConfigDir();

  testWidgets('a theme switch under an open dialog recolours the thumb', (
    tester,
  ) async {
    await tester.pumpWidget(_confirmApp(mode: ThemeMode.dark));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    final bar = find.byType(ConfirmDialog<String>);
    expect(
      argbOf(paintedThumb(tester, bar)!.color),
      argbOf(AppScrollbar.thumbColors(_scheme(Brightness.dark)).idle),
    );
    await tester.pumpWidget(_confirmApp(mode: ThemeMode.light));
    await tester.pumpAndSettle();
    expect(
      argbOf(paintedThumb(tester, bar)!.color),
      argbOf(AppScrollbar.thumbColors(_scheme(Brightness.light)).idle),
    );

    // Hovered, then switched back to dark.
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(5, 5));
    addTearDown(mouse.removePointer);
    await tester.pump();
    await mouse.moveTo(paintedThumbRect(tester, bar)!.center);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(
      argbOf(paintedThumb(tester, bar)!.color),
      argbOf(AppScrollbar.thumbColors(_scheme(Brightness.light)).hover),
    );
    await tester.pumpWidget(_confirmApp(mode: ThemeMode.dark));
    await tester.pumpAndSettle();
    expect(
      argbOf(paintedThumb(tester, bar)!.color),
      argbOf(AppScrollbar.thumbColors(_scheme(Brightness.dark)).hover),
    );
  });

  testWidgets('a dialog closed mid hover leaves no ticker or error behind', (
    tester,
  ) async {
    await tester.pumpWidget(_confirmApp(mode: ThemeMode.dark));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(5, 5));
    addTearDown(mouse.removePointer);
    for (var i = 0; i < 4; i++) {
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      // Close while the hover animation is running.
      await mouse.moveTo(
        paintedThumbRect(tester, find.byType(ConfirmDialog<String>))!.center,
      );
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      await mouse.moveTo(const Offset(5, 5));
      expect(find.byType(ConfirmDialog<String>), findsNothing);
      expect(tester.takeException(), isNull, reason: 'round $i');
    }
    await tester.pumpWidget(const SizedBox());
    expect(tester.binding.transientCallbackCount, 0);
  });

  group('a dialog body whose content grows and shrinks', () {
    testWidgets('shows the thumb while it overflows and drops it at once', (
      tester,
    ) async {
      final rows = ValueNotifier<int>(3);
      addTearDown(rows.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: windowsTheme(Brightness.dark),
          home: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 300,
                height: 200,
                child: ValueListenableBuilder<int>(
                  valueListenable: rows,
                  builder: (_, n, _) => DialogScrollBody(
                    child: Column(
                      children: [
                        for (var i = 0; i < n; i++)
                          SizedBox(height: 30, child: Text('line $i')),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(_thumbN(tester, 0), isNull);
      rows.value = 30;
      await tester.pump();
      await tester.pump();
      expect(
        argbOf(_thumbN(tester, 0)!.color),
        argbOf(AppScrollbar.thumbColors(_scheme(Brightness.dark)).idle),
      );
      rows.value = 3;
      await tester.pump();
      await tester.pump();
      expect(_thumbN(tester, 0), isNull);
    });

    testWidgets('follows a window resize', (tester) async {
      tester.view.physicalSize = const Size(800, 600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: windowsTheme(Brightness.dark),
          home: Scaffold(
            body: DialogScrollBody(
              child: Column(
                children: [
                  for (var i = 0; i < 12; i++)
                    SizedBox(height: 40, child: Text('line $i')),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(_thumbN(tester, 0), isNull);
      tester.view.physicalSize = const Size(800, 300);
      await tester.pump();
      await tester.pump();
      expect(_thumbN(tester, 0), isNotNull);
      tester.view.physicalSize = const Size(800, 900);
      await tester.pump();
      await tester.pump();
      expect(_thumbN(tester, 0), isNull);
    });
  });

  testWidgets('the Controls canvas: a nested pair, each bar on its own axis', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          protocolServiceProvider.overrideWithValue(FakeProtocolService()),
        ],
        child: MaterialApp(
          theme: windowsTheme(Brightness.dark),
          home: const Scaffold(body: ProjectorWorkspace()),
        ),
      ),
    );
    final container = ProviderScope.containerOf(
      tester.element(find.byType(ProjectorWorkspace)),
    );
    // One card far off to the corner, so the canvas scrolls both ways.
    container.read(workspaceProvider.notifier).setNodes([
      node('1', x: 40, y: 40),
      node('2', x: 4000, y: 3000),
    ]);
    await tester.pumpAndSettle();
    expect(find.byType(AppScrollbar), findsNWidgets(2));
    final vertical = _thumbN(tester, 0)!;
    final horizontal = _thumbN(tester, 1)!;
    expect(vertical.rrect.height, greaterThan(vertical.rrect.width));
    expect(horizontal.rrect.width, greaterThan(horizontal.rrect.height));
    final idle = argbOf(
      AppScrollbar.thumbColors(_scheme(Brightness.dark)).idle,
    );
    final lit = argbOf(
      AppScrollbar.thumbColors(_scheme(Brightness.dark)).hover,
    );
    expect(argbOf(vertical.color), idle);
    expect(argbOf(horizontal.color), idle);

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(300, 300));
    addTearDown(mouse.removePointer);
    await tester.pump();
    await mouse.moveTo(
      paintedThumbRect(tester, find.byType(AppScrollbar).first)!.center,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(argbOf(_thumbN(tester, 0)!.color), lit);
    expect(argbOf(_thumbN(tester, 1)!.color), idle);
    await mouse.moveTo(
      paintedThumbRect(tester, find.byType(AppScrollbar).last)!.center,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(argbOf(_thumbN(tester, 1)!.color), lit);
    expect(argbOf(_thumbN(tester, 0)!.color), idle);

    // Dragging one thumb moves only its own axis.
    final positions = tester
        .stateList<ScrollableState>(find.byType(Scrollable))
        .map((s) => s.position)
        .toList();
    double offsetOf(Axis a) => positions
        .firstWhere((p) => p.axis == a && p.maxScrollExtent > 0)
        .pixels;
    final v0 = offsetOf(Axis.vertical);
    final h0 = offsetOf(Axis.horizontal);
    var drag = await tester.startGesture(
      paintedThumbRect(tester, find.byType(AppScrollbar).first)!.center,
      kind: PointerDeviceKind.mouse,
    );
    await drag.moveBy(const Offset(0, 40));
    await drag.up();
    await tester.pump();
    expect(offsetOf(Axis.vertical), greaterThan(v0));
    expect(offsetOf(Axis.horizontal), h0);
    final v1 = offsetOf(Axis.vertical);
    drag = await tester.startGesture(
      paintedThumbRect(tester, find.byType(AppScrollbar).last)!.center,
      kind: PointerDeviceKind.mouse,
    );
    await drag.moveBy(const Offset(40, 0));
    await drag.up();
    await tester.pump();
    expect(offsetOf(Axis.horizontal), greaterThan(h0));
    expect(offsetOf(Axis.vertical), v1);
  });
}
