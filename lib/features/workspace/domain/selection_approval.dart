import 'confirmation_policy.dart';
import 'projector_node.dart';

/// What [node] is to the user who chose it: the same id at another address is
/// another projector.
String projectorKey(ProjectorNode node) =>
    '${node.id}@${node.ipAddress}:${node.port}';

/// For which set of projectors a group of commands runs without asking again.
///
/// A lens step or a number that is sent at once is pressed many times in a
/// row, so it asks once for the current set of target projectors and then runs
/// freely until that set changes. The set is compared as a set of
/// [projectorKey]s: selecting the same projectors again does not ask, any
/// other set does. There is no timeout.
///
/// One yes counts for every such command of its [ConfirmGroup], whose choice
/// in the Preferences it answers, and for no other group.
class SelectionApproval {
  const SelectionApproval([this._approved = const {}]);

  final Map<ConfirmGroup, Set<String>> _approved;

  /// Nothing is approved.
  static const SelectionApproval none = SelectionApproval();

  /// Whether a command of [group] to [targets] has to ask first. An empty set
  /// has nothing to ask about.
  bool needsAsk(ConfirmGroup group, Set<String> targets) =>
      targets.isNotEmpty && !_sameSet(_approved[group] ?? const {}, targets);

  /// Commands of [group] run on [targets] without asking from now on, and on
  /// no other set.
  SelectionApproval approve(ConfirmGroup group, Set<String> targets) =>
      SelectionApproval({
        ..._approved,
        group: {...targets},
      });

  /// Commands of [group] ask again.
  SelectionApproval without(ConfirmGroup group) =>
      SelectionApproval({..._approved}..remove(group));

  static bool _sameSet(Set<String> a, Set<String> b) =>
      a.length == b.length && a.containsAll(b);
}
