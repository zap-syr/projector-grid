import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/multi_brightness.dart'
    show DeferredPress, applyDeferredLevels;
import '../../domain/operating_mode.dart';
import '../../domain/projector_node.dart';
import '../providers/protocol_service_provider.dart';
import 'brightness/brightness_parts.dart';
import 'command_failure_notice.dart';
import 'common/debouncer.dart';
import 'common/dialog_parts.dart';
import 'common/projector_settings_client.dart';
import 'dialog_title_bar.dart';

class BrightnessControlDialog extends ConsumerStatefulWidget {
  final ProjectorNode node;

  const BrightnessControlDialog({super.key, required this.node});

  @override
  ConsumerState<BrightnessControlDialog> createState() =>
      _BrightnessControlDialogState();
}

class _BrightnessControlDialogState
    extends ConsumerState<BrightnessControlDialog> {
  late final _client = ProjectorSettingsClient(
    service: ref.read(protocolServiceProvider),
    node: widget.node,
    onFailure: (cmd) {
      if (mounted) notifyCommandFailure(context, cmd);
    },
  );

  // One per value, so a burst of - / + presses becomes one write each.
  final _lightDebounce = Debouncer();
  final _maxDebounce = Debouncer();

  // Every write goes through one queue. Each command is its own TCP
  // connection, so without it a press made in the mode being left could
  // land after the switch, or two quick switches could swap on the wire.
  Future<void> _queue = Future.value();

  // Bumped on every mode switch, so a read for a mode the user has already
  // left doesn't overwrite the values of the current one.
  int _readSeq = 0;

  bool _loading = true;
  OperatingMode _mode = OperatingMode.normal;
  double _lightOutput = 100.0; // percentage 8 to 100
  double _maxLightOutput = 100.0; // percentage 8 to 100

  // True from a mode pick until the new mode's levels are read: the values
  // shown are the old mode's, so a press is kept in [_deferred] and applied
  // to the levels read (as the dialog for several projectors does).
  bool _awaiting = false;
  DeferredPress _deferred = DeferredPress();

  @override
  void initState() {
    super.initState();
    _loadValues();
  }

  @override
  void dispose() {
    // Flush, not cancel: the last press before the cross still reaches the
    // projector. Max first: a Light output above a raise still waiting is
    // refused.
    _maxDebounce.flush();
    _lightDebounce.flush();
    super.dispose();
  }

  Future<void> _loadValues() async {
    final modeRaw = await _client.readValue('OPEI1');
    if (!mounted) return;
    if (modeRaw != null) _mode = OperatingMode.fromProtocol(modeRaw);
    await _readLevels(_mode, _readSeq);
    if (mounted) setState(() => _loading = false);
  }

  /// Reads the values [mode] holds: each mode keeps its own Light output,
  /// and a User mode its own Max light output too. [seq] is [_readSeq] when
  /// the read was asked for.
  Future<void> _readLevels(OperatingMode mode, int seq) async {
    final fixedMax = mode.fixedMaxLightOutput;
    int? lopi2;
    int? lopi3;
    try {
      (lopi2, lopi3) = await (
        _client.readInt('LOPI2'),
        fixedMax == null ? _client.readInt('LOPI3') : Future<int?>.value(),
      ).wait;
    } catch (e, stack) {
      // A call that throws (the worker isolate restarted) must not leave the
      // dialog waiting for levels for ever, nor kill the write queue: it is
      // reported, the wait ends and the presses kept go out as for no reply.
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: e,
          stack: stack,
          library: 'brightness control',
          context: ErrorDescription('while reading the levels of $mode'),
        ),
      );
      if (seq == _readSeq) _applyDeferred(mode, levelsRead: false);
      return;
    }
    if (seq != _readSeq) return;
    void take() {
      if (lopi2 != null) {
        _lightOutput = percentOfProtocol(lopi2)
            .clamp(lightMinPercent, lightMaxPercent);
      }
      if (fixedMax != null) {
        _maxLightOutput = fixedMax;
      } else if (lopi3 != null) {
        _maxLightOutput = percentOfProtocol(lopi3)
            .clamp(lightMinPercent, lightMaxPercent);
      }
    }

    // Also after the dialog was closed: a press kept for these levels still
    // has to reach the projector.
    if (mounted) {
      setState(take);
    } else {
      take();
    }
    _applyDeferred(
      mode,
      levelsRead: lopi2 != null && (fixedMax != null || lopi3 != null),
    );
  }

  /// The presses made while the levels of [mode] were being read, applied to
  /// the levels read and sent (Max first).
  void _applyDeferred(OperatingMode mode, {required bool levelsRead}) {
    _awaiting = false;
    final d = _deferred;
    _deferred = DeferredPress();
    if (d.isEmpty) return;
    // Without a read the values shown already include the presses (they were
    // shown as they were made): applied again they would count twice.
    final shownLevels = (light: _lightOutput, max: _maxLightOutput);
    final after = levelsRead
        ? applyDeferredLevels(shownLevels, d, mode: mode)
        : shownLevels;
    void take() {
      _lightOutput = after.light;
      _maxLightOutput = after.max;
    }

    if (mounted) {
      setState(take);
    } else {
      take();
    }
    // A closed dialog sends at once: there is no later flush.
    void send() {
      if (d.touchesMax && mode.isUserMode) {
        _maxDebounce.run(() => _sendMaxLightOutput(after.max));
      }
      if (d.touchesLight) {
        _lightDebounce.run(() => _sendLightOutput(after.light));
      }
    }

    send();
    if (!mounted) {
      _maxDebounce.flush();
      _lightDebounce.flush();
    }
  }

  Future<void> _enqueue(Future<void> Function() op) =>
      _queue = _queue.then((_) => op());

  Future<void> _sendLightOutput(double pct) {
    // A raise of Max still waiting goes first, or this value is refused.
    _maxDebounce.flush();
    return _enqueue(() => _client.writeInt('LOPI2', protocolOfPercent(pct)));
  }

  Future<void> _sendMaxLightOutput(double pct) =>
      _enqueue(() => _client.writeInt('LOPI3', protocolOfPercent(pct)));

  void _selectMode(OperatingMode m) {
    final seq = ++_readSeq;
    // A press still waiting belongs to the mode being left: it goes out
    // ahead of the switch and is saved there. Max first.
    _maxDebounce.flush();
    _lightDebounce.flush();
    // A press kept for the levels of a mode left before they came is dropped:
    // it never went out and those levels are no longer read.
    _deferred = DeferredPress();
    _awaiting = true;
    setState(() {
      _mode = m;
      final fixedMax = m.fixedMaxLightOutput;
      if (fixedMax != null) _maxLightOutput = fixedMax;
    });
    _enqueue(() => _client.writeRaw('VXX:OPEI1=${m.protocolValue}'));
    // The projector reports the new mode's values as soon as it has
    // acknowledged OPEI1 (checked on hardware), so no delay before reading.
    _enqueue(() => _readLevels(m, seq));
  }

  void _setLightOutput(double v) => setState(() => _lightOutput = v);

  void _setMaxLightOutput(double v) => setState(() {
    _maxLightOutput = v;
    // Keep light output within new ceiling. A Light output press still
    // waiting in the debounce holds the old, higher value: drop it rather
    // than send it after the lower ceiling.
    if (_lightOutput > v) {
      _lightOutput = v;
      _lightDebounce.cancel();
    }
  });

  int _tenthsBetween(double from, double to) =>
      ((to - from) / lightStepPercent).round();

  void _commitLight(double v) {
    if (_awaiting) {
      _deferred.setLightTo(v);
      _setLightOutput(v);
      return;
    }
    _lightDebounce.cancel();
    _setLightOutput(v);
    _sendLightOutput(v);
  }

  void _stepLight(double v) {
    if (_awaiting) {
      _deferred.stepLight(_tenthsBetween(_lightOutput, v));
      _setLightOutput(v);
      return;
    }
    _setLightOutput(v);
    _lightDebounce.run(() => _sendLightOutput(v));
  }

  void _commitMax(double v) {
    if (_awaiting) {
      _deferred.setMaxTo(v);
      setState(() => _maxLightOutput = v);
      return;
    }
    _maxDebounce.cancel();
    _setMaxLightOutput(v);
    _sendMaxLightOutput(v);
  }

  void _stepMax(double v) {
    if (_awaiting) {
      _deferred.stepMax(_tenthsBetween(_maxLightOutput, v));
      setState(() => _maxLightOutput = v);
      return;
    }
    _setMaxLightOutput(v);
    _maxDebounce.run(() => _sendMaxLightOutput(v));
  }

  @override
  Widget build(BuildContext context) {
    final isUserMode = _mode.isUserMode;
    // Light output can't go past Max light output: the projector refuses it
    // (ER402), also where the mode fixes Max (80% in Eco and Quiet).
    final lightCap = _maxLightOutput < lightMaxPercent ? _maxLightOutput : null;
    final lightSubtitle = lightCap == null
        ? 'Sent when you release the slider'
        : isUserMode
        ? 'Limited to ${formatPercent(lightCap)}% by Max light output'
        : 'Limited to ${formatPercent(lightCap)}% in ${_mode.label} mode';

    return Dialog(
      clipBehavior: Clip.antiAlias,
      // Maximum size, not a fixed one: the smallest window (800x600) leaves
      // about 720x550 inside the Dialog insets, so the body scrolls there.
      child: ConstrainedBox(
        // A cap, not a size: the column takes only what its cards need, so
        // the body scrolls only in a window too short for them.
        constraints: const BoxConstraints(maxWidth: 560, maxHeight: 640),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DialogTitleBar(
              icon: Icons.brightness_6_outlined,
              title: 'Brightness Control',
              projectorId: widget.node.id,
            ),
            Flexible(
              child: DialogScrollBody(
                padding: const EdgeInsets.fromLTRB(24, 20, 24, 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 16,
                  children: [
                    OperatingModeCard(
                      selected: _mode,
                      loading: _loading,
                      subtitle: 'User modes unlock Max light output',
                      onSelected: _selectMode,
                    ),
                    // A self-contained widget: it tracks its own value
                    // while the thumb is being dragged, so a drag only
                    // rebuilds this card instead of the whole dialog.
                    PercentSlider(
                      icon: Icons.wb_sunny_outlined,
                      title: 'Light output',
                      subtitle: lightSubtitle,
                      value: _lightOutput,
                      cap: lightCap,
                      loading: _loading,
                      onCommit: _commitLight,
                      onStep: _stepLight,
                    ),
                    PercentSlider(
                      icon: Icons.vertical_align_top,
                      title: 'Max light output',
                      subtitle: isUserMode
                          ? 'Ceiling for Light output in this User mode'
                          : lightCap != null
                          ? 'Fixed at ${formatPercent(lightCap)}% in '
                                '${_mode.label} mode'
                          : 'Only in User 1, 2 or 3 mode',
                      value: _maxLightOutput,
                      locked: !isUserMode,
                      loading: _loading,
                      onCommit: _commitMax,
                      onStep: _stepMax,
                    ),
                  ],
                ),
              ),
            ),
            DialogFooter(message: SentRightAwayNote(loading: _loading)),
          ],
        ),
      ),
    );
  }
}
