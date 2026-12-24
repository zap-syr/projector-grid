import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../../core/theme/app_theme.dart';
import '../../../../domain/free_grid_editing.dart';
import '../../../../domain/free_grid_size.dart';
import '../../../../domain/free_grid_view.dart';
import '../../../../domain/warp_codec.dart';
import '../../../../domain/warp_control_grid.dart';
import '../../../../domain/warp_session_state.dart';
import '../../../providers/app_settings_provider.dart';
import '../../../providers/free_grid_edit_provider.dart';
import '../../common/app_switch.dart';
import '../../common/dialog_parts.dart';
import '../../common/focus_clear_of_fade.dart';
import '../../common/focus_ring.dart';
import '../../common/ring_focus.dart';
import '../../common/segmented_tabs.dart';
import '../../common/skeleton.dart';
import '../../custom_tooltip.dart';
import '../../sleek_stepper_input.dart';
import 'free_grid_canvas_card.dart';
import 'free_grid_memory_menu.dart';
import 'free_grid_parts.dart';

/// The key of the Free grid's controls card, for tests.
const freeGridControlsCardKey = ValueKey('free-grid-controls-card');

/// What the "On the projector" group holds. The grid overlay is sent to the
/// projector; the cursor and the live preview only keep their state until
/// there are points to follow and drags to preview. The cursor, the live
/// preview and the overlay colour are remembered in the app settings; the
/// overlay switch is not.
class FreeGridProjectorSettings {
  const FreeGridProjectorSettings({
    this.cursorOn = true,
    this.gridOverlayOn = false,
    this.overlayRgb = AppSettings.defaultFreeGridOverlayRgb,
    this.livePreview = true,
  });

  final bool cursorOn;

  /// Off at the start: opening the dialog must not change the picture.
  final bool gridOverlayOn;
  final int overlayRgb;
  final bool livePreview;

  FreeGridProjectorSettings copyWith({
    bool? cursorOn,
    bool? gridOverlayOn,
    int? overlayRgb,
    bool? livePreview,
  }) => FreeGridProjectorSettings(
    cursorOn: cursorOn ?? this.cursorOn,
    gridOverlayOn: gridOverlayOn ?? this.gridOverlayOn,
    overlayRgb: overlayRgb ?? this.overlayRgb,
    livePreview: livePreview ?? this.livePreview,
  );
}

/// The Free grid's right card, 296 px wide: Memory, Grid, Selected points
/// and On the projector. Groups that cannot act yet are present and
/// disabled, so the layout is final.
class FreeGridControlsCard extends StatelessWidget {
  /// The dialog is leaving the mode: the controls look as they are and do
  /// nothing, like while the session reads or writes.
  final bool locked;

  const FreeGridControlsCard({
    super.key,
    this.locked = false,
    required this.nodeId,
    required this.compact,
    required this.unstored,
    required this.session,
    required this.settings,
    required this.onSelectMemory,
    required this.onReload,
    required this.onRestoreBackup,
    required this.onDiscardChanges,
    required this.onReset,
    required this.onCursor,
    required this.onGridOverlay,
    required this.onOverlayColor,
    required this.onLivePreview,
  });

  /// The projector whose edit state the Selected points group shows.
  final String nodeId;

  /// The canvas card is compact: the selection's count is in this card.
  final bool compact;

  /// The memory on screen has edits that are not stored: its tab has a dot.
  final bool unstored;
  final WarpSessionState session;
  final FreeGridProjectorSettings settings;
  final ValueChanged<WarpSlot> onSelectMemory;
  final VoidCallback onReload;
  final VoidCallback onRestoreBackup;
  final VoidCallback? onDiscardChanges;
  final VoidCallback onReset;
  final ValueChanged<bool> onCursor;
  final ValueChanged<bool> onGridOverlay;
  final ValueChanged<int> onOverlayColor;
  final ValueChanged<bool> onLivePreview;

  bool get _reading =>
      session.phase == WarpSessionPhase.detecting ||
      session.phase == WarpSessionPhase.loading;

