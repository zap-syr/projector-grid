import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_theme.dart';
import 'common/dialog_parts.dart';
import 'common/stepper_arrow_slot.dart';

// The value field next to a slider (72 x 32: the one field below
// 40 px, so a row of sliders stays compact), with integrated up/down stepper
// buttons.
// Commits via Enter or focus loss; auto-selects text on focus so the user can
// overwrite immediately. Pass autofocus: true to request focus on first build.
class SleekStepperInput extends StatefulWidget {
  final String initialValue;
  final double min;
  final double max;
  final double step;
  final void Function(String) onValueChanged;

  /// Set when [initialValue] is not the projector's number (it was not read):
  /// a step, Enter or a changed text at focus loss puts the text back and calls
  /// this instead of [onValueChanged], and a held arrow does not repeat.
  final VoidCallback? onUnread;
  final bool autofocus;

  /// The field's width; the Free grid's H and V fields are 60.
  final double width;

  /// False builds the field disabled: Tab skips it, it takes no caret and
  /// no typing, and its arrows do nothing.
  final bool enabled;

  /// Where the text sits: the middle by default, [TextAlign.end] for a column
  /// of numbers that line up on their right.
  final TextAlign textAlign;

  /// What an empty field says (`Mixed`, a state placeholder). A field that
  /// has it also leaves the arrows alone while it is empty: there is no value
  /// to step from.
  final String? hintText;

  /// Esc puts the text back to [initialValue] (and is used up); with nothing
  /// to put back it goes on.
  final bool revertOnEscape;

  const SleekStepperInput({
    super.key,
    required this.initialValue,
    required this.min,
    required this.max,
    required this.onValueChanged,
    this.onUnread,
    this.step = 1.0,
    this.autofocus = false,
    this.width = 72,
    this.enabled = true,
    this.textAlign = TextAlign.center,
    this.hintText,
    this.revertOnEscape = false,
  });

  @override
  State<SleekStepperInput> createState() => _SleekStepperInputState();
}

class _SleekStepperInputState extends State<SleekStepperInput> {
  late final TextEditingController _controller;
  late final FocusNode _focusNode;
  bool _hasFocus = false;

  /// The text the parent has, so a focus loss reports only what differs from
  /// it: not the value Enter or a step has just sent, and not a field that was
  /// only passed through.
  late String _committed;
  Timer? _stepDelayTimer;
  Timer? _stepRepeatTimer;

  @override
  void didUpdateWidget(SleekStepperInput old) {
    super.didUpdateWidget(old);
    // Sync controller when parent pushes a new value (e.g. slider drag),
    // but only while the field is not focused so we don't clobber user input.
    // A focused field with nothing typed in it follows too (a value the parent
    // held in a range).
    if (old.initialValue != widget.initialValue) {
      if (!_focusNode.hasFocus || _controller.text == _committed) {
        _controller.text = widget.initialValue;
      }
      _committed = widget.initialValue;
    }
  }

