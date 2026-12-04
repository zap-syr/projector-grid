import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../core/services/easynt_service.dart';
import '../../../../../core/theme/app_theme.dart';
import '../../../domain/easynt_bulk_rules.dart';
import '../../../domain/easynt_configure_rules.dart';
import '../../../domain/easynt_device.dart';
import '../../../domain/easynt_table.dart';
import '../../../domain/log_event.dart';
import '../../providers/easynt_service_provider.dart';
import '../../providers/event_log_provider.dart';
import '../common/dialog_parts.dart';
import '../common/status_pill.dart';
import '../custom_tooltip.dart';
import '../dialog_title_bar.dart';
import 'activation_key_guard.dart';
import 'press_lock.dart';
import 'stable_size.dart';

/// What the result dialog is doing.
enum _Phase {
  /// SETs go out one unit at a time; the one in flight cannot be recalled.
  sending,

  /// Every SET is done; looking for the fresh replies of the applied units.
  verifying,

  /// Nothing is running: the rows are final.
  done,
}

/// The result of a bulk Configure: sends the SETs one unit at a time, then
/// looks for the units' fresh replies once, and shows each unit's outcome.
/// It starts working as soon as it opens (the form it came from was the
/// confirmation) and cannot be closed until it has finished.
class EasyntBulkResultDialog extends ConsumerStatefulWidget {
  const EasyntBulkResultDialog({
    super.key,
    required this.jobs,
    required this.interfaceAddress,
  });

  final List<EasyntBulkJob> jobs;

  /// The address of the interface the units were found on; every SET and the
  /// check go out through it.
  final String interfaceAddress;

  /// Opens the dialog. The barrier stays dismissible so Escape keeps working
  /// once a mouse click moved focus off the dialog; the dialog decides what a
  /// pop request means.
  static Future<EasyntBulkResult?> show(
    BuildContext context, {
    required List<EasyntBulkJob> jobs,
    required String interfaceAddress,
  }) => showDialog<EasyntBulkResult>(
    context: context,
    builder: (_) =>
        EasyntBulkResultDialog(jobs: jobs, interfaceAddress: interfaceAddress),
  );

  @override
  ConsumerState<EasyntBulkResultDialog> createState() =>
      _EasyntBulkResultDialogState();
}

