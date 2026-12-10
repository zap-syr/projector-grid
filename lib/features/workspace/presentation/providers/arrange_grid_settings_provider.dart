import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../domain/card_arrange.dart';
import '../../domain/card_layout.dart';

part 'arrange_grid_settings_provider.g.dart';

/// What the Arrange in Grid dialog starts with.
typedef ArrangeGridSettings = ({
  int horizontalGap,
  int verticalGap,
  GridOrder order,
});

/// The gaps and the order of the last Arrange in Grid, kept while the app
/// runs (not saved): the next dialog opens with them. Rows and Columns are
/// not kept, they always start from the number of selected projectors.
@Riverpod(keepAlive: true)
class ArrangeGridSettingsNotifier extends _$ArrangeGridSettingsNotifier {
  @override
  ArrangeGridSettings build() => (
    // The gaps of the grid new projectors are placed on.
    horizontalGap: kGridHGap.toInt(),
    verticalGap: kGridVGap.toInt(),
    order: GridOrder.onScreen,
  );

  void remember(ArrangeGridSettings settings) => state = settings;
}
