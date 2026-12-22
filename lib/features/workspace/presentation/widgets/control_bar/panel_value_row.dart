import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../core/theme/app_theme.dart';
import '../../../domain/command_library/library_entry.dart';
import '../../../domain/command_panel.dart';
import '../../providers/command_panel_provider.dart';
import '../common/dialog_parts.dart';
import '../common/step_buttons.dart';
import '../network_setup/activation_key_guard.dart';
import 'answer_guard.dart';
import 'control_bar_parts.dart';
import 'panel_cut_text.dart';

/// A Value item: its name, then -, the number field, + and Set.
///
/// Only Set sends. -, +, the Up and Down keys and typing change the number,
/// which the panel remembers. An item that never had a number shows an empty
/// field with the range as its hint, and Set waits for one.
///
/// The panel is told once per edit, not once per step: every change to it
/// rebuilds the bar and sends each web page back to read it. So a held button
/// or key changes the field alone and the number is stored when the hold ends.
class PanelValueRow extends ConsumerStatefulWidget {
  const PanelValueRow({
    super.key,
    required this.item,
    required this.name,
    required this.kind,
    required this.inert,
    required this.onSend,
    this.narrow = false,
    this.enabled = true,
  });

  final PanelItem item;
  final String name;
  final ValueKind kind;

  /// The pointer passes through the controls (a panel item in Edit mode).
  final bool inert;

  /// The row has less room than on the bar (the Library's narrow preview), so
  /// it takes the sizes of Edit mode.
  final bool narrow;

  /// False draws the field and the buttons off (no selected projector takes
  /// the entry); the number is kept.
  final bool enabled;

  /// Called with the number to send, in the steps of [kind].
  final ValueChanged<int> onSend;

  static const double _gap = 6;
  static const double _sendGap = 8;
  static const double _fieldPadding = 8;

  /// In Edit mode the handle and the menu button take 64 px from the row. The
  /// - and + and the gaps give way, so the longest hint stays whole.
  static const double editStepSize = 24;
  static const double editGlyphSize = 14;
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

  /// A - or +, or a key that steps, is down.
  var _held = false;

  /// The - (-1) or + (1) that has the keyboard focus, else 0.
  var _focusedStep = 0;

  /// To end a pointer hold from the field's Escape.
  final _holdKeys = [
    GlobalKey<_HoldButtonState>(),
    GlobalKey<_HoldButtonState>(),
  ];

  /// Read while the row is there, for the number it may leave behind.
  late final CommandPanelNotifier _panel;

  /// A window that loses focus may never see the held key come up.
  late final AppLifecycleListener _lifecycle;

  ValueKind get _kind => widget.kind;

  /// The number on the field: what is typed, else the one remembered. Not yet
  /// held to the range.
  int? get _current => _kind.parse(_controller.text) ?? widget.item.value;

  String _textOf(int? value) => value == null ? '' : _kind.text(value);

  @override
  void initState() {
    super.initState();
    _panel = ref.read(commandPanelProvider.notifier);
    _lifecycle = AppLifecycleListener(onInactive: _endHold);
    _focus.addListener(_onFocus);
  }

  @override
  void didUpdateWidget(PanelValueRow old) {
    super.didUpdateWidget(old);
    final value = widget.item.value;
    if (old.item.value == value || _kind.parse(_controller.text) == value) {
      return;
    }
    // The number changed elsewhere. Text being typed stays, since it is what
    // Set sends, and Escape now brings back the new number.
    final typing =
        _focus.hasFocus && _controller.text != _textOf(old.item.value);
    _editStart = value;
    if (!typing) _show(value);
  }

  @override
  void dispose() {
    _keepUnstored();
    _lifecycle.dispose();
    _focus.removeListener(_onFocus);
    _focus.dispose();
    _left.dispose();
    _controller.dispose();
    super.dispose();
  }

