import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/canvas_card.dart';

/// Expects the open dialog's [CanvasLegend] to draw at full size: its row is
/// no larger than the box the `FittedBox` gives it (a larger row would be
/// scaled down), and the box is as tall as one caption line, not shorter.
void expectLegendAtFullSize(WidgetTester tester, {required String reason}) {
  final legend = find.byType(CanvasLegend);
  expect(legend, findsOneWidget, reason: reason);
  final box = find.descendant(of: legend, matching: find.byType(FittedBox));
  final row = find.descendant(of: box, matching: find.byType(Row)).first;
  final boxSize = tester.getSize(box);
  final rowSize = tester.getSize(row);
  expect(rowSize.height, lessThanOrEqualTo(boxSize.height), reason: reason);
  expect(rowSize.width, lessThanOrEqualTo(boxSize.width), reason: reason);
  final textHeight = tester
      .getSize(find.descendant(of: box, matching: find.byType(RichText)).first)
      .height;
  expect(boxSize.height, textHeight, reason: reason);
}
