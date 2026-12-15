import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/projector_group.dart';
import 'package:projector_grid/features/workspace/domain/scheduled_task.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/scheduled_tasks_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/ring_focus.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/scheduled_tasks/scheduled_tasks_dialog.dart';

import '../helpers/app_fonts.dart';
import '../helpers/dialog_button_ring.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/provider_harness.dart';
import '../helpers/test_config_dir.dart';

const _main = ProjectorGroup(id: 'g1', name: 'Main stage', color: 0xFF3B82F6);

ScheduledTask _daily(String id) => ScheduledTask(
  id: id,
  name: 'Power on, 08:00',
  command: 'PON',
  commandLabel: 'Power on',
  target: ScheduleTarget.all,
  scheduleType: ScheduleType.daily,
  timeOfDay: '08:00',
);

ScheduledTask _once(String id, DateTime at, {DateTime? ranAt}) => ScheduledTask(
  id: id,
  name: 'HDMI 1',
  command: 'IIS:HD1',
  commandLabel: 'HDMI 1',
  target: ScheduleTarget.all,
  scheduleType: ScheduleType.once,
  oneTimeAt: at,
  lastRunAt: ranAt,
  enabled: ranAt == null,
);

Finder _key(String k) => find.byKey(ValueKey(k));

Future<void> _pump(
  WidgetTester tester, {
  required List<ScheduledTask> tasks,
  Size window = const Size(1280, 900),
}) async {
  tester.view.physicalSize = window;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        protocolServiceProvider.overrideWithValue(FakeProtocolService()),
      ],
      child: MaterialApp(
        theme: AppTheme.darkTheme,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showDialog<void>(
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
  final ws = c.read(workspaceProvider.notifier);
  ws.setGroups(const [_main]);
  ws.setNodes([for (var i = 1; i <= 3; i++) node('$i')]);
  c.read(scheduledTasksProvider.notifier).loadTasks(tasks);
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

void main() {
  useTempConfigDir();
  pinTraditionalHighlight();
  setUpAll(loadAppFonts);
  final windows = TargetPlatformVariant.only(TargetPlatform.windows);
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);

  testWidgets('New task wears the pill ring', (tester) async {
    await _pump(tester, tasks: [_daily('a')]);
    await expectRingedButton(
      tester,
      _key('new-task'),
      radius: RingFocus.buttonRadius,
      height: 32,
    );
  }, variant: windows);

  testWidgets('the new task form footer rings Discard and Create task', (
    tester,
  ) async {
    await _pump(tester, tasks: [_daily('a')]);
    await tester.tap(_key('new-task'));
    await tester.pumpAndSettle();
    await expectRingedButton(
      tester,
      _key('editor-secondary'),
      radius: RingFocus.buttonRadius,
      height: 32,
      stationary: false,
    );
    await expectRingedButton(
      tester,
      _key('editor-primary'),
      radius: RingFocus.buttonRadius,
      height: 32,
      stationary: false,
    );
  }, variant: windows);

  testWidgets('Delete is a pill with its label, a circle without it', (
    tester,
  ) async {
    await _pump(tester, tasks: [_daily('a')]);
    await tester.tap(_key('task-card-a'));
    await tester.pumpAndSettle();
    await expectRingedButton(
      tester,
      _key('editor-delete'),
      radius: RingFocus.buttonRadius,
      height: 32,
      stationary: false,
    );
  }, variant: windows);

  testWidgets('Delete keeps its ring in a narrow editor (icon only)', (
    tester,
  ) async {
    await _pump(tester, tasks: [_daily('a')], window: const Size(800, 600));
    await tester.tap(_key('task-card-a'));
    await tester.pumpAndSettle();
    final delete = _key('editor-delete');
    expect(delete, findsOneWidget);
    // Too narrow for the label: the icon button, a 40 px circle.
    expect(
      find.descendant(of: delete, matching: find.byType(Text)),
      findsNothing,
    );
    await expectRingedButton(
      tester,
      delete,
      radius: 20,
      face: const Size(40, 40),
      stationary: false,
    );
  }, variant: windows);

  testWidgets('the date field picker icon wears the ring', (tester) async {
    final at = today.add(const Duration(days: 3, hours: 9));
    await _pump(tester, tasks: [_once('o', at)]);
    await tester.tap(_key('task-card-o'));
    await tester.pumpAndSettle();
    final picker = find.ancestor(
      of: find.byTooltip('Pick a date'),
      matching: find.byType(IconButton),
    );
    expect(picker, findsOneWidget);
    await expectRingedButton(
      tester,
      picker,
      // A 24 px circle centred in the field's 40 px slot.
      radius: 12,
      face: const Size(24, 24),
      stationary: false,
    );
    final field = find.ancestor(
      of: picker,
      matching: find.byType(InputDecorator),
    );
    expectRingInside(tester, picker, field);
    // The ring ends clear of the date's text, which starts right of the slot.
    final text = find.descendant(
      of: field,
      matching: find.byType(EditableText),
    );
    expect(
      tester.getRect(picker).inflate(4).right,
      lessThanOrEqualTo(tester.getRect(text).left),
    );
  }, variant: windows);

  testWidgets('Enter a command string in the picker wears the ring', (
    tester,
  ) async {
    await _pump(tester, tasks: [_daily('a')]);
    await tester.tap(_key('new-task'));
    await tester.pumpAndSettle();
    await tester.tap(_key('command-field'));
    await tester.pumpAndSettle();
    await expectRingedButton(
      tester,
      find.widgetWithText(TextButton, 'Enter a command string'),
      radius: RingFocus.buttonRadius,
      height: 32,
      stationary: false,
    );
  }, variant: windows);

  testWidgets('Clear in the Completed section wears the ring', (tester) async {
    final ranAt = today.subtract(const Duration(days: 2, hours: -18));
    await _pump(
      tester,
      tasks: [
        _daily('a'),
        _once('ran', ranAt, ranAt: ranAt),
      ],
    );
    await tester.tap(find.text('Completed'));
    await tester.pumpAndSettle();
    await expectRingedButton(
      tester,
      find.widgetWithText(TextButton, 'Clear'),
      radius: RingFocus.buttonRadius,
      height: 32,
      stationary: false,
    );
  }, variant: windows);
}
