// The fix round of Free Grid point editing: QA-020 (a discard whose re-send
// failed does not go ahead), QA-021 (the marks are tracked and taken off),
// QA-022 (a Store does not start under a drag), UI-R-22 to UI-R-24.

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/core/services/warp_backup_store.dart';
import 'package:projector_grid/features/workspace/domain/free_grid_edit_state.dart';
import 'package:projector_grid/features/workspace/domain/log_event.dart';
import 'package:projector_grid/features/workspace/domain/projector_node.dart';
import 'package:projector_grid/features/workspace/domain/warp_codec.dart';
import 'package:projector_grid/features/workspace/domain/warp_control_grid.dart';
import 'package:projector_grid/features/workspace/domain/warp_model_caps.dart';
import 'package:projector_grid/features/workspace/domain/warp_table.dart';
import 'package:projector_grid/features/workspace/presentation/providers/event_log_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/free_grid_edit_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/warp_backup_store_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/warp_edit_session_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/warp_window_close_guard_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/dialog_parts.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/mode_tile.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/segmented_tabs.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/custom_tooltip.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/geometry/free_grid/free_grid_canvas_card.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/geometry/free_grid/free_grid_controls_card.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/geometry/free_grid/free_grid_painter.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/geometry/free_grid/free_grid_parts.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/geometry_correction_dialog.dart';

import '../helpers/app_fonts.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/test_config_dir.dart';

const _id = '1';
const _ip = '10.0.0.1';
const _mids = 'MIDS1=0028:00:26';
const _putBack =
    'PC-1 could not be put back on the projector. Discard the changes again '
    'to retry, or Store them.';

final WarpModelCaps _caps = lookupWarpModelCaps('001c_00_26')!;

const _node = ProjectorNode(
  id: _id,
  name: 'PT-RQ25K',
  ipAddress: _ip,
  x: 0,
  y: 0,
);

class _MemoryBackups extends WarpBackupStore {
  _MemoryBackups() : super(Directory('unused'));

  final Map<(String, WarpSlot), WarpBackup> saved = {};

  @override
  Future<WarpBackup?> load(String projectorKey, WarpSlot slot) async =>
      saved[(projectorKey, slot)];

  @override
  Future<void> save(WarpBackup backup) async =>
      saved[(backup.projectorKey, backup.slot)] = backup;

  @override
  Future<void> delete(String projectorKey, WarpSlot slot) async =>
      saved.remove((projectorKey, slot));
}

/// A fake whose binary frames can all fail, as a projector that went away.
class _Fake extends FakeProtocolService {
  String? failWith;

  @override
  Future<Uint8List> sendBinaryCommand(
    String ip,
    int port,
    String login,
    String password,
    Uint8List frame,
  ) async {
    if (failWith != null) {
      sentBinary.add((ip, frame));
      throw WarpTransportException(failWith!);
    }
    return super.sendBinaryCommand(ip, port, login, password, frame);
  }
}

WarpTable _gridTable() => tableFromControlGrid(
  WarpControlGrid.identity(
    columns: 3,
    rows: 3,
    panelWidth: _caps.panelWidth,
    panelHeight: _caps.panelHeight,
  ),
  _caps.geometry,
);

enum _Failure { refused, timeout, busy }

enum _Action { close, leave, switchMemory, reload }

