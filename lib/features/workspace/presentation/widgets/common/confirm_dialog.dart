import 'package:flutter/rendering.dart' show OverflowBoxFit;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../core/theme/app_theme.dart';
import '../custom_tooltip.dart';
import '../network_setup/press_lock.dart';
import 'app_scrollbar.dart';
import 'ring_focus.dart';
import 'scroll_fade.dart';

/// One consequence in a [ConfirmDialog]'s "What changes" box: [lead] in
/// bold (or monospace for an address), then the rest of the sentence.
class ConfirmChange {
  const ConfirmChange({
    required this.icon,
    required this.lead,
    this.rest = '',
    this.monoLead = false,
    this.oneLine = false,
  });

  /// Null leaves the icon's place empty: a row that belongs to the one above.
  final IconData? icon;
  final String lead;
  final String rest;
  final bool monoLead;

  /// The row stays one line: cut with an ellipsis, the whole text in a
  /// tooltip when it is cut (an address).
  final bool oneLine;
}

enum ConfirmActionKind { text, filled, destructive }

class ConfirmAction<T> {
  const ConfirmAction({
    required this.label,
    required this.value,
    this.kind = ConfirmActionKind.text,
  });

  final String label;
  final T value;
  final ConfirmActionKind kind;
}

final _arrowKeys = {
  LogicalKeyboardKey.arrowUp,
  LogicalKeyboardKey.arrowDown,
  LogicalKeyboardKey.arrowLeft,
  LogicalKeyboardKey.arrowRight,
};

/// The keys whose repeats a [ConfirmDialog.guardPresses] dialog swallows: the
/// one that opened it may still be held, and a repeat would press the focused
/// button (Enter, Space) or walk the focus off it (the arrows).
final _guardedRepeatKeys = {
  LogicalKeyboardKey.enter,
  LogicalKeyboardKey.numpadEnter,
  LogicalKeyboardKey.space,
  LogicalKeyboardKey.escape,
  ..._arrowKeys,
};

/// True while [_dropEscapeRepeats] is registered, so it never is twice.
bool _escapeHoldWatched = false;

/// Call right after a question was answered with Esc. The dialog's State is
/// gone by the next repeat, so the swallowing lives here: until Esc is let go
/// its repeats are dropped before they reach what is under the question (a
/// dialog below, the workspace shortcuts). A new press passes.
void _swallowHeldEscape() {
  if (_escapeHoldWatched ||
      !HardwareKeyboard.instance.isLogicalKeyPressed(
        LogicalKeyboardKey.escape,
      )) {
    return;
  }
  _escapeHoldWatched = true;
  FocusManager.instance.addEarlyKeyEventHandler(_dropEscapeRepeats);
}

KeyEventResult _dropEscapeRepeats(KeyEvent event) {
  if (event.logicalKey != LogicalKeyboardKey.escape) {
    return KeyEventResult.ignored;
  }
  // A new press, the release, or a repeat of a key that is no longer down
  // (the window lost focus) ends the hold.
  if (event is KeyRepeatEvent &&
      HardwareKeyboard.instance.isLogicalKeyPressed(
        LogicalKeyboardKey.escape,
      )) {
    return KeyEventResult.handled;
  }
  _escapeHoldWatched = false;
  FocusManager.instance.removeEarlyKeyEventHandler(_dropEscapeRepeats);
  return KeyEventResult.ignored;
}

/// One projector in a [ConfirmDialog]'s list of targets: its model and its
/// address, which tell projectors apart, so a row that is too narrow cuts the
/// model and never the address.
class ConfirmTarget {
  const ConfirmTarget({
    required String model,
    required this.address,
    this.locked = false,
  }) : model = model == address ? '' : model;

  /// Empty when the projector has no model of its own to show.
  final String model;
  final String address;

  /// The row carries a quiet "Locked" tag.
  final bool locked;

  /// The row as one string: `RZ34K (192.168.0.15)`.
  String get label => model.isEmpty ? address : '$model ($address)';
}

