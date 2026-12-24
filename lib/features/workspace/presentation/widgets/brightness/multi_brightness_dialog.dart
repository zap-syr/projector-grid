import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../core/services/panasonic_protocol_service.dart';
import '../../../domain/easynt_add_rules.dart' show runLimited;
import '../../../domain/geometry_values.dart';
import '../../../domain/log_event.dart';
import '../../../domain/multi_brightness.dart';
import '../../../domain/operating_mode.dart';
import '../../../domain/projector_node.dart';
import '../../../domain/serial_queue.dart';
import '../../providers/event_log_provider.dart';
import '../../providers/protocol_service_provider.dart';
import '../common/concurrency_gate.dart';
import '../common/debouncer.dart';
import '../common/dialog_parts.dart';
import '../common/focus_clear_of_fade.dart';
import '../common/projector_settings_client.dart';
import '../dialog_title_bar.dart';
import '../network_setup/press_lock.dart';
import 'brightness_parts.dart';
import 'multi_brightness_parts.dart';
import 'retry_slot.dart';

/// Brightness Control for several projectors at once: one dialog sets the
/// operating mode, Light output and Max light output on all of them. The
/// dialog for one projector (`brightness_control_dialog.dart`) is a different
/// widget and stays as it is.
///
/// Every write goes to each projector through its own serial queue (the
/// order on the wire is the order of the presses), and at most
/// [multiBrightnessConcurrency] commands are on the wire at once. The result
/// is one footer line and the Projectors list, never a notice per command;
/// a failure also goes to the event log, also after the dialog is closed.
class MultiBrightnessDialog extends ConsumerStatefulWidget {
  const MultiBrightnessDialog({super.key, required this.nodes});

  final List<ProjectorNode> nodes;

  /// One height in every state (loading, filled, list open): the body
  /// scrolls instead. The four cards and the footer fit it exactly with the
  /// list closed. A cap too, so a short window shrinks it.
  static const double height = 690;

  @override
  ConsumerState<MultiBrightnessDialog> createState() =>
      _MultiBrightnessDialogState();
}

/// The newest action's progress, for the footer.
class _Run {
  _Run(this.total);

  final int total;
  int done = 0;
  int failed = 0;

  bool get finished => done >= total;
}

/// What a read of one projector came to: its values, or why it failed.
class _Read {
  _Read.ok({this.mode, required this.light, required this.max})
    : failure = null,
      code = null,
      error = null;

  _Read.failed(UnitResult this.failure, {this.code, this.error})
    : mode = null,
      light = null,
      max = null;

  final OperatingMode? mode;
  final double? light;
  final double? max;
  final UnitResult? failure;
  final String? code;

  /// The type of what was thrown, when a call threw.
  final String? error;
}

/// How a write came to an end.
typedef _Written = ({UnitResult result, String? code, String? error});

class _MultiBrightnessDialogState extends ConsumerState<MultiBrightnessDialog> {
  late List<BrightnessUnit> _units = [
    for (final n in widget.nodes) BrightnessUnit.of(n),
  ];
  late final Map<String, ProjectorSettingsClient> _clients;
  late final Map<String, ProjectorNode> _nodes;
  final Map<String, SerialQueue> _queues = {};
  final _gate = ConcurrencyGate(multiBrightnessConcurrency);

  // The log notifier outlives the dialog, so a write finishing after the
  // dialog was closed can still log its failure (`ref` cannot be read then).
  late final EventLogNotifier _log;

  // One per value, so a burst of - / + presses becomes one write per unit.
  // Both flush together: Max goes out ahead of Light output, whichever timer
  // runs out first.
  final _lightDebounce = Debouncer();
  final _maxDebounce = Debouncer();
  final _pendingLight = <String>{};
  final _pendingMax = <String>{};

  // Bumped on every mode pick, so a read for a mode already left does not
  // overwrite the levels of the current one.
  final _readSeq = <String, int>{};

