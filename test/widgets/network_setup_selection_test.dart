import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/easynt_device.dart';
import 'package:projector_grid/features/workspace/presentation/providers/device_setup_account_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/easynt_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/dialog_parts.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/focus_ring.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/custom_tooltip.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/projector_network_setup_dialog.dart';

import '../helpers/app_fonts.dart';
import '../helpers/easynt_fake_device.dart';
import '../helpers/fake_easynt_service.dart';
import '../helpers/focus_ring_probe.dart';
import '../helpers/test_config_dir.dart';

const _ethernet = (name: 'Ethernet', address: '192.168.0.5');

// Table order: n1 to n5 on this subnet (by IP), o1 and o2 on another
// subnet, then the unsupported u1.
const _n1 = 'B8208E000011';
const _n2 = 'B8208E000012';
const _n3 = 'B8208E000013';
const _n4 = 'B8208E000014';
const _n5 = 'B8208E000015';
const _o1 = 'B8208E000021';
const _o2 = 'B8208E000022';
const _u1 = 'B8208E000031';

List<EasyntDevice> _units() => [
  easyntFakeDevice(mac: _n1, name: 'N1', ip: '192.168.0.11'),
  easyntFakeDevice(
    mac: _n2,
    name: 'N2',
    ip: '192.168.0.12',
    status: EasyntAccountStatus.setUp,
  ),
  easyntFakeDevice(
    mac: _n3,
    name: 'N3',
    ip: '192.168.0.13',
    status: EasyntAccountStatus.setUp,
  ),
  easyntFakeDevice(mac: _n4, name: 'N4', ip: '192.168.0.14'),
  easyntFakeDevice(
    mac: _n5,
    name: 'N5',
    ip: '192.168.0.15',
    status: EasyntAccountStatus.setUp,
  ),
  easyntFakeDevice(mac: _o1, name: 'O1', ip: '10.0.4.15'),
  easyntFakeDevice(
    mac: _o2,
    name: 'O2',
    ip: '10.0.4.16',
    status: EasyntAccountStatus.setUp,
  ),
  easyntFakeDevice(
    mac: _u1,
    name: 'U1',
    ip: '192.168.0.60',
    protocol: '0003',
    status: EasyntAccountStatus.unsupported,
  ),
];

