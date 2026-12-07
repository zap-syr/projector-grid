import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../domain/easynt_add_rules.dart' show runLimited;
import '../../../domain/log_event.dart';
import '../../../domain/multi_brightness.dart';
import '../../../domain/operating_mode.dart';
import '../../../domain/projector_node.dart';
import '../../providers/event_log_provider.dart';
import '../../providers/protocol_service_provider.dart';
import '../common/concurrency_gate.dart';
import '../common/debouncer.dart';
import '../common/dialog_parts.dart';
import '../common/projector_settings_client.dart';
import '../common/serial_queue.dart';
import '../dialog_title_bar.dart';
import '../network_setup/press_lock.dart';
import 'brightness_parts.dart';
import 'multi_brightness_parts.dart';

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
  final _lightDebounce = Debouncer();
  final _maxDebounce = Debouncer();
  final _pendingLight = <String>{};
  final _pendingMax = <String>{};

  // Bumped on every mode pick, so a read for a mode already left does not
  // overwrite the levels of the current one.
  final _readSeq = <String, int>{};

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

  static const _sentFor = Duration(seconds: 4);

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
    _lightDebounce.flush();
    _maxDebounce.flush();
    _sentTimer?.cancel();
    _openLock.dispose();
    _pressLock.dispose();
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
    await runLimited<void>([
      for (final id in ids)
        () => _queues[id]!.run(() async {
          await _readUnit(id);
          _apply(() => _readDone++);
        }),
    ], multiBrightnessConcurrency);
    if (!mounted || _closing) return;
    setState(() {
      _loading = false;
      _reading = false;
    });
  }

  Future<void> _readUnit(String id) async {
    final client = _clients[id]!;
    final modeRaw = await _onWire(() => client.readValue('OPEI1'));
    if (!mounted) return;
    if (modeRaw == null) {
      _setUnit(id, (u) => u.withReadFailed());
      return;
    }
    final mode = OperatingMode.fromProtocol(modeRaw);
    final levels = await _readLevels(id, mode);
    if (!mounted) return;
    if (levels == null) {
      _setUnit(id, (u) => u.withReadFailed());
      return;
    }
    _setUnit(
      id,
      (u) => u.withRead(mode: mode, light: levels.light, max: levels.max),
    );
  }

  /// The levels [mode] holds: each mode keeps its own Light output, and a
  /// User mode its own Max light output too. Null when a read got no answer.
  Future<({double light, double max})?> _readLevels(
    String id,
    OperatingMode mode,
  ) async {
    final client = _clients[id]!;
    final fixedMax = mode.fixedMaxLightOutput;
    final (lopi2, lopi3) = await (
      _onWire(() => client.readInt('LOPI2')),
      fixedMax == null
          ? _onWire(() => client.readInt('LOPI3'))
          : Future<int?>.value(),
    ).wait;
    if (lopi2 == null || (fixedMax == null && lopi3 == null)) return null;
    return (
      light: percentOfProtocol(lopi2)
          .clamp(lightMinPercent, lightMaxPercent)
          .toDouble(),
      max:
          fixedMax ??
          percentOfProtocol(lopi3!)
              .clamp(lightMinPercent, lightMaxPercent)
              .toDouble(),
    );
  }

  /// After a mode write went through: the new mode's levels, unless another
  /// pick has come since.
  Future<void> _rereadLevels(UnitRequest r, int seq) async {
    final mode = r.mode!;
    final levels = await _readLevels(r.id, mode);
    if (levels == null || _readSeq[r.id] != seq) return;
    _setUnit(
      r.id,
      (u) => u.copyWith(
        light: levels.light,
        max: levels.max,
        confirmedLight: levels.light,
        confirmedMax: levels.max,
      ),
    );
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

  Future<void> _execute(UnitRequest r, _Run run, int seq) async {
    final client = _clients[r.id]!;
    var result = UnitResult.sent;
    for (final cmd in r.commands) {
      result = classifyWriteReply(
        await _onWire(() => client.writeRawWithCode(cmd)),
      );
      if (result.failed) break;
    }
    final node = _nodes[r.id]!;
    if (result.failed) {
      // Also when the dialog is gone: the log is where it is told.
      _log.log(
        LogEvent(
          severity: LogSeverity.warning,
          type: LogEventType.command,
          message: failureLogText(r, result),
          projectorIp: node.ipAddress,
          projectorName: node.name,
          nodeId: node.id,
          groupKind: brightnessFailedKind,
          groupDetail: '${r.description}, ${result.reason}',
        ),
      );
    }
    run.done++;
    if (result.failed) run.failed++;
    _apply(() {
      _units = [
        for (final u in _units)
          u.id != r.id
              ? u
              : result.failed
              ? requestFailed(u, r, result)
              : requestSucceeded(u, r),
      ];
    });
    if (run.finished && identical(_run, run)) _runFinished(run);
    if (!result.failed && r.rereadLevels) await _rereadLevels(r, seq);
  }

  void _runFinished(_Run run) {
    if (!mounted || _closing || run.failed > 0) return;
    // `Sent to 20 projectors` for a few seconds, then the standing note.
    setState(() => _showSent = true);
    _sentTimer = Timer(_sentFor, () {
      if (mounted && !_closing) setState(() => _showSent = false);
    });
  }

  // What the controls do.

  Set<String> get _activeIds => {for (final u in activeUnits(_units)) u.id};

  void _pickMode(OperatingMode mode) {
    final active = activeUnits(_units);
    // The selected tile: nothing to do. Nor does the second click of the
    // double click that opened the dialog under the pointer.
    if (_openLock.locked || active.isEmpty || commonMode(_units) == mode) {
      return;
    }
    // A press still waiting belongs to the mode being left: it goes out
    // ahead of the switch and is saved there.
    _lightDebounce.flush();
    _maxDebounce.flush();
    final after = setMode(_units, mode);
    for (final u in active) {
      _readSeq[u.id] = (_readSeq[u.id] ?? 0) + 1;
    }
    setState(() => _units = after);
    _dispatch(requestsFor(after, _activeIds, modeRequest));
  }

  void _commitLight(double v) {
    _lightDebounce.cancel();
    _pendingLight.clear();
    final after = setLight(_units, v);
    setState(() => _units = after);
    _dispatch(requestsFor(after, _activeIds, lightRequest));
  }

  void _shiftLight(int steps) {
    final after = shiftLight(_units, steps);
    _pendingLight.addAll(changedIds(_units, after, (u) => u.light));
    setState(() => _units = after);
    _lightDebounce.run(_flushLight);
  }

  void _flushLight() {
    final ids = {..._pendingLight};
    _pendingLight.clear();
    _dispatch(requestsFor(_units, ids, lightRequest));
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
    final after = setMax(_units, v);
    _dropPulledLight(after);
    setState(() => _units = after);
    _dispatch(requestsFor(after, _activeIds, maxRequest));
  }

  void _shiftMax(int steps) {
    final after = shiftMax(_units, steps);
    _pendingMax.addAll(changedIds(_units, after, (u) => u.max));
    _dropPulledLight(after);
    setState(() => _units = after);
    _maxDebounce.run(_flushMax);
  }

  void _flushMax() {
    final ids = {..._pendingMax};
    _pendingMax.clear();
    _dispatch(requestsFor(_units, ids, maxRequest));
  }

  /// A button that changes what it does when pressed (Retry failed goes,
  /// Show becomes Hide) ignores the second click of a double click.
  bool _pressAllowed() {
    if (_openLock.locked || _pressLock.locked) return false;
    _pressLock.lock();
    return true;
  }

  void _retryFailed() {
    if (!_pressAllowed()) return;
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
    // The body scrolls so the card's header is at the top; the frame stays.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final context = _listKey.currentContext;
      if (mounted && context != null) {
        Scrollable.ensureVisible(context, alignment: 0);
      }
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
      final readFailed = retryReadIds(_units).length;
      return (
        text: run == null && readFailed == failed
            ? readSummaryText(_readTotal, failed)
            : '${projectorsText(failed)} failed',
        tone: FooterTone.failed,
      );
    }
    return (
      text: 'Changes are sent to the projectors right away',
      tone: FooterTone.note,
    );
  }

  int get _failedCount =>
      _units.where((u) => u.skip == null && u.failed).length;

  bool get _canRetry =>
      !_reading && (_run == null || _run!.finished) && _failedCount > 0;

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
        width: 560,
        height: MultiBrightnessDialog.height,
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
                padding: const EdgeInsets.fromLTRB(24, 20, 24, 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 16,
                  children: [
                    OperatingModeCard(
                      selected: commonMode(units),
                      loading: _loading,
                      subtitle: _loading ? null : modeHeading(units),
                      partial: counts,
                      onSelected: _pickMode,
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
                      lockLabel: active.isEmpty ? 'Unavailable' : 'User modes',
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
            DialogFooter(
              minHeight: DialogFooter.heightWithButton,
              message: MultiFooterNote(text: footer.text, tone: footer.tone),
              actions: [
                // Always in place: Retry failed appears without moving the
                // line beside it.
                ExcludeFocus(
                  excluding: !_canRetry,
                  child: Visibility(
                    visible: _canRetry,
                    maintainSize: true,
                    maintainAnimation: true,
                    maintainState: true,
                    child: TextButton(
                      onPressed: _retryFailed,
                      child: const Text('Retry failed'),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
