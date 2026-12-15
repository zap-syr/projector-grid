import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/easynt_device.dart';
import 'package:projector_grid/features/workspace/domain/scheduled_task.dart';
import 'package:projector_grid/features/workspace/presentation/providers/device_setup_account_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/easynt_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/scheduled_tasks_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/network_setup/easynt_add_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/projector_network_setup_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/scheduled_tasks/scheduled_tasks_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/scheduled_tasks/task_list.dart';

import '../helpers/app_fonts.dart';
import '../helpers/dialog_button_ring.dart';
import '../helpers/easynt_fake_device.dart';
import '../helpers/fake_easynt_service.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/provider_harness.dart' show node;
import '../helpers/test_config_dir.dart';

const _ethernet = (name: 'Ethernet', address: '192.168.0.5');

/// The two windows where the dialogs' bodies and lists scroll: the smallest
/// the app allows and a common laptop one.
const _sizes = [Size(800, 600), Size(1280, 800)];

Finder _key(String k) => find.byKey(ValueKey(k));

EasyntDevice _unit(int i, EasyntAccountStatus status) => easyntFakeDevice(
  mac: 'B8208E0000${i.toRadixString(16).toUpperCase().padLeft(2, '0')}',
  name: 'SCREEN$i',
  serial: 'FAKESN${i.toString().padLeft(4, '0')}',
  ip: '192.168.0.${20 + i}',
  status: status,
);

Widget _opener(void Function(BuildContext) onOpen) => MaterialApp(
  theme: AppTheme.darkTheme,
  home: Scaffold(
    body: Builder(
      builder: (context) => GestureDetector(
        onTap: () => onOpen(context),
        child: const Text('open'),
      ),
    ),
  ),
);

/// Tabs through the dialog and expects no ringed stop to be cut by a clip or a
/// scroll viewport, nor to sit outside the window; and at least [minStops]
/// ringed stops to be met, so the walk really went through the controls.
Future<void> _expectUncut(
  WidgetTester tester, {
  required int minStops,
  int steps = 100,
}) async {
  final (:cuts, :stops) = await tabWalkCuts(tester, steps: steps);
  expect(stops, greaterThanOrEqualTo(minStops), reason: 'ringed stops met');
  expect(cuts, isEmpty, reason: 'rings cut by a clip or a viewport');
}

void main() {
  useTempConfigDir();
  pinTraditionalHighlight();
  setUpAll(loadAppFonts);
  final windows = TargetPlatformVariant.only(TargetPlatform.windows);

  for (final size in _sizes) {
    final at = '${size.width.toInt()} x ${size.height.toInt()}';

    Future<void> openEasynt(
      WidgetTester tester,
      void Function(BuildContext) onOpen,
      FakeEasyntService fake,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            easyntServiceProvider.overrideWithValue(fake),
            deviceSetupAccountProvider.overrideWithValue(
              fakeDeviceSetupAccount,
            ),
            protocolServiceProvider.overrideWithValue(FakeProtocolService()),
          ],
          child: _opener(onOpen),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 600));
    }

    testWidgets('Add dialog with 18 units at $at: no ring is cut', (
      tester,
    ) async {
      await openEasynt(
        tester,
        (context) => EasyntAddDialog.show(
          context,
          devices: [
            for (var i = 1; i <= 18; i++) _unit(i, EasyntAccountStatus.setUp),
          ],
          setJustNow: const {},
        ),
        FakeEasyntService(),
      );
      await _expectUncut(tester, minStops: 12);
    }, variant: windows);

    testWidgets('Network Setup table with 18 units at $at: no ring is cut', (
      tester,
    ) async {
      await openEasynt(
        tester,
        (context) => showDialog<void>(
          context: context,
          builder: (_) => ProjectorNetworkSetupDialog(
            loadInterfaces: () async => [_ethernet],
          ),
        ),
        FakeEasyntService(
          devices: [
            for (var i = 1; i <= 18; i++)
              _unit(
                i,
                i.isEven
                    ? EasyntAccountStatus.setUp
                    : EasyntAccountStatus.notSetUp,
              ),
          ],
        ),
      );
      await _expectUncut(tester, minStops: 12, steps: 120);
    }, variant: windows);

    group('Scheduled tasks at $at', () {
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);

      Future<void> openTasks(WidgetTester tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              protocolServiceProvider.overrideWithValue(FakeProtocolService()),
            ],
            child: _opener(
              (context) => showDialog<void>(
                context: context,
                builder: (_) => const ScheduledTasksDialog(),
              ),
            ),
          ),
        );
        final c = ProviderScope.containerOf(tester.element(find.text('open')));
        c.listen(workspaceProvider, (_, _) {});
        c.read(workspaceProvider.notifier).setNodes([node('1')]);
        c.read(scheduledTasksProvider.notifier).loadTasks([
          for (var i = 0; i < 4; i++)
            ScheduledTask(
              id: 't$i',
              name: 'Task $i',
              command: 'PON',
              commandLabel: 'Power on',
              target: ScheduleTarget.all,
              scheduleType: ScheduleType.daily,
              timeOfDay: '08:0$i',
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
          for (var i = 0; i < 6; i++)
            ScheduledTask(
              id: 'r$i',
              name: 'Ran $i',
              command: 'IIS:HD1',
              commandLabel: 'HDMI 1',
              target: ScheduleTarget.all,
              scheduleType: ScheduleType.once,
              oneTimeAt: today.subtract(Duration(days: i + 1)),
              lastRunAt: today.subtract(Duration(days: i + 1)),
              enabled: false,
            ),
        ]);
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
      }

      /// Scrolls the list until [target] is built and on screen.
      Future<void> reveal(WidgetTester tester, Finder target) async {
        await tester.scrollUntilVisible(
          target,
          80,
          scrollable: find
              .descendant(
                of: find.byType(TaskList),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        await tester.pumpAndSettle();
      }

      testWidgets('the list with the Completed section open', (tester) async {
        await openTasks(tester);
        await reveal(tester, find.text('Completed'));
        await tester.tap(find.text('Completed'));
        await tester.pumpAndSettle();
        // Back to the top with no focus: Tab then walks down to Clear, which
        // scrolls into view from below.
        tester
            .state<ScrollableState>(
              find
                  .descendant(
                    of: find.byType(TaskList),
                    matching: find.byType(Scrollable),
                  )
                  .first,
            )
            .position
            .jumpTo(0);
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pumpAndSettle();
        // Clear is the one button of the list itself; the cards' own
        // controls have no ring of theirs.
        await _expectUncut(tester, minStops: 1);
      }, variant: windows);

      testWidgets('the editor of a one-time task', (tester) async {
        await openTasks(tester);
        await reveal(tester, _key('task-card-o'));
        await tester.tap(_key('task-card-o'));
        await tester.pumpAndSettle();
        await _expectUncut(tester, minStops: 4);
      }, variant: windows);

      testWidgets('the command picker', (tester) async {
        await openTasks(tester);
        await reveal(tester, _key('task-card-o'));
        await tester.tap(_key('task-card-o'));
        await tester.pumpAndSettle();
        await tester.tap(_key('command-field'));
        await tester.pumpAndSettle();
        await _expectUncut(tester, minStops: 4);
        // The picker's last button sits at the bottom of its clip.
        final enter = find.widgetWithText(TextButton, 'Enter a command string');
        expect(await tabOnto(tester, enter), isTrue);
        expect(clipCuttingRing(tester, enter), isNull);
      }, variant: windows);
    });
  }
}
