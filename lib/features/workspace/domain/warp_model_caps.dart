import 'warp_model_caps_table.dart';
import 'warp_table.dart';

export 'warp_model_caps_table.dart' show warpModelCapsTable;

/// The table the projector works with while it shows a memory, sent next to
/// the full one and, for the live preview, on its own.
enum WarpWorkingTable {
  /// The full table, continued outside the panel (`fpgaTableFromFull`).
  plain,

  /// Its inverse (`invertedWorkingTable`).
  inverted,

  /// None: only the full table is stored, and there is no live preview.
  none,
}

/// What the free-form warp memories (PC-1 to PC-3) need to know about one
/// projector model. The rows are in `warp_model_caps_table.dart`.
///
/// [bits] is never inferred: a wrong value silently scales a table by 2 to
/// 16 times, so it always comes from the row.
class WarpModelCaps {
  const WarpModelCaps({
    required this.id,
    required this.bits,
    required this.panelWidth,
    required this.panelHeight,
    required this.viewWidth,
    required this.viewHeight,
    required this.tableColumns,
    required this.tableRows,
    required this.stepX,
    required this.stepY,
    required this.movableRangeX,
    required this.movableRangeY,
    required this.is4kFpga,
    required this.isGcx2,
    required this.isScx4,
    required this.isNoInverse,
    required this.cursorSelect,
    required this.displayAdjPoints,
  });

  /// The model id, `<model>_<variant>_<panel>` in lower case, for
  /// example `001c_00_26`.
  final String id;

  /// How coordinates are scaled in a table: 4, 3 or 2.
  final int bits;

  /// The panel the control points are laid out on.
  final int panelWidth;
  final int panelHeight;

  /// The size of the displayed image, which can differ from the panel.
  final int viewWidth;
  final int viewHeight;

  /// Nodes of the dense table and their nominal distance in panel pixels.
  final int tableColumns;
  final int tableRows;
  final int stepX;
  final int stepY;

  /// How far a point may leave the panel on each side.
  final int movableRangeX;
  final int movableRangeY;

  final bool is4kFpga;
  final bool isGcx2;
  final bool isScx4;
  final bool isNoInverse;
  final int cursorSelect;
  final int displayAdjPoints;

  /// One of the older models that are found by name (see [warpModelCapsFor]).
  /// They are known to have the memories PC-1 to PC-3, so "not available" for
  /// one of them means that nothing was stored there.
  bool get isOlderModel => _idsOfOlderModels.containsValue(id);

  /// Whether the projector keeps the stored time and the numbers of control
  /// points next to a table. The older models have no such values: a stored
  /// memory of theirs looks like one without them.
  bool get keepsStoredValues => !isOlderModel;

  /// Models with a 4K FPGA or a GCX2 use the 0x70 / 0x80 table types, the
  /// others 0x40 / 0x50.
  bool get _wideTables => is4kFpga || isGcx2;

  /// Type code base of the full table.
  int get fullBase => _wideTables ? 0x70 : 0x40;

  /// Which working table goes to the projector next to the full one.
  ///
  /// The older models without [isNoInverse] work with the inverse of the full
  /// table. Those of them with a GCX2 keep it in unsigned numbers, and an
  /// inverse nearly always has negative ones: what the projector makes of
  /// them is not known, so they get none and have no live preview.
  WarpWorkingTable get workingTable => isNoInverse || !isOlderModel
      ? WarpWorkingTable.plain
      : isGcx2
      ? WarpWorkingTable.none
      : WarpWorkingTable.inverted;

  /// Type code base of the working (FPGA) table and of the live preview; null
  /// for a model that gets none.
  int? get fpgaBase => switch (workingTable) {
    WarpWorkingTable.plain => _wideTables ? 0x80 : 0x50,
    WarpWorkingTable.inverted => 0x10,
    WarpWorkingTable.none => null,
  };

  WarpGeometry get geometry => WarpGeometry(
    panelWidth: panelWidth,
    panelHeight: panelHeight,
    columns: tableColumns,
    rows: tableRows,
    stepX: stepX,
    stepY: stepY,
  );
}

