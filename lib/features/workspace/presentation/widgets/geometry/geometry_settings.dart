import 'dart:math' as math;
import 'dart:ui' show Offset;

import 'package:flutter/foundation.dart';

import '../../../domain/geometry_corners.dart';
import '../../../domain/geometry_modes.dart';

/// Degrees go out with one decimal; slider positions drift otherwise.
double roundDegrees(double v) => double.parse(v.toStringAsFixed(1));

/// The numbers of a correction as last read or set.
abstract class GeometryRegisters {
  /// Registers the projector did not report: the default shown for one is not
  /// its number, so nothing sends it until it is read or reset.
  final unread = <String>{};

  /// Takes [value] as the number in [key].
  void set(String key, double value);

  /// The replies of a load, null for none.
  void load(Map<String, num?> replies) {
    for (final MapEntry(:key, :value) in replies.entries) {
      if (value == null) {
        unread.add(key);
      } else {
        set(key, value.toDouble());
      }
    }
  }
}

/// Keystone registers as last read or set. The dialog rebuilds on each
/// change, so the preview follows the sliders.
class KeystoneSettings extends GeometryRegisters {
  double throwRatio = 1.5; // GMKS0
  int verticalBalance = 0; // GMKI4
  int horizontalBalance = 0; // GMKI7
  double vertical = 0; // GMKS8
  double horizontal = 0; // GMKS9

  @override
  void set(String key, double value) {
    switch (key) {
      case 'GMKS0':
        throwRatio = value;
      case 'GMKI4':
        verticalBalance = value.round();
      case 'GMKI7':
        horizontalBalance = value.round();
      case 'GMKS8':
        vertical = value;
      case 'GMKS9':
        horizontal = value;
    }
  }

  /// What Reset writes (keystoneResetRegisters); the throw ratio stays.
  void resetCorrection() {
    for (final (key, _) in keystoneResetRegisters) {
      set(key, 0);
      unread.remove(key);
    }
  }
}

/// Curved Correction registers as last read or set.
class CurvedSettings extends GeometryRegisters {
  double throwRatio = 1.5; // GMCS0
  int verticalBalance = 0; // GMCI2
  int verticalArc = 0; // GMCI3
  int horizontalBalance = 0; // GMCI6
  int horizontalArc = 0; // GMCI7
  double vertical = 0; // GMCS8
  double horizontal = 0; // GMCS9
  bool keepAspect = false; // GMCIA

  @override
  void set(String key, double value) {
    switch (key) {
      case 'GMCS0':
        throwRatio = value;
      case 'GMCI2':
        verticalBalance = value.round();
      case 'GMCI3':
        verticalArc = value.round();
      case 'GMCI6':
        horizontalBalance = value.round();
      case 'GMCI7':
        horizontalArc = value.round();
      case 'GMCS8':
        vertical = value;
      case 'GMCS9':
        horizontal = value;
    }
  }

  /// What Reset writes (curvedResetRegisters); throw ratio and aspect stay.
  void resetCorrection() {
    for (final (key, _) in curvedResetRegisters) {
      set(key, 0);
      unread.remove(key);
    }
  }
}

/// Corner Correction values and the corner selection, shared by the canvas
/// and the controls card. A listenable rather than dialog state: a drag
/// repaints the canvas and the corner fields many times a second, and the
/// rest of the dialog doesn't need to rebuild for it.
class CornerModel extends ChangeNotifier {
  /// Tier A: the wider inward range. Set once the model is known.
  bool extended = false;

  /// The projector did not report its model: [extended] may be wrongly off,
  /// so a corner it reported past the range keeps its number.
  bool modelUnknown = false;

  /// Corner registers as the projector reported them.
  final Map<String, int> _reported = {};

  CornerRange rangeH(GeometryCorner c) =>
      _reaching(cornerRangeH(c, extended: extended), _reported[c.hKey]);

  CornerRange rangeV(GeometryCorner c) =>
      _reaching(cornerRangeV(c, extended: extended), _reported[c.vKey]);

  CornerRange _reaching(CornerRange r, int? value) {
    if (!modelUnknown || value == null) return r;
    return (min: math.min(r.min, value), max: math.max(r.max, value));
  }

  int _heldH(GeometryCorner c, int raw) =>
      raw.clamp(rangeH(c).min, rangeH(c).max);

  int _heldV(GeometryCorner c, int raw) =>
      raw.clamp(rangeV(c).min, rangeV(c).max);

  final Map<GeometryCorner, int> _h = {
    for (final c in GeometryCorner.values) c: 0,
  };
  final Map<GeometryCorner, int> _v = {
    for (final c in GeometryCorner.values) c: 0,
  };

  /// Linearity (GMFI5, GMFIA) and Pincushion (GMFIB to GMFIE).
  final Map<String, int> _shape = {for (final k in shapeKeys) k: 0};
  bool _manual = false; // GMFIF

  final Set<GeometryCorner> _selected = {};

  /// Corner registers the projector did not report. They show 0, which is not
  /// the projector's number: nothing moves or sends them until they are read
  /// or the user resets them.
  final Set<String> _unread = {};

  /// Unread registers an arrow key or a drag asked to move.
  final Set<String> _wanted = {};

  static const shapeKeys = [
    'GMFI5',
    'GMFIA',
    'GMFIB',
    'GMFIC',
    'GMFID',
    'GMFIE',
  ];

