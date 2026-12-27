import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:clock/clock.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/core/services/panasonic_protocol_service.dart';
import 'package:projector_grid/core/services/web_api.dart';
import 'package:projector_grid/core/services/web_auth.dart';
import 'package:projector_grid/features/workspace/domain/command_library/library_catalog.dart';
import 'package:projector_grid/features/workspace/domain/command_library/library_entry.dart';
import 'package:projector_grid/features/workspace/domain/command_panel.dart';
import 'package:projector_grid/features/workspace/domain/command_panel_edit.dart';
import 'package:projector_grid/features/workspace/domain/command_source.dart';
import 'package:projector_grid/features/workspace/domain/custom_command.dart';
import 'package:projector_grid/features/workspace/domain/panel_support.dart';
import 'package:projector_grid/features/workspace/domain/panel_values.dart';
import 'package:projector_grid/features/workspace/domain/projector_node.dart';
import 'package:projector_grid/features/workspace/domain/projector_series.dart';
import 'package:projector_grid/features/workspace/presentation/providers/app_settings_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/command_panel_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/event_log_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/panel_reader_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/selection_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/web_panel_watches.dart';
import 'package:projector_grid/features/workspace/presentation/providers/web_server_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';
import 'package:shelf/shelf.dart';

import '../helpers/fake_protocol_service.dart';
import '../helpers/test_config_dir.dart';

const _model = 'PT-RQ25K';
const _ms = Duration(milliseconds: 1);
const _second = Duration(seconds: 1);

/// Projectors that take [latency] for an answer; the signal watch's own
/// queries are not counted.
class _Projectors extends FakeProtocolService {
  Duration latency = const Duration(milliseconds: 14);
  final List<({String ip, String cmd, Duration at})> log = [];
  final Map<String, int> _out = {};

  /// The most queries at once, over all projectors and at one of them.
  int mostAtOnce = 0;
  int mostAtOne = 0;

  final Stopwatch _time = clock.stopwatch()..start();
  Duration get now => _time.elapsed;

  @override
  Future<String?> sendQuickQuery(
    String ip,
    int port,
    String login,
    String password,
    String cmd,
  ) async {
    if (cmd == 'QVX:NSGS1') return 'NSGS1=1080/60p';
    log.add((ip: ip, cmd: cmd, at: now));
    _out[ip] = (_out[ip] ?? 0) + 1;
    mostAtOne = max(mostAtOne, _out[ip]!);
    mostAtOnce = max(mostAtOnce, _out.values.fold(0, (a, b) => a + b));
    try {
      final reply = await super.sendQuickQuery(ip, port, login, password, cmd);
      await Future<void>.delayed(latency);
      return reply;
    } finally {
      _out[ip] = _out[ip]! - 1;
    }
  }

  List<String> sentTo(String id) => [
    for (final q in log)
      if (q.ip == _ip(id)) q.cmd,
  ];

  List<String> get sent => [for (final q in log) q.cmd];
}

String _ip(String id) => '10.0.0.$id';

ProjectorNode _on(String id) => ProjectorNode(
  id: id,
  name: _model,
  ipAddress: _ip(id),
  x: 40,
  y: 40,
  connectionStatus: ConnectionStatus.connected,
  powerStatus: PowerStatus.on,
  signal: '1080/60p',
  input: 'HDMI 1',
  polled: true,
);

CommandPanel _panelOf(List<PanelItem> items) => CommandPanel(
  page: 'p-1',
  pages: [
    PanelPage(
      id: 'p-1',
      name: 'Show',
      cards: [PanelCard(id: 'c-1', title: 'All', items: items)],
    ),
  ],
);

final _panel = _panelOf(const [
  PanelItem(id: 'i-mode', entry: 'picture-mode'),
  PanelItem(id: 'i-contrast', entry: 'contrast'),
  PanelItem(id: 'i-freeze', entry: 'freeze'),
  PanelItem(id: 'i-contrast-2', entry: 'contrast'),
  PanelItem(id: 'i-key', entry: 'status-key'),
  PanelItem(
    id: 'i-raw',
    raw: CustomCommand(id: '1', name: 'Look', command: 'QPM'),
  ),
  PanelItem(
    id: 'i-newer',
    entry: 'from-a-newer-version',
    unknownJson: {'id': 'i-newer', 'command': 'QVX:SECRET'},
  ),
]);

const _items = ['i-mode', 'i-contrast', 'i-freeze'];
const _queries = ['QPM', 'QVR', 'QFZ'];

