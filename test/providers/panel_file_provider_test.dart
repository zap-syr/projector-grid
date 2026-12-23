import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/core/services/app_log_file.dart';
import 'package:projector_grid/features/workspace/domain/command_panel.dart';
import 'package:projector_grid/features/workspace/domain/command_panel_edit.dart';
import 'package:projector_grid/features/workspace/domain/log_event.dart';
import 'package:projector_grid/features/workspace/domain/panel_file.dart';
import 'package:projector_grid/features/workspace/domain/panel_item_face.dart';
import 'package:projector_grid/features/workspace/domain/panel_values.dart';
import 'package:projector_grid/features/workspace/domain/scheduled_task.dart';
import 'package:projector_grid/features/workspace/presentation/providers/command_panel_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/custom_commands_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/event_log_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/panel_file_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/panel_open_edits_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/panel_picks_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/project_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/scheduled_tasks_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/selection_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';

import '../helpers/fake_protocol_service.dart';
import '../helpers/provider_harness.dart';
import '../helpers/sample_panel.dart';
import '../helpers/test_config_dir.dart';

/// A file dialog that was opened, until the test answers it.
class _Dialog {
  _Dialog(this.title, {this.name, this.extension, this.folder});

  final String title;
  final String? name;
  final String? extension;
  final String? folder;
  final _answer = Completer<String?>();

  void answer(String? path) => _answer.complete(path);
  void fail(Object error) => _answer.completeError(error);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final configDir = useTempConfigDir();
  final at = DateTime(2026, 3, 4, 5, 6, 7);
  const copy = 'Command panel 2026-03-04 05-06.pgpanel';

  late FakeProtocolService fake;
  late ProviderContainer c;
  late List<_Dialog> dialogs;
  final logged = <String>[];

