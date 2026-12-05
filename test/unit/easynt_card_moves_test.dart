import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/features/workspace/domain/easynt_card_moves.dart';
import 'package:projector_grid/features/workspace/domain/easynt_device.dart';

import '../helpers/easynt_fake_device.dart';

String _mac(int i) => 'B8208E0000${i.toString().padLeft(2, '0')}';

EasyntDevice _found(int i, String ip) => easyntFakeDevice(mac: _mac(i), ip: ip);

EasyntCardUnit _unit(int i, String from, String? to) =>
    EasyntCardUnit(mac: _mac(i), oldIp: from, newIp: to);

EasyntCardRef _card(String id, String? ip) => EasyntCardRef(id, ip);

List<EasyntUnitCards> _plan(
  List<EasyntCardUnit> units,
  List<EasyntCardRef> cards, {
  List<EasyntDevice>? found,
}) => planEasyntCardMoves(
  units: units,
  foundUnits:
      found ??
      [
        for (final u in units)
          if (u.oldIp != null) easyntFakeDevice(mac: u.mac, ip: u.oldIp),
      ],
  cards: cards,
);

EasyntCardDecision _resolve(
  List<EasyntUnitCards> plans,
  Set<int> confirmed,
  List<EasyntCardRef> cards,
) => resolveEasyntCardMoves(plans: plans, confirmed: confirmed, cards: cards);

