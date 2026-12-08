import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../../core/theme/app_theme.dart';
import '../../common/focus_ring.dart';
import '../../custom_tooltip.dart';

/// The icons of the Free grid editor, in one place so the selection actions
/// that come later (Bezier, mirror, grid resize) reuse them.
class FreeGridIcons {
  const FreeGridIcons._();

  static const IconData undo = Icons.undo;
  static const IconData redo = Icons.redo;
  static const IconData bezier = Icons.gesture;
  static const IconData resetPositions = Icons.restart_alt;
  static const IconData mirrorHorizontally = Icons.flip;

  /// The same icon as [mirrorHorizontally], turned a quarter.
  static const IconData mirrorVertically = Icons.flip;
  static const IconData help = Icons.keyboard_outlined;
  static const IconData zoomOut = Icons.remove;
  static const IconData zoomIn = Icons.add;
  static const IconData fitPanel = Icons.fit_screen;

  /// Not the glyph of the Corner Correction tile.
  static const IconData fitRange = Icons.open_in_full;
  static const IconData reload = Icons.refresh;
  static const IconData moreMemory = Icons.more_vert;
  static const IconData store = Icons.save_outlined;
  static const IconData info = Icons.info_outline;
  static const IconData warning = Icons.warning_amber_rounded;
  static const IconData error = Icons.error_outline;
}

/// Control or Command: the key that zooms with the wheel and adds to a
/// selection. Macs take Command.
bool get freeGridIsMac => defaultTargetPlatform == TargetPlatform.macOS;

String get freeGridModifierName => freeGridIsMac ? 'Cmd' : 'Ctrl';

/// The state of a toggle icon button.
enum FreeGridToggle { off, on, mixed }

/// A round icon button of the editor's headers and zoom cluster: no ink on a
/// click, a soft fill under the pointer, the whole [size] square hit area.
class FreeGridIconButton extends StatefulWidget {
  const FreeGridIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.size = 32,
    this.iconSize = 18,
    this.quarterTurns = 0,
    this.placement = TooltipPlacement.bottom,
    this.tooltipBody,
    this.tooltipMaxWidth = 260,
    this.showTooltip = true,
    this.toggle,
  });

  /// A button that holds a state (Bezier on selection): null for a plain
  /// one. On is a filled circle, mixed an outline ring.
  final FreeGridToggle? toggle;

  final IconData icon;
  final String tooltip;

  /// False hides the tooltip (a button whose menu is open).
  final bool showTooltip;

  /// Lines under the tooltip's title (the keyboard help's table).
  final WidgetBuilder? tooltipBody;
  final double tooltipMaxWidth;

  /// Null disables the button; its tooltip still shows.
  final VoidCallback? onPressed;
  final double size;
  final double iconSize;

  /// Turns the icon, for the vertical mirror.
  final int quarterTurns;
  final TooltipPlacement placement;

  @override
  State<FreeGridIconButton> createState() => _FreeGridIconButtonState();
}

class _FreeGridIconButtonState extends State<FreeGridIconButton> {
  bool _focused = false;

  @override
  void initState() {
    super.initState();
    // The pinned tooltip follows the keyboard, as the ring does.
    FocusRing.listen(_onSignal);
  }

  @override
  void dispose() {
    FocusRing.unlisten(_onSignal);
    super.dispose();
  }

