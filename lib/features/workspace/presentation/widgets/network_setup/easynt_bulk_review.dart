import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../../../core/theme/app_theme.dart';
import '../../../domain/easynt_bulk_network_rules.dart';
import '../../../domain/easynt_bulk_rules.dart';
import '../../../domain/easynt_table.dart';
import '../common/app_switch.dart';
import '../common/dialog_parts.dart';
import '../common/status_pill.dart';
import '../custom_tooltip.dart';

/// The dialog width below which the table takes its narrower columns.
const double kBulkReviewCompactBelow = 800;

const double _barHeight = 40;
const double _rowHeight = 36;
const double _headerHeight = 32;

/// The widths of the fixed columns; Name takes what is left. They do not
/// depend on whether IP addresses are assigned, so turning that on moves
/// nothing, unless the widest `current -> new` pair of addresses does not fit
/// the IP column: it then takes the room from Name ([withIp]).
class _Columns {
  const _Columns({
    required this.marker,
    required this.model,
    required this.ip,
    required this.mac,
    required this.pad,
    required this.markerPad,
    required this.minName,
    this.showMac = true,
  });

  static const regular = _Columns(
    marker: 40,
    model: 112,
    ip: 256,
    mac: 168,
    pad: 16,
    markerPad: 16,
    minName: 150,
  );

  static const compact = _Columns(
    marker: 32,
    // 100 shows PT-RQ25KE and PT-RZ34K whole; IP gives up the same 20 so
    // the Name and MAC columns stay where they were.
    model: 100,
    ip: 214,
    mac: 146,
    pad: 12,
    markerPad: 10,
    minName: 110,
  );

  final double marker;
  final double model;
  final double ip;
  final double mac;
  final double pad;
  final double markerPad;

  /// The least the Name column keeps when the IP column grows.
  final double minName;

  /// The MAC column is there. It is left out at the small size when a rename
  /// and new addresses both show: the room is what the current names and
  /// addresses need (the MAC is in the model cell's tooltip).
  final bool showMac;

  /// The width the MAC column takes: none when it is left out.
  double get _macWidth => showMac ? mac : 0;

  /// These columns without the MAC column.
  _Columns withoutMac() => _Columns(
    marker: marker,
    model: model,
    ip: ip,
    mac: mac,
    pad: pad,
    markerPad: markerPad,
    minName: minName,
    showMac: false,
  );

  /// These columns with the IP column as wide as [needed] (the cell and its
  /// padding), never narrower than it is, and never so wide that Name, in a
  /// table [tableWidth] wide, would get less than [minName].
  _Columns withIp(double needed, double tableWidth) {
    final most = tableWidth - marker - model - _macWidth - minName;
    final wanted = math.min(needed, most);
    if (wanted <= ip) return this;
    return _Columns(
      marker: marker,
      model: model,
      ip: wanted.ceilToDouble(),
      mac: mac,
      pad: pad,
      markerPad: markerPad,
      minName: minName,
      showMac: showMac,
    );
  }
}

/// Step 2 of the bulk Configure dialog: every selected unit with what would
/// change, nothing sent yet. A bar (count, how many rows block or warn, `Show
/// only problems`) over a table in its own card with a sticky header and its
/// own scroll.
class EasyntBulkReview extends StatefulWidget {
  const EasyntBulkReview({
    super.key,
    required this.check,
    required this.compact,
  });

  final EasyntBulkCheck check;

  /// The narrower column widths, for the dialog at a small window.
  final bool compact;

  @override
  State<EasyntBulkReview> createState() => _EasyntBulkReviewState();
}

class _EasyntBulkReviewState extends State<EasyntBulkReview> {
  final _scroll = ScrollController();

