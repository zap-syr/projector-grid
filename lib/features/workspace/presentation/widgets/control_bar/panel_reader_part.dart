import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/command_panel.dart';
import '../../providers/command_panel_provider.dart';
import '../../providers/panel_reader_provider.dart';

/// Tells the panel reader what the user can see in [child]: the panel items of
/// [itemsOf], or with [lens] the detected lens.
///
/// Nothing is asked for while [child] is hidden, by its own tab or by the
/// Monitoring view, while the window is minimized, and once it is gone.
class PanelReaderPart extends ConsumerStatefulWidget {
  const PanelReaderPart({
    super.key,
    this.itemsOf,
    this.lens = false,
    required this.child,
  });

  /// The items on screen, in their order.
  final List<PanelItem> Function(CommandPanel panel)? itemsOf;
  final bool lens;
  final Widget child;

  @override
  ConsumerState<PanelReaderPart> createState() => _PanelReaderPartState();
}

class _PanelReaderPartState extends ConsumerState<PanelReaderPart> {
  late final PanelReaderNotifier _reader;
  late final AppLifecycleListener _lifecycle;
  var _visible = false;
  var _minimized = false;

  @override
  void initState() {
    super.initState();
    _reader = ref.read(panelReaderProvider.notifier);
    _minimized = _hides(WidgetsBinding.instance.lifecycleState);
    _lifecycle = AppLifecycleListener(
      onStateChange: (state) {
        final minimized = _hides(state);
        if (minimized == _minimized) return;
        _minimized = minimized;
        _tell();
      },
    );
    // A page or a card that was opened: told at once, so what is remembered of
    // its values is there in the frame that draws it.
    ref.listenManual(commandPanelProvider, (_, _) => _tell());
  }

  /// An inactive window is still in sight.
  static bool _hides(AppLifecycleState? state) => switch (state) {
    AppLifecycleState.hidden ||
    AppLifecycleState.paused ||
    AppLifecycleState.detached => true,
    AppLifecycleState.inactive || AppLifecycleState.resumed || null => false,
  };

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _visible = Visibility.of(context);
    _tell();
  }

  @override
  void didUpdateWidget(PanelReaderPart old) {
    super.didUpdateWidget(old);
    _tell();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _reader.hide(this);
    super.dispose();
  }

  void _tell() {
    final seen = _visible && !_minimized;
    final items = seen
        ? widget.itemsOf?.call(ref.read(commandPanelProvider)) ?? const []
        : const <PanelItem>[];
    if (seen && (items.isNotEmpty || widget.lens)) {
      _reader.show(this, items: items, lens: widget.lens);
    } else {
      _reader.hide(this);
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
