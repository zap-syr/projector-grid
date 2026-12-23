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

/// How a [ValueKind] writes its number after the command's prefix.
enum ValueFormat {
  /// Zero padded to [ValueKind.width], the minus sign counted: `005`, `-05`.
  padded,

  /// A sign and five digits: `+00012`.
  signedFive,

  /// The number as a person reads it: `1.20`.
  plain,
}

/// A number in a range, with - and + beside it and a button that sends it.
///
/// The numbers are whole steps of the last decimal place (`120` is 1.20 at two
/// decimals), so no floating point error can reach a command.
final class ValueKind extends LibraryKind {
  /// The command up to the number (`VCN:`, `VXX:HLGS1=`).
  final String prefix;
  final ValueFormat format;

  /// The characters of a [ValueFormat.padded] number.
  final int width;
  final int min;
  final int max;

  /// Where the first - or + press lands on an item without a number yet.
  final int start;
  final int decimals;

  const ValueKind.padded(
    this.prefix, {
    required this.width,
    required this.min,
    required this.max,
    required this.start,
  }) : format = ValueFormat.padded,
       decimals = 0;

  const ValueKind.signedFive(
    this.prefix, {
    required this.min,
    required this.max,
    required this.start,
  }) : format = ValueFormat.signedFive,
       width = 0,
       decimals = 0;

  const ValueKind.plain(
    this.prefix, {
    required this.decimals,
    required this.min,
    required this.max,
    required this.start,
  }) : format = ValueFormat.plain,
       width = 0;

  /// The label of the button that sends the number.
  String get sendLabel => 'Set';

  bool holds(int steps) => steps >= min && steps <= max;

  int get _scale {
    var scale = 1;
    for (var i = 0; i < decimals; i++) {
      scale *= 10;
    }
    return scale;
  }

  /// The number as the field, the log and the question show it.
  String text(int steps) {
    if (decimals == 0) return '$steps';
    final digits = '${steps.abs()}'.padLeft(decimals + 1, '0');
    final point = digits.length - decimals;
    final sign = steps < 0 ? '-' : '';
    return '$sign${digits.substring(0, point)}.${digits.substring(point)}';
  }

  /// The range as the hint of an empty field: `1 to 63`.
  String get rangeText => '${text(min)} to ${text(max)}';

  static final RegExp _number = RegExp(r'^([+-])?(\d+)(?:\.(\d*))?$');

  /// The number [text] reads as, not held to the range; a comma counts as the
  /// decimal point. Null for text that is no number.
  int? parse(String text) {
    final match = _number.firstMatch(text.trim().replaceAll(',', '.'));
    if (match == null) return null;
    final fraction = match[3] ?? '';
    if (fraction.length > decimals) return null;
    final steps = int.tryParse(
      '${match[2]}${fraction.padRight(decimals, '0')}',
    );
    if (steps == null) return null;
    return match[1] == '-' ? -steps : steps;
  }

  /// The command that sets the number.
  String command(int steps) {
    final digits = '${steps.abs()}';
    final sign = steps < 0 ? '-' : '';
    return switch (format) {
      ValueFormat.padded =>
        '$prefix$sign${digits.padLeft(width - sign.length, '0')}',
      ValueFormat.signedFive =>
        '$prefix${steps < 0 ? '-' : '+'}${digits.padLeft(5, '0')}',
      ValueFormat.plain => '$prefix${text(steps)}',
    };
  }

  /// The number [command] sets, or null when it is not a command of this kind.
  int? numberIn(String command) {
    if (!command.startsWith(prefix)) return null;
    final steps = parse(command.substring(prefix.length));
    if (steps == null || !holds(steps)) return null;
    return this.command(steps) == command ? steps : null;
  }

  /// The number as a person reads it (`40`, `1.2`): what a panel file holds.
  num toNumber(int steps) => decimals == 0 ? steps : steps / _scale;

  /// [number] back in steps, or null when it is not a number of this kind:
  /// another type, out of the range or between two steps.
  int? stepsOf(Object? number) {
    if (number is! num) return null;
    // Checked after scaling: a huge number overflows to infinity, which
    // cannot be rounded.
    final scaled = number * _scale;
    if (!scaled.isFinite) return null;
    final steps = scaled.round();
    return (scaled - steps).abs() < 1e-6 && holds(steps) ? steps : null;
  }
}

/// One direction of a [StepKind]: its command and the word for it.
class LibraryStep {
  final String word;
  final String command;

  const LibraryStep(this.word, this.command);
}

/// Two commands that move something one notch each way, shown as - and +.
final class StepKind extends LibraryKind {
  final LibraryStep minus;
  final LibraryStep plus;

  const StepKind({required this.minus, required this.plus});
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

  /// Series on which the command may also work. The panel sends to them; the
  /// Library's badge does not count them.
  final Set<String> maySeries;

  const LibraryOption(
    this.id,
    this.label,
    this.command, {
    this.series,
    this.maySeries = const {},
  });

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

  /// Series on which the command may also work. The panel sends to them; the
  /// Library's badge does not count them.
  final Set<String> maySeries;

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

  /// What the Library says under the preview, where the options alone would
  /// leave a question open.
  final String? hint;

  const LibraryEntry({
    required this.id,
    required this.name,
    required this.description,
    required this.category,
    required this.kind,
    this.series = const {},
    this.maySeries = const {},
    this.dangerous = false,
    this.risk,
    this.query,
    this.hint,
  });

  /// An unknown series (a model not in the map) counts as supported: "not
  /// checked" is never "unsupported".
  bool supportsSeries(String? seriesKey) =>
      series.isEmpty || seriesKey == null || series.contains(seriesKey);

  /// Every command the entry can send; of a number only the two at the ends of
  /// its range, which is enough to tell what the entry does.
  Iterable<String> get commands => switch (kind) {
    ActionKind(:final command) => [command],
    ToggleKind(:final on, :final off) => [on, off],
    ChoiceKind(:final options) => [for (final o in options) o.command],
    final ValueKind value => [
      value.command(value.min),
      value.command(value.max),
    ],
    StepKind(:final minus, :final plus) => [minus.command, plus.command],
  };
}
