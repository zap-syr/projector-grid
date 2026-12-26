import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/features/workspace/domain/edge_blend_pair.dart';
import 'package:projector_grid/features/workspace/domain/projector_node.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/projector_settings_client.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/edge_blending/black_level_state.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/edge_blending/edge_blend_link.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/edge_blending/edge_blend_side.dart';

import '../helpers/fake_protocol_service.dart';

const _a = ProjectorNode(
  id: 'a',
  name: 'P1',
  ipAddress: '10.0.0.1',
  x: 0,
  y: 0,
);
const _b = ProjectorNode(
  id: 'b',
  name: 'P2',
  ipAddress: '10.0.0.2',
  x: 200,
  y: 0,
);

/// Holds what starts with a key of [gates], by projector.
class _Fake extends FakeProtocolService {
  final gates = <(String ip, String start), Completer<void>>{};

  Future<void> _wait(String ip, String cmd) async {
    for (final MapEntry(key: (i, start), value: gate) in gates.entries) {
      if (i == ip && cmd.startsWith(start)) return gate.future;
    }
  }

  @override
  Future<String?> sendRawCommand(
    String ip,
    int port,
    String login,
    String password,
    String cmd,
  ) async {
    await _wait(ip, cmd);
    return super.sendRawCommand(ip, port, login, password, cmd);
  }

  @override
  Future<String?> sendRawCommandPreservingErrorCodes(
    String ip,
    int port,
    String login,
    String password,
    String cmd,
  ) async {
    await _wait(ip, cmd);
    return super.sendRawCommandPreservingErrorCodes(
      ip,
      port,
      login,
      password,
      cmd,
    );
  }
}

