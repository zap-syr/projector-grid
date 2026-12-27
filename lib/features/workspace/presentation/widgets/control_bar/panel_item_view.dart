import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../core/theme/app_theme.dart';
import '../../../domain/command_library/library_entry.dart';
import '../../../domain/command_panel.dart';
import '../../../domain/command_source.dart';
import '../../../domain/confirm_wording.dart';
import '../../../domain/panel_item_face.dart';
import '../../../domain/panel_send.dart';
import '../../../domain/panel_support.dart';
import '../../../domain/panel_values.dart';
import '../../providers/command_panel_provider.dart';
import '../../providers/panel_at_once_provider.dart';
import '../../providers/panel_picks_provider.dart';
import '../../providers/panel_reader_provider.dart';
import '../../providers/panel_targets_provider.dart';
import '../common/app_dropdown.dart';
import '../common/dialog_parts.dart';
import '../common/focus_hold.dart';
import '../network_setup/activation_key_guard.dart';
import 'confirm_send.dart';
import 'control_bar_parts.dart';
import 'panel_choice_buttons.dart';
import 'panel_cut_text.dart';
import 'panel_edit_scope.dart';
import 'panel_label_row.dart';
import 'panel_mark.dart';
import 'panel_support_line.dart';
import 'panel_value_row.dart';

/// One item of a card as it looks outside Edit mode: an Action is a tonal
/// button, a Toggle an On / Off pair, a Choice a dropdown with its send
/// button or a group of buttons, a Value a number, with - and + or with a
/// slider, and its send button unless it is sent at once, a
/// Step a - and + pair, a raw command its name, its command and Run. Every
/// send goes through [sendOnceConfirmed].
///
/// While a selected projector does not take a Library item, a line under the
/// control says so, and a control none of them takes is disabled. Edit mode
/// and the Library's [preview] show the item whatever is selected.
///
/// With one projector selected an item that can be read shows what that
/// projector has: in the dropdown or the number, or as a mark on one of the
/// buttons. A pick of the user takes its place until it is sent
/// (`panelPicksProvider`).
class PanelItemView extends ConsumerStatefulWidget {
  const PanelItemView({
    super.key,
    required this.item,
    this.narrow = false,
    this.preview = false,
  });

  final PanelItem item;

  /// Drawn where there is less room than on the bar.
  final bool narrow;

  /// Drawn as the Library's preview, which stands for no selection.
  final bool preview;

  @override
  ConsumerState<PanelItemView> createState() => _PanelItemViewState();
}

/// What an item shows of the projector [id]. [slow]: its first answer takes
/// long.
typedef _Seen = ({String id, PanelValue? value, bool slow, PanelPick? pick});

class _PanelItemViewState extends ConsumerState<PanelItemView> {
  PanelItem get item => widget.item;

  /// The projector whose value the item shows, and what is known of it, as the
  /// last build saw them.
  _Seen? _seen;

  /// [_seen] from when the dropdown's list opened, until it closes: the list
  /// and the value under it stay as the user found them.
  _Seen? _listed;

  var _listOpen = false;

  /// The pointers that are down on the row: more than one with touch. The press
  /// that closes the list can be on Set: until it ends the value stays, or Set
  /// would send one the user has not seen.
  final _pressed = <int>{};

  void _onListOpen(bool open) {
    _listOpen = open;
    if (open) {
      _listed = _seen;
    } else {
      _endListed();
    }
  }

  void _onRelease(PointerEvent event) {
    _pressed.remove(event.pointer);
    // This hears of the release before the button's tap fires.
    scheduleMicrotask(_endListed);
  }

  void _endListed() {
    if (!mounted || _listOpen || _pressed.isNotEmpty || _listed == null) return;
    setState(() => _listed = null);
  }

  /// The id of the projector to show the value of; null for none, several, or
  /// an item whose value cannot be asked.
  String? _watchProjector() {
    final entry = item.libraryEntry!;
    final hasValue = switch (entry.kind) {
      ToggleKind() || ChoiceKind() || ValueKind() => entry.query != null,
      ActionKind() || StepKind() => false,
    };
    return hasValue
        ? ref.watch(panelTargetsProvider.select((t) => t.single))
        : null;
  }

