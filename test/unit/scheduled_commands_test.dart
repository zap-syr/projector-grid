import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/features/workspace/domain/command_library/library_catalog.dart';
import 'package:projector_grid/features/workspace/domain/command_library/library_entry.dart';
import 'package:projector_grid/features/workspace/domain/custom_command.dart';
import 'package:projector_grid/features/workspace/domain/library_search.dart';
import 'package:projector_grid/features/workspace/domain/library_support.dart';
import 'package:projector_grid/features/workspace/domain/scheduled_commands.dart';

void main() {
  final catalog = scheduledCommandCatalog(const [
    CustomCommand(id: 'c1', name: 'Dynamic contrast', command: 'VXX:DCNI0=1'),
    CustomCommand(id: 'c2', name: 'Lamp eco', command: 'OLP:1'),
  ]);
  List<String> labels(Iterable<ScheduledCommand> list) => [
    for (final c in list) c.label,
  ];

  Iterable<ScheduledCommand> of(CommandCategory category) =>
      catalog.where((c) => c.category == category);

  test('the catalog: every built-in command and Library entry but the two '
      'steps, then the custom commands', () {
    expect(catalog.where((c) => c.entry == null && c.command != null), [
      ...builtInScheduledCommands,
      ...catalog.skip(catalog.length - 2),
    ]);
    expect(
      {for (final c in catalog) ?c.entry?.id},
      {
        for (final e in kLibraryCatalog)
          if (e.kind is! StepKind) e.id,
      },
    );
    expect([
      for (final e in kLibraryCatalog)
        if (e.kind is StepKind) e.id,
    ], unorderedEquals(['periphery-focus', 'volume-step']));
    expect(labels(catalog.skip(catalog.length - 2)), [
      'Dynamic contrast',
      'Lamp eco',
    ]);
  });

  test('the rail: Power, the Library categories, Custom', () {
    expect(
      [for (final c in CommandCategory.values) c.label],
      [
        'Power',
        'Shutter',
        'Input and Signal',
        'Picture',
        'Display and OSD',
        'Lens',
        'Light output and sync',
        'Installation and system',
        'Audio',
        '3D',
        'P in P',
        'Advanced',
        'Custom',
      ],
    );
    expect({
      for (final c in CommandCategory.values) ?c.library,
    }, LibraryCategory.values.toSet());
    // The list follows the rail.
    expect({for (final c in catalog) c.category}, CommandCategory.values);
  });

  test('the built-in commands stand first in their category', () {
    expect(labels(of(CommandCategory.power)), ['Power on', 'Power standby']);
    expect(labels(of(CommandCategory.shutter).take(2)), [
      'Shutter open',
      'Shutter close',
    ]);
    expect(
      of(CommandCategory.shutter).skip(2).every((c) => c.entry != null),
      isTrue,
    );
    expect(labels(of(CommandCategory.input).take(11)), [
      for (final c in builtInScheduledCommands.skip(4)) c.label,
    ]);
    expect(
      of(CommandCategory.input).skip(11).every((c) => c.entry != null),
      isTrue,
    );
  });

  test('Power and Shutter tiles take the control bar word, the rest the '
      'name', () {
    expect(
      [for (final c in catalog.take(4)) c.tileLabel],
      ['On', 'Standby', 'Open', 'Close'],
    );
    expect(catalog[4].tileLabel, catalog[4].entry!.name);
    expect(catalog.last.tileLabel, 'Lamp eco');
    // The full name stays the command's name everywhere else.
    expect(catalog[1].label, 'Power standby');
  });

  group('search', () {
    test('an empty query keeps everything in catalog order', () {
      expect(searchScheduledCommands(catalog, '  '), catalog);
    });

    /// The found commands that are no Library entries.
    List<String> own(String query) => [
      for (final c in searchScheduledCommands(catalog, query))
        if (c.entry == null) c.label,
    ];

    test('matches names, ignoring case', () {
      expect(own('hdmi'), ['HDMI 1', 'HDMI 2']);
      expect(own('LAMP'), ['Lamp eco']);
    });

    test('every word must match', () {
      expect(own('hdmi 2'), ['HDMI 2']);
      expect(own('power close'), isEmpty);
    });

    test('a category name finds its commands', () {
      expect(own('shutter'), ['Shutter open', 'Shutter close']);
      expect(own('input'), hasLength(11));
    });

    test('finds what the search of the Command Library finds', () {
      for (final query in ['cinema', 'lens', 'picture mode', 'hdmi', '3d']) {
        expect(
          {
            for (final c in searchScheduledCommands(catalog, query))
              ?c.entry?.id,
          },
          {
            for (final e in kLibraryCatalog)
              if (e.kind is! StepKind &&
                  libraryEntryMatches(e, libraryQueryWords(query)))
                e.id,
          },
          reason: query,
        );
      }
    });

    test('an entry that is not offered is not found', () {
      final step = kLibraryCatalog.firstWhere((e) => e.id == 'periphery-focus');
      expect(searchScheduledCommands(catalog, step.name), isEmpty);
    });

    test('never matches the command strings', () {
      expect(searchScheduledCommands(catalog, 'OSH'), isEmpty);
      expect(searchScheduledCommands(catalog, 'IIS'), isEmpty);
    });

    test('limited to a category', () {
      expect(
        labels(
          searchScheduledCommands(
            catalog,
            'on',
            category: CommandCategory.power,
          ),
        ),
        ['Power on'],
      );
      expect(
        labels(
          searchScheduledCommands(
            catalog,
            '',
            category: CommandCategory.custom,
          ),
        ),
        ['Dynamic contrast', 'Lamp eco'],
      );
    });

    test('no match gives an empty list', () {
      expect(searchScheduledCommands(catalog, 'zzz'), isEmpty);
    });
  });

  group('the best match', () {
    String best(String query) {
      final shown = searchScheduledCommands(catalog, query);
      return shown[bestMatchIndex(shown, query)].label;
    }

    test('is the name equal to the search, not the first that holds it', () {
      expect(
        labels(searchScheduledCommands(catalog, 'picture mode')),
        containsAllInOrder(['Digital Link mode', 'Picture mode']),
      );
      expect(best('picture mode'), 'Picture mode');
      expect(best('  PICTURE Mode '), 'Picture mode');
    });

    test('is found by the word on the tile too', () {
      expect(best('standby'), 'Power standby');
      expect(best('close'), 'Shutter close');
      expect(best('shutter close'), 'Shutter close');
    });

    test('is else the first name that starts with the search', () {
      expect(best('picture mo'), 'Picture mode');
      expect(best('default'), 'Default picture mode');
      expect(best('w'), 'Warning message');
    });

    test('an equal name wins over an earlier one that starts with it', () {
      const shown = [
        ScheduledCommand('Look two', 'A', CommandCategory.custom),
        ScheduledCommand('Look', 'B', CommandCategory.custom),
      ];
      expect(bestMatchIndex(shown, 'look'), 1);
      expect(bestMatchIndex(shown, 'loo'), 0);
    });

    test('is else the first command, also without a search', () {
      final shown = searchScheduledCommands(catalog, 'mode picture');
      expect(shown.length, greaterThan(1));
      expect(bestMatchIndex(shown, 'mode picture'), 0);
      expect(bestMatchIndex(catalog, ' '), 0);
    });
  });

  group('the picker list', () {
    const models = ['PT-RZ570'];
    final support = ScheduledCommandSupport(models);

    test('without a search or the switch it counts the whole catalog', () {
      final list = commandPickerList(catalog, '');
      expect(list.shown, catalog);
      expect(list.hidden, 0);
      expect(list.counts[null], catalog.length);
      for (final c in CommandCategory.values) {
        expect(list.counts[c], of(c).length, reason: c.label);
      }
    });

    test('the counts follow the search, in every category at once', () {
      final list = commandPickerList(
        catalog,
        'hdmi 2',
        category: CommandCategory.lens,
      );
      expect(list.shown, isEmpty);
      expect(list.counts[CommandCategory.input], greaterThan(0));
      expect(list.counts[CommandCategory.lens], 0);
      expect(
        list.counts[null],
        CommandCategory.values.fold(0, (sum, c) => sum + list.counts[c]!),
      );
    });

    test('the switch hides what the Command Library hides, and says how '
        'many', () {
      final all = commandPickerList(
        catalog,
        '',
        category: CommandCategory.lens,
      );
      final list = commandPickerList(
        catalog,
        '',
        category: CommandCategory.lens,
        hides: support.hides,
      );
      final hidden = [
        for (final c in of(CommandCategory.lens))
          if (LibrarySupport.of(c.entry!, models).hiddenBySwitch) c,
      ];
      expect(hidden, isNotEmpty);
      expect(list.hidden, hidden.length);
      expect(list.shown, [
        for (final c in all.shown)
          if (!hidden.contains(c)) c,
      ]);
      expect(list.counts[CommandCategory.lens], list.shown.length);
    });

    test('built-in and custom commands are never hidden or marked', () {
      for (final c in catalog.where((c) => c.entry == null)) {
        expect(support.hides(c), isFalse, reason: c.label);
        expect(support.marks(c), isFalse, reason: c.label);
      }
    });

    test('a mark is for what no projector takes; none without projectors or '
        'with an unknown model', () {
      final load = catalog.firstWhere((c) => c.entry?.id == 'lens-memory-load');
      expect(support.marks(load), isTrue);
      expect(
        ScheduledCommandSupport(['PT-RZ570', 'PT-RQ35K']).marks(load),
        isFalse,
      );
      expect(
        ScheduledCommandSupport(['PT-RZ570', 'PT-ZZ9999']).marks(load),
        isFalse,
      );
      expect(ScheduledCommandSupport(const []).marks(load), isFalse);
      expect(ScheduledCommandSupport(const []).hides(load), isFalse);
    });
  });

  group('a saved task back to its catalog entry', () {
    test('never a Library entry, even by its exact command', () {
      expect(
        scheduledCommandFor(catalog, 'VPM:CIN', 'Picture mode: Cinema'),
        isNull,
      );
      expect(scheduledCommandLabel('VPM:CIN', 'Cinema look'), 'Cinema look');
    });

    test('a built-in command, whatever label an older file saved', () {
      final c = scheduledCommandFor(catalog, 'PON', 'Power On');
      expect(c?.label, 'Power on');
      expect(c?.category, CommandCategory.power);
    });

    test('a custom command, even renamed since', () {
      expect(
        scheduledCommandFor(catalog, 'OLP:1', 'Old name')?.label,
        'Lamp eco',
      );
    });

    test('a typed command string is not in the catalog', () {
      expect(scheduledCommandFor(catalog, 'VXX:LPMI1=1', 'Lamp mode'), isNull);
    });

    test('built-in labels replace the saved ones', () {
      expect(scheduledCommandLabel('POF', 'Power Standby'), 'Power standby');
      expect(scheduledCommandLabel('OLP:1', 'Lamp eco'), 'Lamp eco');
    });
  });
}