final RegExp _midsReply = RegExp(
  r'^(?:MIDS1=)?(\d{1,4}):([0-9A-Za-z]{2}):([0-9A-Za-z]{2})$',
  caseSensitive: false,
);

/// The model id for a `QVX:MIDS1` reply (`MIDS1=XXXX:YY:ZZ`). XXXX
/// is decimal and becomes four lower-case hex digits; YY and ZZ select the
/// variant and are only lower-cased. Null when [reply] is not a MIDS1 reply.
String? warpModelIdFromMids(String reply) {
  final m = _midsReply.firstMatch(reply.trim());
  if (m == null) return null;
  final id = int.parse(m.group(1)!).toRadixString(16).padLeft(4, '0');
  return '${id}_${m.group(2)!.toLowerCase()}_${m.group(3)!.toLowerCase()}';
}

final RegExp _binaryModelInfo = RegExp(
  '020185([0-9A-F]{2})([0-9A-F]{2})',
  caseSensitive: false,
);

/// The model id for the reply of the binary model query that older
/// models answer instead (`02 01 85 <id> <panel> 03`, hex). The 2-character
/// ids are only lower-cased, never converted, and the variant is `00`. [hex]
/// may carry the `01` reply prefix. Null when the marker is missing.
String? warpModelIdFromBinaryModelInfo(String hex) {
  final m = _binaryModelInfo.firstMatch(hex.replaceAll(RegExp(r'\s+'), ''));
  if (m == null) return null;
  return '${m.group(1)!.toLowerCase()}_00_${m.group(2)!.toLowerCase()}';
}

/// The row for a model id, or null when the model is not in the
/// table.
WarpModelCaps? lookupWarpModelCaps(String id) => warpModelCapsTable[id];

/// The model ids of the older models that have the memories PC-1 to PC-3 but
/// do not answer `QVX:MIDS1`, by model name.
///
/// Not by series: RW930, RX110, RW730, RW620 and RW630 share a series with
/// some of these and have no such memories, and RS11K and RS30K have another
/// panel than RZ12K and RZ31K.
const Map<String, String> _idsOfOlderModels = {
  'RZ970': '6d_00_26',
  'RZ770': '6e_00_26',
  'RZ670': '6a_00_26',
  'RZ660': '6f_00_26',
  'RZ12K': '59_00_26',
  'RS11K': '59_00_22',
  'RZ31K': '5b_00_26',
  'RS30K': '5b_00_22',
  'RQ13K': '5a_00_28',
  'RQ32K': '5c_00_28',
};

/// A name of [_idsOfOlderModels] as `QID` gives it: with or without `PT-`, the
/// `S` of an install variant in front and up to four letters behind (region,
/// body colour, lens). A digit behind it is another model.
final RegExp _olderModelName = RegExp(
  '^(?:PT-)?S?(${_idsOfOlderModels.keys.join('|')})[A-Z]{0,4}\$',
  caseSensitive: false,
);

/// The row of the projector that gave these replies to `QVX:MIDS1` and `QID`
/// (as they came, null for no reply), or null when there is none. The one
/// rule for the Geometry dialog, the edit session and the diagnostics.
///
/// A usable [mids] decides alone, also when its id is not in the table. Only
/// without one does the model name in [qid] count.
WarpModelCaps? warpModelCapsFor({required String? mids, required String? qid}) {
  final id = mids == null ? null : warpModelIdFromMids(mids);
  if (id != null) return lookupWarpModelCaps(id);
  final name = _olderModelName.firstMatch(qid?.trim() ?? '')?.group(1);
  return name == null
      ? null
      : lookupWarpModelCaps(_idsOfOlderModels[name.toUpperCase()]!);
}

WarpModelCaps? warpModelCapsFromMids(String reply) {
  final id = warpModelIdFromMids(reply);
  return id == null ? null : lookupWarpModelCaps(id);
}

WarpModelCaps? warpModelCapsFromBinaryModelInfo(String hex) {
  final id = warpModelIdFromBinaryModelInfo(hex);
  return id == null ? null : lookupWarpModelCaps(id);
}
