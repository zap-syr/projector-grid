/// The order in which `panel/` messages reach the projectors. Each send opens
/// connections of its own, so two of one item side by side can leave a slow
/// projector on the older value.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';

/// One message for a panel item.
class OscPanelMessage {
  OscPanelMessage({
    required this.address,
    required this.groupId,
    required this.send,
  });

  final String address;

  /// The group it is for, null for every projector.
  final String? groupId;

  /// Sends it as things are when it is called, and ends when the send has;
  /// null when there is nothing to send any more.
  final Future<void>? Function() send;
}

/// One send of an item at a time, over all its targets and both address forms.
/// Items never wait for each other.
class OscPanelQueue {
  OscPanelQueue({required this.cooldown, required this.now});

  /// The shortest time between two runs of one address.
  final Duration cooldown;
  final DateTime Function() now;

  final Map<String, DateTime> _lastRuns = {};
  final Map<String, _Item> _items = {};

  /// A message that states where [item] should end up (on or off, an option, a
  /// number): a fader ends on its last message, so it is never dropped for
  /// being early. It runs now, or waits for the send under way and the
  /// cooldown, and only the newest one for its target waits. One for every
  /// projector replaces all that waits; one for a group stays behind it, so
  /// the group ends on its own value.
  void state(String item, OscPanelMessage message) {
    final queue = _items.putIfAbsent(item, _Item.new);
    if (message.groupId == null) {
      queue.waiting.clear();
    } else {
      queue.waiting.removeWhere((m) => m.groupId == message.groupId);
    }
    queue.waiting.add(message);
    // What waited for its time may be gone; the new first one has its own.
    queue.stopTimer();
    _drain(queue);
  }

  /// A step or an action of [item]: it runs now or never, as a late one would
  /// move or repeat something.
  void offer(String item, OscPanelMessage message) {
    final queue = _items.putIfAbsent(item, _Item.new);
    if (queue.sending || _left(message.address) > Duration.zero) return;
    _start(queue, message);
  }

  /// Forgets what waits. A send under way still holds its item until it ends.
  void clear() {
    for (final queue in _items.values) {
      queue.stopTimer();
      queue.waiting.clear();
    }
    _items.removeWhere((_, queue) => !queue.sending);
    _lastRuns.clear();
  }

  /// What is left of the cooldown of [address].
  Duration _left(String address) {
    final last = _lastRuns[address];
    if (last == null) return Duration.zero;
    final left = cooldown - now().difference(last);
    if (left <= Duration.zero) return Duration.zero;
    // A clock set back would otherwise hold a message for that long.
    return left > cooldown ? cooldown : left;
  }

  void _drain(_Item queue) {
    while (!queue.sending && queue.timer == null && queue.waiting.isNotEmpty) {
      final left = _left(queue.waiting.first.address);
      if (left == Duration.zero) {
        _start(queue, queue.waiting.removeAt(0));
      } else {
        queue.timer = Timer(left, () {
          queue.timer = null;
          // It has waited its time, whatever the clock says by now.
          _start(queue, queue.waiting.removeAt(0));
          _drain(queue);
        });
      }
    }
  }

  void _start(_Item queue, OscPanelMessage message) {
    final sending = message.send();
    if (sending == null) return;
    _lastRuns[message.address] = now();
    queue.sending = true;
    void ended() {
      queue.sending = false;
      _drain(queue);
    }

    unawaited(
      sending.then(
        (_) => ended(),
        onError: (Object e) {
          debugPrint('OSC command error: $e');
          ended();
        },
      ),
    );
  }
}

class _Item {
  bool sending = false;

  /// Runs the first of [waiting] when its cooldown ends.
  Timer? timer;
  final List<OscPanelMessage> waiting = [];

  void stopTimer() {
    timer?.cancel();
    timer = null;
  }
}