  @override
  Widget build(BuildContext context) {
    final raw = item.raw;
    if (raw != null) return _RawRow(item: item);
    final entry = item.libraryEntry;
    if (entry == null) return _UnknownRow(item: item);
    final name = item.label ?? entry.name;
    // The controls do not answer the pointer in Edit mode; the names still do,
    // for the tooltip of one that is cut.
    final inert = PanelEditScope.of(context);
    final checked = !widget.preview && !inert;
    var projectorId = checked ? _watchProjector() : null;
    var pick = projectorId == null
        ? null
        : ref.watch(panelPicksProvider.select((p) => p[item.id]));
    // For one projector the line is about the option chosen for it, not about
    // the one the panel remembers.
    final asked = projectorId == null
        ? item
        : item.copyWith(
            pick: switch (pick?.value) {
              OptionReading(:final option) => option.id,
              _ => null,
            },
          );
    // Only this item's own answer, so another selection that changes nothing
    // here does not rebuild it.
    final support = checked
        ? ref.watch(
            panelTargetsProvider.select((t) => panelItemSupport(asked, t)),
          )
        : PanelItemSupport.supported;
    final disabled = support.disabled;
    if (disabled) projectorId = null;
    final id = projectorId;
    // While nothing is asked (the tab is hidden, the window minimized) the item
    // keeps what it showed, so it is not empty for a frame when it is back.
    PanelValue? value;
    var slow = false;
    if (id != null) {
      final bool asked;
      final PanelValue? answer;
      (asked, answer, slow) = ref.watch(
        panelReaderProvider.select(
          (r) => (
            r.projectorId == id,
            r.values[entry.id],
            r.projectorId == id && r.slow.contains(entry.id),
          ),
        ),
      );
      value = asked
          ? answer
          : _seen?.id == id
          ? _seen?.value
          : null;
    }
    if (_listed case final listed? when listed.id == id) {
      value = listed.value;
      slow = listed.slow;
      pick = listed.pick;
    }
    _seen = id == null ? null : (id: id, value: value, slow: slow, pick: pick);
    final face = id == null
        ? null
        : panelItemFace(entry.kind, value, pick, slow: slow);
    PanelButtonMark markOf(PanelReading option) => id == null
        ? PanelButtonMark.none
        : panelButtonMark(value?.reading, option, slow: slow);
    final control = switch (entry.kind) {
      ActionKind(:final command) => OncePerPress(
        child: CommandButton(
          key: ValueKey('panel-action-${item.id}'),
          label: name,
          tonal: true,
          tooltipWhenCut: true,
          markWords: PanelMarkScope.of(context),
          inert: inert,
          onPressed: disabled ? null : () => _send(entry, command, what: name),
        ),
      ),
      ToggleKind(:final on, :final off) => OncePerPress(
        child: _ToggleRow(
          item: item,
          name: name,
          inert: inert,
          disabled: disabled,
          onMark: markOf(const SwitchReading(on: true)),
          offMark: markOf(const SwitchReading(on: false)),
          onOn: () => _send(entry, on, what: '$name: On'),
          onOff: () => _send(entry, off, what: '$name: Off'),
        ),
      ),
      final ChoiceKind kind
          when effectivePanelShow(item, kind) == PanelShow.buttons =>
        LabeledField(
          label: name,
          disabled: disabled,
          // The marks say which one it is; words only while none can.
          labelBuilder: (label, style) => PanelLabelRow(
            label,
            style: style,
            face: switch (value?.reading) {
              null || NotReadable() || UnknownReading() => face,
              _ => null,
            },
          ),
          child: OncePerPress(
            child: PanelChoiceButtons(
              itemId: item.id,
              inert: inert,
              options: shownOptions(item, kind),
              disabled: support.deadOptions,
              markOf: (o) => markOf(OptionReading(o)),
              onSend: (o) => _sendOption(entry, name, o),
            ),
          ),
        ),
      final ChoiceKind kind => OncePerPress(
        child: Listener(
          onPointerDown: (event) => _pressed.add(event.pointer),
          onPointerUp: _onRelease,
          onPointerCancel: _onRelease,
          child: _ChoiceDropdownRow(
            item: item,
            name: name,
            kind: kind,
            inert: inert,
            disabled: disabled,
            deadOptions: support.deadOptions,
            face: face,
            onOpenChanged: _onListOpen,
            onPick: (option) => _pick(id, option),
            onSend: (o) => _sendOption(entry, name, o, shown: true),
          ),
        ),
      ),
      final ValueKind kind => PanelValueRow(
        // The library's preview shows one entry after another in this place.
        key: ValueKey('panel-value-${item.id}-${entry.id}'),
        item: item,
        name: name,
        kind: kind,
        inert: inert,
        narrow: widget.narrow,
        enabled: !disabled,
        projectorId: id,
        value: value,
        slow: slow,
        pick: pick,
        atOnce: checked && effectivePanelSend(item) == PanelSend.atOnce
            ? ref.watch(panelAtOnceProvider.select((s) => s.of(item.id)))
            : null,
        onSend: (number) => _send(
          entry,
          kind.command(number),
          what: '$name: ${kind.text(number)}',
          button: kind.sendLabel,
          shown: NumberReading(number),
        ),
        onSendAtOnce: (number) => _sendAtOnce(entry, kind, name, number),
      ),
      StepKind(:final minus, :final plus) => _StepRow(
        key: ValueKey('panel-step-${item.id}'),
        item: item,
        name: name,
        minus: minus,
        plus: plus,
        inert: inert,
        disabled: disabled,
        onStep: (step) => _send(
          entry,
          step.command,
          what: '$name: ${step.word}',
          button: step.word,
        ),
      ),
    };
    if (!checked) return control;
    final note = support.note;
    // An Action is one button and takes its ring; else the ring frames the
    // rows, with room at both ends.
    final oneButton = entry.kind is ActionKind;
    // Always the same Column, so the control keeps its state (a typed
    // number) when the line comes or goes.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        FocusHold(
          change: (
            disabled,
            (support.deadOptions.toList()..sort()).join(' '),
            item.value,
            // An answer builds the dropdown anew, or turns the send button or
            // a - or + off. A pick is made in here and is no such change.
            id,
            value,
          ),
          radius: oneButton ? commandButtonRadius : 8,
          horizontalOutset: oneButton ? 0 : 3,
          child: control,
        ),
        if (note != null) PanelSupportLine(note: note),
      ],
    );
  }

  /// Takes a pick made in the dropdown: for the panel, and for the projector
  /// [id] whose value the dropdown shows.
  void _pick(String? id, LibraryOption option) {
    // The row of a value the item does not offer only says what the projector
    // has: choosing it is no pick. What was seen is let go as the list closes.
    final kind = item.libraryEntry!.kind as ChoiceKind;
    if (!shownOptions(item, kind).contains(option)) return;
    _listed = null;
    if (id != null) {
      ref
          .read(panelPicksProvider.notifier)
          .set(id, item, OptionReading(option));
    }
    ref.read(commandPanelProvider.notifier).setPick(item.id, option.id);
  }

  /// [shown]: the option is the one the dropdown shows, not a button's own.
  Future<void> _sendOption(
    LibraryEntry entry,
    String name,
    LibraryOption option, {
    bool shown = false,
  }) => _send(
    entry,
    option.command,
    what: '$name: ${option.label}',
    button: (entry.kind as ChoiceKind).sendLabel,
    option: option,
    shown: shown ? OptionReading(option) : null,
  );

  /// Sends [command]. [shown] is the value on the control that it sets: what
  /// the projector answers meanwhile does not replace it.
  Future<void> _send(
    LibraryEntry entry,
    String command, {
    required String what,
    String? button,
    LibraryOption? option,
    PanelReading? shown,
  }) async {
    final id = _seen?.id;
    final picks = shown == null || id == null
        ? null
        : ref.read(panelPicksProvider.notifier);
    final hold = picks?.hold(id!, item, shown!);
    try {
      await sendWithConfirmation(
        context,
        ref,
        command,
        source: CommandSource.controlBar,
        takes: (model) => projectorTakes(entry, model, option),
        panelWording: panelEntryWording(
          entry: entry,
          what: what,
          button: button ?? _confirmLabel(entry, command),
          option: option?.label,
        ),
      );
    } finally {
      if (hold != null) picks!.release(hold);
    }
  }

  /// Sends [number] of an item without Set, behind the one of it that is on its
  /// way. The number stays on the control meanwhile, as in [_send]. False when
  /// nothing is sent (Cancel): the control then has what it had before.
  Future<bool> _sendAtOnce(
    LibraryEntry entry,
    ValueKind kind,
    String name,
    int number,
  ) async {
    final item = this.item;
    final id = _seen?.id;
    final picks = ref.read(panelPicksProvider.notifier);
    final sends = ref.read(panelAtOnceProvider.notifier);
    final selection = sends.currentSelection();
    final was = ref.read(panelAtOnceProvider);
    final before = was.numbers[item.id];
    final beforeReached = before != null && was.reached[item.id] == before;
    void show(int? number) => sends.show(item.id, number, selection: selection);
    if (id == null) {
      show(number);
    } else {
      picks.beginEdit(id, item);
    }
    final hold = id == null
        ? null
        : picks.hold(id, item, NumberReading(number));
    var sent = false;
    try {
      return await sendOnceConfirmed(
        context,
        ref,
        kind.command(number),
        source: CommandSource.controlBar,
        takes: (model) => projectorTakes(entry, model, null),
        panelWording: panelEntryWording(
          entry: entry,
          what: '$name: ${kind.text(number)}',
          button: kind.sendLabel,
          option: null,
        ),
        oncePerSelection: true,
        send: (command) {
          sent = true;
          if (id != null) picks.endEdit(item);
          return sends.send(
            item,
            number,
            project: command.project,
            projectors: command.projectors,
            projectorId: id,
            send: (ids) async => (await command.send(ids)).ok > 0,
          );
        },
      );
    } finally {
      if (hold != null) picks.release(hold);
      if (!sent) {
        if (id != null) {
          picks.giveUpEdit(id, item);
        } else {
          // A sent number that was replaced under the question stays gone.
          final replaced =
              beforeReached &&
              ref.read(panelAtOnceProvider).reached[item.id] != before;
          show(replaced ? null : before);
        }
      }
    }
  }

  /// The label of the confirm button of an Action or Toggle, which have no
  /// send label of their own.
  static String _confirmLabel(LibraryEntry entry, String command) =>
      switch (entry.kind) {
        ToggleKind(:final on) => command == on ? 'On' : 'Off',
        _ => 'Send',
      };
}

