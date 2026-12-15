import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../core/services/easynt_service.dart';
import '../../../../../core/theme/app_theme.dart';
import '../../../domain/easynt_bulk_network_rules.dart';
import '../../../domain/easynt_bulk_rules.dart';
import '../../../domain/easynt_card_moves.dart';
import '../../../domain/easynt_configure_rules.dart';
import '../../../domain/easynt_device.dart';
import '../../../domain/easynt_network_rules.dart';
import '../../../domain/easynt_table.dart';
import '../../../domain/log_event.dart';
import '../../providers/easynt_service_provider.dart';
import '../../providers/event_log_provider.dart';
import '../../providers/workspace_provider.dart';
import '../common/app_scrollbar.dart';
import '../common/dialog_parts.dart';
import '../common/ring_focus.dart';
import '../common/status_pill.dart';
import '../custom_tooltip.dart';
import '../dialog_title_bar.dart';
import 'activation_key_guard.dart';
import 'network_projector_cell.dart';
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
    this.foundUnits = const [],
  });

  final List<EasyntBulkJob> jobs;

  /// The address of the interface the units were found on; every SET and the
  /// check go out through it.
  final String interfaceAddress;

  /// Every unit the scan found before the run: a project card is only moved
  /// to a unit's new address when no other found unit had the old one too.
  final List<EasyntDevice> foundUnits;

  /// Opens the dialog. The barrier stays dismissible so Escape keeps working
  /// once a mouse click moved focus off the dialog; the dialog decides what a
  /// pop request means.
  static Future<EasyntBulkResult?> show(
    BuildContext context, {
    required List<EasyntBulkJob> jobs,
    required String interfaceAddress,
    List<EasyntDevice> foundUnits = const [],
  }) => showDialog<EasyntBulkResult>(
    context: context,
    builder: (_) => EasyntBulkResultDialog(
      jobs: jobs,
      interfaceAddress: interfaceAddress,
      foundUnits: foundUnits,
    ),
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

  /// A unit that was given a new address may also answer from its old state
  /// for a moment after the SET: beyond the rounds above, the check goes on
  /// asking every [_verifyWait] for the units that were heard with the old
  /// state, until this window has passed (they get one last look at the end).
  /// Time bounds it, not the number of replies.
  static const _verifyWindow = Duration(seconds: 12);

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

  /// The rows' own, for the scrollbar.
  final _scroll = ScrollController();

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

  /// What the check waits on (its window and the pause between asks); all
  /// cancelled when the dialog goes.
  final _timers = <Timer>{};

  /// The project cards of each unit that moves, planned once when the dialog
  /// opened from the project as it was: a card moved by an earlier run, or onto
  /// the address a later unit leaves, is never mistaken for that unit's.
  late final List<EasyntUnitCards> _plans;

  /// What became of each unit's cards, by the unit's row, as of the last run
  /// that decided them. A unit whose cards stayed for want of room is decided
  /// again by a later run.
  final _outcomes = <int, EasyntCardOutcome>{};

  /// The rows whose confirmed address change is in the event log, with the
  /// reason their cards stayed then (null: they moved, or there were none).
  final _ipLogged = <int, EasyntCardStay?>{};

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
    _plans = planEasyntCardMoves(
      units: [
        for (final job in widget.jobs)
          EasyntCardUnit(
            mac: job.device.mac,
            oldIp: job.device.ipAddress,
            newIp: job.network?.ip,
          ),
      ],
      foundUnits: widget.foundUnits,
      cards: _projectCards(),
    );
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
    _scroll.dispose();
    _openLock.dispose();
    _pressLock.dispose();
    for (final timer in _timers) {
      timer.cancel();
    }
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
    Navigator.of(context).pop(_result());
  }

  EasyntBulkResult _result() =>
      easyntBulkResultOf(_rows, touched: _touched, jobs: widget.jobs);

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

  List<EasyntCardRef> _projectCards() => [
    for (final n in ref.read(workspaceProvider))
      EasyntCardRef(n.id, n.ipAddress),
  ];

  /// The unit was moved to a new address and its own reply shows it there.
  bool _seenAtNewIp(int i) {
    final job = widget.jobs[i];
    final fresh = _rows[i].fresh;
    return job.movesIp &&
        _rows[i].finished &&
        fresh != null &&
        fresh.ipAddress == job.network!.ip;
  }

  /// The end of a run (it finished, or Stop or a close ended it): the project
  /// cards of the units that were seen at their new address follow them, all
  /// at once and in one undo step, and the event log says so. A retry run
  /// ends the same way, in a step of its own.
  ///
  /// A card does not follow on a guess: not when another found unit had the
  /// old address too (which of them the card meant is unknown), and not when
  /// another card that stays has the new one (two cards would poll one
  /// projector). Nothing moves before this point, so whatever the order the
  /// units were confirmed in, the addresses the run hands round (a chain, a
  /// swap, a shift by one) cannot send a card after the wrong unit. A unit
  /// that was not seen at its new address moves nothing, and the log says its
  /// card stayed. [ran] are the rows this run sent.
  void _settleCards(List<int> ran) {
    final confirmed = {
      for (var i = 0; i < widget.jobs.length; i++)
        // A unit whose cards already moved is not decided again.
        if (_seenAtNewIp(i) && _outcomes[i]?.moved != true) i,
    };
    final decision = resolveEasyntCardMoves(
      plans: _plans,
      confirmed: confirmed,
      cards: _projectCards(),
    );
    ref.read(workspaceProvider.notifier).retargetCards(decision.moves);
    final log = ref.read(eventLogProvider.notifier);
    for (final i in confirmed) {
      final job = widget.jobs[i];
      EasyntCardOutcome? outcome;
      for (final o in decision.outcomes) {
        if (o.unit == i) outcome = o;
      }
      if (outcome != null) _outcomes[i] = outcome;
      final stay = outcome?.stay;
      if (_ipLogged.containsKey(i) &&
          (outcome == null || _ipLogged[i] == stay)) {
        continue;
      }
      _ipLogged[i] = stay;
      final oldIp = job.device.ipAddress!;
      final newIp = job.network!.ip!;
      final otherNotShown = _rows[i].otherNotShown;
      log.log(
        LogEvent(
          severity: stay == null && !otherNotShown
              ? LogSeverity.success
              : LogSeverity.warning,
          type: LogEventType.command,
          message: easyntIpChangedLogText(
            model: job.device.model,
            oldIp: oldIp,
            newIp: newIp,
            cardsUpdated: outcome != null && outcome.moved
                ? outcome.cardIds.length
                : 0,
            cardNotMovedReason: stay == null
                ? null
                : easyntCardStayReason(stay, oldIp: oldIp, newIp: newIp),
            otherNotShown: otherNotShown,
          ),
          projectorIp: newIp,
          projectorName: job.device.model,
        ),
      );
    }
    // A unit that answered OK and was never seen at its new address leaves
    // its cards where they were: the log says so, as the single dialog does.
    for (final plan in _plans) {
      final i = plan.unit;
      final outcome = _rows[i].outcome;
      if (!ran.contains(i) ||
          confirmed.contains(i) ||
          (outcome != EasyntRowOutcome.notConfirmed &&
              outcome != EasyntRowOutcome.responseTimeout)) {
        continue;
      }
      log.log(
        LogEvent(
          severity: LogSeverity.warning,
          type: LogEventType.command,
          message: easyntIpUnconfirmedLogText(
            model: widget.jobs[i].device.model,
            newIp: plan.newIp,
          ),
          projectorIp: plan.oldIp,
          projectorName: widget.jobs[i].device.model,
        ),
      );
    }
  }

  /// What became of the cards, in the order of the units' rows.
  List<EasyntCardOutcome> get _cardOutcomes => [
    for (final i in _outcomes.keys.toList()..sort()) _outcomes[i]!,
  ];

  /// The line above the note: what became of the project cards. Empty while
  /// there is nothing to say; while the run is going it says when they follow.
  String? get _cardLine =>
      _running ? kEasyntBulkCardsFollowing : easyntBulkCardLine(_cardOutcomes);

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
              networkText: job.network == null
                  ? null
                  : easyntBulkNetworkLogText(
                      job.network!,
                      currentIp: job.device.ipAddress,
                      currentGateway: job.device.gateway,
                      gatewayKept: job.gatewayKept,
                    ),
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
          // The address and mask, and the gateway when one was typed: left
          // null the unit's own is sent back (and DNS 1 and 2 always are).
          newIp: job.network?.ip,
          newSubnet: job.network?.mask,
          newGateway: job.sentGateway,
          dhcp: job.network == null ? null : false,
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
    // The run is over, finished or stopped: its cards move now, together.
    _settleCards(allIndices);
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
      Navigator.of(context).pop(_result());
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
  ///
  /// The exception is a unit that was given a new address: a reply that does
  /// not show it (the unit still answering from its old state) is not what its
  /// row gets, it is asked again until the window has passed ([_lookFor]).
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
      // Nothing but the first reply matters unless some unit changed address.
      isFinal: applied.any((i) => widget.jobs[i].network != null)
          ? (i, fresh) {
              final net = widget.jobs[i].network;
              return net == null ||
                  easyntNetworkSeen(fresh, net, widget.jobs[i].device) !=
                      EasyntNetworkSeen.notYet;
            }
          : null,
    );
  }

  /// A timer that completes the returned future after [duration]; cancelled
  /// with the dialog, which leaves the future unfinished (nothing awaits it
  /// then).
  Future<void> _after(Duration duration) {
    final done = Completer<void>();
    late final Timer timer;
    timer = Timer(duration, () {
      _timers.remove(timer);
      done.complete();
    });
    _timers.add(timer);
    return done.future;
  }

  /// Rounds of discovery until each of [indices] was seen, the rounds ran
  /// out or Stop was pressed. [settle] gets each unit with its first reply (or
  /// the first one [isFinal] accepts), and once for each unit that was never
  /// seen: with the latest reply that was not final, null when there was none.
  ///
  /// Beyond [_verifyRounds], only the units that were heard with a reply that
  /// is not final are asked again, every [_verifyWait] until [_verifyWindow]
  /// has passed, and then once more. A unit that was never heard has had its
  /// time.
  Future<void> _lookFor(
    List<int> indices,
    void Function(int i, EasyntDevice? fresh) settle, {
    bool Function(int i, EasyntDevice fresh)? isFinal,
  }) async {
    final service = ref.read(easyntServiceProvider);
    final pending = {
      for (final i in indices) widget.jobs[i].device.mac.toUpperCase(): i,
    };
    final latest = <int, EasyntDevice>{};
    var expired = false;
    if (isFinal != null) {
      unawaited(_after(_verifyWindow).then((_) => expired = true));
    }
    var lastLook = false;
    for (var round = 0; pending.isNotEmpty; round++) {
      if (_stopRequested) break;
      if (round >= _verifyRounds) {
        if (latest.isEmpty) break;
        if (expired) {
          if (lastLook) break;
          lastLook = true;
        }
      }
      // A round lasts at least [_verifyWait] when addresses are checked, so a
      // discovery that ends early (a stale reply was heard, or it failed or
      // closed at once) is asked again at the pace of the check, not in a
      // loop.
      final roundOver = isFinal == null ? null : _after(_verifyWait);
      final seen = await _findOnce(
        service,
        pending,
        settle,
        latest: latest,
        isFinal: isFinal,
      );
      if (!mounted) return;
      // Once the window is open, a discovery that fails ends it: the units
      // heard so far settle on their latest reply.
      if (seen.failed && round >= _verifyRounds) break;
      if (roundOver != null && pending.isNotEmpty && !_stopRequested) {
        await _pause(roundOver);
        if (!mounted) return;
      }
    }
    for (final i in pending.values) {
      settle(i, latest[i]);
    }
  }

  /// Waits for [until], or for Stop, which ends the wait like it ends a round.
  Future<void> _pause(Future<void> until) {
    final round = _round = Completer<void>();
    unawaited(
      until.then((_) {
        if (!round.isCompleted) round.complete();
      }),
    );
    return round.future;
  }

  /// One discovery round: each unit of [pending] (by upper case MAC) that
  /// replies before the wait ends, or before Stop, gets [settle]d and leaves
  /// [pending], unless [isFinal] says its reply is not the one to settle on:
  /// that reply is kept in [latest] and the unit stays. Ends at once when
  /// every unit of [pending] was heard. Returns whether the discovery failed
  /// (it reported an error).
  Future<({bool failed})> _findOnce(
    EasyntService service,
    Map<String, int> pending,
    void Function(int i, EasyntDevice? fresh) settle, {
    required Map<int, EasyntDevice> latest,
    bool Function(int i, EasyntDevice fresh)? isFinal,
  }) async {
    final round = _round = Completer<void>();
    final heard = <String>{};
    var failed = false;
    void finish() {
      if (!round.isCompleted) round.complete();
      _roundSub?.cancel();
    }

    _roundSub = service
        .discover(interfaceAddress: widget.interfaceAddress, wait: _verifyWait)
        .listen(
          (d) {
            if (!mounted) return;
            final mac = d.mac.toUpperCase();
            final i = pending[mac];
            if (i != null) {
              heard.add(mac);
              if (isFinal == null || isFinal(i, d)) {
                pending.remove(mac);
                latest.remove(i);
                settle(i, d);
              } else {
                latest[i] = d;
              }
            }
            if (pending.keys.every(heard.contains)) finish();
          },
          onError: (Object _) {
            failed = true;
            finish();
          },
          onDone: finish,
        );
    await round.future;
    return (failed: failed);
  }

  @override
  Widget build(BuildContext context) {
    final showName = widget.jobs.any((j) => j.newName != null);
    // The New IP column is there when some unit was given an address.
    final showIp = widget.jobs.any((j) => j.network != null);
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
                        Expanded(
                          child: _card(
                            context,
                            showName,
                            showIp,
                            compact:
                                math.min(960, constraints.maxWidth) <
                                kBulkResultCompactBelow,
                          ),
                        ),
                        const SizedBox(height: 14),
                        // One line is reserved in every phase once addresses
                        // are assigned, so the note under it never moves.
                        if (showIp) ...[
                          _CardLine(
                            text: _cardLine,
                            detail: _running
                                ? null
                                : easyntBulkCardDetail(_cardOutcomes),
                          ),
                          const SizedBox(height: 6),
                        ],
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

  Widget _card(
    BuildContext context,
    bool showName,
    bool showIp, {
    required bool compact,
  }) {
    final cs = Theme.of(context).colorScheme;
    // The narrower columns only where the New IP column takes room from the
    // Projector one.
    final columns = compact && showIp
        ? _ResultColumns.compact
        : _ResultColumns.regular;
    // A rename and new addresses at once leave the Projector column too
    // little there for a name and the address the unit had: the MAC column
    // goes, and the MAC is in the Projector cell's tooltip (and the log).
    final showMac = !(compact && showIp && showName);
    return DialogCard(
      key: const ValueKey('bulk-result-card'),
      child: LayoutBuilder(
        builder: (context, box) {
          // The rows scroll when they do not fit: the thumb is always on and
          // has a strip of its own at the right edge, so it never covers a
          // badge.
          final overflow =
              widget.jobs.length * _rowHeight >
              box.maxHeight - _bannerHeight - _headerRowHeight;
          final inset = overflow ? _scrollbarTrack : 0.0;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _header(context),
              _TableRow(
                header: true,
                columns: columns,
                showName: showName,
                showIp: showIp,
                showMac: showMac,
                trailingInset: inset,
                projector: const Text('Projector'),
                name: const Text('New name'),
                ip: const Text('New IP'),
                mac: const Text('MAC'),
                result: const Text('Result'),
              ),
              Expanded(
                child: ScrollConfiguration(
                  // The one bar below replaces the automatic one, which shows
                  // on hover or scroll only.
                  behavior: ScrollConfiguration.of(context)
                      .copyWith(scrollbars: false),
                  child: AppScrollbar(
                    controller: _scroll,
                    thumbVisibility: overflow,
                    child: ListView.builder(
                      key: const ValueKey('bulk-result-list'),
                      controller: _scroll,
                      itemExtent: _rowHeight,
                      itemCount: widget.jobs.length,
                      itemBuilder: (context, i) => _jobRow(
                        context,
                        i,
                        showName,
                        showIp,
                        showMac,
                        inset,
                        columns,
                        cs,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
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
      height: _bannerHeight,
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

  Widget _jobRow(
    BuildContext context,
    int i,
    bool showName,
    bool showIp,
    bool showMac,
    double trailingInset,
    _ResultColumns columns,
    ColorScheme cs,
  ) {
    final t = AppText.of(context);
    final job = widget.jobs[i];
    final row = _rows[i];
    // A unit with no change keeps the name it shows: nothing is waiting on it.
    final settled =
        row.outcome == EasyntRowOutcome.configured ||
        row.outcome == EasyntRowOutcome.noChange;
    final dim = t.body.copyWith(color: t.tertiary);
    // The address the unit is at, or will be: dim until its own reply shows
    // it. A unit whose address does not change has nothing to wait for.
    final net = job.network;
    final ip = row.fresh?.ipAddress ?? net?.ip ?? job.device.ipAddress ?? '';
    final ipSettled =
        net == null ||
        row.outcome == EasyntRowOutcome.noChange ||
        row.fresh?.ipAddress == net.ip;
    return _TableRow(
      key: ValueKey('bulk-result-row-${job.device.mac}'),
      columns: columns,
      showName: showName,
      showIp: showIp,
      showMac: showMac,
      trailingInset: trailingInset,
      ip: _AddressText(
        ip,
        key: ValueKey('bulk-result-ip-${job.device.mac}'),
        style: t.mono.copyWith(color: ipSettled ? t.primary : t.tertiary),
      ),
      projector: NetworkProjectorCell(
        key: ValueKey('bulk-result-projector-${job.device.mac}'),
        name: job.device.name,
        model: job.device.model,
        ip: job.device.ipAddress,
        // The column that holds it is gone: the tooltip does.
        extraDetail: showMac ? null : formatMac(job.device.mac),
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
        style: (columns.macSmall ? t.monoSmall : t.mono).copyWith(
          color: t.tertiary,
        ),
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
        child: RingFocus(
          radius: RingFocus.buttonRadius,
          child: TextButton(
            key: const ValueKey('bulk-stop'),
            style: RingFocus.style(),
            onPressed: _phase == _Phase.sending && _stopRequested
                ? null
                : _stop,
            child: const Text('Stop'),
          ),
        ),
      );
    } else if (retry > 0) {
      slot = RingFocus(
        radius: RingFocus.buttonRadius,
        child: FilledButton.tonalIcon(
          key: const ValueKey('bulk-retry'),
          style: RingFocus.style(_noFade),
          onPressed: _retry,
          icon: const Icon(Icons.refresh, size: 18),
          label: Text('Retry failed ($retry)'),
        ),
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
          child: RingFocus(
            radius: RingFocus.buttonRadius,
            child: FilledButton(
              key: const ValueKey('bulk-done'),
              focusNode: _doneFocus,
              style: RingFocus.style(_noFade),
              onPressed: _canClose ? _close : null,
              child: const Text('Done'),
            ),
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

/// The card's own header (`7 of 8 succeeded`) above the table's.
const double _bannerHeight = 52;

/// The strip at the right end of the rows that the scrollbar's thumb has to
/// itself while the rows scroll.
const double _scrollbarTrack = 12;

/// The result dialog is this wide (or less, in a small window) below which the
/// table takes its narrower columns once the New IP column is there.
const double kBulkResultCompactBelow = 800;

/// The widths of the fixed columns of the result table; Projector takes what
/// is left.
class _ResultColumns {
  const _ResultColumns({
    required this.name,
    required this.ip,
    required this.mac,
    required this.result,
    required this.pad,
    required this.macSmall,
  });

  static const regular = _ResultColumns(
    name: 130,
    ip: 150,
    mac: 160,
    result: 188,
    pad: 16,
    macSmall: false,
  );

  /// At 800 x 600 (a 720 px dialog) with the New IP column the Projector
  /// column would keep 26 px. Every column gives up what it can: the widest
  /// address (15 characters, 122 px) and the longest pill with its icon (171
  /// px) still fit, a MAC in the small mono, and the cell padding is 12.
  static const compact = _ResultColumns(
    name: 100,
    ip: 134,
    mac: 140,
    result: 184,
    pad: 12,
    macSmall: true,
  );

  final double name;
  final double ip;
  final double mac;
  final double result;

  /// The padding at the left of every cell.
  final double pad;

  /// The MAC is set in the small mono, as the review does.
  final bool macSmall;
}

/// One line of the result table, the same columns for the header and a unit.
/// The New name column is there only when a rename was asked for, the New IP
/// column only when addresses were assigned.
class _TableRow extends StatelessWidget {
  const _TableRow({
    super.key,
    this.header = false,
    required this.columns,
    required this.showName,
    required this.showIp,
    required this.showMac,
    required this.trailingInset,
    required this.projector,
    required this.name,
    required this.ip,
    required this.mac,
    required this.result,
  });

  final bool header;
  final _ResultColumns columns;
  final bool showName;
  final bool showIp;

  /// The MAC column is there (it is left out when a rename and new addresses
  /// need the room).
  final bool showMac;

  /// Room kept free at the right end for the list's scrollbar.
  final double trailingInset;
  final Widget projector;
  final Widget name;
  final Widget ip;
  final Widget mac;
  final Widget result;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final t = AppText.of(context);
    Widget cell(Widget child, [double? width]) {
      final padded = Padding(
        padding: EdgeInsets.only(left: columns.pad),
        child: Align(alignment: Alignment.centerLeft, child: child),
      );
      return width == null
          ? Expanded(child: padded)
          : SizedBox(width: width, child: padded);
    }

    final line = Row(
      children: [
        cell(projector),
        if (showName) cell(name, columns.name),
        if (showIp) cell(ip, columns.ip),
        if (showMac) cell(mac, columns.mac),
        cell(result, columns.result),
        if (trailingInset > 0) SizedBox(width: trailingInset),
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

/// An address in one line, the whole of it in a tooltip when it is cut.
class _AddressText extends StatelessWidget {
  const _AddressText(this.text, {super.key, required this.style});

  final String text;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final painter = TextPainter(
          text: TextSpan(
            text: text,
            style: DefaultTextStyle.of(context).style.merge(style),
          ),
          maxLines: 1,
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
        )..layout();
        final cut = painter.width > box.maxWidth;
        painter.dispose();
        return CustomTooltip(
          message: text,
          enabled: cut,
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: style,
          ),
        );
      },
    );
  }
}

/// The line above the note once addresses are assigned: what became of the
/// project cards. Always one line high, so the note under it never moves; the
/// icon is the amber warning when a card stayed where it was, the info icon
/// otherwise. Cut at one line, the whole text in a tooltip; the tooltip also
/// holds the per-unit [detail] (which cards went where, and why the others
/// stayed, with the addresses the line leaves out) whenever there is one.
class _CardLine extends StatelessWidget {
  const _CardLine({required this.text, this.detail});

  final String? text;
  final String? detail;

  @override
  Widget build(BuildContext context) {
    final t = AppText.of(context);
    final text = this.text;
    final stayed = text != null && text.contains('not updated');
    return SizedBox(
      key: const ValueKey('bulk-result-card-line'),
      height: 18,
      child: text == null
          ? null
          : Row(
              children: [
                Icon(
                  stayed ? Icons.warning_amber_rounded : Icons.info_outline,
                  size: 16,
                  color: stayed
                      ? AppStatusColors.of(context).warning
                      : t.secondary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, box) {
                      final painter = TextPainter(
                        text: TextSpan(
                          text: text,
                          style: DefaultTextStyle.of(context).style
                              .merge(t.description),
                        ),
                        maxLines: 1,
                        textDirection: Directionality.of(context),
                        textScaler: MediaQuery.textScalerOf(context),
                      )..layout();
                      final cut = painter.width > box.maxWidth;
                      painter.dispose();
                      return CustomTooltip(
                        message: text,
                        detail: detail,
                        maxWidth: 420,
                        enabled: cut || detail != null,
                        child: Text(
                          text,
                          key: const ValueKey('bulk-result-card-text'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: t.description,
                        ),
                      );
                    },
                  ),
                ),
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
