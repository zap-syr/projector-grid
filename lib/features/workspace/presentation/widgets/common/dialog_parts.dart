import 'package:material_ui/material_ui.dart';

import '../../../../../core/theme/app_theme.dart';
import '../custom_tooltip.dart';
import 'app_scrollbar.dart';
import 'ring_focus.dart';
import 'scroll_fade.dart';

/// Surfaces of the redesigned dialogs: the body sits below its cards, so a
/// card reads as raised in both themes.
class DialogSurfaces {
  DialogSurfaces._(this.body, this.card, this.editor, this.field, this.soft);

  factory DialogSurfaces.of(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final light = cs.brightness == Brightness.light;
    return DialogSurfaces._(
      cs.surfaceContainerLow,
      light ? cs.surfaceContainerLowest : cs.surfaceContainer,
      light ? cs.surfaceContainerLow : cs.surfaceContainerHigh,
      cs.surfaceContainerLowest,
      cs.surfaceContainerHighest,
    );
  }

  final Color body;
  final Color card;

  /// An open editor inside a card (Groups' inline editor): one step off the
  /// card.
  final Color editor;
  final Color field;

  /// Icon tiles and neutral pills.
  final Color soft;
}

/// Monospace text for IP, port, command and OSC fields; its placeholder is
/// mono too (the placeholder takes the font of the value it stands for).
///
/// Like [plainFieldStyle], it sets size and font but no colour on purpose: a
/// field's disabled and error states choose the colour, and these styles are
/// context-free (an `AppText` role needs a BuildContext), so they stay out of
/// the type scale.
final monoFieldStyle = AppTheme.mono(const TextStyle(fontSize: 13.5));

/// Word fields (names, search): the UI font at 14 px, so a field is 40 px
/// tall like the mono ones.
final plainFieldStyle = TextStyle(
  fontSize: 14,
  letterSpacing: AppTheme.tracking(14),
);

/// Height of every field in these dialogs, text fields and [AppDropdown]
/// alike, so a row of them lines up.
const double dialogFieldHeight = 40;

/// Corner radius of a form field (a search field is a pill instead).
const double dialogFieldRadius = 10;

/// Width of the slot that holds a field's leading icon; a pill search field's
/// is wider so the icon clears the round end.
const double fieldPrefixSlot = 40;
const double pillPrefixSlot = 44;

/// An icon button in a text field's prefix or suffix slot (show password,
/// clear, a calendar): a [face] px circle centred in a [slotWidth] wide slot.
/// The field makes its slot as high as itself, so a bigger face would be an
/// oval or a circle as high as the field, and its focus ring (4 px out) would
/// cross the field's border and the text beside it. At 24 px the ring is
/// 32 px, 4 px inside the 40 px field.
///
/// [slotHeight] fixes the slot's height too (a [slot] px square) for a field
/// whose suffix is laid out by the caller rather than by the field, and the
/// slot is kept while the button is not shown.
class FieldSlotButton extends StatelessWidget {
  const FieldSlotButton({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.onPressed,
    this.color,
    this.slotWidth = slot,
    this.slotHeight,
    this.iconSize = 16,
    this.faceSize = face,
    this.ringInside = false,
  });

  /// The clear button at the end of a search field (Monitoring's, the event
  /// log's): a [slot] px square slot.
  const FieldSlotButton.clearSearch({super.key, required this.onPressed})
    : tooltip = 'Clear search',
      icon = Icons.close,
      color = null,
      slotWidth = slot,
      slotHeight = slot,
      iconSize = 16,
      faceSize = face,
      ringInside = false;

  /// True draws the focus ring inside the face, for a button whose face nearly
  /// fills a field: a ring outside would run over the field's outline.
  final bool ringInside;

  /// The default face diameter.
  static const double face = 24;

  /// This button's face diameter (a field whose design asks for a bigger one).
  final double faceSize;

  /// The default slot width, and the side of a square slot.
  static const double slot = 32;

  final String tooltip;
  final IconData icon;
  final double iconSize;

