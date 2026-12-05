import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/easynt_bulk_rules.dart';
import 'package:projector_grid/features/workspace/domain/easynt_device.dart';
import 'package:projector_grid/features/workspace/domain/projector_node.dart';
import 'package:projector_grid/features/workspace/presentation/providers/easynt_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/network_setup/easynt_bulk_configure_dialog.dart';

import '../helpers/app_fonts.dart';
import '../helpers/easynt_fake_device.dart';
import '../helpers/fake_easynt_service.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/provider_harness.dart' show node;
import '../helpers/test_config_dir.dart';

/// This PC's address on the interface the units were found on.
const _iface = '192.168.0.50';

const _login = 'zq7login';
const _password = 'zq7secret';

String _mac(int i) => 'B8208E0000${i.toString().padLeft(2, '0')}';

/// A reset unit [i]: they all share 192.168.0.8 unless given another address.
EasyntDevice _unit(
  int i, {
  String ip = '192.168.0.8',
  String model = 'PT-FAKE1',
  String mask = '255.255.255.0',
  String? gateway,
  EasyntAccountStatus status = EasyntAccountStatus.notSetUp,
}) => easyntFakeDevice(
  mac: _mac(i),
  model: model,
  name: 'FAKE$i',
  serial: 'FAKESN00$i',
  ip: ip,
  mask: mask,
  gateway: gateway,
  status: status,
);

List<EasyntDevice> _units(int n) => [for (var i = 1; i <= n; i++) _unit(i)];

class _Popped {
  var done = false;
  EasyntBulkResult? result;
}

Future<_Popped> _open(
  WidgetTester tester,
  List<EasyntDevice> devices, {
  List<EasyntDevice>? found,
  List<ProjectorNode> cards = const [],
  FakeEasyntService? fake,
  ThemeData? theme,
  Size window = const Size(1280, 720),
}) async {
  tester.view.physicalSize = window;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final popped = _Popped();
  await tester.pumpWidget(const SizedBox());
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        easyntServiceProvider.overrideWithValue(fake ?? FakeEasyntService()),
        protocolServiceProvider.overrideWithValue(FakeProtocolService()),
      ],
      child: MaterialApp(
        theme: theme ?? AppTheme.darkTheme,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                popped.result = await EasyntBulkConfigureDialog.run(
                  context,
                  devices: devices,
                  interfaceAddress: _iface,
                  foundUnits: found ?? devices,
                );
                popped.done = true;
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
  if (cards.isNotEmpty) {
    ProviderScope.containerOf(tester.element(find.byType(Scaffold)))
        .read(workspaceProvider.notifier)
        .setNodes(cards);
  }
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return popped;
}

Finder _key(String k) => find.byKey(ValueKey(k));
Finder get _dialog => _key('easynt-bulk-dialog');
Finder get _review => _key('bulk-review');
Finder get _card => _key('bulk-network-card');
Finder get _summary => _key('configure-net-summary');
Finder get _popover => _key('field-message-popover');

const _ip = 'bulk-net-ip';
const _mask = 'bulk-net-mask';
const _gateway = 'bulk-net-gateway';

bool _canReview(WidgetTester tester) =>
    tester.widget<FilledButton>(_review).onPressed != null;

Future<void> _type(WidgetTester tester, String key, String text) async {
  await tester.enterText(_key(key), text);
  await tester.pump();
}

/// What the account fields need so that only the network decides Review.
Future<void> _fillAccount(WidgetTester tester) async {
  await _type(tester, 'configure-login', _login);
  await _type(tester, 'configure-password', _password);
}

Future<void> _switchOn(WidgetTester tester) async {
  // A small window may hold the switch below the fold.
  await tester.ensureVisible(_key('bulk-network-switch'));
  await tester.tap(_key('bulk-network-switch'));
  await tester.pumpAndSettle();
}

/// A real mouse click, as the owner makes it.
Future<void> _click(WidgetTester tester, Finder at) async {
  final g = await tester.startGesture(
    tester.getCenter(at),
    kind: PointerDeviceKind.mouse,
  );
  await g.up();
  await tester.pump();
}

Future<TestGesture> _mouse(WidgetTester tester) async {
  final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
  await gesture.addPointer(location: const Offset(1, 1));
  addTearDown(gesture.removePointer);
  await tester.pump();
  return gesture;
}

bool _hasFocus(WidgetTester tester, String key) =>
    tester.widget<TextField>(_key(key)).focusNode!.hasFocus;

/// Whether the focus is on something inside [finder].
bool _focusIn(Finder finder) {
  final context = FocusManager.instance.primaryFocus?.context;
  if (context == null) return false;
  final target = finder.evaluate().single;
  if (context == target) return true;
  var found = false;
  context.visitAncestorElements((e) {
    if (e == target) {
      found = true;
      return false;
    }
    return true;
  });
  return found;
}

