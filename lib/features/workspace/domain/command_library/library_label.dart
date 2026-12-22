import 'library_catalog.dart';
import 'library_entry.dart';

/// Every command string the Library can send, with the label the Event Log
/// shows for it. A string two entries share keeps the first one's label.
final Map<String, String> _labelsByCommand = _buildLabels();

Map<String, String> _buildLabels() {
  final labels = <String, String>{};
  for (final entry in kLibraryCatalog) {
    switch (entry.kind) {
      case ActionKind(:final command):
        labels.putIfAbsent(command, () => entry.name);
      case ToggleKind(:final on, :final off):
        labels.putIfAbsent(on, () => '${entry.name}: On');
        labels.putIfAbsent(off, () => '${entry.name}: Off');
      case ChoiceKind(:final options):
        for (final o in options) {
          labels.putIfAbsent(o.command, () => '${entry.name}: ${o.label}');
        }
      case StepKind(:final minus, :final plus):
        for (final step in [minus, plus]) {
          labels.putIfAbsent(step.command, () => '${entry.name}: ${step.word}');
        }
      // A number is read back from the command instead.
      case ValueKind():
        break;
    }
  }
  return labels;
}

final List<(String, ValueKind)> _values = [
  for (final entry in kLibraryCatalog)
    if (entry.kind case final ValueKind kind) (entry.name, kind),
];

/// The Event Log's label for a command the Library sends (`Film detection:
/// On`, `Gamma: 2.2`, `Contrast: 40`), or null for any other command.
String? libraryCommandLabel(String command) {
  final label = _labelsByCommand[command];
  if (label != null) return label;
  for (final (name, kind) in _values) {
    final number = kind.numberIn(command);
    if (number != null) return '$name: ${kind.text(number)}';
  }
  return null;
}
