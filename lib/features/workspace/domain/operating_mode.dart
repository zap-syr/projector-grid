/// The operating mode of Brightness Control and the percent helpers its
/// Light output and Max light output share.
library;

/// Operating mode matching Panasonic OPEI1 protocol values.
enum OperatingMode {
  normal,
  eco,
  quiet,
  user1,
  user2,
  user3;

  String get label => switch (this) {
    normal => 'Normal',
    eco => 'Eco',
    quiet => 'Quiet',
    user1 => 'User 1',
    user2 => 'User 2',
    user3 => 'User 3',
  };

  String get protocolValue => switch (this) {
    normal => '+00000',
    eco => '+00001',
    quiet => '+00021',
    user1 => '+00101',
    user2 => '+00102',
    user3 => '+00103',
  };

  static OperatingMode fromProtocol(String value) => switch (value.trim()) {
    '+00001' => eco,
    '+00021' => quiet,
    '+00101' => user1,
    '+00102' => user2,
    '+00103' => user3,
    _ => normal,
  };

  bool get isUserMode => this == user1 || this == user2 || this == user3;

  /// Max light output the projector fixes for this mode, so there's no
  /// LOPI3 to read (it answers ER401 to a write); null in a User mode,
  /// where it's adjustable.
  double? get fixedMaxLightOutput => switch (this) {
    normal => lightMaxPercent,
    eco || quiet => 80,
    user1 || user2 || user3 => null,
  };
}

const double lightMinPercent = 8;
const double lightMaxPercent = 100;

/// LOPI2 / LOPI3 are in tenths of a percent, so 0.1% is the finest step.
const double lightStepPercent = 0.1;

/// On the 0.1% grid: slider positions and repeated `+ 0.1` drift otherwise
/// (55.100000000000001).
double snapPercent(double pct) => (pct * 10).round() / 10;

/// `80` for a whole percent, `55.1` otherwise: for the cap label and the
/// subtitles, where `80.0%` would read oddly.
String formatPercent(double pct) =>
    pct == pct.roundToDouble() ? '${pct.round()}' : pct.toStringAsFixed(1);

/// Protocol and percentage: tenths of a percent, 80 = 8%, 1000 = 100%.
double percentOfProtocol(int v) => v / 10;
int protocolOfPercent(double pct) => (pct * 10).round();
