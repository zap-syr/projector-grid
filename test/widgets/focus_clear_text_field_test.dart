import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/projector_node.dart';
import 'package:projector_grid/features/workspace/presentation/providers/easynt_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/color_correction_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/dialog_parts.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/scroll_fade.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/geometry_correction_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/network_setup/easynt_configure_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/scheduled_tasks/scheduled_tasks_dialog.dart';

import '../helpers/app_fonts.dart';
import '../helpers/easynt_fake_device.dart';
import '../helpers/fake_easynt_service.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/focus_clear_probe.dart';
import '../helpers/provider_harness.dart' show node;
import '../helpers/test_config_dir.dart';

/// The outer box (border included) of the text field the primary focus is in,
/// or null when the focus is somewhere else.
Rect? _focusedFieldBox(WidgetTester tester) {
  final focused = FocusManager.instance.primaryFocus?.context;
  if (focused == null) return null;
  Element? decorator;
  focused.visitAncestorElements((e) {
    if (e.widget is InputDecorator) {
      decorator = e;
      return false;
    }
    return true;
  });
  final box = decorator?.renderObject;
  if (box is! RenderBox) return null;
  return box.localToGlobal(Offset.zero) & box.size;
}

/// Tabs through the dialog and checks every text field the focus lands on:
/// its border box ends at least 4 px above the bottom fade and starts at
/// least 4 px under the top one (a body at its start or end has no fade on
/// that side). Returns how many fields were checked, and how many of them
/// with a fade on the side that mattered.
Future<({int fields, int scrolled})> _walkFields(
  WidgetTester tester, {
  int tabs = 60,
}) async {
  final scrollable = find
      .descendant(
        of: find.byType(DialogScrollBody).first,
        matching: find.byType(Scrollable),
      )
      .first;
  final viewport = tester.getRect(scrollable);
  final position = tester.state<ScrollableState>(scrollable).position;
  var fields = 0;
  var scrolled = 0;
  for (var i = 0; i < tabs; i++) {
    await tabOnce(tester);
    final box = _focusedFieldBox(tester);
    if (box == null || !viewport.overlaps(box)) continue;
    fields++;
    final atStart = position.pixels <= 0.5;
    final atEnd = position.pixels >= position.maxScrollExtent - 0.5;
    if (!atEnd) {
      scrolled++;
      expect(
        box.bottom,
        lessThanOrEqualTo(viewport.bottom - ScrollFade.defaultExtent - 4),
        reason: 'field $box clear of the bottom fade of $viewport',
      );
    }
    if (!atStart) {
      scrolled++;
      expect(
        box.top,
        greaterThanOrEqualTo(viewport.top + ScrollFade.defaultExtent + 4),
        reason: 'field $box clear of the top fade of $viewport',
      );
    }
    expect(
      box.top >= viewport.top && box.bottom <= viewport.bottom,
      isTrue,
      reason: 'field $box in view of $viewport',
    );
  }
  return (fields: fields, scrolled: scrolled);
}

void main() {
  useTempConfigDir();
  setUpAll(loadAppFonts);

  testWidgets('Configure at 800 x 600: Tab onto each field clears the fades '
      'with the field border, not its text', (tester) async {
    tester.view.physicalSize = const Size(800, 600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          easyntServiceProvider.overrideWithValue(FakeEasyntService()),
          protocolServiceProvider.overrideWithValue(FakeProtocolService()),
        ],
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => EasyntConfigureDialog.show(
                  context,
                  device: easyntFakeDevice(),
                  interfaceAddress: '192.168.0.5',
                  foundUnits: const [],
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
    // The network fields too: they are the fields at the bottom of the body.
    await tester.tap(
      find.byKey(const ValueKey('configure-network-switch')),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    final (:fields, :scrolled) = await _walkFields(tester);
    expect(fields, greaterThanOrEqualTo(5), reason: 'the walk met the fields');
    expect(scrolled, greaterThan(0), reason: 'some stop had a fade to clear');
  });

  testWidgets('Curved Correction at 800 x 600: Throw ratio and the other '
      'fields clear the fades', (tester) async {
    tester.view.physicalSize = const Size(800, 600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final fake = FakeProtocolService()
      ..rawResponses.addAll({'QVX:GMMI0': 'GMMI0=+00002', 'QID': 'PT-RZ120'});
    await tester.pumpWidget(
      ProviderScope(
        overrides: [protocolServiceProvider.overrideWithValue(fake)],
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) => const GeometryCorrectionDialog(
                      node: ProjectorNode(
                        id: '1',
                        name: 'P',
                        ipAddress: '10.0.0.1',
                        x: 0,
                        y: 0,
                      ),
                    ),
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(find.text('Throw ratio'), findsWidgets);
    final (:fields, :scrolled) = await _walkFields(tester);
    expect(fields, greaterThanOrEqualTo(2), reason: 'the walk met the fields');
    expect(scrolled, greaterThan(0), reason: 'some stop had a fade to clear');
  });

  testWidgets('the scheduled task editor at 800 x 600: its fields clear the '
      'fades', (tester) async {
    tester.view.physicalSize = const Size(800, 600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          protocolServiceProvider.overrideWithValue(FakeProtocolService()),
        ],
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          home: Builder(
            builder: (context) => Scaffold(
              body: GestureDetector(
                onTap: () => showDialog<void>(
                  context: context,
                  builder: (_) => const ScheduledTasksDialog(),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    final c = ProviderScope.containerOf(tester.element(find.text('open')));
    c.listen(workspaceProvider, (_, _) {});
    c.read(workspaceProvider.notifier).setNodes([node('1')]);
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('new-task')));
    await tester.pumpAndSettle();
    final (:fields, :scrolled) = await _walkFields(tester, tabs: 80);
    expect(fields, greaterThanOrEqualTo(2), reason: 'the walk met the fields');
    expect(scrolled, greaterThan(0), reason: 'some stop had a fade to clear');
  });

  testWidgets('the Colour dialog at 800 x 600: its fields clear the fades', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final fake = FakeProtocolService();
    fake.rawResponses.addAll({
      'QVX:CMAI0': 'CMAI0=+00001',
      'QTE': 'ER401',
      'QMR': '2048,0096,0000',
      'QMG': '0000,2048,0000',
      'QMB': '0000,0000,2048',
      for (final (i, v) in const [
        '2048,0000,0000',
        '0000,2048,0000',
        '0000,0000,2048',
        '0000,2048,2048',
        '2048,0000,2048',
        '2048,2048,0000',
        '2048,2048,2048',
      ].indexed)
        'QVX:C7CS$i': 'C7CS$i=$v',
      'QHR': '138',
      'QHG': '128',
      'QHB': '117',
      'QOR': '113',
      'QOG': '128',
      'QOB': '148',
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [protocolServiceProvider.overrideWithValue(fake)],
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          home: Builder(
            builder: (context) => Scaffold(
              body: GestureDetector(
                onTap: () => showDialog<void>(
                  context: context,
                  builder: (_) => const ColorCorrectionDialog(
                    node: ProjectorNode(
                      id: '1',
                      name: 'P',
                      ipAddress: '10.0.0.1',
                      x: 0,
                      y: 0,
                    ),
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
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    final (:fields, :scrolled) = await _walkFields(tester, tabs: 80);
    expect(fields, greaterThanOrEqualTo(2), reason: 'the walk met the fields');
    expect(scrolled, greaterThan(0), reason: 'some stop had a fade to clear');
  });
}
