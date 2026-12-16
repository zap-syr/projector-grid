import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/presentation/providers/alignment_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/focus_ring.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/segmented_tabs.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/toolbar.dart';

import '../helpers/app_fonts.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/focus_ring_probe.dart';
import '../helpers/test_config_dir.dart';
import '../helpers/workspace_button_ring.dart';

// The pill shapes of the tab strips and the toolbar's tool buttons. The
// rects below were measured on the base (before the pill shapes) with the
// app fonts; apart from the two named fixes they must not change.

class _FakeAlignment extends AlignmentNotifier {}

String _r(Rect r) =>
    '${r.left.toStringAsFixed(2)},${r.top.toStringAsFixed(2)},'
    '${r.width.toStringAsFixed(2)},${r.height.toStringAsFixed(2)}';

/// Strips whose tabs fill a width or are the same size in every state, as
/// measured on the base: the track, then each tab, with the first tab
/// selected.
const _fixed = <String, String>{
  'wide':
      '0.00,0.00,400.00,40.00 | 4.00,4.00,128.67,32.00, '
      '135.67,4.00,128.67,32.00, 267.33,4.00,128.67,32.00',
  'icons32':
      '0.00,104.00,116.00,32.00 | 4.00,108.00,34.00,24.00, '
      '41.00,108.00,34.00,24.00, 78.00,108.00,34.00,24.00',
  'icons40':
      '0.00,148.00,140.00,40.00 | 4.00,152.00,42.00,32.00, '
      '49.00,152.00,42.00,32.00, 94.00,152.00,42.00,32.00',
  'dense':
      '0.00,200.00,300.00,32.00 | 4.00,204.00,95.33,24.00, '
      '102.33,204.00,95.33,24.00, 200.67,204.00,95.33,24.00',
};

/// The width of each tab of a strip that takes the width of its tabs, as it
/// is on the base when that very tab is the selected one (bold), and the
/// strip's top.
const _selectedWidths = <String, List<double>>{
  'own': [106.60, 123.03, 85.63],
  'pills': [142.56, 105.66, 114.82],
};
const _tops = <String, double>{'own': 52, 'pills': 244};

/// The label of the dense strip's tabs on the base with no marker at all,
/// where the label is centred in its tab.
const _denseLabels = [
  '35.50,206.00,32.34,20.00',
  '132.75,206.00,34.49,20.00',
  '230.87,206.00,34.93,20.00',
];

/// The toolbar on the base: the same rects at 1280 (labels) and 800
/// (compact). The view switch is checked on its own.
const _toolbarWide = {
  'toolbar-add': '16.00,7.50,156.12,36.00',
  'toolbar-groups': '197.12,7.50,97.53,36.00',
  'toolbar-tasks': '300.65,7.50,160.77,36.00',
  'toolbar-alignment': '467.42,7.50,117.18,36.00',
};
const _toolbarCompact = {
  'toolbar-add': '16.00,7.50,156.12,36.00',
  'toolbar-groups': '197.12,7.50,38.00,36.00',
  'toolbar-tasks': '241.12,7.50,38.00,36.00',
  'toolbar-alignment': '285.12,7.50,38.00,36.00',
};

