import 'dart:async';
import 'dart:convert';

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/command_panel.dart';
import 'package:projector_grid/features/workspace/domain/command_panel_edit.dart';
import 'package:projector_grid/features/workspace/domain/confirmation_policy.dart';
import 'package:projector_grid/features/workspace/presentation/providers/app_settings_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/command_panel_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/web_server_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/confirm_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/step_buttons.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/control_bar/control_bar_parts.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/custom_tooltip.dart';

import '../helpers/app_fonts.dart';
import '../helpers/panel_edit_harness.dart';
import '../helpers/test_config_dir.dart';

const _panel = CommandPanel(
  page: 'p-1',
  pages: [
    PanelPage(
      id: 'p-1',
      name: 'Show',
      cards: [
        PanelCard(
          id: 'c-1',
          title: 'Levels',
          icon: 'tune',
          items: [
            PanelItem(id: 'c', entry: 'picture-mode', osc: 'picture-mode'),
            PanelItem(id: 'v', entry: 'contrast', osc: 'contrast'),
            PanelItem(id: 'h', entry: 'hlg-system-gamma', osc: 'hlg'),
            PanelItem(id: 'b', entry: 'balance', osc: 'balance'),
            PanelItem(id: 's', entry: 'periphery-focus', osc: 'periphery'),
            PanelItem(id: 'u', entry: 'volume-step', osc: 'volume-step'),
          ],
        ),
      ],
    ),
  ],
);

CommandPanel _withValue(String id, int value) => CommandPanel(
  page: _panel.page,
  pages: [
    _panel.pages.single.copyWith(
      cards: [
        _panel.pages.single.cards.single.copyWith(
          items: [
            for (final i in _panel.pages.single.cards.single.items)
              i.id == id ? i.copyWith(value: value) : i,
          ],
        ),
      ],
    ),
  ],
);