/// The one confirmation layout of the app: round icon, title, a short line,
/// an optional list of the projectors it is about or "What changes" box and
/// the buttons. No title bar and no close button: it is answered with the
/// buttons or Esc (which returns null, or [escapeValue] when it is set).
class ConfirmDialog<T> extends StatefulWidget {
  const ConfirmDialog({
    super.key,
    required this.icon,
    required this.title,
    required this.actions,
    this.subtitle,
    this.changes = const [],
    this.targets = const [],
    this.destructive = false,
    this.monoSubtitle = false,
    this.details = const [],
    this.subtitleLocked,
    this.guardPresses = false,
    this.escapeValue,
  });

  final IconData icon;
  final String title;
  final String? subtitle;

  /// The subtitle in Plex Mono: it names a projector by model and address.
  final bool monoSubtitle;

  /// A quiet "Locked" tag at the end of the subtitle line, as on a row of the
  /// target list: null for none, false for a place kept for it (the subtitle
  /// wraps as it will with the tag) and true to show it. The tag takes no
  /// height of its own, so it can come and go while the question is open
  /// without moving the buttons.
  final bool? subtitleLocked;

  /// Lines in the description style under the subtitle, one each: a mono
  /// subtitle that names a thing and the sentences that say what is wrong
  /// with it.
  final List<String> details;
  final List<ConfirmChange> changes;

  /// The projectors the command goes to, one Plex Mono row each (model and
  /// address), under a count. Up to [targetRowsShown] rows the box is as tall
  /// as its rows; with more it shows that many and a peek of the next and
  /// scrolls, so the dialog is as tall for 6 projectors as for 48. Page Up
  /// and Page Down scroll the list while a button keeps the focus.
  final List<ConfirmTarget> targets;
  final List<ConfirmAction<T>> actions;

  /// Error-coloured icon; the neutral variant uses the primary colour.
  final bool destructive;

  /// For a question the operator's own hand can answer by accident: it opens
  /// under the pointer (the second click of a double click) or from a key
  /// that is still held. For the double-click interval the buttons and the
  /// barrier do nothing, and repeats of Enter, Space, Esc and the arrows are
  /// swallowed so they neither press the primary button nor move the focus.
  final bool guardPresses;

  /// What Esc answers with: the value of the Cancel action. For a question
  /// shown with a barrier that is not dismissible, where Flutter's own Esc
  /// does nothing. Null keeps Esc as it is (it pops with null when the barrier
  /// is dismissible); only Esc changes, no other key and no button.
  final T? escapeValue;

  /// Rows of [targets] shown before the list scrolls.
  static const int targetRowsShown = 5;

  @override
  State<ConfirmDialog<T>> createState() => _ConfirmDialogState<T>();
}

class _ConfirmDialogState<T> extends State<ConfirmDialog<T>> {
  late final PressLock _openLock;

  /// The target list's, held here so the keyboard can scroll it too.
  final _targetsScroll = ScrollController();

  @override
  void initState() {
    super.initState();
    // Not a lazy initializer: the interval runs from the moment of opening.
    _openLock = PressLock(locked: widget.guardPresses);
  }

  @override
  void dispose() {
    _openLock.dispose();
    _targetsScroll.dispose();
    super.dispose();
  }

  void _pop([T? value]) {
    if (_openLock.locked) return;
    Navigator.of(context).pop(value);
  }

