import 'dart:io';
import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:typed_data';

import 'package:osc/osc.dart';
import 'package:flutter/foundation.dart';

import '../net/osc_packet.dart';

/// Maps OSC address command segments to Panasonic NTCONTROL protocol commands.
const Map<String, String> _oscCommandMap = {
  // Power
  'power/on': 'PON',
  'power/off': 'POF',
  // Shutter
  'shutter/open': 'OSH:0',
  'shutter/close': 'OSH:1',
  // OSD
  'osd/on': 'OOS:1',
  'osd/off': 'OOS:0',
  // Input
  'input/hdmi1': 'IIS:HD1',
  'input/hdmi2': 'IIS:HD2',
  'input/sdi1': 'IIS:SD1',
  'input/sdi2': 'IIS:SD2',
  'input/digital-link': 'IIS:DL1',
  'input/dvi-d': 'IIS:DVI',
  'input/displayport': 'IIS:DP1',
  'input/computer1': 'IIS:RG1',
  'input/computer2': 'IIS:RG2',
  'input/video': 'IIS:VID',
  'input/yc': 'IIS:SVD',
  // Lens shift vertical (LNSI3): +SSSSSD — SSS=speed(200/100/000), D=direction(0=up,1=down)
  'lens/shift/up/slow': 'VXX:LNSI3=+00000',
  'lens/shift/up/normal': 'VXX:LNSI3=+00100',
  'lens/shift/up/fast': 'VXX:LNSI3=+00200',
  'lens/shift/down/slow': 'VXX:LNSI3=+00001',
  'lens/shift/down/normal': 'VXX:LNSI3=+00101',
  'lens/shift/down/fast': 'VXX:LNSI3=+00201',
  // Lens shift horizontal (LNSI2): D=0=right, D=1=left
  'lens/shift/left/slow': 'VXX:LNSI2=+00001',
  'lens/shift/left/normal': 'VXX:LNSI2=+00101',
  'lens/shift/left/fast': 'VXX:LNSI2=+00201',
  'lens/shift/right/slow': 'VXX:LNSI2=+00000',
  'lens/shift/right/normal': 'VXX:LNSI2=+00100',
  'lens/shift/right/fast': 'VXX:LNSI2=+00200',
  // Lens home & calibration
  'lens/home': 'VXX:LNSI1=+00001',
  'lens/calibration': 'VXX:LNSI0=+00001',
  // Focus (LNSI4): D=0=far/in, D=1=near/out
  'focus/near/slow': 'VXX:LNSI4=+00001',
  'focus/near/normal': 'VXX:LNSI4=+00101',
  'focus/near/fast': 'VXX:LNSI4=+00201',
  'focus/far/slow': 'VXX:LNSI4=+00000',
  'focus/far/normal': 'VXX:LNSI4=+00100',
  'focus/far/fast': 'VXX:LNSI4=+00200',
  // Zoom (LNSI5): D=0=in/tele, D=1=out/wide
  'zoom/in/slow': 'VXX:LNSI5=+00000',
  'zoom/in/normal': 'VXX:LNSI5=+00100',
  'zoom/in/fast': 'VXX:LNSI5=+00200',
  'zoom/out/slow': 'VXX:LNSI5=+00001',
  'zoom/out/normal': 'VXX:LNSI5=+00101',
  'zoom/out/fast': 'VXX:LNSI5=+00201',
  // Test patterns
  'testpattern/off': 'OTS:00',
  'testpattern/white': 'OTS:01',
  'testpattern/black': 'OTS:02',
  'testpattern/red': 'OTS:22',
  'testpattern/green': 'OTS:23',
  'testpattern/blue': 'OTS:24',
  'testpattern/cyan': 'OTS:28',
  'testpattern/magenta': 'OTS:29',
  'testpattern/yellow': 'OTS:30',
  'testpattern/window': 'OTS:05',
  'testpattern/reversed-window': 'OTS:06',
  'testpattern/color-bars-vertical': 'OTS:08',
  'testpattern/color-bars-horizontal': 'OTS:51',
  'testpattern/focus': 'OTS:78',
  'testpattern/aspect-frame': 'OTS:59',
  'testpattern/cross-hatch': 'OTS:07',
  'testpattern/cross-hatch-red': 'OTS:70',
  'testpattern/cross-hatch-green': 'OTS:71',
  'testpattern/cross-hatch-blue': 'OTS:72',
  'testpattern/cross-hatch-cyan': 'OTS:73',
  'testpattern/cross-hatch-magenta': 'OTS:74',
  'testpattern/cross-hatch-yellow': 'OTS:75',
  'testpattern/circle': 'OTS:87',
};

