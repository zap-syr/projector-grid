import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../../core/services/panasonic_protocol_service.dart';
import '../../domain/command_library/library_entry.dart';
import '../../domain/command_panel.dart';
import '../../domain/lens_commands.dart';
import '../../domain/panel_support.dart';
import '../../domain/panel_values.dart';
import '../../domain/projector_node.dart';
import '../../domain/signal_watch.dart';
import 'poll_status_provider.dart';
import 'protocol_service_provider.dart';
import 'selection_provider.dart';
import 'workspace_provider.dart';

part 'panel_reader_provider.g.dart';

/// Reads what a projector has now for the panel items on screen, and the name
/// of its detected lens: for the control bar, which shows the one selected
/// projector (the state), and for every web page that asks with [watch].
///
/// A part of the control bar says what it shows with [show] and takes it back
/// with [hide]; while nobody shows anything, nothing is read and no timer
/// runs. It reads [settle] after the selection came to rest, when something
/// new is shown (only that), after any command that got through to the
/// projector, when its signal or input changed, and after every regular poll.
///
/// After a command only the item it belongs to is read right away. The rest
/// waits until no command has reached the projector for [settle], so a fader
/// that streams values costs one query for each and the page once at its end.
/// Commands that move the lens are left out altogether.
///
/// One query at a time per projector, whoever looks at it: an answer is for
/// all who show the item. And only while nothing else of the app talks to it:
/// the reader looks at [WorkspaceNotifier.isNodeBusy] before each query. It
/// never claims the projector, as the regular poll would then leave it out for
/// a whole cycle. It sends nothing but the entries' queries and
/// [kDetectedLensQuery], writes no log row and raises no alert: a projector
/// that stops answering is reported by the regular poll.
@Riverpod(keepAlive: true)
class PanelReaderNotifier extends _$PanelReaderNotifier {
  /// How long the selection has to rest, so projectors that are only clicked
  /// through are not asked. A signal and an input that change together are
  /// taken together by the same wait, and it is how long commands have to
  /// pause before the items they do not belong to are read again.
  static const settle = Duration(milliseconds: 300);

  /// How long an answer is good enough to show again when the user comes back
  /// to a projector or a page. Not the poll interval: that can be an hour.
  static const keepFor = Duration(seconds: 60);

  /// When the value of a sent item is read once more, if the first answer
  /// after the send is not the sent value. On the model this was measured on
  /// the new value was always in the first answer; a slower one gets a second
  /// chance before the item says that its value was not taken.
  static const secondLook = Duration(seconds: 1);

  /// The longest wait for a signal after the app switched the input: while the
  /// projector locks on (about 3.5 s, measured) it answers `ER401`, and the
  /// signal watch looks every 2 s. A signal that comes later is a change of
  /// signal, which reads again.
  static const signalWait = Duration(seconds: 5);

  /// How often a projector the app is talking to is looked at again.
  static const busyCheck = Duration(milliseconds: 50);

  /// The longest an entry is shown without any word of its value. The queries
  /// can be held back for as long as something else talks to the projector: a
  /// long poll, commands that never pause. The value is then not readable for
  /// now, and is still asked for.
  ///
  /// While a signal is waited for ([signalWait]) nothing may be asked, so the
  /// wait lasts until [afterSignalWait] later, or after the signal when that
  /// comes: 7 s after an input switch without a signal, and 12 s at most,
  /// however often the input is switched.
  static const longestWait = Duration(seconds: 5);

  /// What an entry gets to be asked and answered in once the wait for a signal
  /// is over.
  static const afterSignalWait = Duration(seconds: 2);

  /// When the bar says that a first answer is awaited. An ordinary one comes
  /// before, so the words do not flicker with every selection.
  static const slowAfter = Duration(seconds: 1);

  /// How many projectors are asked at once for the pages. With the one on the
  /// control bar it makes four, and that one never waits for a place. So it can
  /// be more for a moment: a projector the bar just left may still owe its last
  /// answer (3 s at most) when the bar's next one is asked. Until then it takes
  /// one of the pages' places.
  static const mostOthers = 3;

  /// Stands for the detected lens among the entry ids to read.
  static const _lensId = '#lens';

  late PanasonicProtocolService _protocol;

  // A stopwatch, so a change of the computer's clock stops no reading.
  final Stopwatch _time = clock.stopwatch()..start();

