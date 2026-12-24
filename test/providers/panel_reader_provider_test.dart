import 'dart:async';
import 'dart:math';

import 'package:clock/clock.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/core/services/panasonic_protocol_service.dart';
import 'package:projector_grid/features/workspace/domain/command_library/library_catalog.dart';
import 'package:projector_grid/features/workspace/domain/command_library/library_entry.dart';
import 'package:projector_grid/features/workspace/domain/command_panel.dart';
import 'package:projector_grid/features/workspace/domain/command_source.dart';
import 'package:projector_grid/features/workspace/domain/panel_support.dart';
import 'package:projector_grid/features/workspace/domain/panel_values.dart';
import 'package:projector_grid/features/workspace/domain/projector_node.dart';
import 'package:projector_grid/features/workspace/domain/projector_series.dart';
import 'package:projector_grid/features/workspace/presentation/providers/alerts_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/event_log_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/panel_reader_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/selection_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/signal_watch_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';

import '../helpers/fake_protocol_service.dart';
import '../helpers/test_config_dir.dart';

const _model = 'PT-RQ25K';
const _ms = Duration(milliseconds: 1);

/// Projectors that take [latency] for an answer, which holds the value they
/// had when the query came in.
class _Projectors extends FakeProtocolService {
  Duration latency = const Duration(milliseconds: 14);

  /// From a command's arrival, when it takes effect, to its reply.
  Duration commandLatency = Duration.zero;

  /// Queries fail as when the worker isolate ended.
  bool dies = false;

  /// Every quick query with the time it was sent at.
  final List<({String ip, String cmd, Duration at})> log = [];
  final Map<String, int> _out = {};

  /// The most queries of the reader one projector had at once.
  int mostAtOnce = 0;

  /// Runs when a command arrives, before its reply.
  void Function(String ip, String cmd)? onCommand;

  final Stopwatch _time = clock.stopwatch()..start();

  @override
  Future<String?> sendQuickQuery(
    String ip,
    int port,
    String login,
    String password,
    String cmd,
  ) async {
    log.add((ip: ip, cmd: cmd, at: _time.elapsed));
    if (dies) throw StateError('Protocol worker exited');
    final out = _out[ip] = (_out[ip] ?? 0) + (cmd == 'QVX:NSGS1' ? 0 : 1);
    mostAtOnce = max(mostAtOnce, out);
    try {
      final reply = await super.sendQuickQuery(ip, port, login, password, cmd);
      await Future<void>.delayed(latency);
      return reply;
    } finally {
      _out[ip] = _out[ip]! - (cmd == 'QVX:NSGS1' ? 0 : 1);
    }
  }

  @override
  Future<bool> sendCommand(
    String ip,
    int port,
    String login,
    String password,
    String cmd,
  ) async {
    onCommand?.call(ip, cmd);
    final taken = await super.sendCommand(ip, port, login, password, cmd);
    if (commandLatency > Duration.zero) {
      await Future<void>.delayed(commandLatency);
    }
    return taken;
  }

  void answer(String ip, String cmd, String? reply) =>
      (rawResponsesByIp[ip] ??= {})[cmd] = reply;

  List<String> sentTo(String ip) => [
    for (final q in log)
      if (q.ip == ip) q.cmd,
  ];

  List<String> get sent => [for (final q in log) q.cmd];
}

String _ip(String id) => '10.0.0.$id';

ProjectorNode _on(String id, {String model = _model}) => ProjectorNode(
  id: id,
  name: model,
  ipAddress: _ip(id),
  x: 40,
  y: 40,
  connectionStatus: ConnectionStatus.connected,
  powerStatus: PowerStatus.on,
  signal: '1080/60p',
  input: 'HDMI 1',
  polled: true,
);

PanelItem _item(String entry) => PanelItem(id: 'i-$entry', entry: entry);

