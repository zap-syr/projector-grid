// The window prefs, the Monitoring view and the recent projects read each key
// (or entry) on its own: a wrong type costs that one value, the file is not
// moved aside, and the log names the key, never the value.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/core/services/app_log_file.dart';
import 'package:projector_grid/core/services/window_prefs_service.dart';
import 'package:projector_grid/features/workspace/domain/monitoring_table_columns.dart';
import 'package:projector_grid/features/workspace/domain/monitoring_view_settings.dart';
import 'package:projector_grid/features/workspace/presentation/providers/monitoring_view_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/project_provider.dart';

import '../helpers/fake_protocol_service.dart';
import '../helpers/provider_harness.dart';
import '../helpers/test_config_dir.dart';

const _secret = 'hunter2-PASSWORD-xyz';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final configDir = useTempConfigDir();
  late List<String> warnings;

  setUp(() {
    warnings = [];
    AppLog.debugOnWarn = warnings.add;
  });
  tearDown(() => AppLog.debugOnWarn = null);

  File file(String name) =>
      File('${configDir().path}${Platform.pathSeparator}$name');

  List<String> quarantined() => [
    for (final f in configDir().listSync())
      if (f.path.contains('.bad-')) f.path,
  ];

  void noLogOfValues() {
    final all = warnings.join('\n');
    expect(all, isNot(contains(_secret)));
  }

  // ---------------------------------------------------------- window prefs

  group('window_prefs.json', () {
    const good = <String, Object?>{
      'width': 1200.0,
      'height': 800.0,
      'x': 40.0,
      'y': 30.0,
      'isMaximized': true,
    };

    WindowPrefs? load(Map<String, Object?> json) {
      file('window_prefs.json').writeAsStringSync(jsonEncode(json));
      return WindowPrefsService.load();
    }

    test('a good file loads', () {
      final p = load(good)!;
      expect(
        (p.width, p.height, p.x, p.y, p.isMaximized),
        (1200.0, 800.0, 40.0, 30.0, true),
      );
      expect(warnings, isEmpty);
    });

    test('whole numbers are fine as sizes', () {
      final p = load({...good, 'width': 1200, 'x': -5})!;
      expect(p.width, 1200.0);
      expect(p.x, -5.0);
    });

    test('a wrong maximized flag only leaves it off, the geometry stays', () {
      for (final wrong in <Object?>['true', 1, [], {}, _secret]) {
        warnings.clear();
        final p = load({...good, 'isMaximized': wrong})!;
        expect(p.isMaximized, isFalse, reason: jsonEncode(wrong));
        expect((p.width, p.height, p.x, p.y), (1200.0, 800.0, 40.0, 30.0));
        expect(
          warnings.where((w) => w.contains('"isMaximized"')),
          hasLength(1),
        );
        expect(quarantined(), isEmpty);
        expect(file('window_prefs.json').existsSync(), isTrue);
        noLogOfValues();
      }
    });

    for (final key in ['width', 'height', 'x', 'y']) {
      test('a wrong $key is a missing one: no geometry, the file is kept', () {
        for (final wrong in <Object?>['1200', true, [], {}, _secret]) {
          warnings.clear();
          expect(
            load({...good, key: wrong}),
            isNull,
            reason: jsonEncode(wrong),
          );
          expect(warnings.where((w) => w.contains('"$key"')), hasLength(1));
          expect(quarantined(), isEmpty, reason: 'not moved aside');
          expect(file('window_prefs.json').existsSync(), isTrue);
          noLogOfValues();
        }
      });
    }

    test('a size or position outside what a display can have is no '
        'geometry, with one warning (QA-038)', () {
      for (final (key, value) in <(String, Object)>[
        ('width', 20001),
        ('width', 1e308),
        ('height', 20001.5),
        ('height', 1e308),
        ('width', 399),
        ('height', 299),
        ('x', 20001),
        ('y', -20001),
      ]) {
        warnings.clear();
        expect(load({...good, key: value}), isNull, reason: '$key = $value');
        expect(
          warnings.where((w) => w.contains('Window prefs')),
          hasLength(1),
          reason: '$key = $value: $warnings',
        );
        expect(quarantined(), isEmpty);
        expect(file('window_prefs.json').existsSync(), isTrue);
      }
    });

    test('a number that decodes to infinity is no geometry either', () {
      file('window_prefs.json').writeAsStringSync(
        '{"width":1e400,"height":900,"x":10,"y":10,"isMaximized":false}',
      );
      expect(WindowPrefsService.load(), isNull);
      expect(warnings.where((w) => w.contains('"width"')), hasLength(1));
      expect(quarantined(), isEmpty);
    });

    test('the edges of the range are kept', () {
      final p = load({
        ...good,
        'width': 20000,
        'height': 20000,
        'x': -20000,
        'y': 20000,
      })!;
      expect(
        (p.width, p.height, p.x, p.y),
        (20000.0, 20000.0, -20000.0, 20000.0),
      );
      expect(warnings, isEmpty);
    });

    test('a missing or null key is no geometry, with no log line', () {
      expect(load({'width': 1200.0, 'height': 800.0}), isNull);
      expect(load({...good, 'x': null}), isNull);
      expect(warnings, isEmpty);
    });

    test('invalid JSON and a root that is not an object are still moved '
        'aside', () {
      file('window_prefs.json').writeAsStringSync('{"width": 12');
      expect(WindowPrefsService.load(), isNull);
      expect(quarantined(), hasLength(1));
      file('window_prefs.json').writeAsStringSync('[1, 2]');
      expect(WindowPrefsService.load(), isNull);
      expect(quarantined(), hasLength(2));
    });
  });

  // -------------------------------------------------------- monitoring view

  group('monitoring_view.json', () {
    const good = <String, Object?>{
      'mode': 'cards',
      'cardDensity': 'compact',
      'groupByGroup': false,
      'columns': ['projector', 'power'],
      'columnWidths': {'projector': 180.0},
      'sortColumnId': 'power',
      'sortAscending': false,
      'collapsed': ['g1'],
    };

    MonitoringViewSettings load(Map<String, Object?> json) {
      file('monitoring_view.json').writeAsStringSync(jsonEncode(json));
      final c = ProviderContainer();
      addTearDown(c.dispose);
      return c.read(monitoringViewProvider);
    }

    final baseline = MonitoringViewSettings.fromJson(
      jsonDecode(jsonEncode(good)) as Map<String, dynamic>,
    ).toJson();
    final defaults = const MonitoringViewSettings().toJson();

    const bool_ = <Object?>['false', 1, [], {}, _secret];
    const enum_ = <Object?>['bogus', 7, true, [], {}];
    const list_ = <Object?>['x', 5, true, {}];
    const map_ = <Object?>['x', 5, true, []];
    const text_ = <Object?>[5, true, [], {}];
    final bad = <String, List<Object?>>{
      'mode': enum_,
      'cardDensity': enum_,
      'groupByGroup': bool_,
      'columns': list_,
      'columnWidths': map_,
      'sortColumnId': text_,
      'sortAscending': bool_,
      'collapsed': list_,
    };

    test('the table holds a non-default value for every key', () {
      for (final key in defaults.keys) {
        expect(baseline[key], isNot(equals(defaults[key])), reason: key);
      }
      expect(bad.keys.toSet(), defaults.keys.toSet());
    });

    for (final MapEntry(:key, value: wrongs) in bad.entries) {
      test('$key of the wrong type resets only $key', () {
        for (final wrong in wrongs) {
          warnings.clear();
          final loaded = load({...good, key: wrong}).toJson();
          expect(loaded[key], equals(defaults[key]), reason: jsonEncode(wrong));
          for (final other in baseline.keys.where((k) => k != key)) {
            expect(
              loaded[other],
              equals(baseline[other]),
              reason: '$other changed with $key = ${jsonEncode(wrong)}',
            );
          }
          expect(quarantined(), isEmpty);
          expect(file('monitoring_view.json').existsSync(), isTrue);
          expect(
            warnings.where((w) => w.contains('"$key"')),
            hasLength(1),
            reason: '$key = ${jsonEncode(wrong)}: $warnings',
          );
          noLogOfValues();
        }
      });
    }

    test('entries of a list or a map that are not usable are left out, the '
        'rest stay', () {
      final s = load({
        ...good,
        'columns': ['projector', 5, 'power', null, _secret.length],
        'columnWidths': {'projector': 180.0, 'power': 'wide', 'ip': 90},
        'collapsed': ['g1', {}, 7],
      });
      expect(s.columns, ['projector', 'power']);
      expect(s.columnWidths, {'projector': 180.0, 'ip': 90.0});
      expect(s.collapsed, {'g1'});
      expect(
        warnings.where((w) => w.contains('"columns"')),
        hasLength(1),
        reason: 'one line per key',
      );
      expect(warnings.where((w) => w.contains('"columnWidths"')), hasLength(1));
      expect(warnings.where((w) => w.contains('"collapsed"')), hasLength(1));
      expect(quarantined(), isEmpty);
    });

    test('a width is kept only within what the table allows (QA-037)', () {
      final s = load({
        ...good,
        'columnWidths': {
          'min': kMonitoringTableMinColumnWidth,
          'max': kMonitoringTableMaxColumnWidth,
          'middle': 200,
          'below': kMonitoringTableMinColumnWidth - 0.5,
          'above': kMonitoringTableMaxColumnWidth + 0.5,
          'zero': 0,
          'negative': -80,
          'huge': 1e9,
          'text': _secret,
        },
      });
      expect(s.columnWidths, {
        'min': kMonitoringTableMinColumnWidth,
        'max': kMonitoringTableMaxColumnWidth,
        'middle': 200.0,
      });
      final lines = warnings
          .where((w) => w.contains('"columnWidths"'))
          .toList();
      expect(lines, hasLength(1), reason: 'one line for the key: $warnings');
      expect(lines.single, contains('6 entries'));
      for (final value in ['-80', '1000000000', _secret, 'huge']) {
        expect(warnings.join('\n'), isNot(contains(value)));
      }
      expect(quarantined(), isEmpty);
    });

    test('a sort column that left the catalogue is still the projector', () {
      expect(
        load({...good, 'sortColumnId': 'no-such-column'}).sortColumnId,
        'projector',
      );
      expect(
        warnings,
        isEmpty,
        reason: 'text of the right type is not a reset',
      );
    });

    test('null and missing keys are the defaults, with no log line', () {
      final s = load({'mode': 'cards', 'groupByGroup': null});
      expect(s.mode, MonitoringViewMode.cards);
      expect(s.groupByGroup, isTrue);
      expect(warnings, isEmpty);
    });

    test('the next change writes a whole valid file', () {
      file('monitoring_view.json')
          .writeAsStringSync(jsonEncode({...good, 'groupByGroup': 'no'}));
      final c = ProviderContainer();
      addTearDown(c.dispose);
      c.read(monitoringViewProvider.notifier).setMode(MonitoringViewMode.table);
      final saved =
          jsonDecode(file('monitoring_view.json').readAsStringSync()) as Map;
      expect(saved['groupByGroup'], true);
      expect(saved['sortColumnId'], 'power');
      expect(saved['mode'], 'table');
    });

    test('invalid JSON and a root that is not an object are still moved '
        'aside', () {
      file('monitoring_view.json').writeAsStringSync('{"mode": "ca');
      expect(
        ProviderContainer().read(monitoringViewProvider).mode,
        MonitoringViewMode.table,
      );
      expect(quarantined(), hasLength(1));
      file('monitoring_view.json').writeAsStringSync('"cards"');
      ProviderContainer().read(monitoringViewProvider);
      expect(quarantined(), hasLength(2));
    });
  });

  // -------------------------------------------------------- recent projects

  group('recent.json', () {
    ProviderContainer projectContainer() {
      final c = makeContainer(FakeProtocolService());
      c.listen(projectStateProvider, (_, _) {});
      return c;
    }

    String project(String name) {
      final f = file(name)..writeAsStringSync('{}');
      return f.path;
    }

    test('an entry that is not text is dropped on its own, the others '
        'stay', () {
      final a = project('a.pgrid');
      final b = project('b.pgrid');
      file('recent.json').writeAsStringSync(
        jsonEncode([
          a,
          5,
          null,
          b,
          {'x': _secret},
          true,
        ]),
      );
      final recent = projectContainer()
          .read(projectStateProvider)
          .recentProjects;
      expect(recent, [a, b]);
      expect(quarantined(), isEmpty);
      expect(file('recent.json').existsSync(), isTrue);
      expect(
        warnings.where((w) => w.contains('Recent projects')),
        hasLength(1),
      );
      expect(warnings.single, contains('4 entries'));
      noLogOfValues();
    });

    test('a good list logs nothing and keeps only files that exist', () {
      final a = project('a.pgrid');
      file('recent.json').writeAsStringSync(
        jsonEncode([
          a,
          '${configDir().path}${Platform.pathSeparator}gone.pgrid',
        ]),
      );
      expect(projectContainer().read(projectStateProvider).recentProjects, [a]);
      expect(warnings, isEmpty);
    });

    test('invalid JSON and a root that is not a list are still moved '
        'aside', () {
      file('recent.json').writeAsStringSync('["a", ');
      expect(
        projectContainer().read(projectStateProvider).recentProjects,
        isEmpty,
      );
      expect(quarantined(), hasLength(1));
      file('recent.json').writeAsStringSync('{"a": 1}');
      expect(
        projectContainer().read(projectStateProvider).recentProjects,
        isEmpty,
      );
      expect(quarantined(), hasLength(2));
    });
  });
}
