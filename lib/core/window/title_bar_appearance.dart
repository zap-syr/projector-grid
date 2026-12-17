import 'package:material_ui/material_ui.dart';
import 'package:window_manager/window_manager.dart';

/// The brightness the macOS title bar takes: the app theme when it is Light
/// or Dark, the system appearance ([platform]) when it is System.
Brightness titleBarBrightness(ThemeMode mode, Brightness platform) =>
    switch (mode) {
      ThemeMode.light => Brightness.light,
      ThemeMode.dark => Brightness.dark,
      ThemeMode.system => platform,
    };

/// Sets the native window's appearance, which the macOS title bar follows
/// (it otherwise follows the system appearance whatever the app theme is).
Future<void> applyTitleBarBrightness(Brightness brightness) =>
    windowManager.setBrightness(brightness);
