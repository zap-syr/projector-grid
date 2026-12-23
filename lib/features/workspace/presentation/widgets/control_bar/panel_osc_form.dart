import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../core/theme/app_theme.dart';
import '../../../domain/command_library/library_entry.dart';
import '../../../domain/command_panel_edit.dart';
import '../../../domain/panel_edit_rules.dart';
import '../../../domain/panel_osc.dart';
import '../../../domain/panel_osc_reference.dart';
import '../../providers/command_panel_provider.dart';
import '../common/app_scrollbar.dart';
import '../common/dialog_parts.dart';
import '../common/scroll_fade.dart';
import '../custom_tooltip.dart';
import '../network_setup/activation_key_guard.dart';
import 'panel_popover.dart';

/// The line under the name while there is nothing to complain about.
const String _standingLine = 'After a change, the old address stops working';

/// A text of [size] px set on lines of [line] px.
double _ratio(double line, double size) => line / size;

TextStyle _helpStyle(AppText t) =>
    t.description.copyWith(height: _ratio(18, 12.5));

TextStyle _valueStyle(AppText t) =>
    t.monoSmall.copyWith(color: t.primary, height: _ratio(18, 12));

TextStyle _addressStyle(AppText t) =>
    t.monoSmall.copyWith(color: t.primary, height: _ratio(17, 12));

/// `For a group: group/{group-name}, not all`, the parts of the address in
/// the mono font.
TextSpan _groupLine(AppText t) {
  final code = t.monoSmall.copyWith(color: t.primary);
  return TextSpan(
    style: _helpStyle(t),
    children: [
      const TextSpan(text: 'For a group: '),
      TextSpan(text: 'group/{group-name}', style: code),
      const TextSpan(text: ', not '),
      TextSpan(text: 'all', style: code),
    ],
  );
}

/// The words of the values list, each with the comma that follows it.
List<String> _listed(List<String> values) => [
  for (final (i, v) in values.indexed) i < values.length - 1 ? '$v,' : v,
];

/// Where everything of the form goes, worked out once as the popover opens:
/// the popover is placed by the form's height, and every slot keeps its size
/// while the user types, whatever it says then.
class PanelOscLayout {
  const PanelOscLayout._({
    required this.width,
    required this.line,
    required this.helpLines,
    required this.addressHeight,
    required this.groupLines,
    required this.valueLine,
    required this.valueRows,
    required this.valuesScroll,
    required this.placeLines,
    required this.maxHeight,
  });

  /// The layout for an item of [kind] in the window around [context].
  factory PanelOscLayout.of(BuildContext context, LibraryKind kind) {
    final maxHeight =
        MediaQuery.sizeOf(context).height -
        2 * (PanelPopover.edgeMargin + PanelPopover.padding);
    final whole = PanelOscLayout._measure(
      context,
      kind,
      PanelOscForm.width,
      maxHeight,
    );
    return whole.scrolls
        ? PanelOscLayout._measure(
            context,
            kind,
            PanelOscForm.width - thumbLane,
            maxHeight,
          )
        : whole;
  }

  factory PanelOscLayout._measure(
    BuildContext context,
    LibraryKind kind,
    double width,
    double maxHeight,
  ) {
    final t = AppText.of(context);
    final scaler = MediaQuery.textScalerOf(context);
    final base = DefaultTextStyle.of(context).style;

    TextPainter painter(InlineSpan span) => TextPainter(
      text: TextSpan(style: base, children: [span]),
      textDirection: Directionality.of(context),
      textScaler: scaler,
    );
    int lines(InlineSpan span, double maxWidth) {
      final p = painter(span)..layout(maxWidth: maxWidth);
      final count = p.computeLineMetrics().length;
      p.dispose();
      return count;
    }

    double widthOf(String text) {
      final p = painter(TextSpan(text: text, style: _valueStyle(t)))..layout();
      final w = p.width;
      p.dispose();
      return w;
    }

    TextSpan help(String text) => TextSpan(text: text, style: _helpStyle(t));

    final widths = [
      for (final word in _listed(panelOscValues(kind))) widthOf(word),
    ];
    int rows(double maxWidth) {
      var count = 1;
      var run = 0.0;
      for (final w in widths) {
        final next = run == 0 ? w : run + scaler.scale(valueGap) + w;
        if (next > maxWidth && run > 0) {
          count++;
          run = w;
        } else {
          run = next;
        }
      }
      return count;
    }

    final fits = rows(width) <= maxValueRows;
    return PanelOscLayout._(
      width: width,
      line: scaler.scale(12.5) * _ratio(18, 12.5),
      helpLines: [
        lines(help(_standingLine), width),
        // The messages with a text of their own; a taken name is cut to these
        // lines, whatever the names in it.
        for (final p in OscNameProblem.values)
          if (p != OscNameProblem.taken)
            lines(help(oscNameIssueText(OscNameIssue(p))), width - 20),
      ].reduce(math.max),
      addressHeight: math.max(
        48,
        2 * scaler.scale(12) * _ratio(17, 12) + 2 * 7,
      ),
      groupLines: lines(_groupLine(t), width),
      valueLine: scaler.scale(12) * _ratio(18, 12),
      valueRows: fits ? rows(width) : maxValueRows,
      valuesScroll: !fits,
      placeLines: lines(help(panelOscValuePlace(kind)), width),
      maxHeight: maxHeight,
    );
  }

