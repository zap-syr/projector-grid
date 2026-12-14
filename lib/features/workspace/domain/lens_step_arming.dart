/// Which set of projectors a lens step may run on without asking again.
///
/// A lens step is pressed (or held) many times in a row, so it asks once for
/// the current set of target projectors and then runs freely until that set
/// changes. The set is compared as a set of ids: selecting the same
/// projectors again does not ask, any other set does. There is no timeout.
class LensStepArming {
  const LensStepArming([this._armed = const {}]);

  final Set<String> _armed;

  /// Nothing is armed.
  static const LensStepArming none = LensStepArming();

  /// Whether a step on [targets] has to ask first. An empty set has nothing
  /// to ask about.
  bool needsAsk(Set<String> targets) =>
      targets.isNotEmpty && !_sameSet(_armed, targets);

  /// [targets] run without asking from now on, and only they.
  LensStepArming arm(Set<String> targets) => LensStepArming({...targets});

  static bool _sameSet(Set<String> a, Set<String> b) =>
      a.length == b.length && a.containsAll(b);
}
