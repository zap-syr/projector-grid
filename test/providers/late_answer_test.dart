import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/core/services/panasonic_protocol_service.dart';
import 'package:projector_grid/features/workspace/domain/command_source.dart';
import 'package:projector_grid/features/workspace/domain/projector_node.dart';
import 'package:projector_grid/features/workspace/presentation/providers/event_log_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/poll_status_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/project_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';

import '../helpers/fake_protocol_service.dart';
import '../helpers/test_config_dir.dart';

const _ipA = '10.0.0.1';
const _ipB = '10.0.9.1';

/// Save As makes a copy of a project with the same projector ids. An answer
/// to something asked for the project before must not go into the copy.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final configDir = useTempConfigDir();

  late ProviderContainer c;
  late _Fake fake;

  String at(String name) => '${configDir().path}${Platform.pathSeparator}$name';
  ProjectStateNotifier project() => c.read(projectStateProvider.notifier);
  WorkspaceNotifier workspace() => c.read(workspaceProvider.notifier);
  ProjectorNode shown() => c.read(workspaceProvider).single;

  ProjectorNode projector(String ip, {ConnectionStatus? status}) =>
      ProjectorNode(
        id: 'n',
        name: 'Name in the file',
        ipAddress: ip,
        x: 40,
        y: 40,
        connectionStatus: status ?? ConnectionStatus.connected,
      );

  /// What opening a project does to the projectors, without its poll.
  void replaceBy(ProjectorNode node) => workspace().setNodes([node]);

  setUp(() {
    fake = _Fake()
      ..reachable[_ipA] = true
      ..pollResults[_ipA] = (
        ProbeResult.online,
        telemetry(modelName: 'PT-FROM-A'),
      );
    c = ProviderContainer(
      overrides: [protocolServiceProvider.overrideWithValue(fake)],
    );
    addTearDown(c.dispose);
    c.listen(projectStateProvider, (_, _) {});
    workspace().setNodes([projector(_ipA)]);
  });

  test('a poll answer does not rename the projector of the copy, nor mark it '
      'as changed', () async {
    for (final (name, ip) in [('a.pgrid', _ipA), ('b.pgrid', _ipB)]) {
      File(at(name)).writeAsStringSync(
        jsonEncode({
          'version': 2,
          'groups': [],
          'nodes': [
            {
              'id': 'n',
              'name': 'Name in the file',
              'ipAddress': ip,
              'port': 1024,
              'login': '',
              'password': '',
              'x': 40.0,
              'y': 40.0,
            },
          ],
        }),
      );
    }
    await project().openProject(at('a.pgrid'));
    await pumpEventQueue();
    final hold = fake.holdPolls[_ipA] = Completer<void>();
    unawaited(workspace().refreshAll());
    await pumpEventQueue();
    await project().openProject(at('b.pgrid'));
    hold.complete();
    await pumpEventQueue();
    expect(shown().name, 'Name in the file');
    expect(shown().ipAddress, _ipB);
    expect(c.read(projectStateProvider).isDirty, isFalse);
  });

  test('an answer to a refresh of one projector is dropped', () async {
    final hold = fake.holdPolls[_ipA] = Completer<void>();
    final refresh = workspace().refreshNode('n');
    await pumpEventQueue();
    final copy = projector(_ipB);
    replaceBy(copy);
    hold.complete();
    await refresh;
    expect(shown(), copy);
  });

  test('an answer that a projector is offline is dropped, and logs '
      'nothing', () async {
    fake.pollResults[_ipA] = (ProbeResult.offline, null);
    final hold = fake.holdPolls[_ipA] = Completer<void>();
    final refresh = workspace().refreshNode('n');
    await pumpEventQueue();
    final copy = projector(_ipB);
    replaceBy(copy);
    final lines = c.read(eventLogProvider).length;
    hold.complete();
    await refresh;
    expect(shown(), copy);
    expect(c.read(eventLogProvider), hasLength(lines));
  });

  test('the answer to a connection check is dropped', () async {
    fake.reachable[_ipA] = false;
    final hold = fake.holdChecks[_ipA] = Completer<void>();
    replaceBy(projector(_ipA, status: ConnectionStatus.offline));
    final refresh = workspace().refreshAll();
    await pumpEventQueue();
    final copy = projector(_ipB);
    replaceBy(copy);
    fake.pollResults[_ipB] = (ProbeResult.online, telemetry());
    fake.holdPolls[_ipB] = Completer<void>();
    hold.complete();
    await pumpEventQueue();
    expect(shown(), copy);
    fake.holdPolls[_ipB]!.complete();
    await refresh;
  });

  test('the projectors of the opened project are polled once the poll of the '
      'project before has ended', () async {
    final hold = fake.holdPolls[_ipA] = Completer<void>();
    final refresh = workspace().refreshAll();
    await pumpEventQueue();
    replaceBy(projector(_ipB));
    fake.pollResults[_ipB] = (
      ProbeResult.online,
      telemetry(modelName: 'PT-FROM-B'),
    );
    // What opening does: a poll already runs, so this one does nothing.
    await workspace().refreshAll();
    expect(fake.polls.map((p) => p.$1), [_ipA]);

    hold.complete();
    await refresh;
    expect(fake.polls.map((p) => p.$1), [_ipA, _ipB]);
    expect(shown().name, 'PT-FROM-B');
    expect(c.read(pollStatusProvider).isPolling, isFalse);
  });

  for (final cmd in ['OSH:0', 'IIS:HD1', 'OTS:01', 'PON']) {
    test('$cmd that gets through late shows nothing on the copy', () async {
      final hold = fake.holdCommands[_ipA] = Completer<void>();
      final noted = <String>[];
      final sub = workspace().commandsSent.listen((e) => noted.add(e.cmd));
      addTearDown(sub.cancel);
      final sending = workspace().sendCommandToAll(
        cmd,
        source: CommandSource.controlBar,
      );
      await pumpEventQueue();
      final copy = projector(_ipB);
      replaceBy(copy);
      hold.complete();
      final result = await sending;
      await pumpEventQueue();
      expect(result.ok, 1);
      expect(shown(), copy);
      expect(noted, isEmpty);
      expect(workspace().isNodeBusy('n'), isFalse);
    });
  }

  group('following a power on', () {
    void inFakeTime(void Function(FakeAsync time) body) => fakeAsync((time) {
      unawaited(
        workspace().sendCommandToAll('PON', source: CommandSource.controlBar),
      );
      time.flushMicrotasks();
      expect(shown().powerStatus, PowerStatus.turningOn);
      body(time);
    });

    test('ends with its project', () {
      inFakeTime((time) {
        final copy = projector(_ipB);
        replaceBy(copy);
        expect(workspace().isNodeBusy('n'), isFalse);
        fake.sentRaw.clear();
        time.elapse(const Duration(seconds: 10));
        expect(fake.sentRaw, isEmpty);
        expect(shown(), copy);
      });
    });

    test('drops an answer that is on its way', () {
      inFakeTime((time) {
        fake.rawResponses['QVX:POWI1'] = 'POWI1=+00003';
        final hold = fake.holdPreserving[_ipA] = Completer<void>();
        time.elapse(const Duration(seconds: 3));
        final copy = projector(_ipB);
        replaceBy(copy);
        hold.complete();
        time.elapse(const Duration(seconds: 10));
        expect(shown(), copy);
        expect(fake.sentRaw, [(_ipA, 'QVX:POWI1')], reason: 'the held one');
      });
    });

    test('drops the signal it still waits for', () {
      inFakeTime((time) {
        fake.rawResponses.addAll({
          'QVX:POWI1': 'POWI1=+00003',
          'QSH': '0',
          'QVX:NSGS1': 'ER401',
        });
        time.elapse(const Duration(seconds: 3));
        final copy = projector(_ipB);
        replaceBy(copy);
        fake.sentRaw.clear();
        time.elapse(const Duration(seconds: 10));
        expect(shown(), copy);
        expect(fake.sentRaw, isEmpty);
      });
    });
  });
}

class _Fake extends FakeProtocolService {
  /// `checkConnection` to these IPs doesn't answer until the completer does.
  final holdChecks = <String, Completer<void>>{};

  /// The same for `sendRawCommandPreservingErrorCodes`.
  final holdPreserving = <String, Completer<void>>{};

  @override
  Future<bool> checkConnection(String ip, int port) async {
    await holdChecks[ip]?.future;
    return super.checkConnection(ip, port);
  }

  @override
  Future<String?> sendRawCommandPreservingErrorCodes(
    String ip,
    int port,
    String login,
    String password,
    String cmd,
  ) async {
    await holdPreserving[ip]?.future;
    return super.sendRawCommandPreservingErrorCodes(
      ip,
      port,
      login,
      password,
      cmd,
    );
  }
}
