import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/core/services/app_log_file.dart';
import 'package:projector_grid/core/services/warp_backup_store.dart';
import 'package:projector_grid/core/services/warp_transfer.dart';
import 'package:projector_grid/features/workspace/domain/geometry_overlay.dart';
import 'package:projector_grid/features/workspace/domain/log_event.dart';
import 'package:projector_grid/features/workspace/domain/warp_codec.dart';
import 'package:projector_grid/features/workspace/domain/warp_control_grid.dart';
import 'package:projector_grid/features/workspace/domain/warp_inverse.dart';
import 'package:projector_grid/features/workspace/domain/warp_model_caps.dart';
import 'package:projector_grid/features/workspace/domain/warp_session_state.dart';
import 'package:projector_grid/features/workspace/domain/warp_table.dart';
import 'package:projector_grid/features/workspace/presentation/providers/event_log_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/warp_backup_store_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/warp_edit_session_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/warp_window_close_guard_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';

import '../helpers/fake_protocol_service.dart';
import '../helpers/held_config_file.dart';
import '../helpers/poll.dart';
import '../helpers/fake_warp_projector.dart';
import '../helpers/provider_harness.dart';
import '../helpers/test_config_dir.dart';
import '../helpers/warp_tables.dart';

const _id = '1';
const _ip = '10.0.0.1';

// A 4K model that skips the inverse table, with 3-byte tables.
final WarpModelCaps _caps = lookupWarpModelCaps('001c_00_26')!;

// A model whose memories can be missing: its first read says whether it has
// them (isNoInverse is false).
final WarpModelCaps _capsWithInverse = lookupWarpModelCaps('000a_00_26')!;

const _mids = 'MIDS1=0028:00:26';
const _midsWithInverse = 'MIDS1=0010:00:26';

/// A 3 x 3 grid table with the centre point [dx] px right of its place.
WarpTable _gridTable(WarpModelCaps caps, {double dx = 0}) {
  final grid = setControlPosition(
    WarpControlGrid.identity(
      columns: 3,
      rows: 3,
      panelWidth: caps.panelWidth,
      panelHeight: caps.panelHeight,
    ),
    {4},
    x: caps.panelWidth / 2 + dx,
    rangeX: caps.movableRangeX,
    rangeY: caps.movableRangeY,
  );
  return tableFromControlGrid(grid, caps.geometry);
}

/// A table whose rows end a quarter of the way down the panel, so no 3 x 3
/// grid can be fitted to it (the bottom control points get no node).
WarpTable _shortTable(WarpModelCaps caps) {
  final rows = caps.tableRows ~/ 4;
  return WarpTable(
    columns: caps.tableColumns,
    rows: rows,
    header: defaultWarpHeader(1),
    planes: [
      WarpPlane.generate(
        name: 'W',
        columns: caps.tableColumns,
        rows: rows,
        point: (c, r) =>
            ((c * caps.stepX).toDouble(), (r * caps.stepY).toDouble()),
      ),
    ],
  );
}

Uint8List _blockOf(WarpTable table, WarpModelCaps caps) {
  final e = encodeTable(table, WarpEncoding.triple, caps.bits);
  return Uint8List.fromList([...e.head, ...e.points]);
}

bool _isWrite(Uint8List f) => f.length > 9 && f[2] == 0xA9 && f[3] == 0xC0;
bool _isSave(Uint8List f) => f.length >= 4 && f[2] == 0xAA;
bool _isRead(Uint8List f) => f.length >= 4 && f[2] == 0xA8;

/// A backup store that cannot save.
/// A fake whose next binary call fails the way the protocol worker does when
/// it dies: with a [StateError], not a warp exception.
class _Fake extends FakeProtocolService {
  int workerFailsBinaryCalls = 0;

  /// How many model queries die in the worker.
  int workerFailsRawCommands = 0;

  /// A command that starts with this dies in the worker.
  String? workerDiesOn;

  @override
  Future<String?> sendRawCommandPreservingErrorCodes(
    String ip,
    int port,
    String login,
    String password,
    String cmd,
  ) {
    final dies = workerDiesOn;
    if (dies != null && cmd.startsWith(dies)) {
      throw StateError('Protocol worker exited');
    }
    return super.sendRawCommandPreservingErrorCodes(
      ip,
      port,
      login,
      password,
      cmd,
    );
  }

  @override
  Future<String?> sendRawCommand(
    String ip,
    int port,
    String login,
    String password,
    String cmd,
  ) {
    if (cmd == 'QVX:MIDS1' && workerFailsRawCommands > 0) {
      workerFailsRawCommands--;
      sentRaw.add((ip, cmd));
      throw StateError('Protocol worker exited');
    }
    return super.sendRawCommand(ip, port, login, password, cmd);
  }

  @override
  Future<Uint8List> sendBinaryCommand(
    String ip,
    int port,
    String login,
    String password,
    Uint8List frame,
  ) async {
    if (workerFailsBinaryCalls > 0) {
      workerFailsBinaryCalls--;
      sentBinary.add((ip, frame));
      throw StateError('Protocol worker exited');
    }
    return super.sendBinaryCommand(ip, port, login, password, frame);
  }
}

class _FailingBackups extends WarpBackupStore {
  _FailingBackups(super.root);

  @override
  Future<void> save(WarpBackup backup) =>
      Future<void>.error(const FileSystemException('disk full'));
}

/// Saves [savesLeft] more times, then the disk is full.
class _LimitedBackups extends WarpBackupStore {
  _LimitedBackups(super.root);

  int savesLeft = 1 << 20;

  @override
  Future<void> save(WarpBackup backup) => savesLeft-- > 0
      ? super.save(backup)
      : Future<void>.error(const FileSystemException('disk full'));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final configDir = useTempConfigDir();

  late _Fake fake;
  late WarpBackupStore backups;
  late List<ProviderContainer> containers;

  setUp(() {
    fake = _Fake()..rawResponses['QVX:MIDS1'] = _mids;
    // In PC-1, as a projector is when its memory is edited: a Reload checks
    // that the projector is in the memory it shows.
    fake.warpFor(_ip).mode = 3;
    backups = WarpBackupStore(
      Directory('${configDir().path}${Platform.pathSeparator}warp_backups'),
    );
    containers = [];
  });

  FakeWarpProjector projector() => fake.warpFor(_ip);

  void seed(WarpSlot slot, WarpTable table, WarpModelCaps caps) => projector()
      .setBlock(warpTypeCode(caps.fullBase, slot), _blockOf(table, caps));

  ProviderContainer newContainer({WarpBackupStore? store}) {
    final c = ProviderContainer(
      overrides: [
        protocolServiceProvider.overrideWithValue(fake),
        warpBackupStoreProvider.overrideWithValue(store ?? backups),
      ],
    );
    addTearDown(c.dispose);
    c.read(workspaceProvider.notifier).setNodes([node(_id)]);
    containers.add(c);
    return c;
  }

  // The session is not keepAlive: a listener keeps it for the test.
  ProviderSubscription<WarpSessionState> keep(ProviderContainer c) =>
      c.listen(warpEditSessionProvider(_id), (_, _) {});

  WarpEditSession session(ProviderContainer c) =>
      c.read(warpEditSessionProvider(_id).notifier);

  WarpSessionState stateOf(ProviderContainer c) =>
      c.read(warpEditSessionProvider(_id));

  Future<ProviderContainer> opened({WarpBackupStore? store}) async {
    final c = newContainer(store: store);
    keep(c);
    await session(c).open();
    return c;
  }

  List<Uint8List> frames() => [for (final (_, f) in fake.sentBinary) f];
  List<String> gmmiWritesOfTest() => [
    for (final (_, cmd) in [...fake.sentCommands, ...fake.sentRaw])
      if (cmd.startsWith('VXX:GMMI0')) cmd,
  ];
  List<Uint8List> writeFrames() => frames().where(_isWrite).toList();
  bool isBusy(ProviderContainer c) =>
      c.read(workspaceProvider.notifier).isNodeBusy(_id);

  List<LogEvent> logRows(ProviderContainer c) => [
    for (final e in c.read(eventLogProvider))
      if (e.nodeId == _id) e,
  ];

  Future<WarpBackup?> storedBackup(WarpSlot slot) =>
      backups.load('$_ip|${_caps.id}', slot);

  group('open', () {
    test('no reply to MIDS1: unsupported, no model', () async {
      fake.rawResponses.remove('QVX:MIDS1');
      final c = await opened();
      expect(stateOf(c).phase, WarpSessionPhase.unsupported);
      expect(stateOf(c).unsupportedReason, WarpUnsupportedReason.noModel);
      expect(frames(), isEmpty);
      expect(isBusy(c), isFalse);
    });

    test('a model that is not in the table: unsupported, no model', () async {
      fake.rawResponses['QVX:MIDS1'] = 'MIDS1=0027:00:26';
      final c = await opened();
      expect(stateOf(c).phase, WarpSessionPhase.unsupported);
      expect(stateOf(c).unsupportedReason, WarpUnsupportedReason.noModel);
    });

    test('an RQ25K-like reply loads PC-1', () async {
      final table = _gridTable(_caps, dx: 40);
      seed(WarpSlot.pc1, table, _caps);
      projector().storedTimes[1] = '20260101120000';
      projector().gridCounts[1] = '5:5';
      final c = await opened();
      final s = stateOf(c);
      expect(s.phase, WarpSessionPhase.ready);
      expect(s.caps!.id, '001c_00_26');
      expect(s.slot, WarpSlot.pc1);
      expect(s.storedAt, DateTime.utc(2026, 1, 1, 12));
      expect(s.gridCounts, (columns: 5, rows: 5));
      expect(s.gridCountsDefaulted, isFalse);
      expect(s.rawBlock, _blockOf(table, _caps));
      expect(s.readHeader, table.header);
      expect(s.controlGrid, isNotNull);
      expect(s.readOnly, isFalse);
      expect(s.backupTakenAt, isNull);
      expect(isBusy(c), isFalse, reason: 'the claim is given back');
    });

    test('GMMI0 +00004 loads PC-2', () async {
      projector().mode = 4;
      seed(WarpSlot.pc2, _gridTable(_caps, dx: 20), _caps);
      final c = await opened();
      expect(stateOf(c).slot, WarpSlot.pc2);
      expect(stateOf(c).rawBlock, isNotNull);
      expect(fake.sentCommands, isEmpty);
    });

    test('GMMI0 +00000 shows nothing and changes nothing (QA-012)', () async {
      // The projector is not in a memory: nothing is shown as ready (the
      // memory is read, but the projector shows something else), and nothing
      // is written.
      projector().mode = 0;
      seed(WarpSlot.pc1, _gridTable(_caps), _caps);
      final c = await opened();
      expect(stateOf(c).slot, WarpSlot.pc1);
      expect(stateOf(c).phase, WarpSessionPhase.failed);
      expect(
        stateOf(c).failureMessage,
        'The projector is not in PC-1. Select PC-1 to switch it.',
      );
      expect(stateOf(c).table, isNull);
      expect(projector().mode, 0);
      expect([
        for (final (_, cmd) in fake.sentRaw)
          if (cmd.startsWith('VXX:GMMI0')) cmd,
      ], isEmpty);
      expect(fake.sentCommands, isEmpty);
      expect(writeFrames(), isEmpty);
    });

    test('an unreadable memory fails and Reload reads it again', () async {
      seed(WarpSlot.pc1, _gridTable(_caps), _caps);
      // The mode and the model are asked first; fail the first READ.
      final c = newContainer();
      keep(c);
      projector().failFrame(0, 0x8C);
      await session(c).open();
      expect(stateOf(c).phase, WarpSessionPhase.failed);
      // Words for the operator; the reason and the memory in the detail.
      expect(stateOf(c).failureMessage, contains('Try again'));
      expect(stateOf(c).failureDetail, contains('PC-1'));
      expect(stateOf(c).table, isNull);
      expect(isBusy(c), isFalse);

      await session(c).reload();
      expect(stateOf(c).phase, WarpSessionPhase.ready);
      expect(stateOf(c).table, isNotNull);
    });

    test('a memory with a colour plane per colour is read-only', () async {
      projector().setBlock(
        warpTypeCode(_caps.fullBase, WarpSlot.pc1) + 1,
        _blockOf(identityWarpTable(_caps.geometry, planes: 3), _caps),
      );
      final c = await opened();
      expect(stateOf(c).phase, WarpSessionPhase.ready);
      expect(stateOf(c).readOnlyReason, WarpReadOnlyReason.colourPlanes);
      expect(stateOf(c).controlGrid, isNull);
      expect(stateOf(c).table!.planes, hasLength(3));
    });
  });

  group('an older model without a reply to MIDS1', () {
    // An RS11K: 1408 x 1056, 0x4x tables, no inverse table.
    final caps = lookupWarpModelCaps('59_00_22')!;
    final original = _gridTable(caps, dx: 30);

    setUp(() {
      fake.rawResponses['QVX:MIDS1'] = null;
      fake.rawResponses['QID'] = 'PT-RS11KLBE';
      seed(WarpSlot.pc1, original, caps);
      projector().storedTimes[1] = '20260101120000';
      projector().gridCounts[1] = '3:3';
    });

    List<String> queries() => [for (final (_, cmd) in fake.sentRaw) cmd];

    test('is known by its name and read', () async {
      final c = await opened();
      final s = stateOf(c);
      expect(s.phase, WarpSessionPhase.ready);
      expect(s.caps, same(caps));
      expect(s.rawBlock, _blockOf(original, caps));
      expect(s.controlGrid!.panelWidth, 1408);
      expect(queries().take(3), ['QVX:MIDS1', 'QID', 'QVX:GMMI0']);
      expect(queries().where((q) => q == 'QID'), hasLength(1));
      expect(writeFrames(), isEmpty);
      expect(gmmiWritesOfTest(), isEmpty);
      expect(isBusy(c), isFalse);
    });

    test('both queries run under one claim', () async {
      fake.holdRaw[_ip] = Completer<void>();
      final c = newContainer();
      keep(c);
      final done = session(c).open();
      await pollUntil(() => queries().isNotEmpty, reason: 'the first query');
      expect(isBusy(c), isTrue);
      fake.holdRaw[_ip]!.complete();
      final second = fake.holdRaw[_ip] = Completer<void>();
      await pollUntil(() => queries().contains('QID'), reason: 'the name');
      expect(isBusy(c), isTrue);
      second.complete();
      await done;
      expect(stateOf(c).phase, WarpSessionPhase.ready);
      expect(isBusy(c), isFalse);
    });

    test('stores with the backup first, and restores it', () async {
      projector().mode = 0;
      final c = newContainer();
      keep(c);
      await session(c).open(switchTo: WarpSlot.pc1);
      expect(gmmiWritesOfTest(), ['VXX:GMMI0=+00003']);

      final next = _gridTable(caps, dx: -45);
      final gate = Completer<void>();
      fake.holdBinary[_ip] = gate;
      final done = session(c).store(next, gridColumns: 3, gridRows: 3);
      await pollUntil(
        () => writeFrames().isNotEmpty,
        reason: 'the first write frame to be sent',
      );
      final backup = await backups.load('$_ip|59_00_22', WarpSlot.pc1);
      expect(backup, isNotNull, reason: 'saved while the first frame waits');
      expect(backup!.block, _blockOf(original, caps));
      expect(backup.type, 0x42);
      gate.complete();
      await done;

      expect(stateOf(c).phase, WarpSessionPhase.ready);
      expect(writeFrames().map((f) => f[6]).toSet(), {0x52, 0x42});
      expect(projector().saves, [0xE1]);
      expect(projector().blockOf(0x42), _blockOf(next, caps));

      await session(c).restoreBackup();
      expect(stateOf(c).phase, WarpSessionPhase.ready);
      expect(projector().blockOf(0x42), backup.block);
      expect(projector().storedTimes[1], '20260101120000');
    });

    test('a refused binary frame is a message, nothing is written', () async {
      projector()
        ..mode = 0
        ..script(0, '00ERR1');
      final c = newContainer();
      keep(c);
      var beforeSwitchCalled = false;
      await session(c).open(
        switchTo: WarpSlot.pc1,
        beforeSwitch: () async => beforeSwitchCalled = true,
      );
      final s = stateOf(c);
      expect(s.phase, WarpSessionPhase.failed);
      expect(s.failureMessage, contains('did not answer the read'));
      expect(s.failureDetail, contains('ERR1'));
      expect(s.table, isNull);
      expect(frames(), hasLength(1));
      expect(frames().every(_isRead), isTrue);
      expect(gmmiWritesOfTest(), isEmpty);
      expect(beforeSwitchCalled, isFalse);
      expect(fake.sentCommands, isEmpty);
      expect(projector().mode, 0);
      expect(isBusy(c), isFalse);
    });

    test('an RW730 is unsupported and gets no read', () async {
      fake.rawResponses['QID'] = 'PT-RW730';
      final c = await opened();
      expect(stateOf(c).phase, WarpSessionPhase.unsupported);
      expect(stateOf(c).unsupportedReason, WarpUnsupportedReason.noModel);
      expect(frames(), isEmpty);
      expect(queries(), ['QVX:MIDS1', 'QID']);
    });

    test('an empty memory (FF 8B) is a neutral grid, on every one', () async {
      projector()
        ..blocks.clear()
        ..storedTimes.clear()
        ..gridCounts.clear();
      for (final name in [
        ...['RZ970', 'RZ770', 'RZ670', 'RZ660', 'RZ12K'],
        ...['RS11K', 'RZ31K', 'RS30K', 'RQ13K', 'RQ32K'],
      ]) {
        fake.rawResponses['QID'] = 'PT-$name';
        fake.sentCommands.clear();
        projector().mode = 0;
        final c = newContainer();
        keep(c);
        await session(c).open(switchTo: WarpSlot.pc1);
        final s = stateOf(c);
        expect(s.phase, WarpSessionPhase.ready, reason: name);
        expect(s.rawBlock, isNull, reason: name);
        expect(s.controlGrid, isNotNull, reason: name);
        expect(s.readOnly, isFalse, reason: name);
        expect(
          s.table!.planes.single.points,
          identityWarpTable(s.caps!.geometry).planes.single.points,
          reason: name,
        );
        expect(fake.sentCommands, [(_ip, 'VXX:GMMI0=+00003')], reason: name);
        await session(c).selectMemory(WarpSlot.pc2);
        expect(stateOf(c).phase, WarpSessionPhase.ready, reason: name);
      }
      expect(writeFrames(), isEmpty);
    });

    test('a stored table of a 2 bits model is read', () async {
      final rq = lookupWarpModelCaps('5a_00_28')!;
      final table = _gridTable(rq, dx: 60);
      projector().blocks.clear();
      seed(WarpSlot.pc1, table, rq);
      fake.rawResponses['QID'] = 'PT-RQ13K';
      final c = await opened();
      final s = stateOf(c);
      expect(s.phase, WarpSessionPhase.ready);
      expect(s.caps, same(rq));
      expect(s.rawBlock, _blockOf(table, rq));
      expect(s.readOnly, isFalse);
      expect(s.controlGrid!.panelHeight, 1920);
      // The centre point of the 3 x 3 grid, moved by 60 px.
      expect(s.controlGrid!.points[8], closeTo(1980, 0.5));
      expect(s.controlGrid!.points[9], closeTo(960, 0.5));
    });

    test('a model that answers MIDS1 is not asked for its name', () async {
      for (final mids in [_mids, 'MIDS1=0999:00:26']) {
        fake.sentRaw.clear();
        fake.rawResponses['QVX:MIDS1'] = mids;
        final c = await opened();
        expect(queries(), isNot(contains('QID')), reason: mids);
        expect(stateOf(c).caps?.id, mids == _mids ? '001c_00_26' : null);
      }
    });
  });

