import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../../core/theme/app_theme.dart';
import '../../../domain/projector_group.dart';
import '../common/dialog_parts.dart';
import '../common/focus_clear_of_fade.dart';
import '../common/ring_focus.dart';
import 'group_actions.dart';
import 'group_inline_editor.dart';

/// One group in Manage Groups: swatch, name, member count, its OSC address
/// as a read-only chip, an edit button that opens the editor in place and
/// a red delete button.
class GroupRow extends ConsumerWidget {
  const GroupRow({
    super.key,
    required this.group,
    required this.memberCount,
    required this.expanded,
    required this.onToggle,
    this.first = false,
    this.highlighted = false,
  });

  final ProjectorGroup group;
  final int memberCount;
  final bool expanded;
  final VoidCallback onToggle;

  /// No divider above the first row.
  final bool first;

  /// Brief tint for a group that was just created.
  final bool highlighted;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;
    final t = AppText.of(context);
    final surfaces = DialogSurfaces.of(context);
    final rowColor = highlighted
        ? cs.primaryContainer.withValues(alpha: 0.55)
        : expanded
        ? surfaces.editor
        : surfaces.card;
    // A control that takes keyboard focus is scrolled clear of the dialog
    // body's edges with its ring unclipped (the editor's Save at the end of a
    // long list), from here and not from the dialog's own file.
    return FocusClearOfFade(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!first)
            Divider(
              height: 1,
              thickness: 1,
              color: cs.outlineVariant.withValues(alpha: 0.6),
            ),
          AnimatedContainer(
            duration: const Duration(milliseconds: 600),
            curve: Curves.easeOut,
            color: rowColor,
            padding: const EdgeInsets.fromLTRB(16, 10, 10, 10),
            child: Row(
              children: [
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: Color(group.color),
                    borderRadius: BorderRadius.circular(9),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        group.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.body.copyWith(fontWeight: FontWeight.w600),
                      ),
                      // One line: wrapping beside the OSC chip and unwrapping
                      // when the editor hides it moved the row's buttons.
                      Text(
                        '$memberCount projector${memberCount == 1 ? '' : 's'}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.description,
                      ),
                    ],
                  ),
                ),
                if (!expanded && group.oscAddress.isNotEmpty) ...[
                  const SizedBox(width: 14),
                  Container(
                    // Fits the longest address a 24-character name gives; the
                    // cap only bites in a narrow window, where it ellipsizes.
                    constraints: const BoxConstraints(maxWidth: 240),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: surfaces.soft,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      group.oscAddress,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: t.monoSmall,
                    ),
                  ),
                ],
                const SizedBox(width: 6),
                // A compact icon button is a pill 32 px high.
                RingFocus(
                  radius: RingFocus.buttonRadius,
                  child: IconButton(
                    onPressed: onToggle,
                    iconSize: 18,
                    visualDensity: VisualDensity.compact,
                    style: RingFocus.style(),
                    tooltip: expanded ? 'Collapse' : 'Edit ${group.name}',
                    icon: Icon(
                      expanded ? Icons.expand_less : Icons.edit_outlined,
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                ),
                // In the row, not the editor, and shown either way, so the
                // edit button never moves when the row opens.
                RingFocus(
                  radius: RingFocus.buttonRadius,
                  child: IconButton(
                    key: ValueKey('delete-group-${group.id}'),
                    onPressed: () => confirmDeleteGroup(context, ref, group),
                    iconSize: 18,
                    visualDensity: VisualDensity.compact,
                    style: RingFocus.style(),
                    tooltip: 'Delete ${group.name}',
                    icon: Icon(Icons.delete_outline, color: cs.error),
                  ),
                ),
              ],
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOut,
            alignment: Alignment.topCenter,
            child: expanded
                ? GroupInlineEditor(group: group, onClose: onToggle)
                : const SizedBox(width: double.infinity),
          ),
        ],
      ),
    );
  }
}
