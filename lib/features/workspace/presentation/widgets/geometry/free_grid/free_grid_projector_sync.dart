import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../../domain/free_grid_edit_state.dart';
import '../../../../domain/free_grid_editing.dart';
import '../../../../domain/geometry_overlay.dart';
import '../../../../domain/warp_curve_grid.dart';
import '../../../../domain/warp_session_state.dart';
import '../../../../domain/warp_table.dart';
import '../../../providers/warp_edit_session_provider.dart';
import 'free_grid_controls_card.dart';

/// What the editor tells the projector as the edits change: the table (the
/// live preview), and the cursor and the marks of the selection. It decides
/// what to send; the session throttles and orders it, and drops everything
/// while a read or a write runs, so nothing is queued around a transfer.
///
/// A drag moves the cursor many times a second: those go through one slot
/// that only ever holds the latest, so a slow projector never has a backlog.
class FreeGridProjectorSync {
  FreeGridProjectorSync({
    required this.session,
    required this.readSession,
    required this.settings,
  });

  final WarpEditSession session;
  final WarpSessionState Function() readSession;
  final FreeGridProjectorSettings Function() settings;

  FreeGridEditState? _last;

  // How many control points the last grid had, for marks to take off after
  // the grid itself is gone.
  int _gridCount = 0;

  // The grid the preview was last decided for (sent, or not sent because the
  // preview is off): the next change is judged against it.
  WarpCurveGrid? _handled;

  // What the projector was last told about the selection.
  FreeGridSelection _selection = FreeGridSelection.empty;
  ({int x, int y})? _cursorAt;
  bool _cursorShown = false;
  bool _marksShown = false;

  // The next cursor and mark commands, merged: the latest of each.
  bool _wantCursorOff = false;
  ({int x, int y})? _wantCursor;
  List<int>? _wantMarks;
  bool _draining = false;
  bool _disposed = false;

  /// A command was dropped because the session was busy: send the selection
  /// again once it is not.
  bool _resync = false;

  void dispose() => _disposed = true;

  // ------------------------------------------------------------ the edits

  /// The edit state changed from [previous] to [next].
  void onEdit(FreeGridEditState? previous, FreeGridEditState next) {
    _last = next;
    final grid = next.current;
    if (grid != null) _gridCount = grid.columns * grid.rows;
    _syncPreview(previous, next);
    _syncSelection(next);
  }

  void _syncPreview(FreeGridEditState? previous, FreeGridEditState next) {
    final grid = next.curveCurrent;
    if (grid == null) {
      _handled = null;
      return;
    }
    if (identical(grid, _handled)) return;
    final loaded =
        _handled == null ||
        previous == null ||
        (!identical(previous.curveBase, next.curveBase) &&
            identical(grid, next.curveBase));
    _handled = grid;
    // A memory that was just read or stored is what the projector has.
    if (loaded) return;
    session.gridEdited();
    if (settings().livePreview && readSession().livePreviewAvailable) {
      _sendPreview(next);
    } else if (readSession().table != null) {
      session.gridChanged(() => _tableOf(next));
    }
  }

  void _sendPreview(FreeGridEditState edit) {
    final s = readSession();
    if (edit.curveCurrent == null || s.caps == null || s.table == null) return;
    session.preview(_tableOf(edit));
  }

  /// The table of the grid on screen. Back at what is stored it is the stored
  /// table itself, which may hold detail the grid cannot describe.
  WarpTable _tableOf(FreeGridEditState edit) {
    final s = readSession();
    return edit.unstored
        ? tableFromCurveGrid(
            edit.curveCurrent!,
            s.caps!.geometry,
            header: s.readHeader,
          )
        : s.table!;
  }

  /// Live preview was turned on or off: edits made while it was off go out
  /// when it comes on.
  void setLivePreview(bool on) {
    if (!on) session.livePreviewSwitchedOff();
    final edit = _last;
    if (on && edit != null && edit.unstored) _sendPreview(edit);
  }

  /// The grid was put back as last stored by the caller (Discard changes),
  /// which sends the table itself: the change that follows is not previewed.
  void markHandled(WarpCurveGrid grid) => _handled = grid;