/// Callback type for dispatching resolved NTCONTROL commands. [address] is
/// the OSC address that asked for it and [sender] who sent it, for the
/// Event Log.
typedef OscCommandCallback = Future<void> Function({
  required String ntcontrolCmd,
  String? groupId,
  bool all,
  required String address,
  String? sender,
});

/// `lens/lock` and `lens/unlock` after `/pgrid/all/` or
/// `/pgrid/group/<name>/`: the app's own Lens lock, not an NTCONTROL
/// command, so they go to [OscService.onLensLock] instead of the map above.
const Map<String, bool> oscLensLockPaths = {
  'lens/lock': true,
  'lens/unlock': false,
};

/// Callback type for Lens lock on or off from OSC; the same targets and log
/// fields as [OscCommandCallback].
typedef OscLensLockCallback = void Function({
  required bool locked,
  String? groupId,
  bool all,
  required String address,
  String? sender,
});

/// What a `panel/` address asks for, worked out by the app from the user's
/// own panel ([OscService.resolvePanelItem]).
class OscPanelCall {
  final String ntcontrolCmd;

  /// The argument that chose the command, as the Event Log shows it after the
  /// address; null when the address alone chose it.
  final String? argument;

  /// Set for an argument that states where something should end up (on or off,
  /// an option, a number): inside the cooldown the newest such message waits
  /// instead of being dropped.
  final bool keepNewest;

  /// Whether a projector of a given model takes the command.
  final bool Function(String model) takes;

  const OscPanelCall({
    required this.ntcontrolCmd,
    this.argument,
    this.keepNewest = false,
    required this.takes,
  });
}

/// [path] is what follows `panel/`; null when nothing may be sent for it.
typedef OscPanelResolver = OscPanelCall? Function(
  String path,
  List<Object?> arguments,
);

/// [OscCommandCallback] for a `panel/` address.
typedef OscPanelCallback = Future<void> Function(
  OscPanelCall call, {
  String? groupId,
  bool all,
  required String address,
  String? sender,
});

/// `panel/` addresses, with the group name when one is named.
final RegExp _panelAddress = RegExp(
  r'^/pgrid/(?:all|group/([^/]*))/panel/(.*)$',
);

/// One outgoing OSC 1.0 message: strings as UTF-8, null-terminated and
/// padded to 4 bytes; ints as 32-bit big-endian; doubles as 32-bit floats.
///
/// Not package:osc's own encoder: it writes a string's UTF-16 code units
/// one byte each, so `°` goes out as a lone 0xB0 and a Cyrillic projector
/// name is cut down to garbage.
List<int> encodeOscMessage(String address, List<Object> arguments) {
  final out = BytesBuilder();
  void string(String s) {
    final bytes = utf8.encode(s);
    out
      ..add(bytes)
      ..add(List.filled(4 - bytes.length % 4, 0));
  }

  string(address);
  string(
    ',${arguments.map((a) => switch (a) {
      String() => 's',
      int() => 'i',
      double() => 'f',
      _ => throw ArgumentError.value(a, 'arguments', 'OSC string, int or double'),
    }).join()}',
  );
  for (final a in arguments) {
    switch (a) {
      case String():
        string(a);
      case int():
        out.add((ByteData(4)..setInt32(0, a)).buffer.asUint8List());
      case double():
        out.add((ByteData(4)..setFloat32(0, a)).buffer.asUint8List());
    }
  }
  return out.takeBytes();
}

