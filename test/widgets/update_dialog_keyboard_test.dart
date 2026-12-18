import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/presentation/providers/update_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/dialog_parts.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/focus_ring.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/ring_focus.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/network_setup/press_lock.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/update_dialog.dart';

import '../helpers/app_fonts.dart';
import '../helpers/test_config_dir.dart';
import '../helpers/update_fakes.dart';

/// The footer's presses are ignored for the double-click interval after each
/// state; this waits it out.
final _afterLock =
    kDesktopDoubleClickInterval + const Duration(milliseconds: 50);

Future<void> settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(_afterLock);
}

Future<void> openDialog(WidgetTester tester) async {
  await tester.tap(find.text('open'), kind: PointerDeviceKind.mouse);
  await settle(tester);
}

void main() {
  useTempConfigDir();
  setUpAll(loadAppFonts);

  Future<ProviderContainer> pumpHost(
    WidgetTester tester, {
    FakeUpdateNotifier? notifier,
    FakeUpdateService? service,
    bool open = true,
  }) async {
    tester.view.physicalSize = const Size(800, 600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...updateBaseOverrides(service ?? FakeUpdateService()),
          if (notifier != null) updateProvider.overrideWith(() => notifier),
        ],
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          home: Scaffold(
            body: Builder(
              // A ringed control, as the status bar entry is: a click on it
              // hides the focus rings until the next key.
              builder: (context) => RingFocus(
                radius: RingFocus.buttonRadius,
                child: TextButton(
                  onPressed: () => showUpdateDialog(context),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    final c = ProviderScope.containerOf(tester.element(find.text('open')));
    if (open) await openDialog(tester);
    return c;
  }

  /// The label of the footer button that has the focus, or null.
  String? focusedButton(WidgetTester tester) {
    final context = FocusManager.instance.primaryFocus?.context;
    String? label;
    context?.visitAncestorElements((e) {
      final w = e.widget;
      if (w is ButtonStyleButton) {
        // The cross has an icon, not a label.
        final child = w.child;
        label = child is Text ? child.data : null;
        return false;
      }
      return true;
    });
    return label;
  }

  /// What has the focus: a footer button's label, 'cross' (the title bar's
  /// close), 'notes' or the focus node's own label.
  String? focusedControl(WidgetTester tester) {
    final node = FocusManager.instance.primaryFocus;
    if (node == null) return null;
    final button = focusedButton(tester);
    if (button != null) return button;
    if (node.debugLabel == 'release notes') return 'notes';
    final cross = find.byTooltip('Close');
    if (cross.evaluate().isNotEmpty &&
        node.context != null &&
        find
            .descendant(
              of: cross,
              matching: find.byElementPredicate((e) => e == node.context),
            )
            .evaluate()
            .isNotEmpty) {
      return 'cross';
    }
    return node.debugLabel;
  }

  Future<void> shiftTab(WidgetTester tester) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
  }

  Finder button(String label) => find
      .ancestor(
        of: find.descendant(
          of: find.byType(DialogFooter),
          matching: find.text(label),
        ),
        matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
      )
      .hitTestable();

  group('focus', () {
    testWidgets('every state opens on its enabled filled button, else on '
        'its dismiss button, and Downloading on the cross', (tester) async {
      for (final (phase, expected) in [
        (UpdatePhase.checking, 'Cancel'),
        (UpdatePhase.upToDate, 'Close'),
        (UpdatePhase.available, 'Download and Install'),
        (UpdatePhase.downloading, 'cross'),
        (UpdatePhase.ready, 'Install and Restart'),
        (UpdatePhase.installing, 'cross'),
        (UpdatePhase.error, 'Open Release Page'),
      ]) {
        await tester.pumpWidget(const SizedBox());
        await pumpHost(
          tester,
          notifier: FakeUpdateNotifier(fakeUpdateState(phase)),
        );
        expect(focusedControl(tester), expected, reason: phase.name);
      }
    });

    testWidgets('Enter on Install and Restart asks to install, once even '
        'when it is pressed twice', (tester) async {
      final service = FakeUpdateService()..existing = '/updates/x.exe';
      final c = await pumpHost(tester, service: service);
      final phases = <UpdatePhase>[];
      c.listen(
        updateProvider.select((s) => s.phase),
        (_, next) => phases.add(next),
      );
      await c.read(updateProvider.notifier).checkNow();
      await settle(tester);
      expect(c.read(updateProvider).phase, UpdatePhase.ready);
      expect(focusedButton(tester), 'Install and Restart');

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await settle(tester);
      expect(phases.where((p) => p == UpdatePhase.installing), hasLength(1));
    });

    testWidgets('Enter presses the focused button', (tester) async {
      final notifier = FakeUpdateNotifier(
        fakeUpdateState(UpdatePhase.available),
      );
      await pumpHost(tester, notifier: notifier);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(notifier.calls, ['download']);
    });

    testWidgets('Enter on a dismiss button closes the dialog', (tester) async {
      final notifier = FakeUpdateNotifier(
        fakeUpdateState(UpdatePhase.upToDate),
      );
      await pumpHost(tester, notifier: notifier);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await settle(tester);
      expect(find.byType(UpdateDialog), findsNothing);
      expect(notifier.calls, ['dismiss']);
    });

    testWidgets('a check that finishes moves the focus to the new filled '
        'button, not to the cross', (tester) async {
      final notifier = FakeUpdateNotifier(
        fakeUpdateState(UpdatePhase.checking),
      );
      await pumpHost(tester, notifier: notifier);
      expect(focusedButton(tester), 'Cancel');

      notifier.set(fakeUpdateState(UpdatePhase.available));
      await settle(tester);
      expect(focusedButton(tester), 'Download and Install');

      // Later every change does the same.
      notifier.set(fakeUpdateState(UpdatePhase.downloading));
      await settle(tester);
      expect(focusedControl(tester), 'cross');
      notifier.set(fakeUpdateState(UpdatePhase.error));
      await settle(tester);
      expect(focusedButton(tester), 'Open Release Page');
    });

    testWidgets('no ring after a mouse opened the dialog, a key brings it', (
      tester,
    ) async {
      await pumpHost(
        tester,
        notifier: FakeUpdateNotifier(fakeUpdateState(UpdatePhase.available)),
      );
      expect(focusedButton(tester), 'Download and Install');
      expect(FocusRing.keyboardDriven, isFalse);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(FocusRing.keyboardDriven, isTrue);
    });
  });

  group('held keys and double clicks', () {
    /// A real notifier on a service whose download never ends, in the
    /// Downloading state with the dialog open.
    Future<ProviderContainer> pumpDownloading(WidgetTester tester) async {
      final service = FakeUpdateService()
        ..onDownload = (asset, version, onProgress, token) {
          onProgress(11200000, 24600000);
          return Completer<String>().future;
        };
      final c = await pumpHost(tester, service: service, open: false);
      unawaited(c.read(updateProvider.notifier).checkNow());
      await settle(tester);
      await openDialog(tester);
      expect(focusedButton(tester), 'Download and Install');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await settle(tester);
      expect(c.read(updateProvider).phase, UpdatePhase.downloading);
      // Downloading puts the focus on the cross, not on Cancel.
      expect(focusedControl(tester), 'cross');
      return c;
    }

    /// Moves the focus from the cross on to Cancel, the next stop.
    Future<void> focusCancel(WidgetTester tester) async {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(focusedControl(tester), 'Cancel');
    }

    testWidgets('Enter in Downloading closes the dialog and the download '
        'goes on', (tester) async {
      final c = await pumpDownloading(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await settle(tester);
      expect(find.byType(UpdateDialog), findsNothing);
      expect(c.read(updateProvider).phase, UpdatePhase.downloading);
    });

    testWidgets('a held Enter on Cancel ends in Available with the dialog '
        'open', (tester) async {
      final c = await pumpDownloading(tester);
      await focusCancel(tester);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(c.read(updateProvider).phase, UpdatePhase.available);
      // Past the double-click interval, so only the key guard is left.
      await tester.pump(_afterLock);
      expect(focusedButton(tester), 'Download and Install');
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(find.byType(UpdateDialog), findsOneWidget);
      expect(c.read(updateProvider).phase, UpdatePhase.available);

      // Let go, and a new press works again.
      await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await settle(tester);
      expect(c.read(updateProvider).phase, UpdatePhase.downloading);
    });

    testWidgets('a double click on Cancel does not press Later', (
      tester,
    ) async {
      final c = await pumpDownloading(tester);
      final cancel = tester.getCenter(button('Cancel'));

      await tester.tapAt(cancel, kind: PointerDeviceKind.mouse);
      await tester.pump(const Duration(milliseconds: 100));
      expect(c.read(updateProvider).phase, UpdatePhase.available);
      // The second click: Later is under the pointer now.
      await tester.tapAt(cancel, kind: PointerDeviceKind.mouse);
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(UpdateDialog), findsOneWidget);
      expect(c.read(updateProvider).phase, UpdatePhase.available);

      // After the interval Later works.
      await tester.pump(_afterLock);
      await tester.tap(button('Later'), kind: PointerDeviceKind.mouse);
      await settle(tester);
      expect(find.byType(UpdateDialog), findsNothing);
    });

    testWidgets('the Enter that opened the dialog does not press its '
        'button', (tester) async {
      final notifier = FakeUpdateNotifier(
        fakeUpdateState(UpdatePhase.available),
      );
      await pumpHost(tester, notifier: notifier, open: false);
      // Enter chosen in a menu is still down when the dialog appears.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
      await tester.tap(find.text('open'), kind: PointerDeviceKind.mouse);
      await settle(tester);
      expect(focusedButton(tester), 'Download and Install');

      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(notifier.calls, isEmpty);

      await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(notifier.calls, ['download']);
    });

    testWidgets('a click right after the dialog opened presses nothing', (
      tester,
    ) async {
      final notifier = FakeUpdateNotifier(
        fakeUpdateState(UpdatePhase.available),
      );
      await pumpHost(tester, notifier: notifier, open: false);
      await tester.tap(find.text('open'), kind: PointerDeviceKind.mouse);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      // A double click's second click on the footer.
      await tester.tap(button('Later'), kind: PointerDeviceKind.mouse);
      await tester.pump();
      expect(notifier.calls, isEmpty);
      expect(find.byType(UpdateDialog), findsOneWidget);
    });
  });

  group('release notes', () {
    final longBody = [
      '## Added',
      for (var i = 0; i < 40; i++) '- Item number $i of the long list',
    ].join('\n');

    UpdateState longNotes() {
      final base = fakeUpdateState(UpdatePhase.available);
      return UpdateState(
        phase: UpdatePhase.available,
        currentVersion: base.currentVersion,
        lastCheckedAt: base.lastCheckedAt,
        offer: fakeOffer(release: fakeRelease(body: longBody)),
      );
    }

    UpdateState shortNotes() {
      final base = fakeUpdateState(UpdatePhase.available);
      return UpdateState(
        phase: UpdatePhase.available,
        currentVersion: base.currentVersion,
        lastCheckedAt: base.lastCheckedAt,
        offer: fakeOffer(release: fakeRelease(body: '- One short note')),
      );
    }

    testWidgets('are one Tab stop between the cross and Skip This Version', (
      tester,
    ) async {
      await pumpHost(tester, notifier: FakeUpdateNotifier(longNotes()));
      expect(focusedControl(tester), 'Download and Install');
      final order = <String?>[];
      for (var i = 0; i < 4; i++) {
        await shiftTab(tester);
        order.add(focusedControl(tester));
      }
      expect(order, ['Later', 'Skip This Version', 'notes', 'cross']);
    });

    testWidgets('are not a Tab stop when they fit', (tester) async {
      await pumpHost(tester, notifier: FakeUpdateNotifier(shortNotes()));
      expect(focusedControl(tester), 'Download and Install');
      final order = <String?>[];
      for (var i = 0; i < 3; i++) {
        await shiftTab(tester);
        order.add(focusedControl(tester));
      }
      expect(order, ['Later', 'Skip This Version', 'cross']);
      // Forward from the cross: straight to Skip This Version.
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(focusedControl(tester), 'Skip This Version');
    });

    testWidgets('become a Tab stop when the content grows past the viewport', (
      tester,
    ) async {
      final notifier = FakeUpdateNotifier(shortNotes());
      await pumpHost(tester, notifier: notifier);
      notifier.set(longNotes());
      await settle(tester);
      // Back to the cross from the footer, three stops up.
      await shiftTab(tester);
      await shiftTab(tester);
      await shiftTab(tester);
      expect(focusedControl(tester), 'notes');
    });

    testWidgets('the arrow, Page, Home and End keys scroll them', (
      tester,
    ) async {
      await pumpHost(tester, notifier: FakeUpdateNotifier(longNotes()));
      for (var i = 0; i < 3; i++) {
        await shiftTab(tester);
      }
      expect(focusedControl(tester), 'notes');
      final position = tester
          .state<ScrollableState>(
            find.descendant(
              of: find.byType(UpdateDialog),
              matching: find.byType(Scrollable),
            ),
          )
          .position;
      expect(position.maxScrollExtent, greaterThan(0));
      expect(position.pixels, 0);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(position.pixels, 48);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      expect(position.pixels, 0);

      await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
      await tester.pump();
      expect(position.pixels, closeTo(position.viewportDimension * 0.9, 0.01));
      await tester.sendKeyEvent(LogicalKeyboardKey.pageUp);
      await tester.pump();
      expect(position.pixels, 0);

      await tester.sendKeyEvent(LogicalKeyboardKey.end);
      await tester.pump();
      expect(position.pixels, position.maxScrollExtent);
      await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
      await tester.pump();
      expect(position.pixels, position.maxScrollExtent, reason: 'clamped');
      await tester.sendKeyEvent(LogicalKeyboardKey.home);
      await tester.pump();
      expect(position.pixels, 0);
      expect(focusedControl(tester), 'notes', reason: 'the focus stays');
    });

    testWidgets('the ring shows on the card after a key', (tester) async {
      await pumpHost(tester, notifier: FakeUpdateNotifier(longNotes()));
      for (var i = 0; i < 3; i++) {
        await shiftTab(tester);
      }
      expect(FocusRing.keyboardDriven, isTrue);
      expect(focusedControl(tester), 'notes');
      // The ring wraps the whole card, outside it: clear of the scrollbar
      // thumb, with the card's own corner radius.
      final ring = find.ancestor(
        of: find.byType(DialogCard),
        matching: find.byType(FocusRing),
      );
      expect(ring, findsOneWidget);
      final widget = tester.widget<FocusRing>(ring);
      expect(widget.focused, isTrue);
      expect(widget.outside, isTrue);
      expect(widget.radius, DialogCard.radius);
      expect(
        find.descendant(of: ring, matching: find.text("What's new in 2.2.0")),
        findsOneWidget,
      );
    });
  });
}
