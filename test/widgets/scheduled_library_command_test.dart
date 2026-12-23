import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/projector_group.dart';
import 'package:projector_grid/features/workspace/domain/scheduled_task.dart';
import 'package:projector_grid/features/workspace/presentation/providers/custom_commands_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/scheduled_tasks_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/app_dropdown.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/custom_tooltip.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/scheduled_tasks/command_picker.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/scheduled_tasks/command_picker_rail.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/scheduled_tasks/scheduled_tasks_dialog.dart';

import '../helpers/app_fonts.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/provider_harness.dart';
import '../helpers/test_config_dir.dart';

Finder _key(String k) => find.byKey(ValueKey(k));
Finder get _field => _key('command-field');
Finder get _search => _key('command-search');
Finder get _number => _key('task-number');
Finder get _primary => _key('editor-primary');

Finder _tile(String label) => find.descendant(
  of: find.byType(CommandPicker),
  matching: find.descendant(
    of: find.byType(InkWell),
    matching: find.text(label),
  ),
);

Finder _rail(String label) => find.descendant(
  of: find.byType(CommandPickerRail),
  matching: find.text(label),
);

/// Whether the keyboard focus is [finder]'s or in it.
bool _focused(WidgetTester tester, Finder finder) {
  final target = tester.element(finder);
  final context = FocusManager.instance.primaryFocus?.context;
  if (context == null) return false;
  if (context == target) return true;
  var inside = false;
  context.visitAncestorElements((e) => !(inside = e == target));
  return inside;
}

ScheduledTask _saved({
  String command = 'PON',
  String label = 'Power on',
  String? entry,
  String? option,
  num? value,
  List<String> groups = const [],
}) => ScheduledTask(
  id: 'a',
  name: '$label, 08:00',
  command: command,
  commandLabel: label,
  target: groups.isEmpty ? ScheduleTarget.all : ScheduleTarget.group,
  targetGroupIds: groups,
  scheduleType: ScheduleType.daily,
  timeOfDay: '08:00',
  entryId: entry,
  optionId: option,
  value: value,
);

