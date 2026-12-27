import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/core/services/app_log_file.dart';
import 'package:projector_grid/core/services/panasonic_protocol_service.dart';
import 'package:projector_grid/features/workspace/presentation/providers/app_settings_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/poll_status_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';

import '../helpers/fake_protocol_service.dart';
import '../helpers/provider_harness.dart';
import '../helpers/test_config_dir.dart';

const _ip = '10.0.0.1';

/// The next poll call throws, as every pending call does when the protocol
/// worker dies.
class _Fake extends FakeProtocolService {
  var failNext = false;

  @override
  Future<(ProbeResult, Map<String, dynamic>?)> pollProjectorTelemetry(
    String ip,
    int port,
    String login,
    String password, {
    int concurrency = 2,
    bool withSerial = true,
  }) async {
    final result = await super.pollProjectorTelemetry(
      ip,
      port,
      login,
      password,
      concurrency: concurrency,
      withSerial: withSerial,
    );
    if (failNext) {
      failNext = false;
      throw StateError('Protocol worker exited');
    }
    return result;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  useTempConfigDir();

  late _Fake fake;
  late List<String> logged;
  late List<Object> uncaught;
  setUp(() {
    fake = _Fake()
      ..pollResults[_ip] = (
        ProbeResult.online,
        telemetry(modelName: 'PT-RZ34K'),
      );
    logged = [];
    uncaught = [];
    AppLog.debugOnError = (source, error, stack) => logged.add(source);
  });
  tearDown(() => AppLog.debugOnError = null);

  /// A workspace whose poll timer reports what escapes it to [uncaught].
  ProviderContainer start() {
    late ProviderContainer c;
    runZonedGuarded(() {
      c = makeContainer(fake);
      c.read(workspaceProvider.notifier).setNodes([node('1')]);
    }, (error, _) => uncaught.add(error));
    return c;
  }

  Duration intervalOf(ProviderContainer c) =>
      Duration(seconds: c.read(appSettingsProvider).pollingIntervalSeconds);

  test('the next poll comes after a cycle that threw', () {
    fakeAsync((async) {
      final c = start();
      final interval = intervalOf(c);
      fake.failNext = true;

      async.elapse(interval);
      expect(fake.pollCount, 1);
      expect(c.read(pollStatusProvider).isPolling, isFalse);

      async.elapse(interval);
      expect(fake.pollCount, 2);
      expect(c.read(workspaceProvider).single.name, 'PT-RZ34K');
      expect(logged, ['Poll cycle']);
      expect(uncaught, isEmpty);
      c.dispose();
    });
  });

  test('a new interval set during the failing cycle leaves one chain', () {
    fakeAsync((async) {
      final c = start();
      final interval = intervalOf(c);
      final hold = fake.holdPolls[_ip] = Completer<void>();
      fake.failNext = true;
      async.elapse(interval);
      expect(fake.pollCount, 1);

      c.read(workspaceProvider.notifier).setPollingInterval(interval.inSeconds);
      // Off the new chain's beat, so a second chain would show.
      async.elapse(const Duration(seconds: 3));
      fake.holdPolls.remove(_ip);
      hold.complete();
      async.flushMicrotasks();

      async.elapse(interval * 3);
      expect(fake.pollCount, 4);
      c.dispose();
    });
  });
}
