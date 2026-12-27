import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/services/panasonic_protocol_service.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/command_panel.dart';
import 'package:projector_grid/features/workspace/domain/command_panel_edit.dart';
import 'package:projector_grid/features/workspace/domain/command_source.dart';
import 'package:projector_grid/features/workspace/domain/confirmation_policy.dart';
import 'package:projector_grid/features/workspace/domain/custom_command.dart';
import 'package:projector_grid/features/workspace/presentation/providers/app_settings_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/event_log_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/selection_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/command_library/command_library_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/app_dropdown.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/confirm_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/control_bar/confirm_send.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/control_bar/control_bar_parts.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/control_bar/panel_item_view.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/control_bar/panel_support_line.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/custom_tooltip.dart';

import '../helpers/app_fonts.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/panel_edit_harness.dart';
import '../helpers/provider_harness.dart';
import '../helpers/test_config_dir.dart';

/// One item of every kind.
const _panel = CommandPanel(
  page: 'p-1',
  pages: [
    PanelPage(
      id: 'p-1',
      name: 'Show',
      cards: [
        PanelCard(
          id: 'c-1',
          title: 'Kinds',
          icon: 'tune',
          items: [
            PanelItem(id: 'a', entry: 'auto-setup', osc: 'auto-setup'),
            PanelItem(id: 't', entry: 'quad-pixel-drive', osc: 'qpd'),
            PanelItem(
              id: 'b',
              entry: 'lens-memory-load',
              show: PanelShow.buttons,
              options: ['memory-1', 'memory-2'],
              osc: 'load',
            ),
            PanelItem(id: 'd', entry: 'lens-memory-save', osc: 'save'),
            PanelItem(
              id: 'v',
              entry: 'hlg-system-gamma',
              value: 120,
              osc: 'hlg',
            ),
            PanelItem(id: 's', entry: 'periphery-focus', osc: 'periphery'),
            PanelItem(
              id: 'r',
              raw: CustomCommand(
                id: '1',
                name: 'Mine',
                command: 'VXX:QPDI1=+00001',
              ),
            ),
          ],
        ),
      ],
    ),
  ],
);

/// RQ7 has everything here but Auto setup, which the RZ970 has and the RQ45K
/// has not. The RZ970 has none of the others.
const _rq7 = 'PT-RQ7';
const _rz = 'PT-RZ970';

/// Has the `rec-709` picture mode and not `user`.
const _noUser = 'PT-RZ570';
const _rq45 = 'PT-RQ45K';

/// For each kind: a model that takes it and one that does not.
const _models = {
  'a': (_rz, _rq45),
  't': (_rq7, _rz),
  'b': (_rq7, _rz),
  'd': (_rq7, _rz),
  'v': (_rq7, _rz),
  's': (_rq7, _rz),
};

/// The controls of each kind.
const _controls = {
  'a': ['panel-action-a'],
  't': ['panel-on-t', 'panel-off-t'],
  'b': ['panel-option-b-memory-1', 'panel-option-b-memory-2'],
  'd': ['panel-choice-d'],
  'v': [
    'panel-value-minus-v',
    'panel-value-field-v',
    'panel-value-plus-v',
    'panel-value-set-v',
  ],
  's': ['panel-step-minus-s', 'panel-step-plus-s'],
};

/// The Lens card of the approved board: the lens type over the lens throw
/// type, with what the user picked earlier.
CommandPanel _lensPanel({String? type, String? throwType}) => CommandPanel(
  page: 'p-1',
  pages: [
    PanelPage(
      id: 'p-1',
      name: 'Show',
      cards: [
        PanelCard(
          id: 'c-1',
          title: 'Lens',
          icon: 'lens',
          items: [
            PanelItem(id: 'type', entry: 'lens-type', pick: type),
            PanelItem(id: 'throw', entry: 'lens-throw-type', pick: throwType),
          ],
        ),
      ],
    ),
  ],
);