  // Presses made while a projector's levels in the new mode are not read
  // yet: applied to the levels read, then sent with the other presses.
  final _deferred = <String, DeferredPress>{};

  // The newest request to each projector, for Retry failed.
  final _lastRequest = <String, UnitRequest>{};

  bool _closing = false;
  bool _loading = true;
  bool _reading = true;
  int _readTotal = 0;
  int _readDone = 0;
  bool _listOpen = false;

  _Run? _run;
  bool _showSent = false;
  Timer? _sentTimer;
  final _listKey = GlobalKey();

  // The second click of a double click does nothing (K1): not on the dialog
  // that has just opened under the pointer, nor on a button that changed.
  final _openLock = PressLock(locked: true);
  final _pressLock = PressLock();

  // Where the keyboard focus goes when Retry failed goes away under it: the
  // dialog itself, never a control that writes to the projectors.
  final _dialogFocus = FocusNode(debugLabel: 'Brightness dialog');

  static const _sentFor = Duration(seconds: 4);

  static const _bodyPadding = EdgeInsets.fromLTRB(24, 20, 24, 20);

  @override
  void initState() {
    super.initState();
    final service = ref.read(protocolServiceProvider);
    _log = ref.read(eventLogProvider.notifier);
    _nodes = {for (final n in widget.nodes) n.id: n};
    _clients = {
      for (final n in widget.nodes)
        n.id: ProjectorSettingsClient(
          service: service,
          node: n,
          // Results are read from the reply: no notice per command.
          onFailure: (_) {},
        ),
    };
    for (final u in _units) {
      _queues[u.id] = SerialQueue();
    }
    final ids = [
      for (final u in _units)
        if (u.skip == null) u.id,
    ];
    _readTotal = ids.length;
    _readAll(ids, first: true);
  }

  @override
  void dispose() {
    _closing = true;
    // Flush, not cancel: the last press before the cross still reaches the
    // projectors; the queues finish in the background.
    _flushPending();
    _sentTimer?.cancel();
    _openLock.dispose();
    _pressLock.dispose();
    _dialogFocus.dispose();
    super.dispose();
  }

  /// Updates the state, or just the fields once the dialog is closing and the
  /// queues are still finishing.
  void _apply(VoidCallback change) {
    if (mounted && !_closing) {
      setState(change);
    } else {
      change();
    }
  }

  void _setUnit(String id, BrightnessUnit Function(BrightnessUnit u) change) =>
      _apply(() {
        _units = [for (final u in _units) u.id == id ? change(u) : u];
      });

  Future<T> _onWire<T>(Future<T> Function() send) => _gate.run(send);

  // Reading.

  /// A reply that is no value: no answer (a wrong login is told apart by what
  /// the projector's card says: the service turns that handshake into no
  /// answer), the login turned down, or a refusal with its code.
  _Read? _replyFailure(String id, String? reply) {
    if (reply == null) {
      return _Read.failed(
        _nodes[id]!.connectionStatus == ConnectionStatus.unauthorized
            ? UnitResult.wrongLogin
            : UnitResult.noReply,
      );
    }
    if (reply == 'ERRA') return _Read.failed(UnitResult.wrongLogin);
    if (PanasonicProtocolService.isErrorCode(reply)) {
      return _Read.failed(UnitResult.refused, code: reply);
    }
    return null;
  }

