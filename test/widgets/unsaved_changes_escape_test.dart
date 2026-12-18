import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/features/workspace/presentation/providers/project_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/top_menu_bar.dart';

import '../helpers/fake_protocol_service.dart';
import '../helpers/provider_harness.dart';
import '../helpers/test_config_dir.dart';

void main() {
  useTempConfigDir();

  late ProviderContainer c;
  late List<bool> answers;
  var saveCalls = 0;

  /// A page with `ask` (the unsaved changes question) and `below` (a plain
  /// dialog that has its own `ask`, so the question can open over it).
  Future<void> pumpHost(WidgetTester tester) async {
    saveCalls = 0;
    answers = [];
    c = ProviderContainer(
      overrides: [
        protocolServiceProvider.overrideWithValue(FakeProtocolService()),
        projectSaveDialogProvider.overrideWithValue(({
          required title,
          required defaultName,
          required filterLabel,
          required extension,
          initialDirectory,
        }) async {
          saveCalls++;
          return null;
        }),
      ],
    );
    addTearDown(c.dispose);
    c.read(projectStateProvider);
    c.read(workspaceProvider.notifier).setNodes([node('1')]);
    drag(c, '1', const Offset(20, 0));
    expect(c.read(projectStateProvider).isDirty, isTrue);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          home: Consumer(
            builder: (context, ref, _) => Column(
              children: [
                TextButton(
                  onPressed: () async => answers.add(
                    await TopMenuBar.confirmUnsavedChanges(context, ref),
                  ),
                  child: const Text('ask'),
                ),
                TextButton(
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) => Consumer(
                      builder: (dialogContext, ref, _) => AlertDialog(
                        title: const Text('Below'),
                        actions: [
                          TextButton(
                            onPressed: () async => answers.add(
                              await TopMenuBar.confirmUnsavedChanges(
                                dialogContext,
                                ref,
                              ),
                            ),
                            child: const Text('ask over'),
                          ),
                        ],
                      ),
                    ),
                  ),
                  child: const Text('below'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> tapMouse(WidgetTester tester, Finder f) async {
    await tester.tap(f, kind: PointerDeviceKind.mouse);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<void> openQuestion(WidgetTester tester) async {
    await tapMouse(tester, find.text('ask'));
    await tester.pumpAndSettle();
    expect(find.text('Unsaved changes'), findsOneWidget);
  }

  void expectCancelled(WidgetTester tester) {
    expect(find.text('Unsaved changes'), findsNothing);
    expect(answers, [false]);
    expect(c.read(projectStateProvider).isDirty, isTrue);
    expect(saveCalls, 0);
    expect(find.text('ask'), findsOneWidget);
  }

  testWidgets('escape on the unsaved changes question answers cancel', (
    tester,
  ) async {
    await pumpHost(tester);
    await openQuestion(tester);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    expectCancelled(tester);
  });

  testWidgets('escape answers cancel after a mouse click on the body', (
    tester,
  ) async {
    await pumpHost(tester);
    await openQuestion(tester);

    await tapMouse(tester, find.text('Save this project before you continue?'));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    expectCancelled(tester);
  });

  testWidgets('escape answers cancel after Tab moved the focus to a button', (
    tester,
  ) async {
    for (final taps in [1, 2]) {
      await pumpHost(tester);
      await openQuestion(tester);

      // Save is focused; Tab wraps to Cancel, then on to Discard.
      for (var i = 0; i < taps; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      expectCancelled(tester);
    }
  });

  testWidgets('a held escape on the question leaves the dialog below open', (
    tester,
  ) async {
    await pumpHost(tester);
    await tapMouse(tester, find.text('below'));
    await tester.pumpAndSettle();
    await tapMouse(tester, find.text('ask over'));
    await tester.pumpAndSettle();
    expect(find.text('Unsaved changes'), findsOneWidget);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    for (var i = 0; i < 4; i++) {
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.escape);
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pumpAndSettle();
    for (var i = 0; i < 3; i++) {
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.escape);
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.sendKeyUpEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    expect(find.text('Unsaved changes'), findsNothing);
    expect(find.text('Below'), findsOneWidget);
    expect(answers, [false]);

    // A new press passes and closes the dialog below.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Below'), findsNothing);
  });

  testWidgets('a click outside the question leaves it open', (tester) async {
    await pumpHost(tester);
    await openQuestion(tester);

    await tester.tapAt(const Offset(5, 5), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();

    expect(find.text('Unsaved changes'), findsOneWidget);
    expect(answers, isEmpty);
  });
}
