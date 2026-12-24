import 'dart:async' show Timer;
import 'dart:math' show min, max;

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, setEquals;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/keyboard/primary_shortcut.dart';
import '../providers/alignment_provider.dart';
import '../providers/app_settings_provider.dart';
import '../providers/canvas_reveal_provider.dart';
import '../providers/panel_search_request_provider.dart';
import '../providers/workspace_provider.dart';
import '../providers/selection_provider.dart';
import '../../domain/card_layout.dart';
import '../../domain/command_source.dart';
import '../../domain/edge_blend_pair.dart';
import '../../domain/multi_brightness.dart' show brightnessTargets;
import '../../domain/projector_node.dart';
import '../../domain/projector_group.dart';
import '../../domain/shutter_commands.dart';
import 'common/app_scrollbar.dart';
import 'common/ring_focus.dart';
import 'projector_card.dart';
import 'edit_projector_dialog.dart';
import 'color_correction_dialog.dart';
import 'brightness/multi_brightness_dialog.dart';
import 'brightness_control_dialog.dart';
import 'edge_blending/edge_blending_dialog.dart';
import 'geometry_correction_dialog.dart';
import 'manage_groups_dialog.dart';
import 'remote_preview_dialog.dart';
import 'quick_status_popover.dart';
import 'monitoring/monitoring_actions.dart' show showInMonitoring;
import 'common/confirm_dialog.dart';
import 'control_bar/answer_guard.dart'
    show clickGuardActive, dropHeldAnswerKeyRepeats;
import 'control_bar/confirm_send.dart';
import 'dialog_title_bar.dart' show projectorLabel;

/// Shared by the Delete key and the card's context menu. [single] names the
/// projector when exactly one goes.
Future<bool> _confirmDeleteProjectors(
  BuildContext context,
  int count, {
  ProjectorNode? single,
}) => confirmDestructive(
  context,
  title: single != null
      ? 'Delete ${projectorLabel(single.name, single.ipAddress)}?'
      : 'Delete $count projector${count == 1 ? '' : 's'}?',
  subtitle: 'Removed from this project. Undo brings it back.',
  confirmLabel: 'Delete',
);

class SelectAllIntent extends Intent {
  const SelectAllIntent();
}

class DeselectAllIntent extends Intent {
  const DeselectAllIntent();
}

class DeleteIntent extends Intent {
  const DeleteIntent();
}

class SendCommandIntent extends Intent {
  final String command;
  const SendCommandIntent(this.command);
}

class UndoIntent extends Intent {
  const UndoIntent();
}

class RedoIntent extends Intent {
  const RedoIntent();
}

class FocusOnNodesIntent extends Intent {
  final bool allProjectors;
  const FocusOnNodesIntent({required this.allProjectors});
}

class SelectGroupIntent extends Intent {
  const SelectGroupIntent();
}

class AlignmentStepIntent extends Intent {
  final int delta;
  const AlignmentStepIntent(this.delta);
}

class AlignmentShowAllIntent extends Intent {
  const AlignmentShowAllIntent();
}

class AlignmentNeighboursIntent extends Intent {
  const AlignmentNeighboursIntent();
}

/// Esc on the canvas: closes the quick status popover or leaves Alignment
/// mode, whichever is active. The two never overlap (Alignment closes the
/// popover and the popover doesn't open in Alignment), so one key serves
/// both.
class CanvasEscapeIntent extends Intent {
  const CanvasEscapeIntent();
}

/// Space on the canvas: opens the quick status of the one selected card, or
/// closes it.
class QuickStatusIntent extends Intent {
  const QuickStatusIntent();
}

/// An action whose enabled state is a closure, so a disabled key falls
/// through to other handlers.
class _ConditionalAction<T extends Intent> extends Action<T> {
  _ConditionalAction({required this.enabled, required this.onInvoke});

  final bool Function() enabled;
  final VoidCallback onInvoke;

  @override
  bool isEnabled(T intent) => enabled();

  @override
  Object? invoke(T intent) {
    onInvoke();
    return null;
  }
}

/// Enabled only while Alignment mode is on, so outside it `<` `>` `A` `N`
/// fall through to other handlers and do nothing here.
class _AlignmentAction<T extends Intent> extends Action<T> {
  _AlignmentAction(this.ref, this.onInvoke);

  final WidgetRef ref;
  final void Function(AlignmentNotifier notifier, T intent) onInvoke;

  @override
  bool isEnabled(T intent) => ref.read(alignmentProvider).active;

  @override
  Object? invoke(T intent) {
    onInvoke(ref.read(alignmentProvider.notifier), intent);
    return null;
  }
}

class ProjectorWorkspace extends ConsumerStatefulWidget {
  const ProjectorWorkspace({super.key});

  @override
  ConsumerState<ProjectorWorkspace> createState() => _ProjectorWorkspaceState();
}

