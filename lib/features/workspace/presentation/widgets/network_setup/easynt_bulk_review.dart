import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../../../core/theme/app_theme.dart';
import '../../../domain/easynt_bulk_rules.dart';
import '../../../domain/easynt_table.dart';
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
/// nothing.
class _Columns {
  const _Columns({
    required this.marker,
    required this.model,
    required this.ip,
    required this.mac,
    required this.pad,
    required this.markerPad,
  });

  static const regular = _Columns(
    marker: 40,
    model: 112,
    ip: 256,
    mac: 168,
    pad: 16,
    markerPad: 16,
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
  );

  final double marker;
  final double model;
  final double ip;
  final double mac;
  final double pad;
  final double markerPad;
}

/// Step 2 of the bulk Configure dialog: every selected unit with what would
/// change, nothing sent yet. A bar (count, how many are invalid, `Show only
/// problems`) over a table in its own card with a sticky header and its own
/// scroll.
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

  /// On entering with a refused name: those rows are what the table shows
  /// first. Off when nothing is refused (the switch is then disabled).
  late bool _onlyProblems = widget.check.invalidUnits.isNotEmpty;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final check = widget.check;
    final invalid = check.invalidUnits.length;
    // Nothing to filter to without a problem: the switch is there, off and
    // not clickable, so the bar keeps its shape.
    final filtering = _onlyProblems && invalid > 0;
    final units = filtering ? check.invalidUnits : check.units;
    final columns = widget.compact ? _Columns.compact : _Columns.regular;
    // One width for the new-name part of every row, from the whole list (not
    // the filtered one), so the arrows and the new names stay in straight
    // columns and nothing moves when the filter is switched.
    final newNameWidth = _widestNewName(context, [
      for (final u in check.units)
        if (u.newName != null) u.newName!,
    ], _newNameStyle(AppText.of(context)));
    // The same for the current names (of the renamed units: the others have
    // no arrow to line up), so the pair sits right after the longest one.
    final currentNameWidth = _widestNewName(context, [
      for (final u in check.units)
        if (u.newName != null) u.device.name,
    ], AppText.of(context).body.copyWith(color: AppText.of(context).secondary));
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Bar(
            check: check,
            showing: filtering ? units.length : null,
            filterOn: filtering,
            onFilter: invalid == 0
                ? null
                : (v) => setState(() => _onlyProblems = v),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: DialogCard(
              child: Column(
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
                        ),
                      ),
                    ),
                  ),
                ],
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
    final count = check.units.length;
    final invalid = check.invalidUnits.length;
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
                if (invalid > 0) ...[
                  const SizedBox(width: 10),
                  StatusPill(
                    key: const ValueKey('bulk-review-invalid'),
                    label: '$invalid invalid',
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
          Switch(
            key: const ValueKey('bulk-problems-switch'),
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
      cell('mac', mac, width: columns.mac),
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
  });

  final EasyntBulkUnit unit;
  final _Columns columns;
  final double newNameWidth;
  final double currentNameWidth;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final t = AppText.of(context);
    final warning = AppStatusColors.of(context).warning;
    final device = unit.device;
    final error = unit.nameError;
    return Container(
      key: ValueKey('bulk-review-row-${device.mac}'),
      decoration: BoxDecoration(
        color: error == null ? null : warning.withValues(alpha: 0.06),
        border: Border(
          bottom: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.6)),
        ),
      ),
      child: _cells(
        columns: columns,
        id: device.mac,
        marker: error == null
            ? const SizedBox.shrink()
            : CustomTooltip(
                message: error,
                placement: TooltipPlacement.bottom,
                child: Icon(
                  Icons.warning_amber_rounded,
                  key: ValueKey('bulk-review-marker-${device.mac}'),
                  size: 16,
                  color: warning,
                ),
              ),
        model: _CutText(
          device.model,
          style: t.body.copyWith(color: t.secondary),
        ),
        // The address stays as it is until IP assignment exists.
        ip: _CutText(device.ipAddress ?? '', style: t.mono),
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

/// One line that ends in an ellipsis and says the whole text in a tooltip
/// only when it was cut.
class _CutText extends StatelessWidget {
  const _CutText(this.text, {required this.style});

  final String text;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    return _CutTip(
      message: text,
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
/// keeps its name. A refused new name is in the warning colour.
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
          : AppStatusColors.of(context).warning,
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

/// The widest of [names] in [style], 0 when there are none.
double _widestNewName(
  BuildContext context,
  List<String> names,
  TextStyle style,
) {
  var widest = 0.0;
  for (final name in names) {
    widest = math.max(widest, _textWidth(context, name, style));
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
    required this.measured,
    required this.child,
  });

  final String message;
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
          maxWidth: 340,
          enabled: width > box.maxWidth,
          child: child,
        );
      },
    );
  }
}
