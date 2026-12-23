import 'dart:async';
import 'dart:math';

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

/// Reads what the one selected projector has now for the panel items on
/// screen, and the name of its detected lens.
///
/// A part of the control bar says what it shows with [show] and takes it back
/// with [hide]; while no part shows anything, nothing is read and no timer
/// runs. It reads [settle] after the selection came to rest, when something
/// new is shown (only that), after any command that got through to the
/// projector, when its signal or input changed, and after every regular poll.
///
/// After a command only the item it belongs to is read right away. The rest
/// waits until no command has reached the projector for [settle], so a fader
/// that streams values costs one query for each and the page once at its end.
/// Commands that move the lens are left out altogether.
///
/// One query at a time per projector, and only while nothing else of the app
/// talks to it: the reader looks at [WorkspaceNotifier.isNodeBusy] before each
/// query. It never claims the projector, as the regular poll would then leave
/// it out for a whole cycle. It sends nothing but the entries' queries and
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

  /// Stands for the detected lens among the entry ids to read.
  static const _lensId = '#lens';

  late PanasonicProtocolService _protocol;

  // A stopwatch, so a change of the computer's clock stops no reading.
  final Stopwatch _time = clock.stopwatch()..start();

  StreamSubscription<({String nodeId, String cmd})>? _commands;

  /// What each part of the bar shows.
  final Map<Object, ({List<PanelItem> items, bool lens})> _parts = {};
  bool _updateDue = false;

  /// What is remembered of each projector.
  final Map<String, _Known> _known = {};

  /// The one selected projector.
  String? _targetId;
  Duration _settledAt = Duration.zero;

  /// The entries to show for the target, in the order of the page, by id.
  Map<String, LibraryEntry> _shown = const {};
  bool _lensShown = false;

  final Map<String, PanelReading> _readings = {};
  final Map<String, _Sent> _sent = {};
  String? _lens;

  /// What is still to be asked. The entries in [_justSent] go first, in the
  /// order their commands came, and do not wait for the commands to pause.
  final Set<String> _pending = {};
  final Set<String> _justSent = {};
  Timer? _next;

  @override
  PanelReadings build() {
    _protocol = ref.read(protocolServiceProvider);
    ref.onDispose(() {
      _commands?.cancel();
      _next?.cancel();
      for (final s in _sent.values) {
        s.again?.cancel();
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
      if (ref.mounted) _update();
    });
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

  ProjectorNode? _node(String id) =>
      ref.read(workspaceProvider).where((n) => n.id == id).firstOrNull;

  bool get _asked => _shown.isNotEmpty || _lensShown;

  void _onWorkspace() {
    final nodes = ref.read(workspaceProvider);
    var changed = false;
    if (_known.isNotEmpty) {
      final byId = {for (final n in nodes) n.id: n};
      for (final MapEntry(key: id, value: known) in _known.entries.toList()) {
        final node = byId[id];
        if (node == null) {
          known.forget();
          // Kept while its query is out: an undo can bring it back meanwhile.
          if (!known.asking) _known.remove(id);
          continue;
        }
        final facts = _factsOf(node);
        final before = known.facts;
        if (facts == before) continue;
        known
          ..facts = facts
          ..forget();
        if (facts.signal != before.signal &&
            signalReadingOf(facts.signal) == SignalReading.present) {
          known.signalBy = Duration.zero;
        }
        if (id == _targetId) changed = true;
      }
    }

    final selected = ref.read(selectionProvider);
    final targets = [
      if (selected.isNotEmpty)
        for (final n in nodes)
          if (selected.contains(n.id)) n,
    ];
    final target = targets.length == 1 ? targets.single : null;
    if (target?.id != _targetId) {
      _forgetOld();
      _targetId = target?.id;
      if (target != null) {
        _known.putIfAbsent(target.id, () => _Known(_factsOf(target)));
      }
      _clear();
      changed = true;
    }
    if (!changed) return;
    _settledAt = _time.elapsed + settle;
    // What was sent before the signal, the input or the power changed says
    // nothing about the values after it.
    _clearSent();
    _update(all: true);
  }

  /// Drops the projectors nothing is known about any more.
  void _forgetOld() {
    final now = _time.elapsed;
    _known.removeWhere(
      (_, k) =>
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
    if (c.nodeId != _targetId || !_asked || !known.facts.readable) return;

    if (switchesInput) {
      // The old input's values are not the new one's, and the wait is long.
      _readings.clear();
      _clearSent();
    }
    final sentTo = _shown.values.where((e) => entrySends(e, cmd)).firstOrNull;
    if (sentTo != null) {
      _endSent(sentTo.id);
      final value = readingAfter(sentTo, cmd, model: known.facts.model);
      if (value != null) _sent[sentTo.id] = _Sent(value);
      _justSent.add(sentTo.id);
    }
    _pending.addAll(_shown.keys);
    _publish();
    _pump();
  }

  void _readAll() {
    if (!_asked || !_known[_targetId]!.facts.readable) return;
    _pending.addAll(_shown.keys);
    if (_lensShown) _pending.add(_lensId);
    _pump();
  }

  /// Works out what is shown for the target and what of it has to be read:
  /// what was not shown before, or [all] of it.
  void _update({bool all = false}) {
    final known = _known[_targetId];
    final before = _shown;
    final lensBefore = _lensShown;
    _shown = known == null ? const {} : _entriesToShow(known.facts);
    _lensShown = known != null && _parts.values.any((p) => p.lens);
    if (known == null || !_asked) {
      _clear();
      _publish();
      return;
    }

    _readings.removeWhere((id, _) => !_shown.containsKey(id));
    _sent.keys.toSet().difference(_shown.keys.toSet()).forEach(_endSent);
    if (!known.facts.readable) {
      _showNotReadable();
      _publish();
      return;
    }
    final now = _time.elapsed;
    for (final id in _shown.keys) {
      final value = known.values[id];
      if (value != null && now - value.at <= keepFor) {
        _readings.putIfAbsent(id, () => value.reading);
      }
    }
    final lens = known.lens;
    if (!_lensShown) {
      _lens = null;
    } else if (!lensBefore && lens != null && now - lens.at <= keepFor) {
      _lens = lens.name;
    }

    _pending.removeWhere(
      (id) => id == _lensId ? !_lensShown : !_shown.containsKey(id),
    );
    _justSent.retainAll(_pending);
    _pending.addAll(_shown.keys.where((id) => all || !before.containsKey(id)));
    if (_lensShown && (all || !lensBefore)) _pending.add(_lensId);
    _publish();
    _pump();
  }

  Map<String, LibraryEntry> _entriesToShow(_Facts facts) {
    final target = PanelTargets([
      (id: _targetId!, model: facts.model, address: facts.address),
    ]);
    return {
      for (final part in _parts.values)
        for (final item in part.items)
          if (item.libraryEntry case final entry?
              when entry.query != null &&
                  !panelItemSupport(item, target).disabled)
            entry.id: entry,
    };
  }

  /// Nothing is shown and nothing is to be read.
  void _clear() {
    _next?.cancel();
    _next = null;
    _pending.clear();
    _justSent.clear();
    _shown = const {};
    _lensShown = false;
    _readings.clear();
    _clearSent();
    _lens = null;
  }

  void _clearSent() => _sent.keys.toList().forEach(_endSent);

  void _endSent(String id) => _sent.remove(id)?.again?.cancel();

  /// The projector says nothing: no value is shown and the rest is not asked.
  void _showNotReadable() {
    _next?.cancel();
    _next = null;
    _pending.clear();
    _justSent.clear();
    for (final id in _shown.keys) {
      _readings[id] = const NotReadable();
    }
    for (final s in _sent.values) {
      s
        ..outcome = SentOutcome.notReadable
        ..again?.cancel();
    }
    _lens = null;
  }

  void _publish() {
    final next = _asked
        ? PanelReadings(
            projectorId: _targetId,
            values: {
              for (final id in _shown.keys)
                if (_readings[id] != null || _sent[id] != null)
                  id: PanelValue(
                    reading: _readings[id],
                    sent: switch (_sent[id]) {
                      final s? => SentValue(s.value, s.outcome),
                      null => null,
                    },
                  ),
            },
            lens: _lens,
          )
        : const PanelReadings();
    if (next != state) state = next;
  }

  /// Sends the next query, or waits until it may go.
  void _pump() {
    _next?.cancel();
    _next = null;
    final id = _targetId;
    final known = _known[id];
    // A query that is out comes back here.
    if (id == null || known == null || _pending.isEmpty || known.asking) return;
    final sent = _justSent.firstOrNull;
    final wait =
        [
          _settledAt,
          known.signalBy,
          if (sent == null) known.quietBy,
        ].map((at) => at.inMicroseconds).reduce(max) -
        _time.elapsedMicroseconds;
    if (wait > 0) {
      _next = Timer(Duration(microseconds: wait), _pump);
    } else if (ref.read(workspaceProvider.notifier).isNodeBusy(id)) {
      _next = Timer(busyCheck, _pump);
    } else {
      final what =
          sent ??
          _shown.keys.firstWhere(_pending.contains, orElse: () => _lensId);
      _justSent.remove(what);
      _pending.remove(what);
      unawaited(_read(id, known, what));
    }
  }

  Future<void> _read(String nodeId, _Known known, String what) async {
    final node = _node(nodeId)!;
    final entry = _shown[what];
    final number = known.numberOf(lens: entry == null);
    known.asking = true;
    final String? reply;
    try {
      reply = await _protocol.sendQuickQuery(
        node.ipAddress,
        node.port,
        node.login,
        node.password,
        entry?.query ?? kDetectedLensQuery,
      );
    } finally {
      known.asking = false;
    }
    if (!ref.mounted) return;
    // An answer from before a send or a change of signal is dropped: what came
    // between has asked for everything again.
    if (known.numberOf(lens: entry == null) == number) {
      _onReply(nodeId, known, entry, reply);
    }
    _pump();
  }

  void _onReply(
    String nodeId,
    _Known known,
    LibraryEntry? entry,
    String? reply,
  ) {
    final onScreen = nodeId == _targetId && _asked;
    // Every further query would wait as long, or be refused the same way.
    if (reply == null || reply == 'ERRA') {
      known.forget();
      if (!onScreen) return;
      _showNotReadable();
      _publish();
      return;
    }
    final now = _time.elapsed;
    if (entry == null) {
      final name = detectedLensIn(reply);
      known.lens = (name: name, at: now);
      if (!onScreen || !_lensShown) return;
      _lens = name;
    } else {
      final reading = readingOf(entry, reply, model: known.facts.model)!;
      known.values[entry.id] = (reading: reading, at: now);
      if (!onScreen || !_shown.containsKey(entry.id)) return;
      _readings[entry.id] = reading;
      _judgeSent(entry.id, reading);
    }
    _publish();
  }

  /// Compares [reading] with what was sent to the entry [id].
  void _judgeSent(String id, PanelReading reading) {
    final sent = _sent[id];
    if (sent == null) return;
    if (reading == sent.value) return _endSent(id);
    if (reading is NotReadable) {
      sent
        ..outcome = SentOutcome.notReadable
        ..again?.cancel();
      return;
    }
    switch (sent.outcome) {
      // The first value after a time without one says nothing about the send.
      case SentOutcome.notReadable:
        _endSent(id);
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
            _pending.add(id);
            _pump();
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

/// What the reader remembers of one projector.
class _Known {
  _Known(this.facts);

  _Facts facts;

  /// A query of the reader is out.
  bool asking = false;

  /// Until when to wait for a signal after an input switch.
  Duration signalBy = Duration.zero;

  /// Until when to wait for the next command.
  Duration quietBy = Duration.zero;

  /// The answers by entry id, each with its time.
  final Map<String, ({PanelReading reading, Duration at})> values = {};
  ({String? name, Duration at})? lens;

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
}

/// A command that got through to the target, until an answer shows it.
class _Sent {
  _Sent(this.value);

  final PanelReading value;
  SentOutcome outcome = SentOutcome.awaited;

  /// Reads the value once more.
  Timer? again;

  /// The next answer decides.
  bool lastLook = false;
}
