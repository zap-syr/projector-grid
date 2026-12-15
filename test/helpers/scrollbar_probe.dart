import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/theme/app_theme.dart';

/// One scrollbar thumb as painted: its rounded rect and the colour it was
/// drawn with (the fade's opacity is already in the alpha).
typedef PaintedThumb = ({RRect rrect, Color color});

/// The thumb the outermost scrollbar under [bar] paints, or null when it
/// paints none. Only that bar's own painter is replayed, not the subtree under
/// it (a nested bar's thumb, a row's rounded corner).
PaintedThumb? paintedThumb(WidgetTester tester, Finder bar) {
  final paint = find
      .descendant(
        of: bar,
        matching: find.byWidgetPredicate(
          (w) => w is CustomPaint && w.foregroundPainter is ScrollbarPainter,
        ),
      )
      .first;
  final painter =
      tester.widget<CustomPaint>(paint).foregroundPainter! as ScrollbarPainter;
  final canvas = TestRecordingCanvas();
  painter.paint(canvas, tester.getSize(paint));
  PaintedThumb? found;
  for (final call in canvas.invocations) {
    if (call.invocation.memberName != #drawRRect) continue;
    final args = call.invocation.positionalArguments;
    found = (rrect: args[0] as RRect, color: (args[1] as Paint).color);
  }
  return found;
}

/// The thumb of [bar] in global coordinates, or null when none is painted.
Rect? paintedThumbRect(WidgetTester tester, Finder bar) {
  final thumb = paintedThumb(tester, bar);
  if (thumb == null) return null;
  final paint = find
      .descendant(
        of: bar,
        matching: find.byWidgetPredicate(
          (w) => w is CustomPaint && w.foregroundPainter is ScrollbarPainter,
        ),
      )
      .first;
  return thumb.rrect.outerRect.shift(tester.getTopLeft(paint));
}

/// The colour as it is painted: a whole 8-bit channel each.
int argbOf(Color c) => c.toARGB32();

/// The app theme on the Windows target, whose scrollbar is the desktop one
/// (the test default is Android's).
ThemeData windowsTheme(Brightness brightness) =>
    (brightness == Brightness.dark ? AppTheme.darkTheme : AppTheme.lightTheme)
        .copyWith(platform: TargetPlatform.windows);
