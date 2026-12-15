import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/alert_scroll_area.dart';

import '../helpers/alert_panel_harness.dart';
import '../helpers/app_fonts.dart';
import '../helpers/scrollbar_probe.dart';
import '../helpers/test_config_dir.dart';

/// The opacity [gradient] gives at [t] (0 to 1) along its length.
double _alphaAt(LinearGradient gradient, double t) {
  final stops = gradient.stops!;
  final colors = gradient.colors;
  if (t <= stops.first) return colors.first.a;
  for (var i = 1; i < stops.length; i++) {
    if (t <= stops[i]) {
      final span = stops[i] - stops[i - 1];
      final f = span == 0 ? 1.0 : (t - stops[i - 1]) / span;
      return Color.lerp(colors[i - 1], colors[i], f)!.a;
    }
  }
  return colors.last.a;
}

// The list's box and its scrollbar thumb, recorded on the code before the
// list had any room for rings (1280 x 800, 14 projectors, 20 alerts, all
// groups open): at the top, in the middle and at the end of its scroll range.
const _listBox = Rect.fromLTRB(297, 190, 699, 692);
const _thumbTop = Rect.fromLTRB(689, 190, 697, 404.8);
const _thumbMid = Rect.fromLTRB(689, 336.3, 697, 555.1);
const _thumbEnd = Rect.fromLTRB(689, 479.5, 697, 692);

void main() {
  useTempConfigDir();
  setUpAll(loadAppFonts);
  final windows = TargetPlatformVariant.only(TargetPlatform.windows);

  group('the list\'s box', () {
    Finder listOf() => find.descendant(
      of: find.byType(AlertScrollArea),
      matching: find.byType(ListView),
    );

    testWidgets('the list and its scrollbar are the list\'s own box', (
      tester,
    ) async {
      await pumpManyAlerts(tester);
      await tester.tap(find.byIcon(Icons.unfold_more));
      await tester.pumpAndSettle();
      expect(tester.getRect(listOf()), _listBox);
      final position = tester
          .state<ScrollableState>(
            find.descendant(of: listOf(), matching: find.byType(Scrollable)),
          )
          .position;
      final max = position.maxScrollExtent;
      for (final (name, at, want) in [
        ('top', 0.0, _thumbTop),
        ('mid', max / 2, _thumbMid),
        ('end', max, _thumbEnd),
      ]) {
        // The top is reached by scrolling away and back: a thumb shows only
        // while the list scrolls.
        position.jumpTo(at == 0 ? 20 : at);
        await tester.pump();
        if (at == 0) {
          position.jumpTo(0);
          await tester.pump();
        }
        await tester.pump(const Duration(milliseconds: 100));
        final thumb = paintedThumbRect(tester, find.byType(AlertScrollArea))!;
        expect(thumb.left, closeTo(want.left, 0.05), reason: name);
        expect(thumb.right, closeTo(want.right, 0.05), reason: name);
        expect(thumb.top, closeTo(want.top, 0.05), reason: name);
        expect(thumb.bottom, closeTo(want.bottom, 0.05), reason: name);
        expect(tester.getRect(listOf()), _listBox, reason: name);
      }
    }, variant: windows);
  });

  group('the fades', () {
    // The painted area is 4 px bigger on each side than the list.
    const h = 510.0;
    const room = 4 / h;

    test('a side that fades is fully transparent in the ring room', () {
      final g = alertListFade(height: h, fadeTop: true, fadeBottom: true);
      for (final t in [0.0, room / 2, room]) {
        expect(_alphaAt(g, t), 0, reason: 'top $t');
        expect(_alphaAt(g, 1 - t), 0, reason: 'bottom ${1 - t}');
      }
    });

    test('the fades are as long as before, from the list\'s own edge', () {
      final g = alertListFade(height: h, fadeTop: true, fadeBottom: true);
      expect(_alphaAt(g, (4 + 28) / h), 1);
      expect(_alphaAt(g, 1 - (4 + 36) / h), 1);
      expect(_alphaAt(g, (4 + 14) / h), closeTo(0.5, 0.01));
      expect(_alphaAt(g, 0.5), 1);
    });

    test('a side that does not fade stays opaque to the end of the room', () {
      final g = alertListFade(height: h, fadeTop: false, fadeBottom: false);
      for (final t in [0.0, 0.001, 0.5, 0.999, 1.0]) {
        expect(_alphaAt(g, t), 1, reason: '$t');
      }
      final top = alertListFade(height: h, fadeTop: true, fadeBottom: false);
      expect(_alphaAt(top, 1), 1);
      expect(_alphaAt(top, 0), 0);
    });
  });
}
