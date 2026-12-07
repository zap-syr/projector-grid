import 'dart:async';
import 'dart:collection';

/// Lets at most [limit] tasks run at once; the rest wait their turn in the
/// order they asked. One gate over every projector's own [SerialQueue] keeps
/// a wide burst (a write to 50 projectors) to the connection cap of this app.
class ConcurrencyGate {
  ConcurrencyGate(this.limit);

  final int limit;

  int _running = 0;
  final _waiting = Queue<Completer<void>>();

  Future<T> run<T>(Future<T> Function() task) async {
    if (_running >= limit) {
      final turn = Completer<void>();
      _waiting.add(turn);
      // The slot is handed over by the task that frees it: no decrement and
      // increment in between, so a newcomer cannot jump the queue.
      await turn.future;
    } else {
      _running++;
    }
    try {
      return await task();
    } finally {
      if (_waiting.isEmpty) {
        _running--;
      } else {
        _waiting.removeFirst().complete();
      }
    }
  }
}