  /// The most rows of values before the list scrolls.
  static const int maxValueRows = 4;

  /// Between two values, about a space of their font.
  static const double valueGap = 7;

  /// What a scrollbar's thumb takes from the width beside it.
  static const double thumbLane = 12;

  /// Between a label and what it names, and between that and its help line.
  static const double gap = 6;

  /// Between two parts of the form.
  static const double sectionGap = 14;

  /// The width of the texts.
  final double width;

  /// The height of a line of help, and of a label.
  final double line;
  final int helpLines;

  /// The address box: always room for two lines.
  final double addressHeight;
  final int groupLines;
  final double valueLine;
  final int valueRows;
  final bool valuesScroll;
  final int placeLines;

  /// What the window leaves for the form; past it the form scrolls.
  final double maxHeight;

  double get valuesHeight => valueRows * valueLine;

  /// The whole form.
  double get contentHeight =>
      3 * (line + gap) +
      dialogFieldHeight +
      gap +
      helpLines * line +
      sectionGap +
      addressHeight +
      gap +
      groupLines * line +
      sectionGap +
      valuesHeight +
      gap +
      placeLines * line;

  bool get scrolls => contentHeight > maxHeight;

  /// The form as the popover shows it.
  double get height => math.min(contentHeight, maxHeight);
}

/// The OSC name of a Library item in a popover: the name as a field, the
/// address it makes, and what the item takes. [text] is the caller's: it keeps
/// or drops what was typed however the popover closes.
///
/// A message takes the place of the standing line under the field, so nothing
/// moves. What is wrong with a name shows at once; what is only unfinished (no
/// name yet, a hyphen at an end) shows once Enter has asked for it ([asked]).
class PanelOscForm extends ConsumerStatefulWidget {
  const PanelOscForm({
    super.key,
    required this.itemId,
    required this.kind,
    required this.layout,
    required this.text,
    required this.focusNode,
    required this.guard,
    required this.asked,
    required this.onChanged,
    required this.onSubmit,
  });

  final String itemId;
  final LibraryKind kind;
  final PanelOscLayout layout;
  final TextEditingController text;
  final FocusNode focusNode;

  /// Drops the repeats of the key that opened the popover: a held Space would
  /// replace the name, a held Enter would close it again.
  final ActivationKeyGuard guard;
  final bool asked;
  final VoidCallback onChanged;

  /// Enter.
  final VoidCallback onSubmit;

  /// The popover's form width: 316 px with its padding.
  static const double width = 292;

  @override
  ConsumerState<PanelOscForm> createState() => _PanelOscFormState();
}

