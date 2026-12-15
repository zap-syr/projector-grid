import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/confirmation_policy.dart';
import '../../domain/lens_step_arming.dart';
import 'app_settings_provider.dart';

/// The target set a lens step may run on without asking, shared by the lens
/// card's buttons and the arrow-key shortcuts so a step armed by one is armed
/// for the other. Held for the app's lifetime: the answer outlives any one
/// widget.
final lensStepArmingProvider =
    NotifierProvider<LensStepArmingNotifier, LensStepArming>(
      LensStepArmingNotifier.new,
    );

class LensStepArmingNotifier extends Notifier<LensStepArming> {
  @override
  LensStepArming build() {
    // A new choice for lens steps starts from a clean slate: what was
    // answered under the old one means nothing under the new one.
    ref.listen(
      appSettingsProvider.select(
        (s) => s.confirmations.desktopFor(ConfirmGroup.lensSteps),
      ),
      (_, _) => state = LensStepArming.none,
    );
    return LensStepArming.none;
  }

  void arm(Set<String> targets) => state = state.arm(targets);
}
