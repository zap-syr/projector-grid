import 'dart:async';

/// Runs one task at a time. A task added meanwhile waits, in the place of the
/// one that waits under the same key: of quick presses only the last follows.
/// Tasks of different keys all run, in the order they were added last.
///
/// Unlike `SerialQueue`, which runs every task.
class LatestQueue<K> {
  var _running = false;

  /// By key, the longest waiting first. Completed with false when a later task
  /// takes the place.
  final Map<K, Completer<bool>> _waiting = {};

  /// Whether a task runs or waits.
  bool get isBusy => _running;

  /// Runs [task], now or once those before it are done; ends when it ran, or
  /// when a later one has taken its place.
  Future<void> add(K key, Future<void> Function() task) async {
    if (_running) {
      final turn = Completer<bool>();
      _waiting.remove(key)?.complete(false);
      _waiting[key] = turn;
      if (!await turn.future) return;
    }
    _running = true;
    try {
      await task();
    } finally {
      // Handed over without a gap, so a newcomer cannot run beside the next.
      if (_waiting.isEmpty) {
        _running = false;
      } else {
        _waiting.remove(_waiting.keys.first)!.complete(true);
      }
    }
  }
}
