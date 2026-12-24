import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/features/workspace/domain/command_source.dart';
import 'package:projector_grid/features/workspace/domain/dispatch_result.dart';
import 'package:projector_grid/features/workspace/domain/monitoring_status.dart';
import 'package:projector_grid/features/workspace/domain/projector_node.dart';
import 'package:projector_grid/features/workspace/domain/web_api_dto.dart';
import 'package:projector_grid/features/workspace/presentation/providers/alignment_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/app_settings_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/event_log_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';

import '../helpers/fake_shutters.dart';
import '../helpers/provider_harness.dart';
import '../helpers/test_config_dir.dart';

const _ip1 = '10.0.0.1';
const _ip2 = '10.0.0.2';

/// When an opening is reported: without a fade, with 3 s and with 10 s.
const _noFade = Duration(milliseconds: 600);
const _fade3 = Duration(milliseconds: 3600);
const _fade10 = Duration(milliseconds: 10600);

const _lastStep = Duration(seconds: 12);

/// The state shown after a shutter command while the projector still reports
/// the old one. Fake time.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  useTempConfigDir();

  late FakeShutters fake;
  late ProviderContainer c;
  late FakeAsync time;
  late List<({String nodeId, bool? open})> told;

  WorkspaceNotifier workspace() => c.read(workspaceProvider.notifier);
  bool shown([String id = '1']) =>
      c.read(workspaceProvider).firstWhere((n) => n.id == id).shutterStatus ==
      ShutterStatus.open;

  /// Runs [body] in fake time with projector 1 and 2 open and shown so.
  void run(String name, void Function() body) => test(name, () {
    fakeAsync((async) {
      time = async;
      fake = FakeShutters()
        ..openDelay = _noFade
        ..rawResponses.addAll({
          'QTS': '00',
          'QVX:SEFS1': 'SEFS1=0.0',
          'QVX:SEFS2': 'SEFS2=0.0',
        });
      c = makeContainer(fake);
      workspace().setNodes([
        node('1').copyWith(shutterStatus: ShutterStatus.open),
        node('2', x: 180).copyWith(shutterStatus: ShutterStatus.open),
      ]);
      told = [];
      workspace().shutterCommands.listen(told.add);
      body();
      c.dispose();
      async.flushMicrotasks();
      expect(async.pendingTimers, isEmpty);
    });
  });

  Future<DispatchResult> start(String cmd, [List<String> ids = const ['1']]) =>
      workspace().sendCommandToNodes(ids, cmd, source: CommandSource.shortcut);

  DispatchResult send(String cmd, [List<String> ids = const ['1']]) {
    DispatchResult? result;
    unawaited(start(cmd, ids).then((r) => result = r));
    time.flushMicrotasks();
    return result!;
  }

  /// Projector 1 closed, long settled, nothing counted.
  void closeFirst() {
    fake.closed.add(_ip1);
    workspace().setNodes([
      node('1'),
      node('2', x: 180).copyWith(shutterStatus: ShutterStatus.open),
    ]);
  }

  /// Lets [duration] pass and expects projector 1 shown [open] all the time.
  void staysFor(Duration duration, {required bool open}) {
    for (var ms = 0; ms <= duration.inMilliseconds; ms += 100) {
      expect(shown(), open, reason: 'after $ms ms');
      time.elapse(const Duration(milliseconds: 100));
    }
  }

  void poll() {
    unawaited(workspace().refreshAll());
    time.flushMicrotasks();
  }

  group('a toggle', () {
    run('opens: reported 0.6 s late without a fade', () {
      closeFirst();
      send('OSH');
      expect(fake.isOpen(_ip1), isTrue);
      staysFor(const Duration(seconds: 13), open: true);
      // Before it, and once after it.
      expect(fake.readsOf(_ip1), 2);
      expect(told, [(nodeId: '1', open: null), (nodeId: '1', open: true)]);
    });

    run('closes: reported at once', () {
      send('OSH');
      expect(fake.isOpen(_ip1), isFalse);
      staysFor(const Duration(seconds: 13), open: false);
      expect(fake.readsOf(_ip1), 2);
    });

    for (final delay in [_fade3, _fade10]) {
      run('opens with a fade, reported after $delay', () {
        fake.openDelay = delay;
        closeFirst();
        send('OSH');
        staysFor(const Duration(seconds: 13), open: true);
        expect(told.last.open, isTrue);
        expect(told, hasLength(2));
      });
    }

    run('starts from what the projector says, not from the card', () {
      fake.closed.add(_ip1);
      expect(shown(), isTrue);
      send('OSH');
      staysFor(const Duration(seconds: 13), open: true);
    });

    run('an open and a closed one together: each changes', () {
      closeFirst();
      expect(send('OSH', ['1', '2']).allOk, isTrue);
      expect((shown('1'), shown('2')), (true, false));
      time.elapse(_lastStep);
      expect((shown('1'), shown('2')), (true, false));
      expect((fake.isOpen(_ip1), fake.isOpen(_ip2)), (true, false));
    });

    run('the web page has the new state at once', () {
      closeFirst();
      send('OSH');
      final n = c.read(workspaceProvider).first;
      final alerts = c.read(appSettingsProvider).alerts;
      final json = projectorJson(n, monitoringStatusOf(n, const [], alerts));
      expect(json['shutter'], 'open');
    });
  });

  group('a poll while the shutter opens', () {
    for (final cmd in ['OSH', 'OSH:0']) {
      run('does not bring the old state back after $cmd', () {
        fake
          ..openDelay = _fade3
          ..pollsShutters = true;
        closeFirst();
        send(cmd);
        for (var i = 0; i < 3; i++) {
          time.elapse(const Duration(seconds: 1));
          poll();
          expect(shown(), isTrue);
        }
        staysFor(const Duration(seconds: 12), open: true);
      });
    }

    run('one that asked early and answers late is dropped', () {
      fake.pollsShutters = true;
      closeFirst();
      send('OSH');
      final hold = fake.holdPolls[_ip1] = Completer<void>();
      time.elapse(const Duration(milliseconds: 100));
      poll();
      time.elapse(const Duration(seconds: 1));
      hold.complete();
      staysFor(const Duration(seconds: 12), open: true);
    });

    run('one that asked in the hold and answers after it is dropped', () {
      fake
        ..openDelay = _fade10
        ..pollsShutters = true;
      closeFirst();
      send('OSH:0');
      time.elapse(const Duration(milliseconds: 10500));
      final hold = fake.holdPolls[_ip1] = Completer<void>();
      poll();
      time.elapse(const Duration(seconds: 3));
      hold.complete();
      staysFor(const Duration(seconds: 2), open: true);
    });

    run('one asked for after the last step is believed at once', () {
      fake
        ..ignores.add(_ip1)
        ..pollsShutters = true;
      send('OSH');
      time.elapse(const Duration(seconds: 11));
      final hold = fake.holdPolls[_ip1] = Completer<void>();
      poll();
      time.elapse(const Duration(milliseconds: 1300));
      hold.complete();
      time.flushMicrotasks();
      expect(shown(), isFalse, reason: 'asked before it');
      poll();
      expect(shown(), isTrue);
    });

    run('a refresh of the one projector is no way around it', () {
      fake
        ..openDelay = _fade3
        ..pollsShutters = true;
      closeFirst();
      send('OSH:0');
      time.elapse(const Duration(seconds: 1));
      unawaited(workspace().refreshNode('1'));
      time.flushMicrotasks();
      expect(fake.pollCount, 1);
      staysFor(const Duration(seconds: 13), open: true);
    });

    run('a step that falls into it is skipped', () {
      fake
        ..openDelay = _fade10
        ..pollsShutters = true;
      closeFirst();
      send('OSH');
      time.elapse(const Duration(milliseconds: 1900));
      expect(fake.readsOf(_ip1), 2, reason: 'before it, and at 0.8 s');
      final hold = fake.holdPolls[_ip1] = Completer<void>();
      poll();
      time.elapse(const Duration(milliseconds: 600));
      hold.complete();
      expect(fake.readsOf(_ip1), 2);
      staysFor(const Duration(seconds: 13), open: true);
      expect(fake.readsOf(_ip1), 4, reason: 'at 5 and 12 s');
    });

    run('its matching answer ends the wait: no read of our own', () {
      fake.pollsShutters = true;
      send('OSH');
      poll();
      final reads = fake.readsOf(_ip1);
      time.elapse(_lastStep);
      expect(fake.readsOf(_ip1), reads);
      expect(shown(), isFalse);
    });
  });

  group('Open and Close', () {
    run('ask nothing when no answer contradicted them', () {
      closeFirst();
      send('OSH:0');
      expect(shown(), isTrue);
      time.elapse(_lastStep);
      send('OSH:1');
      expect(shown(), isFalse);
      time.elapse(_lastStep);
      expect(fake.sentRaw, isEmpty);
    });

    run('ask once at the end when a poll contradicted them', () {
      fake
        ..pollsShutters = true
        ..ignores.add(_ip1);
      closeFirst();
      send('OSH:0');
      time.elapse(const Duration(seconds: 1));
      poll();
      staysFor(const Duration(seconds: 10), open: true);
      time.elapse(const Duration(seconds: 2));
      expect(shown(), isFalse);
      expect(fake.readsOf(_ip1), 1);
      expect(told.last, (nodeId: '1', open: false));
    });
  });

  group('one command while the shutter still moves from another', () {
    for (final delay in [_fade3, _fade10]) {
      run('P twice from closed, $delay: closed', () {
        fake.openDelay = delay;
        closeFirst();
        send('OSH');
        staysFor(const Duration(milliseconds: 900), open: true);
        send('OSH');
        expect(fake.isOpen(_ip1), isFalse);
        staysFor(const Duration(seconds: 13), open: false);
      });

      run('P twice from open, $delay: open', () {
        fake.openDelay = delay;
        send('OSH');
        staysFor(const Duration(milliseconds: 900), open: false);
        send('OSH');
        expect(fake.isOpen(_ip1), isTrue);
        staysFor(const Duration(seconds: 13), open: true);
      });

      run('P three times from closed, $delay: open', () {
        fake.openDelay = delay;
        closeFirst();
        for (final open in [true, false, true]) {
          send('OSH');
          expect(fake.isOpen(_ip1), open);
          staysFor(const Duration(milliseconds: 900), open: open);
        }
        staysFor(const Duration(seconds: 13), open: true);
      });
    }

    for (final (first, second, open) in [
      ('OSH', 'OSH:0', true),
      ('OSH', 'OSH:1', false),
      ('OSH:0', 'OSH', false),
    ]) {
      run('$first, then $second', () {
        fake
          ..openDelay = _fade3
          ..pollsShutters = true;
        closeFirst();
        send(first);
        staysFor(const Duration(milliseconds: 900), open: true);
        send(second);
        expect(fake.isOpen(_ip1), open);
        staysFor(const Duration(seconds: 1), open: open);
        poll();
        staysFor(const Duration(seconds: 13), open: open);
      });
    }

    run('an answer that fits proves nothing: the last read decides', () {
      fake.openDelay = _fade3;
      closeFirst();
      send('OSH');
      time.elapse(const Duration(seconds: 1));
      // Gets the echo, but the opening goes on.
      fake
        ..ignores.add(_ip1)
        ..pollsShutters = true;
      send('OSH:1');
      expect(shown(), isFalse);
      poll();
      time.elapse(_lastStep);
      expect(shown(), isTrue);
      expect(told.last, (nodeId: '1', open: true));
    });
  });

  group('one after another, however long each is on its way:', () {
    /// The toggle takes longer to arrive than anything given after it.
    void slowToggle() => fake
      ..readTime = const Duration(milliseconds: 15)
      ..arrivals['OSH'] = const Duration(milliseconds: 50)
      ..arrivals['OSH:0'] = const Duration(milliseconds: 5)
      ..arrivals['OSH:1'] = const Duration(milliseconds: 5)
      ..replyTime = const Duration(milliseconds: 5);

    for (final (later, open) in [
      (['OSH:1'], false),
      (['OSH:0'], true),
      (['OSH'], false),
      (['OSH:1', 'OSH'], true),
    ]) {
      run('OSH and $later pressed at the same moment', () {
        slowToggle();
        closeFirst();
        for (final cmd in ['OSH', ...later]) {
          unawaited(start(cmd));
        }
        time.elapse(const Duration(milliseconds: 300));
        expect(fake.shuttersSentTo(_ip1), ['OSH', ...later]);
        expect(fake.maxOutPerProjector, 1);
        expect((fake.isOpen(_ip1), shown()), (open, open));
        staysFor(const Duration(seconds: 13), open: open);
      });
    }

    for (final count in [16, 101]) {
      run('OSH to $count projectors, then OSH:0 to the last', () {
        slowToggle();
        final ids = [for (var i = 1; i <= count; i++) '$i'];
        workspace().setNodes([
          for (final id in ids)
            node(id).copyWith(shutterStatus: ShutterStatus.open),
        ]);
        unawaited(start('OSH', ids));
        time.elapse(const Duration(milliseconds: 5));
        unawaited(start('OSH:0', [ids.last]));
        time.elapse(const Duration(milliseconds: 400));
        expect(fake.shuttersSentTo('10.0.0.$count'), ['OSH', 'OSH:0']);
        expect(fake.isOpen('10.0.0.$count'), isTrue);
        expect((shown(ids.last), shown('1')), (true, false));
      });
    }

    for (final waiting in ['OSH:0', 'OSH']) {
      run('$waiting is dropped when the project closes before its turn, '
          'without a line in the log', () {
        final hold = fake.holdRaw[_ip1] = Completer<void>();
        final results = <DispatchResult>[];
        for (final cmd in ['OSH', waiting]) {
          unawaited(start(cmd).then(results.add));
        }
        time.flushMicrotasks();
        workspace().setNodes([node('1', ip: '10.0.9.1')]);
        final log = c.read(eventLogProvider).length;
        hold.complete();
        time.elapse(_lastStep);
        expect(fake.sentCommands, isEmpty);
        expect(
          [for (final r in results) (r.ok, r.failed.length)],
          [(0, 0), (0, 0)],
        );
        expect(c.read(eventLogProvider), hasLength(log));
      });
    }

    run('a toggle that hangs at the old address of a card holds up none at '
        'the new one', () {
      fake
        ..reachable['10.0.9.1'] = true
        ..pollsShutters = true;
      final hold = fake.holdRaw[_ip1] = Completer<void>();
      unawaited(start('OSH'));
      time.flushMicrotasks();
      workspace().updateNode('1', '10.0.9.1', 1024, '', '');
      // Seen there.
      time.elapse(const Duration(seconds: 1));
      unawaited(start('OSH'));
      time.flushMicrotasks();
      expect(fake.sentCommands, [('10.0.9.1', 'OSH')]);
      hold.complete();
      time.flushMicrotasks();
    });

    run('the app closes before the turn: nothing waits for ever', () {
      final hold = fake.holdRaw[_ip1] = Completer<void>();
      var ended = 0;
      for (final cmd in ['OSH', 'OSH:0', 'OSH']) {
        unawaited(start(cmd).then((_) => ended++));
      }
      time.flushMicrotasks();
      c.dispose();
      hold.complete();
      time.flushMicrotasks();
      expect(ended, 3);
      expect(fake.sentCommands, isEmpty);
    });
  });

  group('the last read puts it right', () {
    run('somebody else opened it just before P', () {
      fake.openDelay = _fade3;
      closeFirst();
      fake.move(_ip1, open: true);
      time.elapse(const Duration(seconds: 1));
      send('OSH');
      expect(fake.isOpen(_ip1), isFalse);
      time.elapse(_lastStep);
      expect(shown(), isFalse);
      expect(told.last, (nodeId: '1', open: false));
    });

    run('the projector ignores the toggle', () {
      fake.ignores.add(_ip1);
      send('OSH');
      staysFor(const Duration(milliseconds: 11800), open: false);
      time.elapse(const Duration(milliseconds: 200));
      expect(shown(), isTrue);
      expect(told.last, (nodeId: '1', open: true));
      expect(fake.readsOf(_ip1), 5);
    });

    run('also with a poll under way at that moment', () {
      fake
        ..ignores.add(_ip1)
        ..pollsShutters = true;
      send('OSH');
      time.elapse(const Duration(seconds: 11));
      final hold = fake.holdPolls[_ip1] = Completer<void>();
      poll();
      time.elapse(const Duration(seconds: 3));
      expect(shown(), isFalse);
      hold.complete();
      time.elapse(const Duration(seconds: 1));
      expect(shown(), isTrue);
    });
  });

  group('the power', () {
    void powered(PowerStatus power) {
      fake
        ..openDelay = _fade10
        ..closed.add(_ip1)
        ..rawResponses['QVX:POWI1'] = 'POWI1=+00003'
        ..rawResponses['QVX:NSGS1'] = 'NSGS1=1080/60p';
      workspace().setNodes([node('1').copyWith(powerStatus: power)]);
    }

    run('on to one that is on: the shutter goes on opening', () {
      powered(PowerStatus.on);
      send('OSH');
      send('PON');
      staysFor(const Duration(seconds: 13), open: true);
      expect(fake.sentRaw, contains((_ip1, 'QVX:POWI1')));
    });

    run('on to one that is shown in standby but is on', () {
      powered(PowerStatus.standby);
      send('OSH');
      send('PON');
      staysFor(const Duration(seconds: 13), open: true);
      expect(fake.sentRaw, contains((_ip1, 'QVX:POWI1')));
    });

    run('on, pressed twice', () {
      powered(PowerStatus.on);
      send('OSH');
      send('PON');
      staysFor(const Duration(seconds: 1), open: true);
      send('PON');
      staysFor(const Duration(seconds: 12), open: true);
    });

    run('reached on: the read there does not bring the old state back', () {
      powered(PowerStatus.standby);
      send('PON');
      time.elapse(const Duration(seconds: 1));
      send('OSH:0');
      staysFor(const Duration(seconds: 13), open: true);
      expect(fake.readsOf(_ip1), 2, reason: 'there, and at the end');
    });
  });

  group('when an answer is missing', () {
    run('the read before throws: sent all the same', () {
      fake.throwing.add(_ip1);
      send('OSH');
      expect(fake.shuttersSentTo(_ip1), ['OSH']);
      expect(workspace().isNodeBusy('1'), isFalse);
    });

    run('the read before takes its time: a Close behind it does not wait '
        'long', () {
      fake
        ..silent.add(_ip1)
        ..arrivals.addAll({
          'OSH': const Duration(milliseconds: 20),
          'OSH:1': Duration.zero,
        });
      closeFirst();
      unawaited(start('OSH'));
      time.elapse(const Duration(milliseconds: 100));
      unawaited(start('OSH:1'));
      time.elapse(const Duration(seconds: 1));
      expect(fake.sentCommands, isEmpty);
      time.elapse(const Duration(seconds: 1));
      expect(fake.shuttersSentTo(_ip1), ['OSH', 'OSH:1']);
      expect(fake.maxOutPerProjector, 1);
      expect(fake.isOpen(_ip1), isFalse);
      expect(shown(), isFalse);
      fake
        ..silent.clear()
        ..pollsShutters = true;
      time.elapse(_lastStep);
      poll();
      expect(shown(), isFalse);
      expect(told.last, (nodeId: '1', open: false));
    });

    run('only the read before is a quick one', () {
      closeFirst();
      send('OSH');
      expect(fake.sentQuick, [(_ip1, 'QSH')]);
      expect(fake.readsOf(_ip1), 1);
      time.elapse(_lastStep);
      expect(fake.readsOf(_ip1), greaterThan(1));
      expect(fake.sentQuick, hasLength(1));
    });

    run('the reads after it throw: the wait ends all the same', () {
      fake
        ..ignores.add(_ip1)
        ..pollsShutters = true;
      send('OSH');
      fake.throwing.add(_ip1);
      time.elapse(_lastStep);
      expect(shown(), isFalse);
      expect(workspace().isNodeBusy('1'), isFalse);
      poll();
      expect(shown(), isTrue);
    });

    run('the read before: sent all the same, shown as read', () {
      closeFirst();
      fake.unreadable.add(_ip1);
      send('OSH');
      expect(fake.shuttersSentTo(_ip1), ['OSH']);
      expect(shown(), isFalse, reason: 'nothing is guessed');
      expect(told, [(nodeId: '1', open: null)]);
      fake.unreadable.clear();
      time.elapse(const Duration(milliseconds: 800));
      expect(shown(), isTrue);
      time.elapse(_lastStep);
      expect(told.last, (nodeId: '1', open: true));
    });

    run('the toggle failed: one read more, then no other', () {
      fake
        ..commandSucceeds[_ip1] = false
        ..ignores.add(_ip1);
      expect(send('OSH').failed, hasLength(1));
      expect(shown(), isTrue);
      fake.unreadable.add(_ip1);
      time.elapse(_lastStep);
      expect(fake.readsOf(_ip1), 2);
      expect(shown(), isTrue);
    });

    run('the reply is lost after the shutter moved', () {
      fake.loseReplies.add(_ip1);
      closeFirst();
      expect(send('OSH').failed, hasLength(1));
      expect(fake.shuttersSentTo(_ip1), ['OSH'], reason: 'no retry');
      expect(shown(), isFalse);
      time.elapse(const Duration(milliseconds: 800));
      expect(shown(), isTrue);
    });

    run('the last read: the state stays until the next poll', () {
      send('OSH');
      fake
        ..unreadable.add(_ip1)
        ..pollsShutters = true;
      time.elapse(_lastStep);
      expect(shown(), isFalse);
      fake
        ..unreadable.clear()
        ..move(_ip1, open: true);
      time.elapse(const Duration(seconds: 1));
      poll();
      expect(shown(), isTrue);
    });
  });

  run('40 projectors: the batch does not wait, 8 reads at a time', () {
    fake.readTime = const Duration(milliseconds: 15);
    final ids = [for (var i = 1; i <= 40; i++) '$i'];
    workspace().setNodes([for (final id in ids) node(id)]);
    DispatchResult? result;
    unawaited(start('OSH', ids).then((r) => result = r));
    time.elapse(const Duration(milliseconds: 15));
    expect(result?.ok, 40);
    expect(fake.sentRaw, hasLength(40));
    expect(workspace().isNodeBusy('1'), isFalse);

    fake.maxReadsOut = 0;
    time.elapse(const Duration(milliseconds: 801));
    expect(workspace().isNodeBusy('1'), isTrue, reason: 'its read is out');
    time.elapse(_lastStep);
    expect(fake.maxReadsOut, 8);
    expect(fake.sentRaw, hasLength(80));
    expect(workspace().isNodeBusy('1'), isFalse);
  });

  run('40 projectors opening late, polled every second', () {
    fake
      ..openDelay = _fade3
      ..readTime = const Duration(milliseconds: 15)
      ..pollsShutters = true;
    final ids = [for (var i = 1; i <= 40; i++) '$i'];
    fake.closed.addAll([for (final id in ids) '10.0.0.$id']);
    workspace().setNodes([for (final id in ids) node(id)]);
    unawaited(start('OSH', ids));
    time.elapse(const Duration(milliseconds: 15));
    fake.maxReadsOut = 0;
    for (var second = 0; second < 14; second++) {
      expect(
        [for (final id in ids) shown(id)],
        everyElement(isTrue),
        reason: 'after $second s',
      );
      poll();
      time.elapse(const Duration(seconds: 1));
    }
    expect(fake.maxReadsOut, lessThanOrEqualTo(8));
  });

  group('no read and no write any more once', () {
    void ends(String name, void Function() change) => run(name, () {
      fake.openDelay = _fade3;
      closeFirst();
      send('OSH');
      time.elapse(const Duration(seconds: 1));
      final reads = fake.sentRaw.length;
      change();
      time.flushMicrotasks();
      final nodes = c.read(workspaceProvider);
      final toldBefore = told.length;
      time.elapse(_lastStep);
      expect(fake.sentRaw, hasLength(reads));
      expect(c.read(workspaceProvider), nodes);
      expect(told, hasLength(toldBefore));
    });

    ends(
      'another project is open',
      () => workspace().setNodes([node('1', ip: '10.0.9.1')]),
    );
    ends('the projector is removed', () => workspace().deleteNode('1'));
    ends(
      'its address changed',
      () => workspace().updateNode('1', '10.0.9.1', 1024, '', ''),
    );
    ends(
      'its login changed',
      () => workspace().updateNode('1', _ip1, 1024, 'admin1', 'secret'),
    );
    ends('its card was moved to a new address', () {
      workspace().retargetIp(_ip1, '10.0.9.1');
    });

    run('the address is back after an undo', () {
      workspace().updateNode('1', '10.0.9.1', 1024, '', '');
      time.flushMicrotasks();
      workspace().setNodes([node('1', ip: '10.0.9.1'), node('2')]);
      workspace().updateNode('1', _ip1, 1024, '', '');
      time.flushMicrotasks();
      workspace().noteCommandSent('1', 'OSH:0');
      workspace().undo();
      expect(c.read(workspaceProvider).first.ipAddress, '10.0.9.1');
      expect(time.pendingTimers.where((t) => t.duration == _lastStep), isEmpty);
    });

    run('the app closes, also with a read out', () {
      send('OSH');
      fake.holdRaw[_ip1] = Completer<void>();
      time.elapse(const Duration(seconds: 1));
      c.dispose();
      fake.holdRaw[_ip1]!.complete();
      time.flushMicrotasks();
      expect(time.pendingTimers, isEmpty);
    });

    run('the power is switched', () {
      closeFirst();
      send('OSH');
      send('POF');
      expect(time.pendingTimers.where((t) => t.duration == _lastStep), isEmpty);
    });

    run('the project closed during the read before: no toggle', () {
      final hold = fake.holdRaw[_ip1] = Completer<void>();
      unawaited(start('OSH'));
      time.flushMicrotasks();
      workspace().setNodes([node('1', ip: '10.0.9.1')]);
      hold.complete();
      time.elapse(_lastStep);
      expect(fake.sentCommands, isEmpty);
    });
  });

  group('Alignment mode', () {
    AlignmentNotifier mode() => c.read(alignmentProvider.notifier);

    void finish(Future<void> work) {
      var done = false;
      unawaited(work.then((_) => done = true));
      time.flushMicrotasks();
      expect(done, isTrue);
    }

    run('entered while a shutter opens restores it open', () {
      fake.openDelay = _fade3;
      closeFirst();
      send('OSH');
      time.elapse(const Duration(seconds: 1));
      finish(mode().enter());
      mode().next();
      time.elapse(const Duration(seconds: 20));
      expect(fake.isOpen(_ip1), isFalse, reason: 'closed by its role');
      finish(mode().exit());
      expect((fake.isOpen(_ip1), fake.isOpen(_ip2)), (true, true));
    });

    void travelTimes() => fake
      ..readTime = const Duration(milliseconds: 50)
      ..replyTime = const Duration(milliseconds: 40)
      ..arrivals.addAll({
        for (final cmd in ['OSH', 'OSH:0', 'OSH:1'])
          cmd: const Duration(milliseconds: 20),
      });

    run('a step on while P still reads: closed by its role, and back open '
        'when the mode is left at once', () {
      finish(mode().enter());
      time.elapse(const Duration(seconds: 13));
      travelTimes();
      unawaited(start('OSH'));
      time.elapse(const Duration(milliseconds: 10));
      mode().next();
      time.elapse(const Duration(milliseconds: 500));
      expect(fake.isOpen(_ip1), isFalse);
      expect(fake.isOpen(_ip2), isTrue);

      unawaited(mode().exit());
      time.elapse(const Duration(milliseconds: 500));
      expect((fake.isOpen(_ip1), fake.isOpen(_ip2)), (true, true));
      expect((shown('1'), shown('2')), (true, true));
      expect(fake.maxOutPerProjector, 1);
    });

    run('left while P is under way: open as on entry', () {
      finish(mode().enter());
      time.elapse(const Duration(seconds: 13));
      travelTimes();
      unawaited(start('OSH'));
      time.elapse(const Duration(milliseconds: 60));
      unawaited(mode().exit());
      time.elapse(const Duration(milliseconds: 500));
      expect(fake.shuttersSentTo(_ip1).last, 'OSH:0');
      expect((fake.isOpen(_ip1), shown()), (true, true));
      expect(fake.maxOutPerProjector, 1);
    });

    run('left while a shutter may still move: told explicitly', () {
      finish(mode().enter());
      // Two toggles that both seem to work, only the first one does.
      send('OSH');
      fake.ignores.add(_ip1);
      send('OSH');
      fake.ignores.clear();
      finish(mode().exit());
      expect(fake.isOpen(_ip1), isTrue);
    });

    for (final (what, leave) in [
      (
        'another project is opened',
        () => workspace().setNodes([node('1', ip: '10.0.9.1')]),
      ),
      (
        'its card is deleted',
        () {
          workspace().deleteNode('1');
          finish(mode().exit());
        },
      ),
      (
        'its card gets another address',
        () {
          workspace().updateNode('1', '10.0.9.1', 1024, '', '');
          finish(mode().exit());
        },
      ),
    ]) {
      run('$what while its shutter may still move: told explicitly', () {
        closeFirst();
        finish(mode().enter());
        time.elapse(const Duration(seconds: 13));
        expect(fake.isOpen(_ip1), isTrue, reason: 'opened by its role');
        fake.ignores.add(_ip1);
        send('OSH');
        fake.ignores.clear();
        leave();
        time.flushMicrotasks();
        expect(fake.isOpen(_ip1), isFalse, reason: 'as on entry');
        expect(fake.shuttersSentTo('10.0.9.1'), isEmpty);
      });
    }

    run('another project is opened and nobody touched a shutter: only what is '
        'needed goes out', () {
      finish(mode().enter());
      fake.sentCommands.clear();
      workspace().setNodes([node('1', ip: '10.0.9.1')]);
      time.flushMicrotasks();
      expect(c.read(alignmentProvider).active, isFalse);
      expect(fake.sentCommands, [(_ip1, 'OTS:00'), (_ip2, 'OSH:0')]);
    });

    run('left when nothing moves any more: nothing is sent to one that is '
        'right', () {
      finish(mode().enter());
      time.elapse(const Duration(seconds: 13));
      fake.sentCommands.clear();
      finish(mode().exit());
      expect(fake.shuttersSentTo(_ip1), isEmpty);
      expect(fake.shuttersSentTo(_ip2), ['OSH:0']);
    });

    run('leaves out a shutter nobody knows the target of', () {
      fake.unreadable.add(_ip1);
      send('OSH');
      fake.unreadable.clear();
      finish(mode().enter());
      expect(c.read(alignmentProvider).scope, {'2'});
      finish(mode().exit());
    });

    run('hears of a toggle that did nothing, so the exit is right', () {
      finish(mode().enter());
      fake.ignores.add(_ip1);
      send('OSH');
      time.elapse(_lastStep);
      fake
        ..ignores.clear()
        ..sentCommands.clear();
      finish(mode().exit());
      expect(fake.shuttersSentTo(_ip1), isEmpty);
      expect(fake.isOpen(_ip1), isTrue);
    });

    run('its own command is held too, but not told to it', () {
      fake
        ..openDelay = _fade3
        ..pollsShutters = true;
      closeFirst();
      workspace().noteCommandSent('1', 'OSH:0');
      expect(shown(), isTrue);
      poll();
      expect(shown(), isTrue);
      time.elapse(_lastStep);
      expect(shown(), isFalse, reason: 'it never got there');
      expect(told, isEmpty);
    });
  });
}