class _EasyntBulkResultDialogState
    extends ConsumerState<EasyntBulkResultDialog> {
  /// The unit misses discovery for a few seconds after a write, so the check
  /// asks again a few times before giving up.
  static const _verifyRounds = 4;
  static const _verifyWait = Duration(seconds: 3);

  // A unit with nothing to change is finished from the start: no SET goes to
  // it, but its row says what became of the unit the user ticked.
  late List<EasyntRowState> _rows = [
    for (final job in widget.jobs)
      job.noChange
          ? const EasyntRowState.noChange()
          : const EasyntRowState.waiting(),
  ];

  /// Where Enter lands once the run has ended.
  final _doneFocus = FocusNode();

  /// Keeps a key held since before the run from pressing Done or Retry failed.
  final _keyGuard = ActivationKeyGuard();

  var _phase = _Phase.sending;

  /// Which unit of this run is in flight (1-based) and how many the run has;
  /// a retry runs fewer than the dialog lists.
  var _position = 0;
  var _runSize = 0;

  /// Stop was pressed: while sending, the units after the one in flight are
  /// not sent; while verifying, the check ends after the round in progress.
  var _stopRequested = false;

  /// Locked for the double-click interval after Stop or Retry failed was
  /// pressed: the button changes what it does on the first click.
  final _pressLock = PressLock();

  /// Locked for the double-click interval after the dialog opened: the second
  /// click of a double click on Configure N lands here, on the barrier or on
  /// Stop, and must not act.
  final _openLock = PressLock(locked: true);

  /// Rows that at any attempt of this dialog may have changed the unit (or
  /// found it with an account): the last attempt alone can hide it.
  final _touched = <int>{};

  StreamSubscription<EasyntDevice>? _roundSub;
  Completer<void>? _round;

  /// An error no SET is known to end in, held until the run has finished so
  /// the rows are all settled, then handed to the app's error handler.
  Object? _unexpected;
  StackTrace? _unexpectedStack;

  @override
  void initState() {
    super.initState();
    _keyGuard
      ..attach()
      ..record();
    // After the first frame: the run changes state from its first line, which
    // a build in progress does not allow.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        unawaited(
          _run([
            for (var i = 0; i < widget.jobs.length; i++)
              if (!widget.jobs[i].noChange) i,
          ]),
        );
      }
    });
  }

  @override
  void dispose() {
    _keyGuard.detach();
    _doneFocus.dispose();
    _openLock.dispose();
    _pressLock.dispose();
    _roundSub?.cancel();
    final round = _round;
    if (round != null && !round.isCompleted) round.complete();
    super.dispose();
  }

  bool get _running => _phase != _Phase.done;

  /// Closing was asked during the check: it ends and the dialog pops with the
  /// rows as they stand, so a unit not seen yet is Not confirmed and the list
  /// behind is scanned again.
  var _closeWhenDone = false;

  /// A SET cannot be recalled and its answer is seconds away, so closing waits
  /// for it. The check only looks, so closing ends it.
  bool get _canClose => _phase != _Phase.sending;

  void _close() {
    if (!_canClose) return;
    if (_phase == _Phase.verifying) {
      _closeWhenDone = true;
      setState(() => _stopRequested = true);
      _endRound();
      return;
    }
    Navigator.of(context).pop(easyntBulkResultOf(_rows, touched: _touched));
  }

  /// Ends the discovery round in progress with what it has seen; no further
  /// round starts once [_stopRequested] is set.
  void _endRound() {
    final round = _round;
    if (round != null && !round.isCompleted) {
      round.complete();
      _roundSub?.cancel();
    }
  }

  /// Escape or a click on the barrier.
  void _onPopRequest() {
    if (_openLock.locked) return;
    _close();
  }

  void _stop() {
    if (_openLock.locked || _pressLock.locked) return;
    // Once asked while sending, the button waits for the check.
    if (_phase == _Phase.done || (_phase == _Phase.sending && _stopRequested)) {
      return;
    }
    _pressLock.lock();
    setState(() {
      _stopRequested = true;
      // The SET in flight may take seconds to answer; the units after it are
      // already known not to be sent, so the rows say so now.
      if (_phase == _Phase.sending) {
        _rows = [
          for (final row in _rows)
            row.stage == EasyntRowStage.waiting
                ? const EasyntRowState.notSent()
                : row,
        ];
      }
    });
    // A check in progress ends now with what it has seen.
    if (_phase == _Phase.verifying) _endRound();
  }

  void _retry() {
    if (_phase != _Phase.done || _pressLock.locked) return;
    final indices = [
      for (var i = 0; i < _rows.length; i++)
        if (easyntRowRetryable(_rows[i])) i,
    ];
    if (indices.isEmpty) return;
    _pressLock.lock();
    unawaited(_run(indices));
  }

  void _setRow(int i, EasyntRowState row) {
    if (row.maybeChanged || row.outcome == EasyntRowOutcome.hasAccountNow) {
      _touched.add(i);
    }
    setState(() => _rows = [..._rows]..[i] = row);
    if (row.finished) _log(widget.jobs[i], row);
  }

  /// One entry per unit outcome: which unit, what was asked for and how it
  /// ended. The login and password never reach it.
  void _log(EasyntBulkJob job, EasyntRowState row) {
    final outcome = row.outcome!;
    if (outcome == EasyntRowOutcome.notSent) return;
    final severity = switch (outcome) {
      EasyntRowOutcome.configured => LogSeverity.success,
      EasyntRowOutcome.notConfirmed ||
      EasyntRowOutcome.responseTimeout ||
      EasyntRowOutcome.hasAccountNow => LogSeverity.warning,
      _ => LogSeverity.error,
    };
    ref
        .read(eventLogProvider.notifier)
        .log(
          LogEvent(
            severity: severity,
            type: LogEventType.command,
            message: easyntConfigureLogText(
              device: job.device,
              newName: job.newName,
              accountSent: job.accountSent,
              wasSetUp: job.wasSetUp,
              result: easyntRowLogResult(row),
            ),
            projectorIp: job.device.ipAddress,
            projectorName: job.device.model,
          ),
        );
  }

  /// Sends the SET of each of [indices] in turn, never two at once (reset
  /// units can share one IP, and an answer is matched by IP), then looks once
  /// for the applied units' fresh replies.
  Future<void> _run(List<int> allIndices) async {
    final service = ref.read(easyntServiceProvider);
    final checkFirst = [
      for (final i in allIndices)
        if (easyntRetryFirst(_rows[i]) == EasyntRetryFirst.check) i,
    ];
    final before = {for (final i in checkFirst) i: _rows[i]};
    setState(() {
      _phase = _Phase.sending;
      _stopRequested = false;
      _runSize = allIndices.length;
      _position = 0;
      _rows = [..._rows];
      for (final i in allIndices) {
        _rows[i] = const EasyntRowState.waiting();
      }
    });
    // A unit that may already have the change is looked for before anything
    // is written; only a reply that shows it was not applied lets its SET go.
    final needSet = await _precheck(checkFirst, before);
    if (!mounted) return;
    final indices = [
      for (final i in allIndices)
        if (!checkFirst.contains(i) || needSet.contains(i)) i,
    ];
    setState(() {
      _phase = _Phase.sending;
      _runSize = indices.length;
    });
    final applied = <int>[];
    for (var k = 0; k < indices.length; k++) {
      final i = indices[k];
      if (_stopRequested) {
        // The rest of the run stays untouched.
        for (final rest in indices.skip(k)) {
          _setRow(rest, const EasyntRowState.notSent());
        }
        break;
      }
      final job = widget.jobs[i];
      setState(() => _position = k + 1);
      _setRow(i, const EasyntRowState.sending());
      final EasyntRowState row;
      try {
        final attempt = await service.set(
          interfaceAddress: widget.interfaceAddress,
          mac: job.device.mac,
          currentAccount: job.currentAccount,
          newAccount: job.newAccount,
          newName: job.newName,
        );
        row = easyntRowAfterSet(job, attempt);
      } catch (e, stack) {
        // A SET is known to end in these three; anything else is a bug the
        // dialog survives (the run goes on) but the app's error handler must
        // still record.
        if (e is! SocketException &&
            e is! UnsupportedError &&
            e is! ArgumentError) {
          _unexpected ??= e;
          _unexpectedStack ??= stack;
        }
        if (!mounted) return;
        _setRow(i, easyntRowAfterThrow(e));
        continue;
      }
      if (!mounted) return;
      _setRow(i, row);
      if (row.stage == EasyntRowStage.checking) applied.add(i);
    }
    await _verify(applied);
    if (!mounted) return;
    // The slot that held Stop now holds Retry failed: the second click of a
    // double click on Stop must not land on it.
    _pressLock.lock();
    // The Enter that pressed Configure N may still be down (and repeating):
    // it must not press the Done that takes the focus now, closing the result
    // before it was read.
    _keyGuard.record();
    setState(() => _phase = _Phase.done);
    // Done is disabled until now and cannot take focus before the rebuild.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _doneFocus.requestFocus();
    });
    if (_closeWhenDone) {
      _closeWhenDone = false;
      Navigator.of(context).pop(easyntBulkResultOf(_rows, touched: _touched));
    }
    final unexpected = _unexpected;
    if (unexpected != null) {
      final stack = _unexpectedStack!;
      _unexpected = null;
      _unexpectedStack = null;
      Error.throwWithStackTrace(unexpected, stack);
    }
  }

  /// The check before a retry: each of [checkFirst] is looked for, and its
  /// row is settled by [easyntRetryVerdict]. Returns the rows whose SET has to
  /// go out again. A Stop pressed here also keeps the SETs back.
  Future<Set<int>> _precheck(
    List<int> checkFirst,
    Map<int, EasyntRowState> before,
  ) async {
    final needSet = <int>{};
    if (checkFirst.isEmpty) return needSet;
    setState(() {
      _phase = _Phase.verifying;
      _rows = [..._rows];
      for (final i in checkFirst) {
        _rows[i] = const EasyntRowState.checking();
      }
    });
    void settle(int i, EasyntDevice? fresh) {
      final verdict = easyntRetryVerdict(
        widget.jobs[i],
        before[i]!,
        fresh,
        stopped: _stopRequested,
      );
      if (verdict.sendSet) {
        needSet.add(i);
        _setRow(i, const EasyntRowState.waiting());
      } else {
        _setRow(i, verdict.row!);
      }
    }

    await _lookFor(checkFirst, settle);
    return needSet;
  }

  /// One pass of up to [_verifyRounds] discovery rounds: the first reply of
  /// each applied unit is what its row gets, so nothing is claimed beyond
  /// what the unit shows. Ends early when every unit was seen.
  Future<void> _verify(List<int> applied) async {
    if (applied.isEmpty) return;
    setState(() {
      _phase = _Phase.verifying;
      // The next Stop is about the check, not the SETs.
      _stopRequested = false;
    });
    await _lookFor(
      applied,
      (i, fresh) => _setRow(
        i,
        easyntRowAfterCheck(widget.jobs[i], fresh, stopped: _stopRequested),
      ),
    );
  }

  /// Rounds of discovery until each of [indices] was seen, the rounds ran
  /// out or Stop was pressed. [settle] gets each unit with its first reply,
  /// and once with null for each unit that was never seen.
  Future<void> _lookFor(
    List<int> indices,
    void Function(int i, EasyntDevice? fresh) settle,
  ) async {
    final service = ref.read(easyntServiceProvider);
    final pending = {
      for (final i in indices) widget.jobs[i].device.mac.toUpperCase(): i,
    };
    for (var round = 0; round < _verifyRounds && pending.isNotEmpty; round++) {
      if (_stopRequested) break;
      await _findOnce(service, pending, settle);
      if (!mounted) return;
    }
    for (final i in pending.values) {
      settle(i, null);
    }
  }

  /// One discovery round: each unit of [pending] (by upper case MAC) that
  /// replies before the wait ends, or before Stop, gets [settle]d and leaves
  /// [pending]. Ends at once when [pending] is empty.
  Future<void> _findOnce(
    EasyntService service,
    Map<String, int> pending,
    void Function(int i, EasyntDevice? fresh) settle,
  ) async {
    final round = _round = Completer<void>();
    void finish() {
      if (!round.isCompleted) round.complete();
      _roundSub?.cancel();
    }

    _roundSub = service
        .discover(interfaceAddress: widget.interfaceAddress, wait: _verifyWait)
        .listen(
          (d) {
            if (!mounted) return;
            final i = pending.remove(d.mac.toUpperCase());
            if (i != null) settle(i, d);
            if (pending.isEmpty) finish();
          },
          onError: (Object _) => finish(),
          onDone: finish,
        );
    await round.future;
  }

  @override
  Widget build(BuildContext context) {
    final showName = widget.jobs.any((j) => j.newName != null);
    return Dialog(
      clipBehavior: Clip.antiAlias,
      backgroundColor: DialogSurfaces.of(context).body,
      child: LayoutBuilder(
        builder: (context, constraints) => SizedBox(
          key: const ValueKey('easynt-bulk-result-dialog'),
          // The frame of the review it follows (960 wide, the form's height),
          // so Configure N does not shrink or move the window; the Projector
          // column takes the extra width.
          width: math.min(960, constraints.maxWidth),
          height: math.min(780, constraints.maxHeight),
          // Escape and a click on the barrier end here, whatever has focus:
          // every such pop is held back and decided in [_onPopRequest]. The
          // title bar cross calls [_close] directly.
          child: PopScope(
            canPop: false,
            onPopInvokedWithResult: (didPop, _) {
              if (!didPop) _onPopRequest();
            },
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DialogTitleBar(
                  icon: Icons.tune,
                  title: 'Configure projectors',
                  onClose: _close,
                  closeEnabled: _canClose,
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(24, 20, 24, 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(child: _card(context, showName)),
                        const SizedBox(height: 14),
                        const _Note(),
                      ],
                    ),
                  ),
                ),
                _footer(context),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _card(BuildContext context, bool showName) {
    final cs = Theme.of(context).colorScheme;
    return DialogCard(
      key: const ValueKey('bulk-result-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _header(context),
          _TableRow(
            header: true,
            showName: showName,
            projector: const Text('Projector'),
            name: const Text('New name'),
            mac: const Text('MAC'),
            result: const Text('Result'),
          ),
          Expanded(
            child: ListView.builder(
              itemExtent: _rowHeight,
              itemCount: widget.jobs.length,
              itemBuilder: (context, i) => _jobRow(context, i, showName, cs),
            ),
          ),
        ],
      ),
    );
  }

  Widget _header(BuildContext context) {
    final t = AppText.of(context);
    final sc = AppStatusColors.of(context);
    final cs = Theme.of(context).colorScheme;
    // Units with nothing to change were never part of the run.
    final total = easyntBulkChangeCount(widget.jobs);
    final succeeded = easyntConfiguredCount(_rows);
    final retry = easyntRetryCount(_rows);
    final Widget icon;
    final String text;
    switch (_phase) {
      case _Phase.sending:
        icon = _spinner(cs.primary);
        text = _stopRequested
            ? 'Stopping after this projector'
            : 'Configuring ${math.max(_position, 1)} of $_runSize';
      case _Phase.verifying:
        icon = _spinner(cs.primary);
        text = 'Checking the projectors';
      case _Phase.done:
        icon = succeeded == total
            ? Icon(Icons.check, size: 18, color: sc.success)
            : Icon(Icons.warning_amber_rounded, size: 18, color: sc.warning);
        text = '$succeeded of $total succeeded';
    }
    return SizedBox(
      key: const ValueKey('bulk-result-header'),
      height: 52,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(
          children: [
            icon,
            const SizedBox(width: 10),
            Expanded(child: Text(text, style: t.cardTitle)),
            if (_phase == _Phase.done && retry > 0)
              Text(
                retry == 1 ? '1 needs a retry' : '$retry need a retry',
                style: t.description,
              ),
          ],
        ),
      ),
    );
  }

  /// In the 18 px box the status icons use, so the text keeps its place.
  Widget _spinner(Color color) => SizedBox.square(
    dimension: 18,
    child: Center(
      child: SizedBox.square(
        dimension: 16,
        child: CircularProgressIndicator(strokeWidth: 2, color: color),
      ),
    ),
  );

  Widget _jobRow(BuildContext context, int i, bool showName, ColorScheme cs) {
    final t = AppText.of(context);
    final job = widget.jobs[i];
    final row = _rows[i];
    // A unit with no change keeps the name it shows: nothing is waiting on it.
    final settled =
        row.outcome == EasyntRowOutcome.configured ||
        row.outcome == EasyntRowOutcome.noChange;
    final dim = t.body.copyWith(color: t.tertiary);
    return _TableRow(
      key: ValueKey('bulk-result-row-${job.device.mac}'),
      showName: showName,
      projector: _ProjectorCell(
        key: ValueKey('bulk-result-projector-${job.device.mac}'),
        device: job.device,
      ),
      // What the unit will be called, dim until its own reply says so.
      name: Text(
        row.fresh?.name ?? job.newName ?? job.device.name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: settled ? t.body : dim,
      ),
      mac: Text(
        formatMac(job.device.mac),
        maxLines: 1,
        style: t.mono.copyWith(color: t.tertiary),
      ),
      result: _Badge(
        key: ValueKey('bulk-result-badge-${job.device.mac}'),
        row: row,
      ),
    );
  }

  Widget _footer(BuildContext context) {
    final retry = easyntRetryCount(_rows);
    final Widget slot;
    if (_running) {
      // At the slot's right edge, next to Done, as Cancel sits in the other
      // dialogs; the slot keeps its width for Retry failed.
      slot = Align(
        alignment: Alignment.centerRight,
        child: TextButton(
          key: const ValueKey('bulk-stop'),
          onPressed: _phase == _Phase.sending && _stopRequested ? null : _stop,
          child: const Text('Stop'),
        ),
      );
    } else if (retry > 0) {
      slot = FilledButton.tonalIcon(
        key: const ValueKey('bulk-retry'),
        style: _noFade,
        onPressed: _retry,
        icon: const Icon(Icons.refresh, size: 18),
        label: Text('Retry failed ($retry)'),
      );
    } else {
      slot = const SizedBox.shrink();
    }
    return DialogFooter(
      minHeight: DialogFooter.heightWithButton,
      actions: [
        // Stop, Retry failed and nothing keep one width, so Done never moves.
        StableSize(
          widest: FilledButton.tonalIcon(
            onPressed: null,
            icon: const Icon(Icons.refresh, size: 18),
            label: const Text('Retry failed (999)'),
          ),
          child: ActivationKeyGuarded(guard: _keyGuard, child: slot),
        ),
        ActivationKeyGuarded(
          guard: _keyGuard,
          child: FilledButton(
            key: const ValueKey('bulk-done'),
            focusNode: _doneFocus,
            style: _noFade,
            onPressed: _canClose ? _close : null,
            child: const Text('Done'),
          ),
        ),
      ],
    );
  }

  /// No colour fade when a button turns on or off: a colour that animates is
  /// a flash.
  static const _noFade = ButtonStyle(animationDuration: Duration.zero);
}