  group('the working table of an older model', () {
    const invertedModels = {
      'RZ970': '6d_00_26',
      'RZ770': '6e_00_26',
      'RZ670': '6a_00_26',
      'RZ660': '6f_00_26',
    };
    const modelsWithout = {'RQ13K': '5a_00_28', 'RQ32K': '5c_00_28'};

    /// The projector is a PT-[name] with [original] in PC-1.
    void beModel(String name, WarpModelCaps caps, WarpTable original) {
      fake.rawResponses['QVX:MIDS1'] = null;
      fake.rawResponses['QID'] = 'PT-$name';
      projector()
        ..tableBases = olderModelTableBases[caps.id]
        ..keepsStoredValues = false;
      seed(WarpSlot.pc1, original, caps);
    }

    /// A table whose centre point is past the right edge: it folds.
    WarpTable foldedTable(WarpModelCaps caps) => _gridTable(caps, dx: 1100);

    Set<int> writtenTypes() => {for (final f in writeFrames()) f[6]};

    /// The writes that end a table of [type].
    int tablesWritten(int type) =>
        writeFrames().where((f) => f[6] == type && f[8] >= 2).length;

    Uint8List invertedBlock(WarpTable full, WarpModelCaps caps) {
      final table = invertedWorkingTable(full, caps.geometry, caps.bits);
      final e = encodeTable(
        table,
        fpgaEncodingFor(table, bits: caps.bits),
        caps.bits,
      );
      return Uint8List.fromList([...e.head, ...e.points]);
    }

    /// The table the session holds after a read, with the header the working
    /// table gets.
    Uint8List invertedStored(ProviderContainer c) =>
        invertedBlock(stateOf(c).table!, stateOf(c).caps!);

    Future<void> previewed(ProviderContainer c, WarpTable table) async {
      final before = tablesWritten(0x10);
      session(c).preview(table);
      await pollUntil(
        () => tablesWritten(0x10) > before && !isBusy(c),
        reason: 'a preview to be written',
      );
    }

    for (final MapEntry(key: name, value: id) in invertedModels.entries) {
      test('$name: a whole session, only 0x10 and 0x40 types', () async {
        final caps = lookupWarpModelCaps(id)!;
        final original = _gridTable(caps, dx: 40);
        beModel(name, caps, original);
        final c = await opened();
        expect(stateOf(c).caps, same(caps));
        expect(stateOf(c).livePreviewAvailable, isTrue);
        final read = stateOf(c).table!;
        expect(writeFrames(), isEmpty);

        // Dragged.
        final edited = _gridTable(caps, dx: 90);
        await previewed(c, edited);
        expect(writtenTypes(), {0x10});
        expect(projector().blockOf(0x10), invertedBlock(edited, caps));

        // Discard changes, and what a switch and a close with edits do.
        expect(await session(c).resendStored(), isTrue);
        expect(writtenTypes(), {0x10});
        expect(projector().blockOf(0x10), invertedStored(c));
        expect(projector().saves, isEmpty);
        await previewed(c, edited);
        expect(await session(c).resendStored(), isTrue);
        await session(c).selectMemory(WarpSlot.pc2);
        expect(stateOf(c).phase, WarpSessionPhase.ready);
        await session(c).selectMemory(WarpSlot.pc1);
        expect(writtenTypes(), {0x10});
        await previewed(c, edited);
        expect(
          await session(c).resendStored(logFailure: false),
          isTrue,
          reason: 'the window close',
        );
        expect(projector().blockOf(0x10), invertedStored(c));

        // Store, read back, restore, reset.
        fake.sentBinary.clear();
        final next = _gridTable(caps, dx: -70);
        await session(c).store(next, gridColumns: 3, gridRows: 3);
        expect(stateOf(c).phase, WarpSessionPhase.ready);
        expect(writeFrames().map((f) => f[6]).toSet().toList(), [0x12, 0x42]);
        expect(projector().blockOf(0x12), invertedBlock(next, caps));
        expect(projector().blockOf(0x42), _blockOf(next, caps));
        expect(projector().saves, [0xE1]);
        await session(c).reload();
        expect(stateOf(c).rawBlock, _blockOf(next, caps));

        await session(c).restoreBackup();
        expect(stateOf(c).phase, WarpSessionPhase.ready);
        expect(projector().blockOf(0x42), _blockOf(original, caps));
        expect(projector().blockOf(0x12), invertedBlock(read, caps));

        await session(c).resetToNeutral(gridColumns: 3, gridRows: 3);
        final neutral = identityWarpTable(caps.geometry);
        expect(projector().blockOf(0x42)!.sublist(43), [
          ...encodeTable(neutral, WarpEncoding.triple, 4).points,
        ]);
        expect(projector().blockOf(0x12)!.sublist(43), [
          ...encodeTable(neutral, WarpEncoding.delta, 4).points,
        ]);
        expect(writtenTypes(), {0x12, 0x42});
        expect(stateOf(c).previewError, isNull);
        expect(stateOf(c).workingTableRefusal, isNull);
      });
    }

    for (final MapEntry(key: name, value: id) in modelsWithout.entries) {
      test('$name: a whole session, only the full table', () async {
        final caps = lookupWarpModelCaps(id)!;
        final original = _gridTable(caps, dx: 40);
        beModel(name, caps, original);
        final c = await opened();
        expect(stateOf(c).livePreviewAvailable, isFalse);

        session(c).preview(_gridTable(caps, dx: 90));
        // Stays: proves that nothing is sent, now or after the gap.
        await Future<void>.delayed(const Duration(milliseconds: 300));
        expect(await session(c).resendStored(), isTrue);
        await session(c).selectMemory(WarpSlot.pc2);
        expect(stateOf(c).phase, WarpSessionPhase.ready);
        await session(c).selectMemory(WarpSlot.pc1);
        expect(writeFrames(), isEmpty);
        expect(stateOf(c).previewError, isNull);

        final next = _gridTable(caps, dx: -70);
        await session(c).store(next, gridColumns: 3, gridRows: 3);
        expect(projector().blockOf(0x72), _blockOf(next, caps));
        expect(projector().saves, [0xE1]);
        await session(c).reload();
        expect(stateOf(c).rawBlock, _blockOf(next, caps));
        await session(c).restoreBackup();
        expect(projector().blockOf(0x72), _blockOf(original, caps));
        await session(c).resetToNeutral(gridColumns: 3, gridRows: 3);
        expect(stateOf(c).phase, WarpSessionPhase.ready);
        expect(writtenTypes(), {0x72});
        expect(
          logRows(c).where((e) => e.severity == LogSeverity.error),
          isEmpty,
        );
      });
    }

    test('an RZ12K still works with the plain table', () async {
      final caps = lookupWarpModelCaps('59_00_26')!;
      beModel('RZ12K', caps, _gridTable(caps, dx: 40));
      final c = await opened();
      session(c).preview(_gridTable(caps, dx: 90));
      await pollUntil(() => tablesWritten(0x50) == 1, reason: 'a preview');
      await session(c)
          .store(_gridTable(caps, dx: 10), gridColumns: 3, gridRows: 3);
      expect(writtenTypes(), {0x50, 0x52, 0x42});
    });

    group('the stored time and the grid size it does not keep', () {
      final caps = lookupWarpModelCaps('6e_00_26')!;

      List<String> metadataWrites() => [
        for (final command in projector().asciiCommands)
          if (command.startsWith('VXX:G') && !command.startsWith('VXX:GMMI0'))
            command.replaceFirst(RegExp(r'\d{14}'), '<time>'),
      ];

      for (final MapEntry(key: name, value: id) in {
        ...invertedModels,
        ...modelsWithout,
        ...{'RZ12K': '59_00_26', 'RS11K': '59_00_22'},
        ...{'RZ31K': '5b_00_26', 'RS30K': '5b_00_22'},
      }.entries) {
        test('$name: sent as ever, a refusal is no fault', () async {
          final caps = lookupWarpModelCaps(id)!;
          beModel(name, caps, _gridTable(caps, dx: 40));
          final c = await opened();
          expect(stateOf(c).holdsTable, isTrue);
          await session(c)
              .store(_gridTable(caps, dx: 10), gridColumns: 5, gridRows: 4);
          expect(metadataWrites(), ['VXX:GDTS1=1:<time>', 'VXX:GGNS1=1:5:4']);
          var s = stateOf(c);
          expect(s.phase, WarpSessionPhase.ready);
          expect(s.lastStoreIncomplete, isFalse);
          expect(s.workingTableGap, isNull);
          expect(s.storedAt, isNull);
          expect(logRows(c).first.message, 'Free Grid PC-1 stored');
          expect(logRows(c).first.severity, LogSeverity.success);

          projector().asciiCommands.clear();
          await session(c).restoreBackup();
          expect(metadataWrites(), ['VXX:GDTS1=1:<time>', 'VXX:GGNS1=1:3:3']);
          s = stateOf(c);
          expect(s.lastStoreIncomplete, isFalse);
          expect(logRows(c).first.severity, LogSeverity.success);
        });
      }

      test('no answer to them is none either', () async {
        beModel('RZ770', caps, _gridTable(caps, dx: 40));
        projector().droppedAscii.addAll(['VXX:GDTS1', 'VXX:GGNS1']);
        final c = await opened();
        await session(c)
            .store(_gridTable(caps, dx: 10), gridColumns: 3, gridRows: 3);
        expect(metadataWrites(), hasLength(2));
        expect(stateOf(c).lastStoreIncomplete, isFalse);
        expect(logRows(c).first.message, 'Free Grid PC-1 stored');
        expect(logRows(c).first.severity, LogSeverity.success);
      });

      test('a table or a SAVE that fails is reported as ever', () async {
        beModel('RZ770', caps, _gridTable(caps, dx: 40));
        final c = await opened();
        projector().refusedWrite = (
          base: 4,
          frame: 0,
          line: FakeWarpProjector.errorLine(0x8B),
        );
        final table = _gridTable(caps, dx: 10);
        await session(c).store(table, gridColumns: 3, gridRows: 3);
        expect(stateOf(c).phase, WarpSessionPhase.failed);
        expect(logRows(c).first.severity, LogSeverity.error);
        expect(metadataWrites(), isEmpty);

        projector().refusedWrite = null;
        await session(c).reload();
        final from = projector().frames.length;
        await session(c).store(table, gridColumns: 3, gridRows: 3);
        final save = projector().frames.length - from - 1;
        projector().asciiCommands.clear();
        projector().dropFrame(projector().frames.length + save);
        await session(c).store(table, gridColumns: 3, gridRows: 3);
        expect(_isSave(projector().frames.last), isTrue);
        expect(stateOf(c).phase, WarpSessionPhase.failed);
        expect(logRows(c).first.severity, LogSeverity.error);
        expect(metadataWrites(), isEmpty);
      });

      test('a memory holds a table once one is stored', () async {
        beModel('RZ770', caps, _gridTable(caps));
        projector().blocks.clear();
        final c = await opened();
        expect(stateOf(c).table, isNotNull);
        expect(stateOf(c).holdsTable, isFalse);
        await session(c)
            .store(_gridTable(caps, dx: 10), gridColumns: 3, gridRows: 3);
        expect(stateOf(c).holdsTable, isTrue);
        await session(c).selectMemory(WarpSlot.pc2);
        expect(stateOf(c).holdsTable, isFalse);
        await session(c).selectMemory(WarpSlot.pc1);
        expect(stateOf(c).holdsTable, isTrue);
      });

      test('a backup is of no correction when its table is', () async {
        // Empty, a neutral table, a correction.
        for (final (table, none) in [
          (null, true),
          (identityWarpTable(caps.geometry), true),
          (_gridTable(caps, dx: 40), false),
        ]) {
          beModel('RZ770', caps, table ?? _gridTable(caps));
          if (table == null) projector().blocks.clear();
          final c = await opened();
          expect(stateOf(c).backupOfUnstored, isFalse, reason: 'no backup');
          await session(c)
              .store(_gridTable(caps, dx: 10), gridColumns: 3, gridRows: 3);
          expect(stateOf(c).backupOfUnstored, none);
          await session(c).reload();
          expect(stateOf(c).backupOfUnstored, none, reason: 'from the file');
          final saved = await backups.load('$_ip|${caps.id}', WarpSlot.pc1);
          expect(saved!.storedAt, isNull);
          await backups.delete('$_ip|${caps.id}', WarpSlot.pc1);
        }
      });
    });

    group('the grid size found from the table', () {
      final caps = lookupWarpModelCaps('6e_00_26')!;

      WarpTable shaken(int columns, int rows, {int seed = 1}) =>
          tableFromControlGrid(
            shakenGrid(caps, columns, rows, seed: seed),
            caps.geometry,
          );

      test('is the one the memory was stored with', () async {
        for (final (columns, rows) in [(5, 5), (9, 7), (33, 21), (2, 6)]) {
          final table = shaken(columns, rows);
          beModel('RZ770', caps, table);
          final c = await opened();
          final s = stateOf(c);
          expect(s.phase, WarpSessionPhase.ready);
          expect(s.gridCounts, (columns: columns, rows: rows));
          expect(s.gridCountsDefaulted, isTrue);
          expect(s.controlGrid!.columns, columns);
          expect(s.controlGrid!.rows, rows);
          expect(s.undescribedDetail, isFalse);
          expect(s.readOnly, isFalse);
          final points = shakenGrid(caps, columns, rows).points;
          for (var i = 0; i < points.length; i++) {
            expect(s.controlGrid!.points[i], closeTo(points[i], 0.01));
          }
          expect(writeFrames(), isEmpty);
        }
      });

      test('Store, Reload, Store again keeps the shape', () async {
        beModel('RZ770', caps, _gridTable(caps));
        final c = await opened();
        await session(c).store(shaken(9, 7), gridColumns: 9, gridRows: 7);
        expect(stateOf(c).gridCounts, (columns: 9, rows: 7));
        final first = projector().blockOf(0x42)!;
        await session(c).reload();
        final read = stateOf(c);
        expect(read.gridCounts, (columns: 9, rows: 7));
        // What an edit that is taken back leaves on the projector: the stored
        // table itself.
        expect(blockOfTable(read.table!, caps), first);
        await session(c).store(
          tableFromControlGrid(
            read.controlGrid!,
            caps.geometry,
            header: read.readHeader,
          ),
          gridColumns: 9,
          gridRows: 7,
        );
        final again = decodeTable(
          projector().blockOf(0x42)!,
          WarpEncoding.triple,
          caps.bits,
        ).planes.single.points;
        final before = read.table!.planes.single.points;
        for (var i = 0; i < before.length; i++) {
          // One step of the format at most.
          expect((again[i] - before[i]).abs(), lessThanOrEqualTo(1 / 4096));
        }
      });

      test('a neutral table stays 3 x 3', () async {
        beModel('RZ770', caps, identityWarpTable(caps.geometry));
        final c = await opened();
        final s = stateOf(c);
        expect(s.gridCounts, (columns: 3, rows: 3));
        expect(s.controlGrid!.columns, 3);
        expect(s.undescribedDetail, isFalse);
        expect(s.readOnly, isFalse);
      });

      test('a backup says nothing about it, Restore finds it again', () async {
        final original = shaken(5, 4);
        beModel('RZ770', caps, original);
        final c = await opened();
        await session(c)
            .store(_gridTable(caps, dx: 10), gridColumns: 3, gridRows: 3);
        final saved = await backups.load('$_ip|${caps.id}', WarpSlot.pc1);
        expect(saved!.gridColumns, isNull);
        expect(saved.gridRows, isNull);
        await session(c).restoreBackup();
        expect(projector().blockOf(0x42), _blockOf(original, caps));
        expect(stateOf(c).gridCounts, (columns: 5, rows: 4));
        expect(stateOf(c).readOnly, isFalse);
      });
    });

    group('a shape that no grid size describes', () {
      final caps = lookupWarpModelCaps('6e_00_26')!;
      setUp(() => beModel('RZ770', caps, bentTable(caps)));

      test('is shown with its closest grid, for reading only', () async {
        final c = await opened();
        final s = stateOf(c);
        expect(s.phase, WarpSessionPhase.ready);
        expect(s.readOnlyReason, WarpReadOnlyReason.closestGrid);
        expect(s.undescribedDetail, isTrue);
        final flat = controlFromDense(
          s.table!.planes.single,
          caps.geometry,
          columns: 3,
          rows: 3,
        );
        expect(s.residual, lessThan(flat.residual / 4));
        expect(s.residual, greaterThan(warpPureGridResidualPx));
        expect(s.controlGrid!.columns, greaterThan(5));
        expect(s.rawBlock, _blockOf(bentTable(caps), caps));
      });

      test('nothing of a grid is sent before the operator agreed', () async {
        final c = await opened();
        final closest = tableFromControlGrid(
          stateOf(c).controlGrid!,
          caps.geometry,
        );
        for (final table in [closest, _gridTable(caps, dx: 40)]) {
          session(c).preview(table);
          await expectLater(
            session(c).store(table, gridColumns: 3, gridRows: 3),
            throwsStateError,
          );
        }
        // Stays: proves that no preview follows.
        await Future<void>.delayed(const Duration(milliseconds: 300));
        expect(writeFrames(), isEmpty);
        expect(projector().saves, isEmpty);

        // Looking at another memory and back, and reading it again.
        await session(c).selectMemory(WarpSlot.pc2);
        expect(stateOf(c).readOnly, isFalse);
        await session(c).selectMemory(WarpSlot.pc1);
        expect(stateOf(c).readOnly, isTrue);
        await session(c).reload();
        expect(stateOf(c).readOnly, isTrue);
        expect(writeFrames(), isEmpty);
        expect(projector().blockOf(0x42), _blockOf(bentTable(caps), caps));
      });

      test('Reset and Restore backup work without it', () async {
        final c = await opened();
        await session(c).resetToNeutral(gridColumns: 3, gridRows: 3);
        expect(stateOf(c).phase, WarpSessionPhase.ready);
        expect(stateOf(c).readOnly, isFalse);
        expect(stateOf(c).undescribedDetail, isFalse);
        await session(c).restoreBackup();
        expect(projector().blockOf(0x42), _blockOf(bentTable(caps), caps));
        // It asks again: the shape is back.
        expect(stateOf(c).readOnlyReason, WarpReadOnlyReason.closestGrid);
      });

      test('after it the closest grid is edited like any other', () async {
        final c = await opened();
        final closest = stateOf(c).controlGrid!;
        session(c).editClosestGrid(WarpSlot.pc1, closest);
        var s = stateOf(c);
        expect(s.readOnly, isFalse);
        expect(s.undescribedDetail, isTrue, reason: 'the note stays');
        expect(s.controlGrid, same(closest));
        expect(writeFrames(), isEmpty, reason: 'nothing is sent for it');

        final edited = tableFromControlGrid(closest, caps.geometry);
        await previewed(c, edited);
        expect(writtenTypes(), {0x10});
        await session(c).store(
          edited,
          gridColumns: closest.columns,
          gridRows: closest.rows,
          grid: closest,
        );
        s = stateOf(c);
        expect(projector().blockOf(0x42), _blockOf(edited, caps));
        expect(s.undescribedDetail, isFalse);
        expect(s.gridCounts, (columns: closest.columns, rows: closest.rows));
        final saved = await backups.load('$_ip|${caps.id}', WarpSlot.pc1);
        expect(saved!.block, _blockOf(bentTable(caps), caps));
        // Now a grid describes it.
        await session(c).reload();
        expect(stateOf(c).readOnly, isFalse);
        expect(stateOf(c).undescribedDetail, isFalse);
      });

      test('there is nothing to agree to elsewhere', () async {
        beModel('RZ770', caps, _shortTable(caps));
        final c = await opened();
        expect(stateOf(c).readOnlyReason, WarpReadOnlyReason.fit);
        session(c).editClosestGrid(WarpSlot.pc1, flatGrid(caps, 3, 3));
        expect(stateOf(c).readOnlyReason, WarpReadOnlyReason.fit);
      });

      test('an answer about what is no longer shown does nothing', () async {
        seed(WarpSlot.pc2, bentTable(caps), caps);
        final c = await opened();
        final asked = stateOf(c).controlGrid!;
        // Read again meanwhile: another grid, even when it looks the same.
        await session(c).reload();
        expect(stateOf(c).controlGrid!.points, asked.points);
        session(c).editClosestGrid(WarpSlot.pc1, asked);
        expect(stateOf(c).readOnlyReason, WarpReadOnlyReason.closestGrid);
        // Another memory.
        await session(c).selectMemory(WarpSlot.pc2);
        final shown = stateOf(c).controlGrid!;
        session(c)
          ..editClosestGrid(WarpSlot.pc1, asked)
          ..editClosestGrid(WarpSlot.pc1, shown);
        expect(stateOf(c).readOnlyReason, WarpReadOnlyReason.closestGrid);
        session(c).editClosestGrid(WarpSlot.pc2, shown);
        expect(stateOf(c).readOnly, isFalse);
      });

      test('a preview that waits does not outlive a Reload', () async {
        final c = await opened();
        final closest = stateOf(c).controlGrid!;
        session(c).editClosestGrid(WarpSlot.pc1, closest);
        await previewed(c, tableFromControlGrid(closest, caps.geometry));
        // Still waits for its turn when the memory is there again.
        session(c).preview(_gridTable(caps, dx: 40));
        await session(c).reload();
        expect(stateOf(c).readOnly, isTrue);
        final before = writeFrames().length;
        // Stays: proves that it does not follow.
        await Future<void>.delayed(const Duration(milliseconds: 300));
        expect(writeFrames(), hasLength(before));
      });

      test('the stored table on its way back does', () async {
        final c = await opened();
        final closest = stateOf(c).controlGrid!;
        session(c).editClosestGrid(WarpSlot.pc1, closest);
        await previewed(c, _gridTable(caps, dx: 40));
        // Undone, and read again before it went out.
        session(c).preview(stateOf(c).table!);
        final before = tablesWritten(0x10);
        await session(c).reload();
        expect(stateOf(c).readOnly, isTrue);
        await pollUntil(
          () => tablesWritten(0x10) > before && !isBusy(c),
          reason: 'the stored table to be written',
        );
        expect(projector().blockOf(0x10), invertedStored(c));
      });

      test('the stored table waits for a long read, its own only', () async {
        seed(WarpSlot.pc2, _gridTable(caps, dx: 20), caps);
        final c = await opened();
        for (final other in [false, true]) {
          final closest = stateOf(c).controlGrid!;
          session(c).editClosestGrid(WarpSlot.pc1, closest);
          await previewed(c, _gridTable(caps, dx: 40));
          session(c).preview(stateOf(c).table!);
          final before = tablesWritten(0x10);
          final gate = Completer<void>();
          fake.holdBinary[_ip] = gate;
          final read = other
              ? session(c).selectMemory(WarpSlot.pc2)
              : session(c).reload();
          // Longer than the gap between two previews.
          await Future<void>.delayed(const Duration(milliseconds: 300));
          expect(stateOf(c).phase, WarpSessionPhase.loading);
          fake.holdBinary.remove(_ip);
          gate.complete();
          await read;
          expect(stateOf(c).phase, WarpSessionPhase.ready);
          if (other) {
            // Stays: proves that it does not follow.
            await Future<void>.delayed(const Duration(milliseconds: 300));
            expect(tablesWritten(0x10), before);
          } else {
            await pollUntil(
              () => tablesWritten(0x10) > before && !isBusy(c),
              reason: 'the stored table to be written',
            );
            expect(projector().blockOf(0x10), invertedStored(c));
          }
        }
      });
    });

    test('a newer model without a grid size opens 3 x 3, as ever', () async {
      projector().keepsStoredValues = false;
      for (final table in [
        tableFromControlGrid(shakenGrid(_caps, 5, 5), _caps.geometry),
        bentTable(_caps),
      ]) {
        seed(WarpSlot.pc1, table, _caps);
        final c = await opened();
        final s = stateOf(c);
        expect(s.gridCounts, (columns: 3, rows: 3));
        expect(s.controlGrid!.columns, 3);
        expect(s.undescribedDetail, isTrue);
        expect(s.readOnly, isFalse);
        // And the size of a Store that did not get in is not taken over.
        await session(c)
            .store(_gridTable(_caps, dx: 10), gridColumns: 5, gridRows: 4);
        expect(stateOf(c).gridCounts, (columns: 3, rows: 3));
      }
    });

    test('a PT-RZ870 keeps the plain table, a refusal is an error', () async {
      final caps = lookupWarpModelCaps('000b_00_26')!;
      fake.rawResponses['QVX:MIDS1'] = 'MIDS1=0011:00:26';
      seed(WarpSlot.pc1, _gridTable(caps, dx: 40), caps);
      final c = await opened();
      expect(stateOf(c).caps, same(caps));
      projector().refusedWrite = (
        base: 5,
        frame: 0,
        line: FakeWarpProjector.errorLine(0x8B),
      );
      session(c).preview(_gridTable(caps, dx: 90));
      await pollUntil(
        () => stateOf(c).previewError != null,
        reason: 'the preview error',
      );
      expect(stateOf(c).livePreviewAvailable, isTrue);
      await session(c)
          .store(_gridTable(caps, dx: 10), gridColumns: 3, gridRows: 3);
      expect(stateOf(c).phase, WarpSessionPhase.failed);
      expect(stateOf(c).workingTableRefusal, isNull);
      expect(writtenTypes(), {0x50, 0x52});
      expect(projector().saves, isEmpty);
    });

    group('when the projector refuses it', () {
      final caps = lookupWarpModelCaps('6e_00_26')!;
      setUp(() => beModel('RZ770', caps, _gridTable(caps, dx: 40)));

      void refuse({int frame = 0}) => projector().refusedWrite = (
        base: 1,
        frame: frame,
        line: FakeWarpProjector.errorLine(0x8B),
      );

      test('in a preview: no more of them, Store tries for itself', () async {
        refuse();
        final c = await opened();
        session(c).preview(_gridTable(caps, dx: 90));
        await pollUntil(() => stateOf(c).previewRefused, reason: 'the refusal');
        final s = stateOf(c);
        expect(s.livePreviewAvailable, isFalse);
        expect(
          s.previewError,
          'This projector does not take the live preview, Store still works',
        );
        expect(s.previewErrorDetail, contains('0x8B'));
        expect(s.workingTableRefusal!.type, 0x10);
        expect(s.workingTableRefusal!.frameNumber, 1);
        expect(s.workingTableRefusal!.frame, warpHexToBytes('0200FF8B03'));
        expect(writeFrames(), hasLength(1));

        session(c).preview(_gridTable(caps, dx: 120));
        // Stays: proves that no preview follows.
        await Future<void>.delayed(const Duration(milliseconds: 300));
        final rows = logRows(c).length;
        expect(await session(c).resendStored(), isTrue);
        expect(writeFrames(), hasLength(1));
        expect(logRows(c), hasLength(rows), reason: 'nothing was shown');

        // The first frame of the store is refused too: stored without it, and
        // the next store does not try again.
        await session(c)
            .store(_gridTable(caps, dx: 10), gridColumns: 3, gridRows: 3);
        expect(stateOf(c).phase, WarpSessionPhase.ready);
        expect(writeFrames().where((f) => f[6] == 0x12), hasLength(1));
        expect(stateOf(c).workingTableRefusal!.type, 0x12);
        expect(projector().saves, [0xE1]);
        await session(c)
            .store(_gridTable(caps, dx: 20), gridColumns: 3, gridRows: 3);
        expect(writeFrames().where((f) => f[6] == 0x12), hasLength(1));
        expect(projector().saves, [0xE1, 0xE1]);
        expect(
          projector().blockOf(0x42),
          _blockOf(_gridTable(caps, dx: 20), caps),
        );
      });

      test('after previews that worked, the log says what is left', () async {
        final c = await opened();
        await previewed(c, _gridTable(caps, dx: 90));
        refuse();
        session(c).preview(_gridTable(caps, dx: 120));
        await pollUntil(() => stateOf(c).previewRefused, reason: 'the refusal');
        expect(
          stateOf(c).previewError,
          'The projector refused the live preview, the last one may still '
          'show. Store still works.',
        );
        expect(await session(c).resendStored(), isTrue);
        const left =
            'PC-1 may still show changes that were not stored, the projector '
            'no longer takes the live preview';
        expect(logRows(c).first.message, left);
        expect(stateOf(c).previewError, left);
        expect(stateOf(c).previewErrorDetail, contains('0x8B'));
        await session(c).showCursor(on: true, x: 10, y: 10);
        expect(stateOf(c).previewError, left);
      });

      test('the message stays until the memory is read or written', () async {
        const message =
            'This projector does not take the live preview, Store still works';
        refuse();
        final c = await opened();
        session(c).preview(_gridTable(caps, dx: 90));
        await pollUntil(() => stateOf(c).previewRefused, reason: 'the refusal');
        await session(c).showCursor(on: true, x: 10, y: 10);
        await session(c).markPoints(List.filled(9, 0)..[4] = 1);
        expect(stateOf(c).previewError, message);
        // A failure in between has its say, then it is back.
        projector().dropFrame(projector().frames.length);
        await session(c).showCursor(on: true, x: 20, y: 10);
        expect(stateOf(c).previewError, contains('did not move the cursor'));
        await session(c).showCursor(on: true, x: 20, y: 10);
        expect(stateOf(c).previewError, message);
        session(c).livePreviewSwitchedOff();
        expect(await session(c).resendStored(), isTrue);
        expect(stateOf(c).previewError, message);
        await session(c).reload();
        expect(stateOf(c).previewError, isNull);
      });

      test('in words, to the first frame only', () async {
        projector().refusedWrite = (base: 1, frame: 0, line: '00ERR1');
        final c = await opened();
        session(c).preview(_gridTable(caps, dx: 90));
        await pollUntil(() => stateOf(c).previewRefused, reason: 'the refusal');
        expect(stateOf(c).workingTableRefusal!.textError, 'ERR1');
      });

      test('busy is no refusal: the next preview goes out', () async {
        projector().refusedWrite = (base: 1, frame: 0, line: '00ERR3');
        final c = await opened();
        session(c).preview(_gridTable(caps, dx: 90));
        await pollUntil(
          () => stateOf(c).previewError != null,
          reason: 'the preview error',
        );
        expect(stateOf(c).previewRefused, isFalse);
        projector().refusedWrite = null;
        await previewed(c, _gridTable(caps, dx: 90));
      });

      test('a store without it says so, in the state and the log', () async {
        refuse();
        final c = await opened();
        for (final dx in [10.0, 20.0]) {
          await session(c)
              .store(_gridTable(caps, dx: dx), gridColumns: 3, gridRows: 3);
          expect(stateOf(c).phase, WarpSessionPhase.ready);
          expect(stateOf(c).workingTableGap, WarpWorkingTableGap.refused);
          final row = logRows(c).first;
          expect(row.severity, LogSeverity.warning);
          expect(
            row.message,
            startsWith(
              'Free Grid PC-1 stored, but the projector did not take the '
              'table for its picture',
            ),
          );
          expect(
            row.message,
            endsWith(
              'The picture may not match, switch the mode off and on to '
              'check it',
            ),
          );
        }
        await session(c).restoreBackup();
        expect(stateOf(c).workingTableGap, WarpWorkingTableGap.refused);
        await session(c).selectMemory(WarpSlot.pc2);
        expect(stateOf(c).workingTableGap, isNull);
      });

      test('after a store that stopped half way: no SAVE', () async {
        final c = await opened();
        projector().dropFrame(projector().frames.length + 2);
        await session(c)
            .store(_gridTable(caps, dx: 10), gridColumns: 3, gridRows: 3);
        expect(stateOf(c).phase, WarpSessionPhase.failed);
        refuse();
        // Also after a Reload, and as often as it is tried.
        await session(c).reload();
        for (var i = 0; i < 2; i++) {
          fake.sentBinary.clear();
          await session(c)
              .store(_gridTable(caps, dx: 10), gridColumns: 3, gridRows: 3);
          expect(stateOf(c).phase, WarpSessionPhase.failed);
          expect(
            stateOf(c).failureMessage,
            'PC-1 was not saved, the projector stopped taking the table for '
            'its picture. Reload to see what it holds.',
          );
          expect(writeFrames(), hasLength(1));
          expect(projector().saves, isEmpty);
        }
        // Another memory has no such half.
        await session(c).selectMemory(WarpSlot.pc2);
        await session(c)
            .store(_gridTable(caps, dx: 10), gridColumns: 3, gridRows: 3);
        expect(stateOf(c).phase, WarpSessionPhase.ready);
        expect(projector().saves, [0xE2]);
        await session(c).selectMemory(WarpSlot.pc1);

        // A whole one ends it: from then on it can be left out again.
        projector().refusedWrite = null;
        await session(c)
            .store(_gridTable(caps, dx: 10), gridColumns: 3, gridRows: 3);
        expect(stateOf(c).workingTableGap, isNull);
        expect(projector().saves, [0xE2, 0xE1]);
        refuse();
        await session(c)
            .store(_gridTable(caps, dx: 20), gridColumns: 3, gridRows: 3);
        expect(stateOf(c).phase, WarpSessionPhase.ready);
        expect(stateOf(c).workingTableGap, WarpWorkingTableGap.refused);
      });

      test('when the stored table is put back: nothing holds it up', () async {
        final c = await opened();
        refuse(frame: 1);
        expect(await session(c).resendStored(), isTrue);
        expect(stateOf(c).previewRefused, isTrue);
        expect(stateOf(c).workingTableRefusal!.frameNumber, 2);
      });

      test('at a later frame of a store: failed, no SAVE', () async {
        refuse(frame: 2);
        final c = await opened();
        await session(c)
            .store(_gridTable(caps, dx: 10), gridColumns: 3, gridRows: 3);
        final s = stateOf(c);
        expect(s.phase, WarpSessionPhase.failed);
        expect(
          s.failureMessage,
          'PC-1 was not saved, the projector stopped taking the table for its '
          'picture. Reload to see what it holds.',
        );
        expect(s.workingTableRefusal!.frameNumber, 3);
        expect(writtenTypes(), {0x12});
        expect(projector().saves, isEmpty);

        // Another memory is not cut off the same way: it goes without.
        await session(c).selectMemory(WarpSlot.pc2);
        fake.sentBinary.clear();
        await session(c)
            .store(_gridTable(caps, dx: 10), gridColumns: 3, gridRows: 3);
        expect(writtenTypes(), {0x44});
        expect(projector().saves, [0xE2]);
      });

      test('a preview refused at a later frame: stores go without', () async {
        final c = await opened();
        refuse(frame: 1);
        session(c).preview(_gridTable(caps, dx: 90));
        await pollUntil(() => stateOf(c).previewRefused, reason: 'the refusal');
        fake.sentBinary.clear();
        await session(c)
            .store(_gridTable(caps, dx: 10), gridColumns: 3, gridRows: 3);
        expect(stateOf(c).phase, WarpSessionPhase.ready);
        expect(writtenTypes(), {0x42});
        expect(projector().saves, [0xE1]);
        expect(stateOf(c).workingTableGap, WarpWorkingTableGap.refused);
        // The raw answer is still there for the diagnostics.
        expect(stateOf(c).workingTableRefusal!.frameNumber, 2);
      });

      for (final (what, line) in [
        ('a lost answer', null),
        ('busy', '00ERR3'),
        ('the wrong login', '00ERRA'),
      ]) {
        test('$what to a first frame holds nothing up', () async {
          final c = await opened();
          projector().script(projector().frames.length, line);
          await session(c)
              .store(_gridTable(caps, dx: 10), gridColumns: 3, gridRows: 3);
          expect(stateOf(c).phase, WarpSessionPhase.failed);
          expect(projector().saves, isEmpty);
          refuse();
          for (final saves in [1, 2]) {
            await session(c)
                .store(_gridTable(caps, dx: 10), gridColumns: 3, gridRows: 3);
            expect(stateOf(c).phase, WarpSessionPhase.ready);
            expect(stateOf(c).workingTableGap, WarpWorkingTableGap.refused);
            expect(projector().saves, hasLength(saves));
          }
        });
      }

      test('an error to a first frame keeps what was known', () async {
        final c = await opened();
        projector().dropFrame(projector().frames.length + 1);
        await session(c)
            .store(_gridTable(caps, dx: 10), gridColumns: 3, gridRows: 3);
        projector().script(projector().frames.length, '00ERR3');
        await session(c)
            .store(_gridTable(caps, dx: 10), gridColumns: 3, gridRows: 3);
        refuse();
        await session(c)
            .store(_gridTable(caps, dx: 10), gridColumns: 3, gridRows: 3);
        expect(stateOf(c).failureMessage, startsWith('PC-1 was not saved'));
        expect(projector().saves, isEmpty);
      });

      test('a whole table that was saved ends going without', () async {
        final c = await opened();
        projector().dropFrame(projector().frames.length + 2);
        await session(c)
            .store(_gridTable(caps, dx: 10), gridColumns: 3, gridRows: 3);
        await session(c).selectMemory(WarpSlot.pc2);
        refuse();
        await session(c)
            .store(_gridTable(caps, dx: 10), gridColumns: 3, gridRows: 3);
        expect(stateOf(c).workingTableGap, WarpWorkingTableGap.refused);
        projector().refusedWrite = null;
        await session(c).selectMemory(WarpSlot.pc1);
        for (final dx in [10.0, 20.0]) {
          fake.sentBinary.clear();
          await session(c)
              .store(_gridTable(caps, dx: dx), gridColumns: 3, gridRows: 3);
          expect(writtenTypes(), {0x12, 0x42});
          expect(stateOf(c).workingTableGap, isNull);
        }
      });

      test('what a store left out is said before the refusal', () async {
        refuse();
        final c = await opened();
        session(c).preview(_gridTable(caps, dx: 90));
        // Still on its way when the store begins.
        await session(c)
            .store(_gridTable(caps, dx: 90), gridColumns: 3, gridRows: 3);
        expect(stateOf(c).previewRefused, isTrue);
        expect(stateOf(c).workingTableGap, WarpWorkingTableGap.refused);
        expect(stateOf(c).previewError, isNull);
      });

      test('what a store left out goes with the next edit', () async {
        refuse();
        final c = await opened();
        await session(c)
            .store(_gridTable(caps, dx: 10), gridColumns: 3, gridRows: 3);
        expect(stateOf(c).workingTableGap, WarpWorkingTableGap.refused);
        session(c).gridEdited();
        expect(stateOf(c).workingTableGap, isNull);

        // Or with a preview that worked whole.
        await session(c)
            .store(_gridTable(caps, dx: 20), gridColumns: 3, gridRows: 3);
        expect(stateOf(c).workingTableGap, WarpWorkingTableGap.refused);
        projector().refusedWrite = null;
        await previewed(c, _gridTable(caps, dx: 90));
        expect(stateOf(c).workingTableGap, isNull);
      });

      group('or never answers it', () {
        void silent() {
          final next = projector().frames.length;
          for (var i = 0; i < 20; i++) {
            projector().dropFrame(next + i);
          }
        }

        test('Discard goes ahead and says what is left', () async {
          final c = await opened();
          silent();
          session(c).preview(_gridTable(caps, dx: 90));
          await pollUntil(
            () => stateOf(c).previewError != null && !isBusy(c),
            reason: 'the preview error',
          );
          expect(await session(c).resendStored(), isTrue);
          const text =
              'The projector did not answer the live preview, PC-1 may still '
              'show changes that were not stored';
          expect(stateOf(c).previewError, text);
          expect(logRows(c).first.message, text);
        });

        test('without a preview there is nothing to say', () async {
          final c = await opened();
          silent();
          final rows = logRows(c).length;
          expect(await session(c).resendStored(), isTrue);
          expect(stateOf(c).previewError, isNull);
          expect(logRows(c), hasLength(rows));
        });

        test('also when it only ever answers with an error', () async {
          final c = await opened();
          projector().refusedWrite = (base: 1, frame: 0, line: '00ERR3');
          session(c).preview(_gridTable(caps, dx: 90));
          await pollUntil(
            () => stateOf(c).previewError != null && !isBusy(c),
            reason: 'the preview error',
          );
          expect(await session(c).resendStored(), isTrue);
          // It took nothing, so it shows nothing.
          expect(stateOf(c).previewError, isNull);
        });

        test('once it took a frame, Discard waits for the answer', () async {
          final c = await opened();
          await previewed(c, _gridTable(caps, dx: 90));
          silent();
          expect(await session(c).resendStored(), isFalse);
          expect(
            stateOf(c).previewError,
            startsWith('PC-1 could not be put back on the projector.'),
          );
        });

        test('another model waits for it from the start', () async {
          fake.rawResponses['QVX:MIDS1'] = _mids;
          projector().tableBases = null;
          seed(WarpSlot.pc1, _gridTable(_caps, dx: 40), _caps);
          final c = await opened();
          silent();
          expect(await session(c).resendStored(), isFalse);
        });
      });

      test('a lost connection is none: the next preview goes out', () async {
        final c = await opened();
        projector().dropFrame(projector().frames.length + 2);
        session(c).preview(_gridTable(caps, dx: 90));
        await pollUntil(
          () => stateOf(c).previewError != null,
          reason: 'the preview error',
        );
        expect(stateOf(c).livePreviewAvailable, isTrue);
        // Half a table never becomes the picture of the simulated projector.
        expect(projector().blockOf(0x10), isNull);
        expect(await session(c).resendStored(), isTrue);
        expect(projector().blockOf(0x10), invertedStored(c));
        expect(stateOf(c).previewError, isNull);
      });
    });

    group('with a grid that folds', () {
      final caps = lookupWarpModelCaps('6a_00_26')!;
      setUp(() => beModel('RZ670', caps, _gridTable(caps, dx: 40)));

      const behind =
          'This grid folds over itself, the projector still shows the last one';

      test('the last good preview stays, the next one clears it', () async {
        final c = await opened();
        final good = _gridTable(caps, dx: 90);
        await previewed(c, good);
        session(c).preview(foldedTable(caps));
        await pollUntil(
          () => stateOf(c).previewError != null,
          reason: 'the preview error',
        );
        expect(stateOf(c).previewError, behind);
        expect(tablesWritten(0x10), 1);
        expect(projector().blockOf(0x10), invertedBlock(good, caps));

        // The cursor that follows the drag does not take it away.
        await session(c).showCursor(on: true, x: 10, y: 10);
        expect(stateOf(c).previewError, behind);

        await previewed(c, _gridTable(caps, dx: 50));
        await pollUntil(
          () => stateOf(c).previewError == null,
          reason: 'the error to go',
        );
      });

      test('it goes when the preview is off or the grid is right', () async {
        final c = await opened();
        Future<void> folds() async {
          session(c).preview(foldedTable(caps));
          await pollUntil(
            () => stateOf(c).previewError == behind,
            reason: 'the message',
          );
        }

        await folds();
        session(c).livePreviewSwitchedOff();
        expect(stateOf(c).previewError, isNull);

        await folds();
        session(c).gridChanged(() => foldedTable(caps));
        expect(stateOf(c).previewError, behind);
        session(c).gridChanged(() => _gridTable(caps, dx: 10));
        expect(stateOf(c).previewError, isNull);
        // Nothing to clear: the table is not even built.
        session(c).gridChanged(() => throw StateError('built'));
        expect(writeFrames(), isEmpty);
      });

      test('is not stored: nothing sent, no backup, the edits stay', () async {
        final c = await opened();
        final before = frames().length;
        final read = stateOf(c).table;
        await session(c).store(foldedTable(caps), gridColumns: 3, gridRows: 3);
        final s = stateOf(c);
        const message =
            'This grid folds over itself, this model cannot store it. Undo the '
            'fold.';
        expect(s.phase, WarpSessionPhase.ready);
        expect(s.previewError, message);
        expect(s.table, same(read));
        expect(s.backupTakenAt, isNull);
        expect(await backups.load('$_ip|${caps.id}', WarpSlot.pc1), isNull);
        expect(frames(), hasLength(before));
        expect(
          projector().asciiCommands.where((e) => e.startsWith('VXX:')),
          isEmpty,
        );
        expect(isBusy(c), isFalse);
        expect(
          logRows(c).first.message,
          'Free Grid PC-1 store failed, nothing was sent: the grid folds over '
          'itself',
        );

        // The cursor does not take it away, the next Store does.
        await session(c).showCursor(on: true, x: 10, y: 10);
        expect(stateOf(c).previewError, message);
        await session(c)
            .store(_gridTable(caps, dx: 50), gridColumns: 3, gridRows: 3);
        expect(stateOf(c).previewError, isNull);
        expect(stateOf(c).workingTableGap, isNull);
        expect(projector().saves, [0xE1]);
      });

      test('a backup of one is restored, and it says what is left', () async {
        final folded = foldedTable(caps);
        seed(WarpSlot.pc1, folded, caps);
        final c = await opened();
        await session(c)
            .store(_gridTable(caps, dx: 50), gridColumns: 3, gridRows: 3);
        fake.sentBinary.clear();
        await session(c).restoreBackup();
        expect(writtenTypes(), {0x42});
        expect(projector().blockOf(0x42), _blockOf(folded, caps));
        expect(projector().saves, [0xE1, 0xE1]);
        expect(stateOf(c).phase, WarpSessionPhase.ready);
        expect(stateOf(c).workingTableGap, WarpWorkingTableGap.folded);
        final row = logRows(c).first;
        expect(row.severity, LogSeverity.warning);
        expect(
          row.message,
          'Free Grid PC-1 restored from backup, but this grid folds over '
          'itself, there is no table for the picture. The picture may not '
          'match, switch the mode off and on to check it',
        );
        await session(c).reload();
        expect(stateOf(c).workingTableGap, isNull);
      });

      test('a backup without a table that does not fold says that', () async {
        final short = _shortTable(caps);
        seed(WarpSlot.pc1, short, caps);
        final c = await opened();
        await session(c).resetToNeutral(gridColumns: 3, gridRows: 3);
        expect(stateOf(c).workingTableGap, isNull);
        await session(c).restoreBackup();
        expect(projector().blockOf(0x42), _blockOf(short, caps));
        expect(stateOf(c).workingTableGap, WarpWorkingTableGap.noInverse);
        expect(
          logRows(c).first.message,
          'Free Grid PC-1 restored from backup, but this grid has no table for '
          'the picture. The picture may not match, switch the mode off and on '
          'to check it',
        );
      });

      // The first frame may have been taken, or it was.
      for (final lost in [0, 1]) {
        test('a backup of one does not cover half a working table, frame '
            '${lost + 1} lost', () async {
          final folded = foldedTable(caps);
          seed(WarpSlot.pc1, folded, caps);
          final c = await opened();
          projector().dropFrame(projector().frames.length + lost);
          await session(c)
              .store(_gridTable(caps, dx: 50), gridColumns: 3, gridRows: 3);
          expect(stateOf(c).phase, WarpSessionPhase.failed);
          fake.sentBinary.clear();
          await session(c).restoreBackup();
          expect(stateOf(c).phase, WarpSessionPhase.failed);
          expect(
            stateOf(c).failureMessage,
            'PC-1 is not complete and this backup folds over itself. Reset to '
            'neutral first, then restore.',
          );
          expect(writeFrames(), isEmpty);
          expect(projector().saves, isEmpty);

          await session(c).resetToNeutral(gridColumns: 3, gridRows: 3);
          await session(c).restoreBackup();
          expect(stateOf(c).phase, WarpSessionPhase.ready);
          expect(stateOf(c).workingTableGap, WarpWorkingTableGap.folded);
          expect(projector().saves, [0xE1, 0xE1]);
        });
      }

      test('that is stored: nothing to put back without a preview', () async {
        seed(WarpSlot.pc1, foldedTable(caps), caps);
        final c = await opened();
        final before = frames().length;
        final rows = logRows(c).length;
        expect(await session(c).resendStored(), isTrue);
        // A preview that sent nothing is none.
        session(c).preview(foldedTable(caps));
        await pollUntil(
          () => stateOf(c).previewError == behind,
          reason: 'the message',
        );
        expect(await session(c).resendStored(), isTrue);
        expect(stateOf(c).previewError, isNull);
        expect(frames(), hasLength(before));
        expect(logRows(c), hasLength(rows));

        // Read again: what an earlier preview showed is over.
        await previewed(c, _gridTable(caps, dx: 50));
        await session(c).reload();
        expect(await session(c).resendStored(), isTrue);
        expect(tablesWritten(0x10), 1);
      });

      test('that is stored: half a preview counts as one', () async {
        seed(WarpSlot.pc1, foldedTable(caps), caps);
        final c = await opened();
        projector().dropFrame(projector().frames.length + 1);
        session(c).preview(_gridTable(caps, dx: 50));
        await pollUntil(
          () => stateOf(c).previewError != null,
          reason: 'the preview error',
        );
        expect(await session(c).resendStored(), isFalse);
      });

      test('that is stored cannot be put back, and it says so', () async {
        seed(WarpSlot.pc1, foldedTable(caps), caps);
        final c = await opened();
        await previewed(c, _gridTable(caps, dx: 50));
        expect(await session(c).resendStored(), isFalse);
        expect(tablesWritten(0x10), 1);
        expect(
          stateOf(c).previewError,
          'PC-1 could not be put back on the projector. Undo the changes, or '
          'Store them.',
        );
        expect(
          logRows(c).last.message,
          'PC-1 could not be put back on the projector: the stored grid '
          'folds over itself',
        );
      });
    });
  });

