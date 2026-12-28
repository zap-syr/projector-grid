import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/geometry_corners.dart';
import '../../domain/geometry_modes.dart';
import '../../domain/geometry_preview.dart';
import '../../domain/geometry_values.dart';
import '../../domain/projector_node.dart';
import '../../domain/warp_model_caps.dart';
import '../../domain/warp_session_state.dart';
import '../providers/free_grid_edit_provider.dart';
import '../providers/protocol_service_provider.dart';
import '../providers/warp_edit_session_provider.dart';
import 'command_failure_notice.dart';
import 'common/dialog_parts.dart';
import 'common/projector_settings_client.dart';
import 'dialog_title_bar.dart';
import 'geometry/corner_canvas_card.dart';
import 'geometry/corner_controls.dart';
import 'geometry/curved_controls.dart';
import 'geometry/free_grid/free_grid_editor.dart';
import 'geometry/free_grid/free_grid_footer.dart';
import 'geometry/free_grid/free_grid_memory_menu.dart';
import 'geometry/free_grid/free_grid_parts.dart';
import 'geometry/geometry_loading.dart';
import 'geometry/geometry_mode_tiles.dart';
import 'geometry/geometry_off_state.dart';
import 'geometry/geometry_preview_card.dart';
import 'geometry/geometry_settings.dart';
import 'geometry/geometry_split.dart';
import 'geometry/keystone_controls.dart';
import 'geometry/warp_diagnostics_notice.dart';

/// Geometry Correction: mode tiles, then the
/// preview or corner canvas card beside the controls card, and an info
/// footer. Every change is sent at once; the dialog closes with ✕.
class GeometryCorrectionDialog extends ConsumerStatefulWidget {
  final ProjectorNode node;

  const GeometryCorrectionDialog({super.key, required this.node});

  /// The size cap; the dialog takes all of it (or all a smaller window
  /// leaves), so it never changes size between modes.
  static const double maxWidth = 920;
  static const double maxHeight = 720;

  @override
  ConsumerState<GeometryCorrectionDialog> createState() =>
      _GeometryCorrectionDialogState();
}

