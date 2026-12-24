import 'dart:convert';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/services/panasonic_protocol_service.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/command_panel.dart';
import 'package:projector_grid/features/workspace/domain/custom_command.dart';
import 'package:projector_grid/features/workspace/presentation/providers/command_panel_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/selection_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/control_bar.dart';

import 'fake_panel_file_dialogs.dart';
import 'fake_protocol_service.dart';
import 'provider_harness.dart';

/// A two-page panel for the Edit mode tests: a dropdown, an On / Off pair,
/// buttons, an action and a raw command on the first page, one card on the
/// second.
const editPanel = CommandPanel(
  page: 'p-1',
  pages: [
    PanelPage(
      id: 'p-1',
      name: 'Show',
      cards: [
        PanelCard(
          id: 'c-1',
          title: 'Picture',
          icon: 'image',
          items: [
            PanelItem(id: 'i-1', entry: 'picture-mode', osc: 'picture-mode'),
            PanelItem(id: 'i-2', entry: 'quad-pixel-drive', osc: 'qpd'),
            PanelItem(
              id: 'i-3',
              entry: 'lens-memory-load',
              show: PanelShow.buttons,
              options: ['memory-1', 'memory-2'],
              osc: 'lens-memory-load',
            ),
          ],
        ),
        PanelCard(
          id: 'c-2',
          title: 'Utility',
          icon: 'tune',
          items: [
            PanelItem(id: 'i-4', entry: 'status-key', osc: 'status-screen'),
            PanelItem(
              id: 'i-5',
              raw: CustomCommand(
                id: '1734',
                name: 'House look',
                command: 'VXX:LOPI2=+00500',
              ),
            ),
          ],
        ),
        PanelCard(id: 'c-5', title: 'Empty', icon: 'tune'),
      ],
    ),
    PanelPage(
      id: 'p-2',
      name: 'Stage',
      cards: [
        PanelCard(
          id: 'c-3',
          title: 'Display',
          icon: 'desktop',
          items: [
            PanelItem(
              id: 'i-6',
              entry: 'projection-method',
              osc: 'projection-method',
            ),
          ],
        ),
      ],
    ),
  ],
);

/// Done, in the bar under the cards: there only in Edit mode.
final panelEditDone = find.byKey(const ValueKey('panel-edit-done'));

bool panelIsEditing() => panelEditDone.evaluate().isNotEmpty;

/// Clicks the panel menu's first row, `Edit Panel` or `Done Editing`, and lets
/// the time pass in which the second click of a double click is taken there.
/// Another press may be held meanwhile: this one is then a finger with a
/// [pointer] of its own.
Future<void> pickPanelEditRow(WidgetTester tester, {int? pointer}) async {
  for (final key in ['panel-menu', 'panel-menu-edit']) {
    await tester.tap(
      find.byKey(ValueKey(key)),
      pointer: pointer,
      kind: pointer == null ? PointerDeviceKind.mouse : PointerDeviceKind.touch,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }
}

/// Starts Edit mode the way a user does, from either tab.
Future<void> startPanelEditing(WidgetTester tester) async {
  expect(panelIsEditing(), isFalse, reason: 'Edit mode is on already');
  await pickPanelEditRow(tester);
  await tester.pumpAndSettle();
  expect(panelIsEditing(), isTrue);
}

/// Ends Edit mode with `Done Editing` of the panel menu.
Future<void> endPanelEditing(WidgetTester tester) async {
  expect(panelIsEditing(), isTrue, reason: 'Edit mode is not on');
  await pickPanelEditRow(tester);
  await tester.pumpAndSettle();
  expect(panelIsEditing(), isFalse);
}

/// The control bar on the right of a tall window with one selected projector,
/// for the Edit mode tests; call it inside `main`.
class PanelEditHarness {
  PanelEditHarness(this.configDir, {FakeProtocolService? fake})
    : fake = fake ?? FakeProtocolService();

  final Directory Function() configDir;
  final FakeProtocolService fake;
  final fileDialogs = FakePanelFileDialogs();
  late ProviderContainer container;

  /// With [several] a second projector is selected too: the items then show
  /// what the panel remembers, not what the projector has.
  Future<void> pump(
    WidgetTester tester, {
    CommandPanel? panel,
    ThemeData? theme,
    bool openPanelTab = true,
    bool several = false,
  }) async {
    tester.view.physicalSize = const Size(1280, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final ids = ['1', if (several) '2'];
    for (final id in ids) {
      fake.pollResults['10.0.0.$id'] = (ProbeResult.online, telemetry());
    }
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          protocolServiceProvider.overrideWithValue(fake),
          ...fileDialogs.overrides,
        ],
        child: MaterialApp(
          theme: theme ?? AppTheme.darkTheme,
          home: const Scaffold(
            body: Row(
              children: [
                Expanded(child: SizedBox()),
                ControlBar(),
              ],
            ),
          ),
        ),
      ),
    );
    container = ProviderScope.containerOf(
      tester.element(find.byType(ControlBar)),
    );
    container.listen(workspaceProvider, (_, _) {});
    container.listen(selectionProvider, (_, _) {});
    container.listen(commandPanelProvider, (_, _) {});
    container.read(workspaceProvider.notifier).setNodes([
      for (final id in ids) node(id),
    ]);
    container.read(selectionProvider.notifier).set(ids.toSet());
    container
        .read(commandPanelProvider.notifier)
        .edit((_) => panel ?? editPanel);
    await tester.pumpAndSettle();
    if (openPanelTab) await tap(tester, find.text('Panel'));
  }

  /// What the first projector was sent.
  List<String> sent() => [
    for (final (ip, cmd) in fake.sentCommands)
      if (ip == '10.0.0.1') cmd,
  ];

  CommandPanel get panel => container.read(commandPanelProvider);

  Map<String, dynamic> saved() => jsonDecode(
    File('${configDir().path}/command_panel.json').readAsStringSync(),
  ) as Map<String, dynamic>;

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
  }

  /// Taps where the finder is without checking that it is hit: a control that
  /// is inert in Edit mode must not answer.
  Future<void> tapInert(WidgetTester tester, Finder finder) async {
    await tester.tap(
      finder,
      kind: PointerDeviceKind.mouse,
      warnIfMissed: false,
    );
    await tester.pumpAndSettle();
  }

  Future<void> edit(WidgetTester tester) => startPanelEditing(tester);

  Future<void> endEdit(WidgetTester tester) => endPanelEditing(tester);

  Future<void> menu(WidgetTester tester, String button, [String? row]) async {
    await tap(tester, find.byKey(ValueKey(button)));
    if (row != null) await tap(tester, find.byKey(ValueKey('$button-$row')));
  }

  /// Drags the handle [handle] to the middle of the lower half of [target].
  Future<void> drag(
    WidgetTester tester,
    Finder handle,
    Finder target, {
    bool lowerHalf = true,
  }) async {
    final from = tester.getCenter(handle);
    final rect = tester.getRect(target);
    final to = Offset(
      rect.center.dx,
      lowerHalf ? rect.bottom - 2 : rect.top + 2,
    );
    final gesture = await tester.startGesture(
      from,
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump(const Duration(milliseconds: 50));
    await gesture.moveBy(const Offset(0, 10));
    await tester.pump(const Duration(milliseconds: 50));
    await gesture.moveTo(to);
    await tester.pump(const Duration(milliseconds: 50));
    await gesture.up();
    await tester.pumpAndSettle();
  }
}