  @override
  void initState() {
    super.initState();
    _committed = widget.initialValue;
    _controller = TextEditingController(text: widget.initialValue);
    _focusNode = FocusNode();
    _focusNode.addListener(_onFocusChange);
    if (widget.autofocus) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focusNode.requestFocus();
      });
    }
  }

  @override
  void dispose() {
    _stepDelayTimer?.cancel();
    _stepRepeatTimer?.cancel();
    _focusNode.removeListener(_onFocusChange);
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _onFocusChange() {
    setState(() => _hasFocus = _focusNode.hasFocus);
    if (_focusNode.hasFocus) {
      // Select all text after the frame so the field has fully processed focus.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _focusNode.hasFocus) {
          _controller.selection = TextSelection(
            baseOffset: 0,
            extentOffset: _controller.text.length,
          );
        }
      });
    } else if (_controller.text != _committed) {
      _commit();
    }
  }

  void _askInstead() {
    _controller.text = _committed = widget.initialValue;
    widget.onUnread!();
  }

  void _commit() {
    if (widget.onUnread != null) return _askInstead();
    final raw = _controller.text.trim().replaceAll('+', '');
    final parsed = double.tryParse(raw);
    if (parsed == null) {
      _controller.text = _committed = widget.initialValue;
      widget.onValueChanged(widget.initialValue);
      return;
    }
    final snapped = double.parse(
      ((parsed / widget.step).round() * widget.step).toStringAsFixed(1),
    ).clamp(widget.min, widget.max);
    final formatted = _format(snapped);
    _controller.text = _committed = formatted;
    widget.onValueChanged(formatted);
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (!widget.revertOnEscape ||
        event is! KeyDownEvent ||
        event.logicalKey != LogicalKeyboardKey.escape ||
        _controller.text == widget.initialValue) {
      return KeyEventResult.ignored;
    }
    // What was typed is dropped, and the blur that follows reports nothing.
    _controller.text = _committed = widget.initialValue;
    _controller.selection = TextSelection(
      baseOffset: 0,
      extentOffset: _controller.text.length,
    );
    return KeyEventResult.handled;
  }

  void _step(int delta) {
    // An empty field with a hint has no value to step from.
    if (widget.hintText != null && _controller.text.trim().isEmpty) return;
    if (widget.onUnread != null) {
      // The text goes back first, so the focus loss finds nothing to report.
      _askInstead();
      _focusNode.unfocus();
      return;
    }
    // Unfocus first so any partially typed text is committed before stepping.
    if (_focusNode.hasFocus) _focusNode.unfocus();
    final raw = _controller.text.trim().replaceAll('+', '');
    final current = double.tryParse(raw) ?? widget.min;
    final stepped = double.parse(
      (current + delta * widget.step).toStringAsFixed(1),
    ).clamp(widget.min, widget.max);
    final formatted = _format(stepped);
    _controller.text = _committed = formatted;
    widget.onValueChanged(formatted);
  }

  void _startStepping(int delta) {
    if (!widget.enabled) return;
    // Read before the step: a press on a number that was not read only asks
    // for it, and nothing repeats onto the reply.
    final unread = widget.onUnread != null;
    _step(delta);
    if (unread) return;
    _stepDelayTimer = Timer(const Duration(milliseconds: 400), () {
      _stepRepeatTimer = Timer.periodic(const Duration(milliseconds: 80), (_) {
        _step(delta);
      });
    });
  }

  void _stopStepping() {
    _stepDelayTimer?.cancel();
    _stepRepeatTimer?.cancel();
    _stepDelayTimer = null;
    _stepRepeatTimer = null;
  }

  String _format(double v) {
    final rounded = v.roundToDouble();
    if (v == rounded) return rounded.toInt().toString();
    return v.toStringAsFixed(1);
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final t = AppText.of(context);
    final dividerColor = colorScheme.outlineVariant;
    final borderColor = _hasFocus ? colorScheme.primary : dividerColor;

    return Container(
      width: widget.width,
      height: 32,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: DialogSurfaces.of(context).field,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: borderColor),
      ),
      child: Row(
        children: [
          Expanded(
            child: Focus(
              onKeyEvent: _onKey,
              canRequestFocus: false,
              skipTraversal: true,
              child: TextField(
                controller: _controller,
                focusNode: _focusNode,
                enabled: widget.enabled,
                textAlign: widget.textAlign,
                style: t.mono,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                  signed: true,
                ),
                decoration: InputDecoration(
                  border: InputBorder.none,
                  isDense: true,
                  // Text that sits at the end keeps off the stepper's divider.
                  contentPadding: widget.textAlign == TextAlign.center
                      ? EdgeInsets.zero
                      : const EdgeInsets.only(right: 6),
                  hintText: widget.hintText,
                  // Only the colour: the font and size are the field's.
                  hintStyle: widget.hintText == null
                      ? null
                      : TextStyle(color: t.tertiary),
                ),
                onSubmitted: (_) => _commit(),
              ),
            ),
          ),
          StepperArrowSlot(onStart: _startStepping, onStop: _stopStepping),
        ],
      ),
    );
  }
}
