import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../../core/services/app_log_file.dart';
import '../../domain/event_log_line.dart';
import '../../domain/event_log_store.dart';
import '../../domain/log_event.dart';

part 'event_log_provider.g.dart';

@Riverpod(keepAlive: true)
class EventLogNotifier extends _$EventLogNotifier {
  /// Rows, not events: a batch with its projector lines is one row. The log
  /// lives in memory only; 5000 rows are a long show day, and the list
  /// builds only the rows on screen. The log goes up to
  /// [EventLogStore.slack] rows past it between two cuts.
  static const maxRows = 5000;

  late EventLogStore _store;
  final _fileLines = EventLogFileLines();

  @override
  List<LogEvent> build() {
    _store = EventLogStore(maxRows);
    return [];
  }

  void log(LogEvent event) {
    state = _store.add(event);
    // Clear and the row cap leave the file alone: it keeps the whole day.
    if (_fileLines.lineFor(event) case final line?) {
      AppLog.event(event.timestamp, line);
    }
  }

  void clear() {
    _store = EventLogStore(maxRows);
    state = [];
  }
}
