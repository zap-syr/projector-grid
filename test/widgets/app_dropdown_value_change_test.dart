import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/app_dropdown.dart';

import '../helpers/test_config_dir.dart';

List<AppDropdownItem<String>> _abc() => const [
  AppDropdownItem(value: 'a', label: 'Alpha'),
  AppDropdownItem(value: 'b', label: 'Bravo'),
  AppDropdownItem(value: 'c', label: 'Charlie'),
];

List<AppDropdownItem<String>> _xyz() => const [
  AppDropdownItem(value: 'x', label: 'Xray'),
  AppDropdownItem(value: 'y', label: 'Yankee'),
];

/// A dropdown whose value and items are driven from outside, as the control
/// bar and the interface lists are.
class _Driven {
  final value = ValueNotifier<String>('a');
  final items = ValueNotifier<List<AppDropdownItem<String>>>(_abc());
}

Future<_Driven> _pump(WidgetTester tester) async {
  final driven = _Driven();
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.darkTheme,
      home: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 300,
            child: ListenableBuilder(
              listenable: Listenable.merge([driven.value, driven.items]),
              builder: (context, _) => AppDropdown<String>(
                items: driven.items.value,
                value: driven.value.value,
                onChanged: (v) => driven.value.value = v,
              ),
            ),
          ),
        ),
      ),
    ),
  );
  return driven;
}

String _fieldText(WidgetTester tester) => tester
    .widget<TextField>(
      find.descendant(
        of: find.byType(AppDropdown<String>),
        matching: find.byType(TextField),
      ),
    )
    .controller!
    .text;

void main() {
  useTempConfigDir();

  testWidgets('a value set from outside shows its label, no exception', (
    tester,
  ) async {
    final driven = await _pump(tester);
    expect(_fieldText(tester), 'Alpha');
    driven.value.value = 'c';
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(_fieldText(tester), 'Charlie');
  });

  testWidgets('new items with new values and a new value, no exception', (
    tester,
  ) async {
    final driven = await _pump(tester);
    driven.items.value = _xyz();
    driven.value.value = 'y';
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(_fieldText(tester), 'Yankee');

    await tester.tap(find.byType(AppDropdown<String>));
    await tester.pumpAndSettle();
    expect(find.byType(MenuItemButton), findsNWidgets(2));
  });

  testWidgets('a value change while the list is open, no exception', (
    tester,
  ) async {
    final driven = await _pump(tester);
    await tester.tap(find.byType(AppDropdown<String>));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();

    driven.value.value = 'c';
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(_fieldText(tester), 'Charlie');
  });
}
