import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../core/theme/app_theme.dart';
import '../../../domain/easynt_device.dart';
import '../../../domain/easynt_table.dart';
import '../../../domain/list_selection.dart';
import '../../../domain/network_setup_selection.dart';
import '../common/app_scrollbar.dart';
import '../common/focus_clear_of_fade.dart';
import '../common/scroll_fade.dart';
import '../common/selection_header_control.dart';
import '../common/selection_list_scope.dart';
import '../common/skeleton.dart';
import 'network_setup_columns.dart';
import 'network_setup_row.dart';

/// The units that answered, as a table: a header row and 48 px rows, sorted
/// by IP. Narrower than the columns need, it scrolls sideways (header and
/// rows together); the list scrolls down. With no unit yet it shows
/// skeleton rows under the header.
class NetworkSetupTable extends StatefulWidget {
  const NetworkSetupTable({
    super.key,
    required this.devices,
    required this.interfaceAddress,
    required this.selected,
    required this.setupAvailable,
    required this.filterSets,
    required this.onTap,
    required this.onToggleAll,
    required this.onPickFilter,
    required this.onClear,
    required this.onSelectAll,
    required this.onConfigure,
    this.headerCheckFocus,
  });

  final List<EasyntDevice> devices;
  final String interfaceAddress;

  /// The focus of the header checkbox, for the selection bar's Clear to hand
  /// the focus to once the bar has gone.
  final FocusNode? headerCheckFocus;

  /// MACs of the ticked rows.
  final Set<String> selected;

  /// Whether this build can set up a unit that is not set up yet; without it
  /// those rows cannot be ticked or configured.
  final bool setupAvailable;

  /// What each header menu line ticks (`networkFilterSets`): its count, its
  /// check and, for `all`, the rows that can be ticked at all.
  final Map<NetworkSelectFilter, Set<String>> filterSets;

  /// A click or Space on a row; the flag is Shift held.
  final void Function(String mac, bool range, {bool byKey}) onTap;
  final VoidCallback onToggleAll;
  final ValueChanged<NetworkSelectFilter> onPickFilter;
  final VoidCallback onClear;

  /// Ctrl+A (Cmd+A) in the list.
  final VoidCallback onSelectAll;

  /// A row's pencil.
  final ValueChanged<EasyntDevice> onConfigure;

  @override
  State<NetworkSetupTable> createState() => _NetworkSetupTableState();
}

class _NetworkSetupTableState extends State<NetworkSetupTable> {
  final _horizontal = ScrollController();
  final _headerHorizontal = ScrollController();
  final _vertical = ScrollController();
  final _headerKey = GlobalKey();

  /// The header menu: closed when the body scrolls sideways, as its arrow
  /// leaves the view with the table.
  final _selectMenu = MenuController();