/// Callback type for collecting projector status counts. [critical] and
/// [warning] are unacknowledged alerts, not projectors.
typedef OscStatusCallback = ({
  int online,
  int offline,
  int critical,
  int warning,
});

class OscService {
  RawDatagramSocket? _socket;
  bool _isActive = false;
  String _sendIp = '127.0.0.1';
  int _sendPort = 9000;

  /// The port the receive socket is bound on, null when not listening. It
  /// differs from the requested `receivePort` only when that was 0 (the system
  /// picks a free port).
  int? get boundPort => _socket?.port;

  // Per-address cooldown: the same OSC address cannot trigger more than once
  // per _commandCooldown. This prevents a runaway show controller from
  // flooding the app with concurrent TCP operations.
  //
  // A second message inside the cooldown is dropped, with one exception: a
  // `panel/` address whose argument states a value (OscPanelCall.keepNewest).
  // A fader move ends on its last message, so dropping it would leave the
  // projectors short of where the fader is. There the newest message waits in
  // _held and runs when the cooldown ends. A step is not a value: running one
  // late would move the projector again, so steps are dropped like the rest.
  static const _commandCooldown = Duration(milliseconds: 50);
  final Map<String, DateTime> _lastCommandTimes = {};
  final Map<String, Timer> _held = {};

  static const _unreadableWarningEvery = Duration(seconds: 60);
  final Map<String, DateTime> _lastUnreadableWarning = {};

  /// The time source for the cooldown and the warning limit; tests swap it.
  @visibleForTesting
  DateTime Function() clock = DateTime.now;

  /// Called (at most once per sender per minute) with the sender's address and
  /// a short reason when a datagram cannot be read as an OSC packet.
  void Function(String sender, String reason)? onUnreadablePacket;

  // Previous counts — used to detect changes and skip redundant sends.
  int? _lastOnline;
  int? _lastOffline;
  int? _lastCritical;
  int? _lastWarning;

  // RawDatagramSocket.send() returns 0 instead of throwing when the socket
  // can't take the datagram yet — on Windows that's most back-to-back sends,
  // so the 3-message status burst used to silently lose messages. Unsent
  // datagrams wait here, in order, until the socket reports it is writable.
  final Queue<List<int>> _outbox = Queue();

  /// Called when a valid OSC command is received and resolved.
  OscCommandCallback? onCommand;

  /// Called for `lens/lock` and `lens/unlock` ([oscLensLockPaths]).
  OscLensLockCallback? onLensLock;

  /// Called to get current projector status counts for outgoing messages.
  OscStatusCallback Function()? getStatus;

  /// Group OSC address → group ID resolver.
  String? Function(String oscAddress)? resolveGroupId;

  /// Custom command OSC slug → NTCONTROL command resolver.
  String? Function(String oscSlug)? resolveCustomCommand;

  /// Panel item resolver for `panel/` addresses.
  OscPanelResolver? resolvePanelItem;

  /// Called when a `panel/` address is resolved.
  OscPanelCallback? onPanelCommand;

  bool get isActive => _isActive;

  // Bumped by every start()/stop() call. A start() in flight checks this
  // right after its RawDatagramSocket.bind() await resolves — if a newer
  // start()/stop() call has since superseded it, its freshly-bound socket is
  // closed immediately instead of being kept, so overlapping calls (rapid
  // toggling, a Preferences save racing app init) can't leak a socket.
  int _startGeneration = 0;