/// The strips, one per kind, under a [Key] each. [marker] gives the dense
/// strip's second tab that marker state (null: no marker on any tab).
Widget _strips(
  int selected, {
  ThemeData? theme,
  bool? marker,
  double denseWidth = 300,
}) {
  List<SegmentedTab<int>> tabs(
    List<String> labels, {
    IconData? icon,
    List<String>? pills,
    bool? marked,
  }) => [
    for (var i = 0; i < labels.length; i++)
      SegmentedTab(
        value: i,
        label: labels[i],
        icon: icon,
        pill: pills?[i],
        marker: marked == null ? null : marked && i == 1,
      ),
  ];
  Widget keyed(String name, Widget child) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: KeyedSubtree(key: ValueKey(name), child: child),
  );
  return MaterialApp(
    theme: theme ?? AppTheme.darkTheme,
    home: Scaffold(
      body: Align(
        alignment: Alignment.topLeft,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            keyed(
              'wide',
              SizedBox(
                width: 400,
                child: SegmentedTabs<int>(
                  tabs: tabs(['General', 'Alerts', 'About']),
                  selected: selected,
                  onChanged: (_) {},
                ),
              ),
            ),
            keyed(
              'own',
              SegmentedTabs<int>(
                expand: false,
                tabs: tabs([
                  'Controls',
                  'Monitoring',
                  'Table',
                ], icon: Icons.grid_view),
                selected: selected,
                onChanged: (_) {},
              ),
            ),
            keyed(
              'icons32',
              SegmentedTabs<int>(
                expand: false,
                iconOnly: true,
                tabs: tabs(['A', 'B', 'C'], icon: Icons.grid_view),
                selected: selected,
                onChanged: (_) {},
              ),
            ),
            keyed(
              'icons40',
              SegmentedTabs<int>(
                expand: false,
                iconOnly: true,
                short: false,
                tabs: tabs(['A', 'B', 'C'], icon: Icons.grid_view),
                selected: selected,
                onChanged: (_) {},
              ),
            ),
            keyed(
              'dense',
              SizedBox(
                width: denseWidth,
                child: SegmentedTabs<int>(
                  dense: true,
                  tabs: tabs(['PC-1', 'PC-2', 'PC-3'], marked: marker),
                  selected: selected,
                  onChanged: (_) {},
                ),
              ),
            ),
            keyed(
              'pills',
              SegmentedTabs<int>(
                expand: false,
                tabs: tabs(
                  ['Method', 'Matrix', 'Gamma'],
                  pills: ['3 colors', 'Off', '2.2'],
                ),
                selected: selected,
                onChanged: (_) {},
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

Finder _strip(String name) => find.descendant(
  of: find.byKey(ValueKey(name)),
  matching: find.byType(SegmentedTabs<int>),
);

Finder _inks(String name) =>
    find.descendant(of: _strip(name), matching: find.byType(InkWell));

List<Rect> _tabs(WidgetTester tester, String name) {
  final inks = _inks(name);
  return [
    for (var i = 0; i < inks.evaluate().length; i++) tester.getRect(inks.at(i)),
  ]..sort((a, b) => a.left.compareTo(b.left));
}

BoxDecoration _tabDecoration(WidgetTester tester, String name, int index) {
  final box = find.descendant(
    of: _inks(name).at(index),
    matching: find.byType(AnimatedContainer),
  );
  return tester.widget<AnimatedContainer>(box).decoration! as BoxDecoration;
}

BoxDecoration _trackDecoration(WidgetTester tester, String name) {
  final track = find
      .descendant(of: _strip(name), matching: find.byType(Container))
      .first;
  return tester.widget<Container>(track).decoration! as BoxDecoration;
}

double _radius(BoxDecoration d) => (d.borderRadius! as BorderRadius).topLeft.x;

Future<void> _pump(
  WidgetTester tester,
  int selected, {
  ThemeData? theme,
  bool? marker,
  double denseWidth = 300,
}) async {
  tester.view.physicalSize = const Size(800, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    _strips(selected, theme: theme, marker: marker, denseWidth: denseWidth),
  );
  await tester.pumpAndSettle();
}

/// The focus ring that paints right now inside [within], or null.
FocusRing? _shownRing(WidgetTester tester, Finder within) {
  final rings = find.descendant(of: within, matching: find.byType(FocusRing));
  for (var i = 0; i < rings.evaluate().length; i++) {
    final paint = find
        .descendant(of: rings.at(i), matching: find.byType(CustomPaint))
        .first;
    if (tester.widget<CustomPaint>(paint).foregroundPainter != null) {
      return tester.widget<FocusRing>(rings.at(i));
    }
  }
  return null;
}

Future<void> _pumpToolbar(
  WidgetTester tester,
  double width, {
  ThemeData? theme,
}) async {
  tester.view.physicalSize = Size(width, 600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        protocolServiceProvider.overrideWithValue(FakeProtocolService()),
        alignmentProvider.overrideWith(_FakeAlignment.new),
      ],
      child: MaterialApp(
        theme: theme ?? AppTheme.darkTheme,
        home: const Scaffold(
          body: Column(
            children: [
              MainToolbar(),
              Expanded(child: SizedBox()),
            ],
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  useTempConfigDir();
  setUpAll(loadAppFonts);
  pinTraditionalHighlight();

  group('tab strip layout', () {
    testWidgets('strips of a fixed size keep every rect, in every selection', (
      tester,
    ) async {
      for (final selected in [0, 1, 2]) {
        await _pump(tester, selected);
        for (final entry in _fixed.entries) {
          // The track and the tabs: the same whichever tab is selected.
          expect(
            '${_r(tester.getRect(_strip(entry.key)))} | '
            '${_tabs(tester, entry.key).map(_r).join(', ')}',
            entry.value,
            reason: '${entry.key}, tab $selected selected',
          );
        }
      }
    });

    testWidgets('no tab moves when the selection changes', (tester) async {
      // Every tab is as wide as its bold self (the selected tab on the
      // base) in every selection, so the neighbours stay where they are.
      for (final selected in [0, 1, 2]) {
        await _pump(tester, selected);
        for (final entry in _selectedWidths.entries) {
          final widths = entry.value;
          final track = tester.getRect(_strip(entry.key));
          final tabs = _tabs(tester, entry.key);
          var left = 4.0;
          for (var i = 0; i < 3; i++) {
            expect(
              tabs[i].left,
              closeTo(left, 0.02),
              reason: '${entry.key} tab $i, tab $selected selected',
            );
            expect(
              tabs[i].width,
              closeTo(widths[i], 0.02),
              reason: '${entry.key} tab $i, tab $selected selected',
            );
            expect(tabs[i].top, _tops[entry.key]! + 4);
            expect(tabs[i].height, 32);
            left += widths[i] + 3;
          }
          expect(track.width, closeTo(left - 3 + 4, 0.02));
          expect(track.top, _tops[entry.key]);
          expect(track.height, 40);
        }
      }
    });

    testWidgets('the dense strip labels are centred in their tabs', (
      tester,
    ) async {
      // With no marker the label was centred on the base; a marker slot
      // (shown or not) pushed it 6 px left. Now all three agree.
      for (final marker in [null, false, true]) {
        await _pump(tester, 0, marker: marker);
        final tabs = _tabs(tester, 'dense');
        for (var i = 0; i < 3; i++) {
          final label = tester.getRect(find.text('PC-${i + 1}'));
          expect(_r(label), _denseLabels[i], reason: 'marker $marker');
          expect(label.center.dx, closeTo(tabs[i].center.dx, 0.01));
        }
      }
    });

    for (final width in [300.0, 200.0]) {
      testWidgets('the marker dot hangs beside the label, inside its tab, '
          'in a ${width.toInt()} px strip', (tester) async {
        await _pump(tester, 0, marker: true, denseWidth: width);
        final strip = _strip('dense');
        final dots = find.descendant(
          of: strip,
          matching: find.byWidgetPredicate(
            (w) =>
                w is DecoratedBox &&
                (w.decoration as BoxDecoration).shape == BoxShape.circle,
          ),
        );
        expect(dots, findsOneWidget);
        final dot = tester.getRect(dots);
        final label = tester.getRect(find.text('PC-2'));
        final tab = _tabs(tester, 'dense')[1];
        expect(dot.size, const Size(6, 6));
        // 6 px from the bold label's edge; the unselected label is up to
        // 0.4 px narrower and centred in that.
        expect(dot.left - label.right, closeTo(6, 0.3));
        expect(dot.center.dy, closeTo(label.center.dy, 0.01));
        // Inside the tab's own border, so nothing of it is cut or spills.
        expect(tab.deflate(1).contains(dot.topLeft), isTrue);
        expect(tab.deflate(1).contains(dot.bottomRight), isTrue);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('the dot comes and goes without moving anything', (
      tester,
    ) async {
      await _pump(tester, 0, marker: false);
      final before = [
        for (var i = 1; i <= 3; i++) tester.getRect(find.text('PC-$i')),
        ..._tabs(tester, 'dense'),
      ];
      await _pump(tester, 0, marker: true);
      expect([
        for (var i = 1; i <= 3; i++) tester.getRect(find.text('PC-$i')),
        ..._tabs(tester, 'dense'),
      ], before);
    });
  });

  group('tab strip shape', () {
    // Track radius, tab radius: half the strip height, and that minus the
    // 3 px inset and the 1 px border.
    const radii = {
      'wide': (20.0, 16.0),
      'own': (20.0, 16.0),
      'icons40': (20.0, 16.0),
      'icons32': (16.0, 12.0),
      'dense': (16.0, 12.0),
      'pills': (20.0, 16.0),
    };

    testWidgets('the track and every tab are pills', (tester) async {
      await _pump(tester, 1);
      for (final entry in radii.entries) {
        expect(
          _radius(_trackDecoration(tester, entry.key)),
          entry.value.$1,
          reason: '${entry.key} track',
        );
        for (var i = 0; i < 3; i++) {
          expect(
            _radius(_tabDecoration(tester, entry.key, i)),
            entry.value.$2,
            reason: '${entry.key} tab $i',
          );
        }
      }
    });

    testWidgets('the hover and press shape of a tab is the tab', (
      tester,
    ) async {
      await _pump(tester, 0);
      for (final entry in radii.entries) {
        for (var i = 0; i < 3; i++) {
          expect(
            tester.widget<InkWell>(_inks(entry.key).at(i)).borderRadius,
            BorderRadius.circular(entry.value.$2),
            reason: '${entry.key} tab $i',
          );
        }
      }
    });

    testWidgets('the focus ring follows the tab radius', (tester) async {
      await _pump(tester, 0);
      for (final entry in radii.entries) {
        await tester.pumpWidget(const SizedBox());
        await _pump(tester, 0);
        // The first Tab press lands on the second tab of the first strip;
        // walk the focus until a ring shows inside this strip.
        FocusRing? ring;
        for (var i = 0; i < 40 && ring == null; i++) {
          await tester.sendKeyEvent(LogicalKeyboardKey.tab);
          await tester.pump();
          ring = _shownRing(tester, _strip(entry.key));
        }
        expect(ring, isNotNull, reason: entry.key);
        expect(ring!.radius, entry.value.$2, reason: entry.key);
        expect(ring.outside, isFalse);
      }
    });

    testWidgets('a count pill is fully round', (tester) async {
      await _pump(tester, 0);
      for (final label in ['3 colors', 'Off', '2.2']) {
        final pill = find.ancestor(
          of: find.text(label),
          matching: find.byType(Container),
        );
        final box = tester.widget<Container>(pill.first);
        final height = tester.getSize(pill.first).height;
        expect(
          _radius(box.decoration! as BoxDecoration),
          greaterThanOrEqualTo(height / 2),
          reason: label,
        );
      }
    });
  });

  group('selected tab colours', () {
    for (final theme in [AppTheme.darkTheme, AppTheme.lightTheme]) {
      final dark = theme.brightness == Brightness.dark;
      final name = dark ? 'dark' : 'light';

      testWidgets('the selected tab, $name', (tester) async {
        await _pump(tester, 0, theme: theme);
        final cs = Theme.of(tester.element(_strip('wide'))).colorScheme;
        final selected = _tabDecoration(tester, 'wide', 0);
        final other = _tabDecoration(tester, 'wide', 1);
        if (dark) {
          expect(selected.color, cs.primaryContainer);
          expect(
            (selected.border! as Border).top.color,
            cs.primary.withValues(alpha: 0.5),
          );
        } else {
          expect(selected.color, cs.surfaceContainerLowest);
          expect((selected.border! as Border).top.color, cs.outlineVariant);
        }
        // Not selected: no fill, a transparent border of the same width, so
        // no tab changes size when the selection moves.
        expect(other.color!.a, 0);
        final otherBorder = (other.border! as Border).top;
        expect(otherBorder.color.a, 0);
        expect(otherBorder.width, (selected.border! as Border).top.width);

        final label = tester.widget<Text>(find.text('General'));
        expect(label.style!.color, dark ? cs.onPrimaryContainer : cs.onSurface);
        expect(label.style!.fontWeight, FontWeight.w600);
        final unselected = tester.widget<Text>(find.text('Alerts'));
        expect(unselected.style!.color, cs.onSurfaceVariant);
      });

      testWidgets('the selected icon and count pill, $name', (tester) async {
        await _pump(tester, 0, theme: theme);
        final cs = Theme.of(tester.element(_strip('own'))).colorScheme;
        final icon = tester.widget<Icon>(
          find.descendant(of: _inks('own').first, matching: find.byType(Icon)),
        );
        expect(icon.color, dark ? cs.onPrimaryContainer : cs.onSurface);

        BoxDecoration pillOf(String label) =>
            tester
                    .widget<Container>(
                      find
                          .ancestor(
                            of: find.text(label),
                            matching: find.byType(Container),
                          )
                          .first,
                    )
                    .decoration!
                as BoxDecoration;
        expect(
          pillOf('3 colors').color,
          dark
              ? cs.onPrimaryContainer.withValues(alpha: 0.16)
              : cs.primaryContainer,
        );
        expect(
          tester.widget<Text>(find.text('3 colors')).style!.color,
          cs.onPrimaryContainer,
        );
        expect(pillOf('Off').color, cs.surfaceContainerHigh);
        expect(
          tester.widget<Text>(find.text('Off')).style!.color,
          cs.onSurfaceVariant,
        );
      });
    }
  });

  group('toolbar tool buttons', () {
    const tools = ['toolbar-groups', 'toolbar-tasks', 'toolbar-alignment'];

    for (final entry in {
      1280.0: _toolbarWide,
      800.0: _toolbarCompact,
    }.entries) {
      testWidgets('keep their rects at ${entry.key.toInt()} px', (
        tester,
      ) async {
        await _pumpToolbar(tester, entry.key);
        for (final k in entry.value.entries) {
          expect(
            _r(tester.getRect(find.byKey(ValueKey(k.key)))),
            k.value,
            reason: k.key,
          );
        }
      });

      testWidgets('are pills with a pill hover and ring at ${entry.key.toInt()}'
          ' px', (tester) async {
        await _pumpToolbar(tester, entry.key);
        for (final k in tools) {
          final button = find.byKey(ValueKey(k));
          final height = tester.getSize(button).height;
          expect(height, 36);
          final material = tester.widget<Material>(
            find.descendant(of: button, matching: find.byType(Material)).first,
          );
          expect(material.borderRadius, BorderRadius.circular(height / 2));
          final ink = tester.widget<InkWell>(
            find.descendant(of: button, matching: find.byType(InkWell)),
          );
          expect(ink.borderRadius, BorderRadius.circular(height / 2));
          // The ring is on the same radius, 2 px away.
          expect(focusInside(tester, button), isTrue);
          await tester.sendKeyEvent(LogicalKeyboardKey.shiftLeft);
          await tester.pump();
          final ring = shownFocusRing(tester, button);
          expect(ring, isNotNull, reason: k);
          expect(ring!.radius, height / 2, reason: k);
          expect(ring.distance, 2);
          expect(ring.outside, isTrue);
        }
        expect(toolButtonRadius, 18);
      });
    }

    testWidgets('the compact step is 38 x 36 with a full round end', (
      tester,
    ) async {
      await _pumpToolbar(tester, 800);
      for (final k in tools) {
        expect(
          tester.getSize(find.byKey(ValueKey(k))),
          const Size(38, 36),
          reason: k,
        );
      }
    });

    testWidgets('the view switch keeps its place, right edge and height; it '
        'is as wide in either view', (tester) async {
      await _pumpToolbar(tester, 1280);
      final switchRect = tester.getRect(
        find.byKey(const ValueKey('toolbar-view-switch')),
      );
      expect(switchRect.right, closeTo(1268, 0.01));
      // 239.41 on the base, where only the selected tab was bold: both
      // tabs now take their bold width, 1.22 px more.
      expect(switchRect.width, closeTo(240.63, 0.02));
      expect(switchRect.top, 5.5);
      expect(switchRect.height, 40);
      await tester.tap(find.text('Monitoring'), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(
        tester.getRect(find.byKey(const ValueKey('toolbar-view-switch'))),
        switchRect,
      );
    });
  });
}