  /// The levels [mode] holds: each mode keeps its own Light output, and a
  /// User mode its own Max light output too.
  Future<_Read> _readLevels(String id, OperatingMode mode) async {
    final client = _clients[id]!;
    final fixedMax = mode.fixedMaxLightOutput;
    try {
      final (lopi2, lopi3) = await (
        _onWire(() => client.queryWithCode('QVX:LOPI2')),
        fixedMax == null
            ? _onWire(() => client.queryWithCode('QVX:LOPI3'))
            : Future<String?>.value(),
      ).wait;
      final failure =
          _replyFailure(id, lopi2) ??
          (fixedMax == null ? _replyFailure(id, lopi3) : null);
      if (failure != null) return failure;
      final light = parseKeyedInt(lopi2, 'LOPI2');
      final max = fixedMax == null ? parseKeyedInt(lopi3, 'LOPI3') : null;
      if (light == null || (fixedMax == null && max == null)) {
        return _Read.failed(UnitResult.noReply);
      }
      return _Read.ok(
        mode: mode,
        light: percentOfProtocol(light)
            .clamp(lightMinPercent, lightMaxPercent)
            .toDouble(),
        max:
            fixedMax ??
            percentOfProtocol(max!)
                .clamp(lightMinPercent, lightMaxPercent)
                .toDouble(),
      );
    } catch (e) {
      // A call that throws (the worker isolate restarted) is a failure like
      // any other: the dialog must not wait for it for ever.
      return _Read.failed(UnitResult.noReply, error: e.runtimeType.toString());
    }
  }

  /// The mode and its levels.
  Future<_Read> _readFresh(String id) async {
    try {
      final reply = await _onWire(
        () => _clients[id]!.queryWithCode('QVX:OPEI1'),
      );
      final failure = _replyFailure(id, reply);
      if (failure != null) return failure;
      final raw = parseKeyedValue(reply, 'OPEI1');
      if (raw == null) return _Read.failed(UnitResult.noReply);
      return await _readLevels(id, OperatingMode.fromProtocol(raw));
    } catch (e) {
      return _Read.failed(UnitResult.noReply, error: e.runtimeType.toString());
    }
  }

  void _logReadFailure(String id, _Read read) {
    final node = _nodes[id]!;
    final failure = read.failure!;
    _log.log(
      LogEvent(
        severity: LogSeverity.warning,
        type: LogEventType.command,
        message: readFailureLogText(
          failure,
          code: read.code,
          error: read.error,
        ),
        projectorIp: node.ipAddress,
        projectorName: node.name,
        nodeId: node.id,
        groupKind: brightnessReadFailedKind,
        groupDetail: failureWords(failure, code: read.code, error: read.error),
      ),
    );
  }

  /// Reads [ids] (not more than [multiBrightnessConcurrency] at a time) and
  /// shows the skeleton until the first round is in.
  Future<void> _readAll(List<String> ids, {bool first = false}) async {
    // The first round starts from initState, where the fields already say so.
    if (!first) {
      _apply(() {
        _reading = true;
        _readTotal = ids.length;
        _readDone = 0;
      });
    }
    try {
      await runLimited<void>([
        for (final id in ids)
          () => _queues[id]!.run(() async {
            final read = await _readFresh(id);
            if (read.failure != null) _logReadFailure(id, read);
            _apply(() {
              _units = [
                for (final u in _units)
                  u.id != id
                      ? u
                      : read.failure != null
                      ? u.withReadFailed(why: read.failure!, code: read.code)
                      : u.withRead(
                          mode: read.mode!,
                          light: read.light!,
                          max: read.max!,
                        ),
              ];
              _readDone++;
            });
          }),
      ], multiBrightnessConcurrency);
    } finally {
      if (mounted && !_closing) {
        setState(() {
          _loading = false;
          _reading = false;
        });
      }
    }
  }

  // Writing.

  void _dispatch(List<UnitRequest> requests, {bool repeat = false}) {
    if (requests.isEmpty) return;
    final run = _Run(requests.length);
    _sentTimer?.cancel();
    _apply(() {
      _run = run;
      _showSent = false;
      for (final r in requests) {
        _lastRequest[r.id] = r;
        if (repeat) {
          _units = [
            for (final u in _units) u.id == r.id ? requestRepeated(u, r) : u,
          ];
        }
      }
    });
    for (final r in requests) {
      final seq = _readSeq[r.id] ?? 0;
      unawaited(_queues[r.id]!.run(() => _execute(r, run, seq)));
    }
  }

