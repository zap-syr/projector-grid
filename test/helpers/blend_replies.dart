import 'package:projector_grid/features/workspace/domain/blend_edge.dart';

/// What a projector answers for every Start, Width and border width when each
/// is 0. A test scripts its own values over these; a value left out is one the
/// projector did not report.
Map<String, String> zeroBlendReplies() => {
  for (final e in BlendEdge.values) ...{
    'Q${e.startCmd}': '0',
    'QVX:${e.widthKey}': '${e.widthKey}=+00000',
    'Q${e.borderCmd}': '0',
  },
};
