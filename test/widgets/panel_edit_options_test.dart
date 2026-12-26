import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/command_library/library_catalog.dart';
import 'package:projector_grid/features/workspace/domain/command_library/library_entry.dart';
import 'package:projector_grid/features/workspace/domain/command_panel.dart';
import 'package:projector_grid/features/workspace/domain/command_panel_edit.dart';
import 'package:projector_grid/features/workspace/presentation/providers/command_panel_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/app_dropdown.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/segmented_tabs.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/control_bar/panel_choice_buttons.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/control_bar/panel_options_form.dart';

import '../helpers/app_fonts.dart';
import '../helpers/panel_edit_harness.dart';
import '../helpers/test_config_dir.dart';

void main() {
  final configDir = useTempConfigDir();
  setUpAll(loadAppFonts);
  late PanelEditHarness h;
  setUp(() => h = PanelEditHarness(configDir));

  Finder key(String k) => find.byKey(ValueKey(k));

  const panel = CommandPanel(
    page: 'p-1',
    pages: [
      PanelPage(
        id: 'p-1',
        name: 'Show',
        cards: [
          PanelCard(
            id: 'c-1',
            title: 'Choices',
            items: [
              // Ten options of one number each.
              PanelItem(id: 'i-1', entry: 'lens-memory-load'),
              // Twelve.
              PanelItem(id: 'i-2', entry: 'shutter-fade-in'),
              // Nine long labels.
              PanelItem(id: 'i-3', entry: 'osd-position'),
              PanelItem(id: 'i-4', entry: 'quad-pixel-drive'),
            ],
          ),
        ],
      ),
    ],
  );

  Future<void> openOptions(WidgetTester tester, String id) async {
    await h.menu(tester, 'panel-item-menu-$id', 'options');
    await tester.pumpAndSettle();
  }

  Future<void> start(WidgetTester tester) async {
    await h.pump(tester, panel: panel);
    await h.edit(tester);
  }

  /// The Buttons segment of the open Options popover.
  bool buttonsOffered(WidgetTester tester, String id) => tester
      .widget<SegmentedTabs<PanelShow>>(key('panel-options-show-$id'))
      .tabs
      .firstWhere((t) => t.value == PanelShow.buttons)
      .enabled;

  String hint(WidgetTester tester, String id) =>
      tester.widget<Text>(key('panel-options-hint-$id')).data!;

  Future<void> untick(
    WidgetTester tester,
    String id,
    Iterable<String> opts,
  ) async {
    for (final o in opts) {
      await h.tap(tester, key('panel-options-tick-$id-$o'));
    }
  }

  List<String> optionIds(String entry) => [
    for (final o in (libraryEntryById(entry)!.kind as ChoiceKind).options) o.id,
  ];

  PanelItem item(String id) => [
    for (final c in h.panel.currentPage.cards)
      for (final i in c.items)
        if (i.id == id) i,
  ].single;

  testWidgets('the popover shows the choices as they are stored', (
    tester,
  ) async {
    await start(tester);
    await openOptions(tester, 'i-1');
    expect(find.text('Show as'), findsOneWidget);
    expect(find.text('Dropdown'), findsOneWidget);
    expect(find.text('Buttons'), findsOneWidget);
    expect(find.text('Options to show'), findsOneWidget);
    for (final o in optionIds('lens-memory-load')) {
      expect(key('panel-options-tick-i-1-$o'), findsOneWidget, reason: o);
    }
    expect(h.sent(), isEmpty);
  });

  testWidgets('an unticked option leaves the dropdown', (tester) async {
    await start(tester);
    List<String> listed() => [
      for (final i
          in tester
              .widget<AppDropdown<String>>(
                find.descendant(
                  of: key('panel-choice-i-1'),
                  matching: find.byType(AppDropdown<String>),
                ),
              )
              .items)
        i.value,
    ];
    final all = optionIds('lens-memory-load');
    expect(listed(), all);
    await openOptions(tester, 'i-1');
    await untick(tester, 'i-1', all.take(8));
    expect(item('i-1').show, PanelShow.dropdown);
    expect(listed(), all.skip(8));
    await h.tap(tester, key('panel-options-tick-i-1-${all.first}'));
    expect(listed(), [all.first, ...all.skip(8)]);
  });

  group('the Options of a number', () {
    const numbers = CommandPanel(
      page: 'p-1',
      pages: [
        PanelPage(
          id: 'p-1',
          name: 'Show',
          cards: [
            PanelCard(
              id: 'c-1',
              title: 'Numbers',
              items: [
                PanelItem(id: 'v', entry: 'contrast', value: 40, osc: 'v'),
                PanelItem(id: 'z', entry: 'digital-zoom', osc: 'z'),
              ],
            ),
          ],
        ),
      ],
    );

    Future<void> startNumbers(WidgetTester tester) async {
      await h.pump(tester, panel: numbers);
      await h.edit(tester);
    }

    testWidgets('hold Number and Slider only, saved at once and undone', (
      tester,
    ) async {
      await startNumbers(tester);
      final row = tester.getRect(key('panel-item-v'));
      await openOptions(tester, 'v');
      final strip = tester.getRect(key('panel-options-show-v'));
      expect(strip.size, const Size(PanelOptionsForm.width, 32));
      expect(find.text('Options to show'), findsNothing);
      expect(key('panel-options-hint-v'), findsNothing);
      expect(key('panel-value-minus-v'), findsOneWidget);

      await h.tap(tester, find.text('Slider'));
      expect(item('v').show, PanelShow.slider);
      expect(item('v').value, 40);
      expect(key('panel-value-slider-v'), findsOneWidget);
      expect(tester.getRect(key('panel-item-v')), row);
      expect(tester.getRect(key('panel-options-show-v')), strip);
      expect('${h.saved()}', contains('show: slider'));

      await h.tap(tester, find.text('Number'));
      expect(item('v').show, PanelShow.number);
      expect('${h.saved()}', isNot(contains('show:')));
      expect(h.sent(), isEmpty);
    });

    testWidgets('hold With Set and At once, saved at once and undone', (
      tester,
    ) async {
      await startNumbers(tester);
      final row = tester.getRect(key('panel-item-v'));
      await openOptions(tester, 'v');
      final show = tester.getRect(key('panel-options-show-v'));
      final send = tester.getRect(key('panel-options-send-v'));
      expect(send.size, show.size);
      expect(find.text('Send'), findsOneWidget);
      final form = tester.getRect(find.byType(PanelOptionsForm));
      // The window margin reckons with a label 2 px taller than it is.
      expect(
        PanelOptionsForm.heightFor(libraryEntryById('contrast')),
        form.height + 4,
      );
      expect(key('panel-options-send-hint-v'), findsNothing);
      expect(key('panel-value-set-v'), findsOneWidget);

      await h.tap(tester, find.text('At once'));
      expect(item('v').send, PanelSend.atOnce);
      expect(item('v').value, 40);
      expect(key('panel-value-set-v'), findsNothing);
      final hint = key('panel-options-send-hint-v');
      expect(
        tester.widget<Text>(hint).data,
        'Confirmations, if on, ask once per selection.',
      );
      // One line in its reserved place, and nothing moved.
      expect(tester.getSize(hint).height, PanelOptionsForm.hintHeight);
      expect(tester.getRect(hint).top, send.bottom + 6);
      expect(tester.getRect(find.byType(PanelOptionsForm)), form);
      expect(tester.getRect(key('panel-options-send-v')), send);
      expect(tester.getRect(key('panel-item-v')), row);
      expect('${h.saved()}', contains('send: atOnce'));

      await h.tap(tester, find.text('Slider'));
      expect(item('v').send, PanelSend.atOnce);

      await h.tap(tester, find.text('With Set'));
      expect(item('v').send, PanelSend.withSet);
      expect('${h.saved()}', isNot(contains('send:')));
      expect(h.sent(), isEmpty);
    });

    testWidgets('of a long range hold both hints', (tester) async {
      await startNumbers(tester);
      await openOptions(tester, 'z');
      expect(
        PanelOptionsForm.heightFor(libraryEntryById('digital-zoom')),
        tester.getSize(find.byType(PanelOptionsForm)).height + 4,
      );
      await h.tap(tester, find.text('At once'));
      expect(item('z').send, PanelSend.atOnce);
      expect(hint(tester, 'z'), 'Range too long for a slider.');
      expect(key('panel-options-send-hint-z'), findsOneWidget);
    });

    testWidgets('have Slider off for a long range, and say why', (
      tester,
    ) async {
      await startNumbers(tester);
      await openOptions(tester, 'z');
      expect(
        tester
            .widget<SegmentedTabs<PanelShow>>(key('panel-options-show-z'))
            .tabs
            .last
            .enabled,
        isFalse,
      );
      expect(hint(tester, 'z'), 'Range too long for a slider.');
      await h.tapInert(tester, find.text('Slider'));
      expect(item('z').show, isNot(PanelShow.slider));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(key('panel-options-show-z'), findsNothing);
    });
  });

  testWidgets('Options is off for an On / Off pair', (tester) async {
    await start(tester);
    await h.tap(tester, key('panel-item-menu-i-4'));
    expect(
      tester
          .widget<MenuItemButton>(
            find.descendant(
              of: key('panel-item-menu-i-4-options'),
              matching: find.byType(MenuItemButton),
            ),
          )
          .onPressed,
      isNull,
    );
  });

  testWidgets('Buttons are offered for lens memory 1 to 10 and saved', (
    tester,
  ) async {
    await start(tester);
    await openOptions(tester, 'i-1');
    expect(buttonsOffered(tester, 'i-1'), isTrue);
    expect(hint(tester, 'i-1'), isEmpty);

    await h.tap(tester, find.text('Buttons'));
    expect(item('i-1').show, PanelShow.buttons);
    expect(h.saved()['pages'][0]['cards'][0]['items'][0]['show'], 'buttons');

    await h.tap(tester, find.text('Dropdown'));
    expect(item('i-1').show, PanelShow.dropdown);
  });

  testWidgets('eleven ticked options turn Buttons off and say why', (
    tester,
  ) async {
    await start(tester);
    await openOptions(tester, 'i-2');
    // Twelve options: too many already.
    expect(buttonsOffered(tester, 'i-2'), isFalse);
    expect(hint(tester, 'i-2'), 'At most 10 buttons.');
    // A click on the off segment changes nothing.
    await h.tapInert(tester, find.text('Buttons'));
    expect(item('i-2').show, PanelShow.dropdown);
    await untick(tester, 'i-2', optionIds('shutter-fade-in').take(1));
    expect(buttonsOffered(tester, 'i-2'), isFalse, reason: 'eleven ticked');
    expect(hint(tester, 'i-2'), 'At most 10 buttons.');

    await untick(tester, 'i-2', optionIds('shutter-fade-in').skip(1).take(1));
    expect(buttonsOffered(tester, 'i-2'), isTrue, reason: 'ten ticked');
    expect(hint(tester, 'i-2'), isEmpty);
    expect(item('i-2').options, hasLength(10));
    expect(
      h.saved()['pages'][0]['cards'][0]['items'][1]['options'],
      hasLength(10),
    );
  });

  testWidgets('seven long labels turn Buttons off, six turn it on', (
    tester,
  ) async {
    await start(tester);
    await openOptions(tester, 'i-3');
    final all = optionIds('osd-position');
    expect(all.length, 9);
    // Nine, then eight, then seven ticked.
    await untick(tester, 'i-3', all.take(2));
    expect(buttonsOffered(tester, 'i-3'), isFalse, reason: 'seven');
    expect(hint(tester, 'i-3'), 'Fits 2 per row: pick 6 or fewer.');
    await untick(tester, 'i-3', all.skip(2).take(1));
    expect(buttonsOffered(tester, 'i-3'), isTrue, reason: 'six');
    expect(hint(tester, 'i-3'), isEmpty);
  });

  testWidgets('a name that needs a whole row is told as one per row', (
    tester,
  ) async {
    await start(tester);
    final all = optionIds('gamma');
    final long = [
      for (final o in (libraryEntryById('gamma')!.kind as ChoiceKind).options)
        if (o.label.startsWith('HDR ST2084-')) o.id,
    ];
    expect(long, isNotEmpty);
    final six = [...long, ...all.where((id) => !long.contains(id))].take(6);
    h.container
        .read(commandPanelProvider.notifier)
        .edit(
          (_) => CommandPanel(
            page: 'p-1',
            pages: [
              PanelPage(
                id: 'p-1',
                name: 'Show',
                cards: [
                  PanelCard(
                    id: 'c-1',
                    title: 'Choices',
                    items: [
                      PanelItem(
                        id: 'i-5',
                        entry: 'gamma',
                        show: PanelShow.buttons,
                        options: six.toList(),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        );
    await tester.pumpAndSettle();
    await openOptions(tester, 'i-5');
    expect(hint(tester, 'i-5'), 'Fits 1 per row: pick 6 or fewer.');
  });

  testWidgets('the hint line holds its place whether it speaks or not', (
    tester,
  ) async {
    await start(tester);
    await openOptions(tester, 'i-2');
    final withHint = tester.getRect(key('panel-options-hint-i-2'));
    final form = tester.getSize(find.byType(SegmentedTabs<PanelShow>));
    await untick(tester, 'i-2', optionIds('shutter-fade-in').take(2));
    expect(hint(tester, 'i-2'), isEmpty);
    expect(tester.getRect(key('panel-options-hint-i-2')), withHint);
    expect(tester.getSize(find.byType(SegmentedTabs<PanelShow>)), form);
  });

  testWidgets('the last ticked option cannot be unticked', (tester) async {
    await start(tester);
    await openOptions(tester, 'i-3');
    final all = optionIds('osd-position');
    await untick(tester, 'i-3', all.skip(1));
    expect(item('i-3').options, [all.first]);
    await h.tap(tester, key('panel-options-tick-i-3-${all.first}'));
    expect(item('i-3').options, [all.first]);
  });

  testWidgets('ticking every option again stores no subset', (tester) async {
    await start(tester);
    await openOptions(tester, 'i-1');
    final all = optionIds('lens-memory-load');
    await untick(tester, 'i-1', all.take(2));
    expect(item('i-1').options, hasLength(8));
    await untick(tester, 'i-1', all.take(2));
    expect(item('i-1').options, isNull);
  });

  testWidgets('a ticked subset stored as Buttons draws only those buttons', (
    tester,
  ) async {
    await start(tester);
    await openOptions(tester, 'i-1');
    await h.tap(tester, find.text('Buttons'));
    await untick(tester, 'i-1', optionIds('lens-memory-load').skip(3));
    // Close the popover; the card shows three buttons now.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(PanelChoiceButtons), findsOneWidget);
    expect(
      tester
          .widget<PanelChoiceButtons>(find.byType(PanelChoiceButtons))
          .options,
      hasLength(3),
    );
    expect(h.sent(), isEmpty);
  });

  testWidgets('shown as Buttons, a tick that would break the rule is off and '
      'the hint says why; the item stays Buttons', (tester) async {
    await start(tester);
    h.container
        .read(commandPanelProvider.notifier)
        .edit(
          (p) => setItemOptions(
            setItemShow(p, 'i-3', PanelShow.buttons),
            'i-3',
            optionIds('osd-position').take(6).toList(),
          ),
        );
    await tester.pumpAndSettle();
    await openOptions(tester, 'i-3');
    expect(item('i-3').show, PanelShow.buttons);
    // Seven long labels do not fit two to a row: the seventh tick is off.
    final seventh = key(
      'panel-options-tick-i-3-${optionIds('osd-position')[6]}',
    );
    expect(hint(tester, 'i-3'), 'Fits 2 per row: pick 6 or fewer.');
    await h.tapInert(tester, seventh);
    expect(item('i-3').options, hasLength(6));
    expect(item('i-3').show, PanelShow.buttons);
    // Unticking is free, and the ticks come back with room.
    await h.tap(
      tester,
      key('panel-options-tick-i-3-${optionIds('osd-position')[0]}'),
    );
    expect(item('i-3').options, hasLength(5));
    expect(item('i-3').show, PanelShow.buttons);
    expect(hint(tester, 'i-3'), isEmpty);
  });

  testWidgets('shown as a Dropdown, every option can be ticked', (
    tester,
  ) async {
    await start(tester);
    await openOptions(tester, 'i-3');
    final all = optionIds('osd-position');
    await untick(tester, 'i-3', all.take(3));
    await untick(tester, 'i-3', all.take(3));
    expect(item('i-3').options, isNull);
    expect(item('i-3').show, PanelShow.dropdown);
  });

  testWidgets('a tick that adds a row of buttons does not move the popover', (
    tester,
  ) async {
    await start(tester);
    h.container
        .read(commandPanelProvider.notifier)
        .edit(
          (p) => setItemOptions(
            setItemShow(p, 'i-3', PanelShow.buttons),
            'i-3',
            optionIds('osd-position').take(2).toList(),
          ),
        );
    await tester.pumpAndSettle();
    final itemBefore = tester.getRect(key('panel-item-i-3'));
    await openOptions(tester, 'i-3');
    final formBefore = tester.getRect(find.byType(PanelOptionsForm));
    // Two long labels fill one row of two: the third starts another.
    await h.tap(
      tester,
      key('panel-options-tick-i-3-${optionIds('osd-position')[2]}'),
    );
    expect(
      tester.getRect(key('panel-item-i-3')).height,
      greaterThan(itemBefore.height),
      reason: 'the item grew',
    );
    expect(tester.getRect(find.byType(PanelOptionsForm)), formBefore);
  });

  testWidgets('a tick that cannot be used wears the disabled colours', (
    tester,
  ) async {
    await start(tester);
    h.container
        .read(commandPanelProvider.notifier)
        .edit(
          (p) => setItemOptions(
            setItemShow(p, 'i-3', PanelShow.buttons),
            'i-3',
            optionIds('osd-position').take(6).toList(),
          ),
        );
    await tester.pumpAndSettle();
    await openOptions(tester, 'i-3');
    final off = key('panel-options-tick-i-3-${optionIds('osd-position')[6]}');
    final on = key('panel-options-tick-i-3-${optionIds('osd-position')[0]}');
    final t = AppText.of(tester.element(off));
    Color? labelColor(Finder row) => tester
        .widget<Text>(
          find.descendant(of: row, matching: find.byType(Text)).first,
        )
        .style
        ?.color;
    Color? boxEdge(Finder row, Set<WidgetState> states) =>
        (Theme.of(
                  tester.element(
                    find.descendant(of: row, matching: find.byType(Checkbox)),
                  ),
                ).checkboxTheme.side
                as WidgetStateProperty<BorderSide?>?)
            ?.resolve(states)
            ?.color;
    expect(labelColor(off), t.disabled);
    expect(labelColor(on), isNot(t.disabled));
    expect(boxEdge(off, {WidgetState.disabled}), t.disabled);
    final box = tester.widget<Checkbox>(
      find.descendant(of: off, matching: find.byType(Checkbox)),
    );
    expect(box.onChanged, isNull, reason: 'no click, no focus');
  });

  testWidgets('the popover stays where it opened while a tick takes rows off '
      'an item at the end of a scrolled bar', (tester) async {
    await h.pump(
      tester,
      panel: CommandPanel(
        page: 'p-1',
        pages: [
          PanelPage(
            id: 'p-1',
            name: 'Show',
            cards: [
              PanelCard(
                id: 'c-1',
                title: 'Fill',
                items: [
                  for (var i = 0; i < 14; i++)
                    PanelItem(id: 'f-$i', entry: 'quad-pixel-drive'),
                ],
              ),
              const PanelCard(
                id: 'c-2',
                title: 'Lens',
                items: [
                  // Three rows of one button; two buttons without the longest.
                  PanelItem(
                    id: 'i-5',
                    entry: 'lens-throw-type',
                    show: PanelShow.buttons,
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
    tester.view.physicalSize = const Size(800, 600);
    await tester.pumpAndSettle();
    await h.edit(tester);
    final scroll = Scrollable.of(tester.element(key('panel-item-i-5')))
        .position;
    scroll.jumpTo(scroll.maxScrollExtent);
    await tester.pumpAndSettle();
    final extent = scroll.maxScrollExtent;
    expect(extent, greaterThan(0));
    final height = tester.getSize(key('panel-item-i-5')).height;

    await openOptions(tester, 'i-5');
    final form = tester.getRect(find.byType(PanelOptionsForm));
    final row = tester.getCenter(
      key('panel-options-tick-i-5-ultra-short-throw-zoom'),
    );
    await h.tap(tester, key('panel-options-tick-i-5-ultra-short-throw-zoom'));
    expect(tester.getSize(key('panel-item-i-5')).height, lessThan(height));
    expect(tester.getRect(find.byType(PanelOptionsForm)), form);
    expect(scroll.pixels, extent);

    // The same place still ticks the same option.
    await tester.tapAt(row, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(find.byType(PanelOptionsForm), findsOneWidget);
    expect(tester.getSize(key('panel-item-i-5')).height, height);

    // Closed, the bar is as long as its cards again.
    await tester.tapAt(row, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(PanelOptionsForm), findsNothing);
    expect(scroll.maxScrollExtent, lessThan(extent));
    expect(scroll.pixels, scroll.maxScrollExtent);
  });

  testWidgets('the hint is one caption line', (tester) async {
    await start(tester);
    await openOptions(tester, 'i-3');
    final box = tester.getSize(key('panel-options-hint-i-3'));
    expect(box.height, PanelOptionsForm.hintHeight);
    await untick(tester, 'i-3', optionIds('osd-position').take(2));
    expect(hint(tester, 'i-3'), isNotEmpty);
    expect(tester.getSize(key('panel-options-hint-i-3')).height, 16);
  });
}
