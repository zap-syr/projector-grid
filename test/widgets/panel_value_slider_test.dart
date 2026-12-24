import 'dart:ui' show SemanticsAction;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/command_panel.dart';
import 'package:projector_grid/features/workspace/domain/command_panel_edit.dart';
import 'package:projector_grid/features/workspace/domain/confirmation_policy.dart';
import 'package:projector_grid/features/workspace/presentation/providers/app_settings_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/command_panel_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/selection_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/confirm_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/dialog_parts.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/focus_ring.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/control_bar/panel_value_slider.dart';

import '../helpers/app_fonts.dart';
import '../helpers/app_harness.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/panel_values_harness.dart';
import '../helpers/provider_harness.dart';
import '../helpers/test_config_dir.dart';

/// Contrast as a slider among other items, a page of its own for the ranges.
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
              show: PanelShow.slider,
              osc: 'contrast',
            ),
            PanelItem(
              id: 'bright',
              entry: 'brightness',
              value: 32,
              osc: 'brightness',
            ),
          ],
        ),
      ],
    ),
    PanelPage(
      id: 'p-2',
      name: 'Ranges',
      cards: [
        PanelCard(
          id: 'c-2',
          title: 'Levels',
          icon: 'tune',
          items: [
            PanelItem(
              id: 'gamma',
              entry: 'hlg-system-gamma',
              value: 120,
              show: PanelShow.slider,
              osc: 'gamma',
            ),
            PanelItem(
              id: 'balance',
              entry: 'balance',
              value: -4,
              show: PanelShow.slider,
              osc: 'balance',
            ),
            PanelItem(
              id: 'zoom',
              entry: 'digital-zoom',
              value: 100,
              show: PanelShow.slider,
              osc: 'zoom',
            ),
          ],
        ),
      ],
    ),
  ],
);

