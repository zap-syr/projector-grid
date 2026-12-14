import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../core/theme/app_theme.dart';
import '../custom_tooltip.dart';
import '../network_setup/press_lock.dart';
import 'scroll_fade.dart';

/// One consequence in a [ConfirmDialog]'s "What changes" box: [lead] in
/// bold (or monospace for an address), then the rest of the sentence.
class ConfirmChange {
  const ConfirmChange({
    required this.icon,
    required this.lead,
    this.rest = '',
    this.monoLead = false,
  });

  final IconData icon;
  final String lead;
  final String rest;
  final bool monoLead;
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

/// The one confirmation layout of the app: round icon, title, a short line,
/// an optional list of the projectors it is about or "What changes" box and
/// the buttons. No title bar and no ✕: it is answered with the buttons or Esc
/// (which returns null).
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
    this.detail,
    this.guardPresses = false,
  });

  final IconData icon;
  final String title;
  final String? subtitle;

  /// The subtitle in Plex Mono: it names a projector by model and address.
  final bool monoSubtitle;

  /// A second line in the description style under the subtitle, for a mono
  /// subtitle that names a thing and a sentence that says what is wrong with it.
  final String? detail;
  final List<ConfirmChange> changes;

  /// The projectors the command goes to, one Plex Mono row each (model and
  /// address), under a count. Up to [targetRowsShown] rows the box is as tall
  /// as its rows; with more it shows that many and a peek of the next and
  /// scrolls, so the dialog is as tall for 6 projectors as for 48.
  final List<String> targets;
  final List<ConfirmAction<T>> actions;

  /// Error-coloured icon; the neutral variant uses the primary colour.
  final bool destructive;

  /// For a question the operator's own hand can answer by accident: it opens
  /// under the pointer (the second click of a double click) or from a key
  /// that is still held. For the double-click interval the buttons and the
  /// barrier do nothing, and repeats of Enter, Space, Esc and the arrows are
  /// swallowed so they neither press the primary button nor move the focus.
  final bool guardPresses;

  /// Rows of [targets] shown before the list scrolls.
  static const int targetRowsShown = 5;

  @override
  State<ConfirmDialog<T>> createState() => _ConfirmDialogState<T>();
}

class _ConfirmDialogState<T> extends State<ConfirmDialog<T>> {
  late final PressLock _openLock;

  @override
  void initState() {
    super.initState();
    // Not a lazy initializer: the interval runs from the moment of opening.
    _openLock = PressLock(locked: widget.guardPresses);
  }

  @override
  void dispose() {
    _openLock.dispose();
    super.dispose();
  }

  void _pop([T? value]) {
    if (_openLock.locked) return;
    Navigator.of(context).pop(value);
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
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
    // Esc answers at once even inside the interval: it cancels, so there is
    // nothing to guard, and a pop scope below would only delay it.
    if (event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.escape) {
      Navigator.of(context).pop();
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
    final centred = w.subtitle == null && w.detail == null;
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
                        Text(
                          w.subtitle!,
                          style: w.monoSubtitle ? t.monoSmall : t.description,
                        ),
                      ],
                      if (w.detail != null) ...[
                        SizedBox(height: w.subtitle == null ? 4 : 6),
                        Text(w.detail!, style: t.description),
                      ],
                    ],
                  ),
                ),
              ],
            ),
            if (w.targets.isNotEmpty) ...[
              const SizedBox(height: 18),
              _TargetsBox(targets: w.targets),
            ],
            if (w.changes.isNotEmpty) ...[
              const SizedBox(height: 18),
              _ChangesBox(changes: w.changes),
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
    }
    return Dialog(clipBehavior: Clip.antiAlias, child: content);
  }

  Widget _button(BuildContext context, ConfirmAction<T> a) {
    void pop() => _pop(a.value);
    final cs = Theme.of(context).colorScheme;
    return switch (a.kind) {
      ConfirmActionKind.text => TextButton(
        onPressed: pop,
        child: Text(a.label),
      ),
      ConfirmActionKind.filled => FilledButton(
        autofocus: true,
        onPressed: pop,
        child: Text(a.label),
      ),
      ConfirmActionKind.destructive => FilledButton(
        autofocus: true,
        style: FilledButton.styleFrom(
          backgroundColor: cs.error,
          foregroundColor: cs.onError,
        ),
        onPressed: pop,
        child: Text(a.label),
      ),
    };
  }
}

