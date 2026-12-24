import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../common/step_buttons.dart';

/// A button that steps on press and goes on stepping while it is held, with
/// the timing of [StepButton]. The keyboard and a screen reader press it
/// through [builder]'s callback; a held key repeats by itself.
class PanelHoldButton extends StatefulWidget {
  const PanelHoldButton({
    super.key,
    required this.onStep,
    required this.onActivate,
    required this.onHoldStart,
    required this.onHoldEnd,
    required this.onHoldCancel,
    this.onFingerMoved,
    required this.builder,
  });

  /// One step of the pointer. Null disables the button.
  final VoidCallback? onStep;

  /// One step without a pointer.
  final VoidCallback onActivate;

  /// Around one press of the pointer and all its steps. A press that
  /// [onHoldStart] refuses does nothing.
  final bool Function() onHoldStart;
  final VoidCallback onHoldEnd;

  /// The press was taken away: the pointer is cancelled, or the window lost
  /// the focus and may never see the release.
  final VoidCallback onHoldCancel;

  /// A finger that holds the button went further than a press does: it means
  /// to scroll.
  final VoidCallback? onFingerMoved;
  final Widget Function(VoidCallback? onPressed) builder;

  @override
  State<PanelHoldButton> createState() => PanelHoldButtonState();
}

class PanelHoldButtonState extends State<PanelHoldButton> {
  Timer? _delay;
  Timer? _repeat;

  // The pointer stepped on press; the button's own tap on release must not
  // step again.
  var _pointerDown = false;

  // A hold that has started and not ended. It outlasts the timers, which stop
  // at a limit.
  var _holding = false;

  Offset _downAt = Offset.zero;

  /// The release may never come to a window that lost focus.
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onInactive: () => _end(() => widget.onHoldCancel()),
    );
  }

  @override
  void didUpdateWidget(PanelHoldButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The limit was reached while held.
    if (widget.onStep == null) stop();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    stop();
    super.dispose();
  }

  void _press(Offset at) {
    final onStep = widget.onStep;
    if (onStep == null) return;
    _pointerDown = true;
    if (!widget.onHoldStart()) return;
    _downAt = at;
    _holding = true;
    onStep();
    _delay = Timer(StepButton.holdDelay, () {
      _repeat = Timer.periodic(
        StepButton.repeatInterval,
        (_) => widget.onStep?.call(),
      );
    });
  }

  /// Steps no more in this press, whose release is still told.
  void stop() {
    _delay?.cancel();
    _repeat?.cancel();
  }

  /// Forgets this press: nothing is told of it any more.
  void drop() {
    stop();
    _holding = false;
  }

  void _end(VoidCallback tell) {
    stop();
    if (!_holding) return;
    _holding = false;
    tell();
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (e) {
        if (e.buttons == kPrimaryButton) _press(e.position);
      },
      onPointerMove: (e) {
        if (_holding &&
            e.kind != PointerDeviceKind.mouse &&
            (e.position - _downAt).distance > kTouchSlop) {
          widget.onFingerMoved?.call();
        }
      },
      onPointerUp: (_) {
        _end(widget.onHoldEnd);
        // This sees the release before the button's tap fires.
        scheduleMicrotask(() => _pointerDown = false);
      },
      onPointerCancel: (_) {
        _end(widget.onHoldCancel);
        _pointerDown = false;
      },
      child: widget.builder(
        widget.onStep == null
            ? null
            : () {
                if (!_pointerDown) widget.onActivate();
              },
      ),
    );
  }
}
