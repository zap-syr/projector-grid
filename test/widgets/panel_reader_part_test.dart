import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/services/panasonic_protocol_service.dart';
import 'package:projector_grid/features/workspace/domain/command_panel_edit.dart';
import 'package:projector_grid/features/workspace/domain/panel_item_face.dart';
import 'package:projector_grid/features/workspace/domain/panel_values.dart';
import 'package:projector_grid/features/workspace/presentation/providers/command_panel_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/selection_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/command_library/command_library_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/control_bar.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/control_bar/control_bar_parts.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/control_bar/panel_label_row.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/control_bar/panel_reader_part.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/custom_tooltip.dart';

import '../helpers/app_fonts.dart';
import '../helpers/app_harness.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/panel_values_harness.dart';
import '../helpers/test_config_dir.dart';

const _shown = ['QPM', 'QVX:QPDI1', 'QVR', 'QBC', 'QFZ'];

/// What of the bar is on screen is asked for, and nothing else: each way of
/// hiding it goes through the widgets that hide it.
void main() {
  final configDir = useTempConfigDir();
  setUpAll(loadAppFonts);
  late PanelValuesHarness h;
  setUp(() => h = PanelValuesHarness(configDir));

  Finder byKey(String key) => find.byKey(ValueKey(key));

  /// What the panel and the lens row asked, without the watch of the signal.
  List<String> asked() => [
    for (final (_, q) in h.fake.sentQuick)
      if (q != 'QVX:NSGS1') q,
  ];

  /// What the next answers of the projector bring out: every reading is made
  /// anew once its poll is through.
  Future<List<String>> askedNow(WidgetTester tester) async {
    h.fake.sentQuick.clear();
    await h.changed(tester, const {});
    await h.read(tester);
    return asked();
  }

  Future<void> tab(WidgetTester tester, String name) => h.tap(
    tester,
    find.descendant(of: byKey('control-bar-tabs'), matching: find.text(name)),
  );

  Future<void> lifecycle(
    WidgetTester tester,
    List<AppLifecycleState> states,
  ) async {
    for (final state in states) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pump();
  }

  testWidgets('another tab of the bar', (tester) async {
    await h.open(tester);
    expect(await askedNow(tester), _shown);
    await tab(tester, 'General');
    expect(await askedNow(tester), isEmpty);
    h.projectors.answer('QVR', '055');
    h.fake.sentQuick.clear();
    await tab(tester, 'Panel');
    // Not empty while the values are read anew.
    expect(h.field('contrast'), isNotEmpty);
    await h.read(tester);
    await h.changed(tester, const {});
    expect(asked().toSet(), _shown.toSet());
    expect(h.field('contrast'), '55');
  });

  testWidgets('Edit mode', (tester) async {
    await h.open(tester);
    await h.tap(tester, byKey('panel-edit'));
    expect(await askedNow(tester), isEmpty);
    // The controls show what the panel remembers and no marks.
    expect(h.option('mode'), 'standard');
    expect(h.field('contrast'), '32');
    expect(h.mark('panel-on-qpd'), PanelButtonMark.none);
    expect(h.words('mode'), '');
    await h.tap(tester, byKey('panel-edit'));
    await h.read(tester);
    expect(h.option('mode'), 'cinema');
    expect(await askedNow(tester), _shown);
    expect(h.item('contrast').value, 32);
  });

  testWidgets('a minimized window, not one that is only inactive', (
    tester,
  ) async {
    await h.open(tester);
    await lifecycle(tester, [AppLifecycleState.inactive]);
    expect(await askedNow(tester), _shown);
    await lifecycle(tester, [AppLifecycleState.hidden]);
    expect(await askedNow(tester), isEmpty);
    await lifecycle(tester, [
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]);
    await h.read(tester);
    expect(await askedNow(tester), _shown);
  });

  testWidgets('a folded card and another page', (tester) async {
    await h.open(tester);
    await h.tap(tester, byKey('panel-chevron-c-1'));
    expect(await askedNow(tester), ['QBC', 'QFZ']);
    await h.tap(tester, byKey('panel-chevron-c-1'));
    await h.read(tester);
    expect(await askedNow(tester), _shown);
    h.container
        .read(commandPanelProvider.notifier)
        .edit((panel) => showPage(panel, 'p-2'));
    await tester.pumpAndSettle();
    await h.read(tester);
    expect(h.field('bright'), '32');
    expect(await askedNow(tester), ['QVB']);
  });

  testWidgets('search results are read as the cards are, from every page', (
    tester,
  ) async {
    await h.open(tester);
    h.projectors.answer('QVB', '020');
    await h.tap(tester, byKey('panel-menu'));
    await h.tap(tester, byKey('panel-menu-search'));
    Future<void> type(String text) async {
      await tester.enterText(
        find.descendant(
          of: byKey('panel-find-field'),
          matching: find.byType(EditableText),
        ),
        text,
      );
      await tester.pumpAndSettle();
      await h.read(tester);
    }

    await type('brightness');
    expect(h.field('bright'), '20');
    expect(h.words('bright'), 'Current');
    expect(await askedNow(tester), ['QVB']);
    await type('picture mode');
    expect(h.option('mode'), 'cinema');
    expect(h.words('mode'), 'Current');
    expect(await askedNow(tester), ['QPM']);
    await h.pick(tester, 'mode', 'Standard');
    expect(h.words('mode'), 'Not sent, now Cinema');
    await type('nothing like it');
    expect(await askedNow(tester), isEmpty);
    // The pick is still not sent once the search is over.
    await h.tap(tester, byKey('panel-find-close'));
    await h.read(tester);
    expect(h.words('mode'), 'Not sent, now Cinema');
    expect(await askedNow(tester), _shown);
  });

  testWidgets('the Monitoring view, and the app closing', (tester) async {
    h.fake.pollResults['10.0.0.1'] = (
      ProbeResult.online,
      telemetry(modelName: 'PT-RQ35K'),
    );
    await pumpApp(tester, h.fake);
    h.container = appContainer(tester);
    final panel = h.container.read(commandPanelProvider.notifier);
    panel.edit((_) => valuesPanel);
    h.container.read(workspaceProvider.notifier).setNodes([valuesNode('1')]);
    await tester.pumpAndSettle();
    await tab(tester, 'Panel');
    h.container.read(selectionProvider.notifier).set({'1'});
    await tester.pump();
    await h.read(tester);
    expect(h.field('contrast'), '40');

    Future<void> view(String name) async {
      await tester.tap(find.text(name).first, kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
    }

    // The app polls in both views; only on Controls is the panel read after it.
    expect(await askedNow(tester), _shown);
    await view('Monitoring');
    expect(await askedNow(tester), isEmpty);
    await view('Controls');
    await h.read(tester);
    expect(asked().toSet(), _shown.toSet());
    expect(h.field('contrast'), '40');

    h.fake.sentQuick.clear();
    await tester.pumpWidget(const SizedBox());
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(minutes: 1));
    expect(asked(), isEmpty);
  });

  testWidgets('a part of the bar that is gone', (tester) async {
    await h.open(tester);
    final part = tester.element(
      find.ancestor(
        of: byKey('panel-item-mode'),
        matching: find.byType(PanelReaderPart),
      ),
    );
    expect(part.mounted, isTrue);
    // The bar goes and the app stays.
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: h.container,
        child: const SizedBox(),
      ),
    );
    expect(part.mounted, isFalse);
    h.fake.sentQuick.clear();
    await tester.pump(const Duration(minutes: 1));
    expect(asked(), isEmpty);
  });

  testWidgets('the Library\'s preview shows no value and asks nothing', (
    tester,
  ) async {
    // Nothing of the bar behind it asks.
    await h.open(tester, openPanelTab: false);
    unawaited(showCommandLibrary(tester.element(find.byType(ControlBar))));
    await tester.pumpAndSettle();
    final preview = byKey('library-preview');
    for (final id in ['picture-mode', 'contrast', 'quad-pixel-drive']) {
      await h.tap(tester, byKey('library-row-$id'));
      expect(await askedNow(tester), isEmpty, reason: id);
      expect(
        [
          for (final row in tester.widgetList<PanelLabelRow>(
            find.descendant(of: preview, matching: find.byType(PanelLabelRow)),
          ))
            row.face,
        ],
        everyElement(isNull),
        reason: id,
      );
      expect(
        [
          for (final button in tester.widgetList<CommandButton>(
            find.descendant(of: preview, matching: find.byType(CommandButton)),
          ))
            // Null on the Set of a dropdown, which has no mark.
            ?button.mark,
        ],
        everyElement(PanelButtonMark.none),
        reason: id,
      );
    }
  });

  group('the detected lens', () {
    String text(WidgetTester tester) => tester
        .widgetList<Text>(
          find.descendant(
            of: byKey('detected-lens'),
            matching: find.byType(Text),
          ),
        )
        .last
        .data!;

    Future<void> fold(WidgetTester tester) =>
        h.tap(tester, byKey('lens-setup-toggle'));

    testWidgets('is asked while Lens setup is open', (tester) async {
      await h.open(tester, openPanelTab: false);
      expect(await askedNow(tester), isEmpty);
      await fold(tester);
      await h.read(tester);
      expect(text(tester), 'ET-D75LE20');
      expect(tester.getSize(byKey('detected-lens')).height, 24);
      expect(await askedNow(tester), [kDetectedLensQuery]);
      // Another tab, then the fold.
      await tab(tester, 'Panel');
      await h.read(tester);
      expect(await askedNow(tester), _shown);
      await tab(tester, 'General');
      await h.read(tester);
      expect(await askedNow(tester), [kDetectedLensQuery]);
      await fold(tester);
      expect(byKey('detected-lens'), findsNothing);
      expect(await askedNow(tester), isEmpty);
    });

    for (final scale in [1.0, 1.3]) {
      testWidgets('keeps its place and the rest\'s with and without a name, '
          'text at $scale', (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        for (final reply in ['ER401', 'ERR3', 'LNES6=']) {
          h.projectors.answer(kDetectedLensQuery, reply, ip: '10.0.0.2');
        }
        h.projectors.answer(
          kDetectedLensQuery,
          'LNES6=ET-D75LE20 with a very long name of its own',
          ip: '10.0.0.3',
        );
        await h.open(tester, openPanelTab: false);
        await fold(tester);
        await h.read(tester);
        final calibration = find.text('Calibration');
        final row = tester.getRect(byKey('detected-lens'));
        final below = tester.getRect(calibration);
        for (final (ids, words) in [
          ({'2'}, '-'),
          ({'1', '2'}, '-'),
          (<String>{}, '-'),
          ({'3'}, 'ET-D75LE20 with a very long name of its own'),
          ({'1'}, 'ET-D75LE20'),
        ]) {
          await h.select(tester, ids);
          // Before the answer nothing has moved either.
          expect(tester.getRect(calibration), below);
          await h.read(tester);
          expect(text(tester), words);
          expect(tester.getRect(byKey('detected-lens')), row);
          expect(tester.getRect(calibration), below);
          expect(tester.takeException(), isNull);
          final tooltip = tester.widget<CustomTooltip>(
            find.descendant(
              of: byKey('detected-lens'),
              matching: find.byType(CustomTooltip),
            ),
          );
          if (words.length > 30) {
            expect(tooltip.enabled, isTrue);
            expect(tooltip.message, words);
          } else {
            expect(tooltip.enabled, isFalse);
          }
        }
      });
    }

    testWidgets('reads as one line to a screen reader', (tester) async {
      final semantics = tester.ensureSemantics();
      await h.open(tester, openPanelTab: false);
      await fold(tester);
      await h.read(tester);
      expect(
        find.bySemanticsLabel(RegExp('Detected lens\nET-D75LE20')),
        findsOneWidget,
      );
      semantics.dispose();
    });
  });
}
