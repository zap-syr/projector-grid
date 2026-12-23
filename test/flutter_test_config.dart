import 'dart:async';

import 'helpers/desktop_start_guard.dart';

/// `flutter test` runs this around the `main` of every file under `test/`.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  guardDesktopStarts(wholeFile: true);
  await testMain();
}
