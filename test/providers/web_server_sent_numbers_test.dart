/// The numbers that got through of the panel's items without a send button, as
/// the operators' pages are told of them, so that a page can let go of a number
/// that another one replaced.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/core/services/web_api.dart';
import 'package:projector_grid/core/services/web_auth.dart';
import 'package:projector_grid/features/workspace/domain/command_panel.dart';
import 'package:projector_grid/features/workspace/domain/command_source.dart';
import 'package:projector_grid/features/workspace/presentation/providers/app_settings_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/command_panel_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/web_server_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';
import 'package:shelf/shelf.dart';

import '../helpers/fake_protocol_service.dart';
import '../helpers/provider_harness.dart';
import '../helpers/test_config_dir.dart';

/// Two items of one entry and one of another send at once; one has a button.
const _panel = CommandPanel(
  page: 'p-1',
  pages: [
    PanelPage(
      id: 'p-1',
      name: 'Levels',
      cards: [
        PanelCard(
          id: 'c-1',
          title: 'Picture',
          items: [
            PanelItem(id: 'i-1', entry: 'contrast', send: PanelSend.atOnce),
            PanelItem(id: 'i-2', entry: 'contrast', send: PanelSend.atOnce),
            PanelItem(id: 'i-3', entry: 'sharpness'),
            PanelItem(
              id: 'i-4',
              entry: 'hlg-system-gamma',
              send: PanelSend.atOnce,
            ),
          ],
        ),
      ],
    ),
  ],
);

class _Conn implements HttpConnectionInfo {
  @override
  InternetAddress get remoteAddress => InternetAddress('10.0.0.9');
  @override
  int get remotePort => 50000;
  @override
  int get localPort => 8080;
}

/// The `panelSent` events one page's stream has received.
class _Page {
  _Page(Stream<List<int>> bytes) {
    _sub = bytes.listen((b) => _text.write(utf8.decode(b)));
  }

  late final StreamSubscription<List<int>> _sub;
  final _text = StringBuffer();

  List<Map<String, Object?>> get sent {
    final lines = _text.toString().split('\n');
    return [
      for (var i = 0; i < lines.length - 1; i++)
        if (lines[i] == 'event: panelSent')
          (jsonDecode(lines[i + 1].substring('data: '.length)) as Map)
              .cast<String, Object?>(),
    ];
  }

  Future<void> close() => _sub.cancel();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  useTempConfigDir();

  late FakeProtocolService fake;
  late ProviderContainer c;
  late WebServerNotifier web;
  late Handler api;

  setUp(() async {
    fake = FakeProtocolService();
    c = makeContainer(fake);
    web = c.read(webServerProvider.notifier);
    web.setViewerPin('1234');
    web.setOperatorPin('9876');
    c.read(appSettingsProvider.notifier).setWebAllowControl(true);
    api = WebApi(auth: web.auth, hub: web.hub, source: web).handler;
    c.read(commandPanelProvider.notifier).edit((_) => _panel);
    c.read(workspaceProvider.notifier).setNodes([node('1'), node('2')]);
    await pumpEventQueue();
  });

  WebSession signIn(String pin) {
    final result = web.auth.login(
      ip: '10.0.0.9',
      pin: pin,
      viewerPinHash: web.viewerPinHash,
      operatorPinHash: web.operatorPinHash,
    );
    return (result as LoginOk).session;
  }

  Future<_Page> connect(WebSession s) async {
    final response = await api(
      Request(
        'GET',
        Uri.parse('http://localhost/api/events'),
        headers: {'authorization': 'Bearer ${s.token}'},
        context: {'shelf.io.connection_info': _Conn()},
      ),
    );
    final page = _Page(response.read());
    addTearDown(page.close);
    await pumpEventQueue();
    return page;
  }

  /// A command of another source than this page's action.
  Future<void> elsewhere(
    String command, {
    List<String> to = const ['1', '2'],
  }) => c
      .read(workspaceProvider.notifier)
      .sendCommandToNodes(to, command, source: CommandSource.osc);

  Future<Map<String, Object?>> press(
    WebSession s,
    String item,
    num value,
  ) async => (await web.dispatch({
    'targets': ['1', '2'],
    'action': {
      'panel': {'item': item, 'value': value},
    },
  }, s))!;

  Map<String, Object> event(
    String projector,
    num value,
    int seq, {
    String entry = 'contrast',
  }) => {'entry': entry, 'projector': projector, 'value': value, 'seq': seq};

  test('a number sent from elsewhere reaches an operator page', () async {
    final page = await connect(signIn('9876'));
    await elsewhere('VCN:060');
    await pumpEventQueue();
    expect(page.sent, [event('1', 60, 1), event('2', 60, 2)]);
  });

  test('a number with decimals goes as a person reads it', () async {
    final page = await connect(signIn('9876'));
    await elsewhere('VXX:HLGS1=1.10', to: ['1']);
    await pumpEventQueue();
    expect(page.sent, [event('1', 1.1, 1, entry: 'hlg-system-gamma')]);
  });

  test('only a number of an item that sends at once is told', () async {
    final page = await connect(signIn('9876'));
    // Sharpness has its send button; the others are no number at all.
    for (final command in ['VSR:009', 'VCN:999', 'OSH:1', 'QVS']) {
      await elsewhere(command);
    }
    await pumpEventQueue();
    expect(page.sent, isEmpty);
  });

  test('a command no projector got is not told', () async {
    final page = await connect(signIn('9876'));
    fake.commandSucceeds['10.0.0.1'] = false;
    await elsewhere('VCN:060', to: ['1']);
    await pumpEventQueue();
    expect(page.sent, isEmpty);
  });

  test('a viewer is never told, nor a page once it is locked', () async {
    final viewer = await connect(signIn('1234'));
    final session = signIn('9876');
    final locked = await connect(session);
    web.auth.lock(session);
    await elsewhere('VCN:060');
    await pumpEventQueue();
    expect(viewer.sent, isEmpty);
    expect(locked.sent, isEmpty);
  });

  test('the reply counts its own numbers, which were told before it', () async {
    final session = signIn('9876');
    final page = await connect(session);
    await elsewhere('VCN:050');
    final reply = await press(session, 'i-1', 41);
    expect(reply['seq'], 4);
    await pumpEventQueue();
    expect(page.sent.map((e) => (e['value'], e['seq'])), [
      (50, 1),
      (50, 2),
      (41, 3),
      (41, 4),
    ]);
  });

  test(
    'a number from elsewhere during a press is counted by its reply',
    () async {
      final session = signIn('9876');
      final page = await connect(session);
      final held = fake.holdCommands['10.0.0.2'] = Completer<void>();
      final pending = press(session, 'i-1', 41);
      await pumpEventQueue();
      // Projector 1 has 41 by now, and 60 after it.
      await elsewhere('VCN:060', to: ['1']);
      held.complete();
      expect((await pending)['seq'], 3);
      await pumpEventQueue();
      expect(page.sent.map((e) => (e['projector'], e['value'], e['seq'])), [
        ('1', 41, 1),
        ('1', 60, 2),
        ('2', 41, 3),
      ]);
    },
  );
}
