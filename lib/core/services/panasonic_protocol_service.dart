import 'dart:io';
import 'dart:convert';
import 'dart:async';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../../features/workspace/domain/warp_codec.dart';

enum ProbeResult { online, unauthorized, offline, unprotected }

class PanasonicProtocolService {
  /// Runs [tasks] with at most [concurrency] of them in flight at once,
  /// returning results in the same order as [tasks]. A fixed-size pool of
  /// workers each pull the next unstarted task off the shared queue as soon
  /// as they finish one — [next] is read-and-incremented synchronously with
  /// no `await` in between, so this is safe without a lock despite multiple
  /// workers running interleaved on Dart's single isolate.
  Future<List<T>> _runBounded<T>(
    List<Future<T> Function()> tasks,
    int concurrency,
  ) async {
    if (tasks.isEmpty) return const [];
    final results = List<T?>.filled(tasks.length, null);
    var next = 0;
    Future<void> worker() async {
      while (next < tasks.length) {
        final i = next++;
        results[i] = await tasks[i]();
      }
    }

    await Future.wait(
      List.generate(concurrency.clamp(1, tasks.length), (_) => worker()),
    );
    return results.cast<T>();
  }

  /// Scans a given subnet (e.g. "192.168.1") for Panasonic projectors on the specified port.
  /// Yields results as they are found. Addresses are probed in batches of 50 to
  /// avoid opening all 254 sockets simultaneously.
  Stream<Map<String, dynamic>> scanNetwork(
    String subnet,
    int port, {
    String login = '',
    String password = '',
  }) async* {
    const batchSize = 50;
    final ips = [for (int i = 1; i <= 254; i++) '$subnet.$i'];

    for (int start = 0; start < ips.length; start += batchSize) {
      final batch = ips.sublist(
        start,
        (start + batchSize).clamp(0, ips.length),
      );
      final results = await Future.wait(
        batch.map((ip) => _pingProjector(ip, port, login, password)),
      );
      for (final result in results) {
        if (result != null) yield result;
      }
    }
  }

  /// One quick login check of a single projector: `{ip, name, status}` with
  /// the status words [scanNetwork] yields (`online`, `unprotected`,
  /// `auth_error`), or null when nothing answered. The public face of the
  /// sweep's probe, so a caller that already knows the address (Projector
  /// Network Setup, Add selected) checks each unit with its own login.
  /// [IsolateProtocolService] routes it to the worker; [scanNetwork] keeps
  /// calling the private probe in-process.
  Future<Map<String, dynamic>?> probeProjector(
    String ip,
    int port,
    String login,
    String password,
  ) => _pingProjector(ip, port, login, password);

  /// Attempts to connect to a specific IP and port, verify it's a Panasonic projector,
  /// and retrieve its model name (QID). Returns status 'online', 'unprotected', or 'auth_error'.
  Future<Map<String, dynamic>?> _pingProjector(
    String ip,
    int port,
    String login,
    String password,
  ) async {
    final (modelResponse, isProtected) = await _sendSingleCommandEx(
      ip,
      port,
      login,
      password,
      'QID',
    );
    if (modelResponse == 'Error: Unrecognized Auth Token' ||
        modelResponse == 'ERRA') {
      return {'ip': ip, 'name': ip, 'status': 'auth_error'};
    }
    if (modelResponse == 'Timeout' ||
        modelResponse.contains('Error') ||
        modelResponse.isEmpty) {
      return null;
    }
    if (modelResponse.startsWith('ER')) {
      return null;
    }
    return {
      'ip': ip,
      'name': modelResponse,
      'status': isProtected ? 'online' : 'unprotected',
    };
  }

  /// A quick ping to just check if an already added projector is online and reachable on the port.
  Future<bool> checkConnection(String ip, int port) async {
    Socket? socket;
    try {
      socket = await Socket.connect(
        ip,
        port,
        timeout: const Duration(milliseconds: 1500),
      );
      return true;
    } catch (e) {
      return false;
    } finally {
      socket?.destroy();
    }
  }

  /// Helper method to send a single command and return only the response string.
  Future<String> _sendSingleCommand(
    String ip,
    int port,
    String login,
    String password,
    String cmd,
  ) async {
    final (response, _) = await _sendSingleCommandEx(
      ip,
      port,
      login,
      password,
      cmd,
    );
    return response;
  }

