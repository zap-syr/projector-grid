// One wrongly typed key in app_settings.json costs that key only (QA-034).

import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/core/services/app_log_file.dart';
import 'package:projector_grid/features/workspace/presentation/providers/app_settings_provider.dart';

import '../helpers/test_config_dir.dart';

/// Every top-level key with a value that is not the default.
const Map<String, Object?> _good = {
  'pollingIntervalSeconds': 90,
  'themeMode': 'light',
  'oscActive': true,
  'oscNetworkDevice': 'eth0',
  'oscReceivePort': 8100,
  'oscSendIp': '10.0.0.5',
  'oscSendPort': 9100,
  'showLogs': true,
  'isMonitoringView': true,
  'eventLogHeight': 300.5,
  'webEnabled': true,
  'webPort': 9090,
  'webUrlIp': '10.0.0.9',
  'webViewerPinHash': 'viewer-secret-hash',
  'webAllowControl': true,
  'webOperatorPinHash': 'operator-secret-hash',
  'monitoringFitToWidth': false,
  'monitoringDensity': 'compact',
  'alignmentPreset': 'color',
  'alignmentFocusedPattern': 'OTS:02',
  'alignmentOthersPattern': 'OTS:03',
  'alignmentShowNeighbours': true,
  'alignmentDiagonals': true,
  'alignmentStepOrder': 'ip',
  'pendingFadeRestores': {
    '10.0.0.1': {'in': '0.5', 'out': '1.0'},
  },
  'lastProjectorLogin': 'admin1',
  'lastProjectorPassword': 'panasonic',
  'freeGridCursorOn': false,
  'freeGridLivePreview': false,
  'freeGridOverlayRgb': 0xFF0000,
  'networkSetupInterface': '10.0.0.7',
  'checkForUpdatesAtStartup': false,
  'skippedUpdateVersion': '2.2.0',
  'alerts': {
    'enabled': ['offline'],
    'intake': {'warm': 31.0, 'hot': 41.0},
    'exhaust': {'warm': 51.0, 'hot': 61.0},
    'desktopNotification': false,
    'desktopNotifyFor': 'all',
    'sound': true,
    'soundFor': 'all',
    'osc': false,
    'grouping': 'alert',
    'byProjectGroups': false,
  },
  'confirmations': {
    'desktop': {
      'power': 'always',
      'shutter': 'twoOrMore',
      'lensHome': 'always',
      'lensSteps': 'twoOrMore',
      'testPattern': 'always',
      'input': 'always',
      'customCommands': 'twoOrMore',
    },
    'web': {
      'power': 'never',
      'shutter': 'always',
      'lensHome': 'never',
      'lensSteps': 'always',
      'testPattern': 'never',
      'input': 'never',
    },
    'askWhenHidden': false,
  },
};

const _bool = <Object?>['false', 1, 0.5, [], {}];
const _int = <Object?>['5', 5.5, true, [], {}];
const _double = <Object?>['5', true, [], {}];
const _text = <Object?>[5, true, 1.5, [], {}];
const _enum = <Object?>['bogus', 7, true, [], {}];
const _object = <Object?>['x', 5, true, []];

/// The keys that carry a secret: the log never names their value.
const _secret = {
  'webViewerPinHash',
  'webOperatorPinHash',
  'lastProjectorPassword',
};

/// The switch that goes off with the PIN hash it needs.
const _switchOfPin = {
  'webViewerPinHash': 'webEnabled',
  'webOperatorPinHash': 'webAllowControl',
};

