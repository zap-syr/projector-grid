import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'acked_fold_provider.g.dart';

/// The alert panels that fold their acknowledged alerts away.
enum AckedFoldPanel {
  /// The toolbar's Active alerts panel.
  active,

  /// One projector's panel; one choice serves every projector.
  projector,
}

/// What the user chose for each panel's Acknowledged fold, kept for the app
/// session only (never saved): a panel is rebuilt every time it opens, and
/// without this its fold fell back to the default rule each time. A panel
/// with no entry still follows that rule.
@Riverpod(keepAlive: true)
class AckedFold extends _$AckedFold {
  @override
  Map<AckedFoldPanel, bool> build() => const {};

  void set(AckedFoldPanel panel, {required bool open}) =>
      state = {...state, panel: open};
}
