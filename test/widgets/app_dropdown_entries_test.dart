import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/app_dropdown.dart';

import '../helpers/test_config_dir.dart';

/// A parent that hands the dropdown a fresh list on every build, as the
/// Discover tab and the network setup dialog do.
class _Host extends StatefulWidget {
  const _Host({
    required this.build,
    this.theme,
    this.onChanged,
    this.enabled = true,
  });

  final List<AppDropdownItem<String>> Function() build;
  final ThemeData? theme;
  final ValueChanged<String>? onChanged;
  final bool enabled;

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  void rebuild() => setState(() {});

  @override
  Widget build(BuildContext context) => MaterialApp(
    theme: widget.theme ?? AppTheme.darkTheme,
    home: Scaffold(
      body: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 300,
          child: AppDropdown<String>(
            items: widget.build(),
            value: 'a',
            onChanged: widget.enabled ? (widget.onChanged ?? (_) {}) : null,
          ),
        ),
      ),
    ),
  );
}

List<AppDropdownItem<String>> _abc() => const [
  AppDropdownItem(value: 'a', label: 'Alpha'),
  AppDropdownItem(value: 'b', label: 'Bravo'),
  AppDropdownItem(value: 'c', label: 'Charlie'),
];

OutlineInputBorder _border(WidgetTester tester) {
  final decorator = find.descendant(
    of: find.byType(AppDropdown<String>),
    matching: find.byType(InputDecorator),
  );
  return tester.widget<InputDecorator>(decorator).decoration.enabledBorder!
      as OutlineInputBorder;
}

void main() {
  useTempConfigDir();

  for (final kind in [PointerDeviceKind.mouse, null]) {
    testWidgets('the highlight survives a parent rebuild with an equal list '
        '(${kind == null ? 'keyboard' : 'mouse'} open)', (tester) async {
      final picked = <String>[];
      await tester.pumpWidget(_Host(build: _abc, onChanged: picked.add));
      if (kind == null) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      } else {
        await tester.tap(find.byType(AppDropdown<String>), kind: kind);
      }
      await tester.pumpAndSettle();
      expect(find.byType(MenuItemButton), findsNWidgets(3));

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      // The parent rebuilds with a new but equal list.
      tester.state<_HostState>(find.byType(_Host)).rebuild();
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(picked, ['c']);
    });
  }

  for (final pick in [LogicalKeyboardKey.enter, LogicalKeyboardKey.escape]) {
    testWidgets('after a keyboard ${pick.keyLabel} the border follows the '
        'focus away', (tester) async {
      var value = 'a';
      late StateSetter set;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) {
                set = setState;
                return Column(
                  children: [
                    AppDropdown<String>(
                      items: _abc(),
                      value: value,
                      onChanged: (v) => set(() => value = v),
                    ),
                    const TextField(),
                    const TextField(),
                  ],
                );
              },
            ),
          ),
        ),
      );
      final primary = AppTheme.darkTheme.colorScheme.primary;
      bool ringed() => _border(tester).borderSide.color == primary;

      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(ringed(), isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(pick);
      await tester.pumpAndSettle();

      final inside = find
          .descendant(
            of: find.byType(AppDropdown<String>),
            matching: find.byType(Focus),
          )
          .evaluate()
          .any((e) => (e.widget as Focus).focusNode?.hasFocus ?? false);
      expect(ringed(), inside);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      final insideAfter = find
          .descendant(
            of: find.byType(AppDropdown<String>),
            matching: find.byType(Focus),
          )
          .evaluate()
          .any((e) => (e.widget as Focus).focusNode?.hasFocus ?? false);
      expect(ringed(), insideAfter);
    });
  }

  testWidgets('a new list with new values shows the new items', (tester) async {
    var second = false;
    await tester.pumpWidget(
      _Host(
        build: () => second
            ? const [AppDropdownItem(value: 'x', label: 'Xray')]
            : _abc(),
      ),
    );
    second = true;
    tester.state<_HostState>(find.byType(_Host)).rebuild();
    await tester.pump();
    await tester.tap(find.byType(AppDropdown<String>));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(MenuItemButton, 'Xray'), findsOneWidget);
    expect(find.widgetWithText(MenuItemButton, 'Alpha'), findsNothing);
  });

  testWidgets('a changed detail in a fresh equal-shaped list is shown', (
    tester,
  ) async {
    var detail = '10.0.0.1';
    await tester.pumpWidget(
      _Host(
        build: () => [
          AppDropdownItem(value: 'a', label: 'Alpha', detail: detail),
        ],
      ),
    );
    detail = '10.0.0.2';
    tester.state<_HostState>(find.byType(_Host)).rebuild();
    await tester.pump();
    await tester.tap(find.byType(AppDropdown<String>));
    await tester.pumpAndSettle();
    expect(find.text('10.0.0.2'), findsWidgets);
    expect(find.text('10.0.0.1'), findsNothing);
  });

  testWidgets('a list changed in place is shown', (tester) async {
    final list = [const AppDropdownItem(value: 'a', label: 'Alpha')];
    await tester.pumpWidget(_Host(build: () => list));
    list[0] = const AppDropdownItem(value: 'a', label: 'Alpha', detail: 'new');
    tester.state<_HostState>(find.byType(_Host)).rebuild();
    await tester.pump();
    await tester.tap(find.byType(AppDropdown<String>));
    await tester.pumpAndSettle();
    expect(find.text('new'), findsWidgets);
  });

  testWidgets('a theme switch while the list is open restyles it', (
    tester,
  ) async {
    await tester.pumpWidget(_Host(build: _abc, theme: AppTheme.darkTheme));
    await tester.tap(find.byType(AppDropdown<String>));
    await tester.pumpAndSettle();
    Color fill() {
      final item = find.widgetWithText(MenuItemButton, 'Alpha');
      final menu = find
          .ancestor(of: item, matching: find.byType(Material))
          .first;
      return tester.widget<Material>(menu).color!;
    }

    expect(fill(), AppTheme.darkTheme.colorScheme.surfaceContainerHigh);
    await tester.pumpWidget(_Host(build: _abc, theme: AppTheme.lightTheme));
    await tester.pumpAndSettle();
    expect(find.byType(MenuItemButton), findsNWidgets(3));
    expect(fill(), AppTheme.lightTheme.colorScheme.surfaceContainerHigh);
  });

  testWidgets('a disabled dropdown never shows the focused border', (
    tester,
  ) async {
    await tester.pumpWidget(_Host(build: _abc, enabled: false));
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    final side = _border(tester).borderSide;
    expect(side.color, isNot(AppTheme.darkTheme.colorScheme.primary));
    expect(side.width, 1);
  });

  testWidgets('rows with a detail or a leading picture are 36 px high', (
    tester,
  ) async {
    await tester.pumpWidget(
      _Host(
        build: () => const [
          AppDropdownItem(value: 'a', label: 'Alpha', detail: '10.0.0.1'),
          AppDropdownItem(
            value: 'b',
            label: 'Bravo',
            leading: SizedBox(width: 24, height: 16),
          ),
        ],
      ),
    );
    await tester.tap(find.byType(AppDropdown<String>));
    await tester.pumpAndSettle();
    for (final label in ['Alpha', 'Bravo']) {
      expect(
        tester.getSize(find.widgetWithText(MenuItemButton, label)).height,
        dropdownItemHeight,
      );
    }
  });
}
