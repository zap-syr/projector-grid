import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/features/workspace/domain/projector_group.dart';
import 'package:projector_grid/features/workspace/presentation/providers/project_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/web_server_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';

import '../helpers/fake_protocol_service.dart';
import '../helpers/provider_harness.dart';
import '../helpers/test_config_dir.dart';

/// What one open page has received.
class _Page {
  _Page(WebServerNotifier web) {
    _sub = web.hub
        .subscribe('token', web.snapshotEvents())
        .listen((bytes) => _text.write(utf8.decode(bytes)));
  }

  late final StreamSubscription<List<int>> _sub;
  final _text = StringBuffer();

  /// The data of every event called [name].
  List<Map<String, Object?>> data(String name) {
    final lines = _text.toString().split('\n');
    return [
      for (var i = 0; i < lines.length - 1; i++)
        if (lines[i] == 'event: $name')
          jsonDecode(lines[i + 1].substring('data: '.length))
              as Map<String, Object?>,
    ];
  }

  Object? get generation => data('snapshot').single['generation'];

  Future<void> close() => _sub.cancel();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  useTempConfigDir();

  late Directory dir;
  late ProviderContainer c;
  late WebServerNotifier web;
  late String saveAs;

  String at(String name) => '${dir.path}${Platform.pathSeparator}$name';
  ProjectStateNotifier project() => c.read(projectStateProvider.notifier);

  Future<void> saveTo(String name) async {
    saveAs = at(name);
    expect(await project().saveProjectAs(), isTrue);
    await pumpEventQueue();
  }

  Future<void> open(String name) async {
    await project().openProject(at(name));
    await pumpEventQueue();
  }

  Future<_Page> connect() async {
    final page = _Page(web);
    addTearDown(page.close);
    await pumpEventQueue();
    return page;
  }

  setUp(() {
    dir = Directory.systemTemp.createTempSync('pg_web_project');
    addTearDown(() => dir.deleteSync(recursive: true));
    c = ProviderContainer(
      overrides: [
        protocolServiceProvider.overrideWithValue(FakeProtocolService()),
        projectSaveDialogProvider.overrideWithValue(
          ({
            required title,
            required defaultName,
            required filterLabel,
            required extension,
            initialDirectory,
          }) async => saveAs,
        ),
      ],
    );
    addTearDown(c.dispose);
    c.listen(projectStateProvider, (_, _) {});
    web = c.read(webServerProvider.notifier);
    c.read(workspaceProvider.notifier).setNodes([node('1')]);
  });

  test('the snapshot says which project it is, by a number', () async {
    final page = await connect();
    expect(page.generation, isA<int>());
  });

  test('Save As sends the new name and the same number', () async {
    await saveTo('a.pgrid');
    final page = await connect();

    await saveTo('b.pgrid');

    expect(page.data('project'), [
      {'name': 'b', 'generation': page.generation},
    ]);
  });

  test(
    'opening another project sends one event with a higher number',
    () async {
      await saveTo('a.pgrid');
      await saveTo('b.pgrid');
      final page = await connect();

      await open('a.pgrid');

      expect(page.data('project'), [
        {'name': 'a', 'generation': (page.generation! as int) + 1},
      ]);
    },
  );

  test('the same file opened again sends one too', () async {
    await saveTo('a.pgrid');
    final page = await connect();

    await open('a.pgrid');

    expect(page.data('project'), [
      {'name': 'a', 'generation': (page.generation! as int) + 1},
    ]);
  });

  test('a new project over an unsaved one sends it', () async {
    final page = await connect();

    project().newProject();
    await pumpEventQueue();

    expect(page.data('project'), [
      {'name': web.projectName, 'generation': (page.generation! as int) + 1},
    ]);
  });

  test('a change inside the project sends none', () async {
    final page = await connect();

    c
        .read(workspaceProvider.notifier)
        .addGroup(const ProjectorGroup(id: 'g', name: 'g', color: 0));
    await pumpEventQueue();

    expect(page.data('project'), isEmpty);
  });

  test('a page that connects later is told the number of then', () async {
    final first = await connect();
    project().newProject();
    await pumpEventQueue();

    final later = _Page(web);
    addTearDown(later.close);
    await pumpEventQueue();

    expect(later.generation, (first.generation! as int) + 1);
  });
}