  /// Sends the commands of [r] one after another, to the first that fails.
  Future<_Written> _write(UnitRequest r) async {
    final client = _clients[r.id]!;
    var result = UnitResult.sent;
    String? code;
    String? error;
    for (final cmd in r.commands) {
      try {
        final reply = await _onWire(() => client.writeRawWithCode(cmd));
        result = classifyWriteReply(reply);
        code = failureCodeOf(reply);
        if (reply == null &&
            _nodes[r.id]!.connectionStatus == ConnectionStatus.unauthorized) {
          result = UnitResult.wrongLogin;
        }
      } catch (e) {
        result = UnitResult.noReply;
        error = e.runtimeType.toString();
      }
      if (result.failed) break;
    }
    return (result: result, code: code, error: error);
  }

  void _logWriteFailure(UnitRequest r, _Written w) {
    final node = _nodes[r.id]!;
    // Also when the dialog is gone: the log is where it is told.
    _log.log(
      LogEvent(
        severity: LogSeverity.warning,
        type: LogEventType.command,
        message: failureLogText(r, w.result, code: w.code, error: w.error),
        projectorIp: node.ipAddress,
        projectorName: node.name,
        nodeId: node.id,
        groupKind: brightnessFailedKind,
        groupDetail:
            '${r.description}, '
            '${failureWords(w.result, code: w.code, error: w.error)}',
      ),
    );
  }

  /// One request of [run] is over, well or not.
  void _countDone(_Run run, {required bool failed}) {
    run.done++;
    if (failed) run.failed++;
    _apply(() {});
    if (run.finished && identical(_run, run)) _runFinished(run);
  }

  Future<void> _execute(UnitRequest r, _Run run, int seq) async {
    final written = await _write(r);
    if (written.result.failed) {
      _logWriteFailure(r, written);
      _deferred.remove(r.id);
      _setUnit(
        r.id,
        (u) => requestFailed(u, r, written.result, code: written.code),
      );
      _countDone(run, failed: true);
      return;
    }
    _setUnit(r.id, (u) => requestSucceeded(u, r));
    if (!r.rereadLevels) {
      _countDone(run, failed: false);
      return;
    }
    // A mode switch is done when the levels of the new mode are read: until
    // then the unit holds the old mode's levels, and a presses wait for them.
    final read = await _readLevels(r.id, r.mode!);
    if (_readSeq[r.id] != seq) {
      // Another pick has come since: its own read decides.
      _countDone(run, failed: false);
      return;
    }
    if (read.failure != null) {
      _logReadFailure(r.id, read);
      _deferred.remove(r.id);
      _setUnit(
        r.id,
        (u) => u.withReadFailed(why: read.failure!, code: read.code),
      );
      _countDone(run, failed: true);
      return;
    }
    _setUnit(r.id, (u) => u.withLevels(light: read.light!, max: read.max!));
    _applyDeferred(r.id);
    _countDone(run, failed: false);
  }

  /// The presses that waited for [id]'s levels, applied to them and sent with
  /// the other presses of the moment.
  void _applyDeferred(String id) {
    final d = _deferred.remove(id);
    if (d == null || d.isEmpty) return;
    _setUnit(id, (u) => applyDeferred(u, d));
    final unit = _units.firstWhere((u) => u.id == id);
    if (d.touchesMax && unit.mode?.isUserMode == true) _pendingMax.add(id);
    if (d.touchesLight) _pendingLight.add(id);
    _dropPulledLight([unit]);
    if (_closing) {
      _flushPending();
    } else {
      _lightDebounce.run(_flushPending);
    }
  }

  void _runFinished(_Run run) {
    if (!mounted || _closing || run.failed > 0) return;
    // `Sent to 20 projectors` for a few seconds, then the standing note.
    setState(() => _showSent = true);
    _sentTimer = Timer(_sentFor, () {
      if (mounted && !_closing) setState(() => _showSent = false);
    });
  }

