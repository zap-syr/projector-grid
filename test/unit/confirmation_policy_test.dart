import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/core/services/app_log_file.dart';
import 'package:projector_grid/features/workspace/domain/confirmation_policy.dart';
import 'package:projector_grid/features/workspace/domain/lens_commands.dart';

void main() {
  late List<String> warnings;

  setUp(() {
    warnings = [];
    AppLog.debugOnWarn = warnings.add;
  });
  tearDown(() => AppLog.debugOnWarn = null);

  test('defaults are never on the desktop and the current web rules on the '
      'web page', () {
    const policy = ConfirmationPolicy();
    for (final g in ConfirmGroup.values) {
      expect(policy.desktopFor(g), ConfirmWhen.never, reason: g.name);
    }
    expect(policy.webFor(ConfirmGroup.power), ConfirmWhen.always);
    expect(policy.webFor(ConfirmGroup.shutter), ConfirmWhen.twoOrMore);
    expect(policy.webFor(ConfirmGroup.lensHome), ConfirmWhen.always);
    expect(policy.webFor(ConfirmGroup.lensSteps), ConfirmWhen.never);
    expect(policy.webFor(ConfirmGroup.testPattern), ConfirmWhen.twoOrMore);
    expect(policy.webFor(ConfirmGroup.input), ConfirmWhen.twoOrMore);
    expect(policy.webFor(ConfirmGroup.customCommands), ConfirmWhen.twoOrMore);
    expect(policy.askWhenHidden, isTrue);
  });

  test('the labels and hints are the ones Preferences shows', () {
    expect(
      [for (final g in ConfirmGroup.values) g.label],
      [
        'Power',
        'Shutter',
        'Lens home and calibration',
        'Lens steps',
        'Test pattern',
        'Input',
        'Panel commands',
      ],
    );
    expect(ConfirmGroup.lensSteps.hint, 'Asks once per selection');
    expect(ConfirmGroup.customCommands.hint, 'Clicked on the Panel');
    expect(
      [for (final w in ConfirmWhen.values) w.label],
      ['Never', '2 or more', 'Always'],
    );
    // The panel's group keeps its key in saved settings.
    expect(ConfirmGroup.customCommands.name, 'customCommands');
    expect(ConfirmGroup.webGroups, contains(ConfirmGroup.customCommands));
    expect(ConfirmGroup.webGroups, hasLength(7));
  });

  test('json round-trips every group and the hidden switch', () {
    var policy = const ConfirmationPolicy();
    for (final (i, g) in ConfirmGroup.values.indexed) {
      policy = policy.withDesktop(
        g,
        ConfirmWhen.values[(i + 1) % ConfirmWhen.values.length],
      );
    }
    for (final (i, g) in ConfirmGroup.webGroups.indexed) {
      policy = policy.withWeb(
        g,
        ConfirmWhen.values[(i + 2) % ConfirmWhen.values.length],
      );
    }
    policy = policy.copyWith(askWhenHidden: false);

    final json = policy.toJson();
    expect((json['desktop'] as Map).keys, [
      for (final g in ConfirmGroup.values) g.name,
    ]);
    expect((json['web'] as Map).keys, [
      for (final g in ConfirmGroup.webGroups) g.name,
    ]);
    expect(json['askWhenHidden'], false);
    expect(ConfirmationPolicy.fromJson(json), policy);
    expect(ConfirmationPolicy.fromJson(json).hashCode, policy.hashCode);
    expect(warnings, isEmpty);
  });

  test('a policy equals one with the same choices, not one with another', () {
    expect(const ConfirmationPolicy(), const ConfirmationPolicy());
    expect(
      const ConfirmationPolicy().withDesktop(
        ConfirmGroup.power,
        ConfirmWhen.always,
      ),
      isNot(const ConfirmationPolicy()),
    );
    expect(
      const ConfirmationPolicy().withWeb(ConfirmGroup.input, ConfirmWhen.never),
      isNot(const ConfirmationPolicy()),
    );
    expect(
      const ConfirmationPolicy().copyWith(askWhenHidden: false),
      isNot(const ConfirmationPolicy()),
    );
  });

  test('a policy with missing entries answers with the defaults', () {
    const empty = ConfirmationPolicy(desktop: {}, web: {});
    final emptied = const ConfirmationPolicy()
        .withDesktop(ConfirmGroup.power, ConfirmWhen.always)
        .copyWith(web: {});
    for (final g in ConfirmGroup.values) {
      expect(empty.desktopFor(g), ConfirmWhen.never, reason: g.name);
    }
    for (final g in ConfirmGroup.webGroups) {
      expect(empty.webFor(g), ConfirmationPolicy.defaultWeb[g], reason: g.name);
      expect(
        emptied.webFor(g),
        ConfirmationPolicy.defaultWeb[g],
        reason: g.name,
      );
    }
    // What was set stays set next to what is missing.
    expect(emptied.desktopFor(ConfirmGroup.power), ConfirmWhen.always);
    expect(emptied.desktopFor(ConfirmGroup.input), ConfirmWhen.never);
    expect(
      const ConfirmationPolicy(
        desktop: {ConfirmGroup.input: ConfirmWhen.always},
      ).withDesktop(ConfirmGroup.power, ConfirmWhen.twoOrMore),
      isNot(const ConfirmationPolicy()),
    );
  });

  test('toJson of a partial policy writes every group', () {
    const partial = ConfirmationPolicy(
      desktop: {ConfirmGroup.shutter: ConfirmWhen.always},
      web: {},
    );
    final json = partial.toJson();
    expect((json['desktop'] as Map).keys, [
      for (final g in ConfirmGroup.values) g.name,
    ]);
    expect((json['web'] as Map).keys, [
      for (final g in ConfirmGroup.webGroups) g.name,
    ]);
    expect((json['desktop'] as Map)['shutter'], 'always');
    expect((json['desktop'] as Map)['power'], 'never');
    expect((json['web'] as Map)['power'], 'always');
    expect(ConfirmationPolicy.fromJson(json), partial);
  });

  test('two policies equal when one spells out the defaults', () {
    const spelled = ConfirmationPolicy(
      desktop: ConfirmationPolicy.defaultDesktop,
      web: ConfirmationPolicy.defaultWeb,
    );
    const empty = ConfirmationPolicy(desktop: {}, web: {});
    expect(empty, spelled);
    expect(empty.hashCode, spelled.hashCode);
    expect(empty, const ConfirmationPolicy());
    expect(
      const ConfirmationPolicy(
        desktop: {ConfirmGroup.power: ConfirmWhen.always},
      ),
      isNot(empty),
    );
  });

  test('a missing or wrong entry falls back to its own default only', () {
    final policy = ConfirmationPolicy.fromJson({
      'desktop': {
        'power': 'always',
        'shutter': 'bogus',
        'lensHome': 7,
        // lensSteps is missing
        'testPattern': 'twoOrMore',
        'input': true,
        'customCommands': ['x'],
      },
      'web': {
        'power': 'never',
        'shutter': null,
        'lensHome': 'nope',
        'lensSteps': 'always',
        'testPattern': {},
        // input is missing
      },
      'askWhenHidden': 'yes',
    });
    expect(policy.desktopFor(ConfirmGroup.power), ConfirmWhen.always);
    expect(policy.desktopFor(ConfirmGroup.shutter), ConfirmWhen.never);
    expect(policy.desktopFor(ConfirmGroup.lensHome), ConfirmWhen.never);
    expect(policy.desktopFor(ConfirmGroup.lensSteps), ConfirmWhen.never);
    expect(policy.desktopFor(ConfirmGroup.testPattern), ConfirmWhen.twoOrMore);
    expect(policy.desktopFor(ConfirmGroup.input), ConfirmWhen.never);
    expect(policy.desktopFor(ConfirmGroup.customCommands), ConfirmWhen.never);
    expect(policy.webFor(ConfirmGroup.power), ConfirmWhen.never);
    expect(policy.webFor(ConfirmGroup.shutter), ConfirmWhen.twoOrMore);
    expect(policy.webFor(ConfirmGroup.lensHome), ConfirmWhen.always);
    expect(policy.webFor(ConfirmGroup.lensSteps), ConfirmWhen.always);
    expect(policy.webFor(ConfirmGroup.testPattern), ConfirmWhen.twoOrMore);
    expect(policy.webFor(ConfirmGroup.input), ConfirmWhen.twoOrMore);
    expect(policy.askWhenHidden, isTrue);
    // Each wrong value is logged once, by its path, never by its value.
    expect(
      warnings.where((w) => w.contains('"confirmations.desktop.shutter"')),
      hasLength(1),
    );
    expect(
      warnings.where((w) => w.contains('"confirmations.askWhenHidden"')),
      hasLength(1),
    );
    expect(warnings.join('\n'), isNot(contains('bogus')));
  });

  test('a section that is missing or not an object is all defaults', () {
    expect(ConfirmationPolicy.fromJson({}), const ConfirmationPolicy());
    expect(
      ConfirmationPolicy.fromJson({'desktop': 'x', 'web': 5}),
      const ConfirmationPolicy(),
    );
    expect(warnings, hasLength(2));
  });

  group('shouldConfirm', () {
    bool ask(
      ConfirmWhen when, {
      required int count,
      int hidden = 0,
      bool askWhenHidden = true,
    }) => shouldConfirm(
      when,
      count: count,
      hidden: hidden,
      askWhenHidden: askWhenHidden,
    );

    test('never asks only for hidden targets when the switch is on', () {
      expect(ask(ConfirmWhen.never, count: 1), isFalse);
      expect(ask(ConfirmWhen.never, count: 5), isFalse);
      expect(ask(ConfirmWhen.never, count: 5, hidden: 1), isTrue);
      expect(ask(ConfirmWhen.never, count: 1, hidden: 1), isTrue);
    });

    test('2 or more asks for more than one target', () {
      expect(ask(ConfirmWhen.twoOrMore, count: 1), isFalse);
      expect(ask(ConfirmWhen.twoOrMore, count: 2), isTrue);
      expect(ask(ConfirmWhen.twoOrMore, count: 40), isTrue);
    });

    test('always asks for one target', () {
      expect(ask(ConfirmWhen.always, count: 1), isTrue);
      expect(ask(ConfirmWhen.always, count: 3), isTrue);
    });

    test('the hidden switch off ignores hidden targets', () {
      expect(
        ask(ConfirmWhen.never, count: 5, hidden: 2, askWhenHidden: false),
        isFalse,
      );
      expect(
        ask(ConfirmWhen.twoOrMore, count: 1, hidden: 1, askWhenHidden: false),
        isFalse,
      );
      expect(
        ask(ConfirmWhen.always, count: 1, hidden: 1, askWhenHidden: false),
        isTrue,
      );
    });

    test('no targets never asks', () {
      for (final when in ConfirmWhen.values) {
        expect(ask(when, count: 0), isFalse, reason: when.name);
        expect(ask(when, count: 0, hidden: 3), isFalse, reason: when.name);
      }
    });
  });

  group('confirmGroupOf', () {
    test('power', () {
      expect(confirmGroupOf('PON'), ConfirmGroup.power);
      expect(confirmGroupOf('POF'), ConfirmGroup.power);
    });

    test('shutter', () {
      expect(confirmGroupOf('OSH:0'), ConfirmGroup.shutter);
      expect(confirmGroupOf('OSH:1'), ConfirmGroup.shutter);
      expect(confirmGroupOf('OSH'), ConfirmGroup.shutter);
      expect(confirmGroupOf('OSHX'), isNull);
    });

    test('lens home, calibration and lens memory load', () {
      expect(confirmGroupOf(kLensHomeCommand), ConfirmGroup.lensHome);
      expect(confirmGroupOf('VXX:LNSI1=+00001'), ConfirmGroup.lensHome);
      expect(confirmGroupOf('VXX:LNSI0=+00001'), ConfirmGroup.lensHome);
      expect(confirmGroupOf('VXX:LNMI1=1'), ConfirmGroup.lensHome);
    });

    test('driving the focus to an end asks as the lens home does', () {
      expect(confirmGroupOf('VXX:LFEI1=+00001'), ConfirmGroup.lensHome);
      expect(confirmGroupOf('VXX:LFEI1=+00002'), ConfirmGroup.lensHome);
    });

    test('lens steps on every motor, at every speed and direction', () {
      for (final axis in LensAxis.values) {
        for (final speed in LensSpeed.values) {
          for (final plus in [true, false]) {
            expect(
              confirmGroupOf(lensStepCommand(axis, plus: plus, speed: speed)),
              ConfirmGroup.lensSteps,
              reason: '${axis.name} ${speed.name} $plus',
            );
          }
        }
      }
    });

    test('the periphery focus steps are lens steps', () {
      expect(confirmGroupOf('LPN'), ConfirmGroup.lensSteps);
      expect(confirmGroupOf('LPF'), ConfirmGroup.lensSteps);
      expect(confirmGroupOf('AUU'), isNull);
    });

    test('test pattern and input', () {
      expect(confirmGroupOf('OTS:00'), ConfirmGroup.testPattern);
      expect(confirmGroupOf('OTS:07'), ConfirmGroup.testPattern);
      expect(confirmGroupOf('IIS:HD1'), ConfirmGroup.input);
      expect(confirmGroupOf('IIS:DL1'), ConfirmGroup.input);
    });

    test('a command is read in upper case', () {
      expect(confirmGroupOf('iis:hd1'), ConfirmGroup.input);
      expect(confirmGroupOf('pon'), ConfirmGroup.power);
      expect(confirmGroupOf('vxx:lnsi3=+00100'), ConfirmGroup.lensSteps);
    });

    test('no group covers lens type, lens throw type, OSD, a query or an '
        'absolute lens position', () {
      expect(confirmGroupOf('VXX:LNEI1=0'), isNull);
      expect(confirmGroupOf('VXX:LNSI6=+00000'), isNull);
      expect(confirmGroupOf('VXX:LNSI6=+00002'), isNull);
      expect(confirmGroupOf('OOS:1'), isNull);
      expect(confirmGroupOf('QPW'), isNull);
      expect(confirmGroupOf('QSH'), isNull);
      expect(confirmGroupOf('VXX:LNSI7=+00100'), isNull);
      expect(confirmGroupOf('VXX:LNSIA=+00100'), isNull);
      expect(confirmGroupOf('VXX:LNMI2=1'), isNull);
      expect(confirmGroupOf('POWER'), isNull);
      expect(confirmGroupOf(''), isNull);
    });
  });
}
