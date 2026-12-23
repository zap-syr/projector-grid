import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/command_library/library_catalog.dart';
import 'package:projector_grid/features/workspace/domain/command_library/library_entry.dart';
import 'package:projector_grid/features/workspace/domain/panel_send.dart';
import 'package:projector_grid/features/workspace/domain/projector_group.dart';
import 'package:projector_grid/features/workspace/domain/scheduled_commands.dart';
import 'package:projector_grid/features/workspace/domain/scheduled_task.dart';
import 'package:projector_grid/features/workspace/domain/scheduled_task_command.dart';
import 'package:projector_grid/features/workspace/domain/task_draft.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/custom_tooltip.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/scheduled_tasks/target_chip.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/scheduled_tasks/task_card.dart';

import '../helpers/app_fonts.dart';

/// The width of a card in the list of the full-size dialog, and in the list
/// of a small window.
const _normal = 316.0;
const _small = 266.0;

const _groups = [
  ProjectorGroup(id: 'g1', name: 'Stage', color: 0xFF3B82F6),
  ProjectorGroup(id: 'g2', name: 'Wall', color: 0xFFF97316),
  ProjectorGroup(
    id: 'long',
    name: 'Balcony, left and right side',
    color: 0xFF0F766E,
  ),
];

/// A task for every value of every Library entry, the numbers at both ends.
List<ScheduledTask> _allValues() => [
  for (final e in kLibraryCatalog)
    for (final (option, number) in switch (e.kind) {
      final ChoiceKind kind => [for (final o in kind.options) (o.id, null)],
      ToggleKind() => const [(kToggleOn, null), (kToggleOff, null)],
      final ValueKind kind => [(null, kind.min), (null, kind.max)],
      ActionKind() || StepKind() => const <(String?, int?)>[],
    })
      _task(e.id, option: option, number: number),
];

ScheduledTask _task(
  String entry, {
  String? option,
  int? number,
  List<String> groups = const [],
}) => TaskDraft(
  command: ScheduledCommand.library(libraryEntryById(entry)!),
  optionId: option,
  number: number,
  target: groups.isEmpty ? ScheduleTarget.all : ScheduleTarget.group,
  groupIds: groups.toSet(),
).toTask(id: entry, groups: _groups);

void main() {
  setUpAll(loadAppFonts);

  Future<void> pump(
    WidgetTester tester,
    ScheduledTask task, {
    double width = _normal,
    double textScale = 1,
  }) => tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.darkTheme,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: width,
            child: TaskCard(
              task: task,
              groups: _groups,
              now: DateTime(2026, 3, 10),
              selected: false,
              onTap: () {},
              onToggle: (_) {},
            ),
          ),
        ),
      ),
    ),
  );

  /// Whether the card shows the whole value of [task].
  bool whole(WidgetTester tester, ScheduledTask task) {
    final (:name, :value) = taskCommandName(task);
    final line = find.text('$name: $value');
    final text = line.evaluate().isEmpty ? find.text(': $value') : line;
    return !tester.renderObject<RenderParagraph>(text).didExceedMaxLines;
  }

  testWidgets('every Library value is whole beside every target in the normal '
      'window, in a card of one height', (tester) async {
    final cut = <String>{};
    final sizes = <Size>{};
    for (final task in _allValues()) {
      for (final groups in [
        <String>[],
        ['g1'],
        ['g1', 'g2'],
        ['long'],
      ]) {
        final aimed = task.copyWith(
          target: groups.isEmpty ? ScheduleTarget.all : ScheduleTarget.group,
          targetGroupIds: groups,
        );
        await pump(tester, aimed);
        expect(tester.takeException(), isNull, reason: task.commandLabel);
        if (!whole(tester, aimed)) cut.add('${task.commandLabel} $groups');
        sizes.add(tester.getSize(find.byType(TaskCard)));
      }
    }
    expect(cut, isEmpty);
    expect(sizes, hasLength(1));
  });

  testWidgets('the target gives way only to a value that needs its room', (
    tester,
  ) async {
    await pump(tester, _task('picture-mode', option: 'cinema'));
    final full = tester.getSize(find.byType(TargetChip)).width;
    bool targetCut() => tester
        .renderObject<RenderParagraph>(find.text('All projectors'))
        .didExceedMaxLines;
    expect(targetCut(), isFalse);

    await pump(tester, _task('backup-auto-switch', option: 'on'));
    expect(find.text(': On'), findsOneWidget, reason: 'the name is cut');
    expect(tester.getSize(find.byType(TargetChip)).width, full);
    expect(targetCut(), isFalse);

    await pump(tester, _task('uniformity-mode', option: 'luminance-chroma'));
    expect(targetCut(), isTrue);
    final tooltip = tester.widget<CustomTooltip>(
      find
          .ancestor(
            of: find.text('All projectors'),
            matching: find.byType(CustomTooltip),
          )
          .first,
    );
    expect(tooltip.enabled, isTrue);
    expect(tooltip.message, 'All projectors');
  });

  testWidgets('a value cut in a small window at large text is whole in the '
      'tooltip, and nothing overflows', (tester) async {
    for (final task in _allValues()) {
      await pump(tester, task, width: _small, textScale: 1.3);
      expect(tester.takeException(), isNull, reason: task.commandLabel);
      if (whole(tester, task)) continue;
      final tooltip = tester.widget<CustomTooltip>(
        find
            .ancestor(
              of: find.text(': ${taskCommandName(task).value}'),
              matching: find.byType(CustomTooltip),
            )
            .first,
      );
      expect(tooltip.enabled, isTrue);
      expect(tooltip.message, task.commandLabel);
    }
  });
}