class _PanelOscFormState extends ConsumerState<PanelOscForm> {
  final _scroll = ScrollController();
  final _values = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    _values.dispose();
    super.dispose();
  }

  PanelOscLayout get _layout => widget.layout;

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (widget.guard.onKeyEvent(node, event) == KeyEventResult.handled) {
      return KeyEventResult.handled;
    }
    if (event is KeyDownEvent &&
        (event.logicalKey == LogicalKeyboardKey.enter ||
            event.logicalKey == LogicalKeyboardKey.numpadEnter)) {
      widget.onSubmit();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final panel = ref.watch(commandPanelProvider);
    // A click on the form's own texts is no click elsewhere: the field keeps
    // the focus, so Enter still saves.
    return TextFieldTapRegion(
      child: ListenableBuilder(
        listenable: widget.text,
        builder: (context, _) {
          final name = widget.text.text;
          final issue = oscNameIssue(panel, widget.itemId, name);
          final shown =
              issue != null && (widget.asked || !issue.problem.unfinished)
              ? issue
              : null;
          final form = SizedBox(
            width: _layout.width,
            child: _form(context, name, shown),
          );
          if (!_layout.scrolls) return form;
          return SizedBox(
            height: _layout.height,
            child: _scrolling(_scroll, form),
          );
        },
      ),
    );
  }

  /// [child] under a thumb in a lane of its own, with the soft edges.
  Widget _scrolling(ScrollController controller, Widget child) => AppScrollbar(
    controller: controller,
    thumbVisibility: true,
    child: ScrollFade(
      child: SingleChildScrollView(
        controller: controller,
        padding: const EdgeInsets.only(right: PanelOscLayout.thumbLane),
        child: child,
      ),
    ),
  );

  Widget _form(BuildContext context, String name, OscNameIssue? shown) {
    final t = AppText.of(context);
    final cs = Theme.of(context).colorScheme;
    const gap = SizedBox(height: PanelOscLayout.gap);
    const sectionGap = SizedBox(height: PanelOscLayout.sectionGap);

    Widget label(String text) => SizedBox(
      height: _layout.line,
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: t.label.copyWith(height: _ratio(18, 12.5)),
      ),
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        label('OSC name'),
        gap,
        // The menu around the form takes the arrow keys to move the focus: in a
        // field they move the caret. They also stop Enter on its way up, so the
        // form listens for it under them.
        DefaultTextEditingShortcuts(
          child: Focus(
            canRequestFocus: false,
            skipTraversal: true,
            onKeyEvent: _onKey,
            child: TextField(
              key: ValueKey('panel-osc-field-${widget.itemId}'),
              controller: widget.text,
              focusNode: widget.focusNode,
              style: monoFieldStyle,
              cursorColor: shown == null ? null : cs.error,
              decoration: dialogFieldDecoration(context, error: shown != null),
              // A name copied from a Windows program can end in `\r\n`; the
              // field itself drops only the `\n`, and the rest is not seen.
              inputFormatters: [FilteringTextInputFormatter.deny('\r')],
              onChanged: (_) => widget.onChanged(),
              // In place of the field's own way, which leaves it.
              onEditingComplete: widget.onSubmit,
            ),
          ),
        ),
        gap,
        SizedBox(
          key: ValueKey('panel-osc-help-${widget.itemId}'),
          height: _layout.helpLines * _layout.line,
          child: DefaultTextStyle.merge(
            style: TextStyle(height: _ratio(18, 12.5)),
            child: Semantics(
              liveRegion: shown != null,
              child: FieldHelp(
                shown == null ? _standingLine : oscNameIssueText(shown),
                tone: shown == null ? FieldHelpTone.muted : FieldHelpTone.error,
                maxLines: _layout.helpLines,
              ),
            ),
          ),
        ),
        sectionGap,
        label('OSC address'),
        gap,
        _AddressBox(
          key: ValueKey('panel-osc-address-${widget.itemId}'),
          name: name,
          usable: shown == null,
          width: _layout.width,
          height: _layout.addressHeight,
        ),
        gap,
        SizedBox(
          height: _layout.groupLines * _layout.line,
          child: Text.rich(_groupLine(t)),
        ),
        sectionGap,
        label('Values'),
        gap,
        SizedBox(
          key: ValueKey('panel-osc-values-${widget.itemId}'),
          height: _layout.valuesHeight,
          child: _valuesOf(context),
        ),
        gap,
        SizedBox(
          height: _layout.placeLines * _layout.line,
          child: Text(panelOscValuePlace(widget.kind), style: _helpStyle(t)),
        ),
      ],
    );
  }

  Widget _valuesOf(BuildContext context) {
    final t = AppText.of(context);
    final style = _valueStyle(t);
    switch (widget.kind) {
      case ActionKind():
        return Text('None', style: t.body.copyWith(height: _ratio(18, 14)));
      case final ValueKind number:
        return Text(number.rangeText, style: style);
      case ToggleKind() || ChoiceKind() || StepKind():
        final values = panelOscValues(widget.kind);
        // A text of its own for each: a name has hyphens, where a line of text
        // would break inside it.
        final list = Semantics(
          label: values.join(', '),
          excludeSemantics: true,
          child: Wrap(
            spacing: MediaQuery.textScalerOf(context)
                .scale(PanelOscLayout.valueGap),
            children: [
              for (final word in _listed(values))
                SizedBox(
                  height: _layout.valueLine,
                  child: Text(word, style: style),
                ),
            ],
          ),
        );
        return _layout.valuesScroll ? _scrolling(_values, list) : list;
    }
  }
}

/// The address the name makes, in a box with room for two lines. An address
/// that is not to be had is struck through; without a name the box says how to
/// get one.
class _AddressBox extends StatelessWidget {
  const _AddressBox({
    super.key,
    required this.name,
    required this.usable,
    required this.width,
    required this.height,
  });

  final String name;
  final bool usable;
  final double width;
  final double height;

  static const double _inset = 10;

  @override
  Widget build(BuildContext context) {
    final t = AppText.of(context);
    final style = _addressStyle(t);
    final muted = style.copyWith(color: t.tertiary);
    final address = panelOscAddress(name);
    final painter = TextPainter(
      text: TextSpan(
        text: address,
        style: DefaultTextStyle.of(context).style.merge(style),
      ),
      maxLines: 2,
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout(maxWidth: width - 2 * _inset);
    final cut = painter.didExceedMaxLines;
    painter.dispose();
    return CustomTooltip(
      message: address,
      monoMessage: true,
      maxWidth: 420,
      enabled: cut,
      child: Container(
        height: height,
        padding: const EdgeInsets.symmetric(horizontal: _inset),
        alignment: Alignment.centerLeft,
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainer,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          name.isEmpty ? 'Type a name to get the address' : address,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: name.isEmpty
              ? muted
              : usable
              ? style
              : muted.copyWith(
                  decoration: TextDecoration.lineThrough,
                  decorationColor: t.tertiary,
                ),
        ),
      ),
    );
  }
}
