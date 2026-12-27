import 'package:flutter/foundation.dart';

import '../../../../../core/services/panasonic_protocol_service.dart';
import '../../../domain/blend_edge.dart';
import '../../../domain/edge_blend_limits.dart';
import '../../../domain/edge_blend_values.dart';
import '../../../domain/geometry_values.dart';
import '../../../domain/projector_node.dart';
import '../../../domain/serial_queue.dart';
import '../common/projector_settings_client.dart';
import 'black_level_state.dart';
import 'edge_blend_state.dart';

/// One projector in the Edge Blending dialog: its values, loading and
/// writes. A list of these is what lets the dialog take a second projector
/// later without changing the panels.
class EdgeBlendSide extends ChangeNotifier {
  EdgeBlendSide({required this.node, required this.client});

  final ProjectorNode node;
  final ProjectorSettingsClient client;

  /// Writes go out one at a time: two Start/Width writes racing each other
  /// can be refused (ER402) in an order the UI never showed.
  final _writes = SerialQueue();

  bool loading = true;
  bool unreachable = false;
  EdgeBlendRaster raster = edgeBlendRasterFor('');

  bool blackLoading = false;
  bool blackUnreachable = false;

  /// What the dialog shows, including drag previews not sent yet.
  _Values? _values;

  /// What the projector will hold once every queued write lands. A commit
  /// equal to it sends nothing (a stepper re-commits its value on blur).
  _Values? _target;

  EdgeBlendState get blend => _values!.blend;

  /// Null until the Black Level tab has loaded.
  BlackLevelState? get black => _values?.black;

  /// The Black Level mode for the tab's pill: read with the first load, so
  /// the pill is there before the tab is ever opened and its label doesn't
  /// shift when the tab loads.
  BlackLevelMode? get blackMode => black?.mode ?? _firstBlackMode;
  BlackLevelMode? _firstBlackMode;

  bool _disposed = false;

  /// Level tuples and Interlocked flags the projector did not report: what is
  /// shown for them is not its number.
  final _unreadLevels = <LevelSlot>{};
  final _unreadFlags = <LevelSlot>{};

  /// Levels being asked for: one read each at a time.
  final _asking = <LevelSlot>{};

  Set<LevelSlot> get unreadLevels => Set.of(_unreadLevels);

  bool isLevelUnread(LevelSlot slot) => _unreadLevels.contains(slot);

  bool isFlagUnread(LevelSlot slot) => _unreadFlags.contains(slot);

  Future<void> load() async {
    loading = true;
    unreachable = false;
    notifyListeners();
    final queries = edgeBlendQueries();
    final replies = await client.queryAll([...queries, _blackModeField.query]);
    if (_disposed) return;
    loading = false;
    if (replies.every((r) => r == null)) {
      unreachable = true;
    } else {
      final (state, raster) = parseEdgeBlendState(
        replies.sublist(0, queries.length),
      );
      _firstBlackMode = _blackModeField.parse(replies.last);
      _values = _Values(state, null);
      _target = _values;
      this.raster = raster;
    }
    notifyListeners();
  }

  /// The Black Level tab's ~17 queries, sent the first time it opens.
  Future<void> loadBlack() async {
    if (blackLoading) return;
    blackLoading = true;
    blackUnreachable = false;
    notifyListeners();
    final replies = await client.queryAllRetrying(blackLevelQueries());
    if (_disposed) return;
    blackLoading = false;
    if (replies.every((r) => r == null)) {
      blackUnreachable = true;
    } else {
      final state = parseBlackLevelState(replies);
      _unreadLevels.addAll(unreadLevelSlots(replies));
      _unreadFlags.addAll(unreadInterlockSlots(replies));
      _values = _values!.withBlack(state);
      _target = _target!.withBlack(state);
    }
    notifyListeners();
  }

  void setMode(EdgeBlendMode mode) => _set(_modeField, mode);

  void setMarkers(bool on) => _set(_markersField, on);

  void setAutoPattern(bool on) => _set(_autoPatternField, on);

  void setEnabled(BlendEdge edge, bool on) => _set(_enabledField(edge), on);

  void setBlackMode(BlackLevelMode mode) => _set(_blackModeField, mode);

