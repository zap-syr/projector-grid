import 'dart:async';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/services/easynt_service.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/easynt_device.dart';
import 'package:projector_grid/features/workspace/domain/easynt_packets.dart';
import 'package:projector_grid/features/workspace/domain/log_event.dart';
import 'package:projector_grid/features/workspace/presentation/providers/easynt_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/event_log_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/dialog_parts.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/network_setup/easynt_configure_dialog.dart';

import '../helpers/app_fonts.dart';
import '../helpers/easynt_fake_device.dart';
import '../helpers/fake_easynt_service.dart';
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
    Duration findWait = kEasyntFindWait,
    Duration ackWait = kEasyntAckWait,
  }) async {
    final result = await super.set(
      interfaceAddress: interfaceAddress,
      mac: mac,
      currentAccount: currentAccount,
      newAccount: newAccount,
      newName: newName,
    );
    await gate?.future;
    final thrown = error;
    if (thrown != null) throw thrown;
    return result;
  }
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
}) async {
  tester.view.physicalSize = window;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final popped = _Popped();
  await tester.pumpWidget(const SizedBox());
  await tester.pumpWidget(
    ProviderScope(
      overrides: [easyntServiceProvider.overrideWithValue(fake)],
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
      expect(find.text('Cancel'), findsOneWidget);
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

    testWidgets('Network settings is there but off and disabled', (
      tester,
    ) async {
      await _open(tester, FakeEasyntService(), _notSetUp());

      expect(find.text('Network settings'), findsOneWidget);
      expect(find.text('IP address, subnet, gateway, DNS'), findsOneWidget);
      final sw = tester.widget<Switch>(_key('configure-network-switch'));
      expect(sw.value, isFalse);
      expect(sw.onChanged, isNull);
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
      expect(find.text('Enter a password'), findsOneWidget);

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
        'No answer from the projector. The change may or may not be applied; '
        'scan again to check.',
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

      await tester.tap(_key('configure-close'));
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

      await tester.tap(_key('configure-close'));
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

      await tester.tap(_key('configure-close'));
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
      await escape(tester);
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
}
