import 'dart:async';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/services/easynt_service.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/easynt_device.dart';
import 'package:projector_grid/features/workspace/domain/easynt_configure_rules.dart'
    show kEasyntNotSeenMessage;
import 'package:projector_grid/features/workspace/domain/easynt_network_rules.dart';
import 'package:projector_grid/features/workspace/domain/easynt_packets.dart';
import 'package:projector_grid/features/workspace/domain/log_event.dart';
import 'package:projector_grid/features/workspace/domain/projector_node.dart';
import 'package:projector_grid/features/workspace/presentation/providers/easynt_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/event_log_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/app_switch.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/dialog_parts.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/custom_tooltip.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/dialog_title_bar.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/network_setup/easynt_configure_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/network_setup/field_message_popover.dart';

import '../helpers/app_fonts.dart';
import '../helpers/easynt_fake_device.dart';
import '../helpers/fake_easynt_service.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/focus_clear_probe.dart';
import '../helpers/focus_ring_probe.dart';
import '../helpers/provider_harness.dart' show node;
import '../helpers/test_config_dir.dart';

const _iface = '192.168.0.5';

/// Typed into the fields: odd enough that nothing else contains them.
const _login = 'zq7login';
const _password = 'zq7secret';
const _currentLogin = 'zq7current';
const _currentPassword = 'zq7oldpass';

/// A fake whose SET can be held back or made to throw.
class _ScriptedService extends FakeEasyntService {
  _ScriptedService({
    super.devices,
    super.setResult,
    super.holdOpen,
    this.gate,
    this.error,
  });

  /// The SET answers only once this completes.
  Completer<void>? gate;

  /// Thrown by the next SET instead of answering.
  Object? error;

  /// Discovery rounds before this one (1-based) hear nothing.
  int foundFromRound = 1;

  @override
  Stream<EasyntDevice> discover({
    required String interfaceAddress,
    Duration wait = kEasyntDiscoveryWait,
  }) {
    if (discoverAddresses.length + 1 < foundFromRound) {
      discoverAddresses.add(interfaceAddress);
      return const Stream<EasyntDevice>.empty();
    }
    return super.discover(interfaceAddress: interfaceAddress, wait: wait);
  }

  @override
  Future<EasyntSetAttempt> set({
    required String interfaceAddress,
    required String mac,
    EasyntAccount? currentAccount,
    EasyntAccount? newAccount,
    String? newName,
    String? newIp,
    String? newSubnet,
    String? newGateway,
    String? newDns1,
    String? newDns2,
    bool? dhcp,
    Duration findWait = kEasyntFindWait,
    Duration ackWait = kEasyntAckWait,
  }) async {
    final result = await super.set(
      interfaceAddress: interfaceAddress,
      mac: mac,
      currentAccount: currentAccount,
      newAccount: newAccount,
      newName: newName,
      newIp: newIp,
      newSubnet: newSubnet,
      newGateway: newGateway,
      newDns1: newDns1,
      newDns2: newDns2,
      dhcp: dhcp,
    );
    await gate?.future;
    final thrown = error;
    if (thrown != null) throw thrown;
    return result;
  }
}

/// A unit that keeps answering discovery from its old state for [staleFor]
/// after the SET, each answer 50 ms after the probe: what the dialog's check
/// has to wait out ("the unit may answer from its old address for a moment").
class _StaleThenMoved extends FakeEasyntService {
  _StaleThenMoved({
    required this.now,
    required this.before,
    required this.after,
    this.staleFor = const Duration(seconds: 2),
  });

  static const rtt = Duration(milliseconds: 50);

  final DateTime Function() now;
  final EasyntDevice before;
  final EasyntDevice after;
  final Duration staleFor;
  DateTime? sentAt;

  @override
  Future<EasyntSetAttempt> set({
    required String interfaceAddress,
    required String mac,
    EasyntAccount? currentAccount,
    EasyntAccount? newAccount,
    String? newName,
    String? newIp,
    String? newSubnet,
    String? newGateway,
    String? newDns1,
    String? newDns2,
    bool? dhcp,
    Duration findWait = kEasyntFindWait,
    Duration ackWait = kEasyntAckWait,
  }) {
    sentAt = now();
    return super.set(
      interfaceAddress: interfaceAddress,
      mac: mac,
      currentAccount: currentAccount,
      newAccount: newAccount,
      newName: newName,
      newIp: newIp,
      newSubnet: newSubnet,
      newGateway: newGateway,
      newDns1: newDns1,
      newDns2: newDns2,
      dhcp: dhcp,
    );
  }

  @override
  Stream<EasyntDevice> discover({
    required String interfaceAddress,
    Duration wait = kEasyntDiscoveryWait,
  }) async* {
    discoverAddresses.add(interfaceAddress);
    await Future<void>.delayed(rtt);
    final sent = sentAt;
    yield sent == null || now().difference(sent) < staleFor ? before : after;
  }
}

/// A service whose discovery throws, as a socket that cannot be opened does:
/// the SET went through, the check cannot run.
class _ThrowingDiscover extends FakeEasyntService {
  _ThrowingDiscover(this.error);

  final Object error;

  @override
  Stream<EasyntDevice> discover({
    required String interfaceAddress,
    Duration wait = kEasyntDiscoveryWait,
  }) => throw error;
}

EasyntSetAttempt _attempt(EasyntSetStatus status, {String? code}) =>
    EasyntSetAttempt(status: status, code: code);

EasyntDevice _notSetUp() => easyntFakeDevice();

EasyntDevice _setUp() => easyntFakeDevice(status: EasyntAccountStatus.setUp);

/// What the dialog popped with, and whether it popped.
class _Popped {
  var done = false;
  EasyntConfigureResult? result;
}

Future<_Popped> _open(
  WidgetTester tester,
  FakeEasyntService fake,
  EasyntDevice device, {
  ThemeData? theme,
  Size window = const Size(1600, 1000),
  List<EasyntDevice> found = const [],
  List<ProjectorNode> cards = const [],
}) async {
  tester.view.physicalSize = window;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final popped = _Popped();
  await tester.pumpWidget(const SizedBox());
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        easyntServiceProvider.overrideWithValue(fake),
        // A card that moves is checked on its new address: faked, so no
        // socket is opened.
        protocolServiceProvider.overrideWithValue(FakeProtocolService()),
      ],
      child: MaterialApp(
        theme: theme ?? AppTheme.darkTheme,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                popped.result = await EasyntConfigureDialog.show(
                  context,
                  device: device,
                  interfaceAddress: _iface,
                  foundUnits: found,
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
Finder get _submit => _key('configure-submit');
Finder get _dialog => _key('easynt-configure-dialog');

bool _canSubmit(WidgetTester tester) =>
    tester.widget<FilledButton>(_submit).onPressed != null;

Future<void> _type(WidgetTester tester, String key, String text) async {
  await tester.enterText(_key(key), text);
  await tester.pump();
}

Future<void> _fillNewAccount(WidgetTester tester) async {
  await _type(tester, 'configure-login', _login);
  await _type(tester, 'configure-password', _password);
}

Future<void> _fillCurrentAccount(WidgetTester tester) async {
  await _type(tester, 'configure-current-login', _currentLogin);
  await _type(tester, 'configure-current-password', _currentPassword);
}

/// Presses Configure once. The wait first lets the double-click guard of an
/// earlier press run out, so a deliberate retry is a retry.
Future<void> _press(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 400));
  await tester.tap(_submit);
  await tester.pumpAndSettle();
}

/// Presses Close once the result has been up longer than the double-click
/// interval: Close ignores a press before that, as the second click of a
/// double click on Configure would land on it.
Future<void> _tapClose(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 600));
  await tester.tap(_key('configure-close'));
  await tester.pumpAndSettle();
}

/// The label on the Configure button. The widest label sits invisibly under
/// it (see StableSize), so only the real button's own text counts.
String _submitLabel(WidgetTester tester) => tester
    .widget<Text>(find.descendant(of: _submit, matching: find.byType(Text)))
    .data!;

String _footerMessage(WidgetTester tester) => tester
    .widget<Text>(
      find.descendant(
        of: _key('configure-message'),
        matching: find.byType(Text),
      ),
    )
    .data!;

ProviderContainer _container(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(Scaffold)));