const double _rowHeight = 44;
const double _headerRowHeight = 32;
const double _nameWidth = 130;
const double _macWidth = 160;
const double _resultWidth = 188;

/// The unit as the form's preview rows show it: its current name over its
/// model and IP in mono, so a run of one model still tells its rows apart.
/// The two lines go in a tooltip when the column cuts either.
class _ProjectorCell extends StatelessWidget {
  const _ProjectorCell({super.key, required this.device});

  final EasyntDevice device;

  @override
  Widget build(BuildContext context) {
    final t = AppText.of(context);
    final nameStyle = t.body.copyWith(fontWeight: FontWeight.w600);
    final ip = device.ipAddress;
    final detail = ip == null ? device.model : '${device.model}  $ip';
    return LayoutBuilder(
      builder: (context, box) {
        bool cut(String text, TextStyle style) {
          final painter = TextPainter(
            // The ambient style first, as the Text below gets it.
            text: TextSpan(
              text: text,
              style: DefaultTextStyle.of(context).style.merge(style),
            ),
            maxLines: 1,
            textDirection: Directionality.of(context),
            textScaler: MediaQuery.textScalerOf(context),
          )..layout(maxWidth: box.maxWidth);
          final exceeded = painter.didExceedMaxLines;
          painter.dispose();
          return exceeded;
        }

        return CustomTooltip(
          message: device.name,
          detail: detail,
          maxWidth: 340,
          enabled: cut(device.name, nameStyle) || cut(detail, t.monoSmall),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                device.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: nameStyle,
              ),
              Text(
                detail,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: t.monoSmall,
              ),
            ],
          ),
        );
      },
    );
  }
}

