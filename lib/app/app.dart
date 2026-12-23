import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme/app_theme.dart';
import '../core/window/title_bar_appearance.dart';
import '../features/workspace/presentation/providers/app_settings_provider.dart';
import '../features/workspace/presentation/screens/main_workspace_screen.dart';
import '../features/workspace/presentation/widgets/common/file_window_guard.dart';

class MyApp extends ConsumerStatefulWidget {
  const MyApp({super.key});

  @override
  ConsumerState<MyApp> createState() => _MyAppState();
}

class _MyAppState extends ConsumerState<MyApp> with WidgetsBindingObserver {
  Brightness? _titleBarApplied;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // System theme: the title bar follows macOS when it switches while the app
  // runs.
  @override
  void didChangePlatformBrightness() => setState(() {});

  /// macOS only, and only when the effective brightness changed. Startup sets
  /// it before the window shows (main.dart); this one keeps it in step.
  void _syncTitleBar(ThemeMode mode) {
    if (defaultTargetPlatform != TargetPlatform.macOS) return;
    final brightness = titleBarBrightness(
      mode,
      WidgetsBinding.instance.platformDispatcher.platformBrightness,
    );
    if (brightness == _titleBarApplied) return;
    _titleBarApplied = brightness;
    applyTitleBarBrightness(brightness);
  }

  @override
  Widget build(BuildContext context) {
    final themeMode = ref.watch(appSettingsProvider.select((s) => s.themeMode));
    _syncTitleBar(themeMode);
    return FileWindowGuard(
      child: MaterialApp(
        title: 'Projector Grid',
        theme: AppTheme.lightTheme,
        darkTheme: AppTheme.darkTheme,
        themeMode: themeMode,
        home: const MainWorkspaceScreen(),
      ),
    );
  }
}
