import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../domain/arrange_rules.dart';
import 'alignment_provider.dart';
import 'app_settings_provider.dart';
import 'selection_provider.dart';

part 'arrange_availability_provider.g.dart';

/// What decides whether the Arrange commands can run: the view, Alignment
/// mode and the size of the selection. The Windows menu bar, the macOS menu
/// bar and the card menu all read it, and [ArrangeAvailability] compares by
/// value, so a menu rebuilds only when one of the three changes.
@riverpod
ArrangeAvailability arrangeAvailability(Ref ref) => ArrangeAvailability(
  monitoringView: ref.watch(
    appSettingsProvider.select((s) => s.isMonitoringView),
  ),
  alignmentActive: ref.watch(alignmentProvider.select((s) => s.active)),
  selectedCount: ref.watch(selectionProvider.select((ids) => ids.length)),
);
