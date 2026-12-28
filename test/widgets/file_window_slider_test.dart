import 'dart:async';
import 'dart:ui' show SemanticsAction;

import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/services/native_file_dialog.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/geometry_modes.dart';
import 'package:projector_grid/features/workspace/domain/projector_node.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/brightness/multi_brightness_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/brightness_control_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/color_correction_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/file_window_guard.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/edge_blending/black_level_state.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/edge_blending/edge_blending_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/geometry_correction_dialog.dart';

import '../helpers/app_fonts.dart';
import '../helpers/blend_replies.dart';
import '../helpers/fake_file_window.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/test_config_dir.dart';

const _ms = Duration(milliseconds: 1);

ProjectorNode _node(int n) => ProjectorNode(
  id: '$n',
  name: 'PRJ-0$n',
  ipAddress: '10.0.0.$n',
  x: n * 200,
  y: 0,
  connectionStatus: ConnectionStatus.connected,
  powerStatus: PowerStatus.on,
);

final _one = [_node(1)];
final _two = [_node(1), _node(2)];

const _linkedPair = 'Edge Blending of a linked pair';

typedef _Scene = ({Widget dialog, Map<String, String> replies, String? tab});

/// Every dialog with sliders, in each state that shows other ones. A value a
/// projector does not say reads as 0 there.
final _scenes = <String, _Scene>{
  'Brightness': (
    dialog: BrightnessControlDialog(node: _one.single),
    replies: const {'QVX:OPEI1': 'OPEI1=+00101'},
    tab: null,
  ),
  'Brightness of several': (
    dialog: MultiBrightnessDialog(nodes: _two),
    replies: const {'QVX:OPEI1': 'OPEI1=+00101'},
    tab: null,
  ),
  'Brightness of several, mixed': (
    dialog: MultiBrightnessDialog(nodes: _two),
    replies: const {
      'QVX:OPEI1': 'OPEI1=+00101',
      '10.0.0.2 QVX:LOPI2': 'LOPI2=+00300',
      '10.0.0.2 QVX:LOPI3': 'LOPI3=+00700',
    },
    tab: null,
  ),
  'Color Matching': (
    dialog: ColorCorrectionDialog(node: _one.single),
    replies: const {
      'QVX:CMAI0': 'CMAI0=+00001',
      'QMR': '2040,0100,0000',
      'QMG': '0000,2048,0000',
      'QMB': '0000,0000,2048',
    },
    tab: null,
  ),
  'Color Temperature': (
    dialog: ColorCorrectionDialog(node: _one.single),
    replies: const {'QVX:CMAI0': 'CMAI0=+00000', 'QTE': '05600'},
    tab: 'Color Temperature',
  ),
  'White balance': (
    dialog: ColorCorrectionDialog(node: _one.single),
    replies: const {
      'QVX:CMAI0': 'CMAI0=+00000',
      'QTE': '04',
      'QHR': '138',
      'QHG': '128',
      'QHB': '117',
      // Typed: closer to 0 than a drag can put them.
      'QOR': '130',
      'QOG': '127',
      'QOB': '148',
    },
    tab: 'Color Temperature',
  ),
  for (final m in [
    GeometryMode.keystone,
    GeometryMode.curved,
    GeometryMode.corner,
  ])
    'Geometry, ${m.label}': (
      dialog: GeometryCorrectionDialog(node: _one.single),
      replies: {
        for (final (key, _) in [
          ...keystoneResetRegisters,
          ...curvedResetRegisters,
        ])
          'QVX:$key': '$key=+00000',
        'QVX:GMMI0': 'GMMI0=${m.protocolValue}',
        'QVX:GMKS0': 'GMKS0=+02.0',
        'QVX:GMCS0': 'GMCS0=+02.0',
        'QVX:GMKS8': 'GMKS8=+02.4',
        'QVX:GMFIF': 'GMFIF=+00001',
        'QVX:GMFI5': 'GMFI5=+00007',
      },
      tab: null,
    ),
  'Edge Blending': (
    dialog: EdgeBlendingDialog(nodes: _one),
    replies: const {},
    tab: null,
  ),
  // The facing edges hold different values.
  _linkedPair: (
    dialog: EdgeBlendingDialog(nodes: _two),
    replies: const {'10.0.0.2 QVX:ELWI0': 'ELWI0=+00100'},
    tab: null,
  ),
  // With values that were set apart elsewhere.
  'Black Level, interlocked': (
    dialog: EdgeBlendingDialog(nodes: _one),
    replies: {
      // Every level is read: nothing is written for one that is not.
      for (final slot in LevelSlot.values) slot.query: '000,000,000,000',
      'QJI': '009,010,020,030',
      'QVX:${LevelSlot.nonOverlapped.interlockKey}':
          '${LevelSlot.nonOverlapped.interlockKey}=+00001',
    },
    tab: 'Black Level',
  ),
};

