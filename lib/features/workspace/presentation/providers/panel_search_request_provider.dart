import 'package:flutter/widgets.dart' show Intent;
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'panel_search_request_provider.g.dart';

/// Ctrl+F (Cmd+F on macOS) in the Controls view: opens the panel's find bar,
/// or puts the focus back in it when it is open.
class OpenPanelSearchIntent extends Intent {
  const OpenPanelSearchIntent();
}

/// Counts the asks to open the panel's find bar from outside the control bar
/// (Ctrl+F on the canvas). The control bar listens and opens the bar; the
/// number itself means nothing.
@Riverpod(keepAlive: true)
class PanelSearchRequestNotifier extends _$PanelSearchRequestNotifier {
  @override
  int build() => 0;

  void request() => state++;
}
