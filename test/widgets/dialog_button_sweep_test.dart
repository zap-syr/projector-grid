import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/services/warp_backup_store.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/core/services/easynt_service.dart';
import 'package:projector_grid/features/workspace/domain/easynt_bulk_rules.dart';
import 'package:projector_grid/features/workspace/domain/easynt_device.dart';
import 'package:projector_grid/features/workspace/domain/easynt_packets.dart';
import 'package:projector_grid/features/workspace/domain/projector_group.dart';
import 'package:projector_grid/features/workspace/domain/projector_node.dart';
import 'package:projector_grid/features/workspace/domain/scheduled_task.dart';
import 'package:projector_grid/features/workspace/domain/warp_codec.dart';
import 'package:projector_grid/features/workspace/domain/warp_control_grid.dart';
import 'package:projector_grid/features/workspace/domain/warp_model_caps.dart';
import 'package:projector_grid/features/workspace/domain/web_clients.dart';
import 'package:projector_grid/core/services/web_auth.dart';
import 'package:projector_grid/features/workspace/presentation/providers/device_setup_account_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/easynt_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/scheduled_tasks_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/warp_backup_store_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/web_clients_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/web_server_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/add_projector/discover_tab.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/add_projector_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/brightness/multi_brightness_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/brightness_control_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/color_correction/color_tile.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/color_correction/kelvin_card.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/color_correction_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/canvas_card.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/ring_focus.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/dialog_title_bar.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/edge_blending/edge_blending_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/geometry_correction_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/keyboard_shortcuts_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/manage_groups_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/network_setup/easynt_bulk_configure_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/network_setup/easynt_bulk_result_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/network_setup/easynt_configure_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/preferences_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/projector_network_setup_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/scheduled_tasks/scheduled_tasks_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/scheduled_tasks/task_parts.dart';

import '../helpers/app_fonts.dart';
import '../helpers/dialog_button_ring.dart';
import '../helpers/easynt_fake_device.dart';
import '../helpers/fake_easynt_service.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/ink_ring.dart';
import '../helpers/provider_harness.dart' show node;
import '../helpers/test_config_dir.dart';

/// Every button of the dialogs' own files, in the states a user can see, is
/// inside a [RingFocus] (the shared keyboard focus look), or is on the list
/// below. The seed of a code guard: a new raw button in a dialog fails here
/// until it gets the ring or a reason.
///
/// A control that is not one of the app's own buttons (a menu item, the
/// dropdown field's arrow) and a button laid out invisibly only to give a
/// neighbour its width are skipped by the helper itself.

/// Buttons that wear the ring another way, with the reason.
const _allowed = <String>[
  // The selection bar of Projector Network Setup draws the shared ring
  // itself around Clear and Configure (a `FocusRing` on each button's own
  // focus node, with the focused overlay already transparent), as it did
  // before `RingFocus` existed; the two are tested by their own key.
  "#[<'network-clear-selection'>]",
  "#[<'network-configure'>]",
];

const _ethernet = (name: 'Ethernet', address: '192.168.0.5');

Finder _key(String k) => find.byKey(ValueKey(k));

