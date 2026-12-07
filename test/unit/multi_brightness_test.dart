import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/features/workspace/domain/multi_brightness.dart';
import 'package:projector_grid/features/workspace/domain/operating_mode.dart';
import 'package:projector_grid/features/workspace/domain/projector_node.dart';

ProjectorNode node(
  int n, {
  ConnectionStatus connection = ConnectionStatus.connected,
  PowerStatus power = PowerStatus.on,
}) => ProjectorNode(
  id: 'n$n',
  name: 'RZ34K',
  ipAddress: '192.168.0.$n',
  x: 0,
  y: 0,
  connectionStatus: connection,
  powerStatus: power,
);

/// A projector that has been read.
BrightnessUnit unit(
  int n, {
  OperatingMode mode = OperatingMode.normal,
  double light = 50,
  double max = 100,
}) => BrightnessUnit(
  id: 'n$n',
  ip: '192.168.0.$n',
  model: 'RZ34K',
).withRead(mode: mode, light: light, max: max);

List<BrightnessUnit> units(
  int count, {
  OperatingMode mode = OperatingMode.normal,
  double light = 50,
  double max = 100,
}) => [
  for (var i = 1; i <= count; i++) unit(i, mode: mode, light: light, max: max),
];

double lightOf(List<BrightnessUnit> us, int n) =>
    us.firstWhere((u) => u.id == 'n$n').light;

