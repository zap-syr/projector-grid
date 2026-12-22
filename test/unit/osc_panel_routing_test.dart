import 'dart:async';
import 'dart:convert';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:osc/osc.dart';
import 'package:projector_grid/core/services/osc_service.dart';
import 'package:projector_grid/features/workspace/domain/panel_osc.dart';

import '../helpers/osc_panel.dart';

/// How [OscService] routes `panel/` addresses and holds them back, with no
/// socket.
void main() {
  late OscService osc;
  late List<String> sent;

  setUp(() {
    final panel = oscPanel();
    osc = OscService();
    sent = [];
    osc.resolveGroupId = (address) => address == '/group/stage' ? 'g1' : null;
    osc.resolvePanelItem = (path, arguments) {
      final r = resolvePanelOsc(panel, path, arguments);
      return r == null
          ? null
          : OscPanelCall(
              ntcontrolCmd: r.send.command,
              argument: r.argument,
              itemId: r.itemId,
              keepNewest: r.keepNewest,
              takes: (_) => true,
            );
    };
    // Answered at once; the group "one send at a time" holds the answers.
    osc.onPanelCommand =
        (call, {groupId, all = false, required address, sender}) {
          sent.add(all ? call.ntcontrolCmd : '${call.ntcontrolCmd} @$groupId');
          return SynchronousFuture<void>(null);
        };
    osc.onCommand =
        ({
          required ntcontrolCmd,
          groupId,
          all = false,
          required address,
          sender,
        }) async {
          sent.add(ntcontrolCmd);
        };
  });
  tearDown(() => osc.stop());

  void send(String address, [List<Object> args = const []]) =>
      osc.processMessage(OSCMessage(address, arguments: args));

  /// Runs [body] on fake time, with the cooldown on the same clock.
  void onFakeTime(void Function(FakeAsync async) body) => fakeAsync((async) {
    final start = DateTime(2026);
    osc.clock = () => start.add(async.elapsed);
    body(async);
  });

  const ms = Duration(milliseconds: 1);

  group('routing', () {
    test('all and a group, both forms', () {
      send('/pgrid/all/panel/qpd/on');
      send('/pgrid/group/stage/panel/qpd', ['off']);
      send('/pgrid/group/stage/panel/contrast', [40]);
      send('/pgrid/all/panel/status-screen');
      expect(sent, [
        'VXX:QPDI1=+00001',
        'VXX:QPDI1=+00000 @g1',
        'VCN:040 @g1',
        'STS',
      ]);
    });

    test('an unknown group, item or word sends nothing', () {
      send('/pgrid/group/nowhere/panel/qpd/on');
      send('/pgrid/group//panel/qpd/on');
      send('/pgrid/all/panel');
      send('/pgrid/all/panel/');
      send('/pgrid/all/panel/nothing');
      send('/pgrid/all/panel/qpd', ['maybe']);
      send('/pgrid/all/panel/house-look');
      expect(sent, isEmpty);
    });

    test('built-in addresses run with or without arguments, and the removed '
        'ones are gone', () {
      send('/pgrid/all/power/on');
      send('/pgrid/all/shutter/close', ['on', 1]);
      for (final removed in [
        'picture-mode/cinema',
        'back-color/blue',
        'startup-logo/off',
        'projection/front-desk',
        'shutter-fade-in/0.5',
        'shutter-fade-out/10',
        'quad-pixel/on',
      ]) {
        send('/pgrid/all/$removed');
      }
      expect(sent, ['PON', 'OSH:1']);
    });
  });

  group('cooldown', () {
    test('an action and a step are dropped inside it, a path value waits', () {
      onFakeTime((async) {
        send('/pgrid/all/panel/qpd/on');
        send('/pgrid/all/panel/status-screen', [1]);
        send('/pgrid/all/panel/periphery-focus', ['+']);
        async.elapse(ms * 10);
        send('/pgrid/all/panel/qpd/on');
        send('/pgrid/all/panel/status-screen', [2]);
        send('/pgrid/all/panel/periphery-focus', ['-']);
        expect(sent, ['VXX:QPDI1=+00001', 'STS', 'LPF']);
        async.elapse(ms * 200);
        expect(sent, ['VXX:QPDI1=+00001', 'STS', 'LPF', 'VXX:QPDI1=+00001']);
      });
    });

    test('of the values inside it the newest runs when it ends', () {
      onFakeTime((async) {
        for (final v in [10, 20, 30, 40]) {
          send('/pgrid/all/panel/contrast', [v]);
          async.elapse(ms * 10);
        }
        expect(sent, ['VCN:010']);
        async.elapse(ms * 9); // 49 ms
        expect(sent, ['VCN:010']);
        async.elapse(ms);
        expect(sent, ['VCN:010', 'VCN:040']);

        // The held one started its own cooldown.
        send('/pgrid/all/panel/contrast', [50]);
        expect(sent, hasLength(2));
        async.elapse(ms * 50);
        expect(sent, ['VCN:010', 'VCN:040', 'VCN:050']);
        async.elapse(ms * 500);
        expect(sent, hasLength(3));
      });
    });

    test('toggles and choices wait the same way, each address on its own', () {
      onFakeTime((async) {
        send('/pgrid/all/panel/qpd', [1]);
        send('/pgrid/all/panel/lens-memory-load', ['memory-1']);
        send('/pgrid/group/stage/panel/qpd', [1]);
        send('/pgrid/all/panel/qpd', [0]);
        send('/pgrid/all/panel/lens-memory-load', ['memory-2']);
        async.elapse(ms * 50);
        expect(sent, [
          'VXX:QPDI1=+00001',
          'VXX:LNMI1=+00000',
          'VXX:QPDI1=+00001 @g1',
          'VXX:QPDI1=+00000',
          'VXX:LNMI1=+00001',
        ]);
      });
    });

    test('a wrong value does not replace the one waiting', () {
      onFakeTime((async) {
        send('/pgrid/all/panel/contrast', [10]);
        send('/pgrid/all/panel/contrast', [20]);
        send('/pgrid/all/panel/contrast', [999]);
        send('/pgrid/all/panel/contrast');
        async.elapse(ms * 50);
        expect(sent, ['VCN:010', 'VCN:020']);
      });
    });

    test('a value that arrives after the cooldown ends replaces the waiting '
        'one', () {
      // The clock is past the cooldown while the timer has not fired yet.
      var now = DateTime(2026);
      fakeAsync((async) {
        osc.clock = () => now;
        send('/pgrid/all/panel/contrast', [10]);
        send('/pgrid/all/panel/contrast', [20]);
        now = now.add(ms * 60);
        send('/pgrid/all/panel/contrast', [30]);
        async.elapse(ms * 500);
        expect(sent, ['VCN:010', 'VCN:030']);
      });
    });

    test('a path form that runs is newer than the waiting value', () {
      onFakeTime((async) {
        send('/pgrid/all/panel/qpd', [1]);
        send('/pgrid/all/panel/qpd', [0]);
        send('/pgrid/all/panel/qpd/on');
        async.elapse(ms * 500);
        expect(sent, ['VXX:QPDI1=+00001', 'VXX:QPDI1=+00001']);
      });
    });

    test('a clock set back holds a value no longer than the cooldown', () {
      var now = DateTime(2026);
      fakeAsync((async) {
        osc.clock = () => now;
        send('/pgrid/all/panel/contrast', [10]);
        now = now.subtract(const Duration(hours: 1));
        send('/pgrid/all/panel/contrast', [20]);
        async.elapse(ms * 50);
        expect(sent, ['VCN:010', 'VCN:020']);
      });
    });

    test('stopping OSC drops the waiting value', () {
      onFakeTime((async) {
        send('/pgrid/all/panel/contrast', [10]);
        send('/pgrid/all/panel/contrast', [20]);
        osc.stop();
        async.elapse(ms * 500);
        expect(sent, ['VCN:010']);
      });
    });

    test('a restart drops it too', () async {
      send('/pgrid/all/panel/contrast', [10]);
      send('/pgrid/all/panel/contrast', [20]);
      await osc.start(
        networkDevice: '127.0.0.1',
        receivePort: 0,
        sendIp: '127.0.0.1',
        sendPort: 9,
      );
      await Future<void>.delayed(const Duration(milliseconds: 150));
      expect(sent, ['VCN:010']);
    });
  });

  group('one send at a time', () {
    late List<Completer<void>> answers;

    setUp(() {
      answers = [];
      osc.onPanelCommand =
          (call, {groupId, all = false, required address, sender}) {
            sent.add(
              all ? call.ntcontrolCmd : '${call.ntcontrolCmd} @$groupId',
            );
            final answer = Completer<void>();
            answers.add(answer);
            return answer.future;
          };
    });

    /// The projectors answer the send under way; time passes the cooldown.
    void answer(FakeAsync async) {
      answers.last.complete();
      async.elapse(ms * 60);
    }

    test('the next value waits for the answer, the newest one', () {
      onFakeTime((async) {
        send('/pgrid/all/panel/contrast', [10]);
        for (final v in [20, 30, 40]) {
          async.elapse(ms * 200);
          send('/pgrid/all/panel/contrast', [v]);
        }
        expect(sent, ['VCN:010']);
        answer(async);
        expect(sent, ['VCN:010', 'VCN:040']);
        answer(async);
        expect(sent, hasLength(2));
      });
    });

    test('a group waits for all, and all replaces what waits', () {
      onFakeTime((async) {
        send('/pgrid/all/panel/contrast', [10]);
        send('/pgrid/group/stage/panel/contrast', [20]);
        send('/pgrid/all/panel/contrast', [30]);
        send('/pgrid/group/stage/panel/contrast', [40]);
        send('/pgrid/group/stage/panel/contrast', [50]);
        expect(sent, ['VCN:010']);
        answer(async);
        expect(sent, ['VCN:010', 'VCN:030']);
        answer(async);
        expect(sent, ['VCN:010', 'VCN:030', 'VCN:050 @g1']);
        answer(async);
        expect(sent, hasLength(3));
      });
    });

    test('a newer all does not wait behind an older group', () {
      onFakeTime((async) {
        send('/pgrid/group/stage/panel/contrast', [10]);
        send('/pgrid/group/stage/panel/contrast', [20]);
        send('/pgrid/all/panel/contrast', [30]);
        answer(async);
        expect(sent, ['VCN:010 @g1', 'VCN:030']);
        answer(async);
        expect(sent, hasLength(2));
      });
    });

    test('both forms of one item share the turn', () {
      onFakeTime((async) {
        send('/pgrid/all/panel/qpd/on');
        send('/pgrid/all/panel/qpd', [1]);
        send('/pgrid/all/panel/qpd/off');
        expect(sent, ['VXX:QPDI1=+00001']);
        answer(async);
        expect(sent, ['VXX:QPDI1=+00001', 'VXX:QPDI1=+00000']);
      });
    });

    test('a step and an action are dropped while one is running, for every '
        'target', () {
      onFakeTime((async) {
        send('/pgrid/all/panel/periphery-focus/up');
        send('/pgrid/all/panel/status-screen');
        async.elapse(ms * 500);
        send('/pgrid/group/stage/panel/periphery-focus/up');
        send('/pgrid/all/panel/periphery-focus', ['-']);
        send('/pgrid/group/stage/panel/status-screen');
        expect(sent, ['LPF', 'STS']);
        for (final a in answers) {
          a.complete();
        }
        async.elapse(ms * 500);
        expect(sent, ['LPF', 'STS']);
        send('/pgrid/group/stage/panel/periphery-focus/up');
        expect(sent, ['LPF', 'STS', 'LPF @g1']);
      });
    });

    test('items do not wait for each other', () {
      onFakeTime((async) {
        send('/pgrid/all/panel/contrast', [10]);
        send('/pgrid/all/panel/volume', [20]);
        send('/pgrid/all/panel/qpd/on');
        expect(sent, hasLength(3));
      });
    });

    test('a send that fails frees the item', () {
      onFakeTime((async) {
        send('/pgrid/all/panel/contrast', [10]);
        send('/pgrid/all/panel/contrast', [20]);
        answers.last.completeError(StateError('worker gone'));
        async.elapse(ms * 60);
        expect(sent, ['VCN:010', 'VCN:020']);
      });
    });

    test('stopping OSC drops what waits, and the send under way still holds '
        'the item', () {
      onFakeTime((async) {
        send('/pgrid/all/panel/contrast', [10]);
        send('/pgrid/all/panel/contrast', [20]);
        osc.stop();
        async.elapse(ms * 60);
        send('/pgrid/all/panel/contrast', [30]);
        expect(sent, ['VCN:010']);
        answers.first.complete();
        async.elapse(ms * 500);
        expect(sent, ['VCN:010', 'VCN:030']);
      });
    });

    test('two groups faded together take turns, and each ends on its own '
        'last value', () {
      osc.resolveGroupId = (address) => address.split('/').last;
      osc.onPanelCommand =
          (call, {groupId, all = false, required address, sender}) {
            sent.add('${call.ntcontrolCmd} @$groupId');
            return Future<void>.delayed(ms * 100);
          };
      List<String> to(String group) => [
        for (final s in sent)
          if (s.endsWith('@$group')) s,
      ];
      onFakeTime((async) {
        // Both in the same instant, a first: the order that left `b` behind.
        for (var t = 0; t < 5000; t += 20) {
          send('/pgrid/group/a/panel/contrast', [1 + t ~/ 100]);
          send('/pgrid/group/b/panel/contrast', [1 + t ~/ 100]);
          async.elapse(ms * 20);
        }
        expect(to('b'), hasLength(greaterThan(20)));
        expect((to('a').length - to('b').length).abs(), lessThanOrEqualTo(1));
        send('/pgrid/group/a/panel/contrast', [61]);
        send('/pgrid/group/b/panel/contrast', [62]);
        async.elapse(const Duration(seconds: 1));
        expect(to('a').last, 'VCN:061 @a');
        expect(to('b').last, 'VCN:062 @b');
      });
    });

    test('a send that never ends holds its item for 1 s and no longer', () {
      onFakeTime((async) {
        send('/pgrid/all/panel/contrast', [10]);
        send('/pgrid/all/panel/periphery-focus/up');
        send('/pgrid/all/panel/contrast', [20]);
        async.elapse(ms * 999);
        send('/pgrid/all/panel/periphery-focus/up');
        expect(sent, ['VCN:010', 'LPF']);
        async.elapse(ms);
        expect(sent, ['VCN:010', 'LPF', 'VCN:020']);
        send('/pgrid/all/panel/periphery-focus/up');
        expect(sent, ['VCN:010', 'LPF', 'VCN:020', 'LPF']);
      });
    });

    test('the late end of an old send changes nothing', () {
      onFakeTime((async) {
        send('/pgrid/all/panel/contrast', [10]);
        send('/pgrid/all/panel/contrast', [20]);
        async.elapse(const Duration(seconds: 1));
        send('/pgrid/all/panel/contrast', [30]);
        answers.first.complete();
        async.elapse(ms * 999);
        expect(sent, ['VCN:010', 'VCN:020']);
        async.elapse(ms);
        expect(sent, ['VCN:010', 'VCN:020', 'VCN:030']);
      });
    });

    test('stopping OSC within that time still drops what waits', () {
      onFakeTime((async) {
        send('/pgrid/all/panel/contrast', [10]);
        send('/pgrid/all/panel/contrast', [20]);
        async.elapse(ms * 500);
        osc.stop();
        async.elapse(const Duration(seconds: 5));
        expect(sent, ['VCN:010']);
      });
    });

    test('a message whose group or project is gone by its turn is dropped', () {
      var group = 'g1';
      var project = 0;
      osc.resolveGroupId = (_) => group;
      osc.projectGeneration = () => project;
      onFakeTime((async) {
        send('/pgrid/all/panel/contrast', [10]);
        send('/pgrid/group/stage/panel/contrast', [20]);
        group = 'another';
        answer(async);
        expect(sent, ['VCN:010']);

        send('/pgrid/all/panel/contrast', [30]);
        send('/pgrid/all/panel/contrast', [40]);
        project++;
        answer(async);
        expect(sent, ['VCN:010', 'VCN:030']);
        // And the item is free for what comes after.
        send('/pgrid/all/panel/contrast', [50]);
        expect(sent.last, 'VCN:050');
      });
    });
  });

  group('datagrams', () {
    List<int> str(String s) {
      final b = utf8.encode(s);
      return [...b, ...List.filled(4 - b.length % 4, 0)];
    }

    List<int> bundle(List<List<int>> elements) => [
      ...str('#bundle'),
      ...List.filled(8, 0),
      for (final e in elements) ...[
        ...(ByteData(4)..setInt32(0, e.length)).buffer.asUint8List(),
        ...e,
      ],
    ];

    test('a float32 with a decimal is the step it was meant as', () {
      osc.handleDatagramBytes(
        encodeOscMessage('/pgrid/all/panel/hdr-hlg-system-gamma', [1.2]),
        '10.0.0.5',
      );
      expect(sent, ['VXX:HLGS1=1.20']);
    });

    test('a bundle runs in order, each message with its argument', () {
      osc.handleDatagramBytes(
        bundle([
          encodeOscMessage('/pgrid/all/panel/contrast', [12]),
          encodeOscMessage('/pgrid/all/panel/qpd', ['off']),
          encodeOscMessage('/pgrid/all/power/on', [1]),
          [...str('/pgrid/all/panel/status-screen'), ...str(',T')],
        ]),
        '10.0.0.5',
      );
      expect(sent, ['VCN:012', 'VXX:QPDI1=+00000', 'PON', 'STS']);
    });
  });
}
