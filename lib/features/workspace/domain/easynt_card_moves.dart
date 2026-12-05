/// Which project cards follow the units of a bulk run to their new addresses.
///
/// A run can hand units each other's addresses (a chain, a swap, a shift by
/// one), so a card cannot be judged one unit at a time from the project as it
/// is at that moment: a card moved a moment ago would then be taken for the
/// next unit's. The run is planned once, before anything moves, from the cards
/// of the project as it was (by id), and decided once at the end of each run
/// as one permutation: a card follows its unit unless another card that stays
/// where it is already has the new address.
///
/// Pure functions: the dialog reads the project and applies the answer.
library;

import 'easynt_device.dart';
import 'easynt_network_rules.dart';

/// A project card as the rules see it: its id and the address it polls.
class EasyntCardRef {
  const EasyntCardRef(this.id, this.ip);

  final String id;
  final String? ip;
}

/// One selected unit and the address it is asked to move to; [newIp] is null
/// (or equal to [oldIp]) when its address stays.
class EasyntCardUnit {
  const EasyntCardUnit({
    required this.mac,
    required this.oldIp,
    required this.newIp,
  });

  final String mac;
  final String? oldIp;
  final String? newIp;

  bool get moves => oldIp != null && newIp != null && oldIp != newIp;
}

/// The cards that belong to one unit that moves, fixed at the start of the
/// run: the cards at its old address when no other found unit had that
/// address too (which of them such a card meant is not known).
class EasyntUnitCards {
  const EasyntUnitCards({
    required this.unit,
    required this.oldIp,
    required this.newIp,
    required this.cardIds,
    required this.shared,
  });

  /// The unit's index in the list [planEasyntCardMoves] was given.
  final int unit;
  final String oldIp;
  final String newIp;

  /// The cards at [oldIp] when the run started.
  final List<String> cardIds;

  /// Another found unit had [oldIp] too: the cards stay.
  final bool shared;
}

/// Plans the run: for each unit that moves and has a card at its old address,
/// its cards. [foundUnits] is what the scan found before the run (units are
/// told apart by MAC) and [cards] the project as it is at the start.
List<EasyntUnitCards> planEasyntCardMoves({
  required List<EasyntCardUnit> units,
  required List<EasyntDevice> foundUnits,
  required List<EasyntCardRef> cards,
}) {
  final plans = <EasyntUnitCards>[];
  for (var i = 0; i < units.length; i++) {
    final unit = units[i];
    if (!unit.moves) continue;
    final ids = [
      for (final c in cards)
        if (c.ip == unit.oldIp) c.id,
    ];
    if (ids.isEmpty) continue;
    final mac = unit.mac.toUpperCase();
    final shared = foundUnits.any(
      (u) => u.ipAddress == unit.oldIp && u.mac.toUpperCase() != mac,
    );
    plans.add(
      EasyntUnitCards(
        unit: i,
        oldIp: unit.oldIp!,
        newIp: unit.newIp!,
        cardIds: ids,
        shared: shared,
      ),
    );
  }
  return plans;
}

/// Why the cards of a unit that was seen at its new address stayed.
enum EasyntCardStay {
  /// Another found unit had the old address too.
  shared,

  /// Another card that stays where it is already has the new address: two
  /// cards would poll one projector.
  taken,
}

/// The reason for [stay] with no address, for the result's card line, which
/// counts cards per reason (the addresses are in the tooltip and the log).
String easyntCardStayKindText(EasyntCardStay stay) => switch (stay) {
  EasyntCardStay.shared => 'several projectors used the old address',
  EasyntCardStay.taken => 'the new address is already in the project',
};

/// The reason for [stay] as the single dialog words it, with the address:
/// what the event log and the tooltip say per unit.
String easyntCardStayReason(
  EasyntCardStay stay, {
  required String oldIp,
  required String newIp,
}) => easyntCardNotMovedReason(
  switch (stay) {
    EasyntCardStay.shared => EasyntCardMove.shared,
    EasyntCardStay.taken => EasyntCardMove.taken,
  },
  oldIp: oldIp,
  newIp: newIp,
)!;

/// What became of one unit's cards.
class EasyntCardOutcome {
  const EasyntCardOutcome({
    required this.unit,
    required this.oldIp,
    required this.newIp,
    required this.cardIds,
    this.stay,
  });

  final int unit;
  final String oldIp;
  final String newIp;
  final List<String> cardIds;

  /// Null when the cards followed the unit.
  final EasyntCardStay? stay;

  bool get moved => stay == null;
}

/// The decision of one run's end.
class EasyntCardDecision {
  const EasyntCardDecision({required this.moves, required this.outcomes});

  /// The new address of each card that moves, by card id: what the workspace
  /// is asked to apply in one call.
  final Map<String, String> moves;

  /// One entry per decided unit that has cards, in the units' order.
  final List<EasyntCardOutcome> outcomes;
}

/// Decides the cards of the units in [confirmed] (indices into the list
/// [planEasyntCardMoves] was given): those that were seen at their new
/// address. [cards] is the project now: a card that is no longer where the
/// plan found it (it moved in an earlier run, or was edited) is left alone.
///
/// The cards of the confirmed units move together. A new address counts as
/// taken only by a card that does not move itself, so a chain, a swap and a
/// shift by one all go through; a card whose move is refused keeps its
/// address, which can take away the room another move counted on, so the
/// refusals are settled until nothing changes. Whatever the order the units
/// were confirmed in, the answer is the same.
EasyntCardDecision resolveEasyntCardMoves({
  required List<EasyntUnitCards> plans,
  required Set<int> confirmed,
  required List<EasyntCardRef> cards,
}) {
  final at = {for (final c in cards) c.id: c.ip};
  List<String> live(EasyntUnitCards p) => [
    for (final id in p.cardIds)
      if (at[id] == p.oldIp) id,
  ];
  final decided = [
    for (final p in plans)
      if (confirmed.contains(p.unit) && live(p).isNotEmpty) p,
  ];
  final stays = <int, EasyntCardStay>{
    for (final p in decided)
      if (p.shared) p.unit: EasyntCardStay.shared,
  };
  var moving = [
    for (final p in decided)
      if (!p.shared) p,
  ];
  while (true) {
    final movingIds = {for (final p in moving) ...live(p)};
    final perAddress = <String, int>{};
    for (final p in moving) {
      perAddress[p.newIp] = (perAddress[p.newIp] ?? 0) + 1;
    }
    final blocked = [
      for (final p in moving)
        if (perAddress[p.newIp]! > 1 ||
            at.entries.any(
              (e) => e.value == p.newIp && !movingIds.contains(e.key),
            ))
          p,
    ];
    if (blocked.isEmpty) break;
    for (final p in blocked) {
      stays[p.unit] = EasyntCardStay.taken;
    }
    moving = [
      for (final p in moving)
        if (!blocked.contains(p)) p,
    ];
  }
  return EasyntCardDecision(
    moves: {
      for (final p in moving)
        for (final id in live(p)) id: p.newIp,
    },
    outcomes: [
      for (final p in decided)
        EasyntCardOutcome(
          unit: p.unit,
          oldIp: p.oldIp,
          newIp: p.newIp,
          cardIds: live(p),
          stay: stays[p.unit],
        ),
    ],
  );
}
