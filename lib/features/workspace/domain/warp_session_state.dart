import 'dart:typed_data';

import '../../../core/services/warp_transfer.dart';
import 'warp_codec.dart';
import 'warp_control_grid.dart';
import 'warp_curve_grid.dart';
import 'warp_model_caps.dart';
import 'warp_table.dart';

/// Where a free grid edit session is.
enum WarpSessionPhase {
  /// Asking the projector which model it is.
  detecting,

  /// The projector cannot use the free grid; see
  /// [WarpSessionState.unsupportedReason]. Nothing is ever written.
  unsupported,

  /// Reading a memory.
  loading,

  /// A memory is loaded and no transfer is running.
  ready,

  /// A Store, Restore or Reset is being written; see
  /// [WarpSessionState.progressDone].
  storing,

  /// The last read or write failed; [WarpSessionState.failureMessage] says
  /// how. The session stays usable: Reload is allowed.
  failed,
}

/// Which write a [WarpSessionPhase.storing] session runs, for the line that
/// says what the projector is being given.
enum WarpWriteKind { store, restore, reset }

/// Why a session is [WarpSessionPhase.unsupported].
enum WarpUnsupportedReason {
  /// Neither the model query nor the model name leads to a row of the table.
  noModel,

  /// The model has no stored free grid memories: its first read answered
  /// "not available" although the model does not skip that table and is not
  /// an older one, known to have them ([WarpModelCaps.isOlderModel]).
  notAvailable,

  /// The model's table format is not understood: even its neutral table is
  /// out of range for the row's bits, so nothing could be read or written
  /// reliably. See [warpModelSupported].
  format,
}

/// Whether the free grid may touch a model's memories. A row whose neutral
/// table cannot be encoded with its own bits is not understood (a table read
/// with those bits would decode wrong, and every write would be refused), so
/// the model is left alone until it is verified on hardware.
bool warpModelSupported(WarpModelCaps caps) =>
    checkWarpEncodable(identityWarpTable(caps.geometry), caps.bits).ok;

/// Why a loaded memory cannot be edited.
enum WarpReadOnlyReason {
  /// The stored table does not determine a grid of the memory's size (it
  /// ends short of the panel), so no control points can be recovered.
  fit,

  /// The memory holds one table per colour; the editor shows one plane.
  colourPlanes,

  /// No grid size describes the stored table, on a model that does not say
  /// which one it was stored from. [WarpSessionState.controlGrid] is the
  /// closest one: it differs from what is stored, so the operator has to
  /// agree before it can be edited.
  closestGrid,
}

/// The state of one projector's free grid edit session. Immutable; the
/// provider replaces it as a whole.
class WarpSessionState {
  const WarpSessionState({
    this.phase = WarpSessionPhase.detecting,
    this.unsupportedReason,
    this.caps,
    this.slot = WarpSlot.pc1,
    this.storedAt,
    this.gridCounts = warpDefaultGridCounts,
    this.gridCountsDefaulted = true,
    this.table,
    this.readHeader,
    this.readMethod = warpMethodFull,
    this.rawBlock,
    this.holdsTable = false,
    this.controlGrid,
    this.curves,
    this.residual,
    this.readOnlyReason,
    this.undescribedDetail = false,
    this.backupTakenAt,
    this.backupOfUnstored = false,
    this.lastStoreIncomplete = false,
    this.workingTableGap,
    this.previewError,
    this.previewErrorDetail,
    this.previewRefused = false,
    this.workingTableRefusal,
    this.failureMessage,
    this.failureDetail,
    this.progressDone = 0,
    this.progressTotal = 0,
    this.writeKind = WarpWriteKind.store,
  });

  final WarpSessionPhase phase;

  /// Set while [phase] is [WarpSessionPhase.unsupported].
  final WarpUnsupportedReason? unsupportedReason;

  /// The model's warp parameters; null until the model is known.
  final WarpModelCaps? caps;

  /// The memory this session shows.
  final WarpSlot slot;

  /// When the memory was stored (UTC); null when the projector has no time.
  final DateTime? storedAt;

