import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'file_window_guard.dart';

/// A 2 px `primary` ring painted around or inside [child] while [focused] and
/// the keyboard is what moves focus. It only paints: nothing is laid out or
/// resized, so a control can wear it without moving.
///
/// No ring after a mouse click: a mouse never moves Flutter's highlight mode
/// off `traditional` on desktop, so every ring also hides on any pointer
/// press, anywhere, until the next key press ([_FocusRingSignal]).
///
/// [radius] is the child's corner radius. By default the ring sits inside the
/// child's rect, [distance] in from its edge. With [outside] it sits around
/// the child: [distance] is the gap between the child's edge and the ring's
/// inner edge, and the ring's corner radius grows by what it moves out. The
/// ring is painted past the child's box, so no clip of the child's own (a
/// Material's `clipBehavior`) may sit between the two; clips further out must
/// leave `distance + 2` px of room.
///
/// [horizontalOutset] widens the ring by that much on the left and on the
/// right only, same height: for a control whose content reaches its box's
/// ends (a slider's end dots), so the ring frames it with a gap.
///
/// Pair it with a control whose own focus fill is switched off, so the ring is
/// the one focus look.
class FocusRing extends StatefulWidget {
  const FocusRing({
    super.key,
    required this.focused,
    required this.radius,
    required this.child,
    this.outside = false,
    this.distance = 0,
    this.horizontalOutset = 0,
  });

  static const double width = 2;

  /// True while the keyboard is what moves focus: a ring shows then. False
  /// from a pointer press until the next key press (whatever has the focus got
  /// it from the mouse and wears no focus look). Only kept up to date while a
  /// ring or a listener from [listen] is mounted.
  static bool get keyboardDriven =>
      !_FocusRingSignal.hidden &&
      FocusManager.instance.highlightMode == FocusHighlightMode.traditional;

  /// Calls [listener] when a pointer press or a key press flips
  /// [keyboardDriven]. Pair with [unlisten].
  static void listen(VoidCallback listener) =>
      _FocusRingSignal.attach(listener);

  static void unlisten(VoidCallback listener) =>
      _FocusRingSignal.detach(listener);

  /// Hides every ring until the next key press, as a pointer press does, for
  /// a mouse action Flutter never sees (the native title bar's close button,
  /// the macOS menu). Does nothing while a key is held: Alt+F4, Cmd+Q and
  /// Ctrl+Q reach the same paths from the keyboard. Also works while no ring
  /// is mounted, so rings that mount right after start hidden.
  static void hideUntilNextKey() {
    if (HardwareKeyboard.instance.logicalKeysPressed.isNotEmpty) return;
    _FocusRingSignal.hide();
  }

  final bool focused;
  final double radius;
  final bool outside;
  final double distance;
  final double horizontalOutset;
  final Widget child;

  @override
  State<FocusRing> createState() => _FocusRingState();
}

class _FocusRingState extends State<FocusRing> {
  @override
  void initState() {
    super.initState();
    FocusManager.instance.addHighlightModeListener(_onChange);
    _FocusRingSignal.attach(_onChange);
  }

  @override
  void dispose() {
    FocusManager.instance.removeHighlightModeListener(_onChange);
    _FocusRingSignal.detach(_onChange);
    super.dispose();
  }

  // A key pressed while a click left the focus here must bring the ring in.
  void _onChange([Object? _]) {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final show = widget.focused && FocusRing.keyboardDriven;
    // Always a CustomPaint, painting nothing without a ring: a wrapper that
    // comes and goes would rebuild the child and drop its focus.
    return CustomPaint(
      foregroundPainter: show
          ? _RingPainter(
              color: Theme.of(context).colorScheme.primary,
              radius: widget.radius,
              outside: widget.outside,
              distance: widget.distance,
              horizontalOutset: widget.horizontalOutset,
            )
          : null,
      child: widget.child,
    );
  }
}

/// One pointer route and one key handler for every [FocusRing] on screen:
/// registered while at least one ring is mounted.
class _FocusRingSignal {
  static final _listeners = <VoidCallback>{};

  /// True from a pointer press until the next key press.
  static bool hidden = false;

  static void attach(VoidCallback listener) {
    if (_listeners.isEmpty) {
      GestureBinding.instance.pointerRouter.addGlobalRoute(_onPointer);
      HardwareKeyboard.instance.addHandler(_onKey);
    }
    _listeners.add(listener);
  }

  static void detach(VoidCallback listener) {
    _listeners.remove(listener);
    if (_listeners.isEmpty) {
      GestureBinding.instance.pointerRouter.removeGlobalRoute(_onPointer);
      HardwareKeyboard.instance.removeHandler(_onKey);
      hidden = false;
    }
  }

  static void _set(bool value) {
    if (hidden == value) return;
    hidden = value;
    for (final l in _listeners.toList()) {
      l();
    }
  }

  static void hide() => _set(true);

  static void _onPointer(PointerEvent event) {
    if (event is PointerDownEvent) _set(true);
  }

  static bool _onKey(KeyEvent event) {
    if (event is KeyDownEvent && !FileWindowGuard.holds(event)) _set(false);
    return false;
  }
}

class _RingPainter extends CustomPainter {
  const _RingPainter({
    required this.color,
    required this.radius,
    required this.outside,
    required this.distance,
    required this.horizontalOutset,
  });

  final Color color;
  final double radius;
  final bool outside;
  final double distance;
  final double horizontalOutset;

  @override
  void paint(Canvas canvas, Size size) {
    // The stroke is centred on the path: half a width off the inner edge
    // puts all of it on the wanted side.
    final d = distance + FocusRing.width / 2;
    final base = outside
        ? (Offset.zero & size).inflate(d)
        : (Offset.zero & size).deflate(d);
    final rect = Rect.fromLTRB(
      base.left - horizontalOutset,
      base.top,
      base.right + horizontalOutset,
      base.bottom,
    );
    final r = outside ? radius + d : (radius - d).clamp(0.0, double.infinity);
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, Radius.circular(r)),
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = FocusRing.width,
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.color != color ||
      old.radius != radius ||
      old.outside != outside ||
      old.distance != distance ||
      old.horizontalOutset != horizontalOutset;
}