  void _onSignal() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final t = AppText.of(context);
    final w = widget;
    final enabled = w.onPressed != null;
    // The ring shows for keyboard focus only: a click leaves none.
    final ring = _focused && FocusRing.keyboardDriven;
    final cs = Theme.of(context).colorScheme;
    final toggle = w.toggle;
    final on = toggle == FreeGridToggle.on;
    final mixed = toggle == FreeGridToggle.mixed;
    return CustomTooltip(
      message: w.tooltip,
      placement: w.placement,
      body: w.tooltipBody,
      maxWidth: w.tooltipMaxWidth,
      enabled: w.showTooltip,
      // A button whose tooltip is its content (the keyboard help) shows it
      // for keyboard focus too.
      pinned: ring && w.tooltipBody != null,
      child: Semantics(
        button: true,
        enabled: enabled,
        label: w.tooltip,
        toggled: toggle == null ? null : on,
        mixed: mixed ? true : null,
        child: SizedBox.square(
          dimension: w.size,
          // The ring is the one focus look; it paints over the mixed
          // toggle's outline and nothing is laid out for it.
          child: FocusRing(
            focused: _focused,
            radius: w.size / 2,
            child: DecoratedBox(
              position: DecorationPosition.foreground,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: mixed ? cs.primary : Colors.transparent,
                  width: 1.5,
                ),
              ),
              child: Material(
                type: on ? MaterialType.canvas : MaterialType.transparency,
                color: on ? cs.primaryContainer : null,
                shape: on ? const CircleBorder() : null,
                child: InkResponse(
                  onTap: w.onPressed,
                  onFocusChange: (focused) =>
                      setState(() => _focused = focused),
                  containedInkWell: true,
                  customBorder: const CircleBorder(),
                  splashFactory: NoSplash.splashFactory,
                  highlightColor: Colors.transparent,
                  hoverColor: t.primary.withValues(alpha: 0.08),
                  focusColor: Colors.transparent,
                  child: Center(
                    child: RotatedBox(
                      quarterTurns: w.quarterTurns,
                      child: Icon(
                        w.icon,
                        size: w.iconSize,
                        color: !enabled
                            ? t.disabled
                            : on
                            ? cs.onPrimaryContainer
                            : mixed
                            ? cs.primary
                            : t.secondary,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A link inside a line of text (`Show the point`): the primary colour, an
/// underline under the pointer or the keyboard focus, no ink.
class FreeGridLink extends StatefulWidget {
  const FreeGridLink({
    super.key,
    required this.label,
    required this.style,
    required this.onTap,
  });

  final String label;

  /// The line's style; the link takes its colour and weight.
  final TextStyle style;
  final VoidCallback onTap;

  @override
  State<FreeGridLink> createState() => _FreeGridLinkState();
}

class _FreeGridLinkState extends State<FreeGridLink> {
  bool _hover = false;
  bool _focus = false;

  @override
  void initState() {
    super.initState();
    // The focus underline hides after a mouse press, as the rings do.
    FocusRing.listen(_onSignal);
  }

  @override
  void dispose() {
    FocusRing.unlisten(_onSignal);
    super.dispose();
  }

  void _onSignal() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return FocusableActionDetector(
      mouseCursor: SystemMouseCursors.click,
      onShowHoverHighlight: (v) => setState(() => _hover = v),
      onFocusChange: (v) => setState(() => _focus = v),
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            widget.onTap();
            return null;
          },
        ),
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: Semantics(
          link: true,
          child: Text(
            widget.label,
            style: widget.style.copyWith(
              color: cs.primary,
              fontWeight: FontWeight.w600,
              decoration: _hover || (_focus && FocusRing.keyboardDriven)
                  ? TextDecoration.underline
                  : TextDecoration.none,
              decorationColor: cs.primary,
            ),
          ),
        ),
      ),
    );
  }
}

/// The body below the mode tiles in the Free grid: the canvas card, a 16 px
/// gap and the controls card at a fixed 296 px. The canvas takes the rest of
/// the width, up to 560 px.
class FreeGridSplit extends StatelessWidget {
  const FreeGridSplit({super.key, required this.builder});

  /// Builds the two cards; `compact` when the canvas card is narrower than
  /// [compactBelow] (the count and help move, the legend is shorter).
  final (Widget canvas, Widget controls) Function(bool compact) builder;

  static const double gap = 16;
  static const double controlsWidth = 296;
  static const double maxCanvas = 560;
  static const double compactBelow = 480;

  static double canvasWidth(double width) =>
      math.min(maxCanvas, math.max(0, width - gap - controlsWidth));

  /// Whether the canvas card is compact in a dialog [dialogWidth] wide: the
  /// body keeps 24 px at each side.
  static bool isCompact(double dialogWidth) =>
      canvasWidth(dialogWidth - 48) < compactBelow;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final canvas = canvasWidth(constraints.maxWidth);
        final (c, r) = builder(canvas < compactBelow);
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(width: canvas, child: c),
            const SizedBox(width: gap),
            SizedBox(width: controlsWidth, child: r),
          ],
        );
      },
    );
  }
}

/// A projector overlay colour: the grid overlay is drawn in it on the
/// projector's image, so these are data and not theme colours.
class FreeGridOverlayColor {
  const FreeGridOverlayColor(this.name, this.rgb);

  final String name;

  /// 0xRRGGBB.
  final int rgb;

  Color get color => Color(0xFF000000 | rgb);
}

const freeGridOverlayColors = [
  FreeGridOverlayColor('White', 0xFFFFFF),
  FreeGridOverlayColor('Red', 0xFF0000),
  FreeGridOverlayColor('Green', 0x00FF00),
  FreeGridOverlayColor('Blue', 0x0000FF),
  FreeGridOverlayColor('Yellow', 0xFFFF00),
  FreeGridOverlayColor('Cyan', 0x00FFFF),
  FreeGridOverlayColor('Magenta', 0xFF00FF),
];
