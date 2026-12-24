import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../core/theme/app_theme.dart';
import '../../../domain/command_library/library_entry.dart';
import '../../../domain/command_panel.dart';
import '../../../domain/command_panel_edit.dart';
import '../../../domain/panel_item_face.dart';
import '../../../domain/panel_send.dart';
import '../../../domain/panel_values.dart';
import '../../providers/command_panel_provider.dart';
import '../../providers/confirm_open_provider.dart';
import '../../providers/panel_at_once_provider.dart';
import '../../providers/panel_picks_provider.dart';
import '../common/dialog_parts.dart';
import '../common/value_number_formatter.dart';
import '../network_setup/activation_key_guard.dart';
import 'answer_guard.dart';
import 'at_once_press.dart';
import 'control_bar_parts.dart';
import 'panel_hold_button.dart';
import 'panel_label_row.dart';
import 'panel_value_slider.dart';

/// A Value item: its name, then -, the number field, + and Set, or shown as a
/// slider: the slider, the field and Set. One that sends at once has no Set,
/// and the rest takes the whole row.
///
/// With Set only Set sends. -, +, the slider, the Up and Down keys and typing
/// change the number, which the panel remembers. An item that never had a
/// number shows an empty field with the range as its hint, and Set waits for
/// one.
///
/// The panel is told once per edit, not once per step: every change to it
/// rebuilds the bar and sends each web page back to read it. So a held button
/// or key, or a drag, changes the field alone and the number is stored when it
/// ends.
///
/// For one selected projector ([projectorId]) the field shows the number that
/// projector has, until the user changes it. The panel is told only what the
/// user changed: a number that was merely shown is never stored.
///
/// At once a press ([AtOncePress]) changes the field alone too, and sends the
/// number when it is let go, as Enter does with a typed one. Whatever else ends
/// a press or the typing (the focus, the window, the selection, a scroll) gives
/// the earlier number back and sends nothing. While the row shows no number, a
/// press only shows one, and while the projector's own is about to come it does
/// nothing at all. Only what is sent is stored.
class PanelValueRow extends ConsumerStatefulWidget {
  const PanelValueRow({
    super.key,
    required this.item,
    required this.name,
    required this.kind,
    required this.inert,
    required this.onSend,
    required this.onSendAtOnce,
    this.narrow = false,
    this.enabled = true,
    this.projectorId,
    this.value,
    this.slow = false,
    this.pick,
    this.atOnce,
  });

  final PanelItem item;
  final String name;
  final ValueKind kind;

  /// The projector whose number the field shows; null shows the number the
  /// panel remembers.
  final String? projectorId;

  /// What [projectorId] has, whether its first answer takes long, and what the
  /// user chose for it.
  final PanelValue? value;
  final bool slow;
  final PanelPick? pick;

  /// For an item that sends at once, while it can. Null with Set, and in Edit
  /// mode and the Library's preview, where the row shows the panel's number.
  final AtOnceRow? atOnce;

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

  /// The same for a number sent at once. Ends when it is done; with false
  /// nothing was sent, and the row is as it was before.
  final Future<bool> Function(int number) onSendAtOnce;

  static const double _gap = 6;
  static const double _sendGap = 8;
  static const double _fieldPadding = 8;

  /// In Edit mode the handle and the menu button take 64 px from the row. The
  /// - and + and the gaps give way, so the longest hint stays whole.
  static const double editStepSize = 24;
  static const double editGlyphSize = 14;
  static const double _editGap = 4;

  /// Between the slider and the field.
  static const double _sliderGap = 8;

  /// The field beside a slider: as wide as the range in its hint needs, which
  /// one with decimals has more of.
  static const double _sliderField = 80;
  static const double _sliderFieldDecimals = 112;

  /// What the slider keeps when a bigger text makes the field wider, and at
  /// the very least.
  static const double _sliderRoom = 78;
  static const double _sliderMinRoom = 36;

  /// The width of the field when it shares [room] with a slider, [gap] apart.
  static double _sliderFieldWidth(
    ValueKind kind,
    TextScaler scaler, {
    required double room,
    required double gap,
  }) {
    final own = kind.decimals == 0 ? _sliderField : _sliderFieldDecimals;
    final wanted = math.max(
      own,
      math.min(scaler.scale(own), room - gap - _sliderRoom),
    );
    return math.min(wanted, room - gap - _sliderMinRoom);
  }

