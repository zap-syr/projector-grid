import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../domain/command_library/library_entry.dart';
import '../../../domain/command_panel.dart';
import '../../providers/command_panel_provider.dart';
import '../common/dialog_parts.dart';
import '../common/step_buttons.dart';
import 'answer_guard.dart';
import 'control_bar_parts.dart';
import 'panel_cut_text.dart';

/// A Value item: its name, then -, the number field, + and Set.
///
/// Only Set sends. -, +, the Up and Down keys and typing change the number,
/// which the panel remembers. An item that never had a number shows an empty
/// field with the range as its hint, and Set waits for one.
class PanelValueRow extends ConsumerStatefulWidget {
  const PanelValueRow({
    super.key,
    required this.item,
    required this.name,
    required this.kind,
    required this.inert,
    required this.onSend,
  });

  final PanelItem item;
  final String name;
  final ValueKind kind;

  /// The pointer passes through the controls (a panel item in Edit mode).
  final bool inert;

  /// Called with the number to send, in the steps of [kind].
  final ValueChanged<int> onSend;

  static const double _gap = 6;
  static const double _sendGap = 8;
  static const double _fieldPadding = 8;

  /// In Edit mode the handle and the menu button take 64 px from the row. The
  /// - and + and the gaps give way, so the longest hint stays whole.
  static const double editStepSize = 24;
  static const double _editGap = 4;

  @override
  ConsumerState<PanelValueRow> createState() => _PanelValueRowState();
}

class _PanelValueRowState extends ConsumerState<PanelValueRow> {
  late final TextEditingController _controller = TextEditingController(
    text: _textOf(widget.item.value),
  );
  final _focus = FocusNode(debugLabel: 'panel value');

  /// Where the focus stays after Escape left the field: inside the bar, so
  /// the next Escape still reaches it.
  final _left = FocusNode(debugLabel: 'panel value row', skipTraversal: true);

  /// The number the field held when this edit started, which Escape brings
  /// back.
  int? _editStart;

  ValueKind get _kind => widget.kind;

  /// The number on the field: what is typed, else the one remembered. Not yet
  /// held to the range.
  int? get _current => _kind.parse(_controller.text) ?? widget.item.value;

  String _textOf(int? value) => value == null ? '' : _kind.text(value);

  @override
  void initState() {
    super.initState();
    _focus.addListener(_onFocus);
  }

  @override
  void didUpdateWidget(PanelValueRow old) {
    super.didUpdateWidget(old);
    final value = widget.item.value;
    if (old.item.value != value && _kind.parse(_controller.text) != value) {
      _show(value);
    }
  }