  StreamSubscription<({String nodeId, String cmd})>? _commands;

  /// What each part of the bar shows.
  final Map<Object, ({List<PanelItem> items, bool lens})> _parts = {};
  bool _updateDue = false;

  /// The control bar, whose projector is the one selected.
  late final _Viewer _bar = _Viewer()
    ..onChange = (readings) => state = readings;

  /// Those that asked with [watch].
  final Map<Object, _Viewer> _watchers = {};

  /// What is known of each projector.
  final Map<String, _Known> _known = {};

  /// Projectors that could be asked but for [mostOthers], the longest waiting
  /// first.
  final Set<String> _waiting = {};

  /// The projectors to look at once a change of the project or the selection
  /// is worked in, null outside of one. Halfway a projector can be gone, or
  /// not readable any more, while a viewer still wants to ask it.
  Set<String>? _pumpLater;

  /// The bar comes first: what it shows is read first.
  Iterable<_Viewer> get _viewers sync* {
    yield _bar;
    yield* _watchers.values;
  }

  List<_Viewer> _viewersOf(String? nodeId) => [
    for (final v in _viewers)
      if (nodeId != null && v.nodeId == nodeId) v,
  ];

  @override
  PanelReadings build() {
    _protocol = ref.read(protocolServiceProvider);
    ref.onDispose(() {
      _commands?.cancel();
      for (final known in _known.values) {
        known.next?.cancel();
        known.clearSent();
      }
    });
    ref.listen(workspaceProvider, (_, _) => _onWorkspace());
    ref.listen(selectionProvider, (_, _) => _onWorkspace());
    ref.listen(pollStatusProvider.select((s) => s.isPolling), (was, isPolling) {
      if (was == true && !isPolling) _readAll();
    });
    _commands = ref
        .read(workspaceProvider.notifier)
        .commandsSent
        .listen(_onCommand);
    // Another provider's state can't change during build.
    Future.microtask(() {
      if (ref.mounted) _onWorkspace();
    });
    return const PanelReadings();
  }

  /// Says that [part] shows [items] (in the order of the page) and, with
  /// [lens], the detected lens; it replaces what [part] showed before. Items
  /// without a query and those the projector does not take are left out here.
  ///
  /// Takes effect in a microtask, so a widget may call it while it is built;
  /// called from an event, the values are there in the frame that follows.
  void show(
    Object part, {
    Iterable<PanelItem> items = const [],
    bool lens = false,
  }) {
    _parts[part] = (items: items.toList(), lens: lens);
    _updateLater();
  }

  /// Says that [part] shows nothing any more. Safe from a widget's `dispose`,
  /// also when the app is closing.
  void hide(Object part) {
    if (!ref.mounted || _parts.remove(part) == null) return;
    _updateLater();
  }

  void _updateLater() {
    if (_updateDue) return;
    _updateDue = true;
    Future.microtask(() {
      _updateDue = false;
      if (!ref.mounted) return;
      _bar
        ..items = [for (final p in _parts.values) ...p.items]
        ..wantsLens = _parts.values.any((p) => p.lens);
      _update(_bar);
    });
  }

  /// Says that [viewer], which is not the control bar, shows [items] of the
  /// projector [projectorId] and, with [lens], its detected lens; it replaces
  /// what [viewer] showed before. The same rules as for the bar: another
  /// projector is read after [settle], what is new of the same one at once.
  ///
  /// Returns what is known by now. Every change after that goes to [onChange],
  /// one call for all that changes together. [onEnd] is called when the
  /// projector is no longer in the project, which ends the watching as
  /// [unwatch] does; null is returned when it is not in it now.
  PanelReadings? watch(
    Object viewer, {
    required String projectorId,
    required Iterable<PanelItem> items,
    required bool lens,
    required void Function(PanelReadings readings) onChange,
    required void Function() onEnd,
  }) {
    if (_node(projectorId) case final node?) {
      final v = _watchers.putIfAbsent(viewer, _Viewer.new)
        ..items = items.toList()
        ..wantsLens = lens
        ..onChange = null
        ..onEnd = onEnd;
      final turns = v.nodeId != projectorId;
      if (turns) {
        _turn(v, node);
        v.settledAt = _time.elapsed + settle;
      }
      _update(v, all: turns);
      v.onChange = onChange;
      return v.told;
    }
    unwatch(viewer);
    return null;
  }

