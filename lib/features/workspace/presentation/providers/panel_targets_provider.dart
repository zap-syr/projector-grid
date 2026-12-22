import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../domain/panel_support.dart';
import 'selection_provider.dart';
import 'workspace_provider.dart';

part 'panel_targets_provider.g.dart';

/// The selected projectors as the panel's items check them. Its value equality
/// dedupes the telemetry ticks and card drags, so no item is asked again over
/// them; each item then `select`s its own answer, so a change of selection
/// rebuilds only the items it changes something for.
@riverpod
PanelTargets panelTargets(Ref ref) {
  final selected = ref.watch(selectionProvider);
  return PanelTargets([
    for (final n in ref.watch(workspaceProvider))
      if (selected.contains(n.id))
        (id: n.id, model: n.name, address: n.ipAddress),
  ]);
}
