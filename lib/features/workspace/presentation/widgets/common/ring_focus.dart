import 'package:material_ui/material_ui.dart';

import 'focus_ring.dart';

/// The shared keyboard focus look of a button: the [FocusRing] around the
/// button's face, outside it with a 2 px gap, and no Material focus tint.
///
/// Wraps one focusable control. It lays out nothing of its own and takes no
/// focus (its `Focus` only listens), so the control keeps its size, position,
/// Tab order and key handling. [radius] is the control's face radius (half
/// its height for a pill). The ring is painted past the control's box, so a
/// clip of the control's own must not sit between the two, and a clip further
/// out leaves `distance + 2` px of room.
///
/// Pair it with [style] on the button, so the ring is the one focus look.
class RingFocus extends StatefulWidget {
  const RingFocus({
    super.key,
    required this.radius,
    required this.child,
    this.distance = 2,
    this.outside = true,
    this.ownFocusOnly = false,
    this.horizontalOutset = 0,
  });

  /// The corner radius of a standard dialog button: half its 32 px face on
  /// the desktop targets (compact density, shrink-wrapped tap target). A
  /// larger radius is clamped to a stadium anyway.
  static const double buttonRadius = 16;

  /// The gap between the control's edge and the ring's inner edge.
  final double distance;

  /// False draws the ring inside the control, [distance] in from its edge:
  /// for a band that fills the whole width of a scroll view, where a ring
  /// outside would be cut.
  final bool outside;

  /// True rings only while the control itself has the focus, not while a
  /// field or switch inside it does: for a card or row that holds focusable
  /// parts of its own, which then show their own ring. False (the default)
  /// rings while anything inside has the focus.
  final bool ownFocusOnly;

  /// See [FocusRing.horizontalOutset].
  final double horizontalOutset;
  final double radius;
  final Widget child;

  /// [style] with the focused overlay transparent: the ring is the focus look.
  /// A focused button that is also hovered or pressed keeps its hover and
  /// press look. Every other state keeps what [style] says, and falls
  /// through to the theme's own hover and pressed overlays where it says
  /// nothing, so a caller's own style (the destructive colours) is kept.
  static ButtonStyle style([ButtonStyle? style]) =>
      (style ?? const ButtonStyle()).copyWith(
        overlayColor: focusOverlayOff(style?.overlayColor),
      );

  /// An overlay colour that is transparent while the control is focused and
  /// neither hovered nor pressed, so the ring is the focus look; every other
  /// state is [inner]'s, and null (the theme's own) without one. For a
  /// control that takes an `overlayColor` itself (a switch, a checkbox).
  static WidgetStateProperty<Color?> focusOverlayOff([
    WidgetStateProperty<Color?>? inner,
  ]) => WidgetStateProperty.resolveWith(
    (states) =>
        states.contains(WidgetState.focused) &&
            !states.contains(WidgetState.hovered) &&
            !states.contains(WidgetState.pressed)
        ? Colors.transparent
        : inner?.resolve(states),
  );

  @override
  State<RingFocus> createState() => _RingFocusState();
}

class _RingFocusState extends State<RingFocus> {
  var _focused = false;
  final _node = FocusNode(
    debugLabel: 'ring focus',
    canRequestFocus: false,
    skipTraversal: true,
  );

  @override
  void initState() {
    super.initState();
    if (widget.ownFocusOnly) FocusManager.instance.addListener(_onFocusMoved);
  }

  @override
  void didUpdateWidget(RingFocus old) {
    super.didUpdateWidget(old);
    if (old.ownFocusOnly == widget.ownFocusOnly) return;
    if (widget.ownFocusOnly) {
      FocusManager.instance.addListener(_onFocusMoved);
    } else {
      FocusManager.instance.removeListener(_onFocusMoved);
    }
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_onFocusMoved);
    _node.dispose();
    super.dispose();
  }

  /// True while the primary focus is on a node inside this ring and no other
  /// focusable node lies between: the control's own, not a field or a switch
  /// it holds.
  bool get _ownFocus {
    final primary = FocusManager.instance.primaryFocus;
    if (primary == null) return false;
    for (final ancestor in primary.ancestors) {
      if (ancestor == _node) return true;
      if (ancestor.canRequestFocus) return false;
    }
    return false;
  }

  // A move of the focus from the control to something inside it changes no
  // `hasFocus` of ours, so only the manager tells.
  void _onFocusMoved() {
    final own = _ownFocus;
    if (own != _focused && mounted) setState(() => _focused = own);
  }

  @override
  Widget build(BuildContext context) {
    return FocusRing(
      focused: _focused,
      outside: widget.outside,
      distance: widget.distance,
      horizontalOutset: widget.horizontalOutset,
      radius: widget.radius,
      child: Focus(
        focusNode: _node,
        onFocusChange: widget.ownFocusOnly
            ? null
            : (f) => setState(() => _focused = f),
        child: widget.child,
      ),
    );
  }
}
