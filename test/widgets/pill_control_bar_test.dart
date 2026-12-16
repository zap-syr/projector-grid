import 'dart:convert';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/services/panasonic_protocol_service.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/card_arrange.dart';
import 'package:projector_grid/features/workspace/presentation/providers/custom_commands_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/selection_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/arrange/arrange_grid_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/app_dropdown.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/dashed_border.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/control_bar.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/control_bar/control_bar_parts.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/control_bar/power_card.dart';

import '../helpers/app_fonts.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/focus_ring_probe.dart';
import '../helpers/provider_harness.dart';
import '../helpers/test_config_dir.dart';
import '../helpers/workspace_button_ring.dart';

/// The control bar's buttons, dropdowns and slots are pills: radius half their
/// 36 px height, their focus ring one gap further out. Their boxes stay where
/// they were; only the value inside a dropdown moves, 2 px right.
const double _pill = ControlBarMetrics.commandButtonHeight / 2;
const double _ringGap = 2;

/// Boxes measured on `345bb24` (every radius 10 there), the bar 344 px wide,
/// in a 1280 x 1600 window.
const _generalRects = <String, Rect>{
  'power button 0': Rect.fromLTWH(1026.0, 70.0, 110.5, 36.0),
  'power button 1': Rect.fromLTWH(1144.5, 70.0, 110.5, 36.0),
  'power button 2': Rect.fromLTWH(1026.0, 121.0, 110.5, 36.0),
  'power button 3': Rect.fromLTWH(1144.5, 121.0, 110.5, 36.0),
  'power button 4': Rect.fromLTWH(1026.0, 172.0, 110.5, 36.0),
  'power button 5': Rect.fromLTWH(1144.5, 172.0, 110.5, 36.0),
  'input dropdown': Rect.fromLTWH(962.0, 281.0, 222.69878768920898, 36.0),
  'input Set': Rect.fromLTWH(
    1192.698787689209,
    281.0,
    62.301212310791016,
    36.0,
  ),
  'test pattern Off': Rect.fromLTWH(962.0, 934.0, 93.0, 36.0),
  'slot 0': Rect.fromLTWH(1061.0, 934.0, 44.0, 36.0),
  'slot 1': Rect.fromLTWH(1111.0, 934.0, 44.0, 36.0),
  'slot 2': Rect.fromLTWH(1161.0, 934.0, 44.0, 36.0),
  'slot 3': Rect.fromLTWH(1211.0, 934.0, 44.0, 36.0),
  'pattern dropdown': Rect.fromLTWH(962.0, 980.0, 222.69878768920898, 36.0),
  'pattern Show': Rect.fromLTWH(
    1192.698787689209,
    980.0,
    62.301212310791016,
    36.0,
  ),
};

/// The Input dropdown's first list row, open (the list is the theme's menu).
const _menuFirstRow = Rect.fromLTWH(968.0, 323.0, 202.69878768920898, 36.0);

/// The Arrange in grid dialog's order dropdown (a field-shaped one) in a
/// 1200 x 900 window.
const _dialogDropdownRect = Rect.fromLTRB(301.0, 527.0, 599.0, 567.0);

/// The custom tab, one command.
const _addCommandRect = Rect.fromLTWH(949.0, 135.0, 319.0, 36.0);
const _runRect = Rect.fromLTWH(
  1144.309492111206,
  75.5,
  74.69050788879395,
  36.0,
);

/// Where the picked value starts in each control bar dropdown on the base: the
/// field's 12 px inset, the text field's own 4 px. The pill takes 14.
const _baseInputValueX = 978.0;
const _basePatternValueX = 1004.0;
const _basePatternPictureX = 974.0;

Finder _command(String label, {bool? tonal}) => find.byWidgetPredicate(
  (w) =>
      w is CommandButton &&
      w.label == label &&
      (tonal == null || w.tonal == tonal),
);

/// The Material button a [CommandButton] builds.
Finder _buttonOf(Finder command) => find.descendant(
  of: command,
  matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
);

/// The corner radius of what a button paints.
double _faceRadius(WidgetTester tester, Finder button) {
  final material = tester.widget<Material>(
    find.descendant(of: button, matching: find.byType(Material)).first,
  );
  final shape = material.shape! as RoundedRectangleBorder;
  return shape.borderRadius.resolve(TextDirection.ltr).topLeft.x;
}

/// The radius the hover and press splash of a button is cut to.
double _splashRadius(WidgetTester tester, Finder button) {
  final ink = tester.widget<InkWell>(
    find.descendant(of: button, matching: find.byType(InkWell)).first,
  );
  final shape = ink.customBorder as RoundedRectangleBorder?;
  if (shape != null) {
    return shape.borderRadius.resolve(TextDirection.ltr).topLeft.x;
  }
  return ink.borderRadius!.resolve(TextDirection.ltr).topLeft.x;
}

double _borderRadius(WidgetTester tester, Finder dropdown) {
  final decorator = find.descendant(
    of: dropdown,
    matching: find.byType(InputDecorator),
  );
  final border =
      tester.widget<InputDecorator>(decorator).decoration.enabledBorder!
          as OutlineInputBorder;
  return border.borderRadius.resolve(TextDirection.ltr).topLeft.x;
}