  /// Shows [v] without sending it — slider and handle drags call this on
  /// every move, then [commit] once at the end.
  void preview(BlendEdge edge, EdgePart part, int v) {
    _values = _partField(edge, part).set(_values!, v);
    notifyListeners();
  }

  void commit(BlendEdge edge, EdgePart part) => _send(_partField(edge, part));

  /// Takes back what a drag showed and will not commit.
  void dropPreview() {
    _values = _target;
    notifyListeners();
  }

  /// Start and Width to 0. Width goes first, but both only shrink, so
  /// neither write can be out of range in either order.
  void resetEdge(BlendEdge edge) {
    preview(edge, EdgePart.width, 0);
    preview(edge, EdgePart.start, 0);
    commit(edge, EdgePart.width);
    commit(edge, EdgePart.start);
  }

  void resetBorder(BlendEdge edge) {
    preview(edge, EdgePart.border, 0);
    commit(edge, EdgePart.border);
  }

  /// Like [preview]; while Interlocked any channel moves the others. A level
  /// that was not read stays as it is and is asked for.
  void previewLevel(LevelSlot slot, RgbChannel channel, int v) {
    if (isLevelUnread(slot)) return askLevel(slot);
    final level = black![slot].withChannel(channel, v);
    _values = _values!.withBlack(black!.withLevel(slot, level));
    notifyListeners();
  }

  /// Shows a whole tuple at once, as a linked level mirrors the other
  /// projector's (the channel-wise [previewLevel] would apply this side's
  /// own Interlocked to it).
  void previewLevelValue(LevelSlot slot, Rgbw value) {
    _values = _levelField(slot).set(_values!, value);
    notifyListeners();
  }

  void commitLevel(LevelSlot slot) {
    if (!isLevelUnread(slot)) _send(_levelField(slot));
  }

  /// Takes over the linked projector's level, [interlocked] only when its
  /// flag was read. Only what differs is written, except onto what was not
  /// read here: the shown number is not this projector's.
  void copyLevel(LevelSlot slot, Rgbw value, {bool? interlocked}) {
    if (interlocked != null) {
      final flag = _interlockField(slot);
      _values = flag.set(_values!, interlocked);
      _send(flag, always: _unreadFlags.remove(slot));
    }
    final field = _levelField(slot);
    _values = field.set(_values!, value);
    notifyListeners();
    _send(field, always: isLevelUnread(slot));
  }

  /// Writes the flag, then the tuple: ON evens R, G, B and W out to R, OFF
  /// sets W to 0. A tuple already like that isn't sent again. A level that
  /// was not read keeps flag and tuple, and is asked for.
  void setInterlocked(LevelSlot slot, bool on) {
    if (isLevelUnread(slot)) return askLevel(slot);
    _unreadFlags.remove(slot);
    _set(_interlockField(slot), on);
    _set(_levelField(slot), black![slot].withInterlocked(on).value);
  }

  /// A level that was not read is not changed: the try to change it asks for
  /// it, in turn with the writes.
  void askLevel(LevelSlot slot) {
    if (!isLevelUnread(slot) || !_asking.add(slot)) return;
    _writes.run(
      () => _readLevel(slot).whenComplete(() => _asking.remove(slot)),
    );
  }

  Future<void> _readLevel(LevelSlot slot) async {
    // A linked level may have been written here meanwhile.
    if (_disposed || !isLevelUnread(slot)) return;
    final field = _levelField(slot);
    final value = field.parse(await client.query(field.query));
    if (_disposed) return;
    if (value == null) return client.onFailure(field.query);
    final flag = _interlockField(slot);
    final interlocked = isFlagUnread(slot)
        ? flag.parse(await client.query(flag.query))
        : null;
    // A write queued behind this read decides what the projector holds.
    if (_disposed || (_pending[field.query] ?? 0) > 0) return;
    if (interlocked != null) {
      _unreadFlags.remove(slot);
      _values = flag.set(_values!, interlocked);
      _target = flag.set(_target!, interlocked);
    }
    _unreadLevels.remove(slot);
    _values = field.set(_values!, value);
    _target = field.set(_target!, value);
    notifyListeners();
  }

