import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/core/services/panasonic_protocol_service.dart';
import 'package:projector_grid/features/workspace/domain/projector_node.dart';
import 'package:projector_grid/features/workspace/presentation/providers/alignment_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/app_settings_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/project_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/selection_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';

import '../helpers/fake_protocol_service.dart';
import '../helpers/provider_harness.dart';
import '../helpers/test_config_dir.dart';

/// Alignment mode while the project it belongs to is replaced. Project A is
/// one row of three open projectors at 10.0.0.1 to 3; the third has a shutter
/// fade.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final configDir = useTempConfigDir();

  late ProviderContainer c;
  late FakeProtocolService fake;

  const a = 'a.pgrid';
  // What Save As makes of A, with the addresses of another rig.
  const copy = 'copy.pgrid';
  const other = 'other.pgrid';
  const startNew = 'New';

  String at(String name) => '${configDir().path}${Platform.pathSeparator}$name';
  ProjectStateNotifier project() => c.read(projectStateProvider.notifier);
  WorkspaceNotifier workspace() => c.read(workspaceProvider.notifier);
  AlignmentNotifier mode() => c.read(alignmentProvider.notifier);
  AlignmentState state() => c.read(alignmentProvider);

  void write(
    String name, {
    required String net,
    required String ids,
    int count = 3,
  }) => File(at(name)).writeAsStringSync(
    jsonEncode({
      'version': 2,
      'groups': <Object>[],
      'nodes': [
        for (var i = 1; i <= count; i++)
          {
            'id': '$ids$i',
            'name': 'Proj $i',
            'ipAddress': '$net.$i',
            'port': 1024,
            'login': 'admin1',
            'password': 'pw',
            'x': 40.0 + 140 * (i - 1),
            'y': 40.0,
          },
      ],
      'scheduledTasks': <Object>[],
    }),
  );

  /// Everything sent since the last call, with its address.
  List<String> takeSent() {
    final sent = [for (final (ip, cmd) in fake.sentCommands) '$ip $cmd'];
    fake.sentCommands.clear();
    return sent;
  }

  Future<void> replaceBy(String what) async {
    if (what == startNew) {
      project().newProject();
    } else {
      await project().openProject(at(what));
    }
    await pumpEventQueue();
  }

  setUp(() async {
    fake = FakeProtocolService()
      ..rawResponses.addAll({
        'QSH': '0',
        'QTS': '00',
        'QVX:SEFS1': 'SEFS1=0.0',
        'QVX:SEFS2': 'SEFS2=0.0',
      });
    for (final net in ['10.0.0', '10.0.9']) {
      fake.rawResponsesByIp['$net.3'] = {
        'QVX:SEFS1': 'SEFS1=2.0',
        'QVX:SEFS2': 'SEFS2=1.5',
      };
      for (var i = 1; i <= 3; i++) {
        fake.reachable['$net.$i'] = true;
        fake.pollResults['$net.$i'] = (ProbeResult.online, telemetry());
      }
    }
    write(a, net: '10.0.0', ids: 'n');
    write(copy, net: '10.0.9', ids: 'n');
    write(other, net: '10.0.9', ids: 'm');
    c = ProviderContainer(
      overrides: [
        protocolServiceProvider.overrideWithValue(fake),
        projectSaveDialogProvider.overrideWithValue(
          ({
            required title,
            required defaultName,
            required filterLabel,
            required extension,
            initialDirectory,
          }) async => at('saved.pgrid'),
        ),
      ],
    );
    addTearDown(c.dispose);
    c.read(projectStateProvider);
    c.read(alignmentProvider);
    await replaceBy(a);
  });

  const fadeToZero = ['10.0.0.3 VXX:SEFS1=0.0', '10.0.0.3 VXX:SEFS2=0.0'];
  const fadeBack = ['10.0.0.3 VXX:SEFS1=2.0', '10.0.0.3 VXX:SEFS2=1.5'];
  // The restore of the mode as it is right after it was entered.
  const restoreOfA = [
    '10.0.0.1 OTS:00',
    '10.0.0.2 OSH:0',
    '10.0.0.3 OSH:0',
    ...fadeBack,
  ];

  /// The mode is on in A with the focus on its first projector.
  Future<void> enterInA() async {
    await mode().enter();
    await pumpEventQueue();
    expect(state().active, isTrue);
    expect(takeSent(), [
      ...fadeToZero,
      '10.0.0.1 OTS:07',
      '10.0.0.2 OSH:1',
      '10.0.0.3 OSH:1',
    ]);
  }

  void expectOff() {
    expect((state().active, state().busy), (false, false));
    expect(state().scope, isEmpty);
    expect(state().focusedId, isNull);
  }

  /// The mode turns on in the open project and closes its projectors only.
  Future<void> expectEntersAgain({String net = '10.0.9'}) async {
    takeSent();
    await mode().enter();
    await pumpEventQueue();
    expect((state().active, state().busy), (true, false));
    expect(state().scope, {for (final n in c.read(workspaceProvider)) n.id});
    expect(takeSent(), [
      '$net.3 VXX:SEFS1=0.0',
      '$net.3 VXX:SEFS2=0.0',
      '$net.1 OTS:07',
      '$net.2 OSH:1',
      '$net.3 OSH:1',
    ]);
  }

  group('the mode is on:', () {
    for (final what in [copy, a, other, startNew]) {
      test('$what ends it and puts the projectors of A back', () async {
        await enterInA();
        await replaceBy(what);

        expect(takeSent(), restoreOfA);
        expectOff();
        expect(c.read(appSettingsProvider).pendingFadeRestores, isEmpty);
        expect(c.read(selectionProvider), isEmpty);

        // The keys of the mode do nothing, and the selection is free again.
        mode().next();
        mode().toggleShowAll();
        await mode().exit();
        workspace().selectAll();
        await pumpEventQueue();
        expect(takeSent(), isEmpty);
        expect(c.read(selectionProvider), {
          for (final n in c.read(workspaceProvider)) n.id,
        });
      });
    }

    for (final what in [copy, a]) {
      test('$what: the restore is not shown on its cards', () async {
        await enterInA();
        // Its own answers come later.
        for (final net in ['10.0.0', '10.0.9']) {
          for (var i = 1; i <= 3; i++) {
            fake.holdPolls['$net.$i'] = Completer<void>();
          }
        }
        await replaceBy(what);

        expect(takeSent(), restoreOfA);
        for (final n in c.read(workspaceProvider)) {
          expect(
            (n.shutterStatus, n.testPattern),
            (ShutterStatus.closed, null),
            reason: n.ipAddress,
          );
        }
        for (final hold in fake.holdPolls.values) {
          hold.complete();
        }
        await pumpEventQueue();
        for (final n in c.read(workspaceProvider)) {
          expect(
            (n.shutterStatus, n.testPattern),
            (ShutterStatus.open, 'OTS:00'),
            reason: n.ipAddress,
          );
        }
      });
    }

    test('a command under way is let finish, then everything is put '
        'back', () async {
      await enterInA();
      final hold = fake.holdCommands['10.0.0.2'] = Completer<void>();
      mode().next();
      await pumpEventQueue();
      expect(
        takeSent(),
        unorderedEquals(['10.0.0.1 OSH:1', '10.0.0.2 OTS:07']),
      );

      await replaceBy(copy);
      // The others are put back at once, the one with a command out after it.
      final others = takeSent();
      expect(others, isNotEmpty);
      expect(others.where((s) => s.startsWith('10.0.0.2')), isEmpty);
      hold.complete();
      await pumpEventQueue();
      final late = takeSent();
      expect(late.where((s) => !s.startsWith('10.0.0.2')), isEmpty);
      expect(
        [...others, ...late],
        unorderedEquals([
          '10.0.0.1 OTS:00',
          '10.0.0.2 OTS:00',
          '10.0.0.3 OSH:0',
          '10.0.0.1 OSH:0',
          '10.0.0.2 OSH:0',
          ...fadeBack,
        ]),
      );
      expectOff();
      await expectEntersAgain();
    });

    test('a restore that hangs sends nothing to the open project', () async {
      await enterInA();
      final hold = fake.holdCommands['10.0.0.2'] = Completer<void>();
      await replaceBy(copy);
      expect(takeSent(), restoreOfA);
      expect((state().active, state().busy), (false, true));

      mode().next();
      await mode().enter();
      await pumpEventQueue();
      expect(takeSent(), isEmpty);

      hold.complete();
      await pumpEventQueue();
      expect(takeSent(), isEmpty);
      expectOff();
      await expectEntersAgain();
    });

    test('a fade that could not be put back waits for its projector', () async {
      await enterInA();
      fake.commandSucceeds['10.0.0.3'] = false;
      await replaceBy(copy);
      expect(takeSent(), [
        '10.0.0.1 OTS:00',
        '10.0.0.2 OSH:0',
        '10.0.0.3 OSH:0',
        '10.0.0.3 VXX:SEFS1=2.0',
      ]);
      expectOff();
      expect(c.read(appSettingsProvider).pendingFadeRestores, {
        '10.0.0.3': (fadeIn: '2.0', fadeOut: '1.5'),
      });

      fake.commandSucceeds.clear();
      await replaceBy(a);
      expect(takeSent(), fadeBack);
      expect(c.read(appSettingsProvider).pendingFadeRestores, isEmpty);
    });

    test('an exit under way is not shown on the cards of a copy', () async {
      await enterInA();
      final hold = fake.holdCommands['10.0.0.1'] = Completer<void>();
      final leaving = mode().exit();
      await pumpEventQueue();
      expect(takeSent(), restoreOfA);
      fake.holdPolls['10.0.9.1'] = Completer<void>();
      await replaceBy(copy);
      hold.complete();
      await leaving;
      await pumpEventQueue();

      expect(takeSent(), isEmpty);
      expectOff();
      expect(c.read(workspaceProvider).first.testPattern, isNull);
    });

    test('undo, polls, a deleted card and Save As do not end it', () async {
      await enterInA();
      void expectOn(String after) {
        expect(state().active, isTrue, reason: after);
        expect(state().scope, {'n1', 'n2', 'n3'}, reason: after);
        expect(takeSent(), isEmpty, reason: after);
      }

      drag(c, 'n3', const Offset(0, 300));
      await pumpEventQueue();
      expectOn('a drag');
      workspace().undo();
      await pumpEventQueue();
      expectOn('an undo');
      await workspace().refreshAll();
      await pumpEventQueue();
      expectOn('a poll');
      workspace().deleteNode('n3');
      await pumpEventQueue();
      expectOn('a delete');
      workspace().undo();
      await pumpEventQueue();
      expectOn('an undo of the delete');
      expect(await project().saveProjectAs(), isTrue);
      await pumpEventQueue();
      expect(c.read(projectStateProvider).currentFilePath, at('saved.pgrid'));
      expectOn('Save As');

      await mode().exit();
      expect(takeSent(), restoreOfA);
      expect(c.read(workspaceProvider).first.testPattern, 'OTS:00');
    });
  });

  group('the mode is being entered:', () {
    /// The entry under way: null once it is over, or what it threw.
    late Future<Object?> entering;

    Future<void> startEntering({Set<String>? selection}) async {
      entering = mode()
          .enter(selection: selection)
          .then<Object?>((_) => null, onError: (Object e) => e);
      await pumpEventQueue();
      expect((state().active, state().busy), (false, true));
    }

    void deleteAll() {
      workspace().selectAll();
      workspace().deleteSelected();
    }

    /// The deleted cards are back and answer again.
    Future<void> undoDelete() async {
      workspace().undo();
      await workspace().refreshAll();
      await pumpEventQueue();
    }

    for (final what in [copy, a, other, startNew]) {
      test('$what during the reads stops it, nothing is sent', () async {
        final hold = fake.holdRaw['10.0.0.1'] = Completer<void>();
        await startEntering();
        await replaceBy(what);
        expectOff();
        expect(takeSent(), isEmpty);

        // The next entry does not wait for the read that still hangs.
        fake.holdRaw.clear();
        if (what == startNew) await replaceBy(other);
        await expectEntersAgain(net: what == a ? '10.0.0' : '10.0.9');
        final scope = state().scope;

        hold.complete();
        expect(await entering, isNull);
        await pumpEventQueue();
        expect(takeSent(), isEmpty);
        expect((state().active, state().busy), (true, false));
        expect(state().scope, scope);
      });

      test('$what during the fades stops it and puts them back', () async {
        fake.rawResponsesByIp['10.0.0.1'] = {
          'QVX:SEFS1': 'SEFS1=3.0',
          'QVX:SEFS2': 'SEFS2=3.0',
        };
        final hold = fake.holdCommands['10.0.0.3'] = Completer<void>();
        await startEntering();
        await replaceBy(what);
        expect(takeSent(), [
          '10.0.0.1 VXX:SEFS1=0.0',
          '10.0.0.3 VXX:SEFS1=0.0',
          '10.0.0.1 VXX:SEFS2=0.0',
        ]);

        hold.complete();
        expect(await entering, isNull);
        await pumpEventQueue();
        expect(takeSent(), [
          '10.0.0.1 VXX:SEFS1=3.0',
          '10.0.0.3 VXX:SEFS1=2.0',
          '10.0.0.1 VXX:SEFS2=3.0',
          '10.0.0.3 VXX:SEFS2=1.5',
        ]);
        expectOff();
        expect(c.read(appSettingsProvider).pendingFadeRestores, isEmpty);

        fake.rawResponsesByIp.remove('10.0.0.1');
        if (what == startNew) await replaceBy(other);
        await expectEntersAgain(net: what == a ? '10.0.0' : '10.0.9');
      });
    }

    test('a fade that could not be put back waits for its projector', () async {
      final hold = fake.holdCommands['10.0.0.3'] = Completer<void>();
      await startEntering();
      await replaceBy(copy);
      takeSent();
      fake.commandSucceeds['10.0.0.3'] = false;
      hold.complete();
      expect(await entering, isNull);
      expect(takeSent(), ['10.0.0.3 VXX:SEFS1=2.0']);
      expectOff();
      expect(c.read(appSettingsProvider).pendingFadeRestores, {
        '10.0.0.3': (fadeIn: '2.0', fadeOut: '1.5'),
      });

      fake.commandSucceeds.clear();
      await replaceBy(a);
      expect(takeSent(), fadeBack);
      expect(c.read(appSettingsProvider).pendingFadeRestores, isEmpty);
    });

    test('from the web page, with its own selection', () async {
      final hold = fake.holdRaw['10.0.0.2'] = Completer<void>();
      await startEntering(selection: {'n2', 'n3'});
      await replaceBy(copy);
      expectOff();
      hold.complete();
      expect(await entering, isNull);
      await pumpEventQueue();
      expect(takeSent(), isEmpty);

      await mode().enter(selection: {'n2', 'n3'});
      await pumpEventQueue();
      expect(state().scope, {'n2', 'n3'});
      expect(state().focusedId, 'n2');
      expect(takeSent(), [
        '10.0.9.3 VXX:SEFS1=0.0',
        '10.0.9.3 VXX:SEFS2=0.0',
        '10.0.9.2 OTS:07',
        '10.0.9.3 OSH:1',
      ]);
    });

    test('the projectors not read yet are left alone', () async {
      for (var i = 1; i <= 9; i++) {
        fake.reachable['10.0.5.$i'] = true;
        fake.pollResults['10.0.5.$i'] = (ProbeResult.online, telemetry());
      }
      write('nine.pgrid', net: '10.0.5', ids: 'k', count: 9);
      await replaceBy('nine.pgrid');
      final hold = fake.holdRaw['10.0.5.1'] = Completer<void>();
      await startEntering();
      await replaceBy(copy);
      hold.complete();
      expect(await entering, isNull);
      await pumpEventQueue();
      expect(fake.sentRaw.where((e) => e.$1 == '10.0.5.8'), isNotEmpty);
      expect(fake.sentRaw.where((e) => e.$1 == '10.0.5.9'), isEmpty);
      expect(takeSent(), isEmpty);
    });

    test('all cards deleted during the reads', () async {
      final hold = fake.holdRaw['10.0.0.1'] = Completer<void>();
      await startEntering();
      deleteAll();
      await pumpEventQueue();
      expectOff();
      hold.complete();
      expect(await entering, isNull);
      await pumpEventQueue();
      expect(takeSent(), isEmpty);
      await undoDelete();
      await expectEntersAgain(net: '10.0.0');
    });

    test('all cards deleted during the fades', () async {
      final hold = fake.holdCommands['10.0.0.3'] = Completer<void>();
      await startEntering();
      deleteAll();
      hold.complete();
      expect(await entering, isNull);
      await pumpEventQueue();
      expect(takeSent(), [...fadeToZero, ...fadeBack]);
      expectOff();
      expect(c.read(appSettingsProvider).pendingFadeRestores, isEmpty);
      await undoDelete();
      await expectEntersAgain(net: '10.0.0');
    });

    test('a card deleted during the reads stays out of the mode', () async {
      final hold = fake.holdRaw['10.0.0.1'] = Completer<void>();
      await startEntering();
      workspace().deleteNode('n3');
      hold.complete();
      expect(await entering, isNull);
      await pumpEventQueue();
      expect(state().scope, {'n1', 'n2'});
      expect(takeSent(), ['10.0.0.1 OTS:07', '10.0.0.2 OSH:1']);
    });

    test('only a projector that does not answer is left', () async {
      final hold = fake.holdRaw['10.0.0.1'] = Completer<void>();
      fake.rawResponsesByIp['10.0.0.1'] = {'QSH': null};
      await startEntering();
      workspace().deleteNode('n2');
      workspace().deleteNode('n3');
      hold.complete();
      expect(await entering, isNull);
      await pumpEventQueue();
      expectOff();
      expect(takeSent(), isEmpty);
    });
  });
}
