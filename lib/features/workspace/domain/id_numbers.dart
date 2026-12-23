import 'dart:math';

import 'package:clock/clock.dart';

/// The newest number given since the app started.
int _last = 0;

/// Numbers for new ids, each of them given once and never again, also after
/// what had it is deleted: a web page that is still open keeps what is not sent
/// yet by the id of its command.
///
/// A number is the clock in microseconds, or one more than the highest of
/// [taken] and the last one given when the clock is not past those: it is
/// coarse, and may have been wrong before.
Iterable<int> newIdNumbers(Iterable<int> taken) sync* {
  final highest = taken.fold(0, max);
  while (true) {
    yield _last = max(
      clock.now().microsecondsSinceEpoch,
      max(highest, _last) + 1,
    );
  }
}
