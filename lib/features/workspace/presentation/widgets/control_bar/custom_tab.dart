import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../../core/theme/app_theme.dart';
import '../../../domain/command_source.dart';
import '../../../domain/custom_command.dart';
import '../../providers/custom_commands_provider.dart';
import '../common/confirm_dialog.dart';
import '../common/dashed_border.dart';
import '../common/dialog_parts.dart';
import '../common/ring_focus.dart';
import '../custom_command_dialog.dart';
import 'confirm_send.dart';
import 'control_bar_parts.dart';
import 'control_bar_scroll.dart';

/// The user's commands in one card (drag to reorder, Run, ⋮ with Edit and
/// Delete) and a dashed Add command button. Their OSC addresses are in the
/// OSC reference.
class CustomTab extends ConsumerWidget {
  const CustomTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final commands = ref.watch(customCommandsProvider);
    final notifier = ref.read(customCommandsProvider.notifier);
    final t = AppText.of(context);

    return ControlBarScroll(
      children: [
        ControlBarCard(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
          child: commands.isEmpty
              ? Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    'No custom commands yet',
                    textAlign: TextAlign.center,
                    style: t.description,
                  ),
                )
              : ReorderableListView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  buildDefaultDragHandles: false,
                  itemCount: commands.length,
                  onReorderItem: notifier.reorder,
                  itemBuilder: (context, index) {
                    final cmd = commands[index];
                    return _CommandRow(
                      key: ValueKey(cmd.id),
                      index: index,
                      command: cmd,
                      showDivider: index > 0,
                      // Asked about by the Custom commands choice, whatever
                      // the command says.
                      onRun: () => sendWithConfirmation(
                        context,
                        ref,
                        cmd.command,
                        source: CommandSource.controlBar,
                        customName: cmd.name,
                      ),
                      onEdit: () => showDialog<void>(
                        context: context,
                        builder: (_) => CustomCommandDialog(existing: cmd),
                      ),
                      onDelete: () async {
                        final confirmed = await confirmDestructive(
                          context,
                          title: 'Delete "${cmd.name}"?',
                          subtitle: 'The command is removed from this app.',
                          confirmLabel: 'Delete',
                          changes: [
                            ConfirmChange(
                              icon: Icons.sensors,
                              lead: '/pgrid/all/custom/${cmd.oscSlug}',
                              rest: 'no longer answers',
                              monoLead: true,
                            ),
                          ],
                        );
                        if (confirmed) notifier.remove(cmd.id);
                      },
                    );
                  },
                ),
        ),
        const _AddCommandButton(),
      ],
    );
  }
}

class _AddCommandButton extends StatelessWidget {
  const _AddCommandButton();

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final t = AppText.of(context);
    // The ring goes around the dashed outline, not inside it.
    return RingFocus(
      radius: commandButtonRadius,
      child: DashedBorder(
        radius: commandButtonRadius,
        color: t.tertiary,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            key: const ValueKey('add-custom-command'),
            borderRadius: BorderRadius.circular(commandButtonRadius),
            onTap: () => showDialog<void>(
              context: context,
              builder: (_) => const CustomCommandDialog(),
            ),
            // The ring is the focus look.
            focusColor: Colors.transparent,
            child: SizedBox(
              height: ControlBarMetrics.commandButtonHeight,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.add, size: 18, color: cs.primary),
                  const SizedBox(width: 6),
                  Text(
                    'Add command',
                    style: t.body.copyWith(
                      fontWeight: FontWeight.w600,
                      color: cs.primary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CommandRow extends StatelessWidget {
  const _CommandRow({
    super.key,
    required this.index,
    required this.command,
    required this.showDivider,
    required this.onRun,
    required this.onEdit,
    required this.onDelete,
  });

  final int index;
  final CustomCommand command;
  final bool showDivider;
  final VoidCallback onRun;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final t = AppText.of(context);
    final cs = Theme.of(context).colorScheme;
    return Container(
      decoration: BoxDecoration(
        // Filled, so the row lifted while dragging isn't see-through.
        color: DialogSurfaces.of(context).card,
        border: showDivider
            ? Border(
                top: BorderSide(
                  color: cs.outlineVariant.withValues(alpha: 0.6),
                ),
              )
            : null,
      ),
      // 4 px on the right: the list is a clipping viewport, and the more
      // button's focus ring reaches 4 px past its face.
      padding: const EdgeInsets.fromLTRB(0, 10, 4, 10),
      child: Row(
        children: [
          ReorderableDragStartListener(
            index: index,
            child: MouseRegion(
              cursor: SystemMouseCursors.grab,
              child: SizedBox(
                width: 28,
                height: 36,
                child: Icon(Icons.drag_indicator, size: 16, color: t.tertiary),
              ),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  command.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: t.body.copyWith(fontWeight: FontWeight.w600),
                ),
                Text(
                  command.command,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: t.monoSmall,
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          CommandButton(
            key: ValueKey('run-${command.id}'),
            label: 'Run',
            icon: Icons.play_arrow,
            tonal: true,
            onPressed: onRun,
          ),
          // 6 px: the more button's ring reaches 4 px, which leaves 2 px of
          // air before Run's filled face.
          const SizedBox(width: 6),
          _MoreMenu(
            key: ValueKey('more-${command.id}'),
            onEdit: onEdit,
            onDelete: onDelete,
          ),
        ],
      ),
    );
  }
}

/// The ⋮ menu of a command row: Edit and Delete.
class _MoreMenu extends StatelessWidget {
  const _MoreMenu({super.key, required this.onEdit, required this.onDelete});

  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final t = AppText.of(context);
    return MenuAnchor(
      menuChildren: [
        MenuItemButton(
          leadingIcon: Icon(Icons.edit_outlined, size: 18, color: t.secondary),
          onPressed: onEdit,
          child: const Text('Edit'),
        ),
        MenuItemButton(
          leadingIcon: Icon(Icons.delete_outline, size: 18, color: cs.error),
          onPressed: onDelete,
          child: Text('Delete', style: TextStyle(color: cs.error)),
        ),
      ],
      builder: (context, controller, _) => RingFocus(
        // A compact icon button is a pill 32 px high.
        radius: RingFocus.buttonRadius,
        child: IconButton(
          iconSize: 18,
          visualDensity: VisualDensity.compact,
          color: t.secondary,
          style: RingFocus.style(),
          icon: const Icon(Icons.more_vert),
          onPressed: () =>
              controller.isOpen ? controller.close() : controller.open(),
        ),
      ),
    );
  }
}