  /// On entering while a row blocks: those rows are what the table shows
  /// first. Off when nothing blocks, warnings alone do not turn it on.
  late bool _onlyProblems = widget.check.blockedUnits.isNotEmpty;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final check = widget.check;
    final problems = check.problemUnits;
    // Nothing to filter to without a problem: the switch is there, off and
    // not clickable, so the bar keeps its shape.
    final filtering = _onlyProblems && problems.isNotEmpty;
    final units = filtering ? problems : check.units;
    final t = AppText.of(context);
    // One width for the new-name part of every row, from the whole list (not
    // the filtered one), so the arrows and the new names stay in straight
    // columns and nothing moves when the filter is switched.
    final newNameWidth = _widestText(context, [
      for (final u in check.units)
        if (u.newName != null) u.newName!,
    ], _newNameStyle(t));
    // The same for the current names (of the renamed units: the others have
    // no arrow to line up), so the pair sits right after the longest one.
    final currentNameWidth = _widestText(context, [
      for (final u in check.units)
        if (u.newName != null) u.device.name,
    ], t.body.copyWith(color: t.secondary));
    // The same for the addresses of the units that move.
    final moving = [
      for (final u in check.units)
        if (u.newIp != null && !u.keepsIp) u,
    ];
    final newIpWidth = _widestText(context, [
      for (final u in moving) u.newIp!,
    ], _newIpStyle(t));
    final currentIpWidth = _widestText(context, [
      for (final u in moving) u.device.ipAddress ?? '',
    ], t.mono);
    final ipPair = moving.isEmpty
        ? 0.0
        : currentIpWidth + 2 * _IpCell.gap + _IpCell.arrow + newIpWidth;
    // At the small size a rename and new addresses at once would leave the
    // current names and addresses a few pixels each: the MAC column (the
    // value acted on is the name and the address, the MAC only tells rows
    // apart) gives way, and the MAC moves to the model cell's tooltip.
    final renames = check.units.any((u) => u.newName != null);
    final regularColumns = widget.compact ? _Columns.compact : _Columns.regular;
    final baseColumns = widget.compact && renames && moving.isNotEmpty
        ? regularColumns.withoutMac()
        : regularColumns;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Bar(
            check: check,
            showing: filtering ? units.length : null,
            filterOn: filtering,
            onFilter: problems.isEmpty
                ? null
                : (v) => setState(() => _onlyProblems = v),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: DialogCard(
              child: LayoutBuilder(
                builder: (context, box) {
                  // The IP column grows only when the widest pair of
                  // addresses would be cut, taking the room from Name.
                  final columns = baseColumns.withIp(
                    ipPair + baseColumns.pad,
                    box.maxWidth,
                  );
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _Header(columns: columns),
                      Expanded(
                        child: Scrollbar(
                          controller: _scroll,
                          child: ListView.builder(
                            key: const ValueKey('bulk-review-table'),
                            controller: _scroll,
                            itemExtent: _rowHeight,
                            itemCount: units.length,
                            itemBuilder: (context, i) => _Row(
                              unit: units[i],
                              columns: columns,
                              newNameWidth: newNameWidth,
                              currentNameWidth: currentNameWidth,
                              newIpWidth: newIpWidth,
                              currentIpWidth: currentIpWidth,
                            ),
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar({
    required this.check,
    required this.showing,
    required this.filterOn,
    required this.onFilter,
  });

  final EasyntBulkCheck check;

  /// The number of rows a filter leaves; null while all are shown.
  final int? showing;
  final bool filterOn;

  /// Null disables the switch.
  final ValueChanged<bool>? onFilter;

  @override
  Widget build(BuildContext context) {
    final t = AppText.of(context);
    final cs = Theme.of(context).colorScheme;
    final count = check.units.length;
    final errors = check.blockedUnits.length;
    final warnings = check.warningCount;
    final enabled = onFilter != null;
    final label = Text(
      'Show only problems',
      style: t.body.copyWith(color: enabled ? t.secondary : t.disabled),
    );
    return SizedBox(
      height: _barHeight,
      child: Row(
        children: [
          // The left group takes the room the switch leaves and gives way to
          // it: the split is cut (tooltip with all of it), the switch never
          // moves with the text before it.
          Expanded(
            child: Row(
              children: [
                Text(
                  count == 1 ? '1 projector' : '$count projectors',
                  style: t.cardTitle,
                ),
                const SizedBox(width: 10),
                Flexible(
                  child: _CutText(
                    easyntBulkReviewDescription([
                      for (final u in check.units) u.device,
                    ], showing: showing),
                    style: t.description,
                  ),
                ),
                if (errors > 0) ...[
                  const SizedBox(width: 10),
                  StatusPill(
                    key: const ValueKey('bulk-review-errors'),
                    label: errors == 1 ? '1 error' : '$errors errors',
                    color: cs.error,
                    icon: Icons.error_outline,
                  ),
                ],
                if (warnings > 0) ...[
                  const SizedBox(width: 10),
                  StatusPill(
                    key: const ValueKey('bulk-review-warnings'),
                    label: warnings == 1 ? '1 warning' : '$warnings warnings',
                    color: AppStatusColors.of(context).warning,
                    icon: Icons.warning_amber_rounded,
                  ),
                ],
              ],
            ),
          ),
          // No ink: the label toggles too, as a label does.
          MouseRegion(
            cursor: enabled ? SystemMouseCursors.click : MouseCursor.defer,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: enabled ? () => onFilter!(!filterOn) : null,
              child: label,
            ),
          ),
          const SizedBox(width: 12),
          AppSwitch(
            switchKey: const ValueKey('bulk-problems-switch'),
            value: filterOn,
            onChanged: onFilter,
          ),
        ],
      ),
    );
  }
}

/// One table line's cells at the column widths; the header and a unit share
/// it so they line up.
Widget _cells({
  required _Columns columns,
  required String id,
  required Widget marker,
  required Widget model,
  required Widget ip,
  required Widget name,
  required Widget mac,
}) {
  Widget cell(String key, Widget child, {double? width, double? pad}) {
    final padded = Padding(
      padding: EdgeInsets.only(left: pad ?? columns.pad),
      child: Align(alignment: Alignment.centerLeft, child: child),
    );
    final slot = KeyedSubtree(
      key: ValueKey('bulk-review-cell-$key-$id'),
      child: padded,
    );
    return width == null
        ? Expanded(child: slot)
        : SizedBox(width: width, child: slot);
  }

  return Row(
    children: [
      cell('mark', marker, width: columns.marker, pad: columns.markerPad),
      cell('model', model, width: columns.model),
      cell('ip', ip, width: columns.ip),
      cell('name', name),
      if (columns.showMac) cell('mac', mac, width: columns.mac),
    ],
  );
}

class _Header extends StatelessWidget {
  const _Header({required this.columns});

  final _Columns columns;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final t = AppText.of(context);
    Widget head(String text) => Text(text, maxLines: 1, style: t.label);
    return Container(
      key: const ValueKey('bulk-review-header'),
      height: _headerHeight,
      decoration: BoxDecoration(
        color: DialogSurfaces.of(context).soft,
        border: Border(bottom: BorderSide(color: cs.outlineVariant)),
      ),
      child: _cells(
        columns: columns,
        id: 'header',
        marker: const SizedBox.shrink(),
        model: head('Model'),
        ip: head('IP address'),
        name: head('Name'),
        mac: head('MAC'),
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({
    required this.unit,
    required this.columns,
    required this.newNameWidth,
    required this.currentNameWidth,
    required this.newIpWidth,
    required this.currentIpWidth,
  });

  final EasyntBulkUnit unit;
  final _Columns columns;
  final double newNameWidth;
  final double currentNameWidth;
  final double newIpWidth;
  final double currentIpWidth;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final t = AppText.of(context);
    final warning = AppStatusColors.of(context).warning;
    final device = unit.device;
    final problems = unit.problems;
    // The worst problem names the row: a row that blocks is red, one that only
    // warns amber.
    final tone = problems.isEmpty
        ? null
        : problems.any((p) => p.tone == EasyntIssueTone.error)
        ? EasyntIssueTone.error
        : EasyntIssueTone.warning;
    final toneColor = tone == EasyntIssueTone.error ? cs.error : warning;
    return Container(
      key: ValueKey('bulk-review-row-${device.mac}'),
      decoration: BoxDecoration(
        color: tone == null ? null : toneColor.withValues(alpha: 0.06),
        border: Border(
          bottom: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.6)),
        ),
      ),
      child: _cells(
        columns: columns,
        id: device.mac,
        marker: tone == null
            ? const SizedBox.shrink()
            : CustomTooltip(
                message: problems.first.text,
                detail: problems.length > 1
                    ? problems.skip(1).map((p) => p.text).join('. ')
                    : null,
                placement: TooltipPlacement.bottom,
                // As every other tooltip of the table: a reason such as
                // `Also used by PT-RQ25KE (192.168.100.201)` reads on one line.
                maxWidth: 340,
                child: Icon(
                  tone == EasyntIssueTone.error
                      ? Icons.error_outline
                      : Icons.warning_amber_rounded,
                  key: ValueKey('bulk-review-marker-${device.mac}'),
                  size: 16,
                  color: toneColor,
                ),
              ),
        model: _CutText(
          device.model,
          style: t.body.copyWith(color: t.secondary),
          // The MAC column is left out: its value is here, on hover.
          detail: columns.showMac ? null : formatMac(device.mac),
        ),
        ip: _IpCell(
          unit: unit,
          newIpWidth: newIpWidth,
          currentIpWidth: currentIpWidth,
        ),
        name: _NameCell(
          unit: unit,
          newNameWidth: newNameWidth,
          currentNameWidth: currentNameWidth,
        ),
        mac: _CutText(formatMac(device.mac), style: t.monoSmall),
      ),
    );
  }
}

/// The IP column: the unit's address, and with `Assign new IP addresses` on
/// `CURRENT -> NEW`, the arrow the one the Name column has. A unit whose new
/// address is the one it has shows that address alone, as an unchanged name
/// does. A new address that blocks is red, one that only warns amber.
class _IpCell extends StatelessWidget {
  const _IpCell({
    required this.unit,
    required this.newIpWidth,
    required this.currentIpWidth,
  });

  final EasyntBulkUnit unit;

  /// The width of the widest new address of the table, the same in every row.
  final double newIpWidth;

  /// The width of the widest current address among the units that move.
  final double currentIpWidth;

  static const double arrow = 14;
  static const double gap = 6;

  @override
  Widget build(BuildContext context) {
    final t = AppText.of(context);
    final cs = Theme.of(context).colorScheme;
    final current = unit.device.ipAddress ?? '';
    final next = unit.newIp;
    if (next == null || unit.keepsIp) {
      // A kept address that other found units still have is amber, as the
      // marker of its row.
      return _CutText(
        current,
        style: unit.addressIssues.isEmpty
            ? t.mono
            : t.mono.copyWith(color: AppStatusColors.of(context).warning),
      );
    }

    final problems = unit.addressIssues;
    final color = problems.isEmpty
        ? t.primary
        : problems.any((p) => p.tone == EasyntIssueTone.error)
        ? cs.error
        : AppStatusColors.of(context).warning;
    final oldStyle = t.mono.copyWith(color: t.secondary);
    final newStyle = _newIpStyle(t).copyWith(color: color);
    return LayoutBuilder(
      builder: (context, box) {
        // The new address is never cut for the current one: the column was
        // made wide enough for both, and when it could not be the current one
        // gives way, down to an ellipsis.
        final avail = math.max(0.0, box.maxWidth - arrow - 2 * gap);
        final slot = math.min(newIpWidth, avail);
        final currentSlot = math.min(currentIpWidth, avail - slot);
        final cut =
            _textWidth(context, current, oldStyle) > currentSlot ||
            _textWidth(context, next, newStyle) > slot;
        return CustomTooltip(
          message: '$current to $next',
          maxWidth: 340,
          enabled: cut,
          child: Row(
            children: [
              SizedBox(
                width: currentSlot,
                child: Text(
                  current,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: oldStyle,
                ),
              ),
              const SizedBox(width: gap),
              Icon(Icons.arrow_forward, size: arrow, color: t.tertiary),
              const SizedBox(width: gap),
              SizedBox(
                width: slot,
                child: Text(
                  next,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: newStyle,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// One line that ends in an ellipsis and says the whole text in a tooltip
/// only when it was cut.
class _CutText extends StatelessWidget {
  const _CutText(this.text, {required this.style, this.detail});

  final String text;
  final TextStyle style;

  /// A second line for the tooltip, which is then on even when the text is
  /// whole.
  final String? detail;

  @override
  Widget build(BuildContext context) {
    return _CutTip(
      message: text,
      detail: detail,
      measured: [(text, style)],
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: style,
      ),
    );
  }
}

/// `CURRENT -> NEW`, the arrow an icon; the current name alone when the unit
/// keeps its name. A refused new name is red: the row blocks.
class _NameCell extends StatelessWidget {
  const _NameCell({
    required this.unit,
    required this.newNameWidth,
    required this.currentNameWidth,
  });

  final EasyntBulkUnit unit;

  /// The width of the widest new name of the table, the same in every row.
  final double newNameWidth;

  /// The width of the widest current name among the renamed units, the same
  /// in every row (the arrow column starts after it).
  final double currentNameWidth;

  static const double _arrow = 14;
  static const double _gap = 6;
  static const double _tightGap = 3;

  @override
  Widget build(BuildContext context) {
    final t = AppText.of(context);
    final current = unit.device.name;
    if (unit.newName == null) return _CutText(current, style: t.body);

    final next = unit.newName!;
    final oldStyle = t.body.copyWith(color: t.secondary);
    final newStyle = _newNameStyle(t).copyWith(
      color: unit.nameError == null
          ? t.primary
          : Theme.of(context).colorScheme.error,
    );
    // The new name part has one width in every row, so the arrows and the new
    // names line up; only the current name gives way (ellipsis, tooltip). The
    // refused names read whole too.
    return LayoutBuilder(
      builder: (context, box) {
        // When even the whole cell barely holds the widest new name, the
        // gaps around the arrow tighten (the same in every row) so it reads
        // whole.
        final tight = newNameWidth > box.maxWidth - _arrow - 2 * _gap;
        final gap = tight ? _tightGap : _gap;
        final fixed = _arrow + 2 * gap;
        final avail = math.max(0.0, box.maxWidth - fixed);
        // The new name is never cut for the current one: it takes the widest
        // new name, and the current name gives way, down to an ellipsis.
        final slot = math.min(newNameWidth, avail);
        final room = avail - slot;
        // The current part is as wide as the widest current name, up to the
        // room left; what remains is free space at the end of the cell, so
        // the pair reads together at the start of it.
        final currentSlot = math.min(currentNameWidth, room);
        final cut =
            _textWidth(context, current, oldStyle) > currentSlot ||
            _textWidth(context, next, newStyle) > slot;
        return CustomTooltip(
          message: '$current to $next',
          maxWidth: 340,
          enabled: cut,
          child: Row(
            children: [
              SizedBox(
                width: currentSlot,
                child: Text(
                  current,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: oldStyle,
                ),
              ),
              SizedBox(width: gap),
              Icon(Icons.arrow_forward, size: _arrow, color: t.tertiary),
              SizedBox(width: gap),
              SizedBox(
                width: slot,
                child: Text(
                  next,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: newStyle,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// The new name's text style: heavier than the current name, so it reads as
/// the result.
TextStyle _newNameStyle(AppText t) =>
    t.body.copyWith(fontWeight: FontWeight.w600);

/// The new address's text style: the mono one, a little heavier than the
/// current address.
TextStyle _newIpStyle(AppText t) =>
    t.mono.copyWith(fontWeight: FontWeight.w500);

/// The widest of [texts] in [style], 0 when there are none.
double _widestText(BuildContext context, List<String> texts, TextStyle style) {
  var widest = 0.0;
  for (final text in texts) {
    widest = math.max(widest, _textWidth(context, text, style));
  }
  // A text can measure a hair under what it paints; round up.
  return widest.ceilToDouble();
}

/// One line of [text] in [style], measured with the ambient style first, as
/// the Text itself gets it: the role alone would measure the fallback font.
double _textWidth(BuildContext context, String text, TextStyle style) {
  final painter = TextPainter(
    text: TextSpan(
      text: text,
      style: DefaultTextStyle.of(context).style.merge(style),
    ),
    maxLines: 1,
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
  )..layout();
  final width = painter.width;
  painter.dispose();
  return width;
}

/// A tooltip with [message] that is on only while the texts in [measured]
/// do not fit the cell.
class _CutTip extends StatelessWidget {
  const _CutTip({
    required this.message,
    this.detail,
    required this.measured,
    required this.child,
  });

  final String message;
  final String? detail;
  final List<(String, TextStyle)> measured;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        var width = 0.0;
        for (final (text, style) in measured) {
          width += _textWidth(context, text, style);
        }
        return CustomTooltip(
          message: message,
          detail: detail,
          maxWidth: 340,
          enabled: detail != null || width > box.maxWidth,
          child: child,
        );
      },
    );
  }
}
