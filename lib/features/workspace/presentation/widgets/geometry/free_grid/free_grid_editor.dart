import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../domain/free_grid_edit_state.dart';
import '../../../../domain/projector_node.dart';
import '../../../../domain/warp_codec.dart';
import '../../../../domain/warp_curve_grid.dart';
import '../../../../domain/warp_session_state.dart';
import '../../../providers/app_settings_provider.dart';
import '../../../providers/free_grid_edit_provider.dart';
import '../../../providers/warp_edit_session_provider.dart';
import '../../dialog_title_bar.dart';
import 'free_grid_canvas_card.dart';
import 'free_grid_controls_card.dart';
import 'free_grid_memory_menu.dart';
import 'free_grid_parts.dart';
import 'free_grid_projector_sync.dart';

/// The body of the Geometry Correction dialog in the Free grid: the canvas
/// card, the controls card, and what they do with the session of one
/// projector ([warpEditSessionProvider]) and the edits ([freeGridEditProvider]).
///
/// What this widget put on the projector (the grid overlay, the cursor, the
/// marks) is taken off again when it goes: when the mode changes through
/// [turnOffProjectorOverlays] and, as a last resort, when it is disposed
/// with the dialog.
class FreeGridEditor extends ConsumerStatefulWidget {
  const FreeGridEditor({super.key, required this.node, this.locked = false});

  final ProjectorNode node;

  /// The dialog is leaving the Free grid and waits for the projector to
  /// take the overlay off: nothing here may start a read or a write until
  /// the mode change is done. The layout does not change.
  final bool locked;

  @override
  ConsumerState<FreeGridEditor> createState() => FreeGridEditorState();
}

class FreeGridEditorState extends ConsumerState<FreeGridEditor> {
  // Captured while mounted: `ref` cannot be used in [dispose], and the
  // off-commands of a closing dialog must still go out. The subscription
  // keeps the (auto-dispose) session alive until they have.
  late final ProviderContainer _container;
  late final ProviderSubscription<WarpSessionState> _subscription;
  late final WarpEditSession _session;
  late final FreeGridProjectorSync _sync;

  // The cursor and the overlay colour start as the operator left them; the
  // grid overlay itself starts off (see [AppSettings.freeGridOverlayRgb]).
  late FreeGridProjectorSettings _settings;

  String get _id => widget.node.id;

  WarpSessionState get _state => _container.read(warpEditSessionProvider(_id));

  FreeGridEdit get _edit => ref.read(freeGridEditProvider(_id).notifier);

  FreeGridEditState get _editState => ref.read(freeGridEditProvider(_id));

  /// The dialog is leaving the mode, or the stored table is being put back on
  /// the projector: nothing here may start.
  bool get _locked => widget.locked || _editState.puttingBack;

  @override
  void initState() {
    super.initState();
    _container = ProviderScope.containerOf(context, listen: false);
    final prefs = ref.read(appSettingsProvider);
    _settings = FreeGridProjectorSettings(
      cursorOn: prefs.freeGridCursorOn,
      // A colour the picker does not offer (a hand-edited file) is Green.
      overlayRgb:
          freeGridOverlayColors.any((c) => c.rgb == prefs.freeGridOverlayRgb)
          ? prefs.freeGridOverlayRgb
          : AppSettings.defaultFreeGridOverlayRgb,
      livePreview: prefs.freeGridLivePreview,
    );
    _subscription = _container.listen(warpEditSessionProvider(_id), (_, _) {});
    _session = _container.read(warpEditSessionProvider(_id).notifier);
    _sync = FreeGridProjectorSync(
      session: _session,
      readSession: () => _state,
      settings: () => _settings.copyWith(livePreview: _editState.livePreview),
    );
    ref.listenManual(
      freeGridEditProvider(_id),
      _sync.onEdit,
      fireImmediately: true,
    );
    ref.listenManual(warpEditSessionProvider(_id), _sync.onSession);
    ref.listenManual(warpEditSessionProvider(_id), _onOnlyShown);
    // A resize (or its undo) changes the grid the overlay must show: it is
    // sent again with the new size. A memory that is read has no grid in
    // between and is sent by its own path.
    ref.listenManual(
      freeGridEditProvider(_id).select(
        (e) => e.current == null ? null : (e.current!.columns, e.current!.rows),
      ),
      (previous, next) {
        if (previous != null && next != null && previous != next) {
          unawaited(_resendOverlay());
        }
      },
    );
  }

