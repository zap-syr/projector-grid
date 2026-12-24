import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/features/workspace/domain/serial_queue.dart';

void main() {
  late SerialQueues<String> queues;
  late List<String> log;
  setUp(() {
    queues = SerialQueues();
    log = [];
  });

  Future<void> task(String name, Future<void> until) async {
    log.add('$name starts');
    await until;
    log.add('$name ends');
  }

  test('one key runs in order, another key does not wait', () async {
    final gate = Completer<void>();
    unawaited(queues.run('a', () => task('1', gate.future)));
    unawaited(queues.run('a', () => task('2', Future.value())));
    await queues.run('b', () => task('3', Future.value()));
    expect(log, ['1 starts', '3 starts', '3 ends']);
    gate.complete();
    await pumpEventQueue();
    expect(log.skip(3), ['1 ends', '2 starts', '2 ends']);
  });

  test('a queue is kept only while it has a task', () async {
    final first = Completer<void>();
    final second = Completer<void>();
    unawaited(queues.run('a', () => first.future));
    unawaited(queues.run('a', () => second.future));
    expect(queues.isBusy('a'), isTrue);
    expect(queues.isBusy('b'), isFalse);
    first.complete();
    await pumpEventQueue();
    expect(queues.isBusy('a'), isTrue);
    second.complete();
    await pumpEventQueue();
    expect(queues.isBusy('a'), isFalse);
  });

  test('a task that throws lets the next one run', () async {
    final failing = queues.run<void>('a', () async => throw StateError('x'));
    final next = queues.run('a', () async => 2);
    await expectLater(failing, throwsStateError);
    expect(await next, 2);
    await pumpEventQueue();
    expect(queues.isBusy('a'), isFalse);
  });
}