  /// The control points the memory was stored with. A model that does not keep
  /// them ([WarpModelCaps.keepsStoredValues]) has the size found from the
  /// table here, or the one this session stored.
  final WarpGridCounts gridCounts;

  /// True when the projector gave no value for [gridCounts].
  final bool gridCountsDefaulted;

  /// The full table last read or stored. For an empty memory it is the
  /// neutral table. Null until a memory is loaded.
  final WarpTable? table;

  /// The header as read from the memory; null for an empty one. It goes back
  /// with every write so the fields nobody understands are kept.
  final Uint8List? readHeader;

  /// The method byte of the read, kept for the backup.
  final int readMethod;

  /// The block exactly as last read from the projector (node counts, header
  /// and planes); null for an empty memory. A store does not update it.
  final Uint8List? rawBlock;

  /// Whether the memory holds a table: one was read from it or stored to it.
  final bool holdsTable;

  /// The control points recovered from [table]; null when [readOnly] (but for
  /// [WarpReadOnlyReason.closestGrid]) and while nothing is loaded.
  final WarpControlGrid? controlGrid;

  /// The curved edges of [controlGrid]: the handles the project holds for
  /// this memory when its stored time and grid size still match, otherwise
  /// null (all edges straight). Null together with [controlGrid].
  final WarpCurves? curves;

  /// The largest difference in px between [table] and the table [controlGrid]
  /// builds; null together with [controlGrid].
  final double? residual;

  /// Set when the loaded memory must not be edited.
  final WarpReadOnlyReason? readOnlyReason;

  /// True when the stored table holds detail the control grid cannot
  /// describe, so a store would replace it with the grid shape.
  final bool undescribedDetail;

  /// When the backup of this memory was taken (UTC), for the menu entry
  /// "Backup of ..."; null when there is none.
  final DateTime? backupTakenAt;

  /// True when the backup was taken from a memory that had never been
  /// stored: restoring it puts the memory back to no correction. A model that
  /// keeps no stored time does not tell, so there it is true when the backup
  /// corrects nothing.
  final bool backupOfUnstored;

  /// True when the last write put the table in the projector but not the
  /// stored time or the numbers of control points. Never for a model that
  /// keeps neither ([WarpModelCaps.keepsStoredValues]).
  final bool lastStoreIncomplete;

  /// Set when the last write left the inverted working table out: the memory
  /// is written, but the picture of the projector may not match it.
  final WarpWorkingTableGap? workingTableGap;

  /// What a preview, an overlay command or a Store that was turned down before
  /// anything was sent has to say. Most of it is cleared by the next command
  /// that works; that the grid folds or that the projector takes no preview
  /// stays as long as it is so. It never changes [phase].
  final String? previewError;

  /// The reason behind [previewError] as the projector or the protocol gave
  /// it, for a tooltip; null when there is none to give.
  final String? previewErrorDetail;

  /// The projector refused a live preview: no more of them this session.
  final bool previewRefused;

  /// The last refusal of the inverted working table by the projector, in a
  /// preview or a write, for the diagnostics file; null when there was none.
  final WarpWorkingTableRefusal? workingTableRefusal;

  /// What went wrong, in words for the operator, while [phase] is
  /// [WarpSessionPhase.failed]. It ends with what to do.
  final String? failureMessage;

  /// The reason behind [failureMessage], as the projector or the protocol
  /// gave it: for a tooltip and the event log, never the line itself.
  final String? failureDetail;

  /// Steps of the running write that are done, and in all, for "step n of
  /// m". The total is 0 until the first step is done.
  final int progressDone;
  final int progressTotal;

  /// The write that runs while [phase] is [WarpSessionPhase.storing].
  final WarpWriteKind writeKind;

  bool get readOnly => readOnlyReason != null;

  /// Whether edits can be shown on the projector before they are stored:
  /// false for a model without a working table, and once the projector
  /// refused a preview. Then nothing at all is sent to its live memory.
  bool get livePreviewAvailable =>
      !previewRefused && caps?.workingTable != WarpWorkingTable.none;

  /// True while a read or a write runs, so the editor disables its actions.
  bool get busy =>
      phase == WarpSessionPhase.detecting ||
      phase == WarpSessionPhase.loading ||
      phase == WarpSessionPhase.storing;