/// Three items of the page most tests show, and what they answer.
final _page = [_item('picture-mode'), _item('contrast'), _item('freeze')];
const _pageQueries = ['QPM', 'QVR', 'QFZ'];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  useTempConfigDir();

  late _Projectors fake;
  late ProviderContainer c;
  late PanelReaderNotifier reader;
  const bar = 'bar';

  /// Runs [body] in fake time with [nodes] in the project.
  void run(void Function(FakeAsync async) body, {List<ProjectorNode>? nodes}) =>
      fakeAsync((async) {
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
        final all = nodes ?? [_on('1'), _on('2'), _on('3')];
        for (final n in all) {
          fake.pollResults[n.ipAddress] = (
            ProbeResult.online,
            telemetry(modelName: n.name),
          );
        }
        c.read(workspaceProvider.notifier).setNodes(all);
        reader = c.read(panelReaderProvider.notifier);
        async.flushMicrotasks();
        body(async);
        c.dispose();
        // A query that is still out ends by itself.
        async.elapse(fake.latency);
        expect(async.pendingTimers.where((t) => !t.isPeriodic), isEmpty);
        expect(fake.mostAtOnce, lessThanOrEqualTo(1));
      });

  void select(String id) => c.read(selectionProvider.notifier).selectOnly(id);
  PanelReadings state() => c.read(panelReaderProvider);
  PanelReading? reading(String entry) => state().values[entry]?.reading;
  SentValue? sent(String entry) => state().values[entry]?.sent;
  OptionReading option(String entry, String id) => OptionReading(
    (libraryEntryById(entry)!.kind as ChoiceKind).optionById(id)!,
  );
  Future<void> send(String cmd, {List<String> to = const ['1']}) => c
      .read(workspaceProvider.notifier)
      .sendCommandToNodes(to, cmd, source: CommandSource.controlBar);

  /// Shows the page for projector 1 and reads it.
  void readPage(FakeAsync async) {
    reader.show(bar, items: _page);
    select('1');
    async.elapse(const Duration(seconds: 1));
    expect(fake.sent, _pageQueries);
    fake.log.clear();
  }

  group('reads', () {
    test(
      '300 ms after the selection, in the order of the page, one by one',
      () {
        run((async) {
          reader.show(bar, items: [..._page, _item('contrast')]);
          async.elapse(const Duration(seconds: 1));
          final start = fake._time.elapsed;
          select('1');
          async.elapse(PanelReaderNotifier.settle - _ms);
          expect(fake.log, isEmpty);
          expect(state().projectorId, '1');
          expect(state().values, isEmpty);

          async.elapse(_ms);
          expect(fake.sent, ['QPM']);
          async.elapse(const Duration(seconds: 1));
          // The entry that is on the page twice is asked once.
          expect(
            [for (final q in fake.log) (q.cmd, (q.at - start).inMilliseconds)],
            [('QPM', 300), ('QVR', 314), ('QFZ', 328)],
          );
          expect(reading('picture-mode'), option('picture-mode', 'cinema'));
          expect(reading('contrast'), const NumberReading(40));
          expect(reading('freeze'), const SwitchReading(on: false));
          async.elapse(const Duration(seconds: 20));
          expect(fake.log, hasLength(3));
        });
      },
    );

    test('only what is new when a page or a card is opened, at once', () {
      run((async) {
        fake.rawResponses['QVB'] = '032';
        readPage(async);
        reader.show(bar, items: [..._page, _item('brightness')]);
        async.elapse(const Duration(milliseconds: 20));
        expect(fake.sent, ['QVB']);
        expect(reading('brightness'), const NumberReading(32));
        expect(reading('contrast'), const NumberReading(40));

        // A closed card takes its values and its queries along.
        reader.show(bar, items: [_item('brightness')]);
        async.elapse(const Duration(seconds: 1));
        expect(fake.sent, ['QVB']);
        expect(state().values.keys, ['brightness']);
      });
    });

    test('shows what is remembered at once, and reads it again', () {
      run((async) {
        readPage(async);
        select('2');
        async.elapse(const Duration(seconds: 1));
        fake
          ..log.clear()
          ..answer(_ip('1'), 'QVR', '041');
        select('1');
        expect(reading('contrast'), const NumberReading(40));
        async.elapse(const Duration(seconds: 1));
        expect(fake.sentTo(_ip('1')), _pageQueries);
        expect(reading('contrast'), const NumberReading(41));

        // The same on a page that is opened again.
        reader.hide(bar);
        async.elapse(const Duration(seconds: 1));
        expect(state(), const PanelReadings());
        reader.show(bar, items: _page);
        async.flushMicrotasks();
        expect(reading('contrast'), const NumberReading(41));
      });
    });

    test('forgets an answer after 60 s', () {
      run((async) {
        readPage(async);
        select('2');
        async.elapse(PanelReaderNotifier.keepFor - const Duration(seconds: 2));
        select('1');
        expect(state().values, hasLength(3));
        select('2');
        async.elapse(const Duration(seconds: 2));
        select('1');
        expect(state().projectorId, '1');
        expect(state().values, isEmpty);
      });
    });

    test(
      'after a command: its item right after the reply, then the others',
      () {
        run((async) {
          readPage(async);
          fake.onCommand = (ip, cmd) =>
              fake.answer(ip, 'QVR', cmd.substring(4));
          send('VCN:045');
          async.flushMicrotasks();
          expect(fake.sent, ['QVR']);
          expect(
            sent('contrast'),
            const SentValue(NumberReading(45), SentOutcome.awaited),
          );
          // The other values stay while they are read again.
          expect(reading('picture-mode'), isNotNull);
          async.elapse(const Duration(seconds: 3));
          expect(fake.sent, ['QVR', 'QPM', 'QFZ']);
          expect(reading('contrast'), const NumberReading(45));
          expect(sent('contrast'), isNull);
        });
      },
    );

    test('a value that did not change once more after 1 s, then it is not '
        'taken', () {
      run((async) {
        readPage(async);
        send('VPM:STD');
        async.elapse(const Duration(milliseconds: 1000));
        expect(fake.sent, ['QPM', 'QVR', 'QFZ']);
        expect(sent('picture-mode')!.outcome, SentOutcome.awaited);
        expect(sent('picture-mode')!.value, option('picture-mode', 'standard'));

        async.elapse(const Duration(milliseconds: 28));
        expect(fake.sent, ['QPM', 'QVR', 'QFZ', 'QPM']);
        expect(sent('picture-mode')!.outcome, SentOutcome.notTaken);
        expect(reading('picture-mode'), option('picture-mode', 'cinema'));
        async.elapse(const Duration(seconds: 5));
        expect(fake.log, hasLength(4));

        // A later answer can still show it.
        fake.answer(_ip('1'), 'QPM', 'STD');
        c.read(workspaceProvider.notifier).refreshAll();
        async.elapse(const Duration(seconds: 1));
        expect(sent('picture-mode'), isNull);
        expect(reading('picture-mode'), option('picture-mode', 'standard'));
      });
    });

    test('a value that comes with the second answer is taken', () {
      run((async) {
        readPage(async);
        send('VPM:STD');
        async.elapse(const Duration(milliseconds: 500));
        fake.answer(_ip('1'), 'QPM', 'STD');
        async.elapse(const Duration(seconds: 1));
        expect(sent('picture-mode'), isNull);
        expect(reading('picture-mode'), option('picture-mode', 'standard'));
      });
    });

    test('a second command within that second does not cut the wait short', () {
      run((async) {
        readPage(async);
        send('VPM:STD');
        async.elapse(const Duration(milliseconds: 500));
        fake.onCommand = (ip, cmd) => fake.answer(ip, 'QVR', '045');
        send('VCN:045');
        async.elapse(const Duration(milliseconds: 100));
        expect(fake.sent, [..._pageQueries, 'QVR']);
        // The page once the commands pause: a second answer, but too early.
        async.elapse(const Duration(milliseconds: 300));
        expect(fake.sent, [..._pageQueries, 'QVR', 'QPM', 'QFZ']);
        expect(sent('picture-mode')!.outcome, SentOutcome.awaited);
        async.elapse(const Duration(milliseconds: 200));
        expect(sent('picture-mode')!.outcome, SentOutcome.notTaken);
        expect(sent('contrast'), isNull);
        expect(fake.log, hasLength(7));
      });
    });

    test('a changed value tells only the item it belongs to', () {
      run((async) {
        readPage(async);
        final told = <String>[];
        for (final id in ['picture-mode', 'contrast', 'freeze']) {
          c.listen(
            panelReaderProvider.select((s) => s.values[id]),
            (_, _) => told.add(id),
          );
        }
        fake.answer(_ip('1'), 'QVR', '041');
        c.read(workspaceProvider.notifier).refreshAll();
        async.elapse(const Duration(seconds: 1));
        expect(told, ['contrast']);
      });
    });

    test('once when a poll itself brings another signal', () {
      run((async) {
        readPage(async);
        fake.pollResults[_ip('1')] = (
          ProbeResult.online,
          telemetry(signal: 'NSGS1=720/50p', input: 'SD1'),
        );
        c.read(workspaceProvider.notifier).refreshAll();
        async.elapse(const Duration(seconds: 2));
        expect(fake.sent, _pageQueries);
      });
    });

    test('a sent value that cannot be read is not called not taken', () {
      run((async) {
        fake.rawResponses['QVR'] = 'ER401';
        readPage(async);
        expect(reading('contrast'), const NotReadable());
        send('VCN:045');
        async.elapse(const Duration(seconds: 3));
        expect(
          sent('contrast'),
          const SentValue(NumberReading(45), SentOutcome.notReadable),
        );
        expect(fake.sent, ['QVR', 'QPM', 'QFZ']);
      });
    });

    test('a toggled input is read and compared with nothing', () {
      run((async) {
        fake.rawResponses['QVX:BACI1'] = 'BACI1=+00001';
        reader.show(bar, items: [_item('freeze'), _item('backup-input')]);
        select('1');
        async.elapse(const Duration(seconds: 1));
        fake.log.clear();
        send('VXX:BACI1=+00010');
        async.elapse(const Duration(seconds: 3));
        expect(fake.sent, ['QVX:BACI1', 'QFZ']);
        expect(sent('backup-input'), isNull);
      });
    });

    test('after a command from any source, typed in any case', () {
      run((async) {
        readPage(async);
        final workspace = c.read(workspaceProvider.notifier);
        workspace.sendCommandToAll('OSH:1', source: CommandSource.osc);
        async.elapse(const Duration(seconds: 1));
        expect(fake.sent, _pageQueries);

        fake.log.clear();
        workspace.noteCommandSent('1', 'VXX:SEFS1=0.0');
        async.elapse(const Duration(seconds: 1));
        expect(fake.sent, _pageQueries);

        fake.log.clear();
        workspace.sendCommandToAll('ofz:1', source: CommandSource.osc);
        async.elapse(const Duration(milliseconds: 20));
        expect(fake.sent.first, 'QFZ');
        expect(sent('freeze')!.value, const SwitchReading(on: true));
      });
    });

    test('a command to another projector drops what is remembered of it', () {
      run((async) {
        readPage(async);
        select('2');
        async.elapse(const Duration(seconds: 1));
        fake.log.clear();
        send('OSH:1');
        async.elapse(const Duration(seconds: 1));
        expect(fake.log, isEmpty);
        select('1');
        expect(state().values, isEmpty);
      });
    });

    test('a command that did not get through changes nothing', () {
      run((async) {
        readPage(async);
        fake.commandSucceeds[_ip('1')] = false;
        send('VCN:045');
        async.elapse(const Duration(seconds: 2));
        expect(fake.log, isEmpty);
        expect(sent('contrast'), isNull);
        expect(reading('contrast'), const NumberReading(40));
      });
    });

    test('when the signal changed', () {
      run((async) {
        readPage(async);
        final workspace = c.read(workspaceProvider.notifier);
        fake.answer(_ip('1'), 'QVR', 'ER401');
        workspace.applyPolledSignal('1', 'NO SIGNAL');
        async.elapse(const Duration(seconds: 1));
        expect(fake.sent, _pageQueries);
        expect(reading('contrast'), const NotReadable());
        expect(reading('freeze'), const SwitchReading(on: false));

        // The input the signal watch reads with it makes no second reading.
        fake
          ..log.clear()
          ..answer(_ip('1'), 'QVR', '050');
        workspace.applyPolledSignal('1', '3840x2160/60p');
        async.elapse(const Duration(milliseconds: 14));
        workspace.applyPolledInput('1', 'HDMI 2');
        async.elapse(const Duration(seconds: 1));
        expect(fake.sent, _pageQueries);
        expect(reading('contrast'), const NumberReading(50));
      });
    });

    test('a signal that changed while another projector is shown', () {
      run((async) {
        readPage(async);
        select('2');
        c.read(workspaceProvider.notifier).applyPolledSignal('1', 'NO SIGNAL');
        async.elapse(const Duration(seconds: 1));
        select('1');
        expect(state().values, isEmpty);
      });
    });

    test('after an input switch once the signal is there', () {
      run((async) {
        readPage(async);
        send('IIS:HD2');
        async.elapse(const Duration(seconds: 2));
        // The old input's values are gone, and nothing says "not readable".
        expect(state().projectorId, '1');
        expect(state().values, isEmpty);
        final workspace = c.read(workspaceProvider.notifier);
        workspace.applyPolledSignal('1', 'NO SIGNAL');
        async.elapse(const Duration(seconds: 1));
        expect(fake.log, isEmpty);
        workspace.applyPolledSignal('1', '1080/60p');
        async.elapse(PanelReaderNotifier.settle);
        expect(fake.sent, ['QPM']);
        async.elapse(const Duration(seconds: 10));
        expect(fake.sent, _pageQueries);
      });
    });

    test('after an input switch without a signal when the wait is over', () {
      run((async) {
        readPage(async);
        send('IIS:HD2');
        async.elapse(PanelReaderNotifier.signalWait - _ms);
        expect(fake.log, isEmpty);
        async.elapse(const Duration(seconds: 1));
        expect(fake.sent, _pageQueries);
      });
    });

    test(
      'waits for the signal also when the page is opened after the switch',
      () {
        run((async) {
          select('1');
          async.elapse(const Duration(seconds: 1));
          send('IIS:HD2');
          async.elapse(const Duration(seconds: 1));
          reader.show(bar, items: _page);
          async.elapse(const Duration(seconds: 3));
          expect(fake.log, isEmpty);
          async.elapse(const Duration(seconds: 2));
          expect(fake.sent, _pageQueries);
        });
      },
    );

    test('after every regular poll and after F5', () {
      run((async) {
        readPage(async);
        var changes = 0;
        c.listen(panelReaderProvider, (_, _) => changes++);
        async.elapse(const Duration(seconds: 60));
        expect(fake.pollCount, 3);
        expect(fake.sent, _pageQueries);
        c.read(workspaceProvider.notifier).refreshAll();
        async.elapse(const Duration(seconds: 1));
        expect(fake.pollCount, 6);
        expect(fake.sent, [..._pageQueries, ..._pageQueries]);
        // The same answers change nothing on the bar.
        expect(changes, 0);
      });
    });

    test('a projector that came on', () {
      run((async) {
        reader.show(bar, items: _page);
        select('1');
        async.elapse(const Duration(seconds: 1));
        expect(fake.log, isEmpty);
        expect(reading('contrast'), const NotReadable());
        c.read(workspaceProvider.notifier).refreshAll();
        async.elapse(const Duration(seconds: 1));
        expect(fake.sent, _pageQueries);
        expect(reading('contrast'), const NumberReading(40));
      }, nodes: [_on('1').copyWith(powerStatus: PowerStatus.standby)]);
    });

    test('the detected lens, only while it is shown', () {
      run((async) {
        select('1');
        async.elapse(const Duration(seconds: 1));
        reader.show('setup', lens: true);
        async.elapse(const Duration(milliseconds: 20));
        expect(fake.sent, [kDetectedLensQuery]);
        expect(state().lens, 'ET-D75LE20');

        // A command does not change the lens; a poll reads it again.
        send('VXX:LNSI2=+00000');
        async.elapse(const Duration(seconds: 1));
        expect(fake.log, hasLength(1));
        fake.answer(_ip('1'), kDetectedLensQuery, 'LNES6=');
        c.read(workspaceProvider.notifier).refreshAll();
        async.elapse(const Duration(seconds: 1));
        expect(fake.log, hasLength(2));
        expect(state().lens, isNull);

        reader.hide('setup');
        c.read(workspaceProvider.notifier).refreshAll();
        async.elapse(const Duration(seconds: 1));
        expect(fake.log, hasLength(2));
      });
    });

    test('two parts together, the lens last', () {
      run((async) {
        reader.show('setup', lens: true);
        reader.show(bar, items: _page);
        select('1');
        async.elapse(const Duration(seconds: 1));
        expect(fake.sent, [..._pageQueries, kDetectedLensQuery]);
      });
    });
  });

  group('does not read', () {
    test('while no part of the bar shows anything', () {
      run((async) {
        select('1');
        c.read(workspaceProvider.notifier).applyPolledSignal('1', 'NO SIGNAL');
        send('VCN:045');
        async.elapse(const Duration(minutes: 3));
        expect(fake.log, isEmpty);
        expect(state(), const PanelReadings());
      });
    });

    test('after everything was hidden, with what was still to come', () {
      run((async) {
        // During the 300 ms.
        reader.show(bar, items: _page);
        select('1');
        async.elapse(const Duration(milliseconds: 200));
        reader.hide(bar);
        async.elapse(const Duration(seconds: 1));
        expect(fake.log, isEmpty);

        // In the middle of a reading.
        reader.show(bar, items: _page);
        async.elapse(const Duration(milliseconds: 5));
        expect(fake.sent, ['QPM']);
        reader.hide(bar);
        async.elapse(const Duration(seconds: 1));
        expect(fake.sent, ['QPM']);

        // While a second look is due.
        reader.show(bar, items: _page);
        async.elapse(const Duration(seconds: 1));
        send('VPM:STD');
        async.elapse(const Duration(milliseconds: 500));
        fake.log.clear();
        reader.hide(bar);
        async.elapse(const Duration(seconds: 5));
        expect(fake.log, isEmpty);
      });
    });

    test('several projectors, or none', () {
      run((async) {
        reader.show(bar, items: _page);
        c.read(selectionProvider.notifier).set({'1', '2'});
        async.elapse(const Duration(seconds: 2));
        expect(state(), const PanelReadings());
        c.read(selectionProvider.notifier).clear();
        async.elapse(const Duration(seconds: 2));
        expect(fake.log, isEmpty);

        // A second one added to the selection ends a reading.
        select('1');
        async.elapse(PanelReaderNotifier.settle);
        c.read(selectionProvider.notifier).toggle('2');
        async.elapse(const Duration(seconds: 2));
        expect(fake.sent, ['QPM']);
        expect(state(), const PanelReadings());
      });
    });

    for (final (name, change)
        in <(String, ProjectorNode Function(ProjectorNode))>[
          ('in standby', (n) => n.copyWith(powerStatus: PowerStatus.standby)),
          ('turning on', (n) => n.copyWith(powerStatus: PowerStatus.turningOn)),
          ('cooling', (n) => n.copyWith(powerStatus: PowerStatus.cooling)),
          (
            'offline',
            (n) => n.copyWith(connectionStatus: ConnectionStatus.offline),
          ),
          (
            'not signed in',
            (n) => n.copyWith(connectionStatus: ConnectionStatus.unauthorized),
          ),
        ]) {
      test('a projector $name: everything is not readable now', () {
        run((async) {
          reader.show(bar, items: _page, lens: true);
          select('1');
          async.flushMicrotasks();
          expect(state().values, hasLength(3));
          expect(
            state().values.values,
            everyElement(const PanelValue(reading: NotReadable())),
          );
          async.elapse(const Duration(seconds: 30));
          expect(fake.log, isEmpty);
          expect(state().lens, isNull);
        }, nodes: [change(_on('1'))]);
      });
    }

    test('what a projector in standby took cannot be read back, until it is '
        'on', () {
      run((async) {
        reader.show(bar, items: _page);
        select('1');
        async.flushMicrotasks();
        final told = <SentValue?>[];
        reader.watch(
          'page',
          projectorId: '1',
          items: _page,
          lens: false,
          onChange: (r) => told.add(r.values['contrast']!.sent),
          onEnd: () {},
        );
        send('VCN:045');
        async.elapse(const Duration(seconds: 3));
        const got = SentValue(NumberReading(45), SentOutcome.notReadable);
        expect(reading('contrast'), const NotReadable());
        expect(sent('contrast'), got);
        expect(sent('picture-mode'), isNull);
        expect(told, [got]);
        expect(fake.log, isEmpty);
        // One that it does not get is not sent.
        fake.commandSucceeds[_ip('1')] = false;
        send('VPM:STD');
        async.elapse(const Duration(seconds: 1));
        expect(sent('picture-mode'), isNull);

        c.read(workspaceProvider.notifier).refreshAll();
        async.elapse(const Duration(seconds: 1));
        expect(sent('contrast'), isNull);
        expect(reading('contrast'), const NumberReading(40));
      }, nodes: [_on('1').copyWith(powerStatus: PowerStatus.standby)]);
    });

    test('a projector that is switched off meanwhile', () {
      run((async) {
        readPage(async);
        send('POF');
        async.elapse(const Duration(milliseconds: 500));
        expect(fake.log, isEmpty);
        expect(reading('contrast'), const NotReadable());
      });
    });

    test('an entry the model does not have or that has no query', () {
      run((async) {
        final all = [
          for (final e in kLibraryCatalog) PanelItem(id: e.id, entry: e.id),
          const PanelItem(id: 'gone', entry: 'gone', unknownJson: {}),
        ];
        final taken = [
          for (final e in kLibraryCatalog)
            if (e.query != null && projectorTakes(e, _model)) e,
        ];
        for (final e in taken) {
          fake.rawResponses[e.query!] = 'ER401';
        }
        reader.show(bar, items: all);
        select('1');
        async.elapse(const Duration(seconds: 5));
        expect(fake.sent, [for (final e in taken) e.query]);
        expect(state().values.keys, [for (final e in taken) e.id]);
        expect(state().values, isNot(contains('volume')));
      });
    });

    test('an item none of whose buttons the model has', () {
      run((async) {
        const item = PanelItem(
          id: 'i',
          entry: 'back-color',
          show: PanelShow.buttons,
          options: ['user-image-1', 'user-image-2'],
        );
        reader.show(bar, items: [item]);
        select('1');
        async.elapse(const Duration(seconds: 2));
        expect(fake.log, isEmpty);
        expect(state(), const PanelReadings());
      });
    });

    test('on after the first query without any answer', () {
      run((async) {
        fake
          ..latency = const Duration(seconds: 3)
          ..answer(_ip('1'), 'QPM', null);
        reader.show(bar, items: _page, lens: true);
        select('1');
        async.elapse(const Duration(seconds: 4));
        expect(fake.sent, ['QPM']);
        expect(
          state().values.values,
          everyElement(const PanelValue(reading: NotReadable())),
        );
        async.elapse(const Duration(seconds: 10));
        expect(fake.sent, ['QPM']);

        // The next occasion tries again.
        fake.latency = const Duration(milliseconds: 14);
        fake.answer(_ip('1'), 'QPM', 'CIN');
        c.read(workspaceProvider.notifier).refreshAll();
        async.elapse(const Duration(seconds: 1));
        expect(fake.sent, hasLength(5));
        expect(reading('contrast'), const NumberReading(40));
      });
    });

    test('on after a refused login', () {
      run((async) {
        fake.answer(_ip('1'), 'QPM', 'ERRA');
        reader.show(bar, items: _page);
        select('1');
        async.elapse(const Duration(seconds: 5));
        expect(fake.sent, ['QPM']);
        expect(reading('freeze'), const NotReadable());
      });
    });
  });

  group('lets others go first:', () {
    test('a poll', () {
      run((async) {
        final hold = fake.holdPolls[_ip('1')] = Completer<void>();
        reader.show(bar, items: _page);
        select('1');
        async.elapse(PanelReaderNotifier.settle);
        expect(fake.sent, ['QPM']);
        c.read(workspaceProvider.notifier).refreshAll();
        async.elapse(const Duration(seconds: 2));
        expect(fake.sent, ['QPM']);
        // The answer that was under way counts.
        expect(reading('picture-mode'), option('picture-mode', 'cinema'));
        hold.complete();
        async.elapse(const Duration(seconds: 1));
        expect(fake.sent, ['QPM', ..._pageQueries]);
      });
    });

    test('a command, whose sent value an older answer does not hide', () {
      run((async) {
        readPage(async);
        // The query is out with the old value when the command goes through.
        fake
          ..latency = const Duration(milliseconds: 200)
          ..answer(_ip('1'), 'QVR', '041');
        final shown = <PanelReading?>{};
        c.listen(panelReaderProvider, (_, s) {
          shown.add(s.values['contrast']?.reading);
        });
        c.read(workspaceProvider.notifier).refreshAll();
        async.elapse(const Duration(milliseconds: 250));
        expect(fake.sent, ['QPM', 'QVR']);
        final hold = fake.holdCommands[_ip('1')] = Completer<void>();
        fake.onCommand = (ip, cmd) => fake.answer(ip, 'QVR', '045');
        send('VCN:045');
        async.elapse(const Duration(milliseconds: 20));
        hold.complete();
        fake.holdCommands.clear();
        async.elapse(const Duration(milliseconds: 170));
        // The old answer is back, and not taken for the new one.
        expect(sent('contrast')!.outcome, SentOutcome.awaited);
        expect(fake.sent, ['QPM', 'QVR', 'QVR']);
        async.elapse(const Duration(seconds: 2));
        expect(sent('contrast'), isNull);
        // Never the 41 the projector had before the send.
        expect(shown, {const NumberReading(40), const NumberReading(45)});
        expect(fake.sent, ['QPM', 'QVR', 'QVR', 'QPM', 'QFZ']);
      });
    });

    test('a command that is still going', () {
      run((async) {
        reader.show(bar, items: _page);
        select('1');
        async.elapse(const Duration(milliseconds: 100));
        final hold = fake.holdCommands[_ip('1')] = Completer<void>();
        send('OSH:1');
        async.elapse(const Duration(seconds: 2));
        expect(fake.log, isEmpty);
        hold.complete();
        async.elapse(const Duration(seconds: 1));
        expect(fake.sent, _pageQueries);
      });
    });

    test('a claim; and it takes none itself', () {
      run((async) {
        final workspace = c.read(workspaceProvider.notifier);
        reader.show(bar, items: _page);
        select('1');
        workspace.claimNodeForExternalPoll('1');
        async.elapse(const Duration(seconds: 2));
        expect(fake.log, isEmpty);
        workspace.releaseNodeFromExternalPoll('1');
        async.elapse(PanelReaderNotifier.busyCheck);
        expect(fake.sent, ['QPM']);
        expect(workspace.isNodeBusy('1'), isFalse);
        // A poll that starts during the query polls this projector as well.
        workspace.refreshAll();
        async.flushMicrotasks();
        expect(fake.pollCount, 3);
      });
    });

    test('a changed signal ends the reading and starts a new one', () {
      run((async) {
        fake.latency = const Duration(milliseconds: 100);
        reader.show(bar, items: _page);
        select('1');
        async.elapse(const Duration(milliseconds: 350));
        expect(fake.sent, ['QPM']);
        c.read(workspaceProvider.notifier).applyPolledSignal('1', '720/50p');
        fake.answer(_ip('1'), 'QPM', 'NAT');
        async.elapse(const Duration(milliseconds: 200));
        // The answer from before the change is dropped.
        expect(state().values, isEmpty);
        async.elapse(const Duration(seconds: 1));
        expect(fake.sent, ['QPM', ..._pageQueries]);
        expect(reading('picture-mode'), option('picture-mode', 'natural'));
      });
    });

    test('the signal watch queries beside it, one each', () {
      run((async) {
        fake.rawResponses['QVX:NSGS1'] = 'NSGS1=1080/60p';
        c.listen(signalWatchProvider, (_, _) {});
        reader.show(bar, items: _page);
        select('1');
        async.elapse(const Duration(seconds: 10));
        expect(
          fake.sentTo(_ip('1')).where((q) => q != 'QVX:NSGS1'),
          _pageQueries,
        );
        expect(fake.sentTo(_ip('1')), contains('QVX:NSGS1'));
      });
    });
  });

  group('while commands keep coming', () {
    /// Thirty items the model takes, contrast among them.
    final thirty = [
      for (final e in kLibraryCatalog)
        if (e.query != null && projectorTakes(e, _model)) e,
    ].take(30).toList();

    /// Shows the thirty items and the lens of projector 1 and reads them.
    void readThirty(FakeAsync async) {
      fake.commandLatency = const Duration(milliseconds: 14);
      for (final e in thirty) {
        fake.rawResponses.putIfAbsent(e.query!, () => 'ER401');
      }
      reader.show(bar, items: [for (final e in thirty) _item(e.id)]);
      reader.show('setup', lens: true);
      select('1');
      async.elapse(const Duration(seconds: 2));
      expect(fake.log, hasLength(31));
      fake.log.clear();
    }

    /// Sends [command] thirty times a second for three seconds.
    void stream(FakeAsync async, String Function(int i) command) {
      for (var i = 0; i < 90; i++) {
        send(command(i));
        async.elapse(const Duration(microseconds: 33333));
      }
    }

    String contrast(int i) => 'VCN:0${10 + i % 50}';

    test('a held lens step reads nothing and forgets nothing', () {
      run((async) {
        readThirty(async);
        final before = state();
        for (final step in ['VXX:LNSI2=+00000', 'VXX:LNSI4=+00201', 'lpn']) {
          stream(async, (_) => step);
        }
        async.elapse(const Duration(seconds: 5));
        expect(fake.sentCommands, hasLength(270));
        expect(fake.log, isEmpty);
        expect(state(), same(before));

        // Nor on a projector that is not shown now.
        select('2');
        async.elapse(const Duration(seconds: 1));
        send('VXX:LNSI2=+00000');
        async.elapse(const Duration(milliseconds: 100));
        select('1');
        expect(state(), before);
      });
    });

    test('a lens step does not hold back the page either', () {
      run((async) {
        readThirty(async);
        send('OSH:1');
        stream(async, (_) => 'VXX:LNSI2=+00000');
        expect(fake.log, hasLength(30));
      });
    });

    test('the lens throw type is a value, not a step', () {
      run((async) {
        fake
          ..rawResponses['QVX:LNSI6'] = 'LNSI6=+00000'
          ..onCommand = (ip, cmd) =>
              fake.answer(ip, 'QVX:LNSI6', 'LNSI6=+00001');
        reader.show(bar, items: [_item('freeze'), _item('lens-throw-type')]);
        select('1');
        async.elapse(const Duration(seconds: 1));
        fake.log.clear();
        send('VXX:LNSI6=+00001');
        async.elapse(const Duration(seconds: 2));
        expect(fake.sent, ['QVX:LNSI6', 'QFZ']);
        expect(
          reading('lens-throw-type'),
          option('lens-throw-type', 'ultra-short-throw'),
        );
      }, nodes: [_on('1', model: 'PT-RZ970')]);
    });

    test('only the sent item is read, once each, and the page when they '
        'rest', () {
      run((async) {
        readThirty(async);
        fake.onCommand = (ip, cmd) => fake.answer(ip, 'QVR', cmd.substring(4));
        // The newest value a command is known to have set.
        PanelReading? newest;
        c.read(workspaceProvider.notifier).commandsSent.listen((sent) {
          newest = NumberReading(int.parse(sent.cmd.substring(4)));
        });
        var last = reading('contrast');
        var shown = 0;
        c.listen(panelReaderProvider, (_, s) {
          final value = s.values['contrast']!;
          expect(value.sent?.outcome, isNot(SentOutcome.notTaken));
          if (value.reading == last) return;
          last = value.reading;
          shown++;
          expect(last, newest);
        });
        stream(async, contrast);
        expect(fake.sent, List.filled(90, 'QVR'));
        expect(shown, 90);

        fake.log.clear();
        async.elapse(const Duration(milliseconds: 280));
        expect(fake.log, isEmpty);
        async.elapse(const Duration(seconds: 5));
        expect(fake.sent, [
          for (final e in thirty)
            if (e.id != 'contrast') e.query,
        ]);
        expect(sent('contrast'), isNull);
        expect(reading('contrast'), newest);
      });
    });

    test('an answer slower than the next command is not shown', () {
      run((async) {
        readThirty(async);
        fake
          ..latency = const Duration(milliseconds: 60)
          ..onCommand = (ip, cmd) => fake.answer(ip, 'QVR', cmd.substring(4));
        final shown = <PanelReading?>{};
        c.listen(panelReaderProvider, (_, s) {
          shown.add(s.values['contrast']!.reading);
        });
        stream(async, contrast);
        expect(fake.sent.toSet(), {'QVR'});
        expect(fake.log.length, lessThanOrEqualTo(50));
        expect(shown, {const NumberReading(40)});
        async.elapse(const Duration(seconds: 5));
        expect(shown, {const NumberReading(40), const NumberReading(49)});
        expect(sent('contrast'), isNull);
      });
    });

    test('nothing is called not taken before they rest', () {
      run((async) {
        readThirty(async);
        // The projector keeps its 40.
        final outcomes = <SentOutcome?>{};
        c.listen(panelReaderProvider, (_, s) {
          outcomes.add(s.values['contrast']!.sent?.outcome);
        });
        stream(async, (i) => 'VCN:0${41 + i % 20}');
        expect(outcomes, {SentOutcome.awaited});
        async.elapse(const Duration(milliseconds: 900));
        expect(outcomes, {SentOutcome.awaited});
        async.elapse(const Duration(seconds: 1));
        expect(sent('contrast')!.outcome, SentOutcome.notTaken);
      });
    });

    test('nor one sent once, while others stream', () {
      run((async) {
        readThirty(async);
        send('VCN:045');
        async.elapse(const Duration(milliseconds: 20));
        stream(async, (i) => i.isEven ? 'OSH:1' : 'OSH:0');
        expect(fake.sent, ['QVR']);
        expect(sent('contrast')!.outcome, SentOutcome.awaited);
        async.elapse(const Duration(seconds: 2));
        expect(sent('contrast')!.outcome, SentOutcome.notTaken);
        expect(fake.log, hasLength(31));
      });
    });

    test('two items that stream together are both read', () {
      run((async) {
        readThirty(async);
        stream(
          async,
          (i) => i.isEven ? contrast(i) : contrast(i).replaceAll('VCN', 'VBR'),
        );
        expect([
          for (final q in fake.sent)
            if (q == 'QVR') q,
        ], hasLength(45));
        expect([
          for (final q in fake.sent)
            if (q == 'QVB') q,
        ], hasLength(45));
        expect(fake.log, hasLength(90));
      });
    });
  });

  group('another projector selected while a query is out:', () {
    test('its answer is kept for its own projector and never shown', () {
      run((async) {
        fake
          ..latency = const Duration(milliseconds: 500)
          ..answer(_ip('1'), 'QPM', 'DYN');
        reader.show(bar, items: _page);
        select('1');
        async.elapse(const Duration(milliseconds: 400));
        expect(fake.sent, ['QPM']);
        select('2');
        final shown = <PanelReadings>[];
        c.listen(panelReaderProvider, (_, s) => shown.add(s));
        async.elapse(const Duration(milliseconds: 850));
        expect(fake.sentTo(_ip('1')), ['QPM']);
        expect(fake.sentTo(_ip('2')), ['QPM', 'QVR']);
        for (final s in shown) {
          expect(s.projectorId, '2');
          expect(
            s.values['picture-mode']?.reading,
            anyOf(isNull, option('picture-mode', 'cinema')),
          );
        }
        select('1');
        expect(reading('picture-mode'), option('picture-mode', 'dynamic'));
        expect(reading('contrast'), isNull);
      });
    });

    test('coming back waits for it instead of asking beside it', () {
      run((async) {
        fake.latency = const Duration(seconds: 2);
        reader.show(bar, items: _page);
        select('1');
        async.elapse(const Duration(milliseconds: 400));
        select('2');
        async.elapse(const Duration(milliseconds: 100));
        select('1');
        async.elapse(const Duration(seconds: 1));
        expect(fake.sent, ['QPM']);
        async.elapse(const Duration(seconds: 1));
        expect(fake.sent, ['QPM', 'QPM']);
      });
    });

    test('a removed projector is forgotten, and its answer too', () {
      run((async) {
        reader.show(bar, items: _page);
        select('1');
        async.elapse(PanelReaderNotifier.settle);
        c.read(workspaceProvider.notifier).deleteNode('1');
        async.elapse(const Duration(seconds: 2));
        expect(fake.sent, ['QPM']);
        expect(state(), const PanelReadings());
      });
    });

    test('a second look at a removed projector is not one at the next', () {
      run((async) {
        readPage(async);
        send('VCN:045');
        async.elapse(const Duration(milliseconds: 500));
        c.read(workspaceProvider.notifier).deleteNode('1');
        select('2');
        async.elapse(const Duration(milliseconds: 400));
        expect(fake.sentTo(_ip('2')), _pageQueries);
        async.elapse(const Duration(seconds: 1));
        fake.log.clear();
        reader.show(bar, items: [..._page, _item('brightness')]);
        async.elapse(const Duration(seconds: 1));
        expect(fake.sent, ['QVB']);
      });
    });

    test('another address on the same card starts from nothing', () {
      run((async) {
        readPage(async);
        fake.reachable['10.0.0.9'] = true;
        fake.pollResults['10.0.0.9'] = (
          ProbeResult.online,
          telemetry(modelName: _model),
        );
        c
            .read(workspaceProvider.notifier)
            .updateNode('1', '10.0.0.9', 1024, '', '');
        async.elapse(const Duration(seconds: 1));
        expect(fake.sentTo(_ip('1')), isEmpty);
        expect(fake.sentTo('10.0.0.9'), _pageQueries);
      });
    });
  });

  group('another unit on the same card: all who look start from nothing,', () {
    late List<PanelReadings> told;
    const other = '10.0.0.9';

    /// The page is on the bar and for a web page, and both have read all of
    /// projector 1, whose contrast is 40; the one at [other] has 45.
    void look(FakeAsync async) {
      told = [];
      reader.show(bar, items: _page, lens: true);
      select('1');
      reader.watch(
        'page',
        projectorId: '1',
        items: _page,
        lens: true,
        onChange: told.add,
        onEnd: () => fail('the projector is there'),
      );
      fake
        ..answer(other, 'QVR', '045')
        ..answer(other, kDetectedLensQuery, 'LNES6=ET-D75LE8');
      fake.reachable[other] = true;
      fake.pollResults[other] = (
        ProbeResult.online,
        telemetry(modelName: _model),
      );
      async.elapse(const Duration(seconds: 1));
      expect(reading('contrast'), const NumberReading(40));
      expect(told.last, state());
      told.clear();
    }

    Set<PanelReading?> contrasts() => {
      for (final t in told) t.values['contrast']?.reading,
    };

    test('its address by an edit, and back by an undo', () {
      run((async) {
        look(async);
        final workspace = c.read(workspaceProvider.notifier)
          ..updateNode('1', other, 1024, '', '');
        async.flushMicrotasks();
        // Not reached yet: nothing of the one before shows.
        expect(told.last, state());
        expect(contrasts(), {const NotReadable()});
        expect(state().lens, isNull);
        async.elapse(const Duration(seconds: 1));
        expect(contrasts(), {const NotReadable(), const NumberReading(45)});
        expect(told.last, state());

        // The undo keeps what the card knows, so it counts as reached at once.
        told.clear();
        fake.latency = const Duration(seconds: 3);
        workspace.undo();
        async.flushMicrotasks();
        expect(told.single, const PanelReadings(projectorId: '1'));
        // The undo clears the selection.
        select('1');
        async.flushMicrotasks();
        expect(state(), const PanelReadings(projectorId: '1'));
        async.elapse(const Duration(seconds: 15));
        // Its turn comes after more than the longest wait.
        expect(contrasts(), {
          null,
          const NotReadable(),
          const NumberReading(40),
        });
        expect(told.last, state());
        expect(state().lens, 'ET-D75LE20');
      });
    });

    for (final (what, change)
        in <(String, ProjectorNode Function(ProjectorNode))>[
          ('address', (n) => n.copyWith(ipAddress: other)),
          ('port', (n) => n.copyWith(port: 1025)),
          ('model', (n) => n.copyWith(name: 'PT-RQ35K')),
        ]) {
      test('its $what', () {
        run((async) {
          look(async);
          fake.latency = const Duration(seconds: 3);
          send('VCN:045');
          async.elapse(const Duration(milliseconds: 100));
          told.clear();
          c.read(workspaceProvider.notifier).setNodes([
            for (final n in c.read(workspaceProvider))
              n.id == '1' ? change(n) : n,
          ]);
          async.flushMicrotasks();
          expect(told.single, const PanelReadings(projectorId: '1'));
          async.elapse(const Duration(seconds: 20));
          expect(told.last.values, hasLength(3));
          expect(told.last.lens, isNotNull);
        });
      });
    }

    test('its model, as a poll finds it', () {
      run((async) {
        look(async);
        fake
          ..latency = const Duration(seconds: 3)
          ..pollResults[_ip('1')] = (
            ProbeResult.online,
            telemetry(modelName: 'PT-RQ35K'),
          );
        c.read(workspaceProvider.notifier).refreshAll();
        async.elapse(const Duration(milliseconds: 100));
        expect(c.read(workspaceProvider).first.name, 'PT-RQ35K');
        expect(told.single, const PanelReadings(projectorId: '1'));
        expect(state(), told.single);
        async.elapse(const Duration(seconds: 15));
        expect(state().values, hasLength(3));
        expect(state().lens, isNotNull);
        expect(told.last, state());
      });
    });

    test('but not its login or its signal, which are of the same unit', () {
      run((async) {
        look(async);
        for (final change in <ProjectorNode Function(ProjectorNode)>[
          (n) => n.copyWith(login: 'admin2', password: 'other'),
          (n) => n.copyWith(signal: '720/50p'),
        ]) {
          c.read(workspaceProvider.notifier).setNodes([
            for (final n in c.read(workspaceProvider))
              n.id == '1' ? change(n) : n,
          ]);
          async.elapse(const Duration(seconds: 1));
        }
        // Read again, and there was never less to see.
        expect(fake.log, isNotEmpty);
        expect(told, isEmpty);
      });
    });
  });

  group('ten cards clicked through, on', () {
    List<ProjectorNode> ten() => [for (var i = 1; i <= 10; i++) _on('$i')];

    /// The first-start page: seven queries.
    const firstPage = [
      'picture-mode',
      'quad-pixel-drive',
      'back-color',
      'startup-logo',
      'projection-method',
      'shutter-fade-in',
      'shutter-fade-out',
    ];

    /// Thirty items.
    final longPage = [
      for (final e in kLibraryCatalog)
        if (e.query != null && projectorTakes(e, _model)) e.id,
    ].take(30).toList();

    /// Selects each card for [each] and returns the queries per projector
    /// until the last one is left too.
    List<int> clickThrough(FakeAsync async, List<String> page, Duration each) {
      for (final id in page) {
        fake.rawResponses[libraryEntryById(id)!.query!] = 'ER401';
      }
      reader.show(bar, items: page.map(_item));
      for (var i = 1; i <= 10; i++) {
        select('$i');
        async.elapse(each);
      }
      c.read(selectionProvider.notifier).clear();
      async.elapse(const Duration(seconds: 2));
      return [for (var i = 1; i <= 10; i++) fake.sentTo(_ip('$i')).length];
    }

    test('the first page at 500 ms: 7 each, 70 in all', () {
      run((async) {
        final counts = clickThrough(
          async,
          firstPage,
          const Duration(milliseconds: 500),
        );
        expect(counts, List.filled(10, 7));
        expect(fake.log, hasLength(70));
      }, nodes: ten());
    });

    test('a page of thirty at 500 ms: 15 each, 150 in all', () {
      run((async) {
        expect(longPage, hasLength(30));
        final counts = clickThrough(
          async,
          longPage,
          const Duration(milliseconds: 500),
        );
        // 200 ms at 14 ms a query.
        expect(counts, List.filled(10, 15));
        expect(fake.log, hasLength(150));
      }, nodes: ten());
    });

    test('either page at 200 ms: nothing', () {
      for (final page in [firstPage, longPage]) {
        run((async) {
          final counts = clickThrough(
            async,
            page,
            const Duration(milliseconds: 200),
          );
          expect(counts, List.filled(10, 0));
        }, nodes: ten());
      }
    });

    test('and staying on the last one reads that one', () {
      run((async) {
        reader.show(bar, items: _page);
        for (var i = 1; i <= 10; i++) {
          select('$i');
          async.elapse(const Duration(milliseconds: 200));
        }
        async.elapse(const Duration(seconds: 1));
        expect({for (final q in fake.log) q.ip}, {_ip('10')});
        expect(fake.sent, _pageQueries);
      }, nodes: ten());
    });
  });

  test('sends only the queries of the catalog and the lens query, on every '
      'series, and leaves no trace', () {
    final allowed = {
      for (final e in kLibraryCatalog) ?e.query,
      kDetectedLensQuery,
    };
    final series = knownSeriesKeys.toList();
    final asked = <String>{};
    run((async) {
      c.listen(alertsProvider, (_, _) {});
      for (final q in allowed) {
        fake.rawResponses[q] = 'ER401';
      }
      final logged = c.read(eventLogProvider).length;
      reader.show(
        bar,
        items: [for (final e in kLibraryCatalog) _item(e.id)],
        lens: true,
      );
      for (var i = 1; i <= series.length; i++) {
        select('$i');
        async.elapse(const Duration(seconds: 3));
        // The alerts bring the signal watch with its own query.
        final queries = fake.sentTo(_ip('$i'))
          ..removeWhere((q) => q == 'QVX:NSGS1');
        asked.addAll(queries);
        expect(queries, [
          for (final e in kLibraryCatalog)
            if (e.query != null && projectorTakes(e, series[i - 1])) e.query,
          kDetectedLensQuery,
        ], reason: series[i - 1]);
        // Each reads its page once: a poll in between adds another round.
        fake.log.clear();
        c.read(workspaceProvider.notifier).setPollingInterval(3600);
      }
      expect(asked, allowed);
      expect(
        asked.where((q) => !q.startsWith('Q')),
        isEmpty,
        reason: 'a control command',
      );
      expect(fake.sentCommands, isEmpty);
      expect(fake.sentRaw, isEmpty);
      expect(c.read(eventLogProvider), hasLength(logged));
      expect(c.read(alertsProvider), isEmpty);
    }, nodes: [for (final (i, s) in series.indexed) _on('${i + 1}', model: s)]);
  });

  group('an item waits 5 s at most for a word of its value', () {
    const longest = PanelReaderNotifier.longestWait;

    /// Shows the page of projector 1 while [hold] keeps the reader from it:
    /// nothing is said for [longest], then that it is not readable. Once
    /// [free] lets the reader go on, the values come.
    void check(
      void Function(FakeAsync async) hold, {
      required void Function(FakeAsync async) free,
      void Function(FakeAsync async, Duration time)? wait,
    }) => run((async) {
      final pass = wait == null
          ? async.elapse
          : (Duration time) => wait(async, time);
      reader.show(bar, items: _page);
      select('1');
      async.flushMicrotasks();
      hold(async);
      pass(longest - const Duration(milliseconds: 100));
      expect(state().projectorId, '1');
      expect(reading('contrast'), isNull);
      pass(const Duration(milliseconds: 200));
      expect(reading('contrast'), const NotReadable());
      expect(state().values, hasLength(3));
      free(async);
      async.elapse(const Duration(seconds: 7));
      expect(reading('contrast'), const NumberReading(40));
    });

    test('while something else has the projector', () {
      check(
        (_) => c.read(workspaceProvider.notifier).claimNodeForExternalPoll('1'),
        free: (_) =>
            c.read(workspaceProvider.notifier).releaseNodeFromExternalPoll('1'),
      );
    });

    test('while commands keep coming', () {
      check(
        (_) {},
        wait: (async, time) {
          for (var i = 0; i < time.inMilliseconds; i += 50) {
            send('VCO:0${30 + i % 20}');
            async.elapse(const Duration(milliseconds: 50));
          }
        },
        free: (_) {},
      );
    });

    test('while a query does not come back', () {
      check(
        (_) => fake.latency = const Duration(seconds: 6),
        free: (_) => fake.latency = const Duration(milliseconds: 14),
      );
    });

    test('while the pages read other projectors', () {
      run((async) {
        // The first answers never come, and there is no fourth place.
        fake.latency = const Duration(seconds: 30);
        PanelReadings? last;
        for (final id in ['1', '2', '3', '4']) {
          reader.watch(
            id,
            projectorId: id,
            items: _page,
            lens: false,
            onChange: (r) => id == '4' ? last = r : null,
            onEnd: () {},
          );
        }
        async.elapse(longest - _ms);
        expect(fake.sentTo(_ip('4')), isEmpty);
        expect(last, isNull);
        async.elapse(_ms);
        expect(last!.values['contrast']!.reading, const NotReadable());
        async.elapse(const Duration(seconds: 60));
      }, nodes: [_on('1'), _on('2'), _on('3'), _on('4')]);
    });

    test('again after an input switch without a signal', () {
      run((async) {
        readPage(async);
        send('IIS:HD2');
        async.elapse(const Duration(seconds: 1));
        expect(reading('contrast'), isNull);
        async.elapse(longest);
        expect(reading('contrast'), isNotNull);
      });
    });

    group('after an input switch', () {
      const signalWait = PanelReaderNotifier.signalWait;

      test('the item is asked before it is called not readable', () {
        run((async) {
          readPage(async);
          // An answer needs its time.
          fake.latency = const Duration(milliseconds: 300);
          send('IIS:HD2');
          final words = <PanelReading?>{};
          c.listen(
            panelReaderProvider,
            (_, _) => words.add(reading('contrast')),
          );
          for (var i = 0; i < 80; i++) {
            async.elapse(const Duration(milliseconds: 100));
          }
          expect(words, isNot(contains(const NotReadable())));
          expect(reading('contrast'), const NumberReading(40));
        });
      });

      test('also one that was on screen without a value before', () {
        run((async) {
          final workspace = c.read(workspaceProvider.notifier)
            ..claimNodeForExternalPoll('1');
          reader.show(bar, items: _page);
          select('1');
          async.elapse(const Duration(seconds: 4));
          workspace.releaseNodeFromExternalPoll('1');
          send('IIS:HD2');
          async.elapse(signalWait - const Duration(milliseconds: 100));
          expect(reading('contrast'), isNull);
          async.elapse(const Duration(milliseconds: 500));
          expect(reading('contrast'), const NumberReading(40));
        });
      });

      for (final (what, seen) in [
        ('late', const Duration(milliseconds: 4500)),
        ('after the wait for it', const Duration(milliseconds: 6500)),
      ]) {
        test('it is asked too when the signal comes $what', () {
          run((async) {
            readPage(async);
            final workspace = c.read(workspaceProvider.notifier);
            send('IIS:HD2');
            workspace.applyPolledSignal('1', 'NO SIGNAL');
            // Nothing can be read before the signal.
            workspace.claimNodeForExternalPoll('1');
            final words = <PanelReading?>{};
            c.listen(
              panelReaderProvider,
              (_, _) => words.add(reading('freeze')),
            );
            async.elapse(seen);
            workspace
              ..applyPolledSignal('1', '1080/60p')
              ..releaseNodeFromExternalPoll('1');
            fake.latency = const Duration(milliseconds: 400);
            async.elapse(const Duration(seconds: 3));
            expect(words, isNot(contains(const NotReadable())));
            expect(reading('freeze'), const SwitchReading(on: false));
          });
        });
      }

      test('it ends 2 s after the signal, and in 12 s at the latest', () {
        run((async) {
          readPage(async);
          final workspace = c.read(workspaceProvider.notifier);
          send('IIS:HD2');
          workspace
            ..applyPolledSignal('1', 'NO SIGNAL')
            ..claimNodeForExternalPoll('1');
          async.elapse(const Duration(seconds: 4));
          workspace.applyPolledSignal('1', '1080/60p');
          async.elapse(const Duration(seconds: 2) - _ms);
          expect(reading('contrast'), isNull);
          async.elapse(_ms);
          expect(reading('contrast'), const NotReadable());

          send('IIS:HD1');
          async.flushMicrotasks();
          for (var i = 0; i < 23; i++) {
            expect(reading('contrast'), isNull);
            workspace.applyPolledSignal(
              '1',
              i.isEven ? 'NO SIGNAL' : '1080/60p',
            );
            async.elapse(const Duration(milliseconds: 500));
          }
          async.elapse(const Duration(milliseconds: 500));
          expect(reading('contrast'), const NotReadable());
        });
      });

      test('it ends in 7 s when the projector stays busy', () {
        run((async) {
          readPage(async);
          send('IIS:HD2');
          c.read(workspaceProvider.notifier).claimNodeForExternalPoll('1');
          async.elapse(const Duration(seconds: 7) - _ms);
          expect(reading('contrast'), isNull);
          async.elapse(_ms);
          expect(reading('contrast'), const NotReadable());
        });
      });

      test('and in 12 s when the input is switched again and again', () {
        run((async) {
          readPage(async);
          for (var i = 0; i < 23; i++) {
            send('IIS:HD${1 + i % 2}');
            async.elapse(const Duration(milliseconds: 500));
          }
          expect(reading('contrast'), isNull);
          async.elapse(const Duration(milliseconds: 500));
          expect(reading('contrast'), const NotReadable());
        });
      });
    });

    test('and no time at all once the worker that asks has died', () {
      run((async) {
        fake.dies = true;
        reader.show(bar, items: _page);
        select('1');
        async.elapse(PanelReaderNotifier.settle);
        expect(reading('contrast'), const NotReadable());
        // The next one is asked again.
        fake.dies = false;
        c.read(workspaceProvider.notifier).refreshAll();
        async.elapse(const Duration(seconds: 1));
        expect(reading('contrast'), const NumberReading(40));
      });
    });

    test('each from when it is shown, and an old value stays longer', () {
      run((async) {
        readPage(async);
        fake.rawResponses['QVB'] = '032';
        c.read(workspaceProvider.notifier).claimNodeForExternalPoll('1');
        async.elapse(const Duration(seconds: 3));
        reader.show(bar, items: [..._page, _item('brightness')]);
        async.elapse(const Duration(seconds: 4));
        expect(reading('brightness'), isNull);
        async.elapse(const Duration(seconds: 1));
        expect(reading('brightness'), const NotReadable());
        expect(reading('contrast'), const NumberReading(40));
      });
    });

    test('anew after it was hidden', () {
      run((async) {
        c.read(workspaceProvider.notifier).claimNodeForExternalPoll('1');
        reader.show(bar, items: _page);
        select('1');
        async.elapse(const Duration(seconds: 3));
        reader.hide(bar);
        async.elapse(const Duration(seconds: 3));
        expect(state(), const PanelReadings());
        reader.show(bar, items: _page);
        async.elapse(longest - _ms);
        expect(state().values, isEmpty);
        async.elapse(_ms);
        expect(state().values, hasLength(3));
      });
    });
  });

  group('the bar says that a first answer takes long', () {
    const longest = PanelReaderNotifier.longestWait;
    const second = PanelReaderNotifier.slowAfter;
    const all = {'picture-mode', 'contrast', 'freeze'};

    void hold(String id) =>
        c.read(workspaceProvider.notifier).claimNodeForExternalPoll(id);

    test('1 s after the selection, and until the answer', () {
      run((async) {
        hold('1');
        reader.show(bar, items: _page);
        select('1');
        async.elapse(second - _ms);
        expect(state().slow, isEmpty);
        async.elapse(_ms);
        expect(state().slow, all);
        expect(state().values, isEmpty);
        c.read(workspaceProvider.notifier).releaseNodeFromExternalPoll('1');
        async.elapse(PanelReaderNotifier.busyCheck + _ms * 20);
        expect(state().slow, all.difference(state().values.keys.toSet()));
        async.elapse(second);
        expect(state().slow, isEmpty);
        expect(state().values, hasLength(3));
      });
    });

    test('until it is called not readable, by a timeout or a failure', () {
      for (final fails in [false, true]) {
        run((async) {
          fake.latency = const Duration(seconds: 3);
          if (fails) {
            fake.rawResponses['QPM'] = null;
          } else {
            hold('1');
          }
          reader.show(bar, items: _page);
          select('1');
          async.elapse(fails ? const Duration(seconds: 3) : longest - _ms);
          expect(state().slow, all);
          async.elapse(const Duration(milliseconds: 301));
          expect(state().slow, isEmpty);
          expect(reading('contrast'), const NotReadable());
        });
      }
    });

    test('anew with every selection and every item shown', () {
      run((async) {
        for (final id in ['1', '2', '3']) {
          hold(id);
        }
        reader.show(bar, items: _page);
        for (final id in ['1', '2', '3', '1']) {
          select(id);
          async.elapse(const Duration(milliseconds: 900));
          expect(state().slow, isEmpty);
        }
        reader.show(bar, items: [..._page, _item('brightness')]);
        async.elapse(const Duration(milliseconds: 100));
        expect(state().slow, all);
        async.elapse(const Duration(milliseconds: 900));
        expect(state().slow, {...all, 'brightness'});
      });
    });

    test('not of a value that is asked again', () {
      run((async) {
        readPage(async);
        fake.latency = const Duration(seconds: 3);
        c.read(workspaceProvider.notifier).refreshAll();
        for (var i = 0; i < 40; i++) {
          async.elapse(const Duration(milliseconds: 100));
          expect(state().slow, isEmpty);
        }
        expect(fake.log, isNotEmpty);
      });
    });

    test('for as long as it can last after an input switch', () {
      run((async) {
        readPage(async);
        send('IIS:HD2');
        hold('1');
        async.elapse(second - _ms);
        expect(state().slow, isEmpty);
        async.elapse(_ms);
        expect(state().slow, all);
        async.elapse(const Duration(seconds: 6) - _ms);
        expect(state().slow, all);
        async.elapse(_ms);
        expect(state().slow, isEmpty);
        expect(reading('contrast'), const NotReadable());
      });
    });

    test('in one word more, and the web pages get none', () {
      run((async) {
        hold('1');
        var told = 0;
        final first = reader.watch(
          'page',
          projectorId: '1',
          items: _page,
          lens: false,
          onChange: (_) => told++,
          onEnd: () {},
        );
        expect(first!.slow, isEmpty);
        reader.show(bar, items: _page);
        select('1');
        async.flushMicrotasks();
        var words = 0;
        c.listen(panelReaderProvider, (_, _) => words++);
        async.elapse(longest - _ms);
        expect(state().slow, all);
        expect((words, told), (1, 0));
      });
    });
  });

  test('a reading ends with the app', () {
    for (final when in const [100, 305, 320]) {
      run((async) {
        reader.show(bar, items: _page);
        select('1');
        async.elapse(Duration(milliseconds: when));
        c.dispose();
        final count = fake.log.length;
        reader.hide(bar);
        async.elapse(const Duration(seconds: 5));
        expect(fake.log, hasLength(count));
        expect(async.pendingTimers, isEmpty);
      });
    }
  });
}