Future<ProviderContainer> _open(
  WidgetTester tester, {
  List<ScheduledTask> tasks = const [],
  List<String> models = const ['PT-RQ35K', 'PT-RQ35K', 'PT-RZ970'],
  Size size = const Size(1280, 900),
  double textScale = 1,
  ThemeData? theme,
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
        theme: theme ?? AppTheme.darkTheme,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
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
  final ws = c.read(workspaceProvider.notifier);
  ws.setGroups(const [
    ProjectorGroup(id: 'g1', name: 'Stage', color: 0xFF3B82F6),
    ProjectorGroup(id: 'g2', name: 'Wall', color: 0xFFF97316),
  ]);
  ws.setNodes([
    for (final (i, model) in models.indexed)
      node(
        '${i + 1}',
        groupId: model == 'PT-RZ970' ? 'g2' : 'g1',
      ).copyWith(name: model),
  ]);
  c.read(scheduledTasksProvider.notifier).loadTasks(tasks);
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return c;
}

Future<void> _click(WidgetTester tester, Finder f) async {
  await tester.tap(f, kind: PointerDeviceKind.mouse);
  await tester.pumpAndSettle();
}

Future<void> _press(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pumpAndSettle();
}

Future<void> _searchFor(WidgetTester tester, String query) async {
  await tester.enterText(_search, query);
  await tester.pumpAndSettle();
}

/// The tiles of the picker in the order they stand.
List<String> _tiles(WidgetTester tester) => [
  for (final e
      in find.descendant(of: _grid, matching: find.byType(InkWell)).evaluate())
    _tileName(e.widget),
];

/// The names of the tiles that wear the keyboard's border.
List<String> _lit(WidgetTester tester) {
  final outline = Theme.of(tester.element(_grid)).colorScheme.outline;
  return [
    for (final e
        in find
            .descendant(of: _grid, matching: find.byType(InkWell))
            .evaluate())
      if ((e.widget as InkWell).child
          case Container(
            foregroundDecoration: BoxDecoration(border: Border(:final top)),
          )
          when top.color == outline)
        _tileName(e.widget),
  ];
}

Finder get _grid => find
    .ancestor(
      of: find.descendant(
        of: find.byType(CommandPicker),
        matching: find.byType(Wrap),
      ),
      matching: find.byType(SingleChildScrollView),
    )
    .first;

String _tileName(Widget tile) {
  final row = ((tile as InkWell).child! as Container).child! as Row;
  final name = row.children.whereType<Expanded>().single.child as Text;
  return name.data!;
}

/// Opens the picker, finds [name] and picks it, with the mouse or by keys.
Future<void> _pick(
  WidgetTester tester,
  String name, {
  bool keys = false,
}) async {
  await tester.ensureVisible(_field);
  await tester.pumpAndSettle();
  await _click(tester, _field);
  await _searchFor(tester, name.toLowerCase());
  if (!keys) return _click(tester, _tile(name));
  await _press(tester, LogicalKeyboardKey.enter);
}

void main() {
  useTempConfigDir();
  setUpAll(loadAppFonts);
  final windows = TargetPlatformVariant.only(TargetPlatform.windows);

  /// What a task can be picked as, and where the focus is after it.
  final kinds = <(String name, Finder focus)>[
    ('Picture mode', _key('task-value')),
    ('Freeze', _key('task-on-off')),
    ('Contrast', _number),
    ('Status screen', _field),
  ];

  group('a pick', () {
    for (final keys in [false, true]) {
      testWidgets('${keys ? 'by keyboard' : 'by mouse'} moves the focus to '
          'what the command is set with', (tester) async {
        await _open(tester);
        await _click(tester, _key('new-task'));
        for (final (name, focus) in kinds) {
          await _pick(tester, name, keys: keys);
          expect(find.byType(CommandPicker), findsNothing, reason: name);
          expect(
            find.descendant(of: _field, matching: find.text(name)),
            findsOneWidget,
          );
          expect(_focused(tester, focus), isTrue, reason: name);
        }
      }, variant: windows);
    }

    testWidgets('of another command starts with nothing set', (tester) async {
      await _open(tester);
      await _click(tester, _key('new-task'));
      await _pick(tester, 'Contrast');
      await tester.enterText(_number, '40');
      await _pick(tester, 'Brightness');
      expect(tester.widget<TextField>(_number).controller!.text, isEmpty);
      expect(find.text('Enter a number from 1 to 63'), findsNothing);
    }, variant: windows);

    testWidgets('of a second click of a double click does nothing more', (
      tester,
    ) async {
      final c = await _open(tester);
      await _click(tester, _key('new-task'));
      await _click(tester, _field);
      final at = tester.getCenter(_tile('On'));
      await tester.tapAt(at, kind: PointerDeviceKind.mouse);
      await tester.pump(const Duration(milliseconds: 60));
      await tester.tapAt(at, kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(find.byType(CommandPicker), findsNothing);
      expect(
        find.descendant(of: _field, matching: find.text('Power on')),
        findsOneWidget,
      );
      expect(c.read(scheduledTasksProvider), isEmpty);
    }, variant: windows);
  });

  group('the search', () {
    Future<void> openPicker(WidgetTester tester) async {
      await _open(tester);
      await _click(tester, _key('new-task'));
      await _click(tester, _field);
    }

    Finder picked(String name) =>
        find.descendant(of: _field, matching: find.text(name));

    testWidgets('lights the best match, leaves the tiles in their order, and '
        'Enter picks it', (tester) async {
      await openPicker(tester);
      await _searchFor(tester, ' Picture MODE ');
      expect(
        _tiles(tester),
        containsAllInOrder(['Digital Link mode', 'Picture mode']),
      );
      expect(_lit(tester), ['Picture mode']);
      await _press(tester, LogicalKeyboardKey.enter);
      expect(picked('Picture mode'), findsOneWidget);
    }, variant: windows);

    testWidgets('lights the first tile when no name starts with it', (
      tester,
    ) async {
      await openPicker(tester);
      expect(_lit(tester), ['On']);
      await _searchFor(tester, 'mode picture');
      final first = _tiles(tester).first;
      expect(_lit(tester), [first]);
      await _press(tester, LogicalKeyboardKey.enter);
      expect(picked(first), findsOneWidget);
    }, variant: windows);

    testWidgets('has the lit tile clear of the fades with the next frame, and '
        'is back at the top when it is the first', (tester) async {
      await openPicker(tester);
      final position = tester
          .widget<SingleChildScrollView>(_grid)
          .controller!
          .position;
      // Names far down a long list.
      for (final (query, name) in [
        ('m', 'Menu mode'),
        ('w', 'Warning message'),
      ]) {
        await tester.enterText(_search, query);
        await tester.pump();
        expect(_lit(tester), [name]);
        expect(position.pixels, greaterThan(0));
        final view = tester.getRect(_grid);
        final tile = tester.getRect(
          find.ancestor(of: _tile(name), matching: find.byType(InkWell)),
        );
        expect(tile.top, greaterThanOrEqualTo(view.top + 24));
        expect(tile.bottom, lessThanOrEqualTo(view.bottom - 24));
      }
      await _searchFor(tester, '');
      expect(position.pixels, 0);
      expect(_lit(tester), ['On']);
    }, variant: windows);

    testWidgets('the arrows move on from the best match and then decide', (
      tester,
    ) async {
      await openPicker(tester);
      await _searchFor(tester, 'w');
      final tiles = _tiles(tester);
      expect(_lit(tester), ['Warning message']);
      await _press(tester, LogicalKeyboardKey.arrowUp);
      final up = _lit(tester).single;
      expect(
        tiles.indexOf('Warning message') - tiles.indexOf(up),
        inInclusiveRange(1, 2),
      );
      await _press(tester, LogicalKeyboardKey.enter);
      expect(picked(up), findsOneWidget);
    }, variant: windows);

    testWidgets('left and right stay in the text until up or down is used', (
      tester,
    ) async {
      await openPicker(tester);
      await _searchFor(tester, 'hdmi');
      final text = tester.widget<TextField>(_search).controller!;
      expect(text.selection.baseOffset, 4);
      await _press(tester, LogicalKeyboardKey.arrowLeft);
      expect(text.selection.baseOffset, 3);
      expect(_lit(tester), ['HDMI 1']);
      await _press(tester, LogicalKeyboardKey.arrowUp);
      await _press(tester, LogicalKeyboardKey.arrowRight);
      expect(text.selection.baseOffset, 3);
      expect(_lit(tester), ['HDMI 2']);
    }, variant: windows);

    for (final scale in [1.0, 1.3]) {
      testWidgets('800 x 600, text $scale: the lit tile is in view in the '
          'editor by arrows, by a search and on opening', (tester) async {
        await _open(tester, size: const Size(800, 600), textScale: scale);
        await _click(tester, _key('new-task'));
        await _click(tester, _field);

        void expectInView(String reason, [String? selected]) {
          // The task's own command wears the selected border, not the lit one.
          final name = selected ?? _lit(tester).single;
          final tile = find.ancestor(
            of: _tile(name),
            matching: find.byType(InkWell),
          );
          expect(tile.hitTestable(), findsOneWidget, reason: '$reason: $name');
          final box = tester.getRect(tile);
          final editor = tester.getRect(
            find
                .ancestor(
                  of: find.byType(CommandPicker),
                  matching: find.byType(Scrollable),
                )
                .first,
          );
          final list = tester.getRect(_grid);
          for (final view in [editor, list]) {
            expect(box.top, greaterThanOrEqualTo(view.top), reason: reason);
            expect(box.bottom, lessThanOrEqualTo(view.bottom), reason: reason);
          }
        }

        expectInView('opened');
        for (final key in [
          LogicalKeyboardKey.arrowDown,
          LogicalKeyboardKey.arrowUp,
        ]) {
          for (var i = 0; i < 12; i++) {
            await _press(tester, key);
            expectInView('${key.keyLabel} $i');
          }
        }
        for (final query in ['w', 'on', 'm', 'mode picture', '', 'w']) {
          await _searchFor(tester, query);
          expectInView('"$query"');
        }
        await _press(tester, LogicalKeyboardKey.enter);
        // Opened on what is picked, far down the list.
        await tester.ensureVisible(_field);
        await tester.pumpAndSettle();
        await _click(tester, _field);
        expectInView('opened on the pick', 'Warning message');
      }, variant: windows);
    }

    testWidgets('a category lights the best match in it', (tester) async {
      await openPicker(tester);
      await _searchFor(tester, 'picture mode');
      await _click(tester, _rail('Input and Signal'));
      expect(_lit(tester), [_tiles(tester).first]);
      await _click(tester, _rail('Picture'));
      expect(_lit(tester), ['Picture mode']);
    }, variant: windows);
  });

  testWidgets('a screen reader hears the name of the support switch and of - '
      'and +', (tester) async {
    final semantics = tester.ensureSemantics();
    await _open(tester);
    await _click(tester, _key('new-task'));
    await _click(tester, _field);
    expect(
      tester.getSemantics(_key('command-support-switch')),
      isSemantics(
        label: 'Show only commands my projectors support',
        hasToggledState: true,
        isToggled: true,
        hasTapAction: true,
      ),
    );
    await _searchFor(tester, 'contrast');
    await _press(tester, LogicalKeyboardKey.enter);
    for (final (button, name) in [
      ('minus', 'Contrast: Decrease'),
      ('plus', 'Contrast: Increase'),
    ]) {
      expect(
        tester.getSemantics(
          find.descendant(
            of: _key('task-number-$button'),
            matching: find.byType(IconButton),
          ),
        ),
        isSemantics(label: name, isButton: true, hasTapAction: true),
      );
    }
    semantics.dispose();
  }, variant: windows);

  group('projectors that change under the open picker', () {
    late ProviderContainer c;
    void models(List<String> models) =>
        c.read(workspaceProvider.notifier).setNodes([
          for (final (i, model) in models.indexed)
            node('${i + 1}').copyWith(name: model),
        ]);

    for (final (what, before, after) in [
      ('added', ['PT-RZ970'], ['PT-RZ970', 'PT-RQ35K']),
      ('removed', ['PT-RZ970', 'PT-RQ35K'], ['PT-RZ970']),
      ('read as another model', ['Projector'], ['PT-RZ970']),
    ]) {
      for (final query in ['', 'mode']) {
        testWidgets('$what, search "$query": the lit tile stays lit and in '
            'view, and Enter picks it', (tester) async {
          c = await _open(tester, models: before);
          await _click(tester, _key('new-task'));
          await _click(tester, _field);
          await _searchFor(tester, query);
          for (var i = 0; i < 5; i++) {
            await _press(tester, LogicalKeyboardKey.arrowDown);
          }
          // One that both lists have.
          models(after);
          await tester.pumpAndSettle();
          final both = _tiles(tester).toSet();
          final tiles = _tiles(tester);
          models(before);
          await tester.pumpAndSettle();
          while (!both.contains(_lit(tester).single)) {
            await _press(tester, LogicalKeyboardKey.arrowDown);
          }
          final lit = _lit(tester).single;
          final was = _tiles(tester);
          models(after);
          await tester.pumpAndSettle();
          expect(_tiles(tester), tiles);
          expect(tiles, isNot(was));
          expect(_lit(tester), [lit]);
          expect(_tile(lit).hitTestable(), findsOneWidget);
          await _press(tester, LogicalKeyboardKey.enter);
          expect(
            find.descendant(of: _field, matching: find.text(lit)),
            findsOneWidget,
          );
        }, variant: windows);
      }
    }

    testWidgets('the best match stays lit too, and Left still moves in the '
        'text', (tester) async {
      // Hidden for the first projector, `Lens memory load` is an earlier
      // match than what is lit.
      c = await _open(tester, models: ['PT-RZ970']);
      await _click(tester, _key('new-task'));
      await _click(tester, _field);
      await _searchFor(tester, 'lens');
      final lit = _lit(tester).single;
      expect(lit, isNot('Lens memory load'));
      models(['PT-RZ970', 'PT-RQ35K']);
      await tester.pumpAndSettle();
      expect(_tiles(tester), contains('Lens memory load'));
      expect(_lit(tester), [lit]);
      final text = tester.widget<TextField>(_search).controller!;
      await _press(tester, LogicalKeyboardKey.arrowLeft);
      expect(text.selection.baseOffset, 3);
      expect(_lit(tester), [lit]);
      // Typing on looks for the best match again.
      await _searchFor(tester, 'lens m');
      expect(_lit(tester), ['Lens memory load']);
    }, variant: windows);

    testWidgets('a lit tile that leaves gives the light to the best match, '
        'and an Enter held since before picks nothing', (tester) async {
      c = await _open(tester, models: ['PT-RZ970', 'PT-RQ35K']);
      await _click(tester, _key('new-task'));
      await _click(tester, _field);
      await _press(tester, LogicalKeyboardKey.escape);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      await _searchFor(tester, 'lens');
      while (_lit(tester).single != 'Lens memory load') {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pumpAndSettle();
      }
      models(['PT-RZ970']);
      await tester.pumpAndSettle();
      expect(_tiles(tester), isNot(contains('Lens memory load')));
      final best = _lit(tester).single;
      expect(best, startsWith('Lens'));
      for (var i = 0; i < 3; i++) {
        await tester.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
      }
      expect(find.byType(CommandPicker), findsOneWidget);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
      // It does not come back to it by itself.
      models(['PT-RZ970', 'PT-RQ35K']);
      await tester.pumpAndSettle();
      expect(_lit(tester), [best]);
    }, variant: windows);
  });

  group('held keys', () {
    testWidgets('the Enter that opens the picker picks nothing', (
      tester,
    ) async {
      await _open(tester);
      await _click(tester, _key('new-task'));
      // Focus on the field without opening it.
      await _click(tester, _field);
      await _press(tester, LogicalKeyboardKey.escape);
      expect(_focused(tester, _field), isTrue);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      for (var i = 0; i < 5; i++) {
        await tester.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
      }
      expect(find.byType(CommandPicker), findsOneWidget);
      expect(find.text('Select command'), findsOneWidget);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
      expect(_focused(tester, _search), isTrue);
    }, variant: windows);

    for (final (name, _) in kinds) {
      testWidgets('the Enter that picks $name neither sets it, opens a list '
          'nor creates the task', (tester) async {
        final c = await _open(tester);
        await _click(tester, _key('new-task'));
        await _click(tester, _field);
        await _searchFor(tester, name.toLowerCase());
        await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        for (var i = 0; i < 5; i++) {
          await tester.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
          await tester.pumpAndSettle();
        }
        await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(find.byType(CommandPicker), findsNothing);
        expect(find.text('Dynamic'), findsNothing, reason: 'the list');
        expect(c.read(scheduledTasksProvider), isEmpty);
        // Nothing was set: a save asks for the value.
        await _click(tester, _primary);
        expect(
          c.read(scheduledTasksProvider),
          name == 'Status screen' ? hasLength(1) : isEmpty,
        );
      }, variant: windows);
    }

    testWidgets('the Escape that closes the picker leaves the dialog open', (
      tester,
    ) async {
      await _open(tester);
      await _click(tester, _key('new-task'));
      await _click(tester, _field);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      for (var i = 0; i < 5; i++) {
        await tester.sendKeyRepeatEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
      }
      await tester.sendKeyUpEvent(LogicalKeyboardKey.escape);
      expect(find.byType(CommandPicker), findsNothing);
      expect(find.byType(ScheduledTasksDialog), findsOneWidget);
      expect(_focused(tester, _field), isTrue);
    }, variant: windows);
  });

  group('the number', () {
    Future<void> contrast(WidgetTester tester) async {
      await _open(tester);
      await _click(tester, _key('new-task'));
      await _pick(tester, 'Contrast');
    }

    String text(WidgetTester tester) =>
        tester.widget<TextField>(_number).controller!.text;

    testWidgets('Enter holds it to the range, keeps the focus and creates '
        'nothing', (tester) async {
      final c = await _open(tester);
      await _click(tester, _key('new-task'));
      await _pick(tester, 'Contrast');
      await tester.enterText(_number, '99');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(text(tester), '63');
      expect(_focused(tester, _number), isTrue);
      await _press(tester, LogicalKeyboardKey.enter);
      expect(c.read(scheduledTasksProvider), isEmpty);
      await _click(tester, _primary);
      expect(c.read(scheduledTasksProvider).single.command, 'VCN:063');
    }, variant: windows);

    testWidgets('- and + and the arrows step it, from the start number on', (
      tester,
    ) async {
      await contrast(tester);
      await _click(tester, _key('task-number-plus'));
      final start = int.parse(text(tester));
      await _press(tester, LogicalKeyboardKey.arrowUp);
      expect(text(tester), '${start + 1}');
      await _click(tester, _key('task-number-minus'));
      await _press(tester, LogicalKeyboardKey.arrowDown);
      expect(text(tester), '${start - 1}');
      expect(_focused(tester, _number), isTrue, reason: 'never left');
    }, variant: windows);

    testWidgets('Escape brings the number back, a second one closes', (
      tester,
    ) async {
      await _open(
        tester,
        tasks: [
          _saved(
            command: 'VCN:040',
            label: 'Contrast: 40',
            entry: 'contrast',
            value: 40,
          ),
        ],
      );
      await _click(tester, _key('task-card-a'));
      await _click(tester, _number);
      await tester.enterText(_number, '12');
      await tester.pumpAndSettle();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.escape);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(text(tester), '40');
      expect(find.byType(ScheduledTasksDialog), findsOneWidget);
      await _press(tester, LogicalKeyboardKey.escape);
      expect(find.byType(ScheduledTasksDialog), findsNothing);
    }, variant: windows);

    testWidgets('a held - stops at the limit with the focus in the field', (
      tester,
    ) async {
      await _open(tester);
      await _click(tester, _key('new-task'));
      await _pick(tester, 'Contrast');
      await tester.enterText(_number, '3');
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pumpAndSettle();
      expect(_focused(tester, _key('task-number-minus')), isTrue);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 600));
        await tester.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
      }
      await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(text(tester), '1');
      expect(_focused(tester, _number), isTrue);
    }, variant: windows);

    testWidgets('an emptied field is a missing number', (tester) async {
      final c = await _open(tester);
      await _click(tester, _key('new-task'));
      await _pick(tester, 'Contrast');
      await tester.enterText(_number, '40');
      await tester.enterText(_number, '');
      await _click(tester, _primary);
      expect(find.text('Enter a number from 1 to 63'), findsNWidgets(2));
      expect(c.read(scheduledTasksProvider), isEmpty);
    }, variant: windows);
  });

  group('On / Off and a choice', () {
    testWidgets('On / Off is set by keys and creates the task only from its '
        'button', (tester) async {
      final c = await _open(tester);
      await _click(tester, _key('new-task'));
      await _pick(tester, 'Freeze', keys: true);
      await _press(tester, LogicalKeyboardKey.enter);
      expect(c.read(scheduledTasksProvider), isEmpty);
      await _click(tester, _primary);
      final task = c.read(scheduledTasksProvider).single;
      expect((task.entryId, task.optionId), ('freeze', 'on'));
      expect(task.commandLabel, 'Freeze: On');
    }, variant: windows);

    testWidgets('Escape in the open list closes the list only and leaves '
        'nothing picked', (tester) async {
      await _open(tester);
      await _click(tester, _key('new-task'));
      await _pick(tester, 'Picture mode', keys: true);
      await _press(tester, LogicalKeyboardKey.enter);
      expect(find.text('Cinema').hitTestable(), findsOneWidget);
      await _press(tester, LogicalKeyboardKey.arrowDown);
      await _press(tester, LogicalKeyboardKey.escape);
      expect(find.byType(ScheduledTasksDialog), findsOneWidget);
      expect(
        tester
            .widget<TextField>(
              find.descendant(
                of: _key('task-option'),
                matching: find.byType(TextField),
              ),
            )
            .controller!
            .text,
        isEmpty,
      );
      expect(find.text('Select option'), findsOneWidget);
    }, variant: windows);

    testWidgets('an option is picked and saved', (tester) async {
      final c = await _open(tester);
      await _click(tester, _key('new-task'));
      await _pick(tester, 'Picture mode');
      await _click(tester, _key('task-option'));
      await _click(tester, find.text('Cinema').hitTestable());
      await _click(tester, _primary);
      final task = c.read(scheduledTasksProvider).single;
      expect((task.entryId, task.optionId), ('picture-mode', 'cinema'));
      expect(task.command, 'VPM:CIN');
      expect(find.text('Picture mode: Cinema, All projectors'), findsOneWidget);
    }, variant: windows);

    testWidgets('only options the target takes are listed', (tester) async {
      await _open(tester);
      await _click(tester, _key('new-task'));
      await _pick(tester, 'Picture mode');
      List<String> listed() => [
        for (final i
            in tester.widget<AppDropdown<String>>(_key('task-option')).items)
          i.label,
      ];
      expect(listed(), contains('Rec.709'));
      await _click(tester, _key('target-groups'));
      await _click(tester, _key('target-group-g1'));
      expect(listed(), isNot(contains('Rec.709')));
      expect(listed(), contains('Cinema'));
    }, variant: windows);
  });

  group('the lines', () {
    testWidgets('amber follows the target and the project, with the skipped '
        'projectors in its tooltip', (tester) async {
      final c = await _open(
        tester,
        tasks: [
          _saved(
            command: 'VXX:QPDI1=+00001',
            label: 'Quad Pixel Drive: On',
            entry: 'quad-pixel-drive',
            option: 'on',
          ),
        ],
      );
      await _click(tester, _key('task-card-a'));
      final line = find.text('Not supported by 1 of 3 projectors');
      expect(line, findsOneWidget);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.moveTo(tester.getCenter(line));
      await tester.pumpAndSettle(const Duration(seconds: 1));
      expect(find.textContaining('10.0.0.3'), findsOneWidget);
      await mouse.moveTo(Offset.zero);
      await tester.pumpAndSettle(const Duration(seconds: 1));

      await _click(tester, _key('target-groups'));
      await _click(tester, _key('target-group-g1'));
      expect(find.textContaining('Not supported'), findsNothing);
      await _click(tester, _key('target-group-g2'));
      expect(line, findsOneWidget);

      final ws = c.read(workspaceProvider.notifier);
      ws.setNodes([
        for (final n in c.read(workspaceProvider)) n.copyWith(name: 'PT-RQ35K'),
      ]);
      await tester.pumpAndSettle();
      expect(find.textContaining('Not supported'), findsNothing);
    }, variant: windows);

    testWidgets('red says the task runs without asking', (tester) async {
      await _open(tester);
      await _click(tester, _key('new-task'));
      await _pick(tester, 'Projection method');
      const risk =
          'Runs without asking. The picture flips on the projectors until it '
          'is set back.';
      expect(find.text(risk), findsOneWidget);
      // A missing value takes its place until it is picked.
      await _click(tester, _primary);
      expect(find.text(risk), findsNothing);
      expect(find.text('Select an option'), findsNWidgets(2));
      await _click(tester, _key('task-option'));
      await _click(tester, find.text('Rear, ceiling').hitTestable());
      expect(find.text(risk), findsOneWidget);
      expect(find.text('Select an option'), findsNothing);
    }, variant: windows);
  });

  for (final (name, size, scale) in [
    ('1280 x 900', const Size(1280, 900), 1.0),
    ('1280 x 900 at text 1.3', const Size(1280, 900), 1.3),
  ]) {
    testWidgets('Target and When keep their place for every kind, line and '
        'error, $name', (tester) async {
      await _open(tester, size: size, textScale: scale);
      await _click(tester, _key('new-task'));
      // Large text makes the editor scroll, so there the places are counted
      // from the command field.
      List<Rect> now() {
        final origin = scale == 1 ? Offset.zero : tester.getTopLeft(_field);
        return [
          for (final k in ['target-all', 'task-time'])
            tester.getRect(_key(k)).shift(-origin),
        ];
      }

      final places = now();
      void expectStill(String at) {
        expect(tester.takeException(), isNull, reason: at);
        for (final (i, place) in now().indexed) {
          expect(place.top, closeTo(places[i].top, 0.01), reason: at);
          expect(place.left, places[i].left, reason: at);
          expect(place.size, places[i].size, reason: at);
        }
      }

      // Nothing picked, after a save was tried: errors show from here on.
      await _click(tester, _primary);
      expectStill('no command');
      for (final command in [
        'Picture mode',
        'Freeze',
        'Contrast',
        'Status screen',
        'Quad Pixel Drive',
        'Projection method',
        'Lens memory save',
      ]) {
        await _pick(tester, command);
        expectStill(command);
      }
      await _click(tester, _field);
      await tester.ensureVisible(find.text('Enter a command string'));
      await tester.pumpAndSettle();
      await _click(tester, find.text('Enter a command string'));
      await tester.ensureVisible(_field);
      await tester.pumpAndSettle();
      expect(find.text('Name is required'), findsWidgets);
      expectStill('a typed command');
    }, variant: windows);
  }

  group('the switch', () {
    const models = ['PT-RQ35K'];

    testWidgets('an empty category says how many are hidden; Show all lists '
        'them with a mark, and they can be picked', (tester) async {
      await _open(tester, models: models);
      await _click(tester, _key('new-task'));
      await _click(tester, _field);
      // The rail alone: with the editor scrolled too, the lit tile could be
      // out of view, and showing it moves the picker.
      await tester.drag(find.byType(CommandPickerRail), const Offset(0, -300));
      await tester.pumpAndSettle();
      final place = tester.getRect(_rail('Audio'));
      await _click(tester, _rail('Audio'));
      expect(
        find.text('6 hidden: no projector in this project supports them'),
        findsOneWidget,
      );
      await _click(tester, _key('command-show-all'));
      expect(tester.getRect(_rail('Audio')), place);
      expect(_focused(tester, _search), isTrue);
      expect(
        find.descendant(
          of: find.byType(CommandPicker),
          matching: find.byIcon(Icons.warning_amber_rounded),
        ),
        findsNWidgets(6),
      );
      await tester.ensureVisible(_tile('Audio mute'));
      await tester.pumpAndSettle();
      await _click(tester, _tile('Audio mute'));
      expect(find.text('Not supported by the projector'), findsOneWidget);
      // The switch stays as it was left.
      await _click(tester, _field);
      expect(
        tester.widget<Switch>(_key('command-support-switch')).value,
        isFalse,
      );
    }, variant: windows);

    testWidgets('built-in and custom commands stay', (tester) async {
      final c = await _open(tester, models: models);
      c.read(customCommandsProvider.notifier).add('House look', 'VXX:DCNI0=1');
      await _click(tester, _key('new-task'));
      await _click(tester, _field);
      await _searchFor(tester, 'house');
      expect(_tile('House look'), findsOneWidget);
      await _searchFor(tester, 'computer 2');
      expect(_tile('Computer 2'), findsOneWidget);
    }, variant: windows);

    testWidgets('the two steps are not offered, and a search says nothing is '
        'found', (tester) async {
      await _open(tester, models: models);
      await _click(tester, _key('new-task'));
      await _click(tester, _field);
      await _searchFor(tester, 'periphery focus');
      expect(find.text('No commands match'), findsOneWidget);
      expect(_key('command-show-all'), findsNothing);
    }, variant: windows);
  });

  group('names', () {
    const long = 'Backup automatic switching';
    ScheduledTask task(List<String> groups) => _saved(
      command: 'VXX:BACI3=+00001',
      label: '$long: On',
      entry: 'backup-auto-switch',
      option: 'on',
      groups: groups,
    );

    testWidgets('a cut card keeps the value whole and says all of it in a '
        'tooltip', (tester) async {
      await _open(
        tester,
        tasks: [
          task(['g1', 'g2']),
        ],
      );
      final card = _key('task-card-a');
      final value = find.descendant(of: card, matching: find.text(': On'));
      expect(value, findsOneWidget);
      final paragraph = tester.renderObject<RenderParagraph>(value);
      expect(paragraph.didExceedMaxLines, isFalse);
      final tooltip = tester.widget<CustomTooltip>(
        find.ancestor(of: value, matching: find.byType(CustomTooltip)).first,
      );
      expect(tooltip.enabled, isTrue);
      expect(tooltip.message, '$long: On');
    }, variant: windows);

    testWidgets('the header cuts the name and keeps the value and target', (
      tester,
    ) async {
      await _open(tester, tasks: [task([])], size: const Size(800, 600));
      await _click(tester, _key('task-card-a'));
      final title = _key('editor-title');
      expect(
        find.descendant(of: title, matching: find.text(long)),
        findsOneWidget,
      );
      final tail = find.descendant(
        of: title,
        matching: find.text(': On, All projectors'),
      );
      expect(
        tester.renderObject<RenderParagraph>(tail).didExceedMaxLines,
        isFalse,
      );
    }, variant: windows);
  });

  for (final theme in [AppTheme.darkTheme, AppTheme.lightTheme]) {
    testWidgets('800 x 600 at text 1.3, every state fits '
        '(${theme.brightness.name})', (tester) async {
      await _open(
        tester,
        size: const Size(800, 600),
        textScale: 1.3,
        theme: theme,
      );
      await _click(tester, _key('new-task'));
      await _click(tester, _primary);
      expect(tester.takeException(), isNull);
      for (final (name, query) in [
        ('Picture mode', 'picture mode'),
        ('Freeze', 'freeze'),
        ('Contrast', 'contrast'),
        ('HDR HLG system gamma', 'hlg system'),
        ('Lens memory save', 'lens memory save'),
        ('Status screen', 'status screen'),
      ]) {
        await tester.ensureVisible(_field);
        await tester.pumpAndSettle();
        await _click(tester, _field);
        expect(tester.takeException(), isNull, reason: 'picker before $name');
        await _searchFor(tester, query);
        await _press(tester, LogicalKeyboardKey.enter);
        expect(tester.takeException(), isNull, reason: name);
        expect(
          find.descendant(of: _field, matching: find.text(name)),
          findsOneWidget,
        );
      }
      // The switch has a line of its own there.
      await tester.ensureVisible(_field);
      await tester.pumpAndSettle();
      await _click(tester, _field);
      await tester.ensureVisible(_key('command-support-switch'));
      await tester.pumpAndSettle();
      expect(
        tester.getRect(_key('command-support-switch')).top,
        greaterThan(tester.getRect(find.text('Enter a command string')).bottom),
      );
      expect(tester.takeException(), isNull);
    }, variant: windows);
  }

  testWidgets('a task with an entry this version does not know shows its saved '
      'name with nothing to set, and is saved as it was', (tester) async {
    final saved = _saved(
      command: 'VXX:NEWI1=+00001',
      label: 'New look: Bright',
      entry: 'from-the-future',
      option: 'bright',
    );
    final c = await _open(tester, tasks: [saved]);
    await _click(tester, _key('task-card-a'));
    expect(
      find.descendant(of: _field, matching: find.text('New look: Bright')),
      findsOneWidget,
    );
    expect(_key('task-nothing-to-set'), findsOneWidget);
    expect(find.textContaining('Not supported'), findsNothing);
    await _click(tester, _key('target-groups'));
    await _click(tester, _key('target-group-g1'));
    await _click(tester, _primary);
    final task = c.read(scheduledTasksProvider).single;
    expect(
      task,
      saved.copyWith(target: ScheduleTarget.group, targetGroupIds: ['g1']),
    );
  }, variant: windows);
}
