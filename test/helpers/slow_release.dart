import 'dart:async';

import 'package:projector_grid/features/workspace/presentation/providers/warp_window_close_guard_provider.dart';

/// Something the close has to put right on a projector, for as long as [gate]
/// is not completed. Register it with [warpWindowCloseGuardProvider].
class SlowRelease implements WarpCloseParticipant {
  final gate = Completer<void>();
  bool waits = false;

  @override
  bool needsCloseSettle() => !gate.isCompleted;

  @override
  Future<void> settleForClose() {
    waits = true;
    return gate.future;
  }
}