  @override
  ConsumerState<PanelValueRow> createState() => _PanelValueRowState();
}

/// The panel's number around an edit of the user, which can store it several
/// times (once per step) while other sources store theirs.
class _Edit {
  _Edit(this.found) : wrote = found;

  /// What the panel had without this edit.
  int? found;

  /// What it has since this edit's last write. Something else by now was
  /// stored by another source, and stays.
  int? wrote;
}

class _PanelValueRowState extends ConsumerState<PanelValueRow> {
  late final TextEditingController _controller = TextEditingController(
    text: _textOf(_baseOf(widget)),
  );
  final _focus = FocusNode(debugLabel: 'panel value');
  final _sliderFocus = FocusNode(debugLabel: 'panel value slider');

  /// Where the focus stays after Escape left the field or the slider: inside
  /// the bar, so the next Escape still reaches it.
  final _left = FocusNode(debugLabel: 'panel value row', skipTraversal: true);

  /// What Escape gives up: the user's changes of the number since the field or
  /// the slider got the focus, Enter or Set. Null without any.
  _Edit? _edit;

  /// The number follows a pointer on the slider.
  var _sliding = false;

  /// There was an [_edit] before the slide.
  var _slideInEdit = false;

  /// A press on the slider moves the focus there; what that ends has been
  /// ended already.
  var _takingFocus = false;

  /// The user changed the number in the field and it is not stored yet.
  var _touched = false;

  /// A - or +, or a key that steps, is down.
  var _held = false;

  /// The hold ended with the projector it was for and its key may be down
  /// still.
  var _dropHeldKey = false;

  /// The - (-1) or + (1) that has the keyboard focus, else 0.
  var _focusedStep = 0;

  /// To end a pointer hold from the field's Escape.
  final _holdKeys = [
    GlobalKey<PanelHoldButtonState>(),
    GlobalKey<PanelHoldButtonState>(),
  ];

  /// At once: the press that is under way.
  AtOncePress? _press;

  /// Read while the row is there, for the number it may leave behind.
  late final CommandPanelNotifier _panel;
  late final PanelPicksNotifier _picks;

  bool get _atOnce => effectivePanelSend(widget.item) == PanelSend.atOnce;

  /// A window that loses focus may never see the held key come up.
  late final AppLifecycleListener _lifecycle;

  ValueKind get _kind => widget.kind;

  /// The number the field shows on its own: the projector's or the one chosen
  /// for it, or the one the panel remembers. At once only a projector's value
  /// or a number of this selection is one a step may be sent from.
  static int? _baseOf(PanelValueRow w) => w.projectorId != null
      ? _shownFor(w, w.pick)
      : w.atOnce != null
      ? w.atOnce!.number?.value
      : w.item.value;

  static int? _shownFor(PanelValueRow w, PanelPick? pick) =>
      switch (panelItemFace(w.kind, w.value, pick).shown) {
        NumberReading(:final steps) => steps,
        _ => null,
      };

  /// The number on the field: what is typed, else the one it shows on its own.
  /// Not yet held to the range. At once an emptied field has none: a press must
  /// not send a number that nobody sees.
  int? get _current =>
      _kind.parse(_controller.text) ?? (_atOnce ? null : _baseOf(widget));

  /// At once: the first answer after the selection is still to come, and only
  /// a typed number can be sent. The reader ends this by itself: it calls a
  /// value that it cannot get not readable.
  bool get _awaiting =>
      widget.atOnce != null &&
      widget.projectorId != null &&
      widget.value?.reading == null;

  String _textOf(int? value) => value == null ? '' : _kind.text(value);

  @override
  void initState() {
    super.initState();
    _panel = ref.read(commandPanelProvider.notifier);
    _picks = ref.read(panelPicksProvider.notifier);
    _lifecycle = AppLifecycleListener(
      onInactive: () {
        _cancelHold();
        _cancelSlide();
      },
    );
    _focus.addListener(_onFocus);
    _sliderFocus.addListener(_onSliderFocus);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Another tab or the Monitoring view lies over the row.
    if (!Visibility.of(context)) _breakOff();
  }

