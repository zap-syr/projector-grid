import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../../../../core/theme/app_theme.dart';
import '../../../domain/command_source.dart';
import '../../../domain/panel_item_face.dart';
import '../../providers/workspace_provider.dart';
import '../common/app_dropdown.dart';
import '../common/dashed_border.dart';
import '../common/dialog_parts.dart';
import '../common/focus_hold.dart';
import '../common/ring_focus.dart';
import '../custom_tooltip.dart';
import 'panel_cut_text.dart' show panelTextIsCut;
import 'panel_label_row.dart' show panelSpokenWords;
import 'panel_mark.dart' show panelMarkedSpans;

/// Spacing of the control bar, one set for every tab so the cards line up
/// when switching.
abstract final class ControlBarMetrics {
  /// Wide enough for `Standby` beside its icon in the Power row.
  static const double width = 344;

  /// Around the tab strip and the cards.
  static const double gutter = 12;

  /// Between two cards.
  static const double cardGap = 10;
  static const double cardPadding = 12;

  /// A card's header (30 px tile) to its content.
  static const double headerGap = 12;

  /// A row of the Power / Shutter / OSD card and the Quad Pixel Drive row.
  static const double commandRowHeight = 50;

  /// Every button and dropdown of the bar (owner, 2026-10-17): one height,
  /// so a Set next to a dropdown lines up with the Power buttons above.
  static const double commandButtonHeight = 36;

  /// Between two settings (label + dropdown) inside one card.
  static const double settingGap = 12;

  /// The width a card's content gets on the bar: the bar less its 1 px
  /// border, the two gutters, and each side's padding and 1 px card border.
  /// A Choice shown as buttons is laid out against it.
  static const double cardContentWidth =
      width - 1 - 2 * gutter - 2 * (cardPadding + DialogCard.borderInset);
}

/// Every command goes to the selected projectors. The buttons stay enabled
/// without a selection and then send nothing, so the bar doesn't rebuild on
/// every selection change.
void sendToSelected(WidgetRef ref, String cmd) => ref
    .read(workspaceProvider.notifier)
    .sendCommandToSelected(cmd, source: CommandSource.controlBar);

/// A card of the control bar: [DialogCard] with an optional header (30 px
/// icon tile, sentence-case title, [trailing] on the right).
class ControlBarCard extends StatelessWidget {
  const ControlBarCard({
    super.key,
    required this.child,
    this.icon,
    this.title,
    this.trailing,
    this.padding = const EdgeInsets.all(ControlBarMetrics.cardPadding),
    this.headerGap = ControlBarMetrics.headerGap,
  });

  final IconData? icon;
  final String? title;
  final Widget? trailing;
  final Widget child;
  final EdgeInsets padding;
  final double headerGap;

  @override
  Widget build(BuildContext context) {
    final title = this.title;
    return DialogCard(
      padding: padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (title != null) ...[
            SizedBox(
              height: 30,
              child: Row(
                children: [
                  if (icon != null) ...[
                    DialogIconTile(icon!, size: 30),
                    const SizedBox(width: 10),
                  ],
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.of(context).cardTitle,
                    ),
                  ),
                  ?trailing,
                ],
              ),
            ),
            SizedBox(height: headerGap),
          ],
          child,
        ],
      ),
    );
  }
}

/// The corner radius of the command and send buttons' faces, also their focus
/// ring's, and of the dropdowns, favourite slots and Add command beside them:
/// half the 36 px face, a pill.
const double commandButtonRadius = ControlBarMetrics.commandButtonHeight / 2;