  /// Null disables the button.
  final VoidCallback? onPressed;
  final Color? color;
  final double slotWidth;

  /// Null leaves the height to the field.
  final double? slotHeight;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: slotWidth,
      height: slotHeight,
      child: Center(
        child: SizedBox.square(
          dimension: faceSize,
          child: RingFocus(
            radius: faceSize / 2,
            outside: !ringInside,
            child: IconButton(
              tooltip: tooltip,
              iconSize: iconSize,
              color: color,
              padding: EdgeInsets.zero,
              style: RingFocus.style(),
              icon: Icon(icon),
              onPressed: onPressed,
            ),
          ),
        ),
      ),
    );
  }
}

/// The idle outline colour of a [dialogFieldDecoration] field that is neither
/// in error nor warning; also what lines drawn inside the field take.
Color dialogFieldNeutralBorder(ColorScheme cs) =>
    cs.outline.withValues(alpha: 0.6);

/// The outlined field of these dialogs: [dialogFieldHeight] tall, radius 10,
/// label above it (see [LabeledField]) rather than inside, so the help line
/// can sit under.
InputDecoration dialogFieldDecoration(
  BuildContext context, {
  String? hintText,
  Widget? prefix,
  IconData? prefixIcon,
  Widget? suffixIcon,
  bool error = false,

  /// An amber outline for a value that is allowed but has a catch.
  bool warning = false,

  /// A search field without a label above it: a pill instead of the form
  /// field's rounded rectangle, with a wider icon slot so the icon and the
  /// text stay clear of the round end.
  bool pill = false,

  /// The field's height, for a field that sits among 36 px controls (the
  /// panel's find bar).
  double height = dialogFieldHeight,

  /// The leading icon's slot width; null keeps the shared one ([fieldPrefixSlot],
  /// or [pillPrefixSlot] for a pill).
  double? prefixSlotWidth,
}) {
  final cs = Theme.of(context).colorScheme;
  final surfaces = DialogSurfaces.of(context);
  final radius = pill ? height / 2 : dialogFieldRadius;
  OutlineInputBorder border(Color color, [double width = 1]) =>
      OutlineInputBorder(
        borderRadius: BorderRadius.circular(radius),
        borderSide: BorderSide(color: color, width: width),
      );
  final idle = error
      ? cs.error
      : warning
      ? AppStatusColors.of(context).warning
      : dialogFieldNeutralBorder(cs);
  return InputDecoration(
    isDense: true,
    filled: true,
    fillColor: surfaces.field,
    hintText: hintText,
    // Colour only: size and font come from the field's own style, so the
    // placeholder doesn't change font when typing starts.
    hintStyle: TextStyle(color: cs.outline),
    prefix: prefix,
    // A leading icon (search) is always shown; [prefix] only appears once
    // the field is focused or filled.
    prefixIcon: prefixIcon == null
        ? null
        : Icon(prefixIcon, size: 18, color: cs.onSurfaceVariant),
    prefixIconConstraints: BoxConstraints(
      minWidth: prefixSlotWidth ?? (pill ? pillPrefixSlot : fieldPrefixSlot),
    ),
    // The suffix slot sets the height: a dense field's border follows its
    // text (about 32 px), and `constraints` only sizes the box around it,
    // so a field would still draw shorter than the dropdowns beside it.
    // A field without a suffix gets an empty one, which also gives the
    // right-hand padding.
    suffixIcon: suffixIcon ?? const SizedBox(width: 12),
    suffixIconConstraints: BoxConstraints(
      minWidth: suffixIcon == null ? 12 : 36,
      minHeight: height,
    ),
    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
    enabledBorder: border(idle),
    focusedBorder: border(error ? cs.error : cs.primary, 2),
    border: border(idle),
  );
}

/// Bold label above a field and an optional help line under it.
class LabeledField extends StatelessWidget {
  const LabeledField({
    super.key,
    required this.label,
    required this.child,
    this.help,
    this.error = false,
    this.disabled = false,
    this.labelBuilder,
  });

  final String label;
  final Widget child;
  final Widget? help;

