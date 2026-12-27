/// What a stream says about who its page is: every connect carries the session's
/// access as it is now, so a page that was away while control was locked or
/// switched off does not go on showing what it may no longer do.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/core/services/web_api.dart';
import 'package:projector_grid/core/services/web_auth.dart';
import 'package:projector_grid/features/workspace/presentation/providers/app_settings_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/web_server_provider.dart';
import 'package:shelf/shelf.dart';

import '../helpers/fake_protocol_service.dart';
import '../helpers/provider_harness.dart';
import '../helpers/test_config_dir.dart';

class _Conn implements HttpConnectionInfo {
  @override
  InternetAddress get remoteAddress => InternetAddress('10.0.0.9');
  @override
  int get remotePort => 50000;
  @override
  int get localPort => 8080;
}

/// The events one stream has received so far.
class _Stream {
  _Stream(Stream<List<int>> bytes) {
    _sub = bytes.listen((b) => _text.write(utf8.decode(b)));
  }

  late final StreamSubscription<List<int>> _sub;
  final _text = StringBuffer();

  /// The names in the order they came.
  List<String> get names => [
    for (final line in _text.toString().split('\n'))
      if (line.startsWith('event: ')) line.substring('event: '.length),
  ];

  List<Object?> data(String name) {
    final lines = _text.toString().split('\n');
    return [
      for (var i = 0; i < lines.length - 1; i++)
        if (lines[i] == 'event: $name')
          jsonDecode(lines[i + 1].substring('data: '.length)),
    ];
  }

  Future<void> close() => _sub.cancel();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  useTempConfigDir();

  late WebServerNotifier web;
  late Handler api;

  setUp(() async {
    final c = makeContainer(FakeProtocolService());
    web = c.read(webServerProvider.notifier);
    web.setViewerPin('1234');
    web.setOperatorPin('9876');
    c.read(appSettingsProvider.notifier).setWebAllowControl(true);
    api = WebApi(auth: web.auth, hub: web.hub, source: web).handler;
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

  Future<Response> send(
    String method,
    String path,
    WebSession s, {
    Object? body,
  }) async => api(
    Request(
      method,
      Uri.parse('http://localhost$path'),
      body: body == null ? null : jsonEncode(body),
      headers: {'authorization': 'Bearer ${s.token}'},
      context: {'shelf.io.connection_info': _Conn()},
    ),
  );

  Future<_Stream> connect(WebSession s) async {
    final stream = _Stream((await send('GET', '/api/events', s)).read());
    addTearDown(stream.close);
    await pumpEventQueue();
    return stream;
  }

  Map<String, Object> access(String role, {required bool controlAllowed}) => {
    'role': role,
    'controlAllowed': controlAllowed,
  };

  test('a viewer is told it is one, before the panel', () async {
    final page = await connect(signIn('1234'));
    expect(page.data('access'), [access('viewer', controlAllowed: true)]);
    expect(
      page.names.indexOf('access'),
      lessThan(page.names.indexOf('panel')),
      reason: 'only an operator page fetches the panel',
    );
  });

  test('an operator is told it is one', () async {
    final page = await connect(signIn('9876'));
    expect(page.data('access'), [access('operator', controlAllowed: true)]);
  });

  test('a page that was away learns that control was switched off', () async {
    final session = signIn('9876');
    web.setAllowControl(false);
    final page = await connect(session);
    expect(page.data('access'), [access('viewer', controlAllowed: false)]);
    final refused = await send(
      'POST',
      '/api/actions',
      session,
      body: {
        'targets': 'all',
        'action': {'power': 'on'},
      },
    );
    expect(refused.statusCode, 404);
  });

  test('a page that was away learns that its session was locked', () async {
    final session = signIn('9876');
    expect((await send('POST', '/api/lock', session)).statusCode, 200);
    final page = await connect(session);
    expect(page.data('access'), [access('viewer', controlAllowed: true)]);
    final refused = await send(
      'POST',
      '/api/actions',
      session,
      body: {
        'targets': 'all',
        'action': {'power': 'on'},
      },
    );
    expect(refused.statusCode, 403);
  });

  test('and that it was unlocked, in another tab', () async {
    final session = signIn('1234');
    final unlocked = await send(
      'POST',
      '/api/unlock',
      session,
      body: {'pin': '9876'},
    );
    expect(unlocked.statusCode, 200);
    final page = await connect(session);
    expect(page.data('access'), [access('operator', controlAllowed: true)]);
  });

  test('a page of another session is not told', () async {
    final other = await connect(signIn('1234'));
    await connect(signIn('9876'));
    expect(other.data('access'), [access('viewer', controlAllowed: true)]);
  });
}
