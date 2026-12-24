import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/features/workspace/domain/web_actions.dart';

void main() {
  group('parseWebAction', () {
    WebCommandAction? command(Object? json) => switch (parseWebAction(json)) {
      final WebCommandAction a => a,
      _ => null,
    };
    String? cmd(Object? json) => command(json)?.command;

    test('power, shutter, test pattern', () {
      expect(cmd({'power': 'on'}), 'PON');
      expect(cmd({'power': 'off'}), 'POF');
      expect(cmd({'shutter': 'open'}), 'OSH:0');
      expect(cmd({'shutter': 'close'}), 'OSH:1');
      expect(cmd({'shutter': 'toggle'}), 'OSH');
      expect(cmd({'shutter': 'flip'}), isNull);
      expect(cmd({'testPattern': 'OTS:07'}), 'OTS:07');
      expect(cmd({'testPattern': 'OTS:00'}), 'OTS:00');
    });

    test('OSD, input and lens calibration from the app\'s lists', () {
      expect(cmd({'osd': 'on'}), 'OOS:1');
      expect(cmd({'osd': 'off'}), 'OOS:0');
      expect(cmd({'input': 'IIS:SD1'}), 'IIS:SD1');
      expect(cmd({'lensCalibration': 'VXX:LNSI0=+00012'}), 'VXX:LNSI0=+00012');
      expect(cmd({'input': 'IIS:XXX'}), isNull);
      expect(cmd({'input': 'VXX:LNSI0=+00001'}), isNull);
      // The lens type is a panel command now, not an action of its own.
      expect(cmd({'lensType': 'VXX:LNEI1=+00009'}), isNull);
      expect(cmd({'osd': true}), isNull);
    });

    test('lens steps and home', () {
      final step = command({'lens': 'shiftV', 'dir': '+', 'speed': 'fast'});
      expect(step?.command, 'VXX:LNSI3=+00200');
      expect(step?.isLensStep, isTrue);
      expect(
        cmd({'lens': 'zoom', 'dir': '-', 'speed': 'slow'}),
        'VXX:LNSI5=+00001',
      );
      final home = command({'lens': 'home'});
      expect(home?.command, 'VXX:LNSI1=+00001');
      expect(home?.isLensStep, isFalse);
    });

    test('lens lock on and off, nothing sent', () {
      expect(
        (parseWebAction({'lensLock': true}) as WebLensLockAction).locked,
        isTrue,
      );
      expect(
        (parseWebAction({'lensLock': false}) as WebLensLockAction).locked,
        isFalse,
      );
      expect(parseWebAction({'lensLock': 'yes'}), isNull);
      expect(parseWebAction({'lensLock': true, 'power': 'on'}), isNull);
    });

    test('anything outside the vocabulary is refused', () {
      for (final bad in <Object?>[
        null,
        'PON',
        {'power': 'reboot'},
        {'power': 'on', 'shutter': 'open'},
        {'testPattern': 'OTS:99'},
        {'testPattern': 'VXX:RSTS1=+00001'},
        {'raw': 'VXX:RSTS1=+00001'},
        {'lens': 'shiftV', 'dir': 'up', 'speed': 'fast'},
        {'lens': 'shiftV', 'dir': '+', 'speed': 'warp'},
        {'lens': 'shiftV', 'dir': '+'},
        {'lens': 'iris', 'dir': '+', 'speed': 'fast'},
      ]) {
        expect(parseWebAction(bad), isNull, reason: '$bad');
      }
    });
  });

  group('parseWebAction: panel', () {
    WebPanelAction? panel(Object? json) => switch (parseWebAction(json)) {
      final WebPanelAction a => a,
      _ => null,
    };

    test('an item, with or without an option', () {
      final choice = panel({
        'panel': {'item': 'i-1', 'option': 'cinema'},
      });
      expect((choice!.item, choice.option), ('i-1', 'cinema'));
      final action = panel({
        'panel': {'item': 'i-3'},
      });
      expect((action!.item, action.option), ('i-3', null));
    });

    test('a value takes its number, a step its direction', () {
      final number = panel({
        'panel': {'item': 'i-10', 'value': -1.5},
      });
      expect(
        (number!.item, number.value, number.option, number.step),
        ('i-10', -1.5, null, null),
      );
      for (final direction in ['-', '+']) {
        final step = panel({
          'panel': {'item': 'i-12', 'step': direction},
        });
        expect((step!.step, step.value, step.option), (direction, null, null));
      }
    });

    test('one of option, value and step, each in its own form', () {
      for (final bad in <Object?>[
        {
          'panel': {'item': 'i-10', 'value': '40'},
        },
        {
          'panel': {'item': 'i-10', 'value': null},
        },
        {
          'panel': {'item': 'i-12', 'step': 'up'},
        },
        {
          'panel': {'item': 'i-12', 'step': 1},
        },
        {
          'panel': {'item': 'i-10', 'value': 40, 'step': '+'},
        },
        {
          'panel': {'item': 'i-1', 'option': 'cinema', 'value': 40},
        },
      ]) {
        expect(parseWebAction(bad), isNull, reason: '$bad');
      }
    });

    test('a command string is no part of the vocabulary', () {
      for (final bad in <Object?>[
        {'panel': 'i-1'},
        {'panel': <String, Object?>{}},
        {
          'panel': {'item': ''},
        },
        {
          'panel': {'item': 'i-1', 'option': ''},
        },
        {
          'panel': {'item': 'i-1', 'option': 1},
        },
        {
          'panel': {'item': 1},
        },
        {
          'panel': {'item': 'i-1', 'command': 'VPM:CIN'},
        },
        {
          'panel': {'item': 'i-1'},
          'power': 'on',
        },
      ]) {
        expect(parseWebAction(bad), isNull, reason: '$bad');
      }
    });
  });

  group('parseWebActionRequest', () {
    const power = {'power': 'on'};

    test('targets: ids, a group, or all', () {
      final ids = parseWebActionRequest({
        'targets': ['a', 'b'],
        'action': power,
      });
      expect((ids!.targets as WebTargetIds).ids, ['a', 'b']);
      final group = parseWebActionRequest({
        'targets': {'group': 'g1'},
        'action': power,
      });
      expect((group!.targets as WebTargetGroup).groupId, 'g1');
      expect(
        parseWebActionRequest({'targets': 'all', 'action': power})!.targets,
        isA<WebTargetAll>(),
      );
    });

    test('the targets a question named, when the page sends them', () {
      final base = {'targets': 'all', 'action': power};
      expect(parseWebActionRequest(base)!.named, isNull);
      expect(
        parseWebActionRequest({
          ...base,
          'named': ['a'],
        })!.named,
        {'a'},
      );
      for (final bad in <Object?>[
        null,
        'a',
        [1],
      ]) {
        final request = {...base, 'named': bad};
        expect(parseWebActionRequest(request), isNull, reason: '$bad');
      }
    });

    test('bad targets or action → null', () {
      for (final bad in <Object?>[
        {'targets': <String>[], 'action': power},
        {
          'targets': [1],
          'action': power,
        },
        {'targets': 'some', 'action': power},
        {
          'targets': {'group': 1},
          'action': power,
        },
        {'targets': 'all'},
        {'action': power},
        'all',
      ]) {
        expect(parseWebActionRequest(bad), isNull, reason: '$bad');
      }
    });
  });
}
