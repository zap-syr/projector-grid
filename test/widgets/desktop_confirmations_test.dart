import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:osc/osc.dart';
import 'package:projector_grid/core/services/panasonic_protocol_service.dart';
import 'package:projector_grid/core/services/web_auth.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/command_panel.dart';
import 'package:projector_grid/features/workspace/domain/confirmation_policy.dart';
import 'package:projector_grid/features/workspace/domain/lens_commands.dart';
import 'package:projector_grid/features/workspace/domain/log_event.dart';
import 'package:projector_grid/features/workspace/domain/osc_status.dart';
import 'package:projector_grid/features/workspace/domain/scheduled_task.dart';
import 'package:projector_grid/features/workspace/presentation/providers/alignment_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/app_settings_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/command_panel_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/event_log_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/osc_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/scheduled_tasks_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/selection_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/web_server_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/custom_commands_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/app_scrollbar.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/confirm_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/scroll_fade.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/control_bar.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/control_bar/control_bar_parts.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/control_bar/lens_card.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/custom_tooltip.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/dialog_title_bar.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/event_log/event_log_batch_row.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/event_log_panel.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/projector_card.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/projector_workspace.dart';

import '../helpers/app_fonts.dart';
import '../helpers/app_harness.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/poll.dart';
import '../helpers/provider_harness.dart';
import '../helpers/test_config_dir.dart';

/// Every desktop group asks, whatever the count.
final _allAlways = ConfirmationPolicy(
  desktop: {for (final g in ConfirmGroup.values) g: ConfirmWhen.always},
);

ConfirmationPolicy _only(ConfirmGroup group, ConfirmWhen when) =>
    const ConfirmationPolicy().withDesktop(group, when);

/// The double-click interval a fresh question ignores presses for.
const _afterOpenLock = Duration(milliseconds: 600);

/// A panel of one item: the lens type, its first option stored.
const _lensTypePanel = CommandPanel(
  page: 'p-1',
  pages: [
    PanelPage(
      id: 'p-1',
      name: 'Panel',
      cards: [
        PanelCard(
          id: 'c-1',
          title: 'Lens',
          items: [PanelItem(id: 'i-1', entry: 'lens-type', pick: 'et-d75le6')],
        ),
      ],
    ),
  ],
);

