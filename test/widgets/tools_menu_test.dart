import 'package:flutter_test/flutter_test.dart';

import '../helpers/app_harness.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/test_config_dir.dart';

void main() {
  useTempConfigDir();

  testWidgets(
    'Tools lists Projector Network Setup right after Add Projectors',
    (tester) async {
      await pumpApp(tester, FakeProtocolService());
      await tester.tap(find.text('Tools'));
      await tester.pumpAndSettle();

      final add = tester.getTopLeft(find.text('Add Projectors')).dy;
      final setup = tester.getTopLeft(find.text('Projector Network Setup')).dy;
      final groups = tester.getTopLeft(find.text('Manage Groups')).dy;
      expect(setup, greaterThan(add));
      expect(groups, greaterThan(setup));
      // Adjacent: the same pitch as the next pair of items.
      expect(setup - add, groups - setup);
    },
  );
}