  ProviderContainer container() {
    final container = ProviderContainer(
      overrides: [
        protocolServiceProvider.overrideWithValue(fake),
        panelSaveDialogProvider.overrideWithValue(({
          required title,
          required defaultName,
          required filterLabel,
          required extension,
          initialDirectory,
        }) {
          dialogs.add(
            _Dialog(
              title,
              name: defaultName,
              extension: extension,
              folder: initialDirectory,
            ),
          );
          return dialogs.last._answer.future;
        }),
        panelOpenDialogProvider.overrideWithValue(({
          required title,
          required filterLabel,
          required extension,
          initialDirectory,
        }) {
          dialogs.add(
            _Dialog(title, extension: extension, folder: initialDirectory),
          );
          return dialogs.last._answer.future;
        }),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  setUp(() {
    fake = FakeProtocolService();
    dialogs = [];
    AppLog.debugOnInfo = logged.add;
    AppLog.debugOnWarn = logged.add;
    AppLog.debugOnError = (source, error, _) => logged.add('$source $error');
    c = container();
    c.read(commandPanelProvider.notifier).edit((_) => samplePanel);
    // The first start of the panel says so.
    logged.clear();
  });
  tearDown(() {
    AppLog.debugOnInfo = null;
    AppLog.debugOnWarn = null;
    AppLog.debugOnError = null;
  });

  String inDir(String name) =>
      '${configDir().path}${Platform.pathSeparator}$name';
  PanelFileNotifier files() => c.read(panelFileProvider.notifier);
  CommandPanel panel() => c.read(commandPanelProvider);
  String onDisk() => File(inDir('command_panel.json')).readAsStringSync();
  List<String> filesThere() => [
    for (final f in configDir().listSync())
      f.path.split(Platform.pathSeparator).last,
  ]..sort();
  List<(LogSeverity, String)> events() => [
    for (final e in c.read(eventLogProvider)) (e.severity, e.message),
  ];

  CommandPanel panelIn(String path) =>
      (readPanelFile(File(path).readAsBytesSync()) as PanelFile).panel;

  PanelFile file([CommandPanel panel = samplePanel]) =>
      readPanelFile(utf8.encode(panelFileText(panel))) as PanelFile;

  /// A file that cannot be written: its temp file is a folder.
  void block(String name) => Directory(inDir('$name.tmp')).createSync();

  Future<PanelExport?> export(String? path) {
    final result = files().exportPanel();
    dialogs.last.answer(path);
    return result;
  }

  Future<PickedPanelFile?> pick(String? path) {
    final result = files().pickFile();
    dialogs.last.answer(path);
    return result;
  }

  group('export', () {
    test('writes the whole panel and says so once', () async {
      final result = await export(inDir('Main Stage.pgpanel'));
      expect(result, (path: inDir('Main Stage.pgpanel'), saved: true));
      expect(dialogs.single.title, 'Export Panel');
      expect(dialogs.single.name, 'Command panel.pgpanel');
      expect(dialogs.single.extension, 'pgpanel');
      expect(dialogs.single.folder, isNull);
      expect(
        panelIn(inDir('Main Stage.pgpanel')).toJsonString(),
        samplePanel.toJsonString(),
      );
      expect(events(), [
        (LogSeverity.success, 'Command panel exported to Main Stage.pgpanel'),
      ]);
      expect(panel(), samplePanel);
      expect(c.read(panelFileProvider), isFalse);
    });

    test('a cancelled dialog leaves nothing behind', () async {
      final before = filesThere();
      expect(await export(null), isNull);
      expect(filesThere(), before);
      expect(events(), isEmpty);
      expect(c.read(panelFileProvider), isFalse);
    });

    test('a name without the extension gets it', () async {
      expect((await export(inDir('Show')))!.path, inDir('Show.pgpanel'));
      expect((await export(inDir('Show.v2')))!.path, inDir('Show.v2.pgpanel'));
      expect((await export(inDir('BIG.PGPANEL')))!.path, inDir('BIG.PGPANEL'));
      expect(filesThere(), containsAll(['Show.pgpanel', 'Show.v2.pgpanel']));
    });

    test('a file the dialog did not ask about is not replaced', () async {
      final there = File(inDir('Show.pgpanel'))..writeAsStringSync('mine');
      expect(await export(inDir('Show')), (path: there.path, saved: false));
      expect(there.readAsStringSync(), 'mine');
      // This one it did ask about.
      expect((await export(there.path))!.saved, isTrue);
      expect(there.readAsStringSync(), isNot('mine'));
    });

    test('a file that cannot be written comes back with its path', () async {
      File(inDir('blocker')).writeAsStringSync('x');
      final path = '${inDir('blocker')}${Platform.pathSeparator}a.pgpanel';
      expect(await export(path), (path: path, saved: false));
      expect(events(), isEmpty);
      expect(logged.single, startsWith('Command panel export'));
    });

    test('takes the panel as it is when the dialog is answered', () async {
      final result = files().exportPanel();
      c.read(commandPanelProvider.notifier).setPick('i-1', 'natural');
      // The OSC name popover is still open with this name in it.
      c
          .read(panelOpenEditsProvider)
          .add(
            () => c.read(commandPanelProvider.notifier).setOsc('i-2', 'quad'),
          );
      dialogs.single.answer(inDir('a.pgpanel'));
      await result;
      final exported = panelIn(inDir('a.pgpanel'));
      expect(findPanelItem(exported, 'i-1')!.pick, 'natural');
      expect(findPanelItem(exported, 'i-2')!.osc, 'quad');
    });

    test('holds nothing of the project', () async {
      const secrets = [
        '192.168.77.41',
        '192.168.77.42',
        '4321',
        'stage-login',
        'stage-password',
        'Left stack',
        'Balcony',
      ];
      c.read(workspaceProvider.notifier).setNodes([
        for (final (index, ip) in secrets.take(2).indexed)
          node('$index', ip: ip).copyWith(
            name: 'Left stack',
            port: 4321,
            login: 'stage-login',
            password: 'stage-password',
          ),
      ]);
      c.read(selectionProvider.notifier).set({'0'});
      c.read(scheduledTasksProvider.notifier).loadTasks([_task('Balcony')]);
      await export(inDir('a.pgpanel'));
      files().replacePanel(file(), at: at);

      for (final name in ['a.pgpanel', copy]) {
        final text = File(inDir(name)).readAsStringSync();
        for (final secret in [...secrets, configDir().path, 'pgrid_test_']) {
          expect(text, isNot(contains(secret)), reason: '$secret in $name');
        }
      }
    });
  });

  group('reading a file', () {
    setUp(
      () =>
          File(inDir('Main Stage.pgpanel'))
              .writeAsStringSync(panelFileText(samplePanel)),
    );

    test('gives what is in it and changes nothing', () async {
      final before = filesThere();
      final saved = onDisk();
      final result = await pick(inDir('Main Stage.pgpanel'));
      expect(result!.path, inDir('Main Stage.pgpanel'));
      expect((result.content as PanelFile).commandCount, 12);
      expect(dialogs.single.title, 'Import Panel');
      expect(dialogs.single.extension, 'pgpanel');
      expect(dialogs.single.folder, isNull);
      expect(panel(), samplePanel);
      expect(onDisk(), saved);
      expect(filesThere(), before);
      expect(events(), isEmpty);
      expect(logged, isEmpty);
    });

    test('one that cannot be opened, or is something else', () async {
      Directory(inDir('folder')).createSync();
      File(inDir('huge')).openSync(mode: FileMode.write)
        ..truncateSync(kPanelFileMaxBytes + 1)
        ..closeSync();
      for (final (name, why) in [
        ('gone.pgpanel', PanelFileProblem.cannotOpen),
        ('folder', PanelFileProblem.cannotOpen),
        ('huge', PanelFileProblem.notAPanel),
        ('command_panel.json', PanelFileProblem.notAPanel),
      ]) {
        final content = (await pick(inDir(name)))!.content;
        expect((content as PanelFileRefusal).problem, why, reason: name);
        expect(logged.last, 'Panel file $name refused: ${why.name}');
      }
      expect(panel(), samplePanel);
      expect(events(), isEmpty);
    });

    test(
      'the log names the places that are lost, not what was there',
      () async {
        final json =
            jsonDecode(panelFileText(samplePanel)) as Map<String, dynamic>;
        final pages = (json['panel'] as Map)['pages'] as List;
        ((pages[0] as Map)['cards'] as List)[1] = 'my secret card';
        pages.add({'name': 'my secret page'});
        File(inDir('old.pgpanel')).writeAsStringSync(jsonEncode(json));
        final content = (await pick(inDir('old.pgpanel')))!.content;
        expect((content as PanelFile).unread, hasLength(2));
        expect(logged, [
          'Panel file old.pgpanel, 2 parts cannot be read: '
              'card 2, page 1; page 3',
        ]);
      },
    );

    test('the log stops counting out a file that is all broken', () async {
      final json =
          jsonDecode(panelFileText(samplePanel)) as Map<String, dynamic>;
      ((json['panel'] as Map)['pages'] as List).addAll(
        List<int>.filled(5000, 1),
      );
      File(inDir('old.pgpanel')).writeAsStringSync(jsonEncode(json));
      await pick(inDir('old.pgpanel'));
      expect(logged.single, endsWith('; page 102; and 4900 more'));
    });
  });

  group('add', () {
    test('is written, shown and said', () {
      final result = files().addPages(inDir('Main Stage.pgpanel'), file());
      expect(result, PanelImportResult.done);
      expect(
        [for (final p in panel().pages) p.name],
        ['Show', 'Setup', 'Show 2', 'Setup 2'],
      );
      expect(onDisk(), panel().toJsonString());
      expect(events(), [
        (
          LogSeverity.success,
          '2 pages added to the command panel from Main Stage.pgpanel',
        ),
      ]);
      expect(filesThere(), isNot(contains(contains('.pgpanel'))));
      expect(c.read(customCommandsProvider).map((r) => r.name), [
        'House look',
        'House look 2',
      ]);
    });

    test('one page is one page', () {
      files().addPages('a.pgpanel', file(CommandPanel.empty()));
      expect(
        events().single.$2,
        '1 page added to the command panel from a.pgpanel',
      );
    });

    test('works on the panel as it is by then', () async {
      File(inDir('a.pgpanel')).writeAsStringSync(panelFileText(samplePanel));
      final picked = await pick(inDir('a.pgpanel'));
      c
          .read(commandPanelProvider.notifier)
          .edit((p) => addPage(renamePage(p, 'p-1', 'Opening'), 'Later'));
      files().addPages(picked!.path, picked.content as PanelFile);
      expect(
        [for (final p in panel().pages) p.name],
        ['Opening', 'Setup', 'Later', 'Show', 'Setup 2'],
      );
    });

    test('a pick waiting to be saved is in the panel that is written', () {
      c.read(commandPanelProvider.notifier).setPick('i-1', 'natural');
      files().addPages('a.pgpanel', file());
      expect(findPanelItem(panel(), 'i-1')!.pick, 'natural');
      expect(onDisk(), panel().toJsonString());
    });

    test('a panel that cannot be written stays as it was', () {
      final before = onDisk();
      c.read(commandPanelProvider.notifier).setPick('i-1', 'natural');
      final shown = panel();
      block('command_panel.json');
      expect(
        files().addPages('a.pgpanel', file()),
        PanelImportResult.panelNotSaved,
      );
      expect(panel(), same(shown));
      expect(onDisk(), before);
      expect(events(), isEmpty);
      // The pick is still to be saved.
      Directory(inDir('command_panel.json.tmp')).deleteSync();
      c.dispose();
      expect(onDisk(), shown.toJsonString());
    });
  });

  group('replace', () {
    final other = CommandPanel.empty().copyWith(
      pages: [
        const PanelPage(
          id: 'p-1',
          name: 'Lobby',
          cards: [
            PanelCard(
              id: 'c-1',
              title: 'Levels',
              items: [PanelItem(id: 'i-1', entry: 'contrast', osc: 'fan')],
            ),
          ],
        ),
      ],
    );

    test('saves a copy first, with what is not saved yet', () {
      c.read(commandPanelProvider.notifier).setPick('i-1', 'natural');
      c
          .read(panelOpenEditsProvider)
          .add(
            () => c.read(commandPanelProvider.notifier).setOsc('i-2', 'quad'),
          );
      expect(files().copyName(at), copy);
      expect(files().replacePanel(file(other), at: at), PanelImportResult.done);

      final saved = panelIn(inDir(copy));
      expect(findPanelItem(saved, 'i-1')!.pick, 'natural');
      expect(findPanelItem(saved, 'i-2')!.osc, 'quad');
      expect(saved.items, hasLength(12));
      expect(panel().pages.single.name, 'Lobby');
      expect(onDisk(), panel().toJsonString());
      expect(events(), [
        (LogSeverity.success, 'Command panel replaced, copy: $copy'),
      ]);
    });

    test('the late save of a pick does not bring the old panel back', () {
      c.read(commandPanelProvider.notifier).setPick('i-1', 'natural');
      files().replacePanel(file(other), at: at);
      final written = panel().toJsonString();
      c.dispose();
      expect(onDisk(), written);
    });

    test('never writes over a copy that is there', () {
      files().replacePanel(file(other), at: at);
      expect(
        files().copyName(at),
        'Command panel 2026-03-04 05-06 (2).pgpanel',
      );
      files()
        ..replacePanel(file(), at: at)
        ..replacePanel(file(), at: at);
      expect(panelIn(inDir(copy)).items, hasLength(12));
      expect(
        panelIn(inDir('Command panel 2026-03-04 05-06 (2).pgpanel')).items,
        hasLength(1),
      );
      expect(
        filesThere(),
        contains('Command panel 2026-03-04 05-06 (3).pgpanel'),
      );
    });

    test('the copy imports to the panel it was made of', () async {
      files().replacePanel(file(other), at: at);
      final back = await pick(inDir(copy));
      files().replacePanel(back!.content as PanelFile, at: at);
      expect([for (final p in panel().pages) p.name], ['Show', 'Setup']);
      expect(panel().currentPage.name, 'Setup');
      expect(
        [for (final i in panel().items) i.osc],
        [for (final i in samplePanel.items) i.osc],
      );
    });

    test(
      'two pages of one name come back from the copy as they were',
      () async {
        c
            .read(commandPanelProvider.notifier)
            .edit((p) => renamePage(p, 'p-2', 'Show'));
        final before = panel();
        files().replacePanel(file(other), at: at);
        final back = await pick(inDir(copy));
        files().replacePanel(back!.content as PanelFile, at: at);
        String withoutIds(CommandPanel panel) =>
            jsonEncode(panel.toJson()['pages'])
                .replaceAll(RegExp('"id":"[^"]*"'), '');
        expect(withoutIds(panel()), withoutIds(before));
        expect(panel().currentPage, panel().pages[1]);
      },
    );

    test('without a copy there is no replace', () {
      final before = onDisk();
      block(copy);
      expect(
        files().replacePanel(file(other), at: at),
        PanelImportResult.copyNotSaved,
      );
      expect(panel(), samplePanel);
      expect(onDisk(), before);
      expect(File(inDir(copy)).existsSync(), isFalse);
      expect(events(), isEmpty);
    });

    test('a new panel that cannot be written leaves the old one', () {
      final before = onDisk();
      block('command_panel.json');
      expect(
        files().replacePanel(file(other), at: at),
        PanelImportResult.panelNotSaved,
      );
      expect(panel(), samplePanel);
      expect(onDisk(), before);
      expect(File(inDir(copy)).existsSync(), isFalse);
      expect(events(), isEmpty);
    });

    test(
      'the next open dialog starts at the copy, until the app ends',
      () async {
        await pick(null);
        expect(dialogs.last.folder, isNull);
        block(copy);
        files().replacePanel(file(other), at: at);
        await pick(null);
        expect(dialogs.last.folder, isNull);
        Directory(inDir('$copy.tmp')).deleteSync();
        files().replacePanel(file(other), at: at);
        await pick(null);
        expect(dialogs.last.folder, configDir().path);
        await export(null);
        expect(dialogs.last.folder, isNull);

        c = container();
        await pick(null);
        expect(dialogs.last.folder, isNull);
      },
    );
  });

  group('what hangs on the panel', () {
    test('picks of own commands survive an add and go with a replace', () {
      c.read(workspaceProvider.notifier).setNodes([node('1')]);
      c.read(selectionProvider.notifier).set({'1'});
      final item = findPanelItem(panel(), 'i-10')!;
      final picks = c.read(panelPicksProvider.notifier);
      picks.set('1', item, const NumberReading(12));
      files().addPages('a.pgpanel', file());
      expect(c.read(panelPicksProvider), {
        'i-10': const PanelPick(NumberReading(12)),
      });
      files().replacePanel(file(), at: at);
      expect(c.read(panelPicksProvider), isEmpty);
      // What the rows of the old panel still report as they go.
      picks.set('1', item, const NumberReading(13));
      final now = panel();
      c.read(commandPanelProvider.notifier)
        ..setValue('i-10', 13)
        ..setOsc('i-10', 'late');
      expect(c.read(panelPicksProvider), isEmpty);
      expect(panel(), same(now));
    });

    test('a step that is still going holds back no new command', () async {
      final notifier = c.read(commandPanelProvider.notifier);
      final going = Completer<void>();
      final step = notifier.step('i-12', () => going.future);
      files().replacePanel(file(), at: at);
      var ran = 0;
      for (final i in panel().items) {
        await notifier.step(i.id, () async => ran++);
      }
      expect(ran, 12);
      going.complete();
      await step;
    });

    test('scheduled tasks stay, and nothing is sent', () {
      final tasks = [_task('1'), _task('2')];
      c.read(workspaceProvider.notifier).setNodes([node('1')]);
      c.read(scheduledTasksProvider.notifier).loadTasks(tasks);
      files()
        ..addPages('a.pgpanel', file())
        ..replacePanel(file(), at: at);
      expect(c.read(scheduledTasksProvider), tasks);
      expect(fake.sentCommands, isEmpty);
      expect(fake.sentRaw, isEmpty);
    });
  });

  group('while a dialog is open', () {
    test('no second one opens', () async {
      final first = files().exportPanel();
      expect(c.read(panelFileProvider), isTrue);
      expect(await files().exportPanel(), isNull);
      expect(await files().pickFile(), isNull);
      expect(dialogs, hasLength(1));
      dialogs.single.answer(null);
      await first;

      final second = files().pickFile();
      expect(await files().exportPanel(), isNull);
      expect(dialogs, hasLength(2));
      dialogs.last.answer(null);
      await second;
      expect(c.read(panelFileProvider), isFalse);
    });

    test('the app can end: nothing is written, nothing fails', () async {
      File(inDir('a.pgpanel')).writeAsStringSync(panelFileText(samplePanel));
      final before = filesThere();
      final export = files().exportPanel();
      c.dispose();
      dialogs.last.answer(inDir('b.pgpanel'));
      expect(await export, isNull);

      c = container();
      final pick = files().pickFile();
      c.dispose();
      dialogs.last.answer(inDir('a.pgpanel'));
      expect(await pick, isNull);

      c = container();
      final failing = files().pickFile();
      c.dispose();
      dialogs.last.fail(const ProcessException('powershell', []));
      expect(await failing, isNull);
      expect(filesThere(), before);
      expect(logged, isEmpty);
    });

    test('the project can change', () async {
      final export = files().exportPanel();
      c.read(projectStateProvider.notifier).newProject();
      dialogs.last.answer(inDir('a.pgpanel'));
      expect((await export)!.saved, isTrue);
      final pick = files().pickFile();
      c.read(projectStateProvider.notifier).newProject();
      dialogs.last.answer(inDir('a.pgpanel'));
      expect((await pick)!.content, isA<PanelFile>());
      files().addPages('a.pgpanel', file());
      expect(c.read(projectStateProvider).isDirty, isFalse);
    });

    test('one that cannot be opened is told in the event log', () async {
      final export = files().exportPanel();
      dialogs.last.fail(const ProcessException('powershell', [], 'blocked'));
      expect(await export, isNull);
      expect(events().single.$1, LogSeverity.error);
      expect(
        events().single.$2,
        startsWith('Failed to open the file picker: '),
      );
      expect(c.read(panelFileProvider), isFalse);
    });
  });
}

ScheduledTask _task(String name) => ScheduledTask(
  id: name,
  name: name,
  command: 'ABC:1',
  commandLabel: 'Contrast 40',
  entryId: 'contrast',
  value: 40,
  target: ScheduleTarget.all,
  scheduleType: ScheduleType.once,
  oneTimeAt: DateTime(2100),
);