void main() {
  useTempConfigDir();

  setUpAll(loadAppFonts);

  group('layout', () {
    testWidgets('a unit that is not set up', (tester) async {
      await _open(tester, FakeEasyntService(), _notSetUp());

      expect(find.text('Configure projector'), findsOneWidget);
      expect(find.text('PT-FAKE1'), findsOneWidget);
      expect(find.text('192.168.0.250  B8:20:8E:00:00:F2'), findsOneWidget);
      expect(find.text('Not set up'), findsOneWidget);
      expect(
        find.text(
          'This projector has no account after a reset. Set a login and '
          'password so network control is protected.',
        ),
        findsOneWidget,
      );
      expect(find.text('New name'), findsOneWidget);
      expect(find.text('New login'), findsOneWidget);
      expect(find.text('New password'), findsOneWidget);
      expect(
        find.text(
          'The projector will require this login for NTCONTROL '
          'afterwards.',
        ),
        findsOneWidget,
      );
      expect(find.text('Current login'), findsNothing);
      expect(_key('configure-current-login'), findsNothing);
      expect(_footerMessage(tester), 'Sent to the projector over the network');
      expect(_key('configure-cancel'), findsOneWidget);
      expect(find.text('Configure'), findsOneWidget);

      // The name starts as the unit's own.
      expect(
        tester.widget<TextField>(_key('configure-name')).controller!.text,
        'FAKE01',
      );
    });

    testWidgets('a unit that is set up', (tester) async {
      await _open(tester, FakeEasyntService(), _setUp());

      expect(find.text('Set up'), findsOneWidget);
      expect(find.text('Not set up'), findsNothing);
      expect(find.textContaining('no account after a reset'), findsNothing);
      expect(find.text('Current login'), findsOneWidget);
      expect(find.text('The login this projector uses now'), findsOneWidget);
      expect(find.text('Optional'), findsNothing);
      expect(_key('configure-current-login'), findsOneWidget);
      expect(_key('configure-current-password'), findsOneWidget);
      expect(_footerMessage(tester), 'Current login authenticates the change');
    });

    testWidgets('Network settings is there, off, and closed', (tester) async {
      await _open(tester, FakeEasyntService(), _notSetUp());

      expect(find.text('Network settings'), findsOneWidget);
      expect(find.text('IP address, subnet, gateway, DNS'), findsOneWidget);
      final sw = tester.widget<Switch>(_key('configure-network-switch'));
      expect(sw.value, isFalse);
      expect(sw.onChanged, isNotNull);
      expect(_key('configure-net-ip'), findsNothing);
      expect(find.text('Use DHCP'), findsNothing);
    });

    testWidgets(
      'the network switch wears the focus ring on Tab, none on click',
      (tester) async {
        FocusManager.instance.highlightStrategy =
            FocusHighlightStrategy.alwaysTraditional;
        addTearDown(
          () => FocusManager.instance.highlightStrategy =
              FocusHighlightStrategy.automatic,
        );
        await _open(tester, FakeEasyntService(), _notSetUp());
        final target = find.ancestor(
          of: _key('configure-network-switch'),
          matching: find.byType(AppSwitch),
        );
        var guard = 0;
        while (!hasFocusInside(tester, target) && guard++ < 30) {
          await tester.sendKeyEvent(LogicalKeyboardKey.tab);
          await tester.pump();
        }
        expect(hasFocusInside(tester, target), isTrue);
        expect(shownFocusRing(tester, target), isNotNull);

        await tester.tap(target, kind: PointerDeviceKind.mouse);
        await tester.pump();
        expect(shownFocusRing(tester, target), isNull);
      },
    );

    testWidgets('Tab onto the network switch scrolls it clear of the fade at '
        '800 x 600', (tester) async {
      await _open(
        tester,
        FakeEasyntService(),
        _notSetUp(),
        window: const Size(800, 600),
      );
      final target = find.ancestor(
        of: _key('configure-network-switch'),
        matching: find.byType(AppSwitch),
      );
      expect(await tabTo(tester, target), isTrue);
      expectClearOfBottomFade(
        tester,
        switchRing(tester, target),
        inside: find.byType(DialogScrollBody).first,
      );
    });

    testWidgets('both themes build both kinds of unit at 800 x 600', (
      tester,
    ) async {
      for (final theme in [AppTheme.darkTheme, AppTheme.lightTheme]) {
        for (final device in [_notSetUp(), _setUp()]) {
          await _open(
            tester,
            FakeEasyntService(),
            device,
            theme: theme,
            window: const Size(800, 600),
          );
          expect(tester.takeException(), isNull);
          expect(tester.getSize(_dialog).height, lessThanOrEqualTo(600));
          await tester.pumpWidget(const SizedBox());
        }
      }
    });
  });

  group('validation', () {
    testWidgets('Configure waits for a login and a password', (tester) async {
      await _open(tester, FakeEasyntService(), _notSetUp());
      expect(_canSubmit(tester), isFalse);

      await _type(tester, 'configure-login', _login);
      expect(_canSubmit(tester), isFalse);

      await _type(tester, 'configure-password', _password);
      expect(_canSubmit(tester), isTrue);

      await _type(tester, 'configure-login', '');
      expect(_canSubmit(tester), isFalse);
    });

    testWidgets('a message shows only after the field was edited', (
      tester,
    ) async {
      await _open(tester, FakeEasyntService(), _notSetUp());
      expect(find.text('Enter a login'), findsNothing);
      expect(find.text('Up to 8 characters'), findsNothing);

      await _type(tester, 'configure-name', 'TOOLONGNAME');
      expect(find.text('Up to 8 characters'), findsOneWidget);
      expect(_canSubmit(tester), isFalse);

      await _type(tester, 'configure-login', 'a');
      await _type(tester, 'configure-login', '');
      expect(find.text('Enter a login'), findsOneWidget);
    });

    testWidgets('Enter with a bad value shows every message, sends nothing', (
      tester,
    ) async {
      final fake = FakeEasyntService();
      await _open(tester, fake, _notSetUp());

      await tester.tap(_key('configure-login'));
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();

      expect(find.text('Enter a login'), findsOneWidget);
      expect(fake.setCalls, isEmpty);
    });

    testWidgets('a set-up unit needs its current login', (tester) async {
      await _open(tester, FakeEasyntService(), _setUp());
      await _type(tester, 'configure-name', 'STAGE');
      expect(_canSubmit(tester), isFalse);

      await _type(tester, 'configure-current-login', _currentLogin);
      expect(_canSubmit(tester), isTrue);
    });

    testWidgets('a set-up unit with nothing to change cannot be sent', (
      tester,
    ) async {
      await _open(tester, FakeEasyntService(), _setUp());
      await _fillCurrentAccount(tester);
      expect(_canSubmit(tester), isFalse);

      await _type(tester, 'configure-name', 'STAGE');
      expect(_canSubmit(tester), isTrue);
      await _type(tester, 'configure-name', 'FAKE01');
      expect(_canSubmit(tester), isFalse);

      await _fillNewAccount(tester);
      expect(_canSubmit(tester), isTrue);
    });

    testWidgets('a new account on a set-up unit is both fields or none', (
      tester,
    ) async {
      await _open(tester, FakeEasyntService(), _setUp());
      await _fillCurrentAccount(tester);
      await _type(tester, 'configure-name', 'STAGE');

      await _type(tester, 'configure-login', _login);
      expect(_canSubmit(tester), isFalse);
      // Not yet visited, so no message for it (UI-R-56).
      expect(find.text('Enter a password'), findsNothing);

      await _type(tester, 'configure-password', _password);
      expect(_canSubmit(tester), isTrue);
    });
  });

  group('configure', () {
    testWidgets('nothing is sent on open or while typing', (tester) async {
      final fake = FakeEasyntService();
      await _open(tester, fake, _notSetUp());
      await _fillNewAccount(tester);
      await _type(tester, 'configure-name', 'STAGE');
      expect(fake.setCalls, isEmpty);
      expect(fake.discoverAddresses, isEmpty);
    });

    testWidgets('a not-set-up unit: one SET with the new account only', (
      tester,
    ) async {
      final fake = FakeEasyntService(devices: [_setUp()]);
      await _open(tester, fake, _notSetUp());
      await _fillNewAccount(tester);
      await _press(tester);

      expect(fake.setCalls, hasLength(1));
      final call = fake.setCalls.single;
      expect(call.interfaceAddress, _iface);
      expect(call.mac, 'B8208E0000F2');
      expect(call.currentAccount, isNull);
      expect(call.newName, isNull);
      expect(call.newAccount!.id, _login);
      expect(call.newAccount!.password, _password);
    });

    testWidgets('a changed name is sent with it', (tester) async {
      final fake = FakeEasyntService(devices: [_setUp()]);
      await _open(tester, fake, _notSetUp());
      await _type(tester, 'configure-name', 'STAGE-L');
      await _fillNewAccount(tester);
      await _press(tester);

      expect(fake.setCalls.single.newName, 'STAGE-L');
    });

    testWidgets('a set-up unit renamed only: no new account', (tester) async {
      final fake = FakeEasyntService(
        devices: [easyntFakeDevice(name: 'STAGE')],
      );
      await _open(tester, fake, _setUp());
      await _fillCurrentAccount(tester);
      await _type(tester, 'configure-name', 'STAGE');
      await _press(tester);

      final call = fake.setCalls.single;
      expect(call.newAccount, isNull);
      expect(call.newName, 'STAGE');
      expect(call.currentAccount!.id, _currentLogin);
      expect(call.currentAccount!.password, _currentPassword);
    });

    testWidgets('a set-up unit with a new account sends both accounts', (
      tester,
    ) async {
      final fake = FakeEasyntService(devices: [_setUp()]);
      await _open(tester, fake, _setUp());
      await _fillCurrentAccount(tester);
      await _fillNewAccount(tester);
      await _press(tester);

      final call = fake.setCalls.single;
      expect(call.newName, isNull);
      expect(call.newAccount!.id, _login);
      expect(call.currentAccount!.id, _currentLogin);
    });

    testWidgets('Enter in a field sends once when the values are valid', (
      tester,
    ) async {
      final fake = FakeEasyntService(devices: [_setUp()]);
      await _open(tester, fake, _notSetUp());
      await _fillNewAccount(tester);

      await tester.tap(_key('configure-password'));
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      expect(fake.setCalls, hasLength(1));
    });

    testWidgets('a double click sends one SET', (tester) async {
      final fake = _ScriptedService(
        devices: [_setUp()],
        gate: Completer<void>(),
      );
      await _open(tester, fake, _notSetUp());
      await _fillNewAccount(tester);

      await tester.tap(_submit);
      await tester.tap(_submit);
      await tester.pump();
      await tester.tap(_submit, warnIfMissed: false);
      await tester.pump();

      expect(fake.setCalls, hasLength(1));
      fake.gate!.complete();
      await tester.pumpAndSettle();
      expect(fake.setCalls, hasLength(1));
    });

    testWidgets('while the SET is out: the button says Configuring, fields '
        'are read only and nothing closes the dialog', (tester) async {
      final fake = _ScriptedService(
        devices: [_setUp()],
        gate: Completer<void>(),
      );
      final popped = await _open(tester, fake, _notSetUp());
      await _fillNewAccount(tester);
      final idleSubmit = tester.getRect(_submit);
      await tester.tap(_submit);
      await tester.pump();

      expect(_submitLabel(tester), 'Configuring');
      expect(find.text('Configure'), findsNothing);
      expect(_canSubmit(tester), isFalse);
      expect(tester.getRect(_submit), idleSubmit);
      expect(tester.widget<TextField>(_key('configure-name')).readOnly, isTrue);
      expect(
        tester.widget<TextField>(_key('configure-login')).readOnly,
        isTrue,
      );
      expect(
        tester.widget<TextButton>(_key('configure-cancel')).onPressed,
        isNull,
      );

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(_dialog, findsOneWidget);
      await tester.tap(find.byTooltip('Close'), warnIfMissed: false);
      await tester.pump();
      expect(_dialog, findsOneWidget);
      await tester.tapAt(const Offset(4, 4));
      await tester.pump();
      expect(_dialog, findsOneWidget);
      expect(popped.done, isFalse);

      fake.gate!.complete();
      await tester.pumpAndSettle();
    });
  });

  group('outcome', () {
    Future<_ScriptedService> fail(
      WidgetTester tester,
      EasyntSetAttempt attempt, {
      EasyntDevice? device,
      bool newAccount = true,
    }) async {
      final fake = _ScriptedService(setResult: attempt);
      final unit = device ?? _notSetUp();
      await _open(tester, fake, unit);
      if (unit.accountStatus == EasyntAccountStatus.setUp) {
        await _fillCurrentAccount(tester);
      }
      if (newAccount) {
        await _fillNewAccount(tester);
      } else {
        await _type(tester, 'configure-name', 'STAGE');
      }
      await _press(tester);
      return fake;
    }

    testWidgets('rejected, not set up', (tester) async {
      await fail(tester, _attempt(EasyntSetStatus.rejected, code: '3'));
      expect(_footerMessage(tester), 'The projector refused the change.');
    });

    testWidgets('rejected, set up, name only', (tester) async {
      await fail(
        tester,
        _attempt(EasyntSetStatus.rejected, code: '3'),
        device: _setUp(),
        newAccount: false,
      );
      expect(
        _footerMessage(tester),
        'The projector refused the change. Check the current login.',
      );
    });

    testWidgets('rejected, set up, new account', (tester) async {
      await fail(
        tester,
        _attempt(EasyntSetStatus.rejected, code: '3'),
        device: _setUp(),
      );
      expect(
        _footerMessage(tester),
        'Account change not supported by this projector.',
      );
    });

    testWidgets('an unknown code', (tester) async {
      await fail(tester, _attempt(EasyntSetStatus.unknownCode, code: '7'));
      expect(
        _footerMessage(tester),
        'The projector answered with error code 7.',
      );
    });

    testWidgets('no acknowledgement', (tester) async {
      await fail(tester, _attempt(EasyntSetStatus.noAck));
      expect(
        _footerMessage(tester),
        'No answer from the projector. It may have applied the change: scan '
        'again to check.',
      );
    });

    testWidgets('unit not found', (tester) async {
      await fail(tester, _attempt(EasyntSetStatus.notFound));
      expect(
        _footerMessage(tester),
        'The projector did not answer, so nothing was sent.',
      );
    });

    testWidgets('a thrown error shows its message, in the error colour', (
      tester,
    ) async {
      final fake = _ScriptedService(
        error: const SocketException('Datagram was not sent'),
      );
      await _open(tester, fake, _notSetUp());
      await _fillNewAccount(tester);
      await _press(tester);

      expect(_footerMessage(tester), 'Could not send: Datagram was not sent');
      final text = tester.widget<Text>(
        find.descendant(
          of: _key('configure-message'),
          matching: find.byType(Text),
        ),
      );
      expect(
        text.style!.color,
        Theme.of(tester.element(_dialog)).colorScheme.error,
      );
    });

    testWidgets('after a failure the fields and Configure work again', (
      tester,
    ) async {
      final fake = _ScriptedService(setResult: _attempt(EasyntSetStatus.noAck));
      await _open(tester, fake, _notSetUp());
      await _fillNewAccount(tester);
      await _press(tester);

      expect(
        tester.widget<TextField>(_key('configure-login')).readOnly,
        isFalse,
      );
      expect(_canSubmit(tester), isTrue);
      expect(find.text('Configure'), findsOneWidget);

      await _press(tester);
      expect(fake.setCalls, hasLength(2));
    });

    testWidgets('Cancel after a failure closes with no result', (tester) async {
      final popped = await _open(
        tester,
        _ScriptedService(setResult: _attempt(EasyntSetStatus.rejected)),
        _notSetUp(),
      );
      await _fillNewAccount(tester);
      await _press(tester);
      await tester.tap(_key('configure-cancel'));
      await tester.pumpAndSettle();

      expect(popped.done, isTrue);
      expect(popped.result, isNull);
    });
  });

  group('verification', () {
    testWidgets('a reply with the same MAC closes the dialog with the fresh '
        'device', (tester) async {
      final fresh = easyntFakeDevice(
        mac: 'b8208e0000f2',
        name: 'STAGE',
        status: EasyntAccountStatus.setUp,
      );
      final fake = FakeEasyntService(devices: [fresh]);
      final popped = await _open(tester, fake, _notSetUp());
      await _type(tester, 'configure-name', 'STAGE');
      await _fillNewAccount(tester);
      await _press(tester);

      expect(popped.done, isTrue);
      expect(popped.result!.device, same(fresh));
      expect(fake.discoverAddresses, [_iface]);
    });

    testWidgets('other units answering do not count', (tester) async {
      final fake = FakeEasyntService(
        devices: [easyntFakeDevice(mac: 'B8208E0000F9')],
      );
      final popped = await _open(tester, fake, _notSetUp());
      await _fillNewAccount(tester);
      await _press(tester);

      // Four rounds, none of them the unit.
      expect(fake.discoverAddresses, hasLength(4));
      expect(popped.done, isFalse);
    });

    testWidgets('a unit that answers in a later round is found there', (
      tester,
    ) async {
      final fresh = easyntFakeDevice(
        name: 'STAGE',
        status: EasyntAccountStatus.setUp,
      );
      final fake = _ScriptedService(devices: [fresh])..foundFromRound = 3;
      final popped = await _open(tester, fake, _notSetUp());
      await _type(tester, 'configure-name', 'STAGE');
      await _fillNewAccount(tester);
      await _press(tester);

      expect(popped.done, isTrue);
      expect(popped.result!.device, same(fresh));
      // Two rounds without it, the third finds it and stops.
      expect(fake.discoverAddresses, hasLength(3));
    });

    testWidgets('no reply in four rounds: the message and only Close', (
      tester,
    ) async {
      final fake = FakeEasyntService(devices: []);
      final popped = await _open(tester, fake, _notSetUp());
      await _fillNewAccount(tester);
      await _press(tester);

      expect(fake.discoverAddresses, hasLength(4));
      expect(
        _footerMessage(tester),
        'Applied, but the projector has not answered a scan yet. '
        'Scan again in a few seconds.',
      );
      expect(_submit, findsNothing);
      expect(_key('configure-cancel'), findsNothing);
      expect(_key('configure-close'), findsOneWidget);
      expect(popped.done, isFalse);

      await _tapClose(tester);
      await tester.pumpAndSettle();
      expect(popped.done, isTrue);
      expect(popped.result!.device, isNull);
      expect(popped.result!.rescan, isTrue);
    });

    testWidgets('a unit still not set up after an account write', (
      tester,
    ) async {
      final fresh = easyntFakeDevice();
      final fake = FakeEasyntService(devices: [fresh]);
      final popped = await _open(tester, fake, _notSetUp());
      await _fillNewAccount(tester);
      await _press(tester);

      expect(
        _footerMessage(tester),
        'The projector answered OK but still reports no account.',
      );
      expect(_key('configure-close'), findsOneWidget);
      expect(popped.done, isFalse);

      await _tapClose(tester);
      await tester.pumpAndSettle();
      expect(popped.result!.device, same(fresh));
    });

    testWidgets('a unit that still has its old name', (tester) async {
      final fake = FakeEasyntService(
        devices: [easyntFakeDevice(status: EasyntAccountStatus.setUp)],
      );
      await _open(tester, fake, _notSetUp());
      await _type(tester, 'configure-name', 'STAGE');
      await _fillNewAccount(tester);
      await _press(tester);

      expect(
        _footerMessage(tester),
        'The projector answered OK but still reports the name FAKE01.',
      );
    });

    testWidgets('Close while checking stops the scan and asks for a rescan', (
      tester,
    ) async {
      final fake = FakeEasyntService(devices: [], holdOpen: true);
      final popped = await _open(tester, fake, _notSetUp());
      await _fillNewAccount(tester);
      await tester.tap(_submit);
      await tester.pump();
      await tester.pump();
      await tester.pump();

      expect(_footerMessage(tester), 'Applied. Checking the projector');
      expect(_submitLabel(tester), 'Configuring');
      expect(
        tester.widget<TextField>(_key('configure-login')).readOnly,
        isTrue,
      );

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      expect(popped.done, isTrue);
      expect(popped.result!.rescan, isTrue);
      expect(fake.discoverCancelCount, 1);
    });
  });

  group('event log', () {
    testWidgets('one entry per outcome and no login or password in the log', (
      tester,
    ) async {
      final fake = _ScriptedService(setResult: _attempt(EasyntSetStatus.noAck));
      await _open(tester, fake, _setUp());
      await _fillCurrentAccount(tester);
      await _fillNewAccount(tester);
      await _type(tester, 'configure-name', 'STAGE');
      await _press(tester);

      // A second try that is refused.
      fake.setResult = _attempt(EasyntSetStatus.rejected, code: '3');
      await _press(tester);

      // And one that throws.
      fake.error = ArgumentError('needs a login');
      await _press(tester);

      final events = _container(tester).read(eventLogProvider);
      expect(events, hasLength(3));
      for (final e in events) {
        final text = [
          e.message,
          e.projectorIp,
          e.projectorName,
          e.command,
          e.groupDetail,
        ].join('\n');
        for (final secret in [
          _login,
          _password,
          _currentLogin,
          _currentPassword,
        ]) {
          expect(text, isNot(contains(secret)));
        }
        expect(e.message, contains('PT-FAKE1'));
        expect(e.message, contains('192.168.0.250'));
        expect(e.message, contains('B8:20:8E:00:00:F2'));
        expect(e.message, contains('rename FAKE01 -> STAGE'));
        expect(e.message, contains('account changed'));
        expect(e.projectorIp, '192.168.0.250');
      }
      // Newest first: the throw, the refusal, then the unanswered one.
      expect(events.map((e) => e.severity), [
        LogSeverity.error,
        LogSeverity.error,
        LogSeverity.warning,
      ]);
    });

    testWidgets('an applied SET is logged as a success', (tester) async {
      final fake = FakeEasyntService(devices: [_setUp()]);
      await _open(tester, fake, _notSetUp());
      await _fillNewAccount(tester);
      await _press(tester);

      final events = _container(tester).read(eventLogProvider);
      expect(events, hasLength(1));
      expect(events.single.severity, LogSeverity.success);
      expect(events.single.message, contains('account set'));
      expect(events.single.message, endsWith('applied'));
      expect(events.single.message, isNot(contains(_login)));
      expect(events.single.message, isNot(contains(_password)));
    });
  });

  group('stable size', () {
    testWidgets('the dialog keeps its height through every state', (
      tester,
    ) async {
      for (final device in [_notSetUp(), _setUp()]) {
        final fake = _ScriptedService(
          setResult: _attempt(EasyntSetStatus.noAck),
          holdOpen: true,
        );
        await _open(tester, fake, device);
        final idle = tester.getSize(_dialog);
        final idleFooter = tester.getSize(find.byType(DialogFooter));
        final idleName = tester.getTopLeft(_key('configure-name'));

        // A field error under the name.
        await _type(tester, 'configure-name', 'TOOLONGNAME');
        expect(tester.getSize(_dialog), idle);
        expect(tester.getTopLeft(_key('configure-name')), idleName);
        await _type(tester, 'configure-name', 'FAKE01');

        if (device.accountStatus == EasyntAccountStatus.setUp) {
          await _fillCurrentAccount(tester);
        }
        await _fillNewAccount(tester);

        // The long no-answer message.
        await _press(tester);
        expect(_footerMessage(tester), startsWith('No answer'));
        expect(tester.getSize(_dialog), idle);
        expect(tester.getSize(find.byType(DialogFooter)), idleFooter);
        expect(tester.getTopLeft(_key('configure-name')), idleName);

        // Checking the projector.
        fake.setResult = _attempt(EasyntSetStatus.applied);
        await tester.pump(const Duration(milliseconds: 400));
        await tester.tap(_submit);
        await tester.pump();
        await tester.pump();
        await tester.pump();
        expect(_footerMessage(tester), 'Applied. Checking the projector');
        expect(tester.getSize(_dialog), idle);
        expect(tester.getSize(find.byType(DialogFooter)), idleFooter);
        expect(tester.getTopLeft(_key('configure-name')), idleName);

        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('the primary button has one rect while idle, sending and '
        'done', (tester) async {
      final fake = _ScriptedService(devices: [], gate: Completer<void>());
      await _open(tester, fake, _notSetUp());
      await _fillNewAccount(tester);
      final idle = tester.getRect(_submit);

      await tester.tap(_submit);
      await tester.pump();
      expect(_submitLabel(tester), 'Configuring');
      expect(tester.getRect(_submit), idle);

      fake.gate!.complete();
      await tester.pumpAndSettle();
      // No reply to the check: only Close is left, in the primary's place.
      expect(_key('configure-close'), findsOneWidget);
      expect(_submit, findsNothing);
      expect(tester.getRect(_key('configure-close')), idle);
    });
  });

  group('a SET that throws something else', () {
    testWidgets('the dialog is closable again, says why, logs once and the '
        'error still reaches the app', (tester) async {
      final fake = _ScriptedService(error: StateError('socket closed'));
      final popped = await _open(tester, fake, _notSetUp());
      await _fillNewAccount(tester);
      // The error is rethrown after the state change, for the app's global
      // error handler: here a guarded zone plays that handler.
      Object? uncaught;
      await runZonedGuarded(() => tester.tap(_submit), (e, _) => uncaught = e);
      await tester.pumpAndSettle();
      expect(uncaught, isA<StateError>());
      expect(_submitLabel(tester), 'Configure');
      expect(_footerMessage(tester), startsWith('Could not send: '));
      expect(_footerMessage(tester), contains('socket closed'));
      expect(
        tester.widget<TextButton>(_key('configure-cancel')).onPressed,
        isNotNull,
      );
      expect(_container(tester).read(eventLogProvider), hasLength(1));
      final logged = _container(tester).read(eventLogProvider).single;
      expect(logged.severity, LogSeverity.error);
      expect(logged.message, isNot(contains(_login)));
      expect(logged.message, isNot(contains(_password)));

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(popped.done, isTrue);
    });

    testWidgets('a unit that reports no IP: a message instead of a stuck '
        'dialog', (tester) async {
      final fake = _ScriptedService(
        error: ArgumentError('the projector reports no IP address'),
      );
      await _open(tester, fake, _notSetUp());
      await _fillNewAccount(tester);
      await _press(tester);

      expect(tester.takeException(), isNull);
      expect(
        _footerMessage(tester),
        'Could not send: the projector reports no IP address',
      );
      expect(_canSubmit(tester), isTrue);
    });
  });

  group('a double press', () {
    testWidgets('a double click after an instant refusal sends one SET', (
      tester,
    ) async {
      final fake = _ScriptedService(
        setResult: _attempt(EasyntSetStatus.rejected, code: '3'),
      );
      await _open(tester, fake, _setUp());
      await _fillCurrentAccount(tester);
      await _fillNewAccount(tester);

      // Two clicks 120 ms apart; the unit's refusal is over before the
      // second one lands.
      final at = tester.getCenter(_submit);
      await tester.tapAt(at);
      await tester.pump(const Duration(milliseconds: 120));
      await tester.tapAt(at);
      await tester.pumpAndSettle();

      expect(fake.setCalls, hasLength(1));
      expect(
        _footerMessage(tester),
        'Account change not supported by this projector.',
      );
    });

    testWidgets('Enter right after a refusal sends nothing more', (
      tester,
    ) async {
      final fake = _ScriptedService(
        setResult: _attempt(EasyntSetStatus.rejected, code: '3'),
      );
      await _open(tester, fake, _notSetUp());
      await _fillNewAccount(tester);
      await tester.tap(_submit);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(_key('configure-password'));
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      expect(fake.setCalls, hasLength(1));
    });

    testWidgets('a deliberate retry after the guard is a second SET', (
      tester,
    ) async {
      final fake = _ScriptedService(
        setResult: _attempt(EasyntSetStatus.rejected, code: '3'),
      );
      await _open(tester, fake, _notSetUp());
      await _fillNewAccount(tester);
      await tester.tap(_submit);
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(_submit);
      await tester.pumpAndSettle();

      expect(fake.setCalls, hasLength(2));
    });
  });

  group('a unit that has an account by the time Configure is pressed', () {
    testWidgets('says so, leaves only Close and closing asks for a rescan', (
      tester,
    ) async {
      final fake = _ScriptedService(
        setResult: _attempt(EasyntSetStatus.accountNowSetUp),
      );
      final popped = await _open(tester, fake, _notSetUp());
      await _fillNewAccount(tester);
      await _press(tester);

      const text =
          'This projector already has an account now. Close and scan again.';
      expect(_footerMessage(tester), text);
      final message = tester.widget<Text>(
        find.descendant(
          of: _key('configure-message'),
          matching: find.byType(Text),
        ),
      );
      expect(
        message.style!.color,
        Theme.of(tester.element(_dialog)).colorScheme.error,
      );
      expect(_submit, findsNothing);
      expect(_key('configure-cancel'), findsNothing);
      expect(
        tester.widget<TextField>(_key('configure-login')).readOnly,
        isTrue,
      );
      expect(_container(tester).read(eventLogProvider), hasLength(1));

      await _tapClose(tester);
      await tester.pumpAndSettle();
      expect(popped.result?.rescan, isTrue);
    });
  });

  // A mouse press outside a focused field unfocuses it, so focus sits on the
  // route's scope and Escape reaches the route, not the dialog: these tests
  // click like a mouse, as the desktop app does.
  group('Escape and the barrier with a mouse', () {
    Future<void> click(WidgetTester tester, Offset at) async {
      final g = await tester.startGesture(at, kind: PointerDeviceKind.mouse);
      await g.up();
      await tester.pump();
    }

    Future<void> clickOn(WidgetTester tester, Finder finder) =>
        click(tester, tester.getCenter(finder));

    Future<void> escape(WidgetTester tester) async {
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
    }

    testWidgets('Escape closes in idle after a click on the body', (
      tester,
    ) async {
      final popped = await _open(tester, FakeEasyntService(), _notSetUp());
      await clickOn(tester, find.text('New name'));
      await escape(tester);
      expect(popped.done, isTrue);
      expect(popped.result, isNull);
    });

    testWidgets('Escape closes after a click on Configure and a refusal', (
      tester,
    ) async {
      final fake = _ScriptedService(
        setResult: _attempt(EasyntSetStatus.rejected, code: '3'),
      );
      final popped = await _open(tester, fake, _notSetUp());
      await _fillNewAccount(tester);
      await clickOn(tester, _submit);
      await tester.pumpAndSettle();
      expect(_footerMessage(tester), 'The projector refused the change.');

      await escape(tester);
      expect(popped.done, isTrue);
      expect(popped.result, isNull);
    });

    testWidgets('Escape during the check returns a rescan', (tester) async {
      final fake = FakeEasyntService(devices: [], holdOpen: true);
      final popped = await _open(tester, fake, _notSetUp());
      await _fillNewAccount(tester);
      await clickOn(tester, _submit);
      await tester.pump();
      await tester.pump();
      expect(_footerMessage(tester), 'Applied. Checking the projector');

      await escape(tester);
      expect(popped.done, isTrue);
      expect(popped.result?.rescan, isTrue);
    });

    testWidgets('Escape after no answer returns a rescan', (tester) async {
      final fake = _ScriptedService(setResult: _attempt(EasyntSetStatus.noAck));
      final popped = await _open(tester, fake, _notSetUp());
      await _fillNewAccount(tester);
      await clickOn(tester, _submit);
      await tester.pumpAndSettle();

      await escape(tester);
      expect(popped.done, isTrue);
      expect(popped.result?.rescan, isTrue);
    });

    testWidgets('Escape in the done state returns the done result', (
      tester,
    ) async {
      final fresh = easyntFakeDevice();
      final fake = FakeEasyntService(devices: [fresh]);
      final popped = await _open(tester, fake, _notSetUp());
      await _fillNewAccount(tester);
      await clickOn(tester, _submit);
      await tester.pumpAndSettle();
      // Still not set up after the write: only Close is left.
      expect(_key('configure-close'), findsOneWidget);

      await escape(tester);
      expect(popped.done, isTrue);
      expect(popped.result!.device, same(fresh));
    });

    testWidgets('Escape does nothing while the SET is out', (tester) async {
      final fake = _ScriptedService(
        devices: [_setUp()],
        gate: Completer<void>(),
      );
      final popped = await _open(tester, fake, _notSetUp());
      await _fillNewAccount(tester);
      await clickOn(tester, _submit);
      // The spinner runs, so no settling here.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump(const Duration(milliseconds: 100));
      expect(_dialog, findsOneWidget);
      expect(popped.done, isFalse);

      fake.gate!.complete();
      await tester.pumpAndSettle();
    });

    testWidgets('a click outside after the double-click interval closes it', (
      tester,
    ) async {
      final popped = await _open(tester, FakeEasyntService(), _notSetUp());
      await click(tester, const Offset(4, 4));
      await tester.pumpAndSettle();
      expect(popped.done, isTrue);
      expect(popped.result, isNull);
    });

    testWidgets('a click outside within the double-click interval is '
        'ignored', (tester) async {
      tester.view.physicalSize = const Size(1600, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final popped = _Popped();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            easyntServiceProvider.overrideWithValue(FakeEasyntService()),
          ],
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () async {
                    popped.result = await EasyntConfigureDialog.show(
                      context,
                      device: _notSetUp(),
                      interfaceAddress: _iface,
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
      await tester.tap(find.text('open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await click(tester, const Offset(4, 4));
      await tester.pump(const Duration(milliseconds: 100));
      expect(_dialog, findsOneWidget);

      // The interval over, the same click closes it.
      await tester.pump(const Duration(seconds: 1));
      await click(tester, const Offset(4, 4));
      await tester.pumpAndSettle();
      expect(popped.done, isTrue);
    });
  });

  group('UI audit', () {
    ScrollPosition scrollOf(WidgetTester tester) => tester
        .widget<SingleChildScrollView>(
          find.descendant(
            of: find.byType(DialogScrollBody),
            matching: find.byType(SingleChildScrollView),
          ),
        )
        .controller!
        .position;

    Finder inMessage(Finder matching) =>
        find.descendant(of: _key('configure-message'), matching: matching);

    Color messageColor(WidgetTester tester) =>
        tester.widget<Text>(inMessage(find.byType(Text))).style!.color!;

    Color messageIconColor(WidgetTester tester) =>
        tester.widget<Icon>(inMessage(find.byType(Icon))).color!;

    testWidgets('UI-R-55 a set-up unit opens at the top with the current '
        'login right under the unit', (tester) async {
      for (final window in [const Size(1600, 1000), const Size(800, 600)]) {
        await _open(tester, FakeEasyntService(), _setUp(), window: window);
        expect(scrollOf(tester).pixels, 0, reason: '$window');
        // The unit, then its current login, then the changes.
        final unit = tester.getRect(find.text('PT-FAKE1'));
        final card = tester.getRect(find.text('Current login'));
        final name = tester.getRect(find.text('New name'));
        expect(card.top, greaterThan(unit.bottom));
        expect(name.top, greaterThan(card.bottom));
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('UI-R-55 a not-set-up unit keeps its order', (tester) async {
      await _open(tester, FakeEasyntService(), _notSetUp());
      final hint = tester.getRect(find.textContaining('no account after'));
      final name = tester.getRect(find.text('New name'));
      final login = tester.getRect(find.text('New login'));
      expect(name.top, greaterThan(hint.bottom));
      expect(login.top, greaterThan(name.top));
    });

    testWidgets('UI-R-55 an attempt scrolls the first field with a message '
        'into view', (tester) async {
      await _open(
        tester,
        FakeEasyntService(),
        _setUp(),
        window: const Size(800, 600),
      );
      await _type(tester, 'configure-name', 'STAGE');
      final position = scrollOf(tester);
      position.jumpTo(position.maxScrollExtent);
      await tester.pump();
      expect(position.pixels, greaterThan(0));

      // Enter with the current login empty: the message is on it.
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      expect(find.text('Enter the current login'), findsOneWidget);
      final viewport = tester.getRect(find.byType(DialogScrollBody));
      final field = tester.getRect(_key('configure-current-login'));
      final message = tester.getRect(find.text('Enter the current login'));
      expect(field.top, greaterThanOrEqualTo(viewport.top));
      expect(message.bottom, lessThanOrEqualTo(viewport.bottom));
    });

    testWidgets('UI-R-56 typing the login does not mark the password', (
      tester,
    ) async {
      await _open(tester, FakeEasyntService(), _notSetUp());
      await _type(tester, 'configure-login', 'a');

      expect(find.text('Enter a password'), findsNothing);
      expect(find.text('Enter a login'), findsNothing);
      final password = tester.widget<TextField>(_key('configure-password'));
      expect(
        password.decoration!.enabledBorder!.borderSide.color,
        isNot(Theme.of(tester.element(_dialog)).colorScheme.error),
      );
    });

    testWidgets('UI-R-56 a required message waits for the field to be '
        'edited or left, or for an attempt', (tester) async {
      await _open(tester, FakeEasyntService(), _notSetUp());
      await _type(tester, 'configure-login', 'a');
      expect(find.text('Enter a password'), findsNothing);

      // Left without typing.
      await tester.tap(_key('configure-password'));
      await tester.pump();
      expect(find.text('Enter a password'), findsNothing);
      await tester.tap(_key('configure-name'));
      await tester.pump();
      expect(find.text('Enter a password'), findsOneWidget);
    });

    testWidgets('UI-R-56 an attempt shows the required messages', (
      tester,
    ) async {
      await _open(tester, FakeEasyntService(), _notSetUp());
      await _type(tester, 'configure-login', 'a');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(find.text('Enter a password'), findsOneWidget);
    });

    testWidgets('UI-R-56 a format message is immediate', (tester) async {
      await _open(tester, FakeEasyntService(), _notSetUp());
      await _type(tester, 'configure-login', 'a:b');
      expect(find.text('A colon is not allowed'), findsOneWidget);
      await _type(tester, 'configure-login', ' ab');
      expect(
        find.text('No spaces at the start or end of the login'),
        findsOneWidget,
      );
    });

    testWidgets('UI-R-57 while the SET is out the footer says so with a '
        'spinner, then the check', (tester) async {
      final fake = _ScriptedService(
        devices: [],
        holdOpen: true,
        gate: Completer<void>(),
      );
      await _open(tester, fake, _notSetUp());
      await _fillNewAccount(tester);
      final idleIcon = tester.getRect(inMessage(find.byType(Icon)));
      await tester.tap(_submit);
      await tester.pump();

      expect(_footerMessage(tester), 'Sending to the projector');
      expect(inMessage(find.byType(CircularProgressIndicator)), findsOneWidget);
      expect(
        messageColor(tester),
        AppText.of(tester.element(_dialog)).secondary,
      );
      // The spinner sits where the lock was.
      expect(
        tester.getCenter(inMessage(find.byType(CircularProgressIndicator))),
        idleIcon.center,
      );

      fake.gate!.complete();
      await tester.pump();
      await tester.pump();
      expect(_footerMessage(tester), 'Applied. Checking the projector');
    });

    testWidgets('UI-R-58 the footer is 61 px and stays so in every state', (
      tester,
    ) async {
      final fake = _ScriptedService(setResult: _attempt(EasyntSetStatus.noAck));
      await _open(tester, fake, _notSetUp());
      expect(tester.getSize(find.byType(DialogFooter)).height, 61);
      await _fillNewAccount(tester);
      await _press(tester);
      expect(tester.getSize(find.byType(DialogFooter)).height, 61);
    });

    testWidgets('UI-R-58 the no-answer text fits two lines of the slot', (
      tester,
    ) async {
      await _open(
        tester,
        _ScriptedService(setResult: _attempt(EasyntSetStatus.noAck)),
        _notSetUp(),
      );
      await _fillNewAccount(tester);
      await _press(tester);

      expect(
        _footerMessage(tester),
        'No answer from the projector. It may have applied the change: scan '
        'again to check.',
      );
      final paragraph = tester.renderObject<RenderParagraph>(
        find.descendant(
          of: inMessage(find.byType(Text)),
          matching: find.byType(RichText),
        ),
      );
      expect(paragraph.didExceedMaxLines, isFalse);
      expect(
        paragraph.size.height,
        lessThanOrEqualTo(tester.getSize(_key('configure-message')).height),
      );
    });

    testWidgets('UI-R-58 a message cut at two lines has its full text in a '
        'tooltip', (tester) async {
      const long =
          'A very long operating system message that goes on and on about '
          'the interface that was there a moment ago and is not any more, '
          'and then some more words so it needs more than two lines';
      await _open(
        tester,
        _ScriptedService(error: const SocketException(long)),
        _notSetUp(),
      );
      await _fillNewAccount(tester);
      final idleFooter = tester.getSize(find.byType(DialogFooter));
      await _press(tester);

      expect(_footerMessage(tester), 'Could not send: $long');
      final tip = tester.widget<CustomTooltip>(
        inMessage(find.byType(CustomTooltip)),
      );
      expect(tip.message, 'Could not send: $long');
      expect(tip.enabled, isTrue);
      expect(tester.getSize(find.byType(DialogFooter)), idleFooter);
    });

    testWidgets('UI-R-58 a short message has no tooltip', (tester) async {
      await _open(tester, FakeEasyntService(), _notSetUp());
      final tip = tester.widget<CustomTooltip>(
        inMessage(find.byType(CustomTooltip)),
      );
      expect(tip.enabled, isFalse);
    });

    testWidgets('UI-R-59 no answer is a warning, a refusal an error', (
      tester,
    ) async {
      await _open(
        tester,
        _ScriptedService(setResult: _attempt(EasyntSetStatus.noAck)),
        _notSetUp(),
      );
      await _fillNewAccount(tester);
      await _press(tester);

      final warning = AppStatusColors.of(tester.element(_dialog)).warning;
      expect(messageColor(tester), warning);
      expect(messageIconColor(tester), warning);
      expect(
        tester.widget<Icon>(inMessage(find.byType(Icon))).icon,
        Icons.warning_amber_rounded,
      );
    });

    testWidgets('UI-R-60 New name shows its rule until there is a message', (
      tester,
    ) async {
      await _open(tester, FakeEasyntService(), _notSetUp());
      expect(
        find.text('Up to 8 characters: A-Z, 0-9, - and .'),
        findsOneWidget,
      );
      final loginTop = tester.getTopLeft(_key('configure-login'));
      final nameTop = tester.getTopLeft(_key('configure-name'));

      await _type(tester, 'configure-name', 'bad name');
      expect(find.text('Up to 8 characters: A-Z, 0-9, - and .'), findsNothing);
      expect(find.text('Use A-Z, 0-9, - and . only'), findsOneWidget);
      expect(tester.getTopLeft(_key('configure-login')), loginTop);
      expect(tester.getTopLeft(_key('configure-name')), nameTop);

      await _type(tester, 'configure-name', 'GOOD');
      expect(
        find.text('Up to 8 characters: A-Z, 0-9, - and .'),
        findsOneWidget,
      );
    });

    testWidgets('UI-R-60 the rule follows the current name', (tester) async {
      await _open(
        tester,
        FakeEasyntService(),
        easyntFakeDevice(name: 'Projector1'),
      );
      expect(
        find.text('Up to 10 characters: A-Z, a-z, 0-9, - and .'),
        findsOneWidget,
      );
    });

    testWidgets('UI-R-61 fields are drawn disabled, in place, while the SET '
        'is out, being checked and when done', (tester) async {
      final fake = _ScriptedService(
        devices: [],
        holdOpen: true,
        gate: Completer<void>(),
      );
      await _open(tester, fake, _setUp());
      await _fillCurrentAccount(tester);
      await _fillNewAccount(tester);
      const keys = [
        'configure-name',
        'configure-login',
        'configure-password',
        'configure-current-login',
        'configure-current-password',
      ];
      final rects = {for (final k in keys) k: tester.getRect(_key(k))};
      for (final k in keys) {
        expect(tester.widget<TextField>(_key(k)).enabled, isNot(false));
      }

      Future<void> expectDisabled() async {
        for (final k in keys) {
          final field = tester.widget<TextField>(_key(k));
          expect(field.enabled, isFalse, reason: k);
          expect(field.readOnly, isTrue, reason: k);
          expect(tester.getRect(_key(k)), rects[k], reason: k);
        }
        final eye = tester.widget<IconButton>(
          find.ancestor(
            of: find.byIcon(Icons.visibility_outlined),
            matching: find.byType(IconButton),
          ),
        );
        expect(eye.onPressed, isNull);
      }

      await tester.tap(_submit);
      await tester.pump();
      await expectDisabled();

      fake.gate!.complete();
      await tester.pump();
      await tester.pump();
      expect(_footerMessage(tester), 'Applied. Checking the projector');
      await expectDisabled();

      // The check runs on a 12 s deadline: every round ends, silent, and the
      // next one starts a few seconds later.
      await fake.finishDiscovery();
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(seconds: 3));
        await fake.finishDiscovery();
      }
      await tester.pumpAndSettle();
      expect(_key('configure-close'), findsOneWidget);
      await expectDisabled();
    });

    testWidgets('UI-R-61 after a failure the fields are enabled again', (
      tester,
    ) async {
      final fake = _ScriptedService(
        setResult: _attempt(EasyntSetStatus.rejected, code: '3'),
      );
      await _open(tester, fake, _notSetUp());
      await _fillNewAccount(tester);
      await _press(tester);

      expect(
        tester.widget<TextField>(_key('configure-login')).enabled,
        isNot(false),
      );
      expect(
        tester.widget<TextField>(_key('configure-login')).readOnly,
        isFalse,
      );
    });

    testWidgets('UI-R-64 the text button reads Close while checking, in '
        'Cancel\'s rect', (tester) async {
      final fake = FakeEasyntService(devices: [], holdOpen: true);
      await _open(tester, fake, _notSetUp());
      await _fillNewAccount(tester);
      final cancel = tester.getRect(_key('configure-cancel'));
      expect(
        tester
            .widget<Text>(
              find.descendant(
                of: _key('configure-cancel'),
                matching: find.byType(Text),
              ),
            )
            .data,
        'Cancel',
      );

      await tester.tap(_submit);
      await tester.pump();
      await tester.pump();
      expect(_footerMessage(tester), 'Applied. Checking the projector');
      expect(
        tester
            .widget<Text>(
              find.descendant(
                of: _key('configure-cancel'),
                matching: find.byType(Text),
              ),
            )
            .data,
        'Close',
      );
      expect(tester.getRect(_key('configure-cancel')), cancel);
    });
  });

  group('closing after a SET that may have gone in', () {
    Future<_Popped> failed(
      WidgetTester tester,
      EasyntSetAttempt attempt,
    ) async {
      final popped = await _open(
        tester,
        _ScriptedService(setResult: attempt),
        _notSetUp(),
      );
      await _fillNewAccount(tester);
      await _press(tester);
      return popped;
    }

    testWidgets('Cancel after no answer asks for a rescan', (tester) async {
      final popped = await failed(tester, _attempt(EasyntSetStatus.noAck));
      await tester.tap(_key('configure-cancel'));
      await tester.pumpAndSettle();
      expect(popped.done, isTrue);
      expect(popped.result?.rescan, isTrue);
    });

    testWidgets('the cross after an unknown code asks for a rescan', (
      tester,
    ) async {
      final popped = await failed(
        tester,
        _attempt(EasyntSetStatus.unknownCode, code: '7'),
      );
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      expect(popped.result?.rescan, isTrue);
    });

    testWidgets('Escape after no answer asks for a rescan', (tester) async {
      final popped = await failed(tester, _attempt(EasyntSetStatus.noAck));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(popped.done, isTrue);
      expect(popped.result?.rescan, isTrue);
    });

    testWidgets('a refusal or a unit not found asks for nothing', (
      tester,
    ) async {
      for (final status in [
        EasyntSetStatus.rejected,
        EasyntSetStatus.notFound,
      ]) {
        final popped = await failed(tester, _attempt(status));
        await tester.tap(_key('configure-cancel'));
        await tester.pumpAndSettle();
        expect(popped.done, isTrue);
        expect(popped.result, isNull, reason: '$status');
      }
    });
  });

  group('network settings', () {
    /// A set-up unit at .8 with a gateway and one DNS, so only its current
    /// login is needed to send.
    EasyntDevice unit({bool dhcp = false}) => easyntFakeDevice(
      status: EasyntAccountStatus.setUp,
      ip: '192.168.0.8',
      gateway: '192.168.0.1',
      dns1: '192.168.0.1',
      dhcp: dhcp,
    );

    /// What the unit answers after its change.
    EasyntDevice moved(String ip, {bool dhcp = false}) => easyntFakeDevice(
      status: EasyntAccountStatus.setUp,
      ip: ip,
      gateway: '192.168.0.1',
      dns1: '192.168.0.1',
      dhcp: dhcp,
    );

    /// Taps a control of the scrolling body, scrolled into view first.
    Future<void> tapVisible(WidgetTester tester, String key) async {
      await tester.ensureVisible(_key(key));
      await tester.pump();
      await tester.tap(_key(key));
    }

    // A mouse click, as on the desktop: a touch tap can leave a field
    // focused that a click would have left.
    Future<void> click(WidgetTester tester, Finder finder) =>
        tester.tap(finder, kind: PointerDeviceKind.mouse);

    Future<void> clickField(WidgetTester tester, String field) async {
      await tester.ensureVisible(_key('configure-net-$field'));
      await tester.pump();
      await click(tester, _key('configure-net-$field'));
      await tester.pump();
    }

    Future<void> switchOn(WidgetTester tester) async {
      await tapVisible(tester, 'configure-network-switch');
      await tester.pumpAndSettle();
    }

    Future<void> typeNet(WidgetTester tester, String field, String text) =>
        _type(tester, 'configure-net-$field', text);

    String fieldText(WidgetTester tester, String field) =>
        tester.widget<TextField>(_key('configure-net-$field')).controller!.text;

    bool fieldEnabled(WidgetTester tester, String field) =>
        tester.widget<TextField>(_key('configure-net-$field')).enabled ?? true;

    /// What a field says now (its error, else its warnings, joined), or null
    /// when it says nothing. Read from the field's anchor: its popover is
    /// open only with the focus or the pointer on the field, and the UI-R-106
    /// tests check what is painted.
    String? note(WidgetTester tester, String field) {
      final messages = tester
          .widget<FieldMessageAnchor>(_key('configure-net-$field-message'))
          .messages;
      return messages.isEmpty ? null : messages.map((m) => m.text).join(' | ');
    }

    Future<_Popped> open(
      WidgetTester tester,
      FakeEasyntService fake, {
      EasyntDevice? device,
      List<EasyntDevice> found = const [],
      List<ProjectorNode> cards = const [],
      ThemeData? theme,
      Size window = const Size(1600, 1000),
    }) async {
      final popped = await _open(
        tester,
        fake,
        device ?? unit(),
        found: found,
        cards: cards,
        theme: theme,
        window: window,
      );
      await _fillCurrentAccount(tester);
      return popped;
    }

    testWidgets('network settings off sends no network change', (tester) async {
      final fake = FakeEasyntService(devices: [unit()]);
      await open(tester, fake);
      await _type(tester, 'configure-name', 'STAGE');
      await _press(tester);

      expect(fake.setCalls, hasLength(1));
      expect(fake.setCalls.single.newName, 'STAGE');
      expect(fake.setCalls.single.hasNetwork, isFalse);
    });

    testWidgets('network settings on but unchanged sends nothing and waits', (
      tester,
    ) async {
      final fake = FakeEasyntService();
      await open(tester, fake);
      await switchOn(tester);
      expect(_canSubmit(tester), isFalse);

      // Even with the switch on, an equal network is not a change.
      await _type(tester, 'configure-name', 'STAGE');
      await _press(tester);
      expect(fake.setCalls.single.hasNetwork, isFalse);
    });

    testWidgets('network settings prefill from the unit', (tester) async {
      await open(tester, FakeEasyntService());
      await switchOn(tester);

      expect(find.text('Use DHCP'), findsOneWidget);
      for (final label in [
        'IP address',
        'Subnet mask',
        'Gateway',
        'DNS 1',
        'DNS 2',
      ]) {
        expect(find.text(label), findsOneWidget, reason: label);
      }
      expect(fieldText(tester, 'ip'), '192.168.0.8');
      expect(fieldText(tester, 'mask'), '255.255.255.0');
      expect(fieldText(tester, 'gateway'), '192.168.0.1');
      expect(fieldText(tester, 'dns1'), '192.168.0.1');
      // DNS 2 is not set on the unit: empty, with the format as placeholder.
      expect(fieldText(tester, 'dns2'), '');
      expect(
        tester
            .widget<TextField>(_key('configure-net-dns2'))
            .decoration!
            .hintText,
        '0.0.0.0',
      );
      expect(tester.widget<Switch>(_key('configure-dhcp-switch')).value, false);
      expect(fieldEnabled(tester, 'ip'), isTrue);
    });

    testWidgets('use dhcp dims the static fields and sends dhcp', (
      tester,
    ) async {
      final fresh = moved('192.168.0.31', dhcp: true);
      final fake = FakeEasyntService(devices: [fresh]);
      await open(tester, fake);
      await switchOn(tester);
      await tapVisible(tester, 'configure-dhcp-switch');
      await tester.pumpAndSettle();

      for (final f in ['ip', 'mask', 'gateway', 'dns1', 'dns2']) {
        expect(fieldEnabled(tester, f), isFalse, reason: f);
      }
      // The values stay as they were.
      expect(fieldText(tester, 'ip'), '192.168.0.8');
      expect(fieldText(tester, 'gateway'), '192.168.0.1');
      expect(
        find.text(
          'The address comes from the DHCP server. '
          'Discovery re-checks it by MAC.',
        ),
        findsOneWidget,
      );

      expect(_canSubmit(tester), isTrue);
      await _press(tester);
      final call = fake.setCalls.single;
      expect(call.dhcp, isTrue);
      expect(call.newIp, isNull);
      expect(call.newSubnet, isNull);
      expect(call.newGateway, isNull);
      // The result names the address the unit got.
      expect(_footerMessage(tester), 'DHCP is on, now at 192.168.0.31');
    });

    testWidgets('use dhcp when the unit is not found names nothing', (
      tester,
    ) async {
      final fake = FakeEasyntService(devices: []);
      await open(tester, fake);
      await switchOn(tester);
      await tapVisible(tester, 'configure-dhcp-switch');
      await tester.pumpAndSettle();
      await _press(tester);

      expect(fake.discoverAddresses, hasLength(4));
      expect(_footerMessage(tester), kEasyntNotSeenMessage);
    });

    testWidgets('an invalid ip blocks configure and shows the error inline', (
      tester,
    ) async {
      final fake = FakeEasyntService();
      await open(tester, fake);
      await switchOn(tester);

      // A format message waits until the field is left (UI-R-102).
      await click(tester, _key('configure-net-ip'));
      await typeNet(tester, 'ip', '192.168.0.');
      expect(note(tester, 'ip'), isNull);
      expect(_canSubmit(tester), isFalse);
      // One that can never become an address shows at once (QA-097).
      await typeNet(tester, 'ip', '192.168.0.256');
      expect(note(tester, 'ip'), kEasyntAddressError);
      await typeNet(tester, 'ip', '192.168.0.');
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(note(tester, 'ip'), kEasyntAddressError);

      await typeNet(tester, 'ip', '192.168.0.20');
      expect(note(tester, 'ip'), isNull);
      expect(_canSubmit(tester), isTrue);

      await click(tester, _key('configure-net-mask'));
      await typeNet(tester, 'mask', '255.0.255.0');
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(note(tester, 'mask'), kEasyntMaskError);
      expect(_canSubmit(tester), isFalse);
      await typeNet(tester, 'mask', '255.255.255.0');

      await typeNet(tester, 'ip', '192.168.0.0');
      expect(note(tester, 'ip'), 'This is the network address of the subnet');
      expect(_canSubmit(tester), isFalse);
      await typeNet(tester, 'ip', '192.168.0.255');
      expect(note(tester, 'ip'), 'This is the broadcast address of the subnet');
      expect(_canSubmit(tester), isFalse);

      await typeNet(tester, 'ip', '192.168.0.20');
      await typeNet(tester, 'dns1', '1.2.3');
      expect(_canSubmit(tester), isFalse);

      // Enter with a bad value shows the message and sends nothing.
      await tapVisible(tester, 'configure-net-dns1');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(note(tester, 'dns1'), kEasyntAddressError);
      expect(fake.setCalls, isEmpty);
    });

    testWidgets('a message appears without a jump', (tester) async {
      await open(tester, FakeEasyntService());
      await switchOn(tester);
      final before = {
        for (final f in ['ip', 'mask', 'gateway', 'dns1', 'dns2'])
          f: tester.getTopLeft(_key('configure-net-$f')),
      };
      final cardBefore = tester.getSize(_key('configure-network-card'));

      await typeNet(tester, 'ip', '10.0.0.50');
      await typeNet(tester, 'gateway', '172.16.0.1');
      await typeNet(tester, 'dns2', '1.2.3');
      // Enter shows the format message the typing held back.
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();

      expect(note(tester, 'ip'), kEasyntOtherSubnetWarning);
      expect(note(tester, 'gateway'), kEasyntGatewayOutsideWarning);
      expect(note(tester, 'dns2'), kEasyntAddressError);
      for (final f in before.keys) {
        expect(tester.getTopLeft(_key('configure-net-$f')), before[f]);
      }
      expect(tester.getSize(_key('configure-network-card')), cardBefore);
    });

    testWidgets('gateway outside the subnet warns but allows configure', (
      tester,
    ) async {
      final fake = FakeEasyntService(devices: [unit()]);
      await open(tester, fake);
      await switchOn(tester);

      await typeNet(tester, 'gateway', '10.0.0.1');
      expect(note(tester, 'gateway'), kEasyntGatewayOutsideWarning);
      expect(_canSubmit(tester), isTrue);
      await _press(tester);
      expect(fake.setCalls.single.newGateway, '10.0.0.1');
    });

    testWidgets('an ip used by another found unit warns', (tester) async {
      final other = easyntFakeDevice(
        mac: 'B8208E0000F9',
        model: 'PT-FAKE2',
        ip: '192.168.0.30',
      );
      final fake = FakeEasyntService();
      await open(tester, fake, found: [unit(), other]);
      await switchOn(tester);

      // The unit's own address in the list is not "in use".
      expect(note(tester, 'ip'), isNull);
      await typeNet(tester, 'ip', '192.168.0.30');
      expect(note(tester, 'ip'), 'Also used by PT-FAKE2 (192.168.0.30)');
      expect(_canSubmit(tester), isTrue);
    });

    testWidgets('an ip used by a project card warns, not the unit\'s own', (
      tester,
    ) async {
      await open(
        tester,
        FakeEasyntService(),
        cards: [
          node('1', ip: '192.168.0.8'),
          node('2', ip: '192.168.0.40'),
        ],
      );
      await switchOn(tester);
      expect(note(tester, 'ip'), isNull);

      await typeNet(tester, 'ip', '192.168.0.40');
      expect(note(tester, 'ip'), 'Used by a projector in this project');
      expect(_canSubmit(tester), isTrue);
    });

    testWidgets('another subnet puts the warning on the ip and in its popover '
        'above it', (tester) async {
      final fake = FakeEasyntService();
      await open(tester, fake);
      await switchOn(tester);

      await typeNet(tester, 'ip', '10.0.0.50');
      await typeNet(tester, 'gateway', '');
      await click(tester, _key('configure-net-ip'));
      await tester.pump();
      expect(note(tester, 'ip'), kEasyntOtherSubnetWarning);
      expect(_canSubmit(tester), isTrue);
      final popover = _key('field-message-popover');
      expect(popover, findsOneWidget);
      expect(
        tester.getBottomLeft(popover).dy,
        lessThan(tester.getTopLeft(_key('configure-net-ip')).dy),
      );
      // The warning colour, not the error one.
      final icon = tester.widget<Icon>(
        find.descendant(
          of: popover,
          matching: find.byIcon(Icons.warning_amber_rounded),
        ),
      );
      final context = tester.element(_key('configure-net-ip'));
      expect(icon.color, AppStatusColors.of(context).warning);
    });

    testWidgets('both warnings on the ip say so, and the next row stays', (
      tester,
    ) async {
      final other = easyntFakeDevice(
        mac: 'B8208E0000F9',
        model: 'PT-FAKE2',
        ip: '10.0.0.50',
      );
      await open(tester, FakeEasyntService(), found: [other]);
      await switchOn(tester);
      final gatewayTop = tester.getTopLeft(_key('configure-net-gateway'));

      await typeNet(tester, 'ip', '10.0.0.50');
      expect(
        note(tester, 'ip'),
        'Also used by PT-FAKE2 (10.0.0.50) | $kEasyntOtherSubnetWarning',
      );
      expect(tester.getTopLeft(_key('configure-net-gateway')), gatewayTop);
    });

    testWidgets('a confirmed ip change updates the project card in one undo '
        'step and logs it', (tester) async {
      final fresh = moved('192.168.0.20');
      final fake = FakeEasyntService(devices: [fresh]);
      final popped = await open(
        tester,
        fake,
        cards: [
          node('1', ip: '192.168.0.8'),
          node('2', ip: '192.168.0.9'),
        ],
      );
      await switchOn(tester);
      await typeNet(tester, 'ip', '192.168.0.20');
      await _press(tester);

      // The SET carried the new address and the unit's own mask.
      final call = fake.setCalls.single;
      expect(call.newIp, '192.168.0.20');
      expect(call.newSubnet, '255.255.255.0');
      expect(call.dhcp, isFalse);

      // The result stays in the dialog and says where the unit is.
      expect(
        _footerMessage(tester),
        'Now at 192.168.0.20. Project card updated',
      );
      expect(_key('configure-close'), findsOneWidget);
      expect(popped.done, isFalse);

      final c = _container(tester);
      expect(c.read(workspaceProvider).map((n) => n.ipAddress), [
        '192.168.0.20',
        '192.168.0.9',
      ]);
      final messages = [for (final e in c.read(eventLogProvider)) e.message];
      expect(
        messages,
        contains(
          'Projector Network Setup: PT-FAKE1 IP changed from 192.168.0.8 to '
          '192.168.0.20, project card updated',
        ),
      );
      // The SET's own line names the change and nothing secret.
      final setLine = messages.firstWhere((m) => m.startsWith('Configure'));
      expect(setLine, contains('IP 192.168.0.8 -> 192.168.0.20'));
      expect(setLine, isNot(contains(_currentPassword)));
      expect(
        messages.where((m) => m.contains('IP changed from')),
        hasLength(1),
      );

      // One undo step brings the card back.
      final ws = c.read(workspaceProvider.notifier);
      ws.undo();
      expect(c.read(workspaceProvider).map((n) => n.ipAddress), [
        '192.168.0.8',
        '192.168.0.9',
      ]);
      expect(ws.canUndo, isFalse);

      await _tapClose(tester);
      await tester.pumpAndSettle();
      expect(popped.result!.device, same(fresh));
    });

    testWidgets('an ip change with no card at the old address still logs', (
      tester,
    ) async {
      final fake = FakeEasyntService(devices: [moved('192.168.0.20')]);
      await open(tester, fake, cards: [node('1', ip: '192.168.0.9')]);
      await switchOn(tester);
      await typeNet(tester, 'ip', '192.168.0.20');
      await _press(tester);

      expect(_footerMessage(tester), 'Now at 192.168.0.20');
      final messages = [
        for (final e in _container(tester).read(eventLogProvider)) e.message,
      ];
      expect(
        messages,
        contains(
          'Projector Network Setup: PT-FAKE1 IP changed from 192.168.0.8 to '
          '192.168.0.20',
        ),
      );
      expect(
        _container(tester).read(workspaceProvider.notifier).canUndo,
        isFalse,
      );
    });

    testWidgets('an ip change not found after the retries is not reported as '
        'success', (tester) async {
      // The unit keeps answering from its old address.
      final fake = FakeEasyntService(devices: [unit()]);
      final popped = await open(
        tester,
        fake,
        cards: [node('1', ip: '192.168.0.8')],
      );
      await switchOn(tester);
      await typeNet(tester, 'ip', '192.168.0.20');
      await _press(tester);

      // Four rounds in 12 s, then the unit that kept answering gets one last
      // look at the deadline.
      expect(fake.discoverAddresses, hasLength(5));
      expect(
        _footerMessage(tester),
        'Not found at 192.168.0.20 after the change.',
      );
      final c = _container(tester);
      expect(c.read(workspaceProvider).single.ipAddress, '192.168.0.8');
      expect(c.read(workspaceProvider.notifier).canUndo, isFalse);
      expect([
        for (final e in c.read(eventLogProvider)) e.message,
      ], isNot(contains(contains('IP changed from'))));
      expect(popped.done, isFalse);

      // The row shows what the unit reports, not the asked address.
      await _tapClose(tester);
      await tester.pumpAndSettle();
      expect(popped.result!.device!.ipAddress, '192.168.0.8');
    });

    testWidgets('an ip change with the unit silent is not success either', (
      tester,
    ) async {
      final fake = FakeEasyntService(devices: []);
      final popped = await open(
        tester,
        fake,
        cards: [node('1', ip: '192.168.0.8')],
      );
      await switchOn(tester);
      await typeNet(tester, 'ip', '192.168.0.20');
      await _press(tester);

      expect(
        _footerMessage(tester),
        'Not found at 192.168.0.20 after the change.',
      );
      expect(
        _container(tester).read(workspaceProvider).single.ipAddress,
        '192.168.0.8',
      );
      await _tapClose(tester);
      await tester.pumpAndSettle();
      expect(popped.result!.rescan, isTrue);
    });

    testWidgets('account and network go in one set', (tester) async {
      final fake = FakeEasyntService(
        devices: [moved('192.168.0.20').copyWith(name: 'FAKE01')],
      );
      await _open(tester, fake, easyntFakeDevice(ip: '192.168.0.8'));
      await _fillNewAccount(tester);
      await switchOn(tester);
      await typeNet(tester, 'ip', '192.168.0.20');
      await typeNet(tester, 'mask', '255.255.0.0');
      await _press(tester);

      expect(fake.setCalls, hasLength(1));
      final call = fake.setCalls.single;
      expect(call.newAccount!.id, _login);
      expect(call.newIp, '192.168.0.20');
      expect(call.newSubnet, '255.255.0.0');
      expect(call.dhcp, isFalse);
    });

    testWidgets('the new password never reaches the log with a network '
        'change', (tester) async {
      final fake = FakeEasyntService(devices: [moved('192.168.0.20')]);
      await _open(tester, fake, easyntFakeDevice(ip: '192.168.0.8'));
      await _fillNewAccount(tester);
      await switchOn(tester);
      await typeNet(tester, 'ip', '192.168.0.20');
      await _press(tester);

      for (final e in _container(tester).read(eventLogProvider)) {
        expect(e.message, isNot(contains(_password)));
        expect(e.message, isNot(contains(_login)));
      }
    });

    /// What has the focus, by the key of its field, switch or button.
    String focused() {
      final ctx = FocusManager.instance.primaryFocus?.context;
      if (ctx == null) return 'none';
      String? keyed(Widget? w) => switch (w?.key) {
        ValueKey<String>(:final value) => value,
        _ => null,
      };
      final icon = ctx.findAncestorWidgetOfExactType<IconButton>();
      if (icon != null) return 'IconButton(${icon.tooltip})';
      return keyed(ctx.findAncestorWidgetOfExactType<Switch>()) ??
          keyed(ctx.findAncestorWidgetOfExactType<TextField>()) ??
          keyed(ctx.findAncestorWidgetOfExactType<TextButton>()) ??
          keyed(ctx.findAncestorWidgetOfExactType<FilledButton>()) ??
          ctx.widget.runtimeType.toString();
    }

    /// Presses Tab [n] times and says where the focus went each time.
    Future<List<String>> tabs(WidgetTester tester, int n) async {
      final order = <String>[];
      for (var i = 0; i < n; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        order.add(focused());
      }
      return order;
    }

    List<String> logLines(WidgetTester tester) => [
      for (final e in _container(tester).read(eventLogProvider)) e.message,
    ];

    List<String> cardIps(WidgetTester tester) => [
      for (final n in _container(tester).read(workspaceProvider)) n.ipAddress,
    ];

    group('QA-083 the check runs on a deadline, not a number of replies', () {
      testWidgets('QA-083 a unit that answers from its old address for 2 s is '
          'still confirmed at the new one', (tester) async {
        final fake = _StaleThenMoved(
          now: () => tester.binding.clock.now(),
          before: unit(),
          after: moved('192.168.0.20'),
        );
        await open(tester, fake, cards: [node('1', ip: '192.168.0.8')]);
        await switchOn(tester);
        await typeNet(tester, 'ip', '192.168.0.20');
        await _press(tester);

        expect(
          _footerMessage(tester),
          'Now at 192.168.0.20. Project card updated',
        );
        expect(cardIps(tester), ['192.168.0.20']);
      });

      testWidgets('QA-083 a unit that answers stale for 10 s is still '
          'confirmed inside the 12 s window', (tester) async {
        final fake = _StaleThenMoved(
          now: () => tester.binding.clock.now(),
          before: unit(),
          after: moved('192.168.0.20'),
          staleFor: const Duration(seconds: 10),
        );
        await open(tester, fake, cards: [node('1', ip: '192.168.0.8')]);
        await switchOn(tester);
        await typeNet(tester, 'ip', '192.168.0.20');
        await _press(tester);

        expect(cardIps(tester), ['192.168.0.20']);
      });

      testWidgets('QA-083 a rename with an ip change and a stale first reply '
          'is not reported as a refused rename', (tester) async {
        final fake = _StaleThenMoved(
          now: () => tester.binding.clock.now(),
          before: unit(),
          after: moved('192.168.0.20').copyWith(name: 'STAGE'),
        );
        await open(tester, fake, cards: [node('1', ip: '192.168.0.8')]);
        await _type(tester, 'configure-name', 'STAGE');
        await switchOn(tester);
        await typeNet(tester, 'ip', '192.168.0.20');
        await _press(tester);

        expect(_footerMessage(tester), isNot(contains('still reports')));
        expect(cardIps(tester), ['192.168.0.20']);
      });

      testWidgets('QA-083 a unit that never leaves its old address is judged '
          'at the deadline, not after four replies', (tester) async {
        final fake = _StaleThenMoved(
          now: () => tester.binding.clock.now(),
          before: unit(),
          after: moved('192.168.0.20'),
          staleFor: const Duration(hours: 1),
        );
        await open(tester, fake, cards: [node('1', ip: '192.168.0.8')]);
        await switchOn(tester);
        await typeNet(tester, 'ip', '192.168.0.20');
        await tester.pump(const Duration(milliseconds: 400));
        await tester.tap(_submit);
        await tester.pump();
        await tester.pump(const Duration(seconds: 8));
        expect(_footerMessage(tester), 'Applied. Checking the projector');

        await tester.pump(const Duration(seconds: 6));
        await tester.pumpAndSettle();
        expect(
          _footerMessage(tester),
          'Not found at 192.168.0.20 after the change.',
        );
        expect(cardIps(tester), ['192.168.0.8']);
      });
    });

    group('QA-088 every sent network field must be shown', () {
      testWidgets('QA-088 a gateway-only change is not called applied on a '
          'reply with the old gateway', (tester) async {
        final fake = FakeEasyntService(devices: [unit()]);
        await open(tester, fake);
        await switchOn(tester);
        await typeNet(tester, 'gateway', '192.168.0.254');
        await _press(tester);

        expect(fake.setCalls.single.newGateway, '192.168.0.254');
        expect(_footerMessage(tester), isNot('Network settings applied'));
        expect(
          _footerMessage(tester),
          'The projector still reports the old network settings.',
        );
      });

      testWidgets('QA-088 a reply with the new gateway is applied', (
        tester,
      ) async {
        final fresh = easyntFakeDevice(
          status: EasyntAccountStatus.setUp,
          ip: '192.168.0.8',
          gateway: '192.168.0.254',
          dns1: '192.168.0.1',
        );
        final fake = FakeEasyntService(devices: [fresh]);
        await open(tester, fake);
        await switchOn(tester);
        await typeNet(tester, 'gateway', '192.168.0.254');
        await _press(tester);

        expect(_footerMessage(tester), 'Network settings applied');
      });
    });

    group('QA-092 pasted text', () {
      testWidgets('QA-092 a pasted CIDR address stays as it is and blocks '
          'Configure', (tester) async {
        await open(tester, FakeEasyntService(devices: [unit()]));
        await switchOn(tester);
        await typeNet(tester, 'ip', '192.168.0.1/24');

        expect(fieldText(tester, 'ip'), '192.168.0.1/24');
        expect(_canSubmit(tester), isFalse);
      });

      testWidgets('QA-092 typed character by character it is the same', (
        tester,
      ) async {
        await open(tester, FakeEasyntService(devices: [unit()]));
        await switchOn(tester);
        const text = '10.0.0.1/8';
        for (var i = 1; i <= text.length; i++) {
          await typeNet(tester, 'ip', text.substring(0, i));
        }
        expect(fieldText(tester, 'ip'), text);
        expect(_canSubmit(tester), isFalse);

        // Left or sent, it says why.
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pump();
        expect(note(tester, 'ip'), kEasyntAddressError);
      });

      testWidgets('QA-092 spaces and letters are not dropped either', (
        tester,
      ) async {
        await open(tester, FakeEasyntService(devices: [unit()]));
        await switchOn(tester);
        await typeNet(tester, 'ip', ' 192.168.0.20 ');
        expect(fieldText(tester, 'ip'), ' 192.168.0.20 ');
        expect(_canSubmit(tester), isFalse);
        await typeNet(tester, 'ip', 'fe80::1');
        expect(fieldText(tester, 'ip'), 'fe80::1');
        expect(_canSubmit(tester), isFalse);
      });
    });

    group('QA-093 / UI-R-101 Tab follows the widget tree', () {
      for (final window in [const Size(1600, 1000), const Size(800, 600)]) {
        final size = '${window.width.toInt()} x ${window.height.toInt()}';
        testWidgets('QA-093 Tab from New password reaches Network settings '
            'before the footer ($size)', (tester) async {
          await _open(tester, FakeEasyntService(), _notSetUp(), window: window);
          await click(tester, _key('configure-password'));
          await tester.pump();
          expect(await tabs(tester, 2), [
            'IconButton(Show password)',
            'configure-network-switch',
          ]);
        });

        testWidgets('QA-093 Tab through the open section goes DHCP, IP, mask, '
            'gateway, DNS 1, DNS 2, then Cancel ($size)', (tester) async {
          await _open(tester, FakeEasyntService(), _notSetUp(), window: window);
          await switchOn(tester);
          await tester.ensureVisible(_key('configure-password'));
          await tester.pump();
          await click(tester, _key('configure-password'));
          await tester.pump();
          expect(await tabs(tester, 9), [
            'IconButton(Show password)',
            'configure-network-switch',
            'configure-dhcp-switch',
            'configure-net-ip',
            'configure-net-mask',
            'configure-net-gateway',
            'configure-net-dns1',
            'configure-net-dns2',
            'configure-cancel',
          ]);
        });
      }

      testWidgets('UI-R-101 a set-up unit: the cross, the body top to bottom '
          'with the section, then Cancel and Configure', (tester) async {
        await open(tester, FakeEasyntService(), window: const Size(1280, 720));
        await _type(tester, 'configure-name', 'STAGE');
        await switchOn(tester);
        await tester.ensureVisible(_key('configure-current-login'));
        await tester.pump();
        await click(tester, _key('configure-current-login'));
        await tester.pump();
        expect(await tabs(tester, 16), [
          'configure-current-password',
          'configure-name',
          'configure-login',
          'configure-password',
          'IconButton(Show password)',
          'configure-network-switch',
          'configure-dhcp-switch',
          'configure-net-ip',
          'configure-net-mask',
          'configure-net-gateway',
          'configure-net-dns1',
          'configure-net-dns2',
          'configure-cancel',
          'configure-submit',
          'IconButton(Close)',
          'configure-current-login',
        ]);
      });

      testWidgets('UI-R-101 with the body scrolled to the end Tab from DNS 2 '
          'still goes to Cancel, not back into the body', (tester) async {
        await open(tester, FakeEasyntService(), window: const Size(800, 600));
        await _type(tester, 'configure-name', 'STAGE');
        await switchOn(tester);
        await tester.ensureVisible(_key('configure-net-dns2'));
        await tester.pump();
        await click(tester, _key('configure-net-dns2'));
        await tester.pump();
        expect(await tabs(tester, 3), [
          'configure-cancel',
          'configure-submit',
          'IconButton(Close)',
        ]);
      });

      testWidgets('QA-093 Tab then Space on Network settings never presses '
          'Cancel', (tester) async {
        final popped = await _open(
          tester,
          FakeEasyntService(),
          _notSetUp(),
          window: const Size(800, 600),
        );
        await click(tester, _key('configure-password'));
        await tester.pump();
        await tabs(tester, 2);
        expect(focused(), 'configure-network-switch');
        await tester.sendKeyEvent(LogicalKeyboardKey.space);
        await tester.pumpAndSettle();
        expect(popped.done, isFalse);
        expect(_key('configure-net-ip'), findsOneWidget);
      });
    });

    group('QA-116 / UI-R-117 the Network settings switch', () {
      bool on(WidgetTester tester) =>
          tester.widget<Switch>(_key('configure-network-switch')).value;

      testWidgets('QA-116 a held Space toggles the switch once, not with '
          'every key repeat', (tester) async {
        await _open(
          tester,
          FakeEasyntService(),
          _notSetUp(),
          window: const Size(800, 600),
        );
        await click(tester, _key('configure-password'));
        await tester.pump();
        await tabs(tester, 2);
        expect(focused(), 'configure-network-switch');
        expect(on(tester), isFalse);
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
        expect(seen.toSet(), {true}, reason: 'the value after each repeat');
        expect(on(tester), isTrue);
      });

      testWidgets('QA-116 a held Enter on the switch never toggles it again', (
        tester,
      ) async {
        await _open(
          tester,
          FakeEasyntService(),
          _notSetUp(),
          window: const Size(800, 600),
        );
        await click(tester, _key('configure-password'));
        await tester.pump();
        await tabs(tester, 2);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
        await tester.pump();
        final first = on(tester);
        for (var i = 0; i < 9; i++) {
          await tester.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
          await tester.pump(const Duration(milliseconds: 33));
        }
        await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(on(tester), first);
      });

      testWidgets('QA-116 a second press after the key was let go toggles '
          'again', (tester) async {
        await _open(
          tester,
          FakeEasyntService(),
          _notSetUp(),
          window: const Size(800, 600),
        );
        await click(tester, _key('configure-password'));
        await tester.pump();
        await tabs(tester, 2);
        await tester.sendKeyEvent(LogicalKeyboardKey.space);
        await tester.pumpAndSettle();
        expect(on(tester), isTrue);
        await tester.sendKeyEvent(LogicalKeyboardKey.space);
        await tester.pumpAndSettle();
        expect(on(tester), isFalse);
      });

      testWidgets('UI-R-117 a mouse click on the switch gives it the focus, '
          'and Space then keeps it there', (tester) async {
        await _open(
          tester,
          FakeEasyntService(),
          _notSetUp(),
          window: const Size(800, 600),
        );
        await tester.ensureVisible(_key('configure-network-switch'));
        await tester.pump();
        await click(tester, _key('configure-network-switch'));
        await tester.pumpAndSettle();
        expect(on(tester), isTrue);
        expect(focused(), 'configure-network-switch');
        await tester.sendKeyEvent(LogicalKeyboardKey.space);
        await tester.pumpAndSettle();
        expect(on(tester), isFalse);
        expect(focused(), 'configure-network-switch');
      });

      testWidgets('UI-R-117 a click after typing in a field takes the focus '
          'off the field', (tester) async {
        await _open(
          tester,
          FakeEasyntService(),
          _notSetUp(),
          window: const Size(800, 600),
        );
        await click(tester, _key('configure-password'));
        await tester.pump();
        await tester.ensureVisible(_key('configure-network-switch'));
        await tester.pump();
        await click(tester, _key('configure-network-switch'));
        await tester.pumpAndSettle();
        expect(focused(), 'configure-network-switch');
      });
    });

    group('UI-R-100 no field message outside the editing phase', () {
      testWidgets('UI-R-100 after a confirmed move the IP field does not warn '
          'about the unit\'s own card', (tester) async {
        final fake = FakeEasyntService(devices: [moved('192.168.0.20')]);
        await open(tester, fake, cards: [node('1', ip: '192.168.0.8')]);
        await switchOn(tester);
        await typeNet(tester, 'ip', '192.168.0.20');
        await _press(tester);

        expect(
          _footerMessage(tester),
          'Now at 192.168.0.20. Project card updated',
        );
        expect(cardIps(tester), ['192.168.0.20']);
        expect(note(tester, 'ip'), isNull);
      });

      testWidgets('UI-R-100 while sending and checking no field shows a '
          'message, and they are back after a refusal', (tester) async {
        final other = easyntFakeDevice(
          mac: 'B8208E0000F9',
          model: 'PT-FAKE2',
          ip: '10.0.0.50',
        );
        final gate = Completer<void>();
        final fake = _ScriptedService(devices: [unit()], gate: gate);
        await open(tester, fake, found: [other]);
        await switchOn(tester);
        await typeNet(tester, 'ip', '10.0.0.50');
        expect(note(tester, 'ip'), isNotNull);

        await tester.pump(const Duration(milliseconds: 400));
        await tester.tap(_submit);
        await tester.pump();
        expect(_submitLabel(tester), 'Configuring');
        expect(note(tester, 'ip'), isNull);

        gate.complete();
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        expect(_footerMessage(tester), 'Applied. Checking the projector');
        expect(note(tester, 'ip'), isNull);
        await tester.pumpAndSettle();
        expect(note(tester, 'ip'), isNull);
      });

      testWidgets('UI-R-100 a refused SET brings the messages back', (
        tester,
      ) async {
        final other = easyntFakeDevice(
          mac: 'B8208E0000F9',
          model: 'PT-FAKE2',
          ip: '10.0.0.50',
        );
        final fake = FakeEasyntService(
          devices: [unit()],
          setResult: _attempt(EasyntSetStatus.rejected),
        );
        await open(tester, fake, found: [other]);
        await switchOn(tester);
        await typeNet(tester, 'ip', '10.0.0.50');
        await _press(tester);
        expect(note(tester, 'ip'), contains('Also used by PT-FAKE2'));
      });
    });

    group('UI-R-102 a format message waits for the field to be left', () {
      testWidgets('UI-R-102 typing an address shows no message until it is '
          'left', (tester) async {
        await open(tester, FakeEasyntService(devices: [unit()]));
        await switchOn(tester);
        await click(tester, _key('configure-net-ip'));
        await tester.pump();

        for (final text in ['1', '19', '192.168.', '192.168.0.']) {
          await typeNet(tester, 'ip', text);
          expect(note(tester, 'ip'), isNull, reason: text);
        }
        expect(_canSubmit(tester), isFalse);

        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        expect(note(tester, 'ip'), kEasyntAddressError);

        // Back in the field, finishing the address clears it.
        await typeNet(tester, 'ip', '192.168.0.20');
        expect(note(tester, 'ip'), isNull);
        expect(_canSubmit(tester), isTrue);
      });

      testWidgets('UI-R-102 a mask, an empty IP and an empty mask follow the '
          'same rule', (tester) async {
        await open(tester, FakeEasyntService(devices: [unit()]));
        await switchOn(tester);
        await click(tester, _key('configure-net-ip'));
        await tester.pump();
        await typeNet(tester, 'ip', '');
        expect(note(tester, 'ip'), isNull);
        await typeNet(tester, 'mask', '255.255.');
        expect(note(tester, 'mask'), isNull);
        await typeNet(tester, 'mask', '');
        expect(note(tester, 'mask'), isNull);

        // Leaving the mask for the next field says what is missing in both.
        await click(tester, _key('configure-net-mask'));
        await tester.pump();
        await click(tester, _key('configure-net-gateway'));
        await tester.pump();
        expect(note(tester, 'ip'), 'Enter an IP address');
        expect(note(tester, 'mask'), 'Enter a subnet mask');
      });

      testWidgets('UI-R-102 Enter shows every message', (tester) async {
        final fake = FakeEasyntService(devices: [unit()]);
        await open(tester, fake);
        await switchOn(tester);
        await typeNet(tester, 'ip', '192.168.0.');
        await typeNet(tester, 'dns1', '1.2.3');
        // Typing in a field does not flag it.
        expect(note(tester, 'dns1'), isNull);

        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pump();
        expect(note(tester, 'ip'), kEasyntAddressError);
        expect(note(tester, 'dns1'), kEasyntAddressError);
        expect(fake.setCalls, isEmpty);
      });

      testWidgets('UI-R-102 network and broadcast addresses and the warnings '
          'stay live once the address is complete', (tester) async {
        await open(tester, FakeEasyntService(devices: [unit()]));
        await switchOn(tester);
        await click(tester, _key('configure-net-ip'));
        await typeNet(tester, 'ip', '192.168.0.255');
        expect(
          note(tester, 'ip'),
          'This is the broadcast address of the subnet',
        );
        await typeNet(tester, 'ip', '10.0.0.50');
        expect(note(tester, 'ip'), kEasyntOtherSubnetWarning);
        await typeNet(tester, 'ip', '192.168.0.20');
        await typeNet(tester, 'gateway', '192.168.0.20');
        expect(
          note(tester, 'gateway'),
          'The gateway cannot be the projector\'s own address',
        );
      });
    });

    testWidgets('UI-R-104 the result that stays open puts the focus on '
        'Close', (tester) async {
      final fake = FakeEasyntService(devices: [moved('192.168.0.20')]);
      await open(tester, fake, cards: [node('1', ip: '192.168.0.8')]);
      await switchOn(tester);
      await typeNet(tester, 'ip', '192.168.0.20');
      await _press(tester);
      await tester.pump();

      expect(_key('configure-close'), findsOneWidget);
      expect(focused(), 'configure-close');
    });

    testWidgets('UI-R-104 a result that is not confirmed also focuses '
        'Close', (tester) async {
      final fake = FakeEasyntService(devices: [unit()]);
      await open(tester, fake);
      await switchOn(tester);
      await typeNet(tester, 'ip', '192.168.0.20');
      await _press(tester);
      await tester.pump();

      expect(focused(), 'configure-close');
    });

    testWidgets('UI-R-105 Gateway, DNS 1 and DNS 2 show 0.0.0.0 as the '
        'placeholder, IP address and Subnet mask none', (tester) async {
      await _open(tester, FakeEasyntService(), _notSetUp());
      await switchOn(tester);
      String? hint(String field) => tester
          .widget<TextField>(_key('configure-net-$field'))
          .decoration!
          .hintText;
      expect(hint('gateway'), '0.0.0.0');
      expect(hint('dns1'), '0.0.0.0');
      expect(hint('dns2'), '0.0.0.0');
      expect(hint('ip'), isNull);
      expect(hint('mask'), isNull);
    });

    testWidgets('QA-084 the PC\'s own address under the IP is a warning, not '
        'a block', (tester) async {
      await open(tester, FakeEasyntService(devices: [unit()]));
      await switchOn(tester);
      await typeNet(tester, 'ip', _iface);
      expect(note(tester, 'ip'), 'This PC uses this address');
      expect(_canSubmit(tester), isTrue);
    });

    testWidgets('QA-089 a gateway equal to the new IP blocks Configure with '
        'its message', (tester) async {
      await open(tester, FakeEasyntService(devices: [unit()]));
      await switchOn(tester);
      await typeNet(tester, 'ip', '192.168.0.20');
      await typeNet(tester, 'gateway', '192.168.0.20');
      expect(
        note(tester, 'gateway'),
        'The gateway cannot be the projector\'s own address',
      );
      expect(_canSubmit(tester), isFalse);
      await typeNet(tester, 'gateway', '192.168.0.255');
      expect(
        note(tester, 'gateway'),
        'This is the broadcast address of the subnet',
      );
      await typeNet(tester, 'gateway', '192.168.0.1');
      await typeNet(tester, 'dns1', '127.0.0.1');
      expect(note(tester, 'dns1'), 'A projector cannot use this address');
      expect(_canSubmit(tester), isFalse);
    });

    testWidgets('QA-091 DHCP answered with a link-local address is not '
        'confirmed and moves no card', (tester) async {
      final fresh = easyntFakeDevice(
        status: EasyntAccountStatus.setUp,
        ip: '169.254.10.20',
        mask: '255.255.0.0',
        gateway: '192.168.0.1',
        dns1: '192.168.0.1',
        dhcp: true,
      );
      final fake = FakeEasyntService(devices: [fresh]);
      await open(tester, fake, cards: [node('1', ip: '192.168.0.8')]);
      await switchOn(tester);
      await tapVisible(tester, 'configure-dhcp-switch');
      await tester.pumpAndSettle();
      await _press(tester);

      expect(
        _footerMessage(tester),
        'DHCP is on, but no DHCP server gave the projector an address '
        '(169.254.10.20)',
      );
      expect(cardIps(tester), ['192.168.0.8']);
      expect(logLines(tester), isNot(contains(contains('IP changed from'))));
    });

    group('which project cards follow a confirmed move', () {
      testWidgets('QA-086 two units on the old address: no card is moved', (
        tester,
      ) async {
        final twin = easyntFakeDevice(mac: 'B8208E0000F9', ip: '192.168.0.8');
        final fake = FakeEasyntService(devices: [moved('192.168.0.20')]);
        await open(
          tester,
          fake,
          found: [unit(), twin],
          cards: [node('1', ip: '192.168.0.8')],
        );
        await switchOn(tester);
        await typeNet(tester, 'ip', '192.168.0.20');
        await _press(tester);

        const why =
            'project card not updated: several projectors used '
            '192.168.0.8';
        expect(
          _footerMessage(tester),
          'Now at 192.168.0.20. Card not updated: several projectors used '
          '192.168.0.8',
        );
        expect(cardIps(tester), ['192.168.0.8']);
        expect(
          _container(tester).read(workspaceProvider.notifier).canUndo,
          isFalse,
        );
        expect(
          logLines(tester),
          contains(
            'Projector Network Setup: PT-FAKE1 IP changed from 192.168.0.8 '
            'to 192.168.0.20, $why',
          ),
        );
      });

      testWidgets('QA-087 another card already at the new address: no card '
          'is moved', (tester) async {
        final fake = FakeEasyntService(devices: [moved('192.168.0.20')]);
        await open(
          tester,
          fake,
          cards: [
            node('1', ip: '192.168.0.8'),
            node('2', ip: '192.168.0.20'),
          ],
        );
        await switchOn(tester);
        await typeNet(tester, 'ip', '192.168.0.20');
        await _press(tester);

        const why =
            'project card not updated: 192.168.0.20 is already in '
            'the project';
        expect(
          _footerMessage(tester),
          'Now at 192.168.0.20. Card not updated: 192.168.0.20 is already in '
          'the project',
        );
        expect(cardIps(tester), ['192.168.0.8', '192.168.0.20']);
        expect(
          logLines(tester),
          contains(
            'Projector Network Setup: PT-FAKE1 IP changed from 192.168.0.8 '
            'to 192.168.0.20, $why',
          ),
        );
      });

      testWidgets('QA-086 a unit that is alone on its address still moves '
          'its card', (tester) async {
        final fake = FakeEasyntService(devices: [moved('192.168.0.20')]);
        await open(
          tester,
          fake,
          found: [unit()],
          cards: [node('1', ip: '192.168.0.8')],
        );
        await switchOn(tester);
        await typeNet(tester, 'ip', '192.168.0.20');
        await _press(tester);
        expect(cardIps(tester), ['192.168.0.20']);
      });
    });

    group('QA-094 / QA-085 an IP change that is not confirmed is logged', () {
      const line =
          'Projector Network Setup: PT-FAKE1 IP change to 192.168.0.20 not '
          'confirmed, project card not updated';

      testWidgets('QA-094 the deadline passes: one warning line', (
        tester,
      ) async {
        final fake = FakeEasyntService(devices: [unit()]);
        await open(tester, fake, cards: [node('1', ip: '192.168.0.8')]);
        await switchOn(tester);
        await typeNet(tester, 'ip', '192.168.0.20');
        await _press(tester);

        final events = _container(tester).read(eventLogProvider);
        final hits = events.where((e) => e.message == line).toList();
        expect(hits, hasLength(1));
        expect(hits.single.severity, LogSeverity.warning);
        expect(hits.single.message, isNot(contains('B8208E0000F2')));
        expect(hits.single.message, isNot(contains('FAKESN0001')));
        expect(cardIps(tester), ['192.168.0.8']);
      });

      testWidgets('QA-085 Close during the check: the same line, once', (
        tester,
      ) async {
        final fake = FakeEasyntService(
          devices: [moved('192.168.0.20')],
          discoverDelay: const Duration(seconds: 2),
        );
        final popped = await open(
          tester,
          fake,
          cards: [node('1', ip: '192.168.0.8')],
        );
        await switchOn(tester);
        await typeNet(tester, 'ip', '192.168.0.20');
        await tester.pump(const Duration(milliseconds: 400));
        await tester.tap(_submit);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        expect(_footerMessage(tester), 'Applied. Checking the projector');

        await tester.tap(_key('configure-cancel'));
        await tester.pumpAndSettle();
        await tester.pump(const Duration(seconds: 15));

        expect(popped.result!.rescan, isTrue);
        expect(logLines(tester).where((m) => m == line), hasLength(1));
        expect(cardIps(tester), ['192.168.0.8']);
      });

      testWidgets('QA-094 a confirmed change writes no such line', (
        tester,
      ) async {
        final fake = FakeEasyntService(devices: [moved('192.168.0.20')]);
        await open(tester, fake, cards: [node('1', ip: '192.168.0.8')]);
        await switchOn(tester);
        await typeNet(tester, 'ip', '192.168.0.20');
        await _press(tester);
        expect(logLines(tester), isNot(contains(line)));
      });

      const settingsLine =
          'Projector Network Setup: PT-FAKE1 network settings change not '
          'confirmed';
      const dhcpLine =
          'Projector Network Setup: PT-FAKE1 DHCP change not confirmed, '
          'project card not updated';

      void expectPlainLog(WidgetTester tester) {
        for (final m in logLines(tester)) {
          expect(m, isNot(contains(_currentPassword)));
          expect(m, isNot(contains('FAKESN0001')));
        }
        for (final e in _container(tester).read(eventLogProvider)) {
          if (e.message.contains('not confirmed')) {
            expect(e.severity, LogSeverity.warning);
            expect(e.message, isNot(contains('B8208E0000F2')));
          }
        }
      }

      testWidgets('an unconfirmed settings-only change (gateway) logs one '
          'warning line at the deadline', (tester) async {
        final fake = FakeEasyntService(devices: [unit()]);
        await open(tester, fake);
        await switchOn(tester);
        await typeNet(tester, 'gateway', '192.168.0.254');
        await _press(tester);

        expect(logLines(tester).where((m) => m == settingsLine), hasLength(1));
        expect(
          logLines(tester).where((m) => m.contains('IP change to')),
          isEmpty,
        );
        expectPlainLog(tester);
      });

      testWidgets('an unconfirmed DHCP change logs one warning line at the '
          'deadline', (tester) async {
        final fake = FakeEasyntService(devices: [unit()]);
        await open(tester, fake, cards: [node('1', ip: '192.168.0.8')]);
        await switchOn(tester);
        await tapVisible(tester, 'configure-dhcp-switch');
        await tester.pumpAndSettle();
        await _press(tester);

        expect(logLines(tester).where((m) => m == dhcpLine), hasLength(1));
        expect(cardIps(tester), ['192.168.0.8']);
        expectPlainLog(tester);
      });

      testWidgets('closing during the check of a DHCP or settings-only '
          'change logs its line once', (tester) async {
        for (final dhcp in [true, false]) {
          final fake = FakeEasyntService(
            devices: [unit()],
            discoverDelay: const Duration(seconds: 2),
          );
          await open(tester, fake);
          await switchOn(tester);
          if (dhcp) {
            await tapVisible(tester, 'configure-dhcp-switch');
            await tester.pumpAndSettle();
          } else {
            await typeNet(tester, 'gateway', '192.168.0.254');
          }
          await tester.pump(const Duration(milliseconds: 400));
          await tester.tap(_submit);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 200));
          expect(_footerMessage(tester), 'Applied. Checking the projector');

          final line = dhcp ? dhcpLine : settingsLine;
          await tester.tap(_key('configure-cancel'));
          await tester.pumpAndSettle();
          await tester.pump(const Duration(seconds: 15));
          expect(logLines(tester).where((m) => m == line), hasLength(1));
          expectPlainLog(tester);
        }
      });

      testWidgets('a confirmed settings-only or DHCP change writes no such '
          'line', (tester) async {
        final settings = easyntFakeDevice(
          status: EasyntAccountStatus.setUp,
          ip: '192.168.0.8',
          gateway: '192.168.0.254',
          dns1: '192.168.0.1',
        );
        final fake = FakeEasyntService(devices: [settings]);
        await open(tester, fake);
        await switchOn(tester);
        await typeNet(tester, 'gateway', '192.168.0.254');
        await _press(tester);
        expect(_footerMessage(tester), 'Network settings applied');
        expect(
          logLines(tester).where((m) => m.contains('not confirmed')),
          isEmpty,
        );
      });
    });

    /// Whether the text in the footer fits its two lines (no tooltip).
    bool footerFits(WidgetTester tester) => !tester
        .widget<CustomTooltip>(
          find.descendant(
            of: _key('configure-message'),
            matching: find.byType(CustomTooltip),
          ),
        )
        .enabled;

    /// Whether the message of [field] shows whole: its popover (open once the
    /// field is clicked) with every row painted in full, and the summary cell
    /// with no tooltip for cut text. The UI-R-106 popover has no slot to
    /// fill; this keeps the old "fits at 800 x 600" check.
    Future<bool> slotFits(WidgetTester tester, String field) async {
      await clickField(tester, field);
      final summaryTips = find
          .descendant(
            of: _key('configure-net-summary'),
            matching: find.byType(CustomTooltip),
          )
          .evaluate();
      final rows = find
          .descendant(
            of: _key('field-message-popover'),
            matching: find.byType(Text),
          )
          .evaluate();
      return summaryTips.every((e) => !(e.widget as CustomTooltip).enabled) &&
          rows.isNotEmpty &&
          rows.every(
            (e) => !(e.renderObject! as RenderParagraph).didExceedMaxLines,
          );
    }

    group(
      'QA-095 a move is confirmed by the IP and mask, the rest is said',
      () {
        const other = 'gateway or DNS not shown as set';

        testWidgets(
          'QA-095 a unit at the new IP and mask with its old DNS: the '
          'card follows, in a warning, with the log line saying so',
          (tester) async {
            final fake = FakeEasyntService(devices: [moved('192.168.0.20')]);
            await open(tester, fake, cards: [node('1', ip: '192.168.0.8')]);
            await switchOn(tester);
            await typeNet(tester, 'ip', '192.168.0.20');
            await typeNet(tester, 'dns1', '192.168.0.53');
            await _press(tester);

            expect(
              _footerMessage(tester),
              'Now at 192.168.0.20. Project card updated. '
              'Gateway or DNS not shown as set',
            );
            expect(cardIps(tester), ['192.168.0.20']);
            expect(
              logLines(tester),
              contains(
                'Projector Network Setup: PT-FAKE1 IP changed from 192.168.0.8 '
                'to 192.168.0.20, project card updated, $other',
              ),
            );
            final icon = tester.widget<Icon>(
              find.descendant(
                of: _key('configure-message'),
                matching: find.byType(Icon),
              ),
            );
            expect(
              icon.color,
              AppStatusColors.of(tester.element(_dialog)).warning,
            );
            expect(footerFits(tester), isTrue);
          },
        );

        testWidgets(
          'QA-095 a settings-only change keeps the full rule: the old '
          'DNS is not applied',
          (tester) async {
            final fake = FakeEasyntService(devices: [unit()]);
            await open(tester, fake);
            await switchOn(tester);
            await typeNet(tester, 'dns1', '192.168.0.53');
            await _press(tester);
            expect(
              _footerMessage(tester),
              'The projector still reports the old network settings.',
            );
          },
        );
      },
    );

    group('QA-096 a held Enter does not close the result', () {
      testWidgets('QA-096 Enter held from the field through the result', (
        tester,
      ) async {
        final fake = FakeEasyntService(devices: [moved('192.168.0.20')]);
        final popped = await open(
          tester,
          fake,
          cards: [node('1', ip: '192.168.0.8')],
        );
        await switchOn(tester);
        await clickField(tester, 'ip');
        await typeNet(tester, 'ip', '192.168.0.20');
        await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();

        expect(_key('configure-close'), findsOneWidget);
        expect(focused(), 'configure-close');
        for (var i = 0; i < 3; i++) {
          await tester.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
          await tester.pump(const Duration(milliseconds: 30));
        }
        expect(popped.done, isFalse, reason: 'the repeats pressed Close');

        // Let go, press again on purpose.
        await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
        await tester.pump(const Duration(milliseconds: 600));
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(popped.done, isTrue);
      });
    });

    group('QA-097 what can never become an address shows at once', () {
      for (final text in [
        '192.168.0.1/24',
        '192.168.0.300',
        '010.0.0.1',
        '192.168.0.20 ',
        '1.2.3.4.5',
        'abc',
        '192..1',
      ]) {
        testWidgets('QA-097 "$text" in the IP address', (tester) async {
          await open(tester, FakeEasyntService(devices: [unit()]));
          await switchOn(tester);
          await clickField(tester, 'ip');
          await typeNet(tester, 'ip', text);
          expect(note(tester, 'ip'), kEasyntAddressError);
          expect(_canSubmit(tester), isFalse);
        });
      }

      for (final text in ['', '1', '192.', '192.168.', '192.168.0.', '0']) {
        testWidgets('QA-097 "$text" is still being typed', (tester) async {
          await open(tester, FakeEasyntService(devices: [unit()]));
          await switchOn(tester);
          await clickField(tester, 'ip');
          await typeNet(tester, 'ip', text);
          expect(note(tester, 'ip'), isNull);
        });
      }

      testWidgets('QA-097 a mask that can never be one shows at once, one '
          'being typed does not', (tester) async {
        await open(tester, FakeEasyntService(devices: [unit()]));
        await switchOn(tester);
        await clickField(tester, 'mask');
        for (final text in ['255.', '255.255.', '255.255.255.', '128']) {
          await typeNet(tester, 'mask', text);
          expect(note(tester, 'mask'), isNull, reason: text);
        }
        for (final text in ['255.0.255.0', '255.255.255.255', '0.0.0.0', 'x']) {
          await typeNet(tester, 'mask', text);
          expect(note(tester, 'mask'), kEasyntMaskError, reason: text);
        }
      });
    });

    group('UI-R-107 leaving a field any way counts', () {
      testWidgets('UI-R-107 a click elsewhere in the dialog', (tester) async {
        await open(tester, FakeEasyntService(devices: [unit()]));
        await switchOn(tester);
        await clickField(tester, 'dns1');
        await typeNet(tester, 'dns1', '8.8.');
        expect(note(tester, 'dns1'), isNull);

        await click(tester, find.text('IP address, subnet, gateway, DNS'));
        await tester.pump();
        expect(note(tester, 'dns1'), kEasyntAddressError);
      });

      testWidgets('UI-R-107 Tab from the last field to Cancel', (tester) async {
        await open(tester, FakeEasyntService(devices: [unit()]));
        await switchOn(tester);
        await clickField(tester, 'dns2');
        await typeNet(tester, 'dns2', '8.8.');
        expect(note(tester, 'dns2'), isNull);

        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        expect(focused(), 'configure-cancel');
        expect(note(tester, 'dns2'), kEasyntAddressError);
      });

      for (final closer in ['Cancel', 'the cross']) {
        testWidgets('UI-R-107 a click on $closer never paints a message on '
            'the way out', (tester) async {
          final popped = await open(
            tester,
            FakeEasyntService(devices: [unit()]),
          );
          await switchOn(tester);
          await clickField(tester, 'ip');
          await typeNet(tester, 'ip', '192.168.0.');
          await typeNet(tester, 'dns1', '8.8.');
          expect(note(tester, 'dns1'), isNull);
          // Past the double-click guard of the open dialog.
          await tester.pump(const Duration(milliseconds: 600));

          final target = closer == 'Cancel'
              ? _key('configure-cancel')
              : find.descendant(
                  of: find.byType(DialogTitleBar),
                  matching: find.byType(IconButton),
                );
          final gesture = await tester.startGesture(
            tester.getCenter(target),
            kind: PointerDeviceKind.mouse,
          );
          await tester.pump();
          expect(note(tester, 'dns1'), isNull, reason: 'pointer down');
          await gesture.up();
          // Frame by frame until the dialog is gone: no message in any.
          for (var i = 0; i < 40 && !popped.done; i++) {
            if (_dialog.evaluate().isNotEmpty) {
              expect(note(tester, 'dns1'), isNull, reason: 'frame $i');
              expect(note(tester, 'ip'), isNull, reason: 'frame $i');
            }
            await tester.pump(const Duration(milliseconds: 16));
          }
          expect(popped.done, isTrue);
        });
      }

      for (final closer in ['Cancel', 'the cross']) {
        testWidgets('UI-R-108 the focused field shows no message in the '
            'frame after a click on $closer', (tester) async {
          await open(tester, FakeEasyntService(devices: [unit()]));
          await switchOn(tester);
          await clickField(tester, 'ip');
          await typeNet(tester, 'ip', '192.168.');
          await tester.pump(const Duration(milliseconds: 600));
          expect(note(tester, 'ip'), isNull);

          final target = closer == 'Cancel'
              ? _key('configure-cancel')
              : find.descendant(
                  of: find.byType(DialogTitleBar),
                  matching: find.byType(IconButton),
                );
          await tester.tap(target, kind: PointerDeviceKind.mouse);
          await tester.pump();
          if (_dialog.evaluate().isNotEmpty) {
            expect(note(tester, 'ip'), isNull);
          }
        });
      }

      testWidgets('UI-R-107 a click on the disabled Configure shows every '
          'message and sends nothing', (tester) async {
        final fake = FakeEasyntService(devices: [unit()]);
        await open(tester, fake);
        await switchOn(tester);
        await clickField(tester, 'ip');
        await typeNet(tester, 'ip', '192.168.0.');
        await typeNet(tester, 'dns1', '1.2.');
        expect(_canSubmit(tester), isFalse);

        await click(tester, _submit);
        await tester.pump();
        expect(note(tester, 'ip'), kEasyntAddressError);
        expect(note(tester, 'dns1'), kEasyntAddressError);
        expect(fake.setCalls, isEmpty);
      });
    });

    group('UI-R-105 no placeholder on a disabled field', () {
      String? hint(WidgetTester tester, String field) => tester
          .widget<TextField>(_key('configure-net-$field'))
          .decoration!
          .hintText;

      testWidgets('UI-R-105 with DHCP on', (tester) async {
        await _open(tester, FakeEasyntService(), _notSetUp());
        await switchOn(tester);
        for (final f in ['gateway', 'dns1', 'dns2']) {
          expect(hint(tester, f), '0.0.0.0', reason: f);
        }
        await tapVisible(tester, 'configure-dhcp-switch');
        await tester.pumpAndSettle();
        for (final f in ['gateway', 'dns1', 'dns2']) {
          expect(hint(tester, f), isNull, reason: f);
        }
      });

      testWidgets('UI-R-105 while the SET is out and in the result', (
        tester,
      ) async {
        final gate = Completer<void>();
        final fake = _ScriptedService(
          devices: [easyntFakeDevice(ip: '192.168.0.20')],
          gate: gate,
        );
        await _open(tester, fake, _notSetUp());
        await _fillNewAccount(tester);
        await switchOn(tester);
        await typeNet(tester, 'ip', '192.168.0.20');
        await tester.pump(const Duration(milliseconds: 400));
        await tester.tap(_submit);
        await tester.pump();
        for (final f in ['gateway', 'dns1', 'dns2']) {
          expect(hint(tester, f), isNull, reason: 'sending $f');
        }
        gate.complete();
        await tester.pumpAndSettle();
        expect(_key('configure-close'), findsOneWidget);
        for (final f in ['gateway', 'dns1', 'dns2']) {
          expect(hint(tester, f), isNull, reason: 'done $f');
        }
      });
    });

    testWidgets('MISS 1 a static IP in 169.254.0.0/16 is warned about, not '
        'blocked', (tester) async {
      await open(tester, FakeEasyntService(devices: [unit()]));
      await switchOn(tester);
      await typeNet(tester, 'ip', '169.254.10.20');
      await typeNet(tester, 'mask', '255.255.0.0');
      // It says more than "another subnet", so that one is not added.
      expect(note(tester, 'ip'), kEasyntLinkLocalWarning);
      expect(_canSubmit(tester), isTrue);
    });

    testWidgets('MISS 3 the account-now-set-up result focuses Close', (
      tester,
    ) async {
      final fake = _ScriptedService(
        setResult: _attempt(EasyntSetStatus.accountNowSetUp),
      );
      await _open(tester, fake, _notSetUp());
      await _fillNewAccount(tester);
      await _press(tester);
      await tester.pump();
      expect(_key('configure-close'), findsOneWidget);
      expect(focused(), 'configure-close');
    });

    group('MISS 6 the second click of a double click never lands on Close', () {
      testWidgets('K1 Configure, then a fast result, then the second click '
          'in the same rect', (tester) async {
        final fake = FakeEasyntService(devices: [moved('192.168.0.20')]);
        final popped = await open(
          tester,
          fake,
          cards: [node('1', ip: '192.168.0.8')],
        );
        await switchOn(tester);
        await typeNet(tester, 'ip', '192.168.0.20');
        await tester.pump(const Duration(milliseconds: 400));

        final at = tester.getCenter(_submit);
        await click(tester, _submit);
        await tester.pump(const Duration(milliseconds: 50));
        expect(_key('configure-close'), findsOneWidget);
        // The second click of the double click, 400 ms after the first.
        await tester.pump(const Duration(milliseconds: 350));
        final gesture = await tester.startGesture(
          at,
          kind: PointerDeviceKind.mouse,
        );
        await gesture.up();
        await tester.pump();
        expect(popped.done, isFalse, reason: 'the double click closed it');

        // A click after the interval does.
        await tester.pump(const Duration(milliseconds: 600));
        await click(tester, _key('configure-close'));
        await tester.pumpAndSettle();
        expect(popped.done, isTrue);
      });
    });

    group(
      'MISS 7 every result and field message fits its slot at 800 x 600',
      () {
        const small = Size(800, 600);

        testWidgets('results of a confirmed move', (tester) async {
          // Card followed.
          var fake = FakeEasyntService(devices: [moved('192.168.0.20')]);
          await open(
            tester,
            fake,
            cards: [node('1', ip: '192.168.0.8')],
            window: small,
          );
          await switchOn(tester);
          await typeNet(tester, 'ip', '192.168.0.20');
          await _press(tester);
          expect(
            _footerMessage(tester),
            'Now at 192.168.0.20. Project card updated',
          );
          expect(footerFits(tester), isTrue);

          // Card followed, DNS not shown.
          fake = FakeEasyntService(devices: [moved('192.168.0.20')]);
          await open(
            tester,
            fake,
            cards: [node('1', ip: '192.168.0.8')],
            window: small,
          );
          await switchOn(tester);
          await typeNet(tester, 'ip', '192.168.0.20');
          await typeNet(tester, 'dns1', '192.168.0.53');
          await _press(tester);
          expect(footerFits(tester), isTrue, reason: _footerMessage(tester));

          // Two units on the old address, DNS not shown: the longest line.
          final twin = easyntFakeDevice(mac: 'B8208E0000F9', ip: '192.168.0.8');
          fake = FakeEasyntService(devices: [moved('192.168.0.20')]);
          await open(
            tester,
            fake,
            found: [unit(), twin],
            cards: [node('1', ip: '192.168.0.8')],
            window: small,
          );
          await switchOn(tester);
          await typeNet(tester, 'ip', '192.168.0.20');
          await typeNet(tester, 'dns1', '192.168.0.53');
          await _press(tester);
          expect(
            _footerMessage(tester),
            'Now at 192.168.0.20. Card not updated: several projectors used '
            '192.168.0.8. Gateway or DNS not shown as set',
          );
          expect(footerFits(tester), isTrue, reason: _footerMessage(tester));

          // A card already at the new address.
          fake = FakeEasyntService(devices: [moved('192.168.0.20')]);
          await open(
            tester,
            fake,
            cards: [
              node('1', ip: '192.168.0.8'),
              node('2', ip: '192.168.0.20'),
            ],
            window: small,
          );
          await switchOn(tester);
          await typeNet(tester, 'ip', '192.168.0.20');
          await _press(tester);
          expect(
            _footerMessage(tester),
            'Now at 192.168.0.20. Card not updated: 192.168.0.20 is already in '
            'the project',
          );
          expect(footerFits(tester), isTrue, reason: _footerMessage(tester));
        });

        testWidgets('results that were not confirmed', (tester) async {
          // DHCP answered with a link-local address.
          final linkLocal = easyntFakeDevice(
            status: EasyntAccountStatus.setUp,
            ip: '169.254.10.20',
            mask: '255.255.0.0',
            gateway: '192.168.0.1',
            dns1: '192.168.0.1',
            dhcp: true,
          );
          var fake = FakeEasyntService(devices: [linkLocal]);
          await open(tester, fake, window: small);
          await switchOn(tester);
          await tapVisible(tester, 'configure-dhcp-switch');
          await tester.pumpAndSettle();
          await _press(tester);
          expect(footerFits(tester), isTrue, reason: _footerMessage(tester));

          // Not found at the new address, and the old settings still shown.
          fake = FakeEasyntService(devices: [unit()]);
          await open(tester, fake, window: small);
          await switchOn(tester);
          await typeNet(tester, 'ip', '192.168.0.20');
          await _press(tester);
          expect(footerFits(tester), isTrue, reason: _footerMessage(tester));

          fake = FakeEasyntService(devices: [unit()]);
          await open(tester, fake, window: small);
          await switchOn(tester);
          await typeNet(tester, 'gateway', '192.168.0.254');
          await _press(tester);
          expect(footerFits(tester), isTrue, reason: _footerMessage(tester));

          // DHCP seen with an address.
          fake = FakeEasyntService(
            devices: [moved('192.168.0.31', dhcp: true)],
          );
          await open(tester, fake, window: small);
          await switchOn(tester);
          await tapVisible(tester, 'configure-dhcp-switch');
          await tester.pumpAndSettle();
          await _press(tester);
          expect(footerFits(tester), isTrue, reason: _footerMessage(tester));
        });

        testWidgets('every field message at 800 x 600', (tester) async {
          final other = easyntFakeDevice(
            mac: 'B8208E0000F9',
            model: 'PT-FAKE2',
            ip: '192.168.0.30',
          );
          await open(
            tester,
            FakeEasyntService(devices: [unit()]),
            found: [other],
            cards: [node('1', ip: '192.168.0.8')],
            window: small,
          );
          await switchOn(tester);

          for (final (gateway, message) in [
            ('192.168.0.20', kEasyntGatewayIsUnitError),
            ('192.168.0.0', 'This is the network address of the subnet'),
            ('192.168.0.255', 'This is the broadcast address of the subnet'),
            ('127.0.0.1', 'A projector cannot use this address'),
            ('10.0.0.1', kEasyntGatewayOutsideWarning),
          ]) {
            await typeNet(tester, 'ip', '192.168.0.20');
            await typeNet(tester, 'gateway', gateway);
            expect(note(tester, 'gateway'), message, reason: gateway);
            expect(await slotFits(tester, 'gateway'), isTrue, reason: message);
          }
          await typeNet(tester, 'gateway', '192.168.0.1');
          await typeNet(tester, 'dns1', '224.0.0.1');
          expect(await slotFits(tester, 'dns1'), isTrue);
          await typeNet(tester, 'dns1', '192.168.0.1');

          // The IP slot with each of its warnings.
          await typeNet(tester, 'ip', '192.168.0.30');
          expect(note(tester, 'ip'), contains('Also used by PT-FAKE2'));
          expect(await slotFits(tester, 'ip'), isTrue);
          await typeNet(tester, 'ip', '169.254.10.20');
          await typeNet(tester, 'mask', '255.255.0.0');
          expect(note(tester, 'ip'), contains('Link-local address'));
          expect(await slotFits(tester, 'ip'), isTrue);
          await typeNet(tester, 'ip', '192.168.0.5');
          await typeNet(tester, 'mask', '255.255.255.0');
          expect(note(tester, 'ip'), kEasyntPcAddressWarning);
          expect(await slotFits(tester, 'ip'), isTrue);
          await typeNet(tester, 'ip', '192.168.0.255');
          expect(await slotFits(tester, 'ip'), isTrue);
          await tester.testTextInput.receiveAction(TextInputAction.done);
          await tester.pump();
          await typeNet(tester, 'mask', '255.0.255.0');
          await tester.testTextInput.receiveAction(TextInputAction.done);
          await tester.pump();
          expect(await slotFits(tester, 'mask'), isTrue);
          expect(tester.takeException(), isNull);
        });
      },
    );

    group('MISS 8 a check that throws leaves the dialog usable', () {
      testWidgets('a known error: a message, a rescan result, one log line', (
        tester,
      ) async {
        final fake = _ThrowingDiscover(const SocketException('no route'));
        final popped = await open(
          tester,
          fake,
          cards: [node('1', ip: '192.168.0.8')],
        );
        await switchOn(tester);
        await typeNet(tester, 'ip', '192.168.0.20');
        await _press(tester);

        expect(
          _footerMessage(tester),
          'Applied, but the check failed: no route',
        );
        expect(_key('configure-close'), findsOneWidget);
        expect(focused(), 'configure-close');
        expect(
          logLines(tester).where((m) => m.contains('check failed')),
          hasLength(1),
        );
        expect(cardIps(tester), ['192.168.0.8']);
        await tester.pump(const Duration(milliseconds: 600));
        await click(tester, _key('configure-close'));
        await tester.pumpAndSettle();
        expect(popped.result!.rescan, isTrue);
      });

      testWidgets('an unknown error also reaches the app', (tester) async {
        final fake = _ThrowingDiscover(StateError('boom'));
        await open(tester, fake);
        await switchOn(tester);
        await typeNet(tester, 'gateway', '192.168.0.254');
        Object? uncaught;
        await runZonedGuarded(() => _press(tester), (e, _) => uncaught = e);
        await tester.pumpAndSettle();
        expect(uncaught, isA<StateError>());
        expect(_footerMessage(tester), startsWith('Applied, but the check'));
        expect(_key('configure-close'), findsOneWidget);
      });
    });

    group('UI-R-106 field messages show in a popover over the field', () {
      final other = easyntFakeDevice(
        mac: 'B8208E0000F9',
        model: 'PT-FAKE2',
        ip: '10.0.0.50',
      );
      const inUse = 'Also used by PT-FAKE2 (10.0.0.50)';
      const fields = ['ip', 'mask', 'gateway', 'dns1', 'dns2'];

      Finder popover() => _key('field-message-popover');
      Finder summary() => _key('configure-net-summary');
      Finder anchorOf(String f) => _key('configure-net-$f-message');
      Finder inPopover(String text) =>
          find.descendant(of: popover(), matching: find.text(text));

      /// The mouse, parked away from every field.
      Future<TestGesture> mouse(WidgetTester tester) async {
        final gesture = await tester.createGesture(
          kind: PointerDeviceKind.mouse,
        );
        await gesture.addPointer(location: const Offset(1, 1));
        addTearDown(gesture.removePointer);
        await tester.pump();
        return gesture;
      }

      /// 10.0.0.50 is on another subnet than this PC and used by PT-FAKE2, and
      /// the unit's own gateway is outside it: three warnings on two fields,
      /// the IP address focused.
      Future<TestGesture> warnAll(
        WidgetTester tester, {
        Size window = const Size(1600, 1000),
        ThemeData? theme,
      }) async {
        await open(
          tester,
          FakeEasyntService(devices: [unit()]),
          found: [other],
          window: window,
          theme: theme,
        );
        // The mouse is added before any click: a pointer added after clicks
        // is a second one for the same device.
        final pointer = await mouse(tester);
        await switchOn(tester);
        await typeNet(tester, 'ip', '10.0.0.50');
        await tester.pump();
        return pointer;
      }

      List<String> summaryLines(WidgetTester tester) => [
        for (final e
            in find
                .descendant(of: summary(), matching: find.byType(Text))
                .evaluate())
          (e.widget as Text).data!,
      ];

      bool summaryFits(WidgetTester tester) => find
          .descendant(of: summary(), matching: find.byType(CustomTooltip))
          .evaluate()
          .every((e) => !(e.widget as CustomTooltip).enabled);

      OutlineInputBorder border(
        WidgetTester tester,
        String field, {
        bool focused = false,
      }) {
        final d = tester
            .widget<TextField>(_key('configure-net-$field'))
            .decoration!;
        return (focused ? d.focusedBorder : d.enabledBorder)!
            as OutlineInputBorder;
      }

      Finder iconIn(String field, IconData icon) =>
          find.descendant(of: anchorOf(field), matching: find.byIcon(icon));

      Rect viewport(WidgetTester tester) => tester.getRect(
        find.descendant(of: _dialog, matching: find.byType(Scrollable)).first,
      );

      ScrollPosition scroll(WidgetTester tester) => tester
          .state<ScrollableState>(
            find
                .descendant(of: _dialog, matching: find.byType(Scrollable))
                .first,
          )
          .position;

      /// Every field's rect and the summary's, relative to the card.
      Map<String, Rect> layout(WidgetTester tester) {
        final origin = tester.getTopLeft(_key('configure-network-card'));
        return {
          for (final f in fields)
            f: tester.getRect(_key('configure-net-$f')).shift(-origin),
          'summary': tester.getRect(summary()).shift(-origin),
        };
      }

      void sameLayout(Map<String, Rect> a, Map<String, Rect> b, String why) {
        for (final k in b.keys) {
          expect(a[k]!.left, closeTo(b[k]!.left, 0.01), reason: '$k $why');
          expect(a[k]!.top, closeTo(b[k]!.top, 0.01), reason: '$k $why');
          expect(a[k]!.width, closeTo(b[k]!.width, 0.01), reason: '$k $why');
          expect(a[k]!.height, closeTo(b[k]!.height, 0.01), reason: '$k $why');
        }
      }

      testWidgets('UI-R-106 the network card is dense and keeps its size when '
          'problems appear', (tester) async {
        for (final window in [const Size(1280, 720), const Size(800, 600)]) {
          for (final theme in [AppTheme.darkTheme, AppTheme.lightTheme]) {
            final why = '${window.width} ${theme.brightness}';
            await open(
              tester,
              FakeEasyntService(devices: [unit()]),
              found: [other],
              window: window,
              theme: theme,
            );
            await switchOn(tester);
            final card = _key('configure-network-card');
            final clean = layout(tester);
            final height = tester.getSize(card).height;
            // The board: 374 px, rows every 76, no reserved message lines.
            expect(height, closeTo(374, 2), reason: why);
            expect(clean['gateway']!.top - clean['ip']!.top, closeTo(76, 1));
            expect(clean['dns2']!.top - clean['gateway']!.top, closeTo(76, 1));
            expect(tester.getSize(summary()), const Size(231, 64));

            // A warning, several warnings, an error: nothing moves.
            await typeNet(tester, 'ip', '10.0.0.50');
            await tester.pump();
            sameLayout(layout(tester), clean, 'warnings $why');
            expect(tester.getSize(card).height, height);
            await typeNet(tester, 'mask', '255.0.255.0');
            await tester.pump();
            sameLayout(layout(tester), clean, 'error $why');
            expect(tester.getSize(card).height, height);
            await typeNet(tester, 'dns1', 'x');
            await typeNet(tester, 'mask', '255.255.255.0');
            await typeNet(tester, 'ip', '192.168.0.8');
            await typeNet(tester, 'dns1', '192.168.0.1');
            await tester.pump();
            sameLayout(layout(tester), clean, 'back $why');
            expect(tester.getSize(card).height, height);
            await tester.pumpWidget(const SizedBox());
          }
        }
      });

      testWidgets('UI-R-106 a field with a problem has its border and icon, '
          'the label is red only for an error', (tester) async {
        await warnAll(tester);
        final context = tester.element(_key('configure-net-ip'));
        final warning = AppStatusColors.of(context).warning;
        final error = Theme.of(context).colorScheme.error;
        // Warning: amber border, 2 px with the focus, the warning icon.
        expect(border(tester, 'ip', focused: true).borderSide.color, warning);
        expect(border(tester, 'ip', focused: true).borderSide.width, 2);
        expect(border(tester, 'gateway').borderSide.color, warning);
        expect(border(tester, 'gateway').borderSide.width, 1);
        expect(iconIn('ip', Icons.warning_amber_rounded), findsOneWidget);
        expect(iconIn('gateway', Icons.warning_amber_rounded), findsOneWidget);
        // A clean field keeps its slot and shows nothing in it.
        expect(
          find.descendant(of: anchorOf('mask'), matching: find.byType(Icon)),
          findsNothing,
        );
        expect(
          tester.widget<Text>(find.text('IP address')).style!.color,
          isNot(error),
        );

        await typeNet(tester, 'mask', '255.0.255.0');
        await tester.pump();
        expect(border(tester, 'mask', focused: true).borderSide.color, error);
        expect(border(tester, 'mask').borderSide.color, error);
        expect(iconIn('mask', Icons.error_outline), findsOneWidget);
        expect(
          tester.widget<Text>(find.text('Subnet mask')).style!.color,
          error,
        );
      });

      testWidgets('UI-R-106 a focused field with a problem shows its popover '
          'above the label', (tester) async {
        await warnAll(tester);
        expect(popover(), findsOneWidget);
        final pop = tester.getRect(popover());
        final field = tester.getRect(anchorOf('ip'));
        expect(pop.bottom, closeTo(field.top - 6, 0.6));
        expect(pop.left, closeTo(field.left, 0.6));
        // The longer row wraps at the 320 px maximum, nothing is cut.
        expect(pop.width, closeTo(320, 0.6));
        expect(pop.overlaps(tester.getRect(_key('configure-net-ip'))), isFalse);
        for (final text in [inUse, kEasyntOtherSubnetWarning]) {
          expect(inPopover(text), findsOneWidget, reason: text);
          final paragraph = tester.renderObject<RenderParagraph>(
            inPopover(text),
          );
          expect(paragraph.didExceedMaxLines, isFalse);
          final box = tester.getRect(inPopover(text));
          expect(box.left, greaterThanOrEqualTo(pop.left));
          expect(box.right, lessThanOrEqualTo(pop.right));
          expect(box.top, greaterThanOrEqualTo(pop.top));
          expect(box.bottom, lessThanOrEqualTo(pop.bottom));
        }
        // One row per message, in the check's order, each with its icon.
        expect(
          tester.getTopLeft(inPopover(inUse)).dy,
          lessThan(tester.getTopLeft(inPopover(kEasyntOtherSubnetWarning)).dy),
        );
        expect(
          find.descendant(
            of: popover(),
            matching: find.byIcon(Icons.warning_amber_rounded),
          ),
          findsNWidgets(2),
        );
        // It ignores the pointer and no screen reader reads it.
        expect(
          tester
              .widget<IgnorePointer>(
                find
                    .ancestor(
                      of: popover(),
                      matching: find.byType(IgnorePointer),
                    )
                    .first,
              )
              .ignoring,
          isTrue,
        );
        expect(
          tester
              .widget<ExcludeSemantics>(
                find
                    .ancestor(
                      of: popover(),
                      matching: find.byType(ExcludeSemantics),
                    )
                    .first,
              )
              .excluding,
          isTrue,
        );

        // The right column lines up on the right edge; a short message takes
        // the field's width.
        await typeNet(tester, 'mask', '255.0.255.0');
        await tester.pump();
        final maskPop = tester.getRect(popover());
        final maskField = tester.getRect(anchorOf('mask'));
        expect(maskPop.right, closeTo(maskField.right, 0.6));
        expect(maskPop.width, closeTo(231, 0.6));
        expect(maskPop.bottom, closeTo(maskField.top - 6, 0.6));
        expect(inPopover(kEasyntMaskError), findsOneWidget);
      });

      testWidgets('UI-R-106 hover opens after 300 ms and closes 100 ms after '
          'leaving; focus wins', (tester) async {
        final pointer = await warnAll(tester);
        // The focus goes to a clean field, so the hover decides.
        await clickField(tester, 'dns2');
        await tester.pump();
        expect(popover(), findsNothing);

        await pointer.moveTo(tester.getCenter(_key('configure-net-gateway')));
        await tester.pump(const Duration(milliseconds: 299));
        expect(popover(), findsNothing);
        await tester.pump(const Duration(milliseconds: 1));
        expect(popover(), findsOneWidget);
        expect(inPopover(kEasyntGatewayOutsideWarning), findsOneWidget);

        await pointer.moveTo(const Offset(1, 1));
        await tester.pump(const Duration(milliseconds: 99));
        expect(popover(), findsOneWidget);
        await tester.pump(const Duration(milliseconds: 1));
        expect(popover(), findsNothing);

        // Back to a field with a problem: its own popover while hovered;
        // focus on another one with a problem takes it over.
        await clickField(tester, 'ip');
        await tester.pump();
        expect(inPopover(inUse), findsOneWidget);
        await pointer.moveTo(tester.getCenter(_key('configure-net-gateway')));
        await tester.pump(const Duration(milliseconds: 400));
        expect(popover(), findsOneWidget);
        expect(inPopover(inUse), findsOneWidget);
        expect(inPopover(kEasyntGatewayOutsideWarning), findsNothing);
      });

      testWidgets('UI-R-106 only one popover at a time', (tester) async {
        final pointer = await warnAll(tester);
        await clickField(tester, 'dns2');
        await tester.pump();
        await pointer.moveTo(tester.getCenter(_key('configure-net-ip')));
        await tester.pump(const Duration(milliseconds: 300));
        expect(inPopover(inUse), findsOneWidget);

        await pointer.moveTo(tester.getCenter(_key('configure-net-gateway')));
        for (var i = 0; i < 16; i++) {
          await tester.pump(const Duration(milliseconds: 50));
          expect(
            popover().evaluate().length,
            lessThanOrEqualTo(1),
            reason: 'step $i',
          );
        }
        expect(inPopover(kEasyntGatewayOutsideWarning), findsOneWidget);
        expect(inPopover(inUse), findsNothing);
      });

      testWidgets('UI-R-106 the popover flips below when above would cover the '
          'focused field', (tester) async {
        await open(
          tester,
          FakeEasyntService(devices: [unit()]),
          window: const Size(800, 600),
        );
        final pointer = await mouse(tester);
        await switchOn(tester);
        await typeNet(tester, 'gateway', '192.168.1.1');
        await clickField(tester, 'ip');
        await tester.pump();
        expect(popover(), findsNothing);

        await pointer.moveTo(tester.getCenter(_key('configure-net-gateway')));
        await tester.pump(const Duration(milliseconds: 300));
        expect(popover(), findsOneWidget);
        final pop = tester.getRect(popover());
        final gateway = tester.getRect(anchorOf('gateway'));
        final input = tester.getRect(_key('configure-net-gateway'));
        expect(pop.top, closeTo(input.bottom + 6, 0.6));
        expect(pop.left, closeTo(gateway.left, 0.6));
        expect(pop.overlaps(tester.getRect(anchorOf('ip'))), isFalse);
        final body = viewport(tester);
        expect(pop.top, greaterThanOrEqualTo(body.top));
        expect(pop.bottom, lessThanOrEqualTo(body.bottom));
      });

      testWidgets('UI-R-106 a popover is never clipped by the body, and goes '
          'when its field leaves the view (800 x 600)', (tester) async {
        await open(
          tester,
          FakeEasyntService(devices: [unit()]),
          found: [other],
          window: const Size(800, 600),
        );
        await switchOn(tester);
        await typeNet(tester, 'ip', '10.0.0.50');
        await typeNet(tester, 'dns1', 'x');
        await typeNet(tester, 'dns2', '1.2.3.300');
        final pointer = await mouse(tester);
        final position = scroll(tester);

        var seen = 0;
        for (final offset in [0.0, 120.0, 240.0, position.maxScrollExtent]) {
          for (final f in ['ip', 'gateway', 'dns1', 'dns2']) {
            position.jumpTo(offset.clamp(0.0, position.maxScrollExtent));
            await tester.pump();
            final input = tester.getRect(_key('configure-net-$f'));
            final body = viewport(tester);
            if (input.top < body.top || input.bottom > body.bottom) continue;
            await click(tester, _key('configure-net-$f'));
            await tester.pump();
            await pointer.moveTo(const Offset(1, 1));
            if (popover().evaluate().isEmpty) continue;
            seen++;
            final pop = tester.getRect(popover());
            final now = viewport(tester);
            expect(
              pop.top,
              greaterThanOrEqualTo(now.top - 0.5),
              reason: '$f $offset',
            );
            expect(
              pop.bottom,
              lessThanOrEqualTo(now.bottom + 0.5),
              reason: '$f $offset',
            );
            expect(pop.left, greaterThanOrEqualTo(now.left));
            expect(pop.right, lessThanOrEqualTo(now.right));
            expect(
              pop.overlaps(tester.getRect(_key('configure-net-$f'))),
              isFalse,
            );
          }
        }
        expect(seen, greaterThan(3));

        // The field leaves the view: the popover goes, and comes back with it.
        await click(tester, _key('configure-net-ip'));
        await tester.pump();
        expect(popover(), findsOneWidget);
        position.jumpTo(0);
        await tester.pump();
        await tester.pump();
        expect(popover(), findsNothing);
      });

      testWidgets('UI-R-106 scrolling pixel by pixel through the flip point '
          'never paints the popover on the wrong side', (tester) async {
        await open(
          tester,
          FakeEasyntService(devices: [unit()]),
          found: [other],
          // Shorter than the app's own minimum: from 800 x 600 up a focused
          // field of this card always has room above (its label is 177 px
          // under the body's top at the end of the scroll), so only here does
          // scrolling carry it through the flip point.
          window: const Size(800, 400),
        );
        await switchOn(tester);
        await typeNet(tester, 'ip', '10.0.0.50');
        await tester.pump();
        expect(popover(), findsOneWidget);
        final position = scroll(tester);
        position.jumpTo(0);
        await tester.pump();
        // How far under the body's top the IP label is at offset 0.
        final rel0 =
            tester.getTopLeft(anchorOf('ip')).dy - viewport(tester).top;

        var above = 0;
        var below = 0;
        // From a label 140 px under the top to the end of the scroll.
        final from = (rel0 - 140).clamp(0.0, position.maxScrollExtent);
        final to = position.maxScrollExtent;
        for (var p = from.ceilToDouble(); p <= to; p += 1) {
          position.jumpTo(p);
          // One frame after the scroll: the very first one painted.
          await tester.pump();
          final pop = tester.getRect(popover());
          final field = tester.getRect(anchorOf('ip'));
          final body = viewport(tester);
          final why = 'offset $p, label ${field.top - body.top} under the top';
          expect(pop.overlaps(field), isFalse, reason: why);
          expect(pop.top, greaterThanOrEqualTo(body.top - 0.5), reason: why);
          expect(pop.bottom, lessThanOrEqualTo(body.bottom + 0.5), reason: why);
          // Above whenever it fits there, below only when it does not.
          final fitsAbove = field.top - 6 - pop.height >= body.top - 0.5;
          if (fitsAbove) {
            expect(pop.bottom, closeTo(field.top - 6, 0.6), reason: why);
            above++;
          } else {
            expect(pop.top, closeTo(field.bottom + 6, 0.6), reason: why);
            below++;
          }
        }
        // The range really runs through the flip.
        expect(above, greaterThan(10));
        expect(below, greaterThan(10));
      });

      testWidgets('UI-R-106 Esc closes the popover first, then the dialog', (
        tester,
      ) async {
        final popped = await open(
          tester,
          FakeEasyntService(devices: [unit()]),
          found: [other],
        );
        await switchOn(tester);
        await typeNet(tester, 'ip', '10.0.0.50');
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 600));
        expect(popover(), findsOneWidget);

        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pump();
        expect(popover(), findsNothing);
        expect(popped.done, isFalse);
        expect(_dialog, findsOneWidget);

        // Closed until the message changes or the field is focused again.
        await typeNet(tester, 'ip', '10.0.0.50');
        expect(popover(), findsNothing);
        await typeNet(tester, 'ip', '10.0.0.51');
        await tester.pump();
        expect(inPopover(kEasyntOtherSubnetWarning), findsOneWidget);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pump();
        expect(popover(), findsNothing);
        await click(tester, _key('configure-net-mask'));
        await tester.pump();
        await click(tester, _key('configure-net-ip'));
        await tester.pump();
        expect(popover(), findsOneWidget);

        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pump();
        expect(popped.done, isFalse);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(popped.done, isTrue);
      });

      testWidgets('UI-R-106 summary wording', (tester) async {
        await open(
          tester,
          FakeEasyntService(devices: [unit()]),
          found: [other],
        );
        await switchOn(tester);

        // No problem: the help text, by what the IP does.
        expect(summaryLines(tester), [
          'Discovery re-checks the settings by MAC.',
        ]);
        await typeNet(tester, 'ip', '192.168.0.20');
        expect(summaryLines(tester), [
          'The projector reconnects on the new address. Discovery re-checks '
              'it by MAC.',
        ]);
        await typeNet(tester, 'ip', '192.168.0.8');

        // One warning.
        await typeNet(tester, 'gateway', '10.0.0.1');
        expect(summaryLines(tester), [
          '1 warning',
          'Gateway: outside the subnet of the IP address',
        ]);
        expect(summaryFits(tester), isTrue);

        // Several warnings: a count, and where, with a count for a field that
        // has more than one.
        await typeNet(tester, 'gateway', '192.168.0.1');
        await typeNet(tester, 'ip', '10.0.0.50');
        expect(summaryLines(tester), [
          '3 warnings',
          'On IP address (2) and Gateway',
        ]);
        await typeNet(tester, 'gateway', '');

        // Link-local, in the owner's words.
        await typeNet(tester, 'ip', '169.254.10.20');
        await typeNet(tester, 'mask', '255.255.0.0');
        expect(summaryLines(tester), [
          '1 warning',
          'IP address: link-local, other devices may not reach it',
        ]);
        await typeNet(tester, 'mask', '255.255.255.0');
        await typeNet(tester, 'ip', '192.168.0.8');
        await typeNet(tester, 'gateway', '192.168.0.1');

        // The longest one-field text still fits the cell.
        await typeNet(tester, 'ip', '10.0.0.51');
        await typeNet(tester, 'gateway', '');
        expect(summaryLines(tester), [
          '1 warning',
          'IP address: this projector will be on another subnet than this PC',
        ]);
        expect(summaryFits(tester), isTrue);
        await typeNet(tester, 'ip', '192.168.0.8');
        await typeNet(tester, 'gateway', '192.168.0.1');

        // One error, and errors in several fields.
        await typeNet(tester, 'mask', '255.0.255.0');
        expect(summaryLines(tester), [
          '1 error: fix it to configure',
          'Subnet mask: enter a valid subnet mask',
        ]);
        await typeNet(tester, 'ip', '192.168.0.256');
        expect(summaryLines(tester), [
          '2 errors: fix them to configure',
          'In IP address and Subnet mask',
        ]);
        // The longest headline stays on its line, whole.
        expect(
          tester
              .renderObject<RenderParagraph>(
                find.text('2 errors: fix them to configure'),
              )
              .didExceedMaxLines,
          isFalse,
        );
        await typeNet(tester, 'ip', '192.168.0.8');
        await typeNet(tester, 'mask', '255.255.255.0');

        // While an error shows, the warnings leave the summary (they keep
        // their fields).
        await typeNet(tester, 'gateway', '10.0.0.1');
        await typeNet(tester, 'dns1', 'x');
        expect(summaryLines(tester), [
          '1 error: fix it to configure',
          'DNS 1: enter a valid IPv4 address',
        ]);
        expect(iconIn('gateway', Icons.warning_amber_rounded), findsOneWidget);
        await typeNet(tester, 'dns1', '192.168.0.1');
        await typeNet(tester, 'gateway', '192.168.0.1');

        // DHCP: the DHCP help, no borders, icons or popovers.
        await typeNet(tester, 'gateway', '10.0.0.1');
        await tapVisible(tester, 'configure-dhcp-switch');
        await tester.pumpAndSettle();
        expect(summaryLines(tester), [
          'The address comes from the DHCP server. '
              'Discovery re-checks it by MAC.',
        ]);
        for (final f in fields) {
          expect(
            find.descendant(of: anchorOf(f), matching: find.byType(Icon)),
            findsNothing,
            reason: f,
          );
        }
        final pointer = await mouse(tester);
        await pointer.moveTo(tester.getCenter(_key('configure-net-gateway')));
        await tester.pump(const Duration(milliseconds: 400));
        expect(popover(), findsNothing);
      });

      testWidgets('UI-R-106 the summary cell is the same size in every state '
          'and fits its text at 800 x 600', (tester) async {
        await open(
          tester,
          FakeEasyntService(devices: [unit()]),
          found: [other],
          window: const Size(800, 600),
        );
        await switchOn(tester);
        for (final (field, text) in [
          ('ip', '192.168.0.20'),
          ('ip', '10.0.0.50'),
          ('ip', '169.254.10.20'),
          ('mask', '255.0.255.0'),
          ('dns1', 'x'),
        ]) {
          await typeNet(tester, field, text);
          expect(tester.getSize(summary()), const Size(231, 64), reason: text);
          expect(summaryFits(tester), isTrue, reason: text);
        }
      });

      testWidgets('UI-R-106 a click on the disabled Configure scrolls the '
          'summary into view without moving focus', (tester) async {
        final fake = FakeEasyntService(devices: [unit()]);
        await open(tester, fake, window: const Size(800, 600));
        await switchOn(tester);
        await clickField(tester, 'ip');
        await typeNet(tester, 'ip', '192.168.0.');
        scroll(tester).jumpTo(0);
        await tester.pump();
        final body = viewport(tester);
        expect(tester.getRect(summary()).top, greaterThan(body.bottom));
        final footer = _footerMessage(tester);
        final focus = FocusManager.instance.primaryFocus;

        await click(tester, _submit);
        await tester.pump();
        final summaryRect = tester.getRect(summary());
        expect(summaryRect.top, greaterThanOrEqualTo(body.top));
        // UI-R-109: clear of the body's 24 px edge fade, which would wash
        // out the line that says what is wrong.
        expect(summaryRect.bottom, lessThanOrEqualTo(body.bottom - 24 + 0.5));
        expect(
          scroll(tester).pixels,
          closeTo(scroll(tester).maxScrollExtent, 0.5),
        );
        expect(summaryLines(tester), [
          '1 error: fix it to configure',
          'IP address: enter a valid IPv4 address',
        ]);
        // No animation, no focus move (UI-R-110: Configure is not a tap
        // outside the field), no new footer text, nothing sent.
        expect(scroll(tester).isScrollingNotifier.value, isFalse);
        expect(FocusManager.instance.primaryFocus, same(focus));
        expect(focus!.hasFocus, isTrue);
        expect(_footerMessage(tester), footer);
        expect(fake.setCalls, isEmpty);
      });

      /// What shows of the network messages now: an icon in a field, a
      /// popover, or a problem in the summary (more than its help line).
      String shownNow(WidgetTester tester) {
        final parts = <String>[];
        for (final f in fields) {
          if (anchorOf(f).evaluate().isEmpty) continue;
          if (find
              .descendant(of: anchorOf(f), matching: find.byType(Icon))
              .evaluate()
              .isNotEmpty) {
            parts.add('$f icon');
          }
        }
        if (popover().evaluate().isNotEmpty) parts.add('popover');
        if (summary().evaluate().isNotEmpty &&
            summaryLines(tester).length > 1) {
          parts.add('summary');
        }
        return parts.join(', ');
      }

      testWidgets('QA-102 a barrier press with a half-typed IP paints no '
          'message until the dialog is gone', (tester) async {
        final popped = await open(tester, FakeEasyntService(devices: [unit()]));
        final pointer = await mouse(tester);
        await switchOn(tester);
        await clickField(tester, 'ip');
        await typeNet(tester, 'ip', '192.168.');
        await tester.pump(const Duration(milliseconds: 600));
        expect(shownNow(tester), '');

        final seen = <String>[];
        const barrier = Offset(20, 20);
        await pointer.moveTo(barrier);
        // A hand takes longer than the 100 ms hover close to get there.
        await tester.pump(const Duration(milliseconds: 200));
        await pointer.down(barrier);
        for (var i = 0; i < 5; i++) {
          await tester.pump(const Duration(milliseconds: 16));
          if (shownNow(tester).isNotEmpty) seen.add('down+$i');
        }
        // Held about 80 ms, as a hand does.
        await tester.pump(const Duration(milliseconds: 40));
        await pointer.up();
        var frames = 0;
        for (var i = 0; i < 40 && _dialog.evaluate().isNotEmpty; i++) {
          if (shownNow(tester).isNotEmpty) seen.add('frame $i');
          frames++;
          await tester.pump(const Duration(milliseconds: 16));
        }
        await tester.pumpAndSettle();
        expect(popped.done, isTrue);
        expect(frames, greaterThan(3));
        expect(seen, isEmpty, reason: seen.toString());
      });

      testWidgets('QA-102 a barrier press while the focused field shows its '
          'popover still closes the dialog in one click', (tester) async {
        final popped = await open(
          tester,
          FakeEasyntService(devices: [unit()]),
          found: [other],
        );
        final pointer = await mouse(tester);
        await switchOn(tester);
        await typeNet(tester, 'ip', '10.0.0.50');
        await clickField(tester, 'ip');
        await tester.pump();
        expect(popover(), findsOneWidget);
        await pointer.moveTo(const Offset(20, 20));
        await tester.pump(const Duration(milliseconds: 200));
        await pointer.down(const Offset(20, 20));
        await tester.pump(const Duration(milliseconds: 80));
        await pointer.up();
        await tester.pumpAndSettle();
        expect(popped.done, isTrue);
      });

      testWidgets('QA-103 Esc closes a hover popover with the focused one, '
          'in one press', (tester) async {
        await open(
          tester,
          FakeEasyntService(devices: [unit()]),
          found: [other],
        );
        final pointer = await mouse(tester);
        await switchOn(tester);
        await typeNet(tester, 'ip', '10.0.0.50');
        await clickField(tester, 'ip');
        await pointer.moveTo(tester.getCenter(_key('configure-net-gateway')));
        await tester.pump(const Duration(milliseconds: 400));
        expect(inPopover(kEasyntOtherSubnetWarning), findsOneWidget);

        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pump();
        await tester.pump();
        expect(_dialog, findsOneWidget);
        expect(popover(), findsNothing);

        // The hover comes back only when the pointer enters a field again.
        await pointer.moveTo(tester.getCenter(_key('configure-net-mask')));
        await tester.pump(const Duration(milliseconds: 50));
        await pointer.moveTo(tester.getCenter(_key('configure-net-gateway')));
        await tester.pump(const Duration(milliseconds: 400));
        expect(popover(), findsOneWidget);

        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pump();
        expect(popover(), findsNothing);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(_dialog, findsNothing);
      });

      testWidgets('QA-104 a held Esc closes the popover and its repeats do '
          'not close the dialog', (tester) async {
        final popped = await open(
          tester,
          FakeEasyntService(devices: [unit()]),
          found: [other],
        );
        await mouse(tester);
        await switchOn(tester);
        await typeNet(tester, 'ip', '10.0.0.50');
        await clickField(tester, 'ip');
        expect(popover(), findsOneWidget);

        await tester.sendKeyDownEvent(LogicalKeyboardKey.escape);
        await tester.pump();
        expect(popover(), findsNothing);
        for (var i = 0; i < 15; i++) {
          await tester.sendKeyRepeatEvent(LogicalKeyboardKey.escape);
          await tester.pump(const Duration(milliseconds: 33));
        }
        await tester.sendKeyUpEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(popped.done, isFalse);
        expect(_dialog, findsOneWidget);

        // A fresh press after the release closes it.
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(popped.done, isTrue);
      });

      testWidgets('UI-R-110 a click on the disabled Configure keeps the caret '
          'in the field and its popover open', (tester) async {
        final fake = FakeEasyntService(devices: [unit()]);
        await open(tester, fake, window: const Size(800, 600));
        await mouse(tester);
        await switchOn(tester);
        await clickField(tester, 'ip');
        await typeNet(tester, 'ip', '192.168.0.');
        final focus = tester
            .widget<TextField>(_key('configure-net-ip'))
            .focusNode!;
        expect(focus.hasFocus, isTrue);
        expect(popover(), findsNothing);

        await click(tester, _submit);
        await tester.pump();
        expect(FocusManager.instance.primaryFocus, same(focus));
        // An attempt: every message shows, with the field's own popover.
        expect(iconIn('ip', Icons.error_outline), findsOneWidget);
        expect(popover(), findsOneWidget);
        expect(inPopover(kEasyntAddressError), findsOneWidget);
        expect(fake.setCalls, isEmpty);
      });

      testWidgets('UI-R-111 the switch row text is centred on its tile', (
        tester,
      ) async {
        await open(tester, FakeEasyntService(devices: [unit()]));
        final card = _key('configure-network-card');
        final tile = tester.getRect(
          find
              .descendant(of: card, matching: find.byType(DialogIconTile))
              .first,
        );
        final title = tester.getRect(find.text('Network settings'));
        final subtitle = tester.getRect(
          find.text('IP address, subnet, gateway, DNS'),
        );
        final block = title.expandToInclude(subtitle);
        expect(block.center.dy, closeTo(tile.center.dy, 1));
      });

      testWidgets('UI-R-106 semantics carry the message', (tester) async {
        final handle = tester.ensureSemantics();
        await warnAll(tester);
        final warning = tester.getSemantics(_key('configure-net-ip'));
        expect(warning.hint, contains('Warning: $inUse'));
        expect(warning.hint, contains('Warning: $kEasyntOtherSubnetWarning'));

        await typeNet(tester, 'mask', '255.0.255.0');
        await tester.pump();
        final error = tester.getSemantics(_key('configure-net-mask'));
        expect(error.hint, contains(kEasyntMaskError));
        expect(error.hint, isNot(contains('Warning')));
        expect(
          error.getSemanticsData().validationResult,
          SemanticsValidationResult.invalid,
        );
        // The popover itself is not read.
        expect(
          find.descendant(
            of: find.byType(ExcludeSemantics),
            matching: popover(),
          ),
          findsOneWidget,
        );
        // The summary is a polite live region.
        expect(
          tester
              .getSemantics(summary())
              .getSemanticsData()
              .flagsCollection
              .isLiveRegion,
          isTrue,
        );
        handle.dispose();
      });

      testWidgets('UI-R-106 no border, icon or popover before the field is '
          'left (V1)', (tester) async {
        await open(tester, FakeEasyntService(devices: [unit()]));
        await switchOn(tester);
        await clickField(tester, 'ip');
        await typeNet(tester, 'ip', '192.168.');
        final context = tester.element(_key('configure-net-ip'));
        final error = Theme.of(context).colorScheme.error;
        expect(border(tester, 'ip').borderSide.color, isNot(error));
        expect(
          border(tester, 'ip', focused: true).borderSide.color,
          isNot(error),
        );
        expect(iconIn('ip', Icons.error_outline), findsNothing);
        expect(popover(), findsNothing);
        expect(summaryLines(tester), hasLength(1));

        // Left for the next field: border, icon and summary at once.
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        expect(border(tester, 'ip').borderSide.color, error);
        expect(iconIn('ip', Icons.error_outline), findsOneWidget);
        expect(summaryLines(tester), [
          '1 error: fix it to configure',
          'IP address: enter a valid IPv4 address',
        ]);
        // A text that can never be valid shows at once.
        await typeNet(tester, 'dns1', '1.2.3.300');
        expect(iconIn('dns1', Icons.error_outline), findsOneWidget);
      });

      for (final closer in ['Cancel', 'the cross']) {
        testWidgets('UI-R-106 none on close: a click on $closer paints no '
            'border, icon or popover on the way out', (tester) async {
          final popped = await open(
            tester,
            FakeEasyntService(devices: [unit()]),
          );
          await switchOn(tester);
          await clickField(tester, 'ip');
          await typeNet(tester, 'ip', '192.168.0.');
          await tester.pump(const Duration(milliseconds: 600));

          void none(String reason) {
            for (final f in fields) {
              expect(
                find.descendant(of: anchorOf(f), matching: find.byType(Icon)),
                findsNothing,
                reason: '$f $reason',
              );
            }
            expect(popover(), findsNothing, reason: reason);
            expect(summaryLines(tester), hasLength(1), reason: reason);
          }

          none('before');
          final target = closer == 'Cancel'
              ? _key('configure-cancel')
              : find.descendant(
                  of: find.byType(DialogTitleBar),
                  matching: find.byType(IconButton),
                );
          final gesture = await tester.startGesture(
            tester.getCenter(target),
            kind: PointerDeviceKind.mouse,
          );
          await tester.pump();
          none('pointer down');
          await gesture.up();
          // The future completes at the pop, before the fade: every frame
          // while the dialog is still in the tree counts.
          var frames = 0;
          for (var i = 0; i < 40 && _dialog.evaluate().isNotEmpty; i++) {
            none('frame $i');
            frames++;
            await tester.pump(const Duration(milliseconds: 16));
          }
          expect(frames, greaterThan(3));
          expect(popped.done, isTrue);
        });
      }

      testWidgets('QA-099 a confirmed settings-only change logs one '
          'confirmation line', (tester) async {
        final settings = easyntFakeDevice(
          status: EasyntAccountStatus.setUp,
          ip: '192.168.0.8',
          gateway: '192.168.0.254',
          dns1: '192.168.0.1',
        );
        final fake = FakeEasyntService(devices: [settings]);
        await open(tester, fake);
        await switchOn(tester);
        await typeNet(tester, 'gateway', '192.168.0.254');
        await _press(tester);

        expect(_footerMessage(tester), 'Network settings applied');
        // The model only: no login, serial or MAC in the line.
        expect(
          logLines(tester).where(
            (m) =>
                m ==
                'Projector Network Setup: PT-FAKE1 network settings confirmed',
          ),
          hasLength(1),
        );
      });

      testWidgets('QA-099 a confirmed DHCP change that keeps the address logs '
          'the same line', (tester) async {
        final fake = FakeEasyntService(
          devices: [moved('192.168.0.8', dhcp: true)],
        );
        await open(tester, fake);
        await switchOn(tester);
        await tapVisible(tester, 'configure-dhcp-switch');
        await tester.pumpAndSettle();
        await _press(tester);

        expect(_footerMessage(tester), startsWith('DHCP is on'));
        expect(
          logLines(tester).where(
            (m) =>
                m ==
                'Projector Network Setup: PT-FAKE1 network settings confirmed',
          ),
          hasLength(1),
        );
        expect(logLines(tester), isNot(contains(contains('not confirmed'))));
      });

      testWidgets('QA-106 a confirmed change whose gateway or DNS did not show '
          'is logged as a warning that says so', (tester) async {
        // The reply shows the new mask and the DNS 1 the unit had.
        final fake = FakeEasyntService(
          devices: [
            easyntFakeDevice(
              status: EasyntAccountStatus.setUp,
              ip: '192.168.0.8',
              mask: '255.255.0.0',
              gateway: '192.168.0.1',
              dns1: '192.168.0.1',
            ),
          ],
        );
        await open(tester, fake);
        await switchOn(tester);
        await typeNet(tester, 'mask', '255.255.0.0');
        await typeNet(tester, 'dns1', '192.168.0.53');
        await _press(tester);
        expect(
          _footerMessage(tester),
          'Network settings applied. Gateway or DNS not shown as set',
        );
        final lines = _container(tester)
            .read(eventLogProvider)
            .where((e) => e.message.contains('network settings confirmed'))
            .toList();
        expect(lines, hasLength(1));
        expect(
          lines.single.message,
          'Projector Network Setup: PT-FAKE1 network settings confirmed, '
          'gateway or DNS not shown as set',
        );
        expect(lines.single.severity, LogSeverity.warning);
      });

      testWidgets('QA-099 an IP move writes its own line, not that one, and '
          'an unconfirmed settings change none', (tester) async {
        final fake = FakeEasyntService(devices: [moved('192.168.0.20')]);
        await open(tester, fake, cards: [node('1', ip: '192.168.0.8')]);
        await switchOn(tester);
        await typeNet(tester, 'ip', '192.168.0.20');
        await _press(tester);
        expect(logLines(tester), contains(contains('IP changed from')));
        expect(
          logLines(tester),
          isNot(contains(contains('settings confirmed'))),
        );

        final stale = FakeEasyntService(devices: [unit()]);
        await tester.pumpWidget(const SizedBox());
        await open(tester, stale);
        await switchOn(tester);
        await typeNet(tester, 'gateway', '192.168.0.254');
        await _press(tester);
        expect(
          logLines(tester),
          isNot(contains(contains('settings confirmed'))),
        );
      });

      testWidgets('QA-100 the help line fits an unchanged IP, a changed one '
          'and DHCP', (tester) async {
        for (final window in [const Size(1600, 1000), const Size(800, 600)]) {
          await open(
            tester,
            FakeEasyntService(devices: [unit()]),
            window: window,
          );
          await switchOn(tester);
          expect(summaryLines(tester), [
            'Discovery re-checks the settings by MAC.',
          ]);
          expect(summaryFits(tester), isTrue);
          await typeNet(tester, 'ip', '192.168.0.20');
          expect(
            summaryLines(tester).single,
            startsWith('The projector reconnects'),
          );
          expect(summaryFits(tester), isTrue);
          await tapVisible(tester, 'configure-dhcp-switch');
          await tester.pumpAndSettle();
          expect(summaryLines(tester).single, startsWith('The address comes'));
          expect(summaryFits(tester), isTrue);
          await tester.pumpWidget(const SizedBox());
        }
      });
    });

    for (final (window, theme, name) in [
      (const Size(1280, 720), AppTheme.darkTheme, 'dark 1280 x 720'),
      (const Size(800, 600), AppTheme.darkTheme, 'dark 800 x 600'),
      (const Size(1280, 720), AppTheme.lightTheme, 'light 1280 x 720'),
      (const Size(800, 600), AppTheme.lightTheme, 'light 800 x 600'),
    ]) {
      testWidgets('the dialog keeps its size when network settings open '
          '($name)', (tester) async {
        await open(tester, FakeEasyntService(), theme: theme, window: window);
        final dialog = tester.getRect(_dialog);
        final title = tester.getRect(find.byType(DialogTitleBar));
        final footer = tester.getRect(find.byType(DialogFooter));

        await switchOn(tester);
        expect(tester.takeException(), isNull);
        expect(tester.getRect(_dialog), dialog);
        expect(tester.getRect(find.byType(DialogTitleBar)), title);
        expect(tester.getRect(find.byType(DialogFooter)), footer);

        // The body scrolls instead of the dialog growing.
        final scroll = tester.state<ScrollableState>(
          find.descendant(of: _dialog, matching: find.byType(Scrollable)).first,
        );
        expect(scroll.position.maxScrollExtent, greaterThan(0));

        // Every state with a message in it: still the same frame.
        await typeNet(tester, 'ip', '10.0.0.50');
        await tapVisible(tester, 'configure-dhcp-switch');
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(tester.getRect(_dialog), dialog);
        expect(tester.getRect(find.byType(DialogTitleBar)), title);
        expect(tester.getRect(find.byType(DialogFooter)), footer);
        if (window.height >= 700) {
          expect(dialog.height, lessThanOrEqualTo(window.height));
        }
      });
    }
  });
}