void main() {
  useTempConfigDir();
  setUpAll(loadAppFonts);

  late _Fake fake;
  late ProviderContainer container;

  setUp(() {
    fake = _Fake();
    fake.rawResponses['QID'] = 'PT-RQ25K';
    fake.rawResponses['QVX:MIDS1'] = _mids;
  });

  void dialogTest(String name, Future<void> Function(WidgetTester) body) {
    testWidgets(name, (tester) async {
      await body(tester);
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 150));
      }
      debugDefaultTargetPlatformOverride = null;
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      container.dispose();
    });
  }

  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
  }

  Future<void> open(
    WidgetTester tester, {
    Size size = const Size(1920, 1080),
  }) async {
    final e = encodeTable(_gridTable(), WarpEncoding.triple, _caps.bits);
    fake
        .warpFor(_ip)
        .setBlock(
          warpTypeCode(_caps.fullBase, WarpSlot.pc1),
          Uint8List.fromList([...e.head, ...e.points]),
        );
    fake.warpFor(_ip).mode = 3;
    container = ProviderContainer(
      overrides: [
        protocolServiceProvider.overrideWithValue(fake),
        warpBackupStoreProvider.overrideWithValue(_MemoryBackups()),
      ],
    );
    container.read(workspaceProvider.notifier).setNodes([_node]);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) => const GeometryCorrectionDialog(node: _node),
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await settle(tester);
  }

  final paintFinder = find.byKey(const ValueKey('free-grid-paint'));
  final dialog = find.byType(GeometryCorrectionDialog);
  final storeButton = find.byKey(const ValueKey('free-grid-store'));

  FreeGridPainter painter(WidgetTester tester) =>
      tester.widget<CustomPaint>(paintFinder).painter! as FreeGridPainter;

  FreeGridEditState editState() => container.read(freeGridEditProvider(_id));

  Offset pointAt(WidgetTester tester, int i) {
    final p = painter(tester);
    final g = p.grid!;
    return tester.getTopLeft(paintFinder) +
        p.view.toScreen(Offset(g.xAt(i), g.yAt(i)));
  }

  Future<void> clickPoint(WidgetTester tester, int i) async {
    final g = await tester.startGesture(
      pointAt(tester, i),
      kind: PointerDeviceKind.mouse,
    );
    await g.up();
    await tester.pump();
  }

  Future<void> key(
    WidgetTester tester,
    LogicalKeyboardKey k, {
    bool shift = false,
  }) async {
    if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(k);
    if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
  }

  /// Real time passes too: the preview gap is measured with the real clock,
  /// so the wait stays (it lets the throttle elapse on purpose).
  Future<void> flush(WidgetTester tester) async {
    for (var i = 0; i < 3; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 130)),
      );
      await tester.pump(const Duration(milliseconds: 150));
    }
  }

  /// Time for a re-send that waits on the projector (5 s) to give up.
  Future<void> waitOut(WidgetTester tester) async {
    for (var i = 0; i < 80; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Finder tileOf(String label) => find.byWidgetPredicate(
    (w) => w is ModeTile && w.label == label,
    description: 'tile $label',
  );

  String selectedTile(WidgetTester tester) => tester
      .widgetList<ModeTile>(find.byType(ModeTile))
      .singleWhere((t) => t.selected)
      .label;

  WarpSlot? selectedSlot(WidgetTester tester) => tester
      .widget<SegmentedTabs<WarpSlot?>>(find.byType(SegmentedTabs<WarpSlot?>))
      .selected;

  List<Uint8List> frames() => [for (final (_, f) in fake.sentBinary) f];

  List<Uint8List> zeroMarkFrames() => [
    for (final f in frames())
      if (f.length > 9 && f[2] == 0xA9 && f[6] == 0x90) f,
  ];

  List<LogEvent> errors() => container
      .read(eventLogProvider)
      .where((e) => e.severity == LogSeverity.error)
      .toList();

  void inject(_Failure f) {
    switch (f) {
      case _Failure.refused:
        fake.failWith = 'connection refused';
      case _Failure.timeout:
        fake.failWith = 'timed out';
      case _Failure.busy:
        // A poll that holds the projector for good.
        container
            .read(workspaceProvider.notifier)
            .claimNodeForExternalPoll(_id);
    }
  }

  void recover() {
    fake.failWith = null;
    container.read(workspaceProvider.notifier).releaseNodeFromExternalPoll(_id);
  }

  Future<void> trigger(WidgetTester tester, _Action action) async {
    switch (action) {
      case _Action.close:
        await tester.tap(find.byIcon(Icons.close));
      case _Action.leave:
        await tester.tap(tileOf('Keystone'));
      case _Action.switchMemory:
        await tester.tap(find.text('PC-2'));
      case _Action.reload:
        await tester.tap(find.byKey(const ValueKey('free-grid-reload')));
    }
    await tester.pumpAndSettle();
    await tester.tap(
      find.text(switch (action) {
        _Action.close => 'Discard and close',
        _Action.leave => 'Discard and leave',
        _Action.switchMemory => 'Discard and switch',
        _Action.reload => 'Discard and reload',
      }),
    );
  }

  // ------------------------------------------------------------- QA-020

  for (final action in _Action.values) {
    for (final failure in _Failure.values) {
      dialogTest('QA-020 ${action.name}: a stored table that cannot be put '
          'back (${failure.name}) keeps the edits and stays', (tester) async {
        await open(tester);
        await clickPoint(tester, 4);
        await key(tester, LogicalKeyboardKey.arrowRight, shift: true);
        await flush(tester);
        expect(editState().unstored, isTrue);
        final edited = editState().current;

        inject(failure);
        await trigger(tester, action);
        await waitOut(tester);
        await tester.pump();

        // Nothing went ahead.
        expect(dialog, findsOneWidget);
        expect(selectedTile(tester), 'Free Grid');
        expect(selectedSlot(tester), WarpSlot.pc1);
        expect(editState().unstored, isTrue);
        expect(editState().current, same(edited));
        // The footer says what happened, with the reason in its tooltip.
        expect(find.text(_putBack), findsOneWidget);
        final tip = tester.widget<CustomTooltip>(
          find.ancestor(
            of: find.text(_putBack),
            matching: find.byType(CustomTooltip),
          ),
        );
        expect(
          tip.message,
          failure == _Failure.busy
              ? 'Projector busy, try again'
              : switch (failure) {
                  _Failure.refused => 'Connection refused',
                  _ => 'Timed out',
                },
        );
        // And the log names the projector and the memory.
        final row = errors().firstWhere(
          (e) => e.message.startsWith('PC-1 could not be put back'),
        );
        expect(row.projectorIp, _ip);
        expect(row.projectorName, 'PT-RQ25K');

        // The projector is back: the same action goes through.
        recover();
        await trigger(tester, action);
        await settle(tester);
        await flush(tester);
        switch (action) {
          case _Action.close:
            expect(dialog, findsNothing);
          case _Action.leave:
            expect(selectedTile(tester), 'Keystone');
          case _Action.switchMemory:
            expect(selectedSlot(tester), WarpSlot.pc2);
          case _Action.reload:
            expect(editState().unstored, isFalse);
        }
        if (action != _Action.close) expect(editState().unstored, isFalse);
      });
    }
  }

  dialogTest('QA-020 the Discard changes entry keeps the edits too when the '
      're-send fails', (tester) async {
    await open(tester);
    await clickPoint(tester, 4);
    await key(tester, LogicalKeyboardKey.arrowRight, shift: true);
    await flush(tester);
    inject(_Failure.refused);
    await tester.tap(find.byKey(const ValueKey('free-grid-memory-more')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('free-grid-menu-discard')));
    await settle(tester);
    expect(editState().unstored, isTrue);
    expect(find.text(_putBack), findsOneWidget);
    recover();
  });

  dialogTest('QA-020 window close says the changes were discarded only when '
      'the table went back', (tester) async {
    await open(tester);
    await clickPoint(tester, 4);
    await key(tester, LogicalKeyboardKey.arrowRight, shift: true);
    await flush(tester);
    inject(_Failure.refused);
    await tester.runAsync(container.read(warpWindowCloseGuardProvider).settle);
    final rows = container.read(eventLogProvider);
    expect(
      rows.where((e) => e.message.contains('were discarded')),
      isEmpty,
      reason: 'nothing was put back',
    );
    final error = rows.firstWhere(
      (e) => e.message.contains('may still show changes'),
    );
    expect(error.severity, LogSeverity.error);
    expect(
      error.message,
      'PT-RQ25K ($_ip): PC-1 may still show changes that were not stored',
    );
    expect(
      rows.where((e) => e.message.startsWith('PC-1 could not be put back')),
      isEmpty,
      reason: 'the window close has its own row',
    );
    recover();
  });

  // ------------------------------------------------------------- QA-023

  const progress = 'Putting PC-1 back on the projector';

  /// Edited, then Discard and close with the projector holding the frame:
  /// the re-send is running.
  Future<Completer<void>> startHeldDiscard(
    WidgetTester tester, {
    bool withStaleError = false,
  }) async {
    await open(tester);
    await clickPoint(tester, 4);
    await key(tester, LogicalKeyboardKey.arrowRight, shift: true);
    await flush(tester);
    if (withStaleError) {
      inject(_Failure.refused);
      await trigger(tester, _Action.close);
      await waitOut(tester);
      await tester.pump();
      expect(find.text(_putBack), findsOneWidget);
      recover();
    }
    final hold = Completer<void>();
    fake.holdBinary[_ip] = hold;
    await trigger(tester, _Action.close);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    return hold;
  }

  Future<void> finishHeldDiscard(
    WidgetTester tester,
    Completer<void> hold,
  ) async {
    fake.holdBinary.remove(_ip);
    hold.complete();
    await settle(tester);
    await flush(tester);
  }

  dialogTest('QA-023 discard re-send locks the dialog and shows progress', (
    tester,
  ) async {
    final hold = await startHeldDiscard(tester, withStaleError: true);
    expect(editState().puttingBack, isTrue);
    expect(find.text(progress), findsOneWidget);
    expect(find.text(_putBack), findsNothing, reason: 'no stale error line');
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('free-grid-footer-putting-back')),
        matching: find.byType(CircularProgressIndicator),
      ),
      findsOneWidget,
    );
    // Everything that could start something is out of reach.
    expect(tester.widget<FilledButton>(storeButton).onPressed, isNull);
    expect(
      tester
          .widget<SegmentedTabs<WarpSlot?>>(
            find.byType(SegmentedTabs<WarpSlot?>),
          )
          .enabled,
      isFalse,
    );
    for (final k in [
      'free-grid-memory-more',
      'free-grid-reload',
      'free-grid-undo',
      'free-grid-reset-positions',
    ]) {
      expect(
        tester.widget<FreeGridIconButton>(find.byKey(ValueKey(k))).onPressed,
        isNull,
        reason: k,
      );
    }
    expect(
      tester
          .widgetList<ModeTile>(find.byType(ModeTile))
          .where((t) => t.label != 'Free Grid')
          .every((t) => t.onTap == null),
      isTrue,
    );
    expect(
      tester
          .widget<Switch>(find.byKey(const ValueKey('free-grid-switch-live')))
          .onChanged,
      isNull,
    );

    // The projector answers: the action goes ahead.
    await finishHeldDiscard(tester, hold);
    expect(dialog, findsNothing);
  });

  dialogTest('QA-023 a second discard action cannot start while one runs', (
    tester,
  ) async {
    final hold = await startHeldDiscard(tester);
    // The footer spinner never settles: pump for a while instead.
    const wait = Duration(milliseconds: 300);
    await tester.tap(find.text('PC-2'), warnIfMissed: false);
    await tester.pump(wait);
    expect(find.text('Switch to PC-2 without storing?'), findsNothing);
    await tester.tap(tileOf('Keystone'), warnIfMissed: false);
    await tester.pump(wait);
    expect(find.text('Leave Free Grid without storing?'), findsNothing);
    await tester.tap(
      find.byKey(const ValueKey('free-grid-reload')),
      warnIfMissed: false,
    );
    await tester.pump(wait);
    expect(find.text('Reload PC-1 without storing?'), findsNothing);
    await tester.tap(
      find.byKey(const ValueKey('free-grid-memory-more')),
      warnIfMissed: false,
    );
    await tester.pump(wait);
    expect(find.byKey(const ValueKey('free-grid-menu-discard')), findsNothing);
    expect(editState().puttingBack, isTrue);
    await finishHeldDiscard(tester, hold);
    expect(dialog, findsNothing);
  });

  dialogTest('QA-023 close is refused while the re-send runs', (tester) async {
    final hold = await startHeldDiscard(tester);
    const wait = Duration(milliseconds: 300);
    await tester.tap(find.byIcon(Icons.close), warnIfMissed: false);
    await tester.pump(wait);
    expect(find.text('Close without storing?'), findsNothing);
    expect(dialog, findsOneWidget);
    await key(tester, LogicalKeyboardKey.escape);
    await tester.pump(wait);
    expect(find.text('Close without storing?'), findsNothing);
    expect(dialog, findsOneWidget);
    expect(editState().unstored, isTrue, reason: 'nothing was dropped yet');
    await finishHeldDiscard(tester, hold);
    expect(dialog, findsNothing);
  });

  dialogTest('QA-023 a failed re-send frees the dialog and says why', (
    tester,
  ) async {
    await open(tester);
    await clickPoint(tester, 4);
    await key(tester, LogicalKeyboardKey.arrowRight, shift: true);
    await flush(tester);
    inject(_Failure.refused);
    await trigger(tester, _Action.switchMemory);
    await waitOut(tester);
    await tester.pump();
    expect(editState().puttingBack, isFalse);
    expect(find.text(progress), findsNothing);
    expect(find.text(_putBack), findsOneWidget);
    expect(tester.widget<FilledButton>(storeButton).onPressed, isNotNull);
    recover();
  });

  dialogTest('QA-023 layout: footer and header keep their rects during the '
      're-send', (tester) async {
    await open(tester);
    await clickPoint(tester, 4);
    await key(tester, LogicalKeyboardKey.arrowRight, shift: true);
    await flush(tester);
    final keys = <Finder>[
      find.byType(DialogFooter),
      storeButton,
      find.byKey(freeGridCanvasCardKey),
      find.byKey(freeGridControlsCardKey),
      find.byKey(const ValueKey('free-grid-undo')),
      find.byKey(const ValueKey('free-grid-redo')),
      find.byKey(const ValueKey('free-grid-reset-positions')),
      find.byKey(const ValueKey('free-grid-paint')),
      find.byKey(const ValueKey('free-grid-note')),
      find.byKey(const ValueKey('free-grid-memory-tabs')),
      find.byKey(const ValueKey('free-grid-reload')),
      find.byKey(const ValueKey('geometry-mode-tiles')),
    ];
    List<Rect> rects() => [for (final f in keys) tester.getRect(f)];
    final before = rects();
    final hold = Completer<void>();
    fake.holdBinary[_ip] = hold;
    await trigger(tester, _Action.close);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text(progress), findsOneWidget);
    expect(rects(), before);
    await finishHeldDiscard(tester, hold);
  });

  // ------------------------------------------------------------- QA-021

  dialogTest('QA-021 the selection marks come off after a read that failed', (
    tester,
  ) async {
    await open(tester);
    await clickPoint(tester, 4);
    await flush(tester);
    final marks = fake.warpFor(_ip).marks;
    expect(marks, isNotNull);
    expect(marks!.any((m) => m != 0), isTrue, reason: 'point 4 is marked');

    fake.warpFor(_ip).corruptReadChecksum = true;
    await tester.tap(find.byKey(const ValueKey('free-grid-reload')));
    await settle(tester);
    await flush(tester);
    expect(container.read(warpEditSessionProvider(_id)).table, isNull);
    expect(
      container.read(warpEditSessionProvider(_id).notifier).overlayMayBeOn(),
      isTrue,
    );

    await tester.tap(tileOf('Keystone'));
    await settle(tester);
    await flush(tester);
    expect(fake.warpFor(_ip).marks!.every((m) => m == 0), isTrue);
    expect(
      container.read(warpEditSessionProvider(_id).notifier).overlayMayBeOn(),
      isFalse,
    );
  });

  dialogTest('QA-021 the marks come off when the mode is left', (tester) async {
    await open(tester);
    await clickPoint(tester, 4);
    await flush(tester);
    expect(fake.warpFor(_ip).marks!.any((m) => m != 0), isTrue);
    await tester.tap(tileOf('Keystone'));
    await settle(tester);
    expect(selectedTile(tester), 'Keystone');
    expect(fake.warpFor(_ip).marks!.every((m) => m == 0), isTrue);
  });

  dialogTest('QA-021 the marks come off when the dialog is closed', (
    tester,
  ) async {
    await open(tester);
    await clickPoint(tester, 4);
    await flush(tester);
    expect(fake.warpFor(_ip).marks!.any((m) => m != 0), isTrue);
    await tester.tap(find.byIcon(Icons.close));
    await settle(tester);
    await flush(tester);
    expect(dialog, findsNothing);
    expect(fake.warpFor(_ip).marks!.every((m) => m == 0), isTrue);
  });

  dialogTest('QA-021 the marks come off when the window closes', (
    tester,
  ) async {
    await open(tester);
    await clickPoint(tester, 4);
    await flush(tester);
    expect(fake.warpFor(_ip).marks!.any((m) => m != 0), isTrue);
    final guard = container.read(warpWindowCloseGuardProvider);
    await tester.runAsync(guard.settle);
    expect(fake.warpFor(_ip).marks!.every((m) => m == 0), isTrue);
    // The cursor went with them.
    final cursors = [
      for (final f in frames())
        if (f.length > 4 && f[2] == 0xAC && f[3] == 0x07) f,
    ];
    expect(cursors.last[4], 0);
    expect(zeroMarkFrames(), isNotEmpty);
  });

  // ------------------------------------------------------------- QA-022

  dialogTest('QA-022 Store cannot start under a drag that goes on', (
    tester,
  ) async {
    await open(tester);
    await clickPoint(tester, 4);
    await key(tester, LogicalKeyboardKey.arrowRight, shift: true);
    final g = await tester.startGesture(
      pointAt(tester, 4),
      kind: PointerDeviceKind.mouse,
    );
    await g.moveBy(const Offset(30, 0));
    await tester.pump();
    expect(editState().dragging, isTrue);
    // The button keeps its look (UI-R-29); the click does nothing.
    expect(tester.widget<FilledButton>(storeButton).onPressed, isNotNull);
    final saves = fake.warpFor(_ip).saves.length;
    await tester.tap(storeButton, warnIfMissed: false);
    await tester.pump();
    expect(fake.warpFor(_ip).saves.length, saves);
    expect(editState().dragging, isTrue);
    await g.up();
    await tester.pump();
    expect(tester.widget<FilledButton>(storeButton).onPressed, isNotNull);
  });

  // ------------------------------------------------------------ UI-R-22..24

  dialogTest('UI-R-22 the points inside the rubber band are highlighted', (
    tester,
  ) async {
    await open(tester);
    final centre = pointAt(tester, 4);
    final g = await tester.startGesture(
      centre + const Offset(-40, -40),
      kind: PointerDeviceKind.mouse,
    );
    await g.moveBy(const Offset(80, 80));
    await tester.pump();
    expect(painter(tester).rubberHits, {4});
    expect(
      painter(tester).colors.bandFill,
      Theme.of(tester.element(paintFinder)).colorScheme.primaryContainer,
    );
    await g.moveTo(centre + const Offset(-30, -30));
    await tester.pump();
    expect(painter(tester).rubberHits, isEmpty);
    await g.up();
    await tester.pump();
    expect(painter(tester).rubberHits, isEmpty);
  });

  dialogTest('UI-R-23 the compact caption counts the rubber band', (
    tester,
  ) async {
    await open(tester, size: const Size(800, 590));
    expect(find.text('none'), findsOneWidget);
    final centre = pointAt(tester, 4);
    final g = await tester.startGesture(
      centre + const Offset(-30, -30),
      kind: PointerDeviceKind.mouse,
    );
    await g.moveBy(const Offset(60, 60));
    await tester.pump();
    expect(find.text('1 in the area'), findsOneWidget);
    expect(find.text('none'), findsNothing);
    await g.up();
    await tester.pump();
    expect(find.textContaining('in the area'), findsNothing);
    expect(find.text('1 point, column 2, row 2'), findsOneWidget);
  });

  dialogTest('UI-R-24 the Mixed placeholder takes only a colour', (
    tester,
  ) async {
    await open(tester);
    await clickPoint(tester, 0);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await clickPoint(tester, 8);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    expect(find.text('Mixed'), findsWidgets);
    final fields = tester.widgetList<TextField>(find.byType(TextField));
    final mixed = fields.firstWhere((f) => f.decoration?.hintText == 'Mixed');
    final style = mixed.decoration!.hintStyle!;
    expect(style.fontSize, isNull);
    expect(style.fontFamily, isNull);
    expect(style.fontWeight, isNull);
    expect(style.color, AppText.of(tester.element(paintFinder)).tertiary);
  });
}