  group('memories that are not there (rule A)', () {
    test(
      'a model with the inverse table, first read FF 8B: unsupported',
      () async {
        fake.rawResponses['QVX:MIDS1'] = _midsWithInverse;
        final c = await opened();
        expect(_capsWithInverse.isNoInverse, isFalse);
        expect(stateOf(c).phase, WarpSessionPhase.unsupported);
        expect(
          stateOf(c).unsupportedReason,
          WarpUnsupportedReason.notAvailable,
        );
        await expectLater(
          session(c).store(
            identityWarpTable(_capsWithInverse.geometry),
            gridColumns: 3,
            gridRows: 3,
          ),
          throwsStateError,
        );
        expect(writeFrames(), isEmpty);
      },
    );

    test(
      'a model without the inverse table, FF 8B: a neutral memory',
      () async {
        expect(_caps.isNoInverse, isTrue);
        final c = await opened();
        final s = stateOf(c);
        expect(s.phase, WarpSessionPhase.ready);
        expect(s.rawBlock, isNull);
        expect(s.readHeader, isNull);
        expect(s.readOnly, isFalse);
        expect(
          s.table!.planes.single.points,
          identityWarpTable(_caps.geometry).planes.single.points,
        );
        expect(s.controlGrid, isNotNull);
        expect(s.residual, 0);
        expect(s.undescribedDetail, isFalse);
        expect(s.gridCountsDefaulted, isTrue);
        expect(s.gridCounts, (columns: 3, rows: 3));
      },
    );

    test('FF 8B after a first good read is a neutral memory', () async {
      fake.rawResponses['QVX:MIDS1'] = _midsWithInverse;
      seed(
        WarpSlot.pc1,
        _gridTable(_capsWithInverse, dx: 10),
        _capsWithInverse,
      );
      final c = await opened();
      expect(stateOf(c).phase, WarpSessionPhase.ready);

      await session(c).selectMemory(WarpSlot.pc2);
      final s = stateOf(c);
      expect(s.phase, WarpSessionPhase.ready);
      expect(s.slot, WarpSlot.pc2);
      expect(s.rawBlock, isNull);
      expect(s.controlGrid, isNotNull);
    });
  });

