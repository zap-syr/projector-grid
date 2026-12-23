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

/// One send of an item at a time, over all its targets and both address forms,
/// for [longestHold] at most. Items never wait for each other.
class OscPanelQueue {
  OscPanelQueue({required this.cooldown, required this.now});

  /// How long a send holds its item when it has not ended. A healthy projector
  /// answers well within 1 s, so sends still follow one another where their
  /// order matters. One that just died answers only at its time-out, 5 to 14 s,
  /// and in a show the next cue of the item, for the other projectors, cannot
  /// come that late, nor steps be dropped that long. The price: a projector
  /// slower than this may get two sends side by side.
  static const Duration longestHold = Duration(seconds: 1);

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
  /// the group ends on its own value. A group's newer one takes the place of
  /// its older one: at the end of the line, two groups faded together would
  /// keep putting each other back and only the first would move.
  void state(String item, OscPanelMessage message) {
    final queue = _items.putIfAbsent(item, _Item.new);
    if (message.groupId == null) queue.waiting.clear();
    final at = queue.waiting.indexWhere((m) => m.groupId == message.groupId);
    if (at < 0) {
      queue.waiting.add(message);
    } else {
      queue.waiting[at] = message;
    }
    // What waited for its time may be gone; the new first one has its own.
    queue.stopTimer();
    _drain(queue);
  }

  /// A step or an action of [item]: it runs now or never, as a late one would
  /// move or repeat something.
  void offer(String item, OscPanelMessage message) {
    final queue = _items.putIfAbsent(item, _Item.new);
    if (queue.holder != null || _left(message.address) > Duration.zero) return;
    _start(queue, message);
  }

  /// Forgets what waits. A send under way still holds its item, as before.
  void clear() {
    for (final queue in _items.values) {
      queue.stopTimer();
      queue.waiting.clear();
    }
    _items.removeWhere((_, queue) => queue.holder == null);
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
    while (queue.holder == null &&
        queue.timer == null &&
        queue.waiting.isNotEmpty) {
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
    final send = ++queue.sends;
    queue.holder = send;
    queue.limit?.cancel();
    queue.limit = Timer(longestHold, () => _release(queue, send));

    unawaited(
      sending.then(
        (_) => _release(queue, send),
        onError: (Object e) {
          debugPrint('OSC command error: $e');
          _release(queue, send);
        },
      ),
    );
  }

  /// Ends the hold of send number [send], unless it holds the item no longer:
  /// a late end must not free or disturb a newer send's hold.
  void _release(_Item queue, int send) {
    if (queue.holder != send) return;
    queue.holder = null;
    queue.limit?.cancel();
    queue.limit = null;
    _drain(queue);
  }
}

class _Item {
  /// The sends started so far; [holder] is the number of the one that holds
  /// the item, null when none does, and [limit] ends its hold.
  int sends = 0;
  int? holder;
  Timer? limit;

  /// Runs the first of [waiting] when its cooldown ends.
  Timer? timer;
  final List<OscPanelMessage> waiting = [];

  void stopTimer() {
    timer?.cancel();
    timer = null;
  }
}