/// One line of the result table, the same four columns for the header and a
/// unit. The New name column is there only when a rename was asked for.
class _TableRow extends StatelessWidget {
  const _TableRow({
    super.key,
    this.header = false,
    required this.showName,
    required this.projector,
    required this.name,
    required this.mac,
    required this.result,
  });

  final bool header;
  final bool showName;
  final Widget projector;
  final Widget name;
  final Widget mac;
  final Widget result;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final t = AppText.of(context);
    Widget cell(Widget child, [double? width]) {
      final padded = Padding(
        padding: const EdgeInsets.only(left: 16),
        child: Align(alignment: Alignment.centerLeft, child: child),
      );
      return width == null
          ? Expanded(child: padded)
          : SizedBox(width: width, child: padded);
    }

    final line = Row(
      children: [
        cell(projector),
        if (showName) cell(name, _nameWidth),
        cell(mac, _macWidth),
        cell(result, _resultWidth),
      ],
    );
    return Container(
      height: header ? _headerRowHeight : _rowHeight,
      decoration: BoxDecoration(
        color: header ? DialogSurfaces.of(context).soft : null,
        border: Border(
          top: header ? BorderSide(color: cs.outlineVariant) : BorderSide.none,
          bottom: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.6)),
        ),
      ),
      child: header
          ? DefaultTextStyle.merge(style: t.label, child: line)
          : line,
    );
  }
}