  @override
  void didUpdateWidget(PanelValueRow old) {
    super.didUpdateWidget(old);
    if (_atOnce || _press != null) {
      _onUpdateAtOnce(old);
      return;
    }
    if (widget.projectorId != old.projectorId) {
      _onOtherProjector();
      return;
    }
    // The panel was edited: the slider is gone from under the pointer.
    if (effectiveValueShow(widget.item, _kind) != PanelShow.slider) {
      _cancelSlide();
    }
    if (widget.projectorId == null) {
      _onStoredNumber(old);
      return;
    }
    final base = _baseOf(widget);
    // A number being typed or stepped stays: it is what Set sends. So does the
    // one under a pointer that has taken the thumb.
    if (!_touched && !_sliding && base != _baseOf(old)) {
      _show(base);
      // Typing still replaces the number.
      if (_focus.hasFocus) _selectAll();
    }
  }

  /// At once another selection, another look or way of sending, or a control
  /// that goes off ends a press and what is typed: neither was for what is
  /// there now.
  void _onUpdateAtOnce(PanelValueRow old) {
    if (widget.atOnce?.selection != old.atOnce?.selection ||
        widget.projectorId != old.projectorId ||
        widget.enabled != old.enabled ||
        effectivePanelSend(old.item) != effectivePanelSend(widget.item) ||
        effectiveValueShow(old.item, _kind) !=
            effectiveValueShow(widget.item, _kind)) {
      _endPress();
      _touched = false;
      // Of the row with Set it may have been.
      _held = false;
      _edit = null;
    }
    // The number under a press, and one that is typed, stays.
    if (_press != null || _touched) return;
    final base = _baseOf(widget);
    if (_controller.text == _textOf(base)) return;
    _show(base);
    // Typing still replaces the number.
    if (_focus.hasFocus) _selectAll();
  }

  /// Another projector is shown, or none or several are. The selection can move
  /// with the field in use (the web page steps on in Alignment mode), so what
  /// was typed or held for the one before ends here. As when the field is
  /// left, the panel remembers it; for the one shown now it is no choice.
  void _onOtherProjector() {
    final left = _touched
        ? _kind.parse(_controller.text)?.clamp(_kind.min, _kind.max)
        : null;
    _touched = false;
    // The pointer may be down still: it changes nothing until its next press.
    _sliding = false;
    // Still set from the change before, if the key is down since then.
    _dropHeldKey = _dropHeldKey || _held;
    _held = false;
    for (final hold in _holdKeys) {
      hold.currentState?.stop();
    }
    _show(widget.projectorId == null && left != null ? left : _baseOf(widget));
    if (_focus.hasFocus) _selectAll();
    _endEdit();
    if (left == null) return;
    // After the frame: a provider cannot change while the tree is built.
    final panel = _panel;
    final id = widget.item.id;
    scheduleMicrotask(() => panel.setValue(id, left));
  }

  /// Whether [event] repeats a key that stepped for the projector before.
  bool _dropsRepeat(KeyEvent event) {
    if (_dropHeldKey && event is KeyRepeatEvent) return true;
    _dropHeldKey = false;
    return false;
  }

  /// The panel's number shows, and it may have changed elsewhere.
  void _onStoredNumber(PanelValueRow old) {
    final value = widget.item.value;
    if (_sliding ||
        old.item.value == value ||
        _kind.parse(_controller.text) == value) {
      return;
    }
    // The number changed elsewhere. Text being typed stays, since it is what
    // Set sends, and Escape then shows the new number.
    final typing =
        (_focus.hasFocus || _sliderFocus.hasFocus) &&
        _controller.text != _textOf(old.item.value);
    if (!typing) _show(value);
  }

  @override
  void dispose() {
    if (_atOnce) {
      _press?.end();
      _press = null;
    } else {
      _keepUnstored();
      _picks.endEdit(widget.item);
    }
    // The button hears of its release after the row is gone, and by then
    // another source may have stored a number.
    _held = false;
    _lifecycle.dispose();
    _focus.removeListener(_onFocus);
    _focus.dispose();
    _sliderFocus.removeListener(_onSliderFocus);
    _sliderFocus.dispose();
    _left.dispose();
    _controller.dispose();
    super.dispose();
  }