  /// Esc has answered; a second event before the route is gone pops nothing.
  bool _escaped = false;

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    // Esc answers at once even inside the open interval: it cancels, so there
    // is nothing to guard, and a pop scope below would only delay it.
    if (event.logicalKey == LogicalKeyboardKey.escape) {
      if (event is KeyRepeatEvent) return KeyEventResult.handled;
      if (event is! KeyDownEvent) return KeyEventResult.ignored;
      if (!_escaped) {
        _escaped = true;
        _swallowHeldEscape();
        Navigator.of(context).pop(widget.escapeValue);
      }
      return KeyEventResult.handled;
    }
    // The rest is the guard's; an Esc-only question leaves every other key
    // as it was.
    if (!widget.guardPresses) return KeyEventResult.ignored;
    if (event is KeyRepeatEvent &&
        _guardedRepeatKeys.contains(event.logicalKey)) {
      return KeyEventResult.handled;
    }
    // Tapping an arrow for fine steps opened this question: a fresh press
    // inside the interval is one more tap of the same hand, and would walk
    // the focus off the primary button.
    if (_openLock.locked &&
        event is KeyDownEvent &&
        _arrowKeys.contains(event.logicalKey)) {
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final t = AppText.of(context);
    final w = widget;
    // A title with nothing under it sits on the icon's middle; with a line
    // under it the title stays at the top, level with the icon's top.
    final centred = w.subtitle == null && w.details.isEmpty;
    Widget content = ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 440),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 24, 24, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: centred
                  ? CrossAxisAlignment.center
                  : CrossAxisAlignment.start,
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: w.destructive
                        ? cs.errorContainer
                        : cs.primaryContainer,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    w.icon,
                    size: 20,
                    color: w.destructive ? cs.error : cs.onPrimaryContainer,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(w.title, style: t.dialogTitle),
                      if (w.subtitle != null) ...[
                        const SizedBox(height: 4),
                        if (w.subtitleLocked != null)
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Flexible(
                                child: Text(w.subtitle!, style: t.monoSmall),
                              ),
                              const SizedBox(width: 8),
                              // Always laid out, shown or not, so the width
                              // the address wraps at never changes; and in a
                              // zero-height slot that overflows downwards, so
                              // the tag never makes the line taller. It sits
                              // level with the first line of the address.
                              SizedBox(
                                height: 0,
                                child: OverflowBox(
                                  maxHeight: 24,
                                  alignment: Alignment.topLeft,
                                  fit: OverflowBoxFit.deferToChild,
                                  child: Visibility(
                                    visible: w.subtitleLocked!,
                                    maintainSize: true,
                                    maintainAnimation: true,
                                    maintainState: true,
                                    child: const _LockedTag(),
                                  ),
                                ),
                              ),
                            ],
                          )
                        else
                          Text(
                            w.subtitle!,
                            style: w.monoSubtitle ? t.monoSmall : t.description,
                          ),
                      ],
                      if (w.details.isNotEmpty) ...[
                        SizedBox(height: w.subtitle == null ? 4 : 6),
                        for (final line in w.details)
                          Text(line, style: t.description),
                      ],
                    ],
                  ),
                ),
              ],
            ),
            if (w.targets.isNotEmpty) ...[
              const SizedBox(height: 18),
              _TargetsBox(targets: w.targets, controller: _targetsScroll),
            ],
            if (w.changes.isNotEmpty) ...[
              const SizedBox(height: 18),
              WhatChangesBox(changes: w.changes),
            ],
            const SizedBox(height: 22),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                for (final (i, a) in w.actions.indexed) ...[
                  if (i > 0) const SizedBox(width: 8),
                  _button(context, a),
                ],
              ],
            ),
          ],
        ),
      ),
    );
    if (w.targets.length > ConfirmDialog.targetRowsShown) {
      // Page Up and Page Down act on the primary scroll controller of the
      // focused widget, and the focus is on a button, not in the list; the
      // arrows stay free for the lens steps.
      content = PrimaryScrollController(
        controller: _targetsScroll,
        automaticallyInheritForPlatforms: TargetPlatform.values.toSet(),
        child: content,
      );
    }
    if (w.guardPresses) {
      content = PopScope(
        canPop: false,
        // The barrier. Esc is answered in [_onKey].
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _pop();
        },
        child: Focus(
          canRequestFocus: false,
          skipTraversal: true,
          onKeyEvent: _onKey,
          child: content,
        ),
      );
    } else if (w.escapeValue != null) {
      content = Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onKeyEvent: _onKey,
        child: content,
      );
    }
    return Dialog(clipBehavior: Clip.antiAlias, child: content);
  }

  Widget _button(BuildContext context, ConfirmAction<T> a) {
    void pop() => _pop(a.value);
    final cs = Theme.of(context).colorScheme;
    // The ring is the focus look of all three kinds, the red one too. The
    // autofocused primary shows it only when the keyboard opened the dialog.
    return RingFocus(
      radius: RingFocus.buttonRadius,
      child: switch (a.kind) {
        ConfirmActionKind.text => TextButton(
          style: RingFocus.style(),
          onPressed: pop,
          child: Text(a.label),
        ),
        ConfirmActionKind.filled => FilledButton(
          autofocus: true,
          style: RingFocus.style(),
          onPressed: pop,
          child: Text(a.label),
        ),
        ConfirmActionKind.destructive => FilledButton(
          autofocus: true,
          style: RingFocus.style(
            FilledButton.styleFrom(
              backgroundColor: cs.error,
              foregroundColor: cs.onError,
            ),
          ),
          onPressed: pop,
          child: Text(a.label),
        ),
      },
    );
  }
}