  @override
  Widget build(BuildContext context) {
    final divider = Divider(
      height: 1,
      thickness: 1,
      color: Theme.of(context).colorScheme.outlineVariant
          .withValues(alpha: 0.6),
    );
    final List<Widget> groups = _reading
        ? const [
            _SkeletonGroup(title: 'Memory', rows: 1, headerHeight: 28),
            _SkeletonGroup(title: 'Grid', rows: 1),
            _SkeletonGroup(title: 'Selected points', rows: 2),
            _SkeletonGroup(title: 'On the projector', rows: 4),
          ]
        : [
            _MemoryGroup(
              locked: locked,
              unstored: unstored,
              session: session,
              onSelectMemory: onSelectMemory,
              onReload: onReload,
              onRestoreBackup: onRestoreBackup,
              onDiscardChanges: onDiscardChanges,
              onReset: onReset,
            ),
            _GridGroup(nodeId: nodeId, session: session, locked: locked),
            _SelectedGroup(
              nodeId: nodeId,
              session: session,
              compact: compact,
              locked: locked,
            ),
            _ProjectorGroup(
              locked: locked,
              session: session,
              settings: settings,
              onCursor: onCursor,
              onGridOverlay: onGridOverlay,
              onOverlayColor: onOverlayColor,
              onLivePreview: onLivePreview,
            ),
          ];
    return DialogCard(
      key: freeGridControlsCardKey,
      child: DialogScrollBody(
        padding: const EdgeInsets.fromLTRB(14, 2, 14, 2),
        // A row that takes keyboard focus must not end under the fade or
        // with its ring clipped by the viewport.
        child: FocusClearOfFade(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (i, g) in groups.indexed) ...[
                if (i > 0) divider,
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: g,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ shared

/// A group's header line: [title] left, [caption] and [trailing] right, at
/// least 24 px high.
class _GroupHeader extends StatelessWidget {
  const _GroupHeader({
    required this.title,
    this.caption,
    this.trailing,
    this.minHeight = 24,
  });

  final String title;
  final Widget? caption;
  final Widget? trailing;

  /// 28 for the header that holds the 28 px menu button, so the same header
  /// has the same height while its card is a skeleton.
  final double minHeight;

  @override
  Widget build(BuildContext context) {
    final t = AppText.of(context);
    return ConstrainedBox(
      constraints: BoxConstraints(minHeight: minHeight),
      child: Row(
        children: [
          Text(title, maxLines: 1, style: t.label),
          const SizedBox(width: 8),
          Expanded(
            child: Align(
              alignment: Alignment.centerRight,
              child: DefaultTextStyle.merge(
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: t.caption,
                child: caption ?? const SizedBox.shrink(),
              ),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

class _Group extends StatelessWidget {
  const _Group({required this.header, required this.rows});

  final Widget header;
  final List<Widget> rows;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 4,
    children: [header, ...rows],
  );
}

/// A 32 px row.
class _Row extends StatelessWidget {
  const _Row({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) =>
      SizedBox(height: 32, child: Row(spacing: 6, children: children));
}

/// `H`, `V`, `X`, `Y`: the 12 px letter before a field.
class _FieldLetter extends StatelessWidget {
  const _FieldLetter(this.letter);

  final String letter;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 12,
    child: Text(
      letter,
      textAlign: TextAlign.center,
      style: AppText.of(context).caption.copyWith(fontWeight: FontWeight.w600),
    ),
  );
}

/// A field that cannot be used yet: shown dimmed and out of reach.
class _Disabled extends StatelessWidget {
  const _Disabled({required this.child, this.enabled = false});

  final Widget child;

  /// False dims the child and takes the pointer; the widget tree is the same
  /// either way, so a field keeps its state when it comes back.
  final bool enabled;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    ignoring: !enabled,
    child: Opacity(opacity: enabled ? 1 : 0.38, child: child),
  );
}

class _SkeletonGroup extends StatelessWidget {
  const _SkeletonGroup({
    required this.title,
    required this.rows,
    this.headerHeight = 24,
  });

  final String title;
  final int rows;
  final double headerHeight;

  @override
  Widget build(BuildContext context) {
    return _Group(
      header: _GroupHeader(title: title, minHeight: headerHeight),
      rows: [
        SkeletonPulse(
          child: Column(
            spacing: 4,
            children: [
              for (var i = 0; i < rows; i++)
                const Skeleton(height: 32, radius: 8),
            ],
          ),
        ),
      ],
    );
  }
}

// ------------------------------------------------------------------ memory

class _MemoryGroup extends StatelessWidget {
  const _MemoryGroup({
    required this.locked,
    required this.unstored,
    required this.session,
    required this.onSelectMemory,
    required this.onReload,
    required this.onRestoreBackup,
    required this.onDiscardChanges,
    required this.onReset,
  });

  final bool locked;
  final bool unstored;
  final WarpSessionState session;
  final ValueChanged<WarpSlot> onSelectMemory;
  final VoidCallback onReload;
  final VoidCallback onRestoreBackup;
  final VoidCallback? onDiscardChanges;
  final VoidCallback onReset;

  @override
  Widget build(BuildContext context) {
    final label = freeGridSlotLabel(session.slot);
    final usable = !session.busy && !locked;
    final stored = session.storedAt;
    final String? caption = session.table == null
        ? null
        : stored != null
        ? 'Stored ${freeGridTimeLabel(stored)}'
        // A model that keeps no time: only the table tells.
        : session.holdsTable && !session.caps!.keepsStoredValues
        ? 'Stored'
        : 'Not stored yet';
    // After a read that failed no memory is on screen: no tab is selected, so
    // a click on any of them (the same memory too) switches the projector and
    // reads it.
    final nothingShown =
        session.phase == WarpSessionPhase.failed && session.table == null;
    return _Group(
      header: _GroupHeader(
        title: 'Memory',
        minHeight: 28,
        caption: caption == null ? null : Text(caption),
        trailing: Padding(
          padding: const EdgeInsets.only(left: 8),
          child: FreeGridMemoryMenu(
            slotLabel: label,
            // Every entry writes to a memory that has been read.
            enabled: usable && session.table != null,
            backupTakenAt: session.backupTakenAt,
            onRestoreBackup: onRestoreBackup,
            onDiscardChanges: onDiscardChanges,
            onReset: onReset,
          ),
        ),
      ),
      rows: [
        _Row(
          children: [
            Expanded(
              child: SegmentedTabs<WarpSlot?>(
                key: const ValueKey('free-grid-memory-tabs'),
                dense: true,
                enabled: usable,
                selected: nothingShown ? null : session.slot,
                onChanged: (slot) => onSelectMemory(slot!),
                tabs: [
                  for (final slot in const [
                    WarpSlot.pc1,
                    WarpSlot.pc2,
                    WarpSlot.pc3,
                  ])
                    SegmentedTab<WarpSlot?>(
                      value: slot,
                      label: freeGridSlotLabel(slot),
                      // Edits that are not stored are the shown memory's.
                      marker: unstored && slot == session.slot,
                    ),
                ],
              ),
            ),
            FreeGridIconButton(
              key: const ValueKey('free-grid-reload'),
              icon: FreeGridIcons.reload,
              tooltip: 'Reload $label from the projector',
              onPressed: usable ? onReload : null,
              placement: TooltipPlacement.top,
            ),
          ],
        ),
      ],
    );
  }
}

// -------------------------------------------------------------------- grid

class _GridGroup extends ConsumerWidget {
  const _GridGroup({
    required this.nodeId,
    required this.session,
    required this.locked,
  });

  final String nodeId;
  final WarpSessionState session;
  final bool locked;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final grid = ref.watch(freeGridEditProvider(nodeId)).current;
    final notifier = ref.read(freeGridEditProvider(nodeId).notifier);
    // The size of the grid on screen (a resize shows before it is stored):
    // nothing while no memory is on screen, and none for a memory that has no
    // control grid.
    final enabled = grid != null && !session.busy && !locked;
    final columns = grid?.columns ?? session.gridCounts.columns;
    final rows = grid?.rows ?? session.gridCounts.rows;
    final shown = grid != null;
    int? typed(String text) => int.tryParse(text.trim());
    final half = halvedFreeGridSize(columns, rows);
    final twice = doubledFreeGridSize(columns, rows);
    return _Group(
      header: const _GroupHeader(
        title: 'Grid',
        caption: Text('Resizing straightens curved edges'),
      ),
      rows: [
        _Row(
          children: [
            const _FieldLetter('H'),
            _Disabled(
              enabled: enabled,
              child: SleekStepperInput(
                key: const ValueKey('free-grid-columns'),
                width: 60,
                enabled: enabled,
                initialValue: shown ? '$columns' : '',
                min: freeGridMinPoints.toDouble(),
                max: warpGridMaxColumns.toDouble(),
                onValueChanged: (text) {
                  final v = typed(text);
                  if (v != null && v != columns) {
                    notifier.resize(columns: v, rows: rows);
                  }
                },
              ),
            ),
            const _FieldLetter('V'),
            _Disabled(
              enabled: enabled,
              child: SleekStepperInput(
                key: const ValueKey('free-grid-rows'),
                width: 60,
                enabled: enabled,
                initialValue: shown ? '$rows' : '',
                min: freeGridMinPoints.toDouble(),
                max: warpGridMaxRows.toDouble(),
                onValueChanged: (text) {
                  final v = typed(text);
                  if (v != null && v != rows) {
                    notifier.resize(columns: columns, rows: v);
                  }
                },
              ),
            ),
            const Spacer(),
            _TonalButton(
              key: const ValueKey('free-grid-half'),
              label: '1/2',
              onPressed:
                  enabled && (half.columns != columns || half.rows != rows)
                  ? notifier.halveSize
                  : null,
            ),
            _TonalButton(
              key: const ValueKey('free-grid-double'),
              label: '2x',
              onPressed:
                  enabled && (twice.columns != columns || twice.rows != rows)
                  ? notifier.doubleSize
                  : null,
            ),
          ],
        ),
      ],
    );
  }
}

/// A 32 px rounded tonal button; disabled when the grid cannot be resized
/// that way.
class _TonalButton extends StatelessWidget {
  const _TonalButton({super.key, required this.label, required this.onPressed});

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => RingFocus(
    // The theme's compact density takes 8 px off the 32: the face is 24 px.
    radius: 12,
    child: FilledButton.tonal(
      onPressed: onPressed,
      style: RingFocus.style(
        FilledButton.styleFrom(
          minimumSize: const Size(0, 32),
          padding: const EdgeInsets.symmetric(horizontal: 12),
        ),
      ),
      child: Text(label),
    ),
  );
}

// ---------------------------------------------------------------- selected

class _SelectedGroup extends ConsumerWidget {
  const _SelectedGroup({
    required this.nodeId,
    required this.session,
    required this.compact,
    required this.locked,
  });

  final String nodeId;
  final WarpSessionState session;

  /// A compact canvas moves the count here.
  final bool compact;
  final bool locked;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final edit = ref.watch(freeGridEditProvider(nodeId));
    final notifier = ref.read(freeGridEditProvider(nodeId).notifier);
    final grid = edit.current;
    final points = edit.selection.points;
    // Fields work on a selection of a memory that can be edited, while
    // nothing reads, writes or leaves. Otherwise they stay, empty or as they
    // were, and out of reach.
    final enabled =
        grid != null && !session.busy && !locked && points.isNotEmpty;
    FreeGridFieldValue valueOf(FreeGridField f) => grid == null
        ? const FreeGridFieldValue.none()
        : freeGridFieldValue(grid, points, f);
    return _Group(
      header: _GroupHeader(
        title: 'Selected points',
        caption: Text(
          // A compact canvas has no pill: while a rubber band runs, the count
          // of what it holds is here.
          compact && edit.rubberCount != null
              ? '${edit.rubberCount} in the area'
              : grid == null
              ? 'none'
              : freeGridSelectionCaption(grid, points, compact: compact),
        ),
      ),
      rows: [
        for (final (label, fx, fy) in [
          ('Position', FreeGridField.positionX, FreeGridField.positionY),
          ('Offset', FreeGridField.offsetX, FreeGridField.offsetY),
        ])
          _PositionRow(
            label: label,
            enabled: enabled,
            x: valueOf(fx),
            y: valueOf(fy),
            onX: (v) => notifier.applyField(fx, v),
            onY: (v) => notifier.applyField(fy, v),
          ),
      ],
    );
  }
}

/// `Position X [ ] Y [ ]`: empty and dimmed with no selection, `Mixed` where
/// the selected points differ.
class _PositionRow extends StatelessWidget {
  const _PositionRow({
    required this.label,
    required this.enabled,
    required this.x,
    required this.y,
    required this.onX,
    required this.onY,
  });

  final String label;
  final bool enabled;
  final FreeGridFieldValue x;
  final FreeGridFieldValue y;
  final ValueChanged<int> onX;
  final ValueChanged<int> onY;

  Widget _field(
    String key,
    FreeGridFieldValue v,
    ValueChanged<int> onChanged,
  ) => CustomTooltip(
    message: 'The points differ. A value typed here goes to all of them.',
    placement: TooltipPlacement.top,
    enabled: v.mixed,
    child: SleekStepperInput(
      key: ValueKey(key),
      enabled: enabled,
      initialValue: v.value == null ? '' : '${v.value}',
      hintText: v.mixed ? 'Mixed' : null,
      textAlign: TextAlign.end,
      revertOnEscape: true,
      min: -99999,
      max: 99999,
      // Text that is not a whole number comes back as the value shown
      // (or nothing for Mixed): nothing to apply. So is the value shown
      // itself: the field shows whole px, and focusing it must not move
      // a point that sits between two.
      onValueChanged: (text) {
        final value = int.tryParse(text.trim());
        if (value != null && value != v.value) onChanged(value);
      },
    ),
  );

  @override
  Widget build(BuildContext context) {
    final t = AppText.of(context);
    final id = label.toLowerCase();
    return Opacity(
      opacity: enabled ? 1 : 0.38,
      child: IgnorePointer(
        ignoring: !enabled,
        child: _Row(
          children: [
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: t.body.copyWith(color: t.secondary),
              ),
            ),
            const _FieldLetter('X'),
            _field('free-grid-field-$id-x', x, onX),
            const _FieldLetter('Y'),
            _field('free-grid-field-$id-y', y, onY),
          ],
        ),
      ),
    );
  }
}

// ------------------------------------------------------------ on projector

class _ProjectorGroup extends StatelessWidget {
  const _ProjectorGroup({
    required this.locked,
    required this.session,
    required this.settings,
    required this.onCursor,
    required this.onGridOverlay,
    required this.onOverlayColor,
    required this.onLivePreview,
  });

  final bool locked;
  final WarpSessionState session;
  final FreeGridProjectorSettings settings;
  final ValueChanged<bool> onCursor;
  final ValueChanged<bool> onGridOverlay;
  final ValueChanged<int> onOverlayColor;
  final ValueChanged<bool> onLivePreview;

  @override
  Widget build(BuildContext context) {
    // The projector can only be told something while a memory is loaded and
    // no transfer runs.
    final usable = session.table != null && !session.busy && !locked;
    // A memory that no grid describes has nothing to lay over the picture
    // before the operator agreed to edit the closest one. An overlay that
    // could not be taken off can still be turned off.
    final hasOverlay =
        session.readOnlyReason != WarpReadOnlyReason.closestGrid ||
        settings.gridOverlayOn;
    // Without a live preview the switch is off, the setting stays what it is.
    final hasPreview = session.livePreviewAvailable;
    return _Group(
      header: const _GroupHeader(title: 'On the projector'),
      rows: [
        _SwitchRow(
          switchKey: const ValueKey('free-grid-switch-cursor'),
          label: 'Cursor on the selected point',
          value: settings.cursorOn,
          onChanged: usable ? onCursor : null,
        ),
        // 40 px from the row above: the focus ring of this switch reaches 4
        // px past its track and must leave air over the one above.
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: _SwitchRow(
            switchKey: const ValueKey('free-grid-switch-overlay'),
            label: 'Grid overlay',
            value: settings.gridOverlayOn,
            onChanged: usable && hasOverlay ? onGridOverlay : null,
          ),
        ),
        _ColorRow(
          rgb: settings.overlayRgb,
          dimmed: !settings.gridOverlayOn,
          onChanged: usable ? onOverlayColor : null,
        ),
        _SwitchRow(
          switchKey: const ValueKey('free-grid-switch-live'),
          label: hasPreview
              ? 'Live preview while dragging'
              : 'No live preview on this model',
          value: hasPreview && settings.livePreview,
          onChanged: usable && hasPreview ? onLivePreview : null,
        ),
      ],
    );
  }
}

class _SwitchRow extends StatelessWidget {
  const _SwitchRow({
    required this.switchKey,
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final Key switchKey;
  final String label;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final t = AppText.of(context);
    return _Row(
      children: [
        Expanded(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: t.body.copyWith(
              color: onChanged == null ? t.disabled : t.secondary,
            ),
          ),
        ),
        AppSwitch(switchKey: switchKey, value: value, onChanged: onChanged),
      ],
    );
  }
}

/// The overlay colour: seven swatches, always shown, dimmed while the
/// overlay is off.
///
/// One focus stop that works as a radio group: the arrow keys move the choice
/// (and send it), and the chosen swatch's ring takes the primary colour while
/// the keyboard has the row.
class _ColorRow extends StatefulWidget {
  const _ColorRow({
    required this.rgb,
    required this.dimmed,
    required this.onChanged,
  });

  final int rgb;
  final bool dimmed;
  final ValueChanged<int>? onChanged;

  @override
  State<_ColorRow> createState() => _ColorRowState();
}

class _ColorRowState extends State<_ColorRow> {
  final _focus = FocusNode(debugLabel: 'overlay color');
  bool _focused = false;

  /// The chosen color as the keys left it: two key presses before the next
  /// frame must add up.
  late int _rgb = widget.rgb;

  @override
  void didUpdateWidget(_ColorRow old) {
    super.didUpdateWidget(old);
    _rgb = widget.rgb;
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final onChanged = widget.onChanged;
    if (event is KeyUpEvent || onChanged == null) return KeyEventResult.ignored;
    final key = event.logicalKey;
    final step =
        key == LogicalKeyboardKey.arrowLeft || key == LogicalKeyboardKey.arrowUp
        ? -1
        : key == LogicalKeyboardKey.arrowRight ||
              key == LogicalKeyboardKey.arrowDown
        ? 1
        : 0;
    if (step == 0) return KeyEventResult.ignored;
    final at = freeGridOverlayColors.indexWhere((c) => c.rgb == _rgb);
    final next = (at + step).clamp(0, freeGridOverlayColors.length - 1);
    if (next != at) {
      _rgb = freeGridOverlayColors[next].rgb;
      onChanged(_rgb);
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      focusNode: _focus,
      canRequestFocus: widget.onChanged != null,
      onKeyEvent: _onKey,
      onFocusChange: (focused) => setState(() => _focused = focused),
      child: _ColorRowView(
        rgb: widget.rgb,
        dimmed: widget.dimmed,
        focused: _focused,
        onChanged: widget.onChanged,
      ),
    );
  }
}

class _ColorRowView extends StatelessWidget {
  const _ColorRowView({
    required this.rgb,
    required this.dimmed,
    required this.focused,
    required this.onChanged,
  });

  final int rgb;
  final bool dimmed;
  final bool focused;
  final ValueChanged<int>? onChanged;

  @override
  Widget build(BuildContext context) {
    final t = AppText.of(context);
    final cs = Theme.of(context).colorScheme;
    final enabled = onChanged != null;
    final opacity = dimmed || !enabled ? 0.38 : 1.0;
    return _Row(
      children: [
        // The dimming sits on the label and on the swatches, not on the
        // row: the focus ring stays at full strength.
        SizedBox(
          width: 54,
          child: Opacity(
            opacity: opacity,
            child: Text('Color', style: t.body.copyWith(color: t.secondary)),
          ),
        ),
        // The focus ring goes around the strip, a gap past the chosen
        // swatch's own ring (4 px out); the swatches stay where they are.
        FocusRing(
          focused: focused,
          radius: 8,
          outside: true,
          distance: 5,
          child: Opacity(
            opacity: opacity,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 6,
              children: [
                for (final c in freeGridOverlayColors)
                  CustomTooltip(
                    message: c.name,
                    child: Semantics(
                      button: true,
                      selected: c.rgb == rgb,
                      label: c.name,
                      child: GestureDetector(
                        key: ValueKey('free-grid-swatch-${c.name}'),
                        behavior: HitTestBehavior.opaque,
                        // The chosen colour does nothing when tapped again.
                        onTap: enabled && c.rgb != rgb
                            ? () => onChanged!(c.rgb)
                            : null,
                        child: Container(
                          width: 22,
                          height: 22,
                          decoration: BoxDecoration(
                            color: c.color,
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: cs.outline),
                            // A 2 px ring and, over it, a 2 px gap in the card
                            // colour: the last shadow is the top one, so the
                            // ring goes first.
                            boxShadow: c.rgb == rgb
                                ? [
                                    BoxShadow(
                                      color: t.primary,
                                      spreadRadius: 4,
                                    ),
                                    BoxShadow(
                                      color: DialogSurfaces.of(context).card,
                                      spreadRadius: 2,
                                    ),
                                  ]
                                : null,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
