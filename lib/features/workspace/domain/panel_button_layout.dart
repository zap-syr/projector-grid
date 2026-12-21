/// How a Choice item shown as buttons is laid out on the panel: pure, so the
/// rule is tested without a widget.
library;

/// The most buttons one item shows.
const int kMaxPanelButtons = 10;

/// The most buttons in a row for labels of word length.
const int _wordsPerRow = 4;

/// The most buttons in a row when every label is one or two characters
/// (`1` to `10`).
const int _shortPerRow = 5;

/// What a button reads: the number alone for `Memory 3`, so the ten lens
/// memories fit in two rows; the option's own label otherwise.
String panelButtonLabel(String optionLabel) {
  final m = RegExp(r'^Memory (\d+)$').firstMatch(optionLabel);
  return m == null ? optionLabel : m.group(1)!;
}

/// How many equal-width buttons stand in a row of [labels]: up to four, up
/// to five when every label is one or two characters, fewer when a label
/// does not fit its button, but never fewer than two (one only for a single
/// button). [fits] says whether a label fits a button when [perRow] share the
/// row; the caller measures it with the real font and width.
///
/// A button never stands alone in a wider row than there are buttons: three
/// buttons share three columns, not four.
int panelButtonsPerRow(
  List<String> labels,
  bool Function(String label, int perRow) fits,
) {
  if (labels.length <= 1) return 1;
  final short = labels.every((l) => l.length <= 2);
  var perRow = labels.length < (short ? _shortPerRow : _wordsPerRow)
      ? labels.length
      : (short ? _shortPerRow : _wordsPerRow);
  while (perRow > 2 && !labels.every((l) => fits(l, perRow))) {
    perRow--;
  }
  return perRow;
}
