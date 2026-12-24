import 'package:material_ui/material_ui.dart';

import 'file_window_guard.dart';

/// [slider], whose release sends its value. When [FileWindowGuard] cancels the
/// press, which ends a [Slider] like a release, nothing is sent and the value
/// from before the press goes to [onCancel].
class ReleaseSlider extends StatefulWidget {
  const ReleaseSlider(this.slider, {super.key, this.onCancel});

  final Slider slider;

  /// The slider's `onChanged` when null.
  final ValueChanged<double>? onCancel;

  @override
  State<ReleaseSlider> createState() => _ReleaseSliderState();
}

class _ReleaseSliderState extends State<ReleaseSlider> {
  late double _before;
  bool _cancelled = false;

  @override
  Widget build(BuildContext context) {
    final s = widget.slider;
    return Listener(
      // Comes before the slider's own handling of the cancel.
      onPointerCancel: (_) => _cancelled = FileWindowGuard.active,
      child: Slider(
        focusNode: s.focusNode,
        min: s.min,
        max: s.max,
        divisions: s.divisions,
        value: s.value,
        onChanged: s.onChanged,
        onChangeStart: (_) {
          _before = s.value;
          _cancelled = false;
        },
        onChangeEnd: (v) {
          if (!_cancelled) return s.onChangeEnd?.call(v);
          (widget.onCancel ?? s.onChanged)?.call(_before);
          const SliderCancelled().dispatch(context);
        },
      ),
    );
  }
}

/// Sent after a cancelled press of a [ReleaseSlider], for a dialog where a drag
/// moves more than the one value.
class SliderCancelled extends Notification {
  const SliderCancelled();
}