  WarpSessionState copyWith({
    WarpSessionPhase? phase,
    Object? unsupportedReason = _keep,
    WarpModelCaps? caps,
    WarpSlot? slot,
    Object? storedAt = _keep,
    WarpGridCounts? gridCounts,
    bool? gridCountsDefaulted,
    Object? table = _keep,
    Object? readHeader = _keep,
    int? readMethod,
    Object? rawBlock = _keep,
    bool? holdsTable,
    Object? controlGrid = _keep,
    Object? curves = _keep,
    Object? residual = _keep,
    Object? readOnlyReason = _keep,
    bool? undescribedDetail,
    Object? backupTakenAt = _keep,
    bool? backupOfUnstored,
    bool? lastStoreIncomplete,
    Object? workingTableGap = _keep,
    Object? previewError = _keep,
    Object? previewErrorDetail = _keep,
    bool? previewRefused,
    WarpWorkingTableRefusal? workingTableRefusal,
    Object? failureMessage = _keep,
    Object? failureDetail = _keep,
    int? progressDone,
    int? progressTotal,
    WarpWriteKind? writeKind,
  }) => WarpSessionState(
    phase: phase ?? this.phase,
    unsupportedReason: identical(unsupportedReason, _keep)
        ? this.unsupportedReason
        : unsupportedReason as WarpUnsupportedReason?,
    caps: caps ?? this.caps,
    slot: slot ?? this.slot,
    storedAt: identical(storedAt, _keep)
        ? this.storedAt
        : storedAt as DateTime?,
    gridCounts: gridCounts ?? this.gridCounts,
    gridCountsDefaulted: gridCountsDefaulted ?? this.gridCountsDefaulted,
    table: identical(table, _keep) ? this.table : table as WarpTable?,
    readHeader: identical(readHeader, _keep)
        ? this.readHeader
        : readHeader as Uint8List?,
    readMethod: readMethod ?? this.readMethod,
    rawBlock: identical(rawBlock, _keep)
        ? this.rawBlock
        : rawBlock as Uint8List?,
    holdsTable: holdsTable ?? this.holdsTable,
    controlGrid: identical(controlGrid, _keep)
        ? this.controlGrid
        : controlGrid as WarpControlGrid?,
    curves: identical(curves, _keep) ? this.curves : curves as WarpCurves?,
    residual: identical(residual, _keep) ? this.residual : residual as double?,
    readOnlyReason: identical(readOnlyReason, _keep)
        ? this.readOnlyReason
        : readOnlyReason as WarpReadOnlyReason?,
    undescribedDetail: undescribedDetail ?? this.undescribedDetail,
    backupTakenAt: identical(backupTakenAt, _keep)
        ? this.backupTakenAt
        : backupTakenAt as DateTime?,
    backupOfUnstored: backupOfUnstored ?? this.backupOfUnstored,
    lastStoreIncomplete: lastStoreIncomplete ?? this.lastStoreIncomplete,
    workingTableGap: identical(workingTableGap, _keep)
        ? this.workingTableGap
        : workingTableGap as WarpWorkingTableGap?,
    previewError: identical(previewError, _keep)
        ? this.previewError
        : previewError as String?,
    previewErrorDetail: identical(previewErrorDetail, _keep)
        ? this.previewErrorDetail
        : previewErrorDetail as String?,
    previewRefused: previewRefused ?? this.previewRefused,
    workingTableRefusal: workingTableRefusal ?? this.workingTableRefusal,
    failureMessage: identical(failureMessage, _keep)
        ? this.failureMessage
        : failureMessage as String?,
    failureDetail: identical(failureDetail, _keep)
        ? this.failureDetail
        : failureDetail as String?,
    progressDone: progressDone ?? this.progressDone,
    progressTotal: progressTotal ?? this.progressTotal,
    writeKind: writeKind ?? this.writeKind,
  );
}

/// Marks a [WarpSessionState.copyWith] argument that was not given, so an
/// explicit null can clear a nullable field.
const Object _keep = Object();
