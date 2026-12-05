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
import 'package:projector_grid/features/workspace/presentation/widgets/common/dialog_parts.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/custom_tooltip.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/dialog_title_bar.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/network_setup/easynt_configure_dialog.dart';

import '../helpers/app_fonts.dart';
import '../helpers/easynt_fake_device.dart';
import '../helpers/fake_easynt_service.dart';
import '../helpers/fake_protocol_service.dart';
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

    /// The message under a field, or null when its slot is empty.
    String? note(WidgetTester tester, String field) {
      final texts = find.descendant(
        of: _key('configure-net-$field-message'),
        matching: find.byType(Text),
      );
      final shown = [
        for (final e in texts.evaluate())
          if ((e.widget as Text).data case final d? when !d.startsWith('M\n'))
            d,
      ];
      return shown.isEmpty ? null : shown.join(' | ');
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

    testWidgets('a message appears in its reserved line without a jump', (
      tester,
    ) async {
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

    testWidgets('another subnet shows the warning line under the ip', (
      tester,
    ) async {
      final fake = FakeEasyntService();
      await open(tester, fake);
      await switchOn(tester);

      await typeNet(tester, 'ip', '10.0.0.50');
      await typeNet(tester, 'gateway', '');
      expect(note(tester, 'ip'), kEasyntOtherSubnetWarning);
      expect(
        tester.getTopLeft(find.text(kEasyntOtherSubnetWarning)).dy,
        greaterThan(tester.getBottomLeft(_key('configure-net-ip')).dy),
      );
      expect(_canSubmit(tester), isTrue);
      // The warning colour, not the error one.
      final style = tester
          .widget<Text>(find.text(kEasyntOtherSubnetWarning))
          .style!;
      final context = tester.element(_key('configure-net-ip'));
      expect(style.color, AppStatusColors.of(context).warning);
    });

    testWidgets('both warnings under the ip fit its reserved lines', (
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

    /// Whether a field's message slot shows its text whole.
    bool slotFits(WidgetTester tester, String field) {
      final tips = find
          .descendant(
            of: _key('configure-net-$field-message'),
            matching: find.byType(CustomTooltip),
          )
          .evaluate();
      return tips.every((e) => !(e.widget as CustomTooltip).enabled);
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
            expect(slotFits(tester, 'gateway'), isTrue, reason: message);
          }
          await typeNet(tester, 'gateway', '192.168.0.1');
          await typeNet(tester, 'dns1', '224.0.0.1');
          expect(slotFits(tester, 'dns1'), isTrue);
          await typeNet(tester, 'dns1', '192.168.0.1');

          // The IP slot with each of its warnings.
          await typeNet(tester, 'ip', '192.168.0.30');
          expect(note(tester, 'ip'), contains('Also used by PT-FAKE2'));
          expect(slotFits(tester, 'ip'), isTrue);
          await typeNet(tester, 'ip', '169.254.10.20');
          await typeNet(tester, 'mask', '255.255.0.0');
          expect(note(tester, 'ip'), contains('Link-local address'));
          expect(slotFits(tester, 'ip'), isTrue);
          await typeNet(tester, 'ip', '192.168.0.5');
          await typeNet(tester, 'mask', '255.255.255.0');
          expect(note(tester, 'ip'), kEasyntPcAddressWarning);
          expect(slotFits(tester, 'ip'), isTrue);
          await typeNet(tester, 'ip', '192.168.0.255');
          expect(slotFits(tester, 'ip'), isTrue);
          await tester.testTextInput.receiveAction(TextInputAction.done);
          await tester.pump();
          await typeNet(tester, 'mask', '255.0.255.0');
          await tester.testTextInput.receiveAction(TextInputAction.done);
          await tester.pump();
          expect(slotFits(tester, 'mask'), isTrue);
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
