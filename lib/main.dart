import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:screen_retriever/screen_retriever.dart';
import 'package:window_manager/window_manager.dart';

import 'app/app.dart';
import 'core/services/app_log_file.dart';
import 'core/services/device_setup_credentials.dart';
import 'core/services/launch_args.dart';
import 'core/services/mac_config_migration.dart';
import 'core/services/window_prefs_service.dart';
import 'core/window/title_bar_appearance.dart';
import 'features/workspace/presentation/providers/app_settings_provider.dart';

import 'dart:io' show Platform, exit, stderr;

/// Whether a window at [prefs]'s saved geometry would land visibly on one of
/// the currently-connected displays.
///
/// `WindowPrefs.fromJson`'s own sanity clamp only rejects wildly-off-range
/// numbers, not a position that's valid but on a display that's since been
/// disconnected (e.g. an external monitor unplugged since last launch) — so
/// this is checked separately, against live monitor bounds, right before the
/// saved position would actually be applied. Fails open (returns true) on
/// any platform-call error, so a transient screen_retriever failure can't
/// discard otherwise-valid saved prefs.
Future<bool> _isPositionOnScreen(WindowPrefs prefs) async {
  try {
    final windowRect = Rect.fromLTWH(
      prefs.x,
      prefs.y,
      prefs.width,
      prefs.height,
    );
    final displays = await screenRetriever.getAllDisplays();
    for (final display in displays) {
      final position = display.visiblePosition ?? Offset.zero;
      final size = display.visibleSize ?? display.size;
      if (windowRect.overlaps(position & size)) return true;
    }
    return false;
  } catch (_) {
    return true;
  }
}

/// Internal errors go to the app log only, never to the UI;
/// the console still shows them in a debug run.
void _logInternalErrors() {
  final presentError = FlutterError.onError;
  FlutterError.onError = (details) {
    presentError?.call(details);
    final context = details.context;
    AppLog.error(
      context == null ? 'Flutter' : 'Flutter, $context',
      details.exception,
      details.stack,
    );
  };
  final consolePrint = debugPrint;
  PlatformDispatcher.instance.onError = (error, stack) {
    consolePrint('Uncaught: $error\n$stack');
    AppLog.error('Uncaught', error, stack);
    return true;
  };
  // What only reached the console (an unreadable OSC message, a failed
  // send) is lost in a release build otherwise.
  debugPrint = (message, {wrapWidth}) {
    consolePrint(message, wrapWidth: wrapWidth);
    if (message != null) AppLog.info(message);
  };
}

