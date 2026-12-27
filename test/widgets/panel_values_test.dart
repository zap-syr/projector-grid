import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/command_panel.dart';
import 'package:projector_grid/features/workspace/domain/command_panel_edit.dart';
import 'package:projector_grid/features/workspace/domain/command_source.dart';
import 'package:projector_grid/features/workspace/domain/confirmation_policy.dart';
import 'package:projector_grid/features/workspace/domain/panel_item_face.dart';
import 'package:projector_grid/features/workspace/domain/panel_values.dart';
import 'package:projector_grid/features/workspace/domain/projector_node.dart';
import 'package:projector_grid/features/workspace/presentation/providers/app_settings_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/command_panel_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/panel_picks_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/panel_reader_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/confirm_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/dashed_border.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/control_bar/panel_item_view.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/control_bar/panel_label_row.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/control_bar/panel_support_line.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/custom_tooltip.dart';

import '../helpers/app_fonts.dart';
import '../helpers/desktop_input.dart';
import '../helpers/panel_values_harness.dart';
import '../helpers/test_config_dir.dart';

const _unreadable = {
  'QPM': 'ER401',
  'QVX:QPDI1': 'ERR3',
  'QVR': 'ER401',
  'QBC': 'ER401',
  'QFZ': 'ER401',
};

const _unknown = {
  'QPM': 'XYZ',
  'QVX:QPDI1': 'QPDI1=+00007',
  'QVR': '099',
  'QBC': '77',
  'QFZ': '5',
};

/// Every control of the page of the board.
const _controls = [
  'panel-choice-mode',
  'panel-on-qpd',
  'panel-off-qpd',
  'panel-value-minus-contrast',
  'panel-value-field-contrast',
  'panel-value-plus-contrast',
  'panel-value-set-contrast',
  'panel-option-back-blue',
  'panel-option-back-black',
  'panel-option-back-user-logo',
  'panel-option-back-default-logo',
  'panel-on-freeze',
  'panel-off-freeze',
  'panel-action-status',
];