/// The result of a row: a pill, with the reason in a tooltip.
class _Badge extends StatelessWidget {
  const _Badge({super.key, required this.row});

  final EasyntRowState row;

  @override
  Widget build(BuildContext context) {
    final t = AppText.of(context);
    final cs = Theme.of(context).colorScheme;
    final sc = AppStatusColors.of(context);
    final pill = switch (row.stage) {
      EasyntRowStage.waiting => StatusPill(
        label: 'Waiting',
        color: t.secondary,
      ),
      EasyntRowStage.sending => StatusPill(
        label: 'Sending',
        color: cs.primary,
        busy: true,
      ),
      EasyntRowStage.checking => StatusPill(
        label: 'Checking',
        color: t.secondary,
        icon: Icons.hourglass_top,
      ),
      EasyntRowStage.finished => switch (row.outcome!) {
        EasyntRowOutcome.configured => StatusPill(
          label: easyntRowLabel(row.outcome!),
          color: sc.success,
          icon: Icons.check,
        ),
        EasyntRowOutcome.notConfirmed ||
        EasyntRowOutcome.responseTimeout ||
        EasyntRowOutcome.hasAccountNow => StatusPill(
          label: easyntRowLabel(row.outcome!),
          color: sc.warning,
          icon: Icons.warning_amber_rounded,
        ),
        EasyntRowOutcome.failed || EasyntRowOutcome.notFound => StatusPill(
          label: easyntRowLabel(row.outcome!),
          color: cs.error,
          icon: Icons.error_outline,
        ),
        EasyntRowOutcome.notSent || EasyntRowOutcome.noChange => StatusPill(
          label: easyntRowLabel(row.outcome!),
          color: t.secondary,
        ),
      },
    };
    final detail = row.detail;
    if (detail == null) return pill;
    // A small icon tells there is a reason to read; the tooltip is the same
    // over the pill and over the icon. The Result column is wide enough for
    // the longest badge (Has an account now) with the icon, unscaled.
    return CustomTooltip(
      message: detail,
      maxWidth: 340,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          pill,
          const SizedBox(width: 6),
          Icon(Icons.info_outline, size: 14, color: t.secondary),
        ],
      ),
    );
  }
}

/// Under the table: how a result is known.
class _Note extends StatelessWidget {
  const _Note();

  @override
  Widget build(BuildContext context) {
    final t = AppText.of(context);
    return Row(
      children: [
        Icon(Icons.info_outline, size: 16, color: t.secondary),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            'Each result is confirmed by a fresh broadcast discovery, '
            'matched by MAC address.',
            style: t.description,
          ),
        ),
      ],
    );
  }
}
