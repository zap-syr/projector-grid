// UI-R-165: at 800 x 600 a control in a Brightness dialog's scrolling body
// that takes keyboard focus ends clear of both scroll fades (a slider with its
// scale row under it), and a click or an already clear stop never scrolls.
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/projector_node.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/brightness/brightness_parts.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/brightness/multi_brightness_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/brightness_control_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/dialog_parts.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/scroll_fade.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/step_buttons.dart';

import '../helpers/app_fonts.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/test_config_dir.dart';

const _fade = ScrollFade.defaultExtent;

ProjectorNode _node(int n) => ProjectorNode(
  id: 'n$n',
  name: 'PT-RZ34K',
  ipAddress: '192.168.0.$n',
  x: 0,
  y: 0,
  connectionStatus: ConnectionStatus.connected,
  powerStatus: PowerStatus.on,
);

void main() {
  useTempConfigDir();
  setUpAll(loadAppFonts);

  late FakeProtocolService fake;

  setUp(() => fake = FakeProtocolService());

  // User 1 with a Max light output the units do not share (Mixed).
  void seed(String ip, {required int max}) {
    fake.rawResponsesByIp[ip] = {
      'QVX:OPEI1': 'OPEI1=+00101',
      'QVX:LOPI2': 'LOPI2=+00500',
      'QVX:LOPI3': 'LOPI3=+${max.toString().padLeft(5, '0')}',
    };
  }

  Future<void> open(
    WidgetTester tester,
    ThemeData theme, {
    required bool multi,
  }) async {
    tester.view.physicalSize = const Size(800, 600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final Widget dialog;
    if (multi) {
      seed('192.168.0.1', max: 800);
      seed('192.168.0.2', max: 900);
      dialog = MultiBrightnessDialog(nodes: [_node(1), _node(2)]);
    } else {
      fake.rawResponses.addAll({
        'QVX:OPEI1': 'OPEI1=+00101',
        'QVX:LOPI2': 'LOPI2=+00500',
        'QVX:LOPI3': 'LOPI3=+00800',
      });
      dialog = BrightnessControlDialog(node: _node(1));
    }
    await tester.pumpWidget(
      ProviderScope(
        // The root scope of the test app, not a nested one.
        // ignore: riverpod_lint/scoped_providers_should_specify_dependencies
        overrides: [protocolServiceProvider.overrideWithValue(fake)],
        child: MaterialApp(
          theme: theme,
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) => dialog,
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'), kind: PointerDeviceKind.mouse);
    await tester.pump();
    for (var t = 0; t < 600; t += 50) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> tab(WidgetTester tester) async {
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.pump();
  }

  ScrollableState? bodyScrollable() {
    final node = FocusManager.instance.primaryFocus;
    final context = node?.context;
    return context == null ? null : Scrollable.maybeOf(context);
  }

  ScrollableState bodyOf(WidgetTester tester) => tester.state<ScrollableState>(
    find.descendant(
      of: find.byType(DialogScrollBody),
      matching: find.byType(Scrollable),
    ),
  );

  Rect viewportRect(ScrollableState s) {
    final box = s.context.findRenderObject()! as RenderBox;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  /// The part of the focused control's slider card that must be clear too:
  /// the scale row under a slider.
  Rect? scaleRectOfFocus(WidgetTester tester) {
    final context = FocusManager.instance.primaryFocus!.context!;
    Element? slider;
    context.visitAncestorElements((e) {
      if (e.widget is PercentSlider) {
        slider = e;
        return false;
      }
      return true;
    });
    final found = slider;
    if (found == null) return null;
    final scale = find.descendant(
      of: find.byElementPredicate((e) => identical(e, found)),
      matching: find.byType(BrightnessScale),
    );
    return tester.getRect(scale);
  }

  /// Why the focused stop is not clear of the fades, or null when it is.
  String? unclear(WidgetTester tester) {
    final scrollable = bodyScrollable();
    if (scrollable == null) return null;
    final node = FocusManager.instance.primaryFocus!;
    final view = viewportRect(scrollable);
    final box = node.rect;
    final position = scrollable.position;
    final moreAbove = position.pixels > position.minScrollExtent + 0.5;
    final moreBelow = position.pixels < position.maxScrollExtent - 0.5;
    final scale = scaleRectOfFocus(tester);
    final bottom = scale == null || scale.bottom < box.bottom
        ? box.bottom
        : scale.bottom;
    if (moreAbove && box.top < view.top + _fade) {
      return 'top ${box.top} is under the top fade (viewport ${view.top})';
    }
    if (moreBelow && bottom > view.bottom - _fade) {
      return 'bottom $bottom is under the bottom fade (viewport ${view.bottom})';
    }
    if (box.top < view.top || bottom > view.bottom) {
      return 'outside the viewport $view';
    }
    return null;
  }

  Future<List<String>> tabThrough(WidgetTester tester) async {
    final problems = <String>[];
    final seen = <FocusNode>{};
    for (var i = 0; i < 40; i++) {
      await tab(tester);
      final node = FocusManager.instance.primaryFocus;
      if (node == null || !seen.add(node)) break;
      final why = unclear(tester);
      if (why != null) problems.add('stop $i (${node.context!.widget}): $why');
    }
    expect(seen.length, greaterThan(8), reason: 'walked the body and footer');
    return problems;
  }

  for (final (name, theme) in [
    ('dark', AppTheme.darkTheme),
    ('light', AppTheme.lightTheme),
  ]) {
    group(name, () {
      testWidgets('multi dialog: Tab onto Max light output at 800 x 600 '
          'scrolls the slider and its scale clear of the fade', (tester) async {
        await open(tester, theme, multi: true);
        // Mode tile, - / + and slider of Light output, then Max light output.
        FocusNode? max;
        for (var i = 0; i < 40 && max == null; i++) {
          await tab(tester);
          final context = FocusManager.instance.primaryFocus?.context;
          if (context == null) break;
          final card = find.ancestor(
            of: find.byElementPredicate((e) => identical(e, context)),
            matching: find.byType(PercentSlider),
          );
          if (card.evaluate().isEmpty) continue;
          final title = tester.widget<PercentSlider>(card.first).title;
          if (title == 'Max light output') {
            max = FocusManager.instance.primaryFocus;
          }
        }
        expect(max, isNotNull, reason: 'Tab reaches Max light output');
        expect(unclear(tester), isNull);
      });

      testWidgets('multi dialog: every Tab stop ends clear of both fades '
          'at 800 x 600', (tester) async {
        await open(tester, theme, multi: true);
        expect(await tabThrough(tester), isEmpty);
      });

      testWidgets('single dialog: every Tab stop ends clear of both fades '
          'at 800 x 600', (tester) async {
        await open(tester, theme, multi: false);
        expect(await tabThrough(tester), isEmpty);
      });

      for (final multi in [true, false]) {
        final which = multi ? 'multi' : 'single';

        testWidgets('$which dialog: a stop already clear does not scroll', (
          tester,
        ) async {
          await open(tester, theme, multi: multi);
          await tab(tester);
          final scrollable = bodyOf(tester);
          final position = scrollable.position;
          expect(position.maxScrollExtent, greaterThan(0));
          // Park the Light output buttons mid-viewport, then focus one by key.
          final plus = find.byType(StepButton).at(1);
          final view = viewportRect(scrollable);
          position.jumpTo(
            (position.pixels + tester.getCenter(plus).dy - view.center.dy)
                .clamp(0, position.maxScrollExtent),
          );
          await tester.pump();
          final before = position.pixels;
          expect(before, greaterThan(0));
          final focus = Focus.of(tester.element(find.byType(StepButton).at(1)));
          focus.requestFocus();
          await tester.pump();
          await tester.pump();
          expect(position.pixels, before);
        });

        testWidgets('$which dialog: a mouse click on a control half under '
            'the fade does not scroll', (tester) async {
          await open(tester, theme, multi: multi);
          await tab(tester);
          final scrollable = bodyOf(tester);
          final position = scrollable.position;
          // Max light output's - button, its lower half under the bottom fade.
          final button = find.byType(StepButton).at(2);
          final view = viewportRect(scrollable);
          position.jumpTo(
            position.pixels +
                tester.getRect(button).bottom -
                (view.bottom - 12),
          );
          await tester.pump();
          final before = position.pixels;
          expect(before, greaterThan(0));
          expect(before, lessThan(position.maxScrollExtent));
          expect(
            tester.getRect(button).bottom,
            greaterThan(view.bottom - _fade),
          );
          await tester.tapAt(
            Offset(tester.getCenter(button).dx, view.bottom - 6),
            kind: PointerDeviceKind.mouse,
          );
          await tester.pump();
          await tester.pump();
          expect(position.pixels, before);
        });
      }
    });
  }
}
