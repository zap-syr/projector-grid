import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/services/app_log_file.dart';
import 'package:projector_grid/core/services/panasonic_protocol_service.dart'
    show ProbeResult;
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/easynt_device.dart';
import 'package:projector_grid/features/workspace/domain/projector_node.dart';
import 'package:projector_grid/features/workspace/presentation/providers/app_settings_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/device_setup_account_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/easynt_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/event_log_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/app_scrollbar.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/dialog_parts.dart'
    show DialogFooter;
import 'package:projector_grid/features/workspace/presentation/widgets/dialog_title_bar.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/projector_form/projector_login_card.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/projector_network_setup_dialog.dart';

import '../helpers/app_fonts.dart';
import '../helpers/easynt_fake_device.dart';
import '../helpers/fake_easynt_service.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/scrollbar_probe.dart';
import '../helpers/test_config_dir.dart';

const _ethernet = (name: 'Ethernet', address: '192.168.0.5');

String _mac(int i) =>
    'B8208E0000${i.toRadixString(16).toUpperCase().padLeft(2, '0')}';
String _ip(int i) => '192.168.0.${20 + i}';

/// Unit [i] on 192.168.0.(20 + i), set up unless said otherwise.
EasyntDevice _unit(
  int i, {
  EasyntAccountStatus status = EasyntAccountStatus.setUp,
  String? name,
}) => easyntFakeDevice(
  mac: _mac(i),
  name: name ?? 'SCREEN$i',
  serial: 'FAKESN${i.toString().padLeft(4, '0')}',
  ip: _ip(i),
  status: status,
);

/// The board: six set up units, one not set up, one already in the project.
List<EasyntDevice> _board() => [
  for (var i = 1; i <= 6; i++) _unit(i),
  _unit(7, status: EasyntAccountStatus.notSetUp, name: 'NAME0007'),
  _unit(8),
];

Map<String, dynamic> _answer(int i, String status) => {
  'ip': _ip(i),
  'name': 'PT-FAKE1',
  'status': status,
};

/// The fake, with an answer delay: a LAN unit answers in tens of milliseconds.
class _SlowProtocol extends FakeProtocolService {
  _SlowProtocol(this.delay);

  final Duration delay;

  @override
  Future<Map<String, dynamic>?> probeProjector(
    String ip,
    int port,
    String login,
    String password,
  ) async {
    if (delay > Duration.zero) await Future<void>.delayed(delay);
    return super.probeProjector(ip, port, login, password);
  }
}

class _H {
  _H(this.container, this.easynt, this.protocol);

  final ProviderContainer container;
  final FakeEasyntService easynt;
  final FakeProtocolService protocol;

  List<ProjectorNode> get nodes => container.read(workspaceProvider);
  ProjectorNode node(int i) => nodes.singleWhere((n) => n.ipAddress == _ip(i));
}

