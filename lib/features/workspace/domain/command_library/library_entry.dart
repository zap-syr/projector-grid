/// The Library's categories, in the order the category rail lists them.
enum LibraryCategory {
  picture('Picture'),
  displayAndOsd('Display and OSD'),
  shutter('Shutter'),
  inputAndSignal('Input and Signal'),
  lens('Lens'),
  lightOutputAndSync('Light output and sync'),
  installationAndSystem('Installation and system'),
  audio('Audio'),
  threeD('3D'),
  pictureInPicture('P in P'),
  advanced('Advanced');

  const LibraryCategory(this.label);

  /// The name the rail and the entry list show.
  final String label;
}

/// How an entry sends, and what the panel shows for it.
sealed class LibraryKind {
  const LibraryKind();
}

/// One button that sends one command.
final class ActionKind extends LibraryKind {
  final String command;

  const ActionKind(this.command);
}

/// An On / Off pair.
final class ToggleKind extends LibraryKind {
  final String on;
  final String off;

  const ToggleKind({required this.on, required this.off});
}

/// One of several codes, shown as a dropdown or as buttons.
final class ChoiceKind extends LibraryKind {
  final List<LibraryOption> options;

  /// The label of the button that sends the picked option (`Set`, `Load`).
  final String sendLabel;

  const ChoiceKind(this.options, {this.sendLabel = 'Set'});

  LibraryOption? optionById(String id) {
    for (final o in options) {
      if (o.id == id) return o;
    }
    return null;
  }
}

/// One code of a [ChoiceKind]. The id is what a panel stores, so it never
/// changes when the wording does.
class LibraryOption {
  final String id;
  final String label;
  final String command;

  /// The projector series that list this option; null when every series
  /// that lists the entry lists it too.
  final Set<String>? series;

  const LibraryOption(this.id, this.label, this.command, {this.series});

  /// An unknown series (a model not in the map) counts as supported.
  bool supportsSeries(String? seriesKey) =>
      series == null || seriesKey == null || series!.contains(seriesKey);
}

/// One command the panel can show. Immutable, shipped in code; the ids are
/// stable because saved panels refer to them, so an id is never renamed or
/// reused.
class LibraryEntry {
  final String id;
  final String name;

  /// One plain sentence: what it does and when it helps.
  final String description;
  final LibraryCategory category;
  final LibraryKind kind;

  /// The projector series whose command list has the entry; empty means all.
  final Set<String> series;

  /// Changes the installation or overwrites a stored value: always asks, with
  /// a red button.
  final bool dangerous;

  /// For a dangerous entry: the one plain line the question shows under its
  /// title, naming what goes wrong. `{targets}` stands for the projectors it
  /// reaches (`the projector`, `every projector below`) and `{option}` for the
  /// picked option's label.
  final String? risk;

  /// The command that reads the current value back, where there is one.
  final String? query;

  const LibraryEntry({
    required this.id,
    required this.name,
    required this.description,
    required this.category,
    required this.kind,
    this.series = const {},
    this.dangerous = false,
    this.risk,
    this.query,
  });

  /// An unknown series (a model not in the map) counts as supported: "not
  /// checked" is never "unsupported".
  bool supportsSeries(String? seriesKey) =>
      series.isEmpty || seriesKey == null || series.contains(seriesKey);

  /// Every command the entry can send.
  Iterable<String> get commands => switch (kind) {
    ActionKind(:final command) => [command],
    ToggleKind(:final on, :final off) => [on, off],
    ChoiceKind(:final options) => [for (final o in options) o.command],
  };
}