  /// The header control, to reveal it whole.
  final _controlKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    _horizontal.addListener(_followBody);
    FocusManager.instance.addListener(_onFocusMoved);
  }

  /// The header scrolls sideways with the rows: it is outside the body's
  /// scroll views so the vertical bar's track is the list's viewport alone.
  void _followBody() {
    // The header follows by `jumpTo` on a view that cannot scroll, which the
    // menu's own close on an ancestor scroll never sees.
    if (_selectMenu.isOpen && !_revealing) _selectMenu.close();
    if (!_headerHorizontal.hasClients) return;
    final max = _headerHorizontal.position.maxScrollExtent;
    _headerHorizontal.jumpTo(_horizontal.offset.clamp(0.0, max));
  }

  void _scrollBodyBy(double dx) {
    if (dx == 0 || !_horizontal.hasClients) return;
    final p = _horizontal.position;
    _horizontal.jumpTo((p.pixels + dx).clamp(0.0, p.maxScrollExtent));
  }

  void _headerSignal(PointerSignalEvent e) {
    if (e is! PointerScrollEvent) return;
    final d = e.scrollDelta;
    // Shift + wheel is a sideways wheel; a plain vertical wheel does nothing
    // over the header, as before.
    _scrollBodyBy(
      d.dx != 0 ? d.dx : (HardwareKeyboard.instance.isShiftPressed ? d.dy : 0),
    );
  }

  /// The dialog's focus scope, which every stop of the table is in; the menu
  /// panel and its lines (an overlay) have a scope of their own.
  FocusScopeNode? _scope;

  /// Set while [_revealFocus] scrolls: its own scroll must not close the
  /// menu it is about to open.
  var _revealing = false;

  /// Every move of the focus: a control of the table that took it (a Tab
  /// between row controls too, not only the first one to enter) is brought
  /// into view once the frame has laid it out.
  void _onFocusMoved() {
    if (!mounted) return;
    final node = FocusManager.instance.primaryFocus;
    final ctx = node?.context;
    // The list's own focus node (a click in the list) is no stop.
    if (node == null ||
        ctx == null ||
        node.skipTraversal ||
        node.nearestScope != _scope ||
        ctx.findAncestorStateOfType<_NetworkSetupTableState>() != this) {
      return;
    }
    WidgetsBinding.instance
      ..addPostFrameCallback((_) => _revealFocus())
      ..ensureVisualUpdate();
  }

  /// The window x of the table's visible left edge, where the header menu's
  /// panel may start at the furthest left.
  double? _visibleLeft() {
    final view = _headerKey.currentContext?.findRenderObject();
    return view is RenderBox && view.attached
        ? view.localToGlobal(Offset.zero).dx
        : null;
  }

  static bool _isInside(BuildContext? inner, BuildContext? outer) {
    if (inner == null || outer == null) return false;
    if (inner == outer) return true;
    var found = false;
    inner.visitAncestorElements((a) {
      if (a == outer) found = true;
      return !found;
    });
    return found;
  }

  /// A header or row control that has the focus is brought into view
  /// sideways by moving the body, which the header follows: one source of
  /// truth. The list brings a focused row into view vertically on its own.
  /// A header stop reveals the whole control, so the focus at the far end
  /// lands on the table's start with nothing of it left behind the edge.
  /// Never for the menu panel: it is not a stop of the table.
  void _revealFocus() {
    if (!mounted || !_horizontal.hasClients) return;
    final node = FocusManager.instance.primaryFocus;
    final ctx = node?.context;
    final box = ctx?.findRenderObject();
    final view = _headerKey.currentContext?.findRenderObject();
    if (node == null ||
        node.skipTraversal ||
        node.nearestScope != _scope ||
        box is! RenderBox ||
        view is! RenderBox ||
        !box.attached) {
      return;
    }
    var rect = box.localToGlobal(Offset.zero) & box.size;
    final control = _controlKey.currentContext?.findRenderObject();
    if (_isInside(ctx, _headerKey.currentContext) &&
        control is RenderBox &&
        control.attached) {
      // The control with the cell's 4 px in front of it.
      final c = control.localToGlobal(Offset.zero) & control.size;
      rect = Rect.fromLTRB(c.left - 4, c.top, c.right, c.bottom);
    } else {
      rect = rect.inflate(6);
    }
    final port = view.localToGlobal(Offset.zero) & view.size;
    _revealing = true;
    try {
      if (rect.left < port.left) {
        _scrollBodyBy(rect.left - port.left);
      } else if (rect.right > port.right) {
        _scrollBodyBy(rect.right - port.right);
      } else if (_headerHorizontal.hasClients &&
          _headerHorizontal.offset != _horizontal.offset) {
        // The focus traversal already scrolled the header on its own.
        _horizontal.jumpTo(
          _headerHorizontal.offset.clamp(
            0.0,
            _horizontal.position.maxScrollExtent,
          ),
        );
      }
    } finally {
      _revealing = false;
    }
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_onFocusMoved);
    _horizontal.removeListener(_followBody);
    _horizontal.dispose();
    _headerHorizontal.dispose();
    _vertical.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _scope = FocusScope.of(context);
    final devices = sortEasyntDevices(widget.devices, widget.interfaceAddress);
    final shared = sharedIps(devices);
    final tickable = widget.filterSets[NetworkSelectFilter.all]!;
    final level = selectionLevel(tickable: tickable, selected: widget.selected);
    final current = currentFilter(widget.filterSets, widget.selected);
    SelectionMenuEntry<NetworkSelectFilter> entry(
      NetworkSelectFilter f,
      String label, {
      String? tooltip,
    }) => SelectionMenuEntry(
      value: f,
      label: label,
      count: widget.filterSets[f]!.length,
      current: current == f,
      tooltip: tooltip,
    );
    return SelectionListScope(
      onSelectAll: widget.onSelectAll,
      // Tab goes by widget order: header checkbox, arrow, then each row's
      // checkbox and pencil, whatever the rows' position on screen (a row
      // under the header or below the fold sorts by position otherwise).
      child: FocusTraversalGroup(
        policy: SelectionTraversalPolicy(),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = math.max(constraints.maxWidth, kNetworkTableMinWidth);
            final wide = width > constraints.maxWidth;
            // Two bars, each on the card's edge: the vertical one outside the
            // sideways scroll (it would sit off-screen at the far end of a wide
            // table), the sideways one always on while there is more to the right.
            return ScrollConfiguration(
              // The two bars below replace the automatic ones, which would draw
              // the list's at the end of the wide content.
              behavior: ScrollConfiguration.of(context)
                  .copyWith(scrollbars: false),
              child: Column(
                children: [
                  // A sideways wheel or pan over the header moves the body, as
                  // it did when the header was inside the body's scroll view.
                  Listener(
                    onPointerSignal: _headerSignal,
                    onPointerPanZoomUpdate: (e) =>
                        _scrollBodyBy(-e.panDelta.dx),
                    child: SizedBox(
                      key: _headerKey,
                      height: kNetworkHeaderHeight,
                      child: SingleChildScrollView(
                        controller: _headerHorizontal,
                        scrollDirection: Axis.horizontal,
                        physics: const NeverScrollableScrollPhysics(),
                        child: SizedBox(
                          width: width,
                          child: _HeaderRow(
                            level: level,
                            all: entry(NetworkSelectFilter.all, 'Select all'),
                            filters: [
                              entry(NetworkSelectFilter.notSetUp, 'Not set up'),
                              entry(NetworkSelectFilter.setUp, 'Set up'),
                              entry(
                                NetworkSelectFilter.canBeAdded,
                                'Can be added',
                                tooltip:
                                    'Set up, on this subnet, no shared IP, '
                                    'not in the project yet',
                              ),
                              entry(
                                NetworkSelectFilter.otherSubnet,
                                'Other subnet',
                              ),
                            ],
                            onToggleAll: widget.onToggleAll,
                            onPickFilter: widget.onPickFilter,
                            onClear: widget.onClear,
                            menuController: _selectMenu,
                            onReveal: _revealFocus,
                            menuLeftLimit: _visibleLeft,
                            controlKey: _controlKey,
                            checkboxFocus: widget.headerCheckFocus,
                          ),
                        ),
                      ),
                    ),
                  ),
                  // Under the header: the vertical bar's box is the body, so its
                  // track runs from the first row to the card's bottom edge.
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, body) => Scrollbar(
                        key: const ValueKey('network-setup-scrollbar-vertical'),
                        controller: _vertical,
                        notificationPredicate: (n) => n.depth == 1,
                        child: AppScrollbar(
                          key: const ValueKey(
                            'network-setup-scrollbar-horizontal',
                          ),
                          controller: _horizontal,
                          thumbVisibility: wide,
                          child: SingleChildScrollView(
                            key: const ValueKey('network-setup-table-scroll'),
                            controller: _horizontal,
                            scrollDirection: Axis.horizontal,
                            child: SizedBox(
                              key: const ValueKey(
                                'network-setup-table-content',
                              ),
                              width: width,
                              height: body.maxHeight,
                              child: Column(
                                children: [
                                  Expanded(
                                    child: devices.isEmpty
                                        ? const _SkeletonRows()
                                        : ScrollFade(
                                            child: FocusClearOfFade(
                                              child: ListView.builder(
                                                controller: _vertical,
                                                itemExtent: kNetworkRowHeight,
                                                itemCount: devices.length,
                                                itemBuilder: (context, i) {
                                                  final d = devices[i];
                                                  return NetworkSetupRow(
                                                    key: ValueKey(
                                                      'network-row-${d.mac}',
                                                    ),
                                                    device: d,
                                                    interfaceAddress:
                                                        widget.interfaceAddress,
                                                    shared:
                                                        d.ipAddress != null &&
                                                        shared.contains(
                                                          d.ipAddress,
                                                        ),
                                                    selected: widget.selected
                                                        .contains(d.mac),
                                                    setupAvailable:
                                                        widget.setupAvailable,
                                                    order:
                                                        kSelectionRowOrderStart +
                                                        2 * i,
                                                    onTap:
                                                        (
                                                          range, {
                                                          byKey = false,
                                                        }) => widget.onTap(
                                                          d.mac,
                                                          range,
                                                          byKey: byKey,
                                                        ),
                                                    onConfigure: () =>
                                                        widget.onConfigure(d),
                                                  );
                                                },
                                              ),
                                            ),
                                          ),
                                  ),
                                  // The sideways bar draws at the bottom of the
                                  // card: this strip is its own track, below the
                                  // list's viewport, so no row is ever under the
                                  // thumb.
                                  if (wide)
                                    const SizedBox(
                                      height: kNetworkScrollbarTrack,
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _HeaderRow extends StatelessWidget {
  const _HeaderRow({
    required this.level,
    required this.all,
    required this.filters,
    required this.onToggleAll,
    required this.onPickFilter,
    required this.onClear,
    required this.menuController,
    required this.onReveal,
    required this.menuLeftLimit,
    required this.controlKey,
    required this.checkboxFocus,
  });

  final FocusNode? checkboxFocus;
  final MenuController menuController;
  final VoidCallback onReveal;
  final double? Function() menuLeftLimit;
  final GlobalKey controlKey;

  final SelectionLevel level;
  final SelectionMenuEntry<NetworkSelectFilter> all;
  final List<SelectionMenuEntry<NetworkSelectFilter>> filters;
  final VoidCallback onToggleAll;
  final ValueChanged<NetworkSelectFilter> onPickFilter;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final label = AppText.of(context).label;
    Widget text(String s) => Text(s, maxLines: 1, style: label);
    return Container(
      height: kNetworkHeaderHeight,
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: cs.outlineVariant)),
      ),
      child: NetworkSetupRowLayout(
        check: Padding(
          padding: const EdgeInsets.only(left: 4),
          child: SelectionHeaderControl<NetworkSelectFilter>(
            key: controlKey,
            checkboxKey: const ValueKey('network-select-all'),
            checkboxFocus: checkboxFocus,
            level: level,
            all: all,
            filters: filters,
            onToggle: onToggleAll,
            onPick: onPickFilter,
            onClear: onClear,
            menuController: menuController,
            onReveal: onReveal,
            menuLeftLimit: menuLeftLimit,
          ),
        ),
        model: text('Model'),
        ip: text('IP address'),
        mac: text('MAC'),
        serial: text('Serial'),
        account: text('Account'),
        action: const SizedBox.shrink(),
      ),
    );
  }
}

/// Three placeholder rows, fading 1 / 0.75 / 0.5, while nothing has answered.
class _SkeletonRows extends StatelessWidget {
  const _SkeletonRows();

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    Widget row(double opacity, double model) => Opacity(
      opacity: opacity,
      child: Container(
        height: kNetworkRowHeight,
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.6)),
          ),
        ),
        child: NetworkSetupRowLayout(
          check: const SizedBox.shrink(),
          model: Skeleton(width: model, height: 11, radius: 5),
          ip: const Skeleton(width: 110, height: 11, radius: 5),
          mac: const Skeleton(width: 130, height: 11, radius: 5),
          serial: const Skeleton(width: 96, height: 11, radius: 5),
          account: const Skeleton(width: 84, height: 11, radius: 5),
          action: const SizedBox.shrink(),
        ),
      ),
    );
    return ListView(
      physics: const NeverScrollableScrollPhysics(),
      children: [row(1, 130), row(0.75, 150), row(0.5, 120)],
    );
  }
}
