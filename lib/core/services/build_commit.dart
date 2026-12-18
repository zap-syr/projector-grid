// The git commit a build was made from, shown in About.
//
// Release builds get it as `--dart-define=PG_COMMIT=<first 7 characters of the
// sha>`. A debug run, a test or a local build without it has the value empty.

const String kBuildCommit = String.fromEnvironment('PG_COMMIT');

/// The version pill text: `Version 2.1.0 (build 14, ac96d4b)`, or without the
/// commit (`Version 2.1.0 (build 14)`) when [commit] is empty.
String aboutVersionLine(String version, String build, String commit) {
  final suffix = commit.isEmpty ? '' : ', $commit';
  return 'Version $version (build $build$suffix)';
}