/// Wrong values per top-level key.
const Map<String, List<Object?>> _bad = {
  'pollingIntervalSeconds': _int,
  'themeMode': _enum,
  'oscActive': _bool,
  'oscNetworkDevice': _text,
  'oscReceivePort': _int,
  'oscSendIp': _text,
  'oscSendPort': _int,
  'showLogs': _bool,
  'isMonitoringView': _bool,
  'eventLogHeight': _double,
  'webEnabled': _bool,
  'webPort': _int,
  'webUrlIp': _text,
  'webViewerPinHash': _text,
  'webAllowControl': _bool,
  'webOperatorPinHash': _text,
  'monitoringFitToWidth': _bool,
  'monitoringDensity': _enum,
  'alignmentPreset': _enum,
  'alignmentFocusedPattern': _text,
  'alignmentOthersPattern': _text,
  'alignmentShowNeighbours': _bool,
  'alignmentDiagonals': _bool,
  'alignmentStepOrder': _enum,
  'pendingFadeRestores': _object,
  'lastProjectorLogin': _text,
  'lastProjectorPassword': _text,
  'freeGridCursorOn': _bool,
  'freeGridLivePreview': _bool,
  'freeGridOverlayRgb': _int,
  'networkSetupInterface': _text,
  'checkForUpdatesAtStartup': _bool,
  'skippedUpdateVersion': _text,
  'alerts': _object,
  'confirmations': _object,
};

/// Wrong values per key of the alert settings.
const Map<String, List<Object?>> _badAlerts = {
  'enabled': <Object?>['x', 5, true, {}],
  'intake': _object,
  'exhaust': _object,
  'desktopNotification': _bool,
  'desktopNotifyFor': _enum,
  'sound': _bool,
  'soundFor': _enum,
  'osc': _bool,
  'grouping': _enum,
  'byProjectGroups': _bool,
};

/// Wrong values per key of the confirmation policy, by the path to it.
const Map<String, List<Object?>> _badConfirmations = {
  'askWhenHidden': _bool,
  'desktop': _object,
  'web': _object,
};

/// The groups inside `desktop` and `web`.
const _desktopGroups = [
  'power',
  'shutter',
  'lensHome',
  'lensSteps',
  'testPattern',
  'input',
  'customCommands',
];
const _webGroups = [
  'power',
  'shutter',
  'lensHome',
  'lensSteps',
  'testPattern',
  'input',
];

