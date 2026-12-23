import 'dart:async';
import 'dart:convert';

typedef WebEvent = ({String name, Object? data});

List<int> encodeSseEvent(WebEvent e) =>
    utf8.encode('event: ${e.name}\ndata: ${jsonEncode(e.data)}\n\n');

class _Client {
  final String token;
  final String? id;
  final StreamController<List<int>> controller;
  _Client(this.token, this.id, this.controller);
}

/// Server-Sent Events fan-out: one stream per connected page, a heartbeat
/// comment so proxies and phones keep idle connections open.
class WebEventHub {
  WebEventHub({
    this.heartbeat = const Duration(seconds: 15),
    this.onHeartbeat,
    this.onIdle,
    this.onChange,
    this.onEnd,
  });

  final Duration heartbeat;

  /// Called when the last client's stream ends.
  final void Function()? onIdle;

  /// Called whenever a page connects or its stream ends.
  final void Function()? onChange;

  /// Called with the id of a stream that ended, if it was given one.
  final void Function(String id)? onEnd;

  /// Called per client on every heartbeat — keeps the session of a page
  /// that only listens from idling out. Returning false (session gone)
  /// ends that client's stream.
  final bool Function(String token)? onHeartbeat;

  final _clients = <_Client>[];
  Timer? _timer;

  int get clientCount => _clients.length;

  /// Open pages (tabs) of [token]'s session.
  int pagesOf(String token) => _clients.where((c) => c.token == token).length;

  /// Whether the stream [id] is open and belongs to [token]'s session.
  bool isOpen(String token, String id) =>
      _clients.any((c) => c.id == id && c.token == token);

  /// [id] names the stream for [sendToStream]: one tab, where a session can
  /// have several.
  Stream<List<int>> subscribe(
    String token,
    Iterable<WebEvent> initial, {
    String? id,
  }) {
    late final _Client client;
    final controller = StreamController<List<int>>(
      onCancel: () => _remove(client),
    );
    client = _Client(token, id, controller);
    _clients.add(client);
    _timer ??= Timer.periodic(heartbeat, (_) => _beat());
    controller.add(utf8.encode('retry: 3000\n\n'));
    initial.map(encodeSseEvent).forEach(controller.add);
    onChange?.call();
    return controller.stream;
  }

  void broadcast(WebEvent event) {
    if (_clients.isEmpty) return;
    final bytes = encodeSseEvent(event);
    for (final c in _clients) {
      c.controller.add(bytes);
    }
  }

  /// Sends [event] to [token]'s pages only (every tab sharing that session).
  void sendTo(String token, WebEvent event) {
    final bytes = encodeSseEvent(event);
    for (final c in _clients.where((c) => c.token == token)) {
      c.controller.add(bytes);
    }
  }

  /// Sends [event] to the stream [id] only; one that ended gets nothing.
  void sendToStream(String id, WebEvent event) => _clients
      .where((c) => c.id == id)
      .firstOrNull
      ?.controller
      .add(encodeSseEvent(event));

  /// Ends the streams of [token]'s pages, after sending [last] if given.
  void close(String token, {WebEvent? last}) =>
      _closeWhere((c) => c.token == token, last);

  void closeAll({WebEvent? last}) => _closeWhere((_) => true, last);

  void _closeWhere(bool Function(_Client) test, WebEvent? last) {
    for (final c in _clients.where(test).toList()) {
      if (last != null) c.controller.add(encodeSseEvent(last));
      c.controller.close();
      _remove(c);
    }
  }

  void _remove(_Client c) {
    // A closed stream's onCancel lands here again after _closeWhere did.
    if (!_clients.remove(c)) return;
    if (c.id case final id?) onEnd?.call(id);
    if (_clients.isEmpty) {
      _timer?.cancel();
      _timer = null;
      onIdle?.call();
    }
    onChange?.call();
  }

  void _beat() {
    final ping = utf8.encode(': ping\n\n');
    for (final c in List.of(_clients)) {
      if (onHeartbeat?.call(c.token) ?? true) {
        c.controller.add(ping);
      } else {
        c.controller.close();
        _remove(c);
      }
    }
  }
}