  /// Sends what the - / + presses have collected: one request per projector
  /// for its Max light output and Light output, Max first.
  void _flushPending() {
    _lightDebounce.cancel();
    _maxDebounce.cancel();
    final light = {..._pendingLight};
    final max = {..._pendingMax};
    _pendingLight.clear();
    _pendingMax.clear();
    _dispatch([
      for (final u in _units)
        if (u.ready && (light.contains(u.id) || max.contains(u.id)))
          levelsRequest(
            u,
            light: light.contains(u.id),
            max: max.contains(u.id),
          ),
    ]);
  }

  // What the controls do.

  Set<String> get _readyIds => {
    for (final u in _units)
      if (u.ready) u.id,
  };

  /// The projectors that wait for the levels of a new mode: a press is kept
  /// for them.
  Iterable<String> get _awaitingIds => [
    for (final u in _units)
      if (u.active && u.awaiting) u.id,
  ];

  DeferredPress _deferredOf(String id) =>
      _deferred.putIfAbsent(id, DeferredPress.new);

  void _pickMode(OperatingMode mode) {
    final active = activeUnits(_units);
    // The selected tile: nothing to do. Nor does the second click of the
    // double click that opened the dialog under the pointer.
    if (_openLock.locked || active.isEmpty || commonMode(_units) == mode) {
      return;
    }
    // A press still waiting belongs to the mode being left: it goes out
    // ahead of the switch and is saved there.
    _flushPending();
    final after = setMode(_units, mode);
    for (final u in active) {
      _readSeq[u.id] = (_readSeq[u.id] ?? 0) + 1;
    }
    setState(() => _units = after);
    _dispatch(
      requestsFor(
        after,
        {for (final u in active) u.id},
        modeRequest,
        awaiting: true,
      ),
    );
  }

  void _commitLight(double v) {
    // The slider's value replaces the presses still waiting; a raised Max
    // among them goes first, or the value is refused.
    _pendingLight.clear();
    _flushPending();
    for (final id in _awaitingIds) {
      _deferredOf(id).setLightTo(v);
    }
    final after = setLight(_units, v);
    setState(() => _units = after);
    _dispatch(requestsFor(after, _readyIds, lightRequest));
  }

  void _shiftLight(int steps) {
    for (final id in _awaitingIds) {
      _deferredOf(id).stepLight(steps);
    }
    final after = shiftLight(_units, steps);
    _pendingLight.addAll(changedIds(_units, after, (u) => u.light));
    setState(() => _units = after);
    _lightDebounce.run(_flushPending);
  }

  /// A Light output press still waiting holds the old, higher value of a
  /// projector whose Max was just lowered under it: drop it rather than send
  /// it after the lower ceiling.
  void _dropPulledLight(List<BrightnessUnit> after) {
    for (final u in after) {
      if (u.pulledDown) _pendingLight.remove(u.id);
    }
  }

  void _commitMax(double v) {
    _maxDebounce.cancel();
    _pendingMax.clear();
    for (final id in _awaitingIds) {
      _deferredOf(id).setMaxTo(v);
    }
    final after = setMax(_units, v);
    _dropPulledLight(after);
    setState(() => _units = after);
    _dispatch(requestsFor(after, _readyIds, maxRequest));
  }

  void _shiftMax(int steps) {
    for (final id in _awaitingIds) {
      _deferredOf(id).stepMax(steps);
    }
    final after = shiftMax(_units, steps);
    _pendingMax.addAll(changedIds(_units, after, (u) => u.max));
    _dropPulledLight(after);
    setState(() => _units = after);
    _maxDebounce.run(_flushPending);
  }

  /// A button that changes what it does when pressed (Retry failed goes,
  /// Show becomes Hide) ignores the second click of a double click.
  bool _pressAllowed() {
    if (_openLock.locked || _pressLock.locked) return false;
    _pressLock.lock();
    return true;
  }