void main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();

  // Before the log starts and before any per-user file is read.
  final ({String path, bool fromArg}) configDir;
  try {
    configDir = applyLaunchArgs(args);
  } on ConfigDirNotWritable catch (e) {
    stderr.writeln(e.message);
    exit(2);
  }

  // Also before the log starts: it would create the new folder and the
  // migration then skips.
  final migration = await migrateConfigAtStartup(
    isMacOS: Platform.isMacOS,
    configDirFromArg: configDir.fromArg,
    home: Platform.environment['HOME'] ?? '',
    newDir: configDir.path,
  );

  final package = await PackageInfo.fromPlatform();
  AppLog.start(
    appVersion:
        '${package.version}+${package.buildNumber}'
        '${kReleaseMode ? '' : (kProfileMode ? ', profile' : ', debug')}',
    os: '${Platform.operatingSystem} ${Platform.operatingSystemVersion}',
  );
  // App log only (info): an agent checking a live run reads it there, and
  // the Event Log has no use for it.
  AppLog.info(
    'Config dir: ${configDir.path} '
    '(${configDir.fromArg ? 'from --config-dir' : 'default'})',
  );
  if (migration.isProblem) {
    AppLog.warn(migration.logLine);
  } else {
    AppLog.info(migration.logLine);
  }
  final setupNote = deviceSetupBuildNote(deviceSetupAccount);
  if (setupNote != null) AppLog.info(setupNote);
  _logInternalErrors();

  // The bundled fonts' OFL licences, alongside the packages' own on the
  // Third-party licenses page.
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(const [
      'Inter',
    ], await rootBundle.loadString('assets/fonts/inter/OFL.txt'));
    yield LicenseEntryWithLineBreaks(const [
      'Plus Jakarta Sans',
    ], await rootBundle.loadString('assets/fonts/plus_jakarta_sans/OFL.txt'));
    yield LicenseEntryWithLineBreaks(const [
      'IBM Plex Mono',
    ], await rootBundle.loadString('assets/fonts/ibm_plex_mono/OFL.txt'));
  });

  final container = ProviderContainer();
  if (Platform.isWindows || Platform.isMacOS || Platform.isLinux) {
    await windowManager.ensureInitialized();

    var savedPrefs = WindowPrefsService.load();
    if (savedPrefs != null && !await _isPositionOnScreen(savedPrefs)) {
      savedPrefs = null;
    }

    final windowOptions = WindowOptions(
      size: savedPrefs != null
          ? Size(savedPrefs.width, savedPrefs.height)
          : const Size(1280, 720),
      minimumSize: const Size(800, 600),
      // Only center on first run / no saved geometry — otherwise restore to
      // wherever the user last left the window.
      center: savedPrefs == null,
      title: 'Projector Grid',
    );

    windowManager.addListener(_WindowGeometryPersistence());
    await windowManager.setPreventClose(true);

    windowManager.waitUntilReadyToShow(windowOptions, () async {
      // The title bar gets the app theme before the window shows (no flash).
      if (Platform.isMacOS) {
        await applyTitleBarBrightness(
          titleBarBrightness(
            container.read(appSettingsProvider).themeMode,
            PlatformDispatcher.instance.platformBrightness,
          ),
        );
      }
      final prefs = savedPrefs;
      if (prefs != null) {
        await windowManager.setPosition(Offset(prefs.x, prefs.y));
        if (prefs.isMaximized) {
          await windowManager.maximize();
        }
      }
      await windowManager.show();
      await windowManager.focus();
    });
  }

  runApp(UncontrolledProviderScope(container: container, child: const MyApp()));
}

/// Persists window size/position/maximized-state across launches.
///
/// Resize/move events fire continuously while the user is actively dragging,
/// so writes are debounced rather than saved on every event. Close is
/// special-cased: `setPreventClose(true)` above holds the window open long
/// enough for one final synchronous save on close.
///
/// This listener deliberately only ever saves — it never calls
/// `windowManager.destroy()` itself. `_MainWorkspaceScreenState.onWindowClose`
/// (main_workspace_screen.dart) is the sole place that decides whether the
/// window is actually allowed to close, since it shows an unsaved-changes
/// confirmation dialog first. `window_manager` dispatches a close event to
/// every registered listener without awaiting any of them, so if this
/// listener also destroyed the window, its much faster save-only chain
/// could win the race and close the app before that confirmation dialog
/// ever has a chance to appear — silently discarding unsaved changes.
class _WindowGeometryPersistence with WindowListener {
  Timer? _debounce;

  void _scheduleSave() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 500), _saveNow);
  }

  Future<void> _saveNow() async {
    final isMaximized = await windowManager.isMaximized();
    final bounds = await windowManager.getBounds();
    WindowPrefsService.save(
      WindowPrefs(
        width: bounds.width,
        height: bounds.height,
        x: bounds.left,
        y: bounds.top,
        isMaximized: isMaximized,
      ),
    );
  }

  @override
  void onWindowResize() => _scheduleSave();

  @override
  void onWindowMove() => _scheduleSave();

  @override
  void onWindowMaximize() => _scheduleSave();

  @override
  void onWindowUnmaximize() => _scheduleSave();

  @override
  void onWindowClose() async {
    _debounce?.cancel();
    await _saveNow();
  }
}
