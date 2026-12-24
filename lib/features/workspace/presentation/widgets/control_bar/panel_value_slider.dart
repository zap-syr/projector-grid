import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../core/theme/app_theme.dart';
import '../../../domain/command_library/library_entry.dart';
import '../common/dialog_parts.dart';
import '../common/focus_ring.dart';
import '../common/slider_tracks.dart';
import 'answer_guard.dart';

/// The slider of a Value item. It only picks a number and tells the row, which
/// keeps it: nothing is sent or stored from here.
///
/// The thumb is filled while the number is what the projector has ([current]),
/// hollow for a number of the user or the panel, and not there without a
/// number. A tick marks what the projector has ([now]) while the thumb is
/// somewhere else.
///
/// A mouse takes the thumb or presses anywhere on the line. A finger moves
/// only the thumb, and only sideways, so scrolling the panel never changes a
/// number. The wheel and a trackpad scroll go to the panel. That is why it is
/// no [Slider], which jumps to any press and always has a thumb.
///
/// With [onEmptyLine] a mouse moves only the thumb too: a press beside it would
/// otherwise send a number that was never looked for.
class PanelValueSlider extends StatefulWidget {
  const PanelValueSlider({
    super.key,
    required this.shownFor,
    required this.kind,
    required this.value,
    required this.current,
    required this.now,
    required this.label,
    required this.enabled,
    required this.sliding,
    required this.focusNode,
    required this.onKeyEvent,
    required this.onStep,
    this.onEmptyLine,
    required this.onStart,
    required this.onSlide,
    required this.onEnd,
    required this.onCancel,
  });

  /// The projector whose number shows, or null, or what else the pointer went
  /// down for. With another one, a pointer that is down does nothing any more.
  final Object? shownFor;
  final ValueKind kind;

  /// The number the thumb stands on, inside the range of [kind].
  final int? value;
  final bool current;
  final int? now;

  /// What a screen reader calls it.
  final String label;
  final bool enabled;

  /// The number follows the pointer. The row can end this with the pointer
  /// still down.
  final bool sliding;
  final FocusNode focusNode;
  final FocusOnKeyEventCallback onKeyEvent;

  /// One step down (-1) or up (1), for a screen reader.
  final ValueChanged<int> onStep;

  /// Called for a click or a tap on a line without a thumb, in place of a
  /// slide to where it was.
  final VoidCallback? onEmptyLine;

  /// Around one press: [onStart], [onSlide] for every number, then [onEnd], or
  /// [onCancel] when the press was taken away. They go on until the pointer is
  /// up, also when the row has ended the slide.
  final VoidCallback onStart;
  final ValueChanged<int> onSlide;
  final VoidCallback onEnd;
  final VoidCallback onCancel;

  static const double thumbRadius = 6;
  static const double trackHeight = 2;

  /// How far around the thumb's centre a finger takes it.
  static const double fingerReach = 22;

  @override
  State<PanelValueSlider> createState() => _PanelValueSliderState();
}

class _PanelValueSliderState extends State<PanelValueSlider> {
  /// The mouse press that slides, and the finger that may.
  int? _mouse;
  int? _finger;

  /// From the thumb's centre to where the pointer took it, so that taking it
  /// off centre does not change the number.
  double _grab = 0;

  ValueKind get _kind => widget.kind;

  double _fractionOf(int value) =>
      (value - _kind.min) / (_kind.max - _kind.min);

  /// The track ends one thumb radius inside the box, so the thumb stays in it.
  double get _trackWidth =>
      context.size!.width - 2 * PanelValueSlider.thumbRadius;

  double? get _thumbX => switch (widget.value) {
    null => null,
    final value =>
      PanelValueSlider.thumbRadius + _fractionOf(value) * _trackWidth,
  };

  int _valueAt(double x) {
    final fraction = (x - PanelValueSlider.thumbRadius) / _trackWidth;
    return _kind.min +
        (fraction.clamp(0.0, 1.0) * (_kind.max - _kind.min)).round();
  }

  void _slideTo(double x) => widget.onSlide(_valueAt(x - _grab));

