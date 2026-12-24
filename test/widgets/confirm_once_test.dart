import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/features/workspace/domain/command_source.dart';
import 'package:projector_grid/features/workspace/domain/confirm_wording.dart';
import 'package:projector_grid/features/workspace/domain/confirmation_policy.dart';
import 'package:projector_grid/features/workspace/domain/lens_commands.dart';
import 'package:projector_grid/features/workspace/presentation/providers/app_settings_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/confirm_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/control_bar/confirm_send.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/control_bar/panel_item_view.dart';

import '../helpers/app_fonts.dart';
import '../helpers/panel_values_harness.dart';
import '../helpers/test_config_dir.dart';

/// What a command that asks once per selection may do without a question.
void main() {
  final configDir = useTempConfigDir();
  setUpAll(loadAppFonts);
  late PanelValuesHarness h;
  setUp(() => h = PanelValuesHarness(configDir));

  final question = find.byType(ConfirmDialog<bool>);
  final step = lensStepCommand(
    LensAxis.focus,
    plus: true,
    speed: LensSpeed.slow,
  );

  Future<void> open(WidgetTester tester) async {
    await h.open(tester, select: {'1', '2'});
    final settings = h.container.read(appSettingsProvider.notifier);
    for (final group in [ConfirmGroup.customCommands, ConfirmGroup.lensSteps]) {
      final policy = h.container.read(appSettingsProvider).confirmations;
      settings.setConfirmations(policy.withDesktop(group, ConfirmWhen.always));
    }
    await tester.pump();
  }

  /// Sends [cmd]; whether it asked, and the question was answered with [yes].
  Future<bool> send(
    WidgetTester tester,
    String cmd, {
    ConfirmKind? panel,
    bool yes = true,
  }) async {
    final element = tester.element(find.byType(PanelItemView).first);
    final done = sendOnceConfirmed(
      element,
      element as WidgetRef,
      cmd,
      source: CommandSource.controlBar,
      panelWording: panel == null
          ? null
          : ConfirmWording(
              kind: panel,
              single: 'Send?',
              many: (n) => 'Send to $n projectors?',
              button: 'Send',
            ),
      oncePerSelection: true,
      send: (command) => command.send(command.projectors.keys),
    );
    await tester.pumpAndSettle();
    final asked = question.evaluate().isNotEmpty;
    if (asked) {
      // The question takes no click right after it opens.
      await tester.pump(const Duration(seconds: 1));
      if (yes) {
        await tester.tap(
          find.descendant(
            of: question,
            matching: find.text(panel == null ? 'Move lens' : 'Send'),
          ),
          kind: PointerDeviceKind.mouse,
        );
      } else {
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      }
      await tester.pumpAndSettle();
    }
    expect(await done, yes || !asked);
    return asked;
  }

  testWidgets('a command that asks once does not ask again', (tester) async {
    await open(tester);
    expect(await send(tester, 'VCN:041', panel: ConfirmKind.panel), isTrue);
    expect(await send(tester, 'VCN:042', panel: ConfirmKind.panel), isFalse);
    expect(h.sent(), ['VCN:041', 'VCN:042']);
  });

  testWidgets('a dangerous one asks every time and frees nothing', (
    tester,
  ) async {
    await open(tester);
    for (var i = 0; i < 3; i++) {
      expect(
        await send(tester, 'VCN:041', panel: ConfirmKind.panelDangerous),
        isTrue,
      );
    }
    expect(h.sent(), hasLength(3));
    expect(await send(tester, 'VCN:042', panel: ConfirmKind.panel), isTrue);
    // Nor does a yes for the others free it.
    expect(
      await send(
        tester,
        'VCN:041',
        panel: ConfirmKind.panelDangerous,
        yes: false,
      ),
      isTrue,
    );
    expect(h.sent(), hasLength(4));
  });

  testWidgets('a yes for a lens step frees no numbers', (tester) async {
    await open(tester);
    expect(await send(tester, step), isTrue);
    expect(await send(tester, step), isFalse);
    expect(await send(tester, 'VCN:041', panel: ConfirmKind.panel), isTrue);
  });

  testWidgets('a yes for a number frees no lens steps', (tester) async {
    await open(tester);
    expect(await send(tester, 'VCN:041', panel: ConfirmKind.panel), isTrue);
    expect(await send(tester, 'VCN:042', panel: ConfirmKind.panel), isFalse);
    expect(await send(tester, step, yes: false), isTrue);
    expect(h.sent(), isNot(contains(step)));
  });
}
