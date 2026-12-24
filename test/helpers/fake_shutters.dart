import 'fake_protocol_service.dart';

/// A [FakeProtocolService] whose projectors have a shutter: the commands move
/// it as they arrive and `QSH` answers where it is. All start open.
class FakeShutters extends FakeProtocolService {
  final Set<String> closed = {};

  /// The shutter moves, but the reply to the command gets lost.
  final Set<String> loseReplies = {};

  /// `QSH` gets no answer.
  final Set<String> unreadable = {};

  bool isOpen(String ip) => !closed.contains(ip);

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
    switch (cmd) {
      case 'OSH:0':
        closed.remove(ip);
      case 'OSH:1':
        closed.add(ip);
      case 'OSH':
        if (!closed.remove(ip)) closed.add(ip);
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
    final reply = unreadable.contains(ip)
        ? null
        : closed.contains(ip)
        ? '1'
        : '0';
    await holdRaw[ip]?.future;
    return reply;
  }
}
