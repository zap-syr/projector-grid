import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../../core/theme/app_theme.dart';
import '../../../domain/monitoring_layout.dart';
import '../../../domain/monitoring_status.dart';
import '../../providers/monitoring_status_provider.dart';
import '../../providers/monitoring_view_provider.dart';
import '../common/ring_focus.dart';
import 'monitoring_parts.dart';

/// A group's row above its projectors, a filled band in the table and the
/// cards alike: the collapse chevron, the group's colour, its name and a
/// summary (`8 projectors, 7 online, 1 needs attention`). Click to
/// collapse.
class MonitoringGroupHeader extends ConsumerWidget {
  const MonitoringGroupHeader({
    super.key,
    required this.section,
    required this.collapsed,
    this.view,
  });

  /// The band has square corners, so its ring does too.
  static const double radius = 0;

  final MonitoringSection section;
  final bool collapsed;

  /// The table's horizontal view; null where the band spans the whole view
  /// (the cards).
  final MonitoringBandView? view;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = AppText.of(context);
    final cs = Theme.of(context).colorScheme;
    // A string, so only a change in what it says rebuilds the row.
    final summary = ref.watch(
      monitoringStatusProvider.select(
        (all) => monitoringGroupSummary([
          for (final id in section.nodeIds) ?all[id],
        ]),
      ),
    );
    // The band fills the scroll view edge to edge, so a ring outside it would
    // be cut: the ring sits inside, 2 px in from the band's edge.
    return _VisibleBand(
      color: cs.surfaceContainer,
      radius: radius,
      view: view,
      child: RingFocus(
        radius: radius,
        outside: false,
        child: Material(
          type: MaterialType.transparency,
          borderRadius: BorderRadius.circular(radius),
          child: InkWell(
            borderRadius: BorderRadius.circular(radius),
            onTap: () => ref
                .read(monitoringViewProvider.notifier)
                .toggleCollapsed(section.key),
            // The ring is the focus look.
            focusColor: Colors.transparent,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                children: [
                  Icon(
                    collapsed ? Icons.chevron_right : Icons.expand_more,
                    size: 18,
                    color: t.secondary,
                  ),
                  const SizedBox(width: 6),
                  GroupSwatch(group: section.group),
                  const SizedBox(width: 10),
                  Flexible(
                    child: Text(
                      section.group?.name ?? 'Ungrouped',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: t.body.copyWith(fontWeight: FontWeight.w600),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      summary,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: t.description,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The table's horizontal view a group band sits in: how wide it shows and
/// its scroll position.
typedef MonitoringBandView = ({double width, ScrollController scroll});

/// A filled band whose control stays in the part of the band that is in view.
///
/// In the table the band is as wide as the table, which may be wider than the
/// window. Focus on a control that wide scrolls the table sideways to its far
/// end (Flutter reveals the whole control), and a ring around it would have
/// no left side. So [child], the control, is as wide as the [view] and moves
/// with the horizontal scroll; the band itself, the fill, stays full width.
/// Without a [view] (the cards) [child] fills the band.
class _VisibleBand extends StatelessWidget {
  const _VisibleBand({
    required this.color,
    required this.radius,
    required this.view,
    required this.child,
  });

  final Color color;
  final double radius;
  final MonitoringBandView? view;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final view = this.view;
    Widget stack(double left, double? width) => Stack(
      fit: StackFit.expand,
      children: [
        Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(radius),
            ),
          ),
        ),
        if (width == null)
          Positioned.fill(child: child)
        else
          Positioned(left: left, width: width, top: 0, bottom: 0, child: child),
      ],
    );
    if (view == null) return stack(0, null);
    return LayoutBuilder(
      builder: (context, constraints) => ListenableBuilder(
        listenable: view.scroll,
        builder: (context, _) {
          final band = constraints.maxWidth;
          final width = view.width.clamp(0.0, band);
          final scroll = view.scroll;
          final offset = scroll.hasClients && scroll.position.hasPixels
              ? scroll.offset
              : 0.0;
          return stack(offset.clamp(0.0, band - width), width);
        },
      ),
    );
  }
}