  group('a table that does not fit a grid (rule B)', () {
    test('opens read-only and refuses to store', () async {
      seed(WarpSlot.pc1, _shortTable(_caps), _caps);
      final c = await opened();
      final s = stateOf(c);
      expect(s.phase, WarpSessionPhase.ready);
      expect(s.readOnly, isTrue);
      expect(s.readOnlyReason, WarpReadOnlyReason.fit);
      expect(s.table, isNotNull);
      expect(s.controlGrid, isNull);
      expect(s.residual, isNull);

      await expectLater(
        session(c).store(s.table!, gridColumns: 3, gridRows: 3),
        throwsStateError,
      );
      expect(writeFrames(), isEmpty);
    });
  });

  group('open with switchTo', () {
    List<String> gmmiWrites() => [
      for (final (_, cmd) in [...fake.sentCommands, ...fake.sentRaw])
        if (cmd.startsWith('VXX:GMMI0')) cmd,
    ];

    test('writes GMMI0 once, then loads that memory', () async {
      projector().mode = 0;
      seed(WarpSlot.pc2, _gridTable(_caps, dx: 25), _caps);
      final c = newContainer();
      keep(c);
      await session(c).open(switchTo: WarpSlot.pc2);

      expect(gmmiWrites(), ['VXX:GMMI0=+00004']);
      expect(projector().mode, 4);
      expect(stateOf(c).slot, WarpSlot.pc2);
      expect(stateOf(c).phase, WarpSessionPhase.ready);
      expect(stateOf(c).rawBlock, isNotNull);
      expect(frames().where(_isRead).map((f) => f[4]).toSet(), {0x74});
      expect(isBusy(c), isFalse);
    });

    test('does not ask for the mode: the write decides the memory', () async {
      projector().mode = 5;
      seed(WarpSlot.pc1, _gridTable(_caps), _caps);
      int modeQueries() => [
        for (final (_, cmd) in fake.sentRaw)
          if (cmd == 'QVX:GMMI0') cmd,
      ].length;
      final plain = newContainer();
      keep(plain);
      await session(plain).open();
      final withoutSwitch = modeQueries();
      expect(stateOf(plain).slot, WarpSlot.pc3, reason: 'it follows the mode');

      fake.sentRaw.clear();
      final c = newContainer();
      keep(c);
      await session(c).open(switchTo: WarpSlot.pc1);
      expect(stateOf(c).slot, WarpSlot.pc1);
      expect(projector().mode, 3, reason: 'PC-1 is mode +00003');
      expect(modeQueries(), lessThan(withoutSwitch));
    });

    test('a model that cannot be used is never written to', () async {
      fake.rawResponses['QVX:MIDS1'] = 'MIDS1=0027:00:26';
      projector().mode = 0;
      final c = newContainer();
      keep(c);
      await session(c).open(switchTo: WarpSlot.pc1);
      expect(stateOf(c).phase, WarpSessionPhase.unsupported);
      expect(gmmiWrites(), isEmpty);
      expect(projector().mode, 0);
      expect(frames(), isEmpty);
    });

    test('a model with an unsupported format is never written to', () async {
      // 0024 rows cannot hold a neutral table.
      fake.rawResponses['QVX:MIDS1'] = 'MIDS1=0024:00:30';
      final c = newContainer();
      keep(c);
      await session(c).open(switchTo: WarpSlot.pc1);
      expect(stateOf(c).unsupportedReason, WarpUnsupportedReason.format);
      expect(gmmiWrites(), isEmpty);
    });

    test('a refused switch shows nothing of what was read', () async {
      // The memory is read first (decision 14.3), then the switch is
      // refused: the read is thrown away, nothing is written.
      fake.commandSucceeds[_ip] = false;
      final c = newContainer();
      keep(c);
      await session(c).open(switchTo: WarpSlot.pc3);
      expect(stateOf(c).phase, WarpSessionPhase.failed);
      expect(stateOf(c).failureMessage, contains('PC-3'));
      expect(stateOf(c).table, isNull);
      expect(writeFrames(), isEmpty);
      expect(isBusy(c), isFalse);
    });

    test(
      'a model without memories is read first and never written to',
      () async {
        // MIDS1 0010: a model with the inverse table; its PC-1 answers FF 8B.
        fake.rawResponses['QVX:MIDS1'] = _midsWithInverse;
        projector().mode = 0;
        final c = newContainer();
        keep(c);
        var beforeSwitchCalled = false;
        await session(c).open(
          switchTo: WarpSlot.pc1,
          beforeSwitch: () async => beforeSwitchCalled = true,
        );
        expect(stateOf(c).phase, WarpSessionPhase.unsupported);
        expect(
          stateOf(c).unsupportedReason,
          WarpUnsupportedReason.notAvailable,
        );
        expect(gmmiWrites(), isEmpty);
        expect(projector().mode, 0);
        expect(beforeSwitchCalled, isFalse, reason: 'nothing is written first');
        expect(writeFrames(), isEmpty);
      },
    );

    test('the memory read before the switch is the one shown', () async {
      projector().mode = 0;
      seed(WarpSlot.pc2, _gridTable(_caps, dx: 33), _caps);
      final c = newContainer();
      keep(c);
      final order = <String>[];
      await session(c).open(
        switchTo: WarpSlot.pc2,
        beforeSwitch: () async => order.add('before'),
      );
      expect(order, ['before']);
      expect(stateOf(c).phase, WarpSessionPhase.ready);
      expect(stateOf(c).rawBlock, _blockOf(_gridTable(_caps, dx: 33), _caps));
      // One read of the memory only: no second one after the switch.
      expect(frames().where(_isRead).map((f) => f[4]).toSet(), {0x74});
      expect(
        [
          for (final (_, cmd) in fake.sentRaw)
            if (cmd == 'QVX:GMMI0') cmd,
        ],
        hasLength(1),
        reason: 'a single pass over the memory (each one asks the mode)',
      );
    });

    test('opening again forgets the memory it held', () async {
      seed(WarpSlot.pc1, _gridTable(_caps, dx: 10), _caps);
      final c = await opened();
      expect(stateOf(c).table, isNotNull);
      final held = Completer<void>();
      fake.holdBinary[_ip] = held;
      final again = session(c).open(switchTo: WarpSlot.pc1);
      await pollUntil(
        () => stateOf(c).phase == WarpSessionPhase.loading,
        reason: 'the session to enter the loading phase',
      );
      expect(stateOf(c).table, isNull);
      expect(stateOf(c).controlGrid, isNull);
      held.complete();
      await again;
      expect(stateOf(c).phase, WarpSessionPhase.ready);
    });
  });

  group('takesBackupOnNextWrite', () {
    setUp(() => seed(WarpSlot.pc1, _gridTable(_caps), _caps));

    test('is true until the memory has been written in this session', () async {
      final c = await opened();
      expect(session(c).takesBackupOnNextWrite(), isTrue);
      await session(c)
          .store(_gridTable(_caps, dx: 5), gridColumns: 3, gridRows: 3);
      expect(session(c).takesBackupOnNextWrite(), isFalse);
      await session(c).reload();
      expect(session(c).takesBackupOnNextWrite(), isFalse);
    });

    test('is per memory', () async {
      seed(WarpSlot.pc2, _gridTable(_caps), _caps);
      final c = await opened();
      await session(c).resetToNeutral(gridColumns: 3, gridRows: 3);
      expect(session(c).takesBackupOnNextWrite(), isFalse);
      await session(c).selectMemory(WarpSlot.pc2);
      expect(session(c).takesBackupOnNextWrite(), isTrue);
    });

    test('a failed backup does not count as one', () async {
      final c = await opened(store: _FailingBackups(backups.root));
      await session(c)
          .store(_gridTable(_caps, dx: 5), gridColumns: 3, gridRows: 3);
      expect(stateOf(c).phase, WarpSessionPhase.failed);
      expect(session(c).takesBackupOnNextWrite(), isTrue);
    });
  });

  group('selectMemory', () {
    test('switches the projector to the memory, then reads it', () async {
      seed(WarpSlot.pc3, _gridTable(_caps, dx: 30), _caps);
      final c = await opened();
      fake.sentBinary.clear();
      await session(c).selectMemory(WarpSlot.pc3);

      expect(fake.sentCommands, [(_ip, 'VXX:GMMI0=+00005')]);
      expect(projector().mode, 5);
      expect(stateOf(c).slot, WarpSlot.pc3);
      expect(stateOf(c).phase, WarpSessionPhase.ready);
      expect(stateOf(c).rawBlock, isNotNull);
      expect(frames().where(_isRead).map((f) => f[4]).toSet(), {0x76});
    });

    test(
      'a refused switch leaves nothing of the old memory to write',
      () async {
        seed(WarpSlot.pc1, _gridTable(_caps), _caps);
        final c = await opened();
        fake.commandSucceeds[_ip] = false;
        await session(c).selectMemory(WarpSlot.pc2);
        expect(stateOf(c).phase, WarpSessionPhase.failed);
        expect(stateOf(c).slot, WarpSlot.pc2);
        expect(stateOf(c).table, isNull);
        await expectLater(
          session(c).store(_gridTable(_caps), gridColumns: 3, gridRows: 3),
          throwsStateError,
        );
      },
    );
  });

