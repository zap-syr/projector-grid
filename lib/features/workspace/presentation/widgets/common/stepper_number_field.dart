import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../core/theme/app_theme.dart';
import 'dialog_parts.dart';
import 'stepper_arrow_slot.dart';

/// A whole-number field that stands on its own (40 px, as every field of the
/// dialogs, not the 32 px field next to a slider) with a small up and down
/// step at its end and an optional unit before them.
///
/// [value] is the last valid number. Typing changes it as soon as the text is
/// a number between [min] and [max]; text that is not (empty, 0 in a field
/// that starts at 1) leaves it alone until the field is left or Enter is
/// pressed, when the text goes back to a number in range. Up and Down keys
/// step as the arrows do.
class StepperNumberField extends StatefulWidget {
  const StepperNumberField({
    super.key,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    this.onSubmitted,
    this.unit,
    this.autofocus = false,
    this.error = false,
    this.warning = false,
    this.semanticLabel,
  });

  final int value;
  final int min;
  final int max;
  final ValueChanged<int> onChanged;

  /// Enter in the field whose text was a number in range. Enter on text that
  /// was out of range or empty only puts it right and calls nothing; the next
  /// Enter does.
  final VoidCallback? onSubmitted;

  /// Text after the number (`px`).
  final String? unit;
  final bool autofocus;
  final bool error;
  final bool warning;
  final String? semanticLabel;

  @override
  State<StepperNumberField> createState() => _StepperNumberFieldState();
}

class _StepperNumberFieldState extends State<StepperNumberField> {
  /// The outline widths of `dialogFieldDecoration`.
  static const double _idleBorder = 1;
  static const double _focusedBorder = 2;

  late final _controller = TextEditingController(text: '${widget.value}');
  final _focus = FocusNode();
  Timer? _holdDelay;
  Timer? _holdRepeat;

  @override
  void initState() {
    super.initState();
    _focus.addListener(_onFocus);
  }

  @override
  void didUpdateWidget(StepperNumberField old) {
    super.didUpdateWidget(old);
    if (old.value != widget.value &&
        int.tryParse(_controller.text) != widget.value) {
      _setText('${widget.value}');
    }
  }

  @override
  void dispose() {
    _holdDelay?.cancel();
    _holdRepeat?.cancel();
    _focus.removeListener(_onFocus);
    _focus.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _setText(String text) {
    _controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }

  void _onFocus() {
    // The border is wider while focused, and the slot follows it.
    setState(() {});
    if (_focus.hasFocus) {
      // The number is replaced by typing, as in the other number fields.
      _controller.selection = TextSelection(
        baseOffset: 0,
        extentOffset: _controller.text.length,
      );
    } else {
      _commit();
    }
  }

  /// Puts the text right: a number in range, or the last valid one.
  void _commit() {
    final parsed = int.tryParse(_controller.text);
    final value = parsed == null
        ? widget.value
        : parsed.clamp(widget.min, widget.max);
    if (_controller.text != '$value') _setText('$value');
    if (value != widget.value) widget.onChanged(value);
  }

  bool _isValid(String text) {
    final parsed = int.tryParse(text);
    return parsed != null && parsed >= widget.min && parsed <= widget.max;
  }

  void _onText(String text) {
    if (!_isValid(text)) return;
    final parsed = int.parse(text);
    if (parsed != widget.value) widget.onChanged(parsed);
  }

  void _step(int delta) {
    final current = int.tryParse(_controller.text) ?? widget.value;
    final next = (current + delta).clamp(widget.min, widget.max);
    _setText('$next');
    if (next != widget.value) widget.onChanged(next);
  }

  void _startHold(int delta) {
    _step(delta);
    _holdDelay = Timer(const Duration(milliseconds: 400), () {
      _holdRepeat = Timer.periodic(
        const Duration(milliseconds: 80),
        (_) => _step(delta),
      );
    });
  }

  void _stopHold() {
    _holdDelay?.cancel();
    _holdRepeat?.cancel();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
      _step(1);
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
      _step(-1);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final t = AppText.of(context);
    final unit = widget.unit;
    final digits = '${widget.max}'.length;
    final border = _focus.hasFocus ? _focusedBorder : _idleBorder;
    return Semantics(
      label: widget.semanticLabel,
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onKeyEvent: _onKey,
        child: TextField(
          controller: _controller,
          focusNode: _focus,
          autofocus: widget.autofocus,
          style: monoFieldStyle,
          keyboardType: TextInputType.number,
          inputFormatters: [
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(digits),
          ],
          decoration:
              dialogFieldDecoration(
                context,
                error: widget.error,
                warning: widget.warning,
                suffixIcon: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (unit != null) ...[
                      Text(unit, style: t.body.copyWith(color: t.secondary)),
                      const SizedBox(width: 6),
                    ],
                    // The cells are laid out against the idle border and never
                    // move; a focused field's wider border only shortens the
                    // dividers, so they never paint over it.
                    SizedBox(
                      height: dialogFieldHeight - 2 * _idleBorder,
                      child: StepperArrowSlot(
                        onStart: _startHold,
                        onStop: _stopHold,
                        behavior: HitTestBehavior.opaque,
                        bleed: border - _idleBorder,
                        verticalInset: border - _idleBorder,
                        dividerColor: dialogFieldNeutralBorder(
                          Theme.of(context).colorScheme,
                        ),
                      ),
                    ),
                    // The idle border's width: the slot sits against it.
                    const SizedBox(width: _idleBorder),
                  ],
                ),
              ).copyWith(
                // The slot is the suffix's whole width: the default minimum would
                // leave room to its right.
                suffixIconConstraints: const BoxConstraints(
                  minHeight: dialogFieldHeight,
                ),
              ),
          onChanged: _onText,
          // Not the default, which would also leave the field.
          onEditingComplete: () {
            // Text that was not a number in range is only put right: what
            // Enter then does is decided on the number the user can see.
            final valid = _isValid(_controller.text);
            _commit();
            if (valid) widget.onSubmitted?.call();
          },
        ),
      ),
    );
  }
}