/// The surface of the boxes inside a confirmation: the "What changes" look.
BoxDecoration _boxDecoration(ColorScheme cs) => BoxDecoration(
  color: cs.surfaceContainerHighest,
  borderRadius: BorderRadius.circular(12),
  border: Border.all(color: cs.outlineVariant),
);

/// The projectors a command goes to: a count and one row each.
class _TargetsBox extends StatelessWidget {
  const _TargetsBox({required this.targets, required this.controller});

  final List<ConfirmTarget> targets;

  /// The list's, when it scrolls.
  final ScrollController controller;

  /// One row; the list is [ConfirmDialog.targetRowsShown] and a half of them
  /// tall when it scrolls, so the sixth row peeks.
  static const double rowHeight = 28;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final t = AppText.of(context);
    final scrolls = targets.length > ConfirmDialog.targetRowsShown;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: _boxDecoration(cs),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          // Board-style count: the locked ones are named while there are any.
          Text(
            targets.any((x) => x.locked)
                ? '${targets.length} projectors, '
                      '${targets.where((x) => x.locked).length} locked'
                : '${targets.length} projectors',
            style: t.label,
          ),
          const SizedBox(height: 8),
          if (!scrolls)
            for (final target in targets) _TargetRow(target: target)
          else
            SizedBox(
              height: rowHeight * (ConfirmDialog.targetRowsShown + 0.5),
              child: AppScrollbar(
                controller: controller,
                thumbVisibility: true,
                child: ScrollFade(
                  child: ListView.builder(
                    controller: controller,
                    padding: EdgeInsets.zero,
                    itemExtent: rowHeight,
                    itemCount: targets.length,
                    itemBuilder: (_, i) => _TargetRow(
                      target: targets[i],
                      // Clear of the scrollbar's thumb.
                      endInset: 10,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _TargetRow extends StatelessWidget {
  const _TargetRow({required this.target, this.endInset = 0});

  final ConfirmTarget target;
  final double endInset;

  @override
  Widget build(BuildContext context) {
    final t = AppText.of(context);
    final style = t.mono;
    final label = target.label;
    return SizedBox(
      height: _TargetsBox.rowHeight,
      child: Padding(
        padding: EdgeInsets.only(right: endInset),
        child: Row(
          children: [
            Expanded(
              child: LayoutBuilder(
                builder: (context, box) {
                  // Measured with the ambient font: an AppText style carries
                  // none.
                  final painter = TextPainter(
                    text: TextSpan(
                      text: label,
                      style: DefaultTextStyle.of(context).style.merge(style),
                    ),
                    textDirection: Directionality.of(context),
                    textScaler: MediaQuery.textScalerOf(context),
                    maxLines: 1,
                  )..layout();
                  final cut = painter.width > box.maxWidth;
                  painter.dispose();
                  return CustomTooltip(
                    enabled: cut,
                    insideDialog: true,
                    monoMessage: true,
                    message: label,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      // The model gives way, the address never does: it is
                      // what tells two projectors of one model apart.
                      child: target.model.isEmpty
                          ? Text(
                              target.address,
                              maxLines: 1,
                              softWrap: false,
                              style: style,
                            )
                          : Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Flexible(
                                  child: Text(
                                    target.model,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: style,
                                  ),
                                ),
                                Text(
                                  ' (${target.address})',
                                  maxLines: 1,
                                  softWrap: false,
                                  style: style,
                                ),
                              ],
                            ),
                    ),
                  );
                },
              ),
            ),
            if (target.locked) ...[
              const SizedBox(width: 8),
              const _LockedTag(),
            ],
          ],
        ),
      ),
    );
  }
}

/// The quiet tag of a projector whose lens is locked, so a lens command skips
/// it: a small lock and the word, in the caption colour.
class _LockedTag extends StatelessWidget {
  const _LockedTag();

  @override
  Widget build(BuildContext context) {
    final t = AppText.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.lock_outline, size: 14, color: t.tertiary),
        const SizedBox(width: 5),
        Text('Locked', style: t.caption),
      ],
    );
  }
}

/// A change row kept to [maxLines]: cut with an ellipsis, with the whole text
/// in a tooltip only when it is cut.
class _CutChange extends StatelessWidget {
  const _CutChange({required this.text, this.maxLines = 1, this.mono = false});

