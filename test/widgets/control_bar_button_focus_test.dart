import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/services/panasonic_protocol_service.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/lens_commands.dart';
import 'package:projector_grid/features/workspace/presentation/providers/custom_commands_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/selection_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/ring_focus.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/control_bar.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/control_bar/control_bar_parts.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/control_bar/lens_card.dart';

import '../helpers/fake_protocol_service.dart';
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
  }) async {
    tester.view.physicalSize = const Size(1280, 1600);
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
        );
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
