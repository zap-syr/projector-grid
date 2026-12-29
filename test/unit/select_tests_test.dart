import 'package:flutter_test/flutter_test.dart';

import '../../tool/select_tests.dart';

const _always = ['test/unit/scan_test.dart'];

const _tree = {
  'lib/a.dart': "import 'b.dart';",
  'lib/b.dart': "export 'src/c.dart' show C;",
  'lib/src/c.dart': "part 'c.g.dart';",
  'lib/src/c.g.dart': "part of 'c.dart';",
  'lib/x.dart': "import 'y.dart';",
  'lib/y.dart': "import 'x.dart';",
  'lib/io.dart':
      "import 'stub.dart'\n"
      "    if (dart.library.io) 'native.dart'\n"
      "    if (dart.library.js_interop) 'web.dart';",
  'lib/stub.dart': '',
  'lib/native.dart': '',
  'lib/web.dart': '',
  'lib/process.dart': '',
  'lib/orphan.dart': '',
  'tool/sim.dart': "import 'package:projector_grid/x.dart';",
  'tool/script.dart': "import 'package:projector_grid/a.dart';",
  'test/flutter_test_config.dart': "import 'helpers/guard.dart';",
  'test/helpers/guard.dart': "import 'package:projector_grid/process.dart';",
  'test/helpers/shared.dart': "import 'package:projector_grid/io.dart';",
  'test/unit/a_test.dart': "import 'package:projector_grid/a.dart';",
  'test/unit/io_test.dart': "import '../helpers/shared.dart';",
  'test/unit/sim_test.dart':
      "import '../../tool/sim.dart';\nimport '../helpers/shared.dart';",
  'test/unit/scan_test.dart': '',
};

const _allTests = [
  'test/unit/a_test.dart',
  'test/unit/io_test.dart',
  'test/unit/scan_test.dart',
  'test/unit/sim_test.dart',
];

Selection _select(List<Change>? changes) =>
    selectTests(_tree, changes, always: _always);

Change _changed(String path) => (path: path, gone: false);
Change _gone(String path) => (path: path, gone: true);

/// The tests a change of [paths] selects, without running everything.
List<String> _reached(List<String> paths) {
  final selection = _select([for (final p in paths) _changed(p)]);
  expect(selection.everything, isNull);
  return selection.tests;
}

void _expectEverything(Change change, String why) {
  final selection = _select([change]);
  expect(selection.everything, contains(why), reason: change.path);
  expect(selection.tests, _allTests, reason: change.path);
}

/// A literal naming something in the repository whose change does not by
/// itself run the test that reads it: a source, or a file the selector skips.
final _repoRead = RegExp(
  r'''['"](?:\./)?(?:(?:lib|tool|web_ui|installer|\.claude)/|test/(?!fixtures/))'''
  r'''|['"][^'"\n]*\.md['"]'''
  r'''|['"]CITATION\.cff'''
  r'''|(?:Directory|File)\(\s*['"](?:\./)?(?:lib|test|tool|web_ui|installer|\.claude|\.)['"]''',
);