  /// Ends what [viewer] asked for. Safe when the app is closing.
  void unwatch(Object viewer) {
    if (!ref.mounted) return;
    final v = _watchers.remove(viewer);
    if (v == null) return;
    _leave(v);
    _forgetOld();
  }

  static bool _readable(ProjectorNode n) =>
      (n.connectionStatus == ConnectionStatus.connected ||
          n.connectionStatus == ConnectionStatus.unprotected) &&
      n.powerStatus == PowerStatus.on;

  static _Facts _factsOf(ProjectorNode n) => (
    address: n.ipAddress,
    port: n.port,
    login: n.login,
    password: n.password,
    model: n.name,
    readable: _readable(n),
    signal: n.signal,
    input: n.input,
  );

  /// Whether [a] and [b] are of one projector, as far as the card tells.
  static bool _sameUnit(_Facts a, _Facts b) =>
      a.address == b.address && a.port == b.port && a.model == b.model;

  ProjectorNode? _node(String id) =>
      ref.read(workspaceProvider).where((n) => n.id == id).firstOrNull;

  void _onWorkspace() {
    final due = _pumpLater = {};
    try {
      _workIn();
    } finally {
      _pumpLater = null;
    }
    due.forEach(_pump);
  }

  void _workIn() {
    final nodes = ref.read(workspaceProvider);
    final changed = <String>{};
    if (_known.isNotEmpty) {
      final byId = {for (final n in nodes) n.id: n};
      for (final MapEntry(key: viewer, value: v)
          in _watchers.entries.toList()) {
        if (byId.containsKey(v.nodeId)) continue;
        unwatch(viewer);
        v.onEnd!();
      }
      for (final MapEntry(key: id, value: known) in _known.entries.toList()) {
        final node = byId[id];
        if (node == null) {
          known
            ..forget()
            ..clearSent();
          // Kept while its query is out: an undo can bring it back meanwhile.
          if (!known.asking) _known.remove(id)!.next?.cancel();
          continue;
        }
        final facts = _factsOf(node);
        final before = known.facts;
        if (facts == before) continue;
        known
          ..facts = facts
          ..forget();
        // What waits for its first value can be asked from now on, and gets its
        // time for that anew.
        if (facts.signal != before.signal &&
            signalReadingOf(facts.signal) == SignalReading.present &&
            known.signalBy > Duration.zero) {
          known.signalBy = _time.elapsed;
        }
        if (!_sameUnit(facts, before)) {
          // An old value stays while it is read again, but not another unit's:
          // it would be sent to this one.
          known
            ..signalBy = Duration.zero
            ..quietBy = Duration.zero;
          for (final v in _viewersOf(id)) {
            v.readings.clear();
            v.lens = null;
          }
        }
        changed.add(id);
      }
    }

    final selected = ref.read(selectionProvider);
    final targets = [
      if (selected.isNotEmpty)
        for (final n in nodes)
          if (selected.contains(n.id)) n,
    ];
    final target = targets.length == 1 ? targets.single : null;
    final turns = target?.id != _bar.nodeId;
    if (turns) _turn(_bar, target);

    final again = [
      for (final v in _viewers)
        if (turns && v == _bar || changed.contains(v.nodeId)) v,
    ];
    for (final v in again) {
      v.settledAt = _time.elapsed + settle;
      // What was sent before the signal, the input or the power changed says
      // nothing about the values after it.
      if (changed.contains(v.nodeId)) _known[v.nodeId]!.clearSent();
    }
    for (final v in again) {
      _update(v, all: true);
    }
  }

  /// [v] looks at [node] from now on, or at none.
  void _turn(_Viewer v, ProjectorNode? node) {
    _leave(v);
    _forgetOld();
    v.nodeId = node?.id;
    if (node != null) {
      _known.putIfAbsent(node.id, () => _Known(_factsOf(node)));
    }
  }

  void _leave(_Viewer v) {
    final id = v.nodeId;
    _clear(v);
    v.nodeId = null;
    // Another viewer's items may have waited behind those of this one.
    _pump(id);
  }

