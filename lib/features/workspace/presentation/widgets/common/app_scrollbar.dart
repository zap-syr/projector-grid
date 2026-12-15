import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

/// A scrollbar for lists whose thumb is always visible (or visible by an
/// overflow flag): the thumb is fully opaque from the first frame the list is
/// laid out.
///
/// Material's [Scrollbar] fades an always-visible thumb in over 300 ms and
/// offers no way to change that, so a thumb sitting in a dialog that has just
/// opened is still half drawn when the dialog is opaque. This builds on
/// [RawScrollbar] with no fade, and draws the desktop thumb the Material bar
/// draws (colours per state, thickness, radius, margins, minimum length),
/// read from the theme the same way.
///
/// One fade duration serves both directions, so a thumb whose [thumbVisibility]
/// flips to false disappears at once. Bars that show only while scrolling keep
/// Material's [Scrollbar] and its fade out.
class AppScrollbar extends RawScrollbar {
  const AppScrollbar({
    super.key,
    required super.child,
    super.controller,
    super.thumbVisibility,
    super.thickness,
    super.notificationPredicate,
  }) : super(
         fadeDuration: Duration.zero,
         timeToFade: const Duration(milliseconds: 600),
         pressDuration: Duration.zero,
         radius: _radius,
       );

  static const double defaultThickness = 8;
  static const double _crossAxisMargin = 2;
  static const double _minLength = 48;
  static const Radius _radius = Radius.circular(8);
  static const Duration _hoverDuration = Duration(milliseconds: 200);

  /// The thumb colour at rest, on hover and while dragged, for [scheme].
  @visibleForTesting
  static ({Color idle, Color hover, Color drag}) thumbColors(
    ColorScheme scheme,
  ) {
    // Whole alpha steps, as the Material bar's opacities round to.
    Color of(double opacity) =>
        scheme.onSurface.withAlpha((255 * opacity).round());
    return switch (scheme.brightness) {
      Brightness.light => (idle: of(0.1), hover: of(0.5), drag: of(0.6)),
      Brightness.dark => (idle: of(0.3), hover: of(0.65), drag: of(0.75)),
    };
  }

  @override
  RawScrollbarState<AppScrollbar> createState() => _AppScrollbarState();
}

class _AppScrollbarState extends RawScrollbarState<AppScrollbar> {
  late final AnimationController _hover;
  bool _dragging = false;
  bool _hovering = false;
  late ColorScheme _scheme;

  @override
  void initState() {
    super.initState();
    _hover = AnimationController(
      vsync: this,
      duration: AppScrollbar._hoverDuration,
    )..addListener(updateScrollbarPainter);
  }

  @override
  void didChangeDependencies() {
    _scheme = Theme.of(context).colorScheme;
    super.didChangeDependencies();
  }

  Color get _thumbColor {
    final colors = AppScrollbar.thumbColors(_scheme);
    if (_dragging) return colors.drag;
    return Color.lerp(colors.idle, colors.hover, _hover.value)!;
  }

  @override
  void updateScrollbarPainter() {
    scrollbarPainter
      ..color = _thumbColor
      ..textDirection = Directionality.of(context)
      ..thickness = widget.thickness ?? AppScrollbar.defaultThickness
      ..radius = widget.radius
      ..crossAxisMargin = AppScrollbar._crossAxisMargin
      ..mainAxisMargin = 0
      ..minLength = AppScrollbar._minLength
      ..padding = MediaQuery.paddingOf(context)
      ..scrollbarOrientation = widget.scrollbarOrientation
      ..ignorePointer = !enableGestures;
  }

  @override
  void handleThumbPressStart(Offset localPosition) {
    super.handleThumbPressStart(localPosition);
    setState(() => _dragging = true);
  }

  @override
  void handleThumbPressEnd(Offset localPosition, Velocity velocity) {
    super.handleThumbPressEnd(localPosition, velocity);
    setState(() => _dragging = false);
  }

  @override
  void handleHover(PointerHoverEvent event) {
    super.handleHover(event);
    if (isPointerOverScrollbar(event.position, event.kind, forHover: true)) {
      setState(() => _hovering = true);
      _hover.forward();
    } else if (_hovering) {
      setState(() => _hovering = false);
      _hover.reverse();
    }
  }

  @override
  void handleHoverExit(PointerExitEvent event) {
    super.handleHoverExit(event);
    setState(() => _hovering = false);
    _hover.reverse();
  }

  @override
  void dispose() {
    _hover.dispose();
    super.dispose();
  }
}
