import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/features/workspace/domain/monitoring_view_settings.dart';
import 'package:projector_grid/features/workspace/presentation/providers/app_settings_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/command_panel_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/custom_commands_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/monitoring_view_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/project_provider.dart';

import '../helpers/fake_protocol_service.dart';
import '../helpers/held_config_file.dart';
import '../helpers/provider_harness.dart';
import '../helpers/test_config_dir.dart';

/// A settings file that another program holds while the app starts must not
/// end as the defaults the app shows meanwhile.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final configDir = useTempConfigDir();

  File file(String name) =>
      File('${configDir().path}${Platform.pathSeparator}$name');

  List<String> copies(String name) => [
    for (final e in configDir().listSync())
      if (e is File && e.path.contains('$name.bad-')) e.readAsStringSync(),
  ];

  ProviderContainer container() {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    return c;
  }

  const commands = [
    {'id': '1', 'name': 'Dyn', 'command': 'OAD:1'},
  ];

  group('command_panel.json', () {
    test('held at startup: the file stays, an edit keeps a copy of it', () {
      // A panel of the user's own: the migrated one plus a command.
      container().read(customCommandsProvider.notifier).add('Mine', 'OAD:1');
      final mine = file('command_panel.json').readAsStringSync();

      final lock = HeldConfigFile(file('command_panel.json').path);
      final c = container();
      lock.run(() => c.read(commandPanelProvider));
      expect(c.read(customCommandsProvider), isEmpty);
      lock.release();
      // Nothing was changed by the user, so nothing was written.
      expect(file('command_panel.json').readAsStringSync(), mine);
      expect(copies('command_panel.json'), isEmpty);

      c.read(customCommandsProvider.notifier).add('New', 'OAD:2');

      expect(copies('command_panel.json'), [mine]);
      expect(file('command_panel.json').readAsStringSync(), contains('New'));
    });

    test('held at startup: a start after it has the panel of the user', () {
      container().read(customCommandsProvider.notifier).add('Mine', 'OAD:1');

      final lock = HeldConfigFile(file('command_panel.json').path);
      final held = container();
      lock.run(() => held.read(commandPanelProvider));
      lock.release();

      expect(container().read(customCommandsProvider).map((c) => c.name), [
        'Mine',
      ]);
    });

    test('held at startup, and an import then cannot be saved: the panel of '
        'the user stays under its name', () {
      container().read(customCommandsProvider.notifier).add('Mine', 'OAD:1');
      final lock = HeldConfigFile(file('command_panel.json').path);
      final c = container();
      lock.run(() => c.read(commandPanelProvider));
      lock.release();
      final imported = c.read(commandPanelProvider);
      final tmp = HeldConfigFile(
        '${file('command_panel.json').path}.tmp',
        readable: true,
      );

      expect(
        () => tmp.run(
          () =>
              c.read(commandPanelProvider.notifier).replaceOnceSaved(imported),
        ),
        throwsA(isA<FileSystemException>()),
      );

      expect(copies('command_panel.json'), isEmpty);
      expect(container().read(customCommandsProvider).map((c) => c.name), [
        'Mine',
      ]);
    });

    test('old commands held at the first start: the panel is not saved, the '
        'next start has them all', () {
      file('custom_commands.json').writeAsStringSync(jsonEncode(commands));
      final lock = HeldConfigFile(file('custom_commands.json').path);
      final c = container();
      lock.run(() => c.read(commandPanelProvider));
      lock.release();

      expect(file('command_panel.json').existsSync(), isFalse);
      expect(container().read(customCommandsProvider).map((c) => c.name), [
        'Dyn',
      ]);
      expect(file('command_panel.json').existsSync(), isTrue);
    });
  });

  test(
    'app_settings.json held at startup keeps a copy at the first change',
    () {
      const mine = '{"pollingIntervalSeconds": 45, "themeMode": "light"}';
      file('app_settings.json').writeAsStringSync(mine);
      final lock = HeldConfigFile(file('app_settings.json').path);
      final c = container();
      expect(
        lock.run(() => c.read(appSettingsProvider).themeMode),
        ThemeMode.dark,
      );
      lock.release();
      expect(file('app_settings.json').readAsStringSync(), mine);

      c.read(appSettingsProvider.notifier).setShowLogs(true);

      expect(copies('app_settings.json'), [mine]);
    },
  );

  test(
    'monitoring_view.json held at startup keeps a copy at the first change',
    () {
      const mine = '{"mode": "cards"}';
      file('monitoring_view.json').writeAsStringSync(mine);
      final lock = HeldConfigFile(file('monitoring_view.json').path);
      final c = container();
      expect(
        lock.run(() => c.read(monitoringViewProvider).mode),
        MonitoringViewMode.table,
      );
      lock.release();

      c.read(monitoringViewProvider.notifier).setGroupByGroup(true);

      expect(copies('monitoring_view.json'), [mine]);
    },
  );

  test('recent.json held at startup keeps a copy at the first change', () {
    final project = file('a.pgrid')..writeAsStringSync('{}');
    final mine = jsonEncode([project.path]);
    file('recent.json').writeAsStringSync(mine);
    final lock = HeldConfigFile(file('recent.json').path);
    final c = makeContainer(FakeProtocolService());
    lock.run(() => c.listen(projectStateProvider, (_, _) {}));
    expect(c.read(projectStateProvider).recentProjects, isEmpty);
    lock.release();

    c.read(projectStateProvider.notifier).clearRecentProjects();

    expect(copies('recent.json'), [mine]);
  });
}
