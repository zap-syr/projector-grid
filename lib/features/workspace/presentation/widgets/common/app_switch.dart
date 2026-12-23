import 'package:material_ui/material_ui.dart';

import '../network_setup/activation_key_guard.dart';
import 'focus_ring.dart';
import 'ring_focus.dart';

/// The app's switch: Material's [Switch] with the shared keyboard focus look.
///
/// The ring is the [FocusRing] (2 px `primary`, only while the keyboard moves
/// focus) around the switch's TRACK, 2 px clear of it. It is a paint-only
/// layer over the switch: the switch keeps its box, its position, its Tab
/// stop, its keys and its hit area (the box is wider and taller than the
/// track, and the ring is laid out to the track, not to the box). The Material
/// focus overlay is off, so the ring is the one focus look; hover and press
/// halos stay.
///
/// The ring is painted [ringReach] px past the track, which is as far as the
/// box reaches on the desktop targets, so it needs room only where a clip
/// sits inside the box.
class AppSwitch extends StatefulWidget {
  const AppSwitch({
    super.key,
    this.switchKey,
    required this.value,
    required this.onChanged,
    this.focusNode,
    this.materialTapTargetSize,
    this.fitHeight,
    this.semanticLabel,
  });

  /// The track of a Material switch.
  static const double trackWidth = 52;
  static const double trackHeight = 32;

  /// The gap between the track and the ring's inner edge.
  static const double ringGap = 2;

  /// How far the ring is painted past the track.
  static const double ringReach = ringGap + FocusRing.width;

  /// The height of the switch's box on the desktop targets (compact density):
  /// the track and 4 px above and below. Only [fitHeight] reads it.
  static const double _boxHeight = 40;

  /// The key of the [Switch] inside, for what looks it up by key.
  final Key? switchKey;
  final bool value;

  /// Null is a disabled switch: no focus, no ring.
  final ValueChanged<bool>? onChanged;
  final FocusNode? focusNode;
  final MaterialTapTargetSize? materialTapTargetSize;

  /// Scales the whole switch down to this height (a list card's small
  /// switch). The ring keeps its 2 px width and its gap, around the scaled
  /// track.
  final double? fitHeight;

  /// What the switch turns on, for a screen reader: the words beside it are a
  /// text of their own there.
  final String? semanticLabel;

  @override
  State<AppSwitch> createState() => _AppSwitchState();
}

class _AppSwitchState extends State<AppSwitch> {
  var _focused = false;

  @override
  Widget build(BuildContext context) {
    final fit = widget.fitHeight;
    final scale = fit == null ? 1.0 : fit / AppSwitch._boxHeight;
    Widget body = Switch(
      key: widget.switchKey,
      value: widget.value,
      onChanged: widget.onChanged,
      focusNode: widget.focusNode,
      materialTapTargetSize: widget.materialTapTargetSize,
      overlayColor: RingFocus.focusOverlayOff(),
    );
    if (widget.semanticLabel case final label?) {
      body = MergeSemantics(
        child: Semantics(label: label, child: body),
      );
    }
    if (fit != null) {
      body = SizedBox(
        height: fit,
        child: FittedBox(child: body),
      );
    }
    // Rounded up to whole pixels when scaled, so no side of the ring falls
    // on half a pixel and blurs (31.2 x 19.2 becomes 32 x 20, centred).
    final trackHeight = (AppSwitch.trackHeight * scale).ceilToDouble();
    final trackWidth = (AppSwitch.trackWidth * scale).ceilToDouble();
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      // A held Space or Enter toggles once per press.
      onKeyEvent: ActivationKeyGuard.dropRepeats,
      onFocusChange: (f) => setState(() => _focused = f),
      // Passed through, so the switch gets the constraints it always had, and
      // the ring layer is positioned: it takes no part in the size.
      child: Stack(
        fit: StackFit.passthrough,
        clipBehavior: Clip.none,
        children: [
          body,
          Positioned.fill(
            child: IgnorePointer(
              child: Center(
                child: FocusRing(
                  focused: _focused,
                  outside: true,
                  distance: AppSwitch.ringGap,
                  radius: trackHeight / 2,
                  child: SizedBox(width: trackWidth, height: trackHeight),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