  final TextSpan text;
  final int maxLines;

  /// The tooltip is in Plex Mono, as the text is.
  final bool mono;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final painter = TextPainter(
          text: TextSpan(
            style: DefaultTextStyle.of(context).style,
            children: [text],
          ),
          maxLines: maxLines,
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
        )..layout(maxWidth: constraints.maxWidth);
        final cut = painter.didExceedMaxLines;
        painter.dispose();
        return CustomTooltip(
          message: text.toPlainText(),
          enabled: cut,
          monoMessage: mono,
          insideDialog: true,
          child: Text.rich(
            text,
            maxLines: maxLines,
            overflow: TextOverflow.ellipsis,
          ),
        );
      },
    );
  }
}

/// The "What changes" box of a confirmation: a heading and one row for each
/// change.
class WhatChangesBox extends StatelessWidget {
  WhatChangesBox({super.key, required List<ConfirmChange> changes})
    : sets = [changes],
      shown = 0,
      _choice = false;

  /// For a dialog that asks which of several things to do: the changes of the
  /// [shown] one, in a box as tall as the tallest of the [sets], so another
  /// pick moves nothing under it. A row takes two lines at most.
  const WhatChangesBox.choice({
    super.key,
    required this.sets,
    required this.shown,
  }) : _choice = true;

  final List<List<ConfirmChange>> sets;
  final int shown;
  final bool _choice;

  static const double _rowHeight = 20;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final t = AppText.of(context);
    return Container(
      padding: _choice
          ? const EdgeInsets.fromLTRB(13, 11, 13, 9)
          : const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: _boxDecoration(cs),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('What changes', style: t.label),
          IndexedStack(
            index: shown,
            children: [
              for (final changes in sets)
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [for (final c in changes) ..._row(context, t, c)],
                ),
            ],
          ),
        ],
      ),
    );
  }

  List<Widget> _row(BuildContext context, AppText t, ConfirmChange c) {
    // The least height of a row: one without an icon in another font is as
    // tall as the others.
    final height = _choice
        ? MediaQuery.textScalerOf(context).scale(_rowHeight)
        : 0.0;
    return [
      SizedBox(
        height: _choice
            ? 8
            : c.oneLine
            ? 6
            : 10,
      ),
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.only(top: _choice ? (height - 16) / 2 : 2),
            child: c.icon == null
                ? const SizedBox(width: 16, height: 16)
                : Icon(c.icon, size: 16, color: t.secondary),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: height),
              child: Align(
                alignment: Alignment.centerLeft,
                heightFactor: 1,
                child: _text(t, c),
              ),
            ),
          ),
        ],
      ),
    ];
  }

  Widget _text(AppText t, ConfirmChange c) {
    if (c.oneLine) {
      return _CutChange(
        text: TextSpan(text: c.lead, style: t.mono),
        mono: true,
      );
    }
    final text = TextSpan(
      style: t.body,
      children: [
        TextSpan(
          text: c.lead,
          style: c.monoLead
              ? t.mono
              : const TextStyle(fontWeight: FontWeight.w600),
        ),
        // A rest that starts with a comma follows the lead directly.
        if (c.rest.isNotEmpty)
          TextSpan(text: c.rest.startsWith(',') ? c.rest : ' ${c.rest}'),
      ],
    );
    return _choice ? _CutChange(text: text, maxLines: 2) : Text.rich(text);
  }
}

/// A two-button destructive confirmation; true only when confirmed. For
/// [guardPresses] see [ConfirmDialog.guardPresses].
Future<bool> confirmDestructive(
  BuildContext context, {
  required String title,
  required String confirmLabel,
  String? subtitle,
  IconData icon = Icons.delete_outline,
  List<ConfirmChange> changes = const [],
  String cancelLabel = 'Cancel',
  bool guardPresses = false,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (_) => ConfirmDialog<bool>(
      icon: icon,
      title: title,
      subtitle: subtitle,
      changes: changes,
      destructive: true,
      guardPresses: guardPresses,
      actions: [
        ConfirmAction(label: cancelLabel, value: false),
        ConfirmAction(
          label: confirmLabel,
          value: true,
          kind: ConfirmActionKind.destructive,
        ),
      ],
    ),
  );
  return result ?? false;
}
