import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../core/theme/app_theme.dart';
import '../../../domain/command_library/library_entry.dart';
import '../../../domain/command_panel.dart';
import '../../../domain/command_source.dart';
import '../../../domain/confirm_wording.dart';
import '../../../domain/panel_send.dart';
import '../../../domain/panel_support.dart';
import '../../providers/command_panel_provider.dart';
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
import 'panel_mark.dart';
import 'panel_support_line.dart';
import 'panel_value_row.dart';

/// One item of a card as it looks outside Edit mode: an Action is a tonal
/// button, a Toggle an On / Off pair, a Choice a dropdown with its send
/// button or a group of buttons, a Value a number with its send button, a
/// Step a - and + pair, a raw command its name, its command and Run. Every
/// send goes through [sendWithConfirmation].
///
/// While a selected projector does not take a Library item, a line under the
/// control says so, and a control none of them takes is disabled. Edit mode
/// and the Library's [preview] show the item whatever is selected.
class PanelItemView extends ConsumerWidget {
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
  Widget build(BuildContext context, WidgetRef ref) {
    final raw = item.raw;
    if (raw != null) return _RawRow(item: item);
    final entry = item.libraryEntry;
    if (entry == null) return _UnknownRow(item: item);
    final name = item.label ?? entry.name;
    // The controls do not answer the pointer in Edit mode; the names still do,
    // for the tooltip of one that is cut.
    final inert = PanelEditScope.of(context);
    final checked = !preview && !inert;
    // Only this item's own answer, so another selection that changes nothing
    // here does not rebuild it.
    final support = checked
        ? ref.watch(
            panelTargetsProvider.select((t) => panelItemSupport(item, t)),
          )
        : PanelItemSupport.supported;
    final disabled = support.disabled;
    final control = switch (entry.kind) {
      ActionKind(:final command) => OncePerPress(
        child: CommandButton(
          key: ValueKey('panel-action-${item.id}'),
          label: name,
          tonal: true,
          tooltipWhenCut: true,
          markWords: PanelMarkScope.of(context),
          inert: inert,
          onPressed: disabled
              ? null
              : () => _send(context, ref, entry, command, what: name),
        ),
      ),
      ToggleKind(:final on, :final off) => OncePerPress(
        child: _ToggleRow(
          item: item,
          name: name,
          inert: inert,
          disabled: disabled,
          onOn: () => _send(context, ref, entry, on, what: '$name: On'),
          onOff: () => _send(context, ref, entry, off, what: '$name: Off'),
        ),
      ),
      final ChoiceKind kind
          when effectivePanelShow(item, kind) == PanelShow.buttons =>
        LabeledField(
          label: name,
          disabled: disabled,
          labelBuilder: _cutLabel,
          child: OncePerPress(
            child: PanelChoiceButtons(
              itemId: item.id,
              inert: inert,
              options: buttonOptionsOf(item, kind),
              disabled: support.deadOptions,
              onSend: (o) => _sendOption(context, ref, entry, name, o),
            ),
          ),
        ),
      final ChoiceKind kind => OncePerPress(
        child: _ChoiceDropdownRow(
          item: item,
          name: name,
          kind: kind,
          inert: inert,
          disabled: disabled,
          deadOptions: support.deadOptions,
          onSend: (o) => _sendOption(context, ref, entry, name, o),
        ),
      ),
      final ValueKind kind => PanelValueRow(
        // The library's preview shows one entry after another in this place.
        key: ValueKey('panel-value-${item.id}-${entry.id}'),
        item: item,
        name: name,
        kind: kind,
        inert: inert,
        narrow: narrow,
        enabled: !disabled,
        onSend: (number) => _send(
          context,
          ref,
          entry,
          kind.command(number),
          what: '$name: ${kind.text(number)}',
          button: kind.sendLabel,
        ),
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
          context,
          ref,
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
          ),
          radius: oneButton ? commandButtonRadius : 8,
          horizontalOutset: oneButton ? 0 : 3,
          child: control,
        ),
        if (note != null) PanelSupportLine(note: note),
      ],
    );
  }

  Future<void> _sendOption(
    BuildContext context,
    WidgetRef ref,
    LibraryEntry entry,
    String name,
    LibraryOption option,
  ) => _send(
    context,
    ref,
    entry,
    option.command,
    what: '$name: ${option.label}',
    button: (entry.kind as ChoiceKind).sendLabel,
    option: option,
  );

  Future<void> _send(
    BuildContext context,
    WidgetRef ref,
    LibraryEntry entry,
    String command, {
    required String what,
    String? button,
    LibraryOption? option,
  }) => sendWithConfirmation(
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

  /// A name above a control: one line, cut with the whole of it in a tooltip.
  static Widget _cutLabel(String label, TextStyle style) =>
      PanelCutText(label, style: style);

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
    required this.onOn,
    required this.onOff,
  });

  final PanelItem item;
  final String name;
  final bool inert;
  final bool disabled;
  final VoidCallback onOn;
  final VoidCallback onOff;

  @override
  Widget build(BuildContext context) => _PairRow(
    name: name,
    disabled: disabled,
    first: CommandButton(
      key: ValueKey('panel-on-${item.id}'),
      label: 'On',
      inert: inert,
      onPressed: disabled ? null : onOn,
    ),
    second: CommandButton(
      key: ValueKey('panel-off-${item.id}'),
      label: 'Off',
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
/// nothing, the send button sends the picked option.
class _ChoiceDropdownRow extends ConsumerWidget {
  const _ChoiceDropdownRow({
    required this.item,
    required this.name,
    required this.kind,
    required this.inert,
    required this.disabled,
    required this.deadOptions,
    required this.onSend,
  });

  final PanelItem item;
  final String name;
  final ChoiceKind kind;
  final bool inert;
  final bool disabled;

  /// The options no selected projector takes: left out of the list, except
  /// the picked one, which stays shown and cannot be sent.
  final Set<String> deadOptions;
  final ValueChanged<LibraryOption> onSend;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final picked = panelPickedOption(item, kind, deadOptions);
    return DropdownSendRow<String>(
      key: ValueKey('panel-choice-${item.id}'),
      label: name,
      labelBuilder: PanelItemView._cutLabel,
      inert: inert,
      sendLabel: kind.sendLabel,
      items: [
        for (final o in kind.options)
          if (o.id == picked.id || !deadOptions.contains(o.id))
            AppDropdownItem(value: o.id, label: o.label),
      ],
      value: picked.id,
      menuHeight: kind.options.length > 6 ? 300 : 260,
      onChanged: disabled
          ? null
          : (id) =>
                ref.read(commandPanelProvider.notifier).setPick(item.id, id),
      onSend: deadOptions.contains(picked.id) ? null : () => onSend(picked),
    );
  }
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
