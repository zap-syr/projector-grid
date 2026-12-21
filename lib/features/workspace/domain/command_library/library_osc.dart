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

/// The OSC name of every option of a choice by its id, in order. Two options
/// with the same label (the lamp sets of different models) get `-2`, `-3`, so
/// a name is never ambiguous within an entry.
Map<String, String> optionOscSlugs(ChoiceKind kind) {
  final taken = <String>{};
  final slugs = <String, String>{};
  for (final o in kind.options) {
    final slug = uniqueSlug(optionSlugOf(o.label), taken);
    taken.add(slug);
    slugs[o.id] = slug;
  }
  return slugs;
}