/// A label, then an outlined On and Off sharing the rest of a 36 px row.
class _ToggleRow extends StatelessWidget {
  const _ToggleRow({
    required this.item,
    required this.name,
    required this.inert,
    required this.disabled,
    required this.onMark,
    required this.offMark,
    required this.onOn,
    required this.onOff,
  });

  final PanelItem item;
  final String name;
  final bool inert;
  final bool disabled;
  final PanelButtonMark onMark;
  final PanelButtonMark offMark;
  final VoidCallback onOn;
  final VoidCallback onOff;

  @override
  Widget build(BuildContext context) => _PairRow(
    name: name,
    disabled: disabled,
    first: CommandButton(
      key: ValueKey('panel-on-${item.id}'),
      label: 'On',
      mark: onMark,
      tooltip: onMark.words,
      inert: inert,
      onPressed: disabled ? null : onOn,
    ),
    second: CommandButton(
      key: ValueKey('panel-off-${item.id}'),
      label: 'Off',
      mark: offMark,
      tooltip: offMark.words,
      inert: inert,
      onPressed: disabled ? null : onOff,
    ),
  );
}

/// A label, then an outlined - and + with the direction in a tooltip. One
/// press is one command: a held key does not repeat it, and a press while the
/// last one is still going is dropped, so the lens stops when the operator
/// does.
class _StepRow extends ConsumerWidget {
  const _StepRow({
    super.key,
    required this.item,
    required this.name,
    required this.minus,
    required this.plus,
    required this.inert,
    required this.disabled,
    required this.onStep,
  });