  /// Draws the label in place of a plain Text, given the label's style: a
  /// name the user typed is cut to one line with a tooltip there.
  final Widget Function(String label, TextStyle style)? labelBuilder;

  /// Label in the error colour.
  final bool error;

  /// Label in the disabled colour, for a field that is switched off.
  final bool disabled;

  @override
  Widget build(BuildContext context) {
    final t = AppText.of(context);
    final style = t.label;
    final labelStyle = error
        ? style.copyWith(color: Theme.of(context).colorScheme.error)
        : disabled
        ? style.copyWith(color: t.disabled)
        : style;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        labelBuilder?.call(label, labelStyle) ?? Text(label, style: labelStyle),
        const SizedBox(height: 6),
        child,
        if (help != null) ...[const SizedBox(height: 6), help!],
      ],
    );
  }
}

enum FieldHelpTone { muted, success, warning, error, danger }

/// One line under a field: plain help, a green check, a warning, an error, or
/// in the error colour with the warning icon what a valid value will do.
class FieldHelp extends StatelessWidget {
  const FieldHelp(
    this.text, {
    super.key,
    this.tone = FieldHelpTone.muted,
    this.maxLines,
    this.monoAddresses = false,
  });

  final String text;
  final FieldHelpTone tone;

  /// Null lets the line wrap. A number cuts it with an ellipsis and shows the
  /// whole text in a tooltip, so a long text never pushes the fields below it.
  final int? maxLines;

  /// Every dotted IPv4 address in the text is set in the mono font, as an
  /// address is everywhere else.
  final bool monoAddresses;

  static final _address = RegExp(r'\d{1,3}(?:\.\d{1,3}){3}');

  /// [text] as spans: the addresses in [mono] when [monoAddresses].
  InlineSpan _span(TextStyle style, TextStyle mono) {
    if (!monoAddresses) return TextSpan(text: text, style: style);
    final spans = <InlineSpan>[];
    var from = 0;
    for (final m in _address.allMatches(text)) {
      spans.add(TextSpan(text: text.substring(from, m.start)));
      spans.add(TextSpan(text: m.group(0), style: mono));
      from = m.end;
    }
    spans.add(TextSpan(text: text.substring(from)));
    return TextSpan(style: style, children: spans);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final color = switch (tone) {
      FieldHelpTone.muted => cs.onSurfaceVariant,
      FieldHelpTone.success => AppStatusColors.of(context).success,
      FieldHelpTone.warning => AppStatusColors.of(context).warning,
      FieldHelpTone.error || FieldHelpTone.danger => cs.error,
    };
    final icon = switch (tone) {
      FieldHelpTone.muted => null,
      FieldHelpTone.success => Icons.check,
      FieldHelpTone.warning ||
      FieldHelpTone.danger => Icons.warning_amber_rounded,
      FieldHelpTone.error => Icons.error_outline,
    };
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (icon != null) ...[
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(icon, size: 14, color: color),
          ),
          const SizedBox(width: 6),
        ],
        Expanded(child: _text(context, color)),
      ],
    );
  }

  Widget _text(BuildContext context, Color color) {
    final t = AppText.of(context);
    final style = t.description.copyWith(color: color);
    final mono = t.monoSmall.copyWith(color: color);
    final lines = maxLines;
    // Plain text stays a plain `Text` (tests read its data).
    Widget line(TextStyle style, {int? maxLines}) => monoAddresses
        ? Text.rich(
            _span(style, mono),
            maxLines: maxLines,
            overflow: maxLines == null ? null : TextOverflow.ellipsis,
          )
        : Text(
            text,
            maxLines: maxLines,
            overflow: maxLines == null ? null : TextOverflow.ellipsis,
            style: style,
          );
    if (lines == null) return line(style);
    return LayoutBuilder(
      builder: (context, constraints) {
        final painter = TextPainter(
          // The ambient style first, as the Text below gets it: measuring
          // with the role alone would use the fallback font.
          text: _span(DefaultTextStyle.of(context).style.merge(style), mono),
          maxLines: lines,
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
        )..layout(maxWidth: constraints.maxWidth);
        final cut = painter.didExceedMaxLines;
        painter.dispose();
        return CustomTooltip(
          message: text,
          maxWidth: 420,
          enabled: cut,
          child: line(style, maxLines: lines),
        );
      },
    );
  }
}