  /// A row that goes away (another page, a folded card, the find bar, Edit
  /// mode) with a number still only in its field stores it after the frame: a
  /// provider cannot change while the tree is torn down.
  void _keepUnstored() {
    final value = _kind.parse(_controller.text)?.clamp(_kind.min, _kind.max);
    if (value == null || value == widget.item.value) return;
    final panel = _panel;
    final id = widget.item.id;
    scheduleMicrotask(() => panel.setValue(id, value));
  }

  void _show(int? value) {
    final text = _textOf(value);
    if (_controller.text == text) return;
    _controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }

  /// The panel drops a number it already holds. The row must not compare with
  /// its own item, which is a frame behind: a second step in one frame would
  /// be taken for no change.
  void _remember(int? value) => _panel.setValue(widget.item.id, value);

  void _endHold() {
    if (!_held) return;
    _held = false;
    _commit();
  }

  void _onFocus() {
    if (!_focus.hasFocus) {
      _held = false;
      _commit();
      return;
    }
    // What the field shows: the item can be a frame behind a last step.
    _editStart = _current;
    // Typing replaces the number; after the frame, so the click that focused
    // the field does not undo the selection.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _focus.hasFocus) _selectAll();
    });
  }

  /// Takes what is typed: a number held to the range, or for text that is no
  /// number the last one.
  int? _commit() {
    final typed = _kind.parse(_controller.text)?.clamp(_kind.min, _kind.max);
    final value = typed ?? widget.item.value;
    _show(value);
    if (typed != null) _remember(typed);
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
    // At a limit the hold has nothing left to change.
    if (!_held || next == _kind.min || next == _kind.max) _remember(next);
    // Typing replaces the stepped number too.
    if (_focus.hasFocus) _selectAll();
    // The - or + under the focus goes off at its limit, and the focus would
    // move to some other control, where the next press of the same key sends
    // that control's command. It goes to the field, and the repeats of the key
    // still down are dropped (by the control bar above) until it is let go,
    // so they reach neither the field's text nor another control.
    if (_focusedStep == delta && next == (delta < 0 ? _kind.min : _kind.max)) {
      swallowHeldAnswerKeys();
      _focus.requestFocus();
    }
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
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowUp ||
        key == LogicalKeyboardKey.arrowDown) {
      if (event is KeyUpEvent) {
        _endHold();
      } else {
        _held = true;
        _step(key == LogicalKeyboardKey.arrowUp ? 1 : -1);
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.escape && event is KeyDownEvent) {
      _held = false;
      // A - or + the pointer still holds must not step on from here.
      for (final hold in _holdKeys) {
        hold.currentState?._stop();
      }
      _show(_editStart);
      _remember(_editStart);
      // The key is down now: its repeats must not close what is around.
      swallowHeldAnswerKeys();
      _left.requestFocus();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  /// A held Enter or Space on - or + steps with every repeat. The button does
  /// the pressing; this only marks the hold.
  KeyEventResult _onButtonKey(FocusNode node, KeyEvent event) {
    if (ActivationKeyGuard.activationKeys.contains(event.logicalKey)) {
      if (event is KeyDownEvent) _held = true;
      if (event is KeyUpEvent) _endHold();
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
    final small = inert || widget.narrow;
    final stepSize = small
        ? PanelValueRow.editStepSize
        : ControlBarMetrics.commandButtonHeight;
    final gap = small ? PanelValueRow._editGap : PanelValueRow._gap;
    final sendGap = small ? PanelValueRow._editGap : PanelValueRow._sendGap;
    final padding = small ? 0.0 : PanelValueRow._fieldPadding;

    final enabled = widget.enabled;
    final off = AppText.of(context).disabled;
    final field = Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: _onKey,
      child: TextField(
        key: ValueKey('panel-value-field-${widget.item.id}'),
        controller: _controller,
        focusNode: _focus,
        groupId: this,
        enabled: enabled,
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
              // The placeholder dims with its field.
              hintStyle: enabled ? null : TextStyle(color: off),
              disabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(
                  ControlBarMetrics.commandButtonHeight / 2,
                ),
                borderSide: BorderSide(
                  color: commandDisabledBorderColor(
                    Theme.of(context).colorScheme,
                  ),
                ),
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
      Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onKeyEvent: _onButtonKey,
        // The focus may leave with the key still down.
        onFocusChange: (focused) {
          if (focused) {
            _focusedStep = delta;
          } else {
            if (_focusedStep == delta) _focusedStep = 0;
            _endHold();
          }
        },
        child: _HoldButton(
          key: _holdKeys[delta < 0 ? 0 : 1],
          onStep: enabled ? () => _step(delta) : null,
          onHoldStart: () => _held = true,
          onHoldEnd: _endHold,
          builder: (onPressed) => SizedBox(
            width: stepSize,
            child: CommandButton(
              key: ValueKey(
                'panel-value-${delta < 0 ? 'minus' : 'plus'}-${widget.item.id}',
              ),
              label: '${widget.name}: ${delta < 0 ? 'Decrease' : 'Increase'}',
              icon: delta < 0 ? Icons.remove : Icons.add,
              iconOnly: true,
              iconSize: small ? PanelValueRow.editGlyphSize : null,
              height: stepSize,
              inert: inert,
              onPressed: onPressed,
            ),
          ),
        ),
      ),
    );

    return LabeledField(
      label: widget.name,
      disabled: !enabled,
      labelBuilder: (label, style) => PanelCutText(label, style: style),
      child: Focus(
        focusNode: _left,
        child: ValueListenableBuilder<TextEditingValue>(
          valueListenable: _controller,
          builder: (context, text, _) {
            final current = _current;
            final row = Row(
              children: [
                step(
                  -1,
                  enabled: enabled && (current == null || current > _kind.min),
                ),
                SizedBox(width: gap),
                Expanded(child: inert ? IgnorePointer(child: field) : field),
                SizedBox(width: gap),
                step(
                  1,
                  enabled: enabled && (current == null || current < _kind.max),
                ),
                SizedBox(width: sendGap),
                own(
                  OncePerPress(
                    child: CommandButton(
                      key: ValueKey('panel-value-set-${widget.item.id}'),
                      label: _kind.sendLabel,
                      widestLabel: DropdownSendRow.widestSendLabel,
                      tonal: true,
                      inert: inert,
                      onPressed: !enabled || _kind.parse(text.text) == null
                          ? null
                          : _send,
                    ),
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
  const _HoldButton({
    super.key,
    required this.onStep,
    required this.onHoldStart,
    required this.onHoldEnd,
    required this.builder,
  });

  /// Null disables the button.
  final VoidCallback? onStep;

  /// Around one press of the pointer and all its steps.
  final VoidCallback onHoldStart;
  final VoidCallback onHoldEnd;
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

  // A hold that has started and not ended. It outlasts the timers, which stop
  // at a limit.
  var _holding = false;

  /// The release may never come to a window that lost focus.
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onInactive: _release);
  }

  @override
  void didUpdateWidget(_HoldButton old) {
    super.didUpdateWidget(old);
    // The limit was reached while held.
    if (widget.onStep == null) _stop();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _stop();
    super.dispose();
  }

  void _press() {
    final onStep = widget.onStep;
    if (onStep == null) return;
    _pointerDown = true;
    _holding = true;
    widget.onHoldStart();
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

  void _release() {
    _stop();
    if (!_holding) return;
    _holding = false;
    widget.onHoldEnd();
  }

  @override
  Widget build(BuildContext context) {
    final onStep = widget.onStep;
    return Listener(
      onPointerDown: (e) {
        if (e.buttons == kPrimaryButton) _press();
      },
      onPointerUp: (_) {
        _release();
        // This sees the release before the button's tap fires.
        scheduleMicrotask(() => _pointerDown = false);
      },
      onPointerCancel: (_) {
        _release();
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