void main() {
  group('planEasyntCardMoves', () {
    test('a unit\'s cards are the cards at its old address, by id', () {
      final plans = _plan(
        [_unit(1, '192.168.0.10', '192.168.0.11')],
        [
          _card('a', '192.168.0.10'),
          _card('b', '192.168.0.10'),
          _card('c', '192.168.0.99'),
        ],
      );
      expect(plans, hasLength(1));
      expect(plans.single.cardIds, ['a', 'b']);
      expect(plans.single.unit, 0);
      expect(plans.single.shared, isFalse);
    });

    test('a unit that keeps its address, has no address, or has no card has '
        'no plan', () {
      expect(
        _plan(
          [
            _unit(1, '192.168.0.10', '192.168.0.10'),
            _unit(2, '192.168.0.11', null),
            _unit(3, '192.168.0.12', '192.168.0.22'),
          ],
          [_card('a', '192.168.0.10'), _card('b', '192.168.0.11')],
        ),
        isEmpty,
      );
    });

    test('an old address that another found unit has too is shared', () {
      final plans = _plan(
        [
          _unit(1, '192.168.0.8', '192.168.0.121'),
          _unit(2, '192.168.0.8', '192.168.0.122'),
        ],
        [_card('a', '192.168.0.8')],
      );
      expect(plans.map((p) => p.shared), [true, true]);
      expect(plans.map((p) => p.cardIds), [
        ['a'],
        ['a'],
      ]);
    });

    test('a found unit that is not selected makes the address shared, and '
        'the MAC is compared in any case', () {
      final found = [
        easyntFakeDevice(mac: _mac(1).toLowerCase(), ip: '192.168.0.8'),
        _found(30, '192.168.0.8'),
      ];
      final shared = _plan(
        [_unit(1, '192.168.0.8', '192.168.0.121')],
        [_card('a', '192.168.0.8')],
        found: found,
      );
      expect(shared.single.shared, isTrue);
      // The unit itself in the list is not "another unit".
      final alone = _plan(
        [_unit(1, '192.168.0.8', '192.168.0.121')],
        [_card('a', '192.168.0.8')],
        found: [found.first],
      );
      expect(alone.single.shared, isFalse);
    });
  });

  group('resolveEasyntCardMoves', () {
    // A on .10 gets .11, B on .11 gets .12 (the chain of QA-108).
    final chainUnits = [
      _unit(1, '192.168.0.10', '192.168.0.11'),
      _unit(2, '192.168.0.11', '192.168.0.12'),
    ];

    test('QA-108 a chain: only A has a card, A confirmed: the card goes to '
        'A\'s new address and no further', () {
      final cards = [_card('a', '192.168.0.10')];
      final d = _resolve(_plan(chainUnits, cards), {0, 1}, cards);
      expect(d.moves, {'a': '192.168.0.11'});
      expect(d.outcomes.map((o) => o.moved), [true]);
    });

    test('QA-109 a chain with both cards moves both, whatever order the '
        'units were confirmed in', () {
      final cards = [_card('a', '192.168.0.10'), _card('b', '192.168.0.11')];
      final plans = _plan(chainUnits, cards);
      // The answer is a function of the set, not of the order.
      expect(_resolve(plans, {0, 1}, cards).moves, {
        'a': '192.168.0.11',
        'b': '192.168.0.12',
      });
      expect(_resolve(plans, {1, 0}, cards).moves, {
        'a': '192.168.0.11',
        'b': '192.168.0.12',
      });
    });

    test('QA-109 a chain where B was not seen: B\'s card holds A\'s new '
        'address, so A\'s card stays', () {
      final cards = [_card('a', '192.168.0.10'), _card('b', '192.168.0.11')];
      final d = _resolve(_plan(chainUnits, cards), {0}, cards);
      expect(d.moves, isEmpty);
      expect(d.outcomes.single.stay, EasyntCardStay.taken);
      // B alone: its new address is free.
      final e = _resolve(_plan(chainUnits, cards), {1}, cards);
      expect(e.moves, {'b': '192.168.0.12'});
    });

    test('QA-109 a swap: each card follows its own unit', () {
      final units = [
        _unit(2, '192.168.0.11', '192.168.0.10'),
        _unit(1, '192.168.0.10', '192.168.0.11'),
      ];
      final cards = [_card('a', '192.168.0.10'), _card('b', '192.168.0.11')];
      final d = _resolve(_plan(units, cards), {0, 1}, cards);
      expect(d.moves, {'a': '192.168.0.11', 'b': '192.168.0.10'});
    });

    test('QA-109 a shift by one over 45 units moves every card', () {
      final units = [
        for (var i = 1; i <= 45; i++)
          _unit(i, '192.168.0.${100 + i}', '192.168.0.${101 + i}'),
      ];
      final cards = [
        for (var i = 1; i <= 45; i++) _card('c$i', '192.168.0.${100 + i}'),
      ];
      final d = _resolve(_plan(units, cards), {
        for (var i = 0; i < 45; i++) i,
      }, cards);
      expect(d.moves.length, 45);
      expect(d.moves['c1'], '192.168.0.102');
      expect(d.moves['c45'], '192.168.0.146');
      expect(d.outcomes.every((o) => o.moved), isTrue);
    });

    test('QA-109 a shift where the last unit is not seen holds back every '
        'card in front of it', () {
      final units = [
        for (var i = 1; i <= 45; i++)
          _unit(i, '192.168.0.${100 + i}', '192.168.0.${101 + i}'),
      ];
      final cards = [
        for (var i = 1; i <= 45; i++) _card('c$i', '192.168.0.${100 + i}'),
      ];
      final d = _resolve(_plan(units, cards), {
        for (var i = 0; i < 44; i++) i,
      }, cards);
      expect(d.moves, isEmpty);
      expect(d.outcomes, hasLength(44));
      expect(d.outcomes.every((o) => o.stay == EasyntCardStay.taken), isTrue);
    });

    test('QA-108 the six units that shared .8 keep the one card', () {
      final units = [
        for (var i = 1; i <= 6; i++)
          _unit(i, '192.168.0.8', '192.168.0.${120 + i}'),
      ];
      final cards = [_card('a', '192.168.0.8')];
      final plans = _plan(units, cards);
      final d = _resolve(plans, {0, 1, 2, 3, 4, 5}, cards);
      expect(d.moves, isEmpty);
      expect(
        d.outcomes.map((o) => o.stay),
        everyElement(EasyntCardStay.shared),
      );
      // And a card that stays on .8 is a reason for another unit's card not
      // to move there.
      final other = _unit(7, '192.168.0.107', '192.168.0.8');
      final cards2 = [...cards, _card('b', '192.168.0.107')];
      final d2 = _resolve(_plan([...units, other], cards2), {0, 6}, cards2);
      expect(d2.moves, isEmpty);
      expect(d2.outcomes.last.stay, EasyntCardStay.taken);
    });

    test('QA-108 a card already at the new address that is not moving '
        'keeps the unit\'s card where it is', () {
      final units = [_unit(1, '192.168.0.50', '192.168.0.51')];
      final cards = [_card('a', '192.168.0.50'), _card('x', '192.168.0.51')];
      final d = _resolve(_plan(units, cards), {0}, cards);
      expect(d.moves, isEmpty);
      expect(d.outcomes.single.stay, EasyntCardStay.taken);
    });

    test('a stayed card frees nothing: a card that waited on it is held '
        'back too', () {
      // A .10 to .11, B .11 to .12, C .12 to .13 with a foreign card on .13:
      // C's card stays, so B's cannot take .12, so A's cannot take .11.
      final units = [
        _unit(1, '192.168.0.10', '192.168.0.11'),
        _unit(2, '192.168.0.11', '192.168.0.12'),
        _unit(3, '192.168.0.12', '192.168.0.13'),
      ];
      final cards = [
        _card('a', '192.168.0.10'),
        _card('b', '192.168.0.11'),
        _card('c', '192.168.0.12'),
        _card('x', '192.168.0.13'),
      ];
      final d = _resolve(_plan(units, cards), {0, 1, 2}, cards);
      expect(d.moves, isEmpty);
      expect(d.outcomes.map((o) => o.stay), everyElement(EasyntCardStay.taken));
    });

    test('QA-108 a retry run: the cards that already moved are left, and a '
        'unit confirmed later is judged from the project as it was', () {
      final cards0 = [_card('a', '192.168.0.10')];
      final plans = _plan(chainUnits, cards0);
      // Run 1 confirmed A only: A's card goes to .11.
      final run1 = _resolve(plans, {0}, cards0);
      expect(run1.moves, {'a': '192.168.0.11'});
      // Run 2 confirmed B: no card was at .11 when the run began, so the
      // card now at .11 (A's) is not B's.
      final cards1 = [_card('a', '192.168.0.11')];
      final run2 = _resolve(plans, {0, 1}, cards1);
      expect(run2.moves, isEmpty);
      expect(run2.outcomes, isEmpty);
    });

    test('QA-108 a retry run decides again the cards that were held back for '
        'room', () {
      final cards = [_card('a', '192.168.0.10'), _card('b', '192.168.0.11')];
      final plans = _plan(chainUnits, cards);
      expect(_resolve(plans, {0}, cards).moves, isEmpty);
      // B was confirmed by the retry: now both go.
      expect(_resolve(plans, {0, 1}, cards).moves, {
        'a': '192.168.0.11',
        'b': '192.168.0.12',
      });
    });

    test('a card that was deleted since the plan is left out', () {
      final cards = [_card('a', '192.168.0.10'), _card('b', '192.168.0.10')];
      final plans = _plan(chainUnits, cards);
      final d = _resolve(plans, {0}, [_card('b', '192.168.0.10')]);
      expect(d.moves, {'b': '192.168.0.11'});
      expect(d.outcomes.single.cardIds, ['b']);
      expect(_resolve(plans, {0}, const []).outcomes, isEmpty);
    });

    test('two units handed one address do not both take their card there', () {
      final units = [
        _unit(1, '192.168.0.10', '192.168.0.20'),
        _unit(2, '192.168.0.11', '192.168.0.20'),
      ];
      final cards = [_card('a', '192.168.0.10'), _card('b', '192.168.0.11')];
      final d = _resolve(_plan(units, cards), {0, 1}, cards);
      expect(d.moves, isEmpty);
    });

    test('a unit that was not confirmed moves nothing and has no outcome', () {
      final cards = [_card('a', '192.168.0.10')];
      final d = _resolve(_plan(chainUnits, cards), const {}, cards);
      expect(d.moves, isEmpty);
      expect(d.outcomes, isEmpty);
    });

    test('several cards at one address all follow the unit', () {
      final cards = [_card('a', '192.168.0.10'), _card('b', '192.168.0.10')];
      final d = _resolve(_plan(chainUnits, cards), {0}, cards);
      expect(d.moves, {'a': '192.168.0.11', 'b': '192.168.0.11'});
      expect(d.outcomes.single.cardIds, ['a', 'b']);
    });
  });

  group('the reasons', () {
    test('the kind text has no address, the reason has the single '
        'dialog\'s words', () {
      expect(
        easyntCardStayKindText(EasyntCardStay.shared),
        'several projectors used the old address',
      );
      expect(
        easyntCardStayKindText(EasyntCardStay.taken),
        'the new address is already in the project',
      );
      expect(
        easyntCardStayReason(
          EasyntCardStay.shared,
          oldIp: '192.168.0.8',
          newIp: '192.168.0.121',
        ),
        'several projectors used 192.168.0.8',
      );
      expect(
        easyntCardStayReason(
          EasyntCardStay.taken,
          oldIp: '192.168.0.8',
          newIp: '192.168.0.121',
        ),
        '192.168.0.121 is already in the project',
      );
    });
  });
}
