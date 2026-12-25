import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/schedule_status.dart';
import 'package:projector_grid/features/workspace/domain/scheduled_task.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/scheduled_tasks_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/confirm_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/network_setup/press_lock.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/scheduled_tasks/scheduled_tasks_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/scheduled_tasks/task_card.dart';

import '../helpers/dialog_button_ring.dart';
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

Future<ProviderContainer> _open(
  WidgetTester tester, {
  Size size = const Size(1280, 900),
  List<ScheduledTask>? tasks,
}) async {
  tester.view.physicalSize = size;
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
  c
      .read(scheduledTasksProvider.notifier)
      .loadTasks(
        tasks ??
            [
              _daily('a', '08:00'),
              _daily('b', '09:00'),
              _daily('c', '10:00'),
              _ran,
            ],
      );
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

Future<void> _shiftTab(WidgetTester tester) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  await tester.sendKeyEvent(LogicalKeyboardKey.tab);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  await tester.pumpAndSettle();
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

  /// The key of the control the focus is in, null for one without a key.
  String? stop() {
    String? name;
    FocusManager.instance.primaryFocus!.context!.visitAncestorElements((e) {
      if (e.widget.key case ValueKey<String>(:final value)) name = value;
      return name == null;
    });
    return name;
  }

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

  for (final key in [LogicalKeyboardKey.enter, LogicalKeyboardKey.space]) {
    for (final cross in [true, false]) {
      testWidgets('${key.debugName} held on Keep editing asks no more, the '
          'question opened by ${cross ? 'the cross' : 'Escape'}', (
        tester,
      ) async {
        final c = await _open(tester);
        await _click(tester, _key('task-card-a'));
        await _click(tester, find.text('Weekly'));
        await _tabTo(tester, find.byTooltip('Close'));
        await tester.sendKeyEvent(cross ? key : LogicalKeyboardKey.escape);
        await _wait(tester);
        expect(question, findsOneWidget);
        await _shiftTab(tester);
        await tester.sendKeyDownEvent(key);
        await tester.pumpAndSettle();
        expect(question, findsNothing);
        await tester.pump(const Duration(seconds: 1));
        for (var i = 0; i < 40; i++) {
          await tester.sendKeyRepeatEvent(key);
          await tester.pump(const Duration(milliseconds: 33));
          expect(question, findsNothing, reason: 'repeat $i');
        }
        await tester.sendKeyUpEvent(key);
        await tester.pumpAndSettle();
        expect(_focused(tester, find.byTooltip('Close')), isTrue);
        expect(ids(c), ['a', 'b', 'c', 'ran']);

        // A new press asks again.
        await tester.sendKeyEvent(key);
        await tester.pumpAndSettle();
        expect(question, findsOneWidget);
      }, variant: windows);
    }
  }

  group('a task that is opened puts the focus on its command field:', () {
    /// The field has the focus and the key that got there did not press it.
    void expectOnField(WidgetTester tester) {
      expect(_focused(tester, _key('command-field')), isTrue);
      expect(_key('command-search'), findsNothing);
    }

    testWidgets('a card and New task, with the mouse', (tester) async {
      await _open(tester);
      await _click(tester, _key('task-card-a'));
      expectOnField(tester);

      // From Delete, which is in the same place in the next editor.
      await _tabTo(tester, _key('editor-delete'));
      await _click(tester, _key('task-card-b'));
      expectOnField(tester);

      await _click(tester, _key('new-task'));
      expectOnField(tester);

      await _click(tester, _key('task-card-c'));
      expectOnField(tester);
    }, variant: windows);

    for (final key in [LogicalKeyboardKey.enter, LogicalKeyboardKey.space]) {
      testWidgets('a card and New task, with ${key.debugName} held', (
        tester,
      ) async {
        await _open(tester);
        await _tabTo(tester, _key('task-card-a'));
        await _hold(tester, key);
        expectOnField(tester);

        await _tabTo(tester, _key('new-task'));
        await _hold(tester, key);
        expectOnField(tester);

        // A new press opens the picker.
        await tester.sendKeyEvent(key);
        await tester.pumpAndSettle();
        expect(_key('command-search'), findsOneWidget);
      }, variant: windows);
    }

    testWidgets('a card after Discard, with Enter held', (tester) async {
      await _open(tester);
      await _click(tester, _key('task-card-a'));
      await _click(tester, find.text('Weekly'));
      await _click(tester, _key('task-card-b'));
      await _wait(tester);
      await _hold(tester, LogicalKeyboardKey.enter);
      expect(question, findsNothing);
      expectOnField(tester);
    }, variant: windows);

    testWidgets('a duplicate, with Enter held', (tester) async {
      await _open(tester);
      await _click(tester, find.text('Completed'));
      await _click(tester, _key('task-card-ran'));
      await _tabTo(tester, _key('editor-secondary'));
      await _hold(tester, LogicalKeyboardKey.enter);
      expect(_key('task-card-new'), findsOneWidget);
      expectOnField(tester);
    }, variant: windows);
  });

  group('the focus has a place after', () {
    /// How the last button is pressed: null with the mouse, or a key that
    /// stays down.
    const keys = [null, LogicalKeyboardKey.enter, LogicalKeyboardKey.space];

    /// Presses [button], and [answer] in the question it opens, if any.
    Future<void> act(
      WidgetTester tester,
      LogicalKeyboardKey? key,
      Finder button, {
      String? answer,
    }) async {
      if (key == null) {
        await _click(tester, button);
      } else {
        await _tabTo(tester, button);
        await (answer == null ? _hold(tester, key) : tester.sendKeyEvent(key));
      }
      if (answer == null) return;
      await _wait(tester);
      expect(question, findsOneWidget);
      if (key == null) {
        await _click(
          tester,
          find.descendant(
            of: question,
            matching: find.widgetWithText(FilledButton, answer),
          ),
        );
      } else {
        await _hold(tester, key);
      }
    }

    /// The focus is on [place], where the key that got there did nothing, and
    /// shows a ring only when a key moved it.
    void expectAt(WidgetTester tester, LogicalKeyboardKey? key, String place) {
      expect(stop(), place);
      expect(question, findsNothing);
      expect(_key('command-search'), findsNothing);
      expect(_key('task-card-new'), findsNothing);
      expect(shownRingCount(tester), key == null ? 0 : 1);
    }

    for (final key in keys) {
      final how = key == null ? 'the mouse' : '${key.debugName} held';

      testWidgets('Delete, $how', (tester) async {
        final c = await _open(tester);
        await _click(tester, _key('task-card-a'));
        await act(tester, key, _key('editor-delete'), answer: 'Delete task');
        expect(ids(c), ['b', 'c', 'ran']);
        expectAt(tester, key, 'new-task');

        // A new press is a press.
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(_key('task-card-new'), findsOneWidget);
      }, variant: windows);

      testWidgets('Discard of a new task, $how', (tester) async {
        await _open(tester);
        await _click(tester, _key('new-task'));
        await act(tester, key, _key('editor-secondary'));
        expectAt(tester, key, 'new-task');
      }, variant: windows);

      for (final (name, card, place) in [
        ('no task open', null, 'new-task'),
        ('the task open that goes', 'task-card-ran', 'new-task'),
        ('another task open', 'task-card-a', 'command-field'),
      ]) {
        testWidgets('Clear with $name, $how', (tester) async {
          final c = await _open(tester);
          await _click(tester, find.text('Completed'));
          if (card != null) await _click(tester, _key(card));
          await act(
            tester,
            key,
            find.widgetWithText(TextButton, 'Clear'),
            answer: 'Clear',
          );
          expect(ids(c), ['a', 'b', 'c']);
          expectAt(tester, key, place);
        }, variant: windows);
      }

      testWidgets('Create, $how', (tester) async {
        final c = await _open(tester);
        await _click(tester, _key('new-task'));
        await _click(tester, _key('command-field'));
        await tester.enterText(_key('command-search'), 'power on');
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        await act(tester, key, _key('editor-primary'));
        expect(ids(c), hasLength(5));
        expectAt(tester, key, 'command-field');
      }, variant: windows);
    }
  });

  /// The stops of the open tasks in the order of the list, which goes by the
  /// next run and so by the time of day: each card, then its Active switch.
  List<String> cards(ProviderContainer c) => [
    for (final t in orderTaskList(
      c.read(scheduledTasksProvider),
      DateTime.now(),
    ).open)
      for (var i = 0; i < 2; i++) 'task-card-${t.id}',
  ];

  for (final open in [false, true]) {
    testWidgets('Tab reaches New task and every card wherever the list is '
        'scrolled to, ${open ? 'a task open' : 'no task open'}', (
      tester,
    ) async {
      for (final scrolled in [0.0, 20.0, 150.0, 400.0, 900.0]) {
        for (final back in [false, true]) {
          final c = await _open(
            tester,
            size: const Size(800, 600),
            tasks: [for (var i = 10; i < 22; i++) _daily('$i', '$i:00')],
          );
          tester
              .state<ScrollableState>(
                find.descendant(
                  of: find.byType(ListView),
                  matching: find.byType(Scrollable),
                ),
              )
              .position
              .jumpTo(scrolled);
          await tester.pumpAndSettle();
          if (open) {
            await _click(tester, find.byType(TaskCard).hitTestable().first);
          }
          await _tabTo(tester, find.byTooltip('Close'));
          final stops = <String?>[];
          for (var i = 0; i < 80; i++) {
            if (back) {
              await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
            }
            await tester.sendKeyEvent(LogicalKeyboardKey.tab);
            if (back) {
              await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
            }
            await tester.pumpAndSettle();
            if (_focused(tester, find.byTooltip('Close'))) break;
            stops.add(stop());
          }
          final order = back ? stops.reversed.toList() : stops;
          final wanted = ['new-task', ...cards(c)];
          expect(
            order.take(wanted.length),
            wanted,
            reason: 'at $scrolled, back $back',
          );
          await tester.pumpWidget(const SizedBox());
        }
      }
    }, variant: windows);
  }

  for (final size in const [Size(1280, 900), Size(800, 600)]) {
    for (final picker in [false, true]) {
      testWidgets('Tab goes through the fields, the footer and the list, '
          '${size.width.round()} x ${size.height.round()}'
          '${picker ? ', the picker open' : ''}', (tester) async {
        final c = await _open(tester, size: size);
        await _click(tester, _key('task-card-b'));
        if (picker) await _click(tester, _key('command-field'));

        final forward = <String?>[stop()];
        while (forward.length < 60) {
          await tester.sendKeyEvent(LogicalKeyboardKey.tab);
          await tester.pumpAndSettle();
          if (stop() == forward.first) break;
          forward.add(stop());
        }
        final keys = forward.nonNulls.toList();
        expect(
          keys.sublist(keys.indexOf('target-all')),
          containsAllInOrder([
            'target-all',
            'repeat',
            'task-time',
            'editor-delete',
            'new-task',
            ...cards(c),
          ]),
        );
        for (final once in ['target-all', 'editor-delete', 'new-task']) {
          expect(keys.where((k) => k == once), hasLength(1), reason: once);
        }
        if (picker) {
          expect(keys.first, 'command-search');
          expect(
            keys.indexOf('command-support-switch'),
            lessThan(keys.indexOf('target-all')),
          );
        }

        // And back the same way.
        final back = <String?>[stop()];
        while (back.length < forward.length) {
          await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
          await tester.sendKeyEvent(LogicalKeyboardKey.tab);
          await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
          await tester.pumpAndSettle();
          back.add(stop());
        }
        expect(back, [forward.first, ...forward.skip(1).toList().reversed]);
      }, variant: windows);
    }
  }

  testWidgets('a card keeps the focus when the order of the list changes', (
    tester,
  ) async {
    final c = await _open(tester);
    final first = cards(c).first.substring('task-card-'.length);
    final last = cards(c).last;
    await _tabTo(tester, _key(last));
    // A paused task goes behind the active ones, whatever the time is.
    c.read(scheduledTasksProvider.notifier).toggleEnabled(first);
    await tester.pumpAndSettle();
    expect(cards(c).last, 'task-card-$first');
    expect(stop(), last);
  }, variant: windows);

  group('the footer of a task that stays open:', () {
    Future<void> change(WidgetTester tester) async {
      await _click(tester, _key('task-card-a'));
      await _click(tester, find.text('Weekly'));
    }

    Future<void> changeFinished(WidgetTester tester) async {
      await _click(tester, find.text('Completed'));
      await _click(tester, _key('task-card-ran'));
      await tester.ensureVisible(find.text('Daily'));
      await tester.pumpAndSettle();
      await _click(tester, find.text('Daily'));
    }

    /// Whether the editor has something to save, revert or schedule.
    bool pending(WidgetTester tester) =>
        tester.widget<ButtonStyleButton>(_key('editor-primary')).enabled;

    for (final (name, setUp, button) in [
      ('Save changes', change, 'editor-primary'),
      ('Revert', change, 'editor-secondary'),
      ('Schedule again', changeFinished, 'editor-primary'),
    ]) {
      for (final key in [LogicalKeyboardKey.enter, LogicalKeyboardKey.space]) {
        testWidgets('$name with ${key.debugName} held moves the focus to the '
            'command field', (tester) async {
          final c = await _open(tester);
          await setUp(tester);
          await _tabTo(tester, _key(button));
          await _hold(tester, key);
          expect(pending(tester), isFalse);
          expect(stop(), 'command-field');
          expect(shownRingCount(tester), 1);
          expect(_key('command-search'), findsNothing);
          expect(question, findsNothing);
          expect(ids(c), ['a', 'b', 'c', 'ran']);

          // One more press asks nothing about deleting.
          await tester.sendKeyEvent(key);
          await tester.pumpAndSettle();
          expect(question, findsNothing);
          expect(_key('command-search'), findsOneWidget);
        }, variant: windows);
      }

      testWidgets('a click on $name leaves the focus where it is', (
        tester,
      ) async {
        for (final place in ['task-card-b', 'command-field', 'editor-delete']) {
          await _open(tester);
          await setUp(tester);
          await _tabTo(tester, _key(place));
          expect(pending(tester), isTrue);
          await _click(tester, _key(button));
          expect(pending(tester), isFalse);
          expect(stop(), place);
          expect(shownRingCount(tester), 0);
          await tester.pumpWidget(const SizedBox());
        }
      }, variant: windows);

      testWidgets('a click on $name with the focus in a field below keeps it '
          'in the fields', (tester) async {
        await _open(tester);
        await setUp(tester);
        await _tabTo(tester, _key('target-all'));
        await _click(tester, _key(button));
        // Save keeps the fields; the other two build them anew.
        expect(stop(), name == 'Save changes' ? 'target-all' : 'command-field');
      }, variant: windows);
    }
  });
}