/// The outlined style of the control bar's command buttons: many sit
/// side by side, so none of them fills. Text in the primary text colour
/// rather than the M3 blue, which only means state.
/// [iconColor] marks what a button turns on or off (Power On green).
ButtonStyle commandButtonStyle(
  BuildContext context, {
  double height = ControlBarMetrics.commandButtonHeight,
  EdgeInsets padding = const EdgeInsets.symmetric(horizontal: 10),
  OutlinedBorder shape = const RoundedRectangleBorder(
    borderRadius: BorderRadius.all(Radius.circular(commandButtonRadius)),
  ),
  Color? iconColor,
}) {
  final cs = Theme.of(context).colorScheme;
  final t = AppText.of(context);
  // The dropdowns' border, so a button next to one reads as the same family.
  final idle = cs.outline.withValues(alpha: 0.6);
  return OutlinedButton.styleFrom(
    minimumSize: Size(0, height),
    maximumSize: Size(double.infinity, height),
    // The theme's compact density takes 8 px off the minimum height.
    visualDensity: VisualDensity.standard,
    padding: padding,
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    shape: shape,
    foregroundColor: t.primary,
    disabledForegroundColor: t.disabled,
    iconColor: iconColor ?? t.secondary,
    disabledIconColor: t.disabled,
    iconSize: 18,
    textStyle: t.body.copyWith(fontWeight: FontWeight.w500),
  ).copyWith(
    side: WidgetStateProperty.resolveWith(
      (states) => BorderSide(
        color: states.contains(WidgetState.disabled)
            ? commandDisabledBorderColor(cs)
            : idle,
      ),
    ),
  );
}

/// The border of a switched-off button of the bar, and of a field that stands
/// between such buttons.
Color commandDisabledBorderColor(ColorScheme cs) =>
    cs.outline.withValues(alpha: 0.3);

/// The tonal style of the send buttons (*Set*, *Show*, *Run*): they send what
/// is picked next to them, so they stand out from the outlined On / Off
/// pairs. [primary] is the filled look of the same button, for the one main
/// action of the bar (Done of Edit mode).
ButtonStyle sendButtonStyle(
  BuildContext context, {
  double height = ControlBarMetrics.commandButtonHeight,
  EdgeInsets padding = const EdgeInsets.symmetric(horizontal: 12),
  bool primary = false,
}) {
  final cs = Theme.of(context).colorScheme;
  final t = AppText.of(context);
  final ink = primary ? cs.onPrimary : cs.onPrimaryContainer;
  return FilledButton.styleFrom(
    minimumSize: Size(0, height),
    maximumSize: Size(double.infinity, height),
    visualDensity: VisualDensity.standard,
    padding: padding,
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.all(Radius.circular(commandButtonRadius)),
    ),
    backgroundColor: primary ? cs.primary : cs.primaryContainer,
    foregroundColor: ink,
    iconColor: ink,
    iconSize: 18,
    textStyle: t.body.copyWith(fontWeight: FontWeight.w600),
  );
}

