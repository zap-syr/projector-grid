import 'package:material_ui/material_ui.dart';

import '../../../../../../core/theme/app_theme.dart';
import '../../../../domain/free_grid_view.dart';
import '../../common/confirm_dialog.dart';
import 'free_grid_parts.dart';

/// What the memory menu offers, and what each entry says.
class FreeGridMemoryMenu extends StatelessWidget {
  const FreeGridMemoryMenu({
    super.key,
    required this.slotLabel,
    required this.enabled,
    required this.backupTakenAt,
    required this.onRestoreBackup,
    required this.onDiscardChanges,
    required this.onReset,
  });

  /// `PC-1`.
  final String slotLabel;

  /// False while a read or a write runs: the button is disabled.
  final bool enabled;

  /// When the memory's backup was taken (UTC); null: there is none.
  final DateTime? backupTakenAt;
  final VoidCallback onRestoreBackup;

  /// Null while there is nothing to discard.
  final VoidCallback? onDiscardChanges;
  final VoidCallback onReset;

  @override
  Widget build(BuildContext context) {
    final taken = backupTakenAt;
    return MenuAnchor(
      alignmentOffset: const Offset(-272, 4),
      menuChildren: [
        _Item(
          key: const ValueKey('free-grid-menu-restore'),
          icon: Icons.history,
          title: 'Restore backup',
          description: taken == null
              ? 'No backup on this computer yet'
              : 'Backup of ${freeGridTimeLabel(taken)}, saved on this computer',
          onPressed: taken == null ? null : onRestoreBackup,
        ),
        _Item(
          key: const ValueKey('free-grid-menu-discard'),
          icon: Icons.undo,
          title: 'Discard changes',
          description: 'Go back to $slotLabel as last stored',
          onPressed: onDiscardChanges,
        ),
        const Divider(height: 9),
        _Item(
          key: const ValueKey('free-grid-menu-reset'),
          icon: Icons.restart_alt,
          title: 'Reset $slotLabel to neutral',
          description: 'Stores a flat table, no correction',
          onPressed: onReset,
          destructive: true,
        ),
      ],
      builder: (context, controller, _) => FreeGridIconButton(
        key: const ValueKey('free-grid-memory-more'),
        icon: FreeGridIcons.moreMemory,
        tooltip: 'More memory actions',
        // Its tooltip would lie over the menu it opens.
        showTooltip: !controller.isOpen,
        size: 28,
        onPressed: enabled
            ? () => controller.isOpen ? controller.close() : controller.open()
            : null,
      ),
    );
  }
}

class _Item extends StatelessWidget {
  const _Item({
    super.key,
    required this.icon,
    required this.title,
    required this.description,
    required this.onPressed,
    this.destructive = false,
  });