  int h(GeometryCorner c) => _h[c]!;
  int v(GeometryCorner c) => _v[c]!;
  int shape(String key) => _shape[key]!;
  bool get manual => _manual;
  Set<GeometryCorner> get selected => Set.unmodifiable(_selected);
  bool isSelected(GeometryCorner c) => _selected.contains(c);
  bool isMoved(GeometryCorner c) => _h[c] != 0 || _v[c] != 0;

  Offset positionOf(GeometryCorner c) =>
      cornerCanvasPosition(c, _h[c]!, _v[c]!, extended: extended);

  bool isUnread(String key) => _unread.contains(key);
  Set<String> get unread => Set.of(_unread);

  /// The unread registers a move was meant for, handed out once.
  Set<String> takeWanted() {
    final wanted = Set.of(_wanted);
    _wanted.clear();
    return wanted;
  }

  /// The late answer for [key]: taken only while the register is still unread,
  /// so it never undoes a reset.
  void read(String key, int value) {
    if (!_unread.remove(key)) return;
    _reported[key] = value;
    for (final c in GeometryCorner.values) {
      if (c.hKey == key) _h[c] = value;
      if (c.vKey == key) _v[c] = value;
    }
    notifyListeners();
  }

  /// The `GMFI` pair that sends [c]'s position, H first, without what was not
  /// read.
  List<(String, int)> commandsFor(GeometryCorner c) => [
    if (!isUnread(c.hKey)) (c.hKey, _h[c]!),
    if (!isUnread(c.vKey)) (c.vKey, _v[c]!),
  ];

  List<(String, int)> commandsForSelected() => [
    for (final c in GeometryCorner.values)
      if (_selected.contains(c)) ...commandsFor(c),
  ];

  /// Values from a load by raw register, without what got no reply.
  void load(Map<String, int> values) {
    _unread
      ..clear()
      ..addAll([
        for (final c in GeometryCorner.values) ...[c.hKey, c.vKey],
      ])
      ..removeAll(values.keys);
    _reported
      ..clear()
      ..addAll(values);
    for (final c in GeometryCorner.values) {
      _h[c] = values[c.hKey] ?? 0;
      _v[c] = values[c.vKey] ?? 0;
    }
    for (final k in shapeKeys) {
      _shape[k] = values[k] ?? 0;
    }
    _manual = (values['GMFIF'] ?? 0) == 1;
    notifyListeners();
  }

  void setRaw(GeometryCorner c, {int? h, int? v}) {
    if (h != null) {
      _h[c] = _heldH(c, h);
      _unread.remove(c.hKey);
    }
    if (v != null) {
      _v[c] = _heldV(c, v);
      _unread.remove(c.vKey);
    }
    notifyListeners();
  }

  /// Moves every corner in [starts] to its start plus [delta] (canvas
  /// pixels), each held inside its own bounds. The registers in [still] were
  /// unread when the drag began: they stand still for all of it, so a read
  /// that lands meanwhile makes no jump.
  void dragFrom(
    Map<GeometryCorner, Offset> starts,
    Offset delta, {
    Set<String> still = const {},
  }) {
    for (final MapEntry(key: c, value: start) in starts.entries) {
      var (h, v) = cornerRawFromCanvas(c, start + delta, extended: extended);
      if (modelUnknown) {
        // Held to [rangeH], which may reach past the drawn bounds.
        final (rawH, rawV) = cornerRawAt(c, start + delta, extended: extended);
        (h, v) = (_heldH(c, rawH), _heldV(c, rawV));
      }
      if (!still.contains(c.hKey)) {
        _h[c] = h;
      } else if (delta.dx != 0) {
        _wanted.add(c.hKey);
      }
      if (!still.contains(c.vKey)) {
        _v[c] = v;
      } else if (delta.dy != 0) {
        _wanted.add(c.vKey);
      }
    }
    notifyListeners();
  }

  /// One raw unit per arrow key for every selected corner. Raising H moves
  /// any corner right and raising V moves it down, so one signed pair works
  /// for all four, also on the doubled inward scale of Tier A.
  void step(int dh, int dv) {
    for (final c in _selected) {
      if (!isUnread(c.hKey)) {
        _h[c] = _heldH(c, _h[c]! + dh);
      } else if (dh != 0) {
        _wanted.add(c.hKey);
      }
      if (!isUnread(c.vKey)) {
        _v[c] = _heldV(c, _v[c]! + dv);
      } else if (dv != 0) {
        _wanted.add(c.vKey);
      }
    }
    notifyListeners();
  }

  void resetCorner(GeometryCorner c) => setRaw(c, h: 0, v: 0);

  void resetAllCorners() {
    _unread.clear();
    for (final c in GeometryCorner.values) {
      _h[c] = 0;
      _v[c] = 0;
    }
    notifyListeners();
  }

  void setShape(String key, int value) {
    _shape[key] = value;
    notifyListeners();
  }

  set manual(bool value) {
    _manual = value;
    notifyListeners();
  }

  /// [additive] (Ctrl, Cmd or Shift held) toggles [c]; otherwise it becomes
  /// the only selected corner.
  void select(GeometryCorner c, {required bool additive}) {
    if (additive) {
      if (!_selected.add(c)) _selected.remove(c);
    } else {
      _selected
        ..clear()
        ..add(c);
    }
    notifyListeners();
  }

  /// Adds [c] without toggling (a drag that starts on it).
  void include(GeometryCorner c, {required bool additive}) {
    if (_selected.contains(c)) return;
    if (!additive) _selected.clear();
    _selected.add(c);
    notifyListeners();
  }

  void clearSelection() {
    if (_selected.isEmpty) return;
    _selected.clear();
    notifyListeners();
  }
}