final _viewerHash = hashPin('1234', random: Random(1));
final _operatorHash = hashPin('9876', random: Random(2));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  useTempConfigDir();

  late FakeAsync time;
  late _Projectors fake;
  late ProviderContainer c;
  late WebServerNotifier web;
  late Handler api;

  void wait(Duration d) => time.elapse(d);

  void run(void Function() body, {List<ProjectorNode>? nodes}) =>
      fakeAsync((async) {
        time = async;
        fake = _Projectors()
          ..rawResponses.addAll({
            'QPM': 'CIN',
            'QVR': '040',
            'QFZ': '0',
            kDetectedLensQuery: 'LNES6=ET-D75LE20',
          });
        c = ProviderContainer(
          overrides: [protocolServiceProvider.overrideWithValue(fake)],
        );
        final all = nodes ?? [for (var i = 1; i <= 6; i++) _on('$i')];
        for (final n in all) {
          fake.pollResults[n.ipAddress] = (
            ProbeResult.online,
            telemetry(modelName: n.name),
          );
        }
        c.read(appSettingsProvider.notifier)
          ..setWebViewerPinHash(_viewerHash)
          ..setWebOperatorPinHash(_operatorHash)
          ..setWebAllowControl(true);
        c.read(workspaceProvider.notifier).setNodes(all);
        c.read(commandPanelProvider.notifier).edit((_) => _panel);
        web = c.read(webServerProvider.notifier);
        api = WebApi(auth: web.auth, hub: web.hub, source: web).handler;
        async.flushMicrotasks();
        body();
        c.dispose();
        async.elapse(fake.latency);
        expect(async.pendingTimers.where((t) => !t.isPeriodic), isEmpty);
        expect(fake.mostAtOne, lessThanOrEqualTo(1));
      });

  String signIn({String pin = '9876'}) => (web.auth.login(
    ip: '10.0.0.200',
    pin: pin,
    viewerPinHash: _viewerHash,
    operatorPinHash: _operatorHash,
  ) as LoginOk).session.token;

  (int, Object?) post(String token, String path, Object? body) {
    late (int, Object?) result;
    unawaited(
      Future(() async {
        final r = await api(
          Request(
            'POST',
            Uri.parse('http://localhost$path'),
            headers: {'authorization': 'Bearer $token'},
            body: body is String || body is Stream<List<int>>
                ? body
                : jsonEncode(body),
          ),
        );
        final text = await r.readAsString();
        result = (r.statusCode, text.isEmpty ? null : jsonDecode(text));
      }),
    );
    wait(Duration.zero);
    return result;
  }

  /// A browser tab with its event stream.
  _Tab open(String token) {
    final tab = _Tab(token);
    unawaited(
      Future(() async {
        final r = await api(
          Request(
            'GET',
            Uri.parse('http://localhost/api/events'),
            headers: {'authorization': 'Bearer $token'},
          ),
        );
        tab.listen(r.read());
      }),
    );
    wait(Duration.zero);
    return tab;
  }

  Object? ask(
    _Tab tab,
    String? projector, {
    List<String> items = _items,
    bool lens = false,
    int status = 200,
  }) {
    final (code, json) = post(tab.token, '/api/panel/values', {
      'stream': tab.id,
      'projector': projector,
      'items': items,
      'lens': lens,
    });
    expect(code, status);
    return json;
  }

  Json values(Object? json) => (json! as Json)['values']! as Json;

  /// The app's own control bar on projector [id].
  void bar(String id, {List<String> entries = const ['picture-mode']}) {
    c
        .read(panelReaderProvider.notifier)
        .show(
          'bar',
          items: [for (final e in entries) PanelItem(id: e, entry: e)],
        );
    c.read(selectionProvider.notifier).selectOnly(id);
  }

  void poll() {
    c.read(workspaceProvider.notifier).refreshAll();
    wait(_second);
  }

  void send(String cmd, String id) => c
      .read(workspaceProvider.notifier)
      .sendCommandToNodes([id], cmd, source: CommandSource.controlBar);

  group('one tab', () {
    test('is answered with what is known and gets the rest as events', () {
      run(() {
        final tab = open(signIn());
        final start = fake.now;
        final first = ask(tab, '1', lens: true);
        expect(first, {
          'revision': 1,
          'projector': '1',
          'values': isEmpty,
          'lens': null,
        });
        wait(_second);
        // The rules of the control bar: 300 ms, then one after the other.
        expect(
          [for (final q in fake.log) (q.cmd, (q.at - start).inMilliseconds)],
          [('QPM', 300), ('QVR', 314), ('QFZ', 328), (kDetectedLensQuery, 342)],
        );
        expect(tab.values.last, {
          'revision': isA<int>(),
          'projector': '1',
          'values': {
            'i-mode': _known(option: 'cinema'),
            'i-contrast': _known(number: 40),
            'i-freeze': _known(option: 'off'),
          },
          'lens': 'ET-D75LE20',
        });
        final revisions = [
          (first! as Json)['revision']! as int,
          for (final v in tab.values) v['revision']! as int,
        ];
        expect(revisions, [...revisions.toSet()]..sort());

        // Asked again it knows all of it, and reads nothing.
        fake.log.clear();
        final again = ask(tab, '1', lens: true)! as Json;
        expect(
          {...again}..remove('revision'),
          {...tab.values.last}..remove('revision'),
        );
        wait(_second);
        expect(fake.log, isEmpty);
      });
    });

    test('two items of one entry are read once and both told', () {
      run(() {
        final tab = open(signIn());
        ask(tab, '1', items: ['i-contrast', 'i-contrast-2']);
        wait(_second);
        expect(fake.sent, ['QVR']);
        expect(values(tab.values.last), {
          'i-contrast': _known(number: 40),
          'i-contrast-2': _known(number: 40),
        });
      });
    });

    test('an unknown item, a raw one and one without a query are left out', () {
      run(() {
        final tab = open(signIn());
        ask(tab, '1', items: ['i-raw', 'i-newer', 'i-key', 'gone', 'QPM']);
        wait(_second);
        poll();
        expect(fake.log, isEmpty);
        expect(tab.values, isEmpty);
      });
    });

    test('hears what came of a send, in the value\'s own form', () {
      run(() {
        final tab = open(signIn());
        ask(tab, '1');
        wait(_second);
        fake.log.clear();
        send('VCN:045', '1');
        time.flushMicrotasks();
        // The first event after a pause goes out with the change.
        expect(values(tab.values.last)['i-contrast'], {
          ..._known(number: 40),
          'sent': {'option': null, 'number': 45, 'outcome': 'awaited'},
        });
        wait(const Duration(seconds: 3));
        expect(values(tab.values.last)['i-contrast'], {
          ..._known(number: 40),
          'sent': {'option': null, 'number': 45, 'outcome': 'notTaken'},
        });
        expect(fake.sent, ['QVR', 'QPM', 'QFZ', 'QVR']);

        fake.rawResponses['QPM'] = 'ER401';
        send('VPM:STD', '1');
        wait(const Duration(seconds: 3));
        expect(values(tab.values.last)['i-mode'], {
          'state': 'notReadable',
          'option': null,
          'number': null,
          'sent': {
            'option': 'standard',
            'number': null,
            'outcome': 'notReadable',
          },
        });
      });
    });

    test('an unknown value comes without what the projector wrote', () {
      run(() {
        fake.rawResponses['QPM'] = 'XYZZY';
        final tab = open(signIn());
        ask(tab, '1');
        wait(_second);
        expect(values(tab.values.last)['i-mode'], {
          'state': 'unknown',
          'option': null,
          'number': null,
          'sent': null,
        });
        expect(tab.text, isNot(contains('XYZZY')));
      });
    });

    test('what changes together is one event', () {
      run(() {
        final tab = open(signIn());
        ask(tab, '1', lens: true);
        wait(_second);
        final before = tab.values.length;
        c.read(workspaceProvider.notifier).setNodes([
          _on('1').copyWith(powerStatus: PowerStatus.standby),
        ]);
        wait(_second);
        expect(tab.values, hasLength(before + 1));
        expect(
          values(tab.values.last).values.map((v) => (v! as Json)['state']),
          everyElement('notReadable'),
        );
        expect(tab.values.last['lens'], isNull);
      });
    });

    test('a page of thirty takes an event each 50 ms, not one per answer', () {
      run(() {
        final thirty = [
          for (final e in kLibraryCatalog)
            if (e.query != null && projectorTakes(e, _model)) e,
        ].take(30).toList();
        for (final e in thirty) {
          fake.rawResponses[e.query!] = 'ER401';
        }
        c
            .read(commandPanelProvider.notifier)
            .edit(
              (_) => _panelOf([
                for (final e in thirty) PanelItem(id: 'i-${e.id}', entry: e.id),
              ]),
            );
        final tab = open(signIn());
        ask(tab, '1', items: [for (final e in thirty) 'i-${e.id}']);
        wait(const Duration(seconds: 2));
        expect(fake.log, hasLength(30));
        expect(tab.values.length, inInclusiveRange(8, 11));
        expect(values(tab.values.last), hasLength(30));
      });
    });

    test('ten projectors passed at 200 ms: nothing is read', () {
      run(() {
        final tab = open(signIn());
        for (var i = 0; i < 10; i++) {
          ask(tab, '${i % 6 + 1}');
          wait(const Duration(milliseconds: 200));
        }
        ask(tab, null);
        wait(_second);
        expect(fake.log, isEmpty);
      });
    });

    test('back within a minute the answer has the values at once', () {
      run(() {
        final tab = open(signIn());
        ask(tab, '1');
        wait(_second);
        expect(values(ask(tab, '2')), isEmpty);
        wait(_second);
        fake.log.clear();
        expect(values(ask(tab, '1')), hasLength(3));
        wait(_second);
        expect(fake.sent, _queries);
      });
    });

    test('only what is new of a card that opens, at once', () {
      run(() {
        final tab = open(signIn());
        ask(tab, '1', items: ['i-mode']);
        wait(_second);
        fake.log.clear();
        ask(tab, '1', items: ['i-mode', 'i-freeze']);
        wait(const Duration(milliseconds: 20));
        expect(fake.sent, ['QFZ']);
      });
    });

    test('an item the app removes is no longer read', () {
      run(() {
        final tab = open(signIn());
        ask(tab, '1');
        wait(_second);
        c
            .read(commandPanelProvider.notifier)
            .edit((p) => removeItem(p, 'i-contrast'));
        wait(_second);
        expect(values(tab.values.last).keys, ['i-mode', 'i-freeze']);
        fake.log.clear();
        poll();
        expect(fake.sent, ['QPM', 'QFZ']);
        // A number the app remembers changes nothing for the tab.
        final events = tab.values.length;
        c.read(commandPanelProvider.notifier).setPick('i-mode', 'standard');
        wait(_second);
        expect(tab.values, hasLength(events));
      });
    });

    test('a projector that is not there', () {
      run(() {
        final tab = open(signIn());
        ask(tab, '1');
        wait(_second);
        fake.log.clear();
        expect(ask(tab, 'gone'), {
          'revision': isA<int>(),
          'projector': null,
          'values': isEmpty,
          'lens': null,
        });
        // The one before is not looked at any more either.
        poll();
        expect(fake.log, isEmpty);
      });
    });
  });

  group('app and tabs', () {
    test('on one projector: one reading with the items of all', () {
      run(() {
        final token = signIn();
        final a = open(token);
        final b = open(token);
        bar('1', entries: ['picture-mode', 'contrast']);
        wait(const Duration(milliseconds: 100));
        ask(a, '1', items: ['i-contrast', 'i-freeze']);
        wait(const Duration(milliseconds: 100));
        ask(b, '1', items: ['i-mode', 'i-contrast', 'i-freeze']);
        wait(_second);
        // The app's items at its 300 ms, the tab's own at the tab's.
        expect(fake.sent, _queries);
        expect(c.read(panelReaderProvider).values.keys, [
          'picture-mode',
          'contrast',
        ]);
        expect(values(a.values.last).keys, ['i-contrast', 'i-freeze']);
        expect(values(b.values.last), hasLength(3));

        fake.log.clear();
        poll();
        expect(fake.sent, _queries);

        // A send: its item, then the others, each once.
        fake
          ..log.clear()
          ..rawResponses['QVR'] = '045';
        send('VCN:045', '1');
        wait(const Duration(seconds: 3));
        expect(fake.sent, ['QVR', 'QPM', 'QFZ']);

        // A value that is not taken is looked at a second time once.
        fake.log.clear();
        send('VCN:050', '1');
        wait(const Duration(seconds: 3));
        expect(fake.sent, ['QVR', 'QPM', 'QFZ', 'QVR']);
        for (final tab in [a, b]) {
          expect(
            (values(tab.values.last)['i-contrast']! as Json)['sent'],
            containsPair('outcome', 'notTaken'),
          );
        }
        expect(
          c.read(panelReaderProvider).values['contrast']!.sent!.outcome,
          SentOutcome.notTaken,
        );
      });
    });

    test('a tab that leaves takes only its own items along', () {
      run(() {
        final tab = open(signIn());
        bar('1');
        ask(tab, '1', items: ['i-contrast', 'i-freeze'], lens: true);
        wait(_second);
        fake.log.clear();
        final before = c.read(panelReaderProvider);
        ask(tab, null);
        poll();
        expect(fake.sent, ['QPM']);
        expect(c.read(panelReaderProvider), same(before));

        // And the bar likewise.
        ask(tab, '1', items: ['i-freeze']);
        wait(_second);
        c.read(selectionProvider.notifier).clear();
        fake.log.clear();
        poll();
        expect(fake.sent, ['QFZ']);
        expect(c.read(panelReaderProvider), const PanelReadings());
      });
    });

    test('a send before an item was opened says nothing about it', () {
      run(() {
        final tab = open(signIn());
        bar('1', entries: ['contrast']);
        wait(_second);
        send('VCN:045', '1');
        wait(const Duration(seconds: 3));
        expect(
          c.read(panelReaderProvider).values['contrast']!.sent!.outcome,
          SentOutcome.notTaken,
        );
        ask(tab, '1', items: ['i-contrast']);
        wait(_second);
        final json = ask(tab, '1', items: ['i-contrast']);
        expect(values(json)['i-contrast'], _known(number: 40));
      });
    });

    test('each on its own projector, side by side', () {
      run(() {
        final tab = open(signIn());
        fake.latency = const Duration(milliseconds: 100);
        bar('1', entries: ['picture-mode', 'contrast', 'freeze']);
        ask(tab, '2');
        wait(const Duration(milliseconds: 650));
        expect(fake.sentTo('1'), _queries);
        expect(fake.sentTo('2'), _queries);
        expect(c.read(panelReaderProvider).projectorId, '1');
        expect(fake.mostAtOnce, 2);
      });
    });
  });

  group('a change of the project between two looks at a busy projector', () {
    /// Everybody on projector 1 wants to ask it, and it has just stopped being
    /// busy: the next look, 50 ms after the last one, would send a query.
    void waitForBusy({required int tabs, required bool withBar}) {
      final token = signIn();
      final workspace = c.read(workspaceProvider.notifier);
      workspace.claimNodeForExternalPoll('1');
      if (withBar) bar('1');
      for (var i = 0; i < tabs; i++) {
        ask(open(token), '1');
      }
      wait(const Duration(milliseconds: 310));
      workspace.releaseNodeFromExternalPoll('1');
      expect(fake.log, isEmpty);
    }

    for (final (tabs, withBar) in [(1, true), (2, false)]) {
      test('its removal, with ${withBar ? 'the bar and a tab' : 'two tabs'} '
          'on it: it is not asked', () {
        run(() {
          waitForBusy(tabs: tabs, withBar: withBar);
          c.read(workspaceProvider.notifier).deleteNode('1');
          wait(const Duration(seconds: 2));
          expect(fake.log, isEmpty);
        });
      });
    }

    for (final (name, change)
        in <(String, ProjectorNode Function(ProjectorNode))>[
          ('standby', (n) => n.copyWith(powerStatus: PowerStatus.standby)),
          ('another signal', (n) => n.copyWith(signal: '720/50p')),
        ]) {
      test('$name as the bar turns away from it: no query before its time', () {
        run(() {
          waitForBusy(tabs: 1, withBar: true);
          // Only 1 of the two selected is in the project; the change that
          // brings the other one takes 1 off the bar.
          c.read(selectionProvider.notifier).set({'1', '9'});
          expect(c.read(panelReaderProvider).projectorId, '1');
          final start = fake.now;
          c.read(workspaceProvider.notifier).setNodes([
            change(_on('1')),
            _on('9'),
          ]);
          wait(const Duration(seconds: 2));
          expect(c.read(panelReaderProvider), const PanelReadings());
          expect(
            [
              for (final q in fake.log)
                (q.ip, q.cmd, (q.at - start).inMilliseconds),
            ],
            name == 'standby'
                ? isEmpty
                : [
                    (_ip('1'), 'QPM', 300),
                    (_ip('1'), 'QVR', 314),
                    (_ip('1'), 'QFZ', 328),
                  ],
          );
        });
      });
    }
  });

  group('five tabs on five projectors', () {
    test('four at once with the app\'s, which never waits', () {
      run(() {
        fake.latency = const Duration(milliseconds: 200);
        final token = signIn();
        for (var i = 1; i <= 5; i++) {
          ask(open(token), '$i');
        }
        wait(const Duration(milliseconds: 400));
        // All places of the pages are taken when the app starts to look.
        bar('6', entries: ['picture-mode', 'contrast', 'freeze']);
        final start = fake.now;
        wait(const Duration(seconds: 5));
        expect(
          [
            for (final q in fake.log)
              if (q.ip == _ip('6')) (q.at - start).inMilliseconds,
          ],
          [300, 500, 700],
        );
        expect(fake.mostAtOnce, 4);
        for (var i = 1; i <= 5; i++) {
          expect(fake.sentTo('$i'), _queries, reason: '$i');
        }
      });
    });

    test('the app\'s goes at once also when those it left do not answer', () {
      run(() {
        fake.latency = const Duration(seconds: 3);
        final token = signIn();
        for (var i = 1; i <= 3; i++) {
          ask(open(token), '$i', items: ['i-mode']);
        }
        wait(const Duration(milliseconds: 400));
        final starts = <String, int>{};
        for (final id in ['4', '5', '6']) {
          bar(id);
          final start = fake.now;
          wait(const Duration(milliseconds: 400));
          starts[id] = (fake.log.singleWhere((q) => q.ip == _ip(id)).at - start)
              .inMilliseconds;
        }
        expect(starts, {'4': 300, '5': 300, '6': 300});
        // Two it left are out beside the four.
        expect(fake.mostAtOnce, 6);

        // Those it left take the pages' places until they answer.
        ask(open(token), '1', items: ['i-freeze']);
        wait(const Duration(seconds: 10));
        expect(fake.sentTo('1'), ['QPM', 'QFZ']);
        expect(fake.mostAtOnce, 6);
      });
    });

    test('take turns, so none waits for a long page of another', () {
      run(() {
        fake.latency = const Duration(milliseconds: 200);
        final token = signIn();
        for (var i = 1; i <= 5; i++) {
          ask(open(token), '$i');
        }
        wait(const Duration(milliseconds: 300 + 200 + 1));
        expect({for (final q in fake.log.take(5)) q.ip}, hasLength(5));
        wait(const Duration(seconds: 5));
        expect(fake.mostAtOnce, PanelReaderNotifier.mostOthers);
        expect(fake.log, hasLength(15));
      });
    });

    test('three that do not answer hold up the others for one query', () {
      run(() {
        fake.latency = const Duration(seconds: 3);
        for (var i = 1; i <= 3; i++) {
          fake.rawResponsesByIp[_ip('$i')] = {
            for (final q in _queries) q: null,
          };
        }
        final token = signIn();
        final tabs = [for (var i = 1; i <= 5; i++) open(token)];
        for (final (i, tab) in tabs.indexed) {
          ask(tab, '${i + 1}');
        }
        wait(const Duration(milliseconds: 3301));
        expect(fake.sentTo('4'), ['QPM']);
        expect(fake.sentTo('5'), ['QPM']);
        wait(const Duration(seconds: 10));
        for (var i = 1; i <= 3; i++) {
          expect(fake.sentTo('$i'), ['QPM']);
        }
        expect(fake.sentTo('5'), _queries);
      });
    });
  });

  test('values go to the tab that asked and to no other', () {
    run(() {
      final token = signIn();
      final asking = open(token);
      final others = [open(token), open(signIn()), open(signIn(pin: '1234'))];
      ask(asking, '1');
      wait(_second);
      expect(asking.values, isNotEmpty);
      for (final tab in others) {
        expect(tab.values, isEmpty);
      }
      // Two tabs of one session at different projectors.
      ask(others.first, '2', items: ['i-freeze']);
      wait(_second);
      expect(others.first.values.map((v) => v['projector']), everyElement('2'));
      expect(asking.values.map((v) => v['projector']), everyElement('1'));
    });
  });

  group('ends', () {
    final ways = <String, void Function(_Tab tab)>{
      'when the tab says so': (tab) => ask(tab, null),
      'when its event stream ends': (tab) => tab.close(),
      'on sign-out': (tab) =>
          expect(post(tab.token, '/api/logout', '').$1, 204),
      'on sign-out from Preferences': (tab) => web.signOut(tab.token),
      'on lock': (tab) => expect(post(tab.token, '/api/lock', '').$1, 200),
      'when control is no longer allowed': (_) => web.setAllowControl(false),
      'with a new operator PIN': (_) => web.setOperatorPin('5555'),
      'when the server stops': (_) => unawaited(web.stop()),
      'when its projector is removed': (_) =>
          c.read(workspaceProvider.notifier).deleteNode('1'),
      'with another project': (_) =>
          c.read(workspaceProvider.notifier).setNodes([_on('7')]),
      'one minute after its last word': (_) => wait(WebPanelWatches.lease),
    };
    for (final MapEntry(key: name, value: end) in ways.entries) {
      test(name, () {
        run(() {
          final tab = open(signIn());
          ask(tab, '1');
          wait(_second);
          expect(fake.sent, _queries);
          end(tab);
          wait(_second);
          fake.log.clear();
          final events = tab.values.length;
          poll();
          send('VCN:045', '1');
          wait(const Duration(minutes: 3));
          expect(fake.log, isEmpty);
          expect(tab.values, hasLength(events));
        });
      });

      if (name.contains('minute')) continue;
      test('$name, in the middle of a reading', () {
        run(() {
          final tab = open(signIn());
          ask(tab, '1');
          wait(PanelReaderNotifier.settle + _ms);
          expect(fake.sent, ['QPM']);
          end(tab);
          wait(const Duration(seconds: 5));
          expect(fake.sent, ['QPM']);
        });
      });
    }

    test('for one tab only, while another looks at the same projector', () {
      run(() {
        final token = signIn();
        final a = open(token);
        final b = open(token);
        ask(a, '1');
        ask(b, '1', items: ['i-freeze']);
        wait(_second);
        a.close();
        wait(_second);
        fake.log.clear();
        poll();
        expect(fake.sent, ['QFZ']);
      });
    });

    test('with the app', () {
      for (final when in const [100, 305, 1000]) {
        run(() {
          final tab = open(signIn());
          ask(tab, '1');
          wait(Duration(milliseconds: when));
          c.dispose();
          final count = fake.log.length;
          wait(const Duration(minutes: 2));
          expect(fake.log, hasLength(count));
          expect(time.pendingTimers, isEmpty);
        });
      }
    });

    test('a lock is told by `access` alone, and unlocked the tab asks '
        'again', () {
      run(() {
        final tab = open(signIn());
        ask(tab, '1');
        wait(_second);
        final events = tab.values.length;
        post(tab.token, '/api/lock', '');
        wait(_second);
        expect(tab.values, hasLength(events));
        // The first one opened the stream.
        expect(tab._data(accessEvent), [
          {'role': 'operator', 'controlAllowed': true},
          {'role': 'viewer', 'controlAllowed': true},
        ]);
        ask(tab, '1', status: 403);
        web.auth.unlock(web.auth.sessions.single, '9876', _operatorHash);
        expect(values(ask(tab, '1')), hasLength(3));
      });
    });

    test('the tab hears that its projector is gone', () {
      run(() {
        final tab = open(signIn());
        ask(tab, '1');
        wait(_second);
        c.read(workspaceProvider.notifier).deleteNode('1');
        wait(_second);
        expect(tab.values.last, {
          'revision': isA<int>(),
          'projector': null,
          'values': isEmpty,
          'lens': null,
        });
      });
    });

    test('an address given back by an undo: the values go with the unit', () {
      run(() {
        fake.reachable[_ip('9')] = true;
        fake.pollResults[_ip('9')] = (
          ProbeResult.online,
          telemetry(modelName: _model),
        );
        fake.rawResponsesByIp[_ip('9')] = {'QVR': '045'};
        final tab = open(signIn());
        ask(tab, '1', items: ['i-contrast'], lens: true);
        wait(_second);
        final workspace = c.read(workspaceProvider.notifier)
          ..updateNode('1', _ip('9'), 1024, '', '');
        wait(_second);
        expect(values(tab.values.last), {'i-contrast': _known(number: 45)});

        workspace.undo();
        wait(Duration.zero);
        expect(values(tab.values.last), isEmpty);
        expect(tab.values.last['projector'], '1');
        expect(tab.values.last['lens'], isNull);
        wait(_second);
        expect(values(tab.values.last), {'i-contrast': _known(number: 40)});
      });
    });

    test('not while the tab repeats its request, which reads nothing', () {
      run(() {
        c.read(workspaceProvider.notifier).setPollingInterval(3600);
        final tab = open(signIn());
        ask(tab, '1');
        wait(_second);
        fake.log.clear();
        final events = tab.values.length;
        for (var i = 0; i < 10; i++) {
          wait(WebPanelWatches.lease - const Duration(seconds: 2));
          ask(tab, '1');
        }
        expect(fake.log, isEmpty);
        expect(tab.values, hasLength(events));
        poll();
        expect(fake.sent, _queries);

        // The last word was a minute ago: told, and asked again it goes on.
        wait(WebPanelWatches.lease);
        expect(tab.values.last['projector'], isNull);
        ask(tab, '1');
        fake.log.clear();
        poll();
        expect(fake.sent, _queries);
      });
    });
  });

  test('no query while no tab and no bar asks', () {
    run(() {
      final tab = open(signIn());
      c.read(selectionProvider.notifier).selectOnly('1');
      send('VCN:045', '1');
      wait(const Duration(minutes: 3));
      expect(fake.log, isEmpty);
      expect(tab.values, isEmpty);
    });
  });

  group('refused', () {
    test('a viewer, and everybody while control is off', () {
      run(() {
        final viewer = open(signIn(pin: '1234'));
        expect(ask(viewer, '1', status: 403), {'error': 'forbidden'});
        web.setAllowControl(false);
        expect(ask(viewer, '1', status: 404), {'error': 'not_found'});
        wait(_second);
        expect(fake.log, isEmpty);
      });
    });

    test('a request that is not one, and it changes nothing', () {
      run(() {
        final tab = open(signIn());
        ask(tab, '1');
        final good = {
          'stream': tab.id,
          'projector': '2',
          'items': ['i-mode'],
          'lens': false,
        };
        for (final bad in <Object>[
          'nope',
          <Object>[],
          <String, Object?>{},
          {...good}..remove('projector'),
          {...good, 'projector': 2},
          {...good, 'stream': 1},
          {...good, 'items': 'i-mode'},
          {
            ...good,
            'items': [1],
          },
          {...good, 'lens': null},
          {...good, 'command': 'QPM'},
          {
            ...good,
            'items': [for (var i = 0; i <= 1000; i++) 'i-$i'],
          },
          {
            ...good,
            'items': ['x' * WebApi.maxPanelValuesBodyBytes],
          },
        ]) {
          final (status, json) = post(tab.token, '/api/panel/values', bad);
          expect(status, 400, reason: '$bad');
          expect(json, {'error': 'bad_request'});
        }
        wait(_second);
        expect(fake.sentTo('1'), _queries);
        expect(fake.sentTo('2'), isEmpty);
      });
    });

    test('a stream that has ended or is another session\'s', () {
      run(() {
        final a = open(signIn());
        final b = open(signIn());
        ask(a, '1');
        final (status, _) = post(b.token, '/api/panel/values', {
          'stream': a.id,
          'projector': null,
          'items': <String>[],
          'lens': false,
        });
        expect(status, 409);
        wait(_second);
        expect(fake.sent, _queries);
        b.close();
        wait(_second);
        expect(ask(b, '2', status: 409), {'error': 'conflict'});
        wait(_second);
        expect(fake.sentTo('2'), isEmpty);
      });
    });

    test('a session locked while its request comes in', () {
      run(() {
        final tab = open(signIn());
        final body = utf8.encode(
          jsonEncode({
            'stream': tab.id,
            'projector': '1',
            'items': _items,
            'lens': false,
          }),
        );
        final parts = StreamController<List<int>>();
        int? status;
        unawaited(
          Future(() async {
            final r = await api(
              Request(
                'POST',
                Uri.parse('http://localhost/api/panel/values'),
                headers: {'authorization': 'Bearer ${tab.token}'},
                body: parts.stream,
              ),
            );
            status = r.statusCode;
          }),
        );
        parts.add(body.sublist(0, 10));
        wait(_second);
        expect(status, isNull);
        post(tab.token, '/api/lock', '');
        parts.add(body.sublist(10));
        unawaited(parts.close());
        wait(_second);
        expect(status, 409);
        expect(fake.log, isEmpty);
      });
    });
  });

  test('no command and no query leaves the app, over the whole catalog, and '
      'nothing is logged', () {
    final series = knownSeriesKeys.toList();
    run(
      () {
        c.read(workspaceProvider.notifier).setPollingInterval(3600);
        final entries = [
          for (final e in kLibraryCatalog)
            if (e.query != null) e,
        ];
        // Each answers the value its first command sets.
        for (final e in entries) {
          final command =
              e.commands.firstOrNull ??
              (e.kind as ValueKind).command((e.kind as ValueKind).start);
          fake.rawResponses[e.query!] = command.substring(
            command.indexOf(':') + 1,
          );
        }
        c
            .read(commandPanelProvider.notifier)
            .edit(
              (_) => _panelOf([
                for (final (i, e) in kLibraryCatalog.indexed)
                  PanelItem(id: 'i-$i', entry: e.id),
              ]),
            );
        final tab = open(signIn());
        final before = tab.text.length;
        final logged = c.read(eventLogProvider).length;
        final all = [for (var i = 0; i < kLibraryCatalog.length; i++) 'i-$i'];
        final answers = StringBuffer();
        final told = <String>{};
        for (var n = 1; n <= series.length; n++) {
          ask(tab, '$n', items: all, lens: true);
          wait(const Duration(seconds: 3));
          final answer = ask(tab, '$n', items: all, lens: true);
          answers.write(jsonEncode(answer));
          expect(
            values(answer),
            hasLength(
              entries.where((e) => projectorTakes(e, series[n - 1])).length,
            ),
            reason: series[n - 1],
          );
          for (final MapEntry(key: id, value: v) in values(answer).entries) {
            if ((v! as Json)['state'] == 'known') told.add(id);
          }
        }
        expect(told, hasLength(entries.length));
        expect(c.read(eventLogProvider), hasLength(logged));

        final text = '${tab.text.substring(before)}$answers';
        for (final e in kLibraryCatalog) {
          for (final secret in [?e.query, ...e.commands]) {
            expect(text, isNot(contains(secret)), reason: '${e.id}: $secret');
          }
        }
        expect(text, isNot(contains(kDetectedLensQuery)));
        expect(fake.sentCommands, isEmpty);
      },
      nodes: [
        for (final (i, s) in series.indexed) _on('${i + 1}').copyWith(name: s),
      ],
    );
  });
}

Json _known({String? option, num? number}) => {
  'state': 'known',
  'option': option,
  'number': number,
  'sent': null,
};

class _Tab {
  _Tab(this.token);

  final String token;
  final _text = StringBuffer();
  StreamSubscription<List<int>>? _sub;

  /// Of the `stream` event.
  late final String id = _data('stream').single['id']! as String;

  String get text => _text.toString();

  void listen(Stream<List<int>> stream) =>
      _sub = stream.listen((bytes) => _text.write(utf8.decode(bytes)));

  void close() => unawaited(_sub!.cancel());

  /// The data of every `panelValues` event.
  List<Json> get values => _data('panelValues');

  List<Json> _data(String name) {
    final lines = text.split('\n');
    return [
      for (var i = 0; i < lines.length - 1; i++)
        if (lines[i] == 'event: $name')
          jsonDecode(lines[i + 1].substring('data: '.length)) as Json,
    ];
  }
}
