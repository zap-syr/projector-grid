import '../../../domain/blend_edge.dart';
import '../../../domain/edge_blend_pair.dart';
import 'black_level_state.dart';
import 'edge_blend_side.dart';
import 'edge_blend_state.dart';

/// Every edit the dialog makes, routed so that pair mode's Link mirrors the
/// facing edge: enable, Width and the overlapped level go to the
/// other projector's facing edge too. Start never does: it compensates each
/// projector's own position. Built per use from the dialog's current
/// sides, arrangement and toggle; with one side it just passes through.
class EdgeBlendLink {
  const EdgeBlendLink({
    required this.sides,
    required this.arrangement,
    required this.on,
  });

  final List<EdgeBlendSide> sides;
  final PairArrangement arrangement;

  /// The user's toggle; [linked] is whether it applies right now.
  final bool on;

  static bool _ready(EdgeBlendSide s) => !s.loading && !s.unreachable;

  bool get _bothReady => sides.length == 2 && sides.every(_ready);

  /// Widths are in each projector's own raster units: with different
  /// rasters a fixed ratio would be a guess, so Link is off the table.
  bool get available => _bothReady && !mixedRasters;

  bool get mixedRasters =>
      _bothReady && !canLinkRasters(sides[0].raster, sides[1].raster);

  bool get linked => on && available;

  /// The facing edge on the other projector, when [edge] of [side] is the
  /// linked one.
  ({EdgeBlendSide side, BlendEdge edge})? partnerOf(int side, BlendEdge edge) {
    if (!linked || edge != arrangement.facingOf(side)) return null;
    final other = 1 - side;
    return (side: sides[other], edge: arrangement.facingOf(other));
  }

  /// A linked Width has to fit both projectors' limits.
  int maxFor(int side, BlendEdge edge, EdgePart part) {
    final s = sides[side];
    final own = s.blend.maxFor(edge, part, s.raster);
    final partner = part == EdgePart.width ? partnerOf(side, edge) : null;
    if (partner == null) return own;
    final p = partner.side;
    return linkedMax(own, p.blend.maxFor(partner.edge, part, p.raster));
  }

  void setEnabled(int side, BlendEdge edge, bool on) {
    sides[side].setEnabled(edge, on);
    final partner = partnerOf(side, edge);
    partner?.side.setEnabled(partner.edge, on);
  }

  void preview(int side, BlendEdge edge, EdgePart part, int v) {
    final s = sides[side];
    s.preview(edge, part, v);
    // Nothing is mirrored from a number that was not read.
    if (s.isPartUnread(edge, part)) return;
    final partner = part == EdgePart.width ? partnerOf(side, edge) : null;
    partner?.side.overwrite(partner.edge, part, v);
  }

  void commit(int side, BlendEdge edge, EdgePart part) {
    final s = sides[side];
    s.commit(edge, part);
    if (s.isPartUnread(edge, part)) return;
    final partner = part == EdgePart.width ? partnerOf(side, edge) : null;
    partner?.side.commit(partner.edge, part);
  }

  /// Start and Width to 0 here; on the partner only Width.
  void resetEdge(int side, BlendEdge edge) {
    sides[side].resetEdge(edge);
    final partner = partnerOf(side, edge);
    if (partner == null) return;
    partner.side
      ..overwrite(partner.edge, EdgePart.width, 0)
      ..commit(partner.edge, EdgePart.width);
  }

  /// The partner's overlapped slot, once its Black Level values are in: a
  /// level can't be mirrored into values that haven't loaded.
  ({EdgeBlendSide side, LevelSlot slot})? _levelPartner(
    int side,
    LevelSlot slot,
  ) {
    final edge = slot.edge;
    final partner = edge == null ? null : partnerOf(side, edge);
    if (partner == null || partner.side.black == null) return null;
    return (side: partner.side, slot: LevelSlot.overlap(partner.edge));
  }

  void previewLevel(int side, LevelSlot slot, RgbChannel channel, int v) {
    final s = sides[side];
    s.previewLevel(slot, channel, v);
    // Nothing is mirrored from a level that was not read.
    if (s.isLevelUnread(slot)) return;
    final partner = _levelPartner(side, slot);
    partner?.side.previewLevelValue(partner.slot, s.black![slot].value);
  }

  void commitLevel(int side, LevelSlot slot) {
    final s = sides[side];
    s.commitLevel(slot);
    if (s.isLevelUnread(slot)) return;
    final partner = _levelPartner(side, slot);
    if (partner == null) return;
    // A partner that was not read takes the whole tuple as the source has it.
    if (partner.side.isLevelUnread(partner.slot)) {
      partner.side.copyLevel(partner.slot, s.black![slot].value);
    } else {
      partner.side.commitLevel(partner.slot);
    }
  }

  void setInterlocked(int side, LevelSlot slot, bool on) {
    final s = sides[side];
    s.setInterlocked(slot, on);
    if (s.isLevelUnread(slot)) return;
    final partner = _levelPartner(side, slot);
    partner?.side.copyLevel(
      partner.slot,
      s.black![slot].value,
      interlocked: s.black![slot].interlocked,
    );
  }

  /// Link turned on with different values: [side]'s facing edge wins,
  /// enable and Width ([copyLevelFrom] does the overlapped level). An On that
  /// was not read is not copied.
  void copyFrom(int side) {
    if (!linked) return;
    final edge = arrangement.facingOf(side);
    final partner = partnerOf(side, edge)!;
    final source = sides[side];
    if (!source.isEnabledUnread(edge)) {
      partner.side.setEnabled(partner.edge, source.blend[edge].enabled);
    }
    copyWidthFrom(side);
  }

  /// The Width half of turning Link on, which can only run once [side]'s
  /// Width was read. A Width over the other projector's own limit stops at
  /// it; the two ramps then show different widths on the canvas.
  void copyWidthFrom(int side) {
    if (!linked) return;
    final edge = arrangement.facingOf(side);
    final source = sides[side];
    if (source.isPartUnread(edge, EdgePart.width)) return;
    final partner = partnerOf(side, edge)!;
    final p = partner.side;
    final width = source.blend[edge].width;
    final max = p.blend.maxFor(partner.edge, EdgePart.width, p.raster);
    p
      ..overwrite(partner.edge, EdgePart.width, width < max ? width : max)
      ..commit(partner.edge, EdgePart.width);
  }

  /// The overlapped level half of turning Link on, which can only run once
  /// both projectors' Black Level values are in and [side]'s level was read.
  /// False when it can't run yet.
  bool copyLevelFrom(int side) {
    if (!linked) return false;
    final edge = arrangement.facingOf(side);
    final source = sides[side];
    final black = source.black;
    final partner = partnerOf(side, edge)!;
    final from = LevelSlot.overlap(edge);
    if (black == null ||
        partner.side.black == null ||
        source.isLevelUnread(from)) {
      return false;
    }
    partner.side.copyLevel(
      LevelSlot.overlap(partner.edge),
      black[from].value,
      interlocked: source.isFlagUnread(from) ? null : black[from].interlocked,
    );
    return true;
  }
}