  @override
  void dispose() {
    _focus.removeListener(_onFocus);
    _focus.dispose();
    _left.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _show(int? value) {
    final text = _textOf(value);
    if (_controller.text == text) return;
    _controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }

  void _remember(int? value) {
    if (value == widget.item.value) return;
    ref.read(commandPanelProvider.notifier).setValue(widget.item.id, value);
  }

  void _onFocus() {
    if (!_focus.hasFocus) {
      _commit();
      return;
    }
    _editStart = widget.item.value;
    // Typing replaces the number; after the frame, so the click that focused
    // the field does not undo the selection.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _focus.hasFocus) _selectAll();
    });
  }

  /// Takes what is typed: a number held to the range, or for text that is no
  /// number the last one.
  int? _commit() {
    final typed = _kind.parse(_controller.text);
    final value = typed?.clamp(_kind.min, _kind.max) ?? widget.item.value;
    _show(value);
    _remember(value);
    return value;
  }

  /// One step of - (-1) or + (+1). An item without a number gets the start
  /// number first.
  void _step(int delta) {
    final current = _current?.clamp(_kind.min, _kind.max);
    final next = current == null
        ? _kind.start
        : (current + delta).clamp(_kind.min, _kind.max);
    _show(next);
    _remember(next);
    // Typing replaces the stepped number too.
    if (_focus.hasFocus) _selectAll();
  }

  void _selectAll() {
    _controller.selection = TextSelection(
      baseOffset: 0,
      extentOffset: _controller.text.length,
    );
  }

  void _send() {
    final value = _commit();
    if (value == null) return;
    // A number that was sent is not undone by Escape.
    _editStart = value;
    widget.onSend(value);
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowUp) {
      _step(1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowDown) {
      _step(-1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.escape && event is KeyDownEvent) {
      _show(_editStart);
      _remember(_editStart);
      // The key is down now: its repeats must not close what is around.
      swallowHeldAnswerKeys();
      _left.requestFocus();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  /// Digits, a minus sign only for a range that goes below zero, and a point
  /// or a comma only for decimals.
  TextInputFormatter _formatter() {
    final kind = _kind;
    final whole = [
      kind.text(kind.min.abs()),
      kind.text(kind.max.abs()),
    ].map((s) => s.split('.').first.length).reduce((a, b) => a > b ? a : b);
    final sign = kind.min < 0 ? '-?' : '';
    final fraction = kind.decimals > 0 ? '([.,]\\d{0,${kind.decimals}})?' : '';
    final allowed = RegExp('^$sign\\d{0,$whole}$fraction\$');
    return TextInputFormatter.withFunction(
      (old, next) => allowed.hasMatch(next.text) ? next : old,
    );
  }

  @override
  Widget build(BuildContext context) {
    final inert = widget.inert;
    final stepSize = inert
        ? PanelValueRow.editStepSize
        : ControlBarMetrics.commandButtonHeight;
    final gap = inert ? PanelValueRow._editGap : PanelValueRow._gap;
    final sendGap = inert ? PanelValueRow._editGap : PanelValueRow._sendGap;
    final padding = inert ? 0.0 : PanelValueRow._fieldPadding;

    final field = Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: _onKey,
      child: TextField(
        key: ValueKey('panel-value-field-${widget.item.id}'),
        controller: _controller,
        focusNode: _focus,
        groupId: this,
        style: monoFieldStyle,
        textAlign: TextAlign.center,
        keyboardType: TextInputType.number,
        inputFormatters: [_formatter()],
        decoration:
            dialogFieldDecoration(
              context,
              hintText: _kind.rangeText,
              pill: true,
              height: ControlBarMetrics.commandButtonHeight,
              // As wide as the left padding, so the number sits in the middle.
              suffixIcon: SizedBox(width: padding),
            ).copyWith(
              contentPadding: EdgeInsets.symmetric(
                horizontal: padding,
                vertical: 6,
              ),
              suffixIconConstraints: BoxConstraints(
                minWidth: padding,
                minHeight: ControlBarMetrics.commandButtonHeight,
              ),
            ),
        // Keeps the number and sends nothing; not the default, which would
        // also leave the field.
        onEditingComplete: () => _editStart = _commit(),
      ),
    );

    // The row's buttons belong to the field: a click on one, also a disabled
    // one, does not leave it.
    Widget own(Widget child) => TapRegion(groupId: this, child: child);

    Widget step(int delta, {required bool enabled}) => own(
      _HoldButton(
        onStep: enabled ? () => _step(delta) : null,
        builder: (onPressed) => SizedBox(
          width: stepSize,
          child: CommandButton(
            key: ValueKey(
              'panel-value-${delta < 0 ? 'minus' : 'plus'}-${widget.item.id}',
            ),
            label: '${widget.name}: ${delta < 0 ? 'Decrease' : 'Increase'}',
            icon: delta < 0 ? Icons.remove : Icons.add,
            iconOnly: true,
            height: stepSize,
            inert: inert,
            onPressed: onPressed,
          ),
        ),
      ),
    );

    return LabeledField(
      label: widget.name,
      labelBuilder: (label, style) => PanelCutText(label, style: style),
      child: Focus(
        focusNode: _left,
        child: ValueListenableBuilder<TextEditingValue>(
          valueListenable: _controller,
          builder: (context, text, _) {
            final current = _current;
            final row = Row(
              children: [
                step(-1, enabled: current == null || current > _kind.min),
                SizedBox(width: gap),
                Expanded(child: inert ? IgnorePointer(child: field) : field),
                SizedBox(width: gap),
                step(1, enabled: current == null || current < _kind.max),
                SizedBox(width: sendGap),
                own(
                  CommandButton(
                    key: ValueKey('panel-value-set-${widget.item.id}'),
                    label: _kind.sendLabel,
                    widestLabel: DropdownSendRow.widestSendLabel,
                    tonal: true,
                    inert: inert,
                    onPressed: _kind.parse(text.text) == null ? null : _send,
                  ),
                ),
              ],
            );
            return SizedBox(
              height: ControlBarMetrics.commandButtonHeight,
              child: row,
            );
          },
        ),
      ),
    );
  }
}

/// A button that steps on press and goes on stepping while it is held, with
/// the timing of [StepButton]. The keyboard presses it through [builder]'s
/// callback, where a held key repeats by itself.
class _HoldButton extends StatefulWidget {
  const _HoldButton({required this.onStep, required this.builder});

  /// Null disables the button.
  final VoidCallback? onStep;
  final Widget Function(VoidCallback? onPressed) builder;

  @override
  State<_HoldButton> createState() => _HoldButtonState();
}

class _HoldButtonState extends State<_HoldButton> {
  Timer? _delay;
  Timer? _repeat;

  // The pointer stepped on press; the button's own tap on release must not
  // step again.
  var _pointerDown = false;

  @override
  void didUpdateWidget(_HoldButton old) {
    super.didUpdateWidget(old);
    // The limit was reached while held.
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
    onStep();
    _delay = Timer(StepButton.holdDelay, () {
      _repeat = Timer.periodic(
        StepButton.repeatInterval,
        (_) => widget.onStep?.call(),
      );
    });
  }

  void _stop() {
    _delay?.cancel();
    _repeat?.cancel();
  }

  @override
  Widget build(BuildContext context) {
    final onStep = widget.onStep;
    return Listener(
      onPointerDown: (e) {
        if (e.buttons == kPrimaryButton) _press();
      },
      onPointerUp: (_) {
        _stop();
        // This sees the release before the button's tap fires.
        scheduleMicrotask(() => _pointerDown = false);
      },
      onPointerCancel: (_) {
        _stop();
        _pointerDown = false;
      },
      child: widget.builder(
        onStep == null
            ? null
            : () {
                if (!_pointerDown) widget.onStep?.call();
              },
      ),
    );
  }
}
