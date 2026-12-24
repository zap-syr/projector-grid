import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/services/external_links.dart';
import 'package:projector_grid/features/workspace/domain/update_check.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/update_dialog.dart';

import '../helpers/app_harness.dart';
import '../helpers/app_fonts.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/test_config_dir.dart';
import '../helpers/update_fakes.dart';

void main() {
  useTempConfigDir();
  setUpAll(loadAppFonts);

  Future<void> openHelp(WidgetTester tester) async {
    await tester.tap(find.text('Help'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  testWidgets('Help has Check for Updates above About, after the divider', (
    tester,
  ) async {
    await pumpApp(
      tester,
      FakeProtocolService(),
      overrides: updateBaseOverrides(FakeUpdateService()),
    );
    await openHelp(tester);
    final logs = tester.getTopLeft(find.text('Open Logs Folder')).dy;
    final check = tester.getTopLeft(find.text('Check for Updates')).dy;
    final about = tester.getTopLeft(find.text('About')).dy;
    expect(check, greaterThan(logs));
    expect(about, greaterThan(check));
    // No ellipsis, like the other items.
    expect(find.text('Check for Updates…'), findsNothing);
  });

  testWidgets('Documentation is the first entry of Help and opens the page', (
    tester,
  ) async {
    final opened = <String>[];
    debugOpenInBrowserOverride = opened.add;
    addTearDown(() => debugOpenInBrowserOverride = null);
    await pumpApp(
      tester,
      FakeProtocolService(),
      overrides: updateBaseOverrides(FakeUpdateService()),
    );
    await openHelp(tester);
    final tops = [
      for (final label in [
        'Documentation',
        'Keyboard Shortcuts',
        'OSC Reference',
        'Open Logs Folder',
        'Check for Updates',
        'About',
      ])
        tester.getTopLeft(find.text(label)).dy,
    ];
    expect(tops, [...tops]..sort());
    expect(find.byType(MenuItemButton), findsNWidgets(tops.length));

    await tester.tap(find.text('Documentation'), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(opened, ['https://projectorgrid.com/docs/']);
    expect(find.text('Documentation'), findsNothing, reason: 'the menu closed');
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('the menu bar is out of reach while a dialog is open', (
    tester,
  ) async {
    final service = FakeUpdateService();
    await pumpApp(
      tester,
      FakeProtocolService(),
      overrides: updateBaseOverrides(service),
    );
    await openHelp(tester);
    await tester.tap(find.text('Keyboard Shortcuts'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    // The window's own menu sits behind the dialog's barrier: it takes no
    // press, so no second window opens over the first.
    await tester.tap(find.text('Help'), warnIfMissed: false);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('OSC Reference'), findsNothing);
    expect(service.fetchCalls, 0);
  });

  testWidgets('Check for Updates starts a check and opens the dialog', (
    tester,
  ) async {
    final service = FakeUpdateService()
      ..onFetch = () => Completer<ReleaseInfo>().future;
    await pumpApp(
      tester,
      FakeProtocolService(),
      overrides: updateBaseOverrides(service),
    );
    await openHelp(tester);
    await tester.tap(find.text('Check for Updates'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(service.fetchCalls, 1);
    expect(find.byType(UpdateDialog), findsOneWidget);
    expect(find.text('Checking for updates'), findsOneWidget);
  });
}
