/// What the Arrange in Grid dialog shows for the numbers typed in it: the
/// defaults, the help and error lines, whether the grid can be built, and
/// how the preview draws it.
library;

import 'dart:math' show max, min;
import 'dart:ui' show Size;

import 'card_arrange.dart';
import 'card_layout.dart';

/// Rows and columns are whole numbers from 1 to this.
const int kGridCountMax = 99;

/// The gaps are whole pixels from 0 to this.
const int kGridGapMax = 200;

/// Alignment mode finds a neighbour at most this far away, so a larger gap
/// leaves no neighbours.
const double kNeighbourGapMax = 60;

/// The preview frame, and the area inside it the grid is fitted to (8 px
/// clear on every side).
const Size kPreviewFrame = Size(250, 210);
const Size kPreviewFit = Size(234, 194);

/// The preview never draws the cards larger than half their size.
const double kPreviewMaxScale = 0.5;

/// At or above this scale a drawn card has room for its order number and the
/// last part of its address.
const double kPreviewNumberAndIpScale = 0.37;

/// At or above this scale (and below the one above) it has room for its
/// number only; below it, the card is a plain rectangle.
const double kPreviewNumberScale = 0.20;

/// What a card of the preview carries.
enum PreviewLabels { numberAndIp, numberOnly, none }

/// Why a grid cannot be built.
enum ArrangeGridProblem {
  /// Rows x Columns holds fewer cells than there are projectors.
  tooSmall,

  /// The columns and the horizontal gap make it wider than the canvas.
  tooWide,

  /// The filled rows and the vertical gap make it taller than the canvas.
  tooTall,
}

/// The most columns that fit the canvas width with [horizontalGap] between
/// them, at least 1.
int maxGridColumns(int horizontalGap) =>
    max(1, (kCanvasWidth + horizontalGap) ~/ (kCardWidth + horizontalGap));

/// Columns for [count] cards: the square root rounded up, and no more than
/// fit the canvas width at [horizontalGap], so a large selection opens in a
/// grid that can be made.
int defaultGridColumns(int count, {int? horizontalGap}) {
  var columns = 1;
  while (columns * columns < count) {
    columns++;
  }
  return min(columns, maxGridColumns(horizontalGap ?? kGridHGap.round()));
}

/// Rows that hold [count] cards in [columns] columns.
int defaultGridRows(int count, int columns) => (count + columns - 1) ~/ columns;

/// The last part of an address as the preview shows it (`.21`); anything that
/// is not a dotted address is shown whole.
String lastAddressPart(String address) {
  final parts = address.split('.');
  return parts.length == 4 ? '.${parts.last}' : address;
}

/// The help line under Order for [order].
String gridOrderHelp(GridOrder order) => switch (order) {
  GridOrder.onScreen => 'Left to right, then top to bottom, as now',
  GridOrder.name => 'A to Z, PT-2 before PT-10',
  GridOrder.ipAddress => 'Lowest address first',
};

/// The numbers of the dialog for [count] selected projectors.
class ArrangeGridPlan {
  const ArrangeGridPlan({
    required this.count,
    required this.rows,
    required this.columns,
    required this.horizontalGap,
    required this.verticalGap,
  });

  final int count;
  final int rows;
  final int columns;
  final int horizontalGap;
  final int verticalGap;

  int get capacity => rows * columns;

  /// Whether every projector has a cell.
  bool get holdsAll => capacity >= count;

  /// Cards the grid places: all of them, or what the cells hold.
  int get placed => min(count, capacity);

  /// Rows that get a card.
  int get filledRows => (placed + columns - 1) ~/ columns;

  /// Columns that get a card.
  int get usedColumns => min(columns, placed);

  /// The canvas size of the grid as it is placed.
  Size get size => gridSize(
    columns: usedColumns,
    rows: filledRows,
    horizontalGap: horizontalGap.toDouble(),
    verticalGap: verticalGap.toDouble(),
  );

  /// What stops the grid from being built, or null.
  ArrangeGridProblem? get problem {
    if (!holdsAll) return ArrangeGridProblem.tooSmall;
    if (size.width > kCanvasWidth) return ArrangeGridProblem.tooWide;
    if (size.height > kCanvasHeight) return ArrangeGridProblem.tooTall;
    return null;
  }

  /// The line that replaces the help under Rows and Columns when the grid
  /// cannot be built, or null.
  String? get error => switch (problem) {
    null => null,
    ArrangeGridProblem.tooSmall =>
      '$rows x $columns holds $capacity of $count projectors',
    ArrangeGridProblem.tooWide =>
      'Too wide for the canvas: ${size.width.round()} of '
          '${kCanvasWidth.round()} px',
    ArrangeGridProblem.tooTall =>
      'Too tall for the canvas: ${size.height.round()} of '
          '${kCanvasHeight.round()} px',
  };

  bool get canArrange => error == null;

  /// The standing line under Rows and Columns.
  String get help {
    // A single row has no rows before it for a partial last one to follow.
    final lastRow = filledRows == 1 ? 0 : count % columns;
    final rowWord = filledRows == 1 ? 'row' : 'rows';
    return '$count projectors in $filledRows $rowWord of $columns'
        '${lastRow == 0 ? '' : ', last row $lastRow'}';
  }

  /// The caption above the preview.
  String get caption => holdsAll
      ? '$rows x $columns'
      : '$rows x $columns, $capacity of $count fit';

  /// Whether a gap is larger than Alignment mode can follow.
  bool get gapOverNeighbourLimit =>
      horizontalGap > kNeighbourGapMax || verticalGap > kNeighbourGapMax;

  /// How much the preview draws the grid at: it fits the frame's fit area and
  /// never exceeds half size.
  double get previewScale {
    final grid = size;
    return min(
      kPreviewMaxScale,
      min(kPreviewFit.width / grid.width, kPreviewFit.height / grid.height),
    );
  }

  /// What the cards drawn at [previewScale] carry.
  PreviewLabels get previewLabels {
    final scale = previewScale;
    if (scale >= kPreviewNumberAndIpScale) return PreviewLabels.numberAndIp;
    if (scale >= kPreviewNumberScale) return PreviewLabels.numberOnly;
    return PreviewLabels.none;
  }
}
