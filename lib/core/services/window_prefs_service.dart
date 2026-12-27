import 'dart:convert';

import 'app_config_dir.dart';
import 'app_log_file.dart';
import 'atomic_file.dart';
import 'lenient_json.dart';

/// Persisted window geometry (size, position, maximized state).
///
/// Deliberately independent of `AppSettingsNotifier`/Riverpod — it must be
/// readable from `main()` before `runApp`/`ProviderScope` exist, so it keeps
/// its own tiny JSON file next to `app_settings.json` instead of going
/// through a provider.
class WindowPrefs {
  final double width;
  final double height;
  final double x;
  final double y;
  final bool isMaximized;

  const WindowPrefs({
    required this.width,
    required this.height,
    required this.x,
    required this.y,
    required this.isMaximized,
  });

  Map<String, dynamic> toJson() => {
    'width': width,
    'height': height,
    'x': x,
    'y': y,
    'isMaximized': isMaximized,
  };

  /// The most a size or a position may be, in either direction for a
  /// position: no display is bigger than this.
  static const double _maxExtent = 20000;

  /// Returns null on missing/malformed fields, or on values sane-checked to
  /// be corrupt (e.g. an absurdly large position). This only guards against
  /// clearly-broken data — real multi-monitor validation (is this position
  /// actually on a connected display) happens downstream, against live
  /// display bounds, via `_isPositionOnScreen` in `main.dart`. The x/y range
  /// is deliberately wide and symmetric (not just barely-negative) because a
  /// monitor positioned left of or above the primary display — a completely
  /// normal setup — produces legitimately large negative coordinates; a
  /// tight lower bound here would reject those before the real per-display
  /// check downstream ever got a chance to evaluate them correctly.
  ///
  /// Each key is read on its own ([LenientJson]): a wrong type for the
  /// maximized flag only leaves it off, and one for a size or a position is a
  /// missing one, so there is no geometry. The file is not moved aside for
  /// that: the next save writes it whole.
  static WindowPrefs? fromJson(Map<String, dynamic> json) {
    final j = LenientJson(json, 'Window prefs');
    final width = j.readDoubleOrNull('width');
    final height = j.readDoubleOrNull('height');
    final x = j.readDoubleOrNull('x');
    final y = j.readDoubleOrNull('y');
    final maximized = j.readBool('isMaximized', false);
    if (width == null || height == null || x == null || y == null) {
      return null;
    }
    if (width < 400 ||
        height < 300 ||
        width > _maxExtent ||
        height > _maxExtent ||
        x < -_maxExtent ||
        y < -_maxExtent ||
        x > _maxExtent ||
        y > _maxExtent) {
      AppLog.warn(
        'Window prefs: the saved size or position is outside what a display '
        'can have, so it is not used',
      );
      return null;
    }
    return WindowPrefs(
      width: width,
      height: height,
      x: x,
      y: y,
      isMaximized: maximized,
    );
  }
}

class WindowPrefsService {
  static String get _filePath => appConfigFilePath('window_prefs.json');

  static WindowPrefs? load() => readJsonConfigOrQuarantine<WindowPrefs?>(
    _filePath,
    'Window prefs',
    (json) => WindowPrefs.fromJson(json as Map<String, dynamic>),
  );

  static void save(WindowPrefs prefs) {
    // The window saves itself without being asked: over a file that was not
    // read at startup that would put this session's default place where the
    // user's is, which the next start can still read.
    if (configFileUnread(_filePath)) return;
    saveConfigFileSync(_filePath, 'Window prefs', jsonEncode(prefs.toJson()));
  }
}