/// One command button: an optional 18 px icon and a label. [widestLabel]
/// keeps the width of the longest label the button family shows (Set and
/// Show share one width, so the dropdowns beside them line up). [tonal]
/// for a send button, [iconColor] for an On / Off pair. [alignStart] puts
/// the icon at a fixed inset from the left edge, so in a column of buttons
/// (Power, Shutter, OSD) the icons and the labels each line up.
class CommandButton extends StatelessWidget {
  const CommandButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.iconColor,
    this.widestLabel,
    this.tonal = false,
    this.alignStart = false,
    this.height = ControlBarMetrics.commandButtonHeight,
    this.tooltipWhenCut = false,
    this.inert = false,
    this.markWords = const [],
    this.iconOnly = false,
    this.iconSize,
    this.tooltip,
    this.mark,
  }) : assert(!iconOnly || icon != null);

  final String label;

  /// Words of a search to tint in the label (a panel item found by the find
  /// bar).
  final List<String> markWords;
  final IconData? icon;
  final Color? iconColor;
  final VoidCallback? onPressed;
  final String? widestLabel;
  final bool tonal;
  final bool alignStart;
  final double height;

  /// Says the whole label in a tooltip when the button is too narrow for it
  /// (a name the user typed).
  final bool tooltipWhenCut;

  /// The pointer passes through the button (a panel item in Edit mode). The
  /// tooltip stays above it, so a cut name can still be read.
  final bool inert;

  /// Shows [icon] alone, centred, in the primary text colour (the - and + of
  /// a panel's Value and Step items). [label] is then not drawn: it is what a
  /// screen reader says.
  final bool iconOnly;

  /// The size of an [iconOnly] glyph where the button's own is not wanted.
  final double? iconSize;

  /// A tooltip that is always there, such as the direction an [iconOnly]
  /// button moves. A press hides it until the pointer leaves.
  final String? tooltip;

  /// How the button's option stands with the selected projector: the one it has
  /// now is marked, and a dashed edge says that the projector does not tell.
  /// Not null for every button that can have a mark, also while it has none:
  /// the button then keeps its focus when a mark comes, goes or moves.
  final PanelButtonMark? mark;

  @override
  Widget build(BuildContext context) {
    final button = _button(context);
    final tooltip = this.tooltip;
    if (!tooltipWhenCut) {
      if (tooltip == null && mark == null) return button;
      return CustomTooltip(
        message: tooltip ?? label,
        enabled: tooltip != null,
        hideOnPress: true,
        child: button,
      );
    }
    final t = AppText.of(context);
    final style = t.body.copyWith(
      fontWeight: tonal ? FontWeight.w600 : FontWeight.w500,
    );
    final padding = tonal ? 24.0 : (alignStart ? 22.0 : 20.0);
    final iconWidth = icon == null ? 0 : 18 + (alignStart ? 10 : 6);
    return LayoutBuilder(
      builder: (context, constraints) {
        final cut = panelTextIsCut(
          context,
          label,
          style,
          constraints.maxWidth - padding - iconWidth,
        );
        return CustomTooltip(
          message: tooltip == null
              ? label
              : cut
              ? '$label, ${panelSpokenWords(tooltip)}'
              : tooltip,
          enabled: cut || tooltip != null,
          hideOnPress: mark != null,
          child: button,
        );
      },
    );
  }

  /// [style] with the look of [mark].
  ButtonStyle _marked(BuildContext context, ButtonStyle style) {
    final mark = this.mark;
    if (mark == null) return style;
    final cs = Theme.of(context).colorScheme;
    final dark = cs.brightness == Brightness.dark;
    return style.copyWith(
      // A mark that moves does so at once.
      animationDuration: Duration.zero,
      backgroundColor: mark == PanelButtonMark.current
          ? WidgetStatePropertyAll(
              cs.primary.withValues(alpha: dark ? 0.12 : 0.1),
            )
          : null,
      side: switch (mark) {
        PanelButtonMark.none || PanelButtonMark.reading => null,
        PanelButtonMark.current => WidgetStatePropertyAll(
          BorderSide(color: cs.primary, width: 2),
        ),
        // The dashed edge is drawn over the button.
        PanelButtonMark.unreadable || PanelButtonMark.unknown =>
          const WidgetStatePropertyAll(BorderSide.none),
      },
    );
  }

  Widget _dashed(BuildContext context, Widget button) => mark == null
      ? button
      : DashedBorder(
          radius: commandButtonRadius,
          color:
              mark == PanelButtonMark.unreadable ||
                  mark == PanelButtonMark.unknown
              ? Theme.of(context).colorScheme.outline
              : Colors.transparent,
          child: button,
        );

  Widget _button(BuildContext context) {
    final widest = widestLabel;
    final markSays = mark?.words;
    final Widget text = markWords.isEmpty
        ? Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            semanticsLabel: markSays == null
                ? null
                : '$label, ${panelSpokenWords(markSays)}',
          )
        : Text.rich(
            TextSpan(
              children: panelMarkedSpans(
                context,
                label,
                markWords,
                off: onPressed == null,
              ),
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          );
    final content = iconOnly
        ? Icon(icon, size: iconSize, semanticLabel: label)
        : Row(
            mainAxisSize: alignStart ? MainAxisSize.max : MainAxisSize.min,
            mainAxisAlignment: alignStart
                ? MainAxisAlignment.start
                : MainAxisAlignment.center,
            children: [
              if (icon != null) ...[
                Icon(icon),
                SizedBox(width: alignStart ? 10 : 6),
              ],
              Flexible(
                child: widest == null
                    ? text
                    : Stack(
                        alignment: Alignment.center,
                        children: [
                          Visibility(
                            visible: false,
                            maintainSize: true,
                            maintainAnimation: true,
                            maintainState: true,
                            child: Text(widest, maxLines: 1),
                          ),
                          text,
                        ],
                      ),
              ),
            ],
          );
    final button = RingFocus(
      radius: commandButtonRadius,
      child: tonal
          ? FilledButton(
              style: RingFocus.style(sendButtonStyle(context, height: height)),
              onPressed: onPressed,
              child: content,
            )
          : _dashed(
              context,
              OutlinedButton(
                style: RingFocus.style(
                  _marked(
                    context,
                    commandButtonStyle(
                      context,
                      height: height,
                      padding: iconOnly
                          ? EdgeInsets.zero
                          : alignStart
                          ? const EdgeInsets.only(left: 12, right: 10)
                          : const EdgeInsets.symmetric(horizontal: 10),
                      iconColor: iconOnly
                          ? AppText.of(context).primary
                          : iconColor,
                    ),
                  ),
                ),
                onPressed: onPressed,
                child: content,
              ),
            ),
    );
    return inert ? IgnorePointer(child: button) : button;
  }
}

