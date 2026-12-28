import 'package:material_ui/material_ui.dart';

import '../common/dialog_parts.dart';
import '../common/controls_card.dart';

/// *Throw ratio* with its range and the 40 px field.
class ThrowRatioRow extends StatelessWidget {
  const ThrowRatioRow({
    super.key,
    required this.value,
    required this.onCommit,
    this.onUnread,
  });

  final double value;
  final ValueChanged<double> onCommit;
  final VoidCallback? onUnread;

  @override
  Widget build(BuildContext context) => SettingRow(
    title: 'Throw ratio',
    description: '0.7 to 16.5, match the lens in use',
    control: ThrowRatioField(
      value: value,
      onCommit: onCommit,
      onUnread: onUnread,
    ),
  );
}

/// The lens throw ratio: a standalone 40 px field, not
/// the slider stepper. Commits on Enter or focus loss, held to 0.7 to 16.5
/// in tenths; an unreadable entry goes back to the current value.
class ThrowRatioField extends StatefulWidget {
  const ThrowRatioField({
    super.key,
    required this.value,
    required this.onCommit,
    this.onUnread,
  });

  final double value;
  final ValueChanged<double> onCommit;

  /// Set when [value] is not the projector's number (it was not read): Enter,
  /// or leaving the field with changed text, puts the text back and calls this
  /// instead of [onCommit].
  final VoidCallback? onUnread;

  static const double min = 0.7;
  static const double max = 16.5;

  @override
  State<ThrowRatioField> createState() => _ThrowRatioFieldState();
}

class _ThrowRatioFieldState extends State<ThrowRatioField> {
  late final _controller = TextEditingController(text: _format(widget.value));
  final _focus = FocusNode();

  static String _format(double v) => v.toStringAsFixed(1);

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (_focus.hasFocus) return;
      // Passing through an unread field asks nothing.
      if (widget.onUnread != null &&
          _controller.text == _format(widget.value)) {
        return;
      }
      _commit();
    });
  }

  @override
  void didUpdateWidget(ThrowRatioField old) {
    super.didUpdateWidget(old);
    // A focused field with nothing typed in it follows too, or leaving it
    // would send the number shown before.
    if (old.value != widget.value &&
        (!_focus.hasFocus || _controller.text == _format(old.value))) {
      _controller.text = _format(widget.value);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _commit() {
    final onUnread = widget.onUnread;
    if (onUnread != null) {
      _controller.text = _format(widget.value);
      return onUnread();
    }
    final parsed = double.tryParse(_controller.text.trim());
    if (parsed == null) {
      _controller.text = _format(widget.value);
      return;
    }
    final v = ((parsed * 10).round() / 10).clamp(
      ThrowRatioField.min,
      ThrowRatioField.max,
    );
    _controller.text = _format(v);
    if (v != widget.value) widget.onCommit(v);
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 88,
      child: TextField(
        controller: _controller,
        focusNode: _focus,
        style: monoFieldStyle,
        textAlign: TextAlign.end,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: dialogFieldDecoration(context),
        onSubmitted: (_) => _commit(),
      ),
    );
  }
}
