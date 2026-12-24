/// What is known of a shutter just after a command to it. A projector reports
/// the opening late: `QSH` says closed for the whole fade in and about 0.6 s
/// more, and closed at once when it closes (measured on a PT-RQ25KE). So for a
/// limited time the app holds on to the state the command leads to, whatever a
/// `QSH` answer says meanwhile.
library;

import 'shutter_commands.dart';

/// When the shutter is read after a command, counted from its reply. The first
/// step is just past the delay without a fade; the last one, which also ends
/// the hold, past the longest fade in (10 s, reported after 10.6 s).
const List<Duration> kShutterReadSteps = [
  Duration(milliseconds: 800),
  Duration(seconds: 2),
  Duration(seconds: 5),
  Duration(seconds: 12),
];

/// How soon the read of the last step is tried again while other traffic keeps
/// the projector busy.
const Duration kShutterReadRetry = Duration(seconds: 1);

/// How many of these reads are out at once, over all projectors.
const int kShutterReadConcurrency = 8;

/// Whether a `QSH` answer says open, or null when it says neither state.
bool? shutterOpenIn(String? answer) => switch (answer?.trim()) {
  '0' => true,
  '1' => false,
  _ => null,
};

/// What to do with a `QSH` answer that comes during the hold.
enum ShutterAnswer {
  /// Show it, the hold goes on.
  show,

  /// Show it, the shutter has settled.
  showAndEnd,

  /// It contradicts the expected state: do not show it.
  holdBack,
}

/// The hold after one shutter command.
class ShutterSettling {
  const ShutterSettling({
    required this.open,
    this.reads = false,
    this.toLastStep = false,
    this.endsOnFailedRead = false,
    this.heldBack = false,
  });

  /// The state the command leads to; null when that is not known, then every
  /// answer is shown as it comes.
  final bool? open;

  /// Read at every step, not only at the last one.
  final bool reads;

  /// An answer that equals [open] proves nothing: the command came while the
  /// shutter was still moving, and closed is also what the opening before it
  /// reports.
  final bool toLastStep;

  /// The command failed: a projector that does not answer is not asked again.
  final bool endsOnFailedRead;

  /// An answer was held back.
  final bool heldBack;

  /// The hold after [cmd] got its reply ([ok]) or none, or null when there is
  /// nothing to hold or to read. [target] is where a toggle leads (see
  /// [toggleTarget]). [overlapped]: the command came during the hold of another
  /// one, or while another one was out.
  static ShutterSettling? after(
    String cmd, {
    required bool ok,
    bool? target,
    required bool overlapped,
  }) {
    final toggle = isShutterToggle(cmd);
    final open = !ok
        ? null
        : toggle
        ? target
        : shutterOpenAfter(cmd);
    if (open == null && !toggle && !overlapped) return null;
    return ShutterSettling(
      open: open,
      reads: toggle || open == null,
      toLastStep: overlapped,
      endsOnFailedRead: !ok,
    );
  }

  /// Whether to ask the projector at a step.
  bool readsAt({required bool last}) =>
      reads || (last && (heldBack || toLastStep));

  ShutterAnswer judge(bool answer, {required bool last}) {
    if (last) return ShutterAnswer.showAndEnd;
    if (open == null) return ShutterAnswer.show;
    if (answer != open) return ShutterAnswer.holdBack;
    return toLastStep ? ShutterAnswer.show : ShutterAnswer.showAndEnd;
  }

  /// This hold with [heldBack] set.
  ShutterSettling afterHoldingBack() => ShutterSettling(
    open: open,
    reads: reads,
    toLastStep: toLastStep,
    endsOnFailedRead: endsOnFailedRead,
    heldBack: true,
  );
}

/// The state a toggle leads to, or null when it is not known. The hold still
/// [running] comes before [readBefore], the `QSH` answer from just before the
/// toggle: during an opening that one says closed. [otherOut]: another shutter
/// command has no reply yet, so nobody can say which comes first.
bool? toggleTarget({
  required ShutterSettling? running,
  required bool? readBefore,
  required bool otherOut,
}) {
  final from = running == null ? readBefore : running.open;
  return otherOut || from == null ? null : !from;
}
