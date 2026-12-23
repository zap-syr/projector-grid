/// The panel's current values on the Web API: what a tab asks for with
/// `POST /api/panel/values`, and what it gets as the answer and as
/// `panelValues` events. `web_ui/api/openapi.yaml` is the contract.
///
/// Items go by their ids in both directions. No command string and no query
/// leaves the app here, and an answer the app does not know goes out without
/// what the projector wrote.
library;

import '../../../core/services/web_api.dart' show Json;
import 'command_library/library_entry.dart';
import 'command_panel.dart';
import 'panel_values.dart';

/// The most items one request may name. The library has far fewer entries, so
/// a page that shows more only repeats some.
const int kMostPanelValueItems = 1000;

/// What the tab of the event stream [stream] shows from now on: these [items]
/// and, with [lens], the detected lens of [projector]. Null for no projector:
/// it shows nothing.
typedef WebPanelAsk = ({
  String stream,
  String? projector,
  List<String> items,
  bool lens,
});

/// [body] of `POST /api/panel/values`; null when it is not such a request.
WebPanelAsk? parsePanelAsk(Object? body) {
  if (body is! Map) return null;
  const keys = {'stream', 'projector', 'items', 'lens'};
  if (body.length != keys.length || !body.keys.every(keys.contains)) {
    return null;
  }
  return switch ((
    body['stream'],
    body['projector'],
    body['items'],
    body['lens'],
  )) {
    (
      final String stream,
      final String? projector,
      final List<Object?> items,
      final bool lens,
    )
        when items.length <= kMostPanelValueItems &&
            items.every((i) => i is String) =>
      (
        stream: stream,
        projector: projector,
        items: items.cast<String>(),
        lens: lens,
      ),
    _ => null,
  };
}

/// What is known of [items] on [projector] by now, all of it: a later one
/// replaces it. An item that is not in `values` awaits its first answer, or is
/// not read at all.
Json panelValuesJson({
  required String? projector,
  required Iterable<PanelItem> items,
  required PanelReadings readings,
}) => {
  'projector': projector,
  'values': {
    for (final item in items)
      if (item.libraryEntry case final entry?)
        if (readings.values[entry.id] case final value?)
          item.id: _valueJson(entry.kind, value),
  },
  'lens': readings.lens,
};

Json _valueJson(LibraryKind kind, PanelValue value) => {
  'state': switch (value.reading) {
    null => 'awaited',
    NotReadable() => 'notReadable',
    UnknownReading() => 'unknown',
    _ => 'known',
  },
  ..._readingJson(kind, value.reading),
  'sent': switch (value.sent) {
    final sent? => {
      ..._readingJson(kind, sent.value),
      'outcome': sent.outcome.name,
    },
    null => null,
  },
};

/// The option or number of [reading] as an action names it.
Json _readingJson(LibraryKind kind, PanelReading? reading) => {
  'option': switch (reading) {
    OptionReading(:final option) => option.id,
    SwitchReading(:final on) => on ? 'on' : 'off',
    _ => null,
  },
  'number': switch (reading) {
    NumberReading(:final steps) => (kind as ValueKind).toNumber(steps),
    _ => null,
  },
};