  /// The last Auto test pattern write was refused with ER401: the projector
  /// does that while a test pattern is on, so the panel says so instead
  /// of reporting a failure. Cleared by the next accepted write.
  bool autoPatternRefused = false;

  void _set<T>(_Field<T> field, T v) {
    _values = field.set(_values!, v);
    notifyListeners();
    _send(field);
  }

  /// Queues a write of what [field] shows, unless the projector holds that
  /// already ([always] sends it even so).
  void _send<T>(_Field<T> field, {bool always = false}) {
    final v = field.get(_values!);
    final before = field.get(_target!);
    if (!always && before == v) return;
    _target = field.set(_target!, v);
    _pending.update(field.query, (n) => n + 1, ifAbsent: () => 1);
    _writes.run(() => _write(field, v, before));
  }

  /// The projector's tuple for [query] is known from now on.
  void _markRead(String query) {
    final unread = _unreadLevels.length;
    _unreadLevels.removeWhere((slot) => slot.query == query);
    if (_unreadLevels.length != unread) notifyListeners();
  }

  /// Queued or running writes per field (keyed by its query): a failed
  /// write only touches the field when no later one will overwrite it.
  final _pending = <String, int>{};

  bool _isLastWrite<T>(_Field<T> field) => _pending[field.query] == 1;

