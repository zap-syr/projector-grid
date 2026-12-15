import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/confirm_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/focus_ring.dart';

import '../helpers/app_fonts.dart';
import '../helpers/focus_ring_probe.dart';
import '../helpers/test_config_dir.dart';

/// The two buttons of the question, found through their label.
Finder _cancelButton() => find.widgetWithText(TextButton, 'Cancel');
Finder _primaryButton() => find.widgetWithText(FilledButton, 'Apply');

/// A page with an `open` button and the key `I` that opens the same question,
/// so a test can open it by a mouse click or by the keyboard.
class _Host extends StatefulWidget {
  const _Host({this.kind = ConfirmActionKind.filled, this.guard = false});

  final ConfirmActionKind kind;
  final bool guard;

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  String result = 'none';

  Future<void> _open(BuildContext context) async {
    final value = await showDialog<String>(
      context: context,
      builder: (_) => ConfirmDialog<String>(
        icon: Icons.tune,
        title: 'Apply the change?',
        subtitle: 'It goes to every selected projector.',
        destructive: widget.kind == ConfirmActionKind.destructive,
        guardPresses: widget.guard,
        actions: [
          const ConfirmAction(label: 'Cancel', value: 'cancel'),
          ConfirmAction(label: 'Apply', value: 'apply', kind: widget.kind),
        ],
      ),
    );
    if (mounted) setState(() => result = value ?? 'null');
  }

