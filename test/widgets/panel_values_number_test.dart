import 'dart:async';
import 'dart:convert';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/features/workspace/domain/command_panel.dart';
import 'package:projector_grid/features/workspace/domain/panel_values.dart';
import 'package:projector_grid/features/workspace/domain/web_panel_dto.dart';
import 'package:projector_grid/features/workspace/presentation/providers/command_panel_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/panel_picks_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/panel_reader_provider.dart';

import '../helpers/app_fonts.dart';
import '../helpers/panel_values_harness.dart';
import '../helpers/test_config_dir.dart';

/// The number field with one projector selected: it shows that projector's
/// number and stores only what the user changed.
void main() {
  final configDir = useTempConfigDir();
  setUpAll(loadAppFonts);
  late PanelValuesHarness h;
  setUp(() => h = PanelValuesHarness(configDir));

  Finder byKey(String key) => find.byKey(ValueKey(key));
  final field = byKey('panel-value-field-contrast');
  final minus = byKey('panel-value-minus-contrast');
  final plus = byKey('panel-value-plus-contrast');
  final set = byKey('panel-value-set-contrast');

  Future<void> key(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyEvent(key);
    await tester.pump();
  }

  /// All that is stored and handed out of the panel: its file, what the Web
  /// page gets and what an OSC address names. Taken before and after.
  Future<String> stored(WidgetTester tester) async {
    // A pick is written half a second later.
    await tester.pump(CommandPanelNotifier.pickSaveDelay);
    final panel = h.container.read(commandPanelProvider);
    return jsonEncode([
      h.saved(),
      panelJson(panel, const [(id: '1', model: 'PT-RQ35K')]),
      [
        for (final page in panel.pages)
          for (final card in page.cards)
            for (final item in card.items) [item.osc, item.pick, item.value],
      ],
    ]);
  }

  /// Counts the changes of the panel, equal ones included.
  int Function() panelChanges() {
    var n = 0;
    h.container.listen(commandPanelProvider, (_, _) => n++);
    return () => n;
  }

  group('a number that is only shown is never stored', () {
    /// What the user does without changing the number.
    final ways = <String, Future<void> Function(WidgetTester)>{
      'the field got the focus and lost it': (tester) async {
        await tester.tap(field, kind: PointerDeviceKind.mouse);
        await tester.pump();
        await h.leave(tester);
      },
      'Enter in the field': (tester) async {
        await tester.tap(field, kind: PointerDeviceKind.mouse);
        await tester.pump();
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pump();
        await h.leave(tester);
      },
      'Escape in the field': (tester) async {
        await tester.tap(field, kind: PointerDeviceKind.mouse);
        await tester.pump();
        await key(tester, LogicalKeyboardKey.escape);
      },
      'the card is folded': (tester) async {
        await tester.tap(field, kind: PointerDeviceKind.mouse);
        await tester.pump();
        await h.tap(tester, byKey('panel-chevron-c-1'));
      },
      'Edit mode': (tester) => h.edit(tester),
      'the General tab': (tester) => h.tap(tester, find.text('General')),
      'Set': (tester) async {
        await tester.tap(set, kind: PointerDeviceKind.mouse);
        await h.read(tester);
      },
      'another number of the projector': (tester) async {
        await h.changed(tester, {'QVR': '055'});
        await h.leave(tester);
      },
      'another number while the field has the focus': (tester) async {
        await tester.tap(field, kind: PointerDeviceKind.mouse);
        await tester.pump();
        await h.changed(tester, {'QVR': '055'});
        expect(h.field('contrast'), '55');
        await h.leave(tester);
      },
      'another projector': (tester) async {
        h.projectors.answer('QVR', '012', ip: '10.0.0.2');
        await h.select(tester, {'2'});
        await h.read(tester);
        expect(h.field('contrast'), '12');
        await h.leave(tester);
      },
      'several projectors': (tester) async {
        await h.select(tester, {'1', '2'});
        await h.read(tester);
        expect(h.field('contrast'), '32');
        await h.leave(tester);
      },
      'nothing selected': (tester) async {
        await h.select(tester, {});
        await h.read(tester);
        expect(h.field('contrast'), '32');
      },
      'the window lost its focus': (tester) async {
        await tester.tap(field, kind: PointerDeviceKind.mouse);
        await tester.pump();
        for (final state in [
          AppLifecycleState.inactive,
          AppLifecycleState.hidden,
          AppLifecycleState.inactive,
          AppLifecycleState.resumed,
        ]) {
          tester.binding.handleAppLifecycleStateChanged(state);
          await tester.pump();
        }
        await h.read(tester);
      },
    };
    for (final MapEntry(key: what, value: act) in ways.entries) {
      testWidgets(what, (tester) async {
        await h.open(tester);
        expect(h.field('contrast'), '40');
        expect(h.words('contrast'), 'Current');
        // Opening Edit mode or a fold is a change of its own: the items are
        // compared.
        Object items() => [
          for (final page in h.container.read(commandPanelProvider).pages)
            for (final card in page.cards)
              for (final item in card.items) [item.id, item.pick, item.value],
        ];
        final before = '${items()}';
        await act(tester);
        await tester.pump(CommandPanelNotifier.pickSaveDelay);
        await tester.pumpAndSettle();
        expect('${items()}', before);
        expect(h.item('contrast').value, 32);
        expect(jsonEncode(h.saved()), contains('"value":32'));
        expect(jsonEncode(h.saved()), isNot(contains('"value":40')));
      });
    }

    testWidgets('and changes neither the file, the web data nor OSC', (
      tester,
    ) async {
      await h.open(tester);
      final before = await stored(tester);
      final changes = panelChanges();
      await tester.tap(field, kind: PointerDeviceKind.mouse);
      await tester.pump();
      await h.changed(tester, {'QVR': '055', 'QPM': 'NAT', 'QFZ': '1'});
      expect(h.field('contrast'), '55');
      await h.leave(tester);
      await tester.tap(set, kind: PointerDeviceKind.mouse);
      await h.read(tester);
      expect(await stored(tester), before);
      expect(changes(), 0);
      expect(h.sent(), ['VCN:055']);
    });

    testWidgets('typing that is given up leaves the last pick', (tester) async {
      await h.open(tester);
      final before = await stored(tester);
      await h.type(tester, 'contrast', '45');
      expect(h.words('contrast'), 'Not sent, now 40');
      await key(tester, LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(h.field('contrast'), '40');
      expect(h.words('contrast'), 'Current');
      expect(await stored(tester), before);
    });

    testWidgets('a step that is given up leaves the last pick', (tester) async {
      await h.open(tester);
      final before = await stored(tester);
      await tester.tap(field, kind: PointerDeviceKind.mouse);
      await tester.pump();
      await key(tester, LogicalKeyboardKey.arrowUp);
      expect(h.field('contrast'), '41');
      expect(h.item('contrast').value, 41);
      await key(tester, LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(h.field('contrast'), '40');
      expect(h.words('contrast'), 'Current');
      expect(await stored(tester), before);
    });

    for (final (reply, step, key_) in [
      ('063', 'up', LogicalKeyboardKey.arrowUp),
      ('001', 'down', LogicalKeyboardKey.arrowDown),
    ]) {
      testWidgets('a step $step from the end of the range, once and held', (
        tester,
      ) async {
        h.projectors.answer('QVR', reply);
        await h.open(tester);
        final shown = '${int.parse(reply)}';
        expect(h.field('contrast'), shown);
        final before = await stored(tester);
        final changes = panelChanges();
        await tester.tap(field, kind: PointerDeviceKind.mouse);
        await tester.pump();
        await key(tester, key_);
        await tester.sendKeyDownEvent(key_);
        for (var i = 0; i < 5; i++) {
          await tester.sendKeyRepeatEvent(key_);
          await tester.pump(const Duration(milliseconds: 100));
        }
        await tester.sendKeyUpEvent(key_);
        await tester.pump();
        expect(h.field('contrast'), shown);
        expect(h.words('contrast'), 'Current');
        await h.leave(tester);
        expect(changes(), 0);
        expect(await stored(tester), before);
      });
    }

    testWidgets('text that is no number goes back to the projector\'s', (
      tester,
    ) async {
      await h.open(tester);
      final before = await stored(tester);
      await h.type(tester, 'contrast', '');
      expect(h.words('contrast'), 'Not sent, now 40');
      expect(h.isOn(set), isFalse);
      await h.leave(tester);
      expect(h.field('contrast'), '40');
      expect(h.words('contrast'), 'Current');
      expect(await stored(tester), before);
    });
  });

  group('a number the user chose', () {
    testWidgets('typed is stored when the field is left, and not sent', (
      tester,
    ) async {
      await h.open(tester);
      await h.type(tester, 'contrast', '45');
      expect(h.item('contrast').value, 32);
      await h.leave(tester);
      expect(h.item('contrast').value, 45);
      expect(h.field('contrast'), '45');
      expect(h.words('contrast'), 'Not sent, now 40');
      expect(h.sent(), isEmpty);
    });

    testWidgets('starts from the shown one with - and +', (tester) async {
      await h.open(tester);
      await tester.tap(plus, kind: PointerDeviceKind.mouse);
      await tester.pump();
      expect(h.field('contrast'), '41');
      expect(h.item('contrast').value, 41);
      expect(h.words('contrast'), 'Not sent, now 40');
      await tester.tap(minus, kind: PointerDeviceKind.mouse);
      await tester.pump();
      // Back on what the projector has: Current, and the last pick is 40.
      expect(h.field('contrast'), '40');
      expect(h.item('contrast').value, 40);
      expect(h.words('contrast'), 'Current');
    });

    testWidgets('counts two steps in one frame', (tester) async {
      await h.open(tester);
      await tester.tap(plus, kind: PointerDeviceKind.mouse);
      await tester.tap(minus, kind: PointerDeviceKind.mouse);
      await tester.tap(minus, kind: PointerDeviceKind.mouse);
      await tester.pump();
      expect(h.field('contrast'), '39');
      expect(h.item('contrast').value, 39);
      expect(h.words('contrast'), 'Not sent, now 40');
    });

    testWidgets(
      'starts from the start number before an answer, and Set waits',
      (tester) async {
        await h.open(tester, read: false);
        expect(h.field('contrast'), '');
        expect(h.isOn(set), isTrue);
        await tester.tap(set, kind: PointerDeviceKind.mouse);
        await tester.pump();
        expect(h.sent(), isEmpty);
        expect(h.item('contrast').value, 32);
        await tester.tap(plus, kind: PointerDeviceKind.mouse);
        await tester.pump();
        expect(h.words('contrast'), 'Not sent');
        final chosen = h.field('contrast');
        expect(chosen, isNotEmpty);
        await h.read(tester);
        expect(h.field('contrast'), chosen);
      },
    );

    testWidgets('stays with another number under the pointer', (tester) async {
      await h.open(tester);
      final press = await tester.startGesture(
        tester.getCenter(plus),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump(const Duration(milliseconds: 450));
      final held = int.parse(h.field('contrast'));
      expect(held, greaterThan(40));
      h.projectors.answer('QVR', '010');
      await h.changed(tester, {'QVR': '010'});
      expect(int.parse(h.field('contrast')), greaterThanOrEqualTo(held));
      expect(h.words('contrast'), 'Not sent, now 10');
      await press.up();
      await tester.pumpAndSettle();
      final end = h.field('contrast');
      expect(h.item('contrast').value, int.parse(end));
      expect(h.words('contrast'), 'Not sent, now 10');
    });

    testWidgets('stays with its selection while another number comes', (
      tester,
    ) async {
      await h.open(tester);
      await h.type(tester, 'contrast', '45');
      final controller = tester
          .widget<EditableText>(
            find.descendant(of: field, matching: find.byType(EditableText)),
          )
          .controller;
      controller.selection = const TextSelection(
        baseOffset: 0,
        extentOffset: 1,
      );
      await h.changed(tester, {'QVR': '010'});
      expect(h.field('contrast'), '45');
      expect(
        controller.selection,
        const TextSelection(baseOffset: 0, extentOffset: 1),
      );
      expect(h.words('contrast'), 'Not sent, now 10');
      await tester.tap(set, kind: PointerDeviceKind.mouse);
      await tester.pump();
      expect(h.sent(), ['VCN:045']);
    });

    testWidgets('goes to the file, OSC and the web data as before', (
      tester,
    ) async {
      await h.open(tester);
      await h.type(tester, 'contrast', '45');
      await h.leave(tester);
      expect(await stored(tester), contains('"value":45'));
      expect(await stored(tester), contains('["contrast",null,45]'));
    });

    testWidgets('of a row that goes away is stored and still not sent', (
      tester,
    ) async {
      await h.open(tester);
      await h.type(tester, 'contrast', '45');
      h.container
          .read(commandPanelProvider.notifier)
          .edit((p) => CommandPanel(page: 'p-2', pages: p.pages));
      await tester.pumpAndSettle();
      expect(field, findsNothing);
      expect(h.item('contrast').value, 45);
      h.container
          .read(commandPanelProvider.notifier)
          .edit((p) => CommandPanel(page: 'p-1', pages: p.pages));
      await h.read(tester);
      expect(h.field('contrast'), '45');
      expect(h.words('contrast'), 'Not sent, now 40');
    });

    testWidgets('is gone with the selection, and the last pick stays', (
      tester,
    ) async {
      await h.open(tester);
      await h.type(tester, 'contrast', '45');
      await h.leave(tester);
      await h.select(tester, {'2'});
      await h.select(tester, {'1'});
      await h.read(tester);
      expect(h.field('contrast'), '40');
      expect(h.words('contrast'), 'Current');
      expect(h.item('contrast').value, 45);
      await h.select(tester, {'1', '2'});
      await tester.pump();
      expect(h.field('contrast'), '45');
      expect(h.words('contrast'), '');
    });

    testWidgets('is held to the range', (tester) async {
      await h.open(tester);
      await h.type(tester, 'contrast', '99');
      await tester.tap(set, kind: PointerDeviceKind.mouse);
      await tester.pump();
      expect(h.sent(), ['VCN:063']);
      expect(h.item('contrast').value, 63);
      await h.read(tester);
      expect(h.field('contrast'), '63');
      expect(h.words('contrast'), 'Current');
    });
  });

  group('Escape once 45 was set and the projector has 40 again', () {
    Future<void> set45(WidgetTester tester, {bool enter = false}) async {
      await h.open(tester);
      await h.type(tester, 'contrast', '45');
      if (enter) {
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pump();
      }
      await tester.tap(set, kind: PointerDeviceKind.mouse);
      await h.read(tester);
      expect(h.words('contrast'), 'Current');
    }

    Future<void> escape(WidgetTester tester) async {
      await key(tester, LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(h.field('contrast'), '40');
      expect(h.words('contrast'), 'Current');
      expect(h.container.read(panelPicksProvider), isEmpty);
      expect(h.item('contrast').value, 45);
      expect(h.sent(), ['VCN:045']);
    }

    for (final enter in [false, true]) {
      testWidgets('changes nothing${enter ? ', also after Enter' : ''}', (
        tester,
      ) async {
        await set45(tester, enter: enter);
        await h.changed(tester, {'QVR': '040'});
        expect(h.field('contrast'), '40');
        await escape(tester);
      });
    }

    testWidgets('gives up another number that is typed', (tester) async {
      await set45(tester);
      await h.changed(tester, {'QVR': '040'});
      await tester.enterText(field, '50');
      await tester.pump();
      expect(h.words('contrast'), 'Not sent, now 40');
      await escape(tester);
    });

    testWidgets('gives up steps made while it had 45', (tester) async {
      await set45(tester);
      await key(tester, LogicalKeyboardKey.arrowUp);
      expect(h.words('contrast'), 'Not sent, now 45');
      await h.changed(tester, {'QVR': '040'});
      await escape(tester);
    });

    testWidgets('gives up a step made before the answer', (tester) async {
      await h.open(tester);
      await h.type(tester, 'contrast', '45');
      final answer = h.fake.holdQueries['10.0.0.1'] = Completer<void>();
      await tester.tap(set, kind: PointerDeviceKind.mouse);
      await tester.pump();
      await key(tester, LogicalKeyboardKey.arrowUp);
      expect(h.field('contrast'), '46');
      h.fake.holdQueries.clear();
      answer.complete();
      await h.read(tester);
      await h.changed(tester, {'QVR': '040'});
      await escape(tester);
    });
  });

  testWidgets('Escape right after Set leaves what was sent', (tester) async {
    await h.open(tester);
    h.projectors.takes = false;
    await h.type(tester, 'contrast', '45');
    await tester.tap(set, kind: PointerDeviceKind.mouse);
    await tester.pump();
    await key(tester, LogicalKeyboardKey.escape);
    await h.read(tester);
    await tester.pump(PanelReaderNotifier.secondLook);
    await h.read(tester);
    expect(h.field('contrast'), '45');
    expect(h.words('contrast'), 'Not taken, now 40');
    // A step from there that is given up says it again.
    await tester.tap(field, kind: PointerDeviceKind.mouse);
    await tester.pump();
    await key(tester, LogicalKeyboardKey.arrowUp);
    expect(h.words('contrast'), 'Not sent, now 40');
    await key(tester, LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(h.field('contrast'), '45');
    expect(h.words('contrast'), 'Not taken, now 40');
  });

  group('Escape leaves the number the web page stored during the edit,', () {
    for (final select in [
      {'1'},
      {'1', '2'},
    ]) {
      final many = '${select.length} selected';
      // What the field shows then is the projector's for one, else that.
      Future<void> escape(
        WidgetTester tester,
        int stored, {
        String? shown,
      }) async {
        await key(tester, LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(h.item('contrast').value, stored);
        expect(
          h.field('contrast'),
          shown ?? (select.length == 1 ? '40' : '$stored'),
        );
        await h.leave(tester);
        expect(h.item('contrast').value, stored);
      }

      Future<void> web(WidgetTester tester, int value) async {
        h.container
            .read(commandPanelProvider.notifier)
            .setValue('contrast', value);
        await tester.pump();
      }

      testWidgets('also one this row stored once, $many', (tester) async {
        await h.open(tester, select: select);
        await h.type(tester, 'contrast', '45');
        await h.leave(tester);
        await web(tester, 50);
        await h.type(tester, 'contrast', '47');
        await web(tester, 45);
        // For one it is the pick from before the edit, still not sent.
        await escape(tester, 45, shown: '45');
      });

      testWidgets('between two steps, $many', (tester) async {
        await h.open(tester, select: select);
        await tester.tap(field, kind: PointerDeviceKind.mouse);
        await tester.pump();
        await key(tester, LogicalKeyboardKey.arrowUp);
        await web(tester, 20);
        await key(tester, LogicalKeyboardKey.arrowUp);
        await escape(tester, 20);
      });

      testWidgets('after the last step, $many', (tester) async {
        await h.open(tester, select: select);
        await tester.tap(field, kind: PointerDeviceKind.mouse);
        await tester.pump();
        await key(tester, LogicalKeyboardKey.arrowUp);
        await web(tester, 20);
        await escape(tester, 20);
      });

      testWidgets('and its own number else, $many', (tester) async {
        await h.open(tester, select: select);
        await tester.tap(field, kind: PointerDeviceKind.mouse);
        await tester.pump();
        for (var i = 0; i < 3; i++) {
          await key(tester, LogicalKeyboardKey.arrowUp);
        }
        expect(h.item('contrast').value, select.length == 1 ? 43 : 35);
        await escape(tester, 32);
      });
    }
  });

  // The web page steps on in Alignment mode with the field in use here.
  group('the selection moves without a click and ends', () {
    /// All that was sent, with its projector.
    List<(String, String)> sent() => h.fake.sentCommands;

    setUp(() => h.projectors.answer('QVR', '012', ip: '10.0.0.2'));

    /// Projector 2 is as if nothing had been done for the one before.
    Future<void> untouched(WidgetTester tester, {required int? last}) async {
      await h.read(tester);
      expect(h.field('contrast'), '12');
      expect(h.words('contrast'), 'Current');
      expect(h.container.read(panelPicksProvider), isEmpty);
      expect(h.item('contrast').value, last);
      expect(sent(), isEmpty);
      await tester.tap(set, kind: PointerDeviceKind.mouse);
      await h.read(tester);
      expect(sent(), [('10.0.0.2', 'VCN:012')]);
      expect(h.item('contrast').value, last);
    }

    testWidgets('what is typed', (tester) async {
      await h.open(tester);
      await h.type(tester, 'contrast', '45');
      await h.select(tester, {'2'});
      // At once: not while the answer of 2 is awaited either.
      expect(h.field('contrast'), '');
      expect(h.words('contrast'), '');
      // The panel remembers it, as when the field is left with a click.
      await untouched(tester, last: 45);
    });

    testWidgets('what is typed, and Escape brings nothing of it back', (
      tester,
    ) async {
      await h.open(tester);
      await h.type(tester, 'contrast', '45');
      await h.select(tester, {'2'});
      await h.read(tester);
      await key(tester, LogicalKeyboardKey.escape);
      await untouched(tester, last: 45);
    });

    testWidgets('text that is no number', (tester) async {
      await h.open(tester);
      await h.type(tester, 'contrast', '');
      await h.select(tester, {'2'});
      await untouched(tester, last: 32);
    });

    testWidgets('a + held with the pointer', (tester) async {
      await h.open(tester);
      final press = await tester.startGesture(
        tester.getCenter(plus),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump(const Duration(milliseconds: 600));
      final reached = int.parse(h.field('contrast'));
      expect(reached, greaterThan(41));
      await h.select(tester, {'2'});
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(h.field('contrast'), '12');
      await press.up();
      await tester.pump();
      await untouched(tester, last: reached);
    });

    for (final (name, held) in [
      ('an arrow key', LogicalKeyboardKey.arrowUp),
      ('Enter on +', LogicalKeyboardKey.enter),
    ]) {
      testWidgets('$name held', (tester) async {
        await h.open(tester);
        if (held == LogicalKeyboardKey.enter) {
          final icon = find.descendant(of: plus, matching: find.byType(Icon));
          Focus.of(tester.element(icon)).requestFocus();
        } else {
          await tester.tap(field, kind: PointerDeviceKind.mouse);
        }
        await tester.pump();
        await tester.sendKeyDownEvent(held);
        await tester.sendKeyRepeatEvent(held);
        await tester.pump();
        expect(h.field('contrast'), '42');
        await h.select(tester, {'2'});
        for (var i = 0; i < 10; i++) {
          await tester.sendKeyRepeatEvent(held);
          await tester.pump(const Duration(milliseconds: 100));
        }
        await tester.sendKeyUpEvent(held);
        await tester.pump();
        await untouched(tester, last: 42);
        // A new press is for 2.
        await tester.sendKeyEvent(held);
        await tester.pump();
        expect(h.field('contrast'), '13');
        expect(h.words('contrast'), 'Not sent, now 12');
      });

      testWidgets('$name held over several projectors', (tester) async {
        h.projectors.answer('QVR', '020', ip: '10.0.0.3');
        await h.open(tester);
        if (held == LogicalKeyboardKey.enter) {
          final icon = find.descendant(of: plus, matching: find.byType(Icon));
          Focus.of(tester.element(icon)).requestFocus();
        } else {
          await tester.tap(field, kind: PointerDeviceKind.mouse);
        }
        await tester.pump();
        await tester.sendKeyDownEvent(held);
        await tester.sendKeyRepeatEvent(held);
        await tester.pump();
        for (final id in ['2', '3', '2']) {
          await h.select(tester, {id});
          for (var i = 0; i < 5; i++) {
            await tester.sendKeyRepeatEvent(held);
            await tester.pump(const Duration(milliseconds: 100));
          }
          await h.read(tester);
          expect(h.field('contrast'), id == '2' ? '12' : '20');
          expect(h.words('contrast'), 'Current');
        }
        await tester.sendKeyUpEvent(held);
        await tester.pump();
        await untouched(tester, last: 42);
      });
    }

    testWidgets('what is typed for one, with several selected then', (
      tester,
    ) async {
      await h.open(tester);
      await h.type(tester, 'contrast', '45');
      await h.select(tester, {'1', '2'});
      // The last pick, as after a click on the canvas.
      expect(h.field('contrast'), '45');
      expect(h.words('contrast'), '');
      await tester.pump();
      expect(h.field('contrast'), '45');
      expect(h.item('contrast').value, 45);
    });

    testWidgets('what is typed for several, with one selected then', (
      tester,
    ) async {
      await h.open(tester, select: {'1', '2'});
      await h.type(tester, 'contrast', '45');
      await h.select(tester, {'2'});
      await untouched(tester, last: 45);
    });
  });

  testWidgets('a number picked elsewhere shows only with several selected', (
    tester,
  ) async {
    await h.open(tester);
    h.container.read(commandPanelProvider.notifier).setValue('contrast', 11);
    await tester.pumpAndSettle();
    expect(h.field('contrast'), '40');
    expect(h.words('contrast'), 'Current');
    // Also under an edit: giving it up leaves the new last pick.
    await h.type(tester, 'contrast', '45');
    h.container.read(commandPanelProvider.notifier).setValue('contrast', 12);
    await tester.pump();
    expect(h.field('contrast'), '45');
    await key(tester, LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(h.field('contrast'), '40');
    expect(h.item('contrast').value, 12);
    await h.select(tester, {'1', '2'});
    await tester.pump();
    expect(h.field('contrast'), '12');
  });

  testWidgets('Set, then the answer: sent, taken, or not taken', (
    tester,
  ) async {
    await h.open(tester);
    await h.type(tester, 'contrast', '45');
    h.projectors.takes = false;
    await tester.tap(set, kind: PointerDeviceKind.mouse);
    await tester.pump();
    await tester.pump();
    expect(h.field('contrast'), '45');
    expect(h.words('contrast'), '');
    await tester.pump(PanelReaderNotifier.secondLook);
    await tester.pump();
    await tester.pump();
    expect(h.field('contrast'), '45');
    expect(h.words('contrast'), 'Not taken, now 40');
    h.projectors.takes = true;
    await tester.tap(set, kind: PointerDeviceKind.mouse);
    await h.read(tester);
    expect(h.words('contrast'), 'Current');
    expect(h.field('contrast'), '45');
    expect(h.sent(), ['VCN:045', 'VCN:045']);
  });

  testWidgets('a command that does not get through leaves it not sent', (
    tester,
  ) async {
    await h.open(tester);
    h.fake.commandSucceeds['10.0.0.1'] = false;
    await h.type(tester, 'contrast', '45');
    await tester.tap(set, kind: PointerDeviceKind.mouse);
    await h.read(tester);
    expect(h.field('contrast'), '45');
    expect(h.words('contrast'), 'Not sent, now 40');
  });

  testWidgets('not readable: empty, Set off, a typed number can go out', (
    tester,
  ) async {
    h.projectors.answer('QVR', 'ER401');
    await h.open(tester);
    expect(h.field('contrast'), '');
    expect(h.words('contrast'), 'Not readable now');
    expect(h.isOn(set), isFalse);
    h.projectors.takes = false;
    await h.type(tester, 'contrast', '45');
    expect(h.words('contrast'), 'Not sent');
    expect(h.isOn(set), isTrue);
    await tester.tap(set, kind: PointerDeviceKind.mouse);
    await h.read(tester);
    expect(h.field('contrast'), '45');
    expect(h.words('contrast'), 'Sent, not readable now');
    expect(h.isOn(set), isTrue);
    // The projector says again what it has.
    await h.changed(tester, {'QVR': '045'});
    expect(h.words('contrast'), 'Current');
  });

  testWidgets('a value outside the range reads Unknown value', (tester) async {
    h.projectors.answer('QVR', '099');
    await h.open(tester);
    expect(h.field('contrast'), '');
    expect(h.words('contrast'), 'Unknown value');
    expect(h.isOn(set), isFalse);
    expect(
      h.container.read(panelReaderProvider).values['contrast']!.reading,
      isA<UnknownReading>(),
    );
  });
}
