import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/confirm_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/focus_hold.dart';

import 'focus_ring_probe.dart';
import 'workspace_button_ring.dart';

/// Whether the [FocusHold] around [control] has the keyboard itself, not one
/// of the controls in it.
bool isHeldAt(WidgetTester tester, Finder control) {
  final hold = find
      .ancestor(of: control, matching: find.byType(FocusHold))
      .first;
  return FocusManager.instance.primaryFocus?.debugLabel == 'focus hold' &&
      hasFocusInside(tester, hold);
}

/// Turns [control] off from outside with the keyboard on it, in each of the
/// four places a [FocusHold] must cover, and expects every time that its hold
/// has the focus, with the only ring on screen, and that Enter and Space do
/// nothing:
///
/// - with the focus on the control
/// - behind the question the control opened, closed with Escape
/// - behind [list], opened with the mouse and closed by a click on [blank]
/// - while the app is inactive
///
/// The whole app is on screen and Tab reaches [control]; its press must open a
/// question. [turnOff] and [turnOn] change the control from outside. [traces]
/// is all that a wrong press could change (what was sent, a lock), compared
/// by value.
Future<void> expectHeldWhenOff(
  WidgetTester tester, {
  required Finder control,
  required Future<void> Function() turnOff,
  required Future<void> Function() turnOn,
  required Finder list,
  required Finder blank,
  required List<Object?> Function() traces,
}) async {
  final question = find.byType(ConfirmDialog<bool>);
  final rows = find.byType(MenuItemButton);

  Future<void> press(LogicalKeyboardKey key) async {
    await tester.sendKeyEvent(key);
    await tester.pumpAndSettle();
  }

  Future<void> click(Finder target) async {
    await tester.tap(target, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
  }

  Future<void> appState(AppLifecycleState state) async {
    tester.binding.handleAppLifecycleStateChanged(state);
    await tester.pumpAndSettle();
  }

  late List<Object?> before;
  Future<void> off() async {
    await turnOff();
    await tester.pumpAndSettle();
    before = traces();
  }

  // The focus manager follows the app's state on a desktop only.
  debugDefaultTargetPlatformOverride = TargetPlatform.windows;
  FocusManager.instance
      // ignore: invalid_use_of_visible_for_testing_member
      .listenToApplicationLifecycleChangesIfSupported();
  debugDefaultTargetPlatformOverride = null;

  final places = <String, Future<void> Function()>{
    'with the focus on it': off,
    'behind its question': () async {
      await press(LogicalKeyboardKey.enter);
      expect(question, findsOneWidget);
      await off();
      await press(LogicalKeyboardKey.escape);
      expect(question, findsNothing);
    },
    'behind an open list': () async {
      await click(list);
      expect(rows, findsWidgets);
      await off();
      expect(rows, findsWidgets);
      await click(blank);
      expect(rows, findsNothing);
    },
    'while the app is inactive': () async {
      await appState(AppLifecycleState.inactive);
      await off();
      await appState(AppLifecycleState.resumed);
    },
  };

  for (final MapEntry(key: place, value: turnOffThere) in places.entries) {
    expect(await tabOnto(tester, control), isTrue, reason: place);
    await tester.pumpAndSettle();

    await turnOffThere();

    expect(isHeldAt(tester, control), isTrue, reason: place);
    for (final key in [LogicalKeyboardKey.enter, LogicalKeyboardKey.space]) {
      await press(key);
      final reason = '${key.keyLabel}, $place';
      expect(isHeldAt(tester, control), isTrue, reason: reason);
      expect(shownRingCount(tester), 1, reason: reason);
      expect(question, findsNothing, reason: reason);
      expect(rows, findsNothing, reason: reason);
      expect(traces(), before, reason: reason);
    }

    await turnOn();
    await tester.pumpAndSettle();
  }
}