  @override
  void dispose() {
    _sync.dispose();
    final subscription = _subscription;
    unawaited(turnOffProjectorOverlays().whenComplete(subscription.close));
    super.dispose();
  }

  // ----------------------------------------------------------- projector

  /// Sends the grid overlay and the cursor off, when the session put them on
  /// and has not taken them off yet, whatever it is doing: after a read that
  /// failed, behind a poll that holds the projector (it waits for up to 5
  /// s), behind a transfer. The session keeps them marked as on while an off
  /// could not be sent, so the next leave or close tries again, and logs it
  /// when the overlay may still be on.
  Future<void> turnOffProjectorOverlays() async {
    // The session tracks the overlay, the cursor and the marks, whatever it
    // is doing now.
    if (!_session.overlayMayBeOn()) return;
    await _session.switchOffTracked();
  }

  /// The grid size the overlay was last sent with.
  int _overlayColumns = 0;
  int _overlayRows = 0;

  /// The overlay is off on the projector although the operator has it on: the
  /// memory on screen is only shown.
  bool _overlayHidden = false;

  /// A memory that no grid describes is shown, and the operator has not agreed
  /// to edit the closest one: no overlay shows that grid either.
  static bool _isOnlyShown(WarpSessionState s) =>
      s.readOnlyReason == WarpReadOnlyReason.closestGrid;

  /// Takes the overlay off while a memory is only shown, and puts it back on
  /// once there is a grid again: after the agreement, a Reset, a Restore or
  /// another memory.
  void _onOnlyShown(WarpSessionState? previous, WarpSessionState next) {
    if (next.busy || next.table == null || !_settings.gridOverlayOn) return;
    // Only the change counts: a failed off changes the session too.
    final was = previous != null && _isOnlyShown(previous);
    if (_isOnlyShown(next)) {
      if (!was && !_overlayHidden) unawaited(_hideOverlay());
    } else if (_overlayHidden || was) {
      setState(() => _overlayHidden = false);
      unawaited(_resendOverlay());
    }
  }

  Future<void> _hideOverlay() async {
    setState(() => _overlayHidden = true);
    final ok = await _session.switchOffOverlay(
      overlay: true,
      cursor: false,
      columns: _overlayColumns,
      rows: _overlayRows,
      rgb: _settings.overlayRgb,
    );
    // Still on the projector: the switch says so and can turn it off.
    if (!ok && mounted) setState(() => _overlayHidden = false);
  }

  Future<void> _sendOverlay({required bool on, required int rgb}) async {
    final s = _state;
    if (_isOnlyShown(s)) return;
    // The grid on screen: a resize is shown on the projector's overlay before
    // it is stored.
    final shown = _editState.current ?? s.controlGrid;
    _overlayColumns = shown?.columns ?? s.gridCounts.columns;
    _overlayRows = shown?.rows ?? s.gridCounts.rows;
    return _session.showGridOverlay(
      on: on,
      columns: _overlayColumns,
      rows: _overlayRows,
      rgb: rgb,
    );
  }

  Future<void> _setOverlay(bool on) async {
    if (_locked) return;
    setState(() => _settings = _settings.copyWith(gridOverlayOn: on));
    if (on) {
      await _sendOverlay(on: true, rgb: _settings.overlayRgb);
      return;
    }
    // The off waits for the projector as long as a close would (5 s). When it
    // cannot be sent the overlay is still on the projector: the switch goes
    // back on, the footer says so, and leaving the mode tries again.
    final ok = await _session.switchOffOverlay(
      overlay: true,
      cursor: false,
      columns: _overlayColumns,
      rows: _overlayRows,
      rgb: _settings.overlayRgb,
    );
    if (!ok && mounted) {
      setState(() => _settings = _settings.copyWith(gridOverlayOn: true));
    }
  }

  Future<void> _setOverlayColor(int rgb) async {
    if (_locked) return;
    setState(() => _settings = _settings.copyWith(overlayRgb: rgb));
    ref.read(appSettingsProvider.notifier).setFreeGridOverlayRgb(rgb);
    if (_settings.gridOverlayOn) await _sendOverlay(on: true, rgb: rgb);
  }

  void _setCursor(bool on) {
    if (_locked) return;
    setState(() => _settings = _settings.copyWith(cursorOn: on));
    ref.read(appSettingsProvider.notifier).setFreeGridCursorOn(on);
    _sync.setCursorOn(on);
  }

  void _setLivePreview(bool on) {
    if (_locked) return;
    _edit.setLivePreview(on);
    _sync.setLivePreview(on);
  }

  // -------------------------------------------------------------- memory