  /// Binds the receive socket; [isActive] then says whether it worked.
  /// Returns false when a newer start()/stop() superseded this call while
  /// the bind was pending, so the caller doesn't report its outcome (a
  /// superseded bind is neither listening nor a failure).
  Future<bool> start({
    required String networkDevice,
    required int receivePort,
    required String sendIp,
    required int sendPort,
  }) async {
    // Claimed before any await, so a stop() called from here on supersedes
    // this start. Awaiting stop() first left a gap in which a stop() was
    // overtaken and OSC kept listening with the switch off.
    _close();
    final generation = ++_startGeneration;
    _sendIp = sendIp;
    _sendPort = sendPort;
    _lastOnline = null;
    _lastOffline = null;
    _lastCritical = null;
    _lastWarning = null;

    try {
      final bindAddress = networkDevice.isEmpty
          ? InternetAddress.anyIPv4
          : InternetAddress(networkDevice);
      final socket = await RawDatagramSocket.bind(bindAddress, receivePort);

      if (generation != _startGeneration) {
        // Superseded by a newer start()/stop() while the bind was pending.
        socket.close();
        return false;
      }

      _socket = socket;
      _isActive = true;

      _socket!.listen((event) {
        if (event == RawSocketEvent.read) {
          final datagram = _socket!.receive();
          if (datagram != null) _handleDatagram(datagram);
        } else if (event == RawSocketEvent.write) {
          _flushOutbox();
        }
      });

      debugPrint(
        'OSC: Listening on ${bindAddress.address}:$receivePort → sending to $_sendIp:$_sendPort',
      );
    } catch (e) {
      debugPrint('OSC: Failed to start — $e');
      if (generation != _startGeneration) return false;
      _isActive = false;
    }
    return true;
  }

  Future<void> stop() async {
    _startGeneration++; // invalidate any in-flight start()
    _close();
  }

  void _close() {
    _socket?.close();
    _socket = null;
    _isActive = false;
    _lastCommandTimes.clear();
    for (final held in _held.values) {
      held.cancel();
    }
    _held.clear();
    _lastUnreadableWarning.clear();
    _outbox.clear();
  }

  void _handleDatagram(Datagram datagram) =>
      handleDatagramBytes(datagram.data, datagram.address.address);

  /// Routes one datagram's bytes exactly as the socket does: a message, or a
  /// bundle whose messages run in order. Also the entry for tests that need no
  /// socket.
  @visibleForTesting
  void handleDatagramBytes(List<int> bytes, String sender) {
    switch (decodeOscPacket(bytes)) {
      case OscPacketMessages(:final messages):
        for (final m in messages) {
          _process(m.address, m.arguments, sender: sender);
        }
      case OscPacketError(:final reason):
        debugPrint('OSC: Packet from $sender could not be read: $reason');
        _warnUnreadable(sender, reason);
    }
  }

  /// One warning per sender per [_unreadableWarningEvery]: a misconfigured
  /// sender repeats on every cue, and one line a minute keeps the log
  /// readable while still showing the problem again soon after a change.
  void _warnUnreadable(String sender, String reason) {
    final now = clock();
    _lastUnreadableWarning.removeWhere(
      (_, t) => now.difference(t) >= _unreadableWarningEvery,
    );
    if (_lastUnreadableWarning.containsKey(sender)) return;
    _lastUnreadableWarning[sender] = now;
    onUnreadablePacket?.call(sender, reason);
  }

  /// Routes [msg] exactly as if it had arrived on the socket, without binding
  /// one.
  @visibleForTesting
  void processMessage(OSCMessage msg, {String? sender}) =>
      _process(msg.address, msg.arguments, sender: sender);

  /// False while [address] is inside its cooldown; else starts one.
  bool _claim(String address) {
    final now = clock();
    final last = _lastCommandTimes[address];
    if (last != null && now.difference(last) < _commandCooldown) return false;
    _lastCommandTimes[address] = now;
    return true;
  }

