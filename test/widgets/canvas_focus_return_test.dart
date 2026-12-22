import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/features/workspace/presentation/providers/command_panel_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/selection_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';

import '../helpers/app_fonts.dart';
import '../helpers/app_harness.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/provider_harness.dart';
import '../helpers/sample_panel.dart';
import '../helpers/test_config_dir.dart';

/// A click or a marquee on the empty canvas must give the canvas its keys
/// back from a field of the control bar.
void main() {
  useTempConfigDir();
  setUpAll(loadAppFonts);

  late ProviderContainer container;

  Finder byKey(String key) => find.byKey(ValueKey(key));

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
  }

  Future<void> primary(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(key);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
  }

  /// The app with the Panel tab open and the first of two projectors
  /// selected.
  Future<void> open(WidgetTester tester) async {
    await pumpApp(tester, FakeProtocolService());
    container = appContainer(tester);
    container
        .read(commandPanelProvider.notifier)
        .edit((_) => samplePanel.copyWith(page: 'p-2'));
    container.read(workspaceProvider.notifier).setNodes([
      node('1'),
      node('2', x: 400),
    ]);
    container.read(selectionProvider.notifier).set({'1'});
    await tester.pumpAndSettle();
    await tap(tester, find.text('Panel'));
  }

  Future<void> clickCanvas(WidgetTester tester) async {
    await tester.tapAt(const Offset(900, 700), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
  }

  Future<void> marqueeCanvas(WidgetTester tester) async {
    final gesture = await tester.startGesture(
      const Offset(900, 700),
      kind: PointerDeviceKind.mouse,
    );
    await gesture.moveBy(const Offset(40, 40));
    await gesture.moveBy(const Offset(40, 40));
    await gesture.up();
    await tester.pumpAndSettle();
  }

  final fields = <String, Future<void> Function(WidgetTester)>{
    'the value field': (tester) => tap(tester, byKey('panel-value-field-i-10')),
    'the find field': (tester) async {
      // Ctrl+F is the bar's own key once the focus is in it.
      await tap(tester, byKey('panel-value-field-i-10'));
      await primary(tester, LogicalKeyboardKey.keyF);
      await tap(tester, byKey('panel-find-field'));
    },
  };
  final gestures = <String, Future<void> Function(WidgetTester)>{
    'a click': clickCanvas,
    'a marquee': marqueeCanvas,
  };

  for (final MapEntry(key: field, value: enter) in fields.entries) {
    for (final MapEntry(key: gesture, value: act) in gestures.entries) {
      testWidgets('after $field, $gesture on the empty canvas gives it the '
          'keys', (tester) async {
        await open(tester);
        await enter(tester);
        await act(tester);

        expect(FocusManager.instance.primaryFocus?.debugLabel, 'canvas');
        await primary(tester, LogicalKeyboardKey.keyA);
        expect(container.read(selectionProvider), {'1', '2'});
      });
    }
  }
}
