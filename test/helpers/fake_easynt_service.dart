import 'dart:async';

import 'package:projector_grid/core/services/easynt_service.dart';
import 'package:projector_grid/features/workspace/domain/easynt_device.dart';
import 'package:projector_grid/features/workspace/domain/easynt_packets.dart';

/// One recorded call to [FakeEasyntService.set].
class EasyntSetCall {
  const EasyntSetCall({
    required this.interfaceAddress,
    required this.mac,
    this.currentAccount,
    this.newAccount,
    this.newName,
  });

  final String interfaceAddress;
  final String mac;
  final EasyntAccount? currentAccount;
  final EasyntAccount? newAccount;
  final String? newName;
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
    discoverAddresses.add(interfaceAddress);
    var cancelled = false;
    late final StreamController<EasyntDevice> controller;
    controller = StreamController<EasyntDevice>(
      onListen: () async {
        for (final d in devices) {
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
      ),
    );
    return setResult;
  }
}
