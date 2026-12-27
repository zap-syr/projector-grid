import 'dart:async';
import 'dart:ui' show SemanticsAction;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/services/panasonic_protocol_service.dart';
import 'package:projector_grid/features/workspace/domain/command_panel.dart';
import 'package:projector_grid/features/workspace/domain/command_panel_edit.dart';
import 'package:projector_grid/features/workspace/domain/command_source.dart';
import 'package:projector_grid/features/workspace/domain/confirmation_policy.dart';
import 'package:projector_grid/features/workspace/domain/projector_node.dart';
import 'package:projector_grid/features/workspace/presentation/providers/app_settings_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/command_panel_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/panel_reader_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/selection_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/confirm_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/step_buttons.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/control_bar/answer_guard.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/control_bar/panel_value_slider.dart';

import '../helpers/app_fonts.dart';
import '../helpers/app_harness.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/panel_edit_harness.dart';
import '../helpers/panel_values_harness.dart';
import '../helpers/test_config_dir.dart';

/// Contrast as a number and Brightness as a slider, both sent at once, and
/// Sharpness with Set; a second page for another place to be.
const _panel = CommandPanel(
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
            PanelItem(id: 'mode', entry: 'picture-mode', osc: 'picture-mode'),
            PanelItem(
              id: 'contrast',
              entry: 'contrast',
              value: 32,
              send: PanelSend.atOnce,
              osc: 'contrast',
            ),
            PanelItem(
              id: 'bright',
              entry: 'brightness',
              value: 20,
              show: PanelShow.slider,
              send: PanelSend.atOnce,
              osc: 'brightness',
            ),
            PanelItem(id: 'sharp', entry: 'sharpness', value: 9, osc: 'sharp'),
          ],
        ),
      ],
    ),
    PanelPage(
      id: 'p-2',
      name: 'Other',
      cards: [
        PanelCard(
          id: 'c-2',
          title: 'Levels',
          icon: 'tune',
          items: [PanelItem(id: 'freeze', entry: 'freeze', osc: 'freeze')],
        ),
      ],
    ),
  ],
);

const _ip1 = '10.0.0.1';
const _ip2 = '10.0.0.2';
const _ip3 = '10.0.0.3';

/// Every way to press a number and let go, for what must hold for all.
enum _Press { button, buttonKey, fieldKey, thumb, thumbKey, finger }

