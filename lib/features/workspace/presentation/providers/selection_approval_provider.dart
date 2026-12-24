import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/confirmation_policy.dart';
import '../../domain/selection_approval.dart';
import 'app_settings_provider.dart';

/// The target sets that lens steps and the panel's numbers sent at once may
/// run on without asking, shared by the lens card's buttons, the arrow-key
/// shortcuts and the panel, so a yes given at one counts for the others of its
/// group. Held for the app's lifetime: the answer outlives any one widget.
final selectionApprovalProvider =
    NotifierProvider<SelectionApprovalNotifier, SelectionApproval>(
      SelectionApprovalNotifier.new,
    );

class SelectionApprovalNotifier extends Notifier<SelectionApproval> {
  @override
  SelectionApproval build() {
    // A new choice for a group starts from a clean slate: what was answered
    // under the old one means nothing under the new one.
    for (final group in ConfirmGroup.values) {
      ref.listen(
        appSettingsProvider.select((s) => s.confirmations.desktopFor(group)),
        (_, _) => state = state.without(group),
      );
    }
    return SelectionApproval.none;
  }

  void approve(ConfirmGroup group, Set<String> targets) =>
      state = state.approve(group, targets);
}