void main() {
  group('brightnessTargets', () {
    final all = [for (var i = 1; i <= 4; i++) node(i)];

    test('the clicked card alone when it is outside the selection', () {
      expect(brightnessTargets(all[3], {'n1', 'n2'}, all), [all[3]]);
    });

    test('the clicked card alone when the selection is one card', () {
      expect(brightnessTargets(all[0], {'n1'}, all), [all[0]]);
      expect(brightnessTargets(all[0], <String>{}, all), [all[0]]);
    });

    test('every selected card, in workspace order, when it is in it', () {
      expect(brightnessTargets(all[2], {'n3', 'n1', 'n2'}, all), [
        all[0],
        all[1],
        all[2],
      ]);
    });
  });

  group('skipReasonOf', () {
    test('an offline projector is skipped as offline', () {
      expect(
        skipReasonOf(node(1, connection: ConnectionStatus.offline)),
        SkipReason.offline,
      );
    });

    test('a projector in standby is skipped as standby', () {
      expect(
        skipReasonOf(node(1, power: PowerStatus.standby)),
        SkipReason.standby,
      );
    });

    test('offline wins over standby, which is where an offline one sits', () {
      expect(
        skipReasonOf(
          node(
            1,
            connection: ConnectionStatus.offline,
            power: PowerStatus.standby,
          ),
        ),
        SkipReason.offline,
      );
    });

    test('a powered, answering projector is not skipped', () {
      expect(skipReasonOf(node(1)), isNull);
      expect(skipReasonOf(node(1, power: PowerStatus.turningOn)), isNull);
      expect(
        skipReasonOf(node(1, connection: ConnectionStatus.unprotected)),
        isNull,
      );
    });

    test('a wrong login is not skipped: its read fails and says so', () {
      expect(
        skipReasonOf(
          node(
            1,
            connection: ConnectionStatus.unauthorized,
            power: PowerStatus.standby,
          ),
        ),
        isNull,
      );
    });
  });

  group('multiTitleSubtitle', () {
    BrightnessUnit skipped(int n, SkipReason why) => BrightnessUnit(
      id: 'n$n',
      ip: '192.168.0.$n',
      model: 'RZ34K',
      skip: why,
    );

    test('names the count, and who was skipped and why', () {
      expect(multiTitleSubtitle(units(12)), '12 projectors');
      expect(
        multiTitleSubtitle([
          ...units(10),
          skipped(11, SkipReason.offline),
          skipped(12, SkipReason.offline),
        ]),
        '12 projectors, 2 skipped (offline)',
      );
      expect(
        multiTitleSubtitle([...units(2), skipped(3, SkipReason.standby)]),
        '3 projectors, 1 skipped (in standby)',
      );
      expect(
        multiTitleSubtitle([
          ...units(9),
          skipped(10, SkipReason.offline),
          skipped(11, SkipReason.offline),
          skipped(12, SkipReason.standby),
        ]),
        '12 projectors, 3 skipped (2 offline, 1 in standby)',
      );
    });
  });

  group('mixed values', () {
    test('equal values are one value, no range', () {
      final s = lightSpread(units(3, light: 85))!;
      expect(s.mixed, isFalse);
      expect(s.values, [85.0]);
    });

    test('different values give the range as text', () {
      final s = lightSpread([
        unit(1, light: 78.5),
        unit(2, light: 62),
        unit(3, light: 70.1),
      ])!;
      expect(s.mixed, isTrue);
      expect(s.rangeText, '62.0 to 78.5%');
      expect(s.values, [62.0, 70.1, 78.5]);
    });

    test('the widest range fits the slot as text', () {
      expect(
        lightSpread([unit(1, light: 10), unit(2, light: 100)])!.rangeText,
        '10.0 to 100.0%',
      );
    });

    test('a skipped or unread projector is not in the values', () {
      final us = [
        unit(1, light: 60),
        BrightnessUnit(
          id: 'n2',
          ip: '192.168.0.2',
          model: 'RZ34K',
          skip: SkipReason.offline,
        ),
        BrightnessUnit(
          id: 'n3',
          ip: '192.168.0.3',
          model: 'RZ34K',
        ).withReadFailed(),
      ];
      expect(lightSpread(us)!.mixed, isFalse);
      expect(activeUnits(us).map((u) => u.id), ['n1']);
    });
  });

  group('modes', () {
    final mixed = [
      ...units(8),
      for (var i = 9; i <= 12; i++) unit(i, mode: OperatingMode.user1),
    ];

    test('counts per mode, in mode order', () {
      expect(modeCounts(mixed), {
        OperatingMode.normal: 8,
        OperatingMode.user1: 4,
      });
      expect(commonMode(mixed), isNull);
      expect(commonMode(units(3, mode: OperatingMode.eco)), OperatingMode.eco);
    });

    test('the heading says what a pick does while modes differ', () {
      expect(modeHeading(mixed), 'Mixed modes, a pick sets it on all');
      expect(modeHeading(units(3)), 'User modes unlock Max light output');
    });

    test('a pick sets the mode on all, a fixed Max with it', () {
      final after = setMode(mixed, OperatingMode.eco);
      expect(commonMode(after), OperatingMode.eco);
      expect(after.every((u) => u.max == 80), isTrue);
      final user = setMode(mixed, OperatingMode.user2);
      expect(commonMode(user), OperatingMode.user2);
      expect(user.first.max, 100, reason: 'a User mode keeps its own Max');
    });

    test('the tooltip names the mode and how many it is set on', () {
      expect(setModeTooltip(OperatingMode.user1, 12), 'Set User 1 on 12');
    });

    test('a pick leaves a skipped unit alone', () {
      final skipped = BrightnessUnit(
        id: 'n9',
        ip: '192.168.0.9',
        model: 'RZ34K',
        skip: SkipReason.standby,
      );
      final after = setMode([...units(2), skipped], OperatingMode.quiet);
      expect(after.last.mode, isNull);
    });
  });

  group('the slider sets one value', () {
    test('every unit gets it', () {
      final after = setLight([unit(1, light: 62), unit(2, light: 78.5)], 70);
      expect(after.map((u) => u.light), [70, 70]);
    });

    test('each unit holds it at its own ceiling', () {
      final after = setLight([
        unit(1),
        unit(2, mode: OperatingMode.eco),
        unit(3, mode: OperatingMode.user1, max: 90),
        unit(4, mode: OperatingMode.user1, max: 95),
      ], 92);
      expect(after.map((u) => u.light), [92, 80, 90, 92]);
    });

    test('and never under 8%', () {
      expect(setLight(units(2), 3).map((u) => u.light), [8, 8]);
    });
  });

  group('- / + shift each unit', () {
    test('from its own value, keeping the differences, on the 0.1 grid', () {
      var us = [unit(1, light: 62), unit(2, light: 78.5)];
      for (var i = 0; i < 3; i++) {
        us = shiftLight(us, 1);
      }
      expect(us.map((u) => u.light), [62.3, 78.8]);
      expect(shiftLight(us, -10).map((u) => u.light), [61.3, 77.8]);
    });

    test('stops at each unit\'s own ceiling and at 8%', () {
      final us = [
        unit(1, light: 79.9, mode: OperatingMode.eco),
        unit(2, light: 85),
        unit(3, light: 8.1),
      ];
      expect(shiftLight(us, 5).map((u) => u.light), [80, 85.5, 8.6]);
      expect(shiftLight(us, -5).map((u) => u.light), [79.4, 84.5, 8]);
    });

    test(
      '+ stays on while any unit can still go up, - while any can go down',
      () {
        final us = [
          unit(1, light: 80, mode: OperatingMode.eco),
          unit(2, light: 100),
        ];
        expect(canStepLightUp(us), isFalse);
        expect(canStepLightDown(us), isTrue);
        expect(canStepLightUp([...us, unit(3, light: 99)]), isTrue);
      },
    );

    test('changedIds names the units that moved', () {
      final us = [
        unit(1, light: 80, mode: OperatingMode.eco),
        unit(2, light: 70),
      ];
      expect(changedIds(us, shiftLight(us, 1), (u) => u.light), {'n2'});
    });
  });

  group('Max light output', () {
    final user = [
      unit(1, mode: OperatingMode.user1, light: 70, max: 90),
      unit(2, mode: OperatingMode.user2, light: 60, max: 85),
    ];

    test('is open only when every unit is in a User mode', () {
      expect(maxUnlocked(user), isTrue, reason: 'User 1 and 2 count as all');
      expect(maxUnlocked([...user, unit(3)]), isFalse);
      expect(maxUnlocked(const []), isFalse);
    });

    test('says why it is locked, with the count', () {
      final us = [
        ...units(8),
        for (var i = 9; i <= 12; i++) unit(i, mode: OperatingMode.user1),
      ];
      expect(maxSubtitle(us), 'Only when all are in a User mode (4 of 12 are)');
      expect(maxSubtitle(units(3)), 'Only in User 1, 2 or 3 mode');
      expect(
        maxSubtitle(units(3, mode: OperatingMode.eco)),
        'Fixed at 80% in Eco mode',
      );
      expect(maxSubtitle(user), "Saved in each projector's current mode");
      expect(
        maxSubtitle(units(3, mode: OperatingMode.user3)),
        'Ceiling for Light output in this User mode',
      );
    });

    test(
      'UI-R-143: with no unit in a User mode the standing line, no count',
      () {
        final mixed = [
          ...units(3),
          for (var i = 4; i <= 6; i++) unit(i, mode: OperatingMode.eco),
        ];
        expect(maxSubtitle(mixed), 'Only in User 1, 2 or 3 mode');
        // One unit in a User mode: how far the selection is from it shows.
        final one = [...mixed, unit(7, mode: OperatingMode.user1)];
        expect(
          maxSubtitle(one),
          'Only when all are in a User mode (1 of 7 are)',
        );
      },
    );

    test('lowering it brings a Light output above it down', () {
      final after = setMax(user, 65);
      expect(after.map((u) => u.max), [65, 65]);
      expect(after.map((u) => u.light), [65, 60]);
      expect(after.first.pulledDown, isTrue);
      expect(after.last.pulledDown, isFalse);
    });

    test('- / + shift each ceiling from its own', () {
      expect(shiftMax(user, 5).map((u) => u.max), [90.5, 85.5]);
      expect(shiftMax(user, -10).map((u) => u.max), [89, 84]);
    });

    test('the request carries the lowered Light output only when it moved', () {
      final after = setMax(user, 65);
      expect(maxRequest(after.first).light, 65);
      expect(maxRequest(after.last).light, isNull);
      expect(maxRequest(after.first).commands, ['VXX:LOPI3=+00650']);
    });
  });

  group('limited units', () {
    test('count the units at their ceiling', () {
      final us = [
        unit(1, mode: OperatingMode.user1, light: 85, max: 85),
        unit(2, mode: OperatingMode.user1, light: 70, max: 90),
        unit(3, mode: OperatingMode.user1, light: 88, max: 88),
        unit(4, mode: OperatingMode.user1, light: 90, max: 100),
      ];
      expect(limitedCount(us), 2);
    });

    test('the Light output line says by what, or in which mode', () {
      final byMax = [
        unit(1, mode: OperatingMode.user1, light: 85, max: 85),
        unit(2, mode: OperatingMode.user1, light: 87.5, max: 87.5),
        unit(3, mode: OperatingMode.user1, light: 88, max: 88),
        unit(4, mode: OperatingMode.user1, light: 76, max: 90),
      ];
      expect(
        lightSubtitle(byMax),
        'Limited on 3 projectors by Max light output',
      );
      expect(
        lightSubtitle(units(4, mode: OperatingMode.eco, light: 80)),
        'Limited on 4 projectors (80% in Eco mode)',
      );
      expect(
        lightSubtitle([
          unit(1, mode: OperatingMode.eco, light: 80),
          unit(2, mode: OperatingMode.user1, light: 40, max: 90),
        ]),
        'Saved per mode, limited on 1 projector',
      );
    });

    test('and says so for mixed modes, and for plain values', () {
      expect(
        lightSubtitle([unit(1, light: 70), unit(2, mode: OperatingMode.eco)]),
        "Saved in each projector's current mode",
      );
      expect(lightSubtitle(units(3)), 'Sent when you release the slider');
      expect(
        lightSubtitle([unit(1, light: 62), unit(2, light: 78)]),
        'Slider sets one value, - / + shift each',
      );
    });

    test('the track shows one ceiling only when all share it', () {
      expect(sharedCap(units(3, mode: OperatingMode.eco)), 80);
      expect(
        sharedCap([
          unit(1, mode: OperatingMode.user1, max: 85),
          unit(2, mode: OperatingMode.user1, max: 90),
        ]),
        isNull,
      );
      expect(sharedCap([unit(1), unit(2, mode: OperatingMode.eco)]), isNull);
    });
  });

  group('the Projectors summary', () {
    test('says what is the same, or how many differ', () {
      expect(
        projectorsSubtitle(units(12, light: 85)),
        'All 12 in Normal at 85.0%',
      );
      expect(
        projectorsSubtitle([
          for (var i = 1; i <= 10; i++) unit(i, light: 60.0 + i),
          BrightnessUnit(
            id: 'n11',
            ip: '192.168.0.11',
            model: 'RZ34K',
            skip: SkipReason.offline,
          ),
          BrightnessUnit(
            id: 'n12',
            ip: '192.168.0.12',
            model: 'RZ34K',
            skip: SkipReason.offline,
          ),
        ]),
        '10 different values, 2 skipped',
      );
      expect(
        projectorsSubtitle([
          for (var i = 1; i <= 8; i++) unit(i, light: 60.0 + i),
          for (var i = 9; i <= 12; i++)
            unit(i, mode: OperatingMode.user1, light: 80.0 + i),
        ]),
        '2 modes, 12 different values',
      );
    });

    test('says how many failed, and that they come first', () {
      final us = [
        unit(1),
        requestFailed(unit(2), lightRequest(unit(2)), UnitResult.noReply),
        requestFailed(unit(3), lightRequest(unit(3)), UnitResult.refused),
      ];
      expect(projectorsSubtitle(us), '2 failed, listed first');
    });
  });

  group('the list', () {
    test(
      'failed first, then limited, then the rest by address, skipped last',
      () {
        final skipped = BrightnessUnit(
          id: 'n1',
          ip: '192.168.0.1',
          model: 'RZ34K',
          skip: SkipReason.offline,
        );
        final failed = requestFailed(
          unit(12),
          lightRequest(unit(12)),
          UnitResult.noReply,
        );
        final limited = unit(9, mode: OperatingMode.eco, light: 80);
        final ok = [unit(3), unit(10), unit(4)];
        final order = listOrder([skipped, ...ok, limited, failed]);
        expect(order.map((u) => u.ip), [
          '192.168.0.12',
          '192.168.0.9',
          '192.168.0.3',
          '192.168.0.4',
          '192.168.0.10',
          '192.168.0.1',
        ]);
      },
    );

    test('a row says what happened to it', () {
      expect(rowResult(unit(1)).text, '');
      expect(
        rowResult(unit(1, mode: OperatingMode.eco, light: 80)).text,
        'Limited to 80%',
      );
      expect(rowResult(unit(1).copyWith(result: UnitResult.sent)).text, 'Sent');
      expect(
        rowResult(unit(1).copyWith(result: UnitResult.noReply)).text,
        'Failed, no reply',
      );
      expect(
        rowResult(unit(1).copyWith(result: UnitResult.refused)).text,
        'Failed, refused',
      );
      expect(
        rowResult(
          BrightnessUnit(
            id: 'n1',
            ip: '192.168.0.1',
            model: 'RZ34K',
            skip: SkipReason.standby,
          ),
        ).text,
        'Skipped (in standby)',
      );
    });
  });

  group('the footer lines', () {
    test('progress and outcome', () {
      expect(readingText(8, 10), 'Reading current values, 8 of 10 projectors');
      expect(readSummaryText(10, 1), 'Read 9 of 10, 1 failed');
      expect(
        runSummaryText(total: 12, failed: 0, done: 8, running: true),
        'Sending to 12 projectors, 8 done',
      );
      expect(
        runSummaryText(total: 20, failed: 2, done: 20, running: false),
        'Sent to 18 of 20, 2 failed',
      );
      expect(
        runSummaryText(total: 20, failed: 0, done: 20, running: false),
        'Sent to 20 projectors',
      );
      expect(
        runSummaryText(total: 1, failed: 0, done: 1, running: false),
        'Sent to 1 projector',
      );
    });

    test('UI-R-136: nothing to send says why, never "sent right away"', () {
      BrightnessUnit skipped(int n, SkipReason why) => BrightnessUnit(
        id: 'n$n',
        ip: '192.168.0.$n',
        model: 'RZ34K',
        skip: why,
      );
      expect(
        nothingToSendText([
          skipped(1, SkipReason.offline),
          skipped(2, SkipReason.standby),
        ]),
        'Nothing to send, all are offline or in standby',
      );
      expect(
        nothingToSendText([skipped(1, SkipReason.offline)]),
        'Nothing to send, all are offline',
      );
      expect(
        nothingToSendText([
          skipped(1, SkipReason.standby),
          skipped(2, SkipReason.standby),
        ]),
        'Nothing to send, all are in standby',
      );
    });

    test('a reply is a success, a refusal or no answer', () {
      expect(classifyWriteReply('LOPI2=+00500'), UnitResult.sent);
      expect(classifyWriteReply(''), UnitResult.sent);
      expect(classifyWriteReply('ER402'), UnitResult.refused);
      expect(classifyWriteReply('ERR3'), UnitResult.refused);
      expect(classifyWriteReply(null), UnitResult.noReply);
    });
  });

  group('requests', () {
    test('a light request is one LOPI2 write of the unit\'s own value', () {
      final r = lightRequest(unit(1, light: 62.5));
      expect(r.commands, ['VXX:LOPI2=+00625']);
      expect(r.description, 'Light output 62.5%');
    });

    test('a mode request writes OPEI1 and asks for the levels to be read', () {
      final u = setMode([unit(1)], OperatingMode.user3).single;
      final r = modeRequest(u);
      expect(r.commands, ['VXX:OPEI1=+00103']);
      expect(r.rereadLevels, isTrue);
      expect(r.max, isNull, reason: 'a User mode has its own Max');
      expect(
        modeRequest(setMode([unit(1)], OperatingMode.quiet).single).max,
        80,
      );
    });

    test('requestsFor builds one per active unit in the ids', () {
      final us = units(4);
      final rs = requestsFor(us, {'n2', 'n4', 'n9'}, lightRequest);
      expect(rs.map((r) => r.id), ['n2', 'n4']);
    });

    test('a failed request puts the value back that the projector holds', () {
      final u = shiftLight([unit(1, light: 70)], 5).single;
      final r = lightRequest(u);
      expect(u.light, 70.5);
      final failed = requestFailed(u, r, UnitResult.noReply);
      expect(failed.light, 70);
      expect(failed.result, UnitResult.noReply);
      expect(failed.failed, isTrue);
    });

    test('a newer press is kept when an older request fails', () {
      final first = shiftLight([unit(1, light: 70)], 5).single;
      final older = lightRequest(first);
      final newer = shiftLight([first], 1).single;
      final failed = requestFailed(newer, older, UnitResult.noReply);
      expect(failed.light, 70.6);
    });

    test('success makes the values the confirmed ones', () {
      final u = shiftLight([unit(1, light: 70)], 5).single;
      final done = requestSucceeded(u, lightRequest(u));
      expect(done.confirmedLight, 70.5);
      expect(done.result, UnitResult.sent);
    });

    test('Retry failed sends the same value, a shift is not applied twice', () {
      final u = shiftLight([unit(1, light: 70)], 5).single;
      final asked = lightRequest(u);
      final failed = requestFailed(u, asked, UnitResult.refused);
      expect(retryWriteIds([failed, unit(2)]), ['n1']);
      final again = requestRepeated(failed, asked);
      expect(again.light, 70.5);
      expect(again.result, UnitResult.none);
      expect(lightRequest(again).commands, asked.commands);
    });

    test('a read that failed is retried as a read, not as a write', () {
      final read = BrightnessUnit(
        id: 'n1',
        ip: '192.168.0.1',
        model: 'RZ34K',
      ).withReadFailed();
      expect(retryReadIds([read, unit(2)]), ['n1']);
      expect(retryWriteIds([read, unit(2)]), isEmpty);
      expect(read.failed, isTrue);
    });

    test('a failed mode request goes back to the mode and Max held', () {
      final u = setMode([unit(1)], OperatingMode.eco).single;
      expect(u.max, 80);
      final failed = requestFailed(u, modeRequest(u), UnitResult.noReply);
      expect(failed.mode, OperatingMode.normal);
      expect(failed.max, 100);
    });

    test('the log text names the value asked and why it did not go', () {
      final r = lightRequest(unit(1, light: 70));
      expect(
        failureLogText(r, UnitResult.noReply),
        'Brightness Control: Light output 70.0% not sent: no reply',
      );
      expect(
        modeRequest(setMode([unit(1)], OperatingMode.user1).single).description,
        'Operating mode User 1',
      );
    });
  });

  group('after a mode pick (QA-124, QA-125)', () {
    test('a unit waits for its levels: no press is applied to it', () {
      final picked = setMode(units(2, light: 70), OperatingMode.eco);
      expect(picked.every((u) => u.awaiting && u.active && !u.ready), isTrue);
      expect(setLight(picked, 90).map((u) => u.light), [70, 70]);
      expect(shiftLight(picked, 5).map((u) => u.light), [70, 70]);
      expect(setMax(picked, 50).map((u) => u.max), [80, 80]);
      expect(
        requestsFor(picked, {'n1', 'n2'}, lightRequest),
        isEmpty,
        reason: 'no request from the old mode\'s level',
      );
      expect(
        requestsFor(picked, {'n1'}, modeRequest, awaiting: true),
        hasLength(1),
      );
    });

    test('the levels read end the wait and are what the unit holds', () {
      final u = setMode([
        unit(1, light: 70),
      ], OperatingMode.eco).single.withLevels(light: 50, max: 80);
      expect(u.awaiting, isFalse);
      expect(u.light, 50);
      expect(u.confirmedLight, 50);
      expect(u.ready, isTrue);
    });

    test('presses made while waiting are applied to the levels read', () {
      final press = DeferredPress()
        ..stepLight(-1)
        ..stepLight(-2);
      final u = unit(1, light: 50);
      expect(applyDeferred(u, press).light, 49.7);
      press.setLightTo(60);
      expect(press.lightSteps, 0, reason: 'the slider replaces the steps');
      expect(applyDeferred(u, press).light, 60);
      press.stepLight(5);
      expect(applyDeferred(u, press).light, 60.5);
    });

    test('a slider value is held at the new mode\'s ceiling', () {
      final press = DeferredPress()..setLightTo(95);
      final eco = unit(1, mode: OperatingMode.eco, light: 50);
      expect(applyDeferred(eco, press).light, 80);
    });

    test('Max is applied before Light output, and pulls it down', () {
      final press = DeferredPress()
        ..setMaxTo(60)
        ..stepLight(1);
      final u = unit(1, mode: OperatingMode.user1, light: 70, max: 90);
      final after = applyDeferred(u, press);
      expect(after.max, 60);
      expect(after.light, 60, reason: '70 pulled to 60, +0.1 held at 60');
      expect(press.touchesMax && press.touchesLight, isTrue);
      expect(DeferredPress().isEmpty, isTrue);
    });

    test('a failed mode write ends the wait, the mode and Max go back', () {
      final u = setMode([unit(1)], OperatingMode.eco).single;
      final failed = requestFailed(u, modeRequest(u), UnitResult.noReply);
      expect(failed.awaiting, isFalse);
      expect(failed.mode, OperatingMode.normal);
    });

    test('a read that fails after the switch takes the unit out', () {
      final u = setMode([unit(1)], OperatingMode.eco).single;
      final failed = u.withReadFailed();
      expect(failed.awaiting, isFalse);
      expect(failed.active, isFalse);
      expect(setLight([failed], 90).single.light, 50);
      expect(retryReadIds([failed]), ['n1']);
    });

    test('the summary has nobody to set once every unit is out', () {
      final out = [
        BrightnessUnit(
          id: 'n1',
          ip: '192.168.0.1',
          model: 'RZ34K',
          skip: SkipReason.standby,
        ),
      ];
      expect(modeHeading(out), 'No projector can be set');
      expect(modeHeading(units(2)), 'User modes unlock Max light output');
    });
  });

  group('Max first (QA-126)', () {
    final u = unit(1, mode: OperatingMode.user1, light: 80, max: 80);

    test('one request holds both, Max command first', () {
      final raised = shiftMax(shiftLight([u], 0), 5).single;
      final lighter = shiftLight([raised], 5).single;
      final r = levelsRequest(lighter, light: true, max: true);
      expect(r.commands, ['VXX:LOPI3=+00805', 'VXX:LOPI2=+00805']);
      expect(r.max, 80.5);
      expect(r.light, 80.5);
      expect(r.description, 'Max light output 80.5%, Light output 80.5%');
    });

    test('a Light output a lowered Max has pulled down needs no LOPI2', () {
      final lowered = setMax([u], 60).single;
      final r = levelsRequest(lowered, light: true, max: true);
      expect(r.commands, ['VXX:LOPI3=+00600']);
      expect(r.light, 60);
    });

    test('the single requests are the same with one flag', () {
      expect(lightRequest(u).commands, ['VXX:LOPI2=+00800']);
      expect(maxRequest(u).commands, ['VXX:LOPI3=+00800']);
    });
  });

  group('failures keep their reason (QA-129)', () {
    test('ERRA is the login turned down, other codes are refusals', () {
      expect(classifyWriteReply('ERRA'), UnitResult.wrongLogin);
      expect(classifyWriteReply('ERR3'), UnitResult.refused);
      expect(failureCodeOf('ERR3'), 'ERR3');
      expect(failureCodeOf('ERRA'), isNull);
      expect(failureCodeOf('LOPI2=+00500'), isNull);
      expect(failureCodeOf(null), isNull);
    });

    test('a wrong login is a failure that Retry failed does not offer', () {
      final read = BrightnessUnit(
        id: 'n1',
        ip: '192.168.0.1',
        model: 'RZ34K',
      ).withReadFailed(why: UnitResult.wrongLogin);
      final written = requestFailed(
        unit(2),
        lightRequest(unit(2)),
        UnitResult.wrongLogin,
      );
      expect(read.failed && written.failed, isTrue);
      expect(retryReadIds([read]), isEmpty);
      expect(retryWriteIds([written]), isEmpty);
      expect(retryCount([read, written, unit(3)]), 0);
      expect(rowResult(read).text, 'Wrong login');
      expect(rowResult(read).tone, RowTone.failed);
    });

    test('the log words and the tooltip words', () {
      expect(failureWords(UnitResult.refused, code: 'ERR3'), 'busy (ERR3)');
      expect(
        failureWords(UnitResult.refused, code: 'ER402'),
        'value out of range (ER402)',
      );
      expect(
        failureWords(UnitResult.refused, code: 'ERR4'),
        'not available now (ERR4)',
      );
      expect(failureWords(UnitResult.wrongLogin), 'wrong login');
      expect(
        failureWords(UnitResult.noReply, error: 'StateError'),
        'no reply (StateError)',
      );
      expect(
        failureLogText(
          lightRequest(unit(1, light: 54)),
          UnitResult.refused,
          code: 'ERR3',
        ),
        'Brightness Control: Light output 54.0% not sent: busy (ERR3)',
      );
      // QA-134: no parentheses inside parentheses, and ER402 in words.
      expect(
        failureLogText(
          lightRequest(unit(1, light: 54)),
          UnitResult.refused,
          code: 'ER402',
        ),
        'Brightness Control: Light output 54.0% not sent: '
        'value out of range (ER402)',
      );
      expect(
        failureLogText(
          lightRequest(unit(1, light: 54)),
          UnitResult.noReply,
          error: 'StateError',
        ),
        'Brightness Control: Light output 54.0% not sent: '
        'no reply (StateError)',
      );
      expect(
        failureLogText(lightRequest(unit(1, light: 54)), UnitResult.wrongLogin),
        'Brightness Control: Light output 54.0% not sent: wrong login',
      );
      expect(
        readFailureLogText(UnitResult.refused, code: 'ERR4'),
        'Brightness Control: current values not read: '
        'not available now (ERR4)',
      );
      expect(
        failureTooltip(UnitResult.refused, code: 'ERR3'),
        'The projector refused the value: busy',
      );
      expect(
        failureTooltip(UnitResult.refused, code: 'ER402'),
        "The value is out of range for the projector's current mode or limit",
      );
      expect(failureTooltip(UnitResult.noReply), contains('did not answer'));
      expect(failureTooltip(UnitResult.wrongLogin), contains('login'));
    });

    test('the code stays with the failed unit, a success clears it', () {
      final r = lightRequest(unit(1));
      final failed = requestFailed(
        unit(1),
        r,
        UnitResult.refused,
        code: 'ERR3',
      );
      expect(failed.failureCode, 'ERR3');
      expect(requestSucceeded(failed, r).failureCode, isNull);
      expect(requestRepeated(failed, r).failureCode, isNull);
    });
  });
}
