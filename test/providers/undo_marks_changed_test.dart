import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/features/workspace/domain/projector_group.dart';
import 'package:projector_grid/features/workspace/presentation/providers/project_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';

import '../helpers/fake_protocol_service.dart';
import '../helpers/test_config_dir.dart';

/// An undo or a redo right after a save changes the project against its file.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final configDir = useTempConfigDir();

  late ProviderContainer c;

  ProjectStateNotifier project() => c.read(projectStateProvider.notifier);
  WorkspaceNotifier workspace() => c.read(workspaceProvider.notifier);
  bool changed() => c.read(projectStateProvider).isDirty;
  List<String> groups() => [for (final g in workspace().groups) g.name];

  setUp(() async {
    final path = '${configDir().path}${Platform.pathSeparator}a.pgrid';
    File(path).writeAsStringSync(
      jsonEncode({
        'version': 2,
        'groups': [
          {'id': 'g', 'name': 'g', 'color': 0},
        ],
        'nodes': [],
      }),
    );
    c = ProviderContainer(
      overrides: [
        protocolServiceProvider.overrideWithValue(FakeProtocolService()),
      ],
    );
    addTearDown(c.dispose);
    c.listen(projectStateProvider, (_, _) {});
    await project().openProject(path);
    await pumpEventQueue();
  });

  for (final (name, edit, before, after) in [
    (
      'a new group',
      () => workspace().addGroup(
        const ProjectorGroup(id: 'x', name: 'x', color: 0),
      ),
      ['g'],
      ['g', 'x'],
    ),
    ('a deleted group', () => workspace().deleteGroup('g'), ['g'], <String>[]),
    (
      'a renamed group',
      () => workspace().updateGroup(
        workspace().groups.single.copyWith(name: 'new'),
      ),
      ['g'],
      ['new'],
    ),
  ]) {
    test('undo and redo of $name mark the project as changed', () async {
      edit();
      await project().saveProject();
      expect(changed(), isFalse);

      workspace().undo();
      expect(groups(), before);
      expect(changed(), isTrue);

      await project().saveProject();
      expect(changed(), isFalse);
      workspace().redo();
      expect(groups(), after);
      expect(changed(), isTrue);
    });
  }
}