  /// The finger that is down was put down for another projector.
  var _stale = false;

  @override
  void didUpdateWidget(PanelValueSlider old) {
    super.didUpdateWidget(old);
    if (widget.shownFor != old.shownFor) _stale = true;
    if (old.sliding && !widget.sliding) {
      // The pointer may still be down: it must not move the next slide.
      _mouse = null;
      _finger = null;
    }
  }

  @override
  void dispose() {
    // A pointer that is down still reports here after the row is gone.
    _mouse = null;
    _finger = null;
    super.dispose();
  }

  void _onDown(PointerDownEvent event) {
    _stale = false;
    if (event.kind != PointerDeviceKind.mouse ||
        event.buttons != kPrimaryButton ||
        !widget.enabled ||
        widget.sliding ||
        clickGuardActive) {
      return;
    }
    final x = event.localPosition.dx;
    final thumb = _thumbX;
    final onThumb =
        thumb != null && (x - thumb).abs() <= PanelValueSlider.thumbRadius;
    if (!onThumb && widget.onEmptyLine != null) return;
    _mouse = event.pointer;
    _grab = onThumb ? x - thumb : 0;
    widget.onStart();
    if (!onThumb) widget.onSlide(_valueAt(x));
  }

  void _onMove(PointerMoveEvent event) {
    if (event.pointer == _mouse) _slideTo(event.localPosition.dx);
  }

  void _onUp(PointerUpEvent event) {
    if (event.pointer != _mouse) return;
    _mouse = null;
    widget.onEnd();
  }

  /// Comes before the drag recognizer's own, which would end like a release.
  void _onCancel(PointerCancelEvent event) {
    if (event.pointer != _mouse && event.pointer != _finger) return;
    _mouse = null;
    _finger = null;
    widget.onCancel();
  }

  /// Whether a finger that goes down here may drag.
  bool _takesFinger(PointerEvent event) {
    final thumb = _thumbX;
    final takes =
        thumb != null &&
        widget.enabled &&
        !widget.sliding &&
        !clickGuardActive &&
        (event.localPosition.dx - thumb).abs() <= PanelValueSlider.fingerReach;
    if (takes) _finger = event.pointer;
    return takes;
  }

  void _onFingerStart(DragStartDetails details) {
    if (_stale) return;
    // The number runs from where it is: the way to here only told a drag from
    // a scroll.
    _grab = details.localPosition.dx - (_thumbX ?? details.localPosition.dx);
    widget.onStart();
  }

  void _onFingerMove(DragUpdateDetails details) {
    if (_finger != null) _slideTo(details.localPosition.dx);
  }

  void _onFingerEnd(DragEndDetails _) {
    if (_finger == null) return;
    _finger = null;
    widget.onEnd();
  }

  /// A finger places a thumb that is not there, and does nothing else.
  void _onTap(TapUpDetails details) {
    if (_stale || !widget.enabled || widget.value != null || clickGuardActive) {
      return;
    }
    if (widget.onEmptyLine case final show?) return show();
    widget.onStart();
    widget.onSlide(_valueAt(details.localPosition.dx));
    widget.onEnd();
  }

  static const _fingers = {
    PointerDeviceKind.touch,
    PointerDeviceKind.stylus,
    PointerDeviceKind.invertedStylus,
    PointerDeviceKind.unknown,
  };