  /// Runs [run] now, or, inside the cooldown of [address], when it ends,
  /// instead of whatever was waiting there.
  void _runNewest(String address, void Function() run) {
    _held.remove(address)?.cancel();
    if (_claim(address)) {
      run();
      return;
    }
    var wait =
        _commandCooldown - clock().difference(_lastCommandTimes[address]!);
    // A clock set back would otherwise hold the message for that long.
    if (wait > _commandCooldown) wait = _commandCooldown;
    _held[address] = Timer(wait, () {
      _held.remove(address);
      _lastCommandTimes[address] = clock();
      run();
    });
  }

  void _processPanel(
    String address,
    List<Object?> arguments, {
    required String? groupName,
    required String path,
    String? sender,
  }) {
    String? groupId;
    if (groupName != null) {
      groupId = resolveGroupId?.call('/group/$groupName');
      if (groupId == null) {
        debugPrint('OSC: No group found for address: /group/$groupName');
        return;
      }
    }
    final call = resolvePanelItem?.call(path, arguments);
    if (call == null) {
      debugPrint('OSC: Unknown panel command or argument: $address');
      return;
    }
    void run() {
      final send = onPanelCommand;
      if (send == null) return;
      unawaited(
        send(
          call,
          groupId: groupId,
          all: groupName == null,
          address: address,
          sender: sender,
        ).catchError((Object e) => debugPrint('OSC command error: $e')),
      );
    }

    if (call.keepNewest) {
      _runNewest(address, run);
    } else if (_claim(address)) {
      // `<item>/on` is newer than a value still waiting on `<item>`, which
      // would otherwise undo it.
      final item =
          '${address.substring(0, address.length - path.length)}'
          '${path.split('/').first}';
      _held.remove(item)?.cancel();
      run();
    }
  }

  void _process(String address, List<Object?> arguments, {String? sender}) {
    // /pgrid/all/panel/{item...} and /pgrid/group/{group-name}/panel/{item...}
    // Read before the cooldown: only these look at their arguments.
    if (_panelAddress.firstMatch(address) case final match?) {
      _processPanel(
        address,
        arguments,
        groupName: match[1],
        path: match[2]!,
        sender: sender,
      );
      return;
    }

    if (!_claim(address)) return;

    // /pgrid/all/{command...}
    // Also handles /pgrid/all/custom/{slug} for user-defined commands.
    if (address.startsWith('/pgrid/all/')) {
      final commandPath = address.substring('/pgrid/all/'.length);
      if (oscLensLockPaths[commandPath] case final locked?) {
        onLensLock?.call(
          locked: locked,
          all: true,
          address: address,
          sender: sender,
        );
      } else if (commandPath.startsWith('custom/')) {
        final slug = commandPath.substring('custom/'.length);
        final ntCmd = resolveCustomCommand?.call(slug);
        if (ntCmd != null && onCommand != null) {
          unawaited(
            onCommand!(
              ntcontrolCmd: ntCmd,
              all: true,
              address: address,
              sender: sender,
            ).catchError((Object e) => debugPrint('OSC command error: $e')),
          );
        } else {
          debugPrint('OSC: Unknown custom command slug: $slug');
        }
      } else {
        final ntCmd = _oscCommandMap[commandPath];
        if (ntCmd != null && onCommand != null) {
          unawaited(
            onCommand!(
              ntcontrolCmd: ntCmd,
              all: true,
              address: address,
              sender: sender,
            ).catchError((Object e) => debugPrint('OSC command error: $e')),
          );
        } else {
          debugPrint('OSC: Unknown command path: $commandPath');
        }
      }
      return;
    }

    // /pgrid/group/{group-name}/{command...}
    // Also handles /pgrid/group/{group-name}/custom/{slug} for user-defined commands.
    if (address.startsWith('/pgrid/group/')) {
      final remainder = address.substring('/pgrid/group/'.length);
      final firstSlash = remainder.indexOf('/');
      if (firstSlash == -1) {
        debugPrint('OSC: Missing command after group name: $address');
        return;
      }
      final groupName = remainder.substring(0, firstSlash);
      final commandPath = remainder.substring(firstSlash + 1);
      final groupOscAddress = '/group/$groupName';
      final groupId = resolveGroupId?.call(groupOscAddress);
      if (groupId == null) {
        debugPrint('OSC: No group found for address: $groupOscAddress');
        return;
      }
      if (oscLensLockPaths[commandPath] case final locked?) {
        onLensLock?.call(
          locked: locked,
          groupId: groupId,
          address: address,
          sender: sender,
        );
      } else if (commandPath.startsWith('custom/')) {
        final slug = commandPath.substring('custom/'.length);
        final ntCmd = resolveCustomCommand?.call(slug);
        if (ntCmd != null && onCommand != null) {
          unawaited(
            onCommand!(
              ntcontrolCmd: ntCmd,
              groupId: groupId,
              all: false,
              address: address,
              sender: sender,
            ).catchError((Object e) => debugPrint('OSC command error: $e')),
          );
        } else {
          debugPrint('OSC: Unknown custom command slug: $slug');
        }
      } else {
        final ntCmd = _oscCommandMap[commandPath];
        if (ntCmd == null) {
          debugPrint('OSC: Unknown command path: $commandPath');
          return;
        }
        if (onCommand != null) {
          unawaited(
            onCommand!(
              ntcontrolCmd: ntCmd,
              groupId: groupId,
              all: false,
              address: address,
              sender: sender,
            ).catchError((Object e) => debugPrint('OSC command error: $e')),
          );
        }
      }
      return;
    }

    // /pgrid/status — request: send every status message immediately, bypass change detection.
    if (address == '/pgrid/status') {
      sendStatusForced();
      return;
    }

    debugPrint('OSC: Unrecognized address: $address');
  }

