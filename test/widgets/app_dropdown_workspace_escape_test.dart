import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/features/workspace/presentation/providers/selection_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/app_dropdown.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/control_bar/input_card.dart';

import '../helpers/app_fonts.dart';
import '../helpers/app_harness.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/provider_harness.dart';
import '../helpers/test_config_dir.dart';

void main() {
  useTempConfigDir();
  setUpAll(loadAppFonts);

  testWidgets('Escape on a closed control bar dropdown leaves it for the '
      'view, never for a sibling control', (tester) async {
    final fake = FakeProtocolService();
    await pumpApp(tester, fake);
    final c = appContainer(tester);
    c.read(workspaceProvider.notifier).setNodes([node('1')]);
    c.read(selectionProvider.notifier).set({'1'});
    await tester.pumpAndSettle();

    final dropdown = find.descendant(
      of: find.byType(InputCard),
      matching: find.byType(AppDropdown<String>),
    );
    expect(dropdown, findsOneWidget);

    bool inDropdown() {
      final node = FocusManager.instance.primaryFocus;
      final context = node?.context;
      if (context == null) return false;
      var found = false;
      context.visitAncestorElements((e) {
        if (e.widget is AppDropdown<String> &&
            dropdown.evaluate().first.widget == e.widget) {
          found = true;
          return false;
        }
        return true;
      });
      return found;
    }

    // Tab through the control bar as a user does, up to the Input dropdown.
    for (var i = 0; i < 80 && !inDropdown(); i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
    }
    expect(inDropdown(), isTrue);

    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    expect(find.byType(MenuItemButton), findsWidgets);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(inDropdown(), isTrue);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    // Out of the dropdown, and on no control.
    expect(inDropdown(), isFalse);
    final context = FocusManager.instance.primaryFocus?.context;
    if (context != null) {
      expect(
        context.findAncestorWidgetOfExactType<ButtonStyleButton>(),
        isNull,
      );
      expect(context.findAncestorWidgetOfExactType<InkResponse>(), isNull);
    }

    final before = fake.sentCommands.length;
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(fake.sentCommands.length, before);
  });
}