/// Where the value text of [dropdown] starts.
double _valueX(WidgetTester tester, Finder dropdown) => tester
    .getTopLeft(
      find.descendant(of: dropdown, matching: find.byType(EditableText)),
    )
    .dx;

void main() {
  setUpAll(loadAppFonts);
  final configDir = useTempConfigDir();
  pinTraditionalHighlight();

  late FakeProtocolService fake;

  setUp(() {
    fake = FakeProtocolService()
      ..pollResults['10.0.0.1'] = (ProbeResult.online, telemetry());
  });

  /// The bar on the right of a tall window with the first projector selected,
  /// one favourite (slot 0) and one custom command.
  Future<void> pumpBar(WidgetTester tester) async {
    File('${configDir().path}/test_pattern_favorites.json')
        .writeAsStringSync(jsonEncode(['OTS:87', null, null, null]));
    tester.view.physicalSize = const Size(1280, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [protocolServiceProvider.overrideWithValue(fake)],
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          home: const Scaffold(
            body: Row(
              children: [
                Expanded(child: SizedBox()),
                ControlBar(),
              ],
            ),
          ),
        ),
      ),
    );
    final container = ProviderScope.containerOf(
      tester.element(find.byType(ControlBar)),
    );
    container.listen(workspaceProvider, (_, _) {});
    container.listen(selectionProvider, (_, _) {});
    container.read(customCommandsProvider.notifier).add('Dynamic', 'OSH:1');
    container.read(workspaceProvider.notifier).setNodes([node('1')]);
    container.read(selectionProvider.notifier).set({'1'});
    await tester.pumpAndSettle();
  }

  Future<void> openTab(WidgetTester tester, String tab) async {
    await tester.tap(find.text(tab), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
  }

  Finder inputDropdown() => find.byType(AppDropdown<String>).first;
  Finder patternDropdown() => find.byType(AppDropdown<String>).last;
  Finder slot(int i) => find.byKey(ValueKey('favorite-slot-$i'));
  Finder powerButton(int i) => _buttonOf(
    find
        .descendant(
          of: find.byType(PowerCard),
          matching: find.byType(CommandButton),
        )
        .at(i),
  );
  Finder addCommand() => find.byKey(const ValueKey('add-custom-command'));

  Map<String, Rect> generalBoxes(WidgetTester tester) => {
    for (var i = 0; i < 6; i++)
      'power button $i': tester.getRect(powerButton(i)),
    'input dropdown': tester.getRect(inputDropdown()),
    'input Set': tester.getRect(_buttonOf(_command('Set', tonal: true).first)),
    'test pattern Off': tester.getRect(
      find.byKey(const ValueKey('test-pattern-off')),
    ),
    for (var i = 0; i < 4; i++) 'slot $i': tester.getRect(slot(i)),
    'pattern dropdown': tester.getRect(patternDropdown()),
    'pattern Show': tester.getRect(
      _buttonOf(_command('Show', tonal: true).first),
    ),
  };

  final windows = TargetPlatformVariant.only(TargetPlatform.windows);

  group('layout', () {
    testWidgets('every general tab button, dropdown and slot keeps its rect', (
      tester,
    ) async {
      await pumpBar(tester);
      expect(generalBoxes(tester), _generalRects);
    }, variant: windows);

    testWidgets('Add command and Run keep their rects', (tester) async {
      await pumpBar(tester);
      await openTab(tester, 'Custom');
      expect(tester.getRect(addCommand()), _addCommandRect);
      expect(tester.getRect(_buttonOf(_command('Run').first)), _runRect);
    }, variant: windows);

    testWidgets('the dropdown value and its picture sit 2 px further in', (
      tester,
    ) async {
      await pumpBar(tester);
      expect(_valueX(tester, inputDropdown()), _baseInputValueX + 2);
      expect(_valueX(tester, patternDropdown()), _basePatternValueX + 2);
      final picture = find.descendant(
        of: patternDropdown(),
        matching: find.byType(SvgPicture),
      );
      expect(tester.getTopLeft(picture.first).dx, _basePatternPictureX + 2);
    }, variant: windows);

    testWidgets('the open list keeps its rect under the pill', (tester) async {
      await pumpBar(tester);
      await tester.tap(inputDropdown(), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(tester.getRect(find.byType(MenuItemButton).first), _menuFirstRow);
      expect(tester.getRect(inputDropdown()), _generalRects['input dropdown']);
    }, variant: windows);
  });

  group('shape', () {
    testWidgets('command buttons, Set, Show and Off are pills', (tester) async {
      await pumpBar(tester);
      final buttons = [
        for (var i = 0; i < 6; i++) powerButton(i),
        _buttonOf(_command('Set', tonal: true).first),
        _buttonOf(_command('Show', tonal: true).first),
        _buttonOf(find.byKey(const ValueKey('test-pattern-off'))),
      ];
      for (final button in buttons) {
        expect(_faceRadius(tester, button), _pill);
        // Hover and press are cut to the same shape: no square highlight.
        expect(_splashRadius(tester, button), _pill);
      }
    }, variant: windows);

    testWidgets('a filled favourite slot and Run are pills', (tester) async {
      await pumpBar(tester);
      final filled = find.descendant(
        of: slot(0),
        matching: find.byType(OutlinedButton),
      );
      expect(_faceRadius(tester, filled), _pill);
      expect(_splashRadius(tester, filled), _pill);
      await openTab(tester, 'Custom');
      final run = _buttonOf(_command('Run').first);
      expect(_faceRadius(tester, run), _pill);
      expect(_splashRadius(tester, run), _pill);
    }, variant: windows);

    testWidgets('the control bar dropdowns are pills, closed and open', (
      tester,
    ) async {
      await pumpBar(tester);
      expect(_borderRadius(tester, inputDropdown()), _pill);
      expect(_borderRadius(tester, patternDropdown()), _pill);
      await tester.tap(inputDropdown(), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(_borderRadius(tester, inputDropdown()), _pill);
      await tester.tapAt(const Offset(10, 10), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      await openTab(tester, 'System');
      final pickers = find.byType(AppDropdown<String>);
      expect(pickers, findsWidgets);
      for (var i = 0; i < pickers.evaluate().length; i++) {
        expect(_borderRadius(tester, pickers.at(i)), _pill);
      }
    }, variant: windows);

    testWidgets('the empty favourite slots are dashed pills', (tester) async {
      await pumpBar(tester);
      for (var i = 1; i < 4; i++) {
        final dashed = tester.widget<DashedBorder>(
          find.descendant(of: slot(i), matching: find.byType(DashedBorder)),
        );
        expect(dashed.radius, _pill);
        final ink = tester.widget<InkWell>(
          find.descendant(of: slot(i), matching: find.byType(InkWell)),
        );
        expect(ink.borderRadius, BorderRadius.circular(_pill));
      }
    }, variant: windows);

    testWidgets('Add command is a dashed pill', (tester) async {
      await pumpBar(tester);
      await openTab(tester, 'Custom');
      final dashed = tester.widget<DashedBorder>(
        find.ancestor(of: addCommand(), matching: find.byType(DashedBorder)),
      );
      expect(dashed.radius, _pill);
      expect(
        tester.widget<InkWell>(addCommand()).borderRadius,
        BorderRadius.circular(_pill),
      );
    }, variant: windows);
  });

  group('focus ring', () {
    testWidgets('a command button, Set, Off and a filled slot are ringed', (
      tester,
    ) async {
      await pumpBar(tester);
      final targets = [
        powerButton(0),
        _buttonOf(_command('Set', tonal: true).first),
        _buttonOf(find.byKey(const ValueKey('test-pattern-off'))),
        find.descendant(of: slot(0), matching: find.byType(OutlinedButton)),
      ];
      for (final button in targets) {
        await expectRingedButton(
          tester,
          button,
          radius: _pill,
          face: Size(tester.getSize(button).width, 36),
        );
      }
    }, variant: windows);

    testWidgets('Run is ringed', (tester) async {
      await pumpBar(tester);
      await openTab(tester, 'Custom');
      final run = _buttonOf(_command('Run').first);
      await expectRingedButton(tester, run, radius: _pill);
    }, variant: windows);

    testWidgets('an empty slot and Add command wear a ring one gap round', (
      tester,
    ) async {
      await pumpBar(tester);
      await tabOnto(tester, slot(1));
      var ring = shownFocusRing(tester, slot(1));
      expect(ring, isNotNull);
      expect(ring!.radius + ring.distance, _pill + _ringGap);
      expect(tester.getSize(slot(1)), const Size(44, 36));

      await openTab(tester, 'Custom');
      await tabOnto(tester, addCommand());
      ring = shownFocusRing(tester, addCommand());
      expect(ring, isNotNull);
      expect(ring!.radius + ring.distance, _pill + _ringGap);
    }, variant: windows);
  });

  group('dialog dropdown', () {
    testWidgets('keeps its field shape and its 12 px inset', (tester) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [protocolServiceProvider.overrideWithValue(fake)],
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: Scaffold(
              body: Consumer(
                builder: (context, ref, _) => TextButton(
                  onPressed: () => showArrangeGridDialog(context, {'1', '2'}),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      );
      final container = ProviderScope.containerOf(
        tester.element(find.text('open')),
      );
      container.read(workspaceProvider.notifier).setNodes([
        node('1', ip: '192.168.0.21', x: 40, y: 40),
        node('2', ip: '192.168.0.22', x: 240, y: 40),
      ]);
      container.read(selectionProvider.notifier).set({'1', '2'});
      await tester.tap(find.text('open'), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      final order = find.byType(AppDropdown<GridOrder>);
      expect(order, findsOneWidget);
      expect(tester.getRect(order), _dialogDropdownRect);
      expect(_borderRadius(tester, order), 10);
      expect(_valueX(tester, order) - tester.getTopLeft(order).dx, 16);
    }, variant: windows);
  });
}