  /// Sends a single command and returns both the response and whether the connection
  /// used protected (auth-required) mode. Handles the NTCONTROL handshake, computes
  /// the MD5 hash for protected mode, and strips the response prefix deterministically.
  ///
  /// The line sent is the hash (protected mode only), [commandMarker] and
  /// [cmd]. An ASCII command has the marker `00`; a binary one passes an empty
  /// marker and a [cmd] that already starts with `01` (see
  /// [warpBinaryCommandBody]), and keeps the reply as it came
  /// ([stripReplyPrefix] false) because its hex starts with the reply marker.
  Future<(String, bool)> _sendSingleCommandEx(
    String ip,
    int port,
    String login,
    String password,
    String cmd, {
    Duration connectTimeout = const Duration(seconds: 4),
    Duration replyTimeout = const Duration(seconds: 5),
    String commandMarker = '00',
    bool stripReplyPrefix = true,
  }) async {
    Socket? socket;
    StreamSubscription? subscription;
    final closedByProjector = Completer<void>();
    try {
      socket = await Socket.connect(ip, port, timeout: connectTimeout);

      Completer<String>? currentCompleter = Completer<String>();
      StringBuffer buffer = StringBuffer();

      void processBuffer() {
        final content = buffer.toString();
        final newlineIndex = content.indexOf('\r');
        if (newlineIndex != -1) {
          final message = content.substring(0, newlineIndex);
          buffer = StringBuffer(content.substring(newlineIndex + 1));
          if (currentCompleter != null && !currentCompleter.isCompleted) {
            currentCompleter.complete(message);
          }
        }
      }

      subscription = socket.listen(
        (data) {
          buffer.write(ascii.decode(data));
          processBuffer();
        },
        onError: (e) {
          if (currentCompleter != null && !currentCompleter.isCompleted) {
            currentCompleter.completeError(e);
          }
        },
        onDone: () {
          if (!closedByProjector.isCompleted) closedByProjector.complete();
        },
      );

      final initResponse = await currentCompleter.future.timeout(replyTimeout);

      if (!initResponse.startsWith('NTCONTROL')) {
        await subscription.cancel();
        return ('Error: Invalid Handshake', false);
      }

      // Detect protected mode from the handshake: "NTCONTROL 1 TOKEN" vs "NTCONTROL 0"
      final isProtected = initResponse.contains(' 1 ');
      var commandPrefix = commandMarker;
      if (isProtected) {
        final tokenMatch = RegExp(r'NTCONTROL\s1\s([0-9a-fA-F]{8})')
            .firstMatch(initResponse);
        if (tokenMatch == null) {
          // The projector announced protected mode but its challenge token
          // doesn't match the expected 8-hex-char format — sending the
          // command with the unauthenticated '00' prefix anyway would just
          // get silently rejected with no indication why, so fail
          // explicitly instead of guessing.
          await subscription.cancel();
          return ('Error: Unrecognized Auth Token', false);
        }
        final token = tokenMatch.group(1)!;
        final hashStr = '$login:$password:$token';
        commandPrefix = '${md5.convert(utf8.encode(hashStr))}$commandMarker';
      }

      currentCompleter = Completer<String>();
      processBuffer();

      final fullCmd = '$commandPrefix$cmd\r';
      socket.add(ascii.encode(fullCmd));
      await socket.flush();

      final response = await currentCompleter.future.timeout(replyTimeout);

      // The projector closes the connection right after replying (~1 ms on a
      // PT-RQ25K). Closing ours first would leave the socket in TIME_WAIT on
      // this machine for ~2 minutes; with 150 projectors and the signal watch
      // that adds up to thousands of ports, so let the projector close first.
      await closedByProjector.future.timeout(
        const Duration(milliseconds: 200),
        onTimeout: () {},
      );

      // Responses are always prefixed with '00' regardless of auth mode.
      // Strip exactly 2 chars from the front rather than searching for '00',
      // which could match inside a model name and strip the wrong amount.
      final trimmed = response.trim();
      final result =
          stripReplyPrefix && trimmed.startsWith('00') && trimmed.length > 2
          ? trimmed.substring(2)
          : trimmed;

      return (result, isProtected);
    } catch (e) {
      return ('Timeout', false);
    } finally {
      await subscription?.cancel();
      socket?.destroy();
    }
  }

