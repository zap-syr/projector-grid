import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/core/services/web_auth.dart';
import 'package:projector_grid/features/workspace/domain/confirmation_policy.dart';
import 'package:projector_grid/features/workspace/presentation/providers/app_settings_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/web_server_provider.dart';

import '../helpers/fake_protocol_service.dart';
import '../helpers/provider_harness.dart';
import '../helpers/test_config_dir.dart';

/// The `confirmations` events one open page has received, decoded.
class _Page {
  _Page(WebServerNotifier web) {
    _sub = web.hub
        .subscribe('token', const [])
        .listen((bytes) => _text.write(utf8.decode(bytes)));
  }

  late final StreamSubscription<List<int>> _sub;
  final _text = StringBuffer();

  List<Map<String, Object?>> get confirmations {
    final events = <Map<String, Object?>>[];
    final lines = _text.toString().split('\n');
    for (var i = 0; i < lines.length - 1; i++) {
      if (lines[i] == 'event: confirmations') {
        final data = lines[i + 1].substring('data: '.length);
        events.add((jsonDecode(data) as Map).cast<String, Object?>());
      }
    }
    return events;
  }

  Future<void> close() => _sub.cancel();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  useTempConfigDir();

  group('web server: confirmation policy', () {
    test(
      'a confirmations change sends the event with the new policy',
      () async {
        final c = makeContainer(FakeProtocolService());
        final web = c.read(webServerProvider.notifier);
        final page = _Page(web);
        addTearDown(page.close);

        final policy = const ConfirmationPolicy()
            .withWeb(ConfirmGroup.power, ConfirmWhen.never)
            .withWeb(ConfirmGroup.lensSteps, ConfirmWhen.always)
            .copyWith(askWhenHidden: false);
        c.read(appSettingsProvider.notifier).setConfirmations(policy);
        await pumpEventQueue();

        expect(page.confirmations, [
          {
            'power': 'never',
            'shutter': 'twoOrMore',
            'lensHome': 'always',
            'lensSteps': 'always',
            'testPattern': 'twoOrMore',
            'input': 'twoOrMore',
            'customCommands': 'twoOrMore',
            'askWhenHidden': false,
          },
        ]);
      },
    );

    test('another settings change does not send it', () async {
      final c = makeContainer(FakeProtocolService());
      final web = c.read(webServerProvider.notifier);
      final page = _Page(web);
      addTearDown(page.close);
      final settings = c.read(appSettingsProvider.notifier);

      settings.setPollingInterval(9);
      settings.setMonitoringFitToWidth(false);
      await pumpEventQueue();

      expect(page.confirmations, isEmpty);
    });

    test('a change to the desktop column alone does not send it', () async {
      final c = makeContainer(FakeProtocolService());
      final web = c.read(webServerProvider.notifier);
      final page = _Page(web);
      addTearDown(page.close);

      c
          .read(appSettingsProvider.notifier)
          .setConfirmations(
            const ConfirmationPolicy().withDesktop(
              ConfirmGroup.customCommands,
              ConfirmWhen.always,
            ),
          );
      await pumpEventQueue();

      expect(page.confirmations, isEmpty);
    });

    test('a page that connects later gets the current policy', () async {
      final c = makeContainer(FakeProtocolService());
      final web = c.read(webServerProvider.notifier);
      c
          .read(appSettingsProvider.notifier)
          .setConfirmations(
            const ConfirmationPolicy().withWeb(
              ConfirmGroup.input,
              ConfirmWhen.always,
            ),
          );

      final events = web.snapshotEvents().where(
        (e) => e.name == 'confirmations',
      );

      expect(events.single.data, containsPair('input', 'always'));
    });

    test('the config of every role carries the policy', () {
      final c = makeContainer(FakeProtocolService());
      final web = c.read(webServerProvider.notifier);

      for (final role in WebRole.values) {
        expect(web.config(role)['confirmations'], {
          'power': 'always',
          'shutter': 'twoOrMore',
          'lensHome': 'always',
          'lensSteps': 'never',
          'testPattern': 'twoOrMore',
          'input': 'twoOrMore',
          'customCommands': 'twoOrMore',
          'askWhenHidden': true,
        });
      }
    });
  });
}