  group('store', () {
    late WarpTable original;
    late Uint8List originalBlock;

    setUp(() {
      original = _gridTable(_caps, dx: 40);
      originalBlock = _blockOf(original, _caps);
      seed(WarpSlot.pc1, original, _caps);
      projector().storedTimes[1] = '20260101120000';
      projector().gridCounts[1] = '5:5';
    });

    test('the backup is on disk before the first frame', () async {
      final c = await opened();
      final gate = Completer<void>();
      fake.holdBinary[_ip] = gate;
      final done = session(c)
          .store(_gridTable(_caps, dx: -60), gridColumns: 4, gridRows: 3);
      await pollUntil(
        () => writeFrames().isNotEmpty,
        reason: 'the first write frame to be sent',
      );

      final backup = await storedBackup(WarpSlot.pc1);
      expect(backup, isNotNull, reason: 'saved while the first frame waits');
      expect(backup!.block, originalBlock);
      expect(backup.type, 0x72);
      expect(backup.method, 0);
      expect(backup.modelId, '001c_00_26');
      expect(backup.gridColumns, 5);
      expect(backup.gridRows, 5);
      expect(backup.storedAt, DateTime.utc(2026, 1, 1, 12));
      expect(stateOf(c).phase, WarpSessionPhase.storing);
      expect(isBusy(c), isTrue, reason: 'the poll stays off during a transfer');

      gate.complete();
      await done;
      expect(stateOf(c).phase, WarpSessionPhase.ready);
      expect(stateOf(c).backupTakenAt, backup.takenAt);
      expect(isBusy(c), isFalse);
    });

    test('a store sends the frames, SAVE and both values', () async {
      final c = await opened();
      final next = _gridTable(_caps, dx: -60);
      // The stored time is kept in whole seconds, as the projector keeps it.
      final now = DateTime.now().toUtc();
      final before = DateTime.utc(
        now.year,
        now.month,
        now.day,
        now.hour,
        now.minute,
        now.second,
      );
      await session(c).store(next, gridColumns: 4, gridRows: 3);

      final s = stateOf(c);
      expect(s.phase, WarpSessionPhase.ready);
      expect(s.table, same(next));
      expect(s.gridCounts, (columns: 4, rows: 3));
      expect(s.gridCountsDefaulted, isFalse);
      expect(s.lastStoreIncomplete, isFalse);
      expect(s.storedAt!.isBefore(before), isFalse);
      expect(projector().saves, [0xE1]);
      expect(projector().gridCounts[1], '4:3');
      expect(projector().blockOf(0x72), _blockOf(next, _caps));
      expect(projector().blockOf(0x82), isNotNull);
    });

    test('progress runs to the total', () async {
      final c = await opened();
      final seen = <(int, int)>[];
      c.listen(warpEditSessionProvider(_id), (_, next) {
        if (next.phase == WarpSessionPhase.storing) {
          seen.add((next.progressDone, next.progressTotal));
        }
      });
      await session(c)
          .store(_gridTable(_caps, dx: -60), gridColumns: 4, gridRows: 3);
      expect(seen.last.$2, greaterThan(3));
      expect(seen.last.$1, seen.last.$2);
      for (var i = 1; i < seen.length; i++) {
        expect(seen[i].$1, greaterThanOrEqualTo(seen[i - 1].$1));
      }
      expect(stateOf(c).progressDone, 0);
    });

    test('a second store of the session keeps the first backup', () async {
      final c = await opened();
      await session(c)
          .store(_gridTable(_caps, dx: -60), gridColumns: 4, gridRows: 3);
      final first = (await storedBackup(WarpSlot.pc1))!;
      await session(c)
          .store(_gridTable(_caps, dx: 90), gridColumns: 4, gridRows: 3);
      final second = (await storedBackup(WarpSlot.pc1))!;
      expect(second.takenAt, first.takenAt);
      expect(second.block, originalBlock);
    });

    test('a Reload does not make the next store take a new backup', () async {
      final c = await opened();
      await session(c)
          .store(_gridTable(_caps, dx: -60), gridColumns: 4, gridRows: 3);
      final first = (await storedBackup(WarpSlot.pc1))!;
      await session(c).reload();
      await session(c)
          .store(_gridTable(_caps, dx: 90), gridColumns: 4, gridRows: 3);
      expect((await storedBackup(WarpSlot.pc1))!.takenAt, first.takenAt);
    });

    test('the first store of a new session replaces the backup', () async {
      final c1 = await opened();
      final firstTable = _gridTable(_caps, dx: -60);
      await session(c1).store(firstTable, gridColumns: 4, gridRows: 3);
      final first = (await storedBackup(WarpSlot.pc1))!;

      final c2 = await opened();
      expect(stateOf(c2).backupTakenAt, first.takenAt);
      await session(c2)
          .store(_gridTable(_caps, dx: 90), gridColumns: 4, gridRows: 3);
      final second = (await storedBackup(WarpSlot.pc1))!;
      expect(second.takenAt, isNot(first.takenAt));
      expect(second.block, _blockOf(firstTable, _caps));
      expect(second.gridColumns, 4);
      expect(second.gridRows, 3);
    });

    test('each memory gets its backup at its first write', () async {
      seed(WarpSlot.pc2, _gridTable(_caps, dx: 10), _caps);
      final c = await opened();
      await session(c)
          .store(_gridTable(_caps, dx: -60), gridColumns: 3, gridRows: 3);
      await session(c).selectMemory(WarpSlot.pc2);
      expect(stateOf(c).backupTakenAt, isNull);
      await session(c)
          .store(_gridTable(_caps, dx: 50), gridColumns: 3, gridRows: 3);
      expect((await storedBackup(WarpSlot.pc2))!.block, isNotEmpty);
      expect(stateOf(c).backupTakenAt, isNotNull);
    });

    test('an empty memory is backed up as the neutral table', () async {
      projector().blocks.clear();
      projector().gridCounts.clear();
      projector().storedTimes.clear();
      final c = await opened();
      expect(stateOf(c).rawBlock, isNull);
      await session(c)
          .store(_gridTable(_caps, dx: -60), gridColumns: 4, gridRows: 3);
      final backup = (await storedBackup(WarpSlot.pc1))!;
      expect(backup.block, _blockOf(identityWarpTable(_caps.geometry), _caps));
      expect(backup.type, 0x72);
      expect(backup.method, warpMethodFull);
      expect(backup.gridColumns, isNull);
      expect(backup.storedAt, isNull);
    });

    test('a backup that cannot be saved stops everything', () async {
      final c = await opened(store: _FailingBackups(backups.root));
      await session(c)
          .store(_gridTable(_caps, dx: -60), gridColumns: 4, gridRows: 3);
      expect(stateOf(c).phase, WarpSessionPhase.failed);
      expect(stateOf(c).failureMessage, contains('nothing was sent'));
      expect(stateOf(c).failureMessage, endsWith('Try again.'));
      expect(stateOf(c).failureDetail, contains('backup'));
      expect(writeFrames(), isEmpty);
      expect(frames().where(_isSave), isEmpty);
      expect(isBusy(c), isFalse);
      expect(logRows(c).first.severity, LogSeverity.error);
      expect(logRows(c).first.message, contains('nothing was sent'));
    });

    test('a backup that is held stops everything', () async {
      final path =
          '${backups.root.path}${Platform.pathSeparator}'
          '${_ip}_${_caps.id}_pc1.json';
      backups.root.createSync(recursive: true);
      File(path).writeAsStringSync('an earlier backup');

      await HeldConfigFile(path).run(() async {
        final c = await opened();
        await session(c)
            .store(_gridTable(_caps, dx: -60), gridColumns: 4, gridRows: 3);

        expect(stateOf(c).phase, WarpSessionPhase.failed);
        expect(stateOf(c).failureMessage, contains('nothing was sent'));
        expect(stateOf(c).failureDetail, contains('backup'));
        expect(isBusy(c), isFalse);
      });

      expect(writeFrames(), isEmpty);
      expect(frames().where(_isSave), isEmpty);
      expect(File(path).readAsStringSync(), 'an earlier backup');
    });

    test('a projector that stays busy for 3 s fails the store', () async {
      final c = await opened();
      final workspace = c.read(workspaceProvider.notifier);
      expect(workspace.claimNodeForExternalPoll(_id), isTrue);
      fakeAsync((async) {
        final done = session(c)
            .store(_gridTable(_caps, dx: -60), gridColumns: 4, gridRows: 3);
        async.elapse(const Duration(seconds: 2));
        expect(stateOf(c).phase, WarpSessionPhase.storing);
        async.elapse(const Duration(seconds: 2));
        unawaited(done);
        expect(stateOf(c).phase, WarpSessionPhase.failed);
        expect(
          stateOf(c).failureMessage,
          'Storing PC-1 failed, nothing was sent. Try again.',
        );
        expect(stateOf(c).failureDetail, 'Projector busy, try again');
      });
      expect(writeFrames(), isEmpty);
      expect(await storedBackup(WarpSlot.pc1), isNull);
      workspace.releaseNodeFromExternalPoll(_id);
      expect(isBusy(c), isFalse);
    });

    test('FF on the third frame: failed, no SAVE, claim released', () async {
      final c = await opened();
      projector().failFrame(projector().frames.length + 2, 0x8B);
      await session(c)
          .store(_gridTable(_caps, dx: -60), gridColumns: 4, gridRows: 3);
      final s = stateOf(c);
      expect(s.phase, WarpSessionPhase.failed);
      expect(s.failureMessage, contains('step 3 of'));
      // One line that ends with what to do, no hex code in it.
      expect(
        s.failureMessage,
        endsWith('Store again, or Reload to see what it holds.'),
      );
      expect(s.failureMessage, isNot(contains('0x')));
      expect(s.failureDetail, isNotNull);
      expect(frames().where(_isSave), isEmpty);
      expect(projector().saves, isEmpty);
      expect(projector().gridCounts[1], '5:5');
      expect(isBusy(c), isFalse);
      expect(s.table, same(stateOf(c).table));
      expect(s.backupTakenAt, isNotNull, reason: 'the backup was taken');

      final row = logRows(c).first;
      expect(row.severity, LogSeverity.error);
      expect(
        row.message,
        startsWith('Free Grid PC-1 store failed at step 3 of'),
      );
      expect(row.projectorIp, _ip);

      await session(c).reload();
      expect(stateOf(c).phase, WarpSessionPhase.ready);
    });

    test('a node out of range sends nothing and keeps the backup', () async {
      final c = await opened();
      final plane = _gridTable(_caps).planes.single;
      final points = Float64List.fromList(plane.points)..[0] = 9000;
      final bad = WarpTable(
        columns: plane.columns,
        rows: plane.rows,
        header: original.header,
        planes: [
          WarpPlane(
            name: 'W',
            columns: plane.columns,
            rows: plane.rows,
            points: points,
          ),
        ],
      );
      await session(c).store(bad, gridColumns: 3, gridRows: 3);

      expect(stateOf(c).phase, WarpSessionPhase.failed);
      expect(stateOf(c).failureDetail, contains('out of range'));
      expect(stateOf(c).failureMessage, contains('nothing was sent'));
      expect(writeFrames(), isEmpty);
      expect(await storedBackup(WarpSlot.pc1), isNull);
      expect(isBusy(c), isFalse);
    });

    test('a failed time write is a stored table, flagged incomplete', () async {
      projector().droppedAscii.add('VXX:GDTS1');
      final c = await opened();
      await session(c)
          .store(_gridTable(_caps, dx: -60), gridColumns: 4, gridRows: 3);
      final s = stateOf(c);
      expect(s.phase, WarpSessionPhase.ready);
      expect(s.lastStoreIncomplete, isTrue);
      expect(
        s.storedAt,
        DateTime.utc(2026, 1, 1, 12),
        reason: 'the time in the projector is still the old one',
      );
      expect(s.gridCounts, (columns: 4, rows: 3));
      expect(projector().saves, [0xE1]);
      expect(logRows(c).first.severity, LogSeverity.warning);

      await session(c).reload();
      expect(stateOf(c).lastStoreIncomplete, isFalse);
    });

    test('a second transfer is refused while one runs', () async {
      final c = await opened();
      fake.holdBinary[_ip] = Completer<void>();
      final done = session(c)
          .store(_gridTable(_caps, dx: -60), gridColumns: 4, gridRows: 3);
      await expectLater(
        session(c).store(_gridTable(_caps), gridColumns: 3, gridRows: 3),
        throwsStateError,
      );
      fake.holdBinary[_ip]!.complete();
      await done;
    });

    test(
      'closing the editor mid-transfer finishes it without a state write',
      () async {
        final c = newContainer();
        final sub = keep(c);
        await session(c).open();
        final gate = Completer<void>();
        fake.holdBinary[_ip] = gate;
        final done = session(c)
            .store(_gridTable(_caps, dx: -60), gridColumns: 4, gridRows: 3);
        await pollUntil(
          () => writeFrames().isNotEmpty,
          reason: 'the first write frame to be sent',
        );
        sub.close();
        await Future<void>.delayed(Duration.zero);
        gate.complete();
        await done;

        expect(projector().saves, [
          0xE1,
        ], reason: 'the memory is not left half written');
        expect(isBusy(c), isFalse);
        expect(logRows(c).single.message, 'Free Grid PC-1 stored');
      },
    );

    test('a successful store is one row in the event log', () async {
      final c = await opened();
      await session(c)
          .store(_gridTable(_caps, dx: -60), gridColumns: 4, gridRows: 3);
      final rows = logRows(c);
      expect(rows, hasLength(1));
      expect(rows.single.severity, LogSeverity.success);
      expect(rows.single.message, 'Free Grid PC-1 stored');
      expect(rows.single.projectorIp, _ip);
      expect(rows.single.projectorName, 'Proj 1');
      expect(rows.single.type, LogEventType.command);
    });
  });

  // The neutral table of these rows is out of range for their own bits (the
  // outer nodes reach 3840 px, a table of 4 bits holds up to 3072), so the
  // format is not understood and the models are left alone.
  group('a model whose neutral table the format cannot hold', () {
    const unsupportedIds = {
      '0018_00_30': 'MIDS1=0024:00:30',
      '0018_01_30': 'MIDS1=0024:01:30',
      '0018_02_30': 'MIDS1=0024:02:30',
      '001b_00_24': 'MIDS1=0027:00:24',
      '001b_01_24': 'MIDS1=0027:01:24',
    };

    for (final MapEntry(key: id, value: mids) in unsupportedIds.entries) {
      test('$id is unsupported and gets no read', () async {
        fake.rawResponses['QVX:MIDS1'] = mids;
        final c = await opened();
        expect(stateOf(c).caps!.id, id);
        expect(stateOf(c).phase, WarpSessionPhase.unsupported);
        expect(stateOf(c).unsupportedReason, WarpUnsupportedReason.format);
        expect(fake.sentBinary, isEmpty);
        expect(fake.sentRaw.map((r) => r.$2), ['QVX:MIDS1']);
        expect(isBusy(c), isFalse);
        await expectLater(
          session(c).resetToNeutral(gridColumns: 3, gridRows: 3),
          throwsStateError,
        );
      });
    }

    test('the RQ25K and the RZ34KE rows are still supported', () async {
      for (final (mids, id) in [
        ('MIDS1=0028:00:26', '001c_00_26'),
        ('MIDS1=0022:00:26', '0016_00_26'),
      ]) {
        fake.rawResponses['QVX:MIDS1'] = mids;
        final c = await opened();
        expect(stateOf(c).caps!.id, id);
        expect(stateOf(c).phase, WarpSessionPhase.ready);
      }
    });

    test('exactly these rows of the table are unsupported', () {
      expect({
        for (final caps in warpModelCapsTable.values)
          if (!warpModelSupported(caps)) caps.id,
      }, unsupportedIds.keys.toSet());
    });
  });

  group('restoreBackup', () {
    late WarpTable original;

    setUp(() {
      original = _gridTable(_caps, dx: 40);
      seed(WarpSlot.pc1, original, _caps);
      projector().storedTimes[1] = '20260101120000';
      projector().gridCounts[1] = '5:5';
    });

    test('writes the backup through the store sequence', () async {
      final c = await opened();
      await session(c)
          .store(_gridTable(_caps, dx: -60), gridColumns: 4, gridRows: 3);
      final backup = (await storedBackup(WarpSlot.pc1))!;
      final mark = fake.sentBinary.length;
      fake.sentRaw.clear();

      await session(c).restoreBackup();

      final sent = [for (final (_, f) in fake.sentBinary.skip(mark)) f];
      final writes = sent.where(_isWrite).toList();
      expect(writes.first[6], 0x82, reason: 'the FPGA table goes first');
      expect(writes.map((f) => f[6]).toSet(), {0x82, 0x72});
      expect(sent.where(_isSave), hasLength(1));
      expect(projector().blockOf(0x72), backup.block);
      expect(projector().storedTimes[1], '20260101120000');
      expect(projector().gridCounts[1], '5:5');
      expect(
        fake.sentRaw.map((r) => r.$2),
        contains('QVX:GMMI0'),
        reason: 'the memory is read again',
      );

      final s = stateOf(c);
      expect(s.phase, WarpSessionPhase.ready);
      expect(s.rawBlock, backup.block);
      expect(s.storedAt, DateTime.utc(2026, 1, 1, 12));
      expect(s.gridCounts, (columns: 5, rows: 5));
      expect(s.lastStoreIncomplete, isFalse);
      expect(isBusy(c), isFalse);

      final after = (await storedBackup(WarpSlot.pc1))!;
      expect(after.takenAt, backup.takenAt, reason: 'no new backup');
      expect(after.block, backup.block);

      final row = logRows(c).first;
      expect(row.severity, LogSeverity.success);
      expect(row.message, 'Free Grid PC-1 restored from backup');
    });

    test('the default 3 x 3 stands in for unknown counts', () async {
      projector().gridCounts.clear();
      final c = await opened();
      await session(c)
          .store(_gridTable(_caps, dx: -60), gridColumns: 4, gridRows: 3);
      expect((await storedBackup(WarpSlot.pc1))!.gridColumns, isNull);
      await session(c).restoreBackup();
      expect(projector().gridCounts[1], '3:3');
    });

    test('is refused without a backup', () async {
      final c = await opened();
      await expectLater(session(c).restoreBackup(), throwsStateError);
      expect(writeFrames(), isEmpty);
      expect(stateOf(c).phase, WarpSessionPhase.ready);
    });

    test('a failure is a row with its step', () async {
      final c = await opened();
      await session(c)
          .store(_gridTable(_caps, dx: -60), gridColumns: 4, gridRows: 3);
      projector().failFrame(projector().frames.length + 1, 0x8C);
      await session(c).restoreBackup();
      expect(stateOf(c).phase, WarpSessionPhase.failed);
      expect(stateOf(c).failureMessage, contains('Restoring PC-1 failed'));
      final row = logRows(c).first;
      expect(row.severity, LogSeverity.error);
      expect(
        row.message,
        startsWith('Free Grid PC-1 restore failed at step 2'),
      );
    });
  });