  Future<void> _write<T>(_Field<T> field, T v, T before) async {
    final cmd = field.command(v);
    try {
      final reply = await client.writeRawWithCode(cmd);
      if (_disposed) return;
      if (reply == null) {
        // No reply, already reported by the client. The projector still
        // holds the old value, so re-entering [v] has to send it again.
        if (_isLastWrite(field)) _target = field.set(_target!, before);
        return;
      }
      if (identical(field, _autoPatternField)) {
        autoPatternRefused = reply == 'ER401';
        notifyListeners();
      }
      if (!PanasonicProtocolService.isErrorCode(reply)) {
        return _markRead(field.query);
      }
      // ER402 is an out-of-range value the limits didn't foresee:
      // expected often enough not to be worth a notice, the read-back shows
      // the result. ER401 on Auto test pattern is [autoPatternRefused].
      if (reply != 'ER402' && !autoPatternRefused) client.onFailure(cmd);
      // A later write to this field decides what the projector ends up
      // with; reading back now would show a value about to be replaced.
      if (!_isLastWrite(field)) return;
      final actual = field.parse(await client.query(field.query));
      if (_disposed || !_isLastWrite(field)) return;
      if (actual == null) {
        _target = field.set(_target!, before);
        return;
      }
      _values = field.set(_values!, actual);
      _target = field.set(_target!, actual);
      _markRead(field.query);
      notifyListeners();
    } finally {
      _pending.update(field.query, (n) => n - 1);
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// Both tabs' values. [black] stays null until that tab loads; its fields
/// are only reachable from the tab, so they never see it null.
@immutable
class _Values {
  const _Values(this.blend, this.black);

  final EdgeBlendState blend;
  final BlackLevelState? black;

  _Values withBlend(EdgeBlendState s) => _Values(s, black);

  _Values withBlack(BlackLevelState s) => _Values(blend, s);
}

/// One writable value: how to send it, read it back and where it lives in
/// [_Values].
class _Field<T> {
  const _Field({
    required this.query,
    required this.parse,
    required this.command,
    required this.get,
    required this.set,
  });

  final String query;
  final T? Function(String? reply) parse;
  final String Function(T v) command;
  final T Function(_Values s) get;
  final _Values Function(_Values s, T v) set;
}

_Field<T> _blendField<T>({
  required String query,
  required T? Function(String? reply) parse,
  required String Function(T v) command,
  required T Function(EdgeBlendState s) get,
  required EdgeBlendState Function(EdgeBlendState s, T v) set,
}) => _Field<T>(
  query: query,
  parse: parse,
  command: command,
  get: (s) => get(s.blend),
  set: (s, v) => s.withBlend(set(s.blend, v)),
);

_Field<T> _blackField<T>({
  required String query,
  required T? Function(String? reply) parse,
  required String Function(T v) command,
  required T Function(BlackLevelState s) get,
  required BlackLevelState Function(BlackLevelState s, T v) set,
}) => _Field<T>(
  query: query,
  parse: parse,
  command: command,
  get: (s) => get(s.black!),
  set: (s, v) => s.withBlack(set(s.black!, v)),
);

bool? _parseFlag(String? reply, String key) {
  final v = parseKeyedInt(reply, key);
  return v == null ? null : v == 1;
}

final _modeField = _blendField<EdgeBlendMode>(
  query: 'QVX:EDBI0',
  parse: (r) {
    final v = parseKeyedInt(r, 'EDBI0');
    return v == null ? null : EdgeBlendMode.fromProtocol(v);
  },
  command: (m) => 'VXX:EDBI0=${formatNtInt(m.index)}',
  get: (s) => s.mode,
  set: (s, m) => s.copyWith(mode: m),
);

final _markersField = _blendField<bool>(
  query: 'QGM',
  parse: (r) => _parseFlag(r, 'GM'),
  command: (on) => 'VGM:${on ? 1 : 0}',
  get: (s) => s.markers,
  set: (s, on) => s.copyWith(markers: on),
);

final _autoPatternField = _blendField<bool>(
  query: 'QVX:EATI1',
  parse: (r) => _parseFlag(r, 'EATI1'),
  command: (on) => 'VXX:EATI1=${formatNtInt(on ? 1 : 0)}',
  get: (s) => s.autoPattern,
  set: (s, on) => s.copyWith(autoPattern: on),
);

_Field<bool> _enabledField(BlendEdge edge) => _blendField<bool>(
  query: 'Q${edge.enableCmd}',
  parse: (r) => _parseFlag(r, edge.enableCmd),
  command: (on) => 'V${edge.enableCmd}:${on ? 1 : 0}',
  get: (s) => s[edge].enabled,
  set: (s, on) => s.withEdge(edge, s[edge].copyWith(enabled: on)),
);

_Field<int> _partField(BlendEdge edge, EdgePart part) => switch (part) {
  EdgePart.start => _blendField<int>(
    query: 'Q${edge.startCmd}',
    parse: (r) => parseKeyedInt(r, edge.startCmd),
    command: (v) => 'V${edge.startCmd}:${formatNt4(v)}',
    get: (s) => s[edge].start,
    set: (s, v) => s.withEdge(edge, s[edge].copyWith(start: v)),
  ),
  EdgePart.width => _blendField<int>(
    query: 'QVX:${edge.widthKey}',
    parse: (r) => parseKeyedInt(r, edge.widthKey),
    command: (v) => 'VXX:${edge.widthKey}=${formatNtInt(v)}',
    get: (s) => s[edge].width,
    set: (s, v) => s.withEdge(edge, s[edge].copyWith(width: v)),
  ),
  EdgePart.border => _blendField<int>(
    query: 'Q${edge.borderCmd}',
    parse: (r) => parseKeyedInt(r, edge.borderCmd),
    command: (v) => 'V${edge.borderCmd}:${formatNt4(v)}',
    get: (s) => s[edge].border,
    set: (s, v) => s.withEdge(edge, s[edge].copyWith(border: v)),
  ),
};

final _blackModeField = _blackField<BlackLevelMode>(
  query: 'QVX:EBMI1',
  parse: (r) {
    final v = parseKeyedInt(r, 'EBMI1');
    return v == null ? null : BlackLevelMode.fromProtocol(v);
  },
  command: (m) => 'VXX:EBMI1=${formatNtInt(m.index)}',
  get: (s) => s.mode,
  set: (s, m) => s.copyWith(mode: m),
);

_Field<Rgbw> _levelField(LevelSlot slot) => _blackField<Rgbw>(
  query: slot.query,
  parse: parseRgbw,
  command: slot.command,
  get: (s) => s[slot].value,
  set: (s, v) => s.withLevel(slot, s[slot].copyWith(value: v)),
);

_Field<bool> _interlockField(LevelSlot slot) => _blackField<bool>(
  query: 'QVX:${slot.interlockKey}',
  parse: (r) => _parseFlag(r, slot.interlockKey),
  command: (on) => 'VXX:${slot.interlockKey}=${formatNtInt(on ? 1 : 0)}',
  get: (s) => s[slot].interlocked,
  set: (s, on) => s.withLevel(slot, s[slot].copyWith(interlocked: on)),
);