/// A Black Level tuple the projector did not report is shown as 0. It is not
/// changed: the try to change it asks for it, and nothing made from the 0 is
/// written. A's right overlapped level is `EBBS3`, B's left one `EBBS2`.
void main() {
  late _Fake fake;
  late List<String> failures;
  late List<EdgeBlendSide> sides;
  late EdgeBlendLink link;

  setUp(() {
    fake = _Fake()
      ..rawResponses.addAll({
        'QVX:EDBI0': 'EDBI0=+00001',
        'QID': 'PT-RZ34KE',
        'QGR': '1',
        'QGL': '1',
        'QJO': '005,005,005,005',
      });
    failures = [];
    sides = [];
  });

  tearDown(() {
    for (final s in sides) {
      s.dispose();
    }
  });

  Future<void> settle() => pumpEventQueue();

  /// Loads both sides; [a] and [b] are what each reports for its facing
  /// level while loading.
  Future<void> loaded({
    String? a,
    String? b = '000,010,010,010',
    Map<String, String> flags = const {},
  }) async {
    fake.rawResponsesByIp[_a.ipAddress] = {'QVX:EBBS3': a, ...flags};
    fake.rawResponsesByIp[_b.ipAddress] = {'QVX:EBBS2': b};
    sides = [
      for (final n in [_a, _b])
        EdgeBlendSide(
          node: n,
          client: ProjectorSettingsClient(
            service: fake,
            node: n,
            onFailure: failures.add,
          ),
        ),
    ];
    for (final s in sides) {
      await s.load();
      await s.loadBlack();
    }
    link = EdgeBlendLink(
      sides: sides,
      arrangement: PairArrangement.sideBySide,
      on: true,
    );
    fake.sentRaw.clear();
  }

  /// A's facing level answers from now on.
  void aHolds(String tuple) =>
      fake.rawResponsesByIp[_a.ipAddress] = {'QVX:EBBS3': tuple};

  List<String> sentTo(ProjectorNode n) => [
    for (final (ip, cmd) in fake.sentRaw)
      if (ip == n.ipAddress) cmd,
  ];

  List<String> writesTo(ProjectorNode n) => [
    for (final cmd in sentTo(n))
      if (cmd.startsWith('V')) cmd,
  ];

  /// What a release of A's right R slider at [v] does.
  void set(int v) {
    link.previewLevel(0, LevelSlot.right, RgbChannel.r, v);
    link.commitLevel(0, LevelSlot.right);
  }

  group('a source level that was not read', () {
    test(
      'is asked for once and changes nothing, on either projector',
      () async {
        await loaded();
        aHolds('000,020,030,040');
        final read = fake.gates[(_a.ipAddress, 'QVX:EBBS3')] =
            Completer<void>();
        set(50);
        set(51);
        link.setInterlocked(0, LevelSlot.right, true);
        expect(sides[0].black![LevelSlot.right].value.r, 0);
        read.complete();
        await settle();

        expect(writesTo(_a), isEmpty);
        expect(writesTo(_b), isEmpty);
        expect(sentTo(_a).where((c) => c == 'QVX:EBBS3'), hasLength(1));
        expect(sides[0].black![LevelSlot.right].value.r, 20);
        expect(sides[0].black![LevelSlot.right].interlocked, isFalse);
        expect(sides[1].black![LevelSlot.left].value.r, 10);
      },
    );

    test('once read, a change goes to both as usual', () async {
      await loaded();
      aHolds('000,020,030,040');
      set(50);
      await settle();
      set(52);
      await settle();

      expect(writesTo(_a), ['VXX:EBBS3=000,052,030,040']);
      expect(writesTo(_b), ['VXX:EBBS2=000,052,030,040']);
    });

    test('a read without a reply reports it and the next try asks', () async {
      await loaded();
      set(50);
      await settle();

      expect(writesTo(_a), isEmpty);
      expect(failures, ['QVX:EBBS3']);

      aHolds('000,020,030,040');
      set(50);
      await settle();
      expect(writesTo(_a), isEmpty);
      expect(sides[0].black![LevelSlot.right].value.r, 20);
    });

    test('the flag that was not read either is asked along', () async {
      await loaded();
      fake.rawResponsesByIp[_a.ipAddress] = {
        'QVX:EBBS3': '020,020,020,020',
        'QVX:EBII6': 'EBII6=+00001',
      };
      link.setInterlocked(0, LevelSlot.right, true);
      await settle();

      expect(writesTo(_a), isEmpty);
      expect(sides[0].black![LevelSlot.right].interlocked, isTrue);
    });

    test('closing while it is asked for sends and shows nothing', () async {
      await loaded();
      aHolds('000,020,030,040');
      final read = fake.gates[(_a.ipAddress, 'QVX:EBBS3')] = Completer<void>();
      set(50);
      final closing = sides;
      sides = [];
      for (final s in closing) {
        s.dispose();
      }
      read.complete();
      await settle();

      expect(writesTo(_a), isEmpty);
      expect(failures, isEmpty);
    });
  });

  group('a partner level that was not read', () {
    test('gets the whole tuple of a read source', () async {
      await loaded(a: '000,020,030,040', b: null);
      set(50);
      await settle();

      expect(writesTo(_b), ['VXX:EBBS2=000,050,030,040']);
    });

    test('gets it also when it equals the 0 that was shown', () async {
      await loaded(a: '000,001,000,000', b: null);
      set(0);
      await settle();

      expect(writesTo(_b), ['VXX:EBBS2=000,000,000,000']);
    });

    test('is known once it took the tuple', () async {
      await loaded(a: '000,020,030,040', b: null);
      set(50);
      await settle();
      fake.sentRaw.clear();
      sides[1].previewLevel(LevelSlot.left, RgbChannel.g, 99);
      sides[1].commitLevel(LevelSlot.left);
      await settle();

      expect(writesTo(_b), ['VXX:EBBS2=000,050,099,040']);
    });

    test('stays unread when the write got no reply', () async {
      await loaded(a: '000,020,030,040', b: null);
      fake.rawResponsesByIp[_b.ipAddress] = {'VXX:EBBS2=000,050,030,040': null};
      set(50);
      await settle();

      expect(sides[1].isLevelUnread(LevelSlot.left), isTrue);
      fake.sentRaw.clear();
      sides[1].previewLevel(LevelSlot.left, RgbChannel.g, 99);
      sides[1].commitLevel(LevelSlot.left);
      await settle();
      expect(writesTo(_b), isEmpty);
    });

    test('a try on it while the tuple is out changes nothing', () async {
      await loaded(a: '000,020,030,040', b: null);
      final out = fake.gates[(_b.ipAddress, 'VXX:EBBS2')] = Completer<void>();
      set(50);
      await settle();
      sides[1].previewLevel(LevelSlot.left, RgbChannel.g, 99);
      sides[1].commitLevel(LevelSlot.left);
      out.complete();
      await settle();

      expect(writesTo(_b), ['VXX:EBBS2=000,050,030,040']);
      expect(sides[1].black![LevelSlot.left].value.g, 30);
      // Nothing left to ask.
      expect(sentTo(_b), isNot(contains('QVX:EBBS2')));
    });

    test('a read queued before the tuple does not undo it', () async {
      await loaded(a: '000,020,030,040', b: null);
      fake.rawResponsesByIp[_b.ipAddress] = {'QVX:EBBS2': '000,007,007,007'};
      final read = fake.gates[(_b.ipAddress, 'QVX:EBBS2')] = Completer<void>();
      sides[1].askLevel(LevelSlot.left);
      await settle();
      set(50);
      read.complete();
      await settle();

      expect(writesTo(_b), ['VXX:EBBS2=000,050,030,040']);
      expect(sides[1].black![LevelSlot.left].value.r, 50);
    });

    test('a cancelled drag sends and keeps nothing', () async {
      await loaded(a: '000,020,030,040', b: null);
      link.previewLevel(0, LevelSlot.right, RgbChannel.r, 50);
      for (final s in sides) {
        s.dropPreview();
      }
      await settle();

      expect(fake.sentRaw, isEmpty);
      expect(sides[1].black![LevelSlot.left].value.r, 0);
    });
  });

  group('linked presses while a write is out', () {
    /// Two presses while A's level is read, then two while the first write
    /// to [held] is out.
    Future<void> pressAround(ProjectorNode held, String write) async {
      aHolds('000,020,030,040');
      final read = fake.gates[(_a.ipAddress, 'QVX:EBBS3')] = Completer<void>();
      set(50);
      set(51);
      await settle();
      read.complete();
      await settle();
      expect(writesTo(_a), isEmpty);
      expect(writesTo(_b), isEmpty);

      final out = fake.gates[(held.ipAddress, write)] = Completer<void>();
      set(52);
      await settle();
      set(53);
      await settle();
      out.complete();
      await settle();
    }

    test('the newest tuple goes out last to both', () async {
      await loaded();
      await pressAround(_a, 'VXX:EBBS3');

      expect(writesTo(_a), [
        'VXX:EBBS3=000,052,030,040',
        'VXX:EBBS3=000,053,030,040',
      ]);
      expect(writesTo(_b), [
        'VXX:EBBS2=000,052,030,040',
        'VXX:EBBS2=000,053,030,040',
      ]);
      expect(sides[1].black![LevelSlot.left].value.r, 53);
    });

    test('also to a partner whose own level was not read', () async {
      await loaded(b: null);
      await pressAround(_b, 'VXX:EBBS2');

      expect(writesTo(_b), [
        'VXX:EBBS2=000,052,030,040',
        'VXX:EBBS2=000,053,030,040',
      ]);
      expect(sides[1].black![LevelSlot.left].value.r, 53);
    });
  });

  group('copy on Link', () {
    test('waits for a source level that was not read', () async {
      await loaded();

      expect(link.copyLevelFrom(0), isFalse);
      await settle();
      expect(fake.sentRaw, isEmpty);
    });

    test('does not copy a flag that was not read', () async {
      await loaded(a: '000,020,030,040', b: null);
      expect(link.copyLevelFrom(0), isTrue);
      await settle();

      expect(writesTo(_b), ['VXX:EBBS2=000,020,030,040']);
    });

    test('writes a read flag onto one that was not read', () async {
      await loaded(a: '000,020,030,040', flags: {'QVX:EBII6': 'EBII6=+00000'});
      expect(link.copyLevelFrom(0), isTrue);
      await settle();

      expect(writesTo(_b), ['VXX:EBII5=+00000', 'VXX:EBBS2=000,020,030,040']);
    });
  });

  test('a read level with an unread flag stays editable', () async {
    await loaded(a: '000,020,030,040');
    link.setInterlocked(0, LevelSlot.right, true);
    await settle();

    expect(writesTo(_a), ['VXX:EBII6=+00001', 'VXX:EBBS3=020,020,020,020']);
  });
}
