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
import 'package:projector_grid/features/workspace/presentation/widgets/network_setup/easynt_bulk_configure_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/network_setup/easynt_configure_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/projector_network_setup_dialog.dart';

import '../helpers/app_fonts.dart';
import '../helpers/easynt_fake_device.dart';
import '../helpers/focus_ring_probe.dart';
import '../helpers/fake_easynt_service.dart';
import '../helpers/test_config_dir.dart';

const _ethernet = (name: 'Ethernet', address: '192.168.0.5');

// Three set up units on this subnet and one that is not set up.
const _a1 = 'B8208E000011';
const _a2 = 'B8208E000012';
const _a3 = 'B8208E000013';
const _n1 = 'B8208E000014';

List<EasyntDevice> _units() => [
  easyntFakeDevice(
    mac: _a1,
    model: 'PT-RZ34K',
    name: 'LEFT-1',
    ip: '192.168.0.21',
    status: EasyntAccountStatus.setUp,
  ),
  easyntFakeDevice(
    mac: _a2,
    model: 'PT-RZ34K',
    name: 'LEFT-2',
    ip: '192.168.0.22',
    status: EasyntAccountStatus.setUp,
  ),
  easyntFakeDevice(
    mac: _a3,
    model: 'PT-RZ34K',
    name: 'RIGHT-1',
    ip: '192.168.0.23',
    status: EasyntAccountStatus.setUp,
  ),
  easyntFakeDevice(
    mac: _n1,
    model: 'PT-RQ25KE',
    name: 'NAME0412',
    ip: '192.168.0.24',
  ),
];