void main() {
  group('directives', () {
    test('are imports, exports and parts with every conditional branch', () {
      expect(directiveUris(_tree['lib/io.dart']!), [
        'stub.dart',
        'native.dart',
        'web.dart',
      ]);
      expect(
        directiveUris(
          '// import \'commented.dart\';\n'
          '/* export \'blocked.dart\'; */\n'
          'library;\n'
          'import r\'raw.dart\' as raw;\n'
          'import "double.dart"\n'
          '    // ; still the same directive\n'
          '    if (dart.library.io) "other.dart";\n'
          'part of \'owner.dart\';\n'
          'const text = "import \'quoted.dart\';";\n',
        ),
        ['raw.dart', 'double.dart', 'other.dart'],
      );
    });

    test('resolve against their file and this package only', () {
      expect(
        resolveUri('test/unit/a_test.dart', '../../tool/sim.dart'),
        'tool/sim.dart',
      );
      expect(
        resolveUri('tool/sim.dart', 'package:projector_grid/a.dart'),
        'lib/a.dart',
      );
      expect(resolveUri('lib/a.dart', 'package:flutter/widgets.dart'), isNull);
      expect(resolveUri('lib/a.dart', 'dart:io'), isNull);
    });
  });

  group('selection', () {
    test('follows a chain of imports, exports and parts', () {
      expect(_reached(['lib/src/c.g.dart']), [
        'test/unit/a_test.dart',
        'test/unit/scan_test.dart',
      ]);
    });

    test('follows every branch of a conditional import and tool/', () {
      for (final target in ['stub', 'native', 'web']) {
        expect(_reached(['lib/$target.dart']), [
          'test/unit/io_test.dart',
          'test/unit/scan_test.dart',
          'test/unit/sim_test.dart',
        ], reason: target);
      }
    });

    test('ends on a cycle', () {
      expect(_reached(['lib/y.dart']), [
        'test/unit/scan_test.dart',
        'test/unit/sim_test.dart',
      ]);
    });

    test('takes a changed test and what imports a changed helper', () {
      expect(_reached(['test/unit/a_test.dart']), [
        'test/unit/a_test.dart',
        'test/unit/scan_test.dart',
      ]);
      expect(_reached(['test/helpers/shared.dart']), [
        'test/unit/io_test.dart',
        'test/unit/scan_test.dart',
        'test/unit/sim_test.dart',
      ]);
    });

    test('is only the always run tests when no test reads the change', () {
      expect(
        _reached([
          'README.md',
          '.claude/skills/x/SKILL.md',
          'web_ui/src/App.svelte',
          'installer/projector_grid.iss',
          'CITATION.cff',
          'tool/script.dart',
        ]),
        _always,
      );
      final nothing = selectTests(_tree, [_changed('README.md')], always: []);
      expect(nothing.tests, isEmpty);
      expect(nothing.everything, isNull);
    });

    test('is everything for a change the graph does not cover', () {
      for (final path in [
        'pubspec.yaml',
        'pubspec.lock',
        'analysis_options.yaml',
        'dart_test.yaml',
        '.github/workflows/ci.yml',
        '.github/notes.dart',
        '.gitattributes',
        'assets/sounds/alert_warning.wav',
        'assets/fonts/inter/OFL.md',
        'test/fixtures/panel_faces.json',
        'test/fixtures/notes.md',
        'test/fixtures/sample.dart',
        'macos/Runner/Info.plist',
        'tool/build_release.ps1',
      ]) {
        _expectEverything(_changed(path), 'not covered');
        _expectEverything(_gone(path), 'not covered');
      }
    });

    test('is everything for a change to how the tests run', () {
      for (final path in [
        selectorPath,
        'test/flutter_test_config.dart',
        'test/widgets/flutter_test_config.dart',
      ]) {
        _expectEverything(_changed(path), 'changes how the tests run');
      }
      for (final path in ['test/helpers/guard.dart', 'lib/process.dart']) {
        _expectEverything(_changed(path), 'every test runs under');
      }
    });

    test('is everything for a source no test imports', () {
      _expectEverything(_changed('lib/orphan.dart'), 'no test imports');
      _expectEverything(_changed('lib/new.dart'), 'no test imports');
    });

    test('is everything for a deleted or renamed source', () {
      for (final path in [
        'lib/old.dart',
        'test/helpers/old.dart',
        'tool/old.dart',
      ]) {
        _expectEverything(_gone(path), 'deleted or renamed');
      }
    });

    test('runs nothing extra for a deleted or renamed test', () {
      final selection = _select([
        _gone('test/unit/old_test.dart'),
        _changed('test/unit/a_test.dart'),
      ]);
      expect(selection.everything, isNull);
      expect(selection.tests, [
        'test/unit/a_test.dart',
        'test/unit/scan_test.dart',
      ]);
    });

    test('is everything when asked', () {
      expect(_select(null).tests, _allTests);
      expect(_select(null).everything, isNotNull);
    });

    test('fails when a test that always runs is not there', () {
      expect(
        () => selectTests(const {}, null, always: _always),
        throwsStateError,
      );
    });
  });

  test('git name-status output keeps both names of a rename', () {
    expect(
      parseNameStatus(
        'M\x00lib/a.dart\x00A\x00lib/new file.dart\x00D\x00lib/d.dart\x00'
        'R087\x00lib/from.dart\x00lib/to.dart\x00'
        'C100\x00lib/source.dart\x00lib/copy.dart\x00T\x00lib/t.dart\x00',
      ),
      [
        _changed('lib/a.dart'),
        _changed('lib/new file.dart'),
        _gone('lib/d.dart'),
        _gone('lib/from.dart'),
        _changed('lib/to.dart'),
        _changed('lib/copy.dart'),
        _changed('lib/t.dart'),
      ],
    );
    expect(parseNameStatus(''), isEmpty);
  });

  group('shards', () {
    test('hold each file once, the same whatever the order given', () {
      final weights = {
        for (var i = 0; i < 23; i++) 'test/t${i}_test.dart': (i * 7) % 11,
      };
      final shards = shardTests(weights, 4);
      expect(shards, hasLength(4));
      expect(shards.expand((s) => s), unorderedEquals(weights.keys));
      expect(
        shardTests(Map.fromEntries(weights.entries.toList().reversed), 4),
        shards,
      );
    });

    test('spread the weight, not the number of files', () {
      expect(shardTests({'a': 90, 'b': 30, 'c': 30, 'd': 30}, 2), [
        ['a'],
        ['b', 'c', 'd'],
      ]);
    });

    test('stay empty when there are fewer files than shards', () {
      expect(shardTests({'a': 1}, 3), [
        ['a'],
        isEmpty,
        isEmpty,
      ]);
      expect(shardTests({}, 2), [isEmpty, isEmpty]);
    });
  });

  test('the pattern finds the ways a test reads the repository', () {
    for (final line in [
      "File('lib/main.dart')",
      "const _sources = ['lib/features/a.dart'];",
      "Directory('lib')",
      "Directory('test')",
      "Directory('.')",
      "File('web_ui/src/a.ts')",
      "File('./tool/sim.dart')",
      "File('test/helpers/shared.dart')",
      "File('README.md')",
    ]) {
      expect(_repoRead.hasMatch(line), isTrue, reason: line);
    }
    for (final line in [
      "File('test/fixtures/a.json')",
      "File('assets/fonts/a.ttf')",
      "source: 'test'",
      "import '../helpers/shared.dart';",
      "'refused by test/helpers/guard.dart'",
    ]) {
      expect(_repoRead.hasMatch(line), isFalse, reason: line);
    }
  });

  test('every test that reads the repository by path always runs', () {
    final sources = readSources();
    final importers = importersOf(sources);
    final readers = {
      for (final MapEntry(key: file, value: source) in sources.entries)
        if (file.startsWith('test/') && _repoRead.hasMatch(source))
          // A helper counts as every test that imports it.
          ...reachOf(file, importers).where(
            (f) => isTestFile(f) || f.endsWith('/flutter_test_config.dart'),
          ),
    };
    expect(
      readers.difference(alwaysRunTests.toSet()),
      isEmpty,
      reason:
          'these read repository files as text, so no import tells the CI '
          'when to run them: add them to alwaysRunTests in $selectorPath',
    );
    // Throws when a listed test was moved or removed.
    expect(selectTests(sources, null).tests, containsAll(alwaysRunTests));
  });
}