/// The surface of the boxes inside a confirmation: the "What changes" look.
BoxDecoration _boxDecoration(ColorScheme cs) => BoxDecoration(
  color: cs.surfaceContainerHighest,
  borderRadius: BorderRadius.circular(12),
  border: Border.all(color: cs.outlineVariant),
);

/// The projectors a command goes to: a count and one row each.
class _TargetsBox extends StatefulWidget {
  const _TargetsBox({required this.targets});

  final List<String> targets;

  /// One row; the list is [ConfirmDialog.targetRowsShown] and a half of them
  /// tall when it scrolls, so the sixth row peeks.
  static const double rowHeight = 28;

  @override
  State<_TargetsBox> createState() => _TargetsBoxState();
}

class _TargetsBoxState extends State<_TargetsBox> {
  final _controller = ScrollController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final t = AppText.of(context);
    final targets = widget.targets;
    final scrolls = targets.length > ConfirmDialog.targetRowsShown;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: _boxDecoration(cs),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('${targets.length} projectors', style: t.label),
          const SizedBox(height: 8),
          if (!scrolls)
            for (final label in targets) _TargetRow(label: label)
          else
            SizedBox(
              height:
                  _TargetsBox.rowHeight * (ConfirmDialog.targetRowsShown + 0.5),
              child: Scrollbar(
                controller: _controller,
                thumbVisibility: true,
                child: ScrollFade(
                  child: ListView.builder(
                    controller: _controller,
                    padding: EdgeInsets.zero,
                    itemExtent: _TargetsBox.rowHeight,
                    itemCount: targets.length,
                    itemBuilder: (_, i) => _TargetRow(
                      label: targets[i],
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
  const _TargetRow({required this.label, this.endInset = 0});

  final String label;
  final double endInset;

  @override
  Widget build(BuildContext context) {
    final style = AppText.of(context).mono;
    return SizedBox(
      height: _TargetsBox.rowHeight,
      child: Padding(
        padding: EdgeInsets.only(right: endInset),
        child: LayoutBuilder(
          builder: (context, box) {
            // Measured with the ambient font: an AppText style carries none.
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
              message: label,
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: style,
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _ChangesBox extends StatelessWidget {
  const _ChangesBox({required this.changes});

  final List<ConfirmChange> changes;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final t = AppText.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: _boxDecoration(cs),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('What changes', style: t.label),
          for (final c in changes) ...[
            const SizedBox(height: 10),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Icon(c.icon, size: 16, color: t.secondary),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text.rich(
                    TextSpan(
                      style: t.body,
                      children: [
                        TextSpan(
                          text: c.lead,
                          style: c.monoLead
                              ? t.mono
                              : const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        // A rest that starts with a comma follows the lead
                        // directly.
                        if (c.rest.isNotEmpty)
                          TextSpan(
                            text: c.rest.startsWith(',')
                                ? c.rest
                                : ' ${c.rest}',
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// A two-button destructive confirmation; true only when confirmed.
Future<bool> confirmDestructive(
  BuildContext context, {
  required String title,
  required String confirmLabel,
  String? subtitle,
  IconData icon = Icons.delete_outline,
  List<ConfirmChange> changes = const [],
  String cancelLabel = 'Cancel',
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (_) => ConfirmDialog<bool>(
      icon: icon,
      title: title,
      subtitle: subtitle,
      changes: changes,
      destructive: true,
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