/// A raised card of these dialogs (radius 14). [borderColor] for a warning
/// border; [highlighted] for the card tied to a selection or an open form
/// (2 px primary border); [muted] for a locked card that should read as
/// unavailable at a glance.
class DialogCard extends StatelessWidget {
  const DialogCard({
    super.key,
    required this.child,
    this.borderColor,
    this.highlighted = false,
    this.muted = false,
    this.padding = EdgeInsets.zero,
    this.color,
  });

  /// The corner radius of the card, also its focus ring's when the card is
  /// one control.
  static const double radius = 14;

  /// What the card's 1 px border takes off its face: a control inside it
  /// (an `InkWell`) is this much smaller than the card on every side.
  static const double borderInset = 1;

  final Widget child;
  final Color? borderColor;

  /// Overrides the card fill, for a card that sits on the window instead of
  /// a dialog body.
  final Color? color;
  final bool highlighted;
  final bool muted;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final surfaces = DialogSurfaces.of(context);
    final radius = BorderRadius.circular(DialogCard.radius);
    return Container(
      // The 1 px the border used to inset the content by, kept so card
      // sizes don't change.
      padding: padding.add(const EdgeInsets.all(1)),
      clipBehavior: Clip.antiAlias,
      // The border is drawn over the content, not under it: a child with
      // its own square-cornered fill (a group row, the New group form)
      // painted over the border where it curves, and the corners looked
      // cut off.
      // Highlighted: a 2 px primary border and nothing outside it. A soft
      // ring around it read as a background larger than the card.
      foregroundDecoration: BoxDecoration(
        borderRadius: radius,
        border: Border.all(
          color: highlighted ? cs.primary : borderColor ?? cs.outlineVariant,
          width: highlighted ? 2 : 1,
        ),
      ),
      decoration: BoxDecoration(
        color: color ?? (muted ? surfaces.editor : surfaces.card),
        borderRadius: radius,
      ),
      child: child,
    );
  }
}

/// The square icon tile at the start of a card or section (owner, 2026-10-16):
/// a neutral tile with a primary icon, so sections stand out while the
/// filled tile of the title bar stays the dialog's one mark. [muted]: the
/// icon in the outline colour, for a locked or unavailable card. Radius 30 %
/// of the size; the icon is 18 on the 34 card tile, 16 on a 30 tile.
class DialogIconTile extends StatelessWidget {
  const DialogIconTile(
    this.icon, {
    super.key,
    this.size = 34,
    this.muted = false,
    this.iconColor,
  });

  final IconData icon;
  final double size;
  final bool muted;

  /// A status colour for the icon (a green check): the one case where a
  /// tile's icon is not primary or muted.
  final Color? iconColor;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: DialogSurfaces.of(context).soft,
        borderRadius: BorderRadius.circular(size * 0.3),
      ),
      child: Icon(
        icon,
        size: size * 0.53,
        color: iconColor ?? (muted ? cs.outline : cs.primary),
      ),
    );
  }
}

/// Footer of these dialogs: a message on the left, then the actions. Pass
/// [actionLabel] for the usual Cancel + primary button; leave it null for an
/// info-only footer (dialogs that send changes right away close with ✕).
class DialogFooter extends StatelessWidget {
  const DialogFooter({
    super.key,
    this.actionLabel,
    this.widestActionLabel,
    this.onAction,
    this.actionIcon,
    this.actionFocusNode,
    this.onCancel,
    this.message,
    this.actions,
    this.minHeight = 56,
  });

  /// The height of a footer that has a standard 40 px button: its padding and
  /// the top border added. A dialog whose footer gets a button in one mode
  /// and none in another passes this to the one without, so the body above
  /// keeps its height.
  static const double heightWithButton = 61;