void main() {
  useTempConfigDir();
  pinTraditionalHighlight();
  setUpAll(loadAppFonts);
  final windows = TargetPlatformVariant.only(TargetPlatform.windows);

  /// [present] is a screen part the sweep must really have found buttons in,
  /// so a screen that failed to open cannot pass for an all-ringed one.
  /// Ends with a Tab walk: at most one ring on screen at every stop.
  Future<void> expectAllRinged(
    WidgetTester tester,
    String where, {
    Finder? present,
    Finder? except,
  }) async {
    expect(
      buttonsIn(present),
      findsWidgets,
      reason: '$where: nothing to check',
    );
    final bare = [
      for (final line in buttonsWithoutRing(
        tester,
        within: present,
        except: except,
      ))
        if (!_allowed.any(line.contains)) line,
    ];
    expect(bare, isEmpty, reason: '$where: buttons without a ring');
    // An `InkWell` that takes keyboard focus is a control too: it wears the
    // same ring, not the InkWell's own fill. A new one in a dialog fails here
    // until it gets the ring (or `canRequestFocus: false`).
    expect(
      inkWellsWithoutRing(tester, within: present),
      isEmpty,
      reason: '$where: InkWells without a ring',
    );
    await expectAtMostOneRingPerStop(tester, where);
  }

  void useWindow(WidgetTester tester, Size size) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
  }

  /// A page with one button, `open`, that runs [onOpen].
  Widget openerWith(void Function(BuildContext) onOpen) => MaterialApp(
    theme: AppTheme.darkTheme,
    home: Scaffold(
      body: Builder(
        // Not a button: the sweep counts every button on screen.
        builder: (context) => GestureDetector(
          onTap: () => onOpen(context),
          child: const Text('open'),
        ),
      ),
    ),
  );

  /// A page whose `open` button shows the dialog [dialog] builds.
  Widget opener(Widget Function(BuildContext) dialog) => openerWith(
    (context) => showDialog<void>(context: context, builder: dialog),
  );

  group('Preferences', () {
    testWidgets('all four sections, with a signed-in client', (tester) async {
      useWindow(tester, const Size(800, 600));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            protocolServiceProvider.overrideWithValue(FakeProtocolService()),
            webServerProvider.overrideWith(_RunningWeb.new),
          ],
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: const Scaffold(body: PreferencesDialog()),
          ),
        ),
      );
      ProviderScope.containerOf(tester.element(find.byType(PreferencesDialog)))
          .read(webClientsProvider.notifier)
          .set([
            WebClient(
              id: 't1',
              ip: '10.0.0.31',
              role: WebRole.viewer,
              pages: 1,
              lastSeen: DateTime(2026),
            ),
          ]);
      // Stays: the dialog lists the OS network interfaces on the real clock
      // and shows no signal when done, so there is no condition to poll.
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 300)),
      );
      await tester.pumpAndSettle();
      for (final section in ['General', 'Alerts', 'OSC', 'Web Access']) {
        await tester.tap(find.text(section).first);
        await tester.pumpAndSettle();
        await expectAllRinged(tester, 'Preferences, $section');
      }
    }, variant: windows);
  });

  group('Manage Groups', () {
    testWidgets('the title bar and New group', (tester) async {
      useWindow(tester, const Size(1000, 700));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            protocolServiceProvider.overrideWithValue(FakeProtocolService()),
          ],
          child: opener((_) => const ManageGroupsDialog()),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await expectAllRinged(
        tester,
        'Manage Groups, title bar',
        present: find.byType(DialogTitleBar),
      );
      // The rows below belong to the workspace's own sweep; New group is the
      // dialog's.
      expect(
        find.ancestor(
          of: find.widgetWithText(FilledButton, 'New group'),
          matching: find.byType(RingFocus),
        ),
        findsOneWidget,
      );
    }, variant: windows);
  });

  group('Scheduled tasks', () {
    testWidgets('the list, the editor, the date field and the picker', (
      tester,
    ) async {
      useWindow(tester, const Size(1280, 900));
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final ranAt = today.subtract(const Duration(days: 2, hours: -18));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            protocolServiceProvider.overrideWithValue(FakeProtocolService()),
          ],
          child: opener((_) => const ScheduledTasksDialog()),
        ),
      );
      final c = ProviderScope.containerOf(tester.element(find.text('open')));
      c.listen(workspaceProvider, (_, _) {});
      c.read(workspaceProvider.notifier)
        ..setGroups(const [
          ProjectorGroup(id: 'g1', name: 'Main stage', color: 0xFF3B82F6),
        ])
        ..setNodes([for (var i = 1; i <= 3; i++) node('$i')]);
      c.read(scheduledTasksProvider.notifier).loadTasks([
        const ScheduledTask(
          id: 'a',
          name: 'Power on, 08:00',
          command: 'PON',
          commandLabel: 'Power on',
          target: ScheduleTarget.all,
          scheduleType: ScheduleType.daily,
          timeOfDay: '08:00',
        ),
        ScheduledTask(
          id: 'o',
          name: 'HDMI 1',
          command: 'IIS:HD1',
          commandLabel: 'HDMI 1',
          target: ScheduleTarget.all,
          scheduleType: ScheduleType.once,
          oneTimeAt: today.add(const Duration(days: 3, hours: 9)),
        ),
        const ScheduledTask(
          id: 'w',
          name: 'Shutter close, 22:00',
          command: 'OSH:1',
          commandLabel: 'Shutter close',
          target: ScheduleTarget.all,
          scheduleType: ScheduleType.weekly,
          timeOfDay: '22:00',
          weekdays: [1, 2, 3, 4, 5],
        ),
        const ScheduledTask(
          id: 'g',
          name: 'Power off, 23:00',
          command: 'POF',
          commandLabel: 'Power off',
          target: ScheduleTarget.group,
          targetGroupIds: ['g1'],
          scheduleType: ScheduleType.daily,
          timeOfDay: '23:00',
        ),
        ScheduledTask(
          id: 'ran',
          name: 'HDMI 1',
          command: 'IIS:HD1',
          commandLabel: 'HDMI 1',
          target: ScheduleTarget.all,
          scheduleType: ScheduleType.once,
          oneTimeAt: ranAt,
          lastRunAt: ranAt,
          enabled: false,
        ),
      ]);
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await expectAllRinged(tester, 'Scheduled tasks, list');
      await tester.tap(find.text('Completed'));
      await tester.pumpAndSettle();
      await expectAllRinged(tester, 'Scheduled tasks, Completed open');
      await tester.tap(_key('task-card-o'));
      await tester.pumpAndSettle();
      await expectAllRinged(tester, 'Scheduled tasks, editing a one-time task');
      // The Tab walk of each sweep leaves the list where its last stop is.
      Future<void> openCard(String id) async {
        await tester.ensureVisible(
          find.byKey(ValueKey('task-card-$id'), skipOffstage: false),
        );
        await tester.pumpAndSettle();
        await tester.tap(_key('task-card-$id'));
        await tester.pumpAndSettle();
      }

      // The weekly task's day toggles and presets.
      await openCard('w');
      await expectAllRinged(tester, 'Scheduled tasks, editing a weekly task');
      expect(find.byType(DayToggle), findsNWidgets(7));
      // The group task's chips.
      await openCard('g');
      await expectAllRinged(tester, 'Scheduled tasks, editing a group task');
      expect(_key('target-group-g1'), findsOneWidget);
      await tester.tap(_key('command-field'));
      await tester.pumpAndSettle();
      await expectAllRinged(tester, 'Scheduled tasks, command picker');
    }, variant: windows);
  });

  group('Edge blending', () {
    for (final (name, pair, size) in [
      ('one projector', false, const Size(1920, 1080)),
      ('a pair', true, const Size(1920, 1080)),
      ('a pair in a narrow window', true, const Size(800, 600)),
    ]) {
      testWidgets(name, (tester) async {
        useWindow(tester, size);
        final fake = FakeProtocolService()
          ..rawResponses.addAll({
            'QVX:EDBI0': 'EDBI0=+00001',
            'QID': 'PT-RQ35K',
            'QGL': '1',
            'QGR': '1',
            'QVX:ELWI0': 'ELWI0=+00192',
            'QVX:ERWI0': 'ERWI0=+00192',
            'QJI': '000,000,000,000',
          });
        const a = ProjectorNode(
          id: 'a',
          name: 'PRJ-01',
          ipAddress: '10.0.0.1',
          x: 0,
          y: 0,
          connectionStatus: ConnectionStatus.connected,
        );
        const b = ProjectorNode(
          id: 'b',
          name: 'PRJ-02',
          ipAddress: '10.0.0.2',
          x: 200,
          y: 0,
          connectionStatus: ConnectionStatus.connected,
        );
        await tester.pumpWidget(
          ProviderScope(
            overrides: [protocolServiceProvider.overrideWithValue(fake)],
            child: opener((_) => EdgeBlendingDialog(nodes: [a, if (pair) b])),
          ),
        );
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
        await expectAllRinged(tester, 'Edge blending, $name');
      }, variant: windows);
    }

    testWidgets('a projector that does not reply (Retry)', (tester) async {
      useWindow(tester, const Size(1920, 1080));
      final fake = FakeProtocolService()
        ..rawResponses.addAll({'QVX:EDBI0': 'EDBI0=+00001', 'QID': 'PT-RQ35K'});
      fake.rawResponsesByIp['10.0.0.2'] = {
        for (final q in ['QVX:EDBI0', 'QID', 'QGL', 'QGR']) q: null,
      };
      await tester.pumpWidget(
        ProviderScope(
          overrides: [protocolServiceProvider.overrideWithValue(fake)],
          child: opener(
            // Not const: the dialog's assert reads the length.
            (_) => EdgeBlendingDialog(
              nodes: [
                const ProjectorNode(
                  id: 'a',
                  name: 'PRJ-01',
                  ipAddress: '10.0.0.1',
                  x: 0,
                  y: 0,
                  connectionStatus: ConnectionStatus.connected,
                ),
                const ProjectorNode(
                  id: 'b',
                  name: 'PRJ-02',
                  ipAddress: '10.0.0.2',
                  x: 200,
                  y: 0,
                  connectionStatus: ConnectionStatus.connected,
                ),
              ],
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await expectAllRinged(tester, 'Edge blending, Retry');
    }, variant: windows);
  });

  group('Geometry', () {
    final caps = lookupWarpModelCaps('001c_00_26')!;
    const ip = '10.0.0.1';
    const projector = ProjectorNode(
      id: '1',
      name: 'PT-RQ25K',
      ipAddress: ip,
      x: 0,
      y: 0,
    );

    for (final (name, mode, model) in [
      ('Free Grid', 3, 'PT-RQ25K'),
      ('Corner Correction', 10, 'PT-RQ25K'),
      ('Curved Correction', 2, 'PT-RZ120'),
      ('Keystone', 1, 'PT-RZ120'),
      ('Off', 0, 'PT-RQ25K'),
    ]) {
      testWidgets(name, (tester) async {
        useWindow(tester, const Size(1920, 1080));
        final fake = FakeProtocolService()
          ..rawResponses.addAll({
            'QID': model,
            'QVX:MIDS1': 'MIDS1=0028:00:26',
            'QVX:GMMI0': 'GMMI0=+${'$mode'.padLeft(5, '0')}',
          });
        if (name == 'Free Grid') {
          final grid = setControlPosition(
            WarpControlGrid.identity(
              columns: 3,
              rows: 3,
              panelWidth: caps.panelWidth,
              panelHeight: caps.panelHeight,
            ),
            {4},
            x: caps.panelWidth / 2,
            rangeX: caps.movableRangeX,
            rangeY: caps.movableRangeY,
          );
          final e = encodeTable(
            tableFromControlGrid(grid, caps.geometry),
            WarpEncoding.triple,
            caps.bits,
          );
          fake.warpFor(ip)
            ..mode = 3
            ..setBlock(
              warpTypeCode(caps.fullBase, WarpSlot.pc1),
              Uint8List.fromList([...e.head, ...e.points]),
            );
        }
        final container = ProviderContainer(
          overrides: [
            protocolServiceProvider.overrideWithValue(fake),
            warpBackupStoreProvider.overrideWithValue(_MemoryBackups()),
          ],
        );
        container.read(workspaceProvider.notifier).setNodes([projector]);
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: opener(
              (_) => const GeometryCorrectionDialog(node: projector),
            ),
          ),
        );
        await tester.tap(find.text('open'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pumpAndSettle();
        // The Reset of the shared canvas card (`CanvasCard`) is a workspace
        // file's button, swept with the workspace screens.
        await expectAllRinged(
          tester,
          'Geometry, $name',
          except: find.byType(CanvasCard),
        );
        if (name == 'Corner Correction') {
          // The rows are InkWells with text fields in them.
          expect(_key('corner-row-ul'), findsOneWidget);
        }
        if (name == 'Free Grid') {
          // An edit enables Store to PC-1.
          await tester.tap(_key('free-grid-double'));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 300));
          await tester.pumpAndSettle();
          await expectAllRinged(tester, 'Geometry, Free Grid edited');
        }
        await tester.pumpWidget(const SizedBox());
        await tester.pump();
        container.dispose();
      }, variant: windows);
    }
  });

  group('Network setup', () {
    EasyntDevice unit(int i, EasyntAccountStatus status) => easyntFakeDevice(
      mac: 'B8208E0000${i.toRadixString(16).toUpperCase().padLeft(2, '0')}',
      name: 'SCREEN$i',
      serial: 'FAKESN${i.toString().padLeft(4, '0')}',
      ip: '192.168.0.${20 + i}',
      status: status,
    );

    Future<void> open(
      WidgetTester tester,
      void Function(BuildContext) onOpen,
      FakeEasyntService fake,
    ) async {
      useWindow(tester, const Size(1600, 1000));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            easyntServiceProvider.overrideWithValue(fake),
            deviceSetupAccountProvider.overrideWithValue(
              fakeDeviceSetupAccount,
            ),
            protocolServiceProvider.overrideWithValue(FakeProtocolService()),
          ],
          child: openerWith(onOpen),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    testWidgets('the table, the selection bar and the add dialog', (
      tester,
    ) async {
      final units = [
        unit(1, EasyntAccountStatus.setUp),
        unit(2, EasyntAccountStatus.setUp),
        unit(3, EasyntAccountStatus.notSetUp),
      ];
      await open(
        tester,
        (context) => showDialog<void>(
          context: context,
          builder: (_) => ProjectorNetworkSetupDialog(
            loadInterfaces: () async => [_ethernet],
          ),
        ),
        FakeEasyntService(devices: units),
      );
      await expectAllRinged(tester, 'Network setup, table');
      for (final i in [1, 2]) {
        await tester.tap(
          find.descendant(
            of: _key('network-row-${units[i - 1].mac}'),
            matching: find.byType(Checkbox),
          ),
        );
        await tester.pump();
      }
      await expectAllRinged(
        tester,
        'Network setup, selection bar',
        present: _key('network-selection-bar'),
      );
      await tester.tap(_key('network-add-selected'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 600));
      await expectAllRinged(tester, 'Network setup, add dialog');
      await tester.tap(_key('add-edit-${units[0].mac}'));
      await tester.pumpAndSettle();
      await expectAllRinged(tester, 'Network setup, add dialog, own login');
    }, variant: windows);

    testWidgets('Configure projector, set up and not set up units', (
      tester,
    ) async {
      for (final status in [
        EasyntAccountStatus.notSetUp,
        EasyntAccountStatus.setUp,
      ]) {
        await open(
          tester,
          (context) => EasyntConfigureDialog.show(
            context,
            device: unit(1, status),
            interfaceAddress: '192.168.0.5',
            foundUnits: const [],
          ),
          FakeEasyntService(),
        );
        await expectAllRinged(tester, 'Configure projector, $status');
        await tester.tap(_key('configure-network-switch'), warnIfMissed: false);
        await tester.pumpAndSettle();
        await expectAllRinged(tester, 'Configure projector, $status, network');
        await tester.pumpWidget(const SizedBox());
      }
    }, variant: windows);

    testWidgets('the bulk result, running and finished with a failure', (
      tester,
    ) async {
      final units = [
        unit(1, EasyntAccountStatus.notSetUp),
        unit(2, EasyntAccountStatus.notSetUp),
      ];
      const account = EasyntAccount(id: 'zq7login', password: 'zq7secret');
      final fake = FakeEasyntService()
        ..devicesForCall = ((_) => [
          for (final u in units)
            easyntFakeDevice(
              mac: u.mac,
              name: u.name,
              serial: u.serial,
              ip: u.ipAddress,
              status: EasyntAccountStatus.setUp,
            ),
        ])
        ..setDelay = const Duration(seconds: 2);
      fake.setResultsByMac[units[1].mac] = const EasyntSetAttempt(
        status: EasyntSetStatus.notFound,
      );
      useWindow(tester, const Size(1600, 1000));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [easyntServiceProvider.overrideWithValue(fake)],
          child: openerWith(
            (context) => EasyntBulkResultDialog.show(
              context,
              jobs: [
                for (final u in units)
                  EasyntBulkJob(device: u, newAccount: account),
              ],
              interfaceAddress: '192.168.0.5',
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      // A running dialog never settles (spinners).
      await tester.pump();
      await tester.pump();
      expect(_key('bulk-stop'), findsOneWidget);
      await expectAllRinged(tester, 'Bulk result, running');
      for (var i = 0; i < 200 && _key('bulk-stop').evaluate().isNotEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.pump();
      expect(_key('bulk-retry'), findsOneWidget);
      await expectAllRinged(tester, 'Bulk result, a failure to retry');
    }, variant: windows);

    testWidgets('Configure several projectors, both steps', (tester) async {
      await open(
        tester,
        (context) => EasyntBulkConfigureDialog.run(
          context,
          devices: [
            unit(1, EasyntAccountStatus.notSetUp),
            unit(2, EasyntAccountStatus.notSetUp),
          ],
          interfaceAddress: '192.168.0.5',
        ),
        FakeEasyntService(),
      );
      await expectAllRinged(tester, 'Configure several, form');
      await tester.enterText(_key('configure-login'), 'zq7login');
      await tester.enterText(_key('configure-password'), 'zq7secret');
      await tester.pump();
      await tester.tap(_key('bulk-review'));
      await tester.pumpAndSettle();
      await expectAllRinged(tester, 'Configure several, review');
    }, variant: windows);
  });

  testWidgets('Add Projectors, all three tabs', (tester) async {
    useWindow(tester, const Size(1600, 1000));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          protocolServiceProvider.overrideWithValue(FakeProtocolService()),
        ],
        child: opener(
          (_) => AddProjectorDialog(
            existingIps: const [],
            onAddProjectors: (_) {},
            loadInterfaces: () async => const <NetInterface>[
              (name: 'Ethernet', address: '192.168.0.5'),
            ],
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    for (final tab in ['Address', 'IP range', 'Discover']) {
      await tester.tap(find.text(tab));
      await tester.pumpAndSettle();
      await expectAllRinged(tester, 'Add Projectors, $tab');
    }
  }, variant: windows);

  group('Colour, brightness and shortcuts', () {
    testWidgets('Keyboard Shortcuts, searching', (tester) async {
      useWindow(tester, const Size(1000, 700));
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: const Scaffold(body: KeyboardShortcutsDialog()),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'new');
      await tester.pumpAndSettle();
      await expectAllRinged(tester, 'Keyboard shortcuts');
    }, variant: windows);

    testWidgets('Color Correction, 3 colors with a changed colour', (
      tester,
    ) async {
      useWindow(tester, const Size(1280, 900));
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
          child: opener(
            (_) => const ColorCorrectionDialog(
              node: ProjectorNode(
                id: '1',
                name: 'P',
                ipAddress: '10.0.0.1',
                x: 0,
                y: 0,
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await expectAllRinged(tester, 'Color Correction');
      expect(find.byType(ColorTile), findsNWidgets(3));
    }, variant: windows);

    testWidgets('Color Correction, custom Kelvin with its presets', (
      tester,
    ) async {
      useWindow(tester, const Size(1280, 900));
      final fake = FakeProtocolService();
      fake.rawResponses.addAll({'QVX:CMAI0': 'CMAI0=+00000', 'QTE': '6500'});
      await tester.pumpWidget(
        ProviderScope(
          overrides: [protocolServiceProvider.overrideWithValue(fake)],
          child: opener(
            (_) => const ColorCorrectionDialog(
              node: ProjectorNode(
                id: '1',
                name: 'P',
                ipAddress: '10.0.0.1',
                x: 0,
                y: 0,
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Color Temperature').first);
      await tester.pumpAndSettle();
      await expectAllRinged(tester, 'Color Correction, Kelvin');
      expect(find.byType(KelvinCard), findsOneWidget);
    }, variant: windows);

    testWidgets('Brightness for one projector, with a failed send', (
      tester,
    ) async {
      useWindow(tester, const Size(1280, 900));
      final fake = FakeProtocolService();
      fake.rawResponses.addAll({
        'QVX:OPEI1': 'OPEI1=+00000',
        'QVX:LOPI2': 'LOPI2=+00500',
        'QVX:LOPI3': 'LOPI3=+00800',
        'VXX:LOPI2=+00501': null,
      });
      await tester.pumpWidget(
        ProviderScope(
          overrides: [protocolServiceProvider.overrideWithValue(fake)],
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: const Scaffold(
              body: BrightnessControlDialog(
                node: ProjectorNode(
                  id: '1',
                  name: 'P',
                  ipAddress: '10.0.0.1',
                  x: 0,
                  y: 0,
                  connectionStatus: ConnectionStatus.connected,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await expectAllRinged(tester, 'Brightness, loaded');
      await tester.tap(find.byIcon(Icons.add).at(0), warnIfMissed: false);
      await tester.pump(const Duration(milliseconds: 600));
      await expectAllRinged(tester, 'Brightness, after a send');
    }, variant: windows);

    testWidgets('Brightness for several projectors, list open', (tester) async {
      useWindow(tester, const Size(1280, 900));
      final fake = FakeProtocolService();
      ProjectorNode pn(int n) => ProjectorNode(
        id: 'n$n',
        name: 'RZ34K',
        ipAddress: '192.168.0.$n',
        x: 0,
        y: 0,
        connectionStatus: ConnectionStatus.connected,
        powerStatus: PowerStatus.on,
      );
      for (final n in [1, 2]) {
        fake.rawResponsesByIp['192.168.0.$n'] = {
          'QVX:OPEI1': 'OPEI1=+00000',
          'QVX:LOPI2': 'LOPI2=+00500',
          'QVX:LOPI3': 'LOPI3=+01000',
        };
      }
      await tester.pumpWidget(
        ProviderScope(
          overrides: [protocolServiceProvider.overrideWithValue(fake)],
          child: opener((_) => MultiBrightnessDialog(nodes: [pn(1), pn(2)])),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pump();
      for (var t = 0; t < 600; t += 50) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await expectAllRinged(tester, 'Multi brightness');
      await tester.tap(find.byTooltip('Show the projector list'));
      await tester.pump(const Duration(milliseconds: 400));
      await expectAllRinged(tester, 'Multi brightness, list open');
    }, variant: windows);
  });
}

class _RunningWeb extends WebServerNotifier {
  @override
  bool build() => true;
}

/// Backups in memory: real file reads never finish under a widget test's
/// fake clock.
class _MemoryBackups extends WarpBackupStore {
  _MemoryBackups() : super(Directory('unused'));

  @override
  Future<WarpBackup?> load(String projectorKey, WarpSlot slot) async => null;

  @override
  Future<void> save(WarpBackup backup) async {}

  @override
  Future<void> delete(String projectorKey, WarpSlot slot) async {}
}