  group('a write that did not finish', () {
    late Uint8List originalBlock;

    setUp(() {
      final original = _gridTable(_caps, dx: 40);
      originalBlock = _blockOf(original, _caps);
      seed(WarpSlot.pc1, original, _caps);
      projector().storedTimes[1] = '20260101120000';
      projector().gridCounts[1] = '5:5';
    });

    String backupPath([WarpSlot slot = WarpSlot.pc1]) =>
        '${backups.root.path}${Platform.pathSeparator}'
        '${_ip}_${_caps.id}_${slot.name}.json';

    Map<String, Object?> backupJson([WarpSlot slot = WarpSlot.pc1]) =>
        jsonDecode(File(backupPath(slot)).readAsStringSync())
            as Map<String, Object?>;

    bool marked([WarpSlot slot = WarpSlot.pc1]) =>
        backupJson(slot)['writeUnfinished'] == true;

    Future<void> store(ProviderContainer c, {double dx = -60}) =>
        session(c)
            .store(_gridTable(_caps, dx: dx), gridColumns: 4, gridRows: 3);

    void failThirdFrame() =>
        projector().failFrame(projector().frames.length + 2, 0x8B);

    // What the projector holds after a write that was cut off is not known.
    void halfWritten() => seed(WarpSlot.pc1, _gridTable(_caps, dx: 7), _caps);

    /// A session whose Store stops half way, and the backup it took.
    Future<WarpBackup> stopHalfWay() async {
      final c = await opened();
      failThirdFrame();
      await store(c);
      expect(stateOf(c).phase, WarpSessionPhase.failed);
      halfWritten();
      return (await storedBackup(WarpSlot.pc1))!;
    }

    /// The next Store of a new session (as after a restart) keeps [first],
    /// and Restore brings exactly it back.
    Future<void> expectKept(WarpBackup first) async {
      final c = await opened();
      expect(stateOf(c).backupTakenAt, first.takenAt);
      expect(session(c).takesBackupOnNextWrite(), isFalse);

      await store(c, dx: 90);
      expect(stateOf(c).phase, WarpSessionPhase.ready);
      expect(stateOf(c).backupTakenAt, first.takenAt);
      final kept = (await storedBackup(WarpSlot.pc1))!;
      expect(kept.takenAt, first.takenAt);
      expect(kept.block, originalBlock);
      expect(marked(), isFalse);

      await session(c).restoreBackup();
      expect(projector().blockOf(0x72), originalBlock);
    }

    test('a Store that stopped: the next one keeps the backup', () async {
      final first = await stopHalfWay();
      expect(marked(), isTrue);
      await expectKept(first);
    });

    test('a Reset that stopped keeps it too', () async {
      final c = await opened();
      failThirdFrame();
      await session(c).resetToNeutral(gridColumns: 3, gridRows: 3);
      expect(stateOf(c).phase, WarpSessionPhase.failed);
      halfWritten();
      expect(marked(), isTrue);
      await expectKept((await storedBackup(WarpSlot.pc1))!);
    });

    test('a Restore that stopped keeps it too', () async {
      final c = await opened();
      await store(c);
      final first = (await storedBackup(WarpSlot.pc1))!;
      failThirdFrame();
      await session(c).restoreBackup();
      expect(stateOf(c).phase, WarpSessionPhase.failed);
      halfWritten();
      expect(marked(), isTrue);
      await expectKept(first);
    });

    /// A session that did not write yet, with the backup of an earlier one.
    Future<(ProviderContainer, WarpBackup)> openedAfterAStore({
      WarpBackupStore? backupStore,
    }) async {
      await store(await opened());
      final c = await opened(store: backupStore);
      expect(session(c).takesBackupOnNextWrite(), isTrue);
      return (c, (await storedBackup(WarpSlot.pc1))!);
    }

    test('a stopped Restore, no reload: the backup is kept', () async {
      final (c, first) = await openedAfterAStore();
      failThirdFrame();
      await session(c).restoreBackup();
      expect(stateOf(c).phase, WarpSessionPhase.failed);
      expect(session(c).takesBackupOnNextWrite(), isFalse);

      await store(c, dx: 90);
      final kept = (await storedBackup(WarpSlot.pc1))!;
      expect(kept.takenAt, first.takenAt);
      expect(kept.block, originalBlock);
    });

    test('a finished Restore: the next Store takes a new backup', () async {
      final (c, first) = await openedAfterAStore();
      await session(c).restoreBackup();
      expect(session(c).takesBackupOnNextWrite(), isTrue);

      await store(c, dx: 90);
      final next = (await storedBackup(WarpSlot.pc1))!;
      expect(next.takenAt, isNot(first.takenAt));
      expect(next.block, originalBlock, reason: 'what was restored');
    });

    test('a Restore whose mark stays on disk: the backup is kept', () async {
      // The mark is saved, taking it off fails.
      final limited = _LimitedBackups(backups.root);
      final (c, _) = await openedAfterAStore(backupStore: limited);
      limited.savesLeft = 1;
      await session(c).restoreBackup();

      expect(marked(), isTrue);
      expect(session(c).takesBackupOnNextWrite(), isFalse);
    });

    test('a later Store of a session marks it again', () async {
      final c = await opened();
      await store(c);
      expect(marked(), isFalse);
      final done = backupJson();
      failThirdFrame();
      await store(c, dx: 90);
      halfWritten();

      expect(marked(), isTrue);
      expect(
        backupJson()..remove('writeUnfinished'),
        done..remove('writeUnfinished'),
        reason: 'only the mark changes',
      );
      await expectKept((await storedBackup(WarpSlot.pc1))!);
    });

    test('the mark is on disk before the first frame', () async {
      final c = await opened();

      Future<void> expectMarked(Future<void> Function() write) async {
        final gate = fake.holdBinary[_ip] = Completer<void>();
        final sent = writeFrames().length;
        final done = write();
        await pollUntil(
          () => writeFrames().length > sent,
          reason: 'the first write frame to be sent',
        );
        expect(marked(), isTrue);
        gate.complete();
        await done;
        fake.holdBinary.remove(_ip);
        expect(marked(), isFalse);
      }

      await expectMarked(() => store(c));
      await expectMarked(() => store(c, dx: 90));
      await expectMarked(session(c).restoreBackup);
      await expectMarked(
        () => session(c).resetToNeutral(gridColumns: 3, gridRows: 3),
      );
    });

    test('after a finished Store the next session takes a new one', () async {
      await stopHalfWay();
      final c2 = await opened();
      await store(c2, dx: 90);
      final written = projector().blockOf(0x72);

      final c3 = await opened();
      expect(session(c3).takesBackupOnNextWrite(), isTrue);
      await store(c3);
      expect((await storedBackup(WarpSlot.pc1))!.block, written);
    });

    test('only the stored time failed: the write is finished', () async {
      final c = await opened();
      fake.workerDiesOn = 'VXX:GDTS1';
      await store(c);

      expect(projector().saves, [0xE1]);
      expect(projector().gridCounts[1], '4:3');
      expect(stateOf(c).phase, WarpSessionPhase.ready);
      expect(stateOf(c).lastStoreIncomplete, isTrue);
      expect(marked(), isFalse);
      expect(logRows(c).first.severity, LogSeverity.warning);
      expect(logRows(c).first.message, contains('Protocol worker exited'));
    });

    test('a first frame without an answer leaves the mark', () async {
      final c = await opened();
      projector().dropFrame(projector().frames.length);
      await store(c);
      expect(stateOf(c).phase, WarpSessionPhase.failed);
      expect(marked(), isTrue);
    });

    // A table with another number of planes than the one read is refused
    // before the first frame, after the backup was taken.
    Future<void> sendNothing(ProviderContainer c) async {
      final sent = writeFrames().length;
      await session(c).store(
        identityWarpTable(_caps.geometry, planes: 3),
        gridColumns: 3,
        gridRows: 3,
      );
      expect(stateOf(c).failureMessage, contains('nothing was sent'));
      expect(writeFrames(), hasLength(sent));
    }

    test('a write that sent nothing leaves no mark', () async {
      final c = await opened();
      await sendNothing(c);
      expect(marked(), isFalse);
      expect((await storedBackup(WarpSlot.pc1))!.block, originalBlock);
    });

    test('a write that sent nothing leaves the mark that was there', () async {
      await stopHalfWay();
      final c = await opened();
      await sendNothing(c);
      expect(marked(), isTrue);
    });

    Future<void> closeDuringStore({required bool fails}) async {
      final c = newContainer();
      final sub = keep(c);
      await session(c).open();
      final gate = fake.holdBinary[_ip] = Completer<void>();
      if (fails) failThirdFrame();
      final done = store(c);
      await pollUntil(
        () => writeFrames().isNotEmpty,
        reason: 'the first write frame to be sent',
      );
      sub.close();
      await Future<void>.delayed(Duration.zero);
      gate.complete();
      await done;
    }

    test('closed while the Store runs: finished takes the mark off', () async {
      await closeDuringStore(fails: false);
      expect(projector().saves, [0xE1]);
      expect(marked(), isFalse);
    });

    test('closed while the Store runs: failed leaves it', () async {
      await closeDuringStore(fails: true);
      expect(projector().saves, isEmpty);
      expect(marked(), isTrue);
    });

    test('held at load and free at the Store: it is kept', () async {
      projector()
        ..blocks.clear()
        ..storedTimes.clear();
      final c1 = await opened();
      failThirdFrame();
      await store(c1);
      final first = (await storedBackup(WarpSlot.pc1))!;
      halfWritten();
      projector().storedTimes[1] = '20260101120000';

      final lock = HeldConfigFile(backupPath());
      final c = await lock.run(opened);
      expect(stateOf(c).backupTakenAt, isNull);
      lock.release();
      await store(c, dx: 90);

      expect(stateOf(c).phase, WarpSessionPhase.ready);
      expect(stateOf(c).backupTakenAt, first.takenAt);
      expect(stateOf(c).backupOfUnstored, isTrue);
      expect(session(c).takesBackupOnNextWrite(), isFalse);
      expect((await storedBackup(WarpSlot.pc1))!.block, first.block);
    });

    test('a damaged one cannot be kept: a new one is taken', () async {
      await stopHalfWay();
      File(backupPath()).writeAsStringSync('{damaged');
      final half = projector().blockOf(0x72);

      final c = await opened();
      await store(c, dx: 90);

      expect((await storedBackup(WarpSlot.pc1))!.block, half);
      expect(
        backups.root.listSync().where((e) => e.path.contains('.bad-')),
        hasLength(1),
      );
    });

    test('a backup that went missing is written again', () async {
      final c = await opened();
      await store(c);
      final first = (await storedBackup(WarpSlot.pc1))!;
      File(backupPath()).deleteSync();
      failThirdFrame();
      await store(c, dx: 90);

      expect(marked(), isTrue);
      final again = (await storedBackup(WarpSlot.pc1))!;
      expect(again.takenAt, first.takenAt);
      expect(again.block, originalBlock);
    });

    test('a failed Store on PC-1 says nothing about PC-2', () async {
      await stopHalfWay();
      seed(WarpSlot.pc2, _gridTable(_caps, dx: 10), _caps);
      final c1 = await opened();
      await session(c1).selectMemory(WarpSlot.pc2);
      expect(session(c1).takesBackupOnNextWrite(), isTrue);
      await store(c1);
      final first = (await storedBackup(WarpSlot.pc2))!;
      expect(marked(WarpSlot.pc2), isFalse);

      final c2 = await opened();
      await store(c2, dx: 90);
      expect((await storedBackup(WarpSlot.pc2))!.takenAt, isNot(first.takenAt));
      expect(marked(), isTrue);
    });

    test('a file without the mark is replaced as before', () async {
      final c1 = await opened();
      await store(c1);
      final json = backupJson()..remove('writeUnfinished');
      File(backupPath()).writeAsStringSync(jsonEncode(json));
      final written = projector().blockOf(0x72);

      final c2 = await opened();
      expect(session(c2).takesBackupOnNextWrite(), isTrue);
      await store(c2, dx: 90);
      expect((await storedBackup(WarpSlot.pc1))!.block, written);
    });

    test('a mark that cannot be set: nothing is sent', () async {
      final store0 = _LimitedBackups(backups.root);
      final c = await opened(store: store0);
      await store(c);
      final sent = writeFrames().length;
      store0.savesLeft = 0;

      for (final write in [
        () => store(c, dx: 90),
        session(c).restoreBackup,
        () => session(c).resetToNeutral(gridColumns: 3, gridRows: 3),
      ]) {
        await write();
        expect(stateOf(c).phase, WarpSessionPhase.failed);
        expect(stateOf(c).failureMessage, contains('nothing was sent'));
        expect(stateOf(c).failureDetail, contains('backup'));
      }
      expect(writeFrames(), hasLength(sent));
    });

    test('a mark that cannot be taken off: done, and a log line', () async {
      final warned = <String>[];
      AppLog.debugOnWarn = warned.add;
      addTearDown(() => AppLog.debugOnWarn = null);
      final c = await opened(
        store: _LimitedBackups(backups.root)..savesLeft = 1,
      );
      await store(c);

      expect(stateOf(c).phase, WarpSessionPhase.ready);
      expect(logRows(c).first.severity, LogSeverity.success);
      expect(warned.single, contains('PC-1'));
      expect(marked(), isTrue);
    });
  });

  group('resetToNeutral', () {
    test('writes a neutral table, backed up like any first write', () async {
      final original = _gridTable(_caps, dx: 40);
      seed(WarpSlot.pc1, original, _caps);
      final c = await opened();
      await session(c).resetToNeutral(gridColumns: 3, gridRows: 3);

      final written = decodeTable(
        projector().blockOf(0x72)!,
        WarpEncoding.triple,
        _caps.bits,
      );
      expect(
        written.planes.single.points,
        identityWarpTable(_caps.geometry).planes.single.points,
      );
      expect(projector().saves, [0xE1]);
      expect(
        (await storedBackup(WarpSlot.pc1))!.block,
        _blockOf(original, _caps),
      );
      expect(stateOf(c).phase, WarpSessionPhase.ready);
      expect(logRows(c).first.message, 'Free Grid PC-1 reset to neutral');
    });

    test('is allowed for a read-only memory', () async {
      seed(WarpSlot.pc1, _shortTable(_caps), _caps);
      final c = await opened();
      expect(stateOf(c).readOnly, isTrue);
      await session(c).resetToNeutral(gridColumns: 3, gridRows: 3);
      expect(stateOf(c).phase, WarpSessionPhase.ready);
      expect(projector().saves, [0xE1]);
    });

    test('a failed reset is a row with its step', () async {
      seed(WarpSlot.pc1, _gridTable(_caps, dx: 40), _caps);
      final c = await opened();
      projector().failFrame(projector().frames.length + 1, 0x8B);
      await session(c).resetToNeutral(gridColumns: 3, gridRows: 3);
      expect(stateOf(c).phase, WarpSessionPhase.failed);
      expect(
        logRows(c).first.message,
        startsWith('Free Grid PC-1 reset failed at step 2 of'),
      );
    });
  });

  group('preview', () {
    late List<WarpTable> tables;

    setUp(() {
      seed(WarpSlot.pc1, _gridTable(_caps, dx: 40), _caps);
      tables = [for (var i = 1; i <= 5; i++) _gridTable(_caps, dx: i * 3.0)];
    });

    // First frames of the writes into the live RAM (type 0x80).
    int previewSets() => writeFrames()
        .where((f) => f[6] == 0x80 && (f[8] == 1 || f[8] == 3))
        .length;

    test('five calls in a burst send two sets, the last the latest', () async {
      final c = await opened();
      for (final t in tables) {
        session(c).preview(t);
      }
      await pollUntil(
        () => previewSets() == 2,
        reason: 'two preview sets to be written',
      );
      // Stays: proves no third set follows the burst once the gap has passed.
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(previewSets(), 2);

      final baseline = MemoryWarpLink();
      await writeWarpPreview(baseline, caps: _caps, full: tables.last);
      expect(projector().blockOf(0x80), baseline.projector.blockOf(0x80));
      expect(stateOf(c).phase, WarpSessionPhase.ready);
      expect(stateOf(c).previewError, isNull);
      expect(isBusy(c), isFalse);
    });

    test('is dropped while a store runs', () async {
      final c = await opened();
      final gate = Completer<void>();
      fake.holdBinary[_ip] = gate;
      final done = session(c)
          .store(_gridTable(_caps, dx: -60), gridColumns: 4, gridRows: 3);
      session(c).preview(tables.first);
      // Both waits stay: they prove no preview is sent while, or after, the store.
      await Future<void>.delayed(const Duration(milliseconds: 200));
      gate.complete();
      await done;
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(previewSets(), 0);
    });

    test('an error is shown and a later success clears it', () async {
      final c = await opened();
      projector().failFrame(projector().frames.length, 0x8C);
      session(c).preview(tables[0]);
      await pollUntil(
        () => stateOf(c).previewError != null,
        reason: 'the preview error to be set',
      );
      expect(stateOf(c).phase, WarpSessionPhase.ready);
      expect(isBusy(c), isFalse);

      // Stays: lets the 120 ms preview gap elapse so the next call goes out
      // at once instead of being coalesced.
      await Future<void>.delayed(const Duration(milliseconds: 150));
      session(c).preview(tables[1]);
      await pollUntil(
        () => stateOf(c).previewError == null,
        reason: 'the preview error to clear',
      );
      expect(stateOf(c).phase, WarpSessionPhase.ready);
    });

    test('a table out of range is an error, not a crash', () async {
      final c = await opened();
      final plane = tables[0].planes.single;
      final points = Float64List.fromList(plane.points)..[0] = 9000;
      session(c).preview(
        WarpTable(
          columns: plane.columns,
          rows: plane.rows,
          header: tables[0].header,
          planes: [
            WarpPlane(
              name: 'W',
              columns: plane.columns,
              rows: plane.rows,
              points: points,
            ),
          ],
        ),
      );
      await pollUntil(
        () => stateOf(c).previewError != null,
        reason: 'the preview error to be set',
      );
      expect(previewSets(), 0);
    });

    test(
      'a projector held by a poll keeps the latest table for later',
      () async {
        final c = await opened();
        final workspace = c.read(workspaceProvider.notifier);
        expect(workspace.claimNodeForExternalPoll(_id), isTrue);
        session(c).preview(tables[0]);
        // Stays: proves nothing is sent while the poll holds the projector.
        await Future<void>.delayed(const Duration(milliseconds: 300));
        expect(previewSets(), 0);

        workspace.releaseNodeFromExternalPoll(_id);
        await pollUntil(
          () => previewSets() == 1,
          reason: 'one preview set to be written',
        );
        expect(stateOf(c).previewError, isNull);
      },
    );

    test('closing the session cancels the waiting send', () async {
      final c = newContainer();
      final sub = keep(c);
      await session(c).open();
      session(c).preview(tables[0]);
      await pollUntil(
        () => previewSets() == 1,
        reason: 'one preview set to be written',
      );
      session(c).preview(tables[1]);
      sub.close();
      // Stays: proves the cancelled send never goes out.
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(previewSets(), 1);
      expect(isBusy(c), isFalse);
    });
  });

