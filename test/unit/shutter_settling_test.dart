import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/features/workspace/domain/shutter_settling.dart';

void main() {
  test('the steps grow and end past the longest reported opening', () {
    for (var i = 1; i < kShutterReadSteps.length; i++) {
      expect(kShutterReadSteps[i], greaterThan(kShutterReadSteps[i - 1]));
    }
    expect(
      kShutterReadSteps.first,
      greaterThan(const Duration(milliseconds: 650)),
    );
    expect(
      kShutterReadSteps.last,
      greaterThan(const Duration(milliseconds: 10611)),
    );
  });

  test('only 0 and 1 are a state', () {
    expect(shutterOpenIn('0'), isTrue);
    expect(shutterOpenIn('1'), isFalse);
    for (final other in [null, '', 'OSH', 'ER401']) {
      expect(shutterOpenIn(other), isNull, reason: '$other');
    }
  });

  group('the target of a toggle', () {
    const opening = ShutterSettling(open: true);
    const unknown = ShutterSettling(open: null);

    bool? target({
      ShutterSettling? running,
      bool? readBefore,
      bool otherOut = false,
    }) => toggleTarget(
      running: running,
      readBefore: readBefore,
      otherOut: otherOut,
    );

    test('is the read before, turned round', () {
      expect(target(readBefore: true), isFalse);
      expect(target(readBefore: false), isTrue);
      expect(target(), isNull);
    });

    test('is the running target, turned round, whatever was read', () {
      expect(target(running: opening, readBefore: false), isFalse);
      expect(target(running: unknown, readBefore: false), isNull);
    });

    test('is not known while another command is out', () {
      expect(target(readBefore: true, otherOut: true), isNull);
      expect(target(running: opening, otherOut: true), isNull);
    });
  });

  group('the hold', () {
    ShutterSettling? after(
      String cmd, {
      bool ok = true,
      bool? target,
      bool overlapped = false,
    }) => ShutterSettling.after(
      cmd,
      ok: ok,
      target: target,
      overlapped: overlapped,
    );

    test('a toggle reads, Open and Close only what is in doubt', () {
      expect(after('OSH', target: true)!.readsAt(last: false), isTrue);
      final open = after('OSH:0')!;
      expect(open.open, isTrue);
      expect(open.readsAt(last: true), isFalse);
      expect(open.afterHoldingBack().readsAt(last: false), isFalse);
      expect(open.afterHoldingBack().readsAt(last: true), isTrue);
      expect(after('OSH:1', overlapped: true)!.readsAt(last: true), isTrue);
    });

    test('a failed command leads nowhere known', () {
      expect(after('OSH', ok: false, target: true)!.open, isNull);
      expect(after('OSH:0', ok: false), isNull);
      expect(after('OSH:0', ok: false, overlapped: true)!.open, isNull);
    });

    test('takes what fits, holds back what does not, until the last', () {
      final s = after('OSH', target: true)!;
      expect(s.judge(true, last: false), ShutterAnswer.showAndEnd);
      expect(s.judge(false, last: false), ShutterAnswer.holdBack);
      expect(s.judge(false, last: true), ShutterAnswer.showAndEnd);
    });

    test('a fitting answer does not end the one of a moving shutter', () {
      final s = after('OSH:1', overlapped: true)!;
      expect(s.judge(false, last: false), ShutterAnswer.show);
      expect(s.judge(true, last: false), ShutterAnswer.holdBack);
    });

    test('without a target every answer is shown', () {
      final s = after('OSH')!;
      for (final open in [true, false]) {
        expect(s.judge(open, last: false), ShutterAnswer.show);
      }
    });
  });
}