  @override
  Widget build(BuildContext context) {
    return Builder(
      builder: (context) => CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.keyI): () => _open(context),
        },
        child: Focus(
          autofocus: true,
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // The main window always has a ring mounted (the view switch
                // in the toolbar), which is what keeps the "mouse pressed"
                // signal current when a click opens a question.
                const FocusRing(
                  focused: false,
                  radius: 0,
                  child: SizedBox(width: 1, height: 1),
                ),
                TextButton(
                  onPressed: () => _open(context),
                  child: const Text('open'),
                ),
                Text('result: $result'),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

Widget _app(Widget home, {ThemeData? theme, GlobalKey? boundary}) =>
    RepaintBoundary(
      key: boundary,
      child: MaterialApp(
        theme: theme ?? AppTheme.darkTheme,
        home: Scaffold(body: home),
      ),
    );

Future<void> _openByMouse(WidgetTester tester) async {
  await tester.tap(find.text('open'), kind: PointerDeviceKind.mouse);
  await tester.pumpAndSettle();
}

Future<void> _openByKey(WidgetTester tester) async {
  await tester.sendKeyEvent(LogicalKeyboardKey.keyI);
  await tester.pumpAndSettle();
}

Future<void> _key(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pumpAndSettle();
}

Future<void> _layoutCheck(WidgetTester tester) async {
  await tester.pumpWidget(_app(const _Host()));
  await _openByMouse(tester);
  final cancel = tester.getRect(_cancelButton());
  final primary = tester.getRect(_primaryButton());
  expect(cancel.height, 32);
  expect(primary.height, 32);
  // The 8 px gap between buttons and the dialog's own padding.
  expect(primary.left - cancel.right, 8);
  final card = tester.getRect(
    find
        .descendant(of: find.byType(Dialog), matching: find.byType(Material))
        .first,
  );
  expect(card.right - primary.right, 24);
  expect(card.bottom - primary.bottom, 20);
  // Showing the ring moves nothing.
  await _key(tester, LogicalKeyboardKey.tab);
  expect(tester.getRect(_cancelButton()), cancel);
  expect(tester.getRect(_primaryButton()), primary);
}

void main() {
  useTempConfigDir();

  setUpAll(loadAppFonts);

  for (final kind in [
    ConfirmActionKind.filled,
    ConfirmActionKind.destructive,
  ]) {
    group('${kind.name} primary', () {
      testWidgets('opened by a mouse click: focused, no ring', (tester) async {
        await tester.pumpWidget(_app(_Host(kind: kind)));
        await _openByMouse(tester);
        expect(hasFocusInside(tester, _primaryButton()), isTrue);
        expect(shownFocusRing(tester, _primaryButton()), isNull);
        expect(shownFocusRing(tester, _cancelButton()), isNull);
      });

      testWidgets('opened by a key: the ring is on the primary', (
        tester,
      ) async {
        await tester.pumpWidget(_app(_Host(kind: kind)));
        await _openByKey(tester);
        expect(hasFocusInside(tester, _primaryButton()), isTrue);
        expect(shownFocusRing(tester, _primaryButton()), isNotNull);
        expect(shownFocusRing(tester, _cancelButton()), isNull);
      });

      testWidgets('Tab moves the ring to Cancel and back, one at a time', (
        tester,
      ) async {
        await tester.pumpWidget(_app(_Host(kind: kind)));
        await _openByKey(tester);
        await _key(tester, LogicalKeyboardKey.tab);
        expect(hasFocusInside(tester, _cancelButton()), isTrue);
        expect(shownFocusRing(tester, _cancelButton()), isNotNull);
        expect(shownFocusRing(tester, _primaryButton()), isNull);
        await _key(tester, LogicalKeyboardKey.tab);
        expect(shownFocusRing(tester, _cancelButton()), isNull);
        expect(shownFocusRing(tester, _primaryButton()), isNotNull);
      });

      testWidgets(
        'after a mouse open, the first Tab shows the ring on Cancel',
        (tester) async {
          await tester.pumpWidget(_app(_Host(kind: kind)));
          await _openByMouse(tester);
          await _key(tester, LogicalKeyboardKey.tab);
          expect(shownFocusRing(tester, _cancelButton()), isNotNull);
          expect(shownFocusRing(tester, _primaryButton()), isNull);
        },
      );

      testWidgets('Enter answers with the primary, Escape with nothing', (
        tester,
      ) async {
        await tester.pumpWidget(_app(_Host(kind: kind)));
        await _openByKey(tester);
        await _key(tester, LogicalKeyboardKey.enter);
        expect(find.text('result: apply'), findsOneWidget);

        await _openByKey(tester);
        await _key(tester, LogicalKeyboardKey.escape);
        expect(find.byType(ConfirmDialog<String>), findsNothing);
        expect(find.text('result: null'), findsOneWidget);
      });

      testWidgets('Escape works after a mouse click took the focus away', (
        tester,
      ) async {
        await tester.pumpWidget(_app(_Host(kind: kind)));
        await _openByMouse(tester);
        await tester.tapAt(
          tester.getTopLeft(find.byType(Dialog)) + const Offset(8, 8),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pump();
        await _key(tester, LogicalKeyboardKey.escape);
        expect(find.byType(ConfirmDialog<String>), findsNothing);
      });
    });
  }

  testWidgets('the red primary keeps its error colours and rings in primary', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(const _Host(kind: ConfirmActionKind.destructive)),
    );
    await _openByKey(tester);
    final cs = AppTheme.darkTheme.colorScheme;
    final style = tester.widget<FilledButton>(_primaryButton()).style!;
    expect(style.backgroundColor!.resolve({}), cs.error);
    expect(style.foregroundColor!.resolve({}), cs.onError);
    // Hover and press keep the error-tinted overlays of the red button.
    expect(
      style.overlayColor!.resolve({WidgetState.hovered}),
      isNot(Colors.transparent),
    );
    expect(
      style.overlayColor!.resolve({WidgetState.focused}),
      Colors.transparent,
    );
    expect(shownFocusRing(tester, _primaryButton()), isNotNull);
  });

  testWidgets(
    'a question that guards presses shows no ring after a mouse open',
    (tester) async {
      await tester.pumpWidget(_app(const _Host(guard: true)));
      await _openByMouse(tester);
      // Past the double-click interval the buttons are live.
      await tester.pump(const Duration(seconds: 1));
      expect(hasFocusInside(tester, _primaryButton()), isTrue);
      expect(shownFocusRing(tester, _primaryButton()), isNull);
    },
  );

  // The face is 32 px on the desktop targets (compact density, shrink-wrapped
  // tap target); 40 px only exists on the default test platform.
  testWidgets('text, filled and red buttons are laid out as before the ring', (
    tester,
  ) async {
    await _layoutCheck(tester);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('the autofocused primary still shows hover on its face', (
    tester,
  ) async {
    final boundary = GlobalKey();
    await tester.pumpWidget(_app(const _Host(), boundary: boundary));
    await _openByMouse(tester);
    expect(hasFocusInside(tester, _primaryButton()), isTrue);

    Future<Color> faceColor() async {
      late Color color;
      await tester.runAsync(() async {
        final render =
            boundary.currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
        final image = await render.toImage();
        final bytes = (await image.toByteData())!;
        final r = tester.getRect(_primaryButton());
        // Left of the label, inside the face.
        final o =
            (r.center.dy.floor() * image.width + (r.left + 6).floor()) * 4;
        color = Color.fromARGB(
          bytes.getUint8(o + 3),
          bytes.getUint8(o),
          bytes.getUint8(o + 1),
          bytes.getUint8(o + 2),
        );
      });
      return color;
    }

    final rest = await faceColor();
    // The click that opened the question left the mouse pointer added.
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.moveTo(tester.getCenter(_primaryButton()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(await faceColor(), isNot(rest));
  });

  for (final theme in [AppTheme.darkTheme, AppTheme.lightTheme]) {
    testWidgets(
      'the ring around the primary is not cut by the dialog, ${theme.brightness.name}',
      (tester) async {
        tester.view.physicalSize = const Size(800, 600);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        final boundary = GlobalKey();
        await tester.pumpWidget(
          _app(const _Host(), theme: theme, boundary: boundary),
        );
        await _openByKey(tester);
        await _key(tester, LogicalKeyboardKey.tab);
        await _key(tester, LogicalKeyboardKey.tab);
        expect(shownFocusRing(tester, _primaryButton()), isNotNull);

        late ByteData bytes;
        late int width;
        await tester.runAsync(() async {
          final render =
              boundary.currentContext!.findRenderObject()!
                  as RenderRepaintBoundary;
          final image = await render.toImage();
          width = image.width;
          bytes = (await image.toByteData())!;
        });
        Color at(double x, double y) {
          final o = (y.floor() * width + x.floor()) * 4;
          return Color.fromARGB(
            bytes.getUint8(o + 3),
            bytes.getUint8(o),
            bytes.getUint8(o + 1),
            bytes.getUint8(o + 2),
          );
        }

        final r = tester.getRect(_primaryButton());
        final primary = theme.colorScheme.primary;
        // 2 to 4 px outside the face is the ring, on every side (3 px out
        // is the middle of the stroke); the gap and the face edge are not.
        expect(at(r.center.dx, r.top - 3), primary);
        expect(at(r.center.dx, r.bottom + 2.5), primary);
        expect(at(r.right + 2.5, r.center.dy), primary);
        expect(at(r.left - 3, r.center.dy), primary);
        expect(at(r.center.dx, r.bottom + 1), isNot(primary));
        expect(at(r.center.dx, r.bottom + 5), isNot(primary));
      },
    );
  }
}
