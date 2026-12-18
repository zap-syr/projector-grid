import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/confirm_dialog.dart';

void main() {
  /// A question with a barrier that does nothing and `escapeValue` set.
  Future<List<String?>> pumpHost(WidgetTester tester) async {
    final values = <String?>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => values.add(
              await showDialog<String>(
                context: context,
                barrierDismissible: false,
                builder: (_) => const ConfirmDialog<String>(
                  escapeValue: 'cancel',
                  icon: Icons.save_outlined,
                  title: 'Question',
                  actions: [
                    ConfirmAction(label: 'Cancel', value: 'cancel'),
                    ConfirmAction(
                      label: 'Save',
                      value: 'save',
                      kind: ConfirmActionKind.filled,
                    ),
                  ],
                ),
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    return values;
  }

  testWidgets('escape answers with the escape value', (tester) async {
    final values = await pumpHost(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(values, ['cancel']);
  });

  testWidgets('enter still presses the primary of an escape-only question', (
    tester,
  ) async {
    final values = await pumpHost(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(values, ['save']);
  });

  testWidgets('space on the focused button is not swallowed', (tester) async {
    final values = await pumpHost(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    expect(values, ['cancel']);
  });
}