  final IconData icon;
  final String title;
  final String description;
  final VoidCallback? onPressed;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final t = AppText.of(context);
    final cs = Theme.of(context).colorScheme;
    final enabled = onPressed != null;
    final titleColor = !enabled
        ? t.disabled
        : destructive
        ? cs.error
        : t.primary;
    return MenuItemButton(
      onPressed: onPressed,
      style: MenuItemButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        minimumSize: const Size(0, 0),
      ),
      child: ConstrainedBox(
        // The menu is 300 wide with its 6 px inset and the item's 10 px
        // padding; a longer description wraps.
        constraints: const BoxConstraints.tightFor(width: 268),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 1),
              child: Icon(
                icon,
                size: 18,
                color: !enabled
                    ? t.disabled
                    : destructive
                    ? cs.error
                    : t.secondary,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: t.body.copyWith(
                      fontWeight: FontWeight.w500,
                      color: titleColor,
                    ),
                  ),
                  Text(
                    description,
                    style: t.description.copyWith(
                      color: enabled ? t.secondary : t.disabled,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- confirms

/// Asks before the memory is written flat. True when confirmed.
///
/// [backupDue] is whether this write is the first one to the memory in this
/// session, so it saves the table as a backup first; [backupTakenAt] names
/// the backup that stays otherwise.
Future<bool> confirmFreeGridReset(
  BuildContext context, {
  required String slotLabel,
  required String projector,
  required bool backupDue,
  required DateTime? backupTakenAt,
  bool unstoredChanges = false,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (_) => ConfirmDialog<bool>(
      icon: Icons.restart_alt,
      title: 'Reset $slotLabel to neutral?',
      subtitle: projector,
      monoSubtitle: true,
      destructive: true,
      changes: [
        ConfirmChange(
          icon: Icons.border_all,
          lead: '$slotLabel is stored flat',
          rest: ', the image shows with no correction',
        ),
        if (backupDue)
          ConfirmChange(
            icon: Icons.save_outlined,
            lead: 'The current $slotLabel table is saved as a backup',
            rest: 'on this computer, Restore backup brings it back',
          )
        else
          ConfirmChange(
            icon: Icons.save_outlined,
            lead: backupTakenAt == null
                ? 'The backup stays'
                : 'The backup of ${freeGridTimeLabel(backupTakenAt)} stays',
            rest: ', Restore backup brings it back',
          ),
        if (unstoredChanges)
          const ConfirmChange(
            icon: Icons.error_outline,
            lead: 'Changes not stored yet',
            rest: 'are discarded',
          ),
      ],
      actions: [
        const ConfirmAction(label: 'Cancel', value: false),
        ConfirmAction(
          label: 'Reset $slotLabel',
          value: true,
          kind: ConfirmActionKind.destructive,
        ),
      ],
    ),
  );
  return result ?? false;
}

/// What a confirm about unstored edits is for.
enum FreeGridDiscardAction { switchMemory, reload, leaveMode, closeDialog }

/// Asks before edits that are not stored go away: a memory switch, leaving the
/// Free Grid, closing the dialog. True when the operator confirmed; the edits
/// are then the caller's to discard. [targetLabel] is the memory a switch goes
/// to (`PC-2`). [livePreview] is false when the projector never got the edits:
/// there is nothing to put back on it then.
Future<bool> confirmFreeGridDiscard(
  BuildContext context, {
  required FreeGridDiscardAction action,
  required String slotLabel,
  required String projector,
  String? targetLabel,
  String? modeLabel,
  bool livePreview = true,
}) async {
  final discarded = ConfirmChange(
    icon: Icons.undo,
    lead: 'The changes to $slotLabel are discarded',
    rest: action == FreeGridDiscardAction.leaveMode || !livePreview
        ? ''
        : ', the projector goes back to $slotLabel as last stored',
  );
  final (title, button, changes) = switch (action) {
    FreeGridDiscardAction.switchMemory => (
      'Switch to $targetLabel without storing?',
      'Discard and switch',
      [
        discarded,
        ConfirmChange(
          icon: Icons.refresh,
          lead: '$targetLabel is read',
          rest: 'from the projector',
        ),
      ],
    ),
    FreeGridDiscardAction.reload => (
      'Reload $slotLabel without storing?',
      'Discard and reload',
      [
        discarded,
        ConfirmChange(
          icon: Icons.refresh,
          lead: '$slotLabel is read',
          rest: 'from the projector again',
        ),
      ],
    ),
    FreeGridDiscardAction.leaveMode => (
      'Leave Free Grid without storing?',
      'Discard and leave',
      [
        discarded,
        if (modeLabel != null)
          ConfirmChange(
            icon: Icons.tune,
            lead: '$modeLabel is selected',
            rest: 'on the projector',
          ),
      ],
    ),
    FreeGridDiscardAction.closeDialog => (
      'Close without storing?',
      'Discard and close',
      [discarded],
    ),
  };
  final result = await showDialog<bool>(
    context: context,
    builder: (_) => ConfirmDialog<bool>(
      icon: Icons.error_outline,
      title: title,
      subtitle: projector,
      monoSubtitle: true,
      destructive: true,
      changes: changes,
      actions: [
        const ConfirmAction(label: 'Cancel', value: false),
        ConfirmAction(
          label: button,
          value: true,
          kind: ConfirmActionKind.destructive,
        ),
      ],
    ),
  );
  return result ?? false;
}

/// Asks before the memory's backup is written back. True when confirmed.
Future<bool> confirmFreeGridRestore(
  BuildContext context, {
  required String slotLabel,
  required String projector,
  required DateTime backupTakenAt,
  bool backupOfUnstored = false,
  bool unstoredChanges = false,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (_) => ConfirmDialog<bool>(
      icon: Icons.history,
      title: 'Restore the $slotLabel backup?',
      subtitle: projector,
      monoSubtitle: true,
      changes: [
        // A backup of a memory that was never stored holds no correction:
        // restoring it is no "as it was on".
        if (backupOfUnstored)
          ConfirmChange(
            icon: Icons.history,
            lead: '$slotLabel goes back to no correction',
            rest: ', as it was before the first Store',
          )
        else
          ConfirmChange(
            icon: Icons.history,
            lead:
                '$slotLabel is stored as it was on '
                '${freeGridTimeLabel(backupTakenAt)}',
            rest: ', from the backup on this computer',
          ),
        ConfirmChange(
          icon: Icons.layers_clear_outlined,
          lead: 'The current $slotLabel table is replaced',
          rest: ', it is not backed up',
        ),
        if (unstoredChanges)
          const ConfirmChange(
            icon: Icons.error_outline,
            lead: 'Changes not stored yet',
            rest: 'are discarded',
          ),
      ],
      actions: [
        const ConfirmAction(label: 'Cancel', value: false),
        ConfirmAction(
          label: 'Restore $slotLabel',
          value: true,
          kind: ConfirmActionKind.filled,
        ),
      ],
    ),
  );
  return result ?? false;
}
