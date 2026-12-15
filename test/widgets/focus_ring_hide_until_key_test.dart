import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/focus_ring.dart';

import '../helpers/test_config_dir.dart';

void main() {
  useTempConfigDir();

  const ringKey = Key('ring');

  Widget ring() => const MaterialApp(
    home: Scaffold(
      body: FocusRing(
        key: ringKey,
        focused: true,
        radius: 4,
        child: SizedBox(width: 40, height: 40),
      ),
    ),
  );

  bool shown(WidgetTester tester) {
    final paint = find
        .descendant(of: find.byKey(ringKey), matching: find.byType(CustomPaint))
        .first;
    return tester.widget<CustomPaint>(paint).foregroundPainter != null;
  }

  Future<void> key(WidgetTester tester) async {
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
  }

  testWidgets(
    'a key press shows the ring, the call hides it, a key brings it',
    (tester) async {
      await tester.pumpWidget(ring());
      await key(tester);
      expect(shown(tester), isTrue);

      FocusRing.hideUntilNextKey();
      await tester.pump();
      expect(shown(tester), isFalse);
      expect(FocusRing.keyboardDriven, isFalse);

      await key(tester);
      expect(shown(tester), isTrue);
    },
  );

  testWidgets('with a key held the call changes nothing', (tester) async {
    await tester.pumpWidget(ring());
    await key(tester);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    addTearDown(() => tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft));

    FocusRing.hideUntilNextKey();
    await tester.pump();
    expect(shown(tester), isTrue);
    expect(FocusRing.keyboardDriven, isTrue);
  });

  testWidgets(
    'called with no ring mounted, a ring mounted later starts hidden',
    (tester) async {
      await tester.pumpWidget(const MaterialApp(home: SizedBox()));
      await key(tester);

      FocusRing.hideUntilNextKey();
      await tester.pumpWidget(ring());
      expect(shown(tester), isFalse);

      await key(tester);
      expect(shown(tester), isTrue);
    },
  );
}