  /// Drops the projectors nothing is known about any more.
  void _forgetOld() {
    final now = _time.elapsed;
    final inUse = {for (final v in _viewers) v.nodeId};
    _known.removeWhere(
      (id, k) =>
          !inUse.contains(id) &&
          !k.asking &&
          k.signalBy <= now &&
          [
            for (final v in k.values.values) v.at,
            ?k.lens?.at,
          ].every((at) => now - at > keepFor),
    );
  }

  void _onCommand(({String nodeId, String cmd}) c) {
    // A raw command can be stored as typed.
    final cmd = c.cmd.toUpperCase();
    final switchesInput = cmd.startsWith('IIS:');
    var known = _known[c.nodeId];
    if (known == null) {
      if (!switchesInput) return;
      final node = _node(c.nodeId);
      if (node == null) return;
      known = _known[c.nodeId] = _Known(_factsOf(node));
    }
    // Moving the lens changes no value on the panel, and a held arrow sends
    // one step after the other. The lens throw type counts as a motion too,
    // but it is a value of the panel.
    if (isLensMotionCommand(cmd) && !isLensThrowType(cmd)) return;
    // One command may change other values too. It cannot change the lens.
    known
      ..forget(lens: false)
      ..quietBy = _time.elapsed + settle;
    if (switchesInput) known.signalBy = _time.elapsed + signalWait;
    final readable = known.facts.readable;
    final viewers = [
      for (final v in _viewersOf(c.nodeId))
        if (v.asks) v,
    ];

    if (readable && switchesInput) {
      // The old input's values are not the new one's, and the wait is long.
      for (final v in viewers) {
        v.readings.clear();
      }
      known.clearSent();
    }
    final sentTo = [for (final v in viewers) ...v.shown.values]
        .where((e) => entrySends(e, cmd))
        .firstOrNull;
    if (sentTo != null) {
      known.endSent(sentTo.id);
      final value = readingAfter(sentTo, cmd, model: known.facts.model);
      if (value != null) {
        known.sent[sentTo.id] = _Sent(value, {
          for (final v in viewers)
            if (v.shown.containsKey(sentTo.id)) v,
        });
        // It took the command and does not say its value, as in standby.
        if (!readable) {
          known.sent[sentTo.id]!.outcome = SentOutcome.notReadable;
        }
      }
      if (readable) known.justSent.add(sentTo.id);
    }
    for (final v in viewers) {
      if (readable) v.pending.addAll(v.shown.keys);
      _publish(v);
    }
    if (readable) _pump(c.nodeId);
  }

  void _readAll() {
    final ids = <String>{};
    for (final v in _viewers) {
      if (!v.asks || !_known[v.nodeId]!.facts.readable) continue;
      v.pending.addAll(v.shown.keys);
      if (v.lensShown) v.pending.add(_lensId);
      ids.add(v.nodeId!);
    }
    ids.forEach(_pump);
  }

  /// Works out what is shown for the projector of [v] and what of it has to be
  /// read: what [v] did not show before, or [all] of it.
  void _update(_Viewer v, {bool all = false}) {
    final known = _known[v.nodeId];
    final before = v.shown;
    final lensBefore = v.lensShown;
    v
      ..shown = known == null ? const {} : _entriesToShow(v, known.facts)
      ..lensShown = known != null && v.wantsLens;
    if (known == null || !v.asks) {
      _clear(v);
      _publish(v);
      _pump(v.nodeId);
      return;
    }

    v.readings.removeWhere((id, _) => !v.shown.containsKey(id));
    known.leaveSent(v, where: (id) => !v.shown.containsKey(id));
    if (!known.facts.readable) {
      v.showNotReadable();
      _publish(v);
      _pump(v.nodeId);
      return;
    }
    final now = _time.elapsed;
    for (final id in v.shown.keys) {
      final value = known.values[id];
      if (value != null && now - value.at <= keepFor) {
        v.readings.putIfAbsent(id, () => value.reading);
      }
    }
    final lens = known.lens;
    if (!v.lensShown) {
      v.lens = null;
    } else if (!lensBefore && lens != null && now - lens.at <= keepFor) {
      v.lens = lens.name;
    }

    v.pending
      ..removeWhere(
        (id) => id == _lensId ? !v.lensShown : !v.shown.containsKey(id),
      )
      ..addAll(v.shown.keys.where((id) => all || !before.containsKey(id)));
    if (v.lensShown && (all || !lensBefore)) v.pending.add(_lensId);
    _publish(v);
    _pump(v.nodeId);
  }

