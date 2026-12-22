import '../custom_command.dart';
import 'library_entry.dart';

/// [base] when it is free, else `base-2`, `base-3`, and so on, until the name
/// is not in [taken]. An empty [base] reads as `item`.
String uniqueSlug(String base, Set<String> taken) {
  final root = base.isEmpty ? 'item' : base;
  if (!taken.contains(root)) return root;
  var n = 2;
  while (taken.contains('$root-$n')) {
    n++;
  }
  return '$root-$n';
}

/// The OSC name of an option, made from its label with the rule that names
/// custom commands, except for dots: a dot between two digits is a hyphen
/// (`2.2` is `2-2`) and any other dot goes (`Rec.709` is `rec709`,
/// `DICOM sim.` is `dicom-sim`).
String optionSlugOf(String label) => CustomCommand.slugOf(
  label
      .replaceAllMapped(RegExp(r'(\d)\.(?=\d)'), (m) => '${m.group(1)}-')
      .replaceAll('.', ''),
);

/// The OSC name of every option of a choice by its id, in order, never the
/// same twice within an entry. An option whose label gives a name that is
/// taken (the lamp sets of different models) is named by its id instead: a
/// number added to the label would read as part of it, `lamp-1-2` as lamps 1
/// and 2 rather than the second "Lamp 1".
Map<String, String> optionOscSlugs(ChoiceKind kind) {
  final taken = <String>{};
  final slugs = <String, String>{};
  for (final o in kind.options) {
    final byLabel = optionSlugOf(o.label);
    final slug = uniqueSlug(taken.contains(byLabel) ? o.id : byLabel, taken);
    taken.add(slug);
    slugs[o.id] = slug;
  }
  return slugs;
}
