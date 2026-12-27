import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/core/services/app_config_dir.dart';
import 'package:projector_grid/core/services/atomic_file.dart';

import 'desktop_start_guard.dart';

/// Points the app's config directory at a fresh temp dir for each test in the
/// enclosing group, so no test touches the real user's settings files.
/// Returns a getter for the current test's directory.
///
/// Every test of the app calls this, so it also brings the desktop guard to a
/// test file outside `test/`, which gets no `flutter_test_config.dart`.
Directory Function() useTempConfigDir() {
  guardDesktopStarts();
  late Directory dir;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('pgrid_test_');
    debugAppConfigDirOverride = dir.path;
  });
  tearDown(() {
    debugForgetUnreadConfigFiles();
    debugAppConfigDirOverride = null;
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });
  return () => dir;
}