  final PanelItem item;
  final String name;
  final LibraryStep minus;
  final LibraryStep plus;
  final bool inert;
  final bool disabled;
  final Future<void> Function(LibraryStep step) onStep;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    Widget button(String side, IconData icon, LibraryStep step) => OncePerPress(
      child: CommandButton(
        key: ValueKey('panel-step-$side-${item.id}'),
        label: '$name: ${step.word}',
        tooltip: step.word,
        icon: icon,
        iconOnly: true,
        inert: inert,
        onPressed: disabled
            ? null
            : () => ref
                  .read(commandPanelProvider.notifier)
                  .step(item.id, () => onStep(step)),
      ),
    );
    return _PairRow(
      name: name,
      disabled: disabled,
      first: button('minus', Icons.remove, minus),
      second: button('plus', Icons.add, plus),
    );
  }
}

/// The label column and two buttons sharing the rest of a 36 px row.
class _PairRow extends StatelessWidget {
  const _PairRow({
    required this.name,
    required this.disabled,
    required this.first,
    required this.second,
  });

  final String name;

  /// Both buttons are off, so the label dims with them.
  final bool disabled;
  final Widget first;
  final Widget second;

  /// The column the labels of one card share, so the buttons line up: 128 px,
  /// then 8 px of air, so the buttons start 136 px in.
  static const double labelWidth = 128;
  static const double labelGap = 8;

  /// In Edit mode the handle and the menu button take 64 px from the row, so
  /// the label gives 32 of its own back and On / Off stay wide enough.
  static const double editLabelWidth = 96;

  @override
  Widget build(BuildContext context) {
    return CommandRow(
      label: name,
      labelWidth: PanelEditScope.of(context) ? editLabelWidth : labelWidth,
      labelGap: labelGap,
      height: ControlBarMetrics.commandButtonHeight,
      labelBuilder: (label, style) => PanelCutText(
        label,
        style: disabled
            ? style.copyWith(color: AppText.of(context).disabled)
            : style,
      ),
      first: first,
      second: second,
    );
  }
}