  /// The least height of the footer.
  final double minHeight;

  final String? actionLabel;

  /// The longest label this button ever shows (`Add projectors` for `Add
  /// projector`): the button keeps that width, so a label change never
  /// moves Cancel.
  final String? widestActionLabel;
  final IconData? actionIcon;

  /// Null disables the action.
  final VoidCallback? onAction;

  /// The primary button's focus node, for a dialog that puts the focus there.
  final FocusNode? actionFocusNode;

  /// What Cancel does; it closes the dialog when null.
  final VoidCallback? onCancel;
  final Widget? message;

  /// Replaces Cancel + the primary button (e.g. Delete / Duplicate /
  /// Schedule again).
  final List<Widget>? actions;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final label = actionLabel;
    final widest = widestActionLabel;
    // The widest label laid out invisibly under the real one sets the width.
    final Widget labelText = label == null
        ? const SizedBox.shrink()
        : widest == null
        ? Text(label)
        : Stack(
            alignment: Alignment.center,
            children: [
              Visibility(
                visible: false,
                maintainSize: true,
                maintainAnimation: true,
                maintainState: true,
                child: Text(widest),
              ),
              Text(label),
            ],
          );
    final buttons =
        actions ??
        [
          if (label != null) ...[
            RingFocus(
              radius: RingFocus.buttonRadius,
              child: TextButton(
                style: RingFocus.style(),
                onPressed: onCancel ?? () => Navigator.of(context).pop(),
                child: const Text('Cancel'),
              ),
            ),
            RingFocus(
              radius: RingFocus.buttonRadius,
              child: actionIcon != null
                  ? FilledButton.icon(
                      key: const ValueKey('dialog-footer-action'),
                      focusNode: actionFocusNode,
                      style: RingFocus.style(),
                      onPressed: onAction,
                      icon: Icon(actionIcon, size: 18),
                      label: labelText,
                    )
                  : FilledButton(
                      key: const ValueKey('dialog-footer-action'),
                      focusNode: actionFocusNode,
                      style: RingFocus.style(),
                      onPressed: onAction,
                      child: labelText,
                    ),
            ),
          ],
        ];
    return Container(
      constraints: BoxConstraints(minHeight: minHeight),
      decoration: BoxDecoration(
        color: DialogSurfaces.of(context).card,
        border: Border(top: BorderSide(color: cs.outlineVariant)),
      ),
      padding: const EdgeInsets.fromLTRB(24, 10, 20, 10),
      child: Row(
        children: [
          Expanded(
            child: DefaultTextStyle.merge(
              style: AppText.of(context).description,
              child: message ?? const SizedBox.shrink(),
            ),
          ),
          for (final b in buttons) ...[const SizedBox(width: 8), b],
        ],
      ),
    );
  }
}

/// How a footer line reads: a standing note, work going on, an outcome that
/// went well or one that did not.
enum FooterTone { note, working, done, failed }

/// The footer line of dialogs that send every change at once: an info icon
/// and "Changes are sent to the projector right away", or, while [loading],
/// a small spinner and "Reading current values from the projector…".
///
/// A dialog with lines of its own (several projectors: progress, the outcome
/// of the newest action) passes [text] and [tone]; the icon box, the gap and
/// the text stay this widget's.
class SentRightAwayNote extends StatelessWidget {
  const SentRightAwayNote({
    super.key,
    this.loading = false,
    this.text,
    this.tone,
    this.shrink = false,
    this.maxLines = 1,
  });

  final bool loading;

  /// The most lines the text takes. Two fit beside a standard button without
  /// making the footer taller.
  final int maxLines;

  /// The line is only as wide as its icon and text (a hover target that does
  /// not reach across the empty footer).
  final bool shrink;

  /// Replaces the standing text.
  final String? text;