  /// A row that goes away (another page, a folded card, the find bar, Edit
  /// mode) with a number still only in its field stores it after the frame: a
  /// provider cannot change while the tree is torn down.
  void _keepUnstored() {
    final value = _kind.parse(_controller.text)?.clamp(_kind.min, _kind.max);
    final projectorId = widget.projectorId;
    if (value == null ||
        (projectorId == null ? value == widget.item.value : !_touched)) {
      return;
    }
    final panel = _panel;
    final picks = _picks;
    final item = widget.item;
    scheduleMicrotask(() {
      if (projectorId != null) {
        picks.set(projectorId, item, NumberReading(value));
      }
      panel.setValue(item.id, value);
    });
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
  ///
  /// For one projector the number is also what the user chose for it.
  void _remember(int? value) {
    _touched = false;
    if (_edit case final edit?) {
      final now = _remembered;
      if (now != edit.wrote) edit.found = now;
      edit.wrote = value;
    }
    final projectorId = widget.projectorId;
    if (projectorId != null && value != null) {
      _picks.set(projectorId, widget.item, NumberReading(value));
    }
    _panel.setValue(widget.item.id, value);
  }

  /// The number the panel has now; the item can be a frame behind it.
  int? get _remembered =>
      findPanelItem(ref.read(commandPanelProvider), widget.item.id)?.value;

  /// The number in the field is taken, or left: Escape does not go back
  /// behind it.
  void _endEdit() {
    // At once an edit lasts from the send to the answer of its question.
    if (_atOnce) return;
    _edit = null;
    _picks.endEdit(widget.item);
  }

  /// The user changes the number in the field.
  void _change() {
    _touched = true;
    if (_edit != null || _atOnce) return;
    _edit = _Edit(_remembered);
    final projectorId = widget.projectorId;
    if (projectorId != null) _picks.beginEdit(projectorId, widget.item);
  }

  /// How the number in the field stands with the projector; null when the
  /// panel's own number shows.
  PanelItemFace? _face() {
    if (widget.atOnce case final row?) {
      final press = _press;
      // A short press, and a number on its way, say nothing: the words would
      // flash at every step.
      final short =
          press != null &&
          press.number != null &&
          !press.runs &&
          press.from != null;
      final shown = _current;
      final reading = shown == null ? null : NumberReading(shown);
      if (widget.projectorId == null) {
        final unsent = _touched || !(row.number?.sent ?? true);
        return !short && unsent && reading != null
            ? PanelItemFace(PanelFaceState.notSent, shown: reading)
            : null;
      }
      if (short || press == null && !_touched && row.sending) {
        return PanelItemFace(PanelFaceState.sent, shown: reading);
      }
    }
    if (widget.projectorId == null) return null;
    final PanelPick? pick;
    if (_touched) {
      // A field that was emptied is a choice too, of no number yet.
      final typed = _kind.parse(_controller.text);
      pick = PanelPick(
        typed == null ? const UnknownReading('') : NumberReading(typed),
      );
    } else {
      pick = widget.pick;
    }
    return panelItemFace(_kind, widget.value, pick, slow: widget.slow);
  }

  PanelPick? get _pickNow => widget.projectorId == null
      ? null
      : ref.read(panelPicksProvider)[widget.item.id];

  /// The field, the panel and the projector's pick are as if the edit had
  /// never begun; without an edit nothing changes.
  void _giveUpEdit() {
    _touched = false;
    final edit = _edit;
    if (edit == null) return;
    _edit = null;
    if (_remembered == edit.wrote) {
      _panel.setValue(widget.item.id, edit.found);
    }
    final projectorId = widget.projectorId;
    if (projectorId != null) _picks.giveUpEdit(projectorId, widget.item);
    _show(_shownNow);
  }

  /// The number the field shows on its own, like [_baseOf], which can be a
  /// frame behind it.
  int? get _shownNow => widget.projectorId != null
      ? _shownFor(widget, _pickNow)
      : widget.atOnce != null
      ? ref.read(panelAtOnceProvider).numbers[widget.item.id]
      : _remembered;

  // ---- At once ----

  /// Whether a number may go out now, and to the projectors this row was drawn
  /// for: the selection can have changed since, and a frame shows it.
  bool get _maySend {
    final row = widget.atOnce;
    if (row == null || !widget.enabled) return false;
    final sends = ref.read(panelAtOnceProvider.notifier);
    return sends.hasProjectors() &&
        sends.currentSelection() == row.selection &&
        !ref.read(confirmOpenProvider);
  }

  /// A press begins, unless another one is under way; whether it counts.
  bool _startPress({
    LogicalKeyboardKey? key,
    int button = 0,
    bool pointer = false,
  }) {
    // The second click of a double click on a question's button is no press.
    if (_press != null ||
        _awaiting ||
        pointer && clickGuardActive ||
        !_maySend) {
      return false;
    }
    _press = AtOncePress(
      selection: widget.atOnce!.selection,
      from: _current?.clamp(_kind.min, _kind.max),
      typed: _touched,
      key: key,
      button: button,
      row: _left,
      onBreak: _breakOff,
      scroll: Scrollable.maybeOf(context)?.position,
    );
    return true;
  }

  /// One step of the press. A step of a press that is over (a button or a key
  /// still down) does nothing.
  void _stepPress(int delta) {
    final press = _press;
    if (press == null) return;
    final from = press.from;
    if (from == null) {
      // It shows the number, however long it is held.
      if (press.number != null) return;
      _touched = true;
      press.number = _firstNumber;
    } else {
      press
        ..runs = press.number != null
        ..number = ((press.number ?? from) + delta).clamp(_kind.min, _kind.max);
      if (_controller.text != _textOf(press.number)) _touched = true;
    }
    _show(press.number);
    if (_focus.hasFocus) _selectAll();
  }

  /// The number that a row without one shows first: only the text can be gone.
  int get _firstNumber => _shownNow ?? widget.item.value ?? _kind.start;

  /// The row without a number shows one, and sends nothing.
  void _showFirst() {
    if (_shownNow == null) {
      final number = _firstNumber;
      if (widget.projectorId case final id?) {
        _picks.fill(id, widget.item, NumberReading(number));
      } else {
        ref
            .read(panelAtOnceProvider.notifier)
            .show(widget.item.id, number, selection: widget.atOnce!.selection);
      }
    }
    _giveUp();
  }

  /// A click or a tap on the line while there is no thumb. A second one can
  /// come before the frame that draws it.
  void _onEmptyLine() {
    if (_press == null &&
        !_awaiting &&
        !clickGuardActive &&
        _current == null &&
        _maySend) {
      _showFirst();
    }
  }

  /// A press without a down and an up of its own: a screen reader's step.
  void _pressOnce(int delta) {
    if (!_startPress()) return;
    _stepPress(delta);
    _finishPress();
  }

  /// The press is let go: its number is sent, or shown where there was none.
  void _finishPress() {
    final press = _press;
    if (press == null) return;
    final number = press.number;
    final button = press.button;
    setState(_endPress);
    if (number == null ||
        !_maySend ||
        press.selection != widget.atOnce!.selection) {
      _giveUp();
      return;
    }
    if (number == press.from) {
      // Nothing changed: at the end of the range, or the thumb is back. What
      // was typed before stays while the field is in use.
      if (!press.typed || !_focus.hasFocus) _giveUp();
      return;
    }
    // The - or + under the focus is off at its limit now. The focus goes to the
    // field, or it would move to some other control.
    if (button != 0 &&
        _focusedStep == button &&
        number == (button < 0 ? _kind.min : _kind.max)) {
      _focus.requestFocus();
    }
    press.from == null ? _showFirst() : _sendAtOnce(number);
  }

  Future<void> _sendAtOnce(int number) async {
    setState(() => _touched = false);
    if (await widget.onSendAtOnce(number)) return;
    if (mounted && _press == null && !_touched) _show(_shownNow);
  }

  /// Enter in the field. A number the projector has, or was told, is not sent
  /// again: Enter pressed once more on a - or + that went off at its limit
  /// comes here.
  void _enter() {
    if (_press != null) return;
    if (!_touched) {
      final waits = switch (_face()?.state) {
        PanelFaceState.notSent || PanelFaceState.notTaken => true,
        _ => false,
      };
      if (!waits) return;
    }
    final number = _kind.parse(_controller.text)?.clamp(_kind.min, _kind.max);
    if (number == null || !_maySend) {
      _giveUp();
    } else {
      _show(number);
      _sendAtOnce(number);
    }
    _selectAll();
  }

  /// The press ends without being let go, and sends nothing.
  void _breakOff() {
    if (_press == null) return;
    _endPress();
    _giveUp();
  }

  /// Nothing that is still down steps, slides or ends anything any more.
  void _endPress() {
    _press?.end();
    _press = null;
    _sliding = false;
    for (final hold in _holdKeys) {
      hold.currentState?.drop();
    }
  }

  /// The earlier number is back.
  void _giveUp() {
    setState(() => _touched = false);
    _show(_shownNow);
  }

  /// A key that steps by [delta], down, repeated or let go. Only its own press
  /// counts: not the repeats of one that was down before, or whose press is
  /// over.
  void _onPressKey(KeyEvent event, int delta) {
    if (event is KeyDownEvent) {
      if (_startPress(key: event.logicalKey)) _stepPress(delta);
    } else if (_press?.key == event.logicalKey) {
      event is KeyUpEvent ? _finishPress() : _stepPress(delta);
    }
  }

  // ---- The slider and the holds ----

  /// A pointer takes the slider, which gets the focus: Escape and the arrow
  /// keys are then its own.
  void _startSlide() {
    if (_atOnce) {
      if (!_startPress(pointer: true)) return;
    } else {
      _endHold();
      if (_focus.hasFocus) {
        _commit();
        _endEdit();
      }
      _slideInEdit = _edit != null;
    }
    setState(() => _sliding = true);
    if (_sliderFocus.hasFocus) return;
    _takingFocus = true;
    // After the event of the press: a text field elsewhere gives up its focus
    // when that reaches it, and its request would replace this one.
    scheduleMicrotask(() {
      if (mounted) _sliderFocus.requestFocus();
      // Runs after the listeners of the two nodes, which hear of the move in a
      // microtask of the request.
      scheduleMicrotask(() => _takingFocus = false);
    });
  }

  void _slide(int value) {
    if (!_sliding || !widget.enabled) return;
    if (_controller.text != _textOf(value)) {
      _change();
      _press
        ?..number = value
        ..runs = true;
    }
    _show(value);
  }

  void _endSlide() {
    if (!_sliding) return;
    if (_atOnce) return _finishPress();
    setState(() => _sliding = false);
    if (_touched) {
      _commit();
    } else {
      // Another number may have come under the pointer meanwhile.
      _show(_shownNow);
    }
  }

  /// The number is what it was before the slide.
  void _cancelSlide() {
    if (!_sliding) return;
    if (_atOnce) return _breakOff();
    setState(() => _sliding = false);
    _touched = false;
    if (!_slideInEdit) _endEdit();
    _show(_shownNow);
  }

  bool _startHold(int button) {
    if (_atOnce) return _startPress(button: button, pointer: true);
    return _held = true;
  }

  /// The button or key is let go.
  void _endHold() {
    if (_atOnce) return _finishPress();
    if (!_held) return;
    _held = false;
    _commit();
  }

  /// The button or key was taken away while it was down. With Set the number
  /// it reached is kept, as nothing is sent.
  void _cancelHold() => _atOnce ? _breakOff() : _endHold();

  void _onFocus() {
    if (!_focus.hasFocus) {
      if (!_takingFocus) _leave();
      return;
    }
    _endEdit();
    // Typing replaces the number; after the frame, so the click that focused
    // the field does not undo the selection.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _focus.hasFocus) _selectAll();
    });
  }

  void _onSliderFocus() {
    if (!_sliderFocus.hasFocus) {
      if (_atOnce) return _leave();
      // The window can lose its focus with the pointer down, and this hears of
      // it first. Any other loss takes the number, as in the field.
      final state = WidgetsBinding.instance.lifecycleState;
      if (state != null && state != AppLifecycleState.resumed) _cancelSlide();
      _endSlide();
      _leave();
    } else if (!_takingFocus) {
      _endEdit();
    }
  }

  /// The field or the slider loses the focus.
  void _leave() {
    if (_atOnce) {
      _breakOff();
      // There is no Set to send it later.
      if (_touched) _giveUp();
      return;
    }
    _held = false;
    _commit();
    _endEdit();
  }

  /// Takes what is typed: a number held to the range, or for text that is no
  /// number the last one. A number the user did not change is not taken: it
  /// is the projector's, not a choice.
  int? _commit() {
    final typed = _kind.parse(_controller.text)?.clamp(_kind.min, _kind.max);
    final value = typed ?? _baseOf(widget);
    _show(value);
    if (typed != null && (_touched || widget.projectorId == null)) {
      _remember(typed);
    }
    _touched = false;
    return value;
  }

  /// One step of - (-1) or + (+1). An item without a number gets the start
  /// number first.
  void _step(int delta) {
    if (_atOnce) return _stepPress(delta);
    final current = _current?.clamp(_kind.min, _kind.max);
    final next = current == null
        ? _kind.start
        : (current + delta).clamp(_kind.min, _kind.max);
    // At its limit already, the number is as it was.
    if (_controller.text != _textOf(next)) _change();
    _show(next);
    // At a limit the hold has nothing left to change.
    if ((!_held || next == _kind.min || next == _kind.max) &&
        (_touched || widget.projectorId == null)) {
      _remember(next);
    }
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

  /// One step without a pointer: of a key that is down on a - or +, or of a
  /// screen reader, which is a whole press.
  void _activate(int delta) =>
      _atOnce && _press?.key == null ? _pressOnce(delta) : _step(delta);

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
    _endEdit();
    widget.onSend(value);
  }

  /// An arrow key that steps by [delta], down, repeated or let go.
  KeyEventResult _onStepKey(KeyEvent event, int delta) {
    if (_atOnce) {
      _onPressKey(event, delta);
      return KeyEventResult.handled;
    }
    if (_dropsRepeat(event)) return KeyEventResult.handled;
    if (event is KeyUpEvent) {
      _endHold();
    } else {
      _held = true;
      _step(delta);
    }
    return KeyEventResult.handled;
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowUp) return _onStepKey(event, 1);
    if (key == LogicalKeyboardKey.arrowDown) return _onStepKey(event, -1);
    if (_atOnce &&
        (key == LogicalKeyboardKey.enter ||
            key == LogicalKeyboardKey.numpadEnter)) {
      if (event is KeyDownEvent) _enter();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.escape && event is KeyDownEvent) {
      _held = false;
      // A - or + the pointer still holds must not step on from here.
      for (final hold in _holdKeys) {
        hold.currentState?.stop();
      }
      _atOnce ? _giveUp() : _giveUpEdit();
      // The key is down now: its repeats must not close what is around.
      swallowHeldAnswerKeys();
      _left.requestFocus();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  /// The slider's keys: those of the field, and Left and Right step too.
  /// Enter and Space do nothing, and nothing above hears of them.
  KeyEventResult _onSliderKey(FocusNode node, KeyEvent event) {
    final key = event.logicalKey;
    if (ActivationKeyGuard.activationKeys.contains(key)) {
      return KeyEventResult.handled;
    }
    final delta = switch (key) {
      LogicalKeyboardKey.arrowUp || LogicalKeyboardKey.arrowRight => 1,
      LogicalKeyboardKey.arrowDown || LogicalKeyboardKey.arrowLeft => -1,
      _ => null,
    };
    if (_sliding) {
      if (key == LogicalKeyboardKey.escape && event is KeyDownEvent) {
        _cancelSlide();
        swallowHeldAnswerKeys();
        return KeyEventResult.handled;
      }
      // The pointer has the number.
      return delta == null ? KeyEventResult.ignored : KeyEventResult.handled;
    }
    return delta == null ? _onKey(node, event) : _onStepKey(event, delta);
  }

  /// A held Enter or Space on - or + steps with every repeat. The button does
  /// the pressing; this only marks the hold.
  KeyEventResult _onButtonKey(KeyEvent event, int button) {
    if (ActivationKeyGuard.activationKeys.contains(event.logicalKey)) {
      if (_atOnce) {
        if (event is KeyDownEvent) {
          return _startPress(key: event.logicalKey, button: button)
              ? KeyEventResult.ignored
              : KeyEventResult.handled;
        }
        // Not the press of this key: it was down before, or that is over.
        if (_press?.key != event.logicalKey) return KeyEventResult.handled;
        if (event is KeyUpEvent) _finishPress();
        return KeyEventResult.ignored;
      }
      if (_dropsRepeat(event)) return KeyEventResult.handled;
      if (event is KeyDownEvent) _held = true;
      if (event is KeyUpEvent) _endHold();
    }
    return KeyEventResult.ignored;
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
    final asSlider = effectiveValueShow(widget.item, _kind) == PanelShow.slider;
    final padding = small || asSlider ? 0.0 : PanelValueRow._fieldPadding;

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
        inputFormatters: [valueNumberFormatter(_kind)],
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
        // also leave the field. At once the key itself sends, see [_onKey]:
        // here a held one would send again and again.
        onEditingComplete: () {
          if (_atOnce) return;
          _commit();
          _endEdit();
        },
        onChanged: (_) {
          // Typed text waits for Enter, also under a held key or button.
          if (_press != null) setState(_endPress);
          _change();
        },
      ),
    );

    // The row's buttons belong to the field: a click on one, also a disabled
    // one, does not leave it.
    Widget own(Widget child) => TapRegion(groupId: this, child: child);

    Widget step(int delta, {required bool enabled}) => own(
      Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onKeyEvent: (_, event) => _onButtonKey(event, delta),
        // The focus may leave with the key still down.
        onFocusChange: (focused) {
          if (focused) {
            _focusedStep = delta;
          } else {
            if (_focusedStep == delta) _focusedStep = 0;
            _cancelHold();
          }
        },
        child: PanelHoldButton(
          key: _holdKeys[delta < 0 ? 0 : 1],
          // On until it is let go, also at its limit: the press ends there.
          onStep: enabled || widget.enabled && _press?.button == delta
              ? () => _step(delta)
              : null,
          onActivate: () => _activate(delta),
          onHoldStart: () => _startHold(delta),
          onHoldEnd: _endHold,
          onHoldCancel: _cancelHold,
          onFingerMoved: _atOnce ? _breakOff : null,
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

    /// The slider and [field] in the room beside Set.
    Widget slider(PanelItemFace? face, Widget field) {
      final gap = small ? PanelValueRow._editGap : PanelValueRow._sliderGap;
      final thumb = PanelValueSlider(
        key: ValueKey('panel-value-slider-${widget.item.id}'),
        // At once a finger that went down before the first answer is for
        // nothing either.
        shownFor: widget.atOnce == null
            ? widget.projectorId
            : (widget.atOnce!.selection, _awaiting),
        kind: _kind,
        value: _kind.parse(_controller.text)?.clamp(_kind.min, _kind.max),
        current: face?.state == PanelFaceState.current,
        now: switch (widget.value?.reading) {
          NumberReading(:final steps) when face?.now != null => steps,
          _ => null,
        },
        label: panelControlLabel(widget.name, face) ?? widget.name,
        enabled: enabled,
        sliding: _sliding,
        focusNode: _sliderFocus,
        onKeyEvent: _onSliderKey,
        onStep: _activate,
        onEmptyLine: _atOnce ? _onEmptyLine : null,
        onStart: _startSlide,
        onSlide: _slide,
        onEnd: _endSlide,
        onCancel: _cancelSlide,
      );
      return LayoutBuilder(
        builder: (context, box) => Row(
          children: [
            Expanded(child: own(inert ? IgnorePointer(child: thumb) : thumb)),
            SizedBox(width: gap),
            SizedBox(
              width: PanelValueRow._sliderFieldWidth(
                _kind,
                MediaQuery.textScalerOf(context),
                room: box.maxWidth,
                gap: gap,
              ),
              child: field,
            ),
          ],
        ),
      );
    }

    return LabeledField(
      label: widget.name,
      disabled: !enabled,
      labelBuilder: (label, style) => ValueListenableBuilder<TextEditingValue>(
        valueListenable: _controller,
        builder: (_, _, _) => PanelLabelRow(label, style: style, face: _face()),
      ),
      child: Focus(
        focusNode: _left,
        child: ValueListenableBuilder<TextEditingValue>(
          valueListenable: _controller,
          builder: (context, text, _) {
            final current = _current;
            final face = _face();
            final spoken = Semantics(
              label: panelControlLabel(widget.name, face),
              child: field,
            );
            final input = inert ? IgnorePointer(child: spoken) : spoken;
            final row = Row(
              children: [
                if (asSlider)
                  Expanded(child: slider(face, input))
                else ...[
                  step(
                    -1,
                    enabled:
                        enabled && (current == null || current > _kind.min),
                  ),
                  SizedBox(width: gap),
                  Expanded(child: input),
                  SizedBox(width: gap),
                  step(
                    1,
                    enabled:
                        enabled && (current == null || current < _kind.max),
                  ),
                ],
                if (!_atOnce) ...[
                  SizedBox(width: sendGap),
                  own(
                    OncePerPress(
                      child: CommandButton(
                        key: ValueKey('panel-value-set-${widget.item.id}'),
                        label: _kind.sendLabel,
                        widestLabel: DropdownSendRow.widestSendLabel,
                        tonal: true,
                        inert: inert,
                        onPressed:
                            enabled &&
                                (_kind.parse(text.text) != null ||
                                    text.text.isEmpty &&
                                        (face?.isAwaited ?? false))
                            ? _send
                            : null,
                      ),
                    ),
                  ),
                ],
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