/// A press on a slider that is down when a file window has closed is cancelled,
/// and Flutter's slider ends a drag then as if it had been let go.
void main() {
  useTempConfigDir();
  setUpAll(loadAppFonts);

  late FakeProtocolService fake;
  late FakeFileWindows windows;

  Future<void> pump(WidgetTester tester, _Scene scene) async {
    windows = FakeFileWindows();
    fake = FakeProtocolService()
      ..rawResponses.addAll({
        // A slider on a number that was not read sends nothing.
        ...zeroBlendReplies(),
        'QID': 'PT-RQ25K',
        'QVX:LOPI2': 'LOPI2=+00500',
        'QVX:LOPI3': 'LOPI3=+00900',
        'QVX:EDBI0': 'EDBI0=+00001',
        'QGL': '1',
        'QGR': '1',
        'QVX:ELWI0': 'ELWI0=+00192',
        'QVX:ERWI0': 'ERWI0=+00192',
      });
    for (final MapEntry(:key, :value) in scene.replies.entries) {
      if (key.startsWith('10.')) {
        final [ip, query] = key.split(' ');
        (fake.rawResponsesByIp[ip] ??= {})[query] = value;
      } else {
        fake.rawResponses[key] = value;
      }
    }
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [protocolServiceProvider.overrideWithValue(fake)],
        child: FileWindowGuard(
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: const Scaffold(body: Text('Home')),
          ),
        ),
      ),
    );
    unawaited(
      showDialog<void>(
        context: tester.element(find.text('Home')),
        builder: (_) => scene.dialog,
      ),
    );
    // Some of them pulse while they load.
    Future<void> settle() async {
      for (var i = 0; i < 10; i++) {
        await tester.pump(_ms * 100);
      }
    }

    await settle();
    if (scene.tab case final tab?) {
      await tester.tap(find.text(tab).first);
      await settle();
    }
  }

  /// All that went to a projector and is no query.
  List<(String, String)> sent() => [
    for (final (ip, cmd) in fake.sentRaw)
      if (!cmd.startsWith('Q')) (ip, cmd),
  ];

  List<Finder> sliders(WidgetTester tester) => [
    for (final e in find.byType(Slider).evaluate())
      if ((e.widget as Slider).onChanged != null)
        find.byElementPredicate((other) => identical(other, e)),
  ];

  /// What the dialog shows: the thumbs and every text.
  List<Object> shown(WidgetTester tester) => [
    for (final s in tester.widgetList<Slider>(find.byType(Slider))) s.value,
    for (final t in tester.widgetList<RichText>(find.byType(RichText)))
      t.text.toPlainText(),
    for (final f in tester.widgetList<EditableText>(find.byType(EditableText)))
      f.controller.text,
  ];

  /// A place on the track away from the thumb.
  Offset beside(WidgetTester tester, Finder slider) {
    final s = tester.widget<Slider>(slider);
    final at = (s.value - s.min) / (s.max - s.min);
    final track = tester.getRect(slider);
    return Offset(
      track.left + track.width * (at < 0.5 ? at + 0.2 : at - 0.2),
      track.center.dy,
    );
  }

  Future<TestGesture> press(WidgetTester tester, Finder slider) async {
    await tester.ensureVisible(slider);
    await tester.pump();
    final press = await tester.startGesture(
      beside(tester, slider),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump(_ms * 150);
    return press;
  }

  void open() => unawaited(runWindowsDialogScript(r'$dialog.ShowDialog()'));

  Future<void> end(WidgetTester tester) async {
    for (final w in windows.opened) {
      w.end();
    }
    await tester.pump(const Duration(seconds: 3));
  }

  for (final MapEntry(key: name, value: scene) in _scenes.entries) {
    testWidgets('$name: a slider that was pressed as the file window closed '
        'sends nothing and goes back', (tester) async {
      await pump(tester, scene);
      final before = shown(tester);
      final all = sliders(tester);
      expect(all, isNotEmpty);
      for (final (i, slider) in all.indexed) {
        for (final dragged in [false, true]) {
          open();
          final mouse = await press(tester, slider);
          if (dragged) {
            await mouse.moveBy(const Offset(9, 0));
            await mouse.moveBy(const Offset(9, 0));
            await tester.pump();
          }
          expect(shown(tester), isNot(before), reason: 'slider $i');
          windows.opened.last.answer(null);
          await tester.pump(_ms * 20);
          expect(shown(tester), before, reason: 'slider $i, $dragged');
          await mouse.moveBy(const Offset(9, 0));
          await mouse.up();
          // Past every debounce too.
          await tester.pump(const Duration(seconds: 1));
          expect(sent(), isEmpty, reason: 'slider $i, $dragged');
          expect(shown(tester), before, reason: 'slider $i, $dragged');
        }
      }
      await end(tester);
    });

    testWidgets('$name: a slider that is let go sends', (tester) async {
      await pump(tester, scene);
      for (final (i, slider) in sliders(tester).indexed) {
        fake.sentRaw.clear();
        final mouse = await press(tester, slider);
        await mouse.moveBy(const Offset(9, 0));
        await mouse.up();
        await tester.pump(const Duration(seconds: 1));
        expect(sent(), isNotEmpty, reason: 'slider $i');
      }
      await end(tester);
    });
  }

  testWidgets('$_linkedPair: what is set after a cancelled Width sends '
      'nothing of it to either projector', (tester) async {
    await pump(tester, _scenes[_linkedPair]!);
    Finder row(String key) => find.byKey(ValueKey('edge-$key'));
    Finder sliderOf(String key) =>
        find.descendant(of: row(key), matching: find.byType(Slider));
    Finder fieldOf(String key) =>
        find.descendant(of: row(key), matching: find.byType(EditableText));
    String width(String key) =>
        tester.widget<EditableText>(fieldOf(key)).controller.text;
    List<String> sentStart() => [
      for (final (ip, cmd) in sent()) '$ip ${cmd.split(':').first}',
    ];

    open();
    final mouse = await press(tester, sliderOf('right-width'));
    windows.opened.last.answer(null);
    await tester.pump(const Duration(seconds: 1));
    await mouse.up();
    expect(width('right-width'), '192');

    await (await press(tester, sliderOf('right-start'))).up();
    await tester.pump(const Duration(seconds: 1));
    expect(sentStart(), ['10.0.0.1 VER']);
    fake.sentRaw.clear();

    // On the other projector, on its own: its Width field sends what it shows
    // when the focus has passed through it.
    await tester.tap(find.text('Linked with B Left'));
    await tester.pump();
    await tester.tap(find.text('10.0.0.2').last);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(fieldOf('left-width'));
    await tester.pump();
    await tester.tap(fieldOf('left-start'));
    await tester.pump(const Duration(seconds: 1));
    expect(sent(), isEmpty);
    await (await press(tester, sliderOf('left-start'))).up();
    await tester.pump(const Duration(seconds: 1));
    expect(sentStart(), ['10.0.0.2 VEL']);
    await end(tester);
  });

  testWidgets('a drag let go after a cancelled one sends its value, and an '
      'accessibility action does so in the time itself', (tester) async {
    final semantics = tester.ensureSemantics();
    await pump(tester, _scenes['Brightness']!);
    final slider = sliders(tester).first;
    open();
    final mouse = await press(tester, slider);
    windows.opened.last.answer(null);
    await tester.pump(_ms * 20);
    await mouse.up();

    final node = find.semantics
        .byPredicate(
          (n) => n.getSemanticsData().hasAction(SemanticsAction.increase),
        )
        .first;
    tester.semantics.increase(node);
    await tester.pump();
    expect(sent(), hasLength(1));

    await tester.pump(const Duration(seconds: 1));
    fake.sentRaw.clear();
    await (await press(tester, slider)).up();
    await tester.pump();
    expect(sent(), hasLength(1));
    await end(tester);
    semantics.dispose();
  });
}
