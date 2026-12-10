import 'dart:async';

import 'package:projector_grid/core/services/easynt_service.dart';
import 'package:projector_grid/features/workspace/domain/easynt_device.dart';
import 'package:projector_grid/features/workspace/domain/easynt_packets.dart';

/// An obviously fake device setup account for a widget test that needs the
/// feature on: override `deviceSetupAccountProvider` with it. The real account
/// only exists in a build made with the defines, never in a test run.
const fakeDeviceSetupAccount = EasyntAccount(
  id: 'TEST_SETUP_ID',
  password: 'test-setup-key',
);

/// One recorded call to [FakeEasyntService.set].
class EasyntSetCall {
  const EasyntSetCall({
    required this.interfaceAddress,
    required this.mac,
    this.currentAccount,
    this.newAccount,
    this.newName,
    this.newIp,
    this.newSubnet,
    this.newGateway,
    this.newDns1,
    this.newDns2,
    this.dhcp,
  });

  final String interfaceAddress;
  final String mac;
  final EasyntAccount? currentAccount;
  final EasyntAccount? newAccount;
  final String? newName;

  /// The network arguments, null where the call left the unit's value alone.
  final String? newIp;
  final String? newSubnet;
  final String? newGateway;
  final String? newDns1;
  final String? newDns2;
  final bool? dhcp;

  /// Whether the call carried any network argument.
  bool get hasNetwork =>
      newIp != null ||
      newSubnet != null ||
      newGateway != null ||
      newDns1 != null ||
      newDns2 != null ||
      dhcp != null;
}

/// An [EasyntService] that never opens a socket: canned discovery results,
/// scripted SET results and a record of every SET call.
class FakeEasyntService implements EasyntService {
  FakeEasyntService({
    this.devices = const [],
    this.discoverDelay = Duration.zero,
    this.setResult = const EasyntSetAttempt(status: EasyntSetStatus.applied),
    this.discoverError,
    this.holdOpen = false,
  });

  /// Emitted by [discover] in order, then the stream closes.
  List<EasyntDevice> devices;

  /// Wait before each device is emitted.
  Duration discoverDelay;

  /// What every [set] returns.
  EasyntSetAttempt setResult;

  /// Added to the stream after the devices, as a socket failure would be.
  Object? discoverError;

  /// Keeps the stream open after the devices, the way the real one stays
  /// open for its whole wait. [finishDiscovery] closes it.
  bool holdOpen;

  /// What the SET for one MAC (upper case) returns instead of [setResult].
  final Map<String, EasyntSetAttempt> setResultsByMac = {};

  /// Thrown by the SET for one MAC (upper case) instead of answering.
  final Map<String, Object> setErrorsByMac = {};

  /// How long every [set] takes to answer, so a test can see whether the next
  /// one starts before this one returned.
  Duration setDelay = Duration.zero;

  /// When set, the devices [discover] emits on its call number (0-based,
  /// counting every call) instead of [devices]: what a later scan hears after
  /// a unit changed.
  List<EasyntDevice> Function(int call)? devicesForCall;

  /// Every [set] start and end in order: `start <MAC>` and `end <MAC>`.
  final List<String> setEvents = [];

  /// The most [set] calls that were in flight at once.
  int maxSetsInFlight = 0;
  int _setsInFlight = 0;

  final List<EasyntSetCall> setCalls = [];

  /// The interface address of every [discover] call, in order.
  final List<String> discoverAddresses = [];

  /// How many [discover] subscriptions were cancelled by their listener.
  int discoverCancelCount = 0;

  final List<StreamController<EasyntDevice>> _open = [];

  /// Closes the streams a [holdOpen] fake keeps open, as the wait ending.
  Future<void> finishDiscovery() async {
    for (final c in _open.toList()) {
      await c.close();
    }
    _open.clear();
  }

  @override
  Stream<EasyntDevice> discover({
    required String interfaceAddress,
    Duration wait = kEasyntDiscoveryWait,
  }) {
    final call = discoverAddresses.length;
    discoverAddresses.add(interfaceAddress);
    final emitted = devicesForCall?.call(call) ?? devices;
    var cancelled = false;
    late final StreamController<EasyntDevice> controller;
    controller = StreamController<EasyntDevice>(
      onListen: () async {
        for (final d in emitted) {
          if (discoverDelay > Duration.zero) {
            await Future<void>.delayed(discoverDelay);
          }
          if (cancelled) return;
          controller.add(d);
        }
        if (cancelled) return;
        final error = discoverError;
        if (error != null) controller.addError(error);
        if (holdOpen) {
          _open.add(controller);
        } else {
          await controller.close();
        }
      },
      onCancel: () {
        cancelled = true;
        discoverCancelCount++;
        _open.remove(controller);
      },
    );
    return controller.stream;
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
    setCalls.add(
      EasyntSetCall(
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
      ),
    );
    final key = mac.toUpperCase();
    setEvents.add('start $key');
    _setsInFlight++;
    if (_setsInFlight > maxSetsInFlight) maxSetsInFlight = _setsInFlight;
    try {
      if (setDelay > Duration.zero) await Future<void>.delayed(setDelay);
      final thrown = setErrorsByMac[key];
      if (thrown != null) throw thrown;
      return setResultsByMac[key] ?? setResult;
    } finally {
      _setsInFlight--;
      setEvents.add('end $key');
    }
  }
}
