import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/control_bar/answer_guard.dart';

/// A window with a scrolling list, a hover region and a button, and a button
/// that starts the click guard the way an answered question does.
class _Harness extends StatefulWidget {
  const _Harness();

  @override
  State<_Harness> createState() => _HarnessState();
}

class _HarnessState extends State<_Harness> {
  final scroll = ScrollController();
  var entered = false;
  var taps = 0;

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Column(
        children: [
          TextButton(
            key: const ValueKey('answer'),
            onPressed: () => absorbClicksAfterAnswer(context),
            child: const Text('Answer'),
          ),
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
          MouseRegion(
            onEnter: (_) => entered = true,
            child: const SizedBox(
              key: ValueKey('region'),
              width: 100,
              height: 40,
            ),
          ),
          TextButton(
            key: const ValueKey('other'),
            onPressed: () => taps++,
            child: const Text('Other'),
          ),
        ],
      ),
    );
  }
}

void main() {
  late _HarnessState state;

  Future<void> pumpHarness(WidgetTester tester) async {
    await tester.pumpWidget(const MaterialApp(home: _Harness()));
    state = tester.state<_HarnessState>(find.byType(_Harness));
  }

  Future<void> answerWithMouse(WidgetTester tester) async {
    await tester.tap(
      find.byKey(const ValueKey('answer')),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
  }

  final other = find.byKey(const ValueKey('other'));

  group('the click guard', () {
    testWidgets('takes a click for the double-click interval only', (
      tester,
    ) async {
      await pumpHarness(tester);
      await answerWithMouse(tester);
      await tester.pump(const Duration(milliseconds: 250));
      await tester.tap(other, kind: PointerDeviceKind.mouse);
      await tester.pump();
      expect(state.taps, 0);

      await tester.pump(const Duration(milliseconds: 600));
      await tester.tap(other, kind: PointerDeviceKind.mouse);
      await tester.pump();
      expect(state.taps, 1);
    });

    testWidgets('the wheel and hover pass the click guard', (tester) async {
      await pumpHarness(tester);
      await answerWithMouse(tester);
      await tester.pump(const Duration(milliseconds: 100));

      final list = tester.getCenter(find.byKey(const ValueKey('list')));
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.moveTo(list);
      await tester.sendEventToBinding(
        PointerScrollEvent(
          kind: PointerDeviceKind.mouse,
          position: list,
          scrollDelta: const Offset(0, 100),
        ),
      );
      await tester.pump();
      expect(state.scroll.offset, 100, reason: 'the wheel did not scroll');

      await mouse.moveTo(
        tester.getCenter(find.byKey(const ValueKey('region'))),
      );
      await tester.pump();
      expect(state.entered, isTrue, reason: 'the hover did not arrive');

      // Still inside the interval: a press is taken.
      await tester.tap(other, kind: PointerDeviceKind.mouse);
      await tester.pump();
      expect(state.taps, 0);
    });

    testWidgets('a route opened inside the interval takes its own clicks', (
      tester,
    ) async {
      await pumpHarness(tester);
      await answerWithMouse(tester);
      unawaited(
        showDialog<void>(
          context: tester.element(find.byType(_Harness)),
          builder: (_) => AlertDialog(
            title: const Text('Another question'),
            actions: [
              TextButton(
                onPressed: () => state.taps += 10,
                child: const Text('Yes'),
              ),
            ],
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(find.text('Yes'), kind: PointerDeviceKind.mouse);
      await tester.pump();
      expect(state.taps, 10);
    });
  });

  group('AnswerInput', () {
    testWidgets('tells a pointer answer from a key answer', (tester) async {
      await pumpHarness(tester);
      final input = AnswerInput();
      expect(input.byPointer, isFalse);

      await tester.tap(other, kind: PointerDeviceKind.mouse);
      await tester.pump();
      expect(input.byPointer, isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      expect(input.byPointer, isFalse);

      // A key repeat is not a new answer.
      await tester.tap(other, kind: PointerDeviceKind.mouse);
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.escape);
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.escape);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.escape);
      expect(input.byPointer, isFalse);

      input.dispose();
      await tester.tap(other, kind: PointerDeviceKind.mouse);
      await tester.pump();
      expect(input.byPointer, isFalse);
    });
  });
}
