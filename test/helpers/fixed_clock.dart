import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart' as ft;

/// The time the alert tests run at unless one says otherwise: mid-day, so a
/// start a few minutes back is still today.
final testNoon = DateTime(2026, 3, 10, 12);

/// Five past midnight on the same day as [testNoon]: the time of day where a
/// start a few minutes back is yesterday.
final testJustAfterMidnight = DateTime(2026, 3, 10, 0, 5);

/// A start [minutes] before [testNoon], as a fixed value (not read from the
/// real clock at load time, which would be yesterday just after midnight).
DateTime minutesBeforeNoon(int minutes) =>
    testNoon.subtract(Duration(minutes: minutes));

/// `testWidgets` whose body runs with the app clock fixed at [now], so the
/// times a widget shows do not depend on when the test runs. Import
/// flutter_test with `hide testWidgets` and use this in its place.
void testWidgets(
  String description,
  Future<void> Function(ft.WidgetTester tester) callback, {
  DateTime? now,
  ft.TestVariant<Object?> variant = const ft.DefaultTestVariant(),
}) {
  ft.testWidgets(
    description,
    (tester) => withClock(Clock.fixed(now ?? testNoon), () => callback(tester)),
    variant: variant,
  );
}