  /// True when [response] is a failure sentinel from [_sendSingleCommandEx]
  /// rather than a projector reply: a transport `'Timeout'`, an `'Error: …'`
  /// handshake/auth sentinel, or a projector `ERxxx` code. The `'Error:'`
  /// sentinels start with a lowercase `r`, so the `ER` code pattern never
  /// catches them — both must be checked.
  static bool _isFailureResponse(String response) =>
      response == 'Timeout' ||
      response.startsWith('Error:') ||
      isErrorCode(response);

  /// True for a projector error reply — `ERR1`…`ERR5`, `ERRA`, `ER401`,
  /// `ER402` — matched as the whole reply, not a prefix: valid replies like
  /// `ERWI0=+00384` (edge blend Right width) and `ERRS2=…` (self-diagnosis)
  /// also start with `ER`.
  static bool isErrorCode(String response) => _errorCode.hasMatch(response);

  static final _errorCode = RegExp(r'^ER(R[0-9A-Z]|\d+)$');

  /// Narrower than [_isFailureResponse]: true only when the transport itself
  /// failed to get a reply (socket timeout/handshake error), not when the
  /// projector answered with a real `ERxxx` application code. `ER401` in
  /// particular is meaningful data several telemetry parsers in
  /// workspace_provider.dart branch on (e.g. "no signal right now") — only a
  /// transport failure means "we don't actually know this field's value".
  static bool _isTransportFailure(String response) =>
      response == 'Timeout' || response.startsWith('Error:');

  /// Sends an action command to the projector without expecting complex telemetry back.
  Future<bool> sendCommand(
    String ip,
    int port,
    String login,
    String password,
    String cmd,
  ) async {
    final response = await _sendSingleCommand(ip, port, login, password, cmd);
    return !_isFailureResponse(response);
  }

  /// Sends a specific command and returns its raw string response.
  Future<String?> sendRawCommand(
    String ip,
    int port,
    String login,
    String password,
    String cmd,
  ) async {
    final response = await _sendSingleCommand(ip, port, login, password, cmd);
    if (_isFailureResponse(response)) {
      return null;
    }
    return response;
  }

  /// Like [sendRawCommand], but keeps an application-level `ER`-code (e.g.
  /// `ER401` = "no signal right now") as real data instead of collapsing it
  /// to null — only a genuine transport failure (timeout/socket error)
  /// becomes null. For callers that need to react to that data immediately
  /// (e.g. showing "NO SIGNAL" the instant a projector finishes warming up)
  /// rather than treating it the same as "couldn't ask".
  Future<String?> sendRawCommandPreservingErrorCodes(
    String ip,
    int port,
    String login,
    String password,
    String cmd,
  ) async {
    final response = await _sendSingleCommand(ip, port, login, password, cmd);
    if (_isTransportFailure(response)) {
      return null;
    }
    return response;
  }

  /// [sendRawCommandPreservingErrorCodes] with short timeouts, for the
  /// signal watch's frequent queries: a projector that stopped answering
  /// gives up its slot after ~3 s instead of 9 s, and the regular poll is
  /// what reports it offline.
  Future<String?> sendQuickQuery(
    String ip,
    int port,
    String login,
    String password,
    String cmd,
  ) async {
    final (response, _) = await _sendSingleCommandEx(
      ip,
      port,
      login,
      password,
      cmd,
      connectTimeout: const Duration(milliseconds: 1500),
      replyTimeout: const Duration(milliseconds: 1500),
    );
    return _isTransportFailure(response) ? null : response;
  }

  /// Sends one binary frame (the warp table transfer) and returns the frame
  /// of the reply, `02 00 ... 03`. The line sent is the same as for an ASCII
  /// command, with `01` and the frame as hex in place of `00` and the text.
  ///
  /// Throws a [WarpTransportException] when there was no usable reply
  /// (connection, handshake, authentication token or timeout), and a
  /// [WarpProtocolException] when the projector answered with an error: an
  /// `FF xx` frame (with its code), an `ERxx` text such as `ERRA`, or a reply
  /// that is not a frame.
  Future<Uint8List> sendBinaryCommand(
    String ip,
    int port,
    String login,
    String password,
    Uint8List frame,
  ) async {
    final (response, _) = await _sendSingleCommandEx(
      ip,
      port,
      login,
      password,
      warpBinaryCommandBody(frame),
      commandMarker: '',
      stripReplyPrefix: false,
    );
    if (_isTransportFailure(response)) {
      throw WarpTransportException(response);
    }
    try {
      return parseWarpBinaryReply(response);
    } on FormatException {
      throw WarpProtocolException('unexpected reply: $response');
    }
  }