void main() {
  final configDir = useTempConfigDir();
  setUpAll(loadAppFonts);
  late PanelEditHarness h;
  setUp(() => h = PanelEditHarness(configDir));

  Future<void> open(
    WidgetTester tester, {
    CommandPanel panel = _panel,
    ThemeData? theme,
  }) => h.pump(tester, panel: panel, theme: theme, several: true);

  Finder byKey(String key) => find.byKey(ValueKey(key));
  Finder field(String id) => byKey('panel-value-field-$id');
  Finder minus(String id) => byKey('panel-value-minus-$id');
  Finder plus(String id) => byKey('panel-value-plus-$id');
  Finder set_(String id) => byKey('panel-value-set-$id');

  String text(WidgetTester tester, String id) =>
      tester.widget<TextField>(field(id)).controller!.text;
  bool enabled(WidgetTester tester, Finder button) =>
      tester.widget<CommandButton>(button).onPressed != null;
  bool focused(WidgetTester tester, String id) =>
      tester.widget<TextField>(field(id)).focusNode!.hasFocus;
  int? stored(String id) => findPanelItem(h.panel, id)!.value;

  /// Types into the field as an operator does: a click, then the keys.
  Future<void> type(WidgetTester tester, String id, String value) async {
    await h.tap(tester, field(id));
    await tester.enterText(field(id), value);
    await tester.pumpAndSettle();
  }

  /// Leaves the field with a click outside the bar.
  Future<void> leave(WidgetTester tester) async {
    await tester.tapAt(const Offset(100, 100), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
  }

  group('the Value row', () {
    testWidgets('has the board\'s sizes and Set in line with a dropdown\'s', (
      tester,
    ) async {
      await open(tester);
      final m = tester.getRect(minus('v'));
      final f = tester.getRect(field('v'));
      final p = tester.getRect(plus('v'));
      final s = tester.getRect(set_('v'));
      expect(m.size, const Size(36, 36));
      expect(p.size, const Size(36, 36));
      expect(f.height, 36);
      expect(f.left - m.right, 6);
      expect(p.left - f.right, 6);
      expect(s.left - p.right, 8);
      expect([m.top, p.top, s.top], everyElement(f.top));
      final choiceSet = tester.getRect(
        find.descendant(
          of: byKey('panel-choice-c'),
          matching: find.byType(CommandButton),
        ),
      );
      expect(
        (s.left, s.width, s.height),
        (choiceSet.left, choiceSet.width, choiceSet.height),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('without a number is empty, hinted, and Set waits', (
      tester,
    ) async {
      await open(tester);
      for (final (id, hint) in [
        ('v', '1 to 63'),
        ('h', '1.00 to 1.62'),
        ('b', '-16 to 16'),
      ]) {
        expect(text(tester, id), '', reason: id);
        expect(
          find.descendant(of: field(id), matching: find.text(hint)),
          findsOneWidget,
          reason: id,
        );
        expect(enabled(tester, set_(id)), isFalse, reason: id);
        expect(enabled(tester, minus(id)), isTrue, reason: id);
        expect(enabled(tester, plus(id)), isTrue, reason: id);
      }
    });

    testWidgets('the first -, + and Up each put in the start number', (
      tester,
    ) async {
      await open(tester);
      await h.tap(tester, plus('v'));
      expect(text(tester, 'v'), '32');
      await h.tap(tester, plus('v'));
      expect(text(tester, 'v'), '33');

      await h.tap(tester, minus('h'));
      expect(text(tester, 'h'), '1.20');
      await h.tap(tester, minus('h'));
      expect(text(tester, 'h'), '1.19');

      await h.tap(tester, field('b'));
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();
      expect(text(tester, 'b'), '0');
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(text(tester, 'b'), '-1');

      expect(stored('v'), 33);
      expect(stored('h'), 119);
      expect(stored('b'), -1);
      expect(h.sent(), isEmpty);
    });

    testWidgets('a held + starts at the start number, repeats and stops at '
        'the limit', (tester) async {
      await open(tester);
      var hold = await tester.startGesture(
        tester.getCenter(plus('v')),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      expect(text(tester, 'v'), '32');
      await tester.pump(StepButton.holdDelay);
      for (var i = 0; i < 3; i++) {
        await tester.pump(StepButton.repeatInterval);
      }
      await hold.up();
      await tester.pumpAndSettle();
      expect(text(tester, 'v'), '35');

      hold = await tester.startGesture(
        tester.getCenter(plus('v')),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump(StepButton.holdDelay);
      for (var i = 0; i < 40; i++) {
        await tester.pump(StepButton.repeatInterval);
      }
      await hold.up();
      await tester.pumpAndSettle();
      expect(text(tester, 'v'), '63');
      expect(enabled(tester, plus('v')), isFalse);
      expect(enabled(tester, minus('v')), isTrue);
      expect(h.sent(), isEmpty);
    });

    testWidgets('Set enables while typing without moving, and sends what is '
        'typed once', (tester) async {
      await open(tester);
      final before = tester.getRect(set_('v'));
      await type(tester, 'v', '40');
      expect(enabled(tester, set_('v')), isTrue);
      expect(tester.getRect(set_('v')), before);
      expect(h.sent(), isEmpty);
      expect(stored('v'), isNull);

      await h.tap(tester, set_('v'));
      expect(h.sent(), ['VCN:040']);
      expect(text(tester, 'v'), '40');
      expect(stored('v'), 40);
      expect(tester.getRect(set_('v')), before);
    });

    testWidgets('a click on the row\'s buttons does not leave the field', (
      tester,
    ) async {
      await open(tester, panel: _withValue('v', 40));
      await h.tap(tester, field('v'));
      await h.tap(tester, plus('v'));
      expect(focused(tester, 'v'), isTrue);
      expect(text(tester, 'v'), '41');
      // The stepped number is selected, so typing replaces it.
      final selection = tester
          .widget<TextField>(field('v'))
          .controller!
          .selection;
      expect((selection.start, selection.end), (0, 2));

      await h.tap(tester, set_('v'));
      expect(focused(tester, 'v'), isTrue);
      expect(h.sent(), ['VCN:041']);

      // Also a disabled Set.
      await h.tap(tester, field('h'));
      await tester.tap(set_('h'), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(focused(tester, 'h'), isTrue);

      // The buttons of another row do leave it.
      await tester.enterText(field('h'), '2');
      await h.tap(tester, plus('v'));
      expect(focused(tester, 'h'), isFalse);
      expect(text(tester, 'h'), '1.62');
    });

    testWidgets('Enter keeps the number and sends nothing', (tester) async {
      await open(tester);
      await type(tester, 'v', '40');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(stored('v'), 40);
      expect(focused(tester, 'v'), isTrue);
      expect(h.sent(), isEmpty);
    });

    testWidgets('a number out of the range is held at the limit', (
      tester,
    ) async {
      await open(tester);
      await type(tester, 'v', '99');
      await h.tap(tester, set_('v'));
      expect(text(tester, 'v'), '63');
      expect(h.sent(), ['VCN:063']);

      await type(tester, 'h', '2');
      await leave(tester);
      expect(text(tester, 'h'), '1.62');
      expect(stored('h'), 162);

      await type(tester, 'b', '-99');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(text(tester, 'b'), '-16');
      expect(h.sent(), ['VCN:063']);
    });

    testWidgets('takes a comma as the point, and a minus only below zero', (
      tester,
    ) async {
      await open(tester);
      await type(tester, 'h', '1,3');
      expect(text(tester, 'h'), '1,3');
      await h.tap(tester, set_('h'));
      expect(text(tester, 'h'), '1.30');
      expect(h.sent(), ['VXX:HLGS1=1.30']);

      await type(tester, 'b', '-5');
      await h.tap(tester, set_('b'));
      expect(h.sent().last, 'ABL:-05');

      await type(tester, 'v', '7');
      for (final refused in ['-7', '7.5', '7,5', 'x', '700']) {
        await tester.enterText(field('v'), refused);
        await tester.pump();
        expect(text(tester, 'v'), '7', reason: refused);
      }
    });

    testWidgets('text that is no number goes back to the last one', (
      tester,
    ) async {
      await open(tester, panel: _withValue('b', 3));
      await type(tester, 'b', '-');
      expect(enabled(tester, set_('b')), isFalse);
      await leave(tester);
      expect(text(tester, 'b'), '3');

      await type(tester, 'b', '');
      await leave(tester);
      expect(text(tester, 'b'), '3');
      expect(stored('b'), 3);

      await type(tester, 'v', '');
      await leave(tester);
      expect(text(tester, 'v'), '');
      expect(stored('v'), isNull);
      expect(enabled(tester, set_('v')), isFalse);
    });

    testWidgets('Escape brings back the number of the start and leaves', (
      tester,
    ) async {
      await open(tester, panel: _withValue('v', 40));
      await type(tester, 'v', '50');
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();
      expect(stored('v'), 51);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.escape);
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.escape);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(text(tester, 'v'), '40');
      expect(stored('v'), 40);
      expect(focused(tester, 'v'), isFalse);

      // A field that started empty is empty again.
      await h.tap(tester, field('h'));
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();
      expect(stored('h'), 120);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(text(tester, 'h'), '');
      expect(stored('h'), isNull);
      expect(h.sent(), isEmpty);
    });

    testWidgets('keeps text being typed when the number changes elsewhere', (
      tester,
    ) async {
      await open(tester, panel: _withValue('v', 40));
      await type(tester, 'v', '12');
      h.container.read(commandPanelProvider.notifier).setValue('v', 41);
      await tester.pumpAndSettle();
      expect(text(tester, 'v'), '12');
      await h.tap(tester, set_('v'));
      expect(h.sent(), ['VCN:012']);
      expect(stored('v'), 12);
    });

    testWidgets('takes a number that changes elsewhere as the one Escape '
        'brings back', (tester) async {
      await open(tester, panel: _withValue('v', 40));
      // While typing, and with nothing typed.
      for (final (typed, number) in [('12', 41), (null, 42)]) {
        await h.tap(tester, field('v'));
        if (typed != null) await tester.enterText(field('v'), typed);
        h.container.read(commandPanelProvider.notifier).setValue('v', number);
        await tester.pumpAndSettle();
        expect(text(tester, 'v'), typed ?? '$number');
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect((text(tester, 'v'), stored('v')), ('$number', number));
      }
    });

    testWidgets('counts two steps inside one frame', (tester) async {
      await open(tester, panel: _withValue('v', 40));
      await tester.tap(plus('v'), kind: PointerDeviceKind.mouse);
      await tester.tap(minus('v'), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect((text(tester, 'v'), stored('v')), ('40', 40));

      // A key step and the Escape that takes it back.
      await h.tap(tester, field('v'));
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect((text(tester, 'v'), stored('v')), ('40', 40));
    });

    testWidgets('goes -, field, +, Set with Tab', (tester) async {
      await open(tester, panel: _withValue('v', 40));
      bool holds(Finder finder) {
        final context = FocusManager.instance.primaryFocus!.context!;
        var found = false;
        final target = tester.element(finder);
        if (context == target) return true;
        context.visitAncestorElements((e) {
          if (e == target) found = true;
          return !found;
        });
        return found;
      }

      await h.tap(tester, field('v'));
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pumpAndSettle();
      expect(holds(minus('v')), isTrue);
      for (final next in [field('v'), plus('v'), set_('v')]) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();
        expect(holds(next), isTrue, reason: '$next');
      }
    });

    testWidgets('is remembered in the file and read back', (tester) async {
      await open(tester);
      await type(tester, 'v', '40');
      await leave(tester);
      await type(tester, 'h', '1.2');
      await leave(tester);
      await tester.pump(CommandPanelNotifier.pickSaveDelay);
      final items =
          (h.saved()['pages'] as List).single['cards'][0]['items'] as List;
      expect(items[1]['value'], 40);
      expect(items[2]['value'], 1.2);
      expect(items[3].containsKey('value'), isFalse);

      // A new start of the app reads the file.
      await tester.pumpWidget(const SizedBox());
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final read = container.read(commandPanelProvider);
      expect(
        [for (final i in read.pages.single.cards.single.items) i.value],
        [null, 40, 120, null, null, null],
      );
    });

    testWidgets('a stored value the entry does not have shows empty', (
      tester,
    ) async {
      final json = _panel.toJson();
      final items = json['pages'][0]['cards'][0]['items'] as List;
      items[1] = <String, dynamic>{...items[1] as Map, 'value': 99};
      await open(
        tester,
        panel: CommandPanel.fromJson(json, source: 'command_panel.json'),
      );
      expect(text(tester, 'v'), '');
      expect(enabled(tester, set_('v')), isFalse);
    });

    testWidgets('asks as the item and its number, with Set', (tester) async {
      await open(tester, panel: _withValue('v', 40));
      h.container
          .read(appSettingsProvider.notifier)
          .setConfirmations(
            const ConfirmationPolicy().withDesktop(
              ConfirmGroup.customCommands,
              ConfirmWhen.always,
            ),
          );
      await h.tap(tester, set_('v'));
      final dialog = find.byType(ConfirmDialog<bool>);
      expect(find.text('Contrast: 40 on 2 projectors?'), findsOneWidget);
      expect(
        find.descendant(of: dialog, matching: find.text('Set')),
        findsOneWidget,
      );
      expect(h.sent(), isEmpty);
    });
  });

  group('a held step', () {
    /// The changes of the panel from here on.
    List<int?> watch(String id) {
      final changes = <int?>[];
      h.container.listen(
        commandPanelProvider,
        (_, _) => changes.add(stored(id)),
      );
      return changes;
    }

    Future<TestGesture> press(WidgetTester tester, Finder finder) async {
      final gesture = await tester.startGesture(
        tester.getCenter(finder),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      return gesture;
    }

    testWidgets('stores once, when a button is let go, and tells a page once', (
      tester,
    ) async {
      await open(tester, panel: _withValue('v', 10));
      final web = h.container.read(webServerProvider.notifier);
      final received = StringBuffer();
      final page = web.hub
          .subscribe('token', const [])
          .listen((bytes) => received.write(utf8.decode(bytes)));
      addTearDown(page.cancel);
      await tester.pump();
      final changes = watch('v');

      final hold = await press(tester, plus('v'));
      await tester.pump(const Duration(seconds: 1));
      expect(int.parse(text(tester, 'v')), greaterThan(20));
      expect(changes, isEmpty);
      await hold.up();
      await tester.pumpAndSettle();

      final number = int.parse(text(tester, 'v'));
      expect(changes, [number]);
      expect('event: panel'.allMatches(received.toString()), hasLength(1));
    });

    testWidgets('stores once, when an arrow key comes up', (tester) async {
      await open(tester, panel: _withValue('v', 10));
      await h.tap(tester, field('v'));
      final changes = watch('v');

      await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowUp);
      for (var i = 0; i < 5; i++) {
        await tester.sendKeyRepeatEvent(LogicalKeyboardKey.arrowUp);
        await tester.pump();
      }
      expect(text(tester, 'v'), '16');
      expect(changes, isEmpty);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();
      expect(changes, [16]);
    });

    testWidgets('stores once, when Enter on a button comes up', (tester) async {
      await open(tester, panel: _withValue('v', 10));
      final changes = watch('v');
      Focus.of(
        tester.element(
          find.descendant(of: plus('v'), matching: find.byType(Icon)),
        ),
      ).requestFocus();
      await tester.pumpAndSettle();

      await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
      for (var i = 0; i < 3; i++) {
        await tester.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
        await tester.pump();
      }
      expect(text(tester, 'v'), '14');
      expect(changes, isEmpty);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(changes, [14]);
    });

    testWidgets('a click and a key press each store once', (tester) async {
      await open(tester, panel: _withValue('v', 10));
      final changes = watch('v');
      await h.tap(tester, plus('v'));
      expect(changes, [11]);
      await h.tap(tester, field('v'));
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(changes, [11, 10]);
    });

    testWidgets('stores at the limit, where the button stops', (tester) async {
      await open(tester, panel: _withValue('v', 60));
      final changes = watch('v');
      final hold = await press(tester, plus('v'));
      await tester.pump(const Duration(seconds: 1));
      expect(changes, [63]);
      await hold.up();
      await tester.pumpAndSettle();
      expect(changes, [63]);
    });

    testWidgets('stores when the window loses focus, and stops', (
      tester,
    ) async {
      await open(tester, panel: _withValue('v', 10));
      final changes = watch('v');
      void lose() => tester.binding.handleAppLifecycleStateChanged(
        AppLifecycleState.inactive,
      );
      void regain() => tester.binding.handleAppLifecycleStateChanged(
        AppLifecycleState.resumed,
      );

      // The pointer.
      final hold = await press(tester, plus('v'));
      await tester.pump(const Duration(seconds: 1));
      lose();
      await tester.pumpAndSettle();
      final held = int.parse(text(tester, 'v'));
      expect(changes, [held]);
      await tester.pump(const Duration(seconds: 1));
      expect(text(tester, 'v'), '$held');
      await hold.up();
      regain();
      await tester.pumpAndSettle();

      // A key that never comes up.
      await h.tap(tester, field('v'));
      changes.clear();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowUp);
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.arrowUp);
      lose();
      await tester.pumpAndSettle();
      expect(changes, [held + 2]);
      regain();
      await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowUp);
    });

    testWidgets('goes on beside a second pointer on the same button', (
      tester,
    ) async {
      await open(tester, panel: _withValue('v', 10));
      final changes = watch('v');
      final hold = await press(tester, plus('v'));
      final second = await tester.startGesture(
        tester.getCenter(plus('v')),
        pointer: 77,
        kind: PointerDeviceKind.touch,
      );
      await tester.pump();
      expect(text(tester, 'v'), '11');
      await second.up();
      await tester.pump(StepButton.holdDelay);
      await tester.pump(StepButton.repeatInterval);
      final held = int.parse(text(tester, 'v'));
      expect(held, greaterThan(11));
      expect(changes, isEmpty);
      await hold.up();
      await tester.pumpAndSettle();
      expect(changes, [held]);
      // Nothing runs on.
      await tester.pump(const Duration(seconds: 1));
      expect(text(tester, 'v'), '$held');
    });

    testWidgets('that the window took away leaves the button to the keys', (
      tester,
    ) async {
      await open(tester, panel: _withValue('v', 10));
      final hold = await press(tester, plus('v'));
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pumpAndSettle();
      expect(stored('v'), 11);
      Focus.of(
        tester.element(
          find.descendant(of: plus('v'), matching: find.byType(Icon)),
        ),
      ).requestFocus();
      await tester.pump();
      for (final key in [LogicalKeyboardKey.space, LogicalKeyboardKey.enter]) {
        await tester.sendKeyEvent(key);
        await tester.pumpAndSettle();
      }
      expect(stored('v'), 13);
      // Its late release steps no more.
      await hold.up();
      await tester.pumpAndSettle();
      expect(stored('v'), 13);
    });

    testWidgets('stores when the focus leaves with the key still down', (
      tester,
    ) async {
      await open(tester, panel: _withValue('v', 10));
      await h.tap(tester, field('v'));
      final changes = watch('v');
      await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowUp);
      await leave(tester);
      expect(changes, [11]);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowUp);
    });

    testWidgets('ends with Escape, which leaves the number of the start', (
      tester,
    ) async {
      await open(tester, panel: _withValue('v', 10));
      await h.tap(tester, field('v'));
      final changes = watch('v');
      final hold = await press(tester, plus('v'));
      await tester.pump(const Duration(seconds: 1));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump(const Duration(seconds: 1));
      expect(text(tester, 'v'), '10');
      await hold.up();
      await tester.pumpAndSettle();
      expect((text(tester, 'v'), stored('v')), ('10', 10));
      expect(changes, isEmpty);
    });
  });

  group('a number not stored yet', () {
    final twoPages = CommandPanel(
      page: 'p-1',
      pages: [
        _panel.pages.single,
        const PanelPage(id: 'p-2', name: 'Other', cards: []),
      ],
    );

    Future<void> change(
      WidgetTester tester,
      CommandPanel Function(CommandPanel) edit,
    ) async {
      h.container.read(commandPanelProvider.notifier).edit(edit);
      await tester.pumpAndSettle();
    }

    testWidgets('survives another page and back', (tester) async {
      await open(tester, panel: twoPages);
      await type(tester, 'v', '40');
      expect(stored('v'), isNull);
      await change(tester, (p) => showPage(p, 'p-2'));
      expect(field('v'), findsNothing);
      expect(stored('v'), 40);
      await change(tester, (p) => showPage(p, 'p-1'));
      expect(text(tester, 'v'), '40');
    });

    testWidgets('survives a folded card, held to the range', (tester) async {
      await open(tester);
      await type(tester, 'v', '99');
      await change(tester, (p) => setCardCollapsed(p, 'c-1', true));
      expect(field('v'), findsNothing);
      expect(stored('v'), 63);
    });

    testWidgets('survives a page switch in the middle of a hold', (
      tester,
    ) async {
      await open(tester, panel: twoPages);
      final gesture = await tester.startGesture(
        tester.getCenter(plus('v')),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump(const Duration(seconds: 1));
      final number = int.parse(text(tester, 'v'));
      // No time passes before the row goes, so no further step.
      h.container
          .read(commandPanelProvider.notifier)
          .edit((p) => showPage(p, 'p-2'));
      await tester.pump();
      expect(field('v'), findsNothing);
      expect(stored('v'), number);
      await tester.pump(const Duration(seconds: 1));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(stored('v'), number);
    });

    for (final (name, go) in <(String, CommandPanel Function(CommandPanel))>[
      ('another page', (p) => showPage(p, 'p-2')),
      ('a folded card', (p) => setCardCollapsed(p, 'c-1', true)),
    ]) {
      testWidgets('is stored once when $name ends the hold: the release '
          'leaves what came after', (tester) async {
        await open(tester, panel: twoPages);
        final gesture = await tester.startGesture(
          tester.getCenter(plus('v')),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pump(const Duration(seconds: 1));
        final number = int.parse(text(tester, 'v'));
        final panel = h.container.read(commandPanelProvider.notifier);
        panel.edit(go);
        await tester.pump();
        expect(field('v'), findsNothing);
        expect(stored('v'), number);
        panel.setValue('v', 7);
        await tester.pump();
        await gesture.up();
        await tester.pumpAndSettle();
        expect(stored('v'), 7);
      });
    }

    testWidgets('survives the find bar', (tester) async {
      await open(tester);
      await type(tester, 'v', '40');
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(byKey('panel-find-field'), findsOneWidget);
      expect(stored('v'), 40);
    });

    testWidgets('that is no number leaves the last one', (tester) async {
      await open(tester, panel: _withValue('b', 3));
      await type(tester, 'b', '-');
      await change(tester, (p) => setCardCollapsed(p, 'c-1', true));
      expect(stored('b'), 3);
    });
  });

  group('the Step row', () {
    Finder step(String side, String id) => byKey('panel-step-$side-$id');

    testWidgets('is the On / Off row with - and + and no words', (
      tester,
    ) async {
      await open(tester);
      for (final (id, a, b) in [('s', 'Near', 'Far'), ('u', 'Down', 'Up')]) {
        final m = tester.getRect(step('minus', id));
        final p = tester.getRect(step('plus', id));
        expect(m.height, 36);
        expect(p.size, m.size);
        expect(p.left - m.right, 8);
        for (final (side, icon) in [
          ('minus', Icons.remove),
          ('plus', Icons.add),
        ]) {
          final drawn = tester.widget<Icon>(
            find.descendant(of: step(side, id), matching: find.byType(Icon)),
          );
          expect(drawn.icon, icon);
          expect(
            find.descendant(of: step(side, id), matching: find.byType(Text)),
            findsNothing,
          );
        }
        expect(find.text(a), findsNothing);
        expect(find.text(b), findsNothing);
      }
    });

    testWidgets('- and + send their own command', (tester) async {
      await open(tester);
      await h.tap(tester, step('minus', 's'));
      await h.tap(tester, step('plus', 's'));
      await h.tap(tester, step('minus', 'u'));
      await h.tap(tester, step('plus', 'u'));
      expect(h.sent(), ['LPN', 'LPF', 'AUD', 'AUU']);
    });

    testWidgets('names the direction in a tooltip and for a screen reader', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await open(tester);
      for (final label in [
        'Periphery focus: Near',
        'Periphery focus: Far',
        'Volume up / down: Down',
        'Volume up / down: Up',
      ]) {
        expect(find.bySemanticsLabel(label), findsOneWidget, reason: label);
      }

      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.moveTo(tester.getCenter(step('minus', 's')));
      await tester.pumpAndSettle();
      final tooltip = find.byType(TooltipBubble);
      expect(
        find.descendant(of: tooltip, matching: find.text('Near')),
        findsOneWidget,
      );
      // Not up through a press.
      await mouse.down(tester.getCenter(step('minus', 's')));
      await tester.pumpAndSettle();
      expect(tooltip, findsNothing);
      await mouse.up();
      await tester.pumpAndSettle();
      expect(tooltip, findsNothing);
      semantics.dispose();
    });

    testWidgets('a held button, Enter or Space sends one command', (
      tester,
    ) async {
      await open(tester);
      final hold = await tester.startGesture(
        tester.getCenter(step('minus', 's')),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump(const Duration(seconds: 2));
      await hold.up();
      await tester.pumpAndSettle();
      expect(h.sent(), ['LPN']);

      Focus.of(
        tester.element(
          find.descendant(of: step('plus', 's'), matching: find.byType(Icon)),
        ),
      ).requestFocus();
      await tester.pumpAndSettle();
      for (final key in [LogicalKeyboardKey.enter, LogicalKeyboardKey.space]) {
        h.fake.sentCommands.clear();
        await tester.sendKeyDownEvent(key);
        await tester.pumpAndSettle();
        for (var i = 0; i < 3; i++) {
          await tester.sendKeyRepeatEvent(key);
          await tester.pumpAndSettle();
        }
        await tester.sendKeyUpEvent(key);
        await tester.pumpAndSettle();
        expect(h.sent(), ['LPF'], reason: key.keyLabel);
      }
    });

    testWidgets('a press while the last step is going is dropped', (
      tester,
    ) async {
      await open(tester);
      final answer = Completer<void>();
      h.fake.holdCommands['10.0.0.1'] = answer;
      await h.tap(tester, step('minus', 's'));
      await h.tap(tester, step('minus', 's'));
      await h.tap(tester, step('plus', 's'));
      expect(h.sent(), ['LPN']);
      answer.complete();
      h.fake.holdCommands.clear();
      await tester.pumpAndSettle();
      await h.tap(tester, step('plus', 's'));
      expect(h.sent(), ['LPN', 'LPF']);
    });

    testWidgets('a step still going holds its item in a row built anew', (
      tester,
    ) async {
      await open(tester);
      final answer = Completer<void>();
      h.fake.holdCommands['10.0.0.1'] = answer;
      await h.tap(tester, step('minus', 's'));

      // The card folded and opened again.
      for (final collapsed in [true, false]) {
        h.container
            .read(commandPanelProvider.notifier)
            .edit((p) => setCardCollapsed(p, 'c-1', collapsed));
        await tester.pumpAndSettle();
      }
      await h.tap(tester, step('plus', 's'));

      // The row of the find results.
      await h.tap(tester, field('v'));
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      await tester.enterText(byKey('panel-find-field'), 'periph');
      await tester.pumpAndSettle();
      await tester.tap(
        step('plus', 's').hitTestable(),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();
      expect(h.sent(), ['LPN']);

      answer.complete();
      h.fake.holdCommands.clear();
      await tester.pumpAndSettle();
      await tester.tap(
        step('plus', 's').hitTestable(),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();
      expect(h.sent(), ['LPN', 'LPF']);
    });

    testWidgets('asks with the word of the direction', (tester) async {
      await open(tester);
      h.container
          .read(appSettingsProvider.notifier)
          .setConfirmations(
            const ConfirmationPolicy().withDesktop(
              ConfirmGroup.lensSteps,
              ConfirmWhen.always,
            ),
          );
      await h.tap(tester, step('minus', 's'));
      final dialog = find.byType(ConfirmDialog<bool>);
      expect(
        find.text('Periphery focus: Near on 2 projectors?'),
        findsOneWidget,
      );
      expect(
        find.descendant(of: dialog, matching: find.text('Near')),
        findsOneWidget,
      );
      expect(h.sent(), isEmpty);
    });
  });

  group('Edit mode', () {
    for (final (name, theme) in [
      ('dark', AppTheme.darkTheme),
      ('light', AppTheme.lightTheme),
    ]) {
      testWidgets('sends nothing, overflows nothing and shows every hint '
          'whole ($name)', (tester) async {
        await open(tester, theme: theme);
        expect(tester.takeException(), isNull);
        await h.edit(tester);
        expect(tester.takeException(), isNull);

        for (final (id, hint) in [
          ('v', '1 to 63'),
          ('h', '1.00 to 1.62'),
          ('b', '-16 to 16'),
        ]) {
          final paragraph = tester.renderObject<RenderParagraph>(
            find.descendant(of: field(id), matching: find.text(hint)),
          );
          expect(paragraph.didExceedMaxLines, isFalse, reason: hint);
          expect(
            paragraph.getMaxIntrinsicWidth(double.infinity),
            lessThanOrEqualTo(paragraph.size.width + 0.01),
            reason: hint,
          );
        }

        for (final target in [
          minus('v'),
          plus('v'),
          set_('v'),
          field('v'),
          byKey('panel-step-minus-s'),
          byKey('panel-step-plus-u'),
        ]) {
          await h.tapInert(tester, target);
        }
        expect(text(tester, 'v'), '');
        expect(focused(tester, 'v'), isFalse);
        expect(h.sent(), isEmpty);
      });
    }

    testWidgets('draws a 14 px glyph in the small - and +', (tester) async {
      await open(tester);
      Size glyph(Finder button) => tester.getSize(
        find.descendant(of: button, matching: find.byType(Icon)),
      );
      expect(glyph(minus('v')), const Size.square(18));
      await h.edit(tester);
      for (final button in [minus('v'), plus('v')]) {
        expect(tester.getSize(button), const Size.square(24));
        expect(glyph(button), const Size.square(14));
      }
      expect(glyph(byKey('panel-step-minus-s')), const Size.square(18));
    });

    testWidgets('keeps a remembered number and Set on the row', (tester) async {
      await open(tester, panel: _withValue('v', 40));
      final width = tester.getSize(set_('v')).width;
      await h.edit(tester);
      expect(text(tester, 'v'), '40');
      expect(tester.getSize(set_('v')).width, width);
      await h.tapInert(tester, set_('v'));
      expect(h.sent(), isEmpty);
    });
  });
}