/// A 50 px row (or [height]): label on the left, two command buttons sharing
/// the rest.
class CommandRow extends StatelessWidget {
  const CommandRow({
    super.key,
    required this.label,
    required this.first,
    required this.second,
    this.labelWidth = 64,
    this.labelGap = 0,
    this.height = ControlBarMetrics.commandRowHeight,
    this.labelBuilder = _plainLabel,
  });

  final String label;
  final Widget first;
  final Widget second;
  final double labelWidth;

  /// Between the label column and the first button.
  final double labelGap;

  /// The row's height: the 50 px of the Power card, or 36 for a row of a
  /// panel card, which has no divider around it.
  final double height;

  /// How the label is drawn, given the row's label style: a panel card's
  /// names can be any length and say the whole of them in a tooltip.
  final Widget Function(String label, TextStyle style) labelBuilder;

  static Widget _plainLabel(String label, TextStyle style) =>
      Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: style);

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      child: Row(
        children: [
          SizedBox(
            width: labelWidth,
            child: labelBuilder(
              label,
              AppText.of(context).body.copyWith(fontWeight: FontWeight.w500),
            ),
          ),
          if (labelGap > 0) SizedBox(width: labelGap),
          Expanded(child: first),
          const SizedBox(width: 8),
          Expanded(child: second),
        ],
      ),
    );
  }
}

/// Divider between the rows of one card.
class CardRowDivider extends StatelessWidget {
  const CardRowDivider({super.key});

  @override
  Widget build(BuildContext context) => Divider(
    height: 1,
    thickness: 1,
    color: Theme.of(context).colorScheme.outlineVariant.withValues(alpha: 0.6),
  );
}

/// A dropdown and its send button (`Set`, or `Show` for test patterns),
/// with an optional label above.
class DropdownSendRow<T> extends StatelessWidget {
  const DropdownSendRow({
    super.key,
    required this.items,
    required this.value,
    required this.onChanged,
    required this.onSend,
    this.sendChange,
    this.label,
    this.sendLabel = 'Set',
    this.menuHeight = 260,
    this.labelBuilder,
    this.inert = false,
    this.hintText,
    this.semanticLabel,
    this.onOpenChanged,
  });

  final String? label;

  /// See [AppDropdown.hintText], [AppDropdown.onOpenChanged].
  final String? hintText;
  final ValueChanged<bool>? onOpenChanged;