void main() {
  final configDir = useTempConfigDir();
  setUpAll(loadAppFonts);
  late PanelValuesHarness h;
  setUp(() {
    h = PanelValuesHarness(configDir);
    for (final ip in [_ip1, _ip2, _ip3]) {
      h.projectors.answer('QVS', '010', ip: ip);
    }
  });

  Finder byKey(String key) => find.byKey(ValueKey(key));
  final minus = byKey('panel-value-minus-contrast');
  final plus = byKey('panel-value-plus-contrast');
  final field = byKey('panel-value-field-contrast');
  final slider = byKey('panel-value-slider-bright');
  final thumb = byKey('panel-value-slider-thumb');
  final question = find.byType(ConfirmDialog<bool>);

  Future<void> open(
    WidgetTester tester, {
    Set<String> select = const {'1'},
    CommandPanel panel = _panel,
  }) => h.open(tester, panel: panel, select: select);

  /// Where the number [value] of Brightness (1 to 63) is on the line.
  Offset at(WidgetTester tester, int value) {
    final box = tester.getRect(slider);
    return Offset(
      box.left + 6 + (value - 1) / 62 * (box.width - 12),
      box.center.dy,
    );
  }

  Future<TestGesture> down(
    WidgetTester tester,
    Offset where, {
    PointerDeviceKind kind = PointerDeviceKind.mouse,
  }) async {
    final gesture = await tester.startGesture(where, kind: kind);
    await tester.pump();
    return gesture;
  }

  /// One click, without waiting for anything behind it.
  Future<void> click(WidgetTester tester, Finder finder) async {
    final gesture = await down(tester, tester.getCenter(finder));
    await gesture.up();
    await tester.pump();
  }

  Future<void> focusField(WidgetTester tester) async {
    tester.widget<TextField>(field).focusNode!.requestFocus();
    await tester.pump();
    await tester.pump();
  }

  Future<void> focusSlider(WidgetTester tester) async {
    tester.widget<PanelValueSlider>(slider).focusNode.requestFocus();
    await tester.pump();
  }

  /// Moves the keyboard focus onto a - or +.
  Future<void> focusButton(WidgetTester tester, Finder button) async {
    final ink = find.descendant(of: button, matching: find.byType(InkWell));
    Focus.of(
      tester.element(
        find.descendant(of: ink.first, matching: find.byType(Icon)),
      ),
    ).requestFocus();
    await tester.pump();
  }

  void confirmations(ConfirmGroup group, ConfirmWhen when) => h.container
      .read(appSettingsProvider.notifier)
      .setConfirmations(
        h.container
            .read(appSettingsProvider)
            .confirmations
            .withDesktop(group, when),
      );

  /// Every panel command asks.
  void askAlways() =>
      confirmations(ConfirmGroup.customCommands, ConfirmWhen.always);

  void showPage(String id) => h.container
      .read(commandPanelProvider.notifier)
      .edit((p) => CommandPanel(page: id, pages: p.pages));

  int Function() panelChanges() {
    var n = 0;
    h.container.listen(commandPanelProvider, (_, _) => n++);
    return () => n;
  }

  /// The next poll reaches nobody.
  Future<void> offline() {
    for (final ip in [_ip1, _ip2, _ip3]) {
      h.fake.pollResults[ip] = (ProbeResult.offline, null);
    }
    return h.container.read(workspaceProvider.notifier).refreshAll();
  }

  void appState(WidgetTester tester, AppLifecycleState state) =>
      tester.binding.handleAppLifecycleStateChanged(state);

  List<(String, String)> sentTo() => [
    for (final (ip, command) in h.fake.sentCommands) (ip, command),
  ];

  /// Presses in the way [press] until the number has changed; the returned
  /// call lets go.
  Future<Future<void> Function()> begin(
    WidgetTester tester,
    _Press press,
  ) async {
    Future<Future<void> Function()> hold(LogicalKeyboardKey key) async {
      await tester.sendKeyDownEvent(key);
      await tester.pump();
      return () => tester.sendKeyUpEvent(key);
    }

    switch (press) {
      case _Press.button:
        final gesture = await down(tester, tester.getCenter(plus));
        return gesture.up;
      case _Press.buttonKey:
        await focusButton(tester, plus);
        return hold(LogicalKeyboardKey.space);
      case _Press.fieldKey:
        await focusField(tester);
        return hold(LogicalKeyboardKey.arrowUp);
      case _Press.thumb:
        final gesture = await down(tester, at(tester, 32));
        await gesture.moveTo(at(tester, 45));
        await tester.pump();
        return gesture.up;
      case _Press.thumbKey:
        await focusSlider(tester);
        return hold(LogicalKeyboardKey.arrowRight);
      case _Press.finger:
        final gesture = await down(
          tester,
          at(tester, 32),
          kind: PointerDeviceKind.touch,
        );
        await gesture.moveBy(const Offset(20, 0));
        await gesture.moveBy(const Offset(20, 0));
        await tester.pump();
        return gesture.up;
    }
  }

  String itemOf(_Press press) => switch (press) {
    _Press.button || _Press.buttonKey || _Press.fieldKey => 'contrast',
    _Press.thumb || _Press.thumbKey || _Press.finger => 'bright',
  };

  /// What projector 1 has for the item of [press].
  String earlier(_Press press) => itemOf(press) == 'contrast' ? '40' : '32';

  group('a press', () {
    for (final press in _Press.values) {
      testWidgets('sends once, when it is let go: ${press.name}', (
        tester,
      ) async {
        await open(tester);
        final release = await begin(tester, press);
        final shown = h.field(itemOf(press));
        expect(shown, isNot(earlier(press)));
        await tester.pump(const Duration(milliseconds: 200));
        expect(h.sent(), isEmpty);
        await release();
        await h.read(tester);
        expect(h.sent(), [
          '${itemOf(press) == 'contrast' ? 'VCN' : 'VBR'}:0$shown',
        ]);
        expect(h.field(itemOf(press)), shown);
        expect(h.words(itemOf(press)), 'Current');
        // The panel's own number, for the web page and several projectors.
        expect('${h.item(itemOf(press)).value}', shown);
      });
    }

    testWidgets('of - sends one less', (tester) async {
      await open(tester);
      await click(tester, minus);
      await h.read(tester);
      expect(h.sent(), ['VCN:039']);
    });

    testWidgets('that is held runs on and sends the last number once', (
      tester,
    ) async {
      await open(tester);
      final changes = panelChanges();
      final gesture = await down(tester, tester.getCenter(plus));
      expect(h.words('contrast'), '');
      await tester.pump(StepButton.holdDelay);
      for (var i = 0; i < 6; i++) {
        await tester.pump(StepButton.repeatInterval);
      }
      expect(h.field('contrast'), '47');
      expect(h.words('contrast'), 'Not sent, now 40');
      expect(h.sent(), isEmpty);
      expect(changes(), 0);
      await gesture.up();
      await h.read(tester);
      expect(h.sent(), ['VCN:047']);
    });

    for (final press in [_Press.buttonKey, _Press.fieldKey, _Press.thumbKey]) {
      testWidgets('of a key that is held sends once: ${press.name}', (
        tester,
      ) async {
        await open(tester);
        final release = await begin(tester, press);
        final key = HardwareKeyboard.instance.logicalKeysPressed.single;
        for (var i = 0; i < 5; i++) {
          await tester.sendKeyRepeatEvent(key);
          await tester.pump();
        }
        expect(h.field(itemOf(press)), '${int.parse(earlier(press)) + 6}');
        expect(h.sent(), isEmpty);
        await release();
        await h.read(tester);
        expect(h.sent(), hasLength(1));
      });
    }

    testWidgets('with all four arrows on the slider', (tester) async {
      await open(tester);
      await focusSlider(tester);
      for (final key in [
        LogicalKeyboardKey.arrowRight,
        LogicalKeyboardKey.arrowUp,
        LogicalKeyboardKey.arrowLeft,
        LogicalKeyboardKey.arrowDown,
      ]) {
        await tester.sendKeyEvent(key);
        await h.read(tester);
      }
      expect(h.sent(), ['VBR:033', 'VBR:034', 'VBR:033', 'VBR:032']);
    });

    testWidgets('at the end of the range sends nothing', (tester) async {
      h.projectors.answer('QVR', '063');
      h.projectors.answer('QVB', '063');
      await open(tester);
      expect(h.isOn(plus), isFalse);
      await click(tester, plus);
      await focusField(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await focusSlider(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await h.read(tester);
      expect(h.field('contrast'), '63');
      expect(h.sent(), isEmpty);
    });

    testWidgets('held into the end of the range stops there', (tester) async {
      h.projectors.answer('QVR', '061');
      await open(tester);
      await focusButton(tester, plus);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
      for (var i = 0; i < 5; i++) {
        await tester.pump();
        await tester.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
      }
      expect(h.field('contrast'), '63');
      expect(h.sent(), isEmpty);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
      await h.read(tester);
      expect(h.sent(), ['VCN:063']);
      // + is off now. The next Enter is not the press of another control, and
      // the number is not sent again.
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await h.read(tester);
      expect(h.fake.sentCommands, hasLength(1));
      expect(tester.widget<TextField>(field).focusNode!.hasFocus, isTrue);
    });

    testWidgets('of the thumb that comes back to its place sends nothing', (
      tester,
    ) async {
      await open(tester);
      final gesture = await down(tester, at(tester, 32));
      expect(h.words('bright'), 'Current');
      await gesture.moveTo(at(tester, 45));
      await tester.pump();
      expect(h.words('bright'), 'Not sent, now 32');
      await gesture.moveTo(at(tester, 32));
      await gesture.up();
      await h.read(tester);
      expect(h.sent(), isEmpty);
      expect(h.words('bright'), 'Current');
    });

    testWidgets('on the line, or the wheel over it, does nothing', (
      tester,
    ) async {
      await open(tester);
      for (final kind in [PointerDeviceKind.mouse, PointerDeviceKind.touch]) {
        final gesture = await down(tester, at(tester, 50), kind: kind);
        await gesture.moveTo(at(tester, 55));
        await gesture.up();
        await tester.tapAt(at(tester, 10), kind: kind);
        await tester.pump();
      }
      final mouse = TestPointer(9, PointerDeviceKind.mouse)
        ..hover(at(tester, 32));
      await tester.sendEventToBinding(mouse.scroll(const Offset(0, 30)));
      await h.read(tester);
      expect(h.field('bright'), '32');
      expect(h.words('bright'), 'Current');
      expect(h.sent(), isEmpty);
    });

    testWidgets('of a screen reader is a whole press', (tester) async {
      await open(tester);
      final semantics = tester.ensureSemantics();
      await tester.pump();
      tester.semantics.performAction(
        find.semantics.byAction(SemanticsAction.increase),
        SemanticsAction.increase,
      );
      await h.read(tester);
      expect(h.sent(), ['VBR:033']);
      semantics.dispose();
    });

    testWidgets('of the other mouse button does nothing', (tester) async {
      await open(tester);
      for (final where in [tester.getCenter(plus), at(tester, 32)]) {
        await tester.tapAt(
          where,
          buttons: kSecondaryButton,
          kind: PointerDeviceKind.mouse,
        );
      }
      await h.read(tester);
      expect(h.sent(), isEmpty);
    });
  });

  group('quick presses', () {
    testWidgets('send one command at a time, and of those that wait the last', (
      tester,
    ) async {
      await open(tester);
      final answer = h.fake.holdCommands[_ip1] = Completer<void>();
      for (var i = 0; i < 5; i++) {
        await click(tester, plus);
        await tester.pump(const Duration(milliseconds: 60));
      }
      expect(h.field('contrast'), '45');
      expect(h.words('contrast'), '');
      expect(h.sent(), ['VCN:041']);
      h.fake.holdCommands.clear();
      answer.complete();
      await h.read(tester);
      expect(h.sent(), ['VCN:041', 'VCN:045']);
      expect(h.words('contrast'), 'Current');
      expect(h.field('contrast'), '45');
    });

    testWidgets('of another item do not wait for it', (tester) async {
      await open(tester);
      h.fake.holdCommands[_ip1] = Completer<void>();
      await click(tester, plus);
      await focusSlider(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(h.sent(), ['VCN:041', 'VBR:033']);
      h.fake.holdCommands.remove(_ip1)!.complete();
      await h.read(tester);
    });

    testWidgets('on a page that was left and opened again wait too', (
      tester,
    ) async {
      await open(tester);
      final answer = h.fake.holdCommands[_ip1] = Completer<void>();
      await click(tester, plus);
      showPage('p-2');
      await tester.pump();
      showPage('p-1');
      await tester.pump();
      await click(tester, plus);
      expect(h.sent(), ['VCN:041']);
      h.fake.holdCommands.clear();
      answer.complete();
      await h.read(tester);
      expect(h.sent(), hasLength(2));
    });

    testWidgets('the last number goes to the projectors it was pressed for', (
      tester,
    ) async {
      h.projectors.answer('QVR', '012', ip: _ip2);
      await open(tester);
      final answer = h.fake.holdCommands[_ip1] = Completer<void>();
      await click(tester, plus);
      await click(tester, plus);
      await h.select(tester, {'2'});
      await h.read(tester);
      expect(h.field('contrast'), '12');
      expect(h.words('contrast'), 'Current');
      h.fake.holdCommands.clear();
      answer.complete();
      await h.read(tester);
      expect(sentTo(), [(_ip1, 'VCN:041'), (_ip1, 'VCN:042')]);
      expect(h.field('contrast'), '12');
      expect(h.words('contrast'), 'Current');
    });

    testWidgets('are dropped when the project is replaced', (tester) async {
      await open(tester);
      final answer = h.fake.holdCommands[_ip1] = Completer<void>();
      await click(tester, plus);
      await click(tester, plus);
      // The same projectors, opened again.
      h.container.read(workspaceProvider.notifier).setNodes([
        valuesNode('1'),
        valuesNode('2'),
      ]);
      h.fake.holdCommands.clear();
      answer.complete();
      await h.read(tester);
      expect(h.sent(), ['VCN:041']);
    });

    testWidgets('are dropped when the item is removed', (tester) async {
      await open(tester);
      final answer = h.fake.holdCommands[_ip1] = Completer<void>();
      await click(tester, plus);
      await click(tester, plus);
      h.container
          .read(commandPanelProvider.notifier)
          .edit((p) => removeItem(p, 'contrast'));
      await tester.pump();
      h.fake.holdCommands.clear();
      answer.complete();
      await h.read(tester);
      expect(h.sent(), ['VCN:041']);
      expect(tester.takeException(), isNull);
    });
  });

  group('a typed number', () {
    testWidgets('is sent by Enter, once however long it is held', (
      tester,
    ) async {
      await open(tester);
      await h.type(tester, 'contrast', '51');
      expect(h.words('contrast'), 'Not sent, now 40');
      expect(h.sent(), isEmpty);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
      for (var i = 0; i < 4; i++) {
        await tester.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
      }
      await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
      await h.read(tester);
      expect(h.sent(), ['VCN:051']);
      // Typing replaces it again.
      await tester.sendKeyEvent(LogicalKeyboardKey.numpadEnter);
      await h.read(tester);
      expect(h.sent(), ['VCN:051']);
    });

    testWidgets('outside the range is held to it', (tester) async {
      await open(tester);
      await h.type(tester, 'contrast', '99');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await h.read(tester);
      expect(h.sent(), ['VCN:063']);
      expect(h.field('contrast'), '63');
    });

    testWidgets('that is no number is given up', (tester) async {
      await open(tester);
      await h.type(tester, 'contrast', '');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await h.read(tester);
      expect(h.sent(), isEmpty);
      expect(h.field('contrast'), '40');
    });

    final ways = <String, Future<void> Function(WidgetTester)>{
      'Escape': (tester) => tester.sendKeyEvent(LogicalKeyboardKey.escape),
      'Tab': (tester) => tester.sendKeyEvent(LogicalKeyboardKey.tab),
      'a click elsewhere': (tester) => h.leave(tester),
      'another page': (tester) async => showPage('p-2'),
      'the other window': (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.windows;
        FocusManager.instance
            // ignore: invalid_use_of_visible_for_testing_member
            .listenToApplicationLifecycleChangesIfSupported();
        debugDefaultTargetPlatformOverride = null;
        appState(tester, AppLifecycleState.inactive);
        await tester.pump();
        appState(tester, AppLifecycleState.resumed);
      },
    };
    for (final MapEntry(key: what, value: act) in ways.entries) {
      testWidgets('is given up by $what: nothing is sent or stored', (
        tester,
      ) async {
        await open(tester);
        await h.type(tester, 'contrast', '51');
        await act(tester);
        await h.read(tester);
        showPage('p-1');
        await h.read(tester);
        expect(h.field('contrast'), '40');
        expect(h.words('contrast'), 'Current');
        expect(h.item('contrast').value, 32);
        expect(h.sent(), isEmpty);
      });
    }

    testWidgets('is what the next press counts from', (tester) async {
      await open(tester);
      await h.type(tester, 'contrast', '50');
      await click(tester, minus);
      await h.read(tester);
      expect(h.sent(), ['VCN:049']);
      await h.type(tester, 'bright', '10');
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await h.read(tester);
      expect(h.sent(), ['VCN:049', 'VBR:011']);
    });
  });

  group('with several selected', () {
    testWidgets('the row shows the range, and the first press only a number', (
      tester,
    ) async {
      await open(tester, select: {'1', '2'});
      expect((h.field('contrast'), h.field('bright')), ('', ''));
      expect(thumb, findsNothing);
      final changes = panelChanges();
      final gesture = await down(tester, tester.getCenter(plus));
      await tester.pump(StepButton.holdDelay);
      for (var i = 0; i < 5; i++) {
        await tester.pump(StepButton.repeatInterval);
      }
      await gesture.up();
      await h.read(tester);
      // The panel's number, and the held button does not run from it.
      expect(h.field('contrast'), '32');
      expect(h.words('contrast'), 'Not sent');
      expect(sentTo(), isEmpty);
      expect(changes(), 0);

      await click(tester, plus);
      await h.read(tester);
      expect(sentTo(), unorderedEquals([(_ip1, 'VCN:033'), (_ip2, 'VCN:033')]));
      expect(h.field('contrast'), '33');
      expect(h.words('contrast'), '');
      await click(tester, minus);
      await h.read(tester);
      expect(sentTo(), hasLength(4));
      expect(h.field('contrast'), '32');

      // Another selection knows no number again.
      await h.select(tester, {'1', '3'});
      await h.read(tester);
      expect(h.field('contrast'), '');
      expect(h.words('contrast'), '');
    });

    testWidgets('the start number shows where the panel has none', (
      tester,
    ) async {
      await open(
        tester,
        select: {'1', '2'},
        panel: setItemValue(_panel, 'contrast', null),
      );
      await focusField(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await h.read(tester);
      expect(h.field('contrast'), '32');
      expect(h.words('contrast'), 'Not sent');
      expect(sentTo(), isEmpty);
    });

    testWidgets('Enter sends the shown number itself', (tester) async {
      await open(tester, select: {'1', '2'});
      await focusField(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      expect(sentTo(), isEmpty);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await h.read(tester);
      expect(sentTo(), isEmpty);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await h.read(tester);
      expect(sentTo(), unorderedEquals([(_ip1, 'VCN:032'), (_ip2, 'VCN:032')]));
      expect(h.words('contrast'), '');
    });

    for (final kind in [PointerDeviceKind.mouse, PointerDeviceKind.touch]) {
      testWidgets('a ${kind.name} press on the empty line shows the number at '
          'its own place', (tester) async {
        await open(tester, select: {'1', '2'});
        await tester.tapAt(at(tester, 55), kind: kind);
        await h.read(tester);
        expect(h.field('bright'), '20');
        expect(h.words('bright'), 'Not sent');
        expect(
          tester.getCenter(thumb).dx,
          moreOrLessEquals(at(tester, 20).dx, epsilon: 1),
        );
        expect(sentTo(), isEmpty);
        final gesture = await down(tester, at(tester, 20));
        await gesture.moveTo(at(tester, 30));
        await gesture.up();
        await h.read(tester);
        expect(
          sentTo(),
          unorderedEquals([(_ip1, 'VBR:030'), (_ip2, 'VBR:030')]),
        );
      });
    }

    testWidgets('a value the projector does not say is one that is unknown', (
      tester,
    ) async {
      h.projectors.answer('QVR', 'ER401');
      await open(tester);
      expect(h.field('contrast'), '');
      await click(tester, plus);
      await h.read(tester);
      expect(h.field('contrast'), '32');
      expect(h.words('contrast'), 'Not sent');
      expect(h.sent(), isEmpty);
      await click(tester, plus);
      await h.read(tester);
      expect(h.sent(), ['VCN:033']);
      expect(h.field('contrast'), '33');
    });

    testWidgets('a number that was only shown is not the panel\'s', (
      tester,
    ) async {
      await open(tester, select: {'1', '2'});
      await h.type(tester, 'contrast', '50');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await h.read(tester);
      expect(h.field('contrast'), '');
      expect(h.item('contrast').value, 32);
    });

    testWidgets('a sent number another source replaced leaves the field empty, '
        'and the next press sends nothing', (tester) async {
      await open(tester, select: {'1', '2'});
      await click(tester, plus);
      await click(tester, plus);
      await h.read(tester);
      expect(h.field('contrast'), '33');

      await h.container
          .read(workspaceProvider.notifier)
          .sendCommandToNodes(['2'], 'VCN:050', source: CommandSource.osc);
      await h.read(tester);
      expect(h.field('contrast'), '');
      expect(h.words('contrast'), '');

      h.fake.sentCommands.clear();
      await click(tester, plus);
      await h.read(tester);
      expect(sentTo(), isEmpty);
      expect(h.words('contrast'), 'Not sent');
    });

    testWidgets('a number sent to another projector meanwhile is no own one '
        'for the row', (tester) async {
      await open(tester, select: {'1', '2'});
      await click(tester, plus);
      final first = h.fake.holdCommands[_ip1] = Completer<void>();
      await click(tester, plus);

      // 41 for projector 3, which has 40, waits behind 33.
      await h.select(tester, {'3'});
      await h.read(tester);
      final second = h.fake.holdCommands[_ip3] = Completer<void>();
      await click(tester, plus);
      await h.select(tester, {'1', '2'});
      await h.read(tester);
      first.complete();
      h.fake.holdCommands.remove(_ip1);
      await h.read(tester);
      expect(h.field('contrast'), '33');

      await h.container
          .read(workspaceProvider.notifier)
          .sendCommandToNodes(['1', '2'], 'VCN:041', source: CommandSource.osc);
      await h.read(tester);
      expect(h.field('contrast'), '');

      h.fake.sentCommands.clear();
      await click(tester, minus);
      second.complete();
      await h.read(tester);
      expect(sentTo(), isEmpty);
    });
  });

  testWidgets('a number that is not taken stays, and the next step counts from '
      'it', (tester) async {
    await open(tester);
    h.projectors.takes = false;
    await click(tester, plus);
    await h.read(tester);
    await tester.pump(const Duration(seconds: 3));
    await h.read(tester);
    expect(h.field('contrast'), '41');
    expect(h.words('contrast'), 'Not taken, now 40');
    await click(tester, plus);
    await tester.pump();
    expect(h.sent(), ['VCN:041', 'VCN:042']);
    await h.read(tester);
    await tester.pump(const Duration(seconds: 3));
    await h.read(tester);
  });

  group('confirmations', () {
    // Past the interval in which a question that has just opened takes no
    // click.
    Future<void> settled(WidgetTester tester) =>
        tester.pump(const Duration(seconds: 1));

    Future<void> yes(WidgetTester tester) async {
      await settled(tester);
      await tester.tap(
        find.descendant(of: question, matching: find.text('Set')),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();
      // Past the second click of a double click.
      await tester.pump(kDoubleTapTimeout * 2);
      await h.read(tester);
    }

    Future<void> cancel(WidgetTester tester) async {
      await settled(tester);
      await tester.tap(find.text('Cancel'), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      await tester.pump(kDoubleTapTimeout * 2);
      await h.read(tester);
    }

    testWidgets('ask once for a selection and all numbers sent at once', (
      tester,
    ) async {
      await open(tester);
      askAlways();
      await click(tester, plus);
      await tester.pumpAndSettle();
      expect(question, findsOneWidget);
      expect(find.text('Contrast: 41?'), findsOneWidget);
      expect(h.sent(), isEmpty);
      await yes(tester);
      expect(h.sent(), ['VCN:041']);
      await click(tester, plus);
      await focusSlider(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await h.read(tester);
      expect(question, findsNothing);
      expect(h.sent(), ['VCN:041', 'VCN:042', 'VBR:033']);

      // Set asks every time, whatever was answered.
      await h.tap(tester, byKey('panel-value-set-sharp'));
      expect(question, findsOneWidget);
      await cancel(tester);

      // Another selection asks; the one before it asks again after that.
      await h.select(tester, {'2'});
      await h.read(tester);
      await click(tester, plus);
      await tester.pumpAndSettle();
      expect(question, findsOneWidget);
      await yes(tester);
      await h.select(tester, {'1'});
      await h.read(tester);
      await click(tester, plus);
      await tester.pumpAndSettle();
      expect(question, findsOneWidget);
      await cancel(tester);
    });

    testWidgets('of Set give no yes', (tester) async {
      await open(tester);
      askAlways();
      await h.tap(tester, byKey('panel-value-set-sharp'));
      await yes(tester);
      expect(h.sent(), hasLength(1));
      await click(tester, plus);
      await tester.pumpAndSettle();
      expect(question, findsOneWidget);
      await cancel(tester);
    });

    testWidgets('only selecting others does not end the yes', (tester) async {
      await open(tester);
      askAlways();
      await click(tester, plus);
      await tester.pumpAndSettle();
      await yes(tester);
      await h.select(tester, {'2'});
      await h.read(tester);
      await h.select(tester, {'1'});
      await h.read(tester);
      await click(tester, plus);
      await h.read(tester);
      expect(question, findsNothing);
      expect(h.sent(), ['VCN:041', 'VCN:042']);
    });

    testWidgets('a new choice in Preferences ends the yes', (tester) async {
      await open(tester);
      askAlways();
      await click(tester, plus);
      await tester.pumpAndSettle();
      await yes(tester);
      confirmations(ConfirmGroup.customCommands, ConfirmWhen.never);
      askAlways();
      await click(tester, plus);
      await tester.pumpAndSettle();
      expect(question, findsOneWidget);
      await cancel(tester);
    });

    testWidgets('Cancel brings the earlier number back, and the next press '
        'asks again', (tester) async {
      await open(tester);
      askAlways();
      for (var i = 0; i < 2; i++) {
        await click(tester, plus);
        await tester.pumpAndSettle();
        expect(find.text('Contrast: 41?'), findsOneWidget);
        await cancel(tester);
        expect(h.field('contrast'), '40');
        expect(h.words('contrast'), 'Current');
        expect(h.item('contrast').value, 32);
      }
      // A typed one too.
      await h.type(tester, 'contrast', '51');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.text('Contrast: 51?'), findsOneWidget);
      await cancel(tester);
      expect(h.field('contrast'), '40');
      expect(h.sent(), isEmpty);
    });

    for (final select in [
      {'1'},
      {'1', '2'},
    ]) {
      testWidgets('a yes counts for the row also when others were selected '
          'meanwhile: ${select.length} of them', (tester) async {
        await open(tester, select: select);
        askAlways();
        if (select.length > 1) await click(tester, plus);
        await click(tester, plus);
        await tester.pumpAndSettle();
        final number = h.field('contrast');
        await h.select(tester, {'3'});
        await h.read(tester);
        await h.select(tester, select);
        await h.read(tester);
        expect(h.field('contrast'), isNot(number));
        final answers = [
          for (final ip in [_ip1, _ip2])
            h.fake.holdCommands[ip] = Completer<void>(),
        ];
        await yes(tester);
        expect(sentTo(), hasLength(select.length));
        expect(h.field('contrast'), number);
        h.fake.holdCommands.clear();
        for (final answer in answers) {
          answer.complete();
        }
        await h.read(tester);
        expect(h.field('contrast'), number);
      });
    }

    testWidgets('Cancel with several selected goes back to the shown number', (
      tester,
    ) async {
      await open(tester, select: {'1', '2'});
      askAlways();
      await click(tester, plus);
      await tester.pumpAndSettle();
      // The press that only shows the number asks nothing.
      expect(question, findsNothing);
      await click(tester, plus);
      await tester.pumpAndSettle();
      expect(question, findsOneWidget);
      await cancel(tester);
      expect(h.field('contrast'), '32');
      expect(h.words('contrast'), 'Not sent');
      await click(tester, plus);
      await tester.pumpAndSettle();
      await yes(tester);
      expect(sentTo(), hasLength(2));
      expect(h.field('contrast'), '33');
      // Sent before: no words after the next Cancel.
      confirmations(ConfirmGroup.customCommands, ConfirmWhen.never);
      askAlways();
      await click(tester, plus);
      await tester.pumpAndSettle();
      await cancel(tester);
      expect(h.field('contrast'), '33');
      expect(h.words('contrast'), '');
    });

    testWidgets('Cancel does not bring back a number that another source '
        'replaced under the question', (tester) async {
      await open(tester, select: {'1', '2'});
      await click(tester, plus);
      await click(tester, plus);
      await h.read(tester);
      expect(h.field('contrast'), '33');
      // Sent without a question, so the next press asks.
      askAlways();
      await click(tester, plus);
      await tester.pumpAndSettle();
      expect(question, findsOneWidget);
      await h.container
          .read(workspaceProvider.notifier)
          .sendCommandToNodes(['1'], 'VCN:050', source: CommandSource.osc);
      await cancel(tester);
      expect(h.field('contrast'), '');
    });

    testWidgets('a held button does not run on behind the question', (
      tester,
    ) async {
      await open(tester);
      askAlways();
      final gesture = await down(tester, tester.getCenter(plus));
      await tester.pump(StepButton.holdDelay);
      await tester.pump(StepButton.repeatInterval);
      final shown = h.field('contrast');
      await gesture.up();
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(question, findsOneWidget);
      expect(h.field('contrast'), shown);
      await yes(tester);
      expect(h.sent(), ['VCN:0$shown']);
    });

    testWidgets('a double click or a held key on the answer sends no more', (
      tester,
    ) async {
      await open(tester);
      askAlways();
      await click(tester, plus);
      await tester.pumpAndSettle();
      await settled(tester);
      await tester.tap(
        find.descendant(of: question, matching: find.text('Set')),
        kind: PointerDeviceKind.mouse,
      );
      // The question is gone, the interval of a double click is not over.
      for (var i = 0; i < 15; i++) {
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(question, findsNothing);
      expect(clickGuardActive, isTrue);
      await click(tester, plus);
      final gesture = await down(tester, at(tester, 32));
      await gesture.moveTo(at(tester, 45));
      await gesture.up();
      await h.read(tester);
      expect(h.sent(), ['VCN:041']);
      expect((h.field('contrast'), h.field('bright')), ('41', '32'));
      await tester.pump(kDoubleTapTimeout * 2);

      confirmations(ConfirmGroup.customCommands, ConfirmWhen.never);
      askAlways();
      await focusButton(tester, plus);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(question, findsOneWidget);
      await settled(tester);
      final confirm = find.descendant(of: question, matching: find.text('Set'));
      Focus.of(tester.element(confirm)).requestFocus();
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 60));
        await tester.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
      }
      await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      await h.read(tester);
      expect(question, findsNothing);
      expect(h.sent(), ['VCN:041', 'VCN:042']);
    });

    testWidgets('a yes answers for the projectors the question was about', (
      tester,
    ) async {
      h.projectors.answer('QVR', '012', ip: _ip2);
      await open(tester);
      askAlways();
      await click(tester, plus);
      await tester.pumpAndSettle();
      // A web page selects another one meanwhile.
      await h.select(tester, {'2'});
      await tester.pumpAndSettle();
      await yes(tester);
      expect(sentTo(), [(_ip1, 'VCN:041')]);
      expect(h.field('contrast'), '12');
      expect(h.words('contrast'), 'Current');
    });
  });

  group('a press that breaks off sends nothing', () {
    final ways = <String, Future<void> Function(WidgetTester)>{
      'the window loses the focus': (tester) async {
        appState(tester, AppLifecycleState.inactive);
        await tester.pump();
        appState(tester, AppLifecycleState.resumed);
      },
      'Escape': (tester) => tester.sendKeyEvent(LogicalKeyboardKey.escape),
      'another control takes the focus': (tester) async {
        tester
            .widget<TextField>(byKey('panel-value-field-sharp'))
            .focusNode!
            .requestFocus();
        await tester.pump();
      },
      'another page': (tester) async => showPage('p-2'),
      'Edit mode': (tester) => pickPanelEditRow(tester, pointer: 77),
      'the item sends with Set now': (tester) async {
        for (final id in ['contrast', 'bright']) {
          h.container
              .read(commandPanelProvider.notifier)
              .edit((p) => setItemSend(p, id, PanelSend.withSet));
        }
      },
      'the item looks different now': (tester) async {
        h.container
            .read(commandPanelProvider.notifier)
            .edit(
              (p) => setItemShow(
                setItemShow(p, 'bright', PanelShow.number),
                'contrast',
                PanelShow.slider,
              ),
            );
      },
      'the item is removed': (tester) async {
        h.container
            .read(commandPanelProvider.notifier)
            .edit((p) => removeItem(removeItem(p, 'contrast'), 'bright'));
      },
      'the panel scrolls': (tester) async {
        final position = Scrollable.of(
          tester.element(byKey('panel-item-contrast')),
        ).position;
        tester.view.physicalSize = const Size(1280, 420);
        await tester.pump();
        position.jumpTo(0);
        await tester.pump();
        await tester.sendEventToBinding(
          const PointerScrollEvent(
            position: Offset(1100, 300),
            scrollDelta: Offset(0, 40),
          ),
        );
        await tester.pump();
        expect(position.pixels, greaterThan(0));
      },
      'the card is folded': (tester) async {
        h.container
            .read(commandPanelProvider.notifier)
            .edit((p) => setCardCollapsed(p, 'c-1', true));
      },
      'the find bar opens': (tester) async {
        for (final key in ['panel-menu', 'panel-menu-search']) {
          await tester.tap(
            byKey(key),
            pointer: 77,
            kind: PointerDeviceKind.touch,
          );
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 500));
        }
        expect(byKey('panel-find-field'), findsOneWidget);
      },
      'nothing is selected': (tester) => h.select(tester, {}),
      'another projector is selected': (tester) => h.select(tester, {'2'}),
      'one more is selected': (tester) => h.select(tester, {'1', '2'}),
      'the projector gets another address': (tester) async {
        h.container
            .read(workspaceProvider.notifier)
            .updateNode('1', _ip3, 1024, '', '');
      },
    };
    // Every way a press can end, for a held button, a held key and the thumb.
    for (final press in [_Press.button, _Press.fieldKey, _Press.thumb]) {
      for (final MapEntry(key: what, value: act) in ways.entries) {
        testWidgets('${press.name}: $what', (tester) async {
          await open(tester);
          final changes = panelChanges();
          final release = await begin(tester, press);
          await act(tester);
          final edited = changes();
          await tester.pump();
          await tester.pump(const Duration(seconds: 1));
          await release();
          await tester.pumpAndSettle();
          await h.read(tester);
          expect(sentTo(), isEmpty);
          expect(changes(), edited);
          expect(tester.takeException(), isNull);

          // The projector's number is back, and the next press works.
          appState(tester, AppLifecycleState.resumed);
          tester.view.physicalSize = const Size(1280, 1400);
          if (what case 'another page') showPage('p-1');
          if (what case 'Edit mode') await h.endEdit(tester);
          await h.select(tester, {'1'});
          await h.read(tester);
          if (what
              case 'the card is folded' ||
                  'the find bar opens' ||
                  'the item is removed' ||
                  'the item sends with Set now' ||
                  'the item looks different now' ||
                  'the projector gets another address') {
            return;
          }
          expect(h.field(itemOf(press)), earlier(press));
          expect(h.words(itemOf(press)), 'Current');
          final next = await begin(tester, press);
          await next();
          await h.read(tester);
          expect(h.sent(), hasLength(1));
        });
      }
    }

    for (final press in [_Press.buttonKey, _Press.thumbKey, _Press.finger]) {
      for (final what in [
        'the window loses the focus',
        'Escape',
        'another control takes the focus',
        'another projector is selected',
      ]) {
        testWidgets('${press.name}: $what', (tester) async {
          await open(tester);
          final release = await begin(tester, press);
          await ways[what]!(tester);
          await tester.pump(const Duration(seconds: 1));
          await release();
          await h.read(tester);
          expect(sentTo(), isEmpty);
          appState(tester, AppLifecycleState.resumed);
          await h.select(tester, {'1'});
          await h.read(tester);
          expect(h.field(itemOf(press)), earlier(press));
        });
      }
    }

    testWidgets('a key that is down still does not go on', (tester) async {
      await open(tester);
      for (final press in [_Press.fieldKey, _Press.buttonKey]) {
        final release = await begin(tester, press);
        final key = HardwareKeyboard.instance.logicalKeysPressed.single;
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        for (var i = 0; i < 4; i++) {
          await tester.sendKeyRepeatEvent(key);
          await tester.pump();
        }
        expect(h.field('contrast'), '40');
        await release();
        await h.read(tester);
      }
      expect(h.sent(), isEmpty);
    });

    testWidgets('the General tab lies over the panel', (tester) async {
      await open(tester);
      for (final press in [_Press.button, _Press.fieldKey, _Press.thumb]) {
        final release = await begin(tester, press);
        await tester.tap(
          find.text('General'),
          pointer: 77,
          kind: PointerDeviceKind.touch,
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await release();
        await tester.pumpAndSettle();
        await h.tap(tester, find.text('Panel'));
        await h.read(tester);
        expect(h.field(itemOf(press)), earlier(press));
      }
      expect(h.sent(), isEmpty);
    });

    testWidgets('the pointer is cancelled', (tester) async {
      await open(tester);
      for (final where in [tester.getCenter(plus), at(tester, 32)]) {
        for (final kind in [PointerDeviceKind.mouse, PointerDeviceKind.touch]) {
          final gesture = await down(tester, where, kind: kind);
          if (where != tester.getCenter(plus)) {
            await gesture.moveBy(const Offset(20, 0));
            await gesture.moveBy(const Offset(20, 0));
            await tester.pump();
          }
          await gesture.cancel();
          await h.read(tester);
        }
      }
      expect((h.field('contrast'), h.field('bright')), ('40', '32'));
      expect(h.sent(), isEmpty);
    });

    testWidgets('a dialog opens over a held button and a held thumb', (
      tester,
    ) async {
      await open(tester);
      for (final press in [_Press.button, _Press.thumb, _Press.fieldKey]) {
        final release = await begin(tester, press);
        unawaited(
          showDialog<void>(
            context: tester.element(slider),
            builder: (_) => const Dialog(child: Text('Other')),
          ),
        );
        await tester.pumpAndSettle();
        expect(h.field(itemOf(press)), earlier(press));
        await release();
        await tester.pumpAndSettle();
        Navigator.of(tester.element(slider)).pop();
        await tester.pumpAndSettle();
        await h.read(tester);
      }
      expect(h.sent(), isEmpty);
    });

    testWidgets('a press on + while another field is in use is a press', (
      tester,
    ) async {
      await open(tester);
      await h.type(tester, 'sharp', '12');
      await click(tester, plus);
      await h.read(tester);
      expect(h.sent(), ['VCN:041']);
      await h.type(tester, 'contrast', '50');
      final gesture = await down(tester, at(tester, 32));
      await gesture.moveTo(at(tester, 45));
      await tester.pump();
      await gesture.up();
      await h.read(tester);
      expect(h.sent(), ['VCN:041', 'VBR:045']);
      expect(h.field('contrast'), '41');
    });

    testWidgets('a finger on a button goes on to scroll', (tester) async {
      await open(tester);
      final gesture = await down(
        tester,
        tester.getCenter(plus),
        kind: PointerDeviceKind.touch,
      );
      expect(h.field('contrast'), '41');
      await gesture.moveBy(const Offset(0, 25));
      await tester.pump();
      expect(h.field('contrast'), '40');
      await gesture.up();
      await h.read(tester);
      expect(h.sent(), isEmpty);
    });

    testWidgets('a finger that rests on the thumb is not for the next '
        'projector', (tester) async {
      await open(tester);
      final gesture = await down(
        tester,
        at(tester, 32),
        kind: PointerDeviceKind.touch,
      );
      // The same number, so the thumb of the next one is under the finger.
      await h.select(tester, {'2'});
      await h.read(tester);
      await gesture.moveBy(const Offset(20, 0));
      await gesture.moveBy(const Offset(20, 0));
      await gesture.up();
      await h.read(tester);
      expect(h.field('bright'), '32');
      expect(sentTo(), isEmpty);
    });

    testWidgets('several change to other several under a button, a key and the '
        'thumb', (tester) async {
      await open(tester, select: {'1', '2'});
      Future<void> number() async {
        await click(tester, plus);
        await tester.tapAt(at(tester, 40), kind: PointerDeviceKind.mouse);
        await h.read(tester);
        expect((h.field('contrast'), h.field('bright')), ('32', '20'));
      }

      final presses = <Future<Future<void> Function()> Function()>[
        () => begin(tester, _Press.button),
        () => begin(tester, _Press.fieldKey),
        () async {
          final gesture = await down(tester, at(tester, 20));
          await gesture.moveTo(at(tester, 30));
          await tester.pump();
          return gesture.up;
        },
      ];
      var other = '3';
      for (final press in presses) {
        await number();
        final release = await press();
        await h.select(tester, {'1', other});
        await release();
        await h.read(tester);
        expect(sentTo(), isEmpty);
        expect((h.field('contrast'), h.field('bright')), ('', ''));
        other = other == '3' ? '2' : '3';
      }
    });

    for (final press in _Press.values) {
      testWidgets('the selection changes in the moment before the release: '
          '${press.name}', (tester) async {
        await open(tester);
        final release = await begin(tester, press);
        // No frame between the two.
        h.container.read(selectionProvider.notifier).set({'2'});
        await release();
        await h.read(tester);
        expect(sentTo(), isEmpty);
      });
    }

    testWidgets('the selection changes in the moment before Enter', (
      tester,
    ) async {
      await open(tester);
      await h.type(tester, 'contrast', '50');
      h.container.read(selectionProvider.notifier).set({'2'});
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await h.read(tester);
      expect(sentTo(), isEmpty);
    });

    testWidgets('a finger that rests on the thumb is not for other several', (
      tester,
    ) async {
      await open(tester, select: {'1', '2'});
      await tester.tapAt(at(tester, 40), kind: PointerDeviceKind.mouse);
      await h.read(tester);
      expect(h.field('bright'), '20');
      final gesture = await down(
        tester,
        at(tester, 20),
        kind: PointerDeviceKind.touch,
      );
      await h.select(tester, {'1', '3'});
      await focusSlider(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await h.read(tester);
      expect(h.field('bright'), '20');
      await gesture.moveBy(const Offset(20, 0));
      await gesture.moveBy(const Offset(20, 0));
      await gesture.up();
      await h.read(tester);
      expect(h.field('bright'), '20');
      expect(sentTo(), isEmpty);
    });

    testWidgets('a mouse is let go beside the button', (tester) async {
      await open(tester);
      final gesture = await down(tester, tester.getCenter(plus));
      await gesture.moveBy(const Offset(0, 40));
      expect(h.field('contrast'), '41');
      await gesture.up();
      await h.read(tester);
      expect(h.field('contrast'), '40');
      expect(h.words('contrast'), 'Current');
      expect(h.sent(), isEmpty);
    });

    testWidgets('the Monitoring view comes over the row', (tester) async {
      h.fake.pollResults[_ip1] = (
        ProbeResult.online,
        telemetry(modelName: 'PT-RQ35K'),
      );
      await pumpApp(tester, h.fake);
      h.container = appContainer(tester);
      h.container.read(commandPanelProvider.notifier).edit((_) => _panel);
      h.container.read(workspaceProvider.notifier).setNodes([valuesNode('1')]);
      await tester.pumpAndSettle();
      Future<void> touch(String text) async {
        await tester.tap(
          find.text(text).first,
          pointer: 77,
          kind: PointerDeviceKind.touch,
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
      }

      await touch('Panel');
      h.container.read(selectionProvider.notifier).set({'1'});
      await h.read(tester);
      for (final press in [_Press.button, _Press.fieldKey, _Press.thumb]) {
        final release = await begin(tester, press);
        expect(h.field(itemOf(press)), isNot(earlier(press)));
        await touch('Monitoring');
        await release();
        await touch('Controls');
        await h.read(tester);
        expect(h.field(itemOf(press)), earlier(press));
      }
      expect(h.sent(), isEmpty);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(minutes: 1));
    });
  });

  testWidgets('another pointer on the same button does not end the press', (
    tester,
  ) async {
    await open(tester);
    final first = await down(
      tester,
      tester.getCenter(plus),
      kind: PointerDeviceKind.touch,
    );
    final second = await tester.createGesture(
      pointer: 77,
      kind: PointerDeviceKind.touch,
    );
    await second.down(tester.getCenter(plus));
    await tester.pump();
    await second.up();
    await tester.pump();
    expect(h.sent(), isEmpty);
    expect(h.field('contrast'), '41');
    await second.down(tester.getCenter(plus));
    await second.cancel();
    await tester.pump();
    expect(h.field('contrast'), '41');
    await first.up();
    await h.read(tester);
    expect(h.sent(), ['VCN:041']);
  });

  testWidgets('a button whose release never came works again', (tester) async {
    await open(tester);
    final lost = await down(tester, tester.getCenter(plus));
    appState(tester, AppLifecycleState.inactive);
    appState(tester, AppLifecycleState.resumed);
    await tester.pump();
    expect(h.field('contrast'), '40');
    final next = await tester.startGesture(
      tester.getCenter(plus),
      pointer: 77,
      kind: PointerDeviceKind.touch,
    );
    // The release that comes late is not the one of this press.
    await lost.up();
    await tester.pump();
    expect(h.sent(), isEmpty);
    expect(h.field('contrast'), '41');
    await next.up();
    await h.read(tester);
    expect(h.sent(), ['VCN:041']);
  });

  testWidgets('a button that lost the window under a pointer takes keys and a '
      'screen reader, and its late release is no press', (tester) async {
    await open(tester);
    final semantics = tester.ensureSemantics();
    final lost = await down(tester, tester.getCenter(plus));
    appState(tester, AppLifecycleState.inactive);
    appState(tester, AppLifecycleState.resumed);
    await focusButton(tester, plus);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await h.read(tester);
    expect(h.sent(), ['VCN:041']);
    tester.semantics.performAction(
      find.semantics.byLabel(RegExp('Contrast: Increase')),
      SemanticsAction.tap,
    );
    await h.read(tester);
    expect(h.sent(), ['VCN:041', 'VCN:042']);
    await lost.up();
    await h.read(tester);
    expect(h.sent(), hasLength(2));
    semantics.dispose();
  });

  group('typing', () {
    testWidgets('ends a held button, whose release sends nothing', (
      tester,
    ) async {
      await open(tester);
      await focusField(tester);
      final gesture = await down(tester, tester.getCenter(plus));
      await tester.enterText(field, '5');
      await tester.pump(StepButton.holdDelay);
      await tester.pump(StepButton.repeatInterval);
      expect(h.field('contrast'), '5');
      await gesture.up();
      await h.read(tester);
      expect(h.sent(), isEmpty);
      expect(h.field('contrast'), '5');
      expect(h.words('contrast'), 'Not sent, now 40');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await h.read(tester);
      expect(h.sent(), ['VCN:005']);
    });

    testWidgets('ends a held key the same way', (tester) async {
      await open(tester);
      await focusField(tester);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowUp);
      await tester.enterText(field, '7');
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.arrowUp);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowUp);
      await h.read(tester);
      expect(h.sent(), isEmpty);
      expect(h.field('contrast'), '7');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await h.read(tester);
      expect(h.sent(), ['VCN:007']);
    });
  });

  group('without a number in the field a press only brings it back', () {
    for (final several in [false, true]) {
      final who = several ? 'several' : 'one';
      final select = several ? {'1', '2'} : {'1'};
      final numbers = several ? ('32', '20') : ('40', '32');

      Future<void> start(WidgetTester tester) async {
        await open(tester, select: select);
        if (!several) return;
        await click(tester, plus);
        await tester.tapAt(at(tester, 40), kind: PointerDeviceKind.mouse);
        await h.read(tester);
      }

      for (final kind in [PointerDeviceKind.mouse, PointerDeviceKind.touch]) {
        testWidgets('a ${kind.name} press on the line, $who', (tester) async {
          await start(tester);
          for (var i = 0; i < 2; i++) {
            await h.type(tester, 'bright', '');
            expect(thumb, findsNothing);
            await tester.tapAt(at(tester, 50), kind: kind);
            // Again, before the frame that shows the number.
            if (i > 0) await tester.tapAt(at(tester, 50), kind: kind);
            await h.read(tester);
            expect(h.field('bright'), numbers.$2);
            expect(h.words('bright'), several ? 'Not sent' : 'Current');
          }
          expect(sentTo(), isEmpty);
        });
      }

      testWidgets('-, + and an arrow key, $who', (tester) async {
        await start(tester);
        for (final button in [plus, minus]) {
          await h.type(tester, 'contrast', '');
          await click(tester, button);
          await h.read(tester);
          expect(h.field('contrast'), numbers.$1);
          expect(h.words('contrast'), several ? 'Not sent' : 'Current');
        }
        await h.type(tester, 'contrast', '');
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
        await h.read(tester);
        expect(h.field('contrast'), numbers.$1);
        expect(sentTo(), isEmpty);
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
        await h.read(tester);
        expect(sentTo(), hasLength(select.length));
      });
    }

    testWidgets('also with an unfinished number', (tester) async {
      h.projectors.answer('QBL', '005');
      await h.open(
        tester,
        nodes: [valuesNode('1', model: 'PT-FRQ60')],
        panel: const CommandPanel(
          page: 'p-1',
          pages: [
            PanelPage(
              id: 'p-1',
              name: 'Show',
              cards: [
                PanelCard(
                  id: 'c-1',
                  title: 'Audio',
                  icon: 'audio',
                  items: [
                    PanelItem(
                      id: 'bright',
                      entry: 'balance',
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
      expect(h.field('bright'), '5');
      await h.type(tester, 'bright', '-');
      expect(h.field('bright'), '-');
      await tester.tapAt(at(tester, 10), kind: PointerDeviceKind.mouse);
      await h.read(tester);
      expect(h.field('bright'), '5');
      expect(h.sent(), isEmpty);
    });

    testWidgets('and two clicks on the empty line before a frame show one', (
      tester,
    ) async {
      await open(tester, select: {'1', '2'});
      await tester.tapAt(at(tester, 50), kind: PointerDeviceKind.mouse);
      await tester.tapAt(at(tester, 50), kind: PointerDeviceKind.mouse);
      await h.read(tester);
      expect(h.field('bright'), '20');
      expect(sentTo(), isEmpty);
    });
  });

  group('while the first answer after a selection is awaited', () {
    /// Both sliders and buttons, before the first query goes out.
    Future<void> wait(WidgetTester tester) =>
        h.open(tester, panel: _panel, read: false);

    testWidgets('a press does nothing, shows no number, and the buttons look '
        'as ever', (tester) async {
      await wait(tester);
      expect((h.isOn(plus), h.isOn(minus)), (true, true));
      await click(tester, plus);
      await click(tester, minus);
      await focusField(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await focusButton(tester, plus);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await focusSlider(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      for (final kind in [PointerDeviceKind.mouse, PointerDeviceKind.touch]) {
        await tester.tapAt(at(tester, 20), kind: kind);
      }
      await tester.pump();
      expect((h.field('contrast'), h.field('bright')), ('', ''));
      expect((h.words('contrast'), h.words('bright')), ('', ''));
      expect(h.isOn(plus), isTrue);
      await h.read(tester);
      expect((h.field('contrast'), h.field('bright')), ('40', '32'));
      expect(h.sent(), isEmpty);
    });

    for (final readable in [true, false]) {
      testWidgets('nor when the answer comes under it: '
          '${readable ? 'the number' : 'not readable'}', (tester) async {
        final shown = readable ? ('40', '32') : ('', '');
        if (!readable) {
          h.projectors
            ..answer('QVR', 'ER401')
            ..answer('QVB', 'ER401');
        }
        await wait(tester);

        /// Presses, lets the answer come, and lets go.
        Future<void> through(
          Future<Future<void> Function()> Function() press,
        ) async {
          await h.select(tester, {'2'});
          // Until nothing is remembered of the first one.
          await tester.pump(PanelReaderNotifier.keepFor);
          await tester.pump(const Duration(seconds: 1));
          await h.select(tester, {'1'});
          expect((h.field('contrast'), h.field('bright')), ('', ''));
          final release = await press();
          expect((h.field('contrast'), h.field('bright')), ('', ''));
          await h.read(tester);
          expect((h.field('contrast'), h.field('bright')), shown);
          await tester.pump(const Duration(seconds: 1));
          await release();
          await h.read(tester);
          expect((h.field('contrast'), h.field('bright')), shown);
          expect(h.sent(), isEmpty);
        }

        await through(() => begin(tester, _Press.button));
        for (final press in [
          _Press.fieldKey,
          _Press.buttonKey,
          _Press.thumbKey,
        ]) {
          await through(() async {
            final release = await begin(tester, press);
            final key = HardwareKeyboard.instance.logicalKeysPressed.single;
            return () async {
              await tester.sendKeyRepeatEvent(key);
              await release();
            };
          });
        }
        for (final kind in [PointerDeviceKind.mouse, PointerDeviceKind.touch]) {
          await through(() async {
            final gesture = await down(tester, at(tester, 32), kind: kind);
            return gesture.up;
          });
          await through(() async {
            final gesture = await down(tester, at(tester, 32), kind: kind);
            return () async {
              await gesture.moveBy(const Offset(20, 0));
              await gesture.moveBy(const Offset(20, 0));
              await gesture.up();
            };
          });
        }
        // Pressed anew it counts.
        await click(tester, plus);
        await h.read(tester);
        expect(h.field('contrast'), readable ? '41' : '32');
      });
    }

    testWidgets('a typed number is sent by Enter', (tester) async {
      await wait(tester);
      final answer = h.fake.holdCommands[_ip1] = Completer<void>();
      await h.type(tester, 'contrast', '55');
      expect(h.words('contrast'), 'Not sent');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(h.sent(), ['VCN:055']);
      expect(h.field('contrast'), '55');
      h.fake.holdCommands.clear();
      answer.complete();
      await h.read(tester);
      expect(h.field('contrast'), '55');
      expect(h.words('contrast'), 'Current');
    });

    testWidgets('typed text stays when the answer comes', (tester) async {
      await wait(tester);
      await h.type(tester, 'contrast', '55');
      await h.read(tester);
      expect(h.field('contrast'), '55');
      expect(h.words('contrast'), 'Not sent, now 40');
      expect(h.sent(), isEmpty);
    });

    testWidgets('it ends when something else keeps the projector busy', (
      tester,
    ) async {
      await wait(tester);
      final workspace = h.container.read(workspaceProvider.notifier)
        ..claimNodeForExternalPoll('1');
      await tester.pump(const Duration(milliseconds: 4900));
      await click(tester, plus);
      expect(h.field('contrast'), '');
      await tester.pump(const Duration(milliseconds: 200));
      expect(h.words('contrast'), 'Not readable now');
      await click(tester, plus);
      await tester.pump();
      expect(h.field('contrast'), '32');
      workspace.releaseNodeFromExternalPoll('1');
      await h.read(tester);
      expect(h.field('contrast'), '40');
      expect(h.words('contrast'), 'Current');
      expect(h.sent(), isEmpty);
    });

    testWidgets('it ends with a request without an answer', (tester) async {
      h.projectors.answer('QPM', null);
      await wait(tester);
      await h.read(tester);
      expect(h.words('contrast'), 'Not readable now');
      await click(tester, plus);
      await tester.pump();
      expect(h.field('contrast'), '32');
      await click(tester, plus);
      await h.read(tester);
      expect(h.sent(), ['VCN:033']);
    });

    testWidgets('it ends when the projector goes offline', (tester) async {
      await wait(tester);
      await offline();
      await tester.pump();
      expect(h.words('contrast'), 'Not readable now');
      await click(tester, plus);
      await tester.pump();
      expect(h.field('contrast'), '32');
      expect(h.words('contrast'), 'Not sent');
    });
  });

  group('a number that was only shown', () {
    setUp(() => h.projectors.answer('QVR', 'ER401'));

    testWidgets('gives way to the projector\'s, whenever that comes', (
      tester,
    ) async {
      await open(tester);
      await click(tester, plus);
      await h.read(tester);
      expect(h.field('contrast'), '32');
      await h.changed(tester, {'QVR': '012'});
      await h.read(tester);
      expect(h.field('contrast'), '12');
      expect(h.words('contrast'), 'Current');
      await click(tester, plus);
      await h.read(tester);
      expect(h.sent(), ['VCN:013']);
    });

    testWidgets('does so too after a question that was cancelled', (
      tester,
    ) async {
      await open(tester);
      askAlways();
      await click(tester, plus);
      await h.read(tester);
      await click(tester, plus);
      await tester.pumpAndSettle();
      await h.changed(tester, {'QVR': '012'});
      await h.read(tester);
      expect(h.field('contrast'), '33');
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.text('Cancel'), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(h.field('contrast'), '12');
      expect(h.words('contrast'), 'Current');
      expect(h.sent(), isEmpty);
    });

    testWidgets('stays under a press, and once it is sent', (tester) async {
      await open(tester);
      await click(tester, plus);
      await h.read(tester);
      final gesture = await down(tester, tester.getCenter(plus));
      await h.changed(tester, {'QVR': '012'});
      final last = h.field('contrast');
      expect(int.parse(last), greaterThan(32));
      h.fake.commandSucceeds[_ip1] = false;
      await gesture.up();
      await h.read(tester);
      expect(h.sent(), ['VCN:0$last']);
      expect(h.field('contrast'), last);
      expect(h.words('contrast'), 'Not sent, now 12');
    });

    testWidgets('sent as it is, it stays', (tester) async {
      await open(tester);
      await click(tester, plus);
      await h.read(tester);
      h.fake.commandSucceeds[_ip1] = false;
      await focusField(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await h.read(tester);
      await h.changed(tester, {'QVR': '012'});
      await h.read(tester);
      expect(h.sent(), ['VCN:032']);
      expect(h.field('contrast'), '32');
      expect(h.words('contrast'), 'Not sent, now 12');
    });
  });

  group('a number on its way', () {
    for (final several in [false, true]) {
      testWidgets('shows again when its selection is back, '
          '${several ? 'several' : 'one'}', (tester) async {
        final select = several ? {'1', '2'} : {'1'};
        await open(tester, select: select);
        if (several) {
          await click(tester, plus);
          await h.read(tester);
        }
        final from = several ? 32 : 40;
        final answers = [
          for (final ip in [_ip1, _ip2])
            h.fake.holdCommands[ip] = Completer<void>(),
        ];
        await click(tester, plus);
        await click(tester, plus);
        await h.select(tester, {'3'});
        await h.read(tester);
        await h.select(tester, select);
        await h.read(tester);
        expect(h.field('contrast'), '${from + 2}');
        expect(h.words('contrast'), '');
        await click(tester, plus);
        h.fake.holdCommands.clear();
        for (final answer in answers) {
          answer.complete();
        }
        await h.read(tester);
        expect(h.sent().toSet(), {'VCN:0${from + 1}', 'VCN:0${from + 3}'});
        expect(h.field('contrast'), '${from + 3}');
      });
    }

    /// Another item of the same command at the end of the card.
    CommandPanel withTwin() {
      final page = _panel.pages.first;
      const twin = PanelItem(
        id: 'twin',
        entry: 'contrast',
        send: PanelSend.atOnce,
        osc: 'twin',
      );
      return _panel.copyWith(
        pages: [
          page.copyWith(
            cards: [
              page.cards.single.copyWith(
                items: [...page.cards.single.items, twin],
              ),
            ],
          ),
        ],
      );
    }

    testWidgets('with several selected says that it was not sent when another '
        'item took its place', (tester) async {
      await open(tester, select: {'1', '2'}, panel: withTwin());
      final twin = byKey('panel-value-minus-twin');
      await click(tester, twin);
      await click(tester, plus);
      await h.read(tester);
      final answers = [
        for (final ip in [_ip1, _ip2])
          h.fake.holdCommands[ip] = Completer<void>(),
      ];
      await click(tester, plus);
      await click(tester, plus);
      await click(tester, twin);
      h.fake.holdCommands.clear();
      for (final answer in answers) {
        answer.complete();
      }
      await h.read(tester);
      final twins = int.parse(h.field('twin'));
      expect(h.sent(), ['VCN:033', 'VCN:0$twins']);
      expect((h.field('contrast'), h.words('contrast')), ('34', 'Not sent'));
      expect(h.words('twin'), '');
      // Enter sends it now.
      await focusField(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await h.read(tester);
      expect(h.sent().last, 'VCN:034');
      expect((h.field('contrast'), h.words('contrast')), ('34', ''));
    });

    testWidgets('that failed behind a question is not sent after Cancel', (
      tester,
    ) async {
      await open(tester, select: {'1', '2'});
      await click(tester, plus);
      await h.read(tester);
      final answers = [
        for (final ip in [_ip1, _ip2])
          h.fake.holdCommands[ip] = Completer<void>(),
      ];
      h.fake.commandSucceeds.addAll({_ip1: false, _ip2: false});
      await click(tester, plus);
      askAlways();
      await click(tester, plus);
      await tester.pumpAndSettle();
      expect(question, findsOneWidget);
      h.fake.holdCommands.clear();
      for (final answer in answers) {
        answer.complete();
      }
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.text('Cancel'), kind: PointerDeviceKind.mouse);
      await h.read(tester);
      expect((h.field('contrast'), h.words('contrast')), ('33', 'Not sent'));
    });

    testWidgets('waits behind the one of another item of the same command, '
        'and the last press counts for both', (tester) async {
      await open(tester, panel: withTwin());
      final answer = h.fake.holdCommands[_ip1] = Completer<void>();
      await click(tester, plus);
      await click(tester, plus);
      await click(tester, byKey('panel-value-minus-twin'));
      expect(h.sent(), ['VCN:041']);
      h.fake.holdCommands.clear();
      answer.complete();
      await h.read(tester);
      expect(h.sent(), ['VCN:041', 'VCN:039']);
      expect((h.field('twin'), h.words('twin')), ('39', 'Current'));
      // The replaced one says that it did not go.
      expect(h.field('contrast'), '42');
      expect(h.words('contrast'), 'Not sent, now 39');
    });
  });

  group('a send that reaches no projector', () {
    for (final several in [false, true]) {
      for (final (name, spoil) in <(String, Future<void> Function())>[
        (
          'fails',
          () async => h.fake.commandSucceeds.addAll({_ip1: false, _ip2: false}),
        ),
        ('is skipped', offline),
      ]) {
        testWidgets('$name: the number stays as not sent, and the next press '
            'counts from it, ${several ? 'several' : 'one'}', (tester) async {
          // One that went offline has no number to count from either.
          final shows = several || name == 'is skipped';
          final from = shows ? 32 : 40;
          await open(tester, select: several ? {'1', '2'} : {'1'});
          await spoil();
          await tester.pump();
          if (shows) {
            await click(tester, plus);
            await h.read(tester);
            expect(h.field('contrast'), '32');
          }
          await click(tester, plus);
          await h.read(tester);
          expect(h.field('contrast'), '${from + 1}');
          expect(h.words('contrast'), startsWith('Not sent'));
          await click(tester, plus);
          await tester.pump();
          expect(h.field('contrast'), '${from + 2}');
          await h.read(tester);
        });
      }
    }

    testWidgets('the second time is not sent, and Enter sends it again', (
      tester,
    ) async {
      await open(tester, select: {'1', '2'});
      await click(tester, plus);
      await click(tester, plus);
      await h.read(tester);
      expect((h.field('contrast'), h.words('contrast')), ('33', ''));
      h.fake.commandSucceeds.addAll({_ip1: false, _ip2: false});
      await focusField(tester);
      // The text has to change to count as typed.
      await tester.enterText(field, '3');
      await tester.enterText(field, '33');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await h.read(tester);
      expect((h.field('contrast'), h.words('contrast')), ('33', 'Not sent'));
      h.fake.commandSucceeds.clear();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await h.read(tester);
      expect(h.sent(), ['VCN:033', 'VCN:033', 'VCN:033']);
      expect(h.words('contrast'), '');
    });

    testWidgets('throws: the row still works', (tester) async {
      await open(tester);
      final errors = <Object>[];
      await runZonedGuarded(() {
        // An error does not cross into another zone: made in here.
        h.fake.holdCommands[_ip1] = Completer<void>();
        return click(tester, plus);
      }, (error, _) => errors.add(error));
      final answer = h.fake.holdCommands[_ip1]!;
      await click(tester, plus);
      h.fake.holdCommands.clear();
      answer.completeError(StateError('Protocol worker exited'));
      await h.read(tester);
      expect(errors, [isStateError]);
      // The one that waited went out behind it.
      expect(h.sent(), ['VCN:041', 'VCN:042']);
      expect(h.field('contrast'), '42');
      await click(tester, plus);
      await h.read(tester);
      expect(h.sent().last, 'VCN:043');
    });
  });

  testWidgets('a number that a projector in standby took cannot be read back, '
      'and is not sent again', (tester) async {
    final standby = valuesNode('1').copyWith(powerStatus: PowerStatus.standby);
    await h.open(tester, panel: _panel, nodes: [standby], select: {});
    h.container.read(workspaceProvider.notifier).setNodes([standby]);
    await h.select(tester, {'1'});
    await click(tester, plus);
    await click(tester, plus);
    await h.read(tester);
    expect(h.sent(), ['VCN:033']);
    expect(h.field('contrast'), '33');
    expect(h.words('contrast'), 'Sent, not readable now');
    await focusField(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await h.read(tester);
    expect(h.sent(), hasLength(1));
    // The same with Set.
    await h.pick(tester, 'mode', 'Standard');
    await click(tester, h.dropdownSet('mode'));
    await h.read(tester);
    expect(h.sent(), ['VCN:033', 'VPM:STD']);
    expect(h.words('mode'), 'Sent, not readable now');
  });

  testWidgets('a number that was not sent goes with the address of its '
      'projector', (tester) async {
    await open(tester);
    h.fake.commandSucceeds[_ip1] = false;
    await click(tester, plus);
    await h.read(tester);
    expect(h.words('contrast'), 'Not sent, now 40');
    h.projectors
      ..answer('QVR', '010', ip: _ip3)
      ..commandSucceeds.clear()
      ..reachable[_ip3] = true;
    h.container
        .read(workspaceProvider.notifier)
        .updateNode('1', _ip3, 1024, '', '');
    await tester.pump();
    expect(h.field('contrast'), isNot('41'));
    await click(tester, plus);
    // Found, then polled.
    await h.changed(tester, {});
    await h.changed(tester, {});
    await h.read(tester);
    expect(sentTo().where((s) => s.$1 == _ip3), isEmpty);
    expect((h.field('contrast'), h.words('contrast')), ('10', 'Current'));
    await click(tester, plus);
    await h.read(tester);
    expect(sentTo().last, (_ip3, 'VCN:011'));
  });

  testWidgets('an answer does not replace the number under a press', (
    tester,
  ) async {
    await open(tester);
    for (final press in [_Press.button, _Press.thumb]) {
      final release = await begin(tester, press);
      final shown = h.field(itemOf(press));
      await h.changed(tester, {'QVR': '010', 'QVB': '010'});
      if (press == _Press.thumb) expect(h.field('bright'), shown);
      final last = h.field(itemOf(press));
      expect(int.parse(last), greaterThan(39));
      await release();
      await tester.pump();
      expect(h.sent().last, endsWith(last));
      await h.changed(tester, {'QVR': '040', 'QVB': '032'});
      await h.read(tester);
    }
  });

  group('nothing is sent', () {
    Future<void> pressAll(WidgetTester tester) async {
      for (final finder in [plus, minus]) {
        await tester.tap(
          finder,
          kind: PointerDeviceKind.mouse,
          warnIfMissed: false,
        );
      }
      await tester.tapAt(at(tester, 32), kind: PointerDeviceKind.mouse);
      final gesture = await down(tester, at(tester, 32));
      await gesture.moveTo(at(tester, 50));
      await gesture.up();
      await tester.pumpAndSettle();
    }

    testWidgets('without a selection', (tester) async {
      await open(tester, select: const {});
      askAlways();
      await pressAll(tester);
      await pressAll(tester);
      await h.type(tester, 'contrast', '50');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(question, findsNothing);
      expect(h.fake.sentCommands, isEmpty);
      expect(h.field('contrast'), '');
      expect(h.item('contrast').value, 32);
    });

    testWidgets('in Edit mode, which shows the panel\'s number', (
      tester,
    ) async {
      await open(tester);
      await h.edit(tester);
      expect((h.field('contrast'), h.field('bright')), ('32', '20'));
      expect(h.words('contrast'), '');
      await pressAll(tester);
      await h.tapInert(tester, field);
      expect((h.field('contrast'), h.field('bright')), ('32', '20'));
      expect(h.fake.sentCommands, isEmpty);
    });

    testWidgets('when no selected projector has the command', (tester) async {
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
                  title: 'Picture',
                  icon: 'image',
                  items: [
                    PanelItem(
                      id: 'volume',
                      entry: 'volume',
                      value: 5,
                      send: PanelSend.atOnce,
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
      );
      final plus = byKey('panel-value-plus-volume');
      expect(h.isOn(plus), isFalse);
      await tester.tap(
        plus,
        kind: PointerDeviceKind.mouse,
        warnIfMissed: false,
      );
      await h.read(tester);
      expect(h.fake.sentCommands, isEmpty);
    });
  });

  group('the row', () {
    testWidgets('has the sizes of the board and the height it has with Set', (
      tester,
    ) async {
      await open(tester);
      final m = tester.getRect(minus);
      final f = tester.getRect(field);
      final p = tester.getRect(plus);
      expect((m.width, p.width, m.height, p.height), (36, 36, 36, 36));
      expect((f.left - m.right, p.left - f.right), (6, 6));
      expect(p.right - m.left, 293);
      expect(f.width, 209);
      final s = tester.getRect(slider);
      final sf = tester.getRect(byKey('panel-value-field-bright'));
      expect((s.width - 12, sf.width, sf.left - s.right), (193, 80, 8));
      expect((s.left, sf.right), (m.left, p.right));
      expect(byKey('panel-value-set-contrast'), findsNothing);
      expect(byKey('panel-value-set-bright'), findsNothing);
      final heights = {
        for (final id in ['contrast', 'bright', 'sharp'])
          tester.getSize(byKey('panel-item-$id')).height,
      };
      expect(heights, hasLength(1));
    });

    testWidgets('does not move while a number is pressed, sent and answered', (
      tester,
    ) async {
      await open(tester);
      List<Rect> places() => [
        for (final f in [minus, field, plus, slider, byKey('panel-item-sharp')])
          tester.getRect(f),
      ];
      final before = places();
      h.fake.holdCommands[_ip1] = Completer<void>();
      final gesture = await down(tester, tester.getCenter(plus));
      expect(places(), before);
      await gesture.up();
      await tester.pump();
      expect(places(), before);
      h.fake.holdCommands.remove(_ip1)!.complete();
      await h.read(tester);
      expect(places(), before);
    });

    testWidgets('has the sizes of the board in Edit mode', (tester) async {
      await open(tester);
      await h.edit(tester);
      expect(tester.getSize(field).width, 173);
      expect(tester.getSize(slider).width - 12, 133);
    });

    for (final scale in [1.0, 1.5, 2.0]) {
      testWidgets('fits a window of 800 x 600 with text $scale', (
        tester,
      ) async {
        await open(tester);
        tester.view.physicalSize = const Size(800, 600);
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await tester.pumpAndSettle();
        await h.edit(tester);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });
    }
  });
}
