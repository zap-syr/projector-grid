import 'app_log_file.dart';

/// Reads the keys of one decoded JSON object (a settings file) one at a time,
/// so a value of the wrong type costs only that value: it falls back to its
/// default and the rest of the file loads. A key that is missing or null is
/// the default too, silently. Each key that is reset for its type goes to the
/// app log once, by name and by the type of what was there, never by its
/// value: some of them are secrets (PIN hashes).
///
/// Only an unreadable file or a root that is not an object is a reason to
/// move the whole file aside (`readJsonConfigOrQuarantine`).
class LenientJson {
  const LenientJson(this.json, this.what, {this.prefix = '', this.onReset});

  final Map<String, dynamic> json;

  /// The file, for the log line (`App settings`).
  final String what;

  /// The path to [json] inside the file, for a nested object (`alerts.`).
  final String prefix;

  /// Hears of each key that is reset or that lost entries, in place of the
  /// app log: for a file whose user is told what cannot be read.
  final void Function(String key)? onReset;

  /// A reader for the object under [key], or null when there is none (the
  /// key is missing or null) or it is not an object.
  LenientJson? readObject(String key) {
    final v = json[key];
    if (v == null) return null;
    if (v is Map) {
      return LenientJson(
        v.cast<String, dynamic>(),
        what,
        prefix: '$prefix$key.',
        onReset: onReset,
      );
    }
    _reset(key, v, 'an object');
    return null;
  }

  bool readBool(String key, bool fallback) {
    final v = json[key];
    if (v == null) return fallback;
    if (v is bool) return v;
    _reset(key, v, 'true or false');
    return fallback;
  }

  /// A whole number. A decimal that is whole (`65280.0`, which is what a
  /// number written with a point decodes to) counts as that number.
  int readInt(String key, int fallback) {
    final v = json[key];
    if (v == null) return fallback;
    if (v is int) return v;
    if (v is double && v.isFinite && v == v.truncateToDouble()) {
      return v.toInt();
    }
    _reset(key, v, 'a whole number');
    return fallback;
  }

  double readDouble(String key, double fallback) {
    final v = json[key];
    if (v == null) return fallback;
    if (v is num && v.isFinite) return v.toDouble();
    _reset(key, v, 'a number');
    return fallback;
  }

  String readString(String key, String fallback) {
    final v = json[key];
    if (v == null) return fallback;
    if (v is String) return v;
    _reset(key, v, 'text');
    return fallback;
  }

  /// Text that may be null (a PIN hash that is not set). A key that is
  /// missing is [missing]; one that is null is null.
  String? readStringOrNull(String key, {String? missing}) {
    if (!json.containsKey(key)) return missing;
    final v = json[key];
    if (v == null) return null;
    if (v is String) return v;
    _reset(key, v, 'text');
    return missing;
  }

  /// One of [values] by its name. A name that is not one of them is reset
  /// like a value of the wrong type.
  T readEnum<T extends Enum>(List<T> values, String key, T fallback) {
    final v = json[key];
    if (v == null) return fallback;
    if (v is String) {
      for (final e in values) {
        if (e.name == v) return e;
      }
      _reset(key, v, 'one of the known names');
      return fallback;
    }
    _reset(key, v, 'one of the known names');
    return fallback;
  }

  /// A list. Its elements are the caller's to check (see [skipped]).
  List<dynamic>? readList(String key) {
    final v = json[key];
    if (v == null) return null;
    if (v is List) return v;
    _reset(key, v, 'a list');
    return null;
  }

  /// An object whose entries the caller reads (a map of maps).
  Map<String, dynamic>? readMap(String key) {
    final v = json[key];
    if (v == null) return null;
    if (v is Map) return v.cast<String, dynamic>();
    _reset(key, v, 'an object');
    return null;
  }

  /// A number that may be missing (null). A value of another type is logged
  /// and is missing too.
  double? readDoubleOrNull(String key) => readNumOrNull(key)?.toDouble();

  /// The same, whole or decimal as it is written.
  num? readNumOrNull(String key) {
    final v = json[key];
    if (v == null) return null;
    if (v is num && v.isFinite) return v;
    _reset(key, v, 'a number');
    return null;
  }

  /// A list of text, empty when there is none. An entry that is not text is
  /// left out on its own and logged once for the key.
  List<String> readStrings(String key) {
    final list = readList(key);
    return list == null ? const [] : stringsOf(list, what, '$prefix$key');
  }

  /// An object of numbers by name, empty when there is none. An entry that is
  /// not a number, or is outside [min] to [max] when those are given, is left
  /// out on its own and logged once for the key.
  Map<String, double> readNumbers(String key, {double? min, double? max}) {
    final map = readMap(key);
    if (map == null) return const {};
    final numbers = <String, double>{};
    var left = 0;
    for (final MapEntry(:key, :value) in map.entries) {
      if (value is num &&
          value.isFinite &&
          (min == null || value >= min) &&
          (max == null || value <= max)) {
        numbers[key] = value.toDouble();
      } else {
        left++;
      }
    }
    skipped(key, left);
    return numbers;
  }

  /// The text entries of [list] (a whole file's list, such as the recent
  /// projects, or a key's). Entries that are not text are left out and
  /// logged once, by [name], without what they were.
  static List<String> stringsOf(List<dynamic> list, String what, String name) {
    final strings = [
      for (final e in list)
        if (e is String) e,
    ];
    final left = list.length - strings.length;
    if (left > 0) {
      AppLog.warn(
        '$what: $left entries of "$name" were not usable and are left out',
      );
    }
    return strings;
  }

  /// Notes that some entries of [key] were left out because they were not
  /// what the key holds: one log line for the key.
  void skipped(String key, int count) {
    if (count == 0) return;
    if (onReset case final onReset?) return onReset(key);
    AppLog.warn(
      '$what: $count entries of "$prefix$key" were not usable and are left '
      'out',
    );
  }

  void _reset(String key, Object value, String expected) {
    if (onReset case final onReset?) return onReset(key);
    AppLog.warn(
      '$what: "$prefix$key" is ${_describe(value)}, expected $expected: the '
      'default is used',
    );
  }

  /// The kind of value, never the value itself.
  static String _describe(Object value) => switch (value) {
    bool() => 'a boolean',
    int() => 'a whole number',
    num() => 'a decimal number',
    String() => 'text',
    List() => 'a list',
    Map() => 'an object',
    _ => 'a ${value.runtimeType}',
  };
}