String _rangeText(WidgetTester tester) => tester
    .widgetList<Text>(
      find.descendant(of: _key('bulk-net-range'), matching: find.byType(Text)),
    )
    .map((t) => t.textSpan?.toPlainText() ?? t.data ?? '')
    .join();

List<String> _summaryLines(WidgetTester tester) => [
  for (final e
      in find.descendant(of: _summary, matching: find.byType(Text)).evaluate())
    (e.widget as Text).data!,
];

OutlineInputBorder _border(
  WidgetTester tester,
  String field, {
  bool focused = false,
}) {
  final d = tester.widget<TextField>(_key(field)).decoration!;
  return (focused ? d.focusedBorder : d.enabledBorder)! as OutlineInputBorder;
}

Finder _anchor(String field) => _key('$field-message');

void main() {
  useTempConfigDir();

  setUpAll(loadAppFonts);

  group('the Assign new IP addresses card', () {
    testWidgets('off, it is only its head; on, the board\'s three fields', (
      tester,
    ) async {
      await _open(tester, _units(8));
      expect(find.text('Assign new IP addresses'), findsOneWidget);
      expect(find.text('One address per projector, counting up'), findsOne);
      expect(_key(_ip), findsNothing);
      final off = tester.getSize(_card);

      await _switchOn(tester);
      expect(find.text('Starting IP'), findsOneWidget);
      expect(find.text('Subnet mask'), findsOneWidget);
      expect(find.text('Gateway'), findsOneWidget);
      // No DNS fields and no DHCP in bulk: each unit keeps its DNS.
      expect(find.textContaining('DNS'), findsNothing);
      expect(find.textContaining('DHCP'), findsNothing);
      // Off, 70 px (68 and the two borders), on 265 as the board draws it.
      expect(off.height, 70);
      expect(tester.getSize(_card).height, 265);
      expect(tester.getSize(_card).width, 632);
      // The form fits the 680 x 672 dialog without scrolling.
      expect(
        tester
            .state<ScrollableState>(find.byType(Scrollable).first)
            .position
            .maxScrollExtent,
        0,
      );
    });

    testWidgets('Starting IP is empty, the mask is the PC\'s, the gateway '
        'has its placeholder', (tester) async {
      await _open(tester, _units(3));
      await _switchOn(tester);
      expect(tester.widget<TextField>(_key(_ip)).controller!.text, isEmpty);
      expect(
        tester.widget<TextField>(_key(_mask)).controller!.text,
        '255.255.255.0',
      );
      final gateway = tester.widget<TextField>(_key(_gateway));
      expect(gateway.controller!.text, isEmpty);
      expect(gateway.decoration!.hintText, 'Keep current gateway');
      // Mono, as the value would be.
      expect(gateway.style!.fontFamily, contains('Mono'));
      expect(_rangeText(tester), 'Enter a starting IP and a subnet mask');
      expect(_summaryLines(tester), [
        'Each projector reconnects on its new address. Discovery re-checks it '
            'by MAC.',
      ]);
    });

    testWidgets('the mask starts as the one the units on this subnet use', (
      tester,
    ) async {
      final found = [
        _unit(1, ip: '192.168.0.9', mask: '255.255.254.0'),
        _unit(2, ip: '192.168.0.10', mask: '255.255.254.0'),
        _unit(3, ip: '10.0.0.4', mask: '255.0.0.0'),
      ];
      await _open(tester, found.take(2).toList(), found: found);
      await _switchOn(tester);
      expect(
        tester.widget<TextField>(_key(_mask)).controller!.text,
        '255.255.254.0',
      );
    });

    testWidgets('the range line says the first and the last address', (
      tester,
    ) async {
      await _open(tester, _units(8));
      await _switchOn(tester);
      await _type(tester, _ip, '192.168.0.121');
      expect(_rangeText(tester), 'New IPs: 192.168.0.121 to 192.168.0.128');
      // The addresses are in the mono font (monoSmall), the words are not.
      final spans = tester
          .widget<Text>(
            find.descendant(
              of: _key('bulk-net-range'),
              matching: find.byType(Text),
            ),
          )
          .textSpan!;
      final mono = <String>[];
      spans.visitChildren((s) {
        if (s is TextSpan && s.style?.fontFamily != null) mono.add(s.text!);
        return true;
      });
      expect(mono, ['192.168.0.121', '192.168.0.128']);
    });

    testWidgets('a range past the subnet is an error with N of M', (
      tester,
    ) async {
      await _open(tester, _units(8));
      await _fillAccount(tester);
      await _switchOn(tester);
      await _type(tester, _ip, '192.168.0.250');
      expect(
        _rangeText(tester),
        'New IPs: 192.168.0.250 to 192.168.0.254 (5 of 8)',
      );
      expect(_summaryLines(tester), [
        '1 error: fix it to configure',
        'Starting IP: only 5 of 8 addresses fit in the subnet',
      ]);
      expect(_canReview(tester), isFalse);
      // The field itself carries it: red border, error icon, red label.
      final cs = Theme.of(tester.element(_dialog)).colorScheme;
      expect((_border(tester, _ip).borderSide).color, cs.error);
      expect(
        find.descendant(
          of: _anchor(_ip),
          matching: find.byIcon(Icons.error_outline),
        ),
        findsOneWidget,
      );
    });

    testWidgets('a valid range lets Review through', (tester) async {
      await _open(tester, _units(8));
      await _fillAccount(tester);
      await _switchOn(tester);
      expect(_canReview(tester), isFalse);
      await _type(tester, _ip, '192.168.0.121');
      expect(_canReview(tester), isTrue);
    });

    testWidgets('a gateway outside the new subnet only warns', (tester) async {
      await _open(tester, _units(2));
      await _fillAccount(tester);
      await _switchOn(tester);
      await _type(tester, _ip, '192.168.0.121');
      await _type(tester, _gateway, '192.168.1.1');
      expect(_canReview(tester), isTrue);
      final warning = AppStatusColors.of(tester.element(_dialog)).warning;
      expect(_border(tester, _gateway).borderSide.color, warning);
      expect(
        find.descendant(
          of: _anchor(_gateway),
          matching: find.byIcon(Icons.warning_amber_rounded),
        ),
        findsOneWidget,
      );
      expect(_summaryLines(tester), [
        '1 warning',
        'Gateway: outside the subnet of the new addresses',
      ]);
    });

    testWidgets('another subnet than this PC warns in the plural, Review '
        'stays on', (tester) async {
      await _open(tester, _units(8));
      await _fillAccount(tester);
      await _switchOn(tester);
      await _type(tester, _ip, '10.0.5.101');
      expect(_canReview(tester), isTrue);
      expect(_summaryLines(tester), [
        '1 warning',
        'Starting IP: these projectors will be on another subnet than this PC',
      ]);
    });

    testWidgets('H: the range hits found units, a warning with the count', (
      tester,
    ) async {
      final devices = _units(3);
      await _open(
        tester,
        devices,
        found: [
          ...devices,
          _unit(21, ip: '192.168.0.102', model: 'PT-RZ34K'),
          _unit(22, ip: '192.168.0.103', model: 'PT-RZ34K'),
        ],
      );
      await _fillAccount(tester);
      await _switchOn(tester);
      await _type(tester, _ip, '192.168.0.101');
      expect(_canReview(tester), isTrue);
      expect(_summaryLines(tester), [
        '1 warning',
        'Starting IP: 2 new IPs are in use: see Review',
      ]);
    });

    testWidgets('I: no gateway and the units leave the subnet of theirs', (
      tester,
    ) async {
      final devices = [
        _unit(1, gateway: '192.168.0.1'),
        _unit(2, gateway: '192.168.0.1'),
      ];
      await _open(tester, devices);
      await _fillAccount(tester);
      await _switchOn(tester);
      await _type(tester, _ip, '10.0.5.101');
      expect(_summaryLines(tester), [
        '2 warnings',
        'On Starting IP and Gateway',
      ]);
      expect(
        find.descendant(
          of: _anchor(_gateway),
          matching: find.byIcon(Icons.warning_amber_rounded),
        ),
        findsOneWidget,
      );
    });

    testWidgets('the card keeps one rect in every state', (tester) async {
      await _open(tester, _units(8));
      await _fillAccount(tester);
      await _switchOn(tester);
      Map<String, Rect> rects() => {
        'card': tester.getRect(_card),
        for (final f in [_ip, _mask, _gateway]) f: tester.getRect(_anchor(f)),
        'summary': tester.getRect(_summary),
        'range': tester.getRect(_key('bulk-net-range')),
        'review': tester.getRect(_review),
        'pattern': tester.getRect(_key('bulk-pattern')),
        'login': tester.getRect(_key('configure-login')),
      };

      final clean = rects();
      await _type(tester, _ip, '192.168.0.121');
      expect(rects(), clean);
      // An error, a warning on another field, a long summary.
      await _type(tester, _ip, '192.168.0.250');
      await _type(tester, _gateway, '192.168.1.1');
      expect(rects(), clean);
      await _type(tester, _ip, '10.0.5.101');
      expect(rects(), clean);
      await _type(tester, _ip, '192.168.0.1/24');
      expect(rects(), clean);
      expect(_canReview(tester), isFalse);
    });

    testWidgets('the card is 265 high at 800 x 600 too, and scrolls the body', (
      tester,
    ) async {
      await _open(tester, _units(8), window: const Size(800, 600));
      await _fillAccount(tester);
      await _switchOn(tester);
      expect(tester.getSize(_card).height, 265);
      // The whole card is reachable: the body scrolls to it.
      final position = tester
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position;
      // The board's count: 513 of content in a 430 px body.
      expect(position.maxScrollExtent, 83);
      final viewport = tester.getRect(
        find.descendant(of: _dialog, matching: find.byType(Scrollable)).first,
      );
      position.jumpTo(position.maxScrollExtent);
      await tester.pump();
      expect(tester.getRect(_card).bottom, lessThanOrEqualTo(viewport.bottom));
      expect(tester.getRect(_card).top, greaterThanOrEqualTo(viewport.top));
    });

    testWidgets('both themes build the card in every state', (tester) async {
      for (final theme in [AppTheme.darkTheme, AppTheme.lightTheme]) {
        await _open(tester, _units(8), theme: theme);
        await _fillAccount(tester);
        await _switchOn(tester);
        for (final ip in ['', '192.168.0.121', '192.168.0.250', '10.0.5.101']) {
          await _type(tester, _ip, ip);
          expect(tester.takeException(), isNull);
        }
        await tester.pumpWidget(const SizedBox());
      }
    });
  });

  group('V1: a message about an unfinished field waits for a visit', () {
    testWidgets('an address being typed says nothing until it is left', (
      tester,
    ) async {
      await _open(tester, _units(2));
      await _fillAccount(tester);
      await _switchOn(tester);
      await tester.tap(_key(_ip));
      await tester.pump();
      await _type(tester, _ip, '192.168.');
      expect(
        find.descendant(
          of: _anchor(_ip),
          matching: find.byIcon(Icons.error_outline),
        ),
        findsNothing,
      );
      expect(_summaryLines(tester).first, startsWith('Each projector'));
      expect(_popover, findsNothing);
      // Review is off all the same: the address is not one yet.
      expect(_canReview(tester), isFalse);

      // Leaving the field for another one says it.
      await tester.tap(_key(_mask));
      await tester.pump();
      expect(_summaryLines(tester), [
        '1 error: fix it to configure',
        'Starting IP: enter a valid IPv4 address',
      ]);
    });

    testWidgets('an empty field says nothing until left, then asks for it', (
      tester,
    ) async {
      await _open(tester, _units(2));
      await _fillAccount(tester);
      await _switchOn(tester);
      expect(_summaryLines(tester).first, startsWith('Each projector'));
      await tester.tap(_key(_ip));
      await tester.pump();
      await tester.tap(_key(_gateway));
      await tester.pump();
      expect(_summaryLines(tester), [
        '1 error: fix it to configure',
        'Starting IP: enter an IP address',
      ]);
    });

    testWidgets('what can never be an address shows at once', (tester) async {
      await _open(tester, _units(2));
      await _fillAccount(tester);
      await _switchOn(tester);
      await tester.tap(_key(_ip));
      await tester.pump();
      await _type(tester, _ip, '192.168.0.1/24');
      expect(_summaryLines(tester), [
        '1 error: fix it to configure',
        'Starting IP: enter a valid IPv4 address',
      ]);
    });

    testWidgets('a half typed mask waits too, a bad one does not', (
      tester,
    ) async {
      await _open(tester, _units(2));
      await _fillAccount(tester);
      await _switchOn(tester);
      await _type(tester, _ip, '192.168.0.121');
      await tester.tap(_key(_mask));
      await tester.pump();
      await _type(tester, _mask, '255.255.');
      expect(_summaryLines(tester).first, startsWith('Each projector'));
      await _type(tester, _mask, '255.0.255.0');
      expect(_summaryLines(tester), [
        '1 error: fix it to configure',
        'Subnet mask: enter a valid subnet mask',
      ]);
    });

    testWidgets('a click on the disabled Review is an attempt: the messages '
        'show and the caret stays', (tester) async {
      await _open(tester, _units(2));
      await _fillAccount(tester);
      await _switchOn(tester);
      await tester.tap(_key(_ip));
      await tester.pump();
      await _type(tester, _ip, '192.168.');
      expect(_summaryLines(tester).first, startsWith('Each projector'));

      await _click(tester, _review);
      expect(_summaryLines(tester), [
        '1 error: fix it to configure',
        'Starting IP: enter a valid IPv4 address',
      ]);
      // The field still has the focus, so its popover opens over it.
      expect(_hasFocus(tester, _ip), isTrue);
      expect(_popover, findsOneWidget);
      // Nothing went on.
      expect(_key('bulk-submit'), findsNothing);
    });

    testWidgets('Enter in a field with nothing typed shows what is missing', (
      tester,
    ) async {
      await _open(tester, _units(2));
      await _fillAccount(tester);
      await _switchOn(tester);
      await tester.tap(_key(_ip));
      await tester.pump();
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(_summaryLines(tester), [
        '1 error: fix it to configure',
        'Starting IP: enter an IP address',
      ]);
      // Nothing went on. (The field drops the focus on Enter, as every
      // Configure field does: REVIEW_BACKLOG 18, a cross-dialog fix.)
      expect(_key('bulk-submit'), findsNothing);
    });

    testWidgets('an attempt scrolls the summary into view at 800 x 600', (
      tester,
    ) async {
      await _open(tester, _units(2), window: const Size(800, 600));
      await _fillAccount(tester);
      await _switchOn(tester);
      await _type(tester, _ip, '192.168.0.1/24');
      final position = tester
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position;
      position.jumpTo(0);
      await tester.pump();
      await _click(tester, _review);
      await tester.pump();
      expect(position.pixels, position.maxScrollExtent);
      final viewport = tester.getRect(
        find.descendant(of: _dialog, matching: find.byType(Scrollable)).first,
      );
      // Clear of the 24 px fade at the body's edge.
      expect(
        tester.getRect(_summary).bottom,
        lessThanOrEqualTo(viewport.bottom - 24),
      );
    });

    testWidgets('closing with Cancel paints no message in the next frame', (
      tester,
    ) async {
      await _open(tester, _units(2));
      await _fillAccount(tester);
      await _switchOn(tester);
      await tester.tap(_key(_ip));
      await tester.pump();
      await _type(tester, _ip, '192.168.');
      await _click(tester, _key('bulk-cancel'));
      // The dialog is still in the tree while it fades out: frame by frame.
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 30));
        if (_dialog.evaluate().isEmpty) break;
        expect(_summaryLines(tester).first, startsWith('Each projector'));
        expect(_popover, findsNothing);
      }
    });

    testWidgets('closing with Escape or the barrier paints no message either', (
      tester,
    ) async {
      for (final byEscape in [true, false]) {
        await _open(tester, _units(2));
        await _fillAccount(tester);
        await _switchOn(tester);
        await tester.tap(_key(_ip));
        await tester.pump();
        await _type(tester, _ip, '192.168.');
        await tester.pump(const Duration(seconds: 1));
        if (byEscape) {
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        } else {
          final g = await tester.startGesture(
            const Offset(20, 20),
            kind: PointerDeviceKind.mouse,
          );
          await g.up();
        }
        for (var i = 0; i < 10; i++) {
          await tester.pump(const Duration(milliseconds: 30));
          if (_dialog.evaluate().isEmpty) break;
          expect(_summaryLines(tester).first, startsWith('Each projector'));
          expect(_popover, findsNothing);
        }
        await tester.pumpAndSettle();
        expect(_dialog, findsNothing);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('closing with the cross paints no message either', (
      tester,
    ) async {
      await _open(tester, _units(2));
      await _fillAccount(tester);
      await _switchOn(tester);
      await tester.tap(_key(_ip));
      await tester.pump();
      await _type(tester, _ip, '192.168.');
      await _click(tester, find.byIcon(Icons.close));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 30));
        if (_dialog.evaluate().isEmpty) break;
        expect(_summaryLines(tester).first, startsWith('Each projector'));
      }
    });
  });

  group('the popover over a field', () {
    testWidgets('the focused field with a problem shows it, 320 px at most', (
      tester,
    ) async {
      await _open(tester, _units(8));
      await _fillAccount(tester);
      await _switchOn(tester);
      await tester.tap(_key(_ip));
      await tester.pump();
      await _type(tester, _ip, '192.168.0.250');
      expect(_popover, findsOneWidget);
      expect(
        find.descendant(
          of: _popover,
          matching: find.text('Only 5 of 8 addresses fit in the subnet'),
        ),
        findsOneWidget,
      );
      expect(tester.getSize(_popover).width, lessThanOrEqualTo(320));
      // Above the label of its field, 6 px over it, left edges aligned.
      final field = tester.getRect(_anchor(_ip));
      expect(tester.getRect(_popover).bottom, field.top - 6);
      expect(tester.getRect(_popover).left, field.left);
    });

    testWidgets('the Subnet mask popover lines up on the right', (
      tester,
    ) async {
      await _open(tester, _units(2));
      await _fillAccount(tester);
      await _switchOn(tester);
      await _type(tester, _ip, '192.168.0.121');
      await tester.tap(_key(_mask));
      await tester.pump();
      await _type(tester, _mask, '255.0.255.0');
      expect(_popover, findsOneWidget);
      expect(
        tester.getRect(_popover).right,
        tester.getRect(_anchor(_mask)).right,
      );
    });

    testWidgets('a warning opens after the pointer rested 300 ms and closes '
        '100 ms after it left', (tester) async {
      await _open(tester, _units(2));
      await _fillAccount(tester);
      final pointer = await _mouse(tester);
      await _switchOn(tester);
      await _type(tester, _ip, '10.0.5.101');
      // Typing focused the field, and a focused field shows its message: let
      // go of the focus so only the pointer is left.
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump();
      expect(_popover, findsNothing);

      await pointer.moveTo(tester.getCenter(_key(_ip)));
      await tester.pump(const Duration(milliseconds: 250));
      expect(_popover, findsNothing);
      await tester.pump(const Duration(milliseconds: 100));
      expect(_popover, findsOneWidget);
      expect(
        find.descendant(
          of: _popover,
          matching: find.text(
            'These projectors will be on another subnet than this PC',
          ),
        ),
        findsOneWidget,
      );

      await pointer.moveTo(const Offset(1, 1));
      await tester.pump(const Duration(milliseconds: 60));
      expect(_popover, findsOneWidget);
      await tester.pump(const Duration(milliseconds: 100));
      expect(_popover, findsNothing);
    });

    testWidgets('focus wins over hover', (tester) async {
      await _open(tester, _units(2));
      await _fillAccount(tester);
      final pointer = await _mouse(tester);
      await _switchOn(tester);
      await _type(tester, _ip, '10.0.5.101');
      await _type(tester, _gateway, '10.0.6.1');
      // The gateway is focused and has a warning too (outside the subnet).
      await tester.tap(_key(_gateway));
      await tester.pump();
      expect(_popover, findsOneWidget);
      await pointer.moveTo(tester.getCenter(_key(_ip)));
      await tester.pump(const Duration(milliseconds: 400));
      expect(
        find.descendant(
          of: _popover,
          matching: find.text('Outside the subnet of the new addresses'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: _popover,
          matching: find.textContaining('another subnet'),
        ),
        findsNothing,
      );
    });

    testWidgets('Escape closes the popover first, then the dialog', (
      tester,
    ) async {
      final popped = await _open(tester, _units(8));
      await _fillAccount(tester);
      await _switchOn(tester);
      await tester.tap(_key(_ip));
      await tester.pump();
      await _type(tester, _ip, '192.168.0.250');
      expect(_popover, findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(_popover, findsNothing);
      expect(_dialog, findsOneWidget);
      expect(popped.done, isFalse);
      // The caret stays where it was.
      expect(_hasFocus(tester, _ip), isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(_dialog, findsNothing);
      expect(popped.done, isTrue);
    });

    testWidgets('Escape works after a mouse click took the focus off a '
        'field', (tester) async {
      final popped = await _open(tester, _units(2));
      await _switchOn(tester);
      await _click(tester, find.text('Name pattern'));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(popped.done, isTrue);
    });

    testWidgets('a held Escape that closed the popover does not close the '
        'dialog', (tester) async {
      final popped = await _open(tester, _units(8));
      await _fillAccount(tester);
      await _switchOn(tester);
      await tester.tap(_key(_ip));
      await tester.pump();
      await _type(tester, _ip, '192.168.0.250');

      await tester.sendKeyDownEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(_popover, findsNothing);
      for (var i = 0; i < 4; i++) {
        await tester.sendKeyRepeatEvent(LogicalKeyboardKey.escape);
        await tester.pump(const Duration(milliseconds: 30));
      }
      expect(popped.done, isFalse);
      expect(_dialog, findsOneWidget);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.escape);
      await tester.pump();

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(popped.done, isTrue);
    });

    testWidgets('a click on the barrier closes the dialog in one click even '
        'with a popover open', (tester) async {
      final popped = await _open(tester, _units(8));
      await _fillAccount(tester);
      await _switchOn(tester);
      await tester.tap(_key(_ip));
      await tester.pump();
      await _type(tester, _ip, '192.168.0.250');
      expect(_popover, findsOneWidget);
      // Let the double-click lock of the open run out.
      await tester.pump(const Duration(seconds: 1));
      final g = await tester.startGesture(
        const Offset(20, 20),
        kind: PointerDeviceKind.mouse,
      );
      await g.up();
      await tester.pumpAndSettle();
      expect(popped.done, isTrue);
    });

    testWidgets('the popover stays inside the body at 800 x 600', (
      tester,
    ) async {
      await _open(tester, _units(8), window: const Size(800, 600));
      await _fillAccount(tester);
      await _switchOn(tester);
      await tester.tap(_key(_ip));
      await tester.pump();
      await _type(tester, _ip, '10.0.5.101');
      final viewport = tester.getRect(
        find.descendant(of: _dialog, matching: find.byType(Scrollable)).first,
      );
      expect(_popover, findsOneWidget);
      final rect = tester.getRect(_popover);
      expect(rect.top, greaterThanOrEqualTo(viewport.top));
      expect(rect.bottom, lessThanOrEqualTo(viewport.bottom));
    });
  });

  group('keyboard', () {
    testWidgets('Tab goes Starting IP, mask, gateway, then the footer', (
      tester,
    ) async {
      await _open(tester, _units(2), window: const Size(800, 600));
      await _fillAccount(tester);
      await _switchOn(tester);
      await tester.tap(_key(_ip));
      await tester.pump();
      for (final next in [_mask, _gateway]) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        expect(_hasFocus(tester, next), isTrue, reason: next);
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      // Not the title bar's cross, and not past the fold: the footer.
      expect(_focusIn(_key('bulk-cancel')), isTrue);
    });

    testWidgets('Shift+Tab from Starting IP goes back to the switch, then on '
        'up the form', (tester) async {
      await _open(tester, _units(2), window: const Size(800, 600));
      await _fillAccount(tester);
      await _switchOn(tester);
      await tester.tap(_key(_ip));
      await tester.pump();
      Future<void> back() async {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        await tester.pump();
      }

      await back();
      expect(_focusIn(_key('bulk-network-switch')), isTrue);
      await back();
      // The eye of New password, then the field itself.
      await back();
      expect(_hasFocus(tester, 'configure-password'), isTrue);
    });

    testWidgets('the switch keeps the focus when it is pressed with Space', (
      tester,
    ) async {
      await _open(tester, _units(2));
      await tester.tap(_key('configure-login'));
      await tester.pump();
      for (var i = 0; i < 8; i++) {
        if (_focusIn(_key('bulk-network-switch'))) break;
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
      }
      expect(_focusIn(_key('bulk-network-switch')), isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pumpAndSettle();
      // On, and no field took the focus (a held Space would type into it).
      expect(tester.widget<Switch>(_key('bulk-network-switch')).value, isTrue);
      expect(_hasFocus(tester, _ip), isFalse);
      expect(_focusIn(_key('bulk-network-switch')), isTrue);
    });
  });

  group('what the form hands on', () {
    testWidgets('Review then Configure sends the addresses in order', (
      tester,
    ) async {
      final fake = FakeEasyntService();
      await _open(tester, _units(3), fake: fake);
      await _fillAccount(tester);
      await _switchOn(tester);
      await _type(tester, _ip, '192.168.0.121');
      await _type(tester, _gateway, '192.168.0.1');
      await tester.tap(_review);
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(_key('bulk-submit'));
      await tester.pump();
      await tester.pump();
      for (var i = 0; i < 40 && fake.setCalls.length < 3; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(fake.setCalls.map((c) => c.newIp), [
        '192.168.0.121',
        '192.168.0.122',
        '192.168.0.123',
      ]);
      expect(fake.setCalls.map((c) => c.newSubnet).toSet(), {'255.255.255.0'});
      expect(fake.setCalls.map((c) => c.newGateway).toSet(), {'192.168.0.1'});
      expect(fake.setCalls.map((c) => c.dhcp).toSet(), {false});
      // DNS stays the unit's own.
      expect(fake.setCalls.every((c) => c.newDns1 == null), isTrue);
      expect(fake.setCalls.every((c) => c.newDns2 == null), isTrue);
      // Let the run end before the test does.
      for (var i = 0; i < 200; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    });

    testWidgets('an empty gateway leaves the unit\'s own to its reply', (
      tester,
    ) async {
      final fake = FakeEasyntService();
      await _open(tester, _units(2), fake: fake);
      await _fillAccount(tester);
      await _switchOn(tester);
      await _type(tester, _ip, '192.168.0.121');
      await tester.tap(_review);
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(_key('bulk-submit'));
      await tester.pump();
      await tester.pump();
      for (var i = 0; i < 40 && fake.setCalls.length < 2; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(fake.setCalls.map((c) => c.newGateway).toSet(), {null});
      for (var i = 0; i < 200; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    });

    testWidgets('with the switch off nothing about the network is sent', (
      tester,
    ) async {
      final fake = FakeEasyntService();
      await _open(tester, _units(2), fake: fake);
      await _fillAccount(tester);
      await _switchOn(tester);
      await _type(tester, _ip, '192.168.0.121');
      await _switchOn(tester);
      expect(find.text('Starting IP'), findsNothing);
      await tester.tap(_review);
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(_key('bulk-submit'));
      await tester.pump();
      await tester.pump();
      for (var i = 0; i < 40 && fake.setCalls.length < 2; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(fake.setCalls.every((c) => !c.hasNetwork), isTrue);
      for (var i = 0; i < 200; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    });

    testWidgets('a project card at an address the range takes is said in '
        'Review only, not on the form', (tester) async {
      await _open(tester, _units(2), cards: [node('1', ip: '192.168.0.102')]);
      await _fillAccount(tester);
      await _switchOn(tester);
      await _type(tester, _ip, '192.168.0.101');
      expect(_summaryLines(tester).first, startsWith('Each projector'));
      expect(_canReview(tester), isTrue);
    });

    testWidgets('a mixed selection sends the current login and the address '
        'to its set up unit', (tester) async {
      final fake = FakeEasyntService();
      final devices = [
        _unit(1),
        _unit(2, ip: '192.168.0.9', status: EasyntAccountStatus.setUp),
      ];
      await _open(tester, devices, fake: fake, window: const Size(800, 600));
      await _type(tester, 'configure-current-login', 'zq7current');
      await _type(tester, 'configure-current-password', 'zq7oldpass');
      await _fillAccount(tester);
      await _switchOn(tester);
      await _type(tester, _ip, '192.168.0.121');
      await tester.tap(_review);
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(_key('bulk-submit'));
      await tester.pump();
      await tester.pump();
      for (var i = 0; i < 40 && fake.setCalls.length < 2; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(fake.setCalls.map((c) => c.newIp), [
        '192.168.0.121',
        '192.168.0.122',
      ]);
      expect(fake.setCalls.first.currentAccount, isNull);
      expect(fake.setCalls.last.currentAccount?.id, 'zq7current');
      for (var i = 0; i < 200; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    });

    testWidgets('Enter held in Starting IP goes to the review and sends '
        'nothing', (tester) async {
      final fake = FakeEasyntService();
      await _open(tester, _units(2), fake: fake);
      await _fillAccount(tester);
      await _switchOn(tester);
      await _type(tester, _ip, '192.168.0.121');
      await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(_key('bulk-submit'), findsOneWidget);
      // The key stays down and repeats: it never presses Configure N.
      for (var i = 0; i < 20; i++) {
        await tester.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
        await tester.pump(const Duration(milliseconds: 35));
      }
      await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
      await tester.pump(const Duration(milliseconds: 100));
      expect(fake.setCalls, isEmpty);
      expect(_key('easynt-bulk-result-dialog'), findsNothing);
    });
  });

  group('QA-116 / UI-R-117 the Assign new IP addresses switch', () {
    bool on(WidgetTester tester) =>
        tester.widget<Switch>(_key('bulk-network-switch')).value;

    /// Shift+Tab from Starting IP puts the focus on the switch.
    Future<void> focusSwitch(WidgetTester tester) async {
      await _switchOn(tester);
      await tester.tap(_key(_ip));
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shift);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shift);
      await tester.pump();
      expect(_focusIn(_key('bulk-network-switch')), isTrue);
    }

    testWidgets('QA-116 a held Space toggles the switch once, not with every '
        'key repeat', (tester) async {
      await _open(tester, _units(2));
      await focusSwitch(tester);
      expect(on(tester), isTrue);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.space);
      await tester.pump();
      final seen = <bool>[on(tester)];
      for (var i = 0; i < 15; i++) {
        await tester.sendKeyRepeatEvent(LogicalKeyboardKey.space);
        await tester.pump(const Duration(milliseconds: 33));
        seen.add(on(tester));
      }
      await tester.sendKeyUpEvent(LogicalKeyboardKey.space);
      await tester.pumpAndSettle();
      expect(seen.toSet(), {false}, reason: 'the value after each repeat');
      expect(on(tester), isFalse);
    });

    testWidgets('QA-116 a new press after the key was let go toggles again', (
      tester,
    ) async {
      await _open(tester, _units(2));
      await focusSwitch(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pumpAndSettle();
      expect(on(tester), isFalse);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pumpAndSettle();
      expect(on(tester), isTrue);
    });

    testWidgets('UI-R-117 a mouse click on the switch gives it the focus', (
      tester,
    ) async {
      await _open(tester, _units(2));
      await tester.ensureVisible(_key('bulk-network-switch'));
      await tester.pump();
      await _click(tester, _key('bulk-network-switch'));
      await tester.pumpAndSettle();
      expect(on(tester), isTrue);
      expect(_focusIn(_key('bulk-network-switch')), isTrue);
      // Space then works from there, and the focus stays on the switch.
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pumpAndSettle();
      expect(on(tester), isFalse);
      expect(_focusIn(_key('bulk-network-switch')), isTrue);
    });

    testWidgets('UI-R-117 a click while a field has the focus moves it to the '
        'switch', (tester) async {
      await _open(tester, _units(2));
      await tester.tap(_key('configure-login'));
      await tester.pump();
      expect(_hasFocus(tester, 'configure-login'), isTrue);
      await tester.ensureVisible(_key('bulk-network-switch'));
      await tester.pump();
      await _click(tester, _key('bulk-network-switch'));
      await tester.pumpAndSettle();
      expect(_hasFocus(tester, 'configure-login'), isFalse);
      expect(_focusIn(_key('bulk-network-switch')), isTrue);
    });
  });
}
