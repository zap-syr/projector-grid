import 'free_grid_size.dart';
import 'warp_codec.dart';
import 'warp_control_grid.dart';
import 'warp_curve_grid.dart';

/// The curve handles of one Free grid memory, as saved in the project: the
/// projector only ever holds the dense table, so the handles that produced it
/// are kept here, with what they belong to. [storedAt] is the memory's stored
/// time (GDTS1) at the Store that wrote them, in UTC; [columns] x [rows] is
/// the grid size they were drawn on.
class FreeGridMemoryCurves {
  const FreeGridMemoryCurves({
    required this.storedAt,
    required this.columns,
    required this.rows,
    required this.curves,
  });

  final DateTime storedAt;
  final int columns;
  final int rows;

  /// The curved edges; a straight edge is null.
  final WarpCurves curves;

  @override
  bool operator ==(Object other) =>
      other is FreeGridMemoryCurves &&
      other.storedAt.isAtSameMomentAs(storedAt) &&
      other.columns == columns &&
      other.rows == rows &&
      other.curves == curves;

  @override
  int get hashCode =>
      Object.hash(storedAt.millisecondsSinceEpoch, columns, rows, curves);
}

/// The handles of a projector's Free grid memories PC-1, PC-2 and PC-3. A
/// memory without curved edges has no entry.
class FreeGridCurves {
  const FreeGridCurves._(this._memories);

  /// The memories in the project file, by the key each is saved under.
  static const _keys = {
    WarpSlot.pc1: 'pc1',
    WarpSlot.pc2: 'pc2',
    WarpSlot.pc3: 'pc3',
  };

  /// Handles are saved to this many pixels.
  static const _precision = 100;

  final Map<WarpSlot, FreeGridMemoryCurves> _memories;

  /// The handles of [slot], or null.
  FreeGridMemoryCurves? operator [](WarpSlot slot) => _memories[slot];

  /// A copy with [slot] set to [memory], or cleared when it is null or has no
  /// curved edge. Null when no memory is left, so a node without handles holds
  /// no field at all.
  static FreeGridCurves? withMemory(
    FreeGridCurves? field,
    WarpSlot slot,
    FreeGridMemoryCurves? memory,
  ) {
    assert(_keys.containsKey(slot), 'only PC-1 to PC-3 have handles');
    final memories = {...?field?._memories};
    if (memory == null || memory.curves.curvedCount == 0) {
      memories.remove(slot);
    } else {
      memories[slot] = memory;
    }
    return memories.isEmpty ? null : FreeGridCurves._(memories);
  }

  @override
  bool operator ==(Object other) {
    if (other is! FreeGridCurves) return false;
    if (other._memories.length != _memories.length) return false;
    for (final MapEntry(:key, :value) in _memories.entries) {
      if (other._memories[key] != value) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hashAllUnordered(
    _memories.entries.map((e) => Object.hash(e.key, e.value)),
  );

  /// The JSON saved in the project, compact: per memory its stored time (UTC
  /// ISO 8601), grid size, and the edges as `hor` (one list per grid row, left
  /// to right) and `ver` (one list per row gap, top to bottom), a straight
  /// edge `null`, a curved one `[h1x, h1y, h2x, h2y]` rounded to 0.01 px.
  Map<String, Object?> toJson() => {
    for (final MapEntry(:key, :value) in _memories.entries)
      _keys[key]!: {
        'storedAt': value.storedAt.toUtc().toIso8601String(),
        'columns': value.columns,
        'rows': value.rows,
        'hor': [
          for (final row in value.curves.hor) [for (final e in row) _edge(e)],
        ],
        'ver': [
          for (final row in value.curves.ver) [for (final e in row) _edge(e)],
        ],
      },
  };

  /// The field read from [json]. Throws a [FormatException] when anything is
  /// off: the whole field is then dropped by the caller, never half used. A
  /// key that is not PC-1 to PC-3 is skipped (a newer app may add more).
  static FreeGridCurves fromJson(Object? json) {
    if (json is! Map) throw const FormatException('not an object');
    final memories = <WarpSlot, FreeGridMemoryCurves>{};
    for (final MapEntry(:key, :value) in _keys.entries) {
      final raw = json[value];
      if (raw == null) continue;
      memories[key] = _memory(raw, value);
    }
    if (memories.isEmpty) throw const FormatException('no memory');
    return FreeGridCurves._(memories);
  }

  static FreeGridMemoryCurves _memory(Object raw, String key) {
    if (raw is! Map) throw FormatException('$key is not an object');
    final stored = raw['storedAt'];
    final columns = raw['columns'];
    final rows = raw['rows'];
    if (stored is! String ||
        columns is! int ||
        rows is! int ||
        columns < freeGridMinPoints ||
        columns > warpGridMaxColumns ||
        rows < freeGridMinPoints ||
        rows > warpGridMaxRows) {
      throw FormatException('$key has a bad time or grid size');
    }
    final storedAt = DateTime.parse(stored);
    if (!storedAt.isUtc) throw FormatException('$key time is not UTC');
    final curves = WarpCurves(
      hor: _edges(raw['hor'], key, lists: rows, perList: columns - 1),
      ver: _edges(raw['ver'], key, lists: rows - 1, perList: columns),
    );
    if (curves.curvedCount == 0) throw FormatException('$key has no curve');
    return FreeGridMemoryCurves(
      storedAt: storedAt,
      columns: columns,
      rows: rows,
      curves: curves,
    );
  }

  static List<List<WarpEdgeCurve?>> _edges(
    Object? raw,
    String key, {
    required int lists,
    required int perList,
  }) {
    if (raw is! List || raw.length != lists) {
      throw FormatException('$key edges have the wrong shape');
    }
    return [
      for (final row in raw)
        if (row is List && row.length == perList)
          [for (final e in row) _readEdge(e, key)]
        else
          throw FormatException('$key edges have the wrong shape'),
    ];
  }

  static WarpEdgeCurve? _readEdge(Object? e, String key) {
    if (e == null) return null;
    if (e is! List || e.length != 4 || e.any((v) => v is! num || !v.isFinite)) {
      throw FormatException('$key has a bad edge');
    }
    return WarpEdgeCurve(
      h1x: (e[0] as num).toDouble(),
      h1y: (e[1] as num).toDouble(),
      h2x: (e[2] as num).toDouble(),
      h2y: (e[3] as num).toDouble(),
    );
  }

  static List<num>? _edge(WarpEdgeCurve? e) => e == null
      ? null
      : [_round(e.h1x), _round(e.h1y), _round(e.h2x), _round(e.h2y)];

  /// A whole number as an int, so `320.0` is saved as `320`.
  static num _round(double v) {
    final r = (v * _precision).round() / _precision;
    return r == r.truncateToDouble() ? r.toInt() : r;
  }
}

/// The handles saved for [slot], when they still describe what the projector
/// holds: only when the memory's stored time and the grid size are the ones
/// they were saved with. A memory stored elsewhere since, or resized, has
/// other handles in effect, so null.
WarpCurves? curvesForMemory(
  FreeGridCurves? field,
  WarpSlot slot,
  DateTime? storedAt,
  int columns,
  int rows,
) {
  final memory = field?[slot];
  if (memory == null || storedAt == null) return null;
  if (!memory.storedAt.isAtSameMomentAs(storedAt) ||
      memory.columns != columns ||
      memory.rows != rows) {
    return null;
  }
  return memory.curves;
}
