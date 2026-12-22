import 'log_event.dart';
import 'projector_node.dart';

/// Outcome of sending one command to several projectors at once.
class DispatchResult {
  final String command;
  final int ok;
  final List<ProjectorNode> failed;

  /// The command was never sent: the projector is not connected (offline,
  /// unauthorized), its lens is locked against a lens command, or its model
  /// does not list the command.
  final List<ProjectorNode> skipped;

  /// Those of [skipped] whose reason is Lens lock, for who counts them apart.
  final List<ProjectorNode> lensLocked;

  const DispatchResult({
    required this.command,
    required this.ok,
    this.failed = const [],
    this.skipped = const [],
    this.lensLocked = const [],
  });

  int get total => ok + failed.length + skipped.length;
  bool get allOk => failed.isEmpty && skipped.isEmpty;
}

/// Summary line of the Web API's dispatch response (the Event Log shows a
/// batch row instead, `event_log_rows.dart`), e.g.
/// `Power On - 28/30 OK, 2 failed, 1 skipped. Failed: A, B. Skipped: C`.
///
/// [label] names the command instead of the Event Log's label for its
/// string.
String dispatchSummary(DispatchResult r, {String? label}) {
  final counts = [
    '${r.ok}/${r.total} OK',
    if (r.failed.isNotEmpty) '${r.failed.length} failed',
    if (r.skipped.isNotEmpty) '${r.skipped.length} skipped',
  ].join(', ');
  String names(List<ProjectorNode> nodes) =>
      nodes.map((n) => n.name).join(', ');
  return [
    '${label ?? commandLabel(r.command)} - $counts',
    if (r.failed.isNotEmpty) 'Failed: ${names(r.failed)}',
    if (r.skipped.isNotEmpty) 'Skipped: ${names(r.skipped)}',
  ].join('. ');
}