  /// The look of the line; [FooterTone.working] while [loading], else
  /// [FooterTone.note], when null.
  final FooterTone? tone;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final look = tone ?? (loading ? FooterTone.working : FooterTone.note);
    return Row(
      mainAxisSize: shrink ? MainAxisSize.min : MainAxisSize.max,
      children: [
        // The spinner sits in the icon's 16 px box, so the text doesn't
        // shift when it gives way to an icon.
        switch (look) {
          FooterTone.working => const SizedBox.square(
            dimension: 16,
            child: Center(
              child: SizedBox.square(
                dimension: 14,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          ),
          FooterTone.note => Icon(
            Icons.info_outline,
            size: 16,
            color: cs.onSurfaceVariant,
          ),
          FooterTone.done => Icon(
            Icons.check_circle_outline,
            size: 16,
            color: AppStatusColors.of(context).success,
          ),
          FooterTone.failed => Icon(
            Icons.error_outline,
            size: 16,
            color: cs.error,
          ),
        },
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            text ??
                (loading
                    ? 'Reading current values from the projector'
                    : 'Changes are sent to the projector right away'),
            maxLines: maxLines,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}

/// The scrolling body of these dialogs: scrollbar and edge fade when it
/// doesn't fit (small windows), title bar and footer stay put.
class DialogScrollBody extends StatefulWidget {
  const DialogScrollBody({
    super.key,
    required this.child,
    this.padding,
    this.fill,
    this.fillGap = 0,
    this.controller,
    this.onOverflowChanged,
  });

  final Widget child;
  final EdgeInsets? padding;

  /// Told when the content turns larger than the viewport, or fits again:
  /// what the thumb rests on. For a body that is a Tab stop only while there
  /// is something to scroll.
  final ValueChanged<bool>? onOverflowChanged;

  /// The caller's own controller, for a body the keyboard scrolls. It stays
  /// the caller's to dispose; without one the body makes its own.
  final ScrollController? controller;

  /// Placed under [child], [fillGap] below it, and stretched to the bottom
  /// of the body (a list or preview card that should end at the same
  /// distance from the footer on every tab). It never gets less than its
  /// own height: then the body scrolls.
  final Widget? fill;
  final double fillGap;

  @override
  State<DialogScrollBody> createState() => _DialogScrollBodyState();
}

class _DialogScrollBodyState extends State<DialogScrollBody> {
  late final _controller = widget.controller ?? ScrollController();

  // Whether the content is larger than the viewport, from the scroll
  // metrics: the thumb rests on the body then, so a cut-off card or list says
  // there is more (the soft fades alone are easy to miss). Not when all that
  // is out of view is the body's own bottom padding: nothing is cut off then.
  bool _overflows = false;

  EdgeInsets get _padding => widget.padding ?? const EdgeInsets.all(24);

  @override
  void dispose() {
    if (widget.controller == null) _controller.dispose();
    super.dispose();
  }

  bool _onMetrics(ScrollMetrics m) {
    final overflows =
        m.maxScrollExtent > m.minScrollExtent + _padding.bottom + 0.5;
    if (overflows != _overflows) {
      setState(() => _overflows = overflows);
      widget.onOverflowChanged?.call(overflows);
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final padding = _padding;
    final fill = widget.fill;
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (n) => n.depth == 0 && _onMetrics(n.metrics),
      child: NotificationListener<ScrollNotification>(
        onNotification: (n) => n.depth == 0 && _onMetrics(n.metrics),
        child: AppScrollbar(
          controller: _controller,
          thumbVisibility: _overflows,
          child: ScrollFade(
            topSlack: padding.top,
            bottomSlack: padding.bottom,
            child: fill == null
                ? SingleChildScrollView(
                    controller: _controller,
                    padding: padding,
                    child: widget.child,
                  )
                : CustomScrollView(
                    controller: _controller,
                    slivers: [
                      SliverPadding(
                        padding: padding.copyWith(bottom: widget.fillGap),
                        sliver: SliverToBoxAdapter(child: widget.child),
                      ),
                      // The padding goes inside: SliverFillRemaining under a
                      // SliverPadding still fills to the very bottom.
                      SliverFillRemaining(
                        hasScrollBody: false,
                        child: Padding(
                          padding: padding.copyWith(top: 0),
                          child: fill,
                        ),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}