Future<FakeEasyntService> _open(
  WidgetTester tester, {
  bool setupAccount = true,
  Size window = const Size(1600, 1000),
  List<EasyntDevice>? devices,
}) async {
  tester.view.physicalSize = window;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final fake = FakeEasyntService(devices: devices ?? _units());
  await tester.pumpWidget(const SizedBox());
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        easyntServiceProvider.overrideWithValue(fake),
        deviceSetupAccountProvider.overrideWithValue(
          setupAccount ? fakeDeviceSetupAccount : null,
        ),
      ],
      child: MaterialApp(
        theme: AppTheme.darkTheme,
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
  await tester.tap(find.text('open'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pumpAndSettle();
  return fake;
}

Finder _key(String k) => find.byKey(ValueKey(k));
Finder _row(String mac) => _key('network-row-$mac');
Finder _checkbox(String mac) =>
    find.descendant(of: _row(mac), matching: find.byType(Checkbox));
Finder get _headerBox => _key('network-select-all');
Finder get _configure => _key('network-configure');
Finder get _clear => _key('network-clear-selection');
Finder get _chip => _key('network-not-set-up-chip');
Finder get _bar => _key('network-selection-bar');
Finder get _footer => find.byType(DialogFooter);
Finder _footerText(String text) =>
    find.descendant(of: _footer, matching: find.text(text, findRichText: true));

bool _checked(WidgetTester tester, String mac) =>
    tester.widget<Checkbox>(_checkbox(mac)).value ?? false;

Set<String> _ticked(WidgetTester tester) => {
  for (final mac in [_a1, _a2, _a3, _n1])
    if (_checked(tester, mac)) mac,
};

Future<void> _click(WidgetTester tester, Finder target) async {
  await tester.tap(target, kind: PointerDeviceKind.mouse);
  await tester.pump();
}

/// Past the double-click interval, in which the bar takes no press.
Future<void> _pastDoubleClick(WidgetTester tester) =>
    tester.pump(const Duration(milliseconds: 600));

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
  final seen = <String>[];
  for (var i = 0; i < 60 && !_focusIn(target); i++) {
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    seen.add('${FocusManager.instance.primaryFocus}');
  }
  expect(
    _focusIn(target),
    isTrue,
    reason: 'Tab never reached the target: ${seen.join(' | ')}',
  );
}

/// The rects that must not move when the bar comes and goes.
Map<String, Rect> _frame(WidgetTester tester) => {
  'dialog': tester.getRect(_key('network-setup-dialog')),
  'card': tester.getRect(_key('network-setup-card')),
  'card header': tester.getRect(_key('network-setup-card-header')),
  'table': tester.getRect(_key('network-setup-table-scroll')),
  'select all': tester.getRect(_headerBox),
  'first row': tester.getRect(_row(_a1)),
  'last row': tester.getRect(_row(_n1)),
  'footer': tester.getRect(_footer),
  'scan': tester.getRect(_key('network-setup-scan')),
};

void main() {
  useTempConfigDir();
  setUpAll(loadAppFonts);

  testWidgets('with nothing selected the header shows the scan summary and no '
      'Configure button', (tester) async {
    await _open(tester);

    expect(find.text('4 projectors answered'), findsOneWidget);
    expect(find.text('broadcast on 192.168.0.5'), findsOneWidget);
    expect(find.text('1 not set up'), findsOneWidget);
    expect(_chip, findsOneWidget);
    expect(_configure, findsNothing);
    expect(_clear, findsNothing);
    expect(_bar, findsNothing);
    expect(
      _footerText('Select projectors to configure or add them'),
      findsOneWidget,
    );
  });

  testWidgets('one selected turns the header into the bar with the unit\'s '
      'model and IP and Configure', (tester) async {
    await _open(tester);
    await _click(tester, _checkbox(_a1));

    // One frame, no fade: the tint is there at once.
    final context = tester.element(_bar);
    final tint = Theme.of(context).colorScheme.primary.withValues(alpha: 0.10);
    expect(tester.widget<ColoredBox>(_bar).color, tint);
    expect(find.text('1 selected'), findsOneWidget);
    expect(
      find.descendant(
        of: _bar,
        matching: find.text('PT-RZ34K (192.168.0.21)', findRichText: true),
      ),
      findsOneWidget,
    );
    // The IP is in the mono role.
    final description = tester.widget<RichText>(
      find.descendant(
        of: _bar,
        matching: find.byWidgetPredicate(
          (w) => w is RichText && w.text.toPlainText().startsWith('PT-RZ34K'),
        ),
      ),
    );
    final ip = <TextSpan>[];
    description.text.visitChildren((s) {
      if (s is TextSpan && s.text == '192.168.0.21') ip.add(s);
      return true;
    });
    expect(ip.single.style!.fontFamily, AppTheme.monoStyle.fontFamily);
    expect(
      find.descendant(of: _configure, matching: find.text('Configure')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: _clear, matching: find.text('Clear')),
      findsOneWidget,
    );
    // The scan summary and the chip leave with it.
    expect(find.text('4 projectors answered'), findsNothing);
    expect(_chip, findsNothing);
  });

  testWidgets('three selected show 3 selected and Configure opens the bulk '
      'dialog', (tester) async {
    await _open(tester);
    for (final mac in [_a1, _a2, _a3]) {
      await _click(tester, _checkbox(mac));
    }

    expect(find.text('3 selected'), findsOneWidget);
    // Nothing more: no unit named.
    expect(find.textContaining('PT-RZ34K ('), findsNothing);
    await _pastDoubleClick(tester);
    await _click(tester, _configure);
    await tester.pumpAndSettle();

    expect(find.byType(EasyntBulkConfigureDialog), findsOneWidget);
    expect(find.byType(EasyntConfigureDialog), findsNothing);
    expect(find.text('Configure 3 projectors'), findsOneWidget);
  });

  testWidgets('Configure with one selected opens the single dialog for that '
      'unit', (tester) async {
    await _open(tester);
    await _click(tester, _checkbox(_a2));
    await _pastDoubleClick(tester);
    await _click(tester, _configure);
    await tester.pumpAndSettle();

    expect(find.byType(EasyntBulkConfigureDialog), findsNothing);
    final dialog = tester.widget<EasyntConfigureDialog>(
      find.byType(EasyntConfigureDialog),
    );
    expect(dialog.device.mac, _a2);
    expect(find.text('Configure projector'), findsOneWidget);
  });

  testWidgets('the bar does not move the header, the table or the footer', (
    tester,
  ) async {
    await _open(tester);
    final none = _frame(tester);

    await _click(tester, _checkbox(_a1));
    final one = _frame(tester);
    await _click(tester, _checkbox(_a2));
    await _click(tester, _checkbox(_a3));
    final three = _frame(tester);

    // The 52 px line is the same height in both states.
    expect(none['card header']!.height, 52);
    for (final entry in none.entries) {
      expect(one[entry.key], entry.value, reason: 'one: ${entry.key}');
      expect(three[entry.key], entry.value, reason: 'three: ${entry.key}');
    }

    // And back.
    await _pastDoubleClick(tester);
    await _click(tester, _clear);
    expect(_frame(tester), none);
  });

  testWidgets('Configure and Clear keep one rect for one and for three '
      'selected', (tester) async {
    await _open(tester);
    await _click(tester, _checkbox(_a1));
    final configure = tester.getRect(_configure);
    final clear = tester.getRect(_clear);

    await _click(tester, _checkbox(_a2));
    await _click(tester, _checkbox(_a3));
    expect(find.text('3 selected'), findsOneWidget);
    expect(tester.getRect(_configure), configure);
    expect(tester.getRect(_clear), clear);
    expect(clear.right, lessThan(configure.left));
  });

  testWidgets('Tab onto Configure shows the shared focus ring and keeps the '
      'fill', (tester) async {
    await _open(tester);
    await _click(tester, _checkbox(_a1));
    await _pastDoubleClick(tester);
    expect(shownFocusRing(tester, _configure), isNull);

    await _tabTo(tester, _configure);
    final ring = shownFocusRing(tester, _configure);
    expect(ring, isNotNull);
    expect(ring!.outside, isTrue);
    expect(ring.distance, 2);
    expect(ring.radius, 16);

    // The face does not change on focus: the ring is the one focus look.
    final style = tester.widget<FilledButton>(_configure).style!;
    expect(
      style.overlayColor!.resolve({WidgetState.focused}),
      Colors.transparent,
    );
    expect(style.overlayColor!.resolve({WidgetState.hovered}), isNull);
    expect(style.overlayColor!.resolve({WidgetState.pressed}), isNull);
  });

  testWidgets('Tab onto Clear shows the shared focus ring', (tester) async {
    await _open(tester);
    await _click(tester, _checkbox(_a1));
    await _pastDoubleClick(tester);
    expect(shownFocusRing(tester, _clear), isNull);

    await _tabTo(tester, _clear);
    final ring = shownFocusRing(tester, _clear);
    expect(ring, isNotNull);
    expect(ring!.outside, isTrue);
    expect(ring.distance, 2);
    expect(ring.radius, 16);
    final style = tester.widget<TextButton>(_clear).style!;
    expect(
      style.overlayColor!.resolve({WidgetState.focused}),
      Colors.transparent,
    );
    expect(style.overlayColor!.resolve({WidgetState.hovered}), isNull);
    expect(style.overlayColor!.resolve({WidgetState.pressed}), isNull);
    expect(shownFocusRing(tester, _configure), isNull);
  });

  testWidgets('a click on Configure or Clear shows no focus ring', (
    tester,
  ) async {
    await _open(tester);
    await _click(tester, _checkbox(_a1));
    await _click(tester, _checkbox(_a2));
    await _pastDoubleClick(tester);
    // A press on Configure opens the dialog; the bar stays under it.
    await _click(tester, _clear);
    expect(_bar, findsNothing);
    await _pastDoubleClick(tester);
    await _click(tester, _checkbox(_a1));
    expect(shownFocusRing(tester, _clear), isNull);
    expect(shownFocusRing(tester, _configure), isNull);

    await _pastDoubleClick(tester);
    await tester.tap(_configure, kind: PointerDeviceKind.mouse);
    await tester.pump();
    expect(shownFocusRing(tester, _configure), isNull);
    expect(shownFocusRing(tester, _clear), isNull);
  });

  testWidgets('Configure and Clear keep their rects with the focus ring', (
    tester,
  ) async {
    await _open(tester);
    await _click(tester, _checkbox(_a1));
    await _pastDoubleClick(tester);
    final bar = tester.getRect(_bar);
    final configure = tester.getRect(_configure);
    final clear = tester.getRect(_clear);

    await _tabTo(tester, _clear);
    expect(shownFocusRing(tester, _clear), isNotNull);
    expect(tester.getRect(_bar), bar);
    expect(tester.getRect(_configure), configure);
    expect(tester.getRect(_clear), clear);

    await _tabTo(tester, _configure);
    expect(shownFocusRing(tester, _configure), isNotNull);
    expect(tester.getRect(_bar), bar);
    expect(tester.getRect(_configure), configure);
    expect(tester.getRect(_clear), clear);
  });

  testWidgets('Clear empties the selection; from the keyboard focus moves to '
      'the header checkbox', (tester) async {
    await _open(tester);

    // With the mouse the focus goes nowhere.
    await _click(tester, _checkbox(_a1));
    await _pastDoubleClick(tester);
    await _click(tester, _clear);
    expect(_ticked(tester), isEmpty);
    expect(_bar, findsNothing);
    expect(_focusIn(_headerBox), isFalse);

    // From the keyboard: the bar is gone, so the focus goes to the header
    // checkbox.
    await _pastDoubleClick(tester);
    await _click(tester, _checkbox(_a1));
    await _click(tester, _checkbox(_a2));
    await _tabTo(tester, _clear);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    await tester.pump();
    expect(_ticked(tester), isEmpty);
    expect(_bar, findsNothing);
    expect(_focusIn(_headerBox), isTrue);
  });

  testWidgets('Clear says what it does in a tooltip', (tester) async {
    await _open(tester);
    // A touch tap: this test makes a mouse of its own.
    await tester.tap(_checkbox(_a1));
    await tester.pump();
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(tester.getCenter(_clear));
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('Clear selection'), findsOneWidget);
  });

  testWidgets('the not-set-up chip from the keyboard ticks the units and '
      'focuses Configure; a held Enter does not press it', (tester) async {
    await _open(tester);
    await _tabTo(tester, _chip);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    await tester.pump();
    expect(_ticked(tester), {_n1});
    expect(_chip, findsNothing);
    expect(_focusIn(_configure), isTrue);

    // The key is still down: its repeats must not press what has the focus.
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.byType(EasyntConfigureDialog), findsNothing);
    expect(find.byType(EasyntBulkConfigureDialog), findsNothing);
    expect(_focusIn(_configure), isTrue);

    // A new press does.
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.byType(EasyntConfigureDialog), findsOneWidget);
  });

  testWidgets('a double click on the chip does not press the Configure that '
      'just appeared', (tester) async {
    await _open(tester);
    final at = tester.getCenter(_chip);

    await tester.tapAt(at, kind: PointerDeviceKind.mouse);
    await tester.pump(const Duration(milliseconds: 100));
    // The bar is up; Configure is under the pointer now.
    expect(_ticked(tester), {_n1});
    expect(tester.getRect(_configure).contains(at), isTrue);
    await tester.tapAt(at, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(find.byType(EasyntConfigureDialog), findsNothing);
    expect(find.byType(EasyntBulkConfigureDialog), findsNothing);

    // A press after the interval works.
    await _pastDoubleClick(tester);
    await tester.tapAt(at, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(find.byType(EasyntConfigureDialog), findsOneWidget);
  });

  testWidgets('a double click on a row does not press Configure', (
    tester,
  ) async {
    await _open(tester);
    final at = tester.getCenter(_row(_a1));
    await tester.tapAt(at, kind: PointerDeviceKind.mouse);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tapAt(at, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();

    expect(_ticked(tester), {_a1});
    expect(find.byType(EasyntConfigureDialog), findsNothing);
    expect(find.byType(EasyntBulkConfigureDialog), findsNothing);
  });

  testWidgets('after the bulk dialog closes the selection stays and '
      'Configure has focus', (tester) async {
    await _open(tester);
    await _click(tester, _checkbox(_a1));
    await _click(tester, _checkbox(_a2));
    await _pastDoubleClick(tester);
    await _tabTo(tester, _configure);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.byType(EasyntBulkConfigureDialog), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(EasyntBulkConfigureDialog), findsNothing);
    expect(find.byType(ProjectorNetworkSetupDialog), findsOneWidget);
    expect(_ticked(tester), {_a1, _a2});
    expect(find.text('2 selected'), findsOneWidget);
    expect(_focusIn(_configure), isTrue);
  });

  testWidgets('after the single dialog closes the selection stays and '
      'Configure has focus', (tester) async {
    await _open(tester);
    await _click(tester, _checkbox(_a1));
    await _pastDoubleClick(tester);
    await _tabTo(tester, _configure);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.byType(EasyntConfigureDialog), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(EasyntConfigureDialog), findsNothing);
    expect(_ticked(tester), {_a1});
    expect(_focusIn(_configure), isTrue);
  });

  testWidgets('Escape with a selection closes the dialog and does not clear '
      'first', (tester) async {
    await _open(tester);
    await _click(tester, _checkbox(_a1));
    await _click(tester, _checkbox(_a2));
    expect(_bar, findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(ProjectorNetworkSetupDialog), findsNothing);
  });

  testWidgets('the row pencil configures its row and leaves the selection '
      'alone', (tester) async {
    await _open(tester);
    await _click(tester, _checkbox(_a1));
    await _pastDoubleClick(tester);
    await _click(tester, _key('network-edit-$_a3'));
    await tester.pumpAndSettle();

    final dialog = tester.widget<EasyntConfigureDialog>(
      find.byType(EasyntConfigureDialog),
    );
    expect(dialog.device.mac, _a3);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(_ticked(tester), {_a1});
  });

  testWidgets('Tab goes network, Scan, Clear, Configure, the table header, '
      'the rows, Close, Add selected', (tester) async {
    await _open(tester);
    await _click(tester, _checkbox(_a1));
    // A click leaves the focus on the list, which Tab leaves by position:
    // start from the top, as a keyboard user does.
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump();

    final stops = {
      'scan': _key('network-setup-scan'),
      'clear': _clear,
      'configure': _configure,
      'select all': _headerBox,
      'menu': _key('selection-menu-arrow'),
      'first row': _checkbox(_a1),
      'add selected': _key('network-add-selected'),
    };
    final order = <String>[];
    // Close is a text button: found through its label in the footer.
    final close = find.descendant(
      of: _footer,
      matching: find.widgetWithText(TextButton, 'Close'),
    );
    for (var i = 0; i < 40; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      for (final entry in {...stops, 'close': close}.entries) {
        if (_focusIn(entry.value) && !order.contains(entry.key)) {
          order.add(entry.key);
        }
      }
    }
    expect(order, [
      'scan',
      'clear',
      'configure',
      'select all',
      'menu',
      'first row',
      'close',
      'add selected',
    ]);
  });

  testWidgets('footer says what Add selected does for none, one, some and '
      'none addable', (tester) async {
    await _open(tester);
    expect(
      _footerText('Select projectors to configure or add them'),
      findsOneWidget,
    );

    await _click(tester, _checkbox(_a1));
    expect(_footerText('The selected projector can be added'), findsOneWidget);

    await _click(tester, _checkbox(_a2));
    await _click(tester, _checkbox(_n1));
    // The one that is not set up cannot be added.
    expect(find.text('3 selected'), findsOneWidget);
    expect(_footerText('2 of the selected can be added'), findsOneWidget);

    await _pastDoubleClick(tester);
    await _click(tester, _clear);
    await _pastDoubleClick(tester);
    await _click(tester, _checkbox(_n1));
    expect(
      _footerText('The selected projector cannot be added'),
      findsOneWidget,
    );
  });

  testWidgets('without the device setup values the bar works for set-up rows '
      'and not-set-up rows stay disabled', (tester) async {
    await _open(tester, setupAccount: false);

    // As on any build: the disabled chip, the notice, the disabled row.
    expect(_chip, findsOneWidget);
    expect(
      find.descendant(of: _chip, matching: find.byType(InkWell)),
      findsNothing,
    );
    expect(_key('network-setup-unavailable-strip'), findsOneWidget);
    expect(tester.widget<Checkbox>(_checkbox(_n1)).onChanged, isNull);
    expect(_configure, findsNothing);

    // Select all ticks the set-up rows only, and the bar counts them.
    await _click(tester, _headerBox);
    expect(_ticked(tester), {_a1, _a2, _a3});
    expect(find.text('3 selected'), findsOneWidget);
    expect(_configure, findsOneWidget);
    expect(_footerText('3 of the selected can be added'), findsOneWidget);
    // The notice and the disabled row stay while the bar is up.
    expect(_key('network-setup-unavailable-strip'), findsOneWidget);
    expect(tester.widget<Checkbox>(_checkbox(_n1)).onChanged, isNull);

    await _pastDoubleClick(tester);
    await _click(tester, _configure);
    await tester.pumpAndSettle();
    expect(find.byType(EasyntBulkConfigureDialog), findsOneWidget);
  });

  testWidgets('the other subnet strip tells to select first, as Configure is '
      'in the bar', (tester) async {
    await _open(
      tester,
      devices: [
        easyntFakeDevice(mac: _a1, ip: '10.1.1.21'),
        easyntFakeDevice(mac: _a2, ip: '10.1.1.22'),
      ],
    );
    expect(_configure, findsNothing);
    expect(
      find.descendant(
        of: _key('network-setup-strip'),
        matching: find.textContaining(
          'Select them and use Configure to put them on this subnet.',
        ),
      ),
      findsOneWidget,
    );
  });

  testWidgets('a fresh reply that spells the MAC in lower case still counts '
      'as the ticked unit', (tester) async {
    final fake = await _open(tester);
    await _click(tester, _checkbox(_n1));
    await _pastDoubleClick(tester);
    await _click(tester, _key('network-edit-$_n1'));
    await tester.pumpAndSettle();
    await tester.enterText(_key('configure-name'), 'STAGE');
    await tester.enterText(_key('configure-login'), 'operator');
    await tester.enterText(_key('configure-password'), 'secret1');
    await tester.pump();

    // What the unit reports once the SET is applied: its MAC in lower case.
    fake.devices = [
      easyntFakeDevice(
        mac: _n1.toLowerCase(),
        model: 'PT-RQ25KE',
        name: 'STAGE',
        ip: '192.168.0.24',
        status: EasyntAccountStatus.setUp,
      ),
    ];
    await tester.tap(_key('configure-submit'));
    await tester.pumpAndSettle();
    expect(find.byType(EasyntConfigureDialog), findsNothing);

    // The row, the selection and the bar still mean the same unit.
    expect(_checked(tester, _n1), isTrue);
    expect(find.text('1 selected'), findsOneWidget);
    expect(
      find.descendant(
        of: _bar,
        matching: find.text('PT-RQ25KE (192.168.0.24)', findRichText: true),
      ),
      findsOneWidget,
    );
    await _pastDoubleClick(tester);
    await _click(tester, _configure);
    await tester.pumpAndSettle();
    final dialog = tester.widget<EasyntConfigureDialog>(
      find.byType(EasyntConfigureDialog),
    );
    expect(dialog.device.mac, _n1);
  });

  group('a held Escape that closes a Configure dialog', () {
    /// Escape down closes the Configure dialog; its key repeats go on while
    /// the key is held, then it is let go and a new press is made.
    Future<void> holdEscape(WidgetTester tester) async {
      expect(find.byType(EasyntConfigureDialog), findsOneWidget);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(EasyntConfigureDialog), findsNothing);
      for (var i = 0; i < 3; i++) {
        await tester.sendKeyRepeatEvent(LogicalKeyboardKey.escape);
        await tester.pump();
      }
      await tester.pumpAndSettle();
      expect(find.byType(ProjectorNetworkSetupDialog), findsOneWidget);

      await tester.sendKeyUpEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      // A new press still closes the dialog.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(ProjectorNetworkSetupDialog), findsNothing);
    }

    testWidgets('does not go on to close Network Setup (from the bar)', (
      tester,
    ) async {
      await _open(tester);
      await _click(tester, _checkbox(_a1));
      await _pastDoubleClick(tester);
      await _tabTo(tester, _configure);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      await holdEscape(tester);
    });

    testWidgets('does not go on to close Network Setup (from the pencil)', (
      tester,
    ) async {
      await _open(tester);
      await _tabTo(tester, _key('network-edit-$_a1'));
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      await holdEscape(tester);
    });
  });

  testWidgets('the bar fits the 800 x 600 window without an overflow', (
    tester,
  ) async {
    await _open(tester, window: const Size(800, 600));
    await _click(tester, _checkbox(_a1));
    expect(_bar, findsOneWidget);
    expect(tester.takeException(), isNull);
    await _click(tester, _checkbox(_a2));
    expect(tester.takeException(), isNull);
    final bar = tester.getRect(_bar);
    expect(tester.getRect(_configure).right, lessThanOrEqualTo(bar.right));
    expect(tester.getRect(_clear).left, greaterThanOrEqualTo(bar.left));
  });
}
