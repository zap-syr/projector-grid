import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'file_window_guard.dart';

/// [slider], whose release sends its value. When [FileWindowGuard] cancels the
/// press, which ends a [Slider] like a release, nothing is sent and the value
/// from before the press goes to [onCancel].
class ReleaseSlider extends StatefulWidget {
  const ReleaseSlider(
    this.slider, {
    super.key,
    this.onCancel,
    this.unread = false,
  });

  final Slider slider;

  /// The slider's `onChanged` when null.
  final ValueChanged<double>? onCancel;

  /// The value shown is not the projector's number, and [slider]'s callbacks
  /// only ask for it. A drag or an arrow key hold that began like this does
  /// nothing more once the number has arrived: the next move would go from a
  /// place the user never saw.
  final bool unread;

  @override
  State<ReleaseSlider> createState() => _ReleaseSliderState();
}

class _ReleaseSliderState extends State<ReleaseSlider> {
  late double _before;
  bool _cancelled = false;

  /// The press under way began while the value was unread.
  bool _began = false;

  /// An arrow key went down on an unread value and is still held; [_repeat]
  /// marks the steps it repeats, each of them a press of its own to the
  /// slider.
  bool _stillKey = false;
  bool _repeat = false;

  static final _arrows = {
    LogicalKeyboardKey.arrowLeft,
    LogicalKeyboardKey.arrowRight,
    LogicalKeyboardKey.arrowUp,
    LogicalKeyboardKey.arrowDown,
  };

  @override
  Widget build(BuildContext context) {
    final s = widget.slider;
    final changed = s.onChanged;
    return Focus(
      // Only sees the keys of the focused slider pass by.
      canRequestFocus: false,
      skipTraversal: true,
      includeSemantics: false,
      onKeyEvent: (_, event) {
        if (event is KeyUpEvent && _arrows.contains(event.logicalKey)) {
          _stillKey = false;
        }
        return KeyEventResult.ignored;
      },
      onFocusChange: (focused) {
        if (!focused) _stillKey = false;
      },
      child: Listener(
        // Comes before the slider's own handling of the cancel.
        onPointerCancel: (_) => _cancelled = FileWindowGuard.active,
        child: Slider(
          focusNode: s.focusNode,
          min: s.min,
          max: s.max,
          divisions: s.divisions,
          value: s.value,
          onChanged: changed == null
              ? null
              : (v) {
                  if (_repeat || (_began && !widget.unread)) return;
                  changed(v);
                },
          onChangeStart: (_) {
            _before = s.value;
            _cancelled = false;
            final byKey = HardwareKeyboard.instance.logicalKeysPressed.any(
              _arrows.contains,
            );
            _repeat = byKey && _stillKey;
            _began = widget.unread;
            if (byKey && _began) _stillKey = true;
          },
          onChangeEnd: (v) {
            if (_repeat || (_began && !widget.unread)) return;
            if (!_cancelled) return s.onChangeEnd?.call(v);
            (widget.onCancel ?? s.onChanged)?.call(_before);
            const SliderCancelled().dispatch(context);
          },
        ),
      ),
    );
  }
}

/// Sent after a cancelled press of a [ReleaseSlider], for a dialog where a drag
/// moves more than the one value.
class SliderCancelled extends Notification {
  const SliderCancelled();
}
