import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../core/theme/app_theme.dart';
import '../../../domain/command_library/library_entry.dart';
import '../../../domain/command_panel.dart';
import '../../../domain/command_source.dart';
import '../../../domain/confirm_wording.dart';
import '../../../domain/panel_button_layout.dart';
import '../../providers/command_panel_provider.dart';
import '../common/app_dropdown.dart';
import '../common/dialog_parts.dart';
import 'confirm_send.dart';
import 'control_bar_parts.dart';
import 'panel_choice_buttons.dart';
import 'panel_cut_text.dart';

/// One item of a card as it looks outside Edit mode: an Action is a tonal
/// button, a Toggle an On / Off pair, a Choice a dropdown with its send
/// button or a group of buttons, a raw command its name, its command and Run.
/// Every send goes through [sendWithConfirmation].
class PanelItemView extends ConsumerWidget {
  const PanelItemView({super.key, required this.item});

  final PanelItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final raw = item.raw;
    if (raw != null) return _RawRow(item: item);
    final entry = item.libraryEntry;
    if (entry == null) return _UnknownRow(item: item);
    final name = item.label ?? entry.name;
    return switch (entry.kind) {
      ActionKind(:final command) => CommandButton(
        key: ValueKey('panel-action-${item.id}'),
        label: name,
        tonal: true,
        onPressed: () => _send(context, ref, entry, command, what: name),
      ),
      ToggleKind(:final on, :final off) => _ToggleRow(
        item: item,
        name: name,
        onOn: () => _send(context, ref, entry, on, what: '$name: On'),
        onOff: () => _send(context, ref, entry, off, what: '$name: Off'),
      ),
      final ChoiceKind kind when item.show == PanelShow.buttons => LabeledField(
        label: name,
        child: PanelChoiceButtons(
          itemId: item.id,
          options: _buttonOptions(item, kind),
          onSend: (o) => _sendOption(context, ref, entry, name, o),
        ),
      ),
      final ChoiceKind kind => _ChoiceDropdownRow(
        item: item,
        name: name,
        kind: kind,
        onSend: (o) => _sendOption(context, ref, entry, name, o),
      ),
    };
  }

  /// The options that get a button: the ones the item stores, else all, and
  /// never more than [kMaxPanelButtons].
  static List<LibraryOption> _buttonOptions(PanelItem item, ChoiceKind kind) {
    final stored = item.options;
    final chosen = stored == null
        ? kind.options
        : [
            for (final o in kind.options)
              if (stored.contains(o.id)) o,
          ];
    return (chosen.isEmpty ? kind.options : chosen)
        .take(kMaxPanelButtons)
        .toList();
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
  );

  Future<void> _send(
    BuildContext context,
    WidgetRef ref,
    LibraryEntry entry,
    String command, {
    required String what,
    String? button,
  }) => sendWithConfirmation(
    context,
    ref,
    command,
    source: CommandSource.controlBar,
    panelWording: panelEntryWording(
      entry: entry,
      what: what,
      button: button ?? _confirmLabel(entry, command),
    ),
  );

  /// The label of the confirm button of an Action or Toggle, which have no
  /// send label of their own.
  static String _confirmLabel(LibraryEntry entry, String command) =>
      switch (entry.kind) {
        ToggleKind(:final on) => command == on ? 'On' : 'Off',
        _ => 'Run',
      };
}

/// A label, then an outlined On and Off sharing the rest of a 36 px row.
class _ToggleRow extends StatelessWidget {
  const _ToggleRow({
    required this.item,
    required this.name,
    required this.onOn,
    required this.onOff,
  });

  final PanelItem item;
  final String name;
  final VoidCallback onOn;
  final VoidCallback onOff;

  /// The column the labels of one card share, so the buttons line up.
  static const double labelWidth = 128;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: ControlBarMetrics.commandButtonHeight,
      child: Row(
        spacing: 8,
        children: [
          SizedBox(
            width: labelWidth - 8,
            child: PanelCutText(
              name,
              style: AppText.of(context).body
                  .copyWith(fontWeight: FontWeight.w500),
            ),
          ),
          Expanded(
            child: CommandButton(
              key: ValueKey('panel-on-${item.id}'),
              label: 'On',
              onPressed: onOn,
            ),
          ),
          Expanded(
            child: CommandButton(
              key: ValueKey('panel-off-${item.id}'),
              label: 'Off',
              onPressed: onOff,
            ),
          ),
        ],
      ),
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
    required this.onSend,
  });

  final PanelItem item;
  final String name;
  final ChoiceKind kind;
  final ValueChanged<LibraryOption> onSend;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // A stored pick this version does not list reads as the first option.
    final picked =
        (item.pick == null ? null : kind.optionById(item.pick!)) ??
        kind.options.first;
    return DropdownSendRow<String>(
      key: ValueKey('panel-choice-${item.id}'),
      label: name,
      sendLabel: kind.sendLabel,
      items: [
        for (final o in kind.options)
          AppDropdownItem(value: o.id, label: o.label),
      ],
      value: picked.id,
      menuHeight: kind.options.length > 6 ? 300 : 260,
      onChanged: (id) =>
          ref.read(commandPanelProvider.notifier).setPick(item.id, id),
      onSend: () => onSend(picked),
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
                PanelCutText(
                  raw.command,
                  style: t.monoSmall.copyWith(height: 16 / 12),
                ),
              ],
            ),
          ),
          CommandButton(
            key: ValueKey('run-${raw.id}'),
            label: 'Run',
            icon: Icons.play_arrow,
            tonal: true,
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
