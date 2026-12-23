import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/services/panasonic_protocol_service.dart';
import 'package:projector_grid/features/workspace/domain/command_library/library_catalog.dart';
import 'package:projector_grid/features/workspace/domain/command_panel.dart';
import 'package:projector_grid/features/workspace/domain/command_panel_edit.dart';
import 'package:projector_grid/features/workspace/domain/panel_item_face.dart';
import 'package:projector_grid/features/workspace/domain/panel_values.dart';
import 'package:projector_grid/features/workspace/domain/projector_node.dart';
import 'package:projector_grid/features/workspace/presentation/providers/command_panel_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/panel_reader_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/selection_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/app_dropdown.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/control_bar/control_bar_parts.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/control_bar/panel_label_row.dart';

import 'fake_protocol_service.dart';
import 'panel_edit_harness.dart';
import 'provider_harness.dart';

/// Projectors that answer the queries of the library and, while [takes] is
/// true, have from then on what a command sets.
class ValuesProjectors extends FakeProtocolService {
  bool takes = true;

  void answer(String query, String? reply, {String ip = '10.0.0.1'}) =>
      (rawResponsesByIp[ip] ??= {})[query] = reply;

  @override
  Future<bool> sendCommand(
    String ip,
    int port,
    String login,
    String password,
    String cmd,
  ) async {
    final ok = await super.sendCommand(ip, port, login, password, cmd);
    if (!ok || !takes) return ok;
    for (final entry in kLibraryCatalog) {
      final query = entry.query;
      if (query != null && entrySends(entry, cmd)) {
        answer(query, cmd.substring(cmd.indexOf(':') + 1), ip: ip);
      }
    }
    return ok;
  }
}

ProjectorNode valuesNode(String id, {String model = 'PT-RQ35K'}) => node(id)
    .copyWith(
      name: model,
      powerStatus: PowerStatus.on,
      signal: '1080/60p',
      input: 'HDMI 1',
      polled: true,
    );

/// The page of the approved board: a dropdown, two On / Off pairs, a number, a
/// row of buttons and an action, with what was picked last.
const valuesPanel = CommandPanel(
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
            PanelItem(
              id: 'mode',
              entry: 'picture-mode',
              pick: 'standard',
              osc: 'picture-mode',
            ),
            PanelItem(id: 'qpd', entry: 'quad-pixel-drive', osc: 'qpd'),
            PanelItem(
              id: 'contrast',
              entry: 'contrast',
              value: 32,
              osc: 'contrast',
            ),
          ],
        ),
        PanelCard(
          id: 'c-2',
          title: 'Show',
          icon: 'star',
          items: [
            PanelItem(
              id: 'back',
              entry: 'back-color',
              show: PanelShow.buttons,
              options: ['blue', 'black', 'user-logo', 'default-logo'],
              osc: 'back-color',
            ),
            PanelItem(id: 'freeze', entry: 'freeze', osc: 'freeze'),
            PanelItem(id: 'status', entry: 'status-key', osc: 'status-screen'),
          ],
        ),
      ],
    ),
    PanelPage(
      id: 'p-2',
      name: 'Stage',
      cards: [
        PanelCard(
          id: 'c-3',
          title: 'Levels',
          icon: 'tune',
          items: [
            PanelItem(id: 'bright', entry: 'brightness', osc: 'brightness'),
          ],
        ),
      ],
    ),
  ],
);

/// The control bar with projectors that have values: 1 is selected and
/// answers what the board shows.
class PanelValuesHarness extends PanelEditHarness {
  PanelValuesHarness(super.configDir) : super(fake: ValuesProjectors()) {
    for (final ip in ['10.0.0.1', '10.0.0.2', '10.0.0.3']) {
      fake.rawResponsesByIp[ip] = {
        'QPM': 'CIN',
        'QVX:QPDI1': 'QPDI1=+00001',
        'QVR': '040',
        'QVB': '032',
        'QBC': '1',
        'QFZ': '0',
        kDetectedLensQuery: 'LNES6=ET-D75LE20',
      };
    }
  }

  ValuesProjectors get projectors => fake as ValuesProjectors;

