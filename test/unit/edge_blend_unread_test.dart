import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/features/workspace/domain/blend_edge.dart';
import 'package:projector_grid/features/workspace/domain/edge_blend_pair.dart';
import 'package:projector_grid/features/workspace/domain/projector_node.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/projector_settings_client.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/edge_blending/edge_blend_link.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/edge_blending/edge_blend_side.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/edge_blending/edge_blend_state.dart';

import '../helpers/blend_replies.dart';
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

/// A Start, Width or border width the projector did not report is shown as 0.
/// It is not changed: the try to change it asks for it, and nothing made from
/// the 0 is written. A's right edge faces B's left one.
void main() {
  late _Fake fake;
  late List<String> failures;
  late List<EdgeBlendSide> sides;
  late EdgeBlendLink link;

  setUp(() {
    fake = _Fake()
      ..rawResponses.addAll({
        ...zeroBlendReplies(),
        'QVX:EDBI0': 'EDBI0=+00001',
        'QID': 'PT-RZ34KE',
        'QGR': '1',
        'QGL': '1',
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

  Future<EdgeBlendSide> side(ProjectorNode n) async {
    final s = EdgeBlendSide(
      node: n,
      client: ProjectorSettingsClient(
        service: fake,
        node: n,
        onFailure: failures.add,
      ),
    );
    sides.add(s);
    await s.load();
    return s;
  }

  /// Loads both sides; [a] and [b] override what each reports while loading,
  /// null for no reply.
  Future<void> loaded({
    Map<String, String?> a = const {},
    Map<String, String?> b = const {},
  }) async {
    fake.rawResponsesByIp[_a.ipAddress] = {...a};
    fake.rawResponsesByIp[_b.ipAddress] = {...b};
    await side(_a);
    await side(_b);
    link = EdgeBlendLink(
      sides: sides,
      arrangement: PairArrangement.sideBySide,
      on: true,
    );
    fake.sentRaw.clear();
  }

  /// [node] answers [replies] from now on.
  void holds(ProjectorNode node, Map<String, String> replies) =>
      fake.rawResponsesByIp[node.ipAddress] = {...replies};

  List<String> sentTo(ProjectorNode n) => [
    for (final (ip, cmd) in fake.sentRaw)
      if (ip == n.ipAddress) cmd,
  ];

  List<String> writesTo(ProjectorNode n) => [
    for (final cmd in sentTo(n))
      if (cmd.startsWith('V')) cmd,
  ];

  /// What a release of a slider of [a]'s right edge at [v] does.
  void set(EdgePart part, int v) {
    link.preview(0, BlendEdge.right, part, v);
    link.commit(0, BlendEdge.right, part);
  }

  int valueOf(int i, EdgePart part, [BlendEdge edge = BlendEdge.right]) =>
      sides[i].blend[edge].valueOf(part);

  const queries = {
    EdgePart.start: 'QER',
    EdgePart.width: 'QVX:ERWI0',
    EdgePart.border: 'QJR',
  };
  const replies = {
    EdgePart.start: '20',
    EdgePart.width: 'ERWI0=+00020',
    EdgePart.border: '20',
  };
  const writes = {
    EdgePart.start: 'VER:0050',
    EdgePart.width: 'VXX:ERWI0=+00050',
    EdgePart.border: 'VJR:0050',
  };
  const zeros = {
    EdgePart.start: 'VER:0000',
    EdgePart.width: 'VXX:ERWI0=+00000',
    EdgePart.border: 'VJR:0000',
  };

  for (final part in EdgePart.values) {
    final query = queries[part]!;
    group('an unread ${part.name}', () {
      test('is asked for once and changes nothing', () async {
        await loaded(a: {query: null});
        holds(_a, {query: replies[part]!});
        final read = fake.gates[(_a.ipAddress, query)] = Completer<void>();
        set(part, 50);
        set(part, 51);
        expect(valueOf(0, part), 0);
        read.complete();
        await settle();

        expect(writesTo(_a), isEmpty);
        expect(writesTo(_b), isEmpty);
        expect(sentTo(_a).where((c) => c == query), hasLength(1));
        expect(valueOf(0, part), 20);
      });

      test('once read, a change is sent as usual', () async {
        await loaded(a: {query: null});
        holds(_a, {query: replies[part]!});
        set(part, 50);
        await settle();
        fake.sentRaw.clear();
        set(part, 50);
        await settle();

        expect(writesTo(_a), [writes[part]]);
      });

      test('a read without a reply reports it and the next try asks', () async {
        await loaded(a: {query: null});
        set(part, 50);
        await settle();

        expect(writesTo(_a), isEmpty);
        expect(failures, [query]);

        holds(_a, {query: replies[part]!});
        set(part, 50);
        await settle();
        expect(writesTo(_a), isEmpty);
        expect(valueOf(0, part), 20);
      });

      test('a reset writes its 0 although 0 is shown', () async {
        await loaded(a: {query: null});
        // Accepted, as the projector does; the fake echoes only `=` writes.
        fake.rawResponses[zeros[part]!] = zeros[part];
        part == EdgePart.border
            ? sides[0].resetBorder(BlendEdge.right)
            : link.resetEdge(0, BlendEdge.right);
        await settle();

        expect(writesTo(_a), contains(zeros[part]));
        expect(sentTo(_a), isNot(contains(query)));
        // What it wrote is known now.
        fake.sentRaw.clear();
        set(part, 50);
        await settle();
        expect(writesTo(_a), [writes[part]]);
      });

      test('a read that lands after a reset does not undo it', () async {
        await loaded(a: {query: null});
        holds(_a, {query: replies[part]!});
        final read = fake.gates[(_a.ipAddress, query)] = Completer<void>();
        set(part, 50);
        part == EdgePart.border
            ? sides[0].resetBorder(BlendEdge.right)
            : link.resetEdge(0, BlendEdge.right);
        read.complete();
        await settle();

        expect(writesTo(_a), contains(zeros[part]));
        expect(valueOf(0, part), 0);
      });
    });
  }

  group('linked', () {
    const width = 'QVX:ERWI0';

    test('nothing is mirrored from an unread Width', () async {
      await loaded(a: {width: null}, b: {'QVX:ELWI0': 'ELWI0=+00300'});
      holds(_a, {width: 'ERWI0=+00020'});
      set(EdgePart.width, 50);
      await settle();

      expect(writesTo(_b), isEmpty);
      expect(valueOf(1, EdgePart.width, BlendEdge.left), 300);
    });

    test('an unread partner takes the number as a whole', () async {
      await loaded(b: {'QVX:ELWI0': null});
      set(EdgePart.width, 50);
      await settle();

      expect(writesTo(_a), ['VXX:ERWI0=+00050']);
      expect(writesTo(_b), ['VXX:ELWI0=+00050']);
      expect(sentTo(_b), isNot(contains('QVX:ELWI0')));
    });

    test('also when the number is the 0 the partner shows', () async {
      await loaded(a: {width: 'ERWI0=+00300'}, b: {'QVX:ELWI0': null});
      set(EdgePart.width, 0);
      await settle();

      expect(writesTo(_b), ['VXX:ELWI0=+00000']);
    });

    test('its read landing during the drag changes nothing of that', () async {
      await loaded(b: {'QVX:ELWI0': null});
      holds(_b, {'QVX:ELWI0': 'ELWI0=+00700'});
      final read = fake.gates[(_b.ipAddress, 'QVX:ELWI0')] = Completer<void>();
      // Asked for by a try on the partner itself.
      sides[1].preview(BlendEdge.left, EdgePart.width, 10);
      link.preview(0, BlendEdge.right, EdgePart.width, 50);
      read.complete();
      await settle();
      expect(valueOf(1, EdgePart.width, BlendEdge.left), 50);
      link.commit(0, BlendEdge.right, EdgePart.width);
      await settle();

      expect(writesTo(_b), ['VXX:ELWI0=+00050']);
    });

    test('a reset writes the partner\'s unread Width', () async {
      await loaded(b: {'QVX:ELWI0': null});
      link.resetEdge(0, BlendEdge.right);
      await settle();

      expect(writesTo(_b), ['VXX:ELWI0=+00000']);
    });

    test('turning Link on never copies an unread Width', () async {
      await loaded(a: {width: null}, b: {'QVX:ELWI0': 'ELWI0=+00300'});
      link.copyFrom(0);
      await settle();

      expect(writesTo(_b).where((c) => c.startsWith('VXX:ELWI0')), isEmpty);
      expect(valueOf(1, EdgePart.width, BlendEdge.left), 300);
    });

    test(
      'turning Link on writes an unread partner although it shows the same',
      () async {
        await loaded(b: {'QVX:ELWI0': null});
        link.copyFrom(0);
        await settle();

        expect(writesTo(_b), contains('VXX:ELWI0=+00000'));
      },
    );
  });

  // A's right edge is QGR, the facing left edge of B is QGL. An On that was
  // not read shows as off.
  group('an unread On', () {
    bool enabled(int i, BlendEdge edge) => sides[i].blend[edge].enabled;

    List<String> flagWritesTo(ProjectorNode n) => [
      for (final cmd in writesTo(n))
        if (cmd.startsWith('VG')) cmd,
    ];

    /// The projectors accept these writes.
    void accept(List<String> writes) {
      for (final w in writes) {
        fake.rawResponses[w] = w.substring(1);
      }
    }

    setUp(() => accept(['VGR:0', 'VGR:1', 'VGL:0', 'VGL:1']));

    test('is not copied by turning Link on, and not asked for', () async {
      await loaded(a: {'QGR': null, 'QVX:ERWI0': 'ERWI0=+00300'});
      link.copyFrom(0);
      await settle();

      expect(flagWritesTo(_b), isEmpty);
      expect(enabled(1, BlendEdge.left), isTrue);
      expect(writesTo(_b), ['VXX:ELWI0=+00300']);
      expect(sentTo(_a), isNot(contains('QGR')));
    });

    test('of the partner takes a read one, shown the same', () async {
      await loaded(a: {'QGR': '0'}, b: {'QGL': null});
      link.copyFrom(0);
      await settle();

      expect(flagWritesTo(_b), ['VGL:0']);
    });

    test('read flags that are the same send nothing', () async {
      await loaded();
      link.copyFrom(0);
      await settle();

      expect(flagWritesTo(_b), isEmpty);
    });

    test('is written by the click on the switch, linked', () async {
      await loaded(a: {'QGR': null});
      link.setEnabled(0, BlendEdge.right, true);
      await settle();

      expect(flagWritesTo(_a), ['VGR:1']);
      expect(enabled(0, BlendEdge.right), isTrue);
    });

    test(
      'a click sends an unread partner although it shows the same',
      () async {
        await loaded(b: {'QGL': null});
        link.setEnabled(0, BlendEdge.right, false);
        await settle();

        expect(flagWritesTo(_a), ['VGR:0']);
        expect(flagWritesTo(_b), ['VGL:0']);
      },
    );

    test('a click sends an own unread one that shows the same', () async {
      await loaded(a: {'QGR': null});
      sides[0].setEnabled(BlendEdge.right, false);
      await settle();

      expect(flagWritesTo(_a), ['VGR:0']);
    });

    test('once written it is known, and is copied', () async {
      await loaded(a: {'QGR': null}, b: {'QGL': '0'});
      sides[0].setEnabled(BlendEdge.right, true);
      await settle();
      fake.sentRaw.clear();

      sides[0].setEnabled(BlendEdge.right, true);
      link.copyFrom(0);
      await settle();

      expect(flagWritesTo(_a), isEmpty);
      expect(flagWritesTo(_b), ['VGL:1']);
    });

    test('a write without a reply leaves it unknown', () async {
      await loaded(a: {'QGR': null}, b: {'QGL': '0'});
      fake.rawResponses.remove('VGR:1');
      sides[0].setEnabled(BlendEdge.right, true);
      await settle();
      fake.sentRaw.clear();
      link.copyFrom(0);
      await settle();

      expect(flagWritesTo(_b), isEmpty);
    });

    test('read back after a refused write, it is known', () async {
      await loaded(a: {'QGR': null}, b: {'QGL': '0'});
      fake.rawResponses['VGR:1'] = 'ER402';
      holds(_a, {'QGR': '1'});
      sides[0].setEnabled(BlendEdge.right, true);
      await settle();
      link.copyFrom(0);
      await settle();

      expect(flagWritesTo(_b), ['VGL:1']);
    });

    test('a second load forgets what was unread', () async {
      await loaded(a: {'QGR': null}, b: {'QGL': '0'});
      holds(_a, {'QGR': '1'});
      await sides[0].load();
      link.copyFrom(0);
      await settle();

      expect(flagWritesTo(_b), ['VGL:1']);
    });
  });

  test('with every value read an edge sends what it always did', () async {
    await loaded();
    set(EdgePart.start, 50);
    set(EdgePart.width, 60);
    set(EdgePart.border, 70);
    link.resetEdge(0, BlendEdge.right);
    await settle();

    expect(writesTo(_a), [
      'VER:0050',
      'VXX:ERWI0=+00060',
      'VJR:0070',
      'VXX:ERWI0=+00000',
      'VER:0000',
    ]);
    expect(writesTo(_b), ['VXX:ELWI0=+00060', 'VXX:ELWI0=+00000']);
  });

  group('the raster', () {
    Future<EdgeBlendSide> named(String name) => side(_a.copyWith(name: name));

    test('comes from the model the poll read when QID gets no reply', () async {
      fake.rawResponses.remove('QID');
      expect((await named('PT-RQ25KE')).raster, (h: 3840, v: 2400));
      expect((await named('Projector 1')).raster, (h: 1920, v: 1200));
    });

    test('comes from QID when it replies', () async {
      expect((await named('PT-RQ25KE')).raster, (h: 1920, v: 1200));
    });
  });
}
