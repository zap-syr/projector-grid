import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/presentation/providers/alignment_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/alignment_banner.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/ring_focus.dart';

import '../helpers/fake_protocol_service.dart';
import '../helpers/focus_ring_probe.dart';
import '../helpers/provider_harness.dart';
import '../helpers/test_config_dir.dart';
import '../helpers/workspace_button_ring.dart';

class _FakeAlignment extends AlignmentNotifier {
  void show({required Set<String> scope, required String focusedId}) =>
      state = state.copyWith(active: true, scope: scope, focusedId: focusedId);
}

/// WCAG contrast ratio of two opaque colours.
double _contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final hi = la > lb ? la : lb;
  final lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

/// The banner's nearest button around [text].
Finder _buttonWith(String text) => find
    .ancestor(
      of: find.textContaining(text),
      matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
    )
    .first;

Finder _iconButton(IconData icon) => find
    .ancestor(of: find.byIcon(icon), matching: find.byType(IconButton))
    .first;

void main() {
  useTempConfigDir();
  pinTraditionalHighlight();

  Future<void> pumpBanner(
    WidgetTester tester, {
    required double width,
    ThemeData? theme,
  }) async {
    tester.view.physicalSize = Size(width, 600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          protocolServiceProvider.overrideWithValue(FakeProtocolService()),
          alignmentProvider.overrideWith(_FakeAlignment.new),
        ],
        child: MaterialApp(
          theme: theme ?? AppTheme.darkTheme,
          home: const Scaffold(body: Column(children: [AlignmentBanner()])),
        ),
      ),
    );
    final c = ProviderScope.containerOf(
      tester.element(find.byType(AlignmentBanner)),
    );
    c.read(workspaceProvider.notifier).setNodes([
      for (var i = 1; i <= 3; i++) node('$i', x: i * 150.0, y: 40),
    ]);
    (c.read(alignmentProvider.notifier) as _FakeAlignment).show(
      scope: {'1', '2', '3'},
      focusedId: '2',
    );
    await tester.pumpAndSettle();
  }

  group('wide banner', () {
    testWidgets('the text buttons wear the pill ring', (tester) async {
      await pumpBanner(tester, width: 1600);
      for (final label in [
        'Neighbours',
        'Show All',
        'Presets',
        'Adjust',
        'Exit',
      ]) {
        await expectRingedButton(
          tester,
          _buttonWith(label),
          radius: RingFocus.buttonRadius,
          face: Size(tester.getSize(_buttonWith(label)).width, 32),
        );
      }
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

    testWidgets('the arrows wear the ring around their 34 x 32 pill', (
      tester,
    ) async {
      await pumpBanner(tester, width: 1600);
      for (final icon in [Icons.chevron_left, Icons.chevron_right]) {
        await expectRingedButton(
          tester,
          _iconButton(icon),
          radius: RingFocus.buttonRadius,
          face: const Size(34, 32),
        );
      }
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
  });

  group('medium and compact banner', () {
    testWidgets('the icon toggles of a medium banner wear the ring', (
      tester,
    ) async {
      await pumpBanner(tester, width: 700);
      for (final icon in [Icons.view_column_outlined, Icons.grid_view]) {
        await expectRingedButton(
          tester,
          _iconButton(icon),
          radius: RingFocus.buttonRadius,
          face: const Size(34, 32),
        );
      }
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

    testWidgets('every compact button, the close icon too, wears the ring', (
      tester,
    ) async {
      await pumpBanner(tester, width: 500);
      for (final icon in [
        Icons.view_column_outlined,
        Icons.grid_view,
        Icons.tune,
        Icons.close,
      ]) {
        await expectRingedButton(
          tester,
          _iconButton(icon),
          radius: RingFocus.buttonRadius,
          face: const Size(34, 32),
        );
      }
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
  });

  // The ring is drawn in the banner's own foreground: the theme's primary is
  // lost on the orange accent. Elsewhere it stays the theme's primary.
  for (final dark in [true, false]) {
    testWidgets(
      'the ring on the banner is its foreground colour, ${dark ? 'dark' : 'light'}',
      (tester) async {
        await pumpBanner(
          tester,
          width: 1600,
          theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
        );
        final accent = AppTheme.alignmentAccent(
          dark ? Brightness.dark : Brightness.light,
        );
        for (final target in [
          _buttonWith('Neighbours'),
          _buttonWith('Presets'),
          _buttonWith('Exit'),
          _iconButton(Icons.chevron_left),
        ]) {
          await tabOnto(tester, target);
          await tester.sendKeyEvent(LogicalKeyboardKey.shiftLeft);
          await tester.pump();
          final ring = shownFocusRing(tester, target)!;
          final color = Theme.of(tester.element(find.byWidget(ring)))
              .colorScheme
              .primary;
          expect(color, AppTheme.onAlignmentAccent);
          expect(_contrast(color, accent), greaterThanOrEqualTo(3));
          // The button itself keeps the real theme: its icon size is the
          // banner's 18 px, not the theme's.
          expect(
            IconTheme.of(tester.element(target)).size,
            18,
            reason: 'the banner icon theme reaches the button',
          );
        }
      },
      variant: TargetPlatformVariant.only(TargetPlatform.windows),
    );
  }

  testWidgets('a ring elsewhere stays the theme primary', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: Scaffold(
          body: Center(
            child: RingFocus(
              radius: RingFocus.buttonRadius,
              child: TextButton(
                onPressed: () {},
                style: RingFocus.style(),
                child: const Text('Plain'),
              ),
            ),
          ),
        ),
      ),
    );
    await tabOnto(tester, find.byType(TextButton));
    final ring = shownFocusRing(tester, find.byType(TextButton))!;
    expect(
      Theme.of(tester.element(find.byWidget(ring))).colorScheme.primary,
      AppTheme.darkTheme.colorScheme.primary,
    );
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('the menu buttons have no arrow character, a chevron icon', (
    tester,
  ) async {
    await pumpBanner(tester, width: 1600);
    for (final label in ['Presets', 'Adjust']) {
      final button = _buttonWith(label);
      final text = tester.widget<Text>(
        find.descendant(of: button, matching: find.text(label)),
      );
      expect(text.data, label);
      expect(
        find.descendant(of: button, matching: find.byIcon(Icons.expand_more)),
        findsOneWidget,
      );
    }
    // No non-ASCII character is left in any label of the banner.
    final texts = tester.widgetList<Text>(
      find.descendant(
        of: find.byType(AlignmentBanner),
        matching: find.byType(Text),
      ),
    );
    for (final t in texts) {
      expect(RegExp(r'[^\x00-\x7F]').hasMatch(t.data ?? ''), isFalse);
    }
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('the banner and a toggle keep their rects with the ring on', (
    tester,
  ) async {
    await pumpBanner(tester, width: 1600);
    final neighbours = _buttonWith('Neighbours');
    final before = tester.getRect(neighbours);
    final bannerBefore = tester.getRect(find.byType(AlignmentBanner));
    await tabOnto(tester, neighbours);
    expect(tester.getRect(neighbours), before);
    expect(tester.getRect(find.byType(AlignmentBanner)), bannerBefore);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
}