  /// Polls all essential telemetry points for the Monitoring Table, and
  /// classifies reachability/auth status from that same initial `QID` query.
  /// This used to be two separate methods (a dropped `probeProjector` plus
  /// this one) that each independently sent `QID` to the same projector on
  /// every poll cycle for overlapping information — merged so `QID` is only
  /// sent once. Classification order/logic here matches what `probeProjector`
  /// used to do exactly, so callers see the same [ProbeResult] values as
  /// before.
  Future<(ProbeResult, Map<String, dynamic>?)> pollProjectorTelemetry(
    String ip,
    int port,
    String login,
    String password, {
    int concurrency = 2,
    // The serial never changes, so the caller asks for it only when the
    // projector behind the address may be a different one (see
    // WorkspaceNotifier._pollSingleProjector); without it the map has no
    // `serialNumber` key and the node keeps the value it has.
    bool withSerial = true,
  }) async {
    final (modelResponse, isProtected) = await _sendSingleCommandEx(
      ip,
      port,
      login,
      password,
      'QID',
    );
    // A protected projector whose challenge token we couldn't parse is
    // reachable but unusable without auth — surface it like an ERRA reject
    // (amber lock, "Authentication failed"), not as offline.
    if (modelResponse == 'Error: Unrecognized Auth Token' ||
        modelResponse == 'ERRA') {
      return (ProbeResult.unauthorized, null);
    }
    if (modelResponse == 'Timeout' ||
        modelResponse.contains('Error') ||
        modelResponse.isEmpty) {
      return (ProbeResult.offline, null);
    }
    if (modelResponse.startsWith('ER')) {
      return (ProbeResult.offline, null);
    }

    final Map<String, dynamic> telemetry = {};
    telemetry['modelName'] = modelResponse;

    // Run the remaining telemetry queries with bounded concurrency rather
    // than one at a time (which would pay every round-trip's latency a dozen
    // times over per node, per poll cycle) or all at once (which used to
    // open up to 12 simultaneous TCP connections to the same projector —
    // this device class's embedded TCP/IP stack commonly supports only a
    // handful of connections total, shared across its web UI, control port,
    // etc., so a 10-wide burst risked ERR3 ["busy"] and false-offline
    // classifications). [concurrency] is
    // chosen by the caller based on how many nodes are being polled overall.
    final queries = <(String, String)>[
      if (withSerial) ('serialNumber', 'QSN'),
      ('power', 'QVX:POWI1'),
      ('shutter', 'QSH'),
      ('input', 'QIN'),
      ('signal', 'QVX:NSGS1'),
      ('runtime', 'QVX:RTMS1'),
      ('lightRuntime', 'QVX:LRTS3=00'),
      ('intakeTemp', 'QTM:0'),
      ('exhaustTemp', 'QTM:1'),
      ('acVoltage', 'QVX:VMOI2'),
      ('errors', 'QVX:ERRS2'),
      ('testPattern', 'QTS'),
    ];
    final results = await _runBounded<String>([
      for (final (_, cmd) in queries)
        () => _sendSingleCommand(ip, port, login, password, cmd),
    ], concurrency);

    // QID succeeding while every follow-up query fails means the projector
    // answered one probe by fluke but isn't usefully reachable (overwhelmed
    // TCP stack, dropping mid-cycle). Report it offline — folding the old
    // standalone probeProjector() into this method otherwise lost the "probe
    // ok but telemetry failed" path, leaving such a node shown as connected
    // with a row full of Timeout placeholders.
    if (results.every(_isFailureResponse)) {
      return (ProbeResult.offline, null);
    }

    // A field whose own query merely failed at the transport level (one
    // dropped connection in the batch, the rest fine) becomes null here
    // rather than storing the raw 'Timeout'/'Error: …' sentinel — otherwise
    // it flows straight into the Monitoring table (e.g. an Errors cell
    // literally reading "Timeout") and can fire a false hardware-error log
    // event. workspace_provider.dart falls back to the node's last known
    // value for each null field instead of parsing a string that was never
    // real telemetry.
    String? valueOrNull(String r) => _isTransportFailure(r) ? null : r;

    for (var i = 0; i < queries.length; i++) {
      telemetry[queries[i].$1] = valueOrNull(results[i]);
    }

    final status = isProtected ? ProbeResult.online : ProbeResult.unprotected;
    return (status, telemetry);
  }
}