/// What the panel shows of the one selected projector's values.
void main() {
  final configDir = useTempConfigDir();
  setUpAll(loadAppFonts);
  late PanelValuesHarness h;
  setUp(() => h = PanelValuesHarness(configDir));

  Finder byKey(String key) => find.byKey(ValueKey(key));

  void answers(Map<String, String?> of) => of.forEach(h.projectors.answer);

  List<PanelButtonMark?> marks() => [
    for (final key in _controls)
      if (key.startsWith('panel-on') ||
          key.startsWith('panel-off') ||
          key.startsWith('panel-option'))
        h.mark(key),
  ];

  Future<void> press(WidgetTester tester, Finder button) async {
    await tester.tap(button, kind: PointerDeviceKind.mouse);
    await tester.pump();
    await tester.pump();
  }

  group('one projector selected', () {
    testWidgets('its values are in the controls', (tester) async {
      await h.open(tester);
      expect(h.option('mode'), 'cinema');
      expect(h.words('mode'), 'Current');
      expect(h.field('contrast'), '40');
      expect(h.words('contrast'), 'Current');
      const none = PanelButtonMark.none;
      const current = PanelButtonMark.current;
      expect(marks(), [
        current,
        none,
        none,
        current,
        none,
        none,
        none,
        current,
      ]);
      expect(h.words('back'), '');
      expect(h.isOn(h.dropdownSet('mode')), isTrue);
      // Showing it stored nothing.
      expect(h.item('mode').pick, 'standard');
      expect(h.item('contrast').value, 32);
      expect(h.sent(), isEmpty);
    });

    testWidgets('an option the item does not offer is shown, not sent', (
      tester,
    ) async {
      await h.open(tester);
      final panel = h.container.read(commandPanelProvider.notifier);
      await h.pick(tester, 'mode', 'Graphic');
      expect(h.words('mode'), 'Not sent, now Cinema');
      // The pick goes with its option, and the projector's value is back.
      panel.edit((p) => setItemOptions(p, 'mode', ['natural', 'standard']));
      await tester.pumpAndSettle();
      expect(h.option('mode'), 'cinema');
      expect(h.words('mode'), 'Current');
      expect(h.isOn(h.dropdownSet('mode')), isFalse);
      await h.pick(tester, 'mode', 'Standard');
      expect(h.words('mode'), 'Not sent, now Cinema');
      expect(h.isOn(h.dropdownSet('mode')), isTrue);
      expect(h.sent(), isEmpty);
    });

    testWidgets('choosing the shown option the item does not offer keeps the '
        'stored pick', (tester) async {
      await h.open(tester);
      h.container
          .read(commandPanelProvider.notifier)
          .edit((p) => setItemOptions(p, 'mode', ['natural', 'standard']));
      await tester.pumpAndSettle();
      expect(h.option('mode'), 'cinema');

      await h.pick(tester, 'mode', 'Cinema');
      expect(find.byType(MenuItemButton), findsNothing);
      expect(h.item('mode').pick, 'standard');
      expect(h.container.read(panelPicksProvider), isNot(contains('mode')));
      expect(h.option('mode'), 'cinema');
      expect(h.words('mode'), 'Current');
      expect(h.isOn(h.dropdownSet('mode')), isFalse);

      // What changed under the open list shows once it is closed.
      await h.tap(tester, byKey('panel-choice-mode'));
      await h.changed(tester, {'QPM': 'NAT'});
      expect(h.option('mode'), 'cinema');
      await tester.tap(
        find
            .descendant(
              of: find.byType(MenuItemButton),
              matching: find.text('Cinema'),
            )
            .last,
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();
      expect(h.option('mode'), 'natural');
      expect(h.words('mode'), 'Current');
      expect(h.item('mode').pick, 'standard');
    });

    testWidgets('a pick is not sent, then sent, then current', (tester) async {
      await h.open(tester);
      await h.pick(tester, 'mode', 'Standard');
      expect(h.option('mode'), 'standard');
      expect(h.words('mode'), 'Not sent, now Cinema');
      expect(h.sent(), isEmpty);
      // Another answer changes only the words.
      await h.changed(tester, {'QPM': 'NAT'});
      expect(h.option('mode'), 'standard');
      expect(h.words('mode'), 'Not sent, now Natural');

      final answer = h.fake.holdQueries['10.0.0.1'] = Completer<void>();
      await press(tester, h.dropdownSet('mode'));
      expect(h.sent(), ['VPM:STD']);
      expect(h.option('mode'), 'standard');
      expect(h.words('mode'), '');
      h.fake.holdQueries.clear();
      answer.complete();
      await h.read(tester);
      expect(h.option('mode'), 'standard');
      expect(h.words('mode'), 'Current');
    });

    testWidgets('a pick the projector does not take stays', (tester) async {
      await h.open(tester);
      h.projectors.takes = false;
      await h.pick(tester, 'mode', 'Standard');
      await press(tester, h.dropdownSet('mode'));
      expect(h.words('mode'), '');
      await tester.pump(PanelReaderNotifier.secondLook);
      await h.read(tester);
      expect(h.option('mode'), 'standard');
      expect(h.words('mode'), 'Not taken, now Cinema');
      // A new pick is only not sent.
      await h.pick(tester, 'mode', 'Natural');
      expect(h.words('mode'), 'Not sent, now Cinema');
      await h.pick(tester, 'mode', 'Cinema');
      expect(h.words('mode'), 'Current');
    });

    testWidgets('"Not taken" goes with the signal', (tester) async {
      await h.open(tester);
      h.projectors.takes = false;
      await h.pick(tester, 'mode', 'Standard');
      await press(tester, h.dropdownSet('mode'));
      await tester.pump(PanelReaderNotifier.secondLook);
      await h.read(tester);
      expect(h.words('mode'), startsWith('Not taken'));
      h.container
          .read(workspaceProvider.notifier)
          .applyPolledSignal('1', '2160/60p');
      await h.read(tester);
      expect(h.option('mode'), 'cinema');
      expect(h.words('mode'), 'Current');
    });

    testWidgets('a send from elsewhere that is not taken says nothing', (
      tester,
    ) async {
      await h.open(tester);
      h.projectors.takes = false;
      await h.container
          .read(workspaceProvider.notifier)
          .sendCommandToNodes(['1'], 'VPM:STD', source: CommandSource.osc);
      await h.read(tester);
      await tester.pump(PanelReaderNotifier.secondLook);
      await h.read(tester);
      expect(h.option('mode'), 'cinema');
      expect(h.words('mode'), 'Current');
    });

    testWidgets('a pick made elsewhere changes nothing it shows', (
      tester,
    ) async {
      await h.open(tester);
      h.container
          .read(commandPanelProvider.notifier)
          .setPick('mode', 'dynamic');
      await tester.pumpAndSettle();
      expect(h.option('mode'), 'cinema');
      expect(h.words('mode'), 'Current');
      await h.select(tester, {'1', '2'});
      await tester.pumpAndSettle();
      expect(h.option('mode'), 'dynamic');
    });

    testWidgets('a button moves the mark once the projector has it', (
      tester,
    ) async {
      await h.open(tester);
      final answer = h.fake.holdQueries['10.0.0.1'] = Completer<void>();
      await press(tester, byKey('panel-off-qpd'));
      expect(h.sent(), ['VXX:QPDI1=+00000']);
      expect(h.mark('panel-on-qpd'), PanelButtonMark.current);
      h.fake.holdQueries.clear();
      answer.complete();
      await h.read(tester);
      expect(h.mark('panel-on-qpd'), PanelButtonMark.none);
      expect(h.mark('panel-off-qpd'), PanelButtonMark.current);
      // The marked one still sends.
      await press(tester, byKey('panel-off-qpd'));
      expect(h.sent(), ['VXX:QPDI1=+00000', 'VXX:QPDI1=+00000']);
      await h.read(tester);
      await press(tester, byKey('panel-option-back-blue'));
      await h.read(tester);
      expect(h.mark('panel-option-back-blue'), PanelButtonMark.current);
      expect(h.mark('panel-option-back-black'), PanelButtonMark.none);
    });

    testWidgets('an option without a button of its own marks none', (
      tester,
    ) async {
      answers({'QBC': '11'});
      await h.open(tester);
      expect(
        (h.container.read(panelReaderProvider).values['back-color']!.reading!
                as OptionReading)
            .option
            .id,
        'user-image-1',
      );
      expect(marks().sublist(2, 6), everyElement(PanelButtonMark.none));
      expect(h.words('back'), '');
    });

    testWidgets('an option its model does not list shows and is not sent', (
      tester,
    ) async {
      // This one lists no User mode.
      answers({'QPM': 'USR'});
      await h.open(tester, nodes: [valuesNode('1', model: 'PT-RZ570')]);
      expect(h.option('mode'), 'user');
      expect(h.words('mode'), 'Current');
      expect(h.isOn(h.dropdownSet('mode')), isFalse);
      expect(
        find.descendant(
          of: byKey('panel-item-mode'),
          matching: find.byType(PanelSupportLine),
        ),
        findsNothing,
      );
      await h.pick(tester, 'mode', 'Standard');
      expect(h.words('mode'), 'Not sent, now User');
      expect(h.isOn(h.dropdownSet('mode')), isTrue);
    });
  });

  testWidgets('not readable: empty or dashed, and all of it still works', (
    tester,
  ) async {
    answers(_unreadable);
    await h.open(tester);
    expect(h.option('mode'), isNull);
    expect(find.text('Select option'), findsOneWidget);
    expect(h.isOn(h.dropdownSet('mode')), isFalse);
    expect(marks(), everyElement(PanelButtonMark.unreadable));
    for (final id in ['mode', 'contrast', 'back']) {
      expect(h.words(id), 'Not readable now', reason: id);
    }
    h.projectors.takes = false;
    await h.pick(tester, 'mode', 'Standard');
    expect(h.words('mode'), 'Not sent');
    expect(h.isOn(h.dropdownSet('mode')), isTrue);
    await press(tester, h.dropdownSet('mode'));
    await h.read(tester);
    expect(h.option('mode'), 'standard');
    expect(h.words('mode'), 'Sent, not readable now');
    await press(tester, byKey('panel-off-qpd'));
    await press(tester, byKey('panel-option-back-blue'));
    expect(h.sent(), ['VPM:STD', 'VXX:QPDI1=+00000', 'OBC:0']);
    await h.read(tester);
    expect(h.words('back'), 'Not readable now');
  });

  testWidgets('a projector in standby is not asked and not readable', (
    tester,
  ) async {
    await h.open(
      tester,
      nodes: [valuesNode('1').copyWith(powerStatus: PowerStatus.standby)],
      select: {},
    );
    h.container.read(workspaceProvider.notifier).setNodes([
      valuesNode('1').copyWith(powerStatus: PowerStatus.standby),
    ]);
    await h.select(tester, {'1'});
    await h.read(tester);
    expect(h.fake.sentQuick, isEmpty);
    expect(h.words('mode'), 'Not readable now');
    expect(marks(), everyElement(PanelButtonMark.unreadable));
  });

  testWidgets('values the app does not know', (tester) async {
    answers(_unknown);
    await h.open(tester);
    expect(h.option('mode'), isNull);
    expect(h.isOn(h.dropdownSet('mode')), isFalse);
    expect(marks(), everyElement(PanelButtonMark.unknown));
    for (final id in ['mode', 'contrast', 'back']) {
      expect(h.words(id), 'Unknown value', reason: id);
    }
    await h.pick(tester, 'mode', 'Standard');
    expect(h.words('mode'), 'Not sent');
  });

  testWidgets('the first answer awaited: empty, no words, and Set sends '
      'nothing', (tester) async {
    await h.open(tester, read: false);
    expect(h.option('mode'), isNull);
    expect(h.field('contrast'), '');
    expect(marks(), everyElement(PanelButtonMark.none));
    for (final id in ['mode', 'contrast', 'back']) {
      expect(h.words(id), '', reason: id);
    }
    final set = h.dropdownSet('mode');
    expect(h.isOn(set), isTrue);
    await tester.tap(set, kind: PointerDeviceKind.mouse);
    await tester.pump();
    expect(h.sent(), isEmpty);
    expect(find.byType(ConfirmDialog<bool>), findsNothing);
  });

  group('a first answer that takes long', () {
    const words = ['mode', 'contrast', 'back'];
    const slow = PanelReaderNotifier.slowAfter;
    const ms = Duration(milliseconds: 1);
    late Completer<void> answer;

    /// Projector 1 is selected and does not answer yet.
    Future<void> open(WidgetTester tester, {CommandPanel? panel}) async {
      await h.open(tester, panel: panel ?? valuesPanel, select: {});
      answer = h.fake.holdQueries['10.0.0.1'] = Completer<void>();
      await h.select(tester, {'1'});
    }

    Future<void> answered(WidgetTester tester) async {
      h.fake.holdQueries.clear();
      answer.complete();
      await h.read(tester);
    }

    testWidgets('says so after 1 s, in the look of "Not readable now", and '
        'the controls stay as they are', (tester) async {
      final semantics = tester.ensureSemantics();
      await open(tester);
      await tester.pump(slow - ms);
      expect([for (final id in words) h.words(id)], everyElement(''));
      expect(marks(), everyElement(PanelButtonMark.none));
      await tester.pump(ms);
      expect([for (final id in words) h.words(id)], everyElement('Reading'));
      final context = tester.element(byKey('panel-item-mode'));
      final text = tester.widget<Text>(
        find.descendant(
          of: byKey('panel-item-mode'),
          matching: find.text('Reading'),
        ),
      );
      expect(text.style!.color, AppText.of(context).secondary);
      // An On / Off pair has no words beside its name.
      expect(marks(), everyElement(PanelButtonMark.reading));
      expect(
        tester
            .widget<CustomTooltip>(
              find.descendant(
                of: byKey('panel-on-qpd'),
                matching: find.byType(CustomTooltip),
              ),
            )
            .message,
        'Reading',
      );
      expect(find.bySemanticsLabel(RegExp('On, reading')), findsWidgets);
      expect(h.option('mode'), isNull);
      expect(h.field('contrast'), '');
      final set = h.dropdownSet('mode');
      expect(h.isOn(set), isTrue);
      expect(h.isOn(byKey('panel-value-set-contrast')), isTrue);
      await press(tester, set);
      await press(tester, byKey('panel-value-set-contrast'));
      expect(h.sent(), isEmpty);

      await answered(tester);
      expect(h.words('mode'), 'Current');
      expect(h.words('contrast'), 'Current');
      expect(h.words('back'), '');
      expect(marks(), isNot(contains(PanelButtonMark.reading)));
      semantics.dispose();
    });

    testWidgets('and is called not readable in the end', (tester) async {
      await open(tester);
      await tester.pump(slow);
      await tester.pump(PanelReaderNotifier.longestWait - slow - ms);
      expect(h.words('contrast'), 'Reading');
      await tester.pump(ms);
      expect([
        for (final id in words) h.words(id),
      ], everyElement('Not readable now'));
      expect(marks(), everyElement(PanelButtonMark.unreadable));
      await answered(tester);
    });

    testWidgets('leaves the word to what the user picks and types', (
      tester,
    ) async {
      await open(tester);
      await h.pick(tester, 'mode', 'Standard');
      await h.type(tester, 'contrast', '45');
      await tester.pump(slow);
      expect(h.words('mode'), 'Not sent');
      expect(h.words('contrast'), 'Not sent');
      expect(h.words('back'), 'Reading');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(h.words('contrast'), 'Reading');
      await answered(tester);
      expect(h.words('mode'), 'Not sent, now Cinema');
      expect(h.words('contrast'), 'Current');
    });

    testWidgets('also for a number that is sent at once', (tester) async {
      await open(
        tester,
        panel: const CommandPanel(
          page: 'p-1',
          pages: [
            PanelPage(
              id: 'p-1',
              name: 'Show',
              cards: [
                PanelCard(
                  id: 'c-1',
                  title: 'Picture',
                  icon: 'image',
                  items: [
                    PanelItem(
                      id: 'contrast',
                      entry: 'contrast',
                      send: PanelSend.atOnce,
                    ),
                    PanelItem(
                      id: 'bright',
                      entry: 'brightness',
                      show: PanelShow.slider,
                      send: PanelSend.atOnce,
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
      );
      await tester.pump(slow - ms);
      expect(h.words('contrast'), '');
      await tester.pump(ms);
      expect(h.words('contrast'), 'Reading');
      expect(h.words('bright'), 'Reading');
      await h.type(tester, 'contrast', '45');
      expect(h.words('contrast'), 'Not sent');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      await tester.pump();
      expect(h.sent(), ['VCN:045']);
      expect(h.words('contrast'), '');
      await answered(tester);
      expect(h.field('contrast'), '45');
      expect(h.words('contrast'), 'Current');
    });

    testWidgets('says nothing with several or none selected', (tester) async {
      await open(tester);
      await tester.pump(slow);
      for (final ids in [
        {'1', '2'},
        <String>{},
      ]) {
        await h.select(tester, ids);
        await tester.pump(slow * 2);
        expect([for (final id in words) h.words(id)], everyElement(''));
        expect(marks(), everyElement(PanelButtonMark.none));
      }
      await answered(tester);
    });
  });

  testWidgets('after an input switch the controls are empty until the signal '
      'is there', (tester) async {
    await h.open(tester);
    await h.pick(tester, 'mode', 'Standard');
    await h.container
        .read(workspaceProvider.notifier)
        .sendCommandToNodes(['1'], 'IIS:HD1', source: CommandSource.osc);
    await tester.pump();
    await tester.pump();
    expect(h.field('contrast'), '');
    expect(h.words('contrast'), '');
    expect(marks(), everyElement(PanelButtonMark.none));
    // The user's own pick is still there.
    expect(h.option('mode'), 'standard');
    expect(h.words('mode'), 'Not sent');
    await tester.pump(PanelReaderNotifier.signalWait);
    await h.read(tester);
    expect(h.field('contrast'), '40');
    expect(h.words('mode'), 'Not sent, now Cinema');
  });

  for (final ids in [
    {'1', '2'},
    <String>{},
  ]) {
    testWidgets('${ids.length} selected: the last picks, no words, no marks, '
        'no query', (tester) async {
      await h.open(tester, select: ids);
      expect(h.option('mode'), 'standard');
      expect(h.field('contrast'), '32');
      for (final id in ['mode', 'contrast', 'back']) {
        expect(h.words(id), '', reason: id);
      }
      expect(marks(), everyElement(PanelButtonMark.none));
      expect(h.fake.sentQuick, isEmpty);
    });
  }

  testWidgets('what the model lacks is off as ever and never read', (
    tester,
  ) async {
    // An RZ970 has no Quad Pixel Drive.
    await h.open(tester, nodes: [valuesNode('1', model: 'PT-RZ970')]);
    expect(h.mark('panel-on-qpd'), PanelButtonMark.none);
    expect(h.mark('panel-off-qpd'), PanelButtonMark.none);
    expect(h.isOn(byKey('panel-on-qpd')), isFalse);
    expect(
      find.text('Not supported by the selected projector'),
      findsOneWidget,
    );
    expect(
      [for (final (_, q) in h.fake.sentQuick) q],
      ['QPM', 'QVR', 'QBC', 'QFZ'],
    );
  });

  group('nothing the user is at changes under it', () {
    testWidgets('an open list, its value and its words', (tester) async {
      await h.open(tester);
      await h.tap(tester, byKey('panel-choice-mode'));
      expect(find.byType(MenuItemButton), findsWidgets);
      await h.changed(tester, {'QPM': 'NAT', 'QVR': '055'});
      expect(find.byType(MenuItemButton), findsWidgets);
      expect(h.option('mode'), 'cinema');
      expect(h.words('mode'), 'Current');
      expect(h.field('contrast'), '55');
      // Closed without a pick it shows what the projector has by now.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(MenuItemButton), findsNothing);
      expect(h.option('mode'), 'natural');
      expect(h.words('mode'), 'Current');
      expect(h.item('mode').pick, 'standard');
    });

    group('an open list closed by a press', () {
      Future<TestGesture> pressWhileOpen(WidgetTester tester, Offset at) async {
        await h.tap(tester, byKey('panel-choice-mode'));
        await h.changed(tester, {'QPM': 'NAT'});
        final press = await tester.startGesture(
          at,
          kind: PointerDeviceKind.mouse,
        );
        // The list is gone and the button still down.
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.byType(MenuItemButton), findsNothing);
        return press;
      }

      /// The list is closed and the value not changed yet.
      void unchanged() {
        expect(h.option('mode'), 'cinema');
        expect(h.words('mode'), 'Current');
      }

      Offset setAt(WidgetTester tester) =>
          tester.getCenter(h.dropdownSet('mode'));

      testWidgets('on Set sends what is seen', (tester) async {
        await h.open(tester);
        final down = await pressWhileOpen(tester, setAt(tester));
        unchanged();
        await down.up();
        await tester.pump();
        expect(h.sent(), ['VPM:CIN']);
        expect(h.option('mode'), 'cinema');
        await h.read(tester);
        expect(h.option('mode'), 'cinema');
        expect(h.words('mode'), 'Current');
        // The next press sends what is there then.
        await h.changed(tester, {'QPM': 'NAT'});
        expect(h.option('mode'), 'natural');
        await press(tester, h.dropdownSet('mode'));
        expect(h.sent(), ['VPM:CIN', 'VPM:NAT']);
      });

      testWidgets('that leaves Set sends nothing and shows the new value', (
        tester,
      ) async {
        await h.open(tester);
        final press = await pressWhileOpen(tester, setAt(tester));
        unchanged();
        await press.moveTo(const Offset(100, 100));
        await press.up();
        await tester.pumpAndSettle();
        expect(h.sent(), isEmpty);
        expect(h.option('mode'), 'natural');
        expect(h.words('mode'), 'Current');
      });

      testWidgets('on Set keeps the value while a second finger comes and '
          'goes', (tester) async {
        await h.open(tester);
        final first = await pressWhileOpen(tester, setAt(tester));
        final second = await tester.startGesture(
          tester.getCenter(byKey('panel-choice-mode')),
          pointer: 7,
          kind: PointerDeviceKind.touch,
        );
        await tester.pump();
        // Cancelled, so that it does not open the list again.
        await second.cancel();
        await tester.pump();
        unchanged();
        await first.up();
        await tester.pump();
        expect(h.sent(), ['VPM:CIN']);
      });

      testWidgets('on Set and cancelled shows the new value', (tester) async {
        await h.open(tester);
        final press = await pressWhileOpen(tester, setAt(tester));
        unchanged();
        await press.cancel();
        await tester.pumpAndSettle();
        expect(h.option('mode'), 'natural');
        expect(h.sent(), isEmpty);
      });

      testWidgets('elsewhere shows the new value at once', (tester) async {
        await h.open(tester);
        final press = await pressWhileOpen(tester, const Offset(100, 100));
        expect(h.option('mode'), 'natural');
        await press.up();
        await tester.pumpAndSettle();
        expect(h.option('mode'), 'natural');
        expect(h.sent(), isEmpty);
      });

      testWidgets('on its own field, let go elsewhere, keeps the list', (
        tester,
      ) async {
        await h.open(tester);
        final field = byKey('panel-choice-mode');
        await h.tap(tester, field);
        final press = await tester.startGesture(
          tester.getTopLeft(field) + const Offset(30, 40),
          kind: PointerDeviceKind.mouse,
        );
        await press.moveTo(const Offset(100, 100));
        await press.up();
        await tester.pumpAndSettle();
        expect(find.byType(MenuItemButton), findsWidgets);
        await h.changed(tester, {'QPM': 'NAT'});
        expect(find.byType(MenuItemButton), findsWidgets);
        unchanged();
      });

      testWidgets('while another projector gets selected shows that one\'s', (
        tester,
      ) async {
        h.projectors.answer('QPM', 'DYN', ip: '10.0.0.2');
        await h.open(tester);
        final press = await pressWhileOpen(tester, setAt(tester));
        await h.select(tester, {'2'});
        await h.read(tester);
        expect(h.option('mode'), 'dynamic');
        await press.up();
        await h.read(tester);
        expect(h.option('mode'), 'dynamic');
        expect([
          for (final (_, c) in h.fake.sentCommands) c,
        ], isNot(contains('VPM:CIN')));
      });

      testWidgets('by the page that goes away leaves nothing behind', (
        tester,
      ) async {
        await h.open(tester);
        final press = await pressWhileOpen(tester, setAt(tester));
        h.container
            .read(commandPanelProvider.notifier)
            .edit((p) => showPage(p, 'p-2'));
        await tester.pumpAndSettle();
        await press.up();
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(h.sent(), isEmpty);
      });
    });

    testWidgets('an open list from which an option is picked', (tester) async {
      await h.open(tester);
      await h.tap(tester, byKey('panel-choice-mode'));
      await h.changed(tester, {'QPM': 'NAT'});
      await tester.tap(
        find.widgetWithText(MenuItemButton, 'Standard').last,
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();
      expect(h.option('mode'), 'standard');
      expect(h.words('mode'), 'Not sent, now Natural');
    });

    for (final yes in [true, false]) {
      testWidgets('the control under an open question, answered '
          '${yes ? 'yes' : 'no'}', (tester) async {
        await h.open(tester);
        h.container
            .read(appSettingsProvider.notifier)
            .setConfirmations(
              const ConfirmationPolicy().withDesktop(
                ConfirmGroup.customCommands,
                ConfirmWhen.always,
              ),
            );
        // One value picked, one merely shown.
        for (final (button, command, shown) in [
          (h.dropdownSet('mode'), 'VPM:CIN', () => h.option('mode')),
          (
            byKey('panel-value-set-contrast'),
            'VCN:040',
            () => h.field('contrast'),
          ),
        ]) {
          h.fake.sentCommands.clear();
          answers({'QPM': 'CIN', 'QVR': '040'});
          await h.changed(tester, const {});
          final before = shown();
          await tester.tap(button, kind: PointerDeviceKind.mouse);
          await tester.pumpAndSettle();
          expect(find.byType(ConfirmDialog<bool>), findsOneWidget);
          await h.changed(tester, {'QPM': 'NAT', 'QVR': '055'});
          expect(shown(), before);
          await tester.tap(
            find.descendant(
              of: find.byType(ConfirmDialog<bool>),
              matching: find.text(yes ? 'Set' : 'Cancel'),
            ),
            kind: PointerDeviceKind.mouse,
          );
          await h.read(tester);
          expect(shown(), before);
          expect(h.sent(), yes ? [command] : isEmpty);
          // Not sent, it is the user's pick beside the new value.
          await h.select(tester, {'2'});
          await h.select(tester, {'1'});
          await h.read(tester);
        }
        expect(h.item('mode').pick, 'standard');
        expect(h.item('contrast').value, 32);
      });
    }
  });

  group('the pointer, the keyboard and the focus', () {
    /// Puts the keyboard on [finder] as Tab does.
    Future<void> focus(WidgetTester tester, Finder finder) async {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      for (var i = 0; i < 40; i++) {
        final context = FocusManager.instance.primaryFocus?.context;
        final target = tester.element(finder);
        var inside = false;
        context?.visitAncestorElements((e) {
          inside = e == target;
          return !inside;
        });
        if (inside) return;
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
      }
      fail('Tab never reached $finder');
    }

    FocusNode? now() => FocusManager.instance.primaryFocus;

    testWidgets('a mark that moves leaves the focus where it is', (
      tester,
    ) async {
      await h.open(tester);
      for (final key in ['panel-on-qpd', 'panel-option-back-black']) {
        await focus(tester, byKey(key));
        final before = now();
        await h.changed(tester, {'QVX:QPDI1': 'QPDI1=+00000', 'QBC': '0'});
        expect(now(), before, reason: key);
        await h.changed(tester, _unreadable);
        expect(now(), before, reason: key);
        await h.changed(tester, {'QVX:QPDI1': 'QPDI1=+00001', 'QBC': '1'});
        expect(now(), before, reason: key);
      }
    });

    for (final (what, target) in [
      ('a dropdown\'s Set', () => h.dropdownSet('mode')),
      ('a number\'s Set', () => byKey('panel-value-set-contrast')),
    ]) {
      testWidgets('$what that goes off under the focus: the item keeps it', (
        tester,
      ) async {
        await h.open(tester);
        await focus(tester, target());
        await h.changed(tester, _unreadable);
        await tester.pumpAndSettle();
        expect(h.isOn(target()), isFalse);
        expect(isHeldAt(tester, target()), isTrue);
        for (final key in [
          LogicalKeyboardKey.enter,
          LogicalKeyboardKey.space,
        ]) {
          await tester.sendKeyEvent(key);
          await tester.pump();
        }
        expect(h.sent(), isEmpty);
        await h.changed(tester, {'QPM': 'CIN', 'QVR': '040'});
        await tester.pumpAndSettle();
        expect(isHeldAt(tester, target()), isTrue);
        expect(h.sent(), isEmpty);
      });
    }

    testWidgets('a dropdown whose value changes under the focus: the item '
        'keeps it', (tester) async {
      await h.open(tester);
      final dropdown = byKey('panel-choice-mode');
      await focus(tester, dropdown);
      expect(find.byType(MenuItemButton), findsNothing);
      await h.changed(tester, {'QPM': 'NAT'});
      await tester.pumpAndSettle();
      expect(isHeldAt(tester, dropdown), isTrue);
    });

    testWidgets('and one whose value changed behind its open list', (
      tester,
    ) async {
      await h.open(tester);
      final dropdown = byKey('panel-choice-mode');
      await focus(tester, dropdown);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.byType(MenuItemButton), findsWidgets);
      await h.changed(tester, {'QPM': 'NAT'});
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(h.option('mode'), 'natural');
      expect(isHeldAt(tester, dropdown), isTrue);
    });

    testWidgets('+ that goes off as the projector reports the top number', (
      tester,
    ) async {
      await h.open(tester);
      final plus = byKey('panel-value-plus-contrast');
      await focus(tester, plus);
      await h.changed(tester, {'QVR': '063'});
      await tester.pumpAndSettle();
      expect(h.isOn(plus), isFalse);
      expect(isHeldAt(tester, plus), isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(h.field('contrast'), '63');
      expect(h.sent(), isEmpty);
    });

    testWidgets('Enter held through the answer sends once', (tester) async {
      await h.open(tester);
      // The first answer turns Set off, so the key would go on elsewhere.
      h.projectors.takes = false;
      for (final target in [
        h.dropdownSet('mode'),
        byKey('panel-value-set-contrast'),
        byKey('panel-off-qpd'),
      ]) {
        h.fake.sentCommands.clear();
        answers({'QPM': 'CIN', 'QVR': '040'});
        await h.changed(tester, const {});
        await focus(tester, target);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
        answers(_unreadable);
        for (var i = 0; i < 20; i++) {
          await tester.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
          await tester.pump(const Duration(milliseconds: 100));
        }
        await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(h.sent(), hasLength(1), reason: '$target');
      }
    });
  });

  group('a screen reader hears', () {
    String labels(Finder finder, WidgetTester tester) {
      final all = <String>[];
      void visit(SemanticsNode node) {
        all.add('${node.label}|${node.value}');
        node.visitChildren((child) {
          visit(child);
          return true;
        });
      }

      visit(tester.getSemantics(finder));
      return all.join('\n');
    }

    testWidgets('the mark at the button and the words at the control', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await h.open(tester);
      expect(
        labels(byKey('panel-on-qpd'), tester),
        contains('On, current value|'),
      );
      expect(labels(byKey('panel-off-qpd'), tester), contains('Off|'));
      expect(
        labels(byKey('panel-option-back-black'), tester),
        contains('Black, current value|'),
      );
      expect(
        labels(byKey('panel-value-field-contrast'), tester),
        contains('Contrast, current'),
      );
      await h.changed(tester, _unreadable);
      expect(
        labels(byKey('panel-off-freeze'), tester),
        contains('Off, not readable now|'),
      );
      semantics.dispose();
    });

    /// The label of every node that holds the text field of [key]'s control:
    /// that control's own node first, then what is around it.
    List<(String, String)> around(WidgetTester tester, String key) {
      SemanticsNode? node = tester.getSemantics(
        find.descendant(of: byKey(key), matching: find.byType(EditableText)),
      );
      while (node != null && node.isMergedIntoParent) {
        node = node.parent;
      }
      return [
        for (; node != null; node = node.parent)
          if (node.getSemanticsData() case final data) (data.label, data.value),
      ];
    }

    testWidgets(
      'the words at the dropdown and at the number, not around them',
      (tester) async {
        final semantics = tester.ensureSemantics();
        void says(
          String words, {
          required String option,
          required String number,
        }) {
          for (final (key, label, value) in [
            ('panel-choice-mode', 'Picture mode, $words', option),
            ('panel-value-field-contrast', 'Contrast, $words', number),
          ]) {
            final nodes = around(tester, key);
            // An empty field says its placeholder too.
            expect(nodes.first.$1.split('\n'), contains(label), reason: key);
            expect(nodes.first.$2, value, reason: key);
            expect(
              [for (final n in nodes.skip(1)) n.$1.toLowerCase()],
              everyElement(isNot(contains(words.split(',').first))),
              reason: key,
            );
          }
        }

        await h.open(tester);
        says('current', option: 'Cinema', number: '40');
        await h.changed(tester, _unreadable);
        says('not readable now', option: '', number: '');
        await h.changed(tester, _unknown);
        says('unknown value', option: '', number: '');
        await h.pick(tester, 'mode', 'Standard');
        expect(around(tester, 'panel-choice-mode').first, (
          'Picture mode, not sent',
          'Standard',
        ));
        await h.changed(tester, {'QPM': 'CIN'});
        expect(around(tester, 'panel-choice-mode').first, (
          'Picture mode, not sent, now Cinema',
          'Standard',
        ));
        // Several: no words, and the field is as any other dropdown.
        await h.select(tester, {'1', '2'});
        expect(around(tester, 'panel-choice-mode').first, ('', 'Standard'));
        semantics.dispose();
      },
    );

    testWidgets('the options of the open list one by one', (tester) async {
      final semantics = tester.ensureSemantics();
      await h.open(tester);
      tester.semantics.performAction(
        find.semantics.byLabel('Picture mode, current'),
        SemanticsAction.expand,
      );
      await tester.pumpAndSettle();
      expect(find.byType(MenuItemButton), findsWidgets);
      for (final option in ['Standard', 'Natural']) {
        expect(find.semantics.byLabel(option), findsOne, reason: option);
      }
      tester.semantics.tap(find.semantics.byLabel('Standard'));
      await tester.pumpAndSettle();
      expect(h.option('mode'), 'standard');
      semantics.dispose();
    });
  });

  group('tooltips', () {
    String? tip(Finder of) {
      final tooltip =
          find
                  .ancestor(of: of, matching: find.byType(CustomTooltip))
                  .evaluate()
                  .firstOrNull
                  ?.widget
              as CustomTooltip?;
      return tooltip == null || !tooltip.enabled ? null : tooltip.message;
    }

    Finder label(String key) =>
        find.descendant(of: byKey(key), matching: find.byType(Text)).first;

    testWidgets('name the current value and what cannot be read', (
      tester,
    ) async {
      await h.open(tester);
      expect(tip(label('panel-on-qpd')), 'Current value');
      expect(tip(label('panel-off-qpd')), isNull);
      expect(tip(label('panel-option-back-black')), 'Current value');
      await h.changed(tester, _unreadable);
      expect(tip(label('panel-on-qpd')), 'Not readable now');
      expect(tip(label('panel-off-qpd')), 'Not readable now');
      await h.changed(tester, _unknown);
      expect(tip(label('panel-on-qpd')), 'Unknown value');
    });
  });

  group('the look', () {
    for (final theme in [AppTheme.darkTheme, AppTheme.lightTheme]) {
      testWidgets('of a mark is a 2 px blue edge and a tint, dashed when not '
          'readable, ${theme.brightness.name}', (tester) async {
        await h.open(tester, theme: theme);
        final cs = theme.colorScheme;
        ButtonStyle style(String key) => tester
            .widget<OutlinedButton>(
              find.descendant(
                of: byKey(key),
                matching: find.byType(OutlinedButton),
              ),
            )
            .style!;
        DashedBorder dashes(String key) => tester.widget<DashedBorder>(
          find.descendant(of: byKey(key), matching: find.byType(DashedBorder)),
        );
        final on = style('panel-on-qpd');
        expect(on.side!.resolve({}), BorderSide(color: cs.primary, width: 2));
        expect(
          on.backgroundColor!.resolve({}),
          cs.primary.withValues(
            alpha: theme.brightness == Brightness.dark ? 0.12 : 0.1,
          ),
        );
        expect(dashes('panel-on-qpd').color, Colors.transparent);
        expect(style('panel-off-qpd').side!.resolve({})!.width, 1);

        await h.changed(tester, _unreadable);
        expect(style('panel-on-qpd').side!.resolve({}), BorderSide.none);
        expect(dashes('panel-on-qpd').color, cs.outline);
        expect(dashes('panel-on-qpd').radius, 18);
      });
    }

    for (final (scale, theme) in [
      for (final s in [1.0, 1.3])
        for (final t in [AppTheme.darkTheme, AppTheme.lightTheme]) (s, t),
    ]) {
      testWidgets('keeps every control in its place in every state, '
          '${theme.brightness.name}, text at $scale', (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        Map<String, Rect> rects() => {
          for (final key in [
            ..._controls,
            'panel-card-c-1',
            'panel-card-c-2',
            for (final id in ['mode', 'qpd', 'contrast', 'back', 'freeze'])
              'panel-item-$id',
          ])
            key: tester.getRect(byKey(key)),
          for (final id in ['mode', 'contrast', 'back'])
            'name of $id':
                tester
                    .getRect(
                      find
                          .descendant(
                            of: find.descendant(
                              of: byKey('panel-item-$id'),
                              matching: find.byType(PanelLabelRow),
                            ),
                            matching: find.byType(RichText),
                          )
                          .first,
                    )
                    .topLeft &
                Size.zero,
          'Set of mode': tester.getRect(h.dropdownSet('mode')),
        };

        await h.open(tester, theme: theme, select: {'1', '2'});
        final several = rects();
        final seen = <String>{};
        void same(String state) {
          expect(rects(), several, reason: state);
          expect(tester.takeException(), isNull, reason: state);
          seen.add(h.words('contrast'));
        }

        final first = h.fake.holdQueries['10.0.0.1'] = Completer<void>();
        await h.select(tester, {'1'});
        same('first answer awaited');
        await tester.pump(PanelReaderNotifier.slowAfter);
        same('first answer slow');
        h.fake.holdQueries.clear();
        first.complete();
        await h.read(tester);
        same('current');
        await h.pick(tester, 'mode', 'Standard');
        await h.type(tester, 'contrast', '45');
        same('typing');
        await h.leave(tester);
        same('not sent');
        h.projectors.takes = false;
        final answer = h.fake.holdQueries['10.0.0.1'] = Completer<void>();
        await press(tester, h.dropdownSet('mode'));
        await press(tester, byKey('panel-value-set-contrast'));
        same('sent');
        h.fake.holdQueries.clear();
        answer.complete();
        await h.read(tester);
        await tester.pump(PanelReaderNotifier.secondLook);
        await h.read(tester);
        same('not taken');
        await h.changed(tester, _unreadable);
        await press(tester, h.dropdownSet('mode'));
        await press(tester, byKey('panel-value-set-contrast'));
        await h.read(tester);
        same('sent, not readable');
        await h.select(tester, {});
        same('nothing selected');
        await h.select(tester, {'1'});
        await h.read(tester);
        same('not readable');
        await h.type(tester, 'contrast', '45');
        same('not readable, typed');
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await h.changed(tester, _unknown);
        same('unknown');
        expect(seen, {
          '',
          'Reading',
          'Current',
          'Not sent, now 40',
          'Not taken, now 40',
          'Sent, not readable now',
          'Not readable now',
          'Not sent',
          'Unknown value',
        });
      });
    }

    testWidgets('of the words is the board\'s, and long ones are cut first', (
      tester,
    ) async {
      const long = 'Front of house left tower';
      await h.open(tester, panel: renameItem(valuesPanel, 'mode', long));
      final item = byKey('panel-item-mode');
      final name = find.descendant(of: item, matching: find.text(long));
      await h.pick(tester, 'mode', 'DICOM sim.');
      final words = find.descendant(
        of: item,
        matching: find.text('Not sent, now Cinema'),
      );
      final row = tester.getRect(
        find.descendant(of: item, matching: find.byType(PanelLabelRow)),
      );
      expect(tester.getRect(words).right, moreOrLessEquals(row.right));
      final tooltip = tester.widget<CustomTooltip>(
        find.ancestor(of: words, matching: find.byType(CustomTooltip)).first,
      );
      expect(tooltip.enabled, isTrue);
      expect(tooltip.message, 'Not sent, now Cinema');
      // The name is whole.
      expect(
        tester
            .widget<CustomTooltip>(
              find
                  .ancestor(of: name, matching: find.byType(CustomTooltip))
                  .first,
            )
            .enabled,
        isFalse,
      );
    });
  });

  testWidgets('an answer rebuilds only its own item', (tester) async {
    await h.open(tester);
    final built = <String>[];
    debugOnRebuildDirtyWidget = (element, _) {
      final widget = element.widget;
      if (widget is PanelItemView) built.add(widget.item.id);
    };
    try {
      await h.changed(tester, {'QVR': '055'});
      expect(built, ['contrast']);
      built.clear();
      await h.changed(tester, const {});
      expect(built, isEmpty);
    } finally {
      debugOnRebuildDirtyWidget = null;
    }
  });

  testWidgets('two items of one entry share the value, not the pick', (
    tester,
  ) async {
    await h.open(
      tester,
      panel: const CommandPanel(
        page: 'p-1',
        pages: [
          PanelPage(
            id: 'p-1',
            name: 'Show',
            cards: [
              PanelCard(
                id: 'c-1',
                title: 'Twice',
                items: [
                  PanelItem(id: 'a', entry: 'picture-mode', osc: 'a'),
                  PanelItem(id: 'b', entry: 'picture-mode', osc: 'b'),
                ],
              ),
            ],
          ),
        ],
      ),
    );
    expect([for (final (_, q) in h.fake.sentQuick) q], ['QPM']);
    await h.pick(tester, 'a', 'Standard');
    expect(h.words('a'), 'Not sent, now Cinema');
    expect(h.option('b'), 'cinema');
    expect(h.words('b'), 'Current');
    await press(tester, h.dropdownSet('a'));
    await h.read(tester);
    expect(h.option('b'), 'standard');
    expect((h.words('a'), h.words('b')), ('Current', 'Current'));
  });
}