void main() {
  final configDir = useTempConfigDir();
  late List<String> warnings;

  setUp(() {
    warnings = [];
    AppLog.debugOnWarn = warnings.add;
  });
  tearDown(() => AppLog.debugOnWarn = null);

  File settingsFile() =>
      File('${configDir().path}${Platform.pathSeparator}app_settings.json');

  List<String> quarantined() => [
    for (final f in configDir().listSync())
      if (f.path.contains('.bad-')) f.path,
  ];

  /// What the app loads from a file holding [json].
  Map<String, dynamic> load(Map<String, Object?> json) {
    settingsFile().writeAsStringSync(jsonEncode(json));
    final c = ProviderContainer();
    addTearDown(c.dispose);
    return c.read(appSettingsProvider).toJson();
  }

  final baseline = AppSettings.fromJson(
    jsonDecode(jsonEncode(_good)) as Map<String, dynamic>,
  ).toJson();
  final defaults = const AppSettings().toJson();

  test('the table holds a non-default value for every key', () {
    // So a key that went back to its default shows in the other tests.
    for (final key in defaults.keys) {
      expect(_good.containsKey(key), isTrue, reason: '$key is not in _good');
      expect(baseline[key], isNot(equals(defaults[key])), reason: key);
    }
    expect(_bad.keys.toSet(), defaults.keys.toSet());
  });

  for (final MapEntry(:key, value: wrongs) in _bad.entries) {
    test('$key of the wrong type resets only $key', () {
      for (final wrong in wrongs) {
        warnings.clear();
        final loaded = load({..._good, key: wrong});
        expect(
          loaded[key],
          equals(defaults[key]),
          reason: '$key = ${jsonEncode(wrong)}',
        );
        // A damaged PIN hash takes its switch off (see the Web Access group).
        final switchOff = _switchOfPin[key];
        for (final other in baseline.keys.where((k) => k != key)) {
          expect(
            loaded[other],
            other == switchOff ? isFalse : equals(baseline[other]),
            reason: '$other changed with $key = ${jsonEncode(wrong)}',
          );
        }
        expect(quarantined(), isEmpty, reason: 'the file is kept');
        expect(settingsFile().existsSync(), isTrue);
        expect(
          warnings.where((w) => w.contains('"$key"')),
          hasLength(1),
          reason: 'one log line for $key = ${jsonEncode(wrong)}: $warnings',
        );
      }
    });
  }

  for (final MapEntry(:key, value: wrongs) in _badAlerts.entries) {
    test('alerts.$key of the wrong type resets only that key', () {
      final goodAlerts = _good['alerts']! as Map<String, Object?>;
      final baseAlerts = baseline['alerts'] as Map<String, dynamic>;
      final defaultAlerts = defaults['alerts'] as Map<String, dynamic>;
      for (final wrong in wrongs) {
        warnings.clear();
        final loaded = load({
          ..._good,
          'alerts': {...goodAlerts, key: wrong},
        });
        final alerts = loaded['alerts'] as Map<String, dynamic>;
        expect(
          alerts[key],
          equals(defaultAlerts[key]),
          reason: 'alerts.$key = ${jsonEncode(wrong)}',
        );
        for (final other in baseAlerts.keys.where((k) => k != key)) {
          expect(alerts[other], equals(baseAlerts[other]), reason: other);
        }
        for (final other in baseline.keys.where((k) => k != 'alerts')) {
          expect(loaded[other], equals(baseline[other]), reason: other);
        }
        expect(quarantined(), isEmpty);
        expect(
          warnings.where((w) => w.contains('"alerts.$key"')),
          hasLength(1),
        );
      }
    });
  }

  for (final MapEntry(:key, value: wrongs) in _badConfirmations.entries) {
    test('confirmations.$key of the wrong type resets only that key', () {
      final good = _good['confirmations']! as Map<String, Object?>;
      final base = baseline['confirmations'] as Map<String, dynamic>;
      final fallback = defaults['confirmations'] as Map<String, dynamic>;
      for (final wrong in wrongs) {
        warnings.clear();
        final loaded = load({
          ..._good,
          'confirmations': {...good, key: wrong},
        });
        final confirmations = loaded['confirmations'] as Map<String, dynamic>;
        expect(
          confirmations[key],
          equals(fallback[key]),
          reason: 'confirmations.$key = ${jsonEncode(wrong)}',
        );
        for (final other in base.keys.where((k) => k != key)) {
          expect(confirmations[other], equals(base[other]), reason: other);
        }
        for (final other in baseline.keys.where((k) => k != 'confirmations')) {
          expect(loaded[other], equals(baseline[other]), reason: other);
        }
        expect(quarantined(), isEmpty);
        expect(
          warnings.where((w) => w.contains('"confirmations.$key"')),
          hasLength(1),
        );
      }
    });
  }

  for (final (side, groups) in [
    ('desktop', _desktopGroups),
    ('web', _webGroups),
  ]) {
    for (final group in groups) {
      test('confirmations.$side.$group of the wrong type resets only that '
          'group', () {
        final good = _good['confirmations']! as Map<String, Object?>;
        final goodSide = good[side]! as Map<String, Object?>;
        final base =
            (baseline['confirmations'] as Map<String, dynamic>)[side]
                as Map<String, dynamic>;
        final fallback =
            (defaults['confirmations'] as Map<String, dynamic>)[side]
                as Map<String, dynamic>;
        for (final wrong in _enum) {
          warnings.clear();
          final loaded = load({
            ..._good,
            'confirmations': {
              ...good,
              side: {...goodSide, group: wrong},
            },
          });
          final confirmations = loaded['confirmations'] as Map<String, dynamic>;
          final loadedSide = confirmations[side] as Map<String, dynamic>;
          expect(
            loadedSide[group],
            equals(fallback[group]),
            reason: 'confirmations.$side.$group = ${jsonEncode(wrong)}',
          );
          for (final other in base.keys.where((k) => k != group)) {
            expect(loadedSide[other], equals(base[other]), reason: other);
          }
          final otherSide = side == 'desktop' ? 'web' : 'desktop';
          expect(
            confirmations[otherSide],
            equals((baseline['confirmations'] as Map)[otherSide]),
          );
          expect(confirmations['askWhenHidden'], isFalse);
          expect(
            warnings.where((w) => w.contains('"confirmations.$side.$group"')),
            hasLength(1),
          );
        }
      });
    }
  }

  test('a wrong threshold value resets that value, not its pair', () {
    final loaded = load({
      ..._good,
      'alerts': {
        ...(_good['alerts']! as Map<String, Object?>),
        'intake': {'warm': 'x', 'hot': 44.0},
      },
    });
    final intake = (loaded['alerts'] as Map<String, dynamic>)['intake'] as Map;
    expect(intake['hot'], 44.0);
    expect(intake['warm'], isNot('x'));
  });

  test('entries of a list or a map that cannot be used are left out, the '
      'rest stay', () {
    final loaded = load({
      ..._good,
      'pendingFadeRestores': {
        '10.0.0.1': {'in': '0.5', 'out': '1.0'},
        '10.0.0.2': {'in': 5, 'out': '1.0'},
        '10.0.0.3': 'x',
      },
      'alerts': {
        ...(_good['alerts']! as Map<String, Object?>),
        'enabled': ['offline', 7, 'error', 'no-such-rule'],
      },
    });
    expect((loaded['pendingFadeRestores'] as Map).keys, ['10.0.0.1']);
    expect((loaded['alerts'] as Map)['enabled'], ['offline', 'error']);
    expect(quarantined(), isEmpty);
    expect(
      warnings.where((w) => w.contains('pendingFadeRestores')),
      hasLength(1),
    );
    expect(warnings.where((w) => w.contains('alerts.enabled')), hasLength(1));
  });

  test('whole decimals count as whole numbers, other decimals do not', () {
    final loaded = load({
      ..._good,
      'freeGridOverlayRgb': 65280.0,
      'webPort': 9091.0,
      'oscReceivePort': 8000.5,
    });
    expect(loaded['freeGridOverlayRgb'], 65280);
    expect(loaded['webPort'], 9091);
    expect(loaded['oscReceivePort'], defaults['oscReceivePort']);
    // The one with a fraction is the only one that was logged.
    expect(warnings, hasLength(1));
    expect(warnings.single, contains('oscReceivePort'));
  });

  test('null and missing keys are the defaults, without a log line', () {
    final loaded = load({
      'themeMode': 'light',
      'webPort': null,
      'freeGridCursorOn': null,
    });
    expect(loaded['themeMode'], 'light');
    expect(loaded['webPort'], defaults['webPort']);
    expect(loaded['freeGridCursorOn'], true);
    expect(warnings, isEmpty);
  });

  test('the nullable keys keep a null and a missing key apart', () {
    // Missing: the geometry preset's other pattern. Present and null: none.
    expect(load({})['alignmentOthersPattern'], 'OTS:70');
    expect(
      load({'alignmentOthersPattern': null})['alignmentOthersPattern'],
      isNull,
    );
    expect(
      load({'alignmentOthersPattern': 5})['alignmentOthersPattern'],
      'OTS:70',
    );
  });

  test('the log line names the key and the kind of value, never the value, '
      'whatever the key', () {
    for (final key in _secret) {
      warnings.clear();
      load({..._good, key: 12345678});
      final lines = warnings.where((w) => w.contains('"$key"')).toList();
      expect(lines, hasLength(1), reason: key);
      expect(lines.single, contains('a whole number'));
      expect(warnings.join('\n'), isNot(contains('12345678')));
    }
    // Nor the good secrets next to it.
    warnings.clear();
    load({..._good, 'themeMode': 'bogus-theme'});
    final all = warnings.join('\n');
    expect(all, isNot(contains('bogus-theme')));
    expect(all, isNot(contains('secret-hash')));
    expect(all, isNot(contains('panasonic')));
  });

  group('Web Access with a damaged PIN key (QA-036)', () {
    test('a viewer PIN hash of the wrong type turns Web Access off', () {
      for (final wrong in <Object?>[12345, true, [], {}]) {
        warnings.clear();
        final loaded = load({
          'webEnabled': true,
          'webPort': 9090,
          'webViewerPinHash': wrong,
        });
        expect(loaded['webViewerPinHash'], isNull);
        expect(loaded['webEnabled'], isFalse, reason: jsonEncode(wrong));
        expect(loaded['webPort'], 9090, reason: 'the rest of it stays');
        expect(
          warnings.where((w) => w.contains('Web Access turned off')),
          hasLength(1),
        );
        expect(quarantined(), isEmpty);
      }
    });

    test('and a file that was saved that way stays off', () {
      settingsFile().writeAsStringSync(
        jsonEncode({'webEnabled': true, 'webViewerPinHash': 12345}),
      );
      final c = ProviderContainer();
      addTearDown(c.dispose);
      expect(c.read(appSettingsProvider).webEnabled, isFalse);
      c.read(appSettingsProvider.notifier).setWebPort(9100);
      final saved = jsonDecode(settingsFile().readAsStringSync()) as Map;
      expect(saved['webEnabled'], false);
      expect(saved['webViewerPinHash'], isNull);
    });

    test('a viewer PIN that is not there turns it off the same way', () {
      final loaded = load({'webEnabled': true});
      expect(loaded['webEnabled'], isFalse);
      expect(
        warnings.where((w) => w.contains('Web Access turned off')),
        hasLength(1),
      );
    });

    test('a viewer PIN that is there keeps it on, and off needs no line', () {
      expect(
        load({'webEnabled': true, 'webViewerPinHash': 'v1:abc'})['webEnabled'],
        isTrue,
      );
      expect(warnings, isEmpty);
      expect(
        load({'webEnabled': false, 'webViewerPinHash': 5})['webEnabled'],
        isFalse,
      );
      expect(warnings.where((w) => w.contains('turned off')), isEmpty);
    });

    test('an operator PIN hash of the wrong type turns Allow control off, '
        'Web Access stays', () {
      final loaded = load({
        'webEnabled': true,
        'webViewerPinHash': 'v1:abc',
        'webAllowControl': true,
        'webOperatorPinHash': 99,
      });
      expect(loaded['webEnabled'], isTrue);
      expect(loaded['webAllowControl'], isFalse);
      expect(loaded['webOperatorPinHash'], isNull);
      expect(
        warnings.where((w) => w.contains('Allow control turned off')),
        hasLength(1),
      );
    });

    test('the lines never hold a hash', () {
      load({
        'webEnabled': true,
        'webViewerPinHash': 7,
        'webAllowControl': true,
        'webOperatorPinHash': 'ok-operator-hash',
      });
      final all = warnings.join('\n');
      expect(all, isNot(contains('ok-operator-hash')));
    });
  });

  test('a file that is not valid JSON is still moved aside', () {
    settingsFile().writeAsStringSync('{"themeMode": "light",');
    final c = ProviderContainer();
    addTearDown(c.dispose);
    expect(c.read(appSettingsProvider).themeMode.name, 'dark');
    expect(settingsFile().existsSync(), isFalse);
    expect(quarantined(), hasLength(1));
  });

  test('a root that is not an object is still moved aside', () {
    settingsFile().writeAsStringSync('[1, 2, 3]');
    final c = ProviderContainer();
    addTearDown(c.dispose);
    expect(c.read(appSettingsProvider), isA<AppSettings>());
    expect(c.read(appSettingsProvider).pollingIntervalSeconds, 60);
    expect(settingsFile().existsSync(), isFalse);
    expect(quarantined(), hasLength(1));
  });

  test('a file with a wrong key is rewritten whole on the next change', () {
    settingsFile().writeAsStringSync(
      jsonEncode({'themeMode': 'light', 'freeGridCursorOn': 'false'}),
    );
    final c = ProviderContainer();
    addTearDown(c.dispose);
    c.read(appSettingsProvider.notifier).setWebPort(9100);
    final saved = jsonDecode(settingsFile().readAsStringSync()) as Map;
    expect(saved['themeMode'], 'light');
    expect(saved['freeGridCursorOn'], true);
    expect(saved['webPort'], 9100);
  });
}
