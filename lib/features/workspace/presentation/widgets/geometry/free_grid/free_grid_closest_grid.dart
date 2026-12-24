import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../domain/free_grid_view.dart';
import '../../../../domain/geometry_modes.dart';
import '../../../providers/free_grid_edit_provider.dart';
import '../../../providers/warp_edit_session_provider.dart';
import '../../../providers/workspace_provider.dart';
import '../../common/confirm_dialog.dart';
import '../../dialog_title_bar.dart' show projectorLabel;
import 'free_grid_parts.dart';

/// The link of a memory that no grid describes.
const String freeGridEditClosestLabel = 'Edit the closest grid';

/// Asks whether to edit the closest grid of a memory that no grid describes,
/// and does it when confirmed. Until then the memory is only shown: neither
/// the live preview nor Store takes a grid that differs from what is stored.
Future<void> askToEditClosestGrid(
  BuildContext context,
  WidgetRef ref,
  String nodeId,
) async {
  final session = ref.read(warpEditSessionProvider(nodeId));
  final node = ref
      .read(workspaceProvider)
      .where((n) => n.id == nodeId)
      .firstOrNull;
  if (node == null) return;
  final label = GeometryMode.forWarpSlot(session.slot).label;
  final closest = freeGridClosest(session);
  final backupDue = ref
      .read(warpEditSessionProvider(nodeId).notifier)
      .takesBackupOnNextWrite();
  final livePreview = ref.read(freeGridEditProvider(nodeId)).livePreview;
  final agreed = await showDialog<bool>(
    context: context,
    builder: (_) => ConfirmDialog<bool>(
      icon: Icons.grid_on,
      title: 'Edit the closest grid of $label?',
      subtitle: projectorLabel(node.name, node.ipAddress),
      monoSubtitle: true,
      changes: [
        ConfirmChange(
          icon: Icons.grid_on,
          lead: 'The canvas shows a grid of ${closest.size} points',
          rest: ', up to ${closest.difference} off the stored shape',
        ),
        if (session.livePreviewAvailable && livePreview)
          const ConfirmChange(
            icon: Icons.visibility_outlined,
            lead: 'The live preview shows this grid',
            rest: 'on the projector from your first change on',
          ),
        ConfirmChange(
          icon: FreeGridIcons.store,
          lead: 'Store replaces the shape in $label',
          rest: backupDue
              ? 'with this grid, after a backup of it on this computer'
              : 'with this grid, the backup taken before stays as it is',
        ),
      ],
      actions: const [
        ConfirmAction(label: 'Cancel', value: false),
        ConfirmAction(
          label: 'Edit this grid',
          value: true,
          kind: ConfirmActionKind.filled,
        ),
      ],
    ),
  );
  if (agreed != true || !context.mounted) return;
  ref
      .read(warpEditSessionProvider(nodeId).notifier)
      .editClosestGrid(session.slot, session.controlGrid!);
}