Future<void> _open(
  WidgetTester tester, {
  List<EasyntDevice>? devices,
  Size window = const Size(1600, 1000),
  ThemeData? theme,
  bool mouseOpen = false,
}) async {
  tester.view.physicalSize = window;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(const SizedBox());
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        easyntServiceProvider.overrideWithValue(
          FakeEasyntService(devices: devices ?? _units()),
        ),
        deviceSetupAccountProvider.overrideWithValue(fakeDeviceSetupAccount),
      ],
      child: MaterialApp(
        theme: theme ?? AppTheme.darkTheme,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => ProjectorNetworkSetupDialog(
                  loadInterfaces: () async => [_ethernet],
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
  // [mouseOpen]: a mouse click, as a user opens it; a touch tap would put the
  // focus highlight in touch mode and hide a ring a mouse user sees. Tests
  // that make a mouse of their own use the touch tap, the mouse device would
  // be added twice.
  await tester.tap(
    find.text('open'),
    kind: mouseOpen ? PointerDeviceKind.mouse : PointerDeviceKind.touch,
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pumpAndSettle();
}

Finder _key(String k) => find.byKey(ValueKey(k));
Finder _row(String mac) => _key('network-row-$mac');
Finder _checkbox(String mac) =>
    find.descendant(of: _row(mac), matching: find.byType(Checkbox));
Finder get _headerBox => _key('network-select-all');
Finder get _arrow => _key('selection-menu-arrow');
Finder _footerText(String text) => find.descendant(
  of: find.byType(DialogFooter),
  matching: find.text(text, findRichText: true),
);
Finder _menuItem(String label) => find.widgetWithText(MenuItemButton, label);

bool _checked(WidgetTester tester, String mac) =>
    tester.widget<Checkbox>(_checkbox(mac)).value ?? false;

bool? _headerValue(WidgetTester tester) => tester
    .widget<Checkbox>(
      find.descendant(of: _headerBox, matching: find.byType(Checkbox)),
    )
    .value;

Set<String> _ticked(WidgetTester tester) => {
  for (final mac in [_n1, _n2, _n3, _n4, _n5, _o1, _o2, _u1])
    if (_checked(tester, mac)) mac,
};

Future<void> _click(WidgetTester tester, Finder target) async {
  await tester.tap(target, kind: PointerDeviceKind.mouse);
  await tester.pump();
}

Future<void> _shiftClick(WidgetTester tester, Finder target) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  await tester.tap(target, kind: PointerDeviceKind.mouse);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  await tester.pump();
}

/// Waits out the double-click interval that guards the header and a menu
/// pick.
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

/// Scrolls the table sideways by a jump (a drag would press in the list and
/// take the focus off the control a test has just reached).
Future<void> _jumpTable(WidgetTester tester, double offset) async {
  final state = tester.state<ScrollableState>(
    find
        .descendant(
          of: _key('network-setup-table-scroll'),
          matching: find.byType(Scrollable),
        )
        .first,
  );
  state.position.jumpTo(offset.clamp(0.0, state.position.maxScrollExtent));
  await tester.pumpAndSettle();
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
  setUpAll(loadAppFonts);

  group('clicks', () {
    testWidgets('a plain click on a row ticks it, the next click unticks it, '
        'and the footer and Configure follow', (tester) async {
      await _open(tester);
      await _click(tester, _row(_n2));
      expect(_ticked(tester), {_n2});
      expect(
        _footerText('The selected projector can be added'),
        findsOneWidget,
      );
      expect(find.text('1 selected'), findsOneWidget);
      expect(_key('network-configure'), findsOneWidget);

      // Past the double-click interval: a second click on the same row inside
      // it does nothing.
      await _pastDoubleClick(tester);
      await _click(tester, _row(_n2));
      expect(_ticked(tester), isEmpty);
      expect(
        _footerText('Select projectors to configure or add them'),
        findsOneWidget,
      );
      expect(_key('network-configure'), findsNothing);
    });

    testWidgets('a click on the checkbox itself does the same', (tester) async {
      await _open(tester);
      await _click(tester, _checkbox(_n3));
      expect(_ticked(tester), {_n3});
    });

    testWidgets('Ctrl+click is a plain click', (tester) async {
      await _open(tester);
      await _click(tester, _row(_n1));
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.tap(_row(_n3), kind: PointerDeviceKind.mouse);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      // No range: n2 between them stays unticked.
      expect(_ticked(tester), {_n1, _n3});
    });

    testWidgets('an unsupported row cannot be ticked by a click', (
      tester,
    ) async {
      await _open(tester);
      await _click(tester, _row(_u1));
      expect(_ticked(tester), isEmpty);
    });
  });

  group('Shift+click', () {
    testWidgets('ticks every row from the anchor to the clicked row', (
      tester,
    ) async {
      await _open(tester);
      await _click(tester, _row(_n2));
      await _shiftClick(tester, _row(_n4));
      expect(_ticked(tester), {_n2, _n3, _n4});
      // n4 has no login yet: it can be configured, not added.
      expect(_footerText('2 of the selected can be added'), findsOneWidget);
      expect(find.text('3 selected'), findsOneWidget);
    });

    testWidgets('works upward too', (tester) async {
      await _open(tester);
      await _click(tester, _row(_n4));
      await _shiftClick(tester, _row(_n2));
      expect(_ticked(tester), {_n2, _n3, _n4});
    });

    testWidgets('on a ticked row it unticks the range', (tester) async {
      await _open(tester);
      await _click(tester, _row(_n1));
      await _shiftClick(tester, _row(_n5));
      expect(_ticked(tester), {_n1, _n2, _n3, _n4, _n5});
      // The anchor is still n1: Shift on a ticked n3 unticks n1 to n3.
      await _shiftClick(tester, _row(_n3));
      expect(_ticked(tester), {_n4, _n5});
    });

    testWidgets('does not move the anchor', (tester) async {
      await _open(tester);
      await _click(tester, _row(_n1));
      await _shiftClick(tester, _row(_n2));
      await _shiftClick(tester, _row(_n4));
      expect(_ticked(tester), {_n1, _n2, _n3, _n4});
    });

    testWidgets('rows outside the range keep their state', (tester) async {
      await _open(tester);
      await _click(tester, _row(_o2));
      await _click(tester, _row(_n2));
      await _shiftClick(tester, _row(_n4));
      expect(_ticked(tester), {_o2, _n2, _n3, _n4});
    });

    testWidgets('with no anchor it is a plain click and sets the anchor', (
      tester,
    ) async {
      await _open(tester);
      await _shiftClick(tester, _row(_n3));
      expect(_ticked(tester), {_n3});
      await _shiftClick(tester, _row(_n5));
      expect(_ticked(tester), {_n3, _n4, _n5});
    });

    testWidgets('a range that reaches the unsupported row skips it', (
      tester,
    ) async {
      await _open(tester);
      await _click(tester, _row(_o1));
      await _shiftClick(tester, _row(_u1));
      // The click on a row that cannot be ticked changes nothing.
      expect(_ticked(tester), {_o1});
    });
  });

  group('the header checkbox', () {
    testWidgets('nothing ticked: a click ticks every unit that can be, not '
        'the unsupported one, and it shows all, not the dash', (tester) async {
      await _open(tester);
      expect(_headerValue(tester), isFalse);
      await _click(tester, _headerBox);
      expect(_ticked(tester), {_n1, _n2, _n3, _n4, _n5, _o1, _o2});
      expect(_headerValue(tester), isTrue);
      expect(find.text('7 selected'), findsOneWidget);
      expect(_footerText('3 of the selected can be added'), findsOneWidget);
    });

    testWidgets('all ticked: a click clears', (tester) async {
      await _open(tester);
      await _click(tester, _headerBox);
      await _pastDoubleClick(tester);
      await _click(tester, _headerBox);
      expect(_ticked(tester), isEmpty);
      expect(_headerValue(tester), isFalse);
    });

    testWidgets('the dash: a click clears, it does not select all', (
      tester,
    ) async {
      await _open(tester);
      await _click(tester, _row(_n1));
      expect(_headerValue(tester), isNull);
      await _click(tester, _headerBox);
      expect(_ticked(tester), isEmpty);
    });

    testWidgets('the second click of a double click does nothing', (
      tester,
    ) async {
      await _open(tester);
      await tester.tap(_headerBox, kind: PointerDeviceKind.mouse);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(_headerBox, kind: PointerDeviceKind.mouse);
      await tester.pump();
      expect(_ticked(tester).length, 7);
    });

    testWidgets('the tooltip says what the next click does', (tester) async {
      await _open(tester);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      addTearDown(mouse.removePointer);
      await mouse.moveTo(tester.getCenter(_headerBox));
      await tester.pump(const Duration(seconds: 2));
      expect(find.text('Select all (7)'), findsOneWidget);

      await mouse.moveTo(Offset.zero);
      await tester.pump(const Duration(seconds: 1));
      await _click(tester, _headerBox);
      await mouse.moveTo(tester.getCenter(_headerBox));
      await tester.pump(const Duration(seconds: 2));
      expect(find.text('Clear selection'), findsOneWidget);
      await mouse.moveTo(Offset.zero);
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('resets the anchor: a Shift click after it is a plain click', (
      tester,
    ) async {
      await _open(tester);
      await _click(tester, _row(_n1));
      await _click(tester, _headerBox); // dash: clears
      await _shiftClick(tester, _row(_n4));
      expect(_ticked(tester), {_n4});
    });
  });

  group('the quick-filter menu', () {
    testWidgets('lists Select all, the four filters and Clear selection with '
        'their counts', (tester) async {
      await _open(tester);
      await _openMenu(tester);
      for (final entry in {
        'Select all': '7',
        'Not set up': '3',
        'Set up': '4',
        'Can be added': '3',
        'Other subnet': '2',
      }.entries) {
        final item = _menuItem(entry.key);
        expect(item, findsOneWidget, reason: entry.key);
        expect(
          find.descendant(of: item, matching: find.text(entry.value)),
          findsOneWidget,
          reason: entry.key,
        );
      }
      expect(_menuItem('Clear selection'), findsOneWidget);
    });

    testWidgets('the menu is 240 px wide with 36 px lines, just under the '
        'control', (tester) async {
      await _open(tester);
      await _openMenu(tester);
      // 240 less the menu's 6 px inset each side.
      final line = tester.getRect(_menuItem('Select all'));
      expect(line.width, 228);
      expect(line.height, 36);
      expect(tester.getSize(_menuItem('Set up')).height, 36);
      expect(line.top, greaterThan(tester.getRect(_arrow).bottom));
      expect(line.left, greaterThanOrEqualTo(tester.getRect(_arrow).left - 40));
      // The menu opens from the control, which stands at the column edge:
      // the menu's 6 px inset from there (10 when the control was 4 px in).
      expect(line.left - tester.getRect(_row(_n1)).left, 6);
    });

    testWidgets('a filter replaces the selection and the footer, Configure '
        'and Add selected follow it', (tester) async {
      await _open(tester);
      await _click(tester, _row(_n1));
      await _pick(tester, 'Set up');
      expect(_ticked(tester), {_n2, _n3, _n5, _o2});
      expect(_footerText('3 of the selected can be added'), findsOneWidget);
      expect(find.text('4 selected'), findsOneWidget);
      expect(
        tester.widget<FilledButton>(_key('network-add-selected')).onPressed,
        isNotNull,
      );

      await _pick(tester, 'Other subnet');
      expect(_ticked(tester), {_o1, _o2});
      expect(_footerText('None of the selected can be added'), findsOneWidget);
      expect(
        tester.widget<FilledButton>(_key('network-add-selected')).onPressed,
        isNull,
      );
    });

    testWidgets('Not set up and Can be added tick exactly what they count', (
      tester,
    ) async {
      await _open(tester);
      await _pick(tester, 'Not set up');
      expect(_ticked(tester), {_n1, _n4, _o1});
      await _pick(tester, 'Can be added');
      expect(_ticked(tester), {_n2, _n3, _n5});
      expect(_footerText('3 of the selected can be added'), findsOneWidget);
    });

    testWidgets('the line whose set is the selection carries the check', (
      tester,
    ) async {
      await _open(tester);
      await _pick(tester, 'Not set up');
      await _openMenu(tester);
      Finder check(String label) => find.descendant(
        of: _menuItem(label),
        matching: find.byIcon(Icons.check),
      );
      expect(check('Not set up'), findsOneWidget);
      expect(check('Set up'), findsNothing);
      expect(check('Select all'), findsNothing);
    });

    testWidgets('Select all ticks every unit that can be and Clear selection '
        'empties it', (tester) async {
      await _open(tester);
      await _pick(tester, 'Select all');
      expect(_ticked(tester).length, 7);
      await _pick(tester, 'Clear selection');
      expect(_ticked(tester), isEmpty);
    });

    testWidgets('a filter and Clear selection reset the anchor', (
      tester,
    ) async {
      await _open(tester);
      await _click(tester, _row(_n1));
      await _pick(tester, 'Other subnet');
      await _shiftClick(tester, _row(_n4));
      // No anchor: n4 alone joins the filter's set.
      expect(_ticked(tester), {_o1, _o2, _n4});

      await _click(tester, _row(_n1));
      await _pick(tester, 'Clear selection');
      await _shiftClick(tester, _row(_n3));
      expect(_ticked(tester), {_n3});
    });

    testWidgets('a filter nothing matches is dimmed and cannot be picked', (
      tester,
    ) async {
      await _open(
        tester,
        devices: [
          easyntFakeDevice(mac: _n1, ip: '192.168.0.11'),
          easyntFakeDevice(
            mac: _n2,
            ip: '192.168.0.12',
            status: EasyntAccountStatus.setUp,
          ),
        ],
      );
      await _openMenu(tester);
      final other = _menuItem('Other subnet');
      expect(other, findsOneWidget);
      expect(tester.widget<MenuItemButton>(other).onPressed, isNull);
      expect(
        find.descendant(of: other, matching: find.text('0')),
        findsOneWidget,
      );
      expect(
        tester.widget<MenuItemButton>(_menuItem('Set up')).onPressed,
        isNotNull,
      );
    });

    testWidgets('the Can be added line explains itself in a tooltip', (
      tester,
    ) async {
      await _open(tester);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      addTearDown(mouse.removePointer);
      // One mouse for the whole test: a second pointer would clash.
      await mouse.moveTo(tester.getCenter(_arrow));
      await mouse.down(tester.getCenter(_arrow));
      await mouse.up();
      await tester.pumpAndSettle();
      await mouse.moveTo(tester.getCenter(_menuItem('Can be added')));
      await tester.pump(const Duration(seconds: 2));
      expect(
        find.text(
          'Set up, on this subnet, no shared IP, not in the project yet',
        ),
        findsOneWidget,
      );
    });

    testWidgets('the amber chip still ticks exactly the units it counts', (
      tester,
    ) async {
      await _open(tester);
      await _click(tester, _key('network-not-set-up-chip'));
      expect(_ticked(tester), {_n1, _n4, _o1});
    });

    testWidgets('a second click on the menu line (a double click) does not '
        'tick the row under it', (tester) async {
      await _open(tester);
      await _openMenu(tester);
      await tester.tap(
        _menuItem('Other subnet'),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(_row(_n1), kind: PointerDeviceKind.mouse);
      await tester.pump();
      expect(_ticked(tester), {_o1, _o2});
    });
  });

  group('the keyboard', () {
    testWidgets('Tab reaches the arrow, Enter opens the menu on the current '
        'line, Down moves, Enter picks, and the focus is back on the arrow', (
      tester,
    ) async {
      await _open(tester);
      await _pick(tester, 'Not set up');
      await _tabTo(tester, _arrow);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(_menuItem('Not set up'), findsOneWidget);
      expect(
        Focus.of(tester.element(_menuItem('Not set up'))).hasPrimaryFocus,
        isFalse,
      );
      expect(
        _focusIn(_menuItem('Not set up')),
        isTrue,
        reason: 'focus starts on the current line',
      );

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(_focusIn(_menuItem('Set up')), isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(_ticked(tester), {_n2, _n3, _n5, _o2});
      expect(_menuItem('Set up'), findsNothing);
      expect(_focusIn(_arrow), isTrue);
    });

    testWidgets('Down opens the menu too', (tester) async {
      await _open(tester);
      await _tabTo(tester, _arrow);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(_menuItem('Select all'), findsOneWidget);
      // Nothing is ticked, so no line is current: the first line has focus.
      expect(_focusIn(_menuItem('Select all')), isTrue);
    });

    testWidgets('Escape closes the menu and the focus returns to the arrow, '
        'the dialog stays', (tester) async {
      await _open(tester);
      await _tabTo(tester, _arrow);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(_menuItem('Select all'), findsNothing);
      expect(_focusIn(_arrow), isTrue);
      expect(find.byType(ProjectorNetworkSetupDialog), findsOneWidget);
    });

    testWidgets('a held Escape that closed the menu does not close the '
        'dialog', (tester) async {
      await _open(tester);
      await _tabTo(tester, _arrow);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      for (var i = 0; i < 4; i++) {
        await tester.sendKeyRepeatEvent(LogicalKeyboardKey.escape);
        await tester.pump();
      }
      await tester.sendKeyUpEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(_menuItem('Select all'), findsNothing);
      expect(find.byType(ProjectorNetworkSetupDialog), findsOneWidget);
    });

    testWidgets('a held Enter opens the menu once and never presses the line '
        'it lands on', (tester) async {
      await _open(tester);
      await _tabTo(tester, _arrow);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      for (var i = 0; i < 4; i++) {
        await tester.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
        await tester.pump();
      }
      expect(_menuItem('Select all'), findsOneWidget);
      expect(_ticked(tester), isEmpty);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(_menuItem('Select all'), findsOneWidget);
    });

    testWidgets('Space on a row toggles it, a held Space toggles it once', (
      tester,
    ) async {
      await _open(tester);
      await _tabTo(tester, _checkbox(_n2));
      await tester.sendKeyDownEvent(LogicalKeyboardKey.space);
      for (var i = 0; i < 4; i++) {
        await tester.sendKeyRepeatEvent(LogicalKeyboardKey.space);
      }
      await tester.sendKeyUpEvent(LogicalKeyboardKey.space);
      await tester.pump();
      expect(_ticked(tester), {_n2});
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump();
      expect(_ticked(tester), isEmpty);
    });

    testWidgets('Shift+Space ticks the range from the anchor', (tester) async {
      await _open(tester);
      await _click(tester, _row(_n1));
      await _tabTo(tester, _checkbox(_n4));
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();
      expect(_ticked(tester), {_n1, _n2, _n3, _n4});
    });

    testWidgets('Ctrl+A in the list selects every unit that can be', (
      tester,
    ) async {
      await _open(tester);
      // A click on a row puts the focus in the list.
      await _click(tester, _row(_n1));
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      expect(_ticked(tester).length, 7);
      expect(_ticked(tester).contains(_u1), isFalse);
    });

    testWidgets('Cmd+A does it on macOS and Ctrl+A does not', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      await _open(tester);
      await _click(tester, _row(_n1));
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      expect(_ticked(tester), {_n1});

      await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
      await tester.pump();
      expect(_ticked(tester).length, 7);
      debugDefaultTargetPlatformOverride = null;
    });
  });

  group('layout', () {
    Future<Map<String, Rect>> rects(WidgetTester tester) async => {
      'header box': tester.getRect(_headerBox),
      'arrow': tester.getRect(_arrow),
      'model header': tester.getRect(find.text('Model')),
      'ip header': tester.getRect(find.text('IP address')),
      'row box': tester.getRect(_checkbox(_n1)),
      'row': tester.getRect(_row(_n1)),
      'pencil': tester.getRect(_key('network-edit-$_n1')),
    };

    for (final window in [const Size(1280, 720), const Size(800, 600)]) {
      testWidgets('the header cell and the columns do not move between none, '
          'partial, all and the open menu at ${window.width.toInt()} x '
          '${window.height.toInt()}', (tester) async {
        await _open(tester, window: window);
        final none = await rects(tester);

        await _click(tester, _row(_n2));
        expect(_headerValue(tester), isNull);
        expect(await rects(tester), none);

        await _pastDoubleClick(tester);
        await _click(tester, _headerBox); // clears
        await _pastDoubleClick(tester);
        await _click(tester, _headerBox); // all
        expect(_headerValue(tester), isTrue);
        expect(await rects(tester), none);

        await _openMenu(tester);
        expect(await rects(tester), none);
      });
    }

    testWidgets('the open menu fits inside the 800 x 600 window and does not '
        'move the table', (tester) async {
      await _open(tester, window: const Size(800, 600));
      final before = tester.getRect(_row(_n1));
      await _openMenu(tester);
      final menu = tester.getRect(
        find
            .ancestor(
              of: _menuItem('Clear selection'),
              matching: find.byType(Material),
            )
            .first,
      );
      expect(menu.bottom, lessThanOrEqualTo(600));
      expect(menu.left, greaterThanOrEqualTo(0));
      expect(tester.getRect(_row(_n1)), before);
    });

    testWidgets('the check column is 56 px and the header control is one '
        '52 x 28 shape', (tester) async {
      await _open(tester, window: const Size(1280, 720));
      final row = tester.getRect(_row(_n1));
      final box = tester.getRect(_checkbox(_n1));
      // The row checkbox sits 6 px in (its mark 9 px in), the header's
      // control stands at the edge with its checkbox 6 px in.
      expect(box.left - row.left, 6);
      expect(tester.getRect(_headerBox).left - row.left, 6);
      final header = find.ancestor(
        of: _headerBox,
        matching: find.byType(Container),
      );
      final shape = header
          .evaluate()
          .map((e) => tester.getRect(find.byWidget(e.widget)))
          .firstWhere((r) => r.width == 52);
      expect(shape.height, 28);
      // The control starts at the column's left edge (4 px in before) and
      // ends where it did (x 52); its chevron box is 1 px further right.
      expect(shape.left - row.left, 0);
      expect(shape.right - row.left, 52);
      expect(tester.getRect(_arrow).left - row.left, 31);
    });
  });

  group('themes and scrolling', () {
    testWidgets('the menu opens in the light theme', (tester) async {
      await _open(tester, theme: AppTheme.lightTheme);
      await _openMenu(tester);
      expect(_menuItem('Select all'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a long list keeps the header in place while it scrolls and '
        'a range still reaches rows below the fold', (tester) async {
      final many = [
        for (var i = 0; i < 30; i++)
          easyntFakeDevice(
            mac: 'B8208E0001${i.toString().padLeft(2, '0')}',
            ip: '192.168.0.${100 + i}',
            status: EasyntAccountStatus.setUp,
          ),
      ];
      await _open(tester, devices: many, window: const Size(800, 600));
      final headerBefore = tester.getRect(_headerBox);
      await _click(tester, _row('B8208E000100'));
      await tester.drag(
        _key('network-setup-table-scroll'),
        const Offset(0, -2000),
      );
      await tester.pump();
      expect(tester.getRect(_headerBox), headerBefore);
      await _shiftClick(tester, _row('B8208E000129'));
      expect(find.text('30 selected'), findsOneWidget);
      expect(_footerText('30 of the selected can be added'), findsOneWidget);
      // All 30 are ticked, so the header shows all and a click clears.
      expect(_headerValue(tester), isTrue);
      await _click(tester, _headerBox);
      expect(
        _footerText('Select projectors to configure or add them'),
        findsOneWidget,
      );
    });
  });

  group('fix round 1', () {
    Rect card(WidgetTester tester) =>
        tester.getRect(_key('network-setup-card'));

    /// A sideways swipe over the rows, as a trackpad or a touch drag does.
    Future<void> sideways(WidgetTester tester, double dx) async {
      final c = card(tester);
      await tester.dragFrom(Offset(c.right - 60, c.center.dy), Offset(-dx, 0));
      await tester.pumpAndSettle();
    }

    Future<void> shiftTab(WidgetTester tester) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();
    }

    Future<void> doubleTap(WidgetTester tester, Finder target) async {
      await tester.tap(target, kind: PointerDeviceKind.mouse);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(target, kind: PointerDeviceKind.mouse);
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
      await _click(tester, _row(_n3));
      await _pastDoubleClick(tester);
      await _click(tester, _row(_n1));
      await _pastDoubleClick(tester);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await doubleTap(tester, _row(_n5));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();
      expect(_ticked(tester), {_n1, _n2, _n3, _n4, _n5});
    });

    testWidgets('QA-119 a plain double click on a row ticks it once, a '
        'later click unticks it', (tester) async {
      await _open(tester);
      await doubleTap(tester, _row(_n2));
      expect(_ticked(tester), {_n2});
      await _pastDoubleClick(tester);
      await _click(tester, _row(_n2));
      expect(_ticked(tester), isEmpty);
    });

    testWidgets('QA-119 two Space presses in a row still toggle twice', (
      tester,
    ) async {
      await _open(tester);
      await _tabTo(tester, _checkbox(_n2));
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump();
      expect(_ticked(tester), isEmpty);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump();
      expect(_ticked(tester), {_n2});
    });

    testWidgets('QA-120 the menu closes when the table scrolls sideways', (
      tester,
    ) async {
      await _open(tester, window: const Size(800, 600));
      await _openMenu(tester);
      expect(_menuItem('Select all'), findsOneWidget);
      await sideways(tester, 200);
      expect(_menuItem('Select all'), findsNothing);
    });

    testWidgets('QA-120 the menu closes when a Shift wheel scrolls the table '
        'sideways', (tester) async {
      await _open(tester, window: const Size(800, 600));
      await _openMenu(tester);
      final c = card(tester);
      final over = Offset(c.right - 60, c.center.dy);
      final wheel = TestPointer(7, PointerDeviceKind.mouse);
      await tester.sendEventToBinding(wheel.hover(over));
      await tester.sendEventToBinding(wheel.scroll(const Offset(200, 0)));
      await tester.pumpAndSettle();
      expect(_menuItem('Select all'), findsNothing);
    });

    testWidgets('QA-120 Enter on an arrow scrolled out of view brings it back '
        'and opens the menu under it, inside the dialog', (tester) async {
      await _open(tester, window: const Size(800, 600));
      await _tabTo(tester, _arrow);
      await _jumpTable(tester, 300);
      expect(
        tester.getRect(_arrow).right,
        lessThan(card(tester).left),
        reason: 'the arrow is scrolled out of view',
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(_menuItem('Select all'), findsOneWidget);
      final arrow = tester.getRect(_arrow);
      expect(arrow.left, greaterThanOrEqualTo(card(tester).left));
      final dialog = tester.getRect(_key('network-setup-dialog'));
      final menu = tester.getRect(_menuItem('Select all'));
      expect(menu.left, greaterThanOrEqualTo(dialog.left));
      expect(menu.left, lessThan(arrow.right));
    });

    testWidgets('QA-122 the Can be added tooltip names the login rule', (
      tester,
    ) async {
      await _open(tester);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      addTearDown(mouse.removePointer);
      await mouse.moveTo(tester.getCenter(_arrow));
      await mouse.down(tester.getCenter(_arrow));
      await mouse.up();
      await tester.pumpAndSettle();
      await mouse.moveTo(tester.getCenter(_menuItem('Can be added')));
      await tester.pump(const Duration(seconds: 2));
      expect(
        find.text(
          'Set up, on this subnet, no shared IP, not in the project yet',
        ),
        findsOneWidget,
      );
    });

    testWidgets('UI-R-124 a mouse-only pick leaves no focus on the control and '
        'no ring, and Ctrl+A still works', (tester) async {
      await _open(tester, mouseOpen: true);
      await _pick(tester, 'Not set up');
      expect(_focusIn(_arrow), isFalse);
      expect(_ring(tester, 'selection-part-arrow'), isNull);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      expect(_ticked(tester).length, 7);
    });

    testWidgets('UI-R-124 a keyboard open and Escape give the focus and the '
        'ring back to the arrow', (tester) async {
      await _open(tester);
      await _tabTo(tester, _arrow);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(_focusIn(_arrow), isTrue);
      expect(_ring(tester, 'selection-part-arrow'), isNotNull);
    });

    testWidgets('UI-R-125 Tab from the arrow reaches a row checkbox that was '
        'scrolled out of view sideways, and shows it', (tester) async {
      await _open(tester, window: const Size(800, 600));
      await _tabTo(tester, _arrow);
      await _jumpTable(tester, 400);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      expect(_focusIn(_checkbox(_n1)), isTrue);
      final box = tester.getRect(_checkbox(_n1));
      expect(box.left, greaterThanOrEqualTo(card(tester).left));
      expect(box.right, lessThanOrEqualTo(card(tester).right));
    });

    testWidgets('UI-R-125 Tab on to the pencil of a row shows it too', (
      tester,
    ) async {
      await _open(tester, window: const Size(800, 600));
      await _tabTo(tester, _checkbox(_n1));
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      final pencil = tester.getRect(_key('network-edit-$_n1'));
      expect(pencil.right, lessThanOrEqualTo(card(tester).right));
      expect(pencil.left, greaterThanOrEqualTo(card(tester).left));
    });

    testWidgets('UI-R-125 Shift+Tab from the arrow reaches the header '
        'checkbox, also with the list scrolled', (tester) async {
      final many = [
        for (var i = 0; i < 20; i++)
          easyntFakeDevice(
            mac: 'B8208E0001${i.toString().padLeft(2, '0')}',
            ip: '192.168.0.${100 + i}',
            status: EasyntAccountStatus.setUp,
          ),
      ];
      await _open(tester, devices: many, window: const Size(1280, 720));
      await tester.dragFrom(
        tester.getCenter(_row('B8208E000103')),
        const Offset(0, -72),
      );
      await tester.pumpAndSettle();
      await _tabTo(tester, _arrow);
      await shiftTab(tester);
      expect(_focusIn(_headerBox), isTrue);
    });

    testWidgets('UI-R-125 Tab never leaves the table for the title bar while '
        'it goes down the rows', (tester) async {
      final many = [
        for (var i = 0; i < 20; i++)
          easyntFakeDevice(
            mac: 'B8208E0001${i.toString().padLeft(2, '0')}',
            ip: '192.168.0.${100 + i}',
            status: EasyntAccountStatus.setUp,
          ),
      ];
      await _open(tester, devices: many, window: const Size(1280, 720));
      await _tabTo(tester, _arrow);
      final table = tester.getRect(_key('network-setup-card'));
      for (var i = 0; i < 12; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();
        final focus = FocusManager.instance.primaryFocus!.context!;
        final box = focus.findRenderObject()! as RenderBox;
        final rect = box.localToGlobal(Offset.zero) & box.size;
        expect(
          table.contains(rect.center),
          isTrue,
          reason: 'Tab $i went to $rect, outside the card $table',
        );
      }
    });

    testWidgets('UI-R-126 the header checkbox tooltip sits below it', (
      tester,
    ) async {
      await _open(tester, theme: AppTheme.lightTheme);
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

    testWidgets('UI-R-126 the Can be added tooltip covers no other menu '
        'line', (tester) async {
      await _open(tester);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      addTearDown(mouse.removePointer);
      await mouse.moveTo(tester.getCenter(_arrow));
      await mouse.down(tester.getCenter(_arrow));
      await mouse.up();
      await tester.pumpAndSettle();
      await mouse.moveTo(tester.getCenter(_menuItem('Can be added')));
      await tester.pump(const Duration(seconds: 1));
      final bubble = tester.getRect(find.byType(TooltipBubble));
      for (final label in [
        'Select all',
        'Not set up',
        'Set up',
        'Other subnet',
        'Clear selection',
      ]) {
        expect(
          bubble.overlaps(tester.getRect(_menuItem(label))),
          isFalse,
          reason: label,
        );
      }
    });

    testWidgets('UI-R-126 the Can be added tooltip shows while the line has '
        'the keyboard focus', (tester) async {
      await _open(tester);
      await _tabTo(tester, _arrow);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.byType(TooltipBubble), findsNothing);
      for (var i = 0; i < 3; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pump();
      }
      await tester.pump();
      expect(
        find.text(
          'Set up, on this subnet, no shared IP, not in the project yet',
        ),
        findsOneWidget,
      );
    });

    testWidgets('UI-R-128 the checkbox and the arrow have the same focus look, '
        'each around its own part (the arrow part ends round)', (tester) async {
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
      // The arrow's ring does not enclose the checkbox.
      expect(
        tester
            .getRect(_key('selection-part-arrow'))
            .contains(tester.getRect(_headerBox).center),
        isFalse,
      );
    });
  });

  group('fix round 2', () {
    Rect card(WidgetTester tester) =>
        tester.getRect(_key('network-setup-card'));

    /// Puts the table at a sideways offset, as a scroll does.
    void scrollTo(WidgetTester tester, double offset) {
      final state = tester.state<ScrollableState>(
        find
            .descendant(
              of: _key('network-setup-table-scroll'),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      state.position.jumpTo(offset);
    }

    double offset(WidgetTester tester) => tester
        .state<ScrollableState>(
          find
              .descendant(
                of: _key('network-setup-table-scroll'),
                matching: find.byType(Scrollable),
              )
              .first,
        )
        .position
        .pixels;

    for (final h in [10.0, 24.0]) {
      testWidgets('UI-R-129 one mouse click on the arrow at h ${h.toInt()} '
          'opens the menu, it stays open and the table stays put', (
        tester,
      ) async {
        await _open(tester, window: const Size(800, 600));
        scrollTo(tester, h);
        await tester.pumpAndSettle();
        final arrow = tester.getRect(_arrow);
        expect(arrow.left, greaterThan(card(tester).left - 20));
        await tester.tap(_arrow, kind: PointerDeviceKind.mouse);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(_menuItem('Select all'), findsOneWidget);
        expect(offset(tester), h);
        expect(tester.getRect(_arrow), arrow);
      });
    }

    // The menu opens at the same height under the control whether or not the
    // table is scrolled sideways under it (the scrolled case is placed by an
    // explicit position, which skips the anchor's 4 px offset).
    for (final h in [0.0, 2.0, 4.0, 30.0]) {
      testWidgets('the menu opens 10 px under the control (4 gap, 6 inset) '
          'with the table scrolled by ${h.toInt()} px', (tester) async {
        await _open(tester, window: const Size(800, 600));
        scrollTo(tester, h);
        await tester.pumpAndSettle();
        final control = tester.getRect(_arrow);
        await _openMenu(tester);
        final line = tester.getRect(_menuItem('Select all'));
        expect(line.top - control.bottom, 10);
        expect(offset(tester), h);
      });
    }

    testWidgets('UI-R-129 Enter on the arrow from the far end shows the whole '
        'control', (tester) async {
      await _open(tester, window: const Size(800, 600));
      await _tabTo(tester, _arrow);
      await _jumpTable(tester, 1000);
      expect(offset(tester), greaterThan(100));
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(_menuItem('Select all'), findsOneWidget);
      expect(offset(tester), 0);
    });

    testWidgets('UI-R-125 Tab through the rows after a pencil scrolled the '
        'table keeps every focused control inside the card', (tester) async {
      await _open(tester, window: const Size(800, 600));
      await _tabTo(tester, _key('network-edit-$_n1'));
      await tester.pumpAndSettle();
      expect(offset(tester), greaterThan(50));
      final c = card(tester);
      for (var i = 0; i < 6; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();
        final focus = FocusManager.instance.primaryFocus!.context!;
        final box = focus.findRenderObject()! as RenderBox;
        final rect = box.localToGlobal(Offset.zero) & box.size;
        expect(
          rect.left,
          greaterThanOrEqualTo(c.left),
          reason: 'Tab $i: $rect, card $c',
        );
        expect(rect.right, lessThanOrEqualTo(c.right), reason: 'Tab $i');
      }
    });

    testWidgets('UI-R-130 a row checkbox shows the same ring as the header, '
        'no Material disc', (tester) async {
      await _open(tester);
      FocusRing? ringOf(String mac) => shownFocusRing(tester, _checkbox(mac));

      expect(ringOf(_n1), isNull);
      await _tabTo(tester, _checkbox(_n1));
      final ring = ringOf(_n1);
      expect(ring, isNotNull);
      expect(ring!.radius, 8);
      final header = _ring(tester, 'selection-part-check');
      expect(header, isNull);
      final box = tester.widget<Checkbox>(_checkbox(_n1));
      expect(
        box.overlayColor?.resolve({WidgetState.focused}),
        Colors.transparent,
      );
      expect(ringOf(_n2), isNull);
    });

    testWidgets('UI-R-131 a mouse click on another row takes the focus and '
        'the ring off the row Tab had reached, so Space does not toggle it', (
      tester,
    ) async {
      await _open(tester, mouseOpen: true);
      await _tabTo(tester, _checkbox(_n1));
      await _click(tester, _row(_n3));
      expect(_ticked(tester), {_n3});
      expect(_focusIn(_checkbox(_n1)), isFalse);
      expect(shownFocusRing(tester, _checkbox(_n1)), isNull);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump();
      expect(_ticked(tester), {_n3});
    });

    for (final h in [24.0, 36.0]) {
      testWidgets('UI-R-132 a menu opened by mouse with the table scrolled '
          'sideways by ${h.toInt()} starts no further left than the card', (
        tester,
      ) async {
        await _open(tester, window: const Size(800, 600));
        scrollTo(tester, h);
        await tester.pumpAndSettle();
        await tester.tap(_arrow, kind: PointerDeviceKind.mouse);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(_menuItem('Select all'), findsOneWidget);
        final panel = tester.getRect(_menuItem('Select all')).left - 6;
        expect(panel, greaterThanOrEqualTo(card(tester).left));
        expect(
          tester.getRect(_menuItem('Select all')).width,
          228,
          reason: 'the panel keeps its width',
        );
      });
    }

    testWidgets('F1 F4 after a mouse pick Ctrl+A selects all and one Escape '
        'closes the dialog', (tester) async {
      await _open(tester, mouseOpen: true);
      await _pick(tester, 'Set up');
      expect(_focusIn(_arrow), isFalse);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      expect(_ticked(tester).length, 7);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(ProjectorNetworkSetupDialog), findsNothing);
    });
  });
}