/// A Choice as a dropdown: picking stores the pick on the panel and sends
/// nothing, the send button sends the shown option: the picked one, or with
/// [face] the one it holds.
class _ChoiceDropdownRow extends StatelessWidget {
  const _ChoiceDropdownRow({
    required this.item,
    required this.name,
    required this.kind,
    required this.inert,
    required this.disabled,
    required this.deadOptions,
    required this.face,
    required this.onOpenChanged,
    required this.onPick,
    required this.onSend,
  });

  final PanelItem item;
  final String name;
  final ChoiceKind kind;
  final bool inert;
  final bool disabled;

  /// The options no selected projector takes: left out of the list, except
  /// the shown one, which cannot be sent.
  final Set<String> deadOptions;

  /// What it shows for one projector; null shows the panel's own pick.
  final PanelItemFace? face;
  final ValueChanged<bool> onOpenChanged;
  final ValueChanged<LibraryOption> onPick;
  final ValueChanged<LibraryOption> onSend;

  @override
  Widget build(BuildContext context) {
    final face = this.face;
    final shown = face == null
        ? panelPickedOption(item, kind, deadOptions)
        : switch (face.shown) {
            OptionReading(:final option) => option,
            _ => null,
          };
    final offered = shownOptions(item, kind);
    // The projector can have an option the item does not offer: it is shown,
    // as that is what the projector has, and cannot be sent.
    final notOffered = shown != null && !offered.contains(shown);
    return DropdownSendRow<String>(
      key: ValueKey('panel-choice-${item.id}'),
      label: name,
      labelBuilder: (label, style) =>
          PanelLabelRow(label, style: style, face: face),
      semanticLabel: panelControlLabel(name, face),
      hintText: shown == null ? 'Select option' : null,
      inert: inert,
      sendLabel: kind.sendLabel,
      items: [
        if (notOffered) AppDropdownItem(value: shown.id, label: shown.label),
        for (final o in offered)
          if (o.id == shown?.id || !deadOptions.contains(o.id))
            AppDropdownItem(value: o.id, label: o.label),
      ],
      value: shown?.id,
      menuHeight: offered.length > 6 ? 300 : 260,
      onOpenChanged: onOpenChanged,
      onChanged: disabled ? null : (id) => onPick(kind.optionById(id)!),
      onSend: shown == null
          ? (face!.sendLooksOn ? _nothing : null)
          : notOffered || deadOptions.contains(shown.id)
          ? null
          : () => onSend(shown),
    );
  }

  /// The send button while the first answer is awaited.
  static void _nothing() {}
}

/// A raw command: its name, the command in mono and Run.
class _RawRow extends ConsumerWidget {
  const _RawRow({required this.item});

  final PanelItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final raw = item.raw!;
    final t = AppText.of(context);
    return SizedBox(
      height: ControlBarMetrics.commandButtonHeight,
      child: Row(
        spacing: 8,
        children: [
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // 20 + 16 px: the two lines fill the 36 px row exactly.
                PanelCutText(
                  raw.name,
                  style: t.body.copyWith(
                    fontWeight: FontWeight.w600,
                    height: 20 / 14,
                  ),
                ),
                // A search finds a raw item by its name, so the command
                // string is never tinted.
                PanelCutText(
                  raw.command,
                  marked: false,
                  style: t.monoSmall.copyWith(height: 16 / 12),
                ),
              ],
            ),
          ),
          OncePerPress(
            child: CommandButton(
              key: ValueKey('run-${raw.id}'),
              label: 'Run',
              icon: Icons.play_arrow,
              tonal: true,
              inert: PanelEditScope.of(context),
              // Asked about by the Panel commands choice, whatever the command
              // says.
              onPressed: () => sendWithConfirmation(
                context,
                ref,
                raw.command,
                source: CommandSource.controlBar,
                customName: raw.name,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// An item of an entry this version does not have (the panel was saved by a
/// newer version): kept and written back as it is, shown inert.
class _UnknownRow extends StatelessWidget {
  const _UnknownRow({required this.item});

  final PanelItem item;

  @override
  Widget build(BuildContext context) {
    final t = AppText.of(context);
    final label = item.unknownJson?['label'];
    return SizedBox(
      key: ValueKey('panel-unknown-${item.id}'),
      height: ControlBarMetrics.commandButtonHeight,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PanelCutText(
            label is String && label.isNotEmpty ? label : item.entry!,
            style: t.body.copyWith(
              fontWeight: FontWeight.w600,
              color: t.disabled,
            ),
          ),
          Text('Not available in this version', style: t.caption),
        ],
      ),
    );
  }
}