  /// The overlay belongs to the memory on screen: after another memory (or
  /// the same one again) is read it is sent again, so the projector and the
  /// switch agree.
  Future<void> _resendOverlay() async {
    if (!mounted || !_settings.gridOverlayOn) return;
    await _sendOverlay(on: true, rgb: _settings.overlayRgb);
  }

  String get _projectorLabel =>
      projectorLabel(widget.node.name, widget.node.ipAddress);

  /// Edits that are not stored are about to go (a switch, a reload, leaving,
  /// closing): asks, and when confirmed puts the memory as last stored back
  /// on the projector and the grid back as last stored. True when there was
  /// nothing to ask or the operator confirmed.
  Future<bool> confirmDiscard(
    FreeGridDiscardAction action, {
    WarpSlot? target,
  }) async {
    if (!await askToDiscard(action, target: target)) return false;
    return discardAndResend();
  }

  /// Only the question of [confirmDiscard]: true when there are no edits
  /// that are not stored, or the operator confirmed.
  ///
  /// [modeLabel] is the mode a leave goes to (`Corner Correction`).
  Future<bool> askToDiscard(
    FreeGridDiscardAction action, {
    WarpSlot? target,
    String? modeLabel,
  }) async {
    if (!hasUnstoredEdits) return true;
    final confirmed = await confirmFreeGridDiscard(
      context,
      action: action,
      slotLabel: freeGridSlotLabel(_state.slot),
      projector: _projectorLabel,
      targetLabel: target == null ? null : freeGridSlotLabel(target),
      modeLabel: modeLabel,
      livePreview: _state.livePreviewAvailable,
    );
    // The edits may have been stored or undone while the question was open.
    return confirmed && mounted;
  }

  /// The edits go: the projector goes back to the stored table first (no
  /// Store, no SAVE), then the grid does. Done before the memory, the mode or
  /// the dialog changes.
  ///
  /// False when the stored table could not be put back: the projector may
  /// still show the edits, so they are kept (still unstored) and the caller
  /// must not go on. The footer says so, with the reason in its tooltip, and
  /// the event log names the projector and the memory.
  Future<bool> discardAndResend() async {
    final base = _editState.curveBase;
    if (base == null || !_editState.unstored) return true;
    // One at a time: a second action while the projector is still being
    // waited for does not start (and does not go ahead).
    if (_editState.puttingBack) return false;
    final edit = _edit;
    edit.setPuttingBack(true);
    try {
      if (!await _session.resendStored()) return false;
    } finally {
      edit.setPuttingBack(false);
    }
    if (!mounted) return true;
    _sync.markHandled(base);
    edit.discardChanges();
    return true;
  }

  /// Whether the grid has edits that are not stored.
  bool get hasUnstoredEdits => _editState.unstored;

  Future<void> _selectMemory(WarpSlot slot) async {
    if (_locked) return;
    if (slot != _state.slot &&
        !await confirmDiscard(
          FreeGridDiscardAction.switchMemory,
          target: slot,
        )) {
      return;
    }
    if (!mounted) return;
    await _session.selectMemory(slot);
    await _resendOverlay();
  }

  Future<void> _reload() async {
    if (_locked) return;
    if (!await confirmDiscard(FreeGridDiscardAction.reload)) return;
    if (!mounted) return;
    await _session.reload();
    await _resendOverlay();
  }

  /// Discard changes: back to the memory as last read or stored, which is
  /// sent to the projector's RAM. No confirmation: Undo brings the edits back.
  Future<void> _discardChanges() async {
    if (_locked) return;
    // Sent here, not as a live preview of the change that follows: also with
    // the live preview off, and the stored table itself. When it cannot be
    // sent the edits stay.
    await discardAndResend();
  }

  /// Store to PC-n: the edited grid goes into the memory. The session refuses
  /// a table the projector cannot take and says so in the footer.
  Future<void> store() async {
    if (_locked) return;
    final edit = _editState;
    final grid = edit.curveCurrent;
    final s = _state;
    final caps = s.caps;
    // Not under a drag that goes on: Store stores what the canvas shows, and
    // the drag would move on while it writes.
    if (grid == null ||
        caps == null ||
        !edit.unstored ||
        edit.dragging ||
        s.busy) {
      return;
    }
    try {
      await _session.store(
        tableFromCurveGrid(grid, caps.geometry, header: s.readHeader),
        gridColumns: grid.grid.columns,
        gridRows: grid.grid.rows,
        grid: grid.grid,
        curves: grid.curves,
      );
    } on StateError {
      // The memory went away or a read started: nothing to store.
    }
  }