  /// What a screen reader says at the dropdown before its value.
  final String? semanticLabel;

  /// How the label is drawn; see [LabeledField.labelBuilder].
  final Widget Function(String label, TextStyle style)? labelBuilder;

  /// The pointer passes through the dropdown and the send button (a panel
  /// item in Edit mode); the label above them still answers it.
  final bool inert;
  final List<AppDropdownItem<T>> items;

  /// Null while nothing is picked: [hintText] shows.
  final T? value;

  /// Null disables the dropdown, and the label dims with it.
  final ValueChanged<T>? onChanged;

  /// Null disables the send button (Calibration on a lens-locked selection).
  final VoidCallback? onSend;

  /// What can turn the send button off from outside ([FocusHold.change]): the
  /// button's place then keeps the keyboard. Null for one nothing turns off,
  /// and for a row that is inside a [FocusHold] of its own.
  final Object? sendChange;
  final String sendLabel;
  final double menuHeight;

  /// Every send button of the bar is as wide as this label.
  static const widestSendLabel = 'Show';

  @override
  Widget build(BuildContext context) {
    final dropdown = AppDropdown<T>(
      items: items,
      value: value,
      onChanged: onChanged,
      hintText: hintText,
      semanticLabel: semanticLabel,
      onOpenChanged: onOpenChanged,
      menuHeight: menuHeight,
      height: ControlBarMetrics.commandButtonHeight,
      radius: commandButtonRadius,
      valueInset: pillDropdownValueInset,
    );
    final send = CommandButton(
      label: sendLabel,
      widestLabel: widestSendLabel,
      tonal: true,
      onPressed: onSend,
      inert: inert,
    );
    final sendChange = this.sendChange;
    final row = Row(
      children: [
        Expanded(child: inert ? IgnorePointer(child: dropdown) : dropdown),
        const SizedBox(width: 8),
        if (sendChange == null)
          send
        else
          FocusHold(
            change: sendChange,
            radius: commandButtonRadius,
            child: send,
          ),
      ],
    );
    final label = this.label;
    return label == null
        ? row
        : LabeledField(
            label: label,
            labelBuilder: labelBuilder,
            disabled: onChanged == null,
            child: row,
          );
  }
}

/// Builds dropdown items from an NTCONTROL command to label map.
List<AppDropdownItem<String>> dropdownItems(
  Map<String, String> options, {
  Widget? Function(String value)? leading,
  double? leadingWidth,
}) => [
  for (final e in options.entries)
    AppDropdownItem(
      value: e.key,
      label: e.value,
      leading: leading?.call(e.key),
      leadingWidth: leadingWidth,
    ),
];

/// A round outlined button with one of the lens chevron SVGs
/// (`assets/icons/lens_shift/`).
class LensStepButton extends StatelessWidget {
  const LensStepButton({
    super.key,
    required this.asset,
    required this.onPressed,
    this.size = 38,
  });

  /// The gap between the button and its focus ring: the steps sit 3 px apart,
  /// so a ring (3 px out) stops at the neighbour's edge instead of running
  /// into its outline.
  static const double ringDistance = 1;

  final String asset;
  final VoidCallback? onPressed;
  final double size;

  @override
  Widget build(BuildContext context) {
    final t = AppText.of(context);
    return SizedBox.square(
      dimension: size,
      child: RingFocus(
        radius: size / 2,
        distance: ringDistance,
        child: OutlinedButton(
          style: RingFocus.style(
            commandButtonStyle(
              context,
              height: size,
              padding: EdgeInsets.zero,
              shape: const CircleBorder(),
            ),
          ),
          onPressed: onPressed,
          child: SvgPicture.asset(
            asset,
            width: 20,
            height: 20,
            colorFilter: ColorFilter.mode(
              onPressed == null ? t.disabled : t.primary,
              BlendMode.srcIn,
            ),
          ),
        ),
      ),
    );
  }
}
