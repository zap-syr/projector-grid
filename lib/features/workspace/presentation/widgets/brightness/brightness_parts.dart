import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../core/theme/app_theme.dart';
import '../../../domain/multi_brightness.dart';
import '../../../domain/operating_mode.dart';
import '../common/dialog_parts.dart';
import '../common/focus_clear_of_fade.dart';
import '../common/focus_ring.dart';
import '../common/lock_pill.dart';
import '../common/mode_tile.dart';
import '../common/release_slider.dart';
import '../common/skeleton.dart';
import '../common/slider_tracks.dart';
import '../common/step_buttons.dart';

/// The cards Brightness Control is made of, shared by the dialog for one
/// projector and the one for several (`multi_brightness_dialog.dart`).

extension OperatingModeIcon on OperatingMode {
  IconData get icon => switch (this) {
    OperatingMode.normal => Icons.wb_sunny_outlined,
    OperatingMode.eco => Icons.eco_outlined,
    OperatingMode.quiet => Icons.bedtime_outlined,
    OperatingMode.user1 ||
    OperatingMode.user2 ||
    OperatingMode.user3 => Icons.person_outline,
  };
}

/// Shared by the slider and the scale under it, which places `Max` by it.
const double _trackHeight = 6;

/// How far the Mixed slider's focus ring stands out from the track box on the
/// left and the right.
const double _ringOutset = 4;

/// Between a slider and the scale row under it.
const double _scaleGap = 6;

/// The Mixed band is `primary` blended onto the card by this much: an opaque
/// even tone over the track and the card, stronger in light where the track is
/// paler.
const double _bandBlendDark = 0.40;
const double _bandBlendLight = 0.50;

class BrightnessCard extends StatelessWidget {
  const BrightnessCard({super.key, required this.child, this.muted = false});

  final Widget child;
  final bool muted;

  @override
  Widget build(BuildContext context) => DialogCard(
    muted: muted,
    padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
    child: child,
  );
}

class BrightnessCardHeading extends StatelessWidget {
  const BrightnessCardHeading({
    super.key,
    required this.title,
    required this.subtitle,
    this.muted = false,
  });

  final String title;

  /// Null while loading: a skeleton line in its place.
  final String? subtitle;
  final bool muted;

  @override
  Widget build(BuildContext context) {
    final t = AppText.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: muted ? t.cardTitle.copyWith(color: t.secondary) : t.cardTitle,
        ),
        if (subtitle == null)
          TextLineSkeleton(style: t.description)
        else
          Text(
            subtitle!,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: t.description,
          ),
      ],
    );
  }
}

/// The Operating mode card. [selected] is null while loading and while
/// several projectors are in different modes ([partial] then holds how many
/// are in each).
class OperatingModeCard extends StatelessWidget {
  const OperatingModeCard({
    super.key,
    required this.selected,
    required this.onSelected,
    required this.subtitle,
    this.loading = false,
    this.partial = const {},
    this.tooltipOf,
  });

  final OperatingMode? selected;

  /// Null builds every tile disabled (no projector can be set).
  final ValueChanged<OperatingMode>? onSelected;

  /// Null shows a skeleton line (the multi dialog: it may read `Mixed modes`
  /// once the reads are in).
  final String? subtitle;
  final bool loading;

  /// Projectors per mode while they differ: those tiles get the dashed
  /// outline and the count.
  final Map<OperatingMode, int> partial;

  /// The tooltip of a tile, null for none.
  final String? Function(OperatingMode mode)? tooltipOf;

  static const double _tileHeight = 60;

