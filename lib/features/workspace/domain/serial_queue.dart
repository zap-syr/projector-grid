/// Runs tasks one after another in the order they were added. A task that
/// throws doesn't stop the ones queued behind it.
class SerialQueue {
  Future<void> _tail = Future.value();

  Future<T> run<T>(Future<T> Function() task) {
    final result = _tail.then((_) => task());
    _tail = result.then<void>((_) {}, onError: (_) {});
    return result;
  }
}

/// A [SerialQueue] per key, kept only while it has a task.
class SerialQueues<K> {
  final Map<K, SerialQueue> _queues = {};

  bool isBusy(K key) => _queues.containsKey(key);

  Future<T> run<T>(K key, Future<T> Function() task) {
    final queue = _queues.putIfAbsent(key, SerialQueue.new);
    final result = queue.run(task);
    final tail = queue._tail;
    tail.whenComplete(() {
      if (identical(queue._tail, tail)) _queues.remove(key);
    });
    return result;
  }
}