  group('the selection marks (QA-021)', () {
    setUp(() => seed(WarpSlot.pc1, _gridTable(_caps, dx: 40), _caps));

    test(
      'are tracked like the cursor, and only an all-zero frame clears',
      () async {
        final c = await opened();
        final s = session(c);
        expect(s.overlayMayBeOn(), isFalse);
        expect(s.needsCloseSettle(), isFalse);

        await s.markPoints([0, 0, 1, 0, 0, 0, 0, 0, 0]);
        expect(s.overlayMayBeOn(), isTrue);
        expect(s.needsCloseSettle(), isTrue);
        // Marks that cover nothing leave it as it was; the zero frame clears.
        await s.markPoints(List<int>.filled(9, 0));
        expect(s.overlayMayBeOn(), isFalse);
        expect(s.needsCloseSettle(), isFalse);

        await s.sendSelection(x: 1, y: 2, marks: [1, 0, 0, 0, 0, 0, 0, 0, 0]);
        expect(s.overlayMayBeOn(), isTrue);
        expect(await s.switchOffTracked(), isTrue);
        expect(s.overlayMayBeOn(), isFalse);
        expect(projector().marks!.every((m) => m == 0), isTrue);
      },
    );

    test('come off whatever the session is doing', () async {
      final c = await opened();
      final s = session(c);
      await s.markPoints([1, 0, 0, 0, 0, 0, 0, 0, 0]);
      // A read that failed: no table, and the commands of the overlay are
      // dropped.
      projector().corruptReadChecksum = true;
      await s.reload();
      expect(stateOf(c).table, isNull);
      await s.markPoints(List<int>.filled(9, 0));
      expect(s.overlayMayBeOn(), isTrue, reason: 'the zero frame was dropped');
      expect(await s.switchOffTracked(), isTrue);
      expect(projector().marks!.every((m) => m == 0), isTrue);
      expect(s.overlayMayBeOn(), isFalse);
    });

    test('a zero frame that failed leaves them marked, and says so', () async {
      final c = await opened();
      final s = session(c);
      await s.markPoints([1, 0, 0, 0, 0, 0, 0, 0, 0]);
      fake.workerFailsBinaryCalls = 1;
      expect(await s.switchOffTracked(), isFalse);
      expect(s.overlayMayBeOn(), isTrue);
      expect(stateOf(c).previewError, contains('marks'));
      expect(await s.switchOffTracked(), isTrue);
    });

    test('are settled by the window close', () async {
      final c = await opened();
      await session(c).markPoints([1, 0, 0, 0, 0, 0, 0, 0, 0]);
      await c.read(warpWindowCloseGuardProvider).settle();
      expect(projector().marks!.every((m) => m == 0), isTrue);
    });

    group('a projector that answers them with a non-zero status', () {
      bool isMarks(Uint8List f) => _isWrite(f) && f[6] == 0x90;
      bool isCursor(Uint8List f) => f.length >= 4 && f[2] == 0xAC;
      bool isGrid(Uint8List f) => f.length >= 4 && f[2] == 0xAB;

      // Rejects the marks frame number [index] and its retry, which follows
      // the grid frame [WarpEditSession] sends in between.
      void rejectMarks(int index) {
        projector().rejectFrame(index, 1);
        projector().rejectFrame(index + 2, 1);
      }

      test('a first rejection sends the grid frame as it stands and the '
          'marks again (PT-RQ25KE after power on)', () async {
        final c = await opened();
        final s = session(c);
        projector().rejectFrame(projector().frames.length, 1);
        await s.markPoints([1, 0, 0, 0, 0, 0, 0, 0, 0]);
        final grid = frames().where(isGrid).single;
        expect(grid[4], 0, reason: 'the overlay stays off');
        expect(frames().where(isMarks), hasLength(2));
        expect(projector().marks![0], isNot(0));
        expect(s.overlayMayBeOn(), isTrue);
        expect(logRows(c), isEmpty);

        // A later rejection primes again (a power cycle mid-session).
        projector().rejectFrame(projector().frames.length, 1);
        await s.markPoints([0, 0, 0, 1, 0, 0, 0, 0, 0]);
        expect(frames().where(isGrid), hasLength(2));
        expect(frames().where(isMarks), hasLength(4));
        expect(projector().marks![1], isNot(0));

        // A rejected resend is final.
        rejectMarks(projector().frames.length);
        await s.markPoints([0, 0, 1, 0, 0, 0, 0, 0, 0]);
        expect(frames().where(isGrid), hasLength(3));
        expect(frames().where(isMarks), hasLength(6));
        await s.markPoints([0, 0, 0, 1, 0, 0, 0, 0, 0]);
        expect(frames().where(isMarks), hasLength(6), reason: 'given up');
      });

      test('is no error and no log row, and gets no more marks', () async {
        final c = await opened();
        final s = session(c);
        rejectMarks(projector().frames.length);
        await s.markPoints([1, 0, 0, 0, 0, 0, 0, 0, 0]);
        expect(stateOf(c).previewError, isNull);
        expect(stateOf(c).previewErrorDetail, isNull);
        expect(logRows(c), isEmpty);
        expect(s.overlayMayBeOn(), isFalse, reason: 'it showed nothing');
        expect(s.needsCloseSettle(), isFalse);
        expect(frames().where(isMarks), hasLength(2));

        await s.markPoints([0, 1, 0, 0, 0, 0, 0, 0, 0]);
        await s.markPoints(List<int>.filled(9, 0));
        expect(frames().where(isMarks), hasLength(2), reason: 'not resent');
        expect(stateOf(c).previewError, isNull);
      });

      test('still get the cursor, from the first selection on', () async {
        final c = await opened();
        final s = session(c);
        // The cursor frame goes first, the marks frame is the next one.
        rejectMarks(projector().frames.length + 1);
        await s.sendSelection(x: 1, y: 2, marks: [1, 0, 0, 0, 0, 0, 0, 0, 0]);
        expect(stateOf(c).previewError, isNull);
        expect(logRows(c), isEmpty);
        expect(frames().where(isCursor), hasLength(1));
        expect(frames().where(isMarks), hasLength(2));
        // The cursor is what stays on.
        expect(s.overlayMayBeOn(), isTrue);

        await s.sendSelection(x: 2, y: 2, marks: [0, 1, 0, 0, 0, 0, 0, 0, 0]);
        expect(frames().where(isCursor), hasLength(2));
        expect(frames().where(isMarks), hasLength(2));
        expect(stateOf(c).previewError, isNull);
      });

      test('are not sent by the switch off either', () async {
        final c = await opened();
        final s = session(c);
        rejectMarks(projector().frames.length);
        await s.markPoints([1, 0, 0, 0, 0, 0, 0, 0, 0]);
        expect(
          await s.switchOffOverlay(
            overlay: false,
            cursor: false,
            columns: 3,
            rows: 3,
            rgb: 0,
            marks: true,
          ),
          isTrue,
        );
        expect(frames().where(isMarks), hasLength(2));
        expect(stateOf(c).previewError, isNull);
        expect(logRows(c), isEmpty);
      });

      test('a rejected all-zero frame is no error either', () async {
        final c = await opened();
        final s = session(c);
        await s.markPoints([1, 0, 0, 0, 0, 0, 0, 0, 0]);
        rejectMarks(projector().frames.length);
        expect(await s.switchOffTracked(), isTrue);
        expect(s.overlayMayBeOn(), isFalse);
        expect(stateOf(c).previewError, isNull);
        expect(logRows(c), isEmpty);
      });

      group('after marks were accepted (QA-032)', () {
        Future<(WarpEditSession, ProviderContainer)> shownThenRejected() async {
          final c = await opened();
          final s = session(c);
          await s.markPoints([1, 0, 0, 0, 0, 0, 0, 0, 0]);
          expect(projector().marks!.any((m) => m != 0), isTrue);
          rejectMarks(projector().frames.length);
          await s.markPoints([0, 1, 0, 0, 0, 0, 0, 0, 0]);
          // The old marks are still on the picture, and still tracked.
          expect(projector().marks![0], isNot(0));
          expect(s.overlayMayBeOn(), isTrue);
          expect(s.needsCloseSettle(), isTrue);
          expect(stateOf(c).previewError, isNull);
          expect(logRows(c), isEmpty);
          return (s, c);
        }

        final zero = warpBytesToHex(
          buildGridPointMarksFrame(List<int>.filled(9, 0)),
        );
        List<Uint8List> zeroFrames() => frames()
            .where(isMarks)
            .where((f) => warpBytesToHex(f) == zero)
            .toList();

        test('leaving the mode still sends the all-zero frame once', () async {
          final (s, c) = await shownThenRejected();
          expect(await s.switchOffTracked(), isTrue);
          expect(projector().marks!.every((m) => m == 0), isTrue);
          expect(zeroFrames(), hasLength(1));
          expect(s.overlayMayBeOn(), isFalse);
          expect(stateOf(c).previewError, isNull);
          // Nothing more after that.
          expect(await s.switchOffTracked(), isTrue);
          expect(zeroFrames(), hasLength(1));
        });

        test('marks during the session stay suppressed', () async {
          final (s, _) = await shownThenRejected();
          final before = frames().where(isMarks).length;
          await s.markPoints([0, 0, 1, 0, 0, 0, 0, 0, 0]);
          await s.sendSelection(x: 1, y: 1, marks: [0, 0, 0, 1, 0, 0, 0, 0, 0]);
          expect(frames().where(isMarks).length, before);
          expect(
            s.overlayMayBeOn(),
            isTrue,
            reason: 'old marks, still tracked',
          );
        });

        test('a rejected clear ends the tracking and is no error', () async {
          final (s, c) = await shownThenRejected();
          rejectMarks(projector().frames.length);
          expect(await s.switchOffTracked(), isTrue);
          expect(zeroFrames(), hasLength(2), reason: 'the frame and its retry');
          expect(s.overlayMayBeOn(), isFalse);
          expect(s.needsCloseSettle(), isFalse);
          expect(stateOf(c).previewError, isNull);
          expect(logRows(c), isEmpty);
          expect(await s.switchOffTracked(), isTrue);
          expect(zeroFrames(), hasLength(2));
        });

        test('the window close settles it', () async {
          final (_, c) = await shownThenRejected();
          await c.read(warpWindowCloseGuardProvider).settle();
          expect(projector().marks!.every((m) => m == 0), isTrue);
          expect(zeroFrames(), hasLength(1));
        });

        test('an explicit switch off of the marks sends it too', () async {
          final (s, _) = await shownThenRejected();
          expect(
            await s.switchOffOverlay(
              overlay: false,
              cursor: false,
              columns: 3,
              rows: 3,
              rgb: 0,
              marks: true,
            ),
            isTrue,
          );
          expect(projector().marks!.every((m) => m == 0), isTrue);
        });
      });

      test('does not relax a table write: status 1 still fails it', () async {
        final c = await opened();
        projector().rejectFrame(projector().frames.length, 1);
        expect(await session(c).resendStored(), isFalse);
        expect(stateOf(c).previewErrorDetail, contains('status 0x1'));
      });

      test('a failure of the transport is still an error', () async {
        final c = await opened();
        fake.workerFailsBinaryCalls = 1;
        await session(c).markPoints([1, 0, 0, 0, 0, 0, 0, 0, 0]);
        expect(
          stateOf(c).previewError,
          'The projector did not take the point marks. Change the selection to '
          'retry.',
        );
        expect(stateOf(c).previewErrorDetail, contains('worker'));
      });
    });

    group('a projector that needs a grid frame before marks', () {
      bool isMarks(Uint8List f) => _isWrite(f) && f[6] == 0x90;
      bool isCursor(Uint8List f) => f.length >= 4 && f[2] == 0xAC;
      bool isGrid(Uint8List f) => f.length >= 4 && f[2] == 0xAB;

      setUp(() => projector().marksNeedGrid = true);

      test('marks before any grid frame send the grid frame as it stands, '
          'then the marks are shown', () async {
        final c = await opened();
        final s = session(c);
        await s.markPoints([1, 0, 0, 0, 0, 0, 0, 0, 0]);
        final grid = frames().where(isGrid).single;
        expect(grid[4], 0, reason: 'the overlay stays off');
        expect(frames().where(isMarks), hasLength(2));
        expect(projector().marks![0], isNot(0));
        expect(s.overlayMayBeOn(), isTrue);
        expect(logRows(c), isEmpty);
        expect(stateOf(c).previewError, isNull);
      });

      test('a selection before any grid frame keeps its cursor and shows the '
          'marks', () async {
        final c = await opened();
        await session(c)
            .sendSelection(x: 1, y: 2, marks: [1, 0, 0, 0, 0, 0, 0, 0, 0]);
        expect(frames().where(isCursor), hasLength(1));
        final grid = frames().where(isGrid).single;
        expect(grid[4], 0);
        expect(projector().marks![0], isNot(0));
        expect(stateOf(c).previewError, isNull);
        expect(logRows(c), isEmpty);
      });

      test('with the grid overlay on, the grid frame that primes the marks '
          'keeps it on', () async {
        final c = await opened();
        final s = session(c);
        await s.showGridOverlay(on: true, columns: 4, rows: 3, rgb: 0x112233);
        projector().powerCycled();
        await s.markPoints([1, 0, 0, 0, 0, 0, 0, 0, 0]);
        final grids = frames().where(isGrid).toList();
        expect(grids, hasLength(2));
        expect(grids.last.sublist(4, 10), [1, 4, 3, 0x11, 0x22, 0x33]);
        expect(projector().marks![0], isNot(0));
        expect(logRows(c), isEmpty);
      });

      test('a power cycle mid-session primes again', () async {
        final c = await opened();
        final s = session(c);
        await s.markPoints([1, 0, 0, 0, 0, 0, 0, 0, 0]);
        expect(frames().where(isGrid), hasLength(1));
        projector().powerCycled();
        await s.markPoints([0, 0, 0, 1, 0, 0, 0, 0, 0]);
        expect(frames().where(isGrid), hasLength(2));
        expect(projector().marks![1], isNot(0));
        expect(logRows(c), isEmpty);
        expect(stateOf(c).previewError, isNull);
      });

      test(
        'a grid frame the projector rejects ends the marks quietly',
        () async {
          final c = await opened();
          final s = session(c);
          // The marks frame is rejected by the model, the grid frame follows.
          projector().failFrame(projector().frames.length + 1, 0x84);
          await s.markPoints([1, 0, 0, 0, 0, 0, 0, 0, 0]);
          expect(stateOf(c).previewError, isNull);
          expect(stateOf(c).previewErrorDetail, isNull);
          expect(logRows(c), isEmpty);
          expect(frames().where(isGrid), hasLength(1));
          expect(frames().where(isMarks), hasLength(1), reason: 'no resend');

          await s.markPoints([0, 1, 0, 0, 0, 0, 0, 0, 0]);
          expect(frames().where(isMarks), hasLength(1), reason: 'given up');
          expect(frames().where(isGrid), hasLength(1));
          expect(stateOf(c).previewError, isNull);
          expect(logRows(c), isEmpty);
        },
      );

      test('the switch off still succeeds when the priming grid frame is '
          'rejected', () async {
        final c = await opened();
        final s = session(c);
        await s.markPoints([1, 0, 0, 0, 0, 0, 0, 0, 0]);
        projector().powerCycled();
        // The zero marks frame is rejected by the model, the grid frame is
        // the next one.
        projector().failFrame(projector().frames.length + 1, 0x84);
        expect(
          await s.switchOffOverlay(
            overlay: false,
            cursor: false,
            columns: 3,
            rows: 3,
            rgb: 0,
            marks: true,
          ),
          isTrue,
        );
        expect(stateOf(c).previewError, isNull);
        expect(logRows(c), isEmpty);
      });

      test('the switch off primes the all-zero marks frame after a power '
          'cycle', () async {
        final c = await opened();
        final s = session(c);
        await s.markPoints([1, 0, 0, 0, 0, 0, 0, 0, 0]);
        projector().powerCycled();
        final before = projector().frames.length;
        expect(
          await s.switchOffOverlay(
            overlay: false,
            cursor: false,
            columns: 3,
            rows: 3,
            rgb: 0,
            marks: true,
          ),
          isTrue,
        );
        final tail = frames().sublist(before);
        expect(tail, hasLength(3));
        expect(isMarks(tail[0]), isTrue, reason: 'rejected');
        expect(isGrid(tail[1]), isTrue);
        expect(isMarks(tail[2]), isTrue);
        expect(projector().marks!.every((m) => m == 0), isTrue);
        expect(s.overlayMayBeOn(), isFalse);
        expect(stateOf(c).previewError, isNull);
        expect(logRows(c), isEmpty);
      });
    });
  });

  group('resendStored failures (QA-020)', () {
    test('say what to do, keep the reason and log the memory', () async {
      seed(WarpSlot.pc1, _gridTable(_caps, dx: 40), _caps);
      final c = await opened();
      fake.workerFailsBinaryCalls = 1;
      expect(await session(c).resendStored(), isFalse);
      expect(
        stateOf(c).previewError,
        'PC-1 could not be put back on the projector. Discard the changes '
        'again to retry, or Store them.',
      );
      expect(stateOf(c).previewErrorDetail, contains('worker'));
      expect(logRows(c).first.severity, LogSeverity.error);
      expect(logRows(c).first.projectorIp, _ip);
      expect(
        logRows(c).first.message,
        startsWith('PC-1 could not be put back on the projector'),
      );
      // A good one takes the message away.
      expect(await session(c).resendStored(), isTrue);
      expect(stateOf(c).previewError, isNull);
      expect(stateOf(c).previewErrorDetail, isNull);
    });

    test('with logFailure off the caller says it', () async {
      seed(WarpSlot.pc1, _gridTable(_caps, dx: 40), _caps);
      final c = await opened();
      fake.workerFailsBinaryCalls = 1;
      expect(await session(c).resendStored(logFailure: false), isFalse);
      expect(logRows(c), isEmpty);
    });
  });

  group('what the memory holds after a write', () {
    WarpControlGrid movedGrid() => setControlPosition(
      WarpControlGrid.identity(
        columns: 3,
        rows: 3,
        panelWidth: _caps.panelWidth,
        panelHeight: _caps.panelHeight,
      ),
      {4},
      x: _caps.panelWidth / 2 + 25,
      rangeX: _caps.movableRangeX,
      rangeY: _caps.movableRangeY,
    );

    test('a store with its grid makes that grid the stored one', () async {
      seed(WarpSlot.pc1, _gridTable(_caps, dx: 40), _caps);
      final c = await opened();
      final grid = movedGrid();
      await session(c).store(
        tableFromControlGrid(grid, _caps.geometry),
        gridColumns: 3,
        gridRows: 3,
        grid: grid,
      );
      expect(stateOf(c).controlGrid, same(grid));
      expect(stateOf(c).residual, 0);
      expect(stateOf(c).undescribedDetail, isFalse);
    });

    test('a store without a grid keeps the grid it had', () async {
      seed(WarpSlot.pc1, _gridTable(_caps, dx: 40), _caps);
      final c = await opened();
      final before = stateOf(c).controlGrid;
      await session(c)
          .store(_gridTable(_caps, dx: 30), gridColumns: 3, gridRows: 3);
      expect(stateOf(c).controlGrid, same(before));
    });

    test('a reset leaves a flat grid, also for a read-only memory', () async {
      seed(WarpSlot.pc1, _shortTable(_caps), _caps);
      final c = await opened();
      expect(stateOf(c).readOnly, isTrue);
      await session(c).resetToNeutral(gridColumns: 3, gridRows: 3);
      final grid = stateOf(c).controlGrid!;
      expect(stateOf(c).readOnly, isFalse);
      expect(grid.offsetAt(4), (dx: 0.0, dy: 0.0));
      expect(grid.columns, 3);
    });
  });

  group('resendStored', () {
    int previewSets() => writeFrames()
        .where((f) => f[6] == 0x80 && (f[8] == 1 || f[8] == 3))
        .length;

    test('puts the table as read back into the RAM, with no store', () async {
      final stored = _gridTable(_caps, dx: 40);
      seed(WarpSlot.pc1, stored, _caps);
      final c = await opened();
      session(c).preview(_gridTable(_caps, dx: 90));
      await pollUntil(
        () => previewSets() == 1,
        reason: 'one preview set to be written',
      );

      expect(await session(c).resendStored(), isTrue);

      // The table as read (the encoding rounds a little).
      final baseline = MemoryWarpLink();
      await writeWarpPreview(baseline, caps: _caps, full: stateOf(c).table!);
      expect(projector().blockOf(0x80), baseline.projector.blockOf(0x80));
      expect(projector().saves, isEmpty);
      expect(stateOf(c).phase, WarpSessionPhase.ready);
      expect(stateOf(c).previewError, isNull);
    });

    test('drops a preview that is still waiting', () async {
      final stored = _gridTable(_caps, dx: 40);
      seed(WarpSlot.pc1, stored, _caps);
      final c = await opened();
      session(c).preview(_gridTable(_caps, dx: 90));
      await pollUntil(
        () => previewSets() == 1,
        reason: 'one preview set to be written',
      );
      // Waits for the 120 ms gap: still pending when the resend goes.
      session(c).preview(_gridTable(_caps, dx: 95));
      expect(await session(c).resendStored(), isTrue);
      // Stays: proves the dropped preview is not sent after the gap.
      await Future<void>.delayed(const Duration(milliseconds: 300));

      final baseline = MemoryWarpLink();
      await writeWarpPreview(baseline, caps: _caps, full: stateOf(c).table!);
      expect(projector().blockOf(0x80), baseline.projector.blockOf(0x80));
    });

    test('a failure is the preview error', () async {
      seed(WarpSlot.pc1, _gridTable(_caps, dx: 40), _caps);
      final c = await opened();
      projector().failFrame(projector().frames.length, 0x8B);
      expect(await session(c).resendStored(), isFalse);
      expect(stateOf(c).previewError, isNotNull);
    });
  });

  group('overlay', () {
    setUp(() => seed(WarpSlot.pc1, _gridTable(_caps), _caps));

    test('the cursor and the selection go out under the claim', () async {
      final c = await opened();
      final mark = fake.sentBinary.length;
      await session(c).showCursor(on: true, x: 1, y: 2);
      await session(c).sendSelection(x: 1, y: 2, marks: List.filled(9, 0));
      expect(fake.sentBinary.length - mark, 3);
      expect(stateOf(c).previewError, isNull);
      expect(isBusy(c), isFalse);
    });

    test('an error is shown and never changes the phase', () async {
      final c = await opened();
      projector().failFrame(projector().frames.length, 0x8C);
      await session(c).showGridOverlay(on: true, columns: 3, rows: 3, rgb: 7);
      expect(stateOf(c).previewError, isNotNull);
      expect(stateOf(c).phase, WarpSessionPhase.ready);
      await session(c).markPoints(List.filled(9, 1));
      expect(stateOf(c).previewError, isNull);
    });

    test('a failure is a sentence, the raw reason is the detail and a '
        'log row', () async {
      final c = await opened();
      projector().failFrame(projector().frames.length, 0x8C);
      await session(c).showCursor(on: true, x: 1, y: 2);
      expect(
        stateOf(c).previewError,
        'The projector did not move the cursor. Select another point to retry.',
      );
      // Sentence case, the code in capitals.
      expect(
        stateOf(c).previewErrorDetail,
        startsWith('Projector error 0x8C ('),
      );
      expect(logRows(c).single.severity, LogSeverity.error);
      expect(logRows(c).single.message, contains('the cursor'));
      expect(logRows(c).single.message, contains('8c'));

      projector().failFrame(projector().frames.length, 0x8C);
      await session(c).showGridOverlay(on: true, columns: 3, rows: 3, rgb: 7);
      expect(
        stateOf(c).previewError,
        'The projector did not show the grid overlay. Switch it off and on to '
        'retry.',
      );
      // A command that went out clears the sentence and its detail.
      await session(c).showCursor(on: true, x: 1, y: 2);
      expect(stateOf(c).previewError, isNull);
      expect(stateOf(c).previewErrorDetail, isNull);
    });

    test(
      'a command that dies in the worker does not stop the next one',
      () async {
        final c = await opened();
        fake.workerFailsBinaryCalls = 1;
        await session(c).showGridOverlay(on: true, columns: 3, rows: 3, rgb: 7);
        expect(stateOf(c).previewErrorDetail, contains('worker'));
        final mark = fake.sentBinary.length;
        await session(c).showGridOverlay(on: true, columns: 3, rows: 3, rgb: 8);
        expect(fake.sentBinary.length - mark, 1);
        expect(stateOf(c).previewError, isNull);
        expect(isBusy(c), isFalse);
      },
    );
  });