/// A dropdown of picture modes with [pick] stored.
CommandPanel _modes({String? pick}) => CommandPanel(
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
            PanelItem(id: 'm', entry: 'picture-mode', pick: pick, osc: 'mode'),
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

  /// Projectors 1 to n of [models], all selected.
  Future<void> select(WidgetTester tester, List<String> models) async {
    for (var i = 0; i < models.length; i++) {
      h.fake.pollResults['10.0.0.${i + 1}'] = (
        ProbeResult.online,
        telemetry(modelName: models[i]),
      );
    }
    h.container.read(workspaceProvider.notifier).setNodes([
      for (var i = 0; i < models.length; i++)
        node('${i + 1}').copyWith(name: models[i]),
    ]);
    h.container.read(selectionProvider.notifier).set({
      for (var i = 0; i < models.length; i++) '${i + 1}',
    });
    await tester.pumpAndSettle();
  }

  Future<void> open(
    WidgetTester tester, {
    CommandPanel panel = _panel,
    List<String> models = const [_rq7],
    ThemeData? theme,
  }) async {
    await h.pump(tester, panel: panel, theme: theme);
    await select(tester, models);
  }

  Finder byKey(String key) => find.byKey(ValueKey(key));
  Finder item(String id) => byKey('panel-item-$id');
  Finder line(String id) =>
      find.descendant(of: item(id), matching: find.byType(PanelSupportLine));
  String lineText(WidgetTester tester, String id) => tester
      .widget<Text>(find.descendant(of: line(id), matching: find.byType(Text)))
      .data!;

  /// Puts the mouse on [finder] long enough for its tooltip.
  Future<void> hover(WidgetTester tester, Finder finder) async {
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(tester.getCenter(finder));
    await tester.pumpAndSettle(const Duration(seconds: 1));
  }

  /// The rects of an item's controls, from the item's own corner.
  Map<String, Rect> rects(WidgetTester tester, String id) => {
    for (final key in _controls[id]!)
      key: tester.getRect(byKey(key)).shift(-tester.getTopLeft(item(id))),
  };

  Finder sendOf(String id) => find.descendant(
    of: byKey('panel-choice-$id'),
    matching: find.byType(CommandButton),
  );
  AppDropdown<String> dropdownOf(WidgetTester tester, String id) =>
      tester.widget<AppDropdown<String>>(
        find.descendant(
          of: byKey('panel-choice-$id'),
          matching: find.byType(AppDropdown<String>),
        ),
      );

  /// Whether the control at [key] can be used.
  bool enabled(WidgetTester tester, String key) {
    final widget = tester.widget(byKey(key));
    if (widget is CommandButton) return widget.onPressed != null;
    if (widget is TextField) return widget.enabled!;
    final send = tester.widget<CommandButton>(sendOf('d'));
    return send.onPressed != null || dropdownOf(tester, 'd').onChanged != null;
  }

  for (final MapEntry(key: id, value: (yes, no)) in _models.entries) {
    testWidgets('$id: no line when all take it, a count for part, disabled '
        'for none, and the control stays put', (tester) async {
      await open(tester, models: [yes, yes]);
      expect(line(id), findsNothing);
      final rest = rects(tester, id);
      for (final key in _controls[id]!) {
        expect(enabled(tester, key), isTrue, reason: key);
      }

      await select(tester, [yes, no]);
      expect(lineText(tester, id), 'Not supported by 1 of 2 projectors');
      expect(rects(tester, id), rest);
      for (final key in _controls[id]!) {
        expect(enabled(tester, key), isTrue, reason: key);
      }

      await select(tester, [no, no]);
      expect(lineText(tester, id), 'Not supported by the selected projectors');
      expect(rects(tester, id), rest);
      for (final key in _controls[id]!) {
        expect(enabled(tester, key), isFalse, reason: key);
      }

      await select(tester, [no]);
      expect(lineText(tester, id), 'Not supported by the selected projector');

      await select(tester, const []);
      expect(line(id), findsNothing);
      expect(rects(tester, id), rest);
    });
  }

  testWidgets('a raw item is never checked', (tester) async {
    await open(tester, models: [_rz]);
    expect(line('r'), findsNothing);
    await h.tap(tester, byKey('run-1'));
    expect(h.sent(), ['VXX:QPDI1=+00001']);
  });

  testWidgets('disabled controls take no click, key or focus', (tester) async {
    await open(tester, models: [_rz]);
    // Auto setup is the one item an RZ970 takes.
    await select(tester, [_rq45]);
    for (final key in _controls['a']!) {
      await h.tapInert(tester, byKey(key));
    }
    await select(tester, [_rz]);
    for (final id in ['t', 'b', 'd', 'v', 's']) {
      for (final key in _controls[id]!) {
        await h.tapInert(tester, byKey(key));
        final focus = FocusManager.instance.primaryFocus?.context;
        var inside = false;
        focus?.visitAncestorElements((e) {
          inside = e.widget.key == ValueKey('panel-item-$id');
          return !inside;
        });
        expect(inside, isFalse, reason: 'a click focused $key');
      }
    }
    expect(h.sent(), isEmpty);
    expect(find.byType(ConfirmDialog<bool>), findsNothing);
    expect(find.byType(MenuItemButton), findsNothing);
    expect(findPanelItem(h.panel, 'v')!.value, 120);

    // A walk of the whole bar by Tab never stops inside a disabled item.
    final visited = <String>{};
    for (var i = 0; i < 40; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      final context = FocusManager.instance.primaryFocus?.context;
      context?.visitAncestorElements((e) {
        final key = e.widget.key;
        if (key is ValueKey<String> && key.value.startsWith('panel-item-')) {
          visited.add(key.value.substring('panel-item-'.length));
          return false;
        }
        return true;
      });
    }
    expect(visited, {'a', 'r'});
  });

  for (final theme in [AppTheme.darkTheme, AppTheme.lightTheme]) {
    testWidgets('a switched-off number field is bordered like the buttons '
        'beside it, in the ${theme.brightness.name} theme', (tester) async {
      await open(tester, models: [_rz], theme: theme);

      final field = tester
          .widget<TextField>(byKey('panel-value-field-v'))
          .decoration!
          .disabledBorder!
          .borderSide;
      final minus = tester
          .widget<OutlinedButton>(
            find.descendant(
              of: byKey('panel-value-minus-v'),
              matching: find.byType(OutlinedButton),
            ),
          )
          .style!
          .side!
          .resolve({WidgetState.disabled})!;
      expect(field.color, minus.color);
      expect(field.width, minus.width);
    });
  }

  for (final (theme, amber) in [
    (AppTheme.darkTheme, const Color(0xFFF5B544)),
    (AppTheme.lightTheme, const Color(0xFF8A5300)),
  ]) {
    testWidgets('the line measures as the board draws it, in the '
        '${theme.brightness.name} theme', (tester) async {
      await open(tester, models: [_rq7, _rz], theme: theme);

      final control = tester.getRect(byKey('panel-on-t'));
      final whole = tester.getRect(line('t'));
      final icon = find.descendant(of: line('t'), matching: find.byType(Icon));
      final text = find.descendant(of: line('t'), matching: find.byType(Text));
      expect(whole.top, control.bottom);
      expect(tester.getRect(icon).size, const Size(14, 14));
      expect(tester.getRect(text).height, 16);
      // 6 px under the control: the line is 16 px high, the icon centred.
      expect(tester.getRect(text).top - control.bottom, 6);
      expect(tester.getRect(icon).top - control.bottom, 7);
      expect(tester.getRect(text).left - tester.getRect(icon).right, 6);
      expect(tester.getRect(icon).left, tester.getRect(item('t')).left);

      expect(tester.widget<Icon>(icon).icon, Icons.warning_amber_rounded);
      expect(tester.widget<Icon>(icon).color, amber);
      final style = tester.widget<Text>(text).style!;
      expect(style.color, amber);
      expect(style.fontSize, 11.5);
      expect(style.fontWeight, FontWeight.w600);
      final paragraph = tester.renderObject<RenderParagraph>(text);
      expect(paragraph.didExceedMaxLines, isFalse);
    });
  }

  testWidgets('the longest line fits a card', (tester) async {
    await open(tester, models: [_rz, _rz]);
    for (final id in _models.keys) {
      if (id == 'a') continue;
      final paragraph = tester.renderObject<RenderParagraph>(
        find.descendant(of: line(id), matching: find.byType(Text)),
      );
      expect(paragraph.didExceedMaxLines, isFalse, reason: id);
    }
  });

  testWidgets('the tooltip and a screen reader name who is skipped', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await open(tester, models: [_rq7, _rz, _rz]);

    expect(
      find.bySemanticsLabel(
        'Not supported by 2 of 3 projectors. Sent to 1; skipped on: '
        'RZ970 (10.0.0.2), RZ970 (10.0.0.3)',
      ),
      // One line under each item of the five kinds the RZ970 has not.
      findsNWidgets(5),
    );

    await hover(
      tester,
      find.descendant(of: line('t'), matching: find.byType(Text)),
    );
    final bubble = find.byType(TooltipBubble);
    for (final text in [
      'Sent to 1; skipped on:',
      'RZ970 (10.0.0.2)',
      'RZ970 (10.0.0.3)',
    ]) {
      expect(
        find.descendant(of: bubble, matching: find.text(text)),
        findsOneWidget,
      );
    }
    final mono = tester.widget<Text>(find.text('RZ970 (10.0.0.2)'));
    expect(mono.style!.fontFamily, 'IBM Plex Mono');
    handle.dispose();
  });

  testWidgets('the tooltip counts past ten', (tester) async {
    await open(tester, models: [for (var i = 0; i < 17; i++) _rz]);
    await hover(
      tester,
      find.descendant(of: line('t'), matching: find.byType(Text)),
    );
    expect(find.text('Skipped on:'), findsOneWidget);
    expect(find.text('RZ970 (10.0.0.10)'), findsOneWidget);
    expect(find.text('RZ970 (10.0.0.11)'), findsNothing);
    expect(find.text('and 7 more'), findsOneWidget);
  });

  testWidgets('buttons with some options missing disable only those nobody '
      'takes', (tester) async {
    const panel = CommandPanel(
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
                  id: 'm',
                  entry: 'picture-mode',
                  show: PanelShow.buttons,
                  options: ['standard', 'user', 'rec-709'],
                ),
              ],
            ),
          ],
        ),
      ],
    );
    bool on(String option) =>
        tester
            .widget<CommandButton>(byKey('panel-option-m-$option'))
            .onPressed !=
        null;
    await open(tester, panel: panel, models: ['PT-RQ35K', _noUser]);
    expect(
      lineText(tester, 'm'),
      'Some options not on the selected projectors',
    );
    expect([on('standard'), on('user'), on('rec-709')], [true, true, true]);
    final places = [
      for (final o in ['standard', 'user', 'rec-709'])
        tester.getRect(byKey('panel-option-m-$o')),
    ];

    await select(tester, [_noUser]);
    expect(lineText(tester, 'm'), 'Some options not on the selected projector');
    expect([on('standard'), on('user'), on('rec-709')], [true, false, true]);
    expect([
      for (final o in ['standard', 'user', 'rec-709'])
        tester.getRect(byKey('panel-option-m-$o')),
    ], places);

    await h.tap(tester, byKey('panel-option-m-rec-709'));
    expect(h.sent(), ['VPM:709']);
  });

  testWidgets('buttons none of which works are off, with the label dimmed', (
    tester,
  ) async {
    const panel = CommandPanel(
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
                  id: 'm',
                  entry: 'picture-mode',
                  show: PanelShow.buttons,
                  options: ['user'],
                ),
              ],
            ),
          ],
        ),
      ],
    );
    Color labelColor() => tester
        .widget<Text>(
          find.descendant(of: item('m'), matching: find.text('Picture mode')),
        )
        .style!
        .color!;
    await open(tester, panel: panel, models: ['PT-RQ35K']);
    final context = tester.element(item('m'));
    final on = labelColor();

    await select(tester, [_noUser, _noUser]);
    expect(lineText(tester, 'm'), 'Not supported by the selected projectors');
    expect(enabled(tester, 'panel-option-m-user'), isFalse);
    expect(labelColor(), isNot(on));
    expect(labelColor(), AppText.of(context).disabled);
  });

  group('a Choice dropdown', () {
    Future<List<String>> menu(WidgetTester tester) async {
      await h.tap(
        tester,
        find.descendant(
          of: byKey('panel-choice-m'),
          matching: find.byType(AppDropdown<String>),
        ),
      );
      final labels = [for (final e in dropdownOf(tester, 'm').items) e.label];
      expect(find.byType(MenuItemButton), findsAtLeastNWidgets(labels.length));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      return labels;
    }

    testWidgets('lists what at least one selected projector takes, in the '
        'catalog order', (tester) async {
      await open(tester, panel: _modes(), models: ['PT-RQ35K']);
      final rq = await menu(tester);
      expect(rq, contains('User'));
      expect(rq, isNot(contains('Rec.709')));

      await select(tester, [_noUser]);
      final rz = await menu(tester);
      expect(rz, contains('Rec.709'));
      expect(rz, isNot(contains('User')));

      await select(tester, ['PT-RQ35K', _noUser]);
      final both = await menu(tester);
      expect(both, containsAllInOrder(['Standard', 'User', 'Rec.709']));

      // Without a selection every option, as ever.
      await select(tester, const []);
      expect((await menu(tester)).length, greaterThanOrEqualTo(both.length));
    });

    testWidgets(
      'lists and sends a mode the series may work with, with no line',
      (tester) async {
        await open(
          tester,
          panel: _modes(pick: 'user'),
          models: ['PT-RZ770', 'PT-RZ770'],
        );

        expect([
          for (final e in dropdownOf(tester, 'm').items) e.label,
        ], contains('User'));
        expect(line('m'), findsNothing);
        await h.tap(tester, sendOf('m'));
        expect(h.sent(), ['VPM:USR']);
      },
    );

    testWidgets('leaves out the modes the list of a PT-RZ990 lacks', (
      tester,
    ) async {
      await open(tester, panel: _modes(), models: ['PT-RZ990', 'PT-RZ990']);

      final listed = await menu(tester);
      expect(listed, containsAll(['Cinema', 'Rec.709']));
      expect(listed, isNot(contains('User')));
      expect(line('m'), findsNothing);
      expect(tester.widget<CommandButton>(sendOf('m')).onPressed, isNotNull);
    });

    testWidgets('keeps a stored pick nobody takes, with send off and the '
        'list on', (tester) async {
      await open(
        tester,
        panel: _modes(pick: 'user'),
        models: [_noUser, _noUser],
      );

      expect(dropdownOf(tester, 'm').value, 'user');
      expect([
        for (final e in dropdownOf(tester, 'm').items) e.label,
      ], contains('User'));
      expect(dropdownOf(tester, 'm').onChanged, isNotNull);
      expect(tester.widget<CommandButton>(sendOf('m')).onPressed, isNull);
      expect(lineText(tester, 'm'), 'Not supported by the selected projectors');
      // The selection rewrote nothing.
      expect(findPanelItem(h.panel, 'm')!.pick, 'user');

      await h.tap(
        tester,
        find.descendant(
          of: byKey('panel-choice-m'),
          matching: find.byType(AppDropdown<String>),
        ),
      );
      await h.tap(tester, find.widgetWithText(MenuItemButton, 'Standard').last);
      expect(findPanelItem(h.panel, 'm')!.pick, 'standard');
      expect(line('m'), findsNothing);
      await h.tap(tester, sendOf('m'));
      expect(h.sent(), ['VPM:STD']);
    });

    testWidgets('is off, list and send, when nothing it offers is taken', (
      tester,
    ) async {
      final panel = CommandPanel(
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
                items: const [
                  PanelItem(id: 'm', entry: 'picture-mode', options: ['user']),
                ],
              ),
            ],
          ),
        ],
      );
      await open(tester, panel: panel, models: [_noUser, _noUser]);

      expect(dropdownOf(tester, 'm').onChanged, isNull);
      expect(tester.widget<CommandButton>(sendOf('m')).onPressed, isNull);
      expect(lineText(tester, 'm'), 'Not supported by the selected projectors');
      await h.tapInert(
        tester,
        find.descendant(
          of: byKey('panel-choice-m'),
          matching: find.byType(AppDropdown<String>),
        ),
      );
      expect(find.byType(MenuItemButton), findsNothing);
      for (var i = 0; i < 20; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        var inside = false;
        FocusManager.instance.primaryFocus?.context?.visitAncestorElements((e) {
          inside = e.widget.key == const ValueKey('panel-item-m');
          return !inside;
        });
        expect(inside, isFalse);
      }
      expect(h.sent(), isEmpty);
    });

    testWidgets('without a stored pick shows the first listed option', (
      tester,
    ) async {
      final panel = CommandPanel(
        page: 'p-1',
        pages: [
          PanelPage(
            id: 'p-1',
            name: 'Show',
            cards: [
              PanelCard(
                id: 'c-1',
                title: 'Lens',
                icon: 'lens',
                items: const [PanelItem(id: 'm', entry: 'gamma')],
              ),
            ],
          ),
        ],
      );
      await open(tester, panel: panel, models: [_rz, _rz]);
      expect(dropdownOf(tester, 'm').value, 'default');
      expect(findPanelItem(h.panel, 'm')!.pick, isNull);
    });

    testWidgets('a change of selection while its list is open is taken', (
      tester,
    ) async {
      await open(tester, panel: _modes(), models: ['PT-RQ35K']);
      await h.tap(
        tester,
        find.descendant(
          of: byKey('panel-choice-m'),
          matching: find.byType(AppDropdown<String>),
        ),
      );
      expect(find.widgetWithText(MenuItemButton, 'User'), findsWidgets);

      await select(tester, [_noUser]);
      expect(tester.takeException(), isNull);
      expect(findPanelItem(h.panel, 'm')!.pick, isNull);
      expect(h.sent(), isEmpty);
      expect([
        for (final e in dropdownOf(tester, 'm').items) e.label,
      ], isNot(contains('User')));
    });
  });

  group('the question', () {
    void askAlways() => h.container
        .read(appSettingsProvider.notifier)
        .setConfirmations(
          const ConfirmationPolicy().withDesktop(
            ConfirmGroup.customCommands,
            ConfirmWhen.always,
          ),
        );

    testWidgets('counts and names only who takes it, and the log names the '
        'rest', (tester) async {
      await open(tester, models: [_rq7, _rz, _rq7]);
      askAlways();
      await h.tap(tester, byKey('panel-on-t'));

      final dialog = find.byType(ConfirmDialog<bool>);
      expect(
        find.text('Quad Pixel Drive: On on 2 projectors?'),
        findsOneWidget,
      );
      final targets = tester.widget<ConfirmDialog<bool>>(dialog).targets;
      expect([for (final t in targets) t.address], ['10.0.0.1', '10.0.0.3']);

      await h.tap(
        tester,
        find.descendant(of: dialog, matching: find.text('On')),
      );
      expect(
        [for (final (ip, _) in h.fake.sentCommands) ip],
        ['10.0.0.1', '10.0.0.3'],
      );
      expect(
        [
          for (final e in h.container.read(eventLogProvider))
            if (e.message == 'Skipped: not supported') e.projectorIp,
        ],
        ['10.0.0.2'],
      );
    });

    /// A poll that reads [model] at projector 2.
    Future<void> pollSecond(WidgetTester tester, String model) async {
      h.fake.pollResults['10.0.0.2'] = (
        ProbeResult.online,
        telemetry(modelName: model),
      );
      await h.container.read(workspaceProvider.notifier).refreshNode('2');
      await tester.pumpAndSettle();
    }

    for (final (what, models, later) in [
      ('one it did not name takes it by then', [_rq7, _rz], _rq7),
      ('one it named stops taking it', [_rq7, _rq7], _rz),
    ]) {
      testWidgets('$what: the answer leaves it out', (tester) async {
        await open(tester, models: models);
        askAlways();
        await h.tap(tester, byKey('panel-on-t'));
        await pollSecond(tester, later);
        await h.tap(
          tester,
          find.descendant(
            of: find.byType(ConfirmDialog<bool>),
            matching: find.text('On'),
          ),
        );

        expect([for (final (ip, _) in h.fake.sentCommands) ip], ['10.0.0.1']);
        expect(
          [
            for (final e in h.container.read(eventLogProvider))
              if (e.message == 'Skipped: not supported') e.projectorIp,
          ],
          ['10.0.0.2'],
        );
      });
    }

    testWidgets('one that takes it is asked about as one projector', (
      tester,
    ) async {
      await open(tester, models: [_rz, _rq7]);
      askAlways();
      await h.tap(tester, byKey('panel-on-t'));
      expect(find.text('Quad Pixel Drive: On?'), findsOneWidget);
      expect(
        tester
            .widget<ConfirmDialog<bool>>(find.byType(ConfirmDialog<bool>))
            .subtitle,
        'PT-RQ7 (10.0.0.2)',
      );
    });

    testWidgets('a dangerous entry asks about those that take it', (
      tester,
    ) async {
      await open(tester, models: [_rq7, _rz, _rq7]);
      await h.tap(tester, sendOf('d'));
      final dialog = tester.widget<ConfirmDialog<bool>>(
        find.byType(ConfirmDialog<bool>),
      );
      expect(dialog.destructive, isTrue);
      expect(dialog.targets, hasLength(2));
      expect(h.sent(), isEmpty);
    });

    testWidgets('lens throw type under Lens lock: a locked one is tagged, and '
        'with all locked nothing is asked', (tester) async {
      await open(
        tester,
        panel: _lensPanel(throwType: 'normal'),
        models: [_rz, _rz],
      );
      askAlways();
      final ws = h.container.read(workspaceProvider.notifier);
      ws.setLensLocked(['1'], true, source: CommandSource.controlBar);
      await tester.pumpAndSettle();

      await h.tap(tester, sendOf('throw'));
      final question = tester.widget<ConfirmDialog<bool>>(
        find.byType(ConfirmDialog<bool>),
      );
      expect([for (final t in question.targets) t.locked], [true, false]);
      expect(question.details, isEmpty);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      ws.setLensLocked(['2'], true, source: CommandSource.controlBar);
      await tester.pumpAndSettle();
      await h.tap(tester, sendOf('throw'));
      expect(find.byType(ConfirmDialog<bool>), findsNothing);
      expect(h.sent(), isEmpty);
      expect([
        for (final e in h.container.read(eventLogProvider))
          if (e.message == 'Skipped: lens locked') e.projectorIp,
      ], hasLength(2));
    });

    testWidgets('nothing is asked when none takes it, and the log says why', (
      tester,
    ) async {
      await open(tester, models: [_rz, _rz]);
      askAlways();
      // The panel's controls are off here, so the send is called directly, as
      // one of them would call it.
      final element = tester.element(find.byType(PanelItemView).first);
      await sendWithConfirmation(
        element,
        element as WidgetRef,
        'PON',
        source: CommandSource.controlBar,
        takes: (_) => false,
      );
      await tester.pumpAndSettle();

      expect(find.byType(ConfirmDialog<bool>), findsNothing);
      expect(h.sent(), isEmpty);
      expect([
        for (final e in h.container.read(eventLogProvider))
          if (e.message == 'Skipped: not supported') e.projectorIp,
      ], hasLength(2));
    });
  });

  group('no line', () {
    testWidgets('in Edit mode', (tester) async {
      await open(tester, models: [_rz]);
      expect(find.byType(PanelSupportLine), findsWidgets);
      await h.edit(tester);
      expect(find.byType(PanelSupportLine), findsNothing);
      expect(
        tester.widget<CommandButton>(byKey('panel-on-t')).onPressed,
        isNotNull,
      );
    });

    testWidgets('in the Library\'s preview, which shows every option', (
      tester,
    ) async {
      await open(tester, models: [_rz]);
      final context = tester.element(byKey('panel-item-t'));
      showCommandLibrary(context);
      await tester.pumpAndSettle();
      await tester.tap(
        byKey('library-support-switch'),
        kind: PointerDeviceKind.mouse,
      );
      await tester.enterText(byKey('library-search'), 'quad pixel');
      await tester.pumpAndSettle();
      await h.tap(tester, byKey('library-row-quad-pixel-drive'));

      final preview = byKey('library-preview');
      expect(
        find.descendant(of: preview, matching: find.byType(PanelItemView)),
        findsOneWidget,
      );
      expect(
        find.descendant(of: preview, matching: find.byType(PanelSupportLine)),
        findsNothing,
      );
      expect(
        tester
            .widget<CommandButton>(
              find.descendant(
                of: preview,
                matching: byKey(
                  'panel-on-'
                  'library-preview',
                ),
              ),
            )
            .onPressed,
        isNotNull,
      );
    });
  });

  testWidgets('a find result has the line and the panel\'s own state', (
    tester,
  ) async {
    await open(tester, models: [_rz]);
    await h.tap(tester, byKey('panel-menu'));
    await h.tap(tester, byKey('panel-menu-search'));
    await tester.enterText(byKey('panel-find-field'), 'quad');
    await tester.pumpAndSettle();

    final found = byKey('panel-found-card-c-1');
    final note = find.descendant(
      of: found,
      matching: find.byType(PanelSupportLine),
    );
    expect(note, findsOneWidget);
    expect(
      tester
          .widget<CommandButton>(
            find.descendant(of: found, matching: byKey('panel-on-t')),
          )
          .onPressed,
      isNull,
    );
  });

  /// The colours one found name is drawn in: its found letters, and the rest.
  (Color, Color) nameColors(WidgetTester tester, String id) {
    final name = find.descendant(
      of: find.descendant(
        of: byKey('panel-found-card-c-1'),
        matching: item(id),
      ),
      matching: find.byWidgetPredicate((w) {
        if (w is! RichText) return false;
        var marked = false;
        w.text.visitChildren((span) => !(marked = span is WidgetSpan));
        return marked;
      }),
    );
    final mark = tester.widget<RichText>(
      find
          .descendant(
            of: find.descendant(
              of: name.first,
              matching: find.byType(DecoratedBox),
            ),
            matching: find.byType(RichText),
          )
          .first,
    );
    Color? rest;
    void walk(InlineSpan span, TextStyle above) {
      if (span is! TextSpan) return;
      final own = above.merge(span.style);
      if ((span.text ?? '').isNotEmpty) rest ??= own.color;
      for (final child in span.children ?? const <InlineSpan>[]) {
        walk(child, own);
      }
    }

    walk(tester.widget<RichText>(name.first).text, const TextStyle());
    return (mark.text.style!.color!, rest!);
  }

  for (final theme in [AppTheme.darkTheme, AppTheme.lightTheme]) {
    testWidgets('a find result dims the found letters of a switched-off name '
        'with the rest of it, in the ${theme.brightness.name} theme', (
      tester,
    ) async {
      await open(tester, models: [_rz], theme: theme);
      await h.tap(tester, byKey('panel-menu'));
      await h.tap(tester, byKey('panel-menu-search'));
      // A letter every name here has.
      await tester.enterText(byKey('panel-find-field'), 'e');
      await tester.pumpAndSettle();
      final found = theme.colorScheme.onSurface;

      // Every kind an RZ970 lacks: a toggle, buttons, a dropdown, a number
      // and a step.
      for (final id in ['t', 'b', 'd', 'v', 's']) {
        final (mark, rest) = nameColors(tester, id);
        expect(mark, rest, reason: id);
        expect(mark, isNot(found), reason: id);
      }
      // What works keeps them bright.
      for (final id in ['a', 'r']) {
        expect(nameColors(tester, id).$1, found, reason: id);
      }

      // An RQ45K lacks Auto setup: a name on a button.
      await select(tester, [_rq45]);
      final (mark, rest) = nameColors(tester, 'a');
      expect(mark, rest);
      expect(mark, isNot(found));
    });
  }

  group('the lens type items, the four selections of the approved board', () {
    const rq35 = 'PT-RQ35K';
    final all = [for (var i = 0; i < 8; i++) rq35, _rz, _rz, _rz, _rz];

    /// The options the open dropdown of item [id] lists.
    Future<List<String>> menuOf(WidgetTester tester, String id) async {
      await h.tap(
        tester,
        find.descendant(
          of: byKey('panel-choice-$id'),
          matching: find.byType(AppDropdown<String>),
        ),
      );
      final rows = [
        for (final row in find.byType(MenuItemButton).evaluate())
          tester
              .widget<Text>(
                find
                    .descendant(
                      of: find.byWidget(row.widget),
                      matching: find.byType(Text),
                    )
                    .first,
              )
              .data!,
      ];
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      return rows;
    }

    bool sends(WidgetTester tester, String id) =>
        tester.widget<CommandButton>(sendOf(id)).onPressed != null;
    bool opens(WidgetTester tester, String id) =>
        dropdownOf(tester, id).onChanged != null;

    testWidgets('8 RQ35K: every lens type, no throw type', (tester) async {
      await open(
        tester,
        panel: _lensPanel(type: 'et-d75le20'),
        models: all.sublist(0, 8),
      );
      expect(line('type'), findsNothing);
      expect(sends(tester, 'type'), isTrue);
      expect(await menuOf(tester, 'type'), [
        for (final n in [6, 8, 10, 20, 30, 40, 50, 90, 95]) 'ET-D75LE$n',
      ]);
      expect(
        lineText(tester, 'throw'),
        'Not supported by the selected projectors',
      );
      expect(sends(tester, 'throw'), isFalse);
      expect(opens(tester, 'throw'), isFalse);
    });

    testWidgets('2 RQ45K without a pick: the one lens they take', (
      tester,
    ) async {
      await open(tester, panel: _lensPanel(), models: const [_rq45, _rq45]);
      expect(line('type'), findsNothing);
      expect(dropdownOf(tester, 'type').value, 'et-d75le95');
      expect(sends(tester, 'type'), isTrue);
      expect(await menuOf(tester, 'type'), ['ET-D75LE95']);
      expect(
        lineText(tester, 'throw'),
        'Not supported by the selected projectors',
      );
      expect(sends(tester, 'throw'), isFalse);
      expect(opens(tester, 'throw'), isFalse);

      await h.tap(tester, sendOf('type'));
      expect(h.sent(), ['VXX:LNEI1=+00007']);
    });

    testWidgets('all 12: each item goes to those that take it', (tester) async {
      await open(
        tester,
        panel: _lensPanel(
          type: 'et-d75le20',
          throwType: 'ultra-short-throw-zoom',
        ),
        models: all,
      );
      expect(lineText(tester, 'type'), 'Not supported by 4 of 12 projectors');
      expect(lineText(tester, 'throw'), 'Not supported by 8 of 12 projectors');
      expect(sends(tester, 'type'), isTrue);
      expect(sends(tester, 'throw'), isTrue);

      await h.tap(tester, sendOf('throw'));
      expect(h.fake.sentCommands, [
        for (var i = 9; i <= 12; i++) ('10.0.0.$i', 'VXX:LNSI6=+00002'),
      ]);
      h.fake.sentCommands.clear();
      await h.tap(tester, sendOf('type'));
      expect(h.fake.sentCommands, [
        for (var i = 1; i <= 8; i++) ('10.0.0.$i', 'VXX:LNEI1=+00003'),
      ]);
    });

    testWidgets('a stored lens the projectors do not take is not sent', (
      tester,
    ) async {
      await open(
        tester,
        panel: _lensPanel(type: 'et-d75le20'),
        models: const [_rq45, _rq45],
      );
      expect(dropdownOf(tester, 'type').value, 'et-d75le20');
      expect(
        lineText(tester, 'type'),
        'Not supported by the selected projectors',
      );
      expect(sends(tester, 'type'), isFalse);
      expect(opens(tester, 'type'), isTrue);
      await h.tapInert(tester, sendOf('type'));
      expect(h.sent(), isEmpty);
    });
  });

  testWidgets('a change of selection rebuilds only the items it changes', (
    tester,
  ) async {
    // An RQ7 takes everything here but Auto setup.
    await open(tester, models: [_rq7, _rq7, _rz, _rq7]);
    final selection = h.container.read(selectionProvider.notifier);
    selection.set({'1', '4'});
    await tester.pumpAndSettle();

    final built = <String>[];
    debugOnRebuildDirtyWidget = (element, _) {
      final widget = element.widget;
      if (widget is PanelItemView) built.add(widget.item.id);
    };
    try {
      // Only Auto setup's answer changes: it counts all three now.
      selection.set({'1', '2', '4'});
      await tester.pumpAndSettle();
      expect(built, ['a']);

      // An RZ970 changes every item of the Library, not the raw one.
      built.clear();
      selection.set({'1', '2', '3', '4'});
      await tester.pumpAndSettle();
      expect(built.toSet(), {'a', 't', 'b', 'd', 'v', 's'});
    } finally {
      debugOnRebuildDirtyWidget = null;
    }
  });
}
