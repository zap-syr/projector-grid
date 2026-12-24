import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/services/native_file_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/app_dropdown.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/file_window_guard.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/focus_ring.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/control_bar/panel_menu.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/control_bar/panel_popover.dart';

import '../helpers/fake_file_window.dart';
import '../helpers/workspace_button_ring.dart' show shownRingCount;

const _half = Duration(milliseconds: 500);
const _escape = LogicalKeyboardKey.escape;

/// The guard around a page of parts that hear of a press or a key in their own
/// ways. `file_window_click_test.dart` has it around the app.
void main() {
  late FakeFileWindows windows;
  late ScrollController scroll;
  late List<String> heard;
  late FocusNode keys;
  late MenuController popover;
  late TapGestureRecognizer link;

  setUp(() {
    windows = FakeFileWindows();
    scroll = ScrollController();
    heard = [];
    keys = FocusNode();
    popover = MenuController();
    link = TapGestureRecognizer()..onTap = () => heard.add('link');
  });

  tearDown(() {
    scroll.dispose();
    keys.dispose();
    link.dispose();
  });

  Future<void> pump(WidgetTester tester) => tester.pumpWidget(
    FileWindowGuard(
      child: MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              SizedBox(
                height: 120,
                child: ListView(
                  key: const ValueKey('list'),
                  controller: scroll,
                  children: [
                    for (var i = 0; i < 30; i++)
                      SizedBox(height: 40, child: Text('Row $i')),
                  ],
                ),
              ),
              Text.rich(TextSpan(text: 'Link', recognizer: link)),
              MouseRegion(
                onEnter: (_) => heard.add('enter'),
                onHover: (_) => heard.add('hover'),
                onExit: (_) => heard.add('exit'),
                child: Listener(
                  behavior: HitTestBehavior.opaque,
                  onPointerDown: (_) => heard.add('down'),
                  onPointerUp: (_) => heard.add('up'),
                  onPointerCancel: (_) => heard.add('cancel'),
                  child: const SizedBox(
                    key: ValueKey('region'),
                    width: 100,
                    height: 40,
                  ),
                ),
              ),
              Focus(
                focusNode: keys,
                onKeyEvent: (_, event) {
                  heard.add('${event.runtimeType}');
                  return KeyEventResult.ignored;
                },
                child: const SizedBox(width: 10, height: 10),
              ),
              const FocusRing(
                focused: true,
                radius: 4,
                child: SizedBox(width: 10, height: 10),
              ),
              PanelPopover(
                controller: popover,
                width: 200,
                height: 60,
                placement: (target) => target.bottomLeft,
                content: const Text('Form'),
                builder: (_, _) => const Text('Anchor'),
              ),
              PanelMenu(
                keyPrefix: 'menu',
                buttonBuilder: (_, state) => TextButton(
                  key: state.key,
                  focusNode: state.focusNode,
                  onPressed: state.onPressed,
                  child: const Text('Menu'),
                ),
                entries: [
                  PanelMenuRow(
                    id: 'row',
                    icon: Icons.add,
                    label: 'Row of the menu',
                    onPressed: () {},
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  );

  void open() => unawaited(runWindowsDialogScript(r'$dialog.ShowDialog()'));

  /// Ends the last window, after which its limit runs no more.
  Future<void> end(WidgetTester tester) async {
    windows.opened.last.end();
    await tester.pump(_half * 2);
  }

  Future<void> closeWindow(WidgetTester tester) async {
    open();
    windows.opened.last.answer(null);
    await tester.pump(const Duration(milliseconds: 60));
  }

  final region = find.byKey(const ValueKey('region'));

  testWidgets('the wheel, a trackpad and hover go on, a press does not', (
    tester,
  ) async {
    await pump(tester);
    await closeWindow(tester);
    final list = tester.getCenter(find.byKey(const ValueKey('list')));
    await tester.sendEventToBinding(
      PointerScrollEvent(
        kind: PointerDeviceKind.mouse,
        position: list,
        scrollDelta: const Offset(0, 100),
      ),
    );
    await tester.pump();
    expect(scroll.offset, 100);

    final pad = await tester.createGesture(kind: PointerDeviceKind.trackpad);
    await pad.panZoomStart(list);
    await pad.panZoomUpdate(list, pan: const Offset(0, -80));
    // It goes on in the same movement once the time is over.
    await tester.pump(_half);
    await pad.panZoomUpdate(list, pan: const Offset(0, -140));
    await pad.panZoomEnd();
    await tester.pumpAndSettle();
    expect(scroll.offset, greaterThan(200));

    await closeWindow(tester);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.moveTo(tester.getCenter(region));
    await tester.pump();
    expect(heard, ['enter', 'hover']);
    heard.clear();
    await mouse.down(tester.getCenter(region));
    await mouse.moveBy(const Offset(2, 0));
    await mouse.up();
    await tester.pump();
    expect(heard.where((h) => h != 'hover'), isEmpty);
    await tester.tap(find.text('Link'), warnIfMissed: false);
    expect(heard, isNot(contains('link')));

    await tester.pump(_half);
    await tester.tap(find.text('Link'));
    expect(heard, contains('link'));
    windows.opened.first.end();
    await end(tester);
  });

  testWidgets('a press that is down as the window closes is cancelled, with '
      'what follows of it', (tester) async {
    await pump(tester);
    open();
    final press = await tester.startGesture(tester.getCenter(region));
    windows.opened.last.answer(null);
    await tester.pump();
    await press.moveBy(const Offset(2, 0));
    await press.up();
    expect(heard, ['down', 'cancel']);
    await end(tester);
  });

  testWidgets('the repeats of a key that is down as the window closes do '
      'nothing, its release is heard of', (tester) async {
    await pump(tester);
    keys.requestFocus();
    await tester.pump();
    open();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.keyA);
    windows.opened.last.answer(null);
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.keyA);
    await tester.pump(_half * 2);
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.keyA);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyA);
    expect(heard, ['KeyDownEvent', 'KeyUpEvent']);

    heard.clear();
    await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
    expect(heard, ['KeyDownEvent', 'KeyUpEvent']);
    await end(tester);
  });

  testWidgets('a key that does nothing brings no focus ring', (tester) async {
    await pump(tester);
    await tester.tapAt(tester.getCenter(region), kind: PointerDeviceKind.mouse);
    await tester.pump();
    expect(shownRingCount(tester), 0);
    await closeWindow(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(shownRingCount(tester), 0);
    await tester.pump(_half);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(shownRingCount(tester), 1);
    await end(tester);
  });

  // What was pressed meanwhile comes after the timers that are due.
  for (final busy in [
    [505],
    [549],
    [600, 110],
    [3000, 3000],
  ]) {
    testWidgets('an app that was busy for ${busy.join(', then ')} ms takes no '
        'click made meanwhile', (tester) async {
      await pump(tester);
      open();
      windows.opened.last.answer(null);
      for (final time in busy) {
        (tester.binding as AutomatedTestWidgetsFlutterBinding).elapseBlocking(
          Duration(milliseconds: time),
        );
        await tester.pump(Duration.zero);
      }
      await tester.tap(region, warnIfMissed: false);
      expect(heard, isEmpty);
      await tester.pump(const Duration(milliseconds: 60));
      await tester.tap(region);
      expect(heard, ['down', 'up']);
      await end(tester);
    });
  }

  /// Busy for 100 ms at a time, so that every step comes late, with a click
  /// after each. Returns when the first one was taken, null for none in 5 s.
  Future<int?> firstClickTaken(WidgetTester tester) async {
    for (var time = 100; time <= 5000; time += 100) {
      (tester.binding as AutomatedTestWidgetsFlutterBinding).elapseBlocking(
        const Duration(milliseconds: 100),
      );
      await tester.pump(Duration.zero);
      await tester.tap(region, warnIfMissed: false);
      if (heard.isNotEmpty) return time;
    }
    return null;
  }

  testWidgets('an app that stays busy takes a click again after 800 ms', (
    tester,
  ) async {
    await pump(tester);
    open();
    windows.opened.last.answer(null);
    expect(await firstClickTaken(tester), 800);
    await end(tester);
  });

  testWidgets('an app that stays busy takes a click again 800 ms after a '
      'second file window, closed as the time of the first one was nearly '
      'over', (tester) async {
    await pump(tester);
    open();
    windows.opened.last.answer(null);
    for (var i = 0; i < 7; i++) {
      (tester.binding as AutomatedTestWidgetsFlutterBinding).elapseBlocking(
        const Duration(milliseconds: 100),
      );
      await tester.pump(Duration.zero);
    }
    open();
    windows.opened.last.answer(null);
    expect(await firstClickTaken(tester), 800);
    windows.opened.first.end();
    await end(tester);
  });

  testWidgets('Escape leaves a popover and a panel menu open', (tester) async {
    await pump(tester);
    popover.open();
    await tester.pumpAndSettle();
    await closeWindow(tester);
    await tester.sendKeyEvent(_escape);
    await tester.pumpAndSettle();
    expect(find.text('Form'), findsOneWidget);
    await tester.pump(_half);
    await tester.sendKeyEvent(_escape);
    await tester.pumpAndSettle();
    expect(find.text('Form'), findsNothing);
    await end(tester);

    await tester.tap(find.text('Menu'), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(find.text('Row of the menu'), findsOneWidget);
    await closeWindow(tester);
    await tester.sendKeyEvent(_escape);
    await tester.pumpAndSettle();
    expect(find.text('Row of the menu'), findsOneWidget);
    await tester.pump(_half);
    await tester.sendKeyEvent(_escape);
    await tester.pumpAndSettle();
    expect(find.text('Row of the menu'), findsNothing);
    await end(tester);
  });

  testWidgets('Escape on a dropdown leaves its dialog open', (tester) async {
    await pump(tester);
    unawaited(
      showDialog<void>(
        context: tester.element(region),
        builder: (_) => Dialog(
          child: SizedBox(
            width: 300,
            child: AppDropdown<int>(
              items: const [AppDropdownItem(value: 1, label: 'One')],
              value: 1,
              onChanged: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await closeWindow(tester);
    await tester.sendKeyEvent(_escape);
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsOneWidget);
    await tester.pump(_half);
    await tester.sendKeyEvent(_escape);
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
    await end(tester);
  });
}
