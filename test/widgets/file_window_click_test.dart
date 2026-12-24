import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/core/services/external_links.dart';
import 'package:projector_grid/core/services/panasonic_protocol_service.dart';
import 'package:projector_grid/features/workspace/domain/panel_file.dart';
import 'package:projector_grid/features/workspace/presentation/providers/app_settings_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/panel_file_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/project_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/selection_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/warp_diagnostics_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/control_bar/control_bar_parts.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/custom_tooltip.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/projector_card.dart';

import '../helpers/app_fonts.dart';
import '../helpers/app_harness.dart';
import '../helpers/fake_file_window.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/held_project_read.dart';
import '../helpers/panel_edit_harness.dart' show editPanel;
import '../helpers/poll.dart';
import '../helpers/provider_harness.dart';
import '../helpers/test_config_dir.dart';
import '../helpers/workspace_button_ring.dart';

const _enter = LogicalKeyboardKey.enter;
const _half = Duration(milliseconds: 500);
const _ms = Duration(milliseconds: 1);

/// The app goes on when a file window of the system has closed, and what the
/// operator did last in that window (a double click, a held Enter) goes on
/// over the app. The shutter of the selected projector is what it must not
/// reach.
void main() {
  final configDir = useTempConfigDir();
  setUpAll(loadAppFonts);

  late FakeProtocolService fake;
  late FakeFileWindows windows;
  late ProviderContainer c;
  late List<String> windowCalls;
  late List<Object?> menus;

  String at(String name) => '${configDir().path}${Platform.pathSeparator}$name';

  final shutterClose = find.byWidgetPredicate(
    (w) => w is CommandButton && w.label == 'Close',
  );

  /// The app with two projectors, the first one selected, on the General tab.
  Future<void> pump(WidgetTester tester) async {
    windows = FakeFileWindows();
    fake = FakeProtocolService();
    for (final id in ['1', '2']) {
      fake.pollResults['10.0.0.$id'] = (ProbeResult.online, telemetry());
    }
    menus = [];
    // The native menu bar the app builds on macOS talks to this channel.
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.menu, (call) async {
      if (call.method == 'Menu.setMenus') {
        menus = (call.arguments as Map)['0'] as List<Object?>;
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.menu, null),
    );
    windowCalls = await pumpApp(tester, fake);
    c = appContainer(tester);
    c.read(workspaceProvider.notifier).setNodes([
      node('1'),
      node('2', x: 500, y: 300),
    ]);
    c.read(selectionProvider.notifier).set({'1'});
    await tester.pumpAndSettle();
  }

  /// [body], after which no file window is left with its limit running.
  void appTest(
    String name,
    Future<void> Function(WidgetTester tester) body, {
    TestVariant<Object?> variant = const DefaultTestVariant(),
  }) => testWidgets(name, (tester) async {
    await pump(tester);
    await body(tester);
    for (final w in windows.opened) {
      w.end();
    }
    await tester.pump(_half * 2);
  }, variant: variant);

  /// The commands since the last call.
  List<String> sent() {
    final commands = [for (final (_, cmd) in fake.sentCommands) cmd];
    fake.sentCommands.clear();
    return commands;
  }

  Future<void> click(WidgetTester tester, Finder target) async {
    // An ignored press hits nothing, which is no fault of the test.
    await tester.tap(
      target,
      kind: PointerDeviceKind.mouse,
      warnIfMissed: false,
    );
    await tester.pump();
  }

  Future<void> key(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyEvent(key);
    await tester.pump();
  }

  Future<void> ctrl(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(key);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
  }

  /// The pages the app opens from now on, instead of a browser.
  List<String> recordLinks() {
    final opened = <String>[];
    debugOpenInBrowserOverride = opened.add;
    addTearDown(() => debugOpenInBrowserOverride = null);
    return opened;
  }

  /// Everything in the app that opens a file window.
  final places = <String, Future<Object?> Function()>{
    'Open Project': () => c
        .read(projectStateProvider.notifier)
        .pickAndOpenProject(confirmChanges: () async => true),
    'Save As': () => c.read(projectStateProvider.notifier).saveProjectAs(),
    'Export Panel': () => c.read(panelFileProvider.notifier).exportPanel(),
    'Import Panel': () => c.read(panelFileProvider.notifier).pickFile(),
    'the diagnostics': () => c.read(warpDiagnosticsSaveDialogProvider)(
      title: 'Save diagnostics',
      defaultName: 'a.txt',
      filterLabel: 'Text file',
      extension: 'txt',
    ),
  };

  for (final MapEntry(key: place, value: open) in places.entries) {
    for (final (how, file) in [('a file', 'x.none'), ('Cancel', null)]) {
      appTest('$place, $how: no click and no Enter for half a second', (
        tester,
      ) async {
        expect(focusInside(tester, shutterClose), isTrue);
        await tester.pump();
        Object? result = 'none yet';
        unawaited(open().then((r) => result = r));
        await tester.pump();
        await tester.pump(const Duration(seconds: 3));

        // While the window is open the projectors stay under control.
        await click(tester, shutterClose);
        await key(tester, _enter);
        expect(sent(), ['OSH:1', 'OSH:1']);

        windows.opened.single.answer(file == null ? null : at(file));
        await click(tester, shutterClose);
        await key(tester, _enter);
        await tester.pump(_half - _ms);
        await click(tester, shutterClose);
        await key(tester, _enter);
        expect(sent(), isEmpty);

        await tester.pump(_ms * 2);
        await click(tester, shutterClose);
        expect(sent(), ['OSH:1'], reason: 'the first click after it');
        await key(tester, _enter);
        expect(sent(), ['OSH:1'], reason: 'the first Enter after it');

        // The app has gone on though the process of the window has not ended.
        await pollUntilPumped(
          tester,
          () => result != 'none yet',
          reason: '$place to go on',
        );
        expect(windows.opened.single.stops, 0);
      });
    }
  }

  appTest('nothing reaches the old project while the new one loads', (
    tester,
  ) async {
    File(at('b.pgrid')).writeAsStringSync(
      jsonEncode({'version': 2, 'groups': <Object>[], 'nodes': <Object>[]}),
    );
    final hold = HeldProjectRead();
    IOOverrides.global = hold;
    addTearDown(() => IOOverrides.global = null);
    focusInside(tester, shutterClose);
    unawaited(places['Open Project']!());
    await tester.pump();
    windows.opened.single.answer(at('b.pgrid'));
    for (var i = 0; i < 200 && !hold.read.isCompleted; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    await tester.pump(const Duration(milliseconds: 60));
    await click(tester, shutterClose);
    await key(tester, _enter);
    expect(c.read(workspaceProvider), hasLength(2), reason: 'still loading');
    expect(sent(), isEmpty);

    IOOverrides.global = null;
    hold.finish.complete();
    await pollUntilPumped(
      tester,
      () => c.read(workspaceProvider).isEmpty,
      reason: 'the new project',
    );
  });

  group('for half a second after a file window has closed', () {
    Future<void> close(WidgetTester tester) async {
      unawaited(places['Save As']!());
      await tester.pump();
      windows.opened.last.answer(null);
      await tester.pump(const Duration(milliseconds: 60));
    }

    appTest('a press does nothing when it is let go later', (tester) async {
      await close(tester);
      final press = await tester.startGesture(
        tester.getCenter(shutterClose),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump(_half * 2);
      await press.up();
      await tester.pump();
      expect(sent(), isEmpty);
      await click(tester, shutterClose);
      expect(sent(), ['OSH:1']);
    });

    appTest('a press from just before it does nothing either', (tester) async {
      unawaited(places['Save As']!());
      await tester.pump();
      final press = await tester.startGesture(
        tester.getCenter(shutterClose),
        kind: PointerDeviceKind.mouse,
      );
      windows.opened.last.answer(null);
      await tester.pump(const Duration(milliseconds: 60));
      await press.up();
      await tester.pump();
      expect(sent(), isEmpty);
      await tester.pump(_half);
      await click(tester, shutterClose);
      expect(sent(), ['OSH:1']);
    });

    appTest('a card is not selected, which happens on the raw press', (
      tester,
    ) async {
      final card = find.byWidgetPredicate(
        (w) => w is ProjectorCard && w.node.id == '2',
      );
      await close(tester);
      await click(tester, card);
      expect(c.read(selectionProvider), {'1'});
      await tester.pump(_half);
      await click(tester, card);
      expect(c.read(selectionProvider), {'2'});
      await tester.pump(_half);
    });

    appTest('an open menu stays as it is', (tester) async {
      await tester.tap(find.text('File'), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(find.text('Open Project'), findsOneWidget);
      windows.opened.clear();
      await close(tester);
      await click(tester, shutterClose);
      await click(tester, find.text('Open Project'));
      await key(tester, LogicalKeyboardKey.escape);
      expect(find.text('Open Project'), findsOneWidget);
      expect(windows.opened, hasLength(1));
      await tester.pump(_half);
      await key(tester, LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('Open Project'), findsNothing);
      expect(sent(), isEmpty);
    });

    appTest('Documentation of the Help menu opens no browser', (tester) async {
      final opened = recordLinks();
      await tester.tap(find.text('Help'), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      await close(tester);
      await click(tester, find.text('Documentation'));
      expect(opened, isEmpty);
      await tester.pump(_half);
      await click(tester, find.text('Documentation'));
      expect(opened, ['https://projectorgrid.com/docs/']);
      await tester.pumpAndSettle();
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

    appTest('a held Enter does nothing until it is let go', (tester) async {
      focusInside(tester, shutterClose);
      await tester.pump();
      await close(tester);
      await tester.sendKeyDownEvent(_enter);
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 33));
        await tester.sendKeyRepeatEvent(_enter);
      }
      expect(sent(), isEmpty);
      await tester.sendKeyUpEvent(_enter);
      expect(HardwareKeyboard.instance.physicalKeysPressed, isEmpty);
      await key(tester, _enter);
      expect(sent(), ['OSH:1']);
    });

    appTest('the shortcuts wait, a Ctrl held on into the time after it works', (
      tester,
    ) async {
      await close(tester);
      await ctrl(tester, LogicalKeyboardKey.digit2);
      expect(c.read(appSettingsProvider).isMonitoringView, isFalse);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump(_half);
      await tester.sendKeyEvent(LogicalKeyboardKey.digit2);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(c.read(appSettingsProvider).isMonitoringView, isTrue);
    });

    appTest('the native menu of macOS waits', (tester) async {
      int? idOf(List<Object?> items, String label) {
        for (final raw in items) {
          final item = raw as Map<Object?, Object?>;
          if (item['label'] == label) return item['id'] as int;
          final children = item['children'] as List<Object?>?;
          final id = children == null ? null : idOf(children, label);
          if (id != null) return id;
        }
        return null;
      }

      Future<void> pick(String label) async {
        await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
          SystemChannels.menu.name,
          SystemChannels.menu.codec.encodeMethodCall(
            MethodCall('Menu.selectedCallback', idOf(menus, label)),
          ),
          (_) {},
        );
        await tester.pump();
      }

      final opened = recordLinks();
      await close(tester);
      await pick('Monitoring');
      await pick('Documentation');
      expect(c.read(appSettingsProvider).isMonitoringView, isFalse);
      expect(opened, isEmpty);
      await tester.pump(_half);
      await pick('Monitoring');
      await pick('Documentation');
      expect(c.read(appSettingsProvider).isMonitoringView, isTrue);
      expect(opened, ['https://projectorgrid.com/docs/']);
      await tester.pumpAndSettle();
    }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

    appTest('an app that was busy past it takes no click made meanwhile', (
      tester,
    ) async {
      unawaited(places['Save As']!());
      await tester.pump();
      windows.opened.last.answer(null);
      // On macOS the app hears of the closed window in a microtask, and none
      // runs while it is busy.
      await tester.pump();
      (tester.binding as AutomatedTestWidgetsFlutterBinding).elapseBlocking(
        _half * 2,
      );
      // The timers come before the click that waited in the queue.
      await tester.pump(_ms);
      await click(tester, shutterClose);
      expect(sent(), isEmpty);
      await tester.pump(const Duration(milliseconds: 100));
      await click(tester, shutterClose);
      expect(sent(), ['OSH:1']);
    });

    appTest('only that time counts while another file window is open', (
      tester,
    ) async {
      unawaited(places['Export Panel']!());
      await tester.pump();
      await close(tester);
      expect(windows.opened, hasLength(2));
      await click(tester, shutterClose);
      expect(sent(), isEmpty);
      await tester.pump(_half);
      await click(tester, shutterClose);
      expect(sent(), ['OSH:1']);

      windows.opened.first.answer(null);
      await click(tester, shutterClose);
      expect(sent(), isEmpty);
    });
  });

  appTest('a late end of the first window does nothing to the second', (
    tester,
  ) async {
    final results = <Object?>[];
    unawaited(places['Export Panel']!().then(results.add));
    await tester.pump();
    windows.opened.first.answer(null);
    await tester.pump(_half * 2);
    unawaited(places['Export Panel']!().then(results.add));
    await tester.pump();
    expect(windows.opened, hasLength(2));
    windows.opened.first.end();
    await tester.pump(const Duration(milliseconds: 1));
    expect(results, [null]);
    await click(tester, shutterClose);
    expect(sent(), ['OSH:1'], reason: 'the end of a process is no window');
  });

  appTest('the import dialog that comes up has its own half second only', (
    tester,
  ) async {
    final panel = at('p.pgpanel');
    File(panel).writeAsStringSync(panelFileText(editPanel));
    for (final target in [
      find.text('Panel'),
      find.byWidgetPredicate(
        (w) => w is CustomTooltip && w.message == 'Panel menu',
      ),
      find.text('Import Panel...'),
    ]) {
      await tester.tap(target, kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
    }
    windows.opened.single.answer(panel);
    await pollUntilPumped(
      tester,
      () => find.text('Import Panel').evaluate().isNotEmpty,
      reason: 'the dialog',
    );
    await click(tester, find.text('Cancel'));
    expect(find.text('Import Panel'), findsOneWidget);
    await tester.pump(_half);
    await click(tester, find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Import Panel'), findsNothing);
  });

  testWidgets('the app closes while the process of a closed window stays', (
    tester,
  ) async {
    windows = FakeFileWindows();
    windowCalls = await pumpApp(tester, FakeProtocolService());
    c = appContainer(tester);
    unawaited(places['Export Panel']!());
    await tester.pump();
    windows.opened.single.answer(null);
    await tester.pump(_half * 2);
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      windowManagerChannel.name,
      const StandardMethodCodec().encodeMethodCall(
        const MethodCall('onEvent', {'eventName': 'close'}),
      ),
      (_) {},
    );
    // No time passes for it.
    for (var i = 0; i < 20; i++) {
      await tester.pump();
    }
    expect(windowCalls, contains('destroy'));
    expect(windows.opened.single.stops, 0);
    windows.opened.single.end();
    await tester.pump();
  });
}
