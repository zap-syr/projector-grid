import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/core/services/app_log_file.dart';
import 'package:projector_grid/features/workspace/domain/command_library/library_catalog.dart';
import 'package:projector_grid/features/workspace/domain/command_panel.dart';
import 'package:projector_grid/features/workspace/domain/command_panel_edit.dart';
import 'package:projector_grid/features/workspace/presentation/providers/command_panel_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/custom_commands_provider.dart';

import '../helpers/test_config_dir.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final configDir = useTempConfigDir();

  final info = <String>[];
  final errors = <String>[];
  setUp(() {
    info.clear();
    errors.clear();
    AppLog.debugOnInfo = info.add;
    AppLog.debugOnError = (source, error, stack) =>
        errors.add('$source: $error');
  });
  tearDown(() {
    AppLog.debugOnInfo = null;
    AppLog.debugOnError = null;
  });

  File file(String name) =>
      File('${configDir().path}${Platform.pathSeparator}$name');

  ProviderContainer container() {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    return c;
  }

  CommandPanel saved() => CommandPanel.fromJson(
    jsonDecode(file('command_panel.json').readAsStringSync()),
    source: 'test',
  );

  void writeLegacy(List<Map<String, String>> commands) =>
      file('custom_commands.json').writeAsStringSync(jsonEncode(commands));

  const legacy = [
    {'id': '1734', 'name': 'House look', 'command': 'VXX:LOPI2=+00500'},
    {'id': '1735', 'name': 'Dyn', 'command': 'OAD:1'},
  ];

  test(
    'a Step item is held while its step goes and freed however it ends',
    () async {
      final panel = container().read(commandPanelProvider.notifier);
      var runs = 0;
      Future<void> run() async => runs++;

      final going = Completer<void>();
      final first = panel.step('i-1', () => going.future);
      await panel.step('i-1', run);
      await panel.step('i-2', run);
      expect(runs, 1);
      going.complete();
      await first;

      await panel.step('i-1', run);
      await expectLater(
        panel.step('i-1', () async => throw StateError('send')),
        throwsStateError,
      );
      await panel.step('i-1', run);
      expect(runs, 3);
    },
  );

  group('the first start', () {
    test('creates the panel from the System tab and writes it', () {
      final c = container();
      final panel = c.read(commandPanelProvider);
      expect(panel.pages.single.name, 'Panel');
      expect(
        [for (final card in panel.pages.single.cards) card.title],
        ['Picture', 'Display', 'Shutter fade'],
      );
      expect(file('command_panel.json').existsSync(), isTrue);
      expect(saved().toJsonString(), panel.toJsonString());
    });

    test('logs one line with the number of custom commands', () {
      container().read(commandPanelProvider);
      expect(info, ['Panel created from the System tab and 0 custom commands']);
    });

    test('brings the custom commands along, same ids, names and order', () {
      writeLegacy(legacy);
      final c = container();
      expect(c.read(customCommandsProvider).map((e) => e.id), ['1734', '1735']);
      expect(saved().pages.single.cards.last.title, kCustomCardTitle);
      expect(
        [for (final r in saved().rawCommands) r.name],
        ['House look', 'Dyn'],
      );
      expect(info, ['Panel created from the System tab and 2 custom commands']);
    });

    test('leaves custom_commands.json as it was, also after changes', () {
      writeLegacy(legacy);
      final before = file('custom_commands.json').readAsStringSync();
      final c = container();
      c.read(customCommandsProvider.notifier)
        ..add('Third', 'OSH:1')
        ..update('1735', 'Dyn 2', 'OAD:2')
        ..remove('1734');
      expect(file('custom_commands.json').readAsStringSync(), before);
    });

    test('does not create custom_commands.json when there was none', () {
      container().read(customCommandsProvider);
      expect(file('custom_commands.json').existsSync(), isFalse);
    });

    test('runs once: the next start reads the panel', () {
      writeLegacy(legacy);
      container().read(commandPanelProvider);
      info.clear();
      final again = container();
      expect(again.read(customCommandsProvider), hasLength(2));
      expect(info, isEmpty);
    });
  });

  group('a panel that is there', () {
    test('is read as it is, and the legacy file is ignored', () {
      final panel = addRawToCustomCard(
        CommandPanel.empty(),
        'Only',
        'OSH:1',
        rawId: '9',
      )!;
      file('command_panel.json').writeAsStringSync(panel.toJsonString());
      writeLegacy(legacy);

      final c = container();
      expect(c.read(commandPanelProvider).toJsonString(), panel.toJsonString());
      expect(c.read(customCommandsProvider).map((e) => e.name), ['Only']);
      expect(info, isEmpty);
    });

    test(
      'a file that cannot be read is kept aside and the panel is made again',
      () {
        file('command_panel.json').writeAsStringSync('{"pages": [{"id": ');
        writeLegacy(legacy);
        final c = container();
        expect(c.read(customCommandsProvider), hasLength(2));
        final bad = [
          for (final e in configDir().listSync())
            if (e is File && e.path.contains('command_panel.json.bad-')) e,
        ];
        expect(bad, hasLength(1));
        expect(bad.single.readAsStringSync(), '{"pages": [{"id": ');
        expect(
          errors.where((e) => e.contains('command_panel.json')),
          isNotEmpty,
        );
        expect(saved().rawCommands, hasLength(2));
      },
    );

    test('an item that cannot be read is dropped alone, the file is kept', () {
      final panel = addEntryItem(
        addCard(CommandPanel.empty(), 'p-1', 'A', id: 'c-1'),
        'c-1',
        libraryEntryById('gamma')!,
      );
      final json = panel.toJson();
      (((json['pages'] as List).first['cards'] as List).first['items'] as List)
          .add({'id': 1});
      file('command_panel.json').writeAsStringSync(jsonEncode(json));

      final c = container();
      expect(
        c.read(commandPanelProvider).pages.single.cards.single.items,
        hasLength(1),
      );
      expect([
        for (final e in configDir().listSync())
          if (e is File && e.path.contains('.bad-')) e,
      ], isEmpty);
      expect(errors, hasLength(1));
    });

    test('a missing OSC name is filled in and written on the next save', () {
      final panel = addEntryItem(
        addCard(CommandPanel.empty(), 'p-1', 'A', id: 'c-1'),
        'c-1',
        libraryEntryById('gamma')!,
      );
      final json = panel.toJson();
      (((json['pages'] as List).first['cards'] as List).first['items'] as List)
          .first
          .remove('osc');
      file('command_panel.json').writeAsStringSync(jsonEncode(json));

      final c = container();
      final item = c
          .read(commandPanelProvider)
          .pages
          .single
          .cards
          .single
          .items
          .single;
      expect(item.osc, 'gamma');
      c
          .read(commandPanelProvider.notifier)
          .edit((p) => renamePage(p, 'p-1', 'X'));
      expect(saved().pages.single.cards.single.items.single.osc, 'gamma');
    });
  });

  group('edit', () {
    test('changes the state and saves at once', () {
      final c = container();
      c
          .read(commandPanelProvider.notifier)
          .edit((p) => renamePage(p, p.pages.first.id, 'Show'));
      expect(c.read(commandPanelProvider).pages.single.name, 'Show');
      expect(saved().pages.single.name, 'Show');
    });

    test('editChecked refuses a null change and keeps the panel', () {
      final c = container();
      final notifier = c.read(commandPanelProvider.notifier);
      final before = c.read(commandPanelProvider).toJsonString();
      expect(notifier.editChecked((p) => null), isFalse);
      expect(c.read(commandPanelProvider).toJsonString(), before);
      expect(notifier.editChecked((p) => renamePage(p, 'p-1', 'Y')), isTrue);
      expect(saved().pages.single.name, 'Y');
    });

    test('the next start reads what was saved', () {
      final c = container();
      c.read(commandPanelProvider.notifier).edit((p) => addPage(p, 'Second'));
      final again = container().read(commandPanelProvider);
      expect(again.pages.map((p) => p.name), ['Panel', 'Second']);
      expect(again.page, again.pages.last.id);
    });
  });

  group('a pick', () {
    String pickOnDisk() => saved().pages.single.cards.first.items.first.pick!;

    test('changes the state at once and the file after a pause', () async {
      final c = container();
      final notifier = c.read(commandPanelProvider.notifier);
      final id = c
          .read(commandPanelProvider)
          .pages
          .single
          .cards
          .first
          .items
          .first
          .id;
      expect(pickOnDisk(), 'standard');

      notifier.setPick(id, 'cinema');
      expect(
        c.read(commandPanelProvider).pages.single.cards.first.items.first.pick,
        'cinema',
      );
      expect(pickOnDisk(), 'standard');

      await Future<void>.delayed(
        CommandPanelNotifier.pickSaveDelay + const Duration(milliseconds: 200),
      );
      expect(pickOnDisk(), 'cinema');
    });

    test('several picks in a row write once, the last', () async {
      final c = container();
      final notifier = c.read(commandPanelProvider.notifier);
      final id = c
          .read(commandPanelProvider)
          .pages
          .single
          .cards
          .first
          .items
          .first
          .id;
      for (final pick in ['dynamic', 'natural', 'cinema']) {
        notifier.setPick(id, pick);
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      expect(pickOnDisk(), 'standard');
      await Future<void>.delayed(
        CommandPanelNotifier.pickSaveDelay + const Duration(milliseconds: 200),
      );
      expect(pickOnDisk(), 'cinema');
    });

    test('another change saves it with the rest', () {
      final c = container();
      final notifier = c.read(commandPanelProvider.notifier);
      final id = c
          .read(commandPanelProvider)
          .pages
          .single
          .cards
          .first
          .items
          .first
          .id;
      notifier.setPick(id, 'cinema');
      notifier.edit((p) => renamePage(p, 'p-1', 'Z'));
      expect(pickOnDisk(), 'cinema');
      expect(saved().pages.single.name, 'Z');
    });

    test('is written when the provider is let go', () {
      final c = ProviderContainer();
      final notifier = c.read(commandPanelProvider.notifier);
      final id = c
          .read(commandPanelProvider)
          .pages
          .single
          .cards
          .first
          .items
          .first
          .id;
      notifier.setPick(id, 'graphic');
      expect(pickOnDisk(), 'standard');
      c.dispose();
      expect(pickOnDisk(), 'graphic');
    });
  });

  group('customCommandsProvider on the panel', () {
    ProviderContainer commands() {
      final c = container();
      c.listen(customCommandsProvider, (_, _) {});
      return c;
    }

    test(
      'add puts the command in a Custom card made at the end of page one',
      () {
        final c = commands();
        expect(
          c.read(customCommandsProvider.notifier).add('House', 'OSH:1'),
          isTrue,
        );
        expect(c.read(customCommandsProvider).single.name, 'House');
        final cards = saved().pages.first.cards;
        expect(cards.last.title, kCustomCardTitle);
        expect(cards.last.items.single.raw!.command, 'OSH:1');
      },
    );

    test('add uses the Custom card that is there', () {
      writeLegacy(legacy);
      final c = commands();
      c.read(customCommandsProvider.notifier).add('Third', 'OSH:0');
      final cards = saved().pages.first.cards;
      expect(cards.where((x) => x.title == kCustomCardTitle), hasLength(1));
      expect(cards.last.items, hasLength(3));
    });

    test('add refuses a name whose slug is taken, also on another page', () {
      final c = commands();
      final panel = c.read(commandPanelProvider.notifier);
      panel.edit((p) => addPage(p, 'Second', id: 'p-2'));
      panel.edit((p) => addCard(p, 'p-2', 'More', id: 'c-9'));
      panel.edit(
        (p) => addRawItem(p, 'c-9', 'Dynamic Contrast', 'A', rawId: '5')!,
      );
      final cmds = c.read(customCommandsProvider.notifier);
      expect(cmds.add('dynamic contrast!', 'OSH:1'), isFalse);
      expect(cmds.add('Dynamic-Contrast', 'OSH:1'), isFalse);
      expect(cmds.add('Dynamic Contrast 2', 'OSH:1'), isTrue);
      expect(c.read(customCommandsProvider), hasLength(2));
    });

    test('two adds in a row get different ids', () {
      final c = commands();
      final cmds = c.read(customCommandsProvider.notifier);
      cmds.add('One', '1');
      cmds.add('Two', '2');
      final ids = c.read(customCommandsProvider).map((e) => e.id).toList();
      expect(ids.toSet(), hasLength(2));
    });

    test('update changes the panel file, keeping the slug rule', () {
      writeLegacy(legacy);
      final c = commands();
      final cmds = c.read(customCommandsProvider.notifier);
      expect(cmds.update('1735', 'DYN', 'OAD:2'), isTrue);
      expect(cmds.update('1735', 'house look', 'OAD:3'), isFalse);
      expect(saved().rawCommands.last.command, 'OAD:2');
      expect(saved().rawCommands.last.name, 'DYN');
      expect(c.read(customCommandsProvider).last.command, 'OAD:2');
    });

    test('remove changes the panel file', () {
      writeLegacy(legacy);
      final c = commands();
      c.read(customCommandsProvider.notifier).remove('1734');
      expect([for (final r in saved().rawCommands) r.id], ['1735']);
      expect(c.read(customCommandsProvider).map((e) => e.id), ['1735']);
    });

    test('reorder changes the order in the panel file', () {
      writeLegacy([
        ...legacy,
        {'id': '1736', 'name': 'Stage', 'command': 'OSH:0'},
      ]);
      final c = commands();
      c.read(customCommandsProvider.notifier).reorder(0, 2);
      expect(
        [for (final r in saved().rawCommands) r.id],
        ['1735', '1736', '1734'],
      );
      expect(c.read(customCommandsProvider).map((e) => e.id), [
        '1735',
        '1736',
        '1734',
      ]);
    });

    test('reorder works across the cards the commands are in', () {
      writeLegacy(legacy);
      final c = commands();
      final panel = c.read(commandPanelProvider.notifier);
      panel.edit((p) => addCard(p, 'p-1', 'Other', id: 'c-9'));
      panel.edit((p) => addRawItem(p, 'c-9', 'Elsewhere', 'X', rawId: '77')!);
      expect(c.read(customCommandsProvider).map((e) => e.id), [
        '1734',
        '1735',
        '77',
      ]);
      c.read(customCommandsProvider.notifier).reorder(2, 0);
      expect(c.read(customCommandsProvider).map((e) => e.id), [
        '77',
        '1734',
        '1735',
      ]);
      expect(
        [for (final r in saved().rawCommands) r.id],
        ['77', '1734', '1735'],
      );
    });

    test('resolveBySlug finds a command on a second page', () {
      var panel = addPage(CommandPanel.empty(), 'Second', id: 'p-2');
      panel = addCard(panel, 'p-2', 'Late', id: 'c-9');
      panel = addRawItem(panel, 'c-9', 'House Lights', 'OSH:1', rawId: '5')!;
      file('command_panel.json').writeAsStringSync(panel.toJsonString());

      final c = container();
      final cmds = c.read(customCommandsProvider.notifier);
      expect(cmds.resolveBySlug('house-lights'), 'OSH:1');
      expect(cmds.resolveBySlug('nope'), isNull);
    });

    test('resolveBySlug follows a change of the panel', () {
      final c = commands();
      c
          .read(commandPanelProvider.notifier)
          .edit((p) => addRawToCustomCard(p, 'Fresh', 'OSH:0', rawId: '4')!);
      expect(
        c.read(customCommandsProvider.notifier).resolveBySlug('fresh'),
        'OSH:0',
      );
      expect(c.read(customCommandsProvider).single.id, '4');
    });

    test('the list follows an edit made on the panel', () {
      final c = commands();
      expect(c.read(customCommandsProvider), isEmpty);
      c
          .read(commandPanelProvider.notifier)
          .edit((p) => addRawToCustomCard(p, 'Fresh', 'OSH:0', rawId: '4')!);
      expect(c.read(customCommandsProvider).single.name, 'Fresh');
    });

    test(
      'the list is not replaced by an edit that leaves the commands alone',
      () {
        writeLegacy(legacy);
        final c = container();
        var notified = 0;
        c.listen(customCommandsProvider, (_, _) => notified++);
        final panel = c.read(commandPanelProvider.notifier);
        final firstItem = c
            .read(commandPanelProvider)
            .pages
            .single
            .cards
            .first
            .items
            .first
            .id;
        panel.setPick(firstItem, 'cinema');
        panel.edit((p) => renamePage(p, 'p-1', 'Show'));
        expect(notified, 0);
        panel.edit((p) => removeRawItem(p, '1734'));
        expect(notified, 1);
      },
    );
  });
}
