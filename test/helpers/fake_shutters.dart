import 'package:clock/clock.dart';
import 'package:projector_grid/core/services/panasonic_protocol_service.dart';

import 'fake_protocol_service.dart';

/// A [FakeProtocolService] whose projectors have a shutter: the commands move
/// it as they arrive and `QSH` answers where it is. All start open.
class FakeShutters extends FakeProtocolService {
  /// Closed, or on the way there.
  final Set<String> closed = {};

  /// How long after the command an opening is reported: the fade in and about
  /// 0.6 s on a real projector. A closing is reported at once.
  Duration openDelay = Duration.zero;
  final Map<String, DateTime> _openAt = {};

  /// The shutter moves, but the reply to the command gets lost.
  final Set<String> loseReplies = {};

  /// Answers the shutter commands and does nothing.
  final Set<String> ignores = {};

  /// `QSH` gets no answer.
  final Set<String> unreadable = {};

  /// How long a `QSH` answer takes; null for one without a timer.
  Duration? readTime;
  int _readsOut = 0;
  int maxReadsOut = 0;

  /// Lets a poll answer with the shutter as it is.
  bool pollsShutters = false;

  bool isOpen(String ip) => !closed.contains(ip);

  /// What `QSH` says now.
  String reported(String ip) {
    final openAt = _openAt[ip];
    final late = openAt != null && clock.now().isBefore(openAt);
    return closed.contains(ip) || late ? '1' : '0';
  }

  /// Moves the shutter of [ip], also for somebody at the projector.
  void move(String ip, {required bool open}) {
    if (open == isOpen(ip)) return;
    if (open) {
      closed.remove(ip);
      _openAt[ip] = clock.now().add(openDelay);
    } else {
      closed.add(ip);
      _openAt.remove(ip);
    }
  }

  /// The shutter commands [ip] got, in order.
  List<String> shuttersSentTo(String ip) => [
    for (final (i, cmd) in sentCommands)
      if (i == ip && cmd.startsWith('OSH')) cmd,
  ];

  /// How often the shutter of [ip] was asked for.
  int readsOf(String ip) => sentRaw.where((r) => r == (ip, 'QSH')).length;

  @override
  Future<bool> sendCommand(
    String ip,
    int port,
    String login,
    String password,
    String cmd,
  ) async {
    if (!ignores.contains(ip)) {
      switch (cmd) {
        case 'OSH:0':
          move(ip, open: true);
        case 'OSH:1':
          move(ip, open: false);
        case 'OSH':
          move(ip, open: !isOpen(ip));
      }
    }
    final ok = await super.sendCommand(ip, port, login, password, cmd);
    return ok && !loseReplies.contains(ip);
  }

  @override
  Future<String?> sendRawCommand(
    String ip,
    int port,
    String login,
    String password,
    String cmd,
  ) async {
    if (cmd != 'QSH') {
      return super.sendRawCommand(ip, port, login, password, cmd);
    }
    sentRaw.add((ip, cmd));
    // As it was when the projector was asked, however late the answer comes.
    final reply = unreadable.contains(ip) ? null : reported(ip);
    _readsOut++;
    if (_readsOut > maxReadsOut) maxReadsOut = _readsOut;
    if (readTime case final time?) await Future<void>.delayed(time);
    await holdRaw[ip]?.future;
    _readsOut--;
    return reply;
  }

  @override
  Future<(ProbeResult, Map<String, dynamic>?)> pollProjectorTelemetry(
    String ip,
    int port,
    String login,
    String password, {
    int concurrency = 2,
    bool withSerial = true,
  }) {
    if (pollsShutters) {
      pollResults[ip] = (
        ProbeResult.online,
        telemetry(shutter: unreadable.contains(ip) ? null : reported(ip)),
      );
    }
    return super.pollProjectorTelemetry(
      ip,
      port,
      login,
      password,
      concurrency: concurrency,
      withSerial: withSerial,
    );
  }
}
