import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/app_dropdown.dart';

import '../helpers/test_config_dir.dart';

const _items = [
  AppDropdownItem(value: 'a', label: 'Alpha'),
  AppDropdownItem(value: 'b', label: 'Bravo'),
  AppDropdownItem(value: 'c', label: 'Charlie'),
];

final _next = FocusNode(debugLabel: 'next field');

class _Probe {
  int popRequests = 0;
  String value = 'a';
}

/// A dialog with a dropdown, a field after it and a PopScope that counts the
/// requests to close it.
Future<_Probe> _openDialog(WidgetTester tester) async {
  final probe = _Probe();
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.darkTheme,
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showDialog<void>(
              context: context,
              builder: (_) => PopScope(
                canPop: false,
                onPopInvokedWithResult: (_, _) => probe.popRequests++,
                child: AlertDialog(
                  content: SizedBox(
                    width: 320,
                    child: StatefulBuilder(
                      builder: (context, setState) => Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          AppDropdown<String>(
                            items: _items,
                            value: probe.value,
                            onChanged: (v) => setState(() => probe.value = v),
                          ),
                          TextField(focusNode: _next),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return probe;
}

bool _ringed(WidgetTester tester) {
  final decorator = find.descendant(
    of: find.byType(AppDropdown<String>),
    matching: find.byType(InputDecorator),
  );
  final side =
      (tester.widget<InputDecorator>(decorator).decoration.enabledBorder!
              as OutlineInputBorder)
          .borderSide;
  return side.color == AppTheme.darkTheme.colorScheme.primary &&
      side.width == 2;
}

Future<void> _key(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pumpAndSettle();
}

void main() {
  useTempConfigDir();

  testWidgets('after a keyboard pick, Tab goes on to the next control', (
    tester,
  ) async {
    final probe = await _openDialog(tester);
    await _key(tester, LogicalKeyboardKey.tab);
    await _key(tester, LogicalKeyboardKey.space);
    expect(find.byType(MenuItemButton), findsNWidgets(3));
    await _key(tester, LogicalKeyboardKey.arrowDown);
    await _key(tester, LogicalKeyboardKey.enter);
    expect(find.byType(MenuItemButton), findsNothing);
    expect(probe.value, 'b');
    expect(_ringed(tester), isTrue);

    await _key(tester, LogicalKeyboardKey.tab);
    expect(_next.hasPrimaryFocus, isTrue);
    expect(_ringed(tester), isFalse);
  });

  testWidgets('after Escape the border is on the dropdown and a second '
      'Escape asks to close the dialog', (tester) async {
    final probe = await _openDialog(tester);
    await _key(tester, LogicalKeyboardKey.tab);
    await _key(tester, LogicalKeyboardKey.space);
    await _key(tester, LogicalKeyboardKey.escape);
    expect(find.byType(MenuItemButton), findsNothing);
    expect(_ringed(tester), isTrue);
    expect(probe.popRequests, 0);

    await _key(tester, LogicalKeyboardKey.escape);
    expect(probe.popRequests, 1);

    // The dropdown still works from the same place.
    await _key(tester, LogicalKeyboardKey.space);
    expect(find.byType(MenuItemButton), findsNWidgets(3));
  });

  testWidgets('a mouse open and pick leaves no border, Escape asks to close', (
    tester,
  ) async {
    final probe = await _openDialog(tester);
    await tester.tap(
      find.byType(AppDropdown<String>),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.widgetWithText(MenuItemButton, 'Charlie'),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    expect(probe.value, 'c');
    expect(_ringed(tester), isFalse);

    await _key(tester, LogicalKeyboardKey.escape);
    expect(probe.popRequests, 1);
  });
}