  Map<String, LibraryEntry> _entriesToShow(_Viewer v, _Facts facts) {
    final target = PanelTargets([
      (id: v.nodeId!, model: facts.model, address: facts.address),
    ]);
    return {
      for (final item in v.items)
        if (item.libraryEntry case final entry?
            when entry.query != null &&
                !panelItemSupport(item, target).disabled)
          entry.id: entry,
    };
  }

  /// Nothing is shown to [v] and nothing is to be read for it.
  void _clear(_Viewer v) {
    v.clear();
    _known[v.nodeId]?.leaveSent(v);
  }

  void _publish(_Viewer v) {
    final now = _time.elapsed;
    v.noteUnanswered(now);
    final sent = _known[v.nodeId]?.sent ?? const {};
    SentValue? sentOf(String id) => switch (sent[id]) {
      final s? when s.viewers.contains(v) => SentValue(s.value, s.outcome),
      _ => null,
    };
    final next = v.asks
        ? PanelReadings(
            projectorId: v.nodeId,
            values: {
              for (final id in v.shown.keys)
                if ((v.readings[id], sentOf(id))
                    case (final reading, final sent)
                    when reading != null || sent != null)
                  id: PanelValue(reading: reading, sent: sent),
            },
            slow: {
              if (v == _bar)
                for (final MapEntry(key: id, value: since)
                    in v.unanswered.entries)
                  if (now - since >= slowAfter) id,
            },
            lens: v.lens,
          )
        : const PanelReadings();
    if (next == v.told) return;
    v.told = next;
    v.onChange?.call(next);
  }

  /// Sends the next query to the projector [id], or waits until it may go.
  void _pump(String? id) {
    if (_pumpLater case final later?) {
      if (id != null) later.add(id);
      return;
    }
    final known = _known[id];
    // Also one that is gone: it waits for nothing any more.
    _waiting.remove(id);
    if (id == null || known == null) return;
    known.next?.cancel();
    known.next = null;
    final viewers = [
      for (final v in _viewersOf(id))
        if (v.pending.isNotEmpty) v,
    ];
    known.justSent.retainWhere(
      (s) => viewers.any((v) => v.pending.contains(s)),
    );
    final now = _time.elapsed;
    final late = _endLongWaits(id, now);
    // Comes back here at [at], or when an entry has waited for long.
    void wake([Duration? at]) {
      final times = [?at, ?late];
      if (times.isEmpty) return;
      final first = times.reduce((a, b) => a < b ? a : b);
      known.next = Timer(first - now, () => _pump(id));
    }

    // A query that is out comes back here.
    if (known.asking || viewers.isEmpty) return wake();

    // What may go first, and of what may go now the first offered.
    String? what;
    late Duration at;
    void offer(String id, List<Duration> times) {
      final due = [now, ...times].reduce((a, b) => a > b ? a : b);
      if (what != null && due >= at) return;
      what = id;
      at = due;
    }

    for (final sent in known.justSent) {
      for (final v in viewers) {
        if (v.pending.contains(sent)) {
          offer(sent, [v.settledAt, known.signalBy]);
        }
      }
    }
    for (final v in viewers) {
      final entry = v.shown.keys.where(v.pending.contains).firstOrNull;
      if (entry != null) {
        offer(entry, [v.settledAt, known.signalBy, known.quietBy]);
      }
    }
    for (final v in viewers) {
      if (v.pending.contains(_lensId)) {
        offer(_lensId, [v.settledAt, known.signalBy, known.quietBy]);
      }
    }

    if (at > now) {
      wake(at);
    } else if (ref.read(workspaceProvider.notifier).isNodeBusy(id)) {
      wake(now + busyCheck);
    } else if (!_mayAsk(id)) {
      _waiting.add(id);
      wake();
    } else {
      known.justSent.remove(what);
      LibraryEntry? entry;
      for (final v in viewers) {
        // One answer is for all, also for who came during the wait.
        if (v.pending.remove(what)) entry ??= v.shown[what];
      }
      unawaited(_read(id, known, entry));
      wake();
    }
  }