  // ------------------------------------------------------- the selection

  void _syncSelection(FreeGridEditState next) {
    final grid = next.current;
    final sel = grid == null ? FreeGridSelection.empty : next.selection;
    final before = _selection;
    _selection = sel;
    if (sel.isEmpty) {
      _cursorAt = null;
      if (_cursorShown) _want(cursorOff: true);
      if (_marksShown && _gridCount > 0) {
        _want(marks: List<int>.filled(_gridCount, 0));
      }
      return;
    }
    final anchor = sel.anchor!;
    final at = (x: grid!.xAt(anchor).round(), y: grid.yAt(anchor).round());
    final pointsChanged = !setEquals(sel.points, before.points);
    final moved = at != _cursorAt;
    _cursorAt = at;
    if (settings().cursorOn) {
      if (pointsChanged) {
        _want(cursor: at, marks: gridPointMarks(_count(next), sel.points));
      } else if (moved) {
        _want(cursor: at);
      }
    } else if (pointsChanged) {
      _want(marks: gridPointMarks(_count(next), sel.points));
    }
  }

  int _count(FreeGridEditState edit) =>
      edit.current!.columns * edit.current!.rows;

  /// The cursor switch was turned on or off.
  void setCursorOn(bool on) {
    final edit = _last;
    if (edit == null) return;
    if (!on) {
      if (_cursorShown) _want(cursorOff: true);
      return;
    }
    final at = _cursorAt;
    if (at == null || _selection.isEmpty) return;
    _want(cursor: at, marks: gridPointMarks(_count(edit), _selection.points));
  }

  /// The session left a read or a write: what was dropped meanwhile is sent.
  void onSession(WarpSessionState? previous, WarpSessionState next) {
    if (!_resync || next.busy) return;
    _resync = false;
    // The selection went (a memory was read meanwhile): what the projector
    // still shows of it goes too.
    if (_selection.isEmpty) {
      if (_cursorShown) _want(cursorOff: true);
      if (_marksShown && _gridCount > 0) {
        _want(marks: List<int>.filled(_gridCount, 0));
      }
      return;
    }
    final edit = _last;
    if (edit == null || edit.current == null) return;
    final at = _cursorAt;
    if (settings().cursorOn && at != null) {
      _want(cursor: at, marks: gridPointMarks(_count(edit), _selection.points));
    } else {
      _want(marks: gridPointMarks(_count(edit), _selection.points));
    }
  }

  // ---------------------------------------------------------------- queue

  void _want({
    bool cursorOff = false,
    ({int x, int y})? cursor,
    List<int>? marks,
  }) {
    if (cursor != null) {
      _wantCursor = cursor;
      _wantCursorOff = false;
    } else if (cursorOff) {
      _wantCursor = null;
      _wantCursorOff = true;
    }
    if (marks != null) _wantMarks = marks;
    if (!_draining) unawaited(_drain());
  }

  Future<void> _drain() async {
    _draining = true;
    try {
      while (!_disposed &&
          (_wantCursor != null || _wantCursorOff || _wantMarks != null)) {
        final cursor = _wantCursor;
        final off = _wantCursorOff;
        final marks = _wantMarks;
        _wantCursor = null;
        _wantCursorOff = false;
        _wantMarks = null;
        if (readSession().busy) {
          // The session drops it: send the selection again afterwards.
          _resync = true;
          continue;
        }
        if (off) {
          _cursorShown = false;
          await session.showCursor(on: false, x: 0, y: 0);
        }
        if (cursor != null && marks != null) {
          _cursorShown = true;
          await session.sendSelection(x: cursor.x, y: cursor.y, marks: marks);
        } else if (cursor != null) {
          _cursorShown = true;
          await session.showCursor(on: true, x: cursor.x, y: cursor.y);
        } else if (marks != null) {
          await session.markPoints(marks);
        }
        if (marks != null) _marksShown = marks.any((m) => m != 0);
      }
    } finally {
      _draining = false;
    }
  }
}
