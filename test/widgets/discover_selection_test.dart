import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/add_projector/discover_results.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/add_projector_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/dialog_parts.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/focus_ring.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/custom_tooltip.dart';

import '../helpers/fake_protocol_service.dart';
import '../helpers/focus_ring_probe.dart';
import '../helpers/test_config_dir.dart';

// Found order. The fourth is already in the project: it can never be ticked.
// Five rows: the list's viewport shows about four, and only the rows near it
// are built.
const _ips = [
  '192.168.0.101',
  '192.168.0.102',
  '192.168.0.103',
  '192.168.0.104',
  '192.168.0.105',
];
const _inProject = '192.168.0.104';

List<Map<String, dynamic>> _scan() => [
  {'ip': _ips[0], 'name': 'RZ34K', 'status': 'online'},
  {'ip': _ips[1], 'name': 'RZ34K', 'status': 'online'},
  {'ip': _ips[2], 'name': 'RQ25K', 'status': 'unprotected'},
  {'ip': _ips[3], 'name': 'RZ34K', 'status': 'online'},
  {'ip': _ips[4], 'name': _ips[4], 'status': 'auth_error'},
];

Future<FakeProtocolService> _open(
  WidgetTester tester, {
  List<Map<String, dynamic>>? scan,
  Size window = const Size(1600, 1000),
  ThemeData? theme,
  bool mouseOpen = false,
  // A scan that stays open: results are fed through `fake.scanController`.
  bool live = false,
  void Function(List<Map<String, dynamic>>)? onAdd,
}) async {
  tester.view.physicalSize = window;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final fake = FakeProtocolService()..scanResults.addAll(scan ?? _scan());
  if (live) {
    fake.scanController = StreamController<Map<String, dynamic>>();
    addTearDown(() {
      if (!fake.scanController!.isClosed) fake.scanController!.close();
    });
  }
  await tester.pumpWidget(
    ProviderScope(
      overrides: [protocolServiceProvider.overrideWithValue(fake)],
      child: MaterialApp(
        theme: theme ?? AppTheme.darkTheme,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => AddProjectorDialog(
                  existingIps: const [_inProject],
                  onAddProjectors: onAdd ?? (_) {},
                  loadInterfaces: () async => [
                    (name: 'Ethernet', address: '192.168.0.5'),
                  ],
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
  // [mouseOpen]: every click is a mouse click, as a user makes them; a touch
  // tap would put the focus highlight in touch mode and hide a ring.
  final kind = mouseOpen ? PointerDeviceKind.mouse : PointerDeviceKind.touch;
  await tester.tap(find.text('open'), kind: kind);
  await tester.pumpAndSettle();
  await tester.tap(find.text('Discover'), kind: kind);
  await tester.pumpAndSettle();
  await tester.tap(find.widgetWithText(FilledButton, 'Scan'), kind: kind);
  // A running scan animates, so it never settles.
  if (live) {
    await tester.pump(const Duration(milliseconds: 100));
  } else {
    await tester.pumpAndSettle();
  }
  return fake;
}

Finder get _headerBox => find.byKey(const ValueKey('discover-select-all'));
Finder get _arrow => find.byKey(const ValueKey('selection-menu-arrow'));
Finder _row(String ip) =>
    find.ancestor(of: find.text(ip), matching: find.byType(InkWell));
Finder _checkbox(String ip) =>
    find.descendant(of: _row(ip), matching: find.byType(Checkbox));
Finder _footerText(String text) => find.descendant(
  of: find.byType(DialogFooter),
  matching: find.text(text, findRichText: true),
);
Finder _menuItem(String label) => find.widgetWithText(MenuItemButton, label);

Set<String> _ticked(WidgetTester tester) => {
  for (final ip in _ips)
    // A row the scan has not found yet has no checkbox.
    if (_checkbox(ip).evaluate().isNotEmpty &&
        (tester.widget<Checkbox>(_checkbox(ip)).value ?? false))
      ip,
};

bool? _headerValue(WidgetTester tester) => tester
    .widget<Checkbox>(
      find.descendant(of: _headerBox, matching: find.byType(Checkbox)),
    )
    .value;

/// Scrolls the result list when [target] is a row that is not fully in view;
/// anything outside the list (the header) is left alone.
Future<void> _reveal(WidgetTester tester, Finder target) async {
  final inList = find.descendant(of: find.byType(ListView), matching: target);
  if (inList.evaluate().isEmpty) return;
  final list = tester.getRect(find.byType(ListView));
  final row = tester.getRect(target);
  if (row.top >= list.top && row.bottom <= list.bottom) return;
  await tester.ensureVisible(target);
  await tester.pump();
}

Future<void> _click(WidgetTester tester, Finder target) async {
  await _reveal(tester, target);
  await tester.tap(target, kind: PointerDeviceKind.mouse);
  await tester.pump();
}

Future<void> _shiftClick(WidgetTester tester, Finder target) async {
  await _reveal(tester, target);
  await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  await tester.tap(target, kind: PointerDeviceKind.mouse);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  await tester.pump();
}

Future<void> _pastDoubleClick(WidgetTester tester) =>
    tester.pump(const Duration(milliseconds: 600));

Future<void> _openMenu(WidgetTester tester) async {
  await _click(tester, _arrow);
  await tester.pumpAndSettle();
}

Future<void> _pick(WidgetTester tester, String label) async {
  await _openMenu(tester);
  await tester.tap(_menuItem(label), kind: PointerDeviceKind.mouse);
  await tester.pumpAndSettle();
  await _pastDoubleClick(tester);
}

/// The focus ring of a part of the header control: null while it draws none.
FocusRing? _ring(WidgetTester tester, String part) =>
    shownFocusRing(tester, find.byKey(ValueKey(part)));

bool _focusIn(Finder target) {
  final focus = FocusManager.instance.primaryFocus?.context;
  if (focus == null || target.evaluate().isEmpty) return false;
  final element = target.evaluate().first;
  if (focus == element) return true;
  var found = false;
  focus.visitAncestorElements((a) {
    if (a == element) found = true;
    return !found;
  });
  return found;
}

Future<void> _tabTo(WidgetTester tester, Finder target) async {
  for (var i = 0; i < 60 && !_focusIn(target); i++) {
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
  }
  expect(_focusIn(target), isTrue, reason: 'Tab never reached the target');
}

void main() {
  useTempConfigDir();
  // The test font on purpose: with the app fonts the card is shorter and
  // fewer rows are built, and no test here measures text.

  final newOnes = {
    for (final ip in _ips)
      if (ip != _inProject) ip,
  };

  group('after a scan', () {
    testWidgets('every new projector is ticked, the header shows all and the '
        'footer counts them', (tester) async {
      await _open(tester);
      expect(_ticked(tester), newOnes);
      expect(_headerValue(tester), isTrue);
      expect(_footerText('4 of 4 new selected'), findsOneWidget);
      // The projector already in the project is never ticked.
      expect(tester.widget<Checkbox>(_checkbox(_inProject)).onChanged, isNull);
    });

    testWidgets('one header click now clears them, the next ticks them all '
        'again', (tester) async {
      await _open(tester);
      await _click(tester, _headerBox);
      expect(_ticked(tester), isEmpty);
      expect(_footerText('0 of 4 new selected'), findsOneWidget);
      await _pastDoubleClick(tester);
      await _click(tester, _headerBox);
      expect(_ticked(tester), newOnes);
    });

    testWidgets('Scan again ticks the new ones afresh and drops the anchor', (
      tester,
    ) async {
      await _open(tester);
      await _click(tester, _headerBox);
      await _pastDoubleClick(tester);
      await _click(tester, _row(_ips[1])); // anchor on the second
      await tester.tap(
        find.widgetWithText(FilledButton, 'Scan again'),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();
      expect(_ticked(tester), newOnes);
      // A Shift click with no anchor is a plain click: it unticks only itself.
      await _shiftClick(tester, _row(_ips[4]));
      expect(_ticked(tester), newOnes.difference({_ips[4]}));
    });
  });

  group('clicks and Shift+click', () {
    testWidgets('a plain click toggles a row and Ctrl+click is the same', (
      tester,
    ) async {
      await _open(tester);
      await _click(tester, _headerBox);
      await _pastDoubleClick(tester);
      await _click(tester, _row(_ips[0]));
      expect(_ticked(tester), {_ips[0]});
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.tap(_row(_ips[2]), kind: PointerDeviceKind.mouse);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      expect(_ticked(tester), {_ips[0], _ips[2]});
      expect(_footerText('2 of 4 new selected'), findsOneWidget);
    });

    testWidgets('a Shift range skips the projector already in the project', (
      tester,
    ) async {
      await _open(tester);
      await _click(tester, _headerBox);
      await _pastDoubleClick(tester);
      await _click(tester, _row(_ips[1]));
      await _shiftClick(tester, _row(_ips[4]));
      expect(_ticked(tester), {_ips[1], _ips[2], _ips[4]});
      expect(_ticked(tester).contains(_inProject), isFalse);
    });

    testWidgets('Shift on a ticked row unticks the range and keeps the '
        'anchor', (tester) async {
      await _open(tester);
      await _click(tester, _row(_ips[0])); // unticks it, anchor
      await _click(tester, _row(_ips[0])); // ticks it again
      await _shiftClick(tester, _row(_ips[2]));
      expect(_ticked(tester), {_ips[4]});
      // The anchor is still the first row: the range from it to the ticked
      // last row unticks that too.
      await _shiftClick(tester, _row(_ips[4]));
      expect(_ticked(tester), isEmpty);
    });

    testWidgets('Shift ticks an unticked range and rows outside it keep '
        'their state', (tester) async {
      await _open(tester);
      await _click(tester, _headerBox);
      await _pastDoubleClick(tester);
      await _click(tester, _row(_ips[4])); // ticked, outside the range
      await _click(tester, _row(_ips[0]));
      await _shiftClick(tester, _row(_ips[2]));
      expect(_ticked(tester), {_ips[4], _ips[0], _ips[1], _ips[2]});
    });
  });

  group('the header control shape', () {
    testWidgets('is a 52 x 28 pill from the column edge, over the row '
        'checkboxes, and the menu opens from its left', (tester) async {
      await _open(tester);
      final box = tester.getRect(_checkbox(_ips[0]));
      // The header checkbox stays over the row checkboxes.
      expect(tester.getRect(_headerBox).left, box.left);
      final shape = find
          .ancestor(
            of: find.byKey(const ValueKey('selection-part-check')),
            matching: find.byType(Container),
          )
          .first;
      // The control starts 6 px left of the checkboxes, the column's edge
      // (it was 2 px left, 4 px in), and ends where it did.
      final control = tester.getRect(shape);
      expect(control.size, const Size(52, 28));
      expect(control.left, box.left - 6);
      expect(control.right, box.left + 46);
      // The chevron box is 1 px further right.
      expect(tester.getRect(_arrow).left, box.left + 25);
      await _openMenu(tester);
      expect(tester.getRect(_menuItem('Select all')).left, control.left + 6);
    });
  });

  group('the quick-filter menu', () {
    testWidgets('lists Select all, Online, No login, Wrong login and Clear '
        'selection with their counts', (tester) async {
      await _open(tester);
      await _openMenu(tester);
      for (final entry in {
        'Select all': '4',
        'Online': '2',
        'No login': '1',
        'Wrong login': '1',
      }.entries) {
        expect(
          find.descendant(
            of: _menuItem(entry.key),
            matching: find.text(entry.value),
          ),
          findsOneWidget,
          reason: entry.key,
        );
      }
      expect(_menuItem('Clear selection'), findsOneWidget);
    });

    testWidgets('a filter replaces the selection, never the project row, and '
        'the footer follows', (tester) async {
      await _open(tester);
      await _pick(tester, 'Online');
      expect(_ticked(tester), {_ips[0], _ips[1]});
      expect(_footerText('2 of 4 new selected'), findsOneWidget);
      await _pick(tester, 'Wrong login');
      expect(_ticked(tester), {_ips[4]});
      await _pick(tester, 'No login');
      expect(_ticked(tester), {_ips[2]});
    });

    testWidgets('the current line has the check, Select all is current when '
        'everything is ticked', (tester) async {
      await _open(tester);
      await _openMenu(tester);
      expect(
        find.descendant(
          of: _menuItem('Select all'),
          matching: find.byIcon(Icons.check),
        ),
        findsOneWidget,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      await _pick(tester, 'Online');
      await _openMenu(tester);
      expect(
        find.descendant(
          of: _menuItem('Online'),
          matching: find.byIcon(Icons.check),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: _menuItem('Select all'),
          matching: find.byIcon(Icons.check),
        ),
        findsNothing,
      );
    });

    testWidgets('a filter nothing matches is dimmed and cannot be picked', (
      tester,
    ) async {
      await _open(
        tester,
        scan: [
          {'ip': _ips[0], 'name': 'RZ34K', 'status': 'online'},
          {'ip': _ips[1], 'name': 'RZ34K', 'status': 'online'},
        ],
      );
      await _openMenu(tester);
      for (final label in ['No login', 'Wrong login']) {
        expect(
          tester.widget<MenuItemButton>(_menuItem(label)).onPressed,
          isNull,
          reason: label,
        );
      }
      expect(
        tester.widget<MenuItemButton>(_menuItem('Online')).onPressed,
        isNotNull,
      );
    });

    testWidgets('Clear selection empties the list and drops the anchor', (
      tester,
    ) async {
      await _open(tester);
      await _click(tester, _row(_ips[0]));
      await _pick(tester, 'Clear selection');
      expect(_ticked(tester), isEmpty);
      await _shiftClick(tester, _row(_ips[2]));
      expect(_ticked(tester), {_ips[2]});
    });
  });

  group('the keyboard', () {
    testWidgets('Tab to the arrow, Enter, Down, Enter picks, focus back on '
        'the arrow; Escape closes with focus on the arrow', (tester) async {
      await _open(tester);
      await _pick(tester, 'Online');
      await _tabTo(tester, _arrow);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(_focusIn(_menuItem('Online')), isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(_focusIn(_menuItem('No login')), isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(_ticked(tester), {_ips[2]});
      expect(_focusIn(_arrow), isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(_menuItem('Select all'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(_menuItem('Select all'), findsNothing);
      expect(_focusIn(_arrow), isTrue);
      expect(find.byType(AddProjectorDialog), findsOneWidget);
    });

    testWidgets('Space on a row toggles it once however long it is held, '
        'Shift+Space ticks the range', (tester) async {
      await _open(tester);
      await _click(tester, _headerBox);
      await _pastDoubleClick(tester);
      await _tabTo(tester, _checkbox(_ips[0]));
      await tester.sendKeyDownEvent(LogicalKeyboardKey.space);
      for (var i = 0; i < 4; i++) {
        await tester.sendKeyRepeatEvent(LogicalKeyboardKey.space);
      }
      await tester.sendKeyUpEvent(LogicalKeyboardKey.space);
      await tester.pump();
      expect(_ticked(tester), {_ips[0]});

      await _tabTo(tester, _checkbox(_ips[2]));
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();
      expect(_ticked(tester), {_ips[0], _ips[1], _ips[2]});
    });

    testWidgets('a held Enter opens the menu once and presses nothing in it', (
      tester,
    ) async {
      await _open(tester);
      await _tabTo(tester, _arrow);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      for (var i = 0; i < 4; i++) {
        await tester.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
        await tester.pump();
      }
      expect(_menuItem('Select all'), findsOneWidget);
      expect(_ticked(tester), newOnes);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
    });

    testWidgets('Ctrl+A in the list ticks every new projector', (tester) async {
      await _open(tester);
      await _click(tester, _headerBox);
      await _pastDoubleClick(tester);
      await _click(tester, _row(_ips[0]));
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      expect(_ticked(tester), newOnes);
    });

    testWidgets('Cmd+A does it on macOS', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      await _open(tester);
      await _click(tester, _headerBox);
      await _pastDoubleClick(tester);
      await _click(tester, _row(_ips[0]));
      await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
      await tester.pump();
      expect(_ticked(tester), newOnes);
      debugDefaultTargetPlatformOverride = null;
    });
  });

  group('layout and look', () {
    // At 800 x 600 the list shows no more than a row or two, so a row is
    // measured only when it is built.
    Map<String, Rect> rects(WidgetTester tester) => {
      'header box': tester.getRect(_headerBox),
      'arrow': tester.getRect(_arrow),
      'projector header': tester.getRect(find.text('Projector')),
      'ip header': tester.getRect(find.text('IP address')),
      'status header': tester.getRect(find.text('Status')),
      if (find.text(_ips[0]).evaluate().isNotEmpty) ...{
        'row box': tester.getRect(_checkbox(_ips[0])),
        'row ip': tester.getRect(find.text(_ips[0])),
      },
    };

    for (final window in [const Size(1280, 720), const Size(800, 600)]) {
      testWidgets('nothing moves between none, partial, all and the open menu '
          'at ${window.width.toInt()} x ${window.height.toInt()}', (
        tester,
      ) async {
        await _open(tester, window: window);
        final all = rects(tester);
        await _click(tester, _headerBox); // clears
        await _pastDoubleClick(tester);
        expect(rects(tester), all);
        await _pick(tester, 'Online'); // partial
        expect(_headerValue(tester), isNull);
        expect(rects(tester), all);
        await _openMenu(tester);
        expect(rects(tester), all);
      });
    }

    testWidgets('the check column is 56 px: the row mark sits 6 px in', (
      tester,
    ) async {
      await _open(tester, window: const Size(1280, 720));
      final row = tester.getRect(_row(_ips[0]));
      expect(tester.getRect(_checkbox(_ips[0])).left - row.left, 6);
      // The IP column keeps its place: 56 + the flexible Projector column.
      expect(
        tester.getRect(find.text('IP address')).left,
        tester.getRect(find.text(_ips[0])).left,
      );
    });

    testWidgets('a click leaves no ink on a row', (tester) async {
      await _open(tester);
      final ink = tester.widget<InkWell>(_row(_ips[0]));
      expect(ink.splashFactory, NoSplash.splashFactory);
      expect(ink.highlightColor, Colors.transparent);
    });

    testWidgets('the menu opens in the light theme', (tester) async {
      await _open(tester, theme: AppTheme.lightTheme);
      await _openMenu(tester);
      expect(_menuItem('Select all'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the results card is still the DiscoverResults', (
      tester,
    ) async {
      await _open(tester);
      expect(find.byType(DiscoverResults), findsOneWidget);
    });
  });

  group('fix round 1', () {
    Future<void> doubleTap(WidgetTester tester, Finder target) async {
      await tester.tap(target, kind: PointerDeviceKind.mouse);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(target, kind: PointerDeviceKind.mouse);
      await tester.pump();
    }

    Future<void> shiftTab(WidgetTester tester) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();
    }

    testWidgets('QA-118 a double click on the menu arrow leaves the menu '
        'open', (tester) async {
      await _open(tester);
      await doubleTap(tester, _arrow);
      await tester.pumpAndSettle();
      expect(_menuItem('Select all'), findsOneWidget);
    });

    testWidgets('QA-119 a Shift double click on a row acts once and keeps '
        'what was ticked before', (tester) async {
      await _open(tester);
      await _click(tester, _headerBox);
      await _pastDoubleClick(tester);
      await _click(tester, _row(_ips[2]));
      await _pastDoubleClick(tester);
      await _click(tester, _row(_ips[0]));
      await _pastDoubleClick(tester);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await doubleTap(tester, _row(_ips[1]));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();
      expect(_ticked(tester), {_ips[0], _ips[1], _ips[2]});
    });

    testWidgets('QA-121 a row is not a Tab stop: its checkbox is, and a '
        'held Space toggles it once', (tester) async {
      await _open(tester);
      await _tabTo(tester, _arrow);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(_focusIn(_checkbox(_ips[0])), isTrue);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.space);
      for (var i = 0; i < 3; i++) {
        await tester.sendKeyRepeatEvent(LogicalKeyboardKey.space);
      }
      await tester.sendKeyUpEvent(LogicalKeyboardKey.space);
      await tester.pump();
      expect(_ticked(tester), newOnes.difference({_ips[0]}));
    });

    testWidgets('UI-R-124 a mouse-only pick leaves no focus on the control '
        'and no ring', (tester) async {
      await _open(tester, mouseOpen: true);
      await _pick(tester, 'Online');
      expect(_focusIn(_arrow), isFalse);
      expect(_ring(tester, 'selection-part-arrow'), isNull);
    });

    testWidgets('UI-R-125 Shift+Tab from the arrow reaches the header '
        'checkbox, also with the list scrolled', (tester) async {
      await _open(tester);
      await tester.dragFrom(
        tester.getCenter(_row(_ips[0])),
        const Offset(0, -30),
      );
      await tester.pumpAndSettle();
      // The drag left the focus on the list's own node: the first Tab from
      // there must still land on a real stop.
      await _tabTo(tester, _arrow);
      await shiftTab(tester);
      expect(_focusIn(_headerBox), isTrue);
    });

    testWidgets('UI-R-126 the header checkbox tooltip sits below it', (
      tester,
    ) async {
      await _open(tester);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      addTearDown(mouse.removePointer);
      await mouse.moveTo(tester.getCenter(_headerBox));
      await tester.pump(const Duration(seconds: 1));
      final bubble = tester.getRect(find.byType(TooltipBubble));
      expect(
        bubble.top,
        greaterThanOrEqualTo(tester.getRect(_headerBox).bottom),
      );
    });

    testWidgets('UI-R-128 the checkbox and the arrow have the same focus '
        'look, each around its own part (the arrow part ends round)', (
      tester,
    ) async {
      await _open(tester);
      FocusRing? ring(String part) => _ring(tester, part);

      await _tabTo(tester, _headerBox);
      final check = ring('selection-part-check');
      expect(check, isNotNull);
      expect(ring('selection-part-arrow'), isNull);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      final arrow = ring('selection-part-arrow');
      expect(arrow, isNotNull);
      expect(ring('selection-part-check'), isNull);
      // The checkbox's own 24 px ring (as every row's), the arrow part's
      // 22 x 28 ring with a round end.
      expect(check!.radius, 8);
      expect(arrow!.radius, 11);
      expect(arrow.outside, check.outside);
      expect(arrow.distance, check.distance);
    });
  });

  group('fix round 2', () {
    testWidgets('UI-R-130 a row checkbox shows the same ring as the header, '
        'no Material disc', (tester) async {
      await _open(tester);
      FocusRing? ringOf(String ip) => shownFocusRing(tester, _checkbox(ip));

      expect(ringOf(_ips[0]), isNull);
      await _tabTo(tester, _checkbox(_ips[0]));
      final ring = ringOf(_ips[0]);
      expect(ring, isNotNull);
      expect(ring!.radius, 8);
      expect(
        tester.widget<Checkbox>(_checkbox(_ips[0])).overlayColor?.resolve({
          WidgetState.focused,
        }),
        Colors.transparent,
      );
      expect(ringOf(_ips[1]), isNull);
    });

    testWidgets('UI-R-131 a mouse click on another row takes the focus and '
        'the ring off the row Tab had reached, so Space does not toggle it', (
      tester,
    ) async {
      await _open(tester, mouseOpen: true);
      await _click(tester, _headerBox);
      await _pastDoubleClick(tester);
      await _tabTo(tester, _checkbox(_ips[0]));
      await _click(tester, _row(_ips[2]));
      expect(_ticked(tester), {_ips[2]});
      expect(_focusIn(_checkbox(_ips[0])), isFalse);
      expect(shownFocusRing(tester, _checkbox(_ips[0])), isNull);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump();
      expect(_ticked(tester), {_ips[2]});
    });

    testWidgets('F1 F4 after a mouse pick Ctrl+A selects all and one Escape '
        'closes the dialog', (tester) async {
      await _open(tester, mouseOpen: true);
      await _pick(tester, 'Online');
      expect(_focusIn(_arrow), isFalse);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      expect(_ticked(tester), newOnes);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(AddProjectorDialog), findsNothing);
    });
  });

  group('QA-123 a selection change during a scan', () {
    // A running scan animates and never settles: step the clock instead.
    Future<void> step(WidgetTester tester) =>
        tester.pump(const Duration(milliseconds: 300));

    Future<void> found(
      WidgetTester tester,
      FakeProtocolService fake,
      List<int> indexes,
    ) async {
      for (final i in indexes) {
        fake.scanController!.add(_scan()[i]);
        await step(tester);
      }
    }

    Future<void> endScan(WidgetTester tester, FakeProtocolService fake) async {
      await fake.scanController!.close();
      await step(tester);
      await step(tester);
    }

    Future<void> pickLive(WidgetTester tester, String label) async {
      await _click(tester, _arrow);
      await step(tester);
      await tester.tap(_menuItem(label), kind: PointerDeviceKind.mouse);
      await step(tester);
      await _pastDoubleClick(tester);
    }

    Future<void> ctrlA(WidgetTester tester) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
    }

    FilledButton addButton(WidgetTester tester) => tester.widget<FilledButton>(
      find.byKey(const ValueKey('dialog-footer-action')),
    );

    testWidgets('untouched, every projector found is ticked', (tester) async {
      final fake = await _open(tester, scan: const [], live: true);
      await found(tester, fake, [0, 1]);
      await found(tester, fake, [2, 3, 4]);
      expect(_ticked(tester), newOnes);
      expect(_footerText('4 of 4 new selected'), findsOneWidget);
      expect(addButton(tester).onPressed, isNull); // still scanning
      await endScan(tester, fake);
      expect(addButton(tester).onPressed, isNotNull);
    });

    testWidgets('Clear selection keeps later projectors unticked', (
      tester,
    ) async {
      List<Map<String, dynamic>>? added;
      final fake = await _open(
        tester,
        scan: const [],
        live: true,
        onAdd: (list) => added = list,
      );
      await found(tester, fake, [0, 1]);
      expect(_ticked(tester).length, 2);
      await pickLive(tester, 'Clear selection');
      await found(tester, fake, [2, 3, 4]);
      expect(_ticked(tester), isEmpty);
      expect(_footerText('0 of 4 new selected'), findsOneWidget);
      await endScan(tester, fake);
      expect(_ticked(tester), isEmpty);
      expect(_footerText('0 of 4 new selected'), findsOneWidget);
      expect(addButton(tester).onPressed, isNull);
      await _click(tester, _row(_ips[2]));
      expect(addButton(tester).onPressed, isNotNull);
      await tester.tap(
        find.byKey(const ValueKey('dialog-footer-action')),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();
      expect([for (final p in added!) p['ip']], [_ips[2]]);
    });

    testWidgets('Online keeps a Wrong login projector found later unticked '
        'and keeps its check', (tester) async {
      List<Map<String, dynamic>>? added;
      final fake = await _open(
        tester,
        scan: const [],
        live: true,
        onAdd: (list) => added = list,
      );
      await found(tester, fake, [0, 1]);
      await pickLive(tester, 'Online');
      await found(tester, fake, [2, 3, 4]);
      expect(_ticked(tester), {_ips[0], _ips[1]});
      expect(_footerText('2 of 4 new selected'), findsOneWidget);
      await _click(tester, _arrow);
      await step(tester);
      expect(
        find.descendant(
          of: _menuItem('Online'),
          matching: find.byIcon(Icons.check),
        ),
        findsOneWidget,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await step(tester);
      await endScan(tester, fake);
      expect(_ticked(tester), {_ips[0], _ips[1]});
      expect(addButton(tester).onPressed, isNotNull);
      await tester.tap(
        find.byKey(const ValueKey('dialog-footer-action')),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();
      expect([for (final p in added!) p['ip']], [_ips[0], _ips[1]]);
    });

    testWidgets('a row click keeps later projectors unticked', (tester) async {
      final fake = await _open(tester, scan: const [], live: true);
      await found(tester, fake, [0, 1]);
      await _click(tester, _row(_ips[0])); // unticks it
      await found(tester, fake, [2, 3, 4]);
      expect(_ticked(tester), {_ips[1]});
      expect(_footerText('1 of 4 new selected'), findsOneWidget);
      await endScan(tester, fake);
      expect(_ticked(tester), {_ips[1]});
      expect(addButton(tester).onPressed, isNotNull);
    });

    testWidgets('Ctrl+A keeps later projectors unticked', (tester) async {
      final fake = await _open(tester, scan: const [], live: true);
      await found(tester, fake, [0, 1, 3]);
      // A click on the row already in the project takes the focus into the
      // list and changes nothing, so it must not stop later ones ticking.
      await _click(tester, _row(_inProject));
      await found(tester, fake, [2]);
      expect(_ticked(tester), {_ips[0], _ips[1], _ips[2]});
      await ctrlA(tester);
      await found(tester, fake, [4]);
      expect(_ticked(tester), {_ips[0], _ips[1], _ips[2]});
      expect(_footerText('3 of 4 new selected'), findsOneWidget);
      await endScan(tester, fake);
      expect(_ticked(tester), {_ips[0], _ips[1], _ips[2]});
    });

    testWidgets('the header checkbox keeps later projectors unticked', (
      tester,
    ) async {
      final fake = await _open(tester, scan: const [], live: true);
      await found(tester, fake, [0, 1]);
      await _click(tester, _headerBox); // everything ticked, so it clears
      await found(tester, fake, [2, 3, 4]);
      expect(_ticked(tester), isEmpty);
      expect(_footerText('0 of 4 new selected'), findsOneWidget);
      await endScan(tester, fake);
      expect(addButton(tester).onPressed, isNull);
    });

    testWidgets('Scan again after a changed selection ticks every new one '
        'again', (tester) async {
      final fake = await _open(tester, scan: const [], live: true);
      await found(tester, fake, [0, 1]);
      await pickLive(tester, 'Clear selection');
      await found(tester, fake, [2]);
      await endScan(tester, fake);
      expect(_ticked(tester), isEmpty);
      fake.scanController = StreamController<Map<String, dynamic>>();
      addTearDown(fake.scanController!.close);
      await tester.tap(
        find.widgetWithText(FilledButton, 'Scan again'),
        kind: PointerDeviceKind.mouse,
      );
      await step(tester);
      await found(tester, fake, [0, 1]);
      await found(tester, fake, [2, 3, 4]);
      expect(_ticked(tester), newOnes);
      expect(_footerText('4 of 4 new selected'), findsOneWidget);
    });
  });
}
