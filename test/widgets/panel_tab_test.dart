import 'dart:convert';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/services/panasonic_protocol_service.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/command_panel.dart';
import 'package:projector_grid/features/workspace/domain/command_panel_edit.dart';
import 'package:projector_grid/features/workspace/domain/confirmation_policy.dart';
import 'package:projector_grid/features/workspace/domain/custom_command.dart';
import 'package:projector_grid/features/workspace/domain/log_event.dart';
import 'package:projector_grid/features/workspace/presentation/providers/app_settings_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/command_panel_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/custom_commands_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/event_log_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/selection_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/app_dropdown.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/confirm_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/control_bar.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/control_bar/control_bar_parts.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/control_bar/control_bar_tab_row.dart';

import '../helpers/app_fonts.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/provider_harness.dart';
import '../helpers/test_config_dir.dart';

/// One card of [items] on one page.
CommandPanel _panel(List<PanelItem> items, {String title = 'Test'}) =>
    CommandPanel(
      page: 'p-1',
      pages: [
        PanelPage(
          id: 'p-1',
          name: 'Panel',
          cards: [PanelCard(id: 'c-1', title: title, items: items)],
        ),
      ],
    );

Future<void> openTab(WidgetTester tester, String label) async {
  await tester.tap(find.text(label), kind: PointerDeviceKind.mouse);
  await tester.pumpAndSettle();
}

PanelItem _entry(
  String id,
  String entry, {
  String? pick,
  PanelShow show = PanelShow.dropdown,
  List<String>? options,
}) => PanelItem(id: id, entry: entry, pick: pick, show: show, options: options);