  /// Shows as not readable what has waited for too long on the projector [id],
  /// and says of the bar's entries that they are slow; when the next entry has
  /// come to that, or null when none waits.
  Duration? _endLongWaits(String id, Duration now) {
    final signalBy = _known[id]!.signalBy;
    Duration endOf(Duration since) {
      final end = since + longestWait;
      if (signalBy == Duration.zero) return end;
      final last = end + signalWait + afterSignalWait;
      final asked = signalBy + afterSignalWait;
      return asked < end ? end : (asked < last ? asked : last);
    }

    Duration? next;
    for (final v in _viewersOf(id)) {
      var changed = false;
      for (final MapEntry(key: entry, value: since)
          in v.unanswered.entries.toList()) {
        final slow = since + slowAfter;
        var at = endOf(since);
        if (at <= now) {
          v.readings[entry] = const NotReadable();
          changed = true;
          continue;
        }
        if (v == _bar && slow > now) {
          at = slow;
        } else if (v == _bar && !v.told.slow.contains(entry)) {
          changed = true;
        }
        if (next == null || at < next) next = at;
      }
      if (changed) _publish(v);
    }
    return next;
  }

  String? get _onBar => _bar.asks ? _bar.nodeId : null;

  /// Whether the projector [id] has a place among those asked at once.
  bool _mayAsk(String id) {
    final onBar = _onBar;
    return id == onBar ||
        _known.entries.where((k) => k.value.asking && k.key != onBar).length <
            mostOthers;
  }

  /// Asks for [entry], or for the lens without one.
  Future<void> _read(String nodeId, _Known known, LibraryEntry? entry) async {
    final node = _node(nodeId)!;
    final number = known.numberOf(lens: entry == null);
    known.asking = true;
    String? reply;
    try {
      reply = await _protocol.sendQuickQuery(
        node.ipAddress,
        node.port,
        node.login,
        node.password,
        entry?.query ?? kDetectedLensQuery,
      );
    } on StateError {
      // The protocol worker died, which it has logged: there is no answer.
    } finally {
      known.asking = false;
    }
    if (!ref.mounted) return;
    // An answer from before a send or a change of signal is dropped: what came
    // between has asked for everything again.
    if (known.numberOf(lens: entry == null) == number) {
      _onReply(nodeId, known, entry, reply);
    }
    // This one goes behind those that waited for its place.
    _waiting.toList().forEach(_pump);
    _pump(nodeId);
  }

  void _onReply(
    String nodeId,
    _Known known,
    LibraryEntry? entry,
    String? reply,
  ) {
    final viewers = [
      for (final v in _viewersOf(nodeId))
        if (v.asks) v,
    ];
    // Every further query would wait as long, or be refused the same way.
    if (reply == null || reply == 'ERRA') {
      known
        ..forget()
        ..sentNotReadable();
      for (final v in viewers) {
        v.showNotReadable();
        _publish(v);
      }
      return;
    }
    final now = _time.elapsed;
    if (entry == null) {
      final name = detectedLensIn(reply);
      known.lens = (name: name, at: now);
      for (final v in viewers) {
        if (!v.lensShown) continue;
        v.lens = name;
        _publish(v);
      }
      return;
    }
    final reading = readingOf(entry, reply, model: known.facts.model)!;
    known.values[entry.id] = (reading: reading, at: now);
    _judgeSent(nodeId, known, entry.id, reading);
    for (final v in viewers) {
      if (!v.shown.containsKey(entry.id)) continue;
      v.readings[entry.id] = reading;
      _publish(v);
    }
  }

  /// Compares [reading] with what was sent to the entry [id].
  void _judgeSent(
    String nodeId,
    _Known known,
    String id,
    PanelReading reading,
  ) {
    final sent = known.sent[id];
    if (sent == null) return;
    if (reading == sent.value) return known.endSent(id);
    if (reading is NotReadable) {
      sent
        ..outcome = SentOutcome.notReadable
        ..again?.cancel();
      return;
    }
    switch (sent.outcome) {
      // The first value after a time without one says nothing about the send.
      case SentOutcome.notReadable:
        known.endSent(id);
      case SentOutcome.notTaken:
        break;
      case SentOutcome.awaited:
        if (sent.lastLook) {
          sent.outcome = SentOutcome.notTaken;
        } else {
          // Waits for a pause in the commands like the rest of the page: while
          // they still come, "not taken" could be wrong the next moment.
          sent.again ??= Timer(secondLook, () {
            sent.lastLook = true;
            for (final v in sent.viewers) {
              v.pending.add(id);
            }
            _pump(nodeId);
          });
        }
    }
  }
}