  @override
  Widget build(BuildContext context) {
    final value = widget.value;
    final enabled = widget.enabled;
    String text(int steps) => _kind.text(steps.clamp(_kind.min, _kind.max));
    return Semantics(
      container: true,
      slider: true,
      enabled: enabled,
      label: widget.label,
      value: value == null ? null : text(value),
      increasedValue: value == null ? null : text(value + 1),
      decreasedValue: value == null ? null : text(value - 1),
      onIncrease: enabled ? () => widget.onStep(1) : null,
      onDecrease: enabled ? () => widget.onStep(-1) : null,
      child: Focus(
        focusNode: widget.focusNode,
        canRequestFocus: enabled,
        onKeyEvent: widget.onKeyEvent,
        child: MouseRegion(
          cursor: enabled ? SystemMouseCursors.click : MouseCursor.defer,
          child: Listener(
            behavior: HitTestBehavior.opaque,
            onPointerDown: _onDown,
            onPointerMove: _onMove,
            onPointerUp: _onUp,
            onPointerCancel: _onCancel,
            child: RawGestureDetector(
              behavior: HitTestBehavior.opaque,
              excludeFromSemantics: true,
              gestures: {
                _ThumbDrag: GestureRecognizerFactoryWithHandlers<_ThumbDrag>(
                  () => _ThumbDrag(_takesFinger, supportedDevices: _fingers),
                  (drag) => drag
                    ..onStart = _onFingerStart
                    ..onUpdate = _onFingerMove
                    ..onEnd = _onFingerEnd
                    ..onCancel = (() => _finger = null),
                ),
                TapGestureRecognizer:
                    GestureRecognizerFactoryWithHandlers<TapGestureRecognizer>(
                      TapGestureRecognizer.new,
                      (tap) => tap
                        // With Set a mouse press on the line slides.
                        ..supportedDevices = widget.onEmptyLine == null
                            ? _fingers
                            : null
                        ..onTapUp = _onTap,
                    ),
              },
              child: _look(context),
            ),
          ),
        ),
      ),
    );
  }

  Widget _look(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final card = DialogSurfaces.of(context).card;
    // Solid, or the line would show through the thumb.
    final accent = widget.enabled
        ? cs.primary
        : Color.alphaBlend(AppText.of(context).disabled, card);
    final idle = widget.enabled
        ? cs.outlineVariant
        : Color.alphaBlend(cs.onSurface.withValues(alpha: 0.12), card);
    final value = widget.value;
    final now = widget.now;
    const thumb = 2 * PanelValueSlider.thumbRadius;
    return Stack(
      fit: StackFit.expand,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: PanelValueSlider.thumbRadius,
          ),
          child: _Track(
            fraction: value == null ? null : _fractionOf(value),
            zero: _kind.min < 0 && _kind.max > 0 ? _fractionOf(0) : null,
            active: accent,
            inactive: idle,
          ),
        ),
        if (now != null)
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: PanelValueSlider.thumbRadius - 1,
            ),
            child: Align(
              alignment: Alignment(2 * _fractionOf(now) - 1, 0),
              child: Container(
                key: const ValueKey('panel-value-slider-now'),
                width: 2,
                height: 10,
                decoration: BoxDecoration(
                  color: accent,
                  borderRadius: BorderRadius.circular(1),
                ),
              ),
            ),
          ),
        Align(
          alignment: Alignment(
            value == null ? 0 : 2 * _fractionOf(value) - 1,
            0,
          ),
          child: ListenableBuilder(
            listenable: widget.focusNode,
            // Around the thumb, or the line while there is none.
            builder: (context, child) => FocusRing(
              focused: widget.focusNode.hasPrimaryFocus,
              outside: true,
              distance: 3,
              radius: PanelValueSlider.thumbRadius,
              child: child!,
            ),
            child: value == null
                ? const SizedBox(width: double.infinity, height: thumb)
                : Container(
                    key: const ValueKey('panel-value-slider-thumb'),
                    width: thumb,
                    height: thumb,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: widget.current ? accent : card,
                      border: Border.all(color: accent, width: 2),
                      boxShadow: [
                        if (widget.sliding)
                          BoxShadow(
                            color: accent.withValues(alpha: 0.16),
                            spreadRadius: 9,
                          ),
                      ],
                    ),
                    child: widget.sliding && _finger != null
                        ? _Bubble(_kind.text(value))
                        : null,
                  ),
          ),
        ),
      ],
    );
  }
}

/// A sideways drag that starts only where [takes] says so. A finger that goes
/// up or down first is no drag any more, however far it drifts: with nothing to
/// scroll no other gesture takes it away.
class _ThumbDrag extends HorizontalDragGestureRecognizer {
  _ThumbDrag(this.takes, {super.supportedDevices}) {
    onlyAcceptDragOnThreshold = true;
  }

  final bool Function(PointerEvent event) takes;

  /// How far the finger has gone; null once it is known where to.
  Offset? _way;

