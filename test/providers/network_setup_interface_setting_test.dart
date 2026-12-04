import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/features/workspace/presentation/providers/app_settings_provider.dart';

import '../helpers/test_config_dir.dart';

void main() {
  final configDir = useTempConfigDir();

  ProviderContainer container() {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    return c;
  }

  File settingsFile() =>
      File('${configDir().path}${Platform.pathSeparator}app_settings.json');

  test('nothing is remembered by default', () {
    expect(container().read(appSettingsProvider).networkSetupInterface, isNull);
  });

  test('the interface is saved and read back on the next launch', () {
    container()
        .read(appSettingsProvider.notifier)
        .setNetworkSetupInterface('10.0.4.9');

    expect(
      container().read(appSettingsProvider).networkSetupInterface,
      '10.0.4.9',
    );
    final json = jsonDecode(settingsFile().readAsStringSync()) as Map;
    expect(json['networkSetupInterface'], '10.0.4.9');
  });

  test('a missing key, a number and an empty string are none, the rest '
      'still loads', () {
    for (final value in <Object?>[null, 5, '', true, []]) {
      settingsFile().writeAsStringSync(
        jsonEncode({
          'themeMode': 'light',
          'pollingIntervalSeconds': 90,
          'networkSetupInterface': value,
        }),
      );
      final s = container().read(appSettingsProvider);
      expect(s.networkSetupInterface, isNull, reason: jsonEncode(value));
      expect(s.themeMode.name, 'light');
      expect(s.pollingIntervalSeconds, 90);
    }

    settingsFile().writeAsStringSync(jsonEncode({'themeMode': 'light'}));
    final s = container().read(appSettingsProvider);
    expect(s.networkSetupInterface, isNull);
    expect(s.themeMode.name, 'light');
  });

  test('setting the same address again does not write the file', () {
    final notifier = container().read(appSettingsProvider.notifier)
      ..setNetworkSetupInterface('10.0.4.9');
    settingsFile().deleteSync();

    notifier.setNetworkSetupInterface('10.0.4.9');
    expect(settingsFile().existsSync(), isFalse);

    notifier.setNetworkSetupInterface('192.168.0.5');
    expect(settingsFile().existsSync(), isTrue);
  });
}
