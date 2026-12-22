import 'package:material_ui/material_ui.dart';

import '../../../../../core/theme/app_theme.dart';
import '../../../domain/library_search.dart' show libraryMatchRanges;

/// The words of the find bar's query, for the names under it to tint. Only
/// the results of a search provide one; outside it nothing is tinted.
class PanelMarkScope extends InheritedWidget {
  const PanelMarkScope({super.key, required this.words, required super.child});

  final List<String> words;

  /// The words to tint here; none outside a search.
  static List<String> of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PanelMarkScope>()?.words ??
      const [];

  @override
  bool updateShouldNotify(PanelMarkScope old) => !_sameWords(words, old.words);

  static bool _sameWords(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

/// The tint behind a found word: the primary colour at a soft alpha, a little
/// stronger on the dark theme.
Color panelMarkColor(BuildContext context) {
  final theme = Theme.of(context);
  return theme.colorScheme.primary.withValues(
    alpha: theme.brightness == Brightness.dark ? 0.22 : 0.18,
  );
}

/// [text] as spans, the parts that hold one of [words] on a rounded tint. The
/// parts are inline widgets so the tint has its corners; the text colour and
/// size are the surrounding ones.
///
/// A switched-off name stays dimmed as a whole: a label says so by the
/// disabled colour in [style], a button, which colours its own text, by [off].
List<InlineSpan> panelMarkedSpans(
  BuildContext context,
  String text,
  List<String> words, {
  TextStyle? style,
  bool off = false,
}) {
  if (words.isEmpty || text.isEmpty) {
    return [TextSpan(text: text, style: style)];
  }
  final color = panelMarkColor(context);
  // Else a found word takes the primary text colour, also inside a
  // secondary-coloured lead-in.
  final found = off || style?.color == AppText.of(context).disabled
      ? style
      : (style ?? const TextStyle()).copyWith(
          color: Theme.of(context).colorScheme.onSurface,
        );
  final spans = <InlineSpan>[];
  var from = 0;
  for (final (start, end) in libraryMatchRanges(text, words)) {
    if (start > from) {
      spans.add(TextSpan(text: text.substring(from, start), style: style));
    }
    spans.add(
      WidgetSpan(
        alignment: PlaceholderAlignment.baseline,
        baseline: TextBaseline.alphabetic,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(3),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 1),
            child: Text(
              text.substring(start, end),
              maxLines: 1,
              softWrap: false,
              style: found,
            ),
          ),
        ),
      ),
    );
    from = end;
  }
  if (from < text.length) {
    spans.add(TextSpan(text: text.substring(from), style: style));
  }
  return spans;
}