  /// [read] false stops before the first query goes out.
  Future<void> open(
    WidgetTester tester, {
    CommandPanel panel = valuesPanel,
    ThemeData? theme,
    List<ProjectorNode>? nodes,
    Set<String> select = const {'1'},
    bool openPanelTab = true,
    bool read = true,
  }) async {
    final all = nodes ?? [valuesNode('1'), valuesNode('2'), valuesNode('3')];
    await pump(tester, panel: panel, theme: theme, openPanelTab: openPanelTab);
    for (final n in all) {
      fake.pollResults[n.ipAddress] = (
        ProbeResult.online,
        telemetry(modelName: n.name),
      );
    }
    // Not selected while the bar opens: the first reading starts here.
    container.read(selectionProvider.notifier).clear();
    container.read(workspaceProvider.notifier).setNodes(all);
    // A later poll finds them as they are then.
    await container.read(workspaceProvider.notifier).refreshAll();
    await tester.pumpAndSettle();
    container.read(selectionProvider.notifier).set(select);
    await tester.pump();
    if (read) await this.read(tester);
  }

  /// Lets the wait after a change and the queries behind it pass.
  Future<void> read(WidgetTester tester) async {
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pumpAndSettle();
  }

  Future<void> select(WidgetTester tester, Set<String> ids) async {
    container.read(selectionProvider.notifier).set(ids);
    await tester.pump();
  }

  /// The projector changes by itself, and its next poll is through.
  Future<void> changed(
    WidgetTester tester,
    Map<String, String?> answers,
  ) async {
    for (final MapEntry(key: query, value: reply) in answers.entries) {
      projectors.answer(query, reply);
    }
    await container.read(workspaceProvider.notifier).refreshAll();
    // The reader looks again whether the poll is through.
    for (var i = 0; i < 3; i++) {
      await tester.pump(PanelReaderNotifier.busyCheck);
    }
  }

  /// The words beside the name of an item; empty without any.
  String words(String id) {
    final rows = find
        .descendant(
          of: find.byKey(ValueKey('panel-item-$id')),
          matching: find.byType(PanelLabelRow),
        )
        .evaluate();
    if (rows.isEmpty) return '';
    return (rows.single.widget as PanelLabelRow).face?.words ?? '';
  }

  String field(String id) {
    final finder = find.byKey(ValueKey('panel-value-field-$id'));
    return (finder.evaluate().single.widget as TextField).controller!.text;
  }

  String? option(String id) =>
      (find
                  .descendant(
                    of: find.byKey(ValueKey('panel-choice-$id')),
                    matching: find.byType(AppDropdown<String>),
                  )
                  .evaluate()
                  .single
                  .widget
              as AppDropdown<String>)
          .value;

  PanelButtonMark? mark(String key) =>
      (find.byKey(ValueKey(key)).evaluate().single.widget as CommandButton)
          .mark;

  Finder dropdownSet(String id) => find.descendant(
    of: find.byKey(ValueKey('panel-choice-$id')),
    matching: find.byType(CommandButton),
  );

  bool isOn(Finder button) =>
      (button.evaluate().single.widget as CommandButton).onPressed != null;

  PanelItem item(String id) =>
      findPanelItem(container.read(commandPanelProvider), id)!;

  /// Opens the list of a dropdown and picks [label].
  Future<void> pick(WidgetTester tester, String id, String label) async {
    await tap(tester, find.byKey(ValueKey('panel-choice-$id')));
    await tester.tap(
      find
          .descendant(
            of: find.byType(MenuItemButton),
            matching: find.text(label),
          )
          .last,
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
  }

  /// Types into a number field as an operator does.
  Future<void> type(WidgetTester tester, String id, String text) async {
    final finder = find.byKey(ValueKey('panel-value-field-$id'));
    await tester.tap(finder, kind: PointerDeviceKind.mouse);
    await tester.pump();
    await tester.pump();
    await tester.enterText(finder, text);
    await tester.pump();
  }

  /// Leaves the bar with a click beside it.
  Future<void> leave(WidgetTester tester) async {
    await tester.tapAt(const Offset(100, 100), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
  }
}
