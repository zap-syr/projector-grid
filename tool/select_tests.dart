// Picks the test files one CI shard runs, by what the change can reach.
//
//   dart run tool/select_tests.dart (--all | --base=<rev>) --shard=<i>/<n> --out=<file>
//
// --all takes every test file. --base takes the files changed from <rev> to
// HEAD and the tests that reach them through imports, exports and parts; when a
// change is not covered by that graph, every test file.
//
// Writes the shard's files to --out, one per line, and a summary to stdout.
// Run from the repository root.
import 'dart:io';

/// This file: a change to it can drop any test, so it runs them all.
const selectorPath = 'tool/select_tests.dart';

/// Tests that read files of the repository as text. No import leads from them
/// to what they check, so every selection has them.
/// `test/unit/select_tests_test.dart` fails when such a test is missing here.
const alwaysRunTests = [
  'test/unit/app_owned_commands_test.dart', // sources under lib/
  'test/unit/desktop_start_guard_test.dart', // sources under lib/
  'test/unit/panel_icons_test.dart', // a source under web_ui/
  'test/unit/select_tests_test.dart', // sources under test/
];

/// A changed path of the repository; [gone] when nothing is there any more
/// (deleted, or the old name of a rename).
typedef Change = ({String path, bool gone});

/// The test files to run, and why when that is all of them.
typedef Selection = ({List<String> tests, String? everything});

/// The changes in the output of `git diff --name-status -z`.
List<Change> parseNameStatus(String output) {
  final fields = output.split('\x00');
  final changes = <Change>[];
  var i = 0;
  while (i + 1 < fields.length) {
    final status = fields[i++][0];
    final path = fields[i++];
    switch (status) {
      case 'D':
        changes.add((path: path, gone: true));
      case 'R':
        changes.add((path: path, gone: true));
        changes.add((path: fields[i++], gone: false));
      case 'C':
        changes.add((path: fields[i++], gone: false));
      default:
        changes.add((path: path, gone: false));
    }
  }
  return changes;
}

// Comments and strings are tokens of their own, so that neither a commented
// directive nor one quoted in a string counts.
final _token = RegExp(
  r'''//[^\n]*|/\*[\s\S]*?\*/|r?\'\'\'[\s\S]*?\'\'\'|r?"""[\s\S]*?"""|'''
  r'''r?'(?:\\.|[^'\\\n])*'|r?"(?:\\.|[^"\\\n])*"|[A-Za-z_$][\w$]*|\S''',
);

/// The URIs of the import, export and part directives of [source], with every
/// branch of a conditional one.
List<String> directiveUris(String source) {
  final uris = <String>[];
  var keyword = false;
  var directive = false;
  for (final match in _token.allMatches(source)) {
    final token = match[0]!;
    if (token.startsWith('//') || token.startsWith('/*')) continue;
    final isString = token.endsWith("'") || token.endsWith('"');
    if (isString && (keyword || directive)) {
      uris.add(
        token.substring(token.startsWith('r') ? 2 : 1, token.length - 1),
      );
      directive = true;
    } else if (token == ';') {
      directive = false;
    }
    keyword = token == 'import' || token == 'export' || token == 'part';
  }
  return uris;
}

/// The repository path [uri] names in the file [from], or null for another
/// package and the SDK.
String? resolveUri(String from, String uri) {
  const own = 'package:projector_grid/';
  if (uri.startsWith(own)) return 'lib/${uri.substring(own.length)}';
  if (uri.contains(':')) return null;
  return Uri.parse(from).resolve(uri).path;
}

/// For each file of [sources] (path to text), the files that name it in a
/// directive.
Map<String, Set<String>> importersOf(Map<String, String> sources) {
  final importers = <String, Set<String>>{};
  sources.forEach((file, source) {
    for (final uri in directiveUris(source)) {
      final target = resolveUri(file, uri);
      if (target != null) (importers[target] ??= {}).add(file);
    }
  });
  return importers;
}

/// [file] and every file that reaches it.
Set<String> reachOf(String file, Map<String, Set<String>> importers) {
  final reached = <String>{};
  final todo = [file];
  while (todo.isNotEmpty) {
    final next = todo.removeLast();
    if (reached.add(next)) todo.addAll(importers[next] ?? const {});
  }
  return reached;
}

bool isTestFile(String path) =>
    path.startsWith('test/') && path.endsWith('_test.dart');

/// A changed file that no test reads. The tests that read one of these by name
/// are in [alwaysRunTests].
bool isHarmless(String path) {
  // Bundled into the app, or data of the tests.
  if (path.startsWith('assets/') || path.startsWith('test/')) return false;
  return path.endsWith('.md') ||
      path == 'CITATION.cff' ||
      path.startsWith('web_ui/') ||
      path.startsWith('.claude/') ||
      path.startsWith('installer/');
}

bool _inGraph(String path) =>
    path.endsWith('.dart') &&
    !path.startsWith('test/fixtures/') &&
    (path.startsWith('lib/') ||
        path.startsWith('test/') ||
        path.startsWith('tool/'));

