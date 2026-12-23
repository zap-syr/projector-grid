import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/features/workspace/domain/event_log_rows.dart';
import 'package:projector_grid/features/workspace/domain/event_log_store.dart';
import 'package:projector_grid/features/workspace/domain/log_event.dart';

final _at = DateTime(2026, 10, 20, 20, 41, 4);

LogEvent _single(String message) => LogEvent(
  severity: LogSeverity.info,
  type: LogEventType.connectivity,
  message: message,
  timestamp: _at,
);

/// A command to three projectors: its lines, then its summary.
List<LogEvent> _command(String id) {
  final batch = CommandBatch(
    id: id,
    command: 'OSH:0',
    source: CommandSource.controlBar,
    target: '3 projectors',
    nodeIds: const ['1', '2', '3'],
  );
  return [
    for (final n in batch.nodeIds)
      LogEvent(
        severity: LogSeverity.success,
        type: LogEventType.command,
        message: 'Sent',
        batch: batch,
        outcome: CommandOutcome.sent,
        nodeId: n,
        timestamp: _at,
      ),
    LogEvent(
      severity: LogSeverity.info,
      type: LogEventType.command,
      message: 'Shutter Open',
      batch: batch,
      timestamp: _at,
    ),
  ];
}

void main() {
  test('keeps the newest rows, at most the slack over the cap', () {
    const maxRows = 100;
    final store = EventLogStore(maxRows);
    var trims = 0;
    var before = 0;
    for (var i = 0; i < 3000; i++) {
      final events = store.add(_single('e$i'));
      expect(events.first.message, 'e$i');
      expect(events.last.message, 'e${i + 1 - events.length}');
      expect(events.length, lessThan(maxRows + EventLogStore.slack));
      if (events.length <= before) {
        trims++;
        expect(events, hasLength(maxRows));
      }
      before = events.length;
    }
    expect(trims, 3000 ~/ EventLogStore.slack);
  });

  test('a command is kept or dropped whole', () {
    const maxRows = 200;
    final store = EventLogStore(maxRows);
    var events = const <LogEvent>[];
    for (var i = 0; i < 1000; i++) {
      for (final e in _command('b$i')) {
        events = store.add(e);
      }
    }
    final rows = buildLogRows(events);
    expect(
      rows.length,
      inInclusiveRange(maxRows, maxRows + EventLogStore.slack),
    );
    expect(rows.first, isA<BatchLogRow>());
    for (final row in rows.cast<BatchLogRow>()) {
      expect(row.lines.map((l) => l.nodeId), ['1', '2', '3']);
      expect(row.done, isTrue);
    }
  });

  test('commands under the cap in rows all stay', () {
    final store = EventLogStore(1000);
    var events = const <LogEvent>[];
    for (var i = 0; i < 900; i++) {
      for (final e in _command('b$i')) {
        events = store.add(e);
      }
    }
    expect(events, hasLength(3600));
    expect(buildLogRows(events), hasLength(900));
  });

  test('a list handed out earlier stays as it was', () {
    final store = EventLogStore(100);
    late List<LogEvent> held;
    for (var i = 0; i < 90; i++) {
      held = store.add(_single('e$i'));
    }
    final copy = held.toList();
    late List<LogEvent> latest;
    // Past a cut.
    for (var i = 90; i < 800; i++) {
      latest = store.add(_single('e$i'));
    }
    expect(held, copy);
    expect(latest.last.message, isNot('e0'));
    expect(() => held[0] = _single('x'), throwsUnsupportedError);
    expect(held.clear, throwsUnsupportedError);
  });
}