Future<_H> _openNetwork(
  WidgetTester tester, {
  required List<EasyntDevice> devices,
  Size window = const Size(1600, 1000),
  List<int> inProject = const [],
  String? lastUsedLogin,
  FakeProtocolService? protocol,
  FakeEasyntService? easynt,
  ThemeData? theme,
}) async {
  tester.view.physicalSize = window;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final fakeEasynt = easynt ?? FakeEasyntService(devices: devices);
  final fakeProtocol = protocol ?? FakeProtocolService();
  // A test that opens the dialog twice starts from a clean tree.
  await tester.pumpWidget(const SizedBox());
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        easyntServiceProvider.overrideWithValue(fakeEasynt),
        deviceSetupAccountProvider.overrideWithValue(fakeDeviceSetupAccount),
        protocolServiceProvider.overrideWithValue(fakeProtocol),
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
  // The scope owns the container, so it disposes the workspace's polling
  // timer with the tree.
  final container = ProviderScope.containerOf(
    tester.element(find.text('open')),
  );
  if (lastUsedLogin != null) {
    container
        .read(appSettingsProvider.notifier)
        .setLastProjectorLogin(lastUsedLogin, 'last1');
  }
  if (inProject.isNotEmpty) {
    container.read(workspaceProvider.notifier).addProjectors([
      for (final i in inProject)
        {
          'ip': _ip(i),
          'name': 'PT-FAKE1',
          'port': 1024,
          'login': '',
          'password': '',
          'status': 'online',
        },
    ]);
  }
  await tester.tap(find.text('open'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pumpAndSettle();
  return _H(container, fakeEasynt, fakeProtocol);
}

Finder _key(String k) => find.byKey(ValueKey(k));
Finder _checkbox(String mac) => find.descendant(
  of: _key('network-row-$mac'),
  matching: find.byType(Checkbox),
);
Finder get _dlg => _key('easynt-add-dialog');
Finder _in(Finder f) => find.descendant(of: _dlg, matching: f);
Finder _text(String s) => _in(find.text(s));
Finder _cell(int i) => _key('add-cell-${_mac(i)}');
Finder _cellText(int i, String s) =>
    find.descendant(of: _cell(i), matching: find.text(s));

Future<void> _tick(WidgetTester tester, Iterable<int> units) async {
  for (final i in units) {
    await tester.tap(_checkbox(_mac(i)));
    await tester.pump();
  }
}

/// Ticks [units] in the main dialog and opens `Add N projectors`. A pick of
/// more than five is every unit there is: the table shows about six rows, so
/// the header checkbox ticks them.
Future<void> _openAdd(WidgetTester tester, Iterable<int> units) async {
  if (units.length > 5) {
    await tester.tap(_key('network-select-all'));
    await tester.pump();
  } else {
    await _tick(tester, units);
  }
  await tester.tap(_key('network-add-selected'));
  await tester.pumpAndSettle();
  // The open lock (the second click of a double click) runs out.
  await tester.pump(_lockOut);
}

/// Longer than the double-click interval a press lock holds.
const _lockOut = Duration(milliseconds: 600);

Finder get _slot => _key('add-primary-slot');

/// The one live button of the slot: Add to project, then Done.
Finder get _primary => _key('add-primary');

bool _primaryIsDone(WidgetTester tester) => find
    .descendant(of: _primary, matching: find.text('Done'))
    .evaluate()
    .isNotEmpty;

bool _primaryEnabled(WidgetTester tester) =>
    tester.widget<FilledButton>(_primary).onPressed != null;

String _message(WidgetTester tester) =>
    tester.widget<Text>(_key('add-message')).data!;

Future<void> _press(WidgetTester tester, Finder f) async {
  await tester.tap(f);
  await tester.pump();
}

/// Lets every held check go and the add finish.
Future<void> _release(WidgetTester tester, _H h) async {
  for (final hold in h.protocol.holdProbes.values) {
    if (!hold.isCompleted) hold.complete();
  }
  await tester.pumpAndSettle();
}

Future<void> _startAdd(WidgetTester tester) async {
  await tester.tap(_primary);
  await tester.pump();
}

void main() {
  useTempConfigDir();
  setUpAll(loadAppFonts);

  group('Add selected', () {
    testWidgets('is off until a unit that can be added is ticked', (
      tester,
    ) async {
      await _openNetwork(tester, devices: _board());
      expect(
        tester.widget<FilledButton>(_key('network-add-selected')).onPressed,
        isNull,
      );
      await _tick(tester, [1]);
      expect(
        tester.widget<FilledButton>(_key('network-add-selected')).onPressed,
        isNotNull,
      );
    });

    testWidgets('a unit that shares an IP or is on another subnet does not '
        'turn it on', (tester) async {
      final devices = [
        easyntFakeDevice(mac: _mac(1), ip: '10.0.4.15'),
        easyntFakeDevice(mac: _mac(2), ip: '192.168.0.60'),
        easyntFakeDevice(mac: _mac(3), ip: '192.168.0.60'),
      ];
      await _openNetwork(tester, devices: devices);
      await _tick(tester, [1, 2, 3]);
      expect(
        tester.widget<FilledButton>(_key('network-add-selected')).onPressed,
        isNull,
      );
    });
  });

  group('Add selected counts', () {
    // The footer line of Network Setup: `1 of the selected can be added`.
    String footer(WidgetTester tester) {
      for (final e in find.byType(RichText).evaluate()) {
        final text = (e.widget as RichText).text.toPlainText();
        if (text.toLowerCase().contains('the selected') ||
            text.contains('Select projectors')) {
          return text;
        }
      }
      return '';
    }

    bool addSelectedOn(WidgetTester tester) =>
        tester.widget<FilledButton>(_key('network-add-selected')).onPressed !=
        null;

    testWidgets('QA-076 a not set up unit is not counted and does not turn '
        'Add selected on', (tester) async {
      await _openNetwork(
        tester,
        devices: [
          _unit(1, status: EasyntAccountStatus.notSetUp),
          _unit(2, status: EasyntAccountStatus.notSetUp),
        ],
      );
      await _tick(tester, [1, 2]);
      expect(footer(tester), 'None of the selected can be added');
      expect(addSelectedOn(tester), isFalse);
    });

    testWidgets('QA-076 a unit already in the project is not counted', (
      tester,
    ) async {
      await _openNetwork(tester, devices: [_unit(1), _unit(2)], inProject: [1]);
      await _tick(tester, [1, 2]);
      expect(footer(tester), '1 of the selected can be added');
      expect(addSelectedOn(tester), isTrue);
    });

    testWidgets('the count is the Add dialog\'s count', (tester) async {
      await _openNetwork(tester, devices: _board(), inProject: [8]);
      await tester.tap(_key('network-select-all'));
      await tester.pump();
      expect(footer(tester), '6 of the selected can be added');
      await tester.tap(_key('network-add-selected'));
      await tester.pumpAndSettle();
      expect(_message(tester), '6 of 8 can be added');
    });

    testWidgets('UI-R-90 after Done the footer reads the project live', (
      tester,
    ) async {
      final protocol = FakeProtocolService()
        ..probeResults[_ip(1)] = _answer(1, 'online');
      await _openNetwork(
        tester,
        devices: [_unit(1), _unit(2)],
        protocol: protocol,
      );
      await _openAdd(tester, [1]);
      await _startAdd(tester);
      await tester.pumpAndSettle();
      // The double-click lock of the outcome runs out.
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(_primary);
      await tester.pumpAndSettle();
      expect(_dlg, findsNothing);

      // The added unit left the selection; ticking it again finds nothing
      // that can be added, so Add selected stays off.
      await _tick(tester, [1]);
      expect(footer(tester), 'The selected projector cannot be added');
      expect(addSelectedOn(tester), isFalse);
      await _tick(tester, [2]);
      expect(footer(tester), '1 of the selected can be added');
      expect(addSelectedOn(tester), isTrue);
    });
  });

  group('double click', () {
    FakeProtocolService answering({Duration delay = Duration.zero}) {
      final protocol = _SlowProtocol(delay);
      for (var i = 1; i <= 3; i++) {
        protocol.probeResults[_ip(i)] = _answer(i, 'online');
      }
      return protocol;
    }

    for (final window in [const Size(800, 600), const Size(1280, 720)]) {
      final w = '${window.width.toInt()} x ${window.height.toInt()}';
      testWidgets('QA-075 a double click on Add selected at $w opens the Add '
          'dialog and leaves it open with nothing checked', (tester) async {
        final protocol = answering();
        final h = await _openNetwork(
          tester,
          devices: [_unit(1), _unit(2), _unit(3)],
          window: window,
          protocol: protocol,
          lastUsedLogin: 'crew',
        );
        await _tick(tester, [1, 2, 3]);
        final at = tester.getCenter(_key('network-add-selected'));
        await tester.tapAt(at);
        await tester.pump(const Duration(milliseconds: 80));
        await tester.pump(const Duration(milliseconds: 80));
        await tester.tapAt(at);
        await tester.pumpAndSettle();
        expect(protocol.probes, isEmpty, reason: 'checks started');
        expect(h.nodes, isEmpty, reason: 'units added');
        expect(_dlg, findsOneWidget, reason: 'the Add dialog closed');
      });
    }

    testWidgets('QA-075 Escape and the barrier wait out the open lock too', (
      tester,
    ) async {
      await _openNetwork(tester, devices: [_unit(1)]);
      await _tick(tester, [1]);
      await tester.tap(_key('network-add-selected'));
      await tester.pump();
      // The route's transition is over, the lock still holds.
      await tester.pump(const Duration(milliseconds: 250));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tapAt(const Offset(4, 4));
      // Long enough for a pop that went through to finish its exit.
      await tester.pump(const Duration(milliseconds: 300));
      expect(_dlg, findsOneWidget);

      await tester.pump(_lockOut);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(_dlg, findsNothing);
    });

    testWidgets('QA-075 Add to project works once the open lock is over', (
      tester,
    ) async {
      final protocol = answering();
      final h = await _openNetwork(
        tester,
        devices: [_unit(1)],
        protocol: protocol,
      );
      await _tick(tester, [1]);
      await tester.tap(_key('network-add-selected'));
      // Not pumpAndSettle: it would run past the lock.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      await tester.tap(_primary);
      await tester.pump();
      expect(protocol.probes, isEmpty, reason: 'pressed inside the lock');
      await tester.pump(_lockOut);
      await tester.tap(_primary);
      await tester.pumpAndSettle();
      expect(protocol.probes, hasLength(1));
      expect(h.nodes, hasLength(1));
    });

    testWidgets('QA-074 the second click of a double click on Add to project '
        'does not close the outcome', (tester) async {
      // A LAN projector answers a login check in tens of milliseconds.
      final protocol = answering(delay: const Duration(milliseconds: 40));
      final h = await _openNetwork(
        tester,
        devices: [_unit(1), _unit(2), _unit(3)],
        protocol: protocol,
      );
      await _openAdd(tester, [1, 2, 3]);
      final at = tester.getCenter(_primary);
      await tester.tapAt(at);
      await tester.pump(const Duration(milliseconds: 60));
      await tester.pump(const Duration(milliseconds: 100));
      expect(
        find.descendant(of: _primary, matching: find.text('Done')),
        findsOneWidget,
        reason: 'the checks are over in 160 ms',
      );
      await tester.tapAt(at);
      await tester.pumpAndSettle();
      expect(h.nodes, hasLength(3));
      expect(_dlg, findsOneWidget);

      // Done works once the interval has passed.
      await tester.pump(_lockOut);
      await tester.tap(_primary);
      await tester.pumpAndSettle();
      expect(_dlg, findsNothing);
    });
  });

  group('login card', () {
    Finder inCard(Finder f) =>
        find.descendant(of: _key('add-login-card'), matching: f);

    testWidgets('QA-081 the card is the shared one-row login of Add '
        'Projectors', (tester) async {
      await _openNetwork(tester, devices: [_unit(1)], lastUsedLogin: 'crew');
      await _openAdd(tester, [1]);
      expect(_in(find.byType(CompactProjectorLogin)), findsOneWidget);
      // The shared fields, with their clear buttons.
      expect(_key('clear-login'), findsOneWidget);
      expect(_key('clear-password'), findsOneWidget);
      await tester.tap(_key('clear-login'));
      await tester.pump();
      expect(
        tester.widget<TextField>(_key('projector-login')).controller!.text,
        isEmpty,
      );
    });

    testWidgets('UI-R-95 the fields keep their names once they hold a value', (
      tester,
    ) async {
      await _openNetwork(tester, devices: [_unit(1)], lastUsedLogin: 'crew');
      await _openAdd(tester, [1]);
      expect(
        tester.widget<TextField>(_key('projector-login')).controller!.text,
        'crew',
      );
      expect(inCard(find.text('Login')), findsOneWidget);
      expect(inCard(find.text('Password')), findsOneWidget);
      // The names stay when the fields are empty, too.
      await tester.tap(_key('clear-login'));
      await tester.pump();
      expect(inCard(find.text('Login')), findsOneWidget);
    });

    /// The field's input, where the value is drawn.
    Finder input(String fieldKey) => find.descendant(
      of: _key(fieldKey),
      matching: find.byType(EditableText),
    );

    /// A label is painted when it has a size inside its field and nothing
    /// between it and the field fades it out: being in the tree is not enough.
    void expectPainted(WidgetTester tester, String fieldKey, String label) {
      final field = tester.getRect(_key(fieldKey));
      final text = find.descendant(
        of: _key(fieldKey),
        matching: find.text(label),
      );
      expect(text, findsOneWidget, reason: label);
      final rect = tester.getRect(text);
      expect(rect.width, greaterThan(0), reason: label);
      expect(field.contains(rect.topLeft), isTrue, reason: label);
      expect(field.contains(rect.bottomRight), isTrue, reason: label);
      final fieldObject = tester.renderObject(_key(fieldKey));
      for (
        RenderObject? o = tester.renderObject(text);
        o != null && o != fieldObject;
        o = o.parent
      ) {
        if (o is RenderAnimatedOpacity) {
          expect(o.opacity.value, 1.0, reason: '$label is faded');
        }
        if (o is RenderOpacity) {
          expect(o.opacity, 1.0, reason: '$label is faded');
        }
      }
    }

    testWidgets('UI-R-98 the fixed labels show on empty unfocused fields', (
      tester,
    ) async {
      await _openNetwork(tester, devices: [_unit(1)]);
      await _openAdd(tester, [1]);
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump();
      expect(
        tester.widget<TextField>(_key('projector-login')).controller!.text,
        isEmpty,
      );
      expect(
        tester.widget<TextField>(_key('projector-password')).controller!.text,
        isEmpty,
      );
      expectPainted(tester, 'projector-login', 'Login');
      expectPainted(tester, 'projector-password', 'Password');

      // The value starts at the same x empty, focused and filled.
      final loginX = tester.getTopLeft(input('projector-login')).dx;
      final passwordX = tester.getTopLeft(input('projector-password')).dx;
      final labelX = tester
          .getTopLeft(
            find.descendant(
              of: _key('projector-password'),
              matching: find.text('Password'),
            ),
          )
          .dx;
      await tester.tap(_key('projector-login'));
      await tester.tap(_key('projector-password'));
      await tester.pump();
      expect(tester.getTopLeft(input('projector-password')).dx, passwordX);
      expectPainted(tester, 'projector-password', 'Password');
      await tester.enterText(_key('projector-login'), 'operator');
      await tester.enterText(_key('projector-password'), 'secret');
      await tester.pump();
      expect(tester.getTopLeft(input('projector-login')).dx, loginX);
      expect(tester.getTopLeft(input('projector-password')).dx, passwordX);
      expect(
        tester
            .getTopLeft(
              find.descendant(
                of: _key('projector-password'),
                matching: find.text('Password'),
              ),
            )
            .dx,
        labelX,
      );
      expectPainted(tester, 'projector-login', 'Login');
    });

    for (final window in [const Size(1280, 720), const Size(800, 600)]) {
      testWidgets('UI-R-99 the add card shows an 8-character password and a '
          '12-character login whole at ${window.width.toInt()} x '
          '${window.height.toInt()}', (tester) async {
        await _openNetwork(tester, devices: [_unit(1)], window: window);
        await _openAdd(tester, [1]);
        await tester.enterText(_key('projector-login'), 'operator1234');
        await tester.enterText(_key('projector-password'), 'pass1234');
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pump();
        expect(tester.takeException(), isNull);
        for (final key in ['projector-login', 'projector-password']) {
          // No horizontal scroll: the whole value fits the room it has.
          final scrollable = tester.state<ScrollableState>(
            find.descendant(of: input(key), matching: find.byType(Scrollable)),
          );
          expect(
            scrollable.position.maxScrollExtent,
            lessThanOrEqualTo(0.5),
            reason: key,
          );
        }
        expect(
          tester.getRect(_key('projector-password')).right,
          lessThanOrEqualTo(tester.getRect(_key('add-login-card')).right),
        );
      });
    }

    testWidgets('the card says what the login is, in the slot the summary '
        'takes', (tester) async {
      await _openNetwork(tester, devices: [_unit(1)]);
      await _openAdd(tester, [1]);
      expect(inCard(find.text('Projector login')), findsOneWidget);
      expect(inCard(find.text('Optional')), findsOneWidget);
      expect(inCard(find.byIcon(Icons.history)), findsNothing);
      expect(tester.getSize(_key('add-login-card')).height, 72);

      await tester.enterText(_key('projector-login'), 'operator');
      await tester.pump();
      expect(inCard(find.text('Optional')), findsOneWidget);
    });

    testWidgets('a last used login shows its history icon', (tester) async {
      await _openNetwork(tester, devices: [_unit(1)], lastUsedLogin: 'crew');
      await _openAdd(tester, [1]);
      expect(inCard(find.text('Last used')), findsOneWidget);
      expect(inCard(find.byIcon(Icons.history)), findsOneWidget);
    });

    for (final field in ['projector-login', 'projector-password']) {
      testWidgets('UI-R-93 Enter in the card\'s $field adds', (tester) async {
        final protocol = FakeProtocolService()
          ..probeResults[_ip(1)] = _answer(1, 'online');
        final h = await _openNetwork(
          tester,
          devices: [_unit(1)],
          protocol: protocol,
        );
        await _openAdd(tester, [1]);
        await tester.enterText(_key('projector-login'), 'operator');
        await tester.enterText(_key('projector-password'), 'card1');
        await tester.showKeyboard(_key(field));
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();
        expect(protocol.probes, [(_ip(1), 'operator', 'card1')]);
        expect(h.nodes, hasLength(1));
        expect(_primaryIsDone(tester), isTrue);
      });
    }

    testWidgets('UI-R-93 Enter in the card does nothing while the add is '
        'held back', (tester) async {
      final protocol = FakeProtocolService()
        ..probeResults[_ip(1)] = _answer(1, 'online');
      final h = await _openNetwork(
        tester,
        devices: [_unit(1)],
        protocol: protocol,
      );
      await _tick(tester, [1]);
      await tester.tap(_key('network-add-selected'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      // Inside the open lock.
      await tester.showKeyboard(_key('projector-password'));
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(protocol.probes, isEmpty);
      expect(h.nodes, isEmpty);
      expect(_primaryIsDone(tester), isFalse);
    });
  });

  group('ready', () {
    testWidgets('lists the picked units with the board counts', (tester) async {
      await _openNetwork(tester, devices: _board(), inProject: [8]);
      await _openAdd(tester, [1, 2, 3, 4, 5, 6, 7, 8]);

      expect(_dlg, findsOneWidget);
      expect(_text('Add 8 projectors'), findsOneWidget);
      expect(_text('Selected in Projector Network Setup'), findsOneWidget);
      expect(_text('Login'), findsWidgets);
      expect(_message(tester), '6 of 8 can be added');
      for (var i = 1; i <= 6; i++) {
        expect(_cellText(i, 'Login above'), findsOneWidget, reason: '$i');
        expect(_key('add-edit-${_mac(i)}'), findsOneWidget);
      }
      expect(_cellText(7, 'Configure first'), findsOneWidget);
      expect(_cellText(8, 'Already in project'), findsOneWidget);
      expect(_key('add-edit-${_mac(7)}'), findsNothing);
      expect(_key('add-edit-${_mac(8)}'), findsNothing);
      expect(find.text('Add to project'), findsWidgets);
      expect(_primaryEnabled(tester), isTrue);
    });

    testWidgets('names a unit by its name over model and IP', (tester) async {
      await _openNetwork(tester, devices: _board());
      await _openAdd(tester, [1]);
      final row = _key('add-row-${_mac(1)}');
      expect(
        find.descendant(of: row, matching: find.text('SCREEN1')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: row, matching: find.text('PT-FAKE1  ${_ip(1)}')),
        findsOneWidget,
      );
    });

    testWidgets('a unit that cannot be added is listed with its reason, not '
        'counted', (tester) async {
      await _openNetwork(tester, devices: _board());
      await _openAdd(tester, [1, 7]);
      expect(_message(tester), '1 of 2 can be added');
      expect(_cellText(7, 'Configure first'), findsOneWidget);
      expect(_primaryEnabled(tester), isTrue);
    });

    testWidgets('the card is prefilled with the last used login', (
      tester,
    ) async {
      await _openNetwork(tester, devices: _board(), lastUsedLogin: 'crew');
      await _openAdd(tester, [1]);
      expect(
        tester.widget<TextField>(_key('projector-login')).controller!.text,
        'crew',
      );
      expect(_text('Last used'), findsOneWidget);
      await tester.enterText(_key('projector-login'), 'crew2');
      await tester.pump();
      expect(_text('Last used'), findsNothing);
    });

    testWidgets('Cancel closes without adding', (tester) async {
      final h = await _openNetwork(tester, devices: _board());
      await _openAdd(tester, [1]);
      await _press(tester, _key('add-cancel'));
      await tester.pumpAndSettle();
      expect(_dlg, findsNothing);
      expect(h.nodes, isEmpty);
      expect(h.protocol.probes, isEmpty);
    });
  });

  group('layout', () {
    for (final window in [const Size(1280, 720), const Size(800, 600)]) {
      testWidgets('one size and one button rect in every state at '
          '${window.width.toInt()} x ${window.height.toInt()}', (tester) async {
        final protocol = FakeProtocolService();
        for (var i = 1; i <= 6; i++) {
          protocol.probeResults[_ip(i)] = _answer(i, 'online');
        }
        final h = await _openNetwork(
          tester,
          devices: _board(),
          window: window,
          inProject: [8],
          protocol: protocol,
        );
        await _openAdd(tester, [1, 2, 3, 4, 5, 6, 7, 8]);

        final size = tester.getSize(_dlg);
        expect(size.width, window.width == 1280 ? 760 : 720);
        expect(size.height, window.height == 720 ? 640 : 552);
        final ready = tester.getRect(_slot);
        expect(tester.getRect(_primary), ready);
        final card = tester.getRect(_key('add-login-card'));
        final table = tester.getRect(_key('add-table'));
        final cancel = tester.getRect(_key('add-cancel'));

        for (var i = 1; i <= 6; i++) {
          protocol.holdProbes[_ip(i)] = Completer<void>();
        }
        await _startAdd(tester);
        expect(_message(tester), 'Checking logins: 0 of 6 done');
        expect(tester.getSize(_dlg), size);
        expect(tester.getRect(_slot), ready);
        expect(tester.getRect(_primary), ready);
        expect(tester.getRect(_key('add-login-card')), card);
        expect(tester.getRect(_key('add-table')), table);
        expect(tester.getRect(_key('add-cancel')), cancel);

        await _release(tester, h);
        expect(
          find.descendant(of: _primary, matching: find.text('Done')),
          findsOneWidget,
        );
        expect(tester.getSize(_dlg), size);
        expect(tester.getRect(_slot), ready);
        expect(tester.getRect(_primary), ready);
        // The summary card takes the login card's slot.
        expect(tester.getRect(_key('add-summary')), card);
        expect(tester.getRect(_key('add-table')), table);
      });
    }

    testWidgets('both themes build without exceptions', (tester) async {
      for (final theme in [AppTheme.darkTheme, AppTheme.lightTheme]) {
        await _openNetwork(tester, devices: _board(), theme: theme);
        await _openAdd(tester, [1, 2]);
        expect(_dlg, findsOneWidget);
        expect(tester.takeException(), isNull);
        await _press(tester, _key('add-cancel'));
        await tester.pumpAndSettle();
      }
    });
  });

  group('where a login comes from', () {
    /// A not set up unit takes its login through the single Configure; the
    /// unit then reports as set up.
    Future<void> configureOne(
      WidgetTester tester,
      _H h,
      int i, {
      bool seenAgain = true,
      String login = 'stage2',
      String password = 'secret1',
    }) async {
      await tester.tap(_key('network-edit-${_mac(i)}'));
      await tester.pumpAndSettle();
      await tester.enterText(_key('configure-login'), login);
      await tester.enterText(_key('configure-password'), password);
      await tester.pump();
      h.easynt.devices = seenAgain ? [_unit(i)] : [];
      await tester.tap(_key('configure-submit'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 1));
    }

    List<EasyntDevice> twoNew() => [
      _unit(1, status: EasyntAccountStatus.notSetUp),
      _unit(2),
    ];

    testWidgets('a unit configured in this session shows Login set just now '
        'and is added with that login', (tester) async {
      final protocol = FakeProtocolService()
        ..probeResults[_ip(1)] = _answer(1, 'online')
        ..probeResults[_ip(2)] = _answer(2, 'online');
      final h = await _openNetwork(
        tester,
        devices: twoNew(),
        protocol: protocol,
      );
      await configureOne(tester, h, 1);
      await _openAdd(tester, [1, 2]);

      expect(_cellText(1, 'Login set just now'), findsOneWidget);
      expect(_cellText(2, 'Login above'), findsOneWidget);
      await tester.enterText(_key('projector-login'), 'operator');
      await tester.enterText(_key('projector-password'), 'card1');
      await tester.pump();
      await _startAdd(tester);
      await tester.pumpAndSettle();

      expect(
        {for (final p in protocol.probes) p.$1: (p.$2, p.$3)},
        {_ip(1): ('stage2', 'secret1'), _ip(2): ('operator', 'card1')},
      );
      expect(h.node(1).login, 'stage2');
      expect(h.node(1).password, 'secret1');
      expect(h.node(2).login, 'operator');
    });

    testWidgets('a unit configured in the bulk Configure shows it too', (
      tester,
    ) async {
      final devices = [
        _unit(1, status: EasyntAccountStatus.notSetUp),
        _unit(2, status: EasyntAccountStatus.notSetUp),
        _unit(3),
      ];
      final protocol = FakeProtocolService();
      final h = await _openNetwork(
        tester,
        devices: devices,
        protocol: protocol,
      );
      await _tick(tester, [1, 2]);
      // Past the double-click interval, in which the bar takes no press.
      await tester.pump(const Duration(milliseconds: 600));
      await tester.tap(_key('network-configure'));
      await tester.pumpAndSettle();
      await tester.enterText(_key('configure-login'), 'stage2');
      await tester.enterText(_key('configure-password'), 'secret1');
      await tester.pump();
      h.easynt.devicesForCall = (call) =>
          call == 0 ? devices : [_unit(1), _unit(2)];
      await tester.tap(_key('bulk-review'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(_key('bulk-submit'));
      await tester.pump();
      for (var i = 0; i < 100; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        if (_key('bulk-done').evaluate().isNotEmpty &&
            tester.widget<FilledButton>(_key('bulk-done')).onPressed != null) {
          break;
        }
      }
      await tester.tap(_key('bulk-done'));
      await tester.pumpAndSettle();

      await _tick(tester, [3]);
      await tester.tap(_key('network-add-selected'));
      await tester.pumpAndSettle();
      expect(_cellText(1, 'Login set just now'), findsOneWidget);
      expect(_cellText(2, 'Login set just now'), findsOneWidget);
      expect(_cellText(3, 'Login above'), findsOneWidget);
    });

    testWidgets('a configure the unit never confirmed is not set just now', (
      tester,
    ) async {
      final devices = [_unit(1), _unit(2)];
      final h = await _openNetwork(tester, devices: devices);
      // A set up unit gets a new login but never answers the checking scan.
      // One scan at the start, four checking rounds that do not hear unit 1,
      // then the rescan that closing asks for.
      h.easynt.devicesForCall = (call) =>
          call == 0 || call > 4 ? devices : [_unit(2)];
      await tester.tap(_key('network-edit-${_mac(1)}'));
      await tester.pumpAndSettle();
      await tester.enterText(_key('configure-current-login'), 'old1');
      await tester.enterText(_key('configure-current-password'), 'old2');
      await tester.enterText(_key('configure-login'), 'stage2');
      await tester.enterText(_key('configure-password'), 'secret1');
      await tester.pump();
      await tester.tap(_key('configure-submit'));
      await tester.pump();
      // The check runs for its 12 s window, whatever the replies.
      for (var i = 0; i < 14; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      await tester.tap(_key('configure-close'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 1));

      await _openAdd(tester, [1, 2]);
      expect(_cellText(1, 'Login above'), findsOneWidget);
      expect(_text('Login set just now'), findsNothing);
    });

    testWidgets('a name-only configure is not a new login', (tester) async {
      final devices = [_unit(1, status: EasyntAccountStatus.notSetUp)];
      final h = await _openNetwork(tester, devices: devices);
      await tester.tap(_key('network-edit-${_mac(1)}'));
      await tester.pumpAndSettle();
      await tester.enterText(_key('configure-name'), 'STAGE');
      await tester.enterText(_key('configure-login'), 'stage2');
      await tester.enterText(_key('configure-password'), 'secret1');
      await tester.pump();
      h.easynt.devices = [_unit(1, name: 'STAGE')];
      await tester.tap(_key('configure-submit'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 1));
      // A set up unit, renamed only.
      await tester.tap(_key('network-edit-${_mac(1)}'));
      await tester.pumpAndSettle();
      await tester.enterText(_key('configure-current-login'), 'stage2');
      await tester.enterText(_key('configure-current-password'), 'secret1');
      await tester.enterText(_key('configure-name'), 'STAGE2');
      await tester.pump();
      h.easynt.devices = [_unit(1, name: 'STAGE2')];
      await tester.tap(_key('configure-submit'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 1));
      // The first configure set a login, so the unit still has it.
      await _openAdd(tester, [1]);
      expect(_cellText(1, 'Login set just now'), findsOneWidget);
    });

    testWidgets('closing and opening Network Setup forgets it', (tester) async {
      final h = await _openNetwork(
        tester,
        devices: [_unit(1, status: EasyntAccountStatus.notSetUp)],
      );
      await configureOne(tester, h, 1);
      await _openAdd(tester, [1]);
      expect(_cellText(1, 'Login set just now'), findsOneWidget);
      await _press(tester, _key('add-cancel'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      expect(_key('network-setup-dialog'), findsNothing);

      await tester.tap(find.text('open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      await _openAdd(tester, [1]);
      expect(_cellText(1, 'Login above'), findsOneWidget);
      expect(_text('Login set just now'), findsNothing);
    });

    testWidgets('a unit set just now still has its pencil', (tester) async {
      final h = await _openNetwork(
        tester,
        devices: [_unit(1, status: EasyntAccountStatus.notSetUp)],
      );
      await configureOne(tester, h, 1);
      await _openAdd(tester, [1]);
      expect(_key('add-edit-${_mac(1)}'), findsOneWidget);
    });

    /// The words of the open popover.
    List<String> popoverTexts() => [
      for (final e
          in find
              .descendant(of: _key('add-own'), matching: find.byType(Text))
              .evaluate())
        (e.widget as Text).data ?? '',
    ];

    testWidgets('QA-078 the popover of a row with a login set just now says '
        'what it goes back to', (tester) async {
      final h = await _openNetwork(tester, devices: twoNew());
      await configureOne(tester, h, 1);
      await _openAdd(tester, [1, 2]);

      await tester.tap(_key('add-edit-${_mac(1)}'));
      await tester.pumpAndSettle();
      final texts = popoverTexts();
      expect(texts, contains('Use login set just now'));
      expect(
        texts,
        contains('For SCREEN1 only, replaces the login set just now'),
      );
      expect(texts.where((t) => t.contains('login above')), isEmpty);
      // Neither line is cut.
      for (final line in [
        'Use login set just now',
        'For SCREEN1 only, replaces the login set just now',
      ]) {
        expect(
          tester
              .renderObject<RenderParagraph>(find.text(line))
              .didExceedMaxLines,
          isFalse,
          reason: line,
        );
      }

      await tester.enterText(_key('add-own-login'), 'own1');
      await _press(tester, _key('add-own-use'));
      await tester.pumpAndSettle();
      expect(_cellText(1, 'Own login'), findsOneWidget);
      await tester.tap(_key('add-edit-${_mac(1)}'));
      await tester.pumpAndSettle();
      await _press(tester, _key('add-own-revert'));
      await tester.pumpAndSettle();
      // The row goes back to the login set just now, as the button said.
      expect(_cellText(1, 'Login set just now'), findsOneWidget);
    });

    testWidgets('QA-078 a card row keeps Use login above', (tester) async {
      final h = await _openNetwork(tester, devices: twoNew());
      await configureOne(tester, h, 1);
      await _openAdd(tester, [1, 2]);
      await tester.tap(_key('add-edit-${_mac(2)}'));
      await tester.pumpAndSettle();
      final texts = popoverTexts();
      expect(texts, contains('Use login above'));
      expect(texts, contains('For SCREEN2 only, in place of the login above'));
      expect(texts.where((t) => t.contains('just now')), isEmpty);
    });
  });

  group('own login', () {
    Future<void> openEditor(WidgetTester tester, int i) async {
      await tester.tap(_key('add-edit-${_mac(i)}'));
      await tester.pumpAndSettle();
    }

    testWidgets('the pencil opens the row popover with the login focused', (
      tester,
    ) async {
      await _openNetwork(tester, devices: _board());
      await _openAdd(tester, [1, 2]);
      expect(_key('add-own'), findsNothing);

      await openEditor(tester, 1);

      expect(_key('add-own'), findsOneWidget);
      expect(find.text('Own login'), findsWidgets);
      expect(
        tester.widget<TextField>(_key('add-own-login')).focusNode!.hasFocus,
        isTrue,
      );
      expect(find.text('Use login above'), findsOneWidget);
      expect(find.text('Cancel'), findsWidgets);
      expect(find.text('Use'), findsOneWidget);
      // One filled button at a time: the primary waits for the popover.
      expect(_primaryEnabled(tester), isFalse);
    });

    testWidgets('Enter uses the login and the row shows it over Own login', (
      tester,
    ) async {
      final protocol = FakeProtocolService()
        ..probeResults[_ip(1)] = _answer(1, 'online')
        ..probeResults[_ip(2)] = _answer(2, 'online');
      final h = await _openNetwork(
        tester,
        devices: _board(),
        protocol: protocol,
      );
      await _openAdd(tester, [1, 2]);
      await openEditor(tester, 1);
      await tester.enterText(_key('add-own-login'), 'stage2');
      await tester.enterText(_key('add-own-password'), 'own1');
      await tester.pump();
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      expect(_key('add-own'), findsNothing);
      expect(_cellText(1, 'stage2'), findsOneWidget);
      expect(_cellText(1, 'Own login'), findsOneWidget);
      expect(_cellText(2, 'Login above'), findsOneWidget);
      expect(_primaryEnabled(tester), isTrue);

      await tester.enterText(_key('projector-login'), 'operator');
      await tester.enterText(_key('projector-password'), 'card1');
      await tester.pump();
      await _startAdd(tester);
      await tester.pumpAndSettle();
      expect(h.node(1).login, 'stage2');
      expect(h.node(1).password, 'own1');
      expect(h.node(2).login, 'operator');
    });

    testWidgets('Escape cancels and keeps what the row had', (tester) async {
      await _openNetwork(tester, devices: _board());
      await _openAdd(tester, [1]);
      await openEditor(tester, 1);
      await tester.enterText(_key('add-own-login'), 'stage2');
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      expect(_key('add-own'), findsNothing);
      // Escape closed the popover only.
      expect(_dlg, findsOneWidget);
      expect(_cellText(1, 'Login above'), findsOneWidget);
      expect(_primaryEnabled(tester), isTrue);
    });

    testWidgets('Cancel closes the popover and changes nothing', (
      tester,
    ) async {
      await _openNetwork(tester, devices: _board());
      await _openAdd(tester, [1]);
      await openEditor(tester, 1);
      await tester.enterText(_key('add-own-login'), 'stage2');
      await tester.pump();
      await _press(tester, _key('add-own-cancel'));
      await tester.pumpAndSettle();
      expect(_cellText(1, 'Login above'), findsOneWidget);
    });

    testWidgets('Use login above gives the row back to the login above', (
      tester,
    ) async {
      await _openNetwork(tester, devices: _board());
      await _openAdd(tester, [1]);
      await openEditor(tester, 1);
      await tester.enterText(_key('add-own-login'), 'stage2');
      await tester.enterText(_key('add-own-password'), 'own1');
      await _press(tester, _key('add-own-use'));
      await tester.pumpAndSettle();
      expect(_cellText(1, 'Own login'), findsOneWidget);

      await openEditor(tester, 1);
      // The popover opens on what the row has.
      expect(
        tester.widget<TextField>(_key('add-own-login')).controller!.text,
        'stage2',
      );
      await _press(tester, _key('add-own-revert'));
      await tester.pumpAndSettle();
      expect(_cellText(1, 'Login above'), findsOneWidget);
      expect(_cellText(1, 'Own login'), findsNothing);
    });

    bool focusInside(Finder f) {
      final focus = FocusManager.instance.primaryFocus?.context;
      if (focus == null) return false;
      final inside = f.evaluate().toList();
      var found = false;
      focus.visitAncestorElements((e) {
        if (inside.contains(e)) {
          found = true;
          return false;
        }
        return true;
      });
      return found;
    }

    testWidgets('QA-079 Tab and Shift+Tab stay in the open popover', (
      tester,
    ) async {
      await _openNetwork(
        tester,
        devices: [for (var i = 1; i <= 8; i++) _unit(i)],
      );
      await _openAdd(tester, [for (var i = 1; i <= 8; i++) i]);
      await openEditor(tester, 6);
      expect(focusInside(_key('add-own')), isTrue);

      final seen = <FocusNode?>{};
      for (var n = 0; n < 14; n++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        expect(focusInside(_key('add-own')), isTrue, reason: 'Tab $n');
        seen.add(FocusManager.instance.primaryFocus);
      }
      // Login, Password, its eye, Use login above, Cancel, Use: it cycles.
      expect(seen.length, greaterThanOrEqualTo(6));

      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      for (var n = 0; n < 14; n++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        expect(focusInside(_key('add-own')), isTrue, reason: 'Shift+Tab $n');
      }
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    });

    testWidgets('QA-079 the pencils, the card and the footer are out of '
        'reach while the popover is open', (tester) async {
      await _openNetwork(
        tester,
        devices: [for (var i = 1; i <= 8; i++) _unit(i)],
      );
      await _openAdd(tester, [for (var i = 1; i <= 8; i++) i]);
      await openEditor(tester, 1);
      await tester.enterText(_key('add-own-login'), 'typed1');
      await tester.pump();

      expect(
        find.text('For SCREEN1 only, in place of the login above'),
        findsOneWidget,
      );
      expect(
        tester.widget<TextField>(_key('add-own-login')).controller!.text,
        'typed1',
      );
      expect(focusInside(_key('add-own')), isTrue);
      // None of them is in the focus order.
      for (final key in [
        'add-edit-${_mac(6)}',
        'projector-login',
        'projector-password',
        'add-cancel',
        'add-primary',
      ]) {
        final element = _key(key).evaluate().single;
        var excluded = false;
        element.visitAncestorElements((a) {
          final w = a.widget;
          if (w is ExcludeFocus && w.excluding) excluded = true;
          return !excluded;
        });
        expect(excluded, isTrue, reason: key);
      }

      // The popover no longer covers them, so a click on one is the barrier's:
      // it closes the popover and presses nothing behind it.
      await tester.tap(_key('add-edit-${_mac(6)}'), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(_dlg, findsOneWidget);
      expect(_key('add-own'), findsNothing);
    });

    testWidgets('QA-079 Escape closes the popover and the pencil it came from '
        'has the focus', (tester) async {
      await _openNetwork(tester, devices: [_unit(1), _unit(2)]);
      await _openAdd(tester, [1, 2]);
      await openEditor(tester, 2);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(_key('add-own'), findsNothing);
      expect(_dlg, findsOneWidget);
      expect(
        tester
            .widget<IconButton>(_key('add-edit-${_mac(2)}'))
            .focusNode!
            .hasFocus,
        isTrue,
      );
      // And everything behind is in reach again.
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pumpAndSettle();
      expect(_key('add-own'), findsOneWidget);
    });

    testWidgets('QA-080 Enter held from the popover does not open it again', (
      tester,
    ) async {
      await _openNetwork(tester, devices: [_unit(1), _unit(2)]);
      await _openAdd(tester, [1, 2]);
      await openEditor(tester, 2);
      await tester.enterText(_key('add-own-login'), 'own2');
      await tester.pump();
      // Enter goes down in the field: Use. The key stays down and repeats on
      // the pencil that gets the focus back.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      await tester.pump();
      expect(_key('add-own'), findsNothing);
      var reopened = 0;
      for (var n = 0; n < 20; n++) {
        await tester.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
        await tester.pump(const Duration(milliseconds: 33));
        await tester.pump();
        if (_key('add-own').evaluate().isNotEmpty) reopened++;
      }
      await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(reopened, 0);

      // A new press opens it.
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(_key('add-own'), findsOneWidget);
    });

    for (final theme in [AppTheme.lightTheme, AppTheme.darkTheme]) {
      testWidgets('UI-R-97 the popover shadow comes from the theme, '
          '${theme.brightness.name}', (tester) async {
        await _openNetwork(tester, devices: [_unit(1)], theme: theme);
        await _openAdd(tester, [1]);
        await openEditor(tester, 1);

        final context = tester.element(_key('add-own'));
        final menus = Theme.of(context).menuTheme.style!;
        final popover = tester.widget<Material>(_key('add-own'));
        // The same elevation and shadow colour the app's menus take.
        expect(popover.elevation, menus.elevation!.resolve({}));
        expect(popover.shadowColor, menus.shadowColor!.resolve({}));
        expect(popover.shadowColor, Theme.of(context).colorScheme.shadow);
        // No fixed black of a set alpha.
        expect(
          find.descendant(
            of: _key('add-own'),
            matching: find.byWidgetPredicate(
              (w) =>
                  w is DecoratedBox &&
                  w.decoration is BoxDecoration &&
                  (w.decoration as BoxDecoration).boxShadow != null,
            ),
          ),
          findsNothing,
        );
      });
    }

    // Where the popover sits against its row (QA-077).

    Rect rowRect(WidgetTester tester, int i) =>
        tester.getRect(_key('add-row-${_mac(i)}'));
    Rect popoverRect(WidgetTester tester) => tester.getRect(_key('add-own'));

    /// The popover is between the title bar and the footer of the dialog.
    void expectInBody(WidgetTester tester) {
      final p = popoverRect(tester);
      final title = tester.getRect(_in(find.byType(DialogTitleBar)));
      final footer = tester.getRect(_in(find.byType(DialogFooter)));
      final dlg = tester.getRect(_dlg);
      expect(p.top, greaterThanOrEqualTo(title.bottom));
      expect(p.bottom, lessThanOrEqualTo(footer.top));
      expect(p.left, greaterThanOrEqualTo(dlg.left));
      expect(p.right, lessThanOrEqualTo(dlg.right));
    }

    /// Where the body has no room the popover may lie over the inert title bar
    /// or footer, but never leaves the dialog.
    void expectInDialog(WidgetTester tester) {
      final p = popoverRect(tester);
      final dlg = tester.getRect(_dlg);
      expect(p.top, greaterThanOrEqualTo(dlg.top));
      expect(p.bottom, lessThanOrEqualTo(dlg.bottom));
      expect(p.left, greaterThanOrEqualTo(dlg.left));
      expect(p.right, lessThanOrEqualTo(dlg.right));
    }

    ScrollPosition tablePosition(WidgetTester tester) => tester
        .state<ScrollableState>(
          find.descendant(
            of: _key('add-table'),
            matching: find.byType(Scrollable),
          ),
        )
        .position;

    List<EasyntDevice> units(int n) => [for (var i = 1; i <= n; i++) _unit(i)];

    testWidgets('QA-077 the popover opens below row N and does not cover it', (
      tester,
    ) async {
      await _openNetwork(tester, devices: _board());
      await _openAdd(tester, [1, 2, 3, 4, 5, 6]);
      for (final i in [1, 2, 3, 4, 5]) {
        await tester.tap(_key('add-edit-${_mac(i)}'));
        // The very first frame of the popover is already at its place.
        await tester.pump();
        final row = rowRect(tester, i);
        final p = popoverRect(tester);
        // The popover is 227 high: under row 4 it would pass the footer, so
        // rows 4 and 5 get it over them instead.
        if (i <= 3) {
          expect(p.top, greaterThanOrEqualTo(row.bottom), reason: 'row $i');
        } else {
          expect(p.bottom, lessThanOrEqualTo(row.top), reason: 'row $i');
        }
        expect(p.overlaps(row), isFalse, reason: 'row $i');
        expectInBody(tester);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
      }
    });

    testWidgets('QA-077 the popover opens above the last rows at 800 x 600', (
      tester,
    ) async {
      await _openNetwork(
        tester,
        devices: units(12),
        window: const Size(800, 600),
      );
      await _openAdd(tester, [for (var i = 1; i <= 12; i++) i]);
      final position = tablePosition(tester);
      final list = tester.getRect(
        find.descendant(of: _key('add-table'), matching: find.byType(ListView)),
      );
      var above = 0;
      // The first rows and the last rows: no visible row is ever covered.
      for (final offset in [0.0, position.maxScrollExtent]) {
        position.jumpTo(offset);
        await tester.pumpAndSettle();
        for (var i = 1; i <= 12; i++) {
          if (_key('add-row-${_mac(i)}').evaluate().isEmpty) continue;
          final row = rowRect(tester, i);
          if (row.top < list.top || row.bottom > list.bottom) continue;
          await tester.tap(_key('add-edit-${_mac(i)}'));
          await tester.pumpAndSettle();
          final p = popoverRect(tester);
          final r = rowRect(tester, i);
          expect(p.overlaps(r), isFalse, reason: 'row $i at $offset');
          expectInDialog(tester);
          if (p.bottom <= r.top) above++;
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await tester.pumpAndSettle();
        }
      }
      position.jumpTo(position.maxScrollExtent);
      await tester.pumpAndSettle();
      // The last rows have no room below them.
      expect(above, greaterThan(0));
      final last = rowRect(tester, 12);
      await tester.tap(_key('add-edit-${_mac(12)}'));
      await tester.pumpAndSettle();
      expect(popoverRect(tester).bottom, lessThanOrEqualTo(last.top));
    });

    testWidgets('QA-077 the table does not move when the popover opens', (
      tester,
    ) async {
      await _openNetwork(
        tester,
        devices: units(12),
        window: const Size(800, 600),
      );
      await _openAdd(tester, [for (var i = 1; i <= 12; i++) i]);
      tablePosition(tester).jumpTo(88);
      await tester.pumpAndSettle();

      List<Rect> snapshot() => [
        tester.getRect(_dlg),
        tester.getRect(_key('add-table')),
        tester.getRect(
          find.descendant(of: _key('add-table'), matching: find.text('MAC')),
        ),
        tester.getRect(_key('add-login-card')),
      ];
      final before = snapshot();
      final offset = tablePosition(tester).pixels;

      await tester.tap(_key('add-edit-${_mac(4)}'));
      await tester.pumpAndSettle();
      expect(snapshot(), before);
      expect(tablePosition(tester).pixels, offset);

      // The wheel over the table does nothing while the popover is open.
      final wheel = TestPointer(1, PointerDeviceKind.mouse);
      await tester.sendEventToBinding(
        wheel.hover(tester.getCenter(_key('add-table'))),
      );
      await tester.sendEventToBinding(wheel.scroll(const Offset(0, 120)));
      await tester.pump();
      expect(tablePosition(tester).pixels, offset);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(snapshot(), before);
      expect(tablePosition(tester).pixels, offset);
    });

    testWidgets('QA-077 a row cut at the bottom edge is scrolled into view '
        'before the popover opens', (tester) async {
      await _openNetwork(
        tester,
        devices: units(12),
        window: const Size(800, 600),
      );
      await _openAdd(tester, [for (var i = 1; i <= 12; i++) i]);
      final list = tester.getRect(
        find.descendant(of: _key('add-table'), matching: find.byType(ListView)),
      );
      int? cut;
      for (var i = 1; i <= 12; i++) {
        if (_key('add-row-${_mac(i)}').evaluate().isEmpty) continue;
        final row = rowRect(tester, i);
        if (row.top < list.bottom && row.bottom > list.bottom + 0.5) cut = i;
      }
      expect(cut, isNotNull, reason: 'a row is cut at the bottom edge');

      // A key press or a click on the cut part: the pencil's action.
      tester.widget<IconButton>(_key('add-edit-${_mac(cut!)}')).onPressed!();
      await tester.pumpAndSettle();
      final row = rowRect(tester, cut);
      expect(row.top, greaterThanOrEqualTo(list.top));
      expect(row.bottom, lessThanOrEqualTo(list.bottom));
      expect(popoverRect(tester).overlaps(row), isFalse);
      expectInBody(tester);
    });

    testWidgets('QA-077 the popover follows its row after a window resize', (
      tester,
    ) async {
      await _openNetwork(
        tester,
        devices: units(12),
        window: const Size(1280, 720),
      );
      await _openAdd(tester, [for (var i = 1; i <= 12; i++) i]);
      // Row 4 has no room below it in either window, so it is the popover
      // over it that has to follow the row to its new place.
      await tester.tap(_key('add-edit-${_mac(4)}'));
      await tester.pumpAndSettle();
      final first = popoverRect(tester);
      expect(first.bottom, lessThanOrEqualTo(rowRect(tester, 4).top));
      expectInBody(tester);

      tester.view.physicalSize = const Size(800, 600);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(_key('add-own'), findsOneWidget);
      expect(popoverRect(tester), isNot(first));
      expect(
        popoverRect(tester).bottom,
        lessThanOrEqualTo(rowRect(tester, 4).top),
      );
      expectInBody(tester);

      tester.view.physicalSize = const Size(1280, 720);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(popoverRect(tester), first);
      expectInBody(tester);
    });

    testWidgets('the pencil says what it does', (tester) async {
      await _openNetwork(tester, devices: _board());
      await _openAdd(tester, [1]);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      addTearDown(mouse.removePointer);
      Future<String?> tip() async {
        await mouse.moveTo(Offset.zero);
        await tester.pump(const Duration(milliseconds: 100));
        await mouse.moveTo(tester.getCenter(_key('add-edit-${_mac(1)}')));
        await tester.pump(const Duration(milliseconds: 800));
        return find.text('Use its own login').evaluate().isNotEmpty
            ? 'Use its own login'
            : find.text('Change its own login').evaluate().isNotEmpty
            ? 'Change its own login'
            : null;
      }

      expect(await tip(), 'Use its own login');
      await tester.tap(_key('add-edit-${_mac(1)}'));
      await tester.pumpAndSettle();
      await tester.enterText(_key('add-own-login'), 'stage2');
      await _press(tester, _key('add-own-use'));
      await tester.pumpAndSettle();
      expect(await tip(), 'Change its own login');
    });
  });

  group('table', () {
    Finder header(String text) =>
        find.descendant(of: _key('add-table'), matching: find.text(text));

    testWidgets('QA-082 the third column reads Login before the add and '
        'Result from the moment the checks start, to the outcome', (
      tester,
    ) async {
      final protocol = FakeProtocolService()
        ..holdProbes[_ip(1)] = Completer<void>()
        ..probeResults[_ip(1)] = _answer(1, 'online')
        ..probeResults[_ip(2)] = _answer(2, 'online');
      await _openNetwork(
        tester,
        devices: [_unit(1), _unit(2)],
        protocol: protocol,
      );
      await _openAdd(tester, [1, 2]);
      expect(header('Login'), findsOneWidget);
      expect(header('Result'), findsNothing);

      await _startAdd(tester);
      await tester.pump();
      // One answered, one is held: the cells already show results.
      expect(_cellText(2, 'Online'), findsOneWidget);
      expect(header('Result'), findsOneWidget);
      expect(header('Login'), findsNothing);

      protocol.holdProbes[_ip(1)]!.complete();
      await tester.pumpAndSettle();
      expect(_primaryIsDone(tester), isTrue);
      expect(header('Result'), findsOneWidget);
      expect(header('Login'), findsNothing);
    });

    testWidgets('the header does not move when it changes', (tester) async {
      final protocol = FakeProtocolService()
        ..holdProbes[_ip(1)] = Completer<void>()
        ..probeResults[_ip(1)] = _answer(1, 'online');
      await _openNetwork(tester, devices: [_unit(1)], protocol: protocol);
      await _openAdd(tester, [1]);
      final before = tester.getTopLeft(header('Login'));
      await _startAdd(tester);
      expect(tester.getTopLeft(header('Result')), before);
      protocol.holdProbes[_ip(1)]!.complete();
      await tester.pumpAndSettle();
    });

    /// What the table's scrollbar paints: its thumb, or nothing.
    Finder thumb() => find.descendant(
      of: find.descendant(
        of: _key('add-table'),
        matching: find.byType(AppScrollbar),
      ),
      matching: find.byType(CustomPaint),
    );

    bool thumbPainted(WidgetTester tester) {
      final scrollbar = find.descendant(
        of: _key('add-table'),
        matching: find.byType(AppScrollbar),
      );
      final render = tester.renderObject<RenderCustomPaint>(
        find
            .descendant(of: scrollbar, matching: find.byType(CustomPaint))
            .first,
      );
      final painter = render.foregroundPainter! as ScrollbarPainter;
      final canvas = TestRecordingCanvas();
      painter.paint(canvas, render.size);
      // The thumb is a rect or a rounded rect.
      return canvas.invocations.any(
        (i) =>
            i.invocation.memberName == #drawRect ||
            i.invocation.memberName == #drawRRect,
      );
    }

    for (final window in [const Size(1600, 1000), const Size(800, 600)]) {
      final w = '${window.width.toInt()} x ${window.height.toInt()}';
      testWidgets('UI-R-92 the table shows a thumb while its rows scroll, '
          '$w', (tester) async {
        await _openNetwork(
          tester,
          devices: [for (var i = 1; i <= 20; i++) _unit(i)],
          window: window,
        );
        await _openAdd(tester, [for (var i = 1; i <= 20; i++) i]);
        final bar = tester.widget<AppScrollbar>(
          find.descendant(
            of: _key('add-table'),
            matching: find.byType(AppScrollbar),
          ),
        );
        expect(bar.thumbVisibility, isTrue);
        expect(bar.controller, isNotNull);
        // Nobody has scrolled or hovered, and the thumb is there.
        expect(thumbPainted(tester), isTrue);
        expect(thumb(), findsWidgets);
      });
    }

    testWidgets('the thumb is at full opacity on the first frames after the '
        'dialog opens', (tester) async {
      await _openNetwork(
        tester,
        devices: [for (var i = 1; i <= 20; i++) _unit(i)],
        window: const Size(1600, 1000),
      );
      await tester.tap(_key('network-select-all'));
      await tester.pump();
      await tester.tap(_key('network-add-selected'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 144));
      final bar = find.descendant(
        of: _key('add-table'),
        matching: find.byType(AppScrollbar),
      );
      final thumb = paintedThumb(tester, bar);
      expect(thumb, isNotNull);
      expect(
        argbOf(thumb!.color),
        argbOf(AppScrollbar.thumbColors(AppTheme.darkTheme.colorScheme).idle),
      );
      await tester.pumpAndSettle();
      await tester.pump(_lockOut);
    });

    testWidgets('UI-R-92 the thumb shows at 800 x 600 for the rows below the '
        'fold of the board', (tester) async {
      await _openNetwork(
        tester,
        devices: _board(),
        window: const Size(800, 600),
        inProject: [8],
      );
      await _openAdd(tester, [1, 2, 3, 4, 5, 6, 7, 8]);
      final list = tester.widget<ListView>(
        find.descendant(of: _key('add-table'), matching: find.byType(ListView)),
      );
      // Eight rows of 44 px do not fit the card at this size.
      expect(list.controller!.position.maxScrollExtent, greaterThan(0));
      expect(thumbPainted(tester), isTrue);
    });

    testWidgets('UI-R-92 no thumb when the rows fit', (tester) async {
      await _openNetwork(tester, devices: [_unit(1), _unit(2)]);
      await _openAdd(tester, [1, 2]);
      expect(thumbPainted(tester), isFalse);
    });

    testWidgets('UI-R-92 the scrollbar is the only one on the table', (
      tester,
    ) async {
      await _openNetwork(
        tester,
        devices: [for (var i = 1; i <= 20; i++) _unit(i)],
      );
      await _openAdd(tester, [for (var i = 1; i <= 20; i++) i]);
      // Any scrollbar, Material or the app's: there is exactly one, and it is
      // the app's.
      final anyBar = find.descendant(
        of: _key('add-table'),
        matching: find.byWidgetPredicate((w) => w is RawScrollbar),
      );
      expect(anyBar, findsOneWidget);
      expect(tester.widget(anyBar), isA<AppScrollbar>());
    });
  });

  group('checking', () {
    Future<_H> openTwenty(WidgetTester tester) async {
      final protocol = FakeProtocolService();
      final devices = [for (var i = 1; i <= 20; i++) _unit(i)];
      for (var i = 1; i <= 20; i++) {
        protocol.holdProbes[_ip(i)] = Completer<void>();
        protocol.probeResults[_ip(i)] = _answer(i, 'online');
      }
      final h = await _openNetwork(
        tester,
        devices: devices,
        protocol: protocol,
      );
      await _openAdd(tester, [for (var i = 1; i <= 20; i++) i]);
      return h;
    }

    testWidgets('at most 8 checks are in flight with 20 units', (tester) async {
      final h = await openTwenty(tester);
      await _startAdd(tester);

      expect(h.protocol.probes, hasLength(8));
      expect(h.protocol.maxProbesInFlight, 8);
      expect(_message(tester), 'Checking logins: 0 of 20 done');

      // One ends: the next starts, still 8 at a time.
      h.protocol.holdProbes[_ip(1)]!.complete();
      await tester.pump();
      expect(h.protocol.probes, hasLength(9));
      expect(_message(tester), 'Checking logins: 1 of 20 done');
      expect(h.protocol.maxProbesInFlight, 8);

      await _release(tester, h);
      expect(h.protocol.probes, hasLength(20));
      expect(h.protocol.maxProbesInFlight, 8);
    });

    testWidgets('rows say Waiting, Checking and the result', (tester) async {
      final h = await openTwenty(tester);
      await _startAdd(tester);
      expect(_cellText(1, 'Checking'), findsOneWidget);
      expect(_cellText(8, 'Checking'), findsOneWidget);
      expect(_cellText(9, 'Waiting'), findsOneWidget);
      h.protocol.holdProbes[_ip(1)]!.complete();
      await tester.pump();
      expect(_cellText(1, 'Online'), findsOneWidget);
      expect(_cellText(9, 'Checking'), findsOneWidget);
    });

    testWidgets('Escape, the barrier, the cross and Cancel do nothing', (
      tester,
    ) async {
      final h = await openTwenty(tester);
      await _startAdd(tester);

      // Not pumpAndSettle: the spinners never settle.
      const step = Duration(milliseconds: 300);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump(step);
      expect(_dlg, findsOneWidget);

      await tester.tapAt(const Offset(4, 4));
      await tester.pump(step);
      expect(_dlg, findsOneWidget);

      // The title bar's cross (the card's fields have their own clear ones).
      final cross = find.descendant(
        of: _in(find.byType(DialogTitleBar)),
        matching: find.byType(IconButton),
      );
      await tester.tap(cross, warnIfMissed: false);
      await tester.pump(step);
      expect(_dlg, findsOneWidget);
      expect(tester.widget<IconButton>(cross).onPressed, isNull);

      await tester.tap(_key('add-cancel'), warnIfMissed: false);
      await tester.pump(step);
      expect(_dlg, findsOneWidget);
      expect(tester.widget<TextButton>(_key('add-cancel')).onPressed, isNull);
      expect(_primaryEnabled(tester), isFalse);
      // The pencils are not offered while the checks run.
      expect(_key('add-edit-${_mac(1)}'), findsNothing);
      expect(h.nodes, isEmpty);
    });

    testWidgets('all units are added together, once, after every check', (
      tester,
    ) async {
      final h = await openTwenty(tester);
      await _startAdd(tester);
      for (var i = 1; i <= 19; i++) {
        h.protocol.holdProbes[_ip(i)]!.complete();
        await tester.pump();
      }
      // Nothing is added while one check is still out.
      expect(h.nodes, isEmpty);
      h.protocol.holdProbes[_ip(20)]!.complete();
      await tester.pumpAndSettle();
      expect(h.nodes, hasLength(20));

      // One undo step takes all twenty out: a single addProjectors call.
      h.container.read(workspaceProvider.notifier).undo();
      expect(h.nodes, isEmpty);
    });

    testWidgets('a wrong login is added as Wrong login, no answer as '
        'offline', (tester) async {
      final protocol = FakeProtocolService()
        ..probeResults[_ip(1)] = _answer(1, 'online')
        ..probeResults[_ip(2)] = _answer(2, 'auth_error')
        ..probeResults[_ip(3)] = _answer(3, 'unprotected')
        // What the workspace's own poll finds once the units are in.
        ..pollResults[_ip(1)] = (
          ProbeResult.online,
          telemetry(modelName: 'PT-FAKE1'),
        )
        ..pollResults[_ip(3)] = (
          ProbeResult.unprotected,
          telemetry(modelName: 'PT-FAKE1'),
        );
      final h = await _openNetwork(
        tester,
        devices: [for (var i = 1; i <= 4; i++) _unit(i)],
        protocol: protocol,
      );
      await _openAdd(tester, [1, 2, 3, 4]);
      await tester.enterText(_key('projector-login'), 'operator');
      await tester.enterText(_key('projector-password'), 'card1');
      await tester.pump();
      await _startAdd(tester);
      await tester.pumpAndSettle();

      expect(h.node(1).connectionStatus, ConnectionStatus.connected);
      expect(h.node(2).connectionStatus, ConnectionStatus.unauthorized);
      expect(h.node(3).connectionStatus, ConnectionStatus.unprotected);
      expect(h.node(4).connectionStatus, ConnectionStatus.offline);
      // Named by the model, as Discover names a unit.
      expect(h.node(1).name, 'PT-FAKE1');
      expect(h.node(2).login, 'operator');
      expect(h.node(1).port, 1024);
    });

    testWidgets('an IP that joined the project meanwhile is skipped', (
      tester,
    ) async {
      final h = await openTwenty(tester);
      await _startAdd(tester);
      h.container.read(workspaceProvider.notifier).addProjectors([
        {
          'ip': _ip(3),
          'name': 'PT-FAKE1',
          'port': 1024,
          'login': '',
          'password': '',
          'status': 'online',
        },
      ]);
      await _release(tester, h);
      expect(h.nodes.where((n) => n.ipAddress == _ip(3)), hasLength(1));
      expect(h.nodes, hasLength(20));
      expect(_cellText(3, 'Already in project'), findsOneWidget);
    });
  });

  group('outcome', () {
    Future<_H> finishBoard(WidgetTester tester) async {
      final protocol = FakeProtocolService()
        ..probeResults[_ip(1)] = _answer(1, 'online')
        ..probeResults[_ip(2)] = _answer(2, 'online')
        ..probeResults[_ip(3)] = _answer(3, 'online')
        ..probeResults[_ip(4)] = _answer(4, 'auth_error')
        ..probeResults[_ip(5)] = _answer(5, 'online');
      final h = await _openNetwork(
        tester,
        devices: _board(),
        inProject: [8],
        protocol: protocol,
      );
      await _openAdd(tester, [1, 2, 3, 4, 5, 6, 7, 8]);
      await _startAdd(tester);
      await tester.pumpAndSettle();
      return h;
    }

    testWidgets('the summary and the rows say what happened', (tester) async {
      final h = await finishBoard(tester);

      expect(_key('add-login-card'), findsNothing);
      expect(_key('add-summary'), findsOneWidget);
      expect(_text('6 of 8 added'), findsOneWidget);
      expect(
        _text('1 with a wrong login, 1 offline, 2 skipped'),
        findsOneWidget,
      );
      expect(_text('Result'), findsOneWidget);
      for (var i = 1; i <= 6; i++) {
        expect(_cellText(i, 'Added'), findsOneWidget, reason: '$i');
      }
      expect(_cellText(1, 'Online'), findsOneWidget);
      expect(_cellText(4, 'Wrong login'), findsOneWidget);
      expect(_cellText(6, 'Offline'), findsOneWidget);
      expect(_cellText(7, 'Skipped: configure first'), findsOneWidget);
      expect(_cellText(8, 'Already in project'), findsOneWidget);
      expect(_message(tester), 'Added with the status each login check found');
      expect(_key('add-edit-${_mac(1)}'), findsNothing);
      // Only Done is left.
      expect(_key('add-cancel'), findsNothing);
      expect(_primary, findsOneWidget);
      expect(
        find.descendant(of: _slot, matching: find.text('Done')),
        findsWidgets,
      );
      // Six went in next to the one that was there.
      expect(h.nodes, hasLength(7));
    });

    testWidgets('the event log says how many were added, with no login', (
      tester,
    ) async {
      final errors = <String>[];
      AppLog.debugOnError = (source, error, stack) => errors.add('$error');
      addTearDown(() => AppLog.debugOnError = null);
      final h = await _openNetwork(
        tester,
        devices: _board(),
        inProject: [6],
        protocol: FakeProtocolService()
          ..probeResults[_ip(1)] = _answer(1, 'online'),
      );
      // One to add, one not set up, one that is in the project.
      await _openAdd(tester, [1, 6, 7]);
      await tester.enterText(_key('projector-login'), 'operator');
      await tester.enterText(_key('projector-password'), 'card9pw');
      await tester.pump();
      await _startAdd(tester);
      await tester.pumpAndSettle();

      final log = [
        for (final e in h.container.read(eventLogProvider)) e.message,
      ];
      expect(
        log.where(
          (m) => m == 'Projector Network Setup: 1 of 3 added (2 skipped)',
        ),
        hasLength(1),
      );
      for (final m in [...log, ...errors]) {
        expect(m, isNot(contains('card9pw')));
        expect(m, isNot(contains('operator')));
      }
    });

    testWidgets('a key held from Add to project cannot press Done', (
      tester,
    ) async {
      final protocol = FakeProtocolService()
        ..probeResults[_ip(1)] = _answer(1, 'online');
      final h = await _openNetwork(
        tester,
        devices: _board(),
        protocol: protocol,
      );
      await _openAdd(tester, [1]);
      tester.widget<FilledButton>(_primary).focusNode!.requestFocus();
      await tester.pump();

      await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      for (var i = 0; i < 30; i++) {
        await tester.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
        await tester.pump(const Duration(milliseconds: 33));
      }
      // The add has ended and Done has the focus; the key is still down.
      expect(
        find.descendant(of: _primary, matching: find.text('Done')),
        findsOneWidget,
      );
      expect(tester.widget<FilledButton>(_primary).focusNode!.hasFocus, isTrue);
      for (var i = 0; i < 20; i++) {
        await tester.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
        await tester.pump(const Duration(milliseconds: 33));
      }
      await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(_dlg, findsOneWidget);
      expect(h.nodes, hasLength(1));

      // A new press closes it.
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(_dlg, findsNothing);
    });

    testWidgets('Done closes and the added units leave the selection', (
      tester,
    ) async {
      final h = await finishBoard(tester);
      expect(h.nodes, isNotEmpty);
      await tester.tap(_primary);
      await tester.pumpAndSettle();

      expect(_dlg, findsNothing);
      expect(_key('network-setup-dialog'), findsOneWidget);
      for (var i = 1; i <= 6; i++) {
        expect(
          tester.widget<Checkbox>(_checkbox(_mac(i))).value,
          isFalse,
          reason: '$i',
        );
      }
      // The skipped ones stay ticked.
      expect(tester.widget<Checkbox>(_checkbox(_mac(7))).value, isTrue);
      // Ticking an added unit again finds nothing to add (it is in the
      // project now, and the skipped unit is not set up).
      await _tick(tester, [1]);
      expect(
        tester.widget<FilledButton>(_key('network-add-selected')).onPressed,
        isNull,
      );
    });

    testWidgets('the card login is remembered only when a unit used it', (
      tester,
    ) async {
      final protocol = FakeProtocolService()
        ..probeResults[_ip(1)] = _answer(1, 'online')
        ..probeResults[_ip(2)] = _answer(2, 'online');
      final h = await _openNetwork(
        tester,
        devices: _board(),
        protocol: protocol,
        lastUsedLogin: 'crew',
      );
      // Unit 1 has its own login, so the card is not used.
      await _openAdd(tester, [1]);
      await tester.tap(_key('add-edit-${_mac(1)}'));
      await tester.pumpAndSettle();
      await tester.enterText(_key('add-own-login'), 'stage2');
      await _press(tester, _key('add-own-use'));
      await tester.pumpAndSettle();
      await tester.enterText(_key('projector-login'), 'unused');
      await tester.pump();
      await _startAdd(tester);
      await tester.pumpAndSettle();
      expect(h.container.read(appSettingsProvider).lastProjectorLogin, 'crew');
      await tester.tap(_primary);
      await tester.pumpAndSettle();

      // Unit 2 takes the card: it is remembered.
      await _tick(tester, [2]);
      await tester.tap(_key('network-add-selected'));
      await tester.pumpAndSettle();
      await tester.enterText(_key('projector-login'), 'operator');
      await tester.enterText(_key('projector-password'), 'card1');
      await tester.pump();
      await _startAdd(tester);
      await tester.pumpAndSettle();
      final s = h.container.read(appSettingsProvider);
      expect(s.lastProjectorLogin, 'operator');
      expect(s.lastProjectorPassword, 'card1');
    });
  });
}
