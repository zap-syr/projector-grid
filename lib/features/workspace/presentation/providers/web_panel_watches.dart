import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/services/web_api.dart' show Json;
import '../../../../core/services/web_event_hub.dart';
import '../../domain/command_panel.dart';
import '../../domain/command_panel_edit.dart';
import '../../domain/panel_values.dart';
import '../../domain/web_api_dto.dart';
import '../../domain/web_panel_values.dart';
import 'command_panel_provider.dart';
import 'panel_reader_provider.dart';

/// The browser tabs that show current values of the panel, each by the id of
/// its event stream. All of them and the app's own control bar read through
/// the one [PanelReaderNotifier].
///
/// What a tab asked for ends when it says so, when its stream ends, when its
/// session may no longer control, when its projector leaves the project, and
/// [lease] after its last request: a phone that went out of range closes
/// nothing, and the system may take minutes to notice.
class WebPanelWatches {
  WebPanelWatches(this._ref, {required this.send});

  /// How long a request holds. A tab that is still there repeats it in time,
  /// which reads nothing again.
  static const lease = Duration(seconds: 60);

  /// The least time between two events to one tab. A page of thirty items
  /// changes thirty times in half a second while it is read, and every event
  /// carries all of it.
  static const gap = Duration(milliseconds: 50);

  final Ref _ref;
  final void Function(String stream, WebEvent event) send;

  late final PanelReaderNotifier _reader = _ref.read(
    panelReaderProvider.notifier,
  );
  final Map<String, _Watch> _watches = {};

  /// Goes up with every answer and event, so a page can tell an answer that
  /// was overtaken by an event.
  int _revision = 0;

  /// Takes [ask] of the session [token] and returns what is known by now.
  Json take(String token, WebPanelAsk ask) {
    final projector = ask.projector;
    if (projector == null) {
      end(ask.stream);
      return _numbered(_nothing);
    }
    final watch = _watches.putIfAbsent(
      ask.stream,
      () => _Watch(ask.stream, token),
    );
    watch
      ..projector = projector
      ..itemIds = ask.items
      ..lens = ask.lens
      ..renewal?.cancel()
      ..renewal = Timer(lease, () => _endAndTell(watch));
    if (!_look(watch)) return _numbered(_nothing);
    final json = watch.json;
    watch.last = jsonEncode(json);
    return _numbered(json);
  }

  /// The panel changed: an item that is gone is no longer read.
  void onPanelChanged() {
    for (final watch in _watches.values.toList()) {
      if (_look(watch)) _changed(watch);
    }
  }

  /// Passes what [watch] shows to the reader; false when its projector is not
  /// in the project.
  bool _look(_Watch watch) {
    final panel = _ref.read(commandPanelProvider);
    final items = [for (final id in watch.itemIds) ?findPanelItem(panel, id)];
    final readings = _reader.watch(
      watch,
      projectorId: watch.projector,
      items: items,
      lens: watch.lens,
      onChange: (readings) {
        watch.readings = readings;
        _changed(watch);
      },
      onEnd: () => _endAndTell(watch),
    );
    if (readings == null) {
      end(watch.stream);
      return false;
    }
    watch
      ..items = items
      ..readings = readings;
    return true;
  }

  void _changed(_Watch watch) {
    // The timer sends what there is by then.
    if (watch.pause != null) return;
    final json = watch.json;
    final text = jsonEncode(json);
    if (text == watch.last) return;
    watch
      ..last = text
      ..pause = Timer(gap, () {
        watch.pause = null;
        _changed(watch);
      });
    _send(watch, json);
  }

  void _send(_Watch watch, Json json) =>
      send(watch.stream, (name: WebEvents.panelValues, data: _numbered(json)));

  static final Json _nothing = panelValuesJson(
    projector: null,
    items: const [],
    readings: const PanelReadings(),
  );

  Json _numbered(Json json) => {'revision': ++_revision, ...json};

  void _endAndTell(_Watch watch) {
    end(watch.stream);
    _send(watch, _nothing);
  }

  /// Ends what the tab of [stream] asked for.
  void end(String stream) {
    final watch = _watches.remove(stream);
    if (watch == null) return;
    watch.renewal?.cancel();
    watch.pause?.cancel();
    _reader.unwatch(watch);
  }

  /// Ends what the tabs of every session but [tokens] asked for.
  void keepOnly(Set<String> tokens) {
    for (final watch in _watches.values.toList()) {
      if (!tokens.contains(watch.token)) end(watch.stream);
    }
  }
}

class _Watch {
  _Watch(this.stream, this.token);

  final String stream;
  final String token;

  late String projector;
  late List<String> itemIds;
  late bool lens;

  /// Those of [itemIds] the panel has.
  List<PanelItem> items = const [];
  PanelReadings readings = const PanelReadings();

  /// What the tab was given last.
  String? last;

  Timer? renewal;

  /// Runs for [WebPanelWatches.gap] after an event.
  Timer? pause;

  Json get json =>
      panelValuesJson(projector: projector, items: items, readings: readings);
}