  @override
  bool isPointerAllowed(PointerEvent event) =>
      super.isPointerAllowed(event) && takes(event);

  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    _way = Offset.zero;
  }

  @override
  void handleEvent(PointerEvent event) {
    if (event is PointerMoveEvent && _way != null) {
      final way = _way! + event.delta;
      final slop = computeHitSlop(event.kind, gestureSettings);
      final decided = way.dx.abs() > slop || way.dy.abs() > slop;
      _way = decided ? null : way;
      if (decided && way.dy.abs() >= way.dx.abs()) {
        rejectGesture(event.pointer);
        return;
      }
    }
    super.handleEvent(event);
  }
}

/// The line, drawn by the app's slider track.
class _Track extends LeafRenderObjectWidget {
  const _Track({
    required this.fraction,
    required this.zero,
    required this.active,
    required this.inactive,
  });

  /// Where the thumb is; null leaves the line empty.
  final double? fraction;

  /// Where the fill starts when that is not the left end.
  final double? zero;
  final Color active;
  final Color inactive;

  @override
  _RenderTrack createRenderObject(BuildContext context) => _RenderTrack(this);

  @override
  void updateRenderObject(BuildContext context, _RenderTrack renderObject) =>
      renderObject.look = this;
}

class _RenderTrack extends RenderBox {
  _RenderTrack(this._look);

  _Track _look;
  set look(_Track look) {
    _look = look;
    markNeedsPaint();
  }

  @override
  bool get sizedByParent => true;

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.biggest;

  @override
  void paint(PaintingContext context, Offset offset) {
    final at = _look.fraction ?? _look.zero ?? 0;
    AppSliderTrackShape(zeroFraction: _look.zero).paint(
      context,
      offset,
      parentBox: this,
      sliderTheme: SliderThemeData(
        trackHeight: PanelValueSlider.trackHeight,
        padding: EdgeInsets.zero,
        thumbShape: SliderComponentShape.noThumb,
        overlayShape: SliderComponentShape.noOverlay,
        activeTrackColor: _look.active,
        inactiveTrackColor: _look.inactive,
      ),
      enableAnimation: kAlwaysCompleteAnimation,
      textDirection: TextDirection.ltr,
      thumbCenter: offset + Offset(at * size.width, size.height / 2),
      isEnabled: true,
    );
  }
}

/// The number above the finger, which covers the thumb and often the field. It
/// floats over the panel, so the edge of the scrolling cards does not cut it.
class _Bubble extends StatefulWidget {
  const _Bubble(this.text);

  final String text;

  /// From inside the thumb's border up to the bubble, which leaves 10 px
  /// between it and the row.
  static const double gap = 24;

  @override
  State<_Bubble> createState() => _BubbleState();
}

class _BubbleState extends State<_Bubble> {
  final _link = LayerLink();
  final _portal = OverlayPortalController()..show();

  @override
  Widget build(BuildContext context) => CompositedTransformTarget(
    link: _link,
    child: OverlayPortal(
      controller: _portal,
      overlayChildBuilder: (context) {
        final sc = AppStatusColors.of(context);
        final t = AppText.of(context);
        final light = Theme.of(context).brightness == Brightness.light;
        return Positioned(
          left: 0,
          top: 0,
          child: CompositedTransformFollower(
            link: _link,
            targetAnchor: Alignment.topCenter,
            followerAnchor: Alignment.bottomCenter,
            offset: const Offset(0, -_Bubble.gap),
            child: IgnorePointer(
              child: ExcludeSemantics(
                child: Container(
                  key: const ValueKey('panel-value-slider-bubble'),
                  constraints: const BoxConstraints(
                    minWidth: 48,
                    minHeight: 32,
                  ),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(
                    color: sc.tooltipBackground,
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(color: sc.tooltipBorder),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(
                          alpha: light ? 0.14 : 0.35,
                        ),
                        blurRadius: 16,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  child: Center(
                    widthFactor: 1,
                    heightFactor: 1,
                    child: Text(
                      widget.text,
                      style: t.mono.copyWith(fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    ),
  );
}