  @override
  Widget build(BuildContext context) {
    return BrightnessCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          BrightnessCardHeading(title: 'Operating mode', subtitle: subtitle),
          if (loading)
            SkeletonPulse(
              child: Row(
                children: [
                  for (final m in OperatingMode.values) ...[
                    if (m != OperatingMode.normal)
                      SizedBox(width: m == OperatingMode.user1 ? 14 : 8),
                    const Expanded(
                      child: Skeleton(height: _tileHeight, radius: 10),
                    ),
                  ],
                ],
              ),
            )
          else
            ModeTileRow<OperatingMode>(
              height: _tileHeight,
              selected: selected,
              onSelected: onSelected,
              tiles: [
                for (final m in OperatingMode.values)
                  ModeTileData(
                    value: m,
                    icon: m.icon,
                    label: m.label,
                    gapBefore: m == OperatingMode.user1,
                    tooltip: tooltipOf?.call(m),
                    partialCount: partial.length > 1 ? partial[m] : null,
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

/// A Light output or Max light output card.
///
/// Tracks its own value locally while being dragged so a drag rebuilds only
/// this card (big value + slider) instead of the whole dialog. The
/// authoritative value still lives in the parent and is committed back via
/// [onCommit] once the drag ends; [didUpdateWidget] re-syncs the local value
/// whenever the parent's changes externally (e.g. mode switch, - / +, or the
/// other slider clamping this one) - but only while not actively being
/// dragged, so it never fights an in-progress gesture.
///
/// For several projectors [mixed] says their values differ: the value slot
/// reads `Mixed` over the range, the track shows the spread and no thumb
/// until the user presses it, and - / + report [onShift] (every projector
/// moves from its own value) instead of a new value.
class PercentSlider extends StatefulWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final double value;

  /// A stop below 100% the thumb can't pass (Light output in a User mode):
  /// the track above it is hatched.
  final double? cap;

  /// Outside User modes Max light output stays in place but can't be used.
  final bool locked;
  final bool loading;

  /// Slider released: send now.
  final ValueChanged<double> onCommit;

  /// - / + pressed: the new value, for the parent to debounce. Null where
  /// [onShift] does it.
  final ValueChanged<double>? onStep;

  /// Several projectors: their values differ. Null when they are equal or
  /// there is one.
  final LevelSpread? mixed;

  /// Several projectors: - / + pressed, by how many tenths (negative for -).
  /// When set it is used instead of [onStep].
  final ValueChanged<int>? onShift;

  /// Whether - / + can still move something; derived from [value] when null.
  final bool? canDecrease;
  final bool? canIncrease;
  final String decreaseTooltip;
  final String increaseTooltip;

  /// A fixed width for the value, so `85.0%`, `Mixed` and its range keep the
  /// same slot. Null sizes it by the widest value, as for one projector.
  final double? valueSlotWidth;

  /// Names the value slot, for tests of its size.
  final Key? valueSlotKey;

  /// The pill of a locked card.
  final String lockLabel;

  const PercentSlider({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onCommit,
    this.onStep,
    this.cap,
    this.locked = false,
    this.loading = false,
    this.mixed,
    this.onShift,
    this.canDecrease,
    this.canIncrease,
    this.decreaseTooltip = 'Decrease by 0.1%',
    this.increaseTooltip = 'Increase by 0.1%',
    this.valueSlotWidth,
    this.valueSlotKey,
    this.lockLabel = 'User modes',
  });

  @override
  State<PercentSlider> createState() => _PercentSliderState();
}

class _PercentSliderState extends State<PercentSlider> {
  late double _value = _clamp(widget.value);
  bool _dragging = false;

  // The slider's focus, for the ring of a Mixed slider: it has no thumb to
  // show where the keys act.
  late final _focus = FocusNode(onKeyEvent: _onKey);

  /// Keys on a Mixed slider act as - / +: each projector moves from its own
  /// value. The slider's own key handling would send the one value the hidden
  /// thumb sits at (the lowest) to all of them. The page and end keys do
  /// nothing there; a pointer press or drag still sets one value.
  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (widget.mixed == null || _dragging || widget.onShift == null) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    final up =
        key == LogicalKeyboardKey.arrowRight ||
        key == LogicalKeyboardKey.arrowUp;
    final down =
        key == LogicalKeyboardKey.arrowLeft ||
        key == LogicalKeyboardKey.arrowDown;
    final jump =
        key == LogicalKeyboardKey.pageUp ||
        key == LogicalKeyboardKey.pageDown ||
        key == LogicalKeyboardKey.home ||
        key == LogicalKeyboardKey.end;
    if (!up && !down && !jump) return KeyEventResult.ignored;
    if (event is KeyUpEvent) return KeyEventResult.handled;
    final locked = widget.locked || widget.loading;
    if (locked) return KeyEventResult.handled;
    if (up && (widget.canIncrease ?? true)) _step(1);
    if (down && (widget.canDecrease ?? true)) _step(-1);
    return KeyEventResult.handled;
  }

  double get _upper => widget.cap ?? lightMaxPercent;

  @override
  void initState() {
    super.initState();
    _focus.addListener(_refresh);
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  double _clamp(double v) =>
      snapPercent(v).clamp(lightMinPercent, widget.cap ?? lightMaxPercent);

  @override
  void didUpdateWidget(covariant PercentSlider old) {
    super.didUpdateWidget(old);
    if (!_dragging) _value = _clamp(widget.value);
  }

  // Kept locally too: a held button's ticks can come faster than the parent
  // rebuilds, and each must step from the last one, not the last frame.
  void _step(int steps) {
    final shift = widget.onShift;
    if (shift != null) {
      shift(steps);
      return;
    }
    _value = _clamp(_value + steps * lightStepPercent);
    widget.onStep?.call(_value);
  }

  @override
  Widget build(BuildContext context) {
    final t = AppText.of(context);
    final loading = widget.loading;
    final locked = widget.locked && !loading;
    final enabled = !loading && !locked;
    final value = _clamp(_value);
    final cap = widget.cap;
    final capFraction = cap == null || cap >= lightMaxPercent
        ? null
        : (cap - lightMinPercent) / (lightMaxPercent - lightMinPercent);
    // Mixed until the user presses the track: then it is one value, shown
    // as for a single projector.
    final spread = _dragging ? null : widget.mixed;
    // What the Mixed band is blended onto: the fill of the card the slider
    // sits on (a locked card has the darker one).
    final surfaces = DialogSurfaces.of(context);
    final card = locked ? surfaces.editor : surfaces.card;
    final lightTheme = Theme.of(context).brightness == Brightness.light;

    final iconTile = DialogIconTile(widget.icon, muted: locked);

    Widget valueText(String digits) => Text.rich(
      TextSpan(
        text: digits,
        children: [
          TextSpan(
            text: '%',
            style: t.cardTitle.copyWith(
              fontWeight: FontWeight.w400,
              color: t.secondary,
            ),
          ),
        ],
      ),
      style: t.value.copyWith(height: 32 / 26),
    );

    final slot = widget.valueSlotWidth;
    final Widget valueSlot = spread != null
        ? Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text('Mixed', style: t.cardTitle, maxLines: 1),
              Text(
                spread.rangeText,
                maxLines: 1,
                style: t.caption.copyWith(
                  fontWeight: FontWeight.w600,
                  color: t.secondary,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          )
        : valueText(value.toStringAsFixed(1));

    final Widget trailing = loading
        ? slot == null
              ? const SkeletonPulse(
                  child: Skeleton(width: 56, height: 26, radius: 8),
                )
              : SizedBox(
                  width: slot,
                  height: 38,
                  child: const Align(
                    alignment: Alignment.centerRight,
                    child: SkeletonPulse(
                      child: Skeleton(width: 56, height: 26, radius: 8),
                    ),
                  ),
                )
        : locked
        ? LockPill(widget.lockLabel)
        : slot != null
        // The slot keeps one width and height for a value, `Mixed` and its
        // range, so the heading beside it never reflows.
        ? SizedBox(
            key: widget.valueSlotKey,
            width: slot,
            height: 38,
            child: Align(alignment: Alignment.centerRight, child: valueSlot),
          )
        // Sized by an invisible widest value, so the heading beside it
        // doesn't reflow as the value goes from 9.9% to 10.0% or 100.0%.
        : Stack(
            alignment: Alignment.centerRight,
            children: [
              Opacity(opacity: 0, child: valueText('100.0')),
              valueText(value.toStringAsFixed(1)),
            ],
          );

    final canDown = widget.canDecrease ?? value > lightMinPercent;
    final canUp = widget.canIncrease ?? value < _upper;

    final sliderRow = SizedBox(
      height: 32,
      child: loading
          ? const SkeletonPulse(
              child: Row(
                spacing: 12,
                children: [
                  Skeleton(width: 32, height: 32, radius: 16),
                  Expanded(child: Skeleton(height: 6, radius: 3)),
                  Skeleton(width: 32, height: 32, radius: 16),
                ],
              ),
            )
          : Row(
              spacing: 12,
              children: [
                StepButton.minus(
                  tooltip: widget.decreaseTooltip,
                  onStep: enabled && canDown ? (steps) => _step(-steps) : null,
                ),
                Expanded(
                  // The ring around the track area, for keyboard focus on a
                  // Mixed slider only.
                  child: FocusRing(
                    key: const ValueKey('mixed-slider-focus-ring'),
                    focused: spread != null && _focus.hasFocus,
                    radius: 8,
                    // The end dots at 8% and 100% reach past the track's
                    // ends: the ring clears them. It is only painted, so the
                    // slider and the - / + buttons stay where they are.
                    horizontalOutset: _ringOutset,
                    child: SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        trackHeight: _trackHeight,
                        padding: EdgeInsets.zero,
                        trackShape: spread == null
                            ? AppSliderTrackShape(limitFraction: capFraction)
                            : SpreadTrackShape(
                                limitFraction: capFraction,
                                low: _fractionOf(spread.min),
                                high: _fractionOf(spread.max),
                                card: card,
                                bandBlend: lightTheme
                                    ? _bandBlendLight
                                    : _bandBlendDark,
                              ),
                        thumbShape: spread == null
                            ? const RoundSliderThumbShape(
                                enabledThumbRadius: 9,
                                disabledThumbRadius: 9,
                                elevation: 1,
                              )
                            : const _NoThumbShape(),
                        overlayShape: const RoundSliderOverlayShape(
                          overlayRadius: 16,
                        ),
                        // No thumb, so no halo around the place it would be.
                        overlayColor: spread == null
                            ? null
                            : Colors.transparent,
                        tickMarkShape: SliderTickMarkShape.noTickMark,
                      ),
                      // Full 8 to 100 range even under a cap, so the hatched
                      // part shows where the ceiling sits; onChanged holds the
                      // thumb at the cap.
                      child: ReleaseSlider(
                        Slider(
                          focusNode: _focus,
                          min: lightMinPercent,
                          max: lightMaxPercent,
                          divisions:
                              ((lightMaxPercent - lightMinPercent) /
                                      lightStepPercent)
                                  .round(),
                          value: value,
                          onChanged: enabled
                              ? (v) {
                                  _dragging = true;
                                  setState(() => _value = _clamp(v));
                                }
                              : null,
                          onChangeEnd: enabled
                              ? (v) {
                                  _dragging = false;
                                  widget.onCommit(_clamp(v));
                                }
                              : null,
                        ),
                        onCancel: (_) => setState(() {
                          _dragging = false;
                          _value = _clamp(widget.value);
                        }),
                      ),
                    ),
                  ),
                ),
                StepButton.plus(
                  tooltip: widget.increaseTooltip,
                  onStep: enabled && canUp ? _step : null,
                ),
              ],
            ),
    );

    return BrightnessCard(
      muted: locked,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          Row(
            spacing: 14,
            children: [
              iconTile,
              Expanded(
                child: BrightnessCardHeading(
                  title: widget.title,
                  subtitle: loading ? null : widget.subtitle,
                  muted: locked,
                ),
              ),
              trailing,
            ],
          ),
          Opacity(
            opacity: locked ? 0.45 : 1,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: _scaleGap,
              children: [
                // The scale under the slider scrolls clear of the fade with it.
                FocusClearBelow(
                  extent: _scaleGap + BrightnessScale.height,
                  child: sliderRow,
                ),
                BrightnessScale(capFraction: capFraction, cap: cap),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static double _fractionOf(double v) =>
      (v - lightMinPercent) / (lightMaxPercent - lightMinPercent);
}

/// A thumb that is not drawn: several projectors hold different values, so
/// there is no one value to put it on.
class _NoThumbShape extends SliderComponentShape {
  const _NoThumbShape();

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) =>
      const Size.square(18);

  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    required bool isDiscrete,
    required TextPainter labelPainter,
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required TextDirection textDirection,
    required double value,
    required double textScaleFactor,
    required Size sizeWithOverflow,
  }) {}
}

/// The track of several projectors with different values: filled up to the
/// lowest, one band from the lowest to the highest and a dot at each end. The
/// slider's value sits at the lowest, so the fill is the base's. Nothing marks
/// the levels in between, however many projectors there are, and the dots are
/// only drawn: a press anywhere still reaches the slider.
class SpreadTrackShape extends AppSliderTrackShape {
  const SpreadTrackShape({
    super.limitFraction,
    required this.low,
    required this.high,
    required this.card,
    required this.bandBlend,
  });

  /// Fractions of the range.
  final double low;
  final double high;

  /// The fill of the card under the slider: the band is `primary` blended onto
  /// it by [bandBlend] (opaque, so it reads as one tone over the track and the
  /// card), and the dots get a ring of it.
  final Color card;
  final double bandBlend;

  /// The band is this much higher than the track, proud by half of it on each
  /// side; the dot is a ring of [_dotHalo] around a [_dotRadius] core.
  static const double bandHeight = 10;
  static const double _dotRadius = 4;
  static const double _dotHalo = 6;

  @override
  void paint(
    PaintingContext context,
    Offset offset, {
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required Animation<double> enableAnimation,
    required TextDirection textDirection,
    required Offset thumbCenter,
    Offset? secondaryOffset,
    bool isDiscrete = false,
    bool isEnabled = false,
    double additionalActiveTrackHeight = 2,
  }) {
    super.paint(
      context,
      offset,
      parentBox: parentBox,
      sliderTheme: sliderTheme,
      enableAnimation: enableAnimation,
      textDirection: textDirection,
      thumbCenter: thumbCenter,
      secondaryOffset: secondaryOffset,
      isDiscrete: isDiscrete,
      isEnabled: isEnabled,
      additionalActiveTrackHeight: additionalActiveTrackHeight,
    );
    final rect = getPreferredRect(
      parentBox: parentBox,
      offset: offset,
      sliderTheme: sliderTheme,
      isEnabled: isEnabled,
      isDiscrete: isDiscrete,
    );
    final active = sliderTheme.activeTrackColor!;
    double xOf(double f) => AppSliderTrackShape.positionOf(
      f,
      left: rect.left,
      width: rect.width,
      trackHeight: rect.height,
      isDiscrete: true,
    );
    final canvas = context.canvas;
    final y = rect.center.dy;
    final lowX = xOf(low);
    final highX = xOf(high);
    // No minimum length: close levels give a short band under their dots.
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTRB(lowX, y - bandHeight / 2, highX, y + bandHeight / 2),
        const Radius.circular(bandHeight / 2),
      ),
      Paint()..color = Color.lerp(card, active, bandBlend)!,
    );
    final halo = Paint()..color = card;
    final core = Paint()..color = active;
    for (final x in [lowX, highX]) {
      canvas.drawCircle(Offset(x, y), _dotHalo, halo);
      canvas.drawCircle(Offset(x, y), _dotRadius, core);
    }
  }
}

/// `8%` ... `100%` under the track, or `Max 80%` under the cap's tick.
class BrightnessScale extends StatelessWidget {
  const BrightnessScale({
    super.key,
    required this.capFraction,
    required this.cap,
  });

  final double? capFraction;
  final double? cap;

  static const double height = 16;

  // Step button (32) + gap (12): the scale lines up with the track.
  static const double _inset = 44;

  @override
  Widget build(BuildContext context) {
    final t = AppText.of(context);
    final style = t.caption.copyWith(
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final fraction = capFraction;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: _inset),
      child: SizedBox(
        height: height,
        child: LayoutBuilder(
          builder: (context, constraints) => Stack(
            clipBehavior: Clip.none,
            children: [
              // A cap near 8% would sit on top of it.
              if (fraction == null || fraction > 0.18)
                Positioned(left: 0, child: Text('8%', style: style)),
              if (fraction == null)
                Positioned(right: 0, child: Text('100%', style: style))
              else
                Positioned(
                  // Under the cap's tick, which sits where the thumb stops.
                  left: AppSliderTrackShape.positionOf(
                    fraction,
                    left: 0,
                    width: constraints.maxWidth,
                    trackHeight: _trackHeight,
                    isDiscrete: true,
                  ),
                  child: FractionalTranslation(
                    translation: const Offset(-0.5, 0),
                    child: Text(
                      'Max ${formatPercent(cap!)}%',
                      style: style.copyWith(
                        color: t.secondary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