  /// Sends each status message only if its value has changed since last send.
  void sendStatusIfActive() {
    if (!_isActive || _socket == null || getStatus == null) return;

    final status = getStatus!();

    if (status.online != _lastOnline) {
      _sendMessage('/pgrid/status/online', status.online);
      _lastOnline = status.online;
    }
    if (status.offline != _lastOffline) {
      _sendMessage('/pgrid/status/offline', status.offline);
      _lastOffline = status.offline;
    }
    if (status.critical != _lastCritical) {
      _sendMessage('/pgrid/status/critical', status.critical);
      _lastCritical = status.critical;
    }
    if (status.warning != _lastWarning) {
      _sendMessage('/pgrid/status/warning', status.warning);
      _lastWarning = status.warning;
    }
  }

  /// Sends every status message unconditionally (used for on-demand /pgrid/status requests).
  void sendStatusForced() {
    if (!_isActive || _socket == null || getStatus == null) return;

    final status = getStatus!();
    _sendMessage('/pgrid/status/online', status.online);
    _sendMessage('/pgrid/status/offline', status.offline);
    _sendMessage('/pgrid/status/critical', status.critical);
    _sendMessage('/pgrid/status/warning', status.warning);
    _lastOnline = status.online;
    _lastOffline = status.offline;
    _lastCritical = status.critical;
    _lastWarning = status.warning;
  }

  /// Sends one message with any arguments (strings, ints, floats) to the
  /// send target, if the service is running. For the alert messages.
  void sendMessage(String address, List<Object> arguments) {
    if (!_isActive || _socket == null) return;
    _outbox.add(encodeOscMessage(address, arguments));
    _flushOutbox();
  }

  void _sendMessage(String address, int value) => sendMessage(address, [value]);

  void _flushOutbox() {
    final socket = _socket;
    if (socket == null) return;
    while (_outbox.isNotEmpty) {
      try {
        if (socket.send(_outbox.first, InternetAddress(_sendIp), _sendPort) ==
            0) {
          // Delivery of the next write event resets this flag, so it has to
          // be re-armed on every stall.
          socket.writeEventsEnabled = true;
          return;
        }
      } catch (e) {
        debugPrint('OSC: Failed to send datagram — $e');
      }
      _outbox.removeFirst();
    }
  }
}