  group('Reload before the model is known (QA-012)', () {
    setUp(() {
      seed(WarpSlot.pc1, _gridTable(_caps, dx: 40), _caps);
      seed(WarpSlot.pc2, _gridTable(_caps, dx: 20), _caps);
    });

    test('a worker that dies on the model query: Reload switches', () async {
      projector().mode = 0;
      final c = newContainer();
      keep(c);
      fake.workerFailsRawCommands = 1;
      var steps = 0;
      await session(c)
          .open(switchTo: WarpSlot.pc2, beforeSwitch: () async => steps++);
      expect(stateOf(c).phase, WarpSessionPhase.failed);
      expect(stateOf(c).caps, isNull);
      expect(projector().mode, 0);
      expect(steps, 0);

      await session(c).reload();
      expect(stateOf(c).phase, WarpSessionPhase.ready);
      expect(stateOf(c).slot, WarpSlot.pc2);
      expect(projector().mode, 4);
      expect(steps, 1, reason: 'the dialog step runs on the retry too');
      expect(isBusy(c), isFalse);
    });

    test('without a remembered switch a projector outside the memories '
        'fails', () async {
      projector().mode = 0;
      fake.workerFailsRawCommands = 1;
      final c = newContainer();
      keep(c);
      await session(c).open();
      expect(stateOf(c).caps, isNull);
      await session(c).reload();
      expect(stateOf(c).phase, WarpSessionPhase.failed);
      expect(
        stateOf(c).failureMessage,
        'The projector is not in PC-1. Select PC-1 to switch it.',
      );
      expect(projector().mode, 0, reason: 'nothing was written');
    });

    test(
      'without a remembered switch a projector in PC-2 opens PC-2',
      () async {
        projector().mode = 4;
        fake.workerFailsRawCommands = 1;
        final c = newContainer();
        keep(c);
        await session(c).open();
        await session(c).reload();
        expect(stateOf(c).phase, WarpSessionPhase.ready);
        expect(stateOf(c).slot, WarpSlot.pc2);
      },
    );
  });

  group('Reload checks that the projector is in the memory (QA-004)', () {
    setUp(() {
      seed(WarpSlot.pc1, _gridTable(_caps, dx: 40), _caps);
      seed(WarpSlot.pc2, _gridTable(_caps, dx: 20), _caps);
    });

    test('after a switch the projector refused, nothing is shown', () async {
      projector().mode = 0;
      projector().droppedAscii.add('VXX:GMMI0');
      final c = newContainer();
      keep(c);
      await session(c).open(switchTo: WarpSlot.pc1);
      expect(stateOf(c).phase, WarpSessionPhase.failed);
      final attempts = gmmiWritesOfTest().length;
      expect(attempts, 1, reason: 'the one refused switch');

      projector().droppedAscii.clear();
      await session(c).reload();
      expect(stateOf(c).phase, WarpSessionPhase.failed);
      expect(
        stateOf(c).failureMessage,
        'The projector is not in PC-1. Select PC-1 to switch it.',
      );
      expect(stateOf(c).table, isNull);
      expect(stateOf(c).controlGrid, isNull);
      expect(
        gmmiWritesOfTest(),
        hasLength(attempts),
        reason: 'Reload never switches',
      );
      expect(projector().mode, 0);
      // Writes stay refused until a memory the projector is in is loaded.
      await expectLater(
        session(c).store(_gridTable(_caps), gridColumns: 3, gridRows: 3),
        throwsStateError,
      );
      await expectLater(
        session(c).resetToNeutral(gridColumns: 3, gridRows: 3),
        throwsStateError,
      );
      expect(writeFrames(), isEmpty);

      // Selecting the memory switches the projector and loads it.
      await session(c).selectMemory(WarpSlot.pc1);
      expect(stateOf(c).phase, WarpSessionPhase.ready);
      expect(projector().mode, 3);
    });

    test('a projector in another memory: Reload is refused too', () async {
      final c = await opened();
      expect(stateOf(c).phase, WarpSessionPhase.ready);
      projector().mode = 4;
      await session(c).reload();
      expect(stateOf(c).phase, WarpSessionPhase.failed);
      expect(stateOf(c).failureMessage, contains('not in PC-1'));
      expect(stateOf(c).table, isNull);
    });

    test('a projector in the memory reloads as before', () async {
      final c = await opened();
      await session(c).reload();
      expect(stateOf(c).phase, WarpSessionPhase.ready);
      expect(stateOf(c).table, isNotNull);
    });
  });

  group('a read that goes wrong in any way ends in failed', () {
    setUp(() => seed(WarpSlot.pc1, _gridTable(_caps), _caps));

    test('a worker that died (QA-006)', () async {
      final c = await opened();
      fake.workerFailsBinaryCalls = 1;
      await session(c).reload();
      expect(stateOf(c).phase, WarpSessionPhase.failed);
      expect(stateOf(c).failureMessage, contains('Try again'));
      expect(stateOf(c).failureDetail, contains('Protocol worker exited'));
      expect(isBusy(c), isFalse);
      // The session still reads.
      await session(c).reload();
      expect(stateOf(c).phase, WarpSessionPhase.ready);
    });

    test('a worker that died while the session opens', () async {
      final c = newContainer();
      keep(c);
      fake.workerFailsBinaryCalls = 1;
      await session(c).open();
      expect(stateOf(c).phase, WarpSessionPhase.failed);
      expect(isBusy(c), isFalse);
    });

    test('an error that is not a protocol error, in a switch', () async {
      final c = await opened();
      fake.workerFailsBinaryCalls = 1;
      await session(c).selectMemory(WarpSlot.pc2);
      expect(stateOf(c).phase, WarpSessionPhase.failed);
      expect(isBusy(c), isFalse);
    });

    test('the failure goes to the event log with its reason', () async {
      final c = await opened();
      fake.workerFailsBinaryCalls = 1;
      await session(c).reload();
      final rows = logRows(c).where((r) => r.message.contains('read failed'));
      expect(rows, hasLength(1));
      expect(rows.single.severity, LogSeverity.error);
      expect(rows.single.message, contains('Protocol worker exited'));
    });

    test('no GMMI0 reply: words, no "null" (QA-007)', () async {
      final c = await opened();
      for (final reply in ['ER401', null]) {
        fake.rawResponsesByIp[_ip] = {'QVX:GMMI0': reply};
        await session(c).reload();
        expect(stateOf(c).phase, WarpSessionPhase.failed);
        expect(
          stateOf(c).failureMessage,
          'The projector did not report its geometry mode.',
        );
        expect(stateOf(c).failureMessage, isNot(contains('null')));
        expect(stateOf(c).failureDetail, startsWith('Could not read PC-1'));
      }
    });
  });

  group('switchOffOverlay (QA-001, QA-002)', () {
    setUp(() => seed(WarpSlot.pc1, _gridTable(_caps), _caps));

    List<Uint8List> overlayFrames() => [
      for (final f in frames())
        if (f.length > 4 && f[2] == 0xAB && f[3] == 0x07) f,
    ];

    Future<bool> off(ProviderContainer c) => session(c).switchOffOverlay(
      overlay: true,
      cursor: false,
      columns: 3,
      rows: 3,
      rgb: 0xFF00,
    );

    test('goes out when no memory is loaded', () async {
      final c = await opened();
      projector().corruptReadChecksum = true;
      await session(c).reload();
      expect(stateOf(c).table, isNull);
      // The normal command is dropped without a table...
      await session(c).showGridOverlay(on: false, columns: 3, rows: 3, rgb: 1);
      expect(overlayFrames(), isEmpty);
      // ...the off command is not.
      expect(await off(c), isTrue);
      expect(overlayFrames(), hasLength(1));
      expect(overlayFrames().single[4], 0);
    });

    test('goes out when the cursor was on too, cursor first', () async {
      final c = await opened();
      final ok = await session(c).switchOffOverlay(
        overlay: true,
        cursor: true,
        columns: 3,
        rows: 3,
        rgb: 1,
      );
      expect(ok, isTrue);
      final tail = frames().reversed.take(2).toList().reversed.toList();
      expect(tail.first[2], 0xAC, reason: 'the cursor frame');
      expect(tail.first[4], 0);
      expect(tail.last[2], 0xAB);
      expect(tail.last[4], 0);
    });

    test('nothing asked, nothing sent', () async {
      final c = await opened();
      final mark = fake.sentBinary.length;
      expect(
        await session(c).switchOffOverlay(
          overlay: false,
          cursor: false,
          columns: 3,
          rows: 3,
          rgb: 1,
        ),
        isTrue,
      );
      expect(fake.sentBinary.length, mark);
    });

    test(
      'waits for a poll that holds the projector for over a second',
      () async {
        // Real time: the overlay queue's first future belongs to the real
        // zone, so a fake clock would not move it.
        final c = await opened();
        final workspace = c.read(workspaceProvider.notifier);
        expect(workspace.claimNodeForExternalPoll(_id), isTrue);
        bool? result;
        final done = off(c).then((v) => result = v);
        // Stays: proves the call is still waiting after the normal 1 s window.
        await Future<void>.delayed(const Duration(milliseconds: 1500));
        expect(
          result,
          isNull,
          reason:
              'still waiting after the 1 s of a '
              'normal overlay command',
        );
        expect(overlayFrames(), isEmpty);
        workspace.releaseNodeFromExternalPoll(_id);
        await done;
        expect(result, isTrue);
        expect(overlayFrames(), hasLength(1));
        expect(isBusy(c), isFalse);
      },
    );

    test('gives up after 5 s with one event log row', () async {
      final c = await opened();
      final workspace = c.read(workspaceProvider.notifier);
      expect(workspace.claimNodeForExternalPoll(_id), isTrue);
      final stopwatch = Stopwatch()..start();
      final result = await off(c);
      expect(result, isFalse);
      expect(
        stopwatch.elapsed,
        greaterThanOrEqualTo(const Duration(seconds: 5)),
      );
      expect(overlayFrames(), isEmpty);
      final rows = logRows(c)
          .where((r) => r.message.startsWith('Grid overlay may still be on'));
      expect(rows, hasLength(1));
      expect(rows.single.severity, LogSeverity.error);
      expect(rows.single.projectorIp, _ip);
      workspace.releaseNodeFromExternalPoll(_id);
    });

    test(
      'a worker that died: a row, and the next command still goes',
      () async {
        final c = await opened();
        fake.workerFailsBinaryCalls = 1;
        expect(await off(c), isFalse);
        expect(
          logRows(c).where((r) => r.message.contains('may still be on')),
          hasLength(1),
        );
        expect(await off(c), isTrue);
      },
    );

    test('is sent after a read that is running', () async {
      final c = await opened();
      final held = Completer<void>();
      fake.holdBinary[_ip] = held;
      final reading = session(c).reload();
      await pollUntil(
        () => stateOf(c).phase == WarpSessionPhase.loading,
        reason: 'the session to enter the loading phase',
      );
      final done = off(c);
      held.complete();
      await reading;
      expect(await done, isTrue);
      expect(overlayFrames().last[4], 0);
    });
  });

  group('what the session left on the projector (QA-014)', () {
    setUp(() => seed(WarpSlot.pc1, _gridTable(_caps), _caps));

    test('is marked when shown and cleared when an off went out', () async {
      final c = await opened();
      expect(session(c).overlayMayBeOn(), isFalse);
      await session(c).showGridOverlay(on: true, columns: 3, rows: 3, rgb: 7);
      expect(session(c).overlayMayBeOn(), isTrue);
      await session(c).showGridOverlay(on: false, columns: 3, rows: 3, rgb: 7);
      expect(session(c).overlayMayBeOn(), isFalse);
      await session(c).showCursor(on: true, x: 1, y: 2);
      expect(session(c).overlayMayBeOn(), isTrue);
      await session(c).showCursor(on: false, x: 1, y: 2);
      expect(session(c).overlayMayBeOn(), isFalse);
      await session(c).sendSelection(x: 1, y: 2, marks: List.filled(9, 0));
      expect(session(c).overlayMayBeOn(), isTrue);
    });

    test('an off that failed keeps it marked; the next one sends it', () async {
      final c = await opened();
      await session(c).showGridOverlay(on: true, columns: 5, rows: 4, rgb: 9);
      fake.workerFailsBinaryCalls = 1;
      expect(await session(c).switchOffTracked(), isFalse);
      expect(session(c).overlayMayBeOn(), isTrue);
      expect(
        stateOf(c).previewError,
        'The grid overlay could not be turned off. Try again.',
      );
      final mark = fake.sentBinary.length;
      expect(await session(c).switchOffTracked(), isTrue);
      expect(session(c).overlayMayBeOn(), isFalse);
      expect(stateOf(c).previewError, isNull);
      final off = fake.sentBinary.skip(mark).map((e) => e.$2).single;
      // The grid size and the color it was shown with.
      expect(off, [0x02, 0x00, 0xAB, 0x07, 0, 5, 4, 0, 0, 9, 0x03]);
    });

    test('a failed cursor off says so', () async {
      final c = await opened();
      await session(c).showCursor(on: true, x: 1, y: 1);
      fake.workerFailsBinaryCalls = 1;
      expect(await session(c).switchOffTracked(), isFalse);
      expect(
        stateOf(c).previewError,
        'The cursor could not be turned off. Try again.',
      );
      expect(session(c).overlayMayBeOn(), isTrue);
    });

    test('nothing marked: nothing sent', () async {
      final c = await opened();
      final mark = fake.sentBinary.length;
      expect(await session(c).switchOffTracked(), isTrue);
      expect(fake.sentBinary.length, mark);
    });
  });

  group('the window close guard (QA-016)', () {
    setUp(() => seed(WarpSlot.pc1, _gridTable(_caps), _caps));

    WarpWindowCloseGuard guardOf(ProviderContainer c) =>
        c.read(warpWindowCloseGuardProvider);

    test('with no session it returns at once', () async {
      final c = newContainer();
      final stopwatch = Stopwatch()..start();
      await guardOf(c).settle();
      expect(stopwatch.elapsed, lessThan(const Duration(milliseconds: 100)));
      expect(fake.sentBinary, isEmpty);
    });

    test('a session with nothing to settle returns at once', () async {
      final c = await opened();
      final mark = fake.sentBinary.length;
      await guardOf(c).settle();
      expect(fake.sentBinary.length, mark);
      expect(session(c).needsCloseSettle(), isFalse);
    });

    test('takes the overlay and the cursor off', () async {
      final c = await opened();
      await session(c).showGridOverlay(on: true, columns: 3, rows: 3, rgb: 7);
      await session(c).showCursor(on: true, x: 1, y: 1);
      expect(session(c).needsCloseSettle(), isTrue);
      final mark = fake.sentBinary.length;
      await guardOf(c).settle();
      final frames = fake.sentBinary.skip(mark).map((e) => e.$2).toList();
      expect(frames.map((f) => f[2]), [0xAC, 0xAB]);
      expect(frames.every((f) => f[4] == 0), isTrue);
      expect(session(c).needsCloseSettle(), isFalse);
    });

    test('waits for a write that runs, then settles', () async {
      final c = await opened();
      await session(c).showGridOverlay(on: true, columns: 3, rows: 3, rgb: 7);
      final held = Completer<void>();
      fake.holdBinary[_ip] = held;
      final writing = session(c).resetToNeutral(gridColumns: 3, gridRows: 3);
      await pollUntil(
        () => stateOf(c).phase == WarpSessionPhase.storing,
        reason: 'the session to enter the storing phase',
      );
      var settled = false;
      final settling = guardOf(c).settle().then((_) => settled = true);
      // Stays: proves settle keeps waiting while the write is held.
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(settled, isFalse, reason: 'the write is still running');
      held.complete();
      await writing;
      await settling;
      expect(settled, isTrue);
      expect(projector().saves, isNotEmpty, reason: 'the write was finished');
      final overlay = frames().where((f) => f[2] == 0xAB).last;
      expect(overlay[4], 0, reason: 'the overlay went off after the write');
    });

    test(
      'is bounded: a write that never ends does not hold the window',
      () async {
        final c = await opened();
        final held = Completer<void>();
        fake.holdBinary[_ip] = held;
        final writing = session(c).resetToNeutral(gridColumns: 3, gridRows: 3);
        await pollUntil(
          () => stateOf(c).phase == WarpSessionPhase.storing,
          reason: 'the session to enter the storing phase',
        );
        final stopwatch = Stopwatch()..start();
        await guardOf(c).settle(timeout: const Duration(milliseconds: 400));
        expect(stopwatch.elapsed, lessThan(const Duration(seconds: 2)));
        held.complete();
        await writing;
      },
    );

    test('a disposed session is no longer asked', () async {
      final c = newContainer();
      final sub = keep(c);
      await session(c).open();
      await session(c).showGridOverlay(on: true, columns: 3, rows: 3, rgb: 7);
      sub.close();
      await Future<void>.delayed(Duration.zero);
      final mark = fake.sentBinary.length;
      await guardOf(c).settle();
      expect(fake.sentBinary.length, mark);
    });
  });

  group('the backup of a memory that was never stored (QA-010)', () {
    test('is marked, after the first write and after a reload', () async {
      // An empty memory: no stored time.
      final c = await opened();
      expect(stateOf(c).storedAt, isNull);
      expect(stateOf(c).backupOfUnstored, isFalse, reason: 'no backup yet');
      await session(c).resetToNeutral(gridColumns: 3, gridRows: 3);
      expect(stateOf(c).backupTakenAt, isNotNull);
      expect(stateOf(c).backupOfUnstored, isTrue);
      await session(c).reload();
      expect(
        stateOf(c).backupOfUnstored,
        isTrue,
        reason: 'from the stored one',
      );
    });

    test('a stored memory leaves it off', () async {
      seed(WarpSlot.pc1, _gridTable(_caps), _caps);
      projector().storedTimes[1] = '20260101120000';
      final c = await opened();
      await session(c).resetToNeutral(gridColumns: 3, gridRows: 3);
      expect(stateOf(c).backupTakenAt, isNotNull);
      expect(stateOf(c).backupOfUnstored, isFalse);
      await session(c).reload();
      expect(stateOf(c).backupOfUnstored, isFalse);
    });
  });

  group('lastStoreIncomplete', () {
    test('stays until the next read or write', () async {
      projector().droppedAscii.add('VXX:GDTS1');
      final c = await opened();
      await session(c)
          .store(_gridTable(_caps, dx: 10), gridColumns: 3, gridRows: 3);
      expect(stateOf(c).lastStoreIncomplete, isTrue);
      projector().droppedAscii.clear();
      await session(c).reload();
      expect(stateOf(c).lastStoreIncomplete, isFalse);
      projector().droppedAscii.add('VXX:GDTS1');
      await session(c)
          .store(_gridTable(_caps, dx: 20), gridColumns: 3, gridRows: 3);
      expect(stateOf(c).lastStoreIncomplete, isTrue);
      projector().droppedAscii.clear();
      await session(c)
          .store(_gridTable(_caps, dx: 30), gridColumns: 3, gridRows: 3);
      expect(stateOf(c).lastStoreIncomplete, isFalse);
    });

    test('a refusal is a warning, with the answer of the projector', () async {
      seed(WarpSlot.pc1, _gridTable(_caps), _caps);
      projector().keepsStoredValues = false;
      final c = await opened();
      await session(c)
          .store(_gridTable(_caps, dx: 10), gridColumns: 3, gridRows: 3);
      expect(stateOf(c).lastStoreIncomplete, isTrue);
      final row = logRows(c).first;
      expect(row.severity, LogSeverity.warning);
      expect(
        row.message,
        matches(
          r'^Free Grid PC-1 stored, but the stored time or the number of '
          r'control points could not be saved \(VXX:GDTS1=1:\d{14} answered '
          r'ER401\)$',
        ),
      );
      await session(c).restoreBackup();
      expect(stateOf(c).lastStoreIncomplete, isTrue);

      // Only one of the two, and no answer at all.
      projector()
        ..keepsStoredValues = true
        ..droppedAscii.add('VXX:GGNS1');
      await session(c)
          .store(_gridTable(_caps, dx: 20), gridColumns: 5, gridRows: 4);
      expect(stateOf(c).lastStoreIncomplete, isTrue);
      expect(
        logRows(c).first.message,
        endsWith('could not be saved (no reply to VXX:GGNS1=1:5:4)'),
      );
    });

    test('a backup without a stored time is of a memory never stored, '
        'whatever it holds', () async {
      seed(WarpSlot.pc1, _gridTable(_caps, dx: 40), _caps);
      final c = await opened();
      await session(c)
          .store(_gridTable(_caps, dx: 10), gridColumns: 3, gridRows: 3);
      expect(stateOf(c).backupOfUnstored, isTrue);
      await session(c).reload();
      expect(stateOf(c).backupOfUnstored, isTrue);
    });
  });
}
