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
  });

  /// Emitted by [discover] in order, then the stream closes.
  List<EasyntDevice> devices;

  /// Wait before each device is emitted.
  Duration discoverDelay;

  /// What every [set] returns.
  EasyntSetAttempt setResult;

  final List<EasyntSetCall> setCalls = [];

  @override
  Stream<EasyntDevice> discover({
    required String interfaceAddress,
    Duration wait = kEasyntDiscoveryWait,
  }) async* {
    for (final d in devices) {
      if (discoverDelay > Duration.zero) {
        await Future<void>.delayed(discoverDelay);
      }
      yield d;
    }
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