class _GeometryCorrectionDialogState
    extends ConsumerState<GeometryCorrectionDialog> {
  late final _client = ProjectorSettingsClient(
    service: ref.read(protocolServiceProvider),
    node: widget.node,
    onFailure: (cmd) {
      if (mounted) notifyCommandFailure(context, cmd);
    },
  );

  /// Reading the current mode and the model (GMMI0, QID).
  bool _loading = true;
  GeometryMode _mode = GeometryMode.off;

  /// Modes whose values have been read; Off has none to read.
  final Set<GeometryMode> _loadedModes = {GeometryMode.off};
  final Set<GeometryMode> _readingModes = {};

  // Geometry modes need Quad Pixel Drive on, on models that have it: the
  // projector refuses Keystone / Curved / Corner while it is off. QPDI1
  // can't be read to tell (it answers only while the mode is Off and ER401
  // otherwise, on any model), so the tier comes from the model name.
  QuadPixelTier _tier = QuadPixelTier.none;

  final _keystone = KeystoneSettings();
  final _curved = CurvedSettings();
  final _corners = CornerModel();
  final _canvasFocus = FocusNode();

  /// Registers being asked for: one query each at a time.
  final Set<String> _asking = {};

  /// Whether the model has the Free grid (memories PC-1 to PC-3 that this
  /// app can read and write): it gets a tile.
  bool _freeGridAvailable = false;

  /// The model has a row in the table but its table format is not
  /// understood (no tile): the dialog offers to save diagnostics. Not for a
  /// model without a row (see [warpModelCapsFor]).
  bool _diagnosticsShown = false;

  // The Free grid's session outlives the editor widget, so leaving the mode
  // and coming back keeps the memory it was on. Held from the first need
  // until the dialog closes.
  final _editorKey = GlobalKey<FreeGridEditorState>();
  ProviderSubscription<WarpSessionState>? _sessionSubscription;
  late final ProviderContainer _container = ProviderScope.containerOf(
    context,
    listen: false,
  );
  bool _leavingFreeGrid = false;

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addListener(_keepFocus);
    _loadInitial();
  }

  /// The dialog's own focus scope: it takes focus when the dialog opens, so
  /// Tab and Esc work at once.
  final _scope = FocusScopeNode(debugLabel: 'geometry correction dialog');
  bool _reclaiming = false;

  /// A dialog is modal, but what opened it can give the focus back to itself
  /// after the dialog took it (a context menu closing): Tab and Esc then go
  /// to the page below. While this dialog is the top route and the focus is
  /// outside it, the focus comes back. Another route on top (a confirm) or a
  /// menu inside the dialog is left alone.
  void _keepFocus() {
    if (!mounted || _reclaiming || _scope.hasFocus) return;
    final route = ModalRoute.of(context);
    if (route == null || !route.isCurrent) return;
    _reclaiming = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _reclaiming = false;
      if (mounted && route.isCurrent && !_scope.hasFocus) {
        _scope.requestFocus();
      }
    });
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_keepFocus);
    _scope.dispose();
    _sessionSubscription?.close();
    _corners.dispose();
    _canvasFocus.dispose();
    super.dispose();
  }

  bool _askingToClose = false;

  /// Close, Esc or a click outside with edits that are not stored: asks, and
  /// when confirmed puts the stored table back on the projector and closes.
  Future<void> _closeWithUnstored() async {
    if (_askingToClose) return;
    _askingToClose = true;
    try {
      final editor = _editorKey.currentState;
      final ok =
          editor == null ||
          await editor.confirmDiscard(FreeGridDiscardAction.closeDialog);
      if (ok && mounted) Navigator.of(context).pop();
    } finally {
      _askingToClose = false;
    }
  }

  /// Derived rather than a flag, so a load finishing for a mode the user
  /// already left doesn't end the loading state of the current one.
  bool get _modeLoading => !_loadedModes.contains(_mode);

  WarpEditSession _ensureSession() {
    final provider = warpEditSessionProvider(widget.node.id);
    _sessionSubscription ??= _container.listen(provider, (_, _) {});
    return _container.read(provider.notifier);
  }

  // ─── Loading ─────────────────────────────────────────────────────────────
  Future<void> _loadInitial() async {
    final (modeRaw, model, mids) = await (
      _client.readValue('GMMI0'),
      _client.query('QID'),
      _client.query('QVX:MIDS1'),
    ).wait;
    if (!mounted) return;

    // Without a reply, the model polling read with the same query.
    _tier = quadPixelTierFor(model ?? widget.node.name);
    _corners
      ..extended = _tier == QuadPixelTier.a
      ..modelUnknown = model == null;
    final caps = warpModelCapsFor(mids: mids, qid: model);
    _freeGridAvailable = caps != null && warpModelSupported(caps);
    // Set in the same setState as `_loading = false`: the strip and the tiles
    // appear in one frame.
    _diagnosticsShown = caps != null && !warpModelSupported(caps);
    setState(() {
      if (modeRaw != null) {
        final read = GeometryMode.fromProtocol(modeRaw);
        // A model without the Free grid shows a projector in PC-1 to PC-3
        // like Off: there is nothing else to show.
        _mode = read.isFreeGrid && !_freeGridAvailable
            ? GeometryMode.off
            : read;
      }
      _loading = false;
    });
    // The projector is in a memory already: read it, change nothing.
    if (_mode.isFreeGrid) {
      await _ensureSession().open();
      _leaveIfNoMemories(GeometryMode.off);
    }
    if (!mounted) return;
    await _ensureModeLoaded(_mode);
  }

  Future<void> _ensureModeLoaded(GeometryMode mode) async {
    if (_loadedModes.contains(mode) || !_readingModes.add(mode)) return;
    switch (mode) {
      case GeometryMode.corner:
        await _loadCorner();
      case GeometryMode.keystone:
        await _loadKeystone();
      case GeometryMode.curved:
        await _loadCurved();
      case GeometryMode.off ||
          GeometryMode.pc1 ||
          GeometryMode.pc2 ||
          GeometryMode.pc3:
        break;
    }
    if (!mounted) return;
    setState(() {
      _readingModes.remove(mode);
      _loadedModes.add(mode);
    });
  }

  Future<void> _loadCorner() async {
    final keys = [
      for (final c in GeometryCorner.values) c.vKey,
      for (final c in GeometryCorner.values) c.hKey,
      ...CornerModel.shapeKeys,
      'GMFIF',
    ];
    // A 15-wide burst stalls ~5% of the queries ~1s on a flagship; batches
    // of 8 keep the load well under 200ms.
    final results = await _client.queryAllRetrying([
      for (final k in keys) 'QVX:$k',
    ]);
    if (!mounted) return;
    _corners.load({
      for (final (i, k) in keys.indexed) k: ?parseKeyedInt(results[i], k),
    });
  }

  /// A register that was not read is not changed: the try to change it asks
  /// for it, and the next change starts from the real number. A reply that
  /// finds the register no longer [unread] (a reset wrote it) is dropped.
  Future<void> _ask<T extends Object>(
    String key, {
    required bool Function() unread,
    required Future<T?> Function(String key) read,
    required void Function(T value) take,
  }) async {
    if (!unread() || !_asking.add(key)) return;
    final value = await read(key).whenComplete(() => _asking.remove(key));
    if (!mounted || !unread()) return;
    if (value == null) return _client.onFailure('QVX:$key');
    take(value);
  }

  Future<void> _askCorner(String key) => _ask(
    key,
    unread: () => _corners.isUnread(key),
    read: _client.readInt,
    take: (value) => _corners.read(key, value),
  );

  Future<void> _askRegister(GeometryRegisters registers, String key) => _ask(
    key,
    unread: () => registers.unread.contains(key),
    read: _client.readDouble,
    take: (value) => setState(() {
      registers.unread.remove(key);
      registers.set(key, value);
    }),
  );

  Future<void> _loadKeystone() async {
    final (gmks0, gmki4, gmki7, gmks8, gmks9) = await (
      _client.readDouble('GMKS0'),
      _client.readInt('GMKI4'),
      _client.readInt('GMKI7'),
      _client.readDouble('GMKS8'),
      _client.readDouble('GMKS9'),
    ).wait;
    if (!mounted) return;
    _keystone.load({
      'GMKS0': gmks0,
      'GMKI4': gmki4,
      'GMKI7': gmki7,
      'GMKS8': gmks8,
      'GMKS9': gmks9,
    });
  }

  Future<void> _loadCurved() async {
    final (gmcs0, gmci2, gmci3, gmci6, gmci7, gmcs8, gmcs9, gmcia) = await (
      _client.readDouble('GMCS0'),
      _client.readInt('GMCI2'),
      _client.readInt('GMCI3'),
      _client.readInt('GMCI6'),
      _client.readInt('GMCI7'),
      _client.readDouble('GMCS8'),
      _client.readDouble('GMCS9'),
      _client.readInt('GMCIA'),
    ).wait;
    if (!mounted) return;
    _curved
      ..load({
        'GMCS0': gmcs0,
        'GMCI2': gmci2,
        'GMCI3': gmci3,
        'GMCI6': gmci6,
        'GMCI7': gmci7,
        'GMCS8': gmcs8,
        'GMCS9': gmcs9,
      })
      ..keepAspect = (gmcia ?? 0) == 1;
  }

  // ─── Actions ─────────────────────────────────────────────────────────────
  Future<void> _selectMode(GeometryMode m) async {
    if (m.isFreeGrid) return _selectFreeGrid();
    if (m == _mode || _leavingFreeGrid) return;
    if (_mode.isFreeGrid) {
      // The stored table is being put back: one discard action at a time.
      if (_container.read(freeGridEditProvider(widget.node.id)).puttingBack) {
        return;
      }
      // Not while the session reads or writes: its own GMMI0 could land
      // after this one and leave the projector in a memory.
      if (_container.read(warpEditSessionProvider(widget.node.id)).busy) {
        return;
      }
      // Edits that were never stored are asked about first: leaving drops
      // them.
      final editor = _editorKey.currentState;
      if (editor != null &&
          !await editor.askToDiscard(
            FreeGridDiscardAction.leaveMode,
            modeLabel: m.label,
          )) {
        return;
      }
      if (!mounted) return;
      // The grid overlay and the cursor go off before the mode changes, so
      // the projector is not left showing them over another correction.
      // The editor is locked meanwhile: nothing in it may start a read or a
      // write whose GMMI0 could land after the mode change. The table as
      // stored goes back on the projector first, when edits are dropped.
      setState(() => _leavingFreeGrid = true);
      var stays = false;
      try {
        // The stored table could not be put back: the projector may still
        // show the edits, so the mode stays and the edits are kept (the
        // footer says why).
        stays = !(await _editorKey.currentState?.discardAndResend() ?? true);
        if (!stays) {
          await _editorKey.currentState?.turnOffProjectorOverlays();
        }
      } finally {
        if (mounted) setState(() => _leavingFreeGrid = false);
      }
      if (!mounted || stays) return;
    }
    final wasOff = _mode == GeometryMode.off;
    // The selection and the layout switch at once; the round trips below
    // (each its own TCP connection) run under the loading layout instead
    // of holding the tiles.
    setState(() => _mode = m);
    // VXX:QPDI1=ON is idempotent, so its current state needn't be known.
    if (_tier != QuadPixelTier.none && wasOff) {
      await _client.writeBool('QPDI1', true);
    }
    await _client.writeRaw('VXX:GMMI0=${m.protocolValue}');
    if (!mounted) return;
    await _ensureModeLoaded(m);
  }

  /// The Free grid tile: the same Quad Pixel Drive step as the other modes,
  /// then the session puts the projector in a memory (the one it showed
  /// before in this dialog, else PC-1) and reads it, with the one `GMMI0`
  /// write that is.
  Future<void> _selectFreeGrid() async {
    if (_mode.isFreeGrid) return;
    final previous = _mode;
    final wasOff = previous == GeometryMode.off;
    final session = _ensureSession();
    final slot = _container.read(warpEditSessionProvider(widget.node.id)).slot;
    setState(() => _mode = GeometryModeTiles.freeGridTile);
    await session.open(
      switchTo: slot,
      // After the session has found the memory there, and before it switches
      // the projector: a model without memories is never written to.
      beforeSwitch: () async {
        if (_tier != QuadPixelTier.none && wasOff) {
          await _client.writeBool('QPDI1', true);
        }
      },
    );
    _leaveIfNoMemories(previous);
  }

  /// A model whose first read says it has no memories: the projector was not
  /// switched, so the dialog goes back to the mode it was in and the tile is
  /// gone for the rest of the dialog.
  void _leaveIfNoMemories(GeometryMode previous) {
    if (!mounted) return;
    final s = _container.read(warpEditSessionProvider(widget.node.id));
    if (s.phase != WarpSessionPhase.unsupported) return;
    setState(() {
      _mode = previous;
      _freeGridAvailable = false;
    });
  }

  Future<void> _writeResets(List<(String, bool)> registers) async {
    for (final (key, degrees) in registers) {
      if (degrees) {
        await _client.writeDeg(key, 0);
      } else {
        await _client.writeInt(key, 0);
      }
    }
  }

  void _resetKeystone() {
    setState(_keystone.resetCorrection);
    _writeResets(keystoneResetRegisters);
  }

  void _resetCurved() {
    setState(_curved.resetCorrection);
    _writeResets(curvedResetRegisters);
  }

  Future<void> _resetAllCorners() async {
    _corners.resetAllCorners();
    for (final c in GeometryCorner.values) {
      await _client.writeInt(c.vKey, 0);
    }
    for (final c in GeometryCorner.values) {
      await _client.writeInt(c.hKey, 0);
    }
  }

  Future<void> _commitCorners(List<(String, int)> commands) async {
    // Not waited for: what was read goes out at once.
    _corners.takeWanted().forEach(_askCorner);
    for (final (key, value) in commands) {
      await _client.writeInt(key, value);
    }
  }

  // ─── Build ───────────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    final freeGrid = !_loading && _mode.isFreeGrid;
    // Only while the Free grid shows: the dialog needs the session's state
    // for the footer and to dim the other tiles while a write runs.
    final session = freeGrid
        ? ref.watch(warpEditSessionProvider(widget.node.id))
        : null;
    // A Store, Restore or Reset that is running is not left unseen: the
    // dialog stays (Esc, a click outside and the close button all ask the
    // route to pop, which is refused) until the write has ended.
    final writing = session?.phase == WarpSessionPhase.storing;
    // Edits that are not stored are asked about before the dialog goes.
    final unstored =
        freeGrid &&
        ref.watch(
          freeGridEditProvider(widget.node.id).select((e) => e.unstored),
        );
    // The stored table is being put back on the projector: like a write, it
    // is not left unseen.
    final puttingBack =
        freeGrid &&
        ref.watch(
          freeGridEditProvider(widget.node.id).select((e) => e.puttingBack),
        );
    return PopScope(
      canPop: !writing && !unstored && !puttingBack,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !writing && !puttingBack) _closeWithUnstored();
      },
      child: Dialog(
        clipBehavior: Clip.antiAlias,
        // A cap the dialog fills: one size in every mode and while loading;
        // the smallest window (800x600) leaves about 720x550 inside the
        // insets.
        child: FocusScope(
          node: _scope,
          autofocus: true,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: GeometryCorrectionDialog.maxWidth,
              maxHeight: GeometryCorrectionDialog.maxHeight,
            ),
            child: LayoutBuilder(
              builder: (context, constraints) => SizedBox.expand(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    DialogTitleBar(
                      icon: Icons.crop_free,
                      title: 'Geometry Correction',
                      projectorId: widget.node.id,
                      onClose: () => Navigator.of(context).maybePop(),
                    ),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(24, 20, 24, 20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            GeometryModeTiles(
                              mode: _loading ? null : _mode,
                              onSelected: _selectMode,
                              showFreeGrid: _freeGridAvailable,
                              // While the session reads or writes, the other
                              // modes wait: a GMMI0 of this dialog must not
                              // race the session's.
                              othersEnabled:
                                  !((session?.busy ?? false) ||
                                      _leavingFreeGrid ||
                                      puttingBack),
                            ),
                            if (_diagnosticsShown) ...[
                              // The strip of a model whose free grid format
                              // the app does not understand: in every mode,
                              // under the tiles, 8 px from them and from the
                              // body. It is decided in the frame the tiles
                              // leave their skeleton, so nothing moves.
                              const SizedBox(height: 8),
                              WarpDiagnosticsNotice(nodeId: widget.node.id),
                              const SizedBox(height: 8),
                            ] else
                              const SizedBox(height: 16),
                            Expanded(child: _buildBody()),
                          ],
                        ),
                      ),
                    ),
                    if (session != null)
                      FreeGridFooter(
                        nodeId: widget.node.id,
                        session: session,
                        compact: FreeGridSplit.isCompact(constraints.maxWidth),
                        onStore: () => _editorKey.currentState?.store(),
                        locked: _leavingFreeGrid,
                      )
                    else
                      DialogFooter(
                        // The Free grid footer has the Store button: the
                        // other modes keep its height, or the body would
                        // change size with the mode.
                        minHeight: DialogFooter.heightWithButton,
                        message: SentRightAwayNote(
                          loading: _loading || _modeLoading,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBody() {
    if (!_loading && _mode.isFreeGrid) {
      return FreeGridEditor(
        key: _editorKey,
        node: widget.node,
        locked: _leavingFreeGrid,
      );
    }
    if (!_loading && _mode == GeometryMode.off) {
      return LayoutBuilder(
        builder: (context, constraints) => GeometryOffState(
          tier: _tier,
          showFreeGrid: _freeGridAvailable,
          compact:
              GeometrySplit.leftWidth(constraints.maxWidth) <
              GeometrySplit.compactBelow,
        ),
      );
    }
    return GeometrySplit(
      builder: (compact) => switch (_mode) {
        _ when _loading => (
          GeometryPreviewCard(
            preview: null,
            compact: compact,
            onReset: null,
            loading: const GeometryLoadingView(
              title: 'Reading geometry correction from the projector',
              detail: 'The controls appear once the current mode is read.',
            ),
          ),
          const GeometryControlsSkeleton(groups: [2, 2, 1]),
        ),
        GeometryMode.corner => _cornerCards(compact),
        GeometryMode.keystone => (
          GeometryPreviewCard(
            preview: keystonePreview(
              throwRatio: _keystone.throwRatio,
              vertical: _keystone.vertical,
              horizontal: _keystone.horizontal,
              verticalBalance: _keystone.verticalBalance,
              horizontalBalance: _keystone.horizontalBalance,
            ),
            compact: compact,
            onReset: _modeLoading ? null : _resetKeystone,
            loading: _modeLoading ? _modeLoadingView() : null,
          ),
          _modeLoading
              ? const GeometryControlsSkeleton(groups: [2, 2, 1])
              : KeystoneControls(
                  values: _keystone,
                  client: _client,
                  onChanged: () => setState(() {}),
                  onUnread: (key) => _askRegister(_keystone, key),
                ),
        ),
        GeometryMode.curved ||
        GeometryMode.off ||
        GeometryMode.pc1 ||
        GeometryMode.pc2 ||
        GeometryMode.pc3 => (
          GeometryPreviewCard(
            preview: curvedPreview(
              throwRatio: _curved.throwRatio,
              verticalArc: _curved.verticalArc,
              horizontalArc: _curved.horizontalArc,
              vertical: _curved.vertical,
              horizontal: _curved.horizontal,
              verticalBalance: _curved.verticalBalance,
              horizontalBalance: _curved.horizontalBalance,
              keepAspect: _curved.keepAspect,
            ),
            compact: compact,
            onReset: _modeLoading ? null : _resetCurved,
            loading: _modeLoading ? _modeLoadingView() : null,
          ),
          _modeLoading
              ? const GeometryControlsSkeleton(groups: [2, 2, 2, 2])
              : CurvedControls(
                  values: _curved,
                  client: _client,
                  onChanged: () => setState(() {}),
                  onUnread: (key) => _askRegister(_curved, key),
                ),
        ),
      },
    );
  }

  (Widget, Widget) _cornerCards(bool compact) => (
    CornerCanvasCard(
      model: _corners,
      focusNode: _canvasFocus,
      compact: compact,
      onCommit: _commitCorners,
      onResetAll: _modeLoading ? null : _resetAllCorners,
      loading: _modeLoading ? _modeLoadingView() : null,
    ),
    _modeLoading
        ? const GeometryControlsSkeleton(groups: [4, 6])
        : CornerControls(
            model: _corners,
            client: _client,
            compact: compact,
            onCommit: _commitCorners,
            onUnread: _askCorner,
            onCornerTap: _canvasFocus.requestFocus,
          ),
  );

  Widget _modeLoadingView() => GeometryLoadingView(
    title: 'Reading ${_mode.label} from the projector',
    detail:
        'Mode is already switched. The controls appear once the '
        '${_mode.valueCount} values are read.',
  );
}