class _ProjectorWorkspaceState extends ConsumerState<ProjectorWorkspace>
    with WidgetsBindingObserver {
  // Marquee (rubber-band) selection. The anchor is a plain field and the live
  // rectangle is a ValueNotifier painted by _MarqueePainter, so dragging the
  // marquee never calls setState — the ~100 ProjectorCard widgets built in
  // build() are not recreated on every pointer move. Stored in screen (zoomed)
  // coordinates; divided by _currentZoom only when hit-testing nodes.
  Offset? _selectionAnchor;
  final ValueNotifier<Rect?> _marqueeRect = ValueNotifier<Rect?>(null);

  // Live card position(s) while a drag gesture is in progress, keyed by node
  // id, in workspace (unzoomed) coordinates. Populated in onPanUpdate and
  // cleared in onPanEnd; workspaceProvider is only written once, on
  // onPanEnd, so dragging no longer forces ProjectorWorkspace.build() (and
  // the ~100 ProjectorCard configs it recreates) to re-run on every pointer
  // move. ProjectorCard reads this directly to reposition itself without
  // rebuilding its own heavy subtree — see its ValueListenableBuilder.
  final ValueNotifier<Map<String, Offset>> _dragOverrides =
      ValueNotifier<Map<String, Offset>>(const {});

  final ScrollController _verticalController = ScrollController();
  final ScrollController _horizontalController = ScrollController();

  // The card drag in progress: the cards moving, where each stood when it
  // began, the box round them, the card the pointer holds and where in it,
  // and how far the pointer has gone. Null start positions: no drag.
  Offset _panTotalDelta = Offset.zero;
  Map<String, Offset>? _panStartPositions;
  Rect _panStartBounds = Rect.zero;
  String? _panLeaderId;
  // Where the pointer took hold of the pressed card (card coordinates, set at
  // the press): the side of the card it is on settles a tie.
  Offset _grabInCard = Offset.zero;

  // Escape cancelled the drag: the rest of the gesture is ignored until its
  // release.
  bool _dragCancelled = false;

  // A card of the drag left the project: the rest of the gesture is ignored
  // until its release or the next press.
  bool _dragAborted = false;

  // Escape cancelled a drag and is still down: its repeats do nothing.
  bool _escapeSwallowed = false;

  // The cards painted above the others: from the first move of a drag until
  // the slide to their final spot has ended.
  Set<String> _raisedIds = const {};
  Timer? _lowerTimer;

  final double _gridStep = kGridStep;
  final double _workspaceWidth = kCanvasWidth;
  final double _workspaceHeight = kCanvasHeight;
  double _currentZoom = 1.0;
  double _pinchStartZoom = 1.0;
  bool _isMultiSelect = false;
  bool _isPanning = false;

  // One quick status popover for the whole canvas, outside the cards, so a
  // card carries no overlay of its own. [_quickStatusId] is the projector
  // it shows while [_quickStatus] is showing.
  final _quickStatus = OverlayPortalController();
  String? _quickStatusId;
  final _canvasFocus = FocusNode(debugLabel: 'canvas');

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    HardwareKeyboard.instance.addHandler(_handleKeyEvent);
    _isMultiSelect = _checkIsMultiSelect();
    // The popover is placed for one scroll position and zoom; rather than
    // follow the card, it closes when either changes.
    _horizontalController.addListener(_closeQuickStatus);
    _verticalController.addListener(_closeQuickStatus);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    HardwareKeyboard.instance.removeHandler(_handleKeyEvent);
    _lowerTimer?.cancel();
    _canvasFocus.dispose();
    _verticalController.dispose();
    _horizontalController.dispose();
    _marqueeRect.dispose();
    _dragOverrides.dispose();
    super.dispose();
  }

  // On Windows/macOS, holding Ctrl/Cmd then switching away from the window
  // can cause the key-up event to be dropped, leaving _isMultiSelect stuck as
  // true and permanently applying NeverScrollableScrollPhysics. Resetting on
  // resume clears any stale modifier-key state as soon as the window refocuses.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // The Escape key-up may have gone to another window.
    _escapeSwallowed = false;
    if (state == AppLifecycleState.resumed && _isMultiSelect) {
      setState(() => _isMultiSelect = false);
    }
  }

  bool _checkIsMultiSelect() {
    final keys = HardwareKeyboard.instance.logicalKeysPressed;
    return keys.contains(LogicalKeyboardKey.controlLeft) ||
        keys.contains(LogicalKeyboardKey.controlRight) ||
        keys.contains(LogicalKeyboardKey.metaLeft) ||
        keys.contains(LogicalKeyboardKey.metaRight);
  }

  bool _handleKeyEvent(KeyEvent event) {
    if (event.logicalKey == LogicalKeyboardKey.escape) {
      if (event is KeyUpEvent) _escapeSwallowed = false;
      // The one place that cancels a drag, so it works whatever has focus. A
      // fresh press only: the repeats of an Escape held from before the drag
      // do not.
      if (event is KeyDownEvent && _panStartPositions != null) {
        _cancelDrag();
        return true;
      }
    }
    final isMulti = _checkIsMultiSelect();
    if (_isMultiSelect != isMulti) {
      setState(() {
        _isMultiSelect = isMulti;
      });
    }
    return false;
  }

  bool _canOpenQuickStatus() =>
      !ref.read(alignmentProvider).active &&
      ref.read(selectionProvider).length == 1;

  /// Opens the quick status for the one selected card.
  void _openQuickStatus() {
    _quickStatusId = ref.read(selectionProvider).single;
    _quickStatus.show();
  }

  /// The context menu's *Quick status*: selects that card alone first, as
  /// the popover belongs to the one selected card.
  void _openQuickStatusFor(String id) {
    if (ref.read(alignmentProvider).active) return;
    ref.read(workspaceProvider.notifier).selectNodeOnTap(id);
    _openQuickStatus();
    // Back from the menu, so Space and Esc reach the canvas Shortcuts.
    _canvasFocus.requestFocus();
  }

  void _closeQuickStatus() {
    if (!_quickStatus.isShowing) return;
    _quickStatus.hide();
    _quickStatusId = null;
  }

  void _quickStatusRemotePreview(String id) {
    _closeQuickStatus();
    final node = ref
        .read(workspaceProvider)
        .where((n) => n.id == id)
        .firstOrNull;
    if (node == null) return;
    final groups = ref.read(workspaceProvider.notifier).groups;
    showRemotePreviewDialog(
      context,
      [node],
      groups: {for (final g in groups) g.id: g},
    );
  }

  void _quickStatusShowInMonitoring(String id) {
    _closeQuickStatus();
    final node = ref
        .read(workspaceProvider)
        .where((n) => n.id == id)
        .firstOrNull;
    if (node == null) return;
    showInMonitoring(ProviderScope.containerOf(context, listen: false), node);
  }

  /// The popover in the overlay: the selected card's rect from its canvas
  /// position, the zoom and the scroll offsets, in the overlay's
  /// coordinates through the viewport's paint transform.
  Widget _buildQuickStatus(BuildContext context, OverlayChildLayoutInfo info) {
    final id = _quickStatusId;
    if (id == null) return const SizedBox.shrink();
    return Consumer(
      builder: (context, ref, _) {
        final position = ref.watch(
          workspaceProvider.select((nodes) {
            final n = nodes.where((n) => n.id == id).firstOrNull;
            return n == null ? null : Offset(n.x, n.y);
          }),
        );
        if (position == null) return const SizedBox.shrink();
        final scroll = Offset(
          _horizontalController.hasClients ? _horizontalController.offset : 0,
          _verticalController.hasClients ? _verticalController.offset : 0,
        );
        final card =
            (position * _currentZoom - scroll) &
            const Size(kCardWidth, kCardHeight) * _currentZoom;
        return QuickStatusPopover(
          anchor: MatrixUtils.transformRect(info.childPaintTransform, card),
          bounds: MatrixUtils.transformRect(
            info.childPaintTransform,
            Offset.zero & info.childSize,
          ),
          nodeId: id,
          onRemotePreview: () => _quickStatusRemotePreview(id),
          onShowInMonitoring: () => _quickStatusShowInMonitoring(id),
        );
      },
    );
  }

  void _setZoom(double zoom, {Offset? contentOffset}) {
    final newZoom = zoom.clamp(0.5, 2.0);
    if (newZoom == _currentZoom) return;
    _closeQuickStatus();

    if (_horizontalController.hasClients && _verticalController.hasClients) {
      final oldZoom = _currentZoom;
      final scaleRatio = newZoom / oldZoom;

      double absoluteX;
      double absoluteY;

      if (contentOffset != null) {
        // Provided by mouse pointer signal (relative to the content itself)
        absoluteX = contentOffset.dx;
        absoluteY = contentOffset.dy;
      } else {
        // Fallback for UI buttons/slider: zoom relative to the center of the visible viewport
        absoluteX =
            _horizontalController.offset +
            (_horizontalController.position.viewportDimension / 2);
        absoluteY =
            _verticalController.offset +
            (_verticalController.position.viewportDimension / 2);
      }

      final viewportX = absoluteX - _horizontalController.offset;
      final viewportY = absoluteY - _verticalController.offset;

      final newAbsoluteX = absoluteX * scaleRatio;
      final newAbsoluteY = absoluteY * scaleRatio;

      final newScrollX = newAbsoluteX - viewportX;
      final newScrollY = newAbsoluteY - viewportY;

      // Adjust pixel offset synchronously to avoid 1-frame jitter during layout rebuild
      _horizontalController.position.correctPixels(newScrollX);
      _verticalController.position.correctPixels(newScrollY);

      setState(() {
        _currentZoom = newZoom;
      });

      // Post-frame jump ensures the scrollbars natively refresh their thumbs
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_horizontalController.hasClients) {
          _horizontalController.jumpTo(_horizontalController.offset);
        }
        if (_verticalController.hasClients) {
          _verticalController.jumpTo(_verticalController.offset);
        }
      });
    } else {
      setState(() {
        _currentZoom = newZoom;
      });
    }
  }

  // The bounding box needs the cards' visual extent, not just their x/y
  // anchors.
  static const double _cardWidth = kCardWidth;
  static const double _cardHeight = kCardHeight;
  static const double _focusPadding = 60.0;

  /// A card was pulled by the pointer. The first move starts the drag: the
  /// moving cards are the selection when [node] is in it, else [node] alone,
  /// and they are raised above the rest. Nothing is written to
  /// workspaceProvider until the release, so a move never rebuilds the
  /// canvas: only the live offsets change.
  void _onCardPanUpdate(
    ProjectorNode node,
    DragUpdateDetails details,
    List<ProjectorNode> nodes,
  ) {
    if (_dragCancelled || _dragAborted) return;
    if (_panStartPositions == null) {
      _closeQuickStatus();
      final selectedIds = ref.read(selectionProvider);
      final moving = selectedIds.contains(node.id)
          ? nodes.where((n) => selectedIds.contains(n.id)).toList()
          : [node];
      _panStartPositions = {for (final n in moving) n.id: Offset(n.x, n.y)};
      _panStartBounds = boundsOf([for (final n in moving) cardRect(n.x, n.y)]);
      _panLeaderId = node.id;
      _panTotalDelta = Offset.zero;
      // Escape cancels the drag only if it reaches the canvas Shortcuts, so
      // the canvas takes the focus once a drag really starts whatever field
      // had it (a click takes it in the card's onTap).
      _canvasFocus.requestFocus();
      _raise({for (final n in moving) n.id});
    }
    _panTotalDelta += details.delta;
    // Clamped as a block, as the drop will be, so a card pushed against the
    // edge doesn't jump when the drag ends.
    final shift = clampShiftToCanvas(_panStartBounds, _panTotalDelta);
    _dragOverrides.value = {
      for (final entry in _panStartPositions!.entries)
        entry.key: entry.value + shift,
    };
  }

  /// The release: the provider settles the cards (one undo step), then the
  /// live offsets go and the cards slide from where they were let go to
  /// where they stay.
  void _onCardPanEnd() {
    _dragCancelled = false;
    _dragAborted = false;
    final starts = _panStartPositions;
    if (starts == null) return;
    ref
        .read(workspaceProvider.notifier)
        .dropCards(
          leaderId: _panLeaderId!,
          totalDelta: _panTotalDelta,
          startPositions: starts,
          pointerInCard: _grabInCard,
        );
    _endDrag();
  }

  /// A card of the drag in progress left the project (an undo of its add, a
  /// delete, a new project): the drag ends as if it never was. The cards still
  /// there slide back, nothing is written, the rest of the gesture is ignored,
  /// and no Escape state is left behind.
  void _abortDrag() {
    _dragAborted = true;
    _dragCancelled = false;
    _escapeSwallowed = false;
    _endDrag();
  }

  /// Escape during a drag: the cards slide back to where they stood, nothing
  /// is written (so no undo step), and the rest of the gesture, release
  /// included, is ignored. The key's repeats do nothing either.
  void _cancelDrag() {
    _dragCancelled = true;
    _escapeSwallowed = true;
    _endDrag();
  }

  /// Clears the drag state and the live offsets; the cards slide to the
  /// provider's positions and stay raised until that slide has ended.
  void _endDrag() {
    _panStartPositions = null;
    _panTotalDelta = Offset.zero;
    _dragOverrides.value = const {};
    _lowerTimer?.cancel();
    // A frame past the slide, so the last frame of it is still raised.
    _lowerTimer = Timer(
      kCardSettleDuration + const Duration(milliseconds: 16),
      () {
        if (mounted) setState(() => _raisedIds = const {});
      },
    );
  }

  void _raise(Set<String> ids) {
    _lowerTimer?.cancel();
    setState(() => _raisedIds = ids);
  }

  /// Zooms/scrolls so [targets] are centered and fit in the viewport.
  ///
  /// Unlike [_setZoom] (which keeps a point fixed at its current on-screen
  /// position — right for zoom-under-cursor/zoom-buttons), this jumps the
  /// viewport to a brand-new center, so it computes the target scroll
  /// offset directly rather than an anchor-preserving delta.
  void _focusOnNodes(List<ProjectorNode> targets) {
    if (targets.isEmpty) return;
    if (!_horizontalController.hasClients || !_verticalController.hasClients) {
      return;
    }
    _closeQuickStatus();

    final minX = targets.map((n) => n.x).reduce(min);
    final maxX = targets.map((n) => n.x + _cardWidth).reduce(max);
    final minY = targets.map((n) => n.y).reduce(min);
    final maxY = targets.map((n) => n.y + _cardHeight).reduce(max);

    final boxWidth = (maxX - minX) + _focusPadding * 2;
    final boxHeight = (maxY - minY) + _focusPadding * 2;
    final centerX = (minX + maxX) / 2;
    final centerY = (minY + maxY) / 2;

    final viewportWidth = _horizontalController.position.viewportDimension;
    final viewportHeight = _verticalController.position.viewportDimension;

    final fitZoom = min(viewportWidth / boxWidth, viewportHeight / boxHeight);
    final newZoom = fitZoom.clamp(0.5, 2.0).toDouble();

    final newScrollX = (centerX * newZoom) - (viewportWidth / 2);
    final newScrollY = (centerY * newZoom) - (viewportHeight / 2);

    if (newZoom == _currentZoom) {
      // Zoom isn't changing, so canvasWidth/canvasHeight (derived from
      // _currentZoom) won't change either, which means nothing forces a
      // relayout to pick up a correctPixels()-style silent adjustment —
      // correctPixels only takes visible effect piggybacking on a relayout
      // that was going to happen anyway (see _setZoom's early-return for
      // the same reason). A plain jumpTo() goes through the normal,
      // notifying scroll pipeline instead, so it repaints on its own.
      _horizontalController.jumpTo(
        newScrollX.clamp(0.0, _horizontalController.position.maxScrollExtent),
      );
      _verticalController.jumpTo(
        newScrollY.clamp(0.0, _verticalController.position.maxScrollExtent),
      );
      return;
    }

    // Same "correct pixels before setState" trick as _setZoom, so the
    // scroll view doesn't visibly jump/animate across two frames.
    _horizontalController.position.correctPixels(
      newScrollX.clamp(0.0, double.infinity),
    );
    _verticalController.position.correctPixels(
      newScrollY.clamp(0.0, double.infinity),
    );

    setState(() {
      _currentZoom = newZoom;
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_horizontalController.hasClients) {
        _horizontalController.jumpTo(
          newScrollX.clamp(0.0, _horizontalController.position.maxScrollExtent),
        );
      }
      if (_verticalController.hasClients) {
        _verticalController.jumpTo(
          newScrollY.clamp(0.0, _verticalController.position.maxScrollExtent),
        );
      }
    });
  }

  /// Centres the card of [id] in the viewport at the current zoom, unless it
  /// is already wholly in view.
  void _revealNode(String id) {
    if (!mounted) return;
    if (!_horizontalController.hasClients || !_verticalController.hasClients) {
      return;
    }
    final node = ref
        .read(workspaceProvider)
        .where((n) => n.id == id)
        .firstOrNull;
    if (node == null) return;
    final h = _horizontalController.position;
    final v = _verticalController.position;
    final card =
        Offset(node.x, node.y) * _currentZoom &
        const Size(_cardWidth, _cardHeight) * _currentZoom;
    final view =
        Offset(h.pixels, v.pixels) &
        Size(h.viewportDimension, v.viewportDimension);
    if (view.contains(card.topLeft) && view.contains(card.bottomRight)) {
      return;
    }
    _horizontalController.jumpTo(
      (card.center.dx - h.viewportDimension / 2).clamp(0.0, h.maxScrollExtent),
    );
    _verticalController.jumpTo(
      (card.center.dy - v.viewportDimension / 2).clamp(0.0, v.maxScrollExtent),
    );
  }

  List<Widget> _buildGroupMenuItems(
    ProjectorNode node,
    WorkspaceNotifier notifier,
    List<ProjectorGroup> groups,
  ) {
    // Collect affected node IDs: if the node is selected, apply to all selected.
    final selected = ref.read(selectionProvider);
    final targetIds = selected.contains(node.id)
        ? selected.toList()
        : [node.id];

    return [
      ...groups.map(
        (g) => MenuItemButton(
          onPressed: () => notifier.assignNodesToGroup(targetIds, g.id),
          leadingIcon: Container(
            width: 12,
            height: 12,
            decoration: BoxDecoration(
              color: Color(g.color),
              shape: BoxShape.circle,
            ),
          ),
          trailingIcon: node.groupId == g.id
              ? Icon(
                  Icons.check,
                  size: 16,
                  color: Theme.of(context).colorScheme.primary,
                )
              : null,
          child: Text(g.name),
        ),
      ),
      if (groups.isNotEmpty) const Divider(height: 1),
      MenuItemButton(
        onPressed: () async {
          final newGroup = await showNewGroupDialog(
            context,
            projectorIds: targetIds,
          );
          if (newGroup != null) {
            notifier.assignNodesToGroup(targetIds, newGroup.id);
          }
        },
        child: const Text('New Group...'),
      ),
      if (node.groupId != null)
        MenuItemButton(
          onPressed: () => notifier.assignNodesToGroup(targetIds, null),
          child: const Text('Remove from Group'),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final nodes = ref.watch(workspaceProvider);
    final notifier = ref.read(workspaceProvider.notifier);
    final groups = notifier.groups;
    final groupMap = {for (var g in groups) g.id: g};

    // The quick status closes by itself when what it was opened for goes:
    // the selection changes (a delete deselects too), Alignment starts, or
    // the view switches to Monitoring.
    ref.listen(selectionProvider, (previous, next) {
      if (!setEquals(previous, next)) _closeQuickStatus();
    });
    ref.listen(alignmentProvider.select((s) => s.active), (_, active) {
      if (active) _closeQuickStatus();
    });
    ref.listen(appSettingsProvider.select((s) => s.isMonitoringView), (
      _,
      monitoring,
    ) {
      if (monitoring) _closeQuickStatus();
    });
    // A card of the drag in progress going away (an undo of its add, a delete,
    // a new project) ends the drag: its gesture may never get a release.
    ref.listen(workspaceProvider, (_, next) {
      final starts = _panStartPositions;
      if (starts == null) return;
      final ids = {for (final n in next) n.id};
      if (!starts.keys.every(ids.contains)) _abortDrag();
    });
    ref.listen(canvasRevealProvider, (_, request) {
      // After the frame that switches the view back to Controls.
      if (request != null) {
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => _revealNode(request.nodeId),
        );
      }
    });

    // Three layers, each in list order: unselected cards, selected cards (so
    // a ring is never covered and a drop changes nothing when its raise
    // ends), then the raised cards (dragged or still sliding) on top.
    final selectedIds = ref.watch(selectionProvider);
    final paintOrder = [
      ...nodes.where(
        (n) => !selectedIds.contains(n.id) && !_raisedIds.contains(n.id),
      ),
      ...nodes.where(
        (n) => selectedIds.contains(n.id) && !_raisedIds.contains(n.id),
      ),
      ...nodes.where((n) => _raisedIds.contains(n.id)),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final canvasWidth = (_workspaceWidth * _currentZoom).clamp(
          constraints.maxWidth,
          double.infinity,
        );
        final canvasHeight = (_workspaceHeight * _currentZoom).clamp(
          constraints.maxHeight,
          double.infinity,
        );

        return OverlayPortal.overlayChildLayoutBuilder(
          controller: _quickStatus,
          overlayChildBuilder: _buildQuickStatus,
          child: MouseRegion(
            cursor: _isPanning
                ? (defaultTargetPlatform == TargetPlatform.macOS
                      ? SystemMouseCursors.grabbing
                      : SystemMouseCursors.move)
                : MouseCursor.defer,
            child: Stack(
              children: [
                // The Scrollable Workspace
                Shortcuts(
                  shortcuts: {
                    primaryShortcut(LogicalKeyboardKey.keyA):
                        const SelectAllIntent(),
                    primaryShortcut(LogicalKeyboardKey.keyD):
                        const DeselectAllIntent(),
                    // Select in Group — takes the group from the first/only
                    // selected projector (see the action below); a no-op if
                    // nothing is selected or the selection has no group.
                    primaryShortcut(LogicalKeyboardKey.keyG):
                        const SelectGroupIntent(),
                    const SingleActivator(LogicalKeyboardKey.delete):
                        const DeleteIntent(),
                    // The Mac key labelled "delete" is Backspace and MacBooks
                    // have no forward-delete key, so it removes the selection
                    // there too. No text field lives in this subtree, and one
                    // in a dialog sits on another route, so it keeps Backspace.
                    if (defaultTargetPlatform == TargetPlatform.macOS)
                      const SingleActivator(LogicalKeyboardKey.backspace):
                          const DeleteIntent(),
                    primaryShortcut(LogicalKeyboardKey.keyZ):
                        const UndoIntent(),
                    // Redo is Ctrl+Y here (Windows/Linux convention). macOS
                    // uses Cmd+Shift+Z instead, matching platform convention —
                    // bound via the native Edit menu in mac_menu_bar.dart, not
                    // here, so there's exactly one macOS Redo binding rather
                    // than this plus a non-standard Cmd+Y.
                    if (defaultTargetPlatform != TargetPlatform.macOS)
                      const SingleActivator(
                        LogicalKeyboardKey.keyY,
                        control: true,
                      ): const RedoIntent(),

                    // ── Lens Shift — normal speed (arrow only) ───────────────────
                    const SingleActivator(LogicalKeyboardKey.arrowUp):
                        const SendCommandIntent('VXX:LNSI3=+00100'),
                    const SingleActivator(LogicalKeyboardKey.arrowDown):
                        const SendCommandIntent('VXX:LNSI3=+00101'),
                    const SingleActivator(LogicalKeyboardKey.arrowLeft):
                        const SendCommandIntent('VXX:LNSI2=+00101'),
                    const SingleActivator(LogicalKeyboardKey.arrowRight):
                        const SendCommandIntent('VXX:LNSI2=+00100'),

                    // ── Lens Shift — fast speed (Shift + arrow) ──────────────────
                    const SingleActivator(
                      LogicalKeyboardKey.arrowUp,
                      shift: true,
                    ): const SendCommandIntent(
                      'VXX:LNSI3=+00200',
                    ),
                    const SingleActivator(
                      LogicalKeyboardKey.arrowDown,
                      shift: true,
                    ): const SendCommandIntent(
                      'VXX:LNSI3=+00201',
                    ),
                    const SingleActivator(
                      LogicalKeyboardKey.arrowLeft,
                      shift: true,
                    ): const SendCommandIntent(
                      'VXX:LNSI2=+00201',
                    ),
                    const SingleActivator(
                      LogicalKeyboardKey.arrowRight,
                      shift: true,
                    ): const SendCommandIntent(
                      'VXX:LNSI2=+00200',
                    ),

                    // Lens Shift - slow speed (primary modifier + arrow:
                    // Cmd on macOS, Ctrl elsewhere, as the Keyboard Shortcuts
                    // dialog labels it)
                    primaryShortcut(LogicalKeyboardKey.arrowUp):
                        const SendCommandIntent('VXX:LNSI3=+00000'),
                    primaryShortcut(LogicalKeyboardKey.arrowDown):
                        const SendCommandIntent('VXX:LNSI3=+00001'),
                    primaryShortcut(LogicalKeyboardKey.arrowLeft):
                        const SendCommandIntent('VXX:LNSI2=+00001'),
                    primaryShortcut(LogicalKeyboardKey.arrowRight):
                        const SendCommandIntent('VXX:LNSI2=+00000'),

                    // ── Shutter ───────────────────────────────────────────────────
                    const SingleActivator(LogicalKeyboardKey.keyI):
                        const SendCommandIntent('OSH:1'),
                    const SingleActivator(LogicalKeyboardKey.keyO):
                        const SendCommandIntent('OSH:0'),
                    // A held P would flip the shutter on every repeat.
                    const SingleActivator(
                      LogicalKeyboardKey.keyP,
                      includeRepeats: false,
                    ): const SendCommandIntent(
                      kShutterToggleCommand,
                    ),

                    // ── Focus (F = selected, falls back to all; Shift+F = all) ───
                    const SingleActivator(LogicalKeyboardKey.keyF):
                        const FocusOnNodesIntent(allProjectors: false),
                    const SingleActivator(LogicalKeyboardKey.keyF, shift: true):
                        const FocusOnNodesIntent(allProjectors: true),

                    // Ctrl+F (Cmd+F on macOS): the control bar's find bar. A
                    // held key opens it once.
                    primaryShortcut(
                      LogicalKeyboardKey.keyF,
                      includeRepeats: false,
                    ): const OpenPanelSearchIntent(),

                    // ── Alignment mode (only while it's on) ─────────────────
                    // `<` / `>` are Shift+comma / Shift+period; the bare keys
                    // work too so no modifier is needed.
                    const SingleActivator(LogicalKeyboardKey.comma):
                        const AlignmentStepIntent(-1),
                    const SingleActivator(
                      LogicalKeyboardKey.comma,
                      shift: true,
                    ): const AlignmentStepIntent(
                      -1,
                    ),
                    const SingleActivator(LogicalKeyboardKey.period):
                        const AlignmentStepIntent(1),
                    const SingleActivator(
                      LogicalKeyboardKey.period,
                      shift: true,
                    ): const AlignmentStepIntent(
                      1,
                    ),
                    const SingleActivator(LogicalKeyboardKey.keyA):
                        const AlignmentShowAllIntent(),
                    const SingleActivator(LogicalKeyboardKey.keyN):
                        const AlignmentNeighboursIntent(),
                    const SingleActivator(LogicalKeyboardKey.escape):
                        const CanvasEscapeIntent(),

                    // ── Quick status of the one selected card ───────────────
                    // A held Space would toggle it on every repeat.
                    const SingleActivator(
                      LogicalKeyboardKey.space,
                      includeRepeats: false,
                    ): const QuickStatusIntent(),
                  },
                  child: Actions(
                    actions: {
                      AlignmentStepIntent:
                          _AlignmentAction<AlignmentStepIntent>(
                            ref,
                            (a, intent) =>
                                intent.delta > 0 ? a.next() : a.previous(),
                          ),
                      AlignmentShowAllIntent:
                          _AlignmentAction<AlignmentShowAllIntent>(
                            ref,
                            (a, _) => a.toggleShowAll(),
                          ),
                      AlignmentNeighboursIntent:
                          _AlignmentAction<AlignmentNeighboursIntent>(
                            ref,
                            (a, _) => a.toggleNeighbours(),
                          ),
                      CanvasEscapeIntent:
                          _ConditionalAction<CanvasEscapeIntent>(
                            // During a drag (which _handleKeyEvent cancels, so
                            // it works with any focus), and while a cancelled
                            // one's gesture or key is still down, Escape is
                            // taken here and does nothing else.
                            enabled: () =>
                                _panStartPositions != null ||
                                _dragCancelled ||
                                _escapeSwallowed ||
                                _quickStatus.isShowing ||
                                ref.read(alignmentProvider).active,
                            onInvoke: () {
                              if (_panStartPositions != null ||
                                  _dragCancelled ||
                                  _escapeSwallowed) {
                                return;
                              } else if (_quickStatus.isShowing) {
                                _closeQuickStatus();
                              } else {
                                ref.read(alignmentProvider.notifier).exit();
                              }
                            },
                          ),
                      QuickStatusIntent: _ConditionalAction<QuickStatusIntent>(
                        enabled: () =>
                            _quickStatus.isShowing || _canOpenQuickStatus(),
                        onInvoke: () => _quickStatus.isShowing
                            ? _closeQuickStatus()
                            : _openQuickStatus(),
                      ),
                      SelectAllIntent: CallbackAction<SelectAllIntent>(
                        onInvoke: (intent) => notifier.selectAll(),
                      ),
                      DeselectAllIntent: CallbackAction<DeselectAllIntent>(
                        onInvoke: (intent) => notifier.deselectAll(),
                      ),
                      SelectGroupIntent: CallbackAction<SelectGroupIntent>(
                        onInvoke: (intent) {
                          final selectedIds = ref.read(selectionProvider);
                          if (selectedIds.isEmpty) return null;
                          // "First" means first in canvas/list order, not
                          // insertion order into the (unordered) selection set.
                          final anchor = nodes.firstWhere(
                            (n) => selectedIds.contains(n.id),
                          );
                          final groupId = anchor.groupId;
                          if (groupId != null) {
                            notifier.selectNodesInGroup(groupId);
                          }
                          return null;
                        },
                      ),
                      SendCommandIntent: CallbackAction<SendCommandIntent>(
                        // Arrow keys (lens steps) and O / I / P (shutter) ask
                        // by the same desktop choices as the control bar.
                        onInvoke: (intent) => sendWithConfirmation(
                          context,
                          ref,
                          intent.command,
                          source: CommandSource.shortcut,
                        ),
                      ),
                      UndoIntent: CallbackAction<UndoIntent>(
                        onInvoke: (intent) => notifier.undo(),
                      ),
                      RedoIntent: CallbackAction<RedoIntent>(
                        onInvoke: (intent) => notifier.redo(),
                      ),
                      OpenPanelSearchIntent:
                          CallbackAction<OpenPanelSearchIntent>(
                            onInvoke: (intent) {
                              ref
                                  .read(panelSearchRequestProvider.notifier)
                                  .request();
                              return null;
                            },
                          ),
                      FocusOnNodesIntent: CallbackAction<FocusOnNodesIntent>(
                        onInvoke: (intent) {
                          final selectedIds = ref.read(selectionProvider);
                          final targets =
                              (intent.allProjectors || selectedIds.isEmpty)
                              ? nodes
                              : nodes
                                    .where((n) => selectedIds.contains(n.id))
                                    .toList();
                          _focusOnNodes(targets);
                          return null;
                        },
                      ),
                      DeleteIntent: CallbackAction<DeleteIntent>(
                        onInvoke: (intent) async {
                          final selectedCount = ref
                              .read(selectionProvider)
                              .length;
                          if (selectedCount == 0) return;
                          final confirm = await _confirmDeleteProjectors(
                            context,
                            selectedCount,
                          );
                          if (confirm) notifier.deleteSelected();
                          return null;
                        },
                      ),
                    },
                    child: Focus(
                      focusNode: _canvasFocus,
                      autofocus: true,
                      canRequestFocus: true,
                      // The Esc that answered a question must not go on, as
                      // its repeats, to leave Alignment mode.
                      onKeyEvent: dropHeldAnswerKeyRepeats,
                      // Outer listener: Captures middle-mouse panning independently of scroll contents
                      child: Listener(
                        onPointerDown: (event) {
                          if (event.buttons == kMiddleMouseButton) {
                            setState(() => _isPanning = true);
                          }
                        },
                        onPointerUp: (event) {
                          if (_isPanning) setState(() => _isPanning = false);
                        },
                        onPointerCancel: (event) {
                          if (_isPanning) setState(() => _isPanning = false);
                        },
                        // Trackpad pinch. Here rather than on the inner
                        // listener: this one doesn't scroll, so localPosition
                        // stays valid as the zoom moves the scroll offsets.
                        onPointerPanZoomStart: (_) =>
                            _pinchStartZoom = _currentZoom,
                        onPointerPanZoomUpdate: (event) {
                          _setZoom(
                            _pinchStartZoom * event.scale,
                            contentOffset:
                                event.localPosition +
                                Offset(
                                  _horizontalController.offset,
                                  _verticalController.offset,
                                ),
                          );
                        },
                        onPointerMove: (event) {
                          final panning = event.buttons == kMiddleMouseButton;
                          if (panning != _isPanning) {
                            setState(() => _isPanning = panning);
                          }
                          if (panning) {
                            if (_horizontalController.hasClients) {
                              _horizontalController.jumpTo(
                                (_horizontalController.offset - event.delta.dx)
                                    .clamp(
                                      0.0,
                                      _horizontalController
                                          .position
                                          .maxScrollExtent,
                                    ),
                              );
                            }
                            if (_verticalController.hasClients) {
                              _verticalController.jumpTo(
                                (_verticalController.offset - event.delta.dy)
                                    .clamp(
                                      0.0,
                                      _verticalController
                                          .position
                                          .maxScrollExtent,
                                    ),
                              );
                            }
                          }
                        },
                        child: AppScrollbar(
                          controller: _verticalController,
                          thumbVisibility: true,
                          child: AppScrollbar(
                            controller: _horizontalController,
                            thumbVisibility: true,
                            notificationPredicate: (notif) => notif.depth == 1,
                            child: SingleChildScrollView(
                              controller: _verticalController,
                              scrollDirection: Axis.vertical,
                              physics: _isMultiSelect
                                  ? const NeverScrollableScrollPhysics()
                                  : null,
                              child: SingleChildScrollView(
                                controller: _horizontalController,
                                scrollDirection: Axis.horizontal,
                                physics: _isMultiSelect
                                    ? const NeverScrollableScrollPhysics()
                                    : null,
                                // Inner listener: Captures scroll wheel zoom and intercepts it before SingleChildScrollView acts
                                child: Listener(
                                  onPointerSignal: (pointerSignal) {
                                    if (pointerSignal is PointerScrollEvent) {
                                      if (_isMultiSelect) {
                                        final double scrollDelta =
                                            pointerSignal.scrollDelta.dy;
                                        if (scrollDelta > 0) {
                                          final newZoom = double.parse(
                                            (_currentZoom - 0.1)
                                                .toStringAsFixed(1),
                                          );
                                          _setZoom(
                                            newZoom.clamp(0.5, 2.0),
                                            contentOffset:
                                                pointerSignal.localPosition,
                                          );
                                        } else if (scrollDelta < 0) {
                                          final newZoom = double.parse(
                                            (_currentZoom + 0.1)
                                                .toStringAsFixed(1),
                                          );
                                          _setZoom(
                                            newZoom.clamp(0.5, 2.0),
                                            contentOffset:
                                                pointerSignal.localPosition,
                                          );
                                        }
                                      }
                                    }
                                  },
                                  child: GestureDetector(
                                    supportedDevices: kCanvasDragDevices,
                                    // As on a card: a click or a marquee gives
                                    // the canvas its keys back from a text
                                    // field or a button of the control bar.
                                    onTap: () {
                                      _canvasFocus.requestFocus();
                                      notifier.deselectAll();
                                    },
                                    onPanStart: (details) {
                                      if (_isPanning) return;
                                      _canvasFocus.requestFocus();
                                      _closeQuickStatus();
                                      _selectionAnchor = details.localPosition;
                                      _marqueeRect.value =
                                          details.localPosition & Size.zero;
                                      notifier.startMarqueeSelection(
                                        append: _isMultiSelect,
                                      );
                                    },
                                    onPanUpdate: (details) {
                                      if (_isPanning) return;
                                      final anchor = _selectionAnchor;
                                      if (anchor == null) return;
                                      _marqueeRect.value = Rect.fromPoints(
                                        anchor,
                                        details.localPosition,
                                      );
                                      notifier.selectNodesInRect(
                                        Rect.fromPoints(
                                          anchor / _currentZoom,
                                          details.localPosition / _currentZoom,
                                        ),
                                        append: _isMultiSelect,
                                      );
                                    },
                                    onPanEnd: (details) {
                                      if (_isPanning) return;
                                      _selectionAnchor = null;
                                      _marqueeRect.value = null;
                                      notifier.endMarqueeSelection();
                                    },
                                    child: Container(
                                      width: canvasWidth,
                                      height: canvasHeight,
                                      color: Colors
                                          .transparent, // Capture gestures
                                      child: Stack(
                                        clipBehavior: Clip.none,
                                        children: [
                                          // Background grid isolated in its own
                                          // layer (RepaintBoundary) so it
                                          // rasterizes once and stays cached while
                                          // cards are dragged on top of it,
                                          // instead of the whole 3000x3000 grid
                                          // repainting on every pointer move.
                                          Positioned.fill(
                                            child: RepaintBoundary(
                                              child: CustomPaint(
                                                painter: GridPainter(
                                                  Theme.of(context).dividerColor
                                                      .withValues(alpha: 0.1),
                                                  _gridStep * _currentZoom,
                                                ),
                                              ),
                                            ),
                                          ),
                                          // Render projector nodes; the cards
                                          // being dragged last, so they paint
                                          // above the rest. Keyed, so moving
                                          // them in the list rebuilds nothing.
                                          ...paintOrder.map(
                                            (node) => ProjectorCard(
                                              key: ValueKey(node.id),
                                              node: node,
                                              raised: _raisedIds.contains(
                                                node.id,
                                              ),
                                              group: node.groupId != null
                                                  ? groupMap[node.groupId]
                                                  : null,
                                              dragOverrides: _dragOverrides,
                                              zoom: _currentZoom,
                                              onTap: () {
                                                // After a Tab into the control
                                                // bar a click must give the
                                                // canvas keys (Space, Esc)
                                                // back, not leave them on the
                                                // focused button.
                                                _canvasFocus.requestFocus();
                                                // In Alignment mode a click
                                                // focuses the card and
                                                // Ctrl+click toggles it as a
                                                // neighbour instead of
                                                // selecting.
                                                final alignment = ref.read(
                                                  alignmentProvider.notifier,
                                                );
                                                if (ref
                                                    .read(alignmentProvider)
                                                    .active) {
                                                  _isMultiSelect
                                                      ? alignment
                                                            .toggleManualNeighbour(
                                                              node.id,
                                                            )
                                                      : alignment.focus(
                                                          node.id,
                                                        );
                                                  return;
                                                }
                                                notifier.selectNodeOnTap(
                                                  node.id,
                                                  multiSelect: _isMultiSelect,
                                                );
                                              },
                                              onPanDown: (details) {
                                                // A new press: a release lost
                                                // after a cancel can't leave
                                                // this one ignored.
                                                _dragCancelled = false;
                                                _dragAborted = false;
                                                _grabInCard =
                                                    details.localPosition;
                                                // The second click of a double
                                                // click on a confirm button
                                                // lands on the card under the
                                                // dialog: it selects nothing.
                                                if (clickGuardActive) return;
                                                if (_isMultiSelect &&
                                                    ref
                                                        .read(alignmentProvider)
                                                        .active) {
                                                  return;
                                                }
                                                notifier.selectNodeOnDown(
                                                  node.id,
                                                  multiSelect: _isMultiSelect,
                                                );
                                              },
                                              onPanUpdate: (details) =>
                                                  _onCardPanUpdate(
                                                    node,
                                                    details,
                                                    nodes,
                                                  ),
                                              onPanEnd: (_) => _onCardPanEnd(),
                                              onEdit: () {
                                                showDialog(
                                                  context: context,
                                                  builder: (context) =>
                                                      EditProjectorDialog(
                                                        node: node,
                                                        existingIps: nodes
                                                            .map(
                                                              (n) =>
                                                                  n.ipAddress,
                                                            )
                                                            .where(
                                                              (ip) =>
                                                                  ip !=
                                                                  node.ipAddress,
                                                            )
                                                            .toSet(),
                                                        onSave:
                                                            (
                                                              ip,
                                                              port,
                                                              login,
                                                              password,
                                                            ) {
                                                              notifier
                                                                  .updateNode(
                                                                    node.id,
                                                                    ip,
                                                                    port,
                                                                    login,
                                                                    password,
                                                                  );
                                                            },
                                                      ),
                                                );
                                              },
                                              onQuickStatus: () =>
                                                  _openQuickStatusFor(node.id),
                                              onDelete: () async {
                                                final selectedIds = ref.read(
                                                  selectionProvider,
                                                );
                                                final selectedCount =
                                                    selectedIds.length;
                                                final isMultiDelete =
                                                    selectedIds.contains(
                                                      node.id,
                                                    ) &&
                                                    selectedCount > 1;
                                                final confirm =
                                                    await _confirmDeleteProjectors(
                                                      context,
                                                      isMultiDelete
                                                          ? selectedCount
                                                          : 1,
                                                      single: isMultiDelete
                                                          ? null
                                                          : node,
                                                    );
                                                if (confirm) {
                                                  if (isMultiDelete) {
                                                    notifier.deleteSelected();
                                                  } else {
                                                    notifier.deleteNode(
                                                      node.id,
                                                    );
                                                  }
                                                }
                                              },
                                              onColorCorrection: () {
                                                showDialog(
                                                  context: context,
                                                  builder: (_) =>
                                                      ColorCorrectionDialog(
                                                        node: node,
                                                      ),
                                                );
                                              },
                                              onBrightnessControl: () {
                                                final targets =
                                                    brightnessTargets(
                                                      node,
                                                      ref.read(
                                                        selectionProvider,
                                                      ),
                                                      nodes,
                                                    );
                                                showDialog(
                                                  context: context,
                                                  builder: (_) =>
                                                      targets.length > 1
                                                      ? MultiBrightnessDialog(
                                                          nodes: targets,
                                                        )
                                                      : BrightnessControlDialog(
                                                          node: node,
                                                        ),
                                                );
                                              },
                                              onGeometryCorrection: () {
                                                showDialog(
                                                  context: context,
                                                  builder: (_) =>
                                                      GeometryCorrectionDialog(
                                                        node: node,
                                                      ),
                                                );
                                              },
                                              onEdgeBlending: () {
                                                final targets =
                                                    edgeBlendTargets(
                                                      node,
                                                      ref.read(
                                                        selectionProvider,
                                                      ),
                                                      nodes,
                                                    );
                                                showDialog(
                                                  context: context,
                                                  builder: (_) =>
                                                      EdgeBlendingDialog(
                                                        nodes: targets,
                                                      ),
                                                );
                                              },
                                              onRemotePreview: () {
                                                final selectedIds = ref.read(
                                                  selectionProvider,
                                                );
                                                final targets =
                                                    selectedIds.contains(
                                                          node.id,
                                                        ) &&
                                                        selectedIds.length > 1
                                                    ? nodes
                                                          .where(
                                                            (n) => selectedIds
                                                                .contains(n.id),
                                                          )
                                                          .toList()
                                                    : [node];
                                                showRemotePreviewDialog(
                                                  context,
                                                  targets,
                                                  groups: groupMap,
                                                );
                                              },
                                              onSelectGroup:
                                                  node.groupId != null
                                                  ? () => notifier
                                                        .selectNodesInGroup(
                                                          node.groupId!,
                                                        )
                                                  : null,
                                              buildGroupMenuItems: () =>
                                                  _buildGroupMenuItems(
                                                    node,
                                                    notifier,
                                                    groups,
                                                  ),
                                            ),
                                          ),

                                          // Selection marquee — painted from a
                                          // ValueNotifier so the drag repaints
                                          // only this overlay, not the card tree.
                                          Positioned.fill(
                                            child: IgnorePointer(
                                              child: CustomPaint(
                                                painter: _MarqueePainter(
                                                  rect: _marqueeRect,
                                                  color: Theme.of(context)
                                                      .colorScheme
                                                      .primary,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),

                // Zoom Controls overlay at bottom left
                Positioned(
                  bottom: 16,
                  left: 16,
                  child: _PanelSearchShortcut(
                    child: _ZoomControl(
                      currentZoom: _currentZoom,
                      onZoomChanged: (zoom) => _setZoom(zoom),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Ctrl+F (Cmd+F on macOS) anywhere in the canvas area, its zoom buttons
/// included: asks the control bar to open the panel's find bar. A held key
/// asks once.
class _PanelSearchShortcut extends ConsumerWidget {
  const _PanelSearchShortcut({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Shortcuts(
      shortcuts: {
        primaryShortcut(LogicalKeyboardKey.keyF, includeRepeats: false):
            const OpenPanelSearchIntent(),
      },
      child: Actions(
        actions: {
          OpenPanelSearchIntent: CallbackAction<OpenPanelSearchIntent>(
            onInvoke: (_) {
              ref.read(panelSearchRequestProvider.notifier).request();
              return null;
            },
          ),
        },
        child: child,
      ),
    );
  }
}

class GridPainter extends CustomPainter {
  final Color gridColor;
  final double step;

  GridPainter(this.gridColor, this.step);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = gridColor
      ..strokeWidth = 1;

    for (double i = 0; i < size.width; i += step) {
      canvas.drawLine(Offset(i, 0), Offset(i, size.height), paint);
    }

    for (double i = 0; i < size.height; i += step) {
      canvas.drawLine(Offset(0, i), Offset(size.width, i), paint);
    }
  }

  @override
  bool shouldRepaint(covariant GridPainter oldDelegate) {
    return oldDelegate.gridColor != gridColor || oldDelegate.step != step;
  }
}

/// Paints the rubber-band selection rectangle. Driven directly by a
/// [ValueNotifier] via `super.repaint`, so the marquee drag repaints this
/// overlay alone — the parent [ProjectorWorkspace] never rebuilds.
class _MarqueePainter extends CustomPainter {
  _MarqueePainter({required ValueNotifier<Rect?> rect, required this.color})
    : _rect = rect,
      super(repaint: rect);

  final ValueNotifier<Rect?> _rect;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = _rect.value;
    if (rect == null || rect.isEmpty) return;
    canvas.drawRect(rect, Paint()..color = color.withValues(alpha: 0.2));
    canvas.drawRect(
      rect,
      Paint()
        ..color = color
        ..strokeWidth = 1
        ..style = PaintingStyle.stroke,
    );
  }

  @override
  bool shouldRepaint(_MarqueePainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate._rect != _rect;
}

class _ZoomControl extends StatefulWidget {
  final double currentZoom;
  final ValueChanged<double> onZoomChanged;

  const _ZoomControl({required this.currentZoom, required this.onZoomChanged});

  @override
  State<_ZoomControl> createState() => _ZoomControlState();
}

class _ZoomControlState extends State<_ZoomControl> {
  /// Half the 40 px round icon buttons, also their focus ring's.
  static const double _zoomButtonRadius = 20;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    // Its own traversal group: the two buttons are one stop of the screen's
    // order, wherever the zoom cluster lies against the control bar.
    return FocusTraversalGroup(
      child: MouseRegion(
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          height: 40,
          decoration: BoxDecoration(
            color: colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(20),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.1),
                blurRadius: 4,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              RingFocus(
                radius: _zoomButtonRadius,
                child: IconButton(
                  style: RingFocus.style(),
                  icon: const Icon(Icons.zoom_out, size: 20),
                  onPressed: () {
                    final newZoom = double.parse(
                      (widget.currentZoom - 0.1).toStringAsFixed(1),
                    );
                    widget.onZoomChanged(newZoom.clamp(0.5, 2.0));
                  },
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8.0),
                child: Text('${(widget.currentZoom * 100).round()}%'),
              ),
              RingFocus(
                radius: _zoomButtonRadius,
                child: IconButton(
                  style: RingFocus.style(),
                  icon: const Icon(Icons.zoom_in, size: 20),
                  onPressed: () {
                    final newZoom = double.parse(
                      (widget.currentZoom + 0.1).toStringAsFixed(1),
                    );
                    widget.onZoomChanged(newZoom.clamp(0.5, 2.0));
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
