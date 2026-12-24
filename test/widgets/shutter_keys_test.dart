import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/core/services/panasonic_protocol_service.dart';
import 'package:projector_grid/features/workspace/domain/keyboard_shortcuts.dart';
import 'package:projector_grid/features/workspace/presentation/providers/selection_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';

import '../helpers/app_harness.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/provider_harness.dart';
import '../helpers/test_config_dir.dart';

/// The shutter keys in the whole app, with the canvas in front.
void main() {
  useTempConfigDir();

  late FakeProtocolService fake;
  setUp(() => fake = FakeProtocolService());

  List<String> sentTo(String ip) => [
    for (final (i, cmd) in fake.sentCommands)
      if (i == ip) cmd,
  ];

  /// The app with [count] projectors, all selected.
  Future<void> pumpSelected(WidgetTester tester, {int count = 2}) async {
    for (var i = 1; i <= count; i++) {
      fake.pollResults['10.0.0.$i'] = (ProbeResult.online, telemetry());
    }
    await pumpApp(tester, fake);
    final c = appContainer(tester);
    c.read(workspaceProvider.notifier).setNodes([
      for (var i = 1; i <= count; i++) node('$i', x: 40.0 + 160 * (i - 1)),
    ]);
    c.read(selectionProvider.notifier).set({
      for (var i = 1; i <= count; i++) '$i',
    });
    await tester.pumpAndSettle();
  }

  // Found by their words and pressed by their keys, so the list can not say
  // anything else than what the keys do.
  final rows = [
    for (final s in shortcutSections(macOS: false))
      for (final e in s.entries)
        if (e.description.contains('the shutter')) e,
  ];

  test('the list has the shutter keys', () {
    expect(
      {for (final r in rows) r.inputs.single.label: r.description},
      {'O': 'Open the shutter', 'I': 'Close the shutter'},
    );
  });

  for (final row in rows) {
    final key = row.inputs.single.label;
    testWidgets('$key does what its row says: ${row.description}', (
      tester,
    ) async {
      await pumpSelected(tester);
      await tester.sendKeyEvent(
        LogicalKeyboardKey(key.toLowerCase().codeUnitAt(0)),
      );
      await tester.pumpAndSettle();
      final expected = switch (row.description.split(' ').first) {
        'Open' => 'OSH:0',
        'Close' => 'OSH:1',
        final verb => fail('no command for $verb'),
      };
      expect(sentTo('10.0.0.1'), [expected]);
      expect(sentTo('10.0.0.2'), [expected]);
    });
  }
}
