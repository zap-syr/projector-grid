import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../../core/theme/app_theme.dart';
import '../../../../domain/free_grid_edit_state.dart';
import '../../../../domain/free_grid_editing.dart';
import '../../../../domain/free_grid_view.dart';
import '../../../../domain/warp_control_grid.dart';
import '../../../../domain/warp_curve_grid.dart';
import '../../../../domain/warp_session_state.dart';
import '../../../../domain/warp_table.dart';
import '../../../providers/free_grid_edit_provider.dart';
import '../../common/dialog_parts.dart';
import '../../custom_tooltip.dart';
import 'free_grid_painter.dart';
import 'free_grid_parts.dart';

/// The Free grid canvas: the loaded memory drawn in panel px, with the zoom
/// cluster in its corner, and the selecting and dragging of control points.
///
/// Ctrl (Cmd on a Mac) and the wheel zoom at the pointer, a pinch on a
/// trackpad too; the wheel scrolls, with Shift sideways; the middle button,
/// or Space and the primary button, pan. A click on a point selects it (Shift
/// or Ctrl click adds), a drag on a point moves the selection, a drag on
/// empty space draws a rubber band. Arrows move the selection, Tab steps
/// through the points, Esc clears the selection (or cancels a drag), R resets
/// the selected points' positions.
class FreeGridCanvas extends ConsumerStatefulWidget {
  const FreeGridCanvas({
    super.key,
    required this.nodeId,
    required this.session,
    required this.compact,
    required this.enabled,
    required this.editable,
    required this.focusNode,
    this.clusterTrailing,
    this.onRangeFrameVisible,
  });

  /// The projector whose edit state ([freeGridEditProvider]) this draws.
  final String nodeId;

  /// Told, after a frame, when the dashed movable range frame comes into or
  /// leaves the view (the legend lists it only while it shows).
  final ValueChanged<bool>? onRangeFrameVisible;

  /// A loaded memory: [WarpSessionState.table] and [WarpSessionState.caps]
  /// are set.
  final WarpSessionState session;
  final bool compact;

  /// False while a write runs: the view stays as it is.
  final bool enabled;

  /// Whether points can be selected and moved: the memory can be edited and
  /// nothing runs.
  final bool editable;
  final FocusNode focusNode;

  /// What follows a separator at the end of the zoom cluster (the help
  /// button in a compact canvas).
  final Widget? clusterTrailing;

  @override
  ConsumerState<FreeGridCanvas> createState() => _FreeGridCanvasState();
}

enum _Gesture { none, pending, drag, rubber, cancelled }

class _FreeGridCanvasState extends ConsumerState<FreeGridCanvas> {
  FreeGridView? _view;
  FreeGridFrame? _frame;
  Size? _lastSize;

  /// Whether the user moved the view: a resized window keeps the fit until
  /// then.
  bool _touched = false;

  bool? _rangeReported;
  bool _focused = false;

  /// The ring shows when the keyboard has the canvas: Tab brought focus in,
  /// or an arrow or Tab was handled here. A press with the mouse (Shift and
  /// Ctrl included) hides it. Flutter's own highlight mode flips on any key,
  /// a held Shift for a click among them, so it is not used.
  bool _keyRing = false;

  /// A pointer or the app asked for focus and the change has not arrived yet:
  /// that focus is not the keyboard's.
  bool _pointerFocusPending = false;
  bool _spaceDown = false;
  int? _panPointer;
  double _lastScale = 1;

  // The press that may become a click, a drag of points or a rubber band.
  _Gesture _gesture = _Gesture.none;
  int? _gesturePointer;
  Offset _downPos = Offset.zero;
  int? _downHit;
  bool _downAdd = false;
  Rect? _rubber;

  /// The points the rubber band holds now, drawn highlighted.
  Set<int> _held = const {};

  /// How far the pointer must move before a press is a drag.
  static const double _slop = 3;

  WarpControlGrid? _foldedFor;
  List<int> _folded = const [];

