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

  test('the Free grid preferences start as they always were', () {
    final s = container().read(appSettingsProvider);
    expect(s.freeGridCursorOn, isTrue);
    expect(s.freeGridLivePreview, isTrue);
    expect(s.freeGridOverlayRgb, 0x00FF00);
  });

  test('the cursor, the live preview and the overlay colour are saved and '
      'read back', () {
    final first = container();
    first.read(appSettingsProvider.notifier)
      ..setFreeGridCursorOn(false)
      ..setFreeGridLivePreview(false)
      ..setFreeGridOverlayRgb(0xFF0000);

    // A fresh container reads the file again, as the next launch.
    final s = container().read(appSettingsProvider);
    expect(s.freeGridCursorOn, isFalse);
    expect(s.freeGridLivePreview, isFalse);
    expect(s.freeGridOverlayRgb, 0xFF0000);

    final json = jsonDecode(settingsFile().readAsStringSync()) as Map;
    expect(json['freeGridCursorOn'], false);
    expect(json['freeGridLivePreview'], false);
    expect(json['freeGridOverlayRgb'], 0xFF0000);
    // The grid overlay switch is not a preference: nothing of it is saved.
    expect(json.keys.where((k) => (k as String).contains('Overlay')), [
      'freeGridOverlayRgb',
    ]);
  });

  test('a settings file without the keys loads the defaults', () {
    settingsFile().writeAsStringSync(
      jsonEncode({'themeMode': 'light', 'pollingIntervalSeconds': 90}),
    );
    final s = container().read(appSettingsProvider);
    expect(s.themeMode.name, 'light');
    expect(s.freeGridCursorOn, isTrue);
    expect(s.freeGridLivePreview, isTrue);
    expect(s.freeGridOverlayRgb, 0x00FF00);
  });

  test('an overlay colour outside 0 to 0xFFFFFF is held to it', () {
    settingsFile().writeAsStringSync(jsonEncode({'freeGridOverlayRgb': -5}));
    expect(container().read(appSettingsProvider).freeGridOverlayRgb, 0);
    settingsFile().writeAsStringSync(
      jsonEncode({'freeGridOverlayRgb': 0x1000000}),
    );
    expect(container().read(appSettingsProvider).freeGridOverlayRgb, 0xFFFFFF);
  });
}
