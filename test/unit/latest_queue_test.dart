import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/features/workspace/domain/latest_queue.dart';

void main() {
  late LatestQueue<String> queue;
  late List<String> log;
  late Map<String, Completer<void>> gates;

  setUp(() {
    queue = LatestQueue();
    log = [];
    gates = {};
  });

  /// Adds the task [name], which runs until [finish].
  Future<void> add(String key, String name) => queue.add(key, () {
    log.add(name);
    return (gates[name] = Completer<void>()).future;
  });

  Future<void> finish(String name) async {
    gates[name]!.complete();
    await pumpEventQueue();
  }

  test('runs the first task at once, before add returns', () async {
    unawaited(add('a', '1'));
    expect(log, ['1']);
    expect(queue.isBusy, isTrue);
    await finish('1');
    expect(queue.isBusy, isFalse);
  });

  test(
    'one runs at a time, and only the last of those that wait follows',
    () async {
      for (final name in ['1', '2', '3', '4']) {
        unawaited(add('a', name));
      }
      await pumpEventQueue();
      expect(log, ['1']);
      await finish('1');
      expect(log, ['1', '4']);
      expect(queue.isBusy, isTrue);
      unawaited(add('a', '5'));
      await pumpEventQueue();
      expect(log, ['1', '4']);
      await finish('4');
      expect(log, ['1', '4', '5']);
      await finish('5');
      expect(queue.isBusy, isFalse);
    },
  );

  test('a task of another key does not take the place', () async {
    unawaited(add('a', 'a1'));
    unawaited(add('a', 'a2'));
    unawaited(add('b', 'b1'));
    unawaited(add('b', 'b2'));
    await finish('a1');
    expect(log, ['a1', 'a2']);
    await finish('a2');
    expect(log, ['a1', 'a2', 'b2']);
  });

  test('the last added runs last, whatever waited before', () async {
    unawaited(add('a', 'a1'));
    unawaited(add('a', 'a2'));
    unawaited(add('b', 'b1'));
    unawaited(add('a', 'a3'));
    await finish('a1');
    await finish('b1');
    expect(log, ['a1', 'b1', 'a3']);
  });

  test('add ends when its task is done or replaced', () async {
    final ended = <String>[];
    for (final name in ['1', '2', '3']) {
      unawaited(add('a', name).then((_) => ended.add(name)));
    }
    await pumpEventQueue();
    expect(ended, ['2']);
    await finish('1');
    expect(ended, ['2', '1']);
    await finish('3');
    expect(ended, ['2', '1', '3']);
  });

  test('a task that throws lets the next one run', () async {
    final failing = queue.add('a', () async {
      await pumpEventQueue();
      throw StateError('x');
    });
    unawaited(add('a', '2'));
    await expectLater(failing, throwsStateError);
    await pumpEventQueue();
    expect(log, ['2']);
    await finish('2');
    expect(queue.isBusy, isFalse);
  });

  test('a task added as the next one is handed over waits', () async {
    unawaited(add('a', '1'));
    unawaited(add('a', '2'));
    gates['1']!.complete();
    // Between the end of the first and the start of the second.
    scheduleMicrotask(() => unawaited(add('a', '3')));
    await pumpEventQueue();
    expect(log, ['1', '2']);
    await finish('2');
    expect(log, ['1', '2', '3']);
  });
}