  Future<void> _restoreBackup() async {
    if (_locked) return;
    final s = _state;
    final taken = s.backupTakenAt;
    if (taken == null) return;
    final confirmed = await confirmFreeGridRestore(
      context,
      slotLabel: freeGridSlotLabel(s.slot),
      projector: _projectorLabel,
      backupTakenAt: taken,
      backupOfUnstored: s.backupOfUnstored,
      unstoredChanges: _editState.unstored,
    );
    if (!confirmed || !mounted) return;
    try {
      await _session.restoreBackup();
    } on StateError {
      // The memory went away while the confirm was open: nothing to restore.
    }
  }

  Future<void> _reset() async {
    if (_locked) return;
    final s = _state;
    final confirmed = await confirmFreeGridReset(
      context,
      slotLabel: freeGridSlotLabel(s.slot),
      projector: _projectorLabel,
      backupDue: _session.takesBackupOnNextWrite(),
      backupTakenAt: s.backupTakenAt,
      unstoredChanges: _editState.unstored,
    );
    if (!confirmed || !mounted) return;
    try {
      await _session.resetToNeutral(
        gridColumns: s.gridCounts.columns,
        gridRows: s.gridCounts.rows,
      );
    } on StateError {
      // The memory went away while the confirm was open: nothing to reset.
    }
  }

  // ----------------------------------------------------------------- keys

  /// Undo, Redo and Select all anywhere in the editor: Ctrl+Z, Ctrl+Y,
  /// Ctrl+Shift+Z and Ctrl+A (Cmd+Z, Cmd+Shift+Z and Cmd+A on a Mac). They are
  /// used up here: they must not go on to undo something or select every
  /// card in the workspace behind the dialog. A text field keeps its own undo
  /// and its own select all.
  KeyEventResult _onUndoKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final keys = HardwareKeyboard.instance;
    final primary = freeGridIsMac ? keys.isMetaPressed : keys.isControlPressed;
    if (!primary || keys.isAltPressed) return KeyEventResult.ignored;
    final key = event.logicalKey;
    final shift = keys.isShiftPressed;
    final undo = key == LogicalKeyboardKey.keyZ && !shift;
    final redo =
        (key == LogicalKeyboardKey.keyZ && shift) ||
        (key == LogicalKeyboardKey.keyY && !shift && !freeGridIsMac);
    final selectAll = key == LogicalKeyboardKey.keyA && !shift;
    if (!undo && !redo && !selectAll) return KeyEventResult.ignored;
    final focus = FocusManager.instance.primaryFocus?.context;
    if (focus?.findAncestorWidgetOfExactType<EditableText>() != null) {
      return KeyEventResult.ignored;
    }
    if (!_locked) {
      if (selectAll) {
        _edit.selectAll();
      } else {
        undo ? _edit.undo() : _edit.redo();
      }
    }
    return KeyEventResult.handled;
  }

  // --------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(warpEditSessionProvider(_id));
    final unstored = ref.watch(
      freeGridEditProvider(_id).select((e) => e.unstored),
    );
    final livePreview = ref.watch(
      freeGridEditProvider(_id).select((e) => e.livePreview),
    );
    final locked =
        widget.locked ||
        ref.watch(freeGridEditProvider(_id).select((e) => e.puttingBack));
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: _onUndoKey,
      child: FreeGridSplit(
        // One focus group per card: Tab goes through the canvas card, then the
        // controls card, each top to bottom, then on to the footer.
        builder: (compact) => (
          FocusTraversalGroup(
            child: FreeGridCanvasCard(
              nodeId: _id,
              session: session,
              compact: compact,
              onRetry: _reload,
              locked: locked,
            ),
          ),
          FocusTraversalGroup(
            child: FreeGridControlsCard(
              nodeId: _id,
              compact: compact,
              unstored: unstored,
              session: session,
              locked: locked,
              settings: _settings.copyWith(
                livePreview: livePreview,
                gridOverlayOn: _settings.gridOverlayOn && !_overlayHidden,
              ),
              onSelectMemory: _selectMemory,
              onReload: _reload,
              onRestoreBackup: _restoreBackup,
              onDiscardChanges: unstored ? _discardChanges : null,
              onReset: _reset,
              onCursor: _setCursor,
              onGridOverlay: _setOverlay,
              onOverlayColor: _setOverlayColor,
              onLivePreview: _setLivePreview,
            ),
          ),
        ),
      ),
    );
  }
}