bool _isTestConfig(String path) => path.endsWith('/flutter_test_config.dart');

/// The tests of [sources] to run for [changes]; all of them when [changes] is
/// null. [always] are part of every answer.
Selection selectTests(
  Map<String, String> sources,
  List<Change>? changes, {
  List<String> always = alwaysRunTests,
}) {
  final all = sources.keys.where(isTestFile).toList()..sort();
  // Also what stops a run from the wrong folder from passing with no test.
  final missing = always.where((t) => !sources.containsKey(t));
  if (missing.isNotEmpty) {
    throw StateError('Tests that always run are missing: $missing');
  }
  Selection everything(String why) => (tests: all, everything: why);
  if (changes == null) return everything('every test was asked for');

  final importers = importersOf(sources);
  final selected = <String>{...always};
  for (final (:path, :gone) in changes) {
    if (path == selectorPath || _isTestConfig(path)) {
      return everything('$path changes how the tests run');
    }
    if (!_inGraph(path)) {
      if (isHarmless(path)) continue;
      return everything('$path is not covered by the import graph');
    }
    if (gone) {
      // Nothing is left to run of a deleted test. Of anything else, what
      // reached it is no longer in the graph.
      if (isTestFile(path)) continue;
      return everything('$path was deleted or renamed');
    }
    final reached = reachOf(path, importers);
    if (reached.any(_isTestConfig)) {
      return everything('$path is part of the config every test runs under');
    }
    final tests = reached.where(isTestFile);
    // A script under tool/ that no test imports is run by hand only.
    if (tests.isEmpty && !path.startsWith('tool/')) {
      return everything('no test imports $path');
    }
    selected.addAll(tests);
  }
  return (tests: selected.toList()..sort(), everything: null);
}

/// What a test file costs a shard: its pump calls, as widget tests spend their
/// time drawing frames, and one for loading it.
int testWeight(String source) => 1 + _pump.allMatches(source).length;

final _pump = RegExp(r'\bpump\w*\(');

/// The files of [weights] as [count] shards of whole files: the heaviest first,
/// each into the lightest shard so far. The same input gives the same shards on
/// every machine.
List<List<String>> shardTests(Map<String, int> weights, int count) {
  final files = weights.keys.toList()
    ..sort((a, b) {
      final byWeight = weights[b]!.compareTo(weights[a]!);
      return byWeight != 0 ? byWeight : a.compareTo(b);
    });
  final shards = [for (var i = 0; i < count; i++) <String>[]];
  final loads = List.filled(count, 0);
  for (final file in files) {
    var lightest = 0;
    for (var i = 1; i < count; i++) {
      if (loads[i] < loads[lightest]) lightest = i;
    }
    shards[lightest].add(file);
    loads[lightest] += weights[file]!;
  }
  return [for (final shard in shards) shard..sort()];
}

/// The Dart sources of the graph, read from the current folder.
Map<String, String> readSources() => {
  for (final folder in ['lib', 'test', 'tool'])
    for (final entity in Directory(
      folder,
    ).listSync(recursive: true, followLinks: false))
      if (entity is File && entity.path.endsWith('.dart'))
        entity.path.replaceAll('\\', '/'): entity.readAsStringSync(),
};

List<Change> _changesSince(String base) {
  final result = Process.runSync('git', [
    'diff',
    '--name-status',
    '-z',
    '--find-renames',
    base,
    'HEAD',
  ]);
  if (result.exitCode != 0) {
    throw StateError('git diff failed: ${result.stderr}');
  }
  return parseNameStatus(result.stdout as String);
}

void main(List<String> arguments) {
  String? option(String name) => arguments
      .where((a) => a.startsWith('$name='))
      .map((a) => a.substring(name.length + 1))
      .firstOrNull;

  final base = option('--base');
  final out = option('--out');
  final shard = RegExp(r'^(\d+)/(\d+)$').firstMatch(option('--shard') ?? '');
  final index = int.parse(shard?[1] ?? '0');
  final count = int.parse(shard?[2] ?? '0');
  if (arguments.contains('--all') == (base != null) ||
      out == null ||
      index < 1 ||
      index > count) {
    stderr.writeln(
      'usage: dart run $selectorPath (--all | --base=<rev>) '
      '--shard=<i>/<n> --out=<file>',
    );
    exit(64);
  }

  final sources = readSources();
  final changes = base == null ? null : _changesSince(base);
  final selection = selectTests(sources, changes);
  final weights = {
    for (final test in selection.tests) test: testWeight(sources[test]!),
  };
  final files = shardTests(weights, count)[index - 1];
  File(out).writeAsStringSync([for (final file in files) '$file\n'].join());

  final total = sources.keys.where(isTestFile).length;
  final share = (100 * selection.tests.length / total).round();
  if (changes != null) stdout.writeln('Changed paths: ${changes.length}.');
  if (selection.everything case final why?) stdout.writeln('Everything: $why.');
  stdout.writeln(
    'Selected ${selection.tests.length} of $total test files ($share%), '
    'shard $index of $count runs ${files.length}.',
  );
}
