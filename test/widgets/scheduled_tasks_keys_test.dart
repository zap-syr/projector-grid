import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/scheduled_task.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/scheduled_tasks_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/confirm_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/network_setup/press_lock.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/scheduled_tasks/scheduled_tasks_dialog.dart';

import '../helpers/fake_protocol_service.dart';
import '../helpers/test_config_dir.dart';

/// The keyboard in Scheduled Tasks: what a held key does over a question and
/// where the focus goes.
Finder _key(String k) => find.byKey(ValueKey(k));

ScheduledTask _daily(String id, String time) => ScheduledTask(
  id: id,
  name: 'Power on, $time',
  command: 'PON',
  commandLabel: 'Power on',
  target: ScheduleTarget.all,
  scheduleType: ScheduleType.daily,
  timeOfDay: time,
);

final _ran = ScheduledTask(
  id: 'ran',
  name: 'HDMI 1',
  command: 'IIS:HD1',
  commandLabel: 'HDMI 1',
  target: ScheduleTarget.all,
  scheduleType: ScheduleType.once,
  oneTimeAt: DateTime(2026, 1, 2, 9),
  lastRunAt: DateTime(2026, 1, 2, 9),
  enabled: false,
);

Future<ProviderContainer> _open(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1280, 900);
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
  c.read(scheduledTasksProvider.notifier).loadTasks([
    _daily('a', '08:00'),
    _daily('b', '09:00'),
    _daily('c', '10:00'),
    _ran,
  ]);
  await _click(tester, find.text('open'));
  return c;
}

Future<void> _click(WidgetTester tester, Finder f) async {
  await tester.tap(f, kind: PointerDeviceKind.mouse);
  await tester.pumpAndSettle();
}

/// Whether the keyboard focus is [finder]'s or in it.
bool _focused(WidgetTester tester, Finder finder) {
  if (finder.evaluate().isEmpty) return false;
  final target = tester.element(finder);
  final context = FocusManager.instance.primaryFocus?.context;
  if (context == null) return false;
  if (context == target) return true;
  var inside = false;
  context.visitAncestorElements((e) => !(inside = e == target));
  return inside;
}

/// Tabs until the focus is in [finder].
Future<void> _tabTo(WidgetTester tester, Finder finder) async {
  for (var i = 0; i < 60 && !_focused(tester, finder); i++) {
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
  }
  expect(_focused(tester, finder), isTrue);
}

/// Lets a question that has just opened take an answer.
Future<void> _wait(WidgetTester tester) async {
  await tester.pumpAndSettle();
  await tester.pump(kDesktopDoubleClickInterval);
}

/// Presses [key] and holds it for [repeats] of the keyboard's repeats, the
/// first after the longest delay Windows has.
Future<void> _hold(
  WidgetTester tester,
  LogicalKeyboardKey key, {
  int repeats = 6,
}) async {
  await tester.sendKeyDownEvent(key);
  await tester.pumpAndSettle();
  await tester.pump(const Duration(seconds: 1));
  for (var i = 0; i < repeats; i++) {
    await tester.sendKeyRepeatEvent(key);
    await tester.pump(const Duration(milliseconds: 33));
  }
  await tester.sendKeyUpEvent(key);
  await tester.pumpAndSettle();
}

void main() {
  useTempConfigDir();
  final windows = TargetPlatformVariant.only(TargetPlatform.windows);
  final question = find.byType(ConfirmDialog<bool>);
  List<String> ids(ProviderContainer c) => [
    for (final t in c.read(scheduledTasksProvider)) t.id,
  ];

  group('a key held over the question it opened does not answer it:', () {
    for (final key in [LogicalKeyboardKey.enter, LogicalKeyboardKey.space]) {
      testWidgets('Delete, ${key.debugName}', (tester) async {
        final c = await _open(tester);
        await _click(tester, _key('task-card-a'));
        await _tabTo(tester, _key('editor-delete'));
        await _hold(tester, key);
        expect(question, findsOneWidget);
        expect(ids(c), ['a', 'b', 'c', 'ran']);

        // A new press answers.
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(question, findsNothing);
        expect(ids(c), ['b', 'c', 'ran']);
      }, variant: windows);

      testWidgets('Clear, ${key.debugName}', (tester) async {
        final c = await _open(tester);
        await _click(tester, find.text('Completed'));
        await _tabTo(tester, find.widgetWithText(TextButton, 'Clear'));
        await _hold(tester, key);
        expect(question, findsOneWidget);
        expect(ids(c), ['a', 'b', 'c', 'ran']);
      }, variant: windows);

      testWidgets('another card with unsaved changes, ${key.debugName}', (
        tester,
      ) async {
        await _open(tester);
        await _click(tester, _key('task-card-a'));
        await _click(tester, find.text('Weekly'));
        await _tabTo(tester, _key('task-card-b'));
        await _hold(tester, key);
        expect(question, findsOneWidget);
        expect(find.textContaining('Discard changes to'), findsOneWidget);
      }, variant: windows);
    }

    testWidgets('Escape with unsaved changes', (tester) async {
      await _open(tester);
      await _click(tester, _key('task-card-a'));
      await _click(tester, find.text('Weekly'));
      await tester.sendKeyDownEvent(LogicalKeyboardKey.escape);
      await _wait(tester);
      for (var i = 0; i < 6; i++) {
        await tester.sendKeyRepeatEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(question, findsOneWidget, reason: 'repeat $i');
      }
      await tester.sendKeyUpEvent(LogicalKeyboardKey.escape);
    }, variant: windows);
  });

  testWidgets('the Enter that cancels Delete does not ask again', (
    tester,
  ) async {
    final c = await _open(tester);
    await _click(tester, _key('task-card-a'));
    await _tabTo(tester, _key('editor-delete'));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await _wait(tester);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pumpAndSettle();
    expect(_focused(tester, find.widgetWithText(TextButton, 'Cancel')), isTrue);
    await _hold(tester, LogicalKeyboardKey.enter);
    expect(question, findsNothing);
    expect(ids(c), ['a', 'b', 'c', 'ran']);
  }, variant: windows);
}