void main() {
  useTempConfigDir();
  setUpAll(loadAppFonts);

  late FakeProtocolService fake;
  late ProviderContainer container;

  setUp(() => fake = FakeProtocolService());

  /// The canvas and the control bar side by side, [count] projectors in a
  /// row, the first [select] of them (all by default) selected.
  Future<void> pumpUi(
    WidgetTester tester, {
    int count = 1,
    Set<String>? select,
    ConfirmationPolicy policy = const ConfirmationPolicy(),
    ThemeData? theme,
    Size size = const Size(1700, 1000),
    bool withLog = false,
    List<(String, String)> commands = const [],
    Set<String> lensLocked = const {},
    List<String>? names,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    for (var i = 1; i <= count; i++) {
      fake.pollResults['10.0.0.$i'] = (ProbeResult.online, telemetry());
    }
    await tester.pumpWidget(
      ProviderScope(
        overrides: [protocolServiceProvider.overrideWithValue(fake)],
        child: MaterialApp(
          theme: theme ?? AppTheme.darkTheme,
          home: Scaffold(
            body: Column(
              children: [
                const Expanded(
                  child: Row(
                    children: [
                      Expanded(child: ProjectorWorkspace()),
                      ControlBar(),
                    ],
                  ),
                ),
                if (withLog) const EventLogPanel(maxHeight: 220),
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
    container.read(appSettingsProvider.notifier).setConfirmations(policy);
    for (final (name, command) in commands) {
      container.read(customCommandsProvider.notifier).add(name, command);
    }
    final ws = container.read(workspaceProvider.notifier);
    ws.setNodes([
      for (var i = 1; i <= count; i++)
        node(
          '$i',
          x: 40.0 + (i - 1) * 8,
          y: 40.0 + (i - 1) * 8,
        ).copyWith(name: names == null ? 'Proj $i' : names[i - 1]),
    ]);
    if (lensLocked.isNotEmpty) {
      ws.setLensLocked(lensLocked, true, source: CommandSource.controlBar);
    }
    container
        .read(selectionProvider.notifier)
        .set(select ?? {for (var i = 1; i <= count; i++) '$i'});
    await tester.pumpAndSettle();
  }

  List<String> sent() => [for (final (_, cmd) in fake.sentCommands) cmd];
  Set<String> sentIps(String cmd) => {
    for (final (ip, c) in fake.sentCommands)
      if (c == cmd) ip,
  };

  Finder button(String label) =>
      find.byWidgetPredicate((w) => w is CommandButton && w.label == label);
  final dialog = find.byType(ConfirmDialog<bool>);
  Finder primary(String label) => find.descendant(
    of: dialog,
    matching: find.widgetWithText(FilledButton, label),
  );

  /// The "Locked" tags shown in the question. A one-projector lens question
  /// keeps the place of its tag while it is hidden, so a hidden one is in the
  /// tree without being seen.
  Finder lockedTag() => find.descendant(
    of: dialog,
    matching: find.byElementPredicate((e) {
      final w = e.widget;
      if (w is! Text || w.data != 'Locked') return false;
      var shown = true;
      e.visitAncestorElements((a) {
        final aw = a.widget;
        if (aw is Visibility && !aw.visible) {
          shown = false;
          return false;
        }
        return true;
      });
      return shown;
    }),
  );

  /// A row of the target list is two texts: the model, which gives way when
  /// the row is narrow, and the address, which never does.
  Finder modelOf(String name) =>
      find.descendant(of: dialog, matching: find.text(name));
  Finder addressOf(String ip) =>
      find.descendant(of: dialog, matching: find.text(' ($ip)'));

  /// A click as a mouse makes it, after the double-click interval of the
  /// previous answer: a question absorbs clicks for that long once answered.
  Future<void> click(WidgetTester tester, Finder finder) async {
    await tester.pump(_afterOpenLock);
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
  }

  Future<void> openTab(WidgetTester tester, String label) async {
    await tester.tap(find.text(label), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
  }

  Future<void> openLensSetup(WidgetTester tester) =>
      click(tester, find.byKey(const ValueKey('lens-setup-toggle')));

  Finder lensStep() =>
      find.byKey(lensButtonKey('lens', LensDirection.up, LensSpeed.slow));
  const lensStepCmd = 'VXX:LNSI3=+00000';

  /// Waits out the double-click interval a fresh question ignores.
  Future<void> waitOutOpenLock(WidgetTester tester) async {
    await tester.pump(_afterOpenLock);
    await tester.pumpAndSettle();
  }

  group('what asks', () {
    // One control per group: how to press it, what it sends and the primary
    // button of its question.
    final cases =
        <
          ({
            ConfirmGroup group,
            String cmd,
            String primary,
            Future<void> Function(WidgetTester) act,
          })
        >[
          (
            group: ConfirmGroup.power,
            cmd: 'PON',
            primary: 'Power on',
            act: (tester) => click(tester, button('On').first),
          ),
          (
            group: ConfirmGroup.shutter,
            cmd: 'OSH:1',
            primary: 'Close shutter',
            act: (tester) => click(tester, button('Close')),
          ),
          (
            group: ConfirmGroup.lensHome,
            cmd: kLensHomeCommand,
            primary: 'Move to home',
            act: (tester) =>
                click(tester, find.byKey(const ValueKey('lens-home'))),
          ),
          (
            group: ConfirmGroup.lensSteps,
            cmd: lensStepCmd,
            primary: 'Move lens',
            act: (tester) => click(tester, lensStep()),
          ),
          (
            group: ConfirmGroup.testPattern,
            cmd: 'OTS:00',
            primary: 'Turn off',
            act: (tester) =>
                click(tester, find.byKey(const ValueKey('test-pattern-off'))),
          ),
          (
            group: ConfirmGroup.input,
            cmd: 'IIS:HD1',
            primary: 'Switch',
            // Input's Set comes first.
            act: (tester) => click(tester, button('Set').first),
          ),
          (
            group: ConfirmGroup.customCommands,
            cmd: 'OFZ:1',
            primary: 'Run',
            act: (tester) async {
              await openTab(tester, 'Panel');
              final id = container.read(customCommandsProvider).single.id;
              await click(tester, find.byKey(ValueKey('run-$id')));
            },
          ),
        ];

    for (final c in cases) {
      for (final when in ConfirmWhen.values) {
        for (final count in [1, 2]) {
          final asks =
              when == ConfirmWhen.always ||
              (when == ConfirmWhen.twoOrMore && count == 2);
          testWidgets(
            '${c.group.name}, ${when.label}, $count projector${count == 1 ? '' : 's'}: '
            '${asks ? 'asks' : 'sends at once'}',
            (tester) async {
              await pumpUi(
                tester,
                count: count,
                policy: _only(c.group, when),
                commands: [('Freeze', 'OFZ:1')],
              );
              await c.act(tester);
              if (!asks) {
                expect(dialog, findsNothing);
                expect(sentIps(c.cmd), hasLength(count));
                return;
              }
              expect(dialog, findsOneWidget);
              expect(sent(), isEmpty);

              // Cancel, then Esc: nothing goes out and the question closes.
              await waitOutOpenLock(tester);
              await click(tester, find.text('Cancel'));
              expect(dialog, findsNothing);
              expect(sent(), isEmpty);
              await c.act(tester);
              expect(dialog, findsOneWidget);
              await tester.sendKeyEvent(LogicalKeyboardKey.escape);
              await tester.pumpAndSettle();
              expect(dialog, findsNothing);
              expect(sent(), isEmpty);

              // The primary button goes ahead, to every target.
              await c.act(tester);
              await waitOutOpenLock(tester);
              await click(tester, primary(c.primary));
              expect(dialog, findsNothing);
              expect(sentIps(c.cmd), hasLength(count));
              expect(sent(), everyElement(c.cmd));
            },
          );
        }
      }
    }
  });

  testWidgets('the defaults send at once, lens home and calibration '
      'included', (tester) async {
    await pumpUi(tester, count: 2);
    final home = find.byKey(const ValueKey('lens-home'));
    await click(tester, home);
    await click(tester, find.byKey(const ValueKey('lens-setup-toggle')));
    // Input's Set comes first, then Calibration's.
    await click(tester, button('Set').at(1));
    await click(tester, button('On').first);
    await click(tester, button('Close'));
    await click(tester, lensStep());
    expect(dialog, findsNothing);
    expect(sent(), [
      kLensHomeCommand,
      kLensHomeCommand,
      'VXX:LNSI0=+00001',
      'VXX:LNSI0=+00001',
      'PON',
      'PON',
      'OSH:1',
      'OSH:1',
      lensStepCmd,
      lensStepCmd,
    ]);
  });

  group('the question', () {
    testWidgets('standby and close shutter are red; the others are primary', (
      tester,
    ) async {
      await pumpUi(tester, policy: _allAlways);
      final cs = Theme.of(tester.element(find.byType(ControlBar))).colorScheme;

      Future<void> check(
        Future<void> Function() act,
        String label, {
        required bool red,
      }) async {
        await act();
        expect(dialog, findsOneWidget, reason: label);
        expect(tester.widget<ConfirmDialog<bool>>(dialog).destructive, red);
        final fill = tester.widget<FilledButton>(primary(label));
        final bg = fill.style?.backgroundColor?.resolve({});
        expect(bg, red ? cs.error : isNull, reason: label);
        final icon = tester.widget<Container>(
          find.descendant(
            of: dialog,
            matching: find.byWidgetPredicate(
              (w) =>
                  w is Container &&
                  w.decoration is BoxDecoration &&
                  (w.decoration! as BoxDecoration).shape == BoxShape.circle,
            ),
          ),
        );
        expect(
          (icon.decoration! as BoxDecoration).color,
          red ? cs.errorContainer : cs.primaryContainer,
          reason: label,
        );
        await waitOutOpenLock(tester);
        await tester.tap(find.text('Cancel'), kind: PointerDeviceKind.mouse);
        await tester.pumpAndSettle();
      }

      await check(() => click(tester, button('Standby')), 'Standby', red: true);
      await check(
        () => click(tester, button('Close')),
        'Close shutter',
        red: true,
      );
      await check(
        () => click(tester, button('On').first),
        'Power on',
        red: false,
      );
      await check(
        () => click(tester, button('Open')),
        'Open shutter',
        red: false,
      );
      await check(
        () => click(tester, find.byKey(const ValueKey('lens-home'))),
        'Move to home',
        red: false,
      );
      await check(() => click(tester, lensStep()), 'Move lens', red: false);
      await check(() => click(tester, button('Show')), 'Show', red: false);
      await check(
        () => click(tester, button('Set').first),
        'Switch',
        red: false,
      );
    });

    testWidgets('one projector shows model and address under the title', (
      tester,
    ) async {
      await pumpUi(tester, policy: _allAlways, names: ['RZ34K']);
      await click(tester, button('Standby'));
      final title = find.descendant(
        of: dialog,
        matching: find.text('Put the projector in standby?'),
      );
      final label = find.descendant(
        of: dialog,
        matching: find.text(projectorLabel('RZ34K', '10.0.0.1')),
      );
      expect(title, findsOneWidget);
      expect(label, findsOneWidget);
      expect(
        tester.getTopLeft(label).dy,
        greaterThan(tester.getBottomLeft(title).dy),
      );
      expect(tester.getTopLeft(label).dx, tester.getTopLeft(title).dx);
      expect(
        tester.widget<Text>(label).style,
        AppText.of(tester.element(label)).monoSmall,
      );
      // A single projector has no list box.
      expect(find.text('1 projectors'), findsNothing);
      expect(
        find.descendant(of: dialog, matching: find.byType(ScrollFade)),
        findsNothing,
      );
    });

    testWidgets('titles, buttons and the target of every command', (
      tester,
    ) async {
      await pumpUi(tester, count: 2, policy: _allAlways);
      Future<void> check(
        Future<void> Function() act,
        String title,
        String primaryLabel,
      ) async {
        await act();
        expect(
          find.descendant(of: dialog, matching: find.text(title)),
          findsOneWidget,
          reason: title,
        );
        expect(primary(primaryLabel), findsOneWidget, reason: title);
        expect(
          find.descendant(of: dialog, matching: find.text('2 projectors')),
          findsOneWidget,
        );
        await waitOutOpenLock(tester);
        await tester.tap(find.text('Cancel'), kind: PointerDeviceKind.mouse);
        await tester.pumpAndSettle();
      }

      await check(
        () => click(tester, button('On').first),
        'Power on 2 projectors?',
        'Power on',
      );
      await check(
        () => click(tester, button('Standby')),
        'Put 2 projectors in standby?',
        'Standby',
      );
      await check(
        () => click(tester, button('Open')),
        'Open the shutter on 2 projectors?',
        'Open shutter',
      );
      await check(
        () => click(tester, button('Close')),
        'Close the shutter on 2 projectors?',
        'Close shutter',
      );
      await check(
        () => click(tester, find.byKey(const ValueKey('lens-home'))),
        'Move the lens to home on 2 projectors?',
        'Move to home',
      );
      await check(
        () => click(tester, lensStep()),
        'Move the lens on 2 projectors?',
        'Move lens',
      );
      await check(
        () => click(tester, find.byKey(const ValueKey('test-pattern-off'))),
        'Turn the test pattern off on 2 projectors?',
        'Turn off',
      );
      await check(
        () => click(tester, button('Show')),
        'Show White on 2 projectors?',
        'Show',
      );
      await check(
        () => click(tester, button('Set').first),
        'Switch 2 projectors to HDMI 1?',
        'Switch',
      );
      await openLensSetup(tester);
      await check(
        () => click(tester, button('Set').at(1)),
        'Run lens calibration (All) on 2 projectors?',
        'Calibrate',
      );
    });

    testWidgets('home and calibration warn that the lens moves, and the list '
        'names the locked lenses that are skipped', (tester) async {
      await pumpUi(tester, count: 3, policy: _allAlways, lensLocked: {'2'});
      await click(tester, find.byKey(const ValueKey('lens-home')));
      expect(find.text('The lens will move.'), findsOneWidget);
      expect(find.text('3 projectors, 1 locked'), findsOneWidget);
      await waitOutOpenLock(tester);
      await click(tester, find.text('Cancel'));

      await openLensSetup(tester);
      await click(tester, button('Set').at(1));
      expect(
        find.text('The lens runs through its whole range.'),
        findsOneWidget,
      );
      expect(find.text('3 projectors, 1 locked'), findsOneWidget);
      // The description holds the command's warning and nothing about locks.
      expect(find.textContaining('lens locked'), findsNothing);
      await waitOutOpenLock(tester);
      await click(tester, find.text('Cancel'));

      // A step has no warning of its own, but the heading still counts.
      container
          .read(workspaceProvider.notifier)
          .setLensLocked(['3'], true, source: CommandSource.controlBar);
      await tester.pumpAndSettle();
      await click(tester, lensStep());
      expect(find.text('3 projectors, 2 locked'), findsOneWidget);
      expect(find.text('The lens will move.'), findsNothing);
    });

    testWidgets('one projector with a warning keeps the title at the top', (
      tester,
    ) async {
      await pumpUi(tester, policy: _allAlways);
      await click(tester, find.byKey(const ValueKey('lens-home')));
      expect(find.text('The lens will move.'), findsOneWidget);
      final title = tester.getTopLeft(find.text('Move the lens to home?'));
      final icon = tester.getTopLeft(
        find.descendant(of: dialog, matching: find.byIcon(Icons.adjust)),
      );
      // Top aligned: the title starts at the icon tile's top edge, not half
      // a line lower where a centred title would start.
      expect(title.dy, closeTo(icon.dy, 0.5));
    });

    testWidgets('a title with nothing under it is centred on the icon', (
      tester,
    ) async {
      await pumpUi(tester, count: 3, policy: _allAlways);
      await click(tester, button('Standby'));
      final icon = tester.getCenter(
        find.descendant(
          of: dialog,
          matching: find.byIcon(Icons.power_settings_new),
        ),
      );
      final title = tester.getCenter(find.text('Put 3 projectors in standby?'));
      expect(title.dy, closeTo(icon.dy, 0.5));
    });

    testWidgets('a long title wraps instead of being cut', (tester) async {
      await pumpUi(
        tester,
        count: 2,
        policy: _allAlways,
        commands: [
          ('A custom command with a very long name for a title', 'OFZ:1'),
        ],
      );
      await openTab(tester, 'Panel');
      final id = container.read(customCommandsProvider).single.id;
      await click(tester, find.byKey(ValueKey('run-$id')));
      expect(tester.takeException(), isNull);
      final title = find.text(
        'Run "A custom command with a very long name for a title" on 2 '
        'projectors?',
      );
      expect(title, findsOneWidget);
      expect(
        tester.getSize(title).height,
        greaterThan(
          AppText.of(tester.element(title)).dialogTitle.fontSize! * 1.5,
        ),
      );
    });

    testWidgets('three targets fit without a scrollbar', (tester) async {
      await pumpUi(tester, count: 3, policy: _allAlways);
      await click(tester, button('Standby'));
      expect(find.text('3 projectors'), findsOneWidget);
      final inDialog = find.descendant(
        of: dialog,
        matching: find.byWidgetPredicate(
          (w) =>
              w is RawScrollbar ||
              w is Scrollbar ||
              w is ScrollFade ||
              w is ListView,
        ),
      );
      expect(inDialog, findsNothing);
      for (final n in container.read(workspaceProvider)) {
        expect(modelOf(n.name), findsOneWidget);
        expect(addressOf(n.ipAddress), findsOneWidget);
      }
      // Three rows of 28 px.
      expect(tester.getSize(modelOf('Proj 1')).height, lessThan(28));
    });

    testWidgets('twelve targets scroll in a list of five rows and a peek', (
      tester,
    ) async {
      await pumpUi(tester, count: 12, policy: _allAlways);
      await click(tester, button('Standby'));
      expect(find.text('12 projectors'), findsOneWidget);
      final list = find.descendant(of: dialog, matching: find.byType(ListView));
      expect(list, findsOneWidget);
      expect(tester.getSize(list).height, 28 * 5.5);
      final scrollbar = tester.widget<AppScrollbar>(
        find.descendant(of: dialog, matching: find.byType(AppScrollbar)),
      );
      expect(scrollbar.thumbVisibility, isTrue);

      // The first rows are in selection order and the sixth peeks.
      expect(modelOf('Proj 1'), findsOneWidget);
      expect(addressOf('10.0.0.1'), findsOneWidget);
      expect(addressOf('10.0.0.5'), findsOneWidget);
      final fade = tester.state<ScrollFadeState>(
        find.descendant(of: dialog, matching: find.byType(ScrollFade)),
      );
      expect(fade.faded, (top: false, bottom: true));

      await tester.drag(list, const Offset(0, -2000));
      await tester.pumpAndSettle();
      expect(addressOf('10.0.0.12'), findsOneWidget);
      expect(fade.faded, (top: true, bottom: false));
    });

    testWidgets('the dialog is as tall for 6 targets as for 48', (
      tester,
    ) async {
      await pumpUi(tester, count: 48, policy: _allAlways);
      // The dialog's own box: the Dialog widget fills the window.
      Future<Size> heightFor(int n) async {
        container.read(selectionProvider.notifier).set({
          for (var i = 1; i <= n; i++) '$i',
        });
        await tester.pumpAndSettle();
        await click(tester, button('Standby'));
        final size = tester.getSize(
          find.descendant(of: dialog, matching: find.byType(Column)).first,
        );
        await waitOutOpenLock(tester);
        await click(tester, find.text('Cancel'));
        return size;
      }

      final six = await heightFor(6);
      final many = await heightFor(48);
      expect(many, six);
      // Fewer rows are shorter: nothing is reserved for rows that are not
      // there.
      final three = await heightFor(3);
      expect(three.height, lessThan(six.height));
      final five = await heightFor(5);
      expect(five.height, lessThan(six.height));
    });

    testWidgets('a row that does not fit is cut, not overflowed', (
      tester,
    ) async {
      await pumpUi(
        tester,
        count: 7,
        policy: _allAlways,
        names: [
          for (var i = 0; i < 7; i++)
            'PT-RZ34K-WITH-A-VERY-LONG-NAME-THAT-OVERFLOWS-THE-ROW',
        ],
      );
      await click(tester, button('Standby'));
      expect(tester.takeException(), isNull);
      final row = find.descendant(
        of: dialog,
        matching: find.textContaining('PT-RZ34K-WITH'),
      );
      expect(row, findsWidgets);
      final text = tester.widget<Text>(row.first);
      expect(text.overflow, TextOverflow.ellipsis);
      expect(text.maxLines, 1);
    });

    testWidgets('the light theme builds the dialogs', (tester) async {
      await pumpUi(
        tester,
        count: 12,
        policy: _allAlways,
        theme: AppTheme.lightTheme,
      );
      await click(tester, button('Standby'));
      expect(dialog, findsOneWidget);
      await waitOutOpenLock(tester);
      await click(tester, find.text('Cancel'));
      container.read(selectionProvider.notifier).set({'1'});
      await tester.pumpAndSettle();
      await click(tester, find.byKey(const ValueKey('lens-home')));
      expect(dialog, findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the command goes to the projectors the dialog named', (
      tester,
    ) async {
      await pumpUi(tester, count: 3, select: {'1', '2'}, policy: _allAlways);
      await click(tester, button('Standby'));
      expect(find.text('Put 2 projectors in standby?'), findsOneWidget);
      // The selection changes while the question is open.
      container.read(selectionProvider.notifier).set({'3'});
      await waitOutOpenLock(tester);
      await click(tester, primary('Standby'));
      expect(fake.sentCommands, [('10.0.0.1', 'POF'), ('10.0.0.2', 'POF')]);
    });

    testWidgets('the event log names the projectors the dialog listed', (
      tester,
    ) async {
      await pumpUi(tester, count: 3, policy: _allAlways, withLog: true);
      await click(tester, button('Standby'));
      final listed = {
        for (final n in container.read(workspaceProvider))
          if (addressOf(n.ipAddress).evaluate().isNotEmpty) n.ipAddress,
      };
      expect(listed, {'10.0.0.1', '10.0.0.2', '10.0.0.3'});
      await waitOutOpenLock(tester);
      await click(tester, primary('Standby'));
      final logged = {
        for (final e in container.read(eventLogProvider))
          if (e.projectorIp != null) e.projectorIp!,
      };
      expect(logged, listed);
      expect(
        container
            .read(eventLogProvider)
            .map((e) => e.source)
            .whereType<CommandSource>(),
        everyElement(CommandSource.controlBar),
      );
      // A cancelled question logs nothing.
      container.read(eventLogProvider.notifier).clear();
      await click(tester, button('Close'));
      await waitOutOpenLock(tester);
      await click(tester, find.text('Cancel'));
      expect(container.read(eventLogProvider), isEmpty);
    });
  });

  group('a double click', () {
    testWidgets('does not press the button of the question it opened', (
      tester,
    ) async {
      await pumpUi(tester, policy: _allAlways);
      await tester.ensureVisible(button('Standby'));
      await tester.pumpAndSettle();
      await tester.tap(button('Standby'), kind: PointerDeviceKind.mouse);
      await tester.pump();
      // The second click of a double click, 400 ms after the first, lands
      // on the new dialog. No settling: it would run the clock past the
      // interval.
      await tester.pump(const Duration(milliseconds: 400));
      expect(dialog, findsOneWidget);
      await tester.tap(primary('Standby'), kind: PointerDeviceKind.mouse);
      await tester.pump();
      expect(dialog, findsOneWidget);
      expect(sent(), isEmpty);
      // Nor its barrier.
      await tester.tapAt(const Offset(5, 5), kind: PointerDeviceKind.mouse);
      await tester.pump();
      expect(dialog, findsOneWidget);

      await waitOutOpenLock(tester);
      await tester.tap(primary('Standby'), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(dialog, findsNothing);
      expect(sent(), ['POF']);
    });

    testWidgets('Esc and the barrier close it once the interval is over', (
      tester,
    ) async {
      await pumpUi(tester, policy: _allAlways);
      await click(tester, button('Standby'));
      await waitOutOpenLock(tester);
      await tester.tapAt(const Offset(5, 5), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(dialog, findsNothing);
      expect(sent(), isEmpty);
    });
  });

  group('lens steps ask once per selection', () {
    final policy = _only(ConfirmGroup.lensSteps, ConfirmWhen.always);

    testWidgets('the lens step that opens the dialog sends nothing; Move '
        'lens sends it once', (tester) async {
      await pumpUi(tester, count: 2, policy: policy);
      await click(tester, lensStep());
      expect(dialog, findsOneWidget);
      expect(sent(), isEmpty);
      await waitOutOpenLock(tester);
      await click(tester, primary('Move lens'));
      expect(sent(), [lensStepCmd, lensStepCmd]);
    });

    testWidgets('later steps on the same set send without asking', (
      tester,
    ) async {
      await pumpUi(tester, count: 2, policy: policy);
      await click(tester, lensStep());
      await waitOutOpenLock(tester);
      await click(tester, primary('Move lens'));
      fake.sentCommands.clear();

      await click(tester, lensStep());
      await click(
        tester,
        find.byKey(lensButtonKey('focus', LensDirection.right, LensSpeed.fast)),
      );
      expect(dialog, findsNothing);
      expect(sent(), [
        lensStepCmd,
        lensStepCmd,
        'VXX:LNSI4=+00200',
        'VXX:LNSI4=+00200',
      ]);

      // Deselecting and selecting the same projectors again is the same
      // set.
      container.read(selectionProvider.notifier).clear();
      await tester.pumpAndSettle();
      container.read(selectionProvider.notifier).set({'2', '1'});
      await tester.pumpAndSettle();
      fake.sentCommands.clear();
      await click(tester, lensStep());
      expect(dialog, findsNothing);
      expect(sent(), hasLength(2));
    });

    testWidgets('a new selection asks again', (tester) async {
      await pumpUi(tester, count: 3, select: {'1', '2'}, policy: policy);
      await click(tester, lensStep());
      await waitOutOpenLock(tester);
      await click(tester, primary('Move lens'));
      fake.sentCommands.clear();

      container.read(selectionProvider.notifier).set({'1', '2', '3'});
      await tester.pumpAndSettle();
      await click(tester, lensStep());
      expect(dialog, findsOneWidget);
      expect(find.text('Move the lens on 3 projectors?'), findsOneWidget);
      expect(sent(), isEmpty);
    });

    testWidgets('cancel arms nothing: the next press asks again', (
      tester,
    ) async {
      await pumpUi(tester, policy: policy);
      await click(tester, lensStep());
      await waitOutOpenLock(tester);
      await click(tester, find.text('Cancel'));
      await click(tester, lensStep());
      expect(dialog, findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      await click(tester, lensStep());
      expect(dialog, findsOneWidget);
      expect(sent(), isEmpty);
    });

    testWidgets('a new choice for lens steps clears what was armed', (
      tester,
    ) async {
      await pumpUi(tester, policy: policy);
      await click(tester, lensStep());
      await waitOutOpenLock(tester);
      await click(tester, primary('Move lens'));
      await click(tester, lensStep());
      expect(dialog, findsNothing);

      container
          .read(appSettingsProvider.notifier)
          .setConfirmations(
            policy.withDesktop(ConfirmGroup.lensSteps, ConfirmWhen.twoOrMore),
          );
      container.read(appSettingsProvider.notifier).setConfirmations(policy);
      await click(tester, lensStep());
      expect(dialog, findsOneWidget);
    });

    testWidgets('2 or more asks only for a set of two', (tester) async {
      await pumpUi(
        tester,
        count: 2,
        select: {'1'},
        policy: _only(ConfirmGroup.lensSteps, ConfirmWhen.twoOrMore),
      );
      await click(tester, lensStep());
      expect(dialog, findsNothing);
      container.read(selectionProvider.notifier).set({'1', '2'});
      await tester.pumpAndSettle();
      await click(tester, lensStep());
      expect(dialog, findsOneWidget);
    });

    testWidgets('the arrow keys ask once and share the arming with the '
        'buttons', (tester) async {
      await pumpUi(tester, count: 2, policy: policy);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();
      expect(dialog, findsOneWidget);
      expect(sent(), isEmpty);
      await waitOutOpenLock(tester);
      await click(tester, primary('Move lens'));
      // Normal speed up, once, to both.
      expect(sent(), ['VXX:LNSI3=+00100', 'VXX:LNSI3=+00100']);
      fake.sentCommands.clear();

      // The arming holds for the buttons too.
      await click(tester, lensStep());
      expect(dialog, findsNothing);
      expect(sent(), hasLength(2));
      fake.sentCommands.clear();

      // Every speed of every arrow is a lens step.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pumpAndSettle();
      expect(dialog, findsNothing);
      expect(sent(), ['VXX:LNSI2=+00101', 'VXX:LNSI2=+00101']);
    });

    testWidgets('arrow-key repeats while the dialog is open send nothing', (
      tester,
    ) async {
      await pumpUi(tester, policy: policy);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowUp);
      // Repeats that arrive before the dialog has taken the focus.
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      for (var i = 0; i < 5; i++) {
        await tester.sendKeyRepeatEvent(LogicalKeyboardKey.arrowUp);
        await tester.pump(const Duration(milliseconds: 40));
      }
      await tester.pumpAndSettle();
      expect(find.byType(ConfirmDialog<bool>), findsOneWidget);
      expect(sent(), isEmpty);

      // The focus stays on Move lens, which no repeat pressed.
      final focused = FocusManager.instance.primaryFocus!.context!;
      expect(
        find.ancestor(
          of: find.byElementPredicate((e) => identical(e, focused)),
          matching: primary('Move lens'),
        ),
        findsOneWidget,
      );
      for (final key in [
        LogicalKeyboardKey.arrowLeft,
        LogicalKeyboardKey.enter,
        LogicalKeyboardKey.space,
      ]) {
        await tester.sendKeyRepeatEvent(key);
        await tester.pump();
      }
      expect(sent(), isEmpty);
      expect(find.byType(ConfirmDialog<bool>), findsOneWidget);
      final stillFocused = FocusManager.instance.primaryFocus!.context!;
      expect(
        find.ancestor(
          of: find.byElementPredicate((e) => identical(e, stillFocused)),
          matching: primary('Move lens'),
        ),
        findsOneWidget,
      );

      // Move lens sends the step that opened the dialog, once. The key is
      // still held, and no repeat was stored while the dialog was open.
      await tester.pump(_afterOpenLock);
      await click(tester, primary('Move lens'));
      expect(sent(), ['VXX:LNSI3=+00100']);
      fake.sentCommands.clear();
      await tester.pump(const Duration(seconds: 1));
      expect(sent(), isEmpty);

      // A new repeat of the held key runs, without asking.
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();
      expect(dialog, findsNothing);
      expect(sent(), ['VXX:LNSI3=+00100']);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowUp);
    });

    testWidgets('every target lens locked does not ask', (tester) async {
      await pumpUi(
        tester,
        count: 2,
        policy: _allAlways,
        lensLocked: {'1', '2'},
        withLog: true,
      );
      // The buttons are disabled in place; the arrow keys behave the same
      // way: nothing would move, so there is nothing to ask about, and the
      // log says each projector was skipped.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();
      expect(dialog, findsNothing);
      expect(sent(), isEmpty);
      expect(
        tester
            .widget<OutlinedButton>(find.byKey(const ValueKey('lens-home')))
            .onPressed,
        isNull,
      );
      expect(tester.widget<LensStepButton>(lensStep()).onPressed, isNull);
      expect(
        container
            .read(eventLogProvider)
            .where((e) => e.outcome == CommandOutcome.skipped),
        hasLength(2),
      );
    });

    testWidgets('a set that is only partly locked asks', (tester) async {
      await pumpUi(tester, count: 2, policy: _allAlways, lensLocked: {'1'});
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();
      expect(find.text('Move the lens on 2 projectors?'), findsOneWidget);
      expect(find.text('2 projectors, 1 locked'), findsOneWidget);
    });
  });

  group('shutter keys', () {
    testWidgets('I and O ask by the shutter choice', (tester) async {
      await pumpUi(
        tester,
        count: 2,
        policy: _only(ConfirmGroup.shutter, ConfirmWhen.always),
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.keyI);
      await tester.pumpAndSettle();
      expect(find.text('Close the shutter on 2 projectors?'), findsOneWidget);
      expect(sent(), isEmpty);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(dialog, findsNothing);

      await tester.sendKeyEvent(LogicalKeyboardKey.keyO);
      await tester.pumpAndSettle();
      expect(find.text('Open the shutter on 2 projectors?'), findsOneWidget);
      await waitOutOpenLock(tester);
      await click(tester, primary('Open shutter'));
      expect(sent(), ['OSH:0', 'OSH:0']);
    });

    testWidgets('I and O send at once when the choice says so', (tester) async {
      await pumpUi(
        tester,
        count: 2,
        policy: _only(ConfirmGroup.shutter, ConfirmWhen.twoOrMore),
        select: {'1'},
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.keyI);
      await tester.pumpAndSettle();
      expect(dialog, findsNothing);
      expect(sent(), ['OSH:1']);
    });

    testWidgets('a held I asks once, not once per repeat', (tester) async {
      await pumpUi(
        tester,
        policy: _only(ConfirmGroup.shutter, ConfirmWhen.always),
      );
      await tester.sendKeyDownEvent(LogicalKeyboardKey.keyI);
      for (var i = 0; i < 4; i++) {
        await tester.sendKeyRepeatEvent(LogicalKeyboardKey.keyI);
        await tester.pump();
      }
      await tester.pumpAndSettle();
      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyI);
      expect(dialog, findsOneWidget);
      expect(sent(), isEmpty);
    });
  });

  group('outside the groups', () {
    testWidgets('a custom PON asks by the custom commands choice', (
      tester,
    ) async {
      await pumpUi(
        tester,
        commands: [('Wake', 'PON')],
        policy: _only(ConfirmGroup.customCommands, ConfirmWhen.always),
      );
      await openTab(tester, 'Panel');
      final id = container.read(customCommandsProvider).single.id;
      await click(tester, find.byKey(ValueKey('run-$id')));
      expect(find.text('Run "Wake"?'), findsOneWidget);
      expect(find.text('Power on the projector?'), findsNothing);
      await waitOutOpenLock(tester);
      await click(tester, primary('Run'));
      expect(sent(), ['PON']);

      // And a custom command is not asked about by Power.
      fake.sentCommands.clear();
      container
          .read(appSettingsProvider.notifier)
          .setConfirmations(_only(ConfirmGroup.power, ConfirmWhen.always));
      await click(tester, find.byKey(ValueKey('run-$id')));
      expect(dialog, findsNothing);
      expect(sent(), ['PON']);
    });

    testWidgets('OSD never asks, and lens type asks for no group but Panel '
        'commands', (tester) async {
      await pumpUi(
        tester,
        count: 2,
        policy: _allAlways.withDesktop(
          ConfirmGroup.customCommands,
          ConfirmWhen.never,
        ),
      );
      await click(tester, button('On').at(1)); // OSD on
      // OSD's Off comes before the test pattern's.
      await click(tester, button('Off').first);
      expect(sentIps('OOS:1'), hasLength(2));
      container.read(commandPanelProvider.notifier).edit((_) => _lensTypePanel);
      await openTab(tester, 'Panel');
      await click(tester, button('Set'));
      expect(dialog, findsNothing);
      expect(sentIps('VXX:LNEI1=+00001'), hasLength(2));
    });
  });

  group('never asks', () {
    // Every desktop group on Always: the control bar would ask for all of
    // these, so a dialog here is a leak of the control bar's rule.
    testWidgets('OSC', (tester) async {
      await pumpUi(tester, count: 2, policy: _allAlways);
      await tester.runAsync(() async {
        container.read(appSettingsProvider.notifier)
          ..setOscNetworkDevice('127.0.0.1')
          ..setOscReceivePort(0);
        await container.read(oscProvider.notifier).start();
        final listening = container.read(oscProvider) as OscListening;
        final socket = await RawDatagramSocket.bind(
          InternetAddress.loopbackIPv4,
          0,
        );
        socket.send(
          OSCMessage('/pgrid/all/shutter/close', arguments: const []).toBytes(),
          InternetAddress.loopbackIPv4,
          listening.port,
        );
        await pollUntil(
          () => sentIps('OSH:1').length >= 2,
          reason: 'the OSC command to reach both projectors',
        );
        socket.close();
        await container.read(oscProvider.notifier).stop();
      });
      await tester.pumpAndSettle();
      expect(dialog, findsNothing);
      expect(sentIps('OSH:1'), {'10.0.0.1', '10.0.0.2'});
    });

    testWidgets('a scheduled task', (tester) async {
      await pumpUi(tester, count: 2, policy: _allAlways);
      container
          .read(scheduledTasksProvider.notifier)
          .add(
            ScheduledTask(
              id: 't1',
              name: 'Standby all',
              command: 'POF',
              commandLabel: 'Standby',
              target: ScheduleTarget.all,
              scheduleType: ScheduleType.once,
              oneTimeAt: DateTime.now().subtract(const Duration(seconds: 1)),
            ),
          );
      // The scheduler ticks on the minute.
      await tester.pump(const Duration(seconds: 61));
      await tester.pumpAndSettle();
      expect(dialog, findsNothing);
      expect(sentIps('POF'), {'10.0.0.1', '10.0.0.2'});
    });

    testWidgets('the web API', (tester) async {
      await pumpUi(tester, count: 2, policy: _allAlways);
      final result = await container.read(webServerProvider.notifier).dispatch({
        'targets': 'all',
        'action': {'power': 'off'},
      }, WebSession('t', WebRole.operator, '10.0.0.9', DateTime.now()));
      await tester.pumpAndSettle();
      expect(result, isNotNull);
      expect(dialog, findsNothing);
      expect(sentIps('POF'), {'10.0.0.1', '10.0.0.2'});
    });

    testWidgets('event log Retry', (tester) async {
      await pumpUi(tester, count: 3, policy: _allAlways, withLog: true);
      fake.commandSucceeds['10.0.0.2'] = false;
      fake.commandSucceeds['10.0.0.3'] = false;
      await container
          .read(workspaceProvider.notifier)
          .sendCommandToAll('OSH:1', source: CommandSource.controlBar);
      await tester.pumpAndSettle();
      fake.sentCommands.clear();

      final row = find.byType(EventLogBatchRow);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: tester.getCenter(row.first));
      await tester.pump();
      await tester.tap(
        find.text('Retry failed'),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();
      expect(dialog, findsNothing);
      expect(sentIps('OSH:1'), {'10.0.0.2', '10.0.0.3'});
    });
  });

  bool focusInside(Finder finder) {
    final focused = FocusManager.instance.primaryFocus?.context;
    if (focused == null) return false;
    return find
        .ancestor(
          of: find.byElementPredicate((e) => identical(e, focused)),
          matching: finder,
        )
        .evaluate()
        .isNotEmpty;
  }

  /// The whole app, as it is run, at [size].
  Future<void> pumpFullApp(
    WidgetTester tester, {
    int count = 2,
    ConfirmationPolicy policy = const ConfirmationPolicy(),
    Size size = const Size(1920, 1080),
  }) async {
    for (var i = 1; i <= count; i++) {
      fake.pollResults['10.0.0.$i'] = (ProbeResult.online, telemetry());
    }
    await pumpApp(tester, fake);
    tester.view.physicalSize = size;
    await tester.pumpAndSettle();
    container = appContainer(tester);
    container.read(appSettingsProvider.notifier).setConfirmations(policy);
    container.read(workspaceProvider.notifier).setNodes([
      for (var i = 1; i <= count; i++)
        node('$i', x: 40.0 + (i - 1) * 8, y: 40.0 + (i - 1) * 8),
    ]);
    container.read(selectionProvider.notifier).set({
      for (var i = 1; i <= count; i++) '$i',
    });
    await tester.pumpAndSettle();
  }

  /// Gives the keyboard focus to the button with [label], as a keyboard user
  /// reaches it.
  Future<void> focusButton(WidgetTester tester, Finder button) async {
    Focus.of(
      tester.element(
        find.descendant(
          of: button,
          matching: find.byWidgetPredicate((w) => w is Text || w is SvgPicture),
        ),
      ),
    ).requestFocus();
    await tester.pump();
  }

  group('keys held after a question is answered', () {
    testWidgets('an Escape held to cancel a question does not leave '
        'alignment mode', (tester) async {
      // What alignment mode reads on entry.
      fake.rawResponses.addAll({
        'QSH': '0',
        'QTS': '00',
        'QVX:SEFS1': 'SEFS1=0.0',
        'QVX:SEFS2': 'SEFS2=0.0',
      });
      await pumpUi(
        tester,
        count: 2,
        policy: _only(ConfirmGroup.lensSteps, ConfirmWhen.always),
      );
      await container.read(alignmentProvider.notifier).enter();
      await tester.pumpAndSettle();
      expect(container.read(alignmentProvider).active, isTrue);
      fake.sentCommands.clear();

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();
      expect(dialog, findsOneWidget);
      await waitOutOpenLock(tester);

      // Esc cancels at once; the finger stays down a moment longer, so the
      // key repeats.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      for (var i = 0; i < 4; i++) {
        await tester.sendKeyRepeatEvent(LogicalKeyboardKey.escape);
        await tester.pump(const Duration(milliseconds: 40));
      }
      await tester.sendKeyUpEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      expect(dialog, findsNothing);
      expect(sent(), isEmpty);
      expect(container.read(alignmentProvider).active, isTrue);

      // A new Esc press afterwards still leaves the mode.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(container.read(alignmentProvider).active, isFalse);
    });

    for (final (name, key) in [
      ('Enter', LogicalKeyboardKey.enter),
      ('Space', LogicalKeyboardKey.space),
    ]) {
      testWidgets('an $name held on Move lens sends the one step', (
        tester,
      ) async {
        await pumpUi(
          tester,
          policy: _only(ConfirmGroup.lensSteps, ConfirmWhen.always),
        );
        await focusButton(tester, lensStep());
        await tester.sendKeyEvent(key);
        await tester.pumpAndSettle();
        expect(dialog, findsOneWidget);
        await waitOutOpenLock(tester);

        await tester.sendKeyDownEvent(key);
        await tester.pump();
        for (var i = 0; i < 6; i++) {
          await tester.sendKeyRepeatEvent(key);
          await tester.pump(const Duration(milliseconds: 40));
        }
        await tester.sendKeyUpEvent(key);
        await tester.pumpAndSettle();

        expect(sent(), [lensStepCmd]);
        expect(dialog, findsNothing);
      });

      testWidgets('an $name held on Standby does not open a second '
          'question', (tester) async {
        await pumpUi(
          tester,
          count: 2,
          policy: _only(ConfirmGroup.power, ConfirmWhen.always),
        );
        await focusButton(tester, button('Standby'));
        await tester.sendKeyEvent(key);
        await tester.pumpAndSettle();
        expect(dialog, findsOneWidget);
        await waitOutOpenLock(tester);

        await tester.sendKeyDownEvent(key);
        await tester.pump();
        for (var i = 0; i < 6; i++) {
          await tester.sendKeyRepeatEvent(key);
          await tester.pump(const Duration(milliseconds: 40));
        }
        await tester.sendKeyUpEvent(key);
        await tester.pumpAndSettle();

        expect(sent(), ['POF', 'POF']);
        expect(dialog, findsNothing);

        // The next press is a new one and asks again.
        await tester.sendKeyEvent(key);
        await tester.pumpAndSettle();
        expect(dialog, findsOneWidget);
      });
    }

    testWidgets('a fresh arrow tap inside the open lock keeps the focus on '
        'Move lens', (tester) async {
      await pumpUi(
        tester,
        policy: _only(ConfirmGroup.lensSteps, ConfirmWhen.always),
      );
      // Tapping the arrow for fine steps: the first tap asks, the next taps
      // come 150 ms apart.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pump(const Duration(milliseconds: 150));
      expect(dialog, findsOneWidget);
      expect(focusInside(primary('Move lens')), isTrue);
      expect(sent(), isEmpty);

      // After the interval an arrow is a normal key of the question.
      await waitOutOpenLock(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pumpAndSettle();
      expect(focusInside(primary('Move lens')), isFalse);
    });
  });

  group('a double click on the answering button', () {
    for (final size in const [Size(800, 600), Size(1920, 1080)]) {
      for (final answer in ['Standby', 'Cancel']) {
        testWidgets('does nothing the second time: $answer, full app '
            '${size.width.toInt()} x ${size.height.toInt()}', (tester) async {
          await pumpFullApp(tester, policy: _allAlways, size: size);
          final selectionBefore = container.read(selectionProvider);
          await click(tester, button('Standby'));
          expect(dialog, findsOneWidget);
          await waitOutOpenLock(tester);

          final at = tester.getCenter(
            answer == 'Standby'
                ? primary('Standby')
                : find.descendant(of: dialog, matching: find.text('Cancel')),
          );
          await tester.tapAt(at, kind: PointerDeviceKind.mouse);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 400));
          await tester.tapAt(at, kind: PointerDeviceKind.mouse);
          await tester.pumpAndSettle();

          expect(sent(), answer == 'Standby' ? ['POF', 'POF'] : isEmpty);
          expect(dialog, findsNothing, reason: 'a second question opened');
          expect(container.read(selectionProvider), selectionBefore);
          expect(
            find.text('HDMI 2'),
            findsNothing,
            reason: 'the second click opened the Input menu under it',
          );
          expect(
            FocusManager.instance.primaryFocus?.context?.widget,
            isNot(isA<EditableText>()),
          );

          // Once the interval is over clicks work again.
          await click(tester, button('Standby'));
          expect(dialog, findsOneWidget);
        });
      }
    }
  });

  group('the question keeps checking what it is about', () {
    testWidgets('the locked line follows a lock made while the question is '
        'open', (tester) async {
      await pumpUi(
        tester,
        count: 2,
        policy: _only(ConfirmGroup.lensHome, ConfirmWhen.always),
      );
      await click(tester, find.byKey(const ValueKey('lens-home')));
      expect(find.text('The lens will move.'), findsOneWidget);

      // The web page (or OSC) locks one lens under the open question, then
      // the other.
      final ws = container.read(workspaceProvider.notifier);
      const web = CommandSource.web(ip: '10.0.0.9', role: 'operator');
      ws.setLensLocked(['1'], true, source: web);
      await tester.pumpAndSettle();
      expect(find.text('The lens will move.'), findsOneWidget);
      expect(find.text('2 projectors, 1 locked'), findsOneWidget);
      ws.setLensLocked(['2'], true, source: web);
      await tester.pumpAndSettle();
      expect(find.text('2 projectors, 2 locked'), findsOneWidget);
      // And back.
      ws.setLensLocked(['1', '2'], false, source: web);
      await tester.pumpAndSettle();
      expect(find.text('The lens will move.'), findsOneWidget);
      expect(find.text('2 projectors'), findsOneWidget);
    });

    testWidgets('a new address for an armed projector asks again', (
      tester,
    ) async {
      await pumpUi(
        tester,
        count: 2,
        policy: _only(ConfirmGroup.lensSteps, ConfirmWhen.always),
      );
      await click(tester, lensStep());
      await waitOutOpenLock(tester);
      await click(tester, primary('Move lens'));
      expect(sent(), [lensStepCmd, lensStepCmd]);

      // Projector 2 is pointed at another unit (Edit projector).
      final n2 = container
          .read(workspaceProvider)
          .firstWhere((n) => n.id == '2');
      container
          .read(workspaceProvider.notifier)
          .updateNode('2', '10.0.0.99', n2.port, n2.login, n2.password);
      await tester.pumpAndSettle();
      container.read(selectionProvider.notifier).set({'1', '2'});
      await tester.pumpAndSettle();

      await click(tester, lensStep());
      expect(dialog, findsOneWidget);
    });
  });

  group('clicks after an answer', () {
    Finder cancelButton() => find.descendant(
      of: dialog,
      matching: find.widgetWithText(TextButton, 'Cancel'),
    );

    for (final answer in ['Escape', 'Enter']) {
      testWidgets('a click 250 ms after a keyboard $answer acts', (
        tester,
      ) async {
        await pumpUi(
          tester,
          count: 2,
          policy: _only(ConfirmGroup.shutter, ConfirmWhen.always),
        );
        await tester.sendKeyEvent(LogicalKeyboardKey.keyI);
        await tester.pumpAndSettle();
        expect(dialog, findsOneWidget);
        await waitOutOpenLock(tester);
        await tester.sendKeyEvent(
          answer == 'Escape'
              ? LogicalKeyboardKey.escape
              : LogicalKeyboardKey.enter,
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
        // No double click to guard: the answer came from the keyboard.
        await tester.tap(button('On').first, kind: PointerDeviceKind.mouse);
        await tester.pumpAndSettle();
        expect(
          sent(),
          answer == 'Escape'
              ? ['PON', 'PON']
              : ['OSH:1', 'OSH:1', 'PON', 'PON'],
        );
      });
    }

    testWidgets('a click 250 ms after a pointer answer is taken, and works '
        'once the interval is over', (tester) async {
      await pumpUi(
        tester,
        count: 2,
        policy: _only(ConfirmGroup.shutter, ConfirmWhen.always),
      );
      await click(tester, button('Close'));
      await waitOutOpenLock(tester);
      await tester.tap(cancelButton(), kind: PointerDeviceKind.mouse);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      await tester.tap(button('On').first, kind: PointerDeviceKind.mouse);
      await tester.pump(const Duration(milliseconds: 100));
      expect(sent(), isEmpty);

      await click(tester, button('On').first);
      expect(sent(), ['PON', 'PON']);
    });

    testWidgets('a dialog opened inside the click guard takes its clicks', (
      tester,
    ) async {
      await pumpUi(
        tester,
        count: 2,
        policy: _only(ConfirmGroup.shutter, ConfirmWhen.always),
      );
      await click(tester, button('Close'));
      await waitOutOpenLock(tester);
      await tester.tap(cancelButton(), kind: PointerDeviceKind.mouse);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Another dialog, with no open lock of its own, inside the interval.
      final answer = confirmDestructive(
        tester.element(find.byType(ControlBar)),
        title: 'Remove it?',
        confirmLabel: 'Remove',
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      await tester.tap(find.text('Remove'), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(find.text('Remove'), findsNothing);
      expect(await answer, isTrue);
    });

    testWidgets('a question opened inside the click guard takes clicks once '
        'its own open lock is over', (tester) async {
      await pumpUi(
        tester,
        count: 2,
        policy: _only(ConfirmGroup.shutter, ConfirmWhen.always),
      );
      await click(tester, button('Close'));
      await waitOutOpenLock(tester);
      await tester.tap(cancelButton(), kind: PointerDeviceKind.mouse);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await tester.sendKeyEvent(LogicalKeyboardKey.keyO);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Open the shutter on 2 projectors?'), findsOneWidget);
      await waitOutOpenLock(tester);
      await tester.tap(primary('Open shutter'), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(dialog, findsNothing);
      expect(sent(), ['OSH:0', 'OSH:0']);
    });
  });

  group('a question that keeps its shape', () {
    Finder cancelButton() => find.descendant(
      of: dialog,
      matching: find.widgetWithText(TextButton, 'Cancel'),
    );

    for (final count in [1, 2]) {
      for (final steps in [true, false]) {
        testWidgets('a lock made under an open question does not move its '
            'buttons: $count projector${count == 1 ? '' : 's'}, '
            '${steps ? 'lens steps' : 'lens home'}', (tester) async {
          await pumpUi(
            tester,
            count: count,
            policy: _only(
              steps ? ConfirmGroup.lensSteps : ConfirmGroup.lensHome,
              ConfirmWhen.always,
            ),
          );
          if (steps) {
            await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
            await tester.pumpAndSettle();
          } else {
            await click(tester, find.byKey(const ValueKey('lens-home')));
          }
          expect(dialog, findsOneWidget);
          final box = find.descendant(
            of: dialog,
            matching: find.byType(Column),
          );
          Rect cancel() => tester.getRect(cancelButton());
          Rect confirm() =>
              tester.getRect(primary(steps ? 'Move lens' : 'Move to home'));
          Rect surface() => tester.getRect(box.first);
          final (cancelBefore, confirmBefore, surfaceBefore) = (
            cancel(),
            confirm(),
            surface(),
          );
          final titleBefore = tester.getTopLeft(
            find.text(
              steps
                  ? (count == 1
                        ? 'Move the lens?'
                        : 'Move the lens on $count projectors?')
                  : (count == 1
                        ? 'Move the lens to home?'
                        : 'Move the lens to home on $count projectors?'),
            ),
          );

          final ws = container.read(workspaceProvider.notifier);
          const web = CommandSource.web(ip: '10.0.0.9', role: 'operator');
          final tag = lockedTag();
          ws.setLensLocked(['1'], true, source: web);
          await tester.pumpAndSettle();
          expect(tag, findsOneWidget);
          if (count == 2) {
            expect(find.text('2 projectors, 1 locked'), findsOneWidget);
          }
          expect(cancel(), cancelBefore);
          expect(confirm(), confirmBefore);
          expect(surface(), surfaceBefore);

          ws.setLensLocked(['1'], false, source: web);
          await tester.pumpAndSettle();
          expect(tag, findsNothing);
          expect(find.textContaining('locked'), findsNothing);
          expect(cancel(), cancelBefore);
          expect(confirm(), confirmBefore);
          expect(surface(), surfaceBefore);
          // The title does not move either.
          expect(
            tester.getTopLeft(
              find.descendant(
                of: dialog,
                matching: find.textContaining('Move the lens'),
              ),
            ),
            titleBefore,
          );
        });
      }
    }

    testWidgets('a lock under an open 6-target lens home counts in the '
        'heading and tags the row, without moving anything', (tester) async {
      await pumpUi(
        tester,
        count: 6,
        policy: _only(ConfirmGroup.lensHome, ConfirmWhen.always),
      );
      await click(tester, find.byKey(const ValueKey('lens-home')));
      final tag = find.descendant(of: dialog, matching: find.text('Locked'));
      final box = find.descendant(of: dialog, matching: find.byType(Column));
      expect(find.text('6 projectors'), findsOneWidget);
      expect(tag, findsNothing);
      final (surfaceBefore, cancelBefore, confirmBefore) = (
        tester.getRect(box.first),
        tester.getRect(cancelButton()),
        tester.getRect(primary('Move to home')),
      );

      final ws = container.read(workspaceProvider.notifier);
      const web = CommandSource.web(ip: '10.0.0.9', role: 'operator');
      ws.setLensLocked(['1'], true, source: web);
      await tester.pumpAndSettle();
      expect(find.text('6 projectors, 1 locked'), findsOneWidget);
      expect(find.text('6 projectors'), findsNothing);
      expect(tag, findsOneWidget);
      expect(
        tester.getCenter(tag).dy,
        closeTo(tester.getCenter(addressOf('10.0.0.1')).dy, 0.5),
      );
      expect(tester.getRect(box.first), surfaceBefore);
      expect(tester.getRect(cancelButton()), cancelBefore);
      expect(tester.getRect(primary('Move to home')), confirmBefore);

      ws.setLensLocked(['1'], false, source: web);
      await tester.pumpAndSettle();
      expect(find.text('6 projectors'), findsOneWidget);
      expect(find.textContaining(', 1 locked'), findsNothing);
      expect(tag, findsNothing);
      expect(tester.getRect(box.first), surfaceBefore);
      expect(tester.getRect(cancelButton()), cancelBefore);
      expect(tester.getRect(primary('Move to home')), confirmBefore);
    });

    testWidgets('a many-projector lens step centres its title on the icon', (
      tester,
    ) async {
      await pumpUi(
        tester,
        count: 6,
        policy: _only(ConfirmGroup.lensSteps, ConfirmWhen.always),
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();
      final icon = tester.getCenter(
        find.descendant(of: dialog, matching: find.byIcon(Icons.adjust)),
      );
      final title = tester.getCenter(
        find.text('Move the lens on 6 projectors?'),
      );
      expect(title.dy, closeTo(icon.dy, 0.5));
    });

    testWidgets('a one-projector lens step is as tall as a power question', (
      tester,
    ) async {
      await pumpUi(
        tester,
        policy: ConfirmationPolicy(
          desktop: {
            ConfirmGroup.lensSteps: ConfirmWhen.always,
            ConfirmGroup.power: ConfirmWhen.always,
          },
        ),
      );
      Future<double> height(Future<void> Function() open) async {
        await open();
        final h = tester
            .getSize(
              find.descendant(of: dialog, matching: find.byType(Column)).first,
            )
            .height;
        await waitOutOpenLock(tester);
        await click(tester, cancelButton());
        return h;
      }

      final power = await height(() => click(tester, button('On').first));
      final step = await height(() => click(tester, lensStep()));
      expect(step, power);
    });

    testWidgets('a one-projector lens home gets a Locked tag on the address '
        'line when its lens is locked under the question', (tester) async {
      await pumpUi(
        tester,
        names: ['RZ34K'],
        policy: _only(ConfirmGroup.lensHome, ConfirmWhen.always),
      );
      await click(tester, find.byKey(const ValueKey('lens-home')));
      final tag = lockedTag();
      final address = find.text(projectorLabel('RZ34K', '10.0.0.1'));
      expect(tag, findsNothing);
      final surfaceBefore = tester.getRect(
        find.descendant(of: dialog, matching: find.byType(Column)).first,
      );
      final cancelBefore = tester.getRect(cancelButton());
      final confirmBefore = tester.getRect(primary('Move to home'));

      container
          .read(workspaceProvider.notifier)
          .setLensLocked(
            ['1'],
            true,
            source: const CommandSource.web(ip: '10.0.0.9', role: 'operator'),
          );
      await tester.pumpAndSettle();
      expect(tag, findsOneWidget);
      expect(
        tester.getCenter(tag).dy,
        closeTo(tester.getCenter(address).dy, 2),
      );
      expect(
        tester.getRect(tag).left,
        greaterThan(tester.getRect(address).right),
      );
      expect(
        tester.getRect(
          find.descendant(of: dialog, matching: find.byType(Column)).first,
        ),
        surfaceBefore,
      );
      expect(tester.getRect(cancelButton()), cancelBefore);
      expect(tester.getRect(primary('Move to home')), confirmBefore);
    });

    for (final size in const [Size(1280, 800), Size(800, 600)]) {
      testWidgets('a long address wraps the same with and without the Locked '
          'tag (${size.width.toInt()} x ${size.height.toInt()})', (
        tester,
      ) async {
        const model = 'PT-RZ34K-STAGE-LEFT-UPPER';
        await pumpUi(
          tester,
          size: size,
          names: [model],
          policy: _only(ConfirmGroup.lensHome, ConfirmWhen.always),
        );
        container.read(workspaceProvider.notifier).setNodes([
          for (final n in container.read(workspaceProvider))
            n.copyWith(ipAddress: '192.168.100.200'),
        ]);
        container.read(selectionProvider.notifier).set({'1'});
        await tester.pumpAndSettle();
        await click(tester, find.byKey(const ValueKey('lens-home')));
        final address = find.text(projectorLabel(model, '192.168.100.200'));
        expect(address, findsOneWidget);
        final surface = find
            .descendant(of: dialog, matching: find.byType(Column))
            .first;
        final surfaceBefore = tester.getRect(surface);
        final cancelBefore = tester.getRect(cancelButton());
        final addressBefore = tester.getRect(address);

        final ws = container.read(workspaceProvider.notifier);
        const web = CommandSource.web(ip: '10.0.0.9', role: 'operator');
        ws.setLensLocked(['1'], true, source: web);
        await tester.pumpAndSettle();
        final tag = lockedTag();
        expect(tag, findsOneWidget);
        expect(tester.getRect(surface), surfaceBefore);
        expect(tester.getRect(cancelButton()), cancelBefore);
        expect(tester.getRect(address), addressBefore);
        // Level with the first line of the address.
        final tagRow = find.ancestor(of: tag, matching: find.byType(Row)).first;
        expect(
          tester.getTopLeft(tagRow).dy,
          closeTo(tester.getTopLeft(address).dy, 1),
        );

        ws.setLensLocked(['1'], false, source: web);
        await tester.pumpAndSettle();
        expect(tag, findsNothing);
        expect(tester.getRect(surface), surfaceBefore);
        expect(tester.getRect(cancelButton()), cancelBefore);
        expect(tester.getRect(address), addressBefore);
      });
    }

    testWidgets('the shutter questions use the icons of the control bar', (
      tester,
    ) async {
      await pumpUi(tester, count: 2, policy: _allAlways);
      for (final (label, primaryLabel) in [
        ('Open', 'Open shutter'),
        ('Close', 'Close shutter'),
      ]) {
        final icon = tester.widget<CommandButton>(button(label)).icon;
        expect(icon, isNotNull);
        await click(tester, button(label));
        expect(tester.widget<ConfirmDialog<bool>>(dialog).icon, icon);
        expect(
          find.descendant(of: dialog, matching: find.byIcon(icon!)),
          findsOneWidget,
        );
        expect(primary(primaryLabel), findsOneWidget);
        await waitOutOpenLock(tester);
        await click(tester, cancelButton());
      }
      expect(
        find.descendant(
          of: find.byType(ControlBar),
          matching: find.byIcon(Icons.table_rows_outlined),
        ),
        findsNothing,
      );
    });
  });

  group('the target list', () {
    Finder cancelButton() => find.descendant(
      of: dialog,
      matching: find.widgetWithText(TextButton, 'Cancel'),
    );
    ScrollPosition listPosition(WidgetTester tester) => tester
        .state<ScrollableState>(
          find.descendant(of: dialog, matching: find.byType(Scrollable)),
        )
        .position;

    testWidgets('Page Down scrolls the list while the focus stays on the '
        'primary button', (tester) async {
      await pumpUi(
        tester,
        count: 12,
        policy: _only(ConfirmGroup.shutter, ConfirmWhen.always),
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.keyI);
      await tester.pumpAndSettle();
      expect(find.text('Close the shutter on 12 projectors?'), findsOneWidget);
      await waitOutOpenLock(tester);
      expect(listPosition(tester).pixels, 0);
      expect(focusInside(primary('Close shutter')), isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
      await tester.pumpAndSettle();
      expect(listPosition(tester).pixels, greaterThan(0));
      expect(focusInside(primary('Close shutter')), isTrue);
      expect(sent(), isEmpty);
      // A page: the sixth row is in view, the first no longer.
      expect(addressOf('10.0.0.7'), findsOneWidget);
      expect(addressOf('10.0.0.1'), findsNothing);

      await tester.sendKeyEvent(LogicalKeyboardKey.pageUp);
      await tester.pumpAndSettle();
      expect(listPosition(tester).pixels, 0);
      expect(sent(), isEmpty);

      // The arrows are left to the lens steps: they never scroll the list.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(listPosition(tester).pixels, 0);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(dialog, findsNothing);
      expect(sent(), isEmpty);
    });

    testWidgets('a row that is too wide cuts the model, never the address', (
      tester,
    ) async {
      const model = 'PT-RZ34K-WITH-A-NAME-OF-46-CHARACTERS-01234567';
      expect(model, hasLength(46));
      await pumpUi(
        tester,
        count: 7,
        policy: _allAlways,
        names: List.filled(7, model),
      );
      await click(tester, button('Standby'));
      expect(tester.takeException(), isNull);

      final listRight = tester
          .getRect(find.descendant(of: dialog, matching: find.byType(ListView)))
          .right;
      final address = addressOf('10.0.0.1');
      expect(address, findsOneWidget);
      final paragraph = tester.renderObject<RenderParagraph>(address);
      // Painted whole: as wide as the text is, and not shortened.
      expect(paragraph.didExceedMaxLines, isFalse);
      expect(
        paragraph.size.width,
        closeTo(paragraph.getMaxIntrinsicWidth(double.infinity), 0.5),
      );
      // Clear of the scrollbar's thumb.
      expect(tester.getRect(address).right, lessThanOrEqualTo(listRight - 10));
      expect(
        tester
            .renderObject<RenderParagraph>(modelOf(model).first)
            .didExceedMaxLines,
        isTrue,
      );

      // A cut row says the whole of it in Plex Mono.
      // The mouse of the click that opened the question is still there.
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.moveTo(tester.getCenter(modelOf(model).first));
      await tester.pump(const Duration(milliseconds: 800));
      final bubble = find.byType(TooltipBubble);
      expect(bubble, findsOneWidget);
      final said = tester.widget<Text>(
        find.descendant(of: bubble, matching: find.byType(Text)).first,
      );
      expect(said.data, '$model (10.0.0.1)');
      expect(
        said.style?.fontFamily,
        AppText.of(tester.element(bubble)).mono.fontFamily,
      );
      await mouse.moveTo(Offset.zero);
      await tester.pump(const Duration(milliseconds: 100));
    });

    testWidgets('a locked lens is marked in the list of the lens questions', (
      tester,
    ) async {
      await pumpUi(
        tester,
        count: 3,
        policy: _allAlways,
        lensLocked: {'2'},
        names: ['RZ34K', 'RZ34K', 'RZ34K'],
      );
      final tag = lockedTag();
      final lock = find.descendant(
        of: dialog,
        matching: find.byIcon(Icons.lock_outline),
      );

      await click(tester, find.byKey(const ValueKey('lens-home')));
      expect(tag, findsOneWidget);
      expect(lock, findsOneWidget);
      final text = AppText.of(tester.element(tag));
      expect(tester.widget<Text>(tag).style, text.caption);
      final icon = tester.widget<Icon>(lock);
      expect(icon.size, 14);
      expect(icon.color, text.tertiary);
      // On the row of projector 2 and at its end; the address is whole.
      expect(
        tester.getCenter(tag).dy,
        closeTo(tester.getCenter(addressOf('10.0.0.2')).dy, 0.5),
      );
      expect(
        tester.getRect(tag).right,
        closeTo(tester.getRect(find.text('3 projectors, 1 locked')).right, 0.5),
      );
      final paragraph = tester.renderObject<RenderParagraph>(
        addressOf('10.0.0.2'),
      );
      expect(paragraph.didExceedMaxLines, isFalse);
      expect(
        paragraph.size.width,
        closeTo(paragraph.getMaxIntrinsicWidth(double.infinity), 0.5),
      );

      // The tag follows a lock made while the question is open, and a row
      // that carries it does not move the buttons.
      final confirmBefore = tester.getRect(primary('Move to home'));
      final cancelBefore = tester.getRect(cancelButton());
      final ws = container.read(workspaceProvider.notifier);
      const web = CommandSource.web(ip: '10.0.0.9', role: 'operator');
      ws.setLensLocked(['3'], true, source: web);
      await tester.pumpAndSettle();
      expect(tag, findsNWidgets(2));
      ws.setLensLocked(['2', '3'], false, source: web);
      await tester.pumpAndSettle();
      expect(tag, findsNothing);
      expect(tester.getRect(primary('Move to home')), confirmBefore);
      expect(tester.getRect(cancelButton()), cancelBefore);
      ws.setLensLocked(['2'], true, source: web);
      await tester.pumpAndSettle();
      expect(tag, findsOneWidget);
      await waitOutOpenLock(tester);
      await click(tester, cancelButton());

      // Calibration and lens steps mark it too; the other groups do not.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();
      expect(tag, findsOneWidget);
      await waitOutOpenLock(tester);
      await click(tester, cancelButton());
      await openLensSetup(tester);
      await click(tester, button('Set').at(1));
      expect(tag, findsOneWidget);
      await waitOutOpenLock(tester);
      await click(tester, cancelButton());
      await click(tester, button('Standby'));
      expect(dialog, findsOneWidget);
      expect(tag, findsNothing);
      expect(lock, findsNothing);
    });
  });

  group('clicks after an answer, over the canvas', () {
    Finder card(String id) => find
        .ancestor(
          of: find.text('Proj $id'),
          matching: find.byType(ProjectorCard),
        )
        .first;

    /// Moves card [id] so its centre is at [at].
    Future<void> placeCardUnder(
      WidgetTester tester,
      String id,
      Offset at,
    ) async {
      for (var i = 0; i < 3; i++) {
        final d = at - tester.getCenter(card(id));
        container.read(workspaceProvider.notifier).setNodes([
          for (final n in container.read(workspaceProvider))
            n.id == id ? n.copyWith(x: n.x + d.dx, y: n.y + d.dy) : n,
        ]);
        await tester.pumpAndSettle();
      }
    }

    Finder cancelButton() => find.descendant(
      of: dialog,
      matching: find.widgetWithText(TextButton, 'Cancel'),
    );

    const sizes = [Size(800, 600), Size(1280, 800), Size(1920, 1080)];
    final questions =
        <({String name, String primary, String cmd, Finder Function() open})>[
          (
            name: 'Standby',
            primary: 'Standby',
            cmd: 'POF',
            open: () => button('Standby'),
          ),
          (
            name: 'a lens step',
            primary: 'Move lens',
            cmd: lensStepCmd,
            open: lensStep,
          ),
        ];
    for (final size in sizes) {
      for (final q in questions) {
        for (final answer in ['primary', 'Cancel']) {
          // At 800 x 600 only Cancel is checked: the primary button of a
          // lens step lies over the control bar there.
          if (size.width == 800 && answer == 'primary') continue;
          testWidgets('a double click on $answer of ${q.name} selects nothing '
              'under the dialog (${size.width.toInt()} x '
              '${size.height.toInt()})', (tester) async {
            await pumpUi(
              tester,
              count: 3,
              select: {'1', '2'},
              policy: _allAlways,
              size: size,
            );
            Finder target() =>
                answer == 'primary' ? primary(q.primary) : cancelButton();
            await click(tester, q.open());
            await waitOutOpenLock(tester);
            final at = tester.getCenter(target());
            await click(tester, find.text('Cancel'));
            await waitOutOpenLock(tester);

            final canvas = tester.getRect(find.byType(ProjectorWorkspace));
            if (canvas.contains(at)) {
              // An unselected card right under the answer.
              await placeCardUnder(tester, '3', at);
              container.read(selectionProvider.notifier).set({'1', '2'});
              await tester.pumpAndSettle();
            }
            fake.sentCommands.clear();

            await click(tester, q.open());
            expect(dialog, findsOneWidget);
            await waitOutOpenLock(tester);
            await tester.tapAt(at, kind: PointerDeviceKind.mouse);
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 400));
            await tester.tapAt(at, kind: PointerDeviceKind.mouse);
            await tester.pumpAndSettle();

            expect(dialog, findsNothing);
            expect(sent(), answer == 'primary' ? [q.cmd, q.cmd] : isEmpty);
            expect(container.read(selectionProvider), {
              '1',
              '2',
            }, reason: 'the second click selected what lies under the dialog');
          });
        }
      }
    }

    testWidgets('a press on an unselected card selects it only once the '
        'interval after a click answer is over', (tester) async {
      await pumpUi(
        tester,
        count: 3,
        select: {'1', '2'},
        policy: _only(ConfirmGroup.power, ConfirmWhen.always),
      );
      container.read(workspaceProvider.notifier).setNodes([
        for (final n in container.read(workspaceProvider))
          n.id == '3' ? n.copyWith(x: 400, y: 400) : n,
      ]);
      container.read(selectionProvider.notifier).set({'1', '2'});
      await tester.pumpAndSettle();
      await click(tester, button('Standby'));
      await waitOutOpenLock(tester);
      await tester.tap(cancelButton(), kind: PointerDeviceKind.mouse);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      await tester.tapAt(
        tester.getCenter(card('3')),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();
      expect(container.read(selectionProvider), {'1', '2'});

      await tester.pump(_afterOpenLock);
      await tester.tapAt(
        tester.getCenter(card('3')),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();
      expect(container.read(selectionProvider), {'3'});
    });
  });
}