void main() {
  final configDir = useTempConfigDir();
  setUpAll(loadAppFonts);
  late PanelValuesHarness h;
  setUp(() => h = PanelValuesHarness(configDir));

  Finder byKey(String key) => find.byKey(ValueKey(key));
  Finder sliderOf(String id) => byKey('panel-value-slider-$id');
  final slider = sliderOf('contrast');
  final set = byKey('panel-value-set-contrast');
  final thumb = byKey('panel-value-slider-thumb');
  final tick = byKey('panel-value-slider-now');
  final bubble = byKey('panel-value-slider-bubble');
  final question = find.byType(ConfirmDialog<bool>);

  /// Where the number [value] of Contrast (1 to 63) is on the line.
  Offset at(WidgetTester tester, int value) {
    final box = tester.getRect(slider);
    return Offset(
      box.left + 6 + (value - 1) / 62 * (box.width - 12),
      box.center.dy,
    );
  }

  Future<void> open(
    WidgetTester tester, {
    Set<String> select = const {'1'},
    CommandPanel panel = _panel,
    ThemeData? theme,
    bool read = true,
  }) => h.open(tester, panel: panel, select: select, theme: theme, read: read);

  Future<TestGesture> press(
    WidgetTester tester,
    Offset where, {
    PointerDeviceKind kind = PointerDeviceKind.mouse,
  }) async {
    final gesture = await tester.startGesture(where, kind: kind);
    await tester.pump();
    return gesture;
  }

  Future<void> move(WidgetTester tester, TestGesture gesture, int to) async {
    await gesture.moveTo(at(tester, to));
    await tester.pump();
  }

  /// Takes the thumb at [from] and lets it go at [to].
  Future<void> drag(WidgetTester tester, int from, int to) async {
    final gesture = await press(tester, at(tester, from));
    await move(tester, gesture, (from + to) ~/ 2);
    await move(tester, gesture, to);
    await gesture.up();
    await tester.pumpAndSettle();
  }

  Future<void> key(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyEvent(key);
    await tester.pump();
  }

  Future<void> focus(WidgetTester tester) async {
    tester.widget<PanelValueSlider>(slider).focusNode.requestFocus();
    await tester.pump();
  }

  bool focused(WidgetTester tester) =>
      tester.widget<PanelValueSlider>(slider).focusNode.hasPrimaryFocus;

  int Function() panelChanges() {
    var n = 0;
    h.container.listen(commandPanelProvider, (_, _) => n++);
    return () => n;
  }

  /// Every panel command asks, so a question nobody wanted would show.
  void askAlways() => h.container
      .read(appSettingsProvider.notifier)
      .setConfirmations(
        const ConfirmationPolicy().withDesktop(
          ConfirmGroup.customCommands,
          ConfirmWhen.always,
        ),
      );

  void showPage(String id) => h.container
      .read(commandPanelProvider.notifier)
      .edit((p) => CommandPanel(page: id, pages: p.pages));

  bool filled(WidgetTester tester) {
    final look = tester.widget<Container>(thumb).decoration! as BoxDecoration;
    final cs = Theme.of(tester.element(thumb)).colorScheme;
    expect((look.border! as Border).top.color, cs.primary);
    if (look.color == cs.primary) return true;
    expect(look.color, DialogSurfaces.of(tester.element(thumb)).card);
    return false;
  }

  void appState(WidgetTester tester, AppLifecycleState state) =>
      tester.binding.handleAppLifecycleStateChanged(state);

  group('nothing but Set sends', () {
    final ways = <String, Future<void> Function(WidgetTester)>{
      'a drag': (tester) => drag(tester, 40, 51),
      'a click on the line': (tester) async {
        await tester.tapAt(at(tester, 51), kind: PointerDeviceKind.mouse);
      },
      'arrow keys': (tester) async {
        await focus(tester);
        for (var i = 0; i < 11; i++) {
          await key(tester, LogicalKeyboardKey.arrowRight);
        }
      },
      'arrow keys, then Enter and Space': (tester) async {
        await focus(tester);
        for (var i = 0; i < 11; i++) {
          await key(tester, LogicalKeyboardKey.arrowUp);
        }
        await key(tester, LogicalKeyboardKey.enter);
        await key(tester, LogicalKeyboardKey.numpadEnter);
        await key(tester, LogicalKeyboardKey.space);
        expect(focused(tester), isTrue);
      },
      'a drag, then the focus is lost': (tester) async {
        await drag(tester, 40, 51);
        await h.leave(tester);
      },
      'a drag, then another page and back': (tester) async {
        await drag(tester, 40, 51);
        showPage('p-2');
        await tester.pumpAndSettle();
        showPage('p-1');
        await h.read(tester);
      },
      'a finger': (tester) async {
        final gesture = await press(
          tester,
          at(tester, 40),
          kind: PointerDeviceKind.touch,
        );
        await gesture.moveBy(const Offset(20, 0));
        await tester.pump();
        final from = tester.getCenter(thumb);
        await gesture.moveBy(at(tester, 51) - from);
        await tester.pump();
        await gesture.up();
      },
    };
    for (final MapEntry(key: what, value: act) in ways.entries) {
      testWidgets('$what only picks the number', (tester) async {
        await open(tester);
        askAlways();
        await act(tester);
        // Longer than any wait could be.
        await tester.pump(const Duration(seconds: 2));
        await tester.pumpAndSettle();
        expect(h.field('contrast'), '51');
        expect(h.item('contrast').value, 51);
        expect(h.words('contrast'), 'Not sent, now 40');
        expect(h.sent(), isEmpty);
        expect(question, findsNothing);
      });
    }

    testWidgets('and Set sends the shown number once', (tester) async {
      await open(tester);
      await drag(tester, 40, 51);
      await tester.tap(set, kind: PointerDeviceKind.mouse);
      await h.read(tester);
      expect(h.sent(), ['VCN:051']);
      expect(h.words('contrast'), 'Current');
      expect(filled(tester), isTrue);
    });

    testWidgets('and Cancel leaves the number as Not sent', (tester) async {
      await open(tester);
      askAlways();
      await drag(tester, 40, 51);
      await h.tap(tester, set);
      expect(question, findsOneWidget);
      expect(find.text('Contrast: 51?'), findsOneWidget);
      await h.tap(tester, find.text('Cancel'));
      expect(h.sent(), isEmpty);
      expect(h.field('contrast'), '51');
      expect(h.words('contrast'), 'Not sent, now 40');
    });

    testWidgets('to every selected projector', (tester) async {
      await open(tester, select: {'1', '2'});
      await drag(tester, 32, 51);
      expect(h.fake.sentCommands, isEmpty);
      await h.tap(tester, set);
      expect([
        for (final (ip, command) in h.fake.sentCommands) (ip, command),
      ], unorderedEquals([('10.0.0.1', 'VCN:051'), ('10.0.0.2', 'VCN:051')]));
    });
  });

  group('the row', () {
    testWidgets('has the sizes of the board and the height of a Number', (
      tester,
    ) async {
      await open(tester);
      final s = tester.getRect(slider);
      final f = tester.getRect(byKey('panel-value-field-contrast'));
      final send = tester.getRect(set);
      // Set takes 62 to 63 px, by its font.
      expect(s.width - 12, moreOrLessEquals(122, epsilon: 1));
      expect(f.width, 80);
      expect(f.left - s.right, moreOrLessEquals(8));
      expect(send.left - f.right, moreOrLessEquals(8));
      expect((f.top, s.top), (send.top, send.top));
      expect(
        send,
        tester
            .getRect(h.dropdownSet('mode'))
            .shift(
              Offset(0, send.top - tester.getRect(h.dropdownSet('mode')).top),
            ),
      );
      expect(
        tester.getSize(byKey('panel-item-contrast')).height,
        tester.getSize(byKey('panel-item-bright')).height,
      );
      expect(byKey('panel-value-minus-contrast'), findsNothing);
      expect(byKey('panel-value-minus-bright'), findsOneWidget);
    });

    testWidgets('gives a range with decimals a wider field, and a long range '
        'stays a Number', (tester) async {
      await open(tester, select: const {});
      showPage('p-2');
      await tester.pumpAndSettle();
      expect(
        tester.getSize(sliderOf('gamma')).width - 12,
        moreOrLessEquals(90, epsilon: 1),
      );
      expect(tester.getSize(byKey('panel-value-field-gamma')).width, 112);
      expect(sliderOf('zoom'), findsNothing);
      expect(byKey('panel-value-minus-zoom'), findsOneWidget);
      expect(h.item('zoom').show, PanelShow.slider);
    });

    testWidgets('gets small gaps in Edit mode and does not work there', (
      tester,
    ) async {
      await open(tester, select: const {});
      await h.edit(tester);
      final box = tester.getRect(slider);
      expect(box.width - 12, moreOrLessEquals(66, epsilon: 1));
      expect(
        tester.getRect(byKey('panel-value-field-contrast')).left - box.right,
        moreOrLessEquals(4),
      );
      await h.tapInert(tester, slider);
      await tester.tapAt(at(tester, 60), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(h.field('contrast'), '32');
      expect(h.item('contrast').value, 32);
    });

    for (final scale in [1.0, 1.5, 2.0]) {
      testWidgets('fits a window of 800 x 600 with text $scale', (
        tester,
      ) async {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await open(tester, select: const {});
        tester.view.physicalSize = const Size(800, 600);
        await tester.pumpAndSettle();
        void check(List<String> ids) {
          for (final id in ids) {
            final s = tester.getRect(sliderOf(id));
            final f = tester.getRect(byKey('panel-value-field-$id'));
            final send = tester.getRect(byKey('panel-value-set-$id'));
            expect(s.width, greaterThanOrEqualTo(36), reason: id);
            expect(f.left, greaterThan(s.right), reason: id);
            expect(send.left, greaterThan(f.right), reason: id);
            expect(send.right, lessThan(800), reason: id);
          }
          expect(tester.takeException(), isNull);
        }

        check(['contrast']);
        showPage('p-2');
        await tester.pumpAndSettle();
        check(['gamma', 'balance']);
        await h.edit(tester);
        check(['gamma', 'balance']);
      });
    }
  });

  group('the thumb', () {
    for (final (name, theme) in [
      ('dark', AppTheme.darkTheme),
      ('light', AppTheme.lightTheme),
    ]) {
      testWidgets('is filled for the projector\'s number, hollow for one of '
          'the user, with a tick at the other ($name)', (tester) async {
        await open(tester, theme: theme);
        expect(tester.getCenter(thumb).dx, moreOrLessEquals(at(tester, 40).dx));
        expect(filled(tester), isTrue);
        expect(tick, findsNothing);

        await drag(tester, 40, 51);
        expect(tester.getCenter(thumb).dx, moreOrLessEquals(at(tester, 51).dx));
        expect(filled(tester), isFalse);
        expect(tester.getCenter(tick).dx, moreOrLessEquals(at(tester, 40).dx));

        await h.type(tester, 'contrast', '20');
        expect(tester.getCenter(thumb).dx, moreOrLessEquals(at(tester, 20).dx));
        expect(filled(tester), isFalse);

        await h.type(tester, 'contrast', '40');
        expect(filled(tester), isTrue);
        expect(tick, findsNothing);
      });
    }

    testWidgets('is hollow after Set until the projector has the number', (
      tester,
    ) async {
      await open(tester);
      await drag(tester, 40, 51);
      h.projectors.takes = false;
      await tester.tap(set, kind: PointerDeviceKind.mouse);
      await tester.pump();
      expect(h.words('contrast'), '');
      expect(filled(tester), isFalse);
      expect(tick, findsNothing);
    });

    testWidgets('is hollow with several and with none selected', (
      tester,
    ) async {
      await open(tester, select: {'1', '2'});
      expect(filled(tester), isFalse);
      expect(tick, findsNothing);
      await h.select(tester, {});
      expect(filled(tester), isFalse);
      expect(tester.getCenter(thumb).dx, moreOrLessEquals(at(tester, 32).dx));
    });

    testWidgets('is not there without a number, and a click puts it there', (
      tester,
    ) async {
      h.projectors.answer('QVR', 'ER401');
      await open(tester);
      expect(h.words('contrast'), 'Not readable now');
      expect(thumb, findsNothing);
      expect(h.isOn(set), isFalse);
      await tester.tapAt(at(tester, 51), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(h.field('contrast'), '51');
      expect(filled(tester), isFalse);
      expect(h.sent(), isEmpty);
    });

    testWidgets('is not there before the first answer', (tester) async {
      await open(tester, read: false);
      expect(thumb, findsNothing);
      expect(h.isOn(set), isTrue);
      await h.read(tester);
      expect(filled(tester), isTrue);
    });

    testWidgets('is off for a projector without the command', (tester) async {
      await h.open(
        tester,
        panel: CommandPanel(page: 'p-2', pages: _panel.pages),
        nodes: [valuesNode('1', model: 'PT-RZ970')],
      );
      final gamma = tester.widget<PanelValueSlider>(sliderOf('gamma'));
      expect(gamma.enabled, isFalse);
      await tester.tapAt(
        tester.getCenter(sliderOf('gamma')),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();
      expect(h.field('gamma'), '1.20');
    });
  });

  group('the mouse', () {
    testWidgets('moves the number along, and tells the panel once', (
      tester,
    ) async {
      await open(tester);
      final changes = panelChanges();
      final gesture = await press(tester, at(tester, 40));
      for (var v = 41; v <= 51; v++) {
        await move(tester, gesture, v);
        expect(h.field('contrast'), '$v');
        expect(h.words('contrast'), 'Not sent, now 40');
      }
      // Both ends of the line are only passed.
      await move(tester, gesture, 63);
      await move(tester, gesture, 1);
      await move(tester, gesture, 51);
      expect(changes(), 0);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(changes(), 1);
      expect(h.item('contrast').value, 51);
    });

    testWidgets('back on the projector\'s number reads Current', (
      tester,
    ) async {
      await open(tester);
      final gesture = await press(tester, at(tester, 40));
      await move(tester, gesture, 45);
      expect(h.words('contrast'), 'Not sent, now 40');
      await move(tester, gesture, 40);
      expect(h.words('contrast'), 'Current');
      await gesture.up();
      await tester.pumpAndSettle();
      expect(h.words('contrast'), 'Current');
    });

    testWidgets('on the thumb beside its middle changes nothing', (
      tester,
    ) async {
      await open(tester);
      final changes = panelChanges();
      await tester.tapAt(
        at(tester, 40) + const Offset(5, 3),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();
      expect(h.field('contrast'), '40');
      expect(h.words('contrast'), 'Current');
      expect(changes(), 0);
    });

    testWidgets('with the other button does nothing', (tester) async {
      await open(tester);
      await tester.tapAt(
        at(tester, 51),
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryButton,
      );
      await tester.pumpAndSettle();
      expect(h.field('contrast'), '40');
    });

    testWidgets('shows no bubble', (tester) async {
      await open(tester);
      final gesture = await press(tester, at(tester, 40));
      await move(tester, gesture, 51);
      expect(bubble, findsNothing);
      await gesture.up();
      await tester.pumpAndSettle();
    });

    testWidgets('takes over from a number being typed', (tester) async {
      await open(tester);
      await h.type(tester, 'contrast', '20');
      final gesture = await press(tester, at(tester, 20));
      await move(tester, gesture, 30);
      expect(h.field('contrast'), '30');
      await gesture.up();
      await tester.pumpAndSettle();
      expect(h.item('contrast').value, 30);
      // The typed number was taken when the field was left.
      await key(tester, LogicalKeyboardKey.escape);
      expect(h.field('contrast'), '20');
    });

    testWidgets('leaves the wheel to the panel', (tester) async {
      await open(tester);
      tester.view.physicalSize = const Size(1280, 300);
      await tester.pumpAndSettle();
      final before = tester.getTopLeft(slider);
      final pointer = TestPointer(1, PointerDeviceKind.mouse);
      pointer.hover(at(tester, 45));
      await tester.sendEventToBinding(pointer.scroll(const Offset(0, 20)));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(slider).dy, lessThan(before.dy));
      expect(h.field('contrast'), '40');

      final scrolled = tester.getTopLeft(slider);
      final pad = await tester.createGesture(kind: PointerDeviceKind.trackpad);
      await pad.panZoomStart(at(tester, 45));
      await pad.panZoomUpdate(at(tester, 45), pan: const Offset(0, 30));
      await pad.panZoomEnd();
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(slider).dy, isNot(scrolled.dy));
      expect(h.field('contrast'), '40');
    });
  });

  group('a drag that breaks off', () {
    final ways = <String, Future<void> Function(WidgetTester, TestGesture)>{
      'the window loses the focus': (tester, gesture) async {
        // The focus manager follows the app's state on a desktop only, and
        // then takes the focus off the slider first.
        debugDefaultTargetPlatformOverride = TargetPlatform.windows;
        FocusManager.instance
            // ignore: invalid_use_of_visible_for_testing_member
            .listenToApplicationLifecycleChangesIfSupported();
        debugDefaultTargetPlatformOverride = null;
        appState(tester, AppLifecycleState.inactive);
        await tester.pump();
        appState(tester, AppLifecycleState.resumed);
      },
      'the pointer is cancelled': (tester, gesture) => gesture.cancel(),
      'Escape': (tester, gesture) => key(tester, LogicalKeyboardKey.escape),
    };
    for (final MapEntry(key: what, value: act) in ways.entries) {
      testWidgets('puts the number back: $what', (tester) async {
        await open(tester);
        final changes = panelChanges();
        final gesture = await press(tester, at(tester, 40));
        await move(tester, gesture, 51);
        await act(tester, gesture);
        await tester.pump();
        expect(h.field('contrast'), '40');
        expect(h.words('contrast'), 'Current');
        if (what != 'the pointer is cancelled') {
          // The button is down still, and nothing follows it.
          await move(tester, gesture, 60);
          expect(h.field('contrast'), '40');
          await gesture.up();
        }
        await tester.pumpAndSettle();
        expect(h.field('contrast'), '40');
        expect(changes(), 0);
        expect(h.item('contrast').value, 32);
        expect(h.sent(), isEmpty);
        await drag(tester, 40, 51);
        expect(h.field('contrast'), '51');
      });
    }

    testWidgets('goes back to the number of the drag before', (tester) async {
      await open(tester);
      await drag(tester, 40, 45);
      final gesture = await press(tester, at(tester, 45));
      await move(tester, gesture, 60);
      await key(tester, LogicalKeyboardKey.escape);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(h.field('contrast'), '45');
      expect(h.item('contrast').value, 45);
      // With no drag Escape gives the whole edit up.
      await key(tester, LogicalKeyboardKey.escape);
      expect(h.field('contrast'), '40');
      expect(h.item('contrast').value, 32);
    });

    testWidgets('puts the number of a finger back too', (tester) async {
      await open(tester);
      final gesture = await press(
        tester,
        at(tester, 40),
        kind: PointerDeviceKind.touch,
      );
      await gesture.moveBy(const Offset(20, 0));
      await gesture.moveBy(const Offset(20, 0));
      await tester.pump();
      expect(h.field('contrast'), isNot('40'));
      await gesture.cancel();
      await tester.pumpAndSettle();
      expect(h.field('contrast'), '40');
      expect(bubble, findsNothing);
    });

    testWidgets('by another selection does not change the new one\'s number', (
      tester,
    ) async {
      h.projectors.answer('QVR', '012', ip: '10.0.0.2');
      await open(tester);
      final gesture = await press(tester, at(tester, 40));
      await move(tester, gesture, 51);
      await h.select(tester, {'2'});
      await h.read(tester);
      expect(h.field('contrast'), '12');
      await move(tester, gesture, 60);
      expect(h.field('contrast'), '12');
      await gesture.up();
      await tester.pumpAndSettle();
      expect(h.field('contrast'), '12');
      expect(h.words('contrast'), 'Current');
      // The panel remembers what was picked, as when the field is left.
      expect(h.item('contrast').value, 51);
      expect(h.fake.sentCommands, isEmpty);
    });

    for (final (what, act) in <(String, Future<void> Function(WidgetTester))>[
      ('another page', (tester) async => showPage('p-2')),
      (
        'Edit mode',
        (tester) => tester.tap(
          find.byKey(const ValueKey('panel-edit')),
          pointer: 77,
          kind: PointerDeviceKind.touch,
        ),
      ),
    ]) {
      testWidgets('by $what keeps the number and sends nothing', (
        tester,
      ) async {
        await open(tester);
        final gesture = await press(tester, at(tester, 40));
        await move(tester, gesture, 51);
        await act(tester);
        await tester.pumpAndSettle();
        await gesture.moveBy(const Offset(-30, 0));
        await gesture.up();
        await tester.pumpAndSettle();
        expect(h.item('contrast').value, 51);
        expect(h.sent(), isEmpty);
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('the focus of a press', () {
    final fields = <String, Future<void> Function(WidgetTester)>{
      'the number of another item': (tester) => h.type(tester, 'bright', '20'),
      'the find bar': (tester) async {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pumpAndSettle();
        await tester.enterText(byKey('panel-find-field'), 'contrast');
        await tester.pumpAndSettle();
      },
    };
    for (final MapEntry(key: what, value: use) in fields.entries) {
      testWidgets('comes to the slider from $what', (tester) async {
        await open(tester);
        // For the shortcut of the find bar.
        await focus(tester);
        await use(tester);
        expect(focused(tester), isFalse);
        final gesture = await press(tester, at(tester, 40));
        await move(tester, gesture, 51);
        expect(h.field('contrast'), '51');
        expect(focused(tester), isTrue);
        await key(tester, LogicalKeyboardKey.escape);
        expect(h.field('contrast'), '40');
        await gesture.up();
        await tester.pumpAndSettle();
        expect(h.field('contrast'), '40');
        expect(h.item('contrast').value, 32);

        await use(tester);
        await tester.tapAt(at(tester, 51), kind: PointerDeviceKind.mouse);
        await tester.pump();
        await key(tester, LogicalKeyboardKey.arrowRight);
        expect(h.field('contrast'), '52');
        expect(h.sent(), isEmpty);
      });
    }
  });

  group('what changes under a pointer that is down', () {
    for (final ids in [
      {'1', '2'},
      <String>{},
    ]) {
      testWidgets('${ids.length} selected: the number goes to the panel, and '
          'the pointer does no more', (tester) async {
        await open(tester);
        final gesture = await press(tester, at(tester, 40));
        await move(tester, gesture, 51);
        await h.select(tester, ids);
        await h.read(tester);
        expect(h.field('contrast'), '51');
        await move(tester, gesture, 60);
        await gesture.up();
        await tester.pumpAndSettle();
        expect(h.field('contrast'), '51');
        expect(h.item('contrast').value, 51);
        expect(h.sent(), isEmpty);
      });
    }

    testWidgets('a finger that rests on the thumb is not for the next '
        'projector', (tester) async {
      h.projectors.answer('QVR', '012', ip: '10.0.0.2');
      await open(tester);
      final where = at(tester, 40);
      // The same place on the line is the thumb of the next one too.
      h.projectors.answer('QVR', '041', ip: '10.0.0.2');
      final gesture = await press(tester, where, kind: PointerDeviceKind.touch);
      await h.select(tester, {'2'});
      await h.read(tester);
      expect(h.field('contrast'), '41');
      await gesture.moveBy(const Offset(20, 0));
      await gesture.moveBy(const Offset(20, 0));
      await tester.pump();
      expect(h.field('contrast'), '41');
      await gesture.up();
      await tester.pumpAndSettle();
      expect(h.field('contrast'), '41');
      expect(h.words('contrast'), 'Current');
      expect(h.item('contrast').value, 32);

      // The next press is.
      final next = await press(
        tester,
        at(tester, 41),
        kind: PointerDeviceKind.touch,
      );
      await next.moveBy(const Offset(20, 0));
      await next.moveBy(const Offset(20, 0));
      await next.up();
      await tester.pumpAndSettle();
      expect(h.words('contrast'), 'Not sent, now 41');
    });

    testWidgets('a tap places no thumb for the next projector', (tester) async {
      h.projectors.answer('QVR', 'ER401', ip: '10.0.0.2');
      await open(tester);
      final gesture = await press(
        tester,
        at(tester, 10),
        kind: PointerDeviceKind.touch,
      );
      await h.select(tester, {'2'});
      await tester.pump(const Duration(milliseconds: 20));
      expect(thumb, findsNothing);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(thumb, findsNothing);
      expect(h.item('contrast').value, 32);
    });

    testWidgets('the item becomes a Number: the number is what it was', (
      tester,
    ) async {
      await open(tester);
      final gesture = await press(tester, at(tester, 40));
      await move(tester, gesture, 51);
      h.container
          .read(commandPanelProvider.notifier)
          .edit((p) => setItemShow(p, 'contrast', PanelShow.number));
      await tester.pumpAndSettle();
      expect(slider, findsNothing);
      expect(h.field('contrast'), '40');
      await gesture.moveBy(const Offset(-30, 0));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(h.field('contrast'), '40');
      expect(h.item('contrast').value, 32);
      await h.tap(tester, byKey('panel-value-plus-contrast'));
      expect(h.field('contrast'), '41');
      expect(h.sent(), isEmpty);
    });

    testWidgets('the item is deleted: nothing else changes', (tester) async {
      await open(tester);
      final gesture = await press(tester, at(tester, 40));
      await move(tester, gesture, 51);
      h.container
          .read(commandPanelProvider.notifier)
          .edit((p) => removeItem(p, 'contrast'));
      await tester.pumpAndSettle();
      expect(slider, findsNothing);
      final left = h.container.read(commandPanelProvider).toJsonString();
      await gesture.moveBy(const Offset(-30, 0));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(h.container.read(commandPanelProvider).toJsonString(), left);
      expect(h.item('bright').value, 32);
      expect(h.field('bright'), '32');
      expect(h.sent(), isEmpty);
    });

    testWidgets('another control takes the focus: the number is taken, as in '
        'the field', (tester) async {
      await open(tester);
      final gesture = await press(tester, at(tester, 40));
      await move(tester, gesture, 51);
      tester
          .widget<TextField>(byKey('panel-value-field-bright'))
          .focusNode!
          .requestFocus();
      await tester.pump();
      expect(h.item('contrast').value, 51);
      await move(tester, gesture, 60);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(h.field('contrast'), '51');
      expect(h.item('contrast').value, 51);
      expect(h.sent(), isEmpty);
    });

    // The app takes the pointer from what a dialog covers.
    testWidgets('a dialog opens: the number is what it was', (tester) async {
      await open(tester);
      final gesture = await press(tester, at(tester, 40));
      await move(tester, gesture, 51);
      showDialog<void>(
        context: tester.element(slider),
        builder: (_) => const AlertDialog(content: TextField(autofocus: true)),
      ).ignore();
      await tester.pumpAndSettle();
      expect(h.field('contrast'), '40');
      await move(tester, gesture, 60);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(h.field('contrast'), '40');
      expect(h.item('contrast').value, 32);
      expect(h.sent(), isEmpty);
    });

    testWidgets('the window goes back under a finger: the number too', (
      tester,
    ) async {
      await open(tester);
      final gesture = await press(
        tester,
        at(tester, 40),
        kind: PointerDeviceKind.touch,
      );
      await gesture.moveBy(const Offset(20, 0));
      await gesture.moveBy(const Offset(20, 0));
      await tester.pump();
      expect(h.field('contrast'), isNot('40'));
      appState(tester, AppLifecycleState.inactive);
      await tester.pump();
      appState(tester, AppLifecycleState.resumed);
      await tester.pump();
      expect(bubble, findsNothing);
      await gesture.moveBy(const Offset(-40, 0));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(h.field('contrast'), '40');
      expect(h.item('contrast').value, 32);
    });

    testWidgets('the arrow keys do nothing', (tester) async {
      await open(tester);
      final gesture = await press(tester, at(tester, 40));
      await move(tester, gesture, 51);
      await key(tester, LogicalKeyboardKey.arrowRight);
      await key(tester, LogicalKeyboardKey.arrowDown);
      expect(h.field('contrast'), '51');
      await move(tester, gesture, 45);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(h.field('contrast'), '45');
    });
  });

  group('a new reading', () {
    testWidgets('during a drag does not move the thumb', (tester) async {
      await open(tester);
      final gesture = await press(tester, at(tester, 40));
      await move(tester, gesture, 51);
      await h.changed(tester, {'QVR': '010'});
      expect(h.field('contrast'), '51');
      expect(h.words('contrast'), 'Not sent, now 10');
      await gesture.up();
      await tester.pumpAndSettle();
      expect(h.field('contrast'), '51');
    });

    testWidgets('waits until a thumb that was only taken is let go', (
      tester,
    ) async {
      await open(tester);
      final changes = panelChanges();
      final gesture = await press(tester, at(tester, 40));
      await h.changed(tester, {'QVR': '010'});
      expect(h.field('contrast'), '40');
      await gesture.up();
      await tester.pumpAndSettle();
      expect(h.field('contrast'), '10');
      expect(h.words('contrast'), 'Current');
      expect(changes(), 0);
    });

    testWidgets('of the panel, with several selected, is kept as well', (
      tester,
    ) async {
      await open(tester, select: {'1', '2'});
      final gesture = await press(tester, at(tester, 32));
      h.container.read(commandPanelProvider.notifier).setValue('contrast', 55);
      await tester.pump();
      expect(h.field('contrast'), '32');
      await gesture.up();
      await tester.pumpAndSettle();
      expect(h.field('contrast'), '55');
      expect(h.item('contrast').value, 55);
    });
  });

  group('a finger', () {
    Future<TestGesture> finger(WidgetTester tester, Offset where) =>
        press(tester, where, kind: PointerDeviceKind.touch);

    testWidgets('drags the thumb from where it is, under a bubble', (
      tester,
    ) async {
      await open(tester);
      final row = tester.getRect(slider);
      final gesture = await finger(
        tester,
        at(tester, 40) + const Offset(-8, 4),
      );
      expect(bubble, findsNothing);
      await gesture.moveBy(const Offset(20, 0));
      await tester.pump();
      expect(h.field('contrast'), '40');
      expect(bubble, findsOneWidget);
      await gesture.moveBy(Offset(at(tester, 51).dx - at(tester, 40).dx, 0));
      await tester.pump();
      expect(h.field('contrast'), '51');
      expect(
        find.descendant(of: bubble, matching: find.text('51')),
        findsOneWidget,
      );
      final box = tester.getRect(bubble);
      expect(box.size, const Size(48, 32));
      expect(box.bottom, moreOrLessEquals(row.top - 10));
      expect(box.center.dx, moreOrLessEquals(at(tester, 51).dx));
      expect(tester.getRect(slider), row);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(bubble, findsNothing);
      expect(h.item('contrast').value, 51);
    });

    for (final drift in [6.0, 60.0]) {
      testWidgets('going up from the thumb changes nothing where the panel has '
          'nothing to scroll, with a drift of $drift', (tester) async {
        await open(tester);
        final gesture = await finger(tester, at(tester, 40));
        for (var i = 0; i < 6; i++) {
          await gesture.moveBy(const Offset(1, -10));
          await tester.pump();
        }
        for (var i = 0; i < 6; i++) {
          await gesture.moveBy(Offset(drift / 6, 0));
          await tester.pump();
        }
        expect(h.field('contrast'), '40');
        expect(bubble, findsNothing);
        await gesture.up();
        await tester.pumpAndSettle();
        expect(h.field('contrast'), '40');
        expect(h.item('contrast').value, 32);
      });
    }

    testWidgets('that drags may go up and down on the way', (tester) async {
      await open(tester);
      final gesture = await finger(tester, at(tester, 40));
      await gesture.moveBy(const Offset(20, 5));
      await gesture.moveBy(const Offset(0, -80));
      await gesture.moveBy(Offset(at(tester, 51).dx - at(tester, 40).dx, 0));
      await tester.pump();
      expect(h.field('contrast'), '51');
      await gesture.up();
      await tester.pumpAndSettle();
      expect(h.item('contrast').value, 51);
    });

    testWidgets('and a stylus are the same', (tester) async {
      await open(tester);
      final line = await press(
        tester,
        at(tester, 10),
        kind: PointerDeviceKind.stylus,
      );
      await line.up();
      await tester.pumpAndSettle();
      expect(h.field('contrast'), '40');
      final gesture = await press(
        tester,
        at(tester, 40),
        kind: PointerDeviceKind.stylus,
      );
      await gesture.moveBy(const Offset(20, 0));
      await gesture.moveBy(Offset(at(tester, 51).dx - at(tester, 40).dx, 0));
      await tester.pump();
      expect(h.field('contrast'), '51');
      expect(bubble, findsOneWidget);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(h.words('contrast'), 'Not sent, now 40');
    });

    testWidgets('on the line does nothing while there is a thumb', (
      tester,
    ) async {
      await open(tester);
      await tester.tapAt(at(tester, 10));
      await tester.pumpAndSettle();
      final gesture = await finger(tester, at(tester, 10));
      await gesture.moveBy(const Offset(30, 0));
      await gesture.moveBy(const Offset(30, 0));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(h.field('contrast'), '40');
      expect(h.words('contrast'), 'Current');
    });

    testWidgets('places a thumb that is not there with a tap', (tester) async {
      h.projectors.answer('QVR', 'ER401');
      await open(tester);
      await tester.tapAt(at(tester, 10));
      await tester.pumpAndSettle();
      expect(h.field('contrast'), '10');
      expect(filled(tester), isFalse);
      expect(h.item('contrast').value, 10);
      expect(h.sent(), isEmpty);
    });

    testWidgets('scrolls the panel up and down also from the thumb', (
      tester,
    ) async {
      await open(tester);
      tester.view.physicalSize = const Size(1280, 300);
      await tester.pumpAndSettle();
      final before = tester.getTopLeft(slider);
      final gesture = await finger(tester, at(tester, 40));
      await gesture.moveBy(const Offset(2, -25));
      await gesture.moveBy(const Offset(20, -25));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(slider).dy, lessThan(before.dy));
      expect(h.field('contrast'), '40');
    });
  });

  group('the keyboard', () {
    testWidgets('steps with all four arrows', (tester) async {
      await open(tester);
      await focus(tester);
      await key(tester, LogicalKeyboardKey.arrowRight);
      await key(tester, LogicalKeyboardKey.arrowUp);
      expect(h.field('contrast'), '42');
      await key(tester, LogicalKeyboardKey.arrowLeft);
      await key(tester, LogicalKeyboardKey.arrowDown);
      await key(tester, LogicalKeyboardKey.arrowDown);
      expect(h.field('contrast'), '39');
      expect(h.item('contrast').value, 39);
      expect(focused(tester), isTrue);
    });

    testWidgets('runs on with a held key, told once, also when the window '
        'loses the focus', (tester) async {
      await open(tester);
      await focus(tester);
      final changes = panelChanges();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowRight);
      for (var i = 0; i < 5; i++) {
        await tester.sendKeyRepeatEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump();
      }
      expect(h.field('contrast'), '46');
      expect(changes(), 0);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(changes(), 1);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowRight);
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.arrowRight);
      appState(tester, AppLifecycleState.inactive);
      await tester.pump();
      expect(h.item('contrast').value, 48);
      appState(tester, AppLifecycleState.resumed);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(h.field('contrast'), '48');
    });

    testWidgets('stays on the slider at its end', (tester) async {
      h.projectors.answer('QVR', '062');
      await open(tester);
      await focus(tester);
      for (var i = 0; i < 4; i++) {
        await key(tester, LogicalKeyboardKey.arrowRight);
      }
      expect(h.field('contrast'), '63');
      expect(focused(tester), isTrue);
    });

    testWidgets('starts at the start number', (tester) async {
      h.projectors.answer('QVR', 'ER401');
      await open(tester);
      await focus(tester);
      await key(tester, LogicalKeyboardKey.arrowRight);
      expect(h.field('contrast'), '32');
    });

    testWidgets('gives the steps up with Escape', (tester) async {
      await open(tester);
      await focus(tester);
      for (var i = 0; i < 3; i++) {
        await key(tester, LogicalKeyboardKey.arrowRight);
      }
      expect(h.item('contrast').value, 43);
      await key(tester, LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(h.field('contrast'), '40');
      expect(h.words('contrast'), 'Current');
      expect(h.item('contrast').value, 32);
      expect(focused(tester), isFalse);
    });

    testWidgets('has the slider, the field and Set as one Tab stop each, with '
        'the ring around the thumb', (tester) async {
      await open(tester);
      await focus(tester);
      await key(tester, LogicalKeyboardKey.arrowRight);
      final ring = find.descendant(
        of: slider,
        matching: find.byType(FocusRing),
      );
      expect(tester.widget<FocusRing>(ring).focused, isTrue);
      expect(tester.getRect(ring), tester.getRect(thumb));
      expect(tester.getSize(ring), const Size(12, 12));
      bool within(Finder finder) => find
          .ancestor(
            of: find.byElementPredicate(
              (e) => e == FocusManager.instance.primaryFocus!.context,
            ),
            matching: finder,
          )
          .evaluate()
          .isNotEmpty;
      await key(tester, LogicalKeyboardKey.tab);
      expect(within(byKey('panel-value-field-contrast')), isTrue);
      await key(tester, LogicalKeyboardKey.tab);
      expect(within(set), isTrue);
      await key(tester, LogicalKeyboardKey.tab);
      expect(within(byKey('panel-value-minus-bright')), isTrue);
    });

    testWidgets('does not reach the shortcuts of the window', (tester) async {
      final fake = FakeProtocolService();
      await pumpApp(tester, fake);
      final container = appContainer(tester);
      container.read(commandPanelProvider.notifier).edit((_) => _panel);
      container.read(workspaceProvider.notifier).setNodes([
        node('1'),
        node('2'),
      ]);
      container.read(selectionProvider.notifier).set({'1', '2'});
      await tester.pumpAndSettle();
      await tester.tap(find.text('Panel'), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      await focus(tester);
      for (final modifier in [
        null,
        LogicalKeyboardKey.controlLeft,
        LogicalKeyboardKey.shiftLeft,
        LogicalKeyboardKey.altLeft,
      ]) {
        if (modifier != null) await tester.sendKeyDownEvent(modifier);
        for (final arrow in [
          LogicalKeyboardKey.arrowLeft,
          LogicalKeyboardKey.arrowRight,
          LogicalKeyboardKey.arrowUp,
          LogicalKeyboardKey.arrowDown,
        ]) {
          expect(await tester.sendKeyDownEvent(arrow), isTrue);
          expect(await tester.sendKeyRepeatEvent(arrow), isTrue);
          await tester.sendKeyUpEvent(arrow);
          await tester.pump();
        }
        if (modifier != null) await tester.sendKeyUpEvent(modifier);
      }
      await tester.pumpAndSettle();
      expect(focused(tester), isTrue);
      expect(fake.sentCommands, isEmpty);
      expect(container.read(selectionProvider), {'1', '2'});
      await key(tester, LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(container.read(selectionProvider), {'1', '2'});
      expect(
        findPanelItem(container.read(commandPanelProvider), 'contrast')!.value,
        32,
      );
    });
  });

  testWidgets('a screen reader hears the name, the state and the number, and '
      'steps by one', (tester) async {
    final semantics = tester.ensureSemantics();
    await open(tester);
    final node = tester.getSemantics(slider);
    expect(
      node,
      isSemantics(
        isSlider: true,
        isEnabled: true,
        label: 'Contrast, current',
        value: '40',
        increasedValue: '41',
        decreasedValue: '39',
        hasIncreaseAction: true,
        hasDecreaseAction: true,
      ),
    );
    node.owner!.performAction(node.id, SemanticsAction.increase);
    await tester.pumpAndSettle();
    expect(h.field('contrast'), '41');
    expect(h.item('contrast').value, 41);
    expect(
      tester.getSemantics(slider),
      isSemantics(label: 'Contrast, not sent, now 40', value: '41'),
    );
    expect(h.sent(), isEmpty);
    semantics.dispose();
  });

  testWidgets('the results of the find bar show the item as a slider', (
    tester,
  ) async {
    await open(tester);
    await focus(tester);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('panel-find-field')),
      'contrast',
    );
    await tester.pumpAndSettle();
    expect(slider, findsOneWidget);
    expect(byKey('panel-value-minus-contrast'), findsNothing);
  });
}
