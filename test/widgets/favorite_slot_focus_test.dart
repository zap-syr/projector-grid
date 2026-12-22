import 'dart:convert';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/services/panasonic_protocol_service.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/confirmation_policy.dart';
import 'package:projector_grid/features/workspace/presentation/providers/app_settings_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/selection_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/app_dropdown.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/control_bar/test_pattern_card.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/network_setup/press_lock.dart';

import '../helpers/fake_protocol_service.dart';
import '../helpers/focus_ring_probe.dart';
import '../helpers/provider_harness.dart';
import '../helpers/test_config_dir.dart';
import '../helpers/workspace_button_ring.dart';

const _keys = {
  'Enter': LogicalKeyboardKey.enter,
  'Space': LogicalKeyboardKey.space,
};

void main() {
  final configDir = useTempConfigDir();
  pinTraditionalHighlight();

  late FakeProtocolService fake;

  setUp(() {
    fake = FakeProtocolService()
      ..pollResults['10.0.0.1'] = (ProbeResult.online, telemetry());
  });

  final windows = TargetPlatformVariant.only(TargetPlatform.windows);

  Finder slot(int i) => find.byKey(ValueKey('favorite-slot-$i'));

  bool filled(int i) => find
      .descendant(of: slot(i), matching: find.byType(OutlinedButton))
      .evaluate()
      .isNotEmpty;

  File favoritesFile() =>
      File('${configDir().path}/test_pattern_favorites.json');

  /// The Test pattern card alone, projector 1 selected, nothing asks. The
  /// picked pattern is `OTS:01`.
  Future<void> pumpCard(WidgetTester tester, {List<String?>? favorites}) async {
    if (favorites != null) {
      favoritesFile().writeAsStringSync(jsonEncode(favorites));
    }
    tester.view.physicalSize = const Size(400, 600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [protocolServiceProvider.overrideWithValue(fake)],
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          home: const Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(width: 320, child: TestPatternCard()),
            ),
          ),
        ),
      ),
    );
    final container = ProviderScope.containerOf(
      tester.element(find.byType(TestPatternCard)),
    );
    container.listen(workspaceProvider, (_, _) {});
    container.listen(selectionProvider, (_, _) {});
    var policy = const ConfirmationPolicy();
    for (final group in ConfirmGroup.values) {
      policy = policy.withDesktop(group, ConfirmWhen.never);
    }
    container.read(appSettingsProvider.notifier).setConfirmations(policy);
    container.read(workspaceProvider.notifier).setNodes([node('1')]);
    container.read(selectionProvider.notifier).set({'1'});
    await tester.pumpAndSettle();
    fake.sentCommands.clear();
  }

  Iterable<String> sent() => fake.sentCommands.map((c) => c.$2);

  Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyEvent(key);
    await tester.pumpAndSettle();
  }

  Future<void> click(WidgetTester tester, Finder finder) async {
    await tester.tap(finder, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
  }

  Future<void> ctrlClick(WidgetTester tester, Finder finder) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await click(tester, finder);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
  }

  void expectFocused(WidgetTester tester, int i, {required String reason}) {
    expect(hasFocusInside(tester, slot(i)), isTrue, reason: reason);
    expect(shownFocusRing(tester, slot(i)), isNotNull, reason: reason);
    expect(shownRingCount(tester), 1, reason: reason);
  }

  for (final MapEntry(key: name, value: key) in _keys.entries) {
    testWidgets('$name on an empty slot keeps the focus on it', (tester) async {
      await pumpCard(tester);
      expect(await tabOnto(tester, slot(0)), isTrue);

      await press(tester, key);
      expect(filled(0), isTrue);
      expectFocused(tester, 0, reason: 'after adding');
      expect(sent(), isEmpty);

      // At once: a key press is never the second half of a double click.
      await press(tester, key);
      expect(sent(), ['OTS:01']);
      expectFocused(tester, 0, reason: 'after showing');
    }, variant: windows);

    testWidgets('a held $name that adds a pattern sends nothing', (
      tester,
    ) async {
      await pumpCard(tester);
      expect(await tabOnto(tester, slot(0)), isTrue);

      await tester.sendKeyDownEvent(key);
      await tester.pumpAndSettle();
      for (var i = 0; i < 5; i++) {
        // Past the double-click interval too: only the release counts.
        await tester.pump(const Duration(milliseconds: 200));
        await tester.sendKeyRepeatEvent(key);
        await tester.pumpAndSettle();
        expect(sent(), isEmpty, reason: 'repeat ${i + 1}');
      }
      await tester.sendKeyUpEvent(key);
      await tester.pumpAndSettle();
      expect(filled(0), isTrue);
      expect(sent(), isEmpty);
      expectFocused(tester, 0, reason: 'after the held key');

      await press(tester, key);
      expect(sent(), ['OTS:01']);
    }, variant: windows);
  }

  testWidgets('the second click of a double click on an empty slot sends '
      'nothing', (tester) async {
    await pumpCard(tester);

    await tester.tap(slot(0), kind: PointerDeviceKind.mouse);
    await tester.pump(const Duration(milliseconds: 400));
    await click(tester, slot(0));
    expect(filled(0), isTrue);
    expect(sent(), isEmpty);

    await tester.pump(kDesktopDoubleClickInterval);
    await click(tester, slot(0));
    expect(sent(), ['OTS:01']);
  }, variant: windows);

  testWidgets('the second Ctrl click of a double click does not fill the slot '
      'again', (tester) async {
    await pumpCard(tester, favorites: ['OTS:87', null, null, null]);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.tap(slot(0), kind: PointerDeviceKind.mouse);
    await tester.pump(const Duration(milliseconds: 400));
    await click(tester, slot(0));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(filled(0), isFalse);
    expect(sent(), isEmpty);
  }, variant: windows);

  testWidgets('removing a favourite keeps the focus on its slot', (
    tester,
  ) async {
    await pumpCard(tester);
    expect(await tabOnto(tester, slot(0)), isTrue);
    await press(tester, LogicalKeyboardKey.enter);
    await tester.pump(kDesktopDoubleClickInterval);

    // Removing is a mouse action: Enter and Space with Ctrl press nothing.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    for (final key in _keys.values) {
      await press(tester, key);
    }
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    expect(filled(0), isTrue);

    await ctrlClick(tester, slot(0));
    expect(filled(0), isFalse);
    expect(hasFocusInside(tester, slot(0)), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    expectFocused(tester, 0, reason: 'the next key brings the ring back');
    expect(sent(), isEmpty);

    await tester.pump(kDesktopDoubleClickInterval);
    await press(tester, LogicalKeyboardKey.enter);
    expect(filled(0), isTrue);
    expectFocused(tester, 0, reason: 'added again');
    expect(sent(), isEmpty);
  }, variant: windows);

  testWidgets('removing a favourite whose slot then cannot be used moves the '
      'focus to the pattern list', (tester) async {
    // The picked pattern is in slot 0, so an emptied slot 1 is disabled.
    await pumpCard(tester, favorites: ['OTS:01', 'OTS:87', null, null]);
    expect(await tabOnto(tester, slot(1)), isTrue);

    await ctrlClick(tester, slot(1));
    expect(filled(1), isFalse);
    expect(hasFocusInside(tester, find.byType(AppDropdown<String>)), isTrue);

    // Enter there opens the list and sends nothing.
    await press(tester, LogicalKeyboardKey.enter);
    expect(find.byType(MenuItemButton), findsWidgets);
    expect(sent(), isEmpty);
  }, variant: windows);

  testWidgets('a Ctrl click that empties a slot without the focus does not '
      'take it', (tester) async {
    await pumpCard(tester, favorites: ['OTS:01', 'OTS:87', null, null]);
    expect(await tabOnto(tester, slot(0)), isTrue);

    await ctrlClick(tester, slot(1));
    expect(filled(1), isFalse);
    expect(hasFocusInside(tester, slot(0)), isTrue);
  }, variant: windows);
}
