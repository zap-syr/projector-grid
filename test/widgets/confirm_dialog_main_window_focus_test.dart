import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/features/workspace/domain/confirmation_policy.dart';
import 'package:projector_grid/features/workspace/presentation/providers/app_settings_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/selection_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/confirm_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/control_bar/control_bar_parts.dart';

import '../helpers/app_harness.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/focus_ring_probe.dart';
import '../helpers/provider_harness.dart';
import '../helpers/test_config_dir.dart';

void main() {
  useTempConfigDir();

  /// The real main window with one selected projector and every desktop
  /// command asking, so the Standby button opens a [ConfirmDialog].
  Future<void> pumpMainWindow(WidgetTester tester) async {
    await pumpApp(tester, FakeProtocolService());
    final c = appContainer(tester);
    c
        .read(appSettingsProvider.notifier)
        .setConfirmations(
          ConfirmationPolicy(
            desktop: {
              for (final g in ConfirmGroup.values) g: ConfirmWhen.always,
            },
          ),
        );
    c.read(workspaceProvider.notifier).setNodes([node('1')]);
    c.read(selectionProvider.notifier).set({'1'});
    await tester.pumpAndSettle();
  }

  final standby = find.byWidgetPredicate(
    (w) => w is CommandButton && w.label == 'Standby',
  );
  final dialog = find.byType(ConfirmDialog<bool>);
  final primary = find.descendant(
    of: dialog,
    matching: find.widgetWithText(FilledButton, 'Standby'),
  );

  testWidgets('a mouse click opens the question with no ring on its primary', (
    tester,
  ) async {
    await pumpMainWindow(tester);
    await tester.ensureVisible(standby);
    await tester.pumpAndSettle();
    await tester.tap(standby, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();

    expect(dialog, findsOneWidget);
    expect(hasFocusInside(tester, primary), isTrue);
    expect(
      shownFocusRing(tester, primary),
      isNull,
      reason:
          'guards that the main window keeps a ring or listener mounted, '
          'so the pointer press that opens a dialog is seen',
    );
  });

  testWidgets('a key press opens the question with the ring on its primary', (
    tester,
  ) async {
    await pumpMainWindow(tester);
    await tester.ensureVisible(standby);
    await tester.pumpAndSettle();
    // Tab to the button the way a keyboard user does.
    for (var i = 0; i < 200 && !hasFocusInside(tester, standby); i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
    }
    expect(hasFocusInside(tester, standby), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();

    expect(dialog, findsOneWidget);
    expect(hasFocusInside(tester, primary), isTrue);
    expect(shownFocusRing(tester, primary), isNotNull);
  });
}
