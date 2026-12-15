import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/presentation/providers/device_setup_account_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/easynt_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/app_dropdown.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/control_bar/control_bar_parts.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/projector_network_setup_dialog.dart';

import '../helpers/app_fonts.dart';
import '../helpers/fake_easynt_service.dart';
import '../helpers/test_config_dir.dart';

const _items = [
  AppDropdownItem(value: 'a', label: 'Alpha'),
  AppDropdownItem(value: 'b', label: 'Bravo'),
  AppDropdownItem(value: 'c', label: 'Charlie'),
];

/// A dialog holding one [AppDropdown] (value 'a') and some plain body.
Future<List<String>> _openDialog(WidgetTester tester) async {
  final picked = <String>[];
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.darkTheme,
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showDialog<void>(
              context: context,
              builder: (_) => AlertDialog(
                content: SizedBox(
                  width: 320,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AppDropdown<String>(
                        items: _items,
                        value: 'a',
                        onChanged: picked.add,
                      ),
                      const SizedBox(height: 120),
                      const Text('dialog body'),
                    ],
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
  return picked;
}

/// The pointer of the current run: a mouse press (the desktop case) and a
/// touch tap move focus differently.
PointerDeviceKind _kind = PointerDeviceKind.touch;

Future<void> _openList(WidgetTester tester) async {
  await tester.tap(find.byType(AppDropdown<String>), kind: _kind);
  await tester.pumpAndSettle();
  expect(find.byType(MenuItemButton), findsNWidgets(_items.length));
}

Future<void> _escape(WidgetTester tester) async {
  await tester.sendKeyEvent(LogicalKeyboardKey.escape);
  await tester.pumpAndSettle();
}

void main() {
  useTempConfigDir();

  setUpAll(loadAppFonts);

  for (final kind in [PointerDeviceKind.touch, PointerDeviceKind.mouse]) {
    group(kind.name, () {
      setUp(() => _kind = kind);
      _tests();
    });
  }
}

void _tests() {
  group('dialog', () {
    testWidgets('Escape closes the list, then the dialog', (tester) async {
      await _openDialog(tester);
      await _openList(tester);

      await _escape(tester);
      expect(find.byType(MenuItemButton), findsNothing);
      expect(find.byType(AlertDialog), findsOneWidget);

      await _escape(tester);
      expect(find.byType(AlertDialog), findsNothing);
    });

    testWidgets('re-picking the current entry, then Escape closes the dialog', (
      tester,
    ) async {
      await _openDialog(tester);
      await _openList(tester);

      await tester.tap(
        find.widgetWithText(MenuItemButton, 'Alpha'),
        kind: _kind,
      );
      await tester.pumpAndSettle();
      expect(find.byType(MenuItemButton), findsNothing);
      expect(find.byType(AlertDialog), findsOneWidget);

      await _escape(tester);
      expect(find.byType(AlertDialog), findsNothing);
    });

    testWidgets('a click on the dialog body closes the list, then Escape '
        'closes the dialog', (tester) async {
      await _openDialog(tester);
      await _openList(tester);

      await tester.tapAt(
        tester.getCenter(find.text('dialog body')),
        kind: _kind,
      );
      await tester.pumpAndSettle();
      expect(find.byType(MenuItemButton), findsNothing);
      expect(find.byType(AlertDialog), findsOneWidget);

      await _escape(tester);
      expect(find.byType(AlertDialog), findsNothing);
    });

    testWidgets('picking another entry calls onChanged once, then Escape '
        'closes the dialog', (tester) async {
      final picked = await _openDialog(tester);
      await _openList(tester);

      await tester.tap(
        find.widgetWithText(MenuItemButton, 'Bravo'),
        kind: _kind,
      );
      await tester.pumpAndSettle();
      expect(picked, ['b']);
      expect(find.byType(AlertDialog), findsOneWidget);

      await _escape(tester);
      expect(find.byType(AlertDialog), findsNothing);
      expect(picked, ['b']);
    });

    testWidgets('arrow down and Enter in the open list pick an entry', (
      tester,
    ) async {
      final picked = await _openDialog(tester);
      await _openList(tester);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();

      expect(picked, hasLength(1));
      expect(find.byType(MenuItemButton), findsNothing);

      await _escape(tester);
      expect(find.byType(AlertDialog), findsNothing);
    });

    testWidgets('opened from the keyboard, Escape closes the list, then the '
        'dialog', (tester) async {
      await _openDialog(tester);
      // Tab to the field's arrow button, then Enter.
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.byType(MenuItemButton), findsNWidgets(_items.length));

      await _escape(tester);
      expect(find.byType(MenuItemButton), findsNothing);
      expect(find.byType(AlertDialog), findsOneWidget);

      await _escape(tester);
      expect(find.byType(AlertDialog), findsNothing);
    });
  });

  group('real dialogs', () {
    testWidgets('Projector Network Setup: Escape reaches the dialog after the '
        'Network list closed', (tester) async {
      tester.view.physicalSize = const Size(1600, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            easyntServiceProvider.overrideWithValue(FakeEasyntService()),
            deviceSetupAccountProvider.overrideWithValue(
              fakeDeviceSetupAccount,
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) => ProjectorNetworkSetupDialog(
                      loadInterfaces: () async => [
                        (name: 'Ethernet', address: '192.168.0.5'),
                        (name: 'Wi-Fi', address: '10.0.4.9'),
                      ],
                    ),
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.byType(ProjectorNetworkSetupDialog), findsOneWidget);

      await tester.tap(find.byType(AppDropdown<String>).first, kind: _kind);
      await tester.pumpAndSettle();
      expect(find.byType(MenuItemButton), findsWidgets);

      await _escape(tester);
      expect(find.byType(MenuItemButton), findsNothing);
      expect(find.byType(ProjectorNetworkSetupDialog), findsOneWidget);

      await _escape(tester);
      expect(find.byType(ProjectorNetworkSetupDialog), findsNothing);
    });
  });

  group('control bar', () {
    testWidgets('an app Escape shortcut fires again after the list closed', (
      tester,
    ) async {
      var escapes = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: Scaffold(
            body: CallbackShortcuts(
              bindings: {
                const SingleActivator(LogicalKeyboardKey.escape): () =>
                    escapes++,
              },
              // A view scope, as the workspace has: the focus leaves the
              // dropdown for it, and the shortcut sits above it.
              child: FocusScope(
                autofocus: true,
                child: Align(
                  alignment: Alignment.topLeft,
                  child: SizedBox(
                    width: 300,
                    child: DropdownSendRow<String>(
                      items: _items,
                      value: 'a',
                      onChanged: (_) {},
                      onSend: () {},
                      sendLabel: 'Set',
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      await tester.tap(find.byType(AppDropdown<String>), kind: _kind);
      await tester.pumpAndSettle();
      expect(find.byType(MenuItemButton), findsNWidgets(_items.length));

      // The first Escape belongs to the open list.
      await _escape(tester);
      expect(find.byType(MenuItemButton), findsNothing);
      expect(escapes, 0);

      await _escape(tester);
      expect(escapes, 1);
    });
  });
}
