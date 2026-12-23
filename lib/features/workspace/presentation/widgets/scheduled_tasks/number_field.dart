import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../core/theme/app_theme.dart';
import '../../../domain/command_library/library_entry.dart';
import '../common/dialog_parts.dart';
import '../common/step_buttons.dart';
import '../common/value_number_formatter.dart';
import '../control_bar/answer_guard.dart';

/// The number a task sets: -, the field, + and the range beside them. Typed,
/// or stepped with the buttons and the Up and Down keys. A number out of the
/// range is held at its limit; an empty field is no number. Enter keeps the
/// focus here, Escape brings back the number the field had when it got it.
class TaskNumberField extends StatefulWidget {
  const TaskNumberField({
    super.key,
    required this.name,
    required this.kind,
    required this.value,
    required this.error,
    required this.focusNode,
    required this.onChanged,
  });

  /// What the number sets, for the names of - and +.
  final String name;
  final ValueKind kind;

  /// In the steps of [kind]; null while no number is set.
  final int? value;
  final bool error;

  /// The field's own focus, given by the owner so it can move there.
  final FocusNode focusNode;
  final ValueChanged<int?> onChanged;

  static const double fieldWidth = 112;
  static const double _gap = 8;
  static const double _rangeGap = 12;
  static const double _fieldPadding = 8;

  @override
  State<TaskNumberField> createState() => _TaskNumberFieldState();
}

class _TaskNumberFieldState extends State<TaskNumberField> {
  late final _text = TextEditingController(text: _textOf(widget.value));

  /// Only watch whether the focus is in one of the buttons.
  final _buttons = [
    for (final name in ['minus', 'plus'])
      FocusNode(
        debugLabel: 'task number $name',
        canRequestFocus: false,
        skipTraversal: true,
      ),
  ];

  /// The number when the field got the focus, which Escape brings back.
  int? _start;

  ValueKind get _kind => widget.kind;

  String _textOf(int? value) => value == null ? '' : _kind.text(value);

  /// The typed number held to the range, null for a text that is none.
  int? get _typed => _kind.parse(_text.text)?.clamp(_kind.min, _kind.max);

  @override
  void initState() {
    super.initState();
    widget.focusNode.addListener(_onFocus);
  }

  @override
  void dispose() {
    widget.focusNode.removeListener(_onFocus);
    for (final node in _buttons) {
      node.dispose();
    }
    _text.dispose();
    super.dispose();
  }

  void _onFocus() {
    if (!widget.focusNode.hasFocus) {
      _show(_typed);
      return;
    }
    _start = widget.value;
    // Typing replaces the number; after the frame, so the click that focused
    // the field does not undo the selection.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.focusNode.hasFocus) _selectAll();
    });
  }

  void _selectAll() => _text.selection = TextSelection(
    baseOffset: 0,
    extentOffset: _text.text.length,
  );

  void _show(int? value) {
    final text = _textOf(value);
    if (_text.text == text) return;
    _text.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }

  /// [delta] steps up or down. Without a number the first press gives the
  /// entry's start number, as on the panel.
  void _step(int delta) {
    final current = _typed;
    final next = current == null
        ? _kind.start
        : (current + delta).clamp(_kind.min, _kind.max);
    _show(next);
    widget.onChanged(next);
    if (widget.focusNode.hasFocus) {
      _selectAll();
      return;
    }
    // The button goes off at its limit. With the keyboard on it the focus
    // would move to some other control and the key still down press that one.
    final focus = FocusManager.instance.primaryFocus;
    final onButton = focus != null && _buttons.any(focus.ancestors.contains);
    if (onButton && next == (delta < 0 ? _kind.min : _kind.max)) {
      swallowHeldAnswerKeys();
      widget.focusNode.requestFocus();
    }
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.arrowUp:
        _step(1);
      case LogicalKeyboardKey.arrowDown:
        _step(-1);
      case LogicalKeyboardKey.escape
          when event is KeyDownEvent && _text.text != _textOf(_start):
        _show(_start);
        widget.onChanged(_start);
        _selectAll();
        // Its repeats must not close the dialog.
        swallowHeldAnswerKeys();
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final value = widget.value;

    Widget button(int index, StepButton child) => Focus(
      focusNode: _buttons[index],
      canRequestFocus: false,
      skipTraversal: true,
      // A click on a button does not leave the field.
      child: TapRegion(groupId: this, child: child),
    );

    return Row(
      children: [
        button(
          0,
          StepButton.minus(
            key: const ValueKey('task-number-minus'),
            semanticLabel: '${widget.name}: Decrease',
            onStep: value == _kind.min ? null : (steps) => _step(-steps),
          ),
        ),
        const SizedBox(width: TaskNumberField._gap),
        SizedBox(
          width: TaskNumberField.fieldWidth,
          child: Focus(
            canRequestFocus: false,
            skipTraversal: true,
            onKeyEvent: _onKey,
            child: TextField(
              key: const ValueKey('task-number'),
              controller: _text,
              focusNode: widget.focusNode,
              groupId: this,
              style: monoFieldStyle,
              textAlign: TextAlign.center,
              keyboardType: TextInputType.number,
              inputFormatters: [valueNumberFormatter(_kind)],
              decoration:
                  dialogFieldDecoration(
                    context,
                    error: widget.error,
                    // As wide as the left padding, so the number sits in the
                    // middle.
                    suffixIcon: const SizedBox(
                      width: TaskNumberField._fieldPadding,
                    ),
                  ).copyWith(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: TaskNumberField._fieldPadding,
                      vertical: 6,
                    ),
                    suffixIconConstraints: const BoxConstraints(
                      minWidth: TaskNumberField._fieldPadding,
                      minHeight: dialogFieldHeight,
                    ),
                  ),
              onChanged: (_) => widget.onChanged(_typed),
              // Not the default, which would leave the field.
              onEditingComplete: () => _show(_typed),
            ),
          ),
        ),
        const SizedBox(width: TaskNumberField._gap),
        button(
          1,
          StepButton.plus(
            key: const ValueKey('task-number-plus'),
            semanticLabel: '${widget.name}: Increase',
            onStep: value == _kind.max ? null : _step,
          ),
        ),
        const SizedBox(width: TaskNumberField._rangeGap),
        Flexible(
          child: Text(
            _kind.rangeText,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppText.of(context).description,
          ),
        ),
      ],
    );
  }
}
