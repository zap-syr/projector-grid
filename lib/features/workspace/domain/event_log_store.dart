import 'dart:collection';
import 'dart:math';

import 'event_log_rows.dart';
import 'log_event.dart';

/// The event log's events, cut to about [maxRows] rows. Adding one costs the
/// same however long the log is: a command to 40 projectors adds 41 events,
/// each while the UI waits.
class EventLogStore {
  EventLogStore(this.maxRows);

  final int maxRows;

  /// How far the log may go past [maxRows] before it is cut back.
  static const slack = 500;

  /// Oldest first, so that adding is an append. It is never changed in any
  /// other way: the lists [add] returned earlier still read from it.
  var _events = <LogEvent>[];

  /// The number of events at which the rows are counted next.
  late int _countAt = maxRows + 1;

  /// Adds [event] and returns the whole log, newest first.
  List<LogEvent> add(LogEvent event) {
    _events.add(event);
    if (_events.length >= _countAt) _trim();
    return _NewestFirst(_events);
  }

  /// Only building the rows tells how many there are, and that reads the
  /// whole log. An event adds one row at most (a late reply that splits a
  /// lens run can add another), so with R rows the next `maxRows - R` events
  /// can't pass the cap and nothing is counted until then. Near the cap
  /// [slack] keeps that from being every event again.
  void _trim() {
    final events = _NewestFirst(_events);
    final rows = buildLogRows(events);
    if (rows.length > maxRows) {
      _events = capLogRows(events, maxRows, rows: rows).reversed.toList();
    }
    _countAt = _events.length + max(slack, maxRows - rows.length);
  }
}

/// The events there were when it was made, newest first, without copying
/// them: events appended later are past its [length].
class _NewestFirst extends ListBase<LogEvent> {
  _NewestFirst(this._events) : length = _events.length;

  final List<LogEvent> _events;

  @override
  final int length;

  @override
  set length(int _) => throw UnsupportedError('The event log is read-only');

  @override
  LogEvent operator [](int index) => _events[length - 1 - index];

  @override
  void operator []=(int index, LogEvent value) =>
      throw UnsupportedError('The event log is read-only');
}