/// What a projector's values depend on: when one of these changes, they are
/// asked again.
typedef _Facts = ({
  String address,
  int port,
  String login,
  String password,
  String model,
  bool readable,
  String signal,
  String input,
});

/// One that looks at a projector: the control bar or a web page.
class _Viewer {
  String? nodeId;

  /// What it wants to show; [shown] and [lensShown] are what there is of it
  /// on the projector.
  List<PanelItem> items = const [];
  bool wantsLens = false;

  /// When its projector has been the same for long enough to be asked.
  Duration settledAt = Duration.zero;

  /// The entries to show, in the order of the page, by id.
  Map<String, LibraryEntry> shown = const {};
  bool lensShown = false;

  /// What it shows by now. An old value stays while it is read again.
  final Map<String, PanelReading> readings = {};
  String? lens;

  /// The entries it shows without any reading, each with the time since when.
  final Map<String, Duration> unanswered = {};

  /// What is still to be asked for it.
  final Set<String> pending = {};

  /// What it was told last.
  PanelReadings told = const PanelReadings();
  void Function(PanelReadings readings)? onChange;
  void Function()? onEnd;

  bool get asks => shown.isNotEmpty || lensShown;

  void noteUnanswered(Duration now) {
    bool waits(String id) => shown.containsKey(id) && !readings.containsKey(id);
    unanswered.removeWhere((id, _) => !waits(id));
    for (final id in shown.keys) {
      if (waits(id)) unanswered.putIfAbsent(id, () => now);
    }
  }

  void clear() {
    unanswered.clear();
    pending.clear();
    shown = const {};
    lensShown = false;
    readings.clear();
    lens = null;
  }

  /// The projector says nothing: no value is shown and the rest is not asked.
  void showNotReadable() {
    pending.clear();
    for (final id in shown.keys) {
      readings[id] = const NotReadable();
    }
    lens = null;
  }
}

/// What the reader knows of one projector.
class _Known {
  _Known(this.facts);

  _Facts facts;

  /// A query of the reader is out.
  bool asking = false;

  /// Looks again whether the next query may go.
  Timer? next;

  /// Until when to wait for a signal after an input switch, or when it came;
  /// zero before the first switch.
  Duration signalBy = Duration.zero;

  /// Until when to wait for the next command.
  Duration quietBy = Duration.zero;

  /// The answers by entry id, each with its time.
  final Map<String, ({PanelReading reading, Duration at})> values = {};
  ({String? name, Duration at})? lens;

  /// The commands whose values are not answered yet, by entry id.
  final Map<String, _Sent> sent = {};

  /// The entries among the pending ones that go first, in the order their
  /// commands came, and do not wait for the commands to pause.
  final Set<String> justSent = {};

  /// Go up each time the values (or the lens) are forgotten: an answer to a
  /// query sent before is then no longer one.
  int _number = 0;
  int _lensNumber = 0;

  int numberOf({required bool lens}) => lens ? _lensNumber : _number;

  void forget({bool lens = true}) {
    values.clear();
    _number++;
    if (!lens) return;
    this.lens = null;
    _lensNumber++;
  }

  void endSent(String id) => sent.remove(id)?.again?.cancel();

  void clearSent() => sent.keys.toList().forEach(endSent);

  /// [viewer] no longer shows what was sent to it: all of it, or the entries
  /// [where] says so.
  void leaveSent(_Viewer viewer, {bool Function(String id)? where}) {
    for (final MapEntry(key: id, value: s) in sent.entries.toList()) {
      if (where != null && !where(id)) continue;
      s.viewers.remove(viewer);
      if (s.viewers.isEmpty) endSent(id);
    }
  }

  void sentNotReadable() {
    for (final s in sent.values) {
      s
        ..outcome = SentOutcome.notReadable
        ..again?.cancel();
    }
  }
}

/// A command that got through to a projector, until an answer shows it.
class _Sent {
  _Sent(this.value, this.viewers);

  final PanelReading value;

  /// Those that showed the entry when it was sent and do so still.
  final Set<_Viewer> viewers;

  SentOutcome outcome = SentOutcome.awaited;

  /// Reads the value once more.
  Timer? again;

  /// The next answer decides.
  bool lastLook = false;
}