  WarpCurveGrid? _denseFor;
  WarpPlane? _dense;

  /// The handle the press began on, when it did.
  FreeGridHandle? _downHandle;

  FreeGridEditState get _edit => ref.read(freeGridEditProvider(widget.nodeId));

  FreeGridEdit get _notifier =>
      ref.read(freeGridEditProvider(widget.nodeId).notifier);

  @override
  void didUpdateWidget(FreeGridCanvas old) {
    super.didUpdateWidget(old);
    // A memory that stops being editable ends what was going on.
    if (!widget.editable && _gesture != _Gesture.none) {
      // Not while building: it changes the edit state.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || widget.editable) return;
        // What was moved stays, as one step: a write that began under the
        // drag stored exactly this.
        if (_gesture == _Gesture.drag) _notifier.endDrag();
        _endGesture();
      });
    }
  }

  void _setView(FreeGridView view) {
    setState(() {
      _view = view;
      _touched = true;
    });
  }

  void _reveal(Offset panelPoint) {
    final view = _view;
    final frame = _frame;
    if (view == null || frame == null) return;
    final next = frame.revealPoint(view, panelPoint);
    if (next != view) _setView(next);
  }

  void _revealIndex(int index) {
    final grid = _edit.current;
    if (grid == null) return;
    _reveal(Offset(grid.xAt(index), grid.yAt(index)));
  }

  List<int> _foldedCells(WarpControlGrid? grid) {
    if (!identical(grid, _foldedFor)) {
      _foldedFor = grid;
      _folded = grid == null ? const [] : foldedControlCells(grid);
    }
    return _folded;
  }

  /// The projector's table lines while nothing is edited; the table the edits
  /// build once there are some, so the faint lines follow the points.
  WarpPlane? _planeFor(FreeGridEditState edit, WarpSessionState s) {
    final grid = edit.curveCurrent;
    if (grid == null || !edit.unstored) {
      return s.table!.planes.isEmpty ? null : s.table!.planes.first;
    }
    if (!identical(grid, _denseFor)) {
      _denseFor = grid;
      _dense = denseFromCurveGrid(grid, s.caps!.geometry);
    }
    return _dense;
  }

  FreeGridFrame _frameFor(Size size) {
    final caps = widget.session.caps!;
    return FreeGridFrame(
      panelWidth: caps.panelWidth,
      panelHeight: caps.panelHeight,
      rangeX: caps.movableRangeX,
      rangeY: caps.movableRangeY,
      canvas: size,
      avoid: _clusterRect(size),
    );
  }

  /// Where the zoom cluster sits on a canvas of [size], with a few px round
  /// it: the first view keeps the drawing out of it.
  Rect _clusterRect(Size size) {
    final compact = widget.compact;
    // Three buttons and a separator; the help button and another separator
    // follow in a compact canvas.
    final button = compact ? 26.0 : 28.0;
    final buttons = compact ? 4 : 3;
    final separators = compact ? 2 : 1;
    final width = buttons * button + separators * 9 + 6;
    final height = button + 6;
    final right = compact ? 8.0 : 10.0;
    final bottom = compact ? 6.0 : 8.0;
    return Rect.fromLTWH(
      size.width - right - width,
      size.height - bottom - height,
      width,
      height,
    ).inflate(6);
  }

  bool get _modifierDown => freeGridIsMac
      ? HardwareKeyboard.instance.isMetaPressed
      : HardwareKeyboard.instance.isControlPressed;

  /// Shift, or Ctrl (Cmd on a Mac): a click adds to the selection.
  bool get _addDown =>
      HardwareKeyboard.instance.isShiftPressed || _modifierDown;

  // ---------------------------------------------------------------- input

  void _onSignal(PointerSignalEvent event, FreeGridFrame frame) {
    if (!widget.enabled || _view == null) return;
    if (event is PointerScrollEvent) {
      GestureBinding.instance.pointerSignalResolver.register(event, (e) {
        e as PointerScrollEvent;
        final view = _view;
        if (view == null) return;
        if (_modifierDown) {
          final factor = math.pow(
            FreeGridFrame.zoomStep,
            -e.scrollDelta.dy / 100,
          );
          _setView(frame.zoomAbout(view, e.localPosition, factor.toDouble()));
        } else if (HardwareKeyboard.instance.isShiftPressed) {
          // The wheel's turn goes sideways; a device that sends a sideways
          // turn itself keeps it.
          final dx = e.scrollDelta.dy != 0
              ? e.scrollDelta.dy
              : e.scrollDelta.dx;
          _setView(frame.panBy(view, Offset(-dx, 0)));
        } else {
          _setView(frame.panBy(view, -e.scrollDelta));
        }
      });
    } else if (event is PointerScaleEvent) {
      GestureBinding.instance.pointerSignalResolver.register(event, (e) {
        e as PointerScaleEvent;
        final view = _view;
        if (view == null) return;
        _setView(frame.zoomAbout(view, e.localPosition, e.scale));
      });
    }
  }

  void _onDown(PointerDownEvent e) {
    if (!widget.enabled) return;
    if (e.buttons == kPrimaryButton) _focusWithoutRing();
    final middle = e.buttons == kMiddleMouseButton;
    if (middle || (e.buttons == kPrimaryButton && _spaceDown)) {
      setState(() => _panPointer = e.pointer);
      return;
    }
    final view = _view;
    final grid = _edit.current;
    final size = _lastSize;
    if (e.buttons != kPrimaryButton ||
        !widget.editable ||
        view == null ||
        grid == null ||
        size == null ||
        _gesture != _Gesture.none ||
        // The zoom cluster is above the canvas: a press on it is its own.
        _clusterRect(size).contains(e.localPosition)) {
      return;
    }
    _gesture = _Gesture.pending;
    _gesturePointer = e.pointer;
    _downPos = e.localPosition;
    _downAdd = _addDown;
    // The squares of the selection's Bezier edges sit above the points.
    final curveGrid = _edit.curveCurrent!;
    _downHandle = freeGridHitHandle(
      curveGrid,
      freeGridVisibleHandles(curveGrid, _edit.selection.points),
      view,
      e.localPosition,
    );
    _downHit = _downHandle != null
        ? null
        : freeGridHitPoint(
            grid,
            view,
            e.localPosition,
            radius: freeGridPointRadius(grid.columns, compact: widget.compact),
          );
  }

  void _onMove(PointerMoveEvent e, FreeGridFrame frame) {
    final view = _view;
    if (view == null) return;
    if (e.pointer == _panPointer) {
      _setView(frame.panBy(view, e.delta));
      return;
    }
    if (e.pointer != _gesturePointer) return;
    final moved = e.localPosition - _downPos;
    if (_gesture == _Gesture.pending && moved.distance > _slop) {
      final hit = _downHit;
      final handle = _downHandle;
      if (handle != null) {
        _notifier.beginHandleDrag(handle);
        _gesture = _edit.dragging ? _Gesture.drag : _Gesture.cancelled;
      } else if (hit != null) {
        _notifier.beginDrag(hit, add: _downAdd);
        _gesture = _edit.dragging ? _Gesture.drag : _Gesture.cancelled;
      } else {
        _gesture = _Gesture.rubber;
      }
    }
    switch (_gesture) {
      case _Gesture.drag:
        _notifier.dragTo(moved.dx / view.zoom, moved.dy / view.zoom);
      case _Gesture.rubber:
        final rect = Rect.fromPoints(_downPos, e.localPosition);
        final hits = _rubberHits(view, rect);
        setState(() {
          _rubber = rect;
          _held = hits;
        });
        _notifier.setRubberCount(hits.length);
      case _Gesture.none || _Gesture.pending || _Gesture.cancelled:
        break;
    }
  }

  Set<int> _rubberHits(FreeGridView view, Rect screen) {
    final grid = _edit.current;
    if (grid == null) return const {};
    return freeGridPointsInRect(
      grid,
      Rect.fromPoints(
        view.toPanel(screen.topLeft),
        view.toPanel(screen.bottomRight),
      ),
    );
  }

  void _onUp(PointerEvent e) {
    if (e.pointer == _panPointer) setState(() => _panPointer = null);
    if (e.pointer != _gesturePointer) return;
    final cancel = e is PointerCancelEvent;
    final notifier = _notifier;
    switch (_gesture) {
      case _Gesture.pending:
        // A click on a handle that did not move selects nothing and keeps the
        // selection, which the handle belongs to.
        if (cancel || _downHandle != null) break;
        final hit = _downHit;
        if (hit != null) {
          notifier.clickPoint(hit, add: _downAdd);
        } else if (!_downAdd) {
          notifier.clearSelection();
        }
      case _Gesture.drag:
        cancel ? notifier.cancelDrag() : notifier.endDrag();
      case _Gesture.rubber:
        final view = _view;
        final rect = _rubber;
        if (!cancel && view != null && rect != null) {
          notifier.selectArea(_rubberHits(view, rect), add: _downAdd);
        }
      case _Gesture.none || _Gesture.cancelled:
        break;
    }
    _endGesture();
  }

  /// The press is over (or was cancelled): nothing of it stays.
  void _endGesture() {
    final wasRubber = _gesture == _Gesture.rubber;
    _gesture = _Gesture.none;
    _gesturePointer = null;
    _downHit = null;
    _downHandle = null;
    if (wasRubber || _rubber != null) {
      _notifier.setRubberCount(null);
      if (mounted) {
        setState(() {
          _rubber = null;
          _held = const {};
        });
      }
    }
  }

  void _onPanZoomStart(PointerPanZoomStartEvent e) => _lastScale = 1;

  void _onPanZoomUpdate(PointerPanZoomUpdateEvent e, FreeGridFrame frame) {
    final view = _view;
    if (!widget.enabled || view == null) return;
    final factor = e.scale / _lastScale;
    _lastScale = e.scale;
    _setView(
      frame.panBy(frame.zoomAbout(view, e.localPosition, factor), e.panDelta),
    );
  }

  /// Takes focus for a pointer or a button: the ring goes off.
  void _focusWithoutRing() {
    if (_keyRing) setState(() => _keyRing = false);
    _pointerFocusPending = true;
    widget.focusNode.requestFocus();
    // No focus change comes when the canvas already has focus.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _pointerFocusPending = false;
    });
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final result = _handleKey(event);
    if (result == KeyEventResult.handled &&
        event is! KeyUpEvent &&
        (event.logicalKey == LogicalKeyboardKey.tab ||
            event.logicalKey == LogicalKeyboardKey.arrowLeft ||
            event.logicalKey == LogicalKeyboardKey.arrowRight ||
            event.logicalKey == LogicalKeyboardKey.arrowUp ||
            event.logicalKey == LogicalKeyboardKey.arrowDown) &&
        !_keyRing) {
      setState(() => _keyRing = true);
    }
    return result;
  }

  KeyEventResult _handleKey(KeyEvent event) {
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.space) {
      final down = event is! KeyUpEvent;
      if (down != _spaceDown) setState(() => _spaceDown = down);
      return KeyEventResult.handled;
    }
    if (!widget.editable || event is KeyUpEvent) return KeyEventResult.ignored;
    final keys = HardwareKeyboard.instance;
    final plain =
        !keys.isControlPressed && !keys.isMetaPressed && !keys.isAltPressed;
    final notifier = _notifier;
    if (key == LogicalKeyboardKey.escape) {
      if (_gesture == _Gesture.drag || _gesture == _Gesture.rubber) {
        // The press goes on until the button is released, doing nothing.
        if (_gesture == _Gesture.drag) notifier.cancelDrag();
        final pointer = _gesturePointer;
        _endGesture();
        _gesture = _Gesture.cancelled;
        _gesturePointer = pointer;
        return KeyEventResult.handled;
      }
      if (_edit.selection.isEmpty) return KeyEventResult.ignored;
      notifier.clearSelection();
      return KeyEventResult.handled;
    }
    if (_gesture == _Gesture.drag || _gesture == _Gesture.rubber) {
      return KeyEventResult.ignored;
    }
    if (plain) {
      final step = keys.isShiftPressed ? 10 : 1;
      final delta = switch (key) {
        LogicalKeyboardKey.arrowLeft => (-step, 0),
        LogicalKeyboardKey.arrowRight => (step, 0),
        LogicalKeyboardKey.arrowUp => (0, -step),
        LogicalKeyboardKey.arrowDown => (0, step),
        _ => null,
      };
      if (delta != null) {
        // Taken even with nothing selected: an arrow must not move the focus
        // out of the canvas.
        notifier.nudge(delta.$1, delta.$2);
        final anchor = _edit.selection.anchor;
        if (anchor != null) _revealIndex(anchor);
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.tab) {
        final target = notifier.tab(reverse: keys.isShiftPressed);
        // With nothing selected Tab leaves the canvas: no keyboard trap.
        if (target == null) return KeyEventResult.ignored;
        _revealIndex(target);
        return KeyEventResult.handled;
      }
      if (!keys.isShiftPressed) {
        if (key == LogicalKeyboardKey.keyR) {
          notifier.resetSelected();
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.keyB) {
          notifier.toggleBezier();
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.keyH || key == LogicalKeyboardKey.keyV) {
          notifier.mirror(horizontal: key == LogicalKeyboardKey.keyH);
          return KeyEventResult.handled;
        }
      }
    }
    return KeyEventResult.ignored;
  }

  // ---------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final t = AppText.of(context);
    final s = widget.session;
    final caps = s.caps!;
    final edit = ref.watch(freeGridEditProvider(widget.nodeId));
    final grid = edit.current;
    final curveGrid = edit.curveCurrent;
    // "Show the point" of the folded-cells warning: the point comes into view
    // and the canvas takes the keys.
    ref.listen(freeGridEditProvider(widget.nodeId).select((e) => e.reveal), (
      _,
      request,
    ) {
      if (request == null) return;
      _revealIndex(request.point);
      _focusWithoutRing();
    });
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        final frame = _frameFor(size);
        _frame = frame;
        if (_view == null || _lastSize != size) {
          _view = _view == null || !_touched
              ? frame.fitPanel()
              : frame.clampView(_view!);
          _lastSize = size;
        }
        final view = _view!;
        final rangeVisible = frame.rangeFrameVisible(view);
        if (rangeVisible != _rangeReported) {
          _rangeReported = rangeVisible;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) widget.onRangeFrameVisible?.call(rangeVisible);
          });
        }
        final columns = grid?.columns ?? s.gridCounts.columns;
        final painter = FreeGridPainter(
          view: view,
          frame: frame,
          colors: FreeGridPaintColors(
            frame: t.tertiary,
            line: cs.primary,
            pointFill: DialogSurfaces.of(context).card,
            warning: AppStatusColors.of(context).warning,
            selectedRing: t.primary,
            bandFill: cs.primaryContainer,
            bezier: t.primary,
          ),
          geometry: caps.geometry,
          plane: _planeFor(edit, s),
          grid: grid,
          foldedCells: _foldedCells(grid),
          pointRadius: grid == null
              ? 0
              : freeGridPointRadius(columns, compact: widget.compact),
          showTableLines: columns < freeGridDenseLinesBelowColumns,
          selected: edit.selection.points,
          anchor: edit.selection.anchor,
          ghost: edit.drag?.handle != null ? null : edit.drag?.start.grid,
          curves: edit.curves,
          handles: curveGrid == null
              ? const []
              : freeGridVisibleHandles(curveGrid, edit.selection.points),
          activeHandle: edit.drag?.handle,
          rubber: _rubber,
          rubberHits: _held,
        );
        final cursor = _panPointer != null
            ? SystemMouseCursors.grabbing
            : _spaceDown
            ? SystemMouseCursors.grab
            : MouseCursor.defer;
        final drag = edit.drag;
        return Listener(
          onPointerSignal: (e) => _onSignal(e, frame),
          onPointerDown: _onDown,
          onPointerMove: (e) => _onMove(e, frame),
          onPointerUp: _onUp,
          onPointerCancel: _onUp,
          onPointerPanZoomStart: _onPanZoomStart,
          onPointerPanZoomUpdate: (e) => _onPanZoomUpdate(e, frame),
          child: Focus(
            focusNode: widget.focusNode,
            onKeyEvent: _onKey,
            onFocusChange: (focused) => setState(() {
              _focused = focused;
              if (focused) {
                _keyRing = !_pointerFocusPending;
                _pointerFocusPending = false;
              } else {
                _keyRing = false;
                _spaceDown = false;
              }
            }),
            child: MouseRegion(
              cursor: cursor,
              child: Semantics(
                label: 'Control point canvas',
                child: ClipRect(
                  child: Stack(
                    children: [
                      Positioned.fill(
                        child: CustomPaint(
                          key: const ValueKey('free-grid-paint'),
                          painter: painter,
                        ),
                      ),
                      // The canvas takes keys (Space, arrows, Tab, Esc, R): a
                      // 2 px ring inside its edge says it has them, for
                      // keyboard focus only.
                      Positioned.fill(
                        child: IgnorePointer(
                          child: DecoratedBox(
                            key: const ValueKey('free-grid-focus-ring'),
                            decoration: BoxDecoration(
                              border: _focused && _keyRing
                                  ? Border.all(color: cs.primary, width: 2)
                                  : null,
                            ),
                          ),
                        ),
                      ),
                      if (drag != null && grid != null && curveGrid != null)
                        Positioned.fill(
                          child: IgnorePointer(
                            child: CustomSingleChildLayout(
                              delegate: _ChipLayout(
                                drag.handle != null
                                    ? view.toScreen(
                                        freeGridHandlePosition(
                                          curveGrid,
                                          drag.handle!,
                                        ),
                                      )
                                    : view.toScreen(
                                        Offset(
                                          grid.xAt(drag.anchor),
                                          grid.yAt(drag.anchor),
                                        ),
                                      ),
                              ),
                              child: drag.handle != null
                                  ? _DragChip.handle(
                                      offset: freeGridHandleOffset(
                                        curveGrid,
                                        drag.handle!,
                                      ),
                                    )
                                  : _DragChip(dx: drag.dx, dy: drag.dy),
                            ),
                          ),
                        ),
                      Positioned(
                        right: widget.compact ? 8 : 10,
                        bottom: widget.compact ? 6 : 8,
                        child: _ZoomCluster(
                          compact: widget.compact,
                          enabled: widget.enabled,
                          fit: frame.nextFit(view),
                          // The view as it is when the button is pressed, not as
                          // it was at the last build: two presses in a row add
                          // up.
                          onZoomOut: () => _setView(
                            frame.zoomAboutCentre(
                              _view!,
                              1 / FreeGridFrame.zoomStep,
                            ),
                          ),
                          onZoomIn: () => _setView(
                            frame.zoomAboutCentre(
                              _view!,
                              FreeGridFrame.zoomStep,
                            ),
                          ),
                          onFit: () =>
                              _setView(frame.applyFit(frame.nextFit(_view!))),
                          trailing: widget.clusterTrailing,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Puts the drag chip above the pressed point, like a tooltip, so it hides
/// no neighbour: centred on it, below it when the top edge leaves no room,
/// always inside the canvas.
class _ChipLayout extends SingleChildLayoutDelegate {
  const _ChipLayout(this.anchor);

  final Offset anchor;

  /// Distance from the point to the chip's near edge.
  static const double gap = 24;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      constraints.loosen();

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final x = anchor.dx - childSize.width / 2;
    // Above the pointer, below it when the top edge leaves no room.
    var y = anchor.dy - gap - childSize.height;
    if (y < 4) y = anchor.dy + gap;
    return Offset(
      x.clamp(4.0, math.max(4.0, size.width - childSize.width - 4)),
      y.clamp(4.0, math.max(4.0, size.height - childSize.height - 4)),
    );
  }

  @override
  bool shouldRelayout(_ChipLayout old) => old.anchor != anchor;
}

/// `X +96 Y 0`: what the drag has moved the selection by.
class _DragChip extends StatelessWidget {
  const _DragChip({required this.dx, required this.dy}) : handle = false;

  /// `Handle X +6 Y -113`: how far a handle is from its default place.
  _DragChip.handle({required ({double dx, double dy}) offset})
    : dx = offset.dx,
      dy = offset.dy,
      handle = true;

  final double dx;
  final double dy;
  final bool handle;

  @override
  Widget build(BuildContext context) {
    final t = AppText.of(context);
    final cs = Theme.of(context).colorScheme;
    final sc = AppStatusColors.of(context);
    return Container(
      key: const ValueKey('free-grid-drag-chip'),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: sc.tooltipBackground,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: sc.tooltipBorder),
        boxShadow: [
          BoxShadow(
            color: cs.shadow.withValues(alpha: 0.35),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Text(
        handle ? freeGridHandleChip(dx, dy) : freeGridDragChip(dx, dy),
        maxLines: 1,
        style: t.monoSmall.copyWith(color: t.primary),
      ),
    );
  }
}

/// The small raised card in the canvas' corner: zoom out, zoom in, Fit, and
/// in a compact canvas the help button after a separator.
class _ZoomCluster extends StatelessWidget {
  const _ZoomCluster({
    required this.compact,
    required this.enabled,
    required this.fit,
    required this.onZoomOut,
    required this.onZoomIn,
    required this.onFit,
    required this.trailing,
  });

  final bool compact;
  final bool enabled;

  /// What the Fit button would do now.
  final FreeGridFit fit;
  final VoidCallback onZoomOut;
  final VoidCallback onZoomIn;
  final VoidCallback onFit;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final size = compact ? 26.0 : 28.0;
    final separator = Container(
      width: 1,
      height: 18,
      margin: const EdgeInsets.symmetric(horizontal: 4),
      color: cs.outlineVariant,
    );
    return DecoratedBox(
      key: const ValueKey('free-grid-zoom-cluster'),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: cs.outlineVariant),
        boxShadow: [
          BoxShadow(
            color: cs.shadow.withValues(alpha: 0.3),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.all(2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            FreeGridIconButton(
              key: const ValueKey('free-grid-zoom-out'),
              icon: FreeGridIcons.zoomOut,
              tooltip: 'Zoom out',
              size: size,
              iconSize: 16,
              placement: TooltipPlacement.top,
              onPressed: enabled ? onZoomOut : null,
            ),
            FreeGridIconButton(
              key: const ValueKey('free-grid-zoom-in'),
              icon: FreeGridIcons.zoomIn,
              tooltip: 'Zoom in',
              size: size,
              iconSize: 16,
              placement: TooltipPlacement.top,
              onPressed: enabled ? onZoomIn : null,
            ),
            separator,
            FreeGridIconButton(
              key: const ValueKey('free-grid-fit'),
              icon: fit == FreeGridFit.panel
                  ? FreeGridIcons.fitPanel
                  : FreeGridIcons.fitRange,
              tooltip: fit == FreeGridFit.panel
                  ? 'Fit panel'
                  : 'Fit movable range',
              size: size,
              iconSize: 16,
              placement: TooltipPlacement.top,
              onPressed: enabled ? onFit : null,
            ),
            if (trailing != null) ...[separator, trailing!],
          ],
        ),
      ),
    );
  }
}
