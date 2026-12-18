import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/core/services/build_commit.dart';

void main() {
  test('the version line carries the commit when there is one', () {
    expect(
      aboutVersionLine('2.1.0', '14', 'ac96d4b'),
      'Version 2.1.0 (build 14, ac96d4b)',
    );
  });

  test('the version line is unchanged without a commit', () {
    expect(aboutVersionLine('2.1.0', '14', ''), 'Version 2.1.0 (build 14)');
  });

  test('a test run has no commit define', () {
    expect(kBuildCommit, isEmpty);
  });
}