  void _retryFailed() {
    // The button stays while it has the focus during a send (so the key does
    // not fall on a control that writes): a press then does nothing.
    if (_sending || !_pressAllowed()) return;
    final readIds = retryReadIds(_units);
    final requests = [
      for (final id in retryWriteIds(_units)) ?_lastRequest[id],
    ];
    if (readIds.isNotEmpty) _readAll(readIds);
    // Each unit's request as it was asked: a shift is not applied twice.
    _dispatch(requests, repeat: true);
  }

  void _toggleList() {
    if (!_pressAllowed()) return;
    setState(() => _listOpen = !_listOpen);
    if (!_listOpen) return;
    // The body scrolls so the card sits one body padding under the top (its
    // border and corners show), as far as the scroll goes; the frame stays.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final card = _listKey.currentContext?.findRenderObject();
      final scrollable = _listKey.currentContext == null
          ? null
          : Scrollable.maybeOf(_listKey.currentContext!);
      final body = scrollable?.context.findRenderObject();
      if (!mounted || card is! RenderBox || body is! RenderBox) return;
      final position = scrollable!.position;
      final cardTop = card.localToGlobal(Offset.zero).dy;
      final bodyTop = body.localToGlobal(Offset.zero).dy;
      position.jumpTo(
        (position.pixels + cardTop - bodyTop - _bodyPadding.top).clamp(
          position.minScrollExtent,
          position.maxScrollExtent,
        ),
      );
    });
  }

  // Footer.

  ({String text, FooterTone tone}) get _footer {
    if (_reading) {
      return (
        text: readingText(_readDone, _readTotal),
        tone: FooterTone.working,
      );
    }
    final run = _run;
    if (run != null && !run.finished) {
      return (
        text: runSummaryText(
          total: run.total,
          failed: run.failed,
          done: run.done,
          running: true,
        ),
        tone: FooterTone.working,
      );
    }
    if (run != null && (run.failed > 0 || _showSent)) {
      return (
        text: runSummaryText(
          total: run.total,
          failed: run.failed,
          done: run.done,
          running: false,
        ),
        tone: run.failed > 0 ? FooterTone.failed : FooterTone.done,
      );
    }
    final failed = _failedCount;
    if (failed > 0) {
      final readFailed = _units
          .where((u) => u.skip == null && u.read == UnitReadState.failed)
          .length;
      return (
        // Every projector that is not skipped counts, not the ones retried.
        text: run == null && readFailed == failed
            ? readSummaryText(
                _units.where((u) => u.skip == null).length,
                failed,
              )
            : '${projectorsText(failed)} failed',
        tone: FooterTone.failed,
      );
    }
    // Every projector skipped: nothing can go out, so no promise that it does.
    if (_units.every((u) => u.skip != null)) {
      return (text: nothingToSendText(_units), tone: FooterTone.note);
    }
    return (
      text: 'Changes are sent to the projectors right away',
      tone: FooterTone.note,
    );
  }

  int get _failedCount =>
      _units.where((u) => u.skip == null && u.failed).length;

  bool get _canRetry =>
      !_reading && (_run == null || _run!.finished) && retryCount(_units) > 0;

  /// Reading or writing: Retry failed is not offered, not pressed.
  bool get _sending => _reading || (_run != null && !_run!.finished);

  @override
  Widget build(BuildContext context) {
    final units = _units;
    final active = activeUnits(units);
    final counts = modeCounts(units);
    final light = lightSpread(units);
    final maxOpen = maxUnlocked(units);
    final maxLevels = maxSpread(units);
    final lightMixed = light != null && light.mixed;
    final maxMixed = maxOpen && maxLevels != null && maxLevels.mixed;
    final footer = _footer;
    final lockedMax = commonMode(units)?.fixedMaxLightOutput;

    return Dialog(
      clipBehavior: Clip.antiAlias,
      // The frame is one height in every state; a window too short for it
      // takes what it has and the body scrolls.
      child: SizedBox(
        width: multiBrightnessDialogWidth,
        height: MultiBrightnessDialog.height,
        child: Focus(
          focusNode: _dialogFocus,
          key: const ValueKey('brightness-dialog-focus'),
          // Holds the focus when Retry failed goes away: no stop of its own.
          skipTraversal: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DialogTitleBar(
                icon: Icons.brightness_6_outlined,
                title: 'Brightness Control',
                subtitle: multiTitleSubtitle(units),
                plainSubtitle: true,
              ),
              Expanded(
                child: DialogScrollBody(
                  padding: _bodyPadding,
                  // A control that takes keyboard focus must not end under
                  // the fade or with its ring clipped by the viewport.
                  child: FocusClearOfFade(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 16,
                      children: [
                        OperatingModeCard(
                          selected: commonMode(units),
                          loading: _loading,
                          subtitle: _loading ? null : modeHeading(units),
                          partial: counts,
                          // No projector to set: the tiles are built disabled.
                          onSelected: active.isEmpty ? null : _pickMode,
                          tooltipOf: (m) => counts[m] == active.length
                              ? null
                              : setModeTooltip(m, active.length),
                        ),
                        PercentSlider(
                          icon: Icons.wb_sunny_outlined,
                          title: 'Light output',
                          subtitle: lightSubtitle(units),
                          value: light?.min ?? lightMaxPercent,
                          cap: sharedCap(units),
                          loading: _loading,
                          locked: active.isEmpty,
                          lockLabel: 'Unavailable',
                          mixed: lightMixed ? light : null,
                          valueSlotWidth: 100,
                          valueSlotKey: const ValueKey('value-slot-0'),
                          canDecrease: canStepLightDown(units),
                          canIncrease: canStepLightUp(units),
                          decreaseTooltip: lightMixed
                              ? 'Decrease each by 0.1%'
                              : 'Decrease by 0.1%',
                          increaseTooltip: lightMixed
                              ? 'Increase each by 0.1%'
                              : 'Increase by 0.1%',
                          onCommit: _commitLight,
                          onShift: _shiftLight,
                        ),
                        PercentSlider(
                          icon: Icons.vertical_align_top,
                          title: 'Max light output',
                          subtitle: _loading ? '' : maxSubtitle(units),
                          value: maxOpen
                              ? maxLevels?.min ?? lightMaxPercent
                              : lockedMax ?? lightMaxPercent,
                          loading: _loading,
                          locked: !maxOpen,
                          lockLabel: active.isEmpty
                              ? 'Unavailable'
                              : 'User modes',
                          mixed: maxMixed ? maxLevels : null,
                          valueSlotWidth: 100,
                          valueSlotKey: const ValueKey('value-slot-1'),
                          canDecrease: canStepMaxDown(units),
                          canIncrease: canStepMaxUp(units),
                          decreaseTooltip: maxMixed
                              ? 'Decrease each by 0.1%'
                              : 'Decrease by 0.1%',
                          increaseTooltip: maxMixed
                              ? 'Increase each by 0.1%'
                              : 'Increase by 0.1%',
                          onCommit: _commitMax,
                          onShift: _shiftMax,
                        ),
                        KeyedSubtree(
                          key: _listKey,
                          child: ProjectorsCard(
                            units: units,
                            open: _listOpen,
                            onToggle: _toggleList,
                            loading: _loading,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              DialogFooter(
                minHeight: DialogFooter.heightWithButton,
                message: SentRightAwayNote(
                  text: footer.text,
                  tone: footer.tone,
                ),
                actions: [
                  // Always in place: Retry failed appears without moving the
                  // line beside it.
                  RetrySlot(
                    label: 'Retry failed',
                    visible: _canRetry,
                    sending: _sending,
                    onPressed: _retryFailed,
                    fallbackFocus: _dialogFocus,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