void main() {
  final configDir = useTempConfigDir();
  setUpAll(loadAppFonts);

  late FakeProtocolService fake;
  late ProviderContainer container;

  setUp(() => fake = FakeProtocolService());

  /// The control bar on the right of a tall window, [count] projectors, all
  /// selected unless [select] says otherwise, on the migrated default panel
  /// unless [panel] replaces it.
  Future<void> pumpBar(
    WidgetTester tester, {
    int count = 1,
    Set<String>? select,
    CommandPanel? panel,
    ConfirmationPolicy policy = const ConfirmationPolicy(),
    Set<String> lensLocked = const {},
    List<(String, String)> commands = const [],
  }) async {
    tester.view.physicalSize = const Size(1280, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    for (var i = 1; i <= count; i++) {
      fake.pollResults['10.0.0.$i'] = (ProbeResult.online, telemetry());
    }
    await tester.pumpWidget(
      ProviderScope(
        overrides: [protocolServiceProvider.overrideWithValue(fake)],
        child: MaterialApp(
          theme: AppTheme.darkTheme,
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
    container.read(appSettingsProvider.notifier).setConfirmations(policy);
    for (final (name, command) in commands) {
      container.read(customCommandsProvider.notifier).add(name, command);
    }
    final ws = container.read(workspaceProvider.notifier);
    ws.setNodes([for (var i = 1; i <= count; i++) node('$i')]);
    if (lensLocked.isNotEmpty) {
      ws.setLensLocked(lensLocked, true, source: CommandSource.controlBar);
    }
    container
        .read(selectionProvider.notifier)
        .set(select ?? {for (var i = 1; i <= count; i++) '$i'});
    if (panel != null) {
      container.read(commandPanelProvider.notifier).edit((_) => panel);
    }
    await tester.pumpAndSettle();
    // The tab opens on General; every test here is about the Panel tab
    // unless it says so.
    await openTab(tester, 'Panel');
  }

  List<String> sent() => [for (final (_, cmd) in fake.sentCommands) cmd];

  CommandPanel panelNow() => container.read(commandPanelProvider);

  Map<String, dynamic> savedFile() => jsonDecode(
    File('${configDir().path}/command_panel.json').readAsStringSync(),
  ) as Map<String, dynamic>;

  Future<void> click(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
  }

  Finder item(String id) => find.byKey(ValueKey('panel-item-$id'));
  Finder buttonIn(Finder scope, String label) => find.descendant(
    of: scope,
    matching: find.byWidgetPredicate(
      (w) => w is CommandButton && w.label == label,
    ),
  );

  /// Opens the dropdown of the Choice item [id] and picks [label].
  Future<void> pick(WidgetTester tester, String id, String label) async {
    final field = find.descendant(
      of: find.byKey(ValueKey('panel-choice-$id')),
      matching: find.byType(AppDropdown<String>),
    );
    await click(tester, field);
    await click(tester, find.widgetWithText(MenuItemButton, label).last);
  }

  Finder setButton(String id, {String label = 'Set'}) =>
      buttonIn(find.byKey(ValueKey('panel-choice-$id')), label);

  /// The menu button inside a menu row, which carries the key.
  Finder menuButton(String rowKey) => find.descendant(
    of: find.byKey(ValueKey(rowKey)),
    matching: find.byType(MenuItemButton),
  );

  Future<void> openPanelMenu(WidgetTester tester) =>
      click(tester, find.byKey(const ValueKey('panel-menu')));

  final dialog = find.byType(ConfirmDialog<bool>);

  group('the tab row', () {
    testWidgets('keeps its place on both tabs and with one or two pages', (
      tester,
    ) async {
      await pumpBar(tester);
      final keys = [
        const ValueKey('control-bar-tabs'),
        const ValueKey('panel-edit'),
        const ValueKey('panel-menu'),
      ];
      Map<Key, (Offset, Size)> places() => {
        for (final k in keys)
          k: (tester.getTopLeft(find.byKey(k)), tester.getSize(find.byKey(k))),
      };

      final onPanel = places();
      await openTab(tester, 'General');
      expect(places(), onPanel, reason: 'General, one page');

      container
          .read(commandPanelProvider.notifier)
          .edit((p) => addPage(p, 'Stage'));
      await tester.pumpAndSettle();
      expect(places(), onPanel, reason: 'General, two pages');
      await openTab(tester, 'Panel');
      expect(places(), onPanel, reason: 'Panel, two pages');

      expect(
        tester.getSize(find.byKey(const ValueKey('panel-edit'))),
        const Size(32, 32),
      );
      expect(
        tester.getSize(find.byKey(const ValueKey('panel-menu'))),
        const Size(32, 32),
      );
    });

    testWidgets('has the General and Panel tabs only', (tester) async {
      await pumpBar(tester);
      final strip = find.byKey(const ValueKey('control-bar-tabs'));
      final labels = [
        for (final t in tester.widgetList<Text>(
          find.descendant(of: strip, matching: find.byType(Text)),
        ))
          t.data,
      ];
      expect(labels, ['General', 'Panel']);
      expect(find.text('System'), findsNothing);
    });

    testWidgets('the pencil is there and disabled on both tabs', (
      tester,
    ) async {
      await pumpBar(tester);
      for (final tab in ['Panel', 'General']) {
        await openTab(tester, tab);
        final pencil = find.byKey(const ValueKey('panel-edit'));
        expect(pencil, findsOneWidget, reason: tab);
        expect(tester.widget<PanelRoundButton>(pencil).onPressed, isNull);
      }
    });
  });

  group('the page switcher', () {
    testWidgets('shows only with two or more pages', (tester) async {
      await pumpBar(tester);
      final switcher = find.byKey(const ValueKey('panel-page-switcher'));
      expect(switcher, findsNothing);

      container
          .read(commandPanelProvider.notifier)
          .edit((p) => addPage(p, 'Stage'));
      await tester.pumpAndSettle();
      expect(switcher, findsOneWidget);
      expect(find.text('Page: Stage'), findsOneWidget);

      container
          .read(commandPanelProvider.notifier)
          .edit((p) => deletePage(p, 'p-2'));
      await tester.pumpAndSettle();
      expect(switcher, findsNothing);
    });

    testWidgets('keeps its height and the cards their place under it', (
      tester,
    ) async {
      await pumpBar(tester);
      final notifier = container.read(commandPanelProvider.notifier);
      notifier.edit((p) => addPage(p, 'Stage'));
      notifier.edit((p) => showPage(p, 'p-1'));
      await tester.pumpAndSettle();
      final switcher = find.byKey(const ValueKey('panel-page-switcher'));
      final card = find.byKey(const ValueKey('panel-card-c-1'));
      final height = tester.getSize(switcher).height;
      final cardTop = tester.getTopLeft(card).dy;
      expect(height, 36);

      // A third page with a long name changes neither.
      notifier.edit(
        (p) => addPage(p, 'A page with a very long name for the stage show'),
      );
      notifier.edit((p) => showPage(p, 'p-1'));
      await tester.pumpAndSettle();
      expect(tester.getSize(switcher).height, height);
      expect(tester.getTopLeft(card).dy, cardTop);

      // Showing another page keeps the switcher where it was.
      final switcherTop = tester.getTopLeft(switcher).dy;
      notifier.edit((p) => showPage(p, 'p-2'));
      await tester.pumpAndSettle();
      expect(tester.getSize(switcher).height, height);
      expect(tester.getTopLeft(switcher).dy, switcherTop);
    });

    testWidgets('switching the page sends nothing and saves the page', (
      tester,
    ) async {
      await pumpBar(tester);
      container
          .read(commandPanelProvider.notifier)
          .edit((p) => addCard(addPage(p, 'Stage'), 'p-2', 'Second'));
      container
          .read(commandPanelProvider.notifier)
          .edit((p) => showPage(p, 'p-1'));
      await tester.pumpAndSettle();
      expect(find.text('Page: Panel'), findsOneWidget);

      await click(tester, find.byKey(const ValueKey('panel-page-switcher')));
      await click(tester, find.widgetWithText(MenuItemButton, 'Stage').last);

      expect(panelNow().page, 'p-2');
      expect(savedFile()['page'], 'p-2');
      expect(find.text('Second'), findsOneWidget);
      expect(find.text('Picture'), findsNothing);
      expect(sent(), isEmpty);
    });
  });

  group('the panel menu', () {
    testWidgets('lists its items in order, only Collapse and Expand '
        'enabled', (tester) async {
      await pumpBar(tester);
      await openPanelMenu(tester);

      final order = [
        ('panel-menu-search', 'Search Panel'),
        ('panel-menu-collapse', 'Collapse All'),
        ('panel-menu-expand', 'Expand All'),
        ('panel-menu-new-page', 'New Page...'),
        ('panel-menu-rename-page', 'Rename Page...'),
        ('panel-menu-manage-pages', 'Manage Pages...'),
        ('panel-menu-delete-page', 'Delete Page'),
      ];
      var top = -1.0;
      for (final (key, label) in order) {
        final row = find.byKey(ValueKey(key));
        expect(row, findsOneWidget, reason: key);
        expect(
          find.descendant(of: row, matching: find.text(label)),
          findsOneWidget,
          reason: key,
        );
        final y = tester.getTopLeft(row).dy;
        expect(y, greaterThan(top), reason: key);
        top = y;
        final enabled =
            key == 'panel-menu-collapse' || key == 'panel-menu-expand';
        expect(
          tester.widget<MenuItemButton>(menuButton(key)).onPressed != null,
          enabled,
          reason: key,
        );
      }
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('panel-menu-search')),
          matching: find.text('Ctrl+F'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('the shortcut reads Cmd+F on a Mac', (tester) async {
      await pumpBar(tester);
      await openPanelMenu(tester);
      expect(find.text('Cmd+F'), findsOneWidget);
    }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

    testWidgets('Collapse All and Expand All fold every card of the page and '
        'save', (tester) async {
      await pumpBar(tester);
      expect(item('i-1'), findsOneWidget);

      await openPanelMenu(tester);
      await click(tester, find.byKey(const ValueKey('panel-menu-collapse')));
      expect(
        [for (final c in panelNow().currentPage.cards) c.collapsed],
        [true, true, true],
      );
      expect(
        [for (final c in savedFile()['pages'][0]['cards']) c['collapsed']],
        [true, true, true],
      );
      expect(item('i-1'), findsNothing);
      expect(find.text('3 items'), findsOneWidget);

      await openPanelMenu(tester);
      await click(tester, find.byKey(const ValueKey('panel-menu-expand')));
      expect(
        [for (final c in panelNow().currentPage.cards) c.collapsed],
        [false, false, false],
      );
      expect(
        [for (final c in savedFile()['pages'][0]['cards']) c['collapsed']],
        [false, false, false],
      );
      expect(item('i-1'), findsOneWidget);
      expect(sent(), isEmpty);
    });

    testWidgets('Collapse All from the General tab shows the Panel', (
      tester,
    ) async {
      await pumpBar(tester);
      await openTab(tester, 'General');
      await openPanelMenu(tester);
      await click(tester, find.byKey(const ValueKey('panel-menu-collapse')));
      expect(find.byKey(const ValueKey('panel-card-c-1')), findsOneWidget);
      expect(
        tester.getTopLeft(find.byKey(const ValueKey('panel-card-c-1'))).dx,
        greaterThan(0),
      );
      expect(panelNow().currentPage.cards.every((c) => c.collapsed), isTrue);
    });

    testWidgets('Collapse All and Expand All are off on a page without '
        'cards', (tester) async {
      await pumpBar(
        tester,
        panel: const CommandPanel(
          page: 'p-1',
          pages: [PanelPage(id: 'p-1', name: 'Panel')],
        ),
      );
      await openPanelMenu(tester);
      for (final key in ['panel-menu-collapse', 'panel-menu-expand']) {
        expect(
          tester.widget<MenuItemButton>(menuButton(key)).onPressed,
          isNull,
          reason: key,
        );
      }
    });
  });

  group('a card', () {
    testWidgets('folds on a header click, saves, and sends nothing', (
      tester,
    ) async {
      await pumpBar(tester);
      final header = find.byKey(const ValueKey('panel-fold-c-1'));
      expect(item('i-1'), findsOneWidget);

      await click(tester, header);
      expect(panelNow().currentPage.cards.first.collapsed, isTrue);
      expect(savedFile()['pages'][0]['cards'][0]['collapsed'], isTrue);
      expect(item('i-1'), findsNothing);
      expect(find.text('2 items'), findsOneWidget);
      // The other cards stay as they were.
      expect(panelNow().currentPage.cards[1].collapsed, isFalse);

      await click(tester, header);
      expect(panelNow().currentPage.cards.first.collapsed, isFalse);
      expect(savedFile()['pages'][0]['cards'][0]['collapsed'], isFalse);
      expect(item('i-1'), findsOneWidget);
      expect(sent(), isEmpty);
    });

    testWidgets('the chevron folds it too', (tester) async {
      await pumpBar(tester);
      await click(tester, find.byKey(const ValueKey('panel-chevron-c-2')));
      expect(panelNow().currentPage.cards[1].collapsed, isTrue);
      expect(sent(), isEmpty);
    });
  });

  group('the migrated default panel', () {
    testWidgets('shows the Picture, Display and Shutter fade cards', (
      tester,
    ) async {
      await pumpBar(tester);
      for (final title in ['Picture', 'Display', 'Shutter fade']) {
        expect(find.text(title), findsOneWidget, reason: title);
      }
      for (final name in [
        'Picture mode',
        'Quad Pixel Drive',
        'Back color',
        'Startup logo',
        'Projection method',
        'Shutter fade in',
        'Shutter fade out',
      ]) {
        expect(find.text(name), findsOneWidget, reason: name);
      }
      // The picks the System tab started on.
      expect(find.text('Standard'), findsWidgets);
      expect(find.text('Blue'), findsWidgets);
      expect(find.text('Front, desk'), findsWidgets);
      expect(find.text('Default logo'), findsWidgets);
    });

    testWidgets('has no System or Custom tab, and no Custom card without '
        'custom commands', (tester) async {
      await pumpBar(tester);
      expect(find.text('System'), findsNothing);
      expect(find.text('Custom'), findsNothing);
    });

    testWidgets('a custom command added to the panel is a Run row of the '
        'Custom card', (tester) async {
      await pumpBar(tester, commands: [('Freeze', 'OFZ:1')]);
      final raws = panelNow().rawCommands;
      expect(raws, hasLength(1));
      expect(find.text('Freeze'), findsOneWidget);
      expect(find.text('OFZ:1'), findsOneWidget);
      await click(tester, find.byKey(ValueKey('run-${raws.single.id}')));
      expect(sent(), ['OFZ:1']);
    });
  });

  group('what each kind sends', () {
    testWidgets('an Action sends its command', (tester) async {
      await pumpBar(tester, panel: _panel([_entry('i-1', 'status-key')]));
      await click(tester, find.byKey(const ValueKey('panel-action-i-1')));
      expect(sent(), ['STS']);
    });

    testWidgets('a Toggle sends On and Off', (tester) async {
      await pumpBar(tester, panel: _panel([_entry('i-1', 'quad-pixel-drive')]));
      await click(tester, find.byKey(const ValueKey('panel-on-i-1')));
      await click(tester, find.byKey(const ValueKey('panel-off-i-1')));
      expect(sent(), ['VXX:QPDI1=+00001', 'VXX:QPDI1=+00000']);
    });

    testWidgets('a Choice as a dropdown sends only on Set, the pick alone '
        'sends nothing', (tester) async {
      await pumpBar(
        tester,
        panel: _panel([_entry('i-1', 'picture-mode', pick: 'standard')]),
      );
      await pick(tester, 'i-1', 'Cinema');
      expect(sent(), isEmpty);
      expect(panelNow().currentPage.cards.first.items.first.pick, 'cinema');

      await click(tester, setButton('i-1'));
      expect(sent(), ['VPM:CIN']);
    });

    testWidgets('a dropdown that was never picked sends its stored pick', (
      tester,
    ) async {
      await pumpBar(
        tester,
        panel: _panel([_entry('i-1', 'picture-mode', pick: 'standard')]),
      );
      await click(tester, setButton('i-1'));
      expect(sent(), ['VPM:STD']);
    });

    testWidgets('a dropdown with no stored pick reads and sends its first '
        'option', (tester) async {
      await pumpBar(tester, panel: _panel([_entry('i-1', 'back-color')]));
      await click(tester, setButton('i-1'));
      expect(sent(), ['OBC:0']);
    });

    testWidgets('a Choice as buttons sends the button pressed', (tester) async {
      await pumpBar(
        tester,
        panel: _panel([_entry('i-1', 'back-color', show: PanelShow.buttons)]),
      );
      await click(tester, find.byKey(const ValueKey('panel-option-i-1-black')));
      expect(sent(), ['OBC:1']);
      await click(
        tester,
        find.byKey(const ValueKey('panel-option-i-1-default-logo')),
      );
      expect(sent(), ['OBC:1', 'OBC:3']);
    });

    testWidgets('lens memory as buttons loads the memory of its number', (
      tester,
    ) async {
      await pumpBar(
        tester,
        panel: _panel([
          _entry('i-1', 'lens-memory-load', show: PanelShow.buttons),
        ]),
      );
      await click(
        tester,
        find.byKey(const ValueKey('panel-option-i-1-memory-3')),
      );
      await click(
        tester,
        find.byKey(const ValueKey('panel-option-i-1-memory-10')),
      );
      expect(sent(), ['VXX:LNMI1=+00002', 'VXX:LNMI1=+00009']);
    });

    testWidgets('a raw command runs with its own command', (tester) async {
      final panel = _panel([
        PanelItem(id: 'i-1', raw: _raw('r-1', 'Freeze', 'OFZ:1')),
      ]);
      await pumpBar(tester, panel: panel);
      expect(find.text('Freeze'), findsOneWidget);
      await click(tester, find.byKey(const ValueKey('run-r-1')));
      expect(sent(), ['OFZ:1']);
    });

    testWidgets('an entry this version does not know is shown and cannot '
        'send', (tester) async {
      await pumpBar(
        tester,
        panel: _panel([
          const PanelItem(
            id: 'i-1',
            entry: 'future-entry',
            unknownJson: {'id': 'i-1', 'entry': 'future-entry'},
          ),
        ]),
      );
      final row = find.byKey(const ValueKey('panel-unknown-i-1'));
      expect(row, findsOneWidget);
      expect(
        find.descendant(
          of: row,
          matching: find.text('Not available in this version'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: row, matching: find.byType(CommandButton)),
        findsNothing,
      );
    });

    testWidgets('an item label replaces the entry name', (tester) async {
      await pumpBar(
        tester,
        panel: _panel([
          const PanelItem(id: 'i-1', entry: 'status-key', label: 'Show status'),
        ]),
      );
      expect(find.text('Show status'), findsOneWidget);
      expect(find.text('Status screen'), findsNothing);
    });
  });

  group('buttons layout', () {
    testWidgets('three short labels share one row at one width', (
      tester,
    ) async {
      await pumpBar(
        tester,
        panel: _panel([
          _entry(
            'i-1',
            'picture-mode',
            show: PanelShow.buttons,
            options: ['natural', 'cinema', 'user'],
          ),
        ]),
      );
      final rects = [
        for (final o in ['natural', 'cinema', 'user'])
          tester.getRect(find.byKey(ValueKey('panel-option-i-1-$o'))),
      ];
      expect(rects.map((r) => r.top).toSet(), hasLength(1));
      expect(rects.map((r) => r.width).toSet(), hasLength(1));
      expect(rects[0].right, lessThan(rects[1].left));
      expect(rects[1].right, lessThan(rects[2].left));
    });

    testWidgets('Blue, Black and Default logo go two to a row', (tester) async {
      await pumpBar(
        tester,
        panel: _panel([
          _entry(
            'i-1',
            'back-color',
            show: PanelShow.buttons,
            options: ['blue', 'black', 'default-logo'],
          ),
        ]),
      );
      Rect rect(String o) =>
          tester.getRect(find.byKey(ValueKey('panel-option-i-1-$o')));
      expect(rect('blue').top, rect('black').top);
      expect(rect('default-logo').top, greaterThan(rect('blue').top));
      expect(rect('default-logo').left, rect('blue').left);
      expect(rect('default-logo').width, rect('blue').width);
      expect(rect('black').width, rect('blue').width);
    });

    testWidgets('lens memory is ten buttons in two rows of five, labelled '
        '1 to 10', (tester) async {
      await pumpBar(
        tester,
        panel: _panel([
          _entry('i-1', 'lens-memory-load', show: PanelShow.buttons),
        ]),
      );
      final rects = [
        for (var i = 1; i <= 10; i++)
          tester.getRect(find.byKey(ValueKey('panel-option-i-1-memory-$i'))),
      ];
      expect(rects.map((r) => r.top).toSet(), hasLength(2));
      expect(rects.sublist(0, 5).map((r) => r.top).toSet(), hasLength(1));
      expect(rects.sublist(5).map((r) => r.top).toSet(), hasLength(1));
      expect(rects.map((r) => r.width).toSet(), hasLength(1));
      expect(rects[5].left, rects[0].left);
      for (var i = 1; i <= 10; i++) {
        expect(
          buttonIn(find.byKey(const ValueKey('panel-item-i-1')), '$i'),
          findsOneWidget,
          reason: '$i',
        );
      }
    });

    testWidgets('a short last row stays on the left at the same width', (
      tester,
    ) async {
      await pumpBar(
        tester,
        panel: _panel([
          _entry(
            'i-1',
            'lens-memory-load',
            show: PanelShow.buttons,
            options: [for (var i = 1; i <= 7; i++) 'memory-$i'],
          ),
        ]),
      );
      Rect rect(int i) =>
          tester.getRect(find.byKey(ValueKey('panel-option-i-1-memory-$i')));
      expect(rect(6).left, rect(1).left);
      expect(rect(7).left, rect(2).left);
      expect(rect(6).width, rect(1).width);
    });
  });

  group('confirmations', () {
    testWidgets('a dangerous entry asks even with the policy Never, in red, '
        'and Cancel sends nothing', (tester) async {
      await pumpBar(
        tester,
        panel: _panel([_entry('i-1', 'projection-method', pick: 'front-desk')]),
      );
      await pick(tester, 'i-1', 'Rear, desk');
      await click(tester, setButton('i-1'));

      expect(dialog, findsOneWidget);
      expect(find.text('Projection method: Rear, desk?'), findsOneWidget);
      expect(tester.widget<ConfirmDialog<bool>>(dialog).destructive, isTrue);
      final confirm = find.descendant(
        of: dialog,
        matching: find.widgetWithText(FilledButton, 'Set'),
      );
      final cs = Theme.of(tester.element(find.byType(ControlBar))).colorScheme;
      expect(
        tester
            .widget<FilledButton>(confirm)
            .style
            ?.backgroundColor
            ?.resolve({}),
        cs.error,
      );
      expect(sent(), isEmpty);

      await tester.pump(const Duration(milliseconds: 600));
      await click(tester, find.text('Cancel'));
      expect(dialog, findsNothing);
      expect(sent(), isEmpty);

      // A question just answered ignores presses for the double-click
      // interval.
      await tester.pump(const Duration(milliseconds: 600));
      await click(tester, setButton('i-1'));
      await tester.pump(const Duration(milliseconds: 600));
      await click(tester, confirm);
      expect(dialog, findsNothing);
      expect(sent(), ['OIL:1']);
    });

    testWidgets('a dangerous entry names its warning in the question', (
      tester,
    ) async {
      await pumpBar(
        tester,
        panel: _panel([_entry('i-1', 'projection-method')]),
      );
      await click(tester, setButton('i-1'));
      expect(
        find.text('Flips the picture for the way the unit is installed.'),
        findsOneWidget,
      );
    });

    testWidgets('an entry that is not dangerous sends at once with the '
        'policy Never', (tester) async {
      await pumpBar(
        tester,
        count: 2,
        panel: _panel([_entry('i-1', 'picture-mode', pick: 'cinema')]),
      );
      await click(tester, setButton('i-1'));
      expect(dialog, findsNothing);
      expect(sent(), ['VPM:CIN', 'VPM:CIN']);
    });

    testWidgets('the Panel commands choice asks for an entry that is not '
        'dangerous', (tester) async {
      await pumpBar(
        tester,
        count: 2,
        policy: const ConfirmationPolicy().withDesktop(
          ConfirmGroup.customCommands,
          ConfirmWhen.twoOrMore,
        ),
        panel: _panel([_entry('i-1', 'picture-mode', pick: 'cinema')]),
      );
      await click(tester, setButton('i-1'));
      expect(dialog, findsOneWidget);
      expect(
        find.text('Picture mode: Cinema on 2 projectors?'),
        findsOneWidget,
      );
      expect(tester.widget<ConfirmDialog<bool>>(dialog).destructive, isFalse);
      expect(sent(), isEmpty);
    });

    testWidgets('a raw command asks by the Panel commands choice with Run', (
      tester,
    ) async {
      await pumpBar(
        tester,
        policy: const ConfirmationPolicy().withDesktop(
          ConfirmGroup.customCommands,
          ConfirmWhen.always,
        ),
        panel: _panel([
          PanelItem(id: 'i-1', raw: _raw('r-1', 'Freeze', 'OFZ:1')),
        ]),
      );
      await click(tester, find.byKey(const ValueKey('run-r-1')));
      expect(dialog, findsOneWidget);
      expect(find.text('Run "Freeze"?'), findsOneWidget);
      expect(sent(), isEmpty);
    });

    testWidgets('lens memory load skips a locked lens and sends to the '
        'others', (tester) async {
      await pumpBar(
        tester,
        count: 2,
        lensLocked: {'1'},
        panel: _panel([
          _entry('i-1', 'lens-memory-load', show: PanelShow.buttons),
        ]),
      );
      await click(
        tester,
        find.byKey(const ValueKey('panel-option-i-1-memory-3')),
      );
      expect(dialog, findsNothing);
      expect(fake.sentCommands, [('10.0.0.2', 'VXX:LNMI1=+00002')]);
      expect(
        container
            .read(eventLogProvider)
            .where((e) => e.outcome == CommandOutcome.skipped)
            .map((e) => e.projectorIp),
        ['10.0.0.1'],
      );
    });

    testWidgets('lens memory load on locked lenses only does not ask and '
        'logs the skips', (tester) async {
      await pumpBar(
        tester,
        count: 2,
        lensLocked: {'1', '2'},
        policy: const ConfirmationPolicy().withDesktop(
          ConfirmGroup.lensHome,
          ConfirmWhen.always,
        ),
        panel: _panel([
          _entry('i-1', 'lens-memory-load', show: PanelShow.buttons),
        ]),
      );
      await click(
        tester,
        find.byKey(const ValueKey('panel-option-i-1-memory-3')),
      );
      expect(dialog, findsNothing);
      expect(sent(), isEmpty);
      expect(
        container
            .read(eventLogProvider)
            .where((e) => e.outcome == CommandOutcome.skipped),
        hasLength(2),
      );
    });

    testWidgets('a lens memory load asks by the lens group and warns that '
        'the lens moves', (tester) async {
      await pumpBar(
        tester,
        count: 2,
        policy: const ConfirmationPolicy().withDesktop(
          ConfirmGroup.lensHome,
          ConfirmWhen.always,
        ),
        panel: _panel([
          _entry('i-1', 'lens-memory-load', show: PanelShow.buttons),
        ]),
      );
      await click(
        tester,
        find.byKey(const ValueKey('panel-option-i-1-memory-3')),
      );
      expect(dialog, findsOneWidget);
      expect(find.text('The lens will move.'), findsOneWidget);
      expect(
        find.descendant(
          of: dialog,
          matching: find.widgetWithText(FilledButton, 'Load'),
        ),
        findsOneWidget,
      );
    });
  });

  group('the empty panel', () {
    testWidgets('says so and keeps both buttons off', (tester) async {
      await pumpBar(
        tester,
        panel: const CommandPanel(
          page: 'p-1',
          pages: [PanelPage(id: 'p-1', name: 'Panel')],
        ),
      );
      expect(find.byKey(const ValueKey('panel-empty')), findsOneWidget);
      expect(find.text('Your panel is empty'), findsOneWidget);
      for (final key in ['panel-open-library', 'panel-new-card']) {
        final button = find.byKey(ValueKey(key));
        expect(button, findsOneWidget, reason: key);
        expect(tester.widget<CommandButton>(button).onPressed, isNull);
        expect(tester.getSize(button), const Size(236, 40), reason: key);
      }
    });

    testWidgets('an empty page of a panel that has cards says the page is '
        'empty', (tester) async {
      await pumpBar(tester);
      container
          .read(commandPanelProvider.notifier)
          .edit((p) => addPage(p, 'Stage'));
      await tester.pumpAndSettle();
      expect(find.text('This page is empty'), findsOneWidget);
      expect(find.text('Your panel is empty'), findsNothing);
    });
  });

  group('the event log', () {
    testWidgets('names a panel pick by its entry and option', (tester) async {
      await pumpBar(
        tester,
        panel: _panel([_entry('i-1', 'picture-mode', pick: 'standard')]),
      );
      await pick(tester, 'i-1', 'Cinema');
      await click(tester, setButton('i-1'));
      expect(sent(), ['VPM:CIN']);
      final messages = [
        for (final e in container.read(eventLogProvider)) e.message,
      ];
      expect(messages, contains(contains('Picture mode: Cinema')));
      expect(messages, isNot(contains(contains('VPM:CIN'))));
    });

    testWidgets('names a toggle and a lens memory the same way', (
      tester,
    ) async {
      await pumpBar(
        tester,
        panel: _panel([
          _entry('i-1', 'quad-pixel-drive'),
          _entry('i-2', 'lens-memory-load', show: PanelShow.buttons),
        ]),
      );
      await click(
        tester,
        find.byKey(const ValueKey('panel-option-i-2-memory-2')),
      );
      final messages = [
        for (final e in container.read(eventLogProvider)) e.message,
      ];
      expect(messages, contains(contains('Lens memory load: Memory 2')));
    });
  });
}

/// A raw command the way the custom command store makes one.
CustomCommand _raw(String id, String name, String command) =>
    CustomCommand(id: id, name: name, command: command);
