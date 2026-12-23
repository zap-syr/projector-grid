import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../core/theme/app_theme.dart';
import '../custom_tooltip.dart';
import 'ring_focus.dart';

/// The − / + buttons either side of a value slider (Brightness, Kelvin):
/// − in a muted red, + in a muted green, so they don't read as the card's
/// primary-coloured icon tile.
///
/// A click is one step. Held, the button repeats: [StepButton.slowSteps]
/// single steps first for fine control, then [StepButton.fastStride] steps
/// per tick to cross the range.
class StepButton extends StatefulWidget {
  const StepButton.minus({
    super.key,
    required this.onStep,
    this.tooltip,
    this.semanticLabel,
  }) : plus = false;

  const StepButton.plus({
    super.key,
    required this.onStep,
    this.tooltip,
    this.semanticLabel,
  }) : plus = true;

  /// Same delay as arrow-key stepping (KeyHoldRepeater).
  static const holdDelay = Duration(milliseconds: 400);
  static const repeatInterval = Duration(milliseconds: 50);

  /// Repeats at one step each before switching to [fastStride].
  static const slowSteps = 20;
  static const fastStride = 10;

  /// The corner radius of the 32 px face, also the focus ring's.
  static const double _faceRadius = 16;

  final bool plus;

  /// Called with how many steps to move; null disables the button.
  final ValueChanged<int>? onStep;
  final String? tooltip;

  /// The button's name for a screen reader.
  final String? semanticLabel;

  @override
  State<StepButton> createState() => _StepButtonState();
}

class _StepButtonState extends State<StepButton> {
  Timer? _holdTimer;
  Timer? _repeatTimer;
  int _repeats = 0;

  // The pointer already stepped on press; IconButton's own onPressed on
  // release must not step again. Keyboard activation still goes through it.
  bool _pointerDown = false;

  @override
  void didUpdateWidget(covariant StepButton old) {
    super.didUpdateWidget(old);
    // Reached the end of the range mid-hold.
    if (widget.onStep == null) _stop();
  }

  @override
  void dispose() {
    _stop();
    super.dispose();
  }

  void _press() {
    final onStep = widget.onStep;
    if (onStep == null) return;
    _pointerDown = true;
    onStep(1);
    _holdTimer = Timer(StepButton.holdDelay, () {
      _repeatTimer = Timer.periodic(StepButton.repeatInterval, (_) {
        _repeats++;
        widget.onStep?.call(
          _repeats > StepButton.slowSteps ? StepButton.fastStride : 1,
        );
      });
    });
  }

  void _stop() {
    _holdTimer?.cancel();
    _holdTimer = null;
    _repeatTimer?.cancel();
    _repeatTimer = null;
    _repeats = 0;
  }

  @override
  Widget build(BuildContext context) {
    final sc = AppStatusColors.of(context);
    final color = widget.plus ? sc.mutedPlus : sc.mutedMinus;
    final onStep = widget.onStep;
    return Listener(
      onPointerDown: (e) {
        if (e.buttons == kPrimaryButton) _press();
      },
      onPointerUp: (_) {
        _stop();
        // The Listener sees the up before IconButton's tap fires; clear the
        // flag after it, also when the release lands off the button and
        // onPressed never comes.
        scheduleMicrotask(() => _pointerDown = false);
      },
      onPointerCancel: (_) {
        _stop();
        _pointerDown = false;
      },
      // Below the button and inside the dialog: the - at a dialog's left
      // edge and the + at its right would otherwise reach past it.
      child: CustomTooltip(
        message: widget.tooltip ?? '',
        enabled: widget.tooltip != null,
        placement: TooltipPlacement.bottom,
        insideDialog: true,
        hideOnPress: true,
        child: SizedBox(
          width: 32,
          height: 32,
          child: RingFocus(
            radius: StepButton._faceRadius,
            child: IconButton(
              padding: EdgeInsets.zero,
              onPressed: onStep == null
                  ? null
                  : () {
                      if (!_pointerDown) onStep(1);
                    },
              style: RingFocus.style(
                IconButton.styleFrom(
                  backgroundColor: color.withValues(alpha: 0.14),
                  foregroundColor: color,
                  disabledBackgroundColor: Theme.of(context)
                      .colorScheme
                      .onSurface
                      .withValues(alpha: 0.05),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(StepButton._faceRadius),
                  ),
                  side: BorderSide(color: color.withValues(alpha: 0.35)),
                ),
              ),
              icon: Icon(
                widget.plus ? Icons.add : Icons.remove,
                size: 18,
                semanticLabel: widget.semanticLabel,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
