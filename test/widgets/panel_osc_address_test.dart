import 'dart:async';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/command_library/library_catalog.dart';
import 'package:projector_grid/features/workspace/domain/command_panel.dart';
import 'package:projector_grid/features/workspace/domain/command_panel_edit.dart';
import 'package:projector_grid/features/workspace/domain/custom_command.dart';
import 'package:projector_grid/features/workspace/domain/log_event.dart';
import 'package:projector_grid/features/workspace/domain/panel_osc_reference.dart';
import 'package:projector_grid/features/workspace/presentation/providers/command_panel_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/event_log_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/selection_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/confirm_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/scroll_fade.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/control_bar.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/control_bar/panel_options_form.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/control_bar/panel_osc_form.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/panel/panel_icon_grid.dart';

import '../helpers/app_fonts.dart';
import '../helpers/app_harness.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/focus_ring_probe.dart';
import '../helpers/panel_edit_harness.dart';
import '../helpers/press_guard.dart';
import '../helpers/provider_harness.dart';
import '../helpers/test_config_dir.dart';

const _longName = 'front-of-house-left-tower-back-color-2';

/// One item of every kind, then a second page.
const _panel = CommandPanel(
  page: 'p-1',
  pages: [
    PanelPage(
      id: 'p-1',
      name: 'Show',
      cards: [
        PanelCard(
          id: 'c-1',
          title: 'All',
          items: [
            PanelItem(
              id: 'choice',
              entry: 'picture-mode',
              label: 'Look',
              show: PanelShow.buttons,
              options: ['cinema', 'dynamic'],
              osc: 'picture-mode',
            ),
            PanelItem(id: 'toggle', entry: 'freeze', osc: 'freeze'),
            PanelItem(id: 'action', entry: 'auto-setup', osc: 'auto-setup'),
            PanelItem(id: 'number', entry: 'volume', osc: 'volume'),
            PanelItem(id: 'step', entry: 'volume-step', osc: 'volume-up-down'),
            PanelItem(id: 'long', entry: 'back-color', osc: _longName),
            PanelItem(
              id: 'raw',
              raw: CustomCommand(id: '1', name: 'House look', command: 'OSH:1'),
            ),
            PanelItem(
              id: 'unknown',
              entry: 'later',
              unknownJson: {'id': 'unknown', 'entry': 'later', 'osc': 'later'},
            ),
          ],
        ),
      ],
    ),
    PanelPage(
      id: 'p-2',
      name: 'Setup',
      cards: [
        PanelCard(
          id: 'c-2',
          title: 'More',
          items: [PanelItem(id: 'other', entry: 'gamma', osc: 'gamma')],
        ),
      ],
    ),
  ],
);

/// Without the two items that have no name form: the two lines of their rows
/// do not fit the 36 px of the row with text at 130 %.
final _oneLineRows = removeItem(removeItem(_panel, 'raw'), 'unknown');

const _addresses = {
  'choice': '/pgrid/all/panel/picture-mode',
  'toggle': '/pgrid/all/panel/freeze',
  'action': '/pgrid/all/panel/auto-setup',
  'number': '/pgrid/all/panel/volume',
  'step': '/pgrid/all/panel/volume-up-down',
  'long': '/pgrid/all/panel/$_longName',
  'raw': '/pgrid/all/custom/house-look',
};

const _standing = 'After a change, the old address stops working';

void main() {
  final configDir = useTempConfigDir();
  setUpAll(loadAppFonts);
  late PanelEditHarness h;
  late List<String> copied;

  /// Runs before a copy is taken: waits, or refuses it by throwing.
  Future<void> Function()? onCopy;
  var toPaste = '';
  setUp(() => h = PanelEditHarness(configDir));

  Finder key(String k) => find.byKey(ValueKey(k));
  Finder more(String id) => key('panel-item-menu-$id');
  Finder row(String id, String name) => key('panel-item-menu-$id-$name');
  Finder field(String id) => key('panel-osc-field-$id');

  Future<void> start(
    WidgetTester tester, {
    CommandPanel panel = _panel,
    ThemeData? theme,
  }) async {
    copied = [];
    onCopy = null;
    toPaste = '';
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        switch (call.method) {
          case 'Clipboard.setData':
            await onCopy?.call();
            copied.add((call.arguments as Map)['text'] as String);
          case 'Clipboard.getData':
            return {'text': toPaste};
          case 'Clipboard.hasStrings':
            return {'value': true};
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await h.pump(tester, panel: panel, theme: theme);
    await h.edit(tester);
  }

  /// The stored OSC name of [id].
  String? osc(String id) => findPanelItem(h.panel, id)?.osc;

  Map<String, dynamic> savedItem(String id) => [
    for (final p in h.saved()['pages'] as List)
      for (final c in p['cards'] as List)
        for (final i in c['items'] as List)
          if (i['id'] == id) i as Map<String, dynamic>,
  ].single;

  Future<void> open(WidgetTester tester, String id) =>
      h.menu(tester, 'panel-item-menu-$id', 'osc');

  bool isOpen() => find.byType(PanelOscForm).evaluate().isNotEmpty;

  bool editing() => key('panel-item-handle-toggle').evaluate().isNotEmpty;

  TextField input(WidgetTester tester, String id) =>
      tester.widget<TextField>(field(id));

  /// The line under the field.
  String help(WidgetTester tester, String id) => tester
      .widget<Text>(
        find.descendant(
          of: key('panel-osc-help-$id'),
          matching: find.byType(Text),
        ),
      )
      .data!;

  Text address(WidgetTester tester, String id) => tester.widget<Text>(
    find.descendant(
      of: key('panel-osc-address-$id'),
      matching: find.byType(Text),
    ),
  );

  IconData moreIcon(WidgetTester tester, String id) => tester
      .widget<Icon>(find.descendant(of: more(id), matching: find.byType(Icon)))
      .icon!;

  Future<void> press(WidgetTester tester, LogicalKeyboardKey k) async {
    await tester.sendKeyEvent(k);
    await tester.pumpAndSettle();
  }

  /// Focuses the more button of [id] as Tab does and opens its menu with
  /// Enter.
  Future<void> openMenuByKey(WidgetTester tester, String id) async {
    await tester.ensureVisible(more(id));
    await tester.pumpAndSettle();
    tester
        .widget<IconButton>(
          find.descendant(of: more(id), matching: find.byType(IconButton)),
        )
        .focusNode!
        .requestFocus();
    await tester.pumpAndSettle();
    await press(tester, LogicalKeyboardKey.enter);
  }

  group('the menu', () {
    testWidgets('has the OSC rows of each kind in a group of their own', (
      tester,
    ) async {
      await start(tester);
      for (final (id, rows) in [
        for (final kind in ['choice', 'toggle', 'action', 'number', 'step'])
          (kind, ['rename', 'options', 'move', 'copy-osc', 'osc', 'remove']),
        ('raw', ['edit', 'move', 'copy-osc', 'remove']),
        ('unknown', ['move', 'remove']),
      ]) {
        await h.menu(tester, 'panel-item-menu-$id');
        final shown = {
          for (final name in [
            'edit',
            'rename',
            'options',
            'move',
            'copy-osc',
            'osc',
            'remove',
          ])
            if (row(id, name).evaluate().isNotEmpty)
              name: tester.getRect(row(id, name)),
        };
        final byPlace = shown.keys.toList()
          ..sort((a, b) => shown[a]!.top.compareTo(shown[b]!.top));
        expect(byPlace, rows, reason: id);
        for (final (above, below) in [
          ('move', 'copy-osc'),
          (id == 'raw' ? 'copy-osc' : 'osc', 'remove'),
        ]) {
          if (id == 'unknown') break;
          expect(
            shown[below]!.top - shown[above]!.bottom,
            13,
            reason: '$id: a divider between $above and $below',
          );
        }
        await press(tester, LogicalKeyboardKey.escape);
      }
    });

    testWidgets('its longest row is not cut, at 130 % either', (tester) async {
      await start(tester, panel: _oneLineRows);
      for (final scale in [1.0, 1.3]) {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        await tester.pumpAndSettle();
        await h.menu(tester, 'panel-item-menu-toggle');
        final text = tester.renderObject<RenderParagraph>(
          find.descendant(
            of: find.text('Copy OSC Address'),
            matching: find.byType(RichText),
          ),
        );
        expect(text.didExceedMaxLines, isFalse);
        expect(
          text.size.width,
          greaterThanOrEqualTo(text.getMaxIntrinsicWidth(double.infinity)),
          reason: 'at $scale',
        );
        await press(tester, LogicalKeyboardKey.escape);
      }
      tester.platformDispatcher.clearTextScaleFactorTestValue();
    });

    testWidgets('works by the arrows, Enter and Escape', (tester) async {
      await start(tester);
      await openMenuByKey(tester, 'toggle');
      expect(hasFocusInside(tester, row('toggle', 'rename')), isTrue);
      // Options is off for an On / Off pair.
      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(hasFocusInside(tester, row('toggle', 'move')), isTrue);
      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(hasFocusInside(tester, row('toggle', 'copy-osc')), isTrue);
      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(hasFocusInside(tester, row('toggle', 'osc')), isTrue);
      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(hasFocusInside(tester, row('toggle', 'remove')), isTrue);
      await press(tester, LogicalKeyboardKey.arrowUp);
      await press(tester, LogicalKeyboardKey.escape);
      expect(row('toggle', 'osc'), findsNothing);
      expect(hasFocusInside(tester, more('toggle')), isTrue);
      expect(editing(), isTrue);

      await openMenuByKey(tester, 'toggle');
      for (var i = 0; i < 3; i++) {
        await press(tester, LogicalKeyboardKey.arrowDown);
      }
      await press(tester, LogicalKeyboardKey.enter);
      expect(isOpen(), isTrue);
      expect(input(tester, 'toggle').focusNode!.hasPrimaryFocus, isTrue);
      expect(osc('toggle'), 'freeze');
    });
  });

  group('Copy OSC Address', () {
    testWidgets('copies the address without a value, for each kind', (
      tester,
    ) async {
      await start(tester);
      for (final MapEntry(key: id, value: address) in _addresses.entries) {
        await h.menu(tester, 'panel-item-menu-$id', 'copy-osc');
        expect(copied.last, address, reason: id);
        expect(row(id, 'copy-osc'), findsNothing, reason: 'the menu closed');
        await tester.pump(const Duration(seconds: 1));
      }
      expect(copied, hasLength(_addresses.length));
      expect(h.sent(), isEmpty);
    });

    testWidgets('shows a check for a second in the same place, and a second '
        'copy starts it again', (tester) async {
      await start(tester);
      final before = tester.getRect(more('toggle'));
      final iconBefore = tester.getRect(
        find.descendant(of: more('toggle'), matching: find.byType(Icon)),
      );

      Future<void> copy() async {
        await tester.tap(more('toggle'), kind: PointerDeviceKind.mouse);
        await tester.pump();
        await tester.tap(
          row('toggle', 'copy-osc'),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pump();
        await tester.pump();
      }

      await copy();
      expect(moreIcon(tester, 'toggle'), Icons.check);
      expect(tester.getRect(more('toggle')), before);
      expect(
        tester.getRect(
          find.descendant(of: more('toggle'), matching: find.byType(Icon)),
        ),
        iconBefore,
      );
      expect(moreIcon(tester, 'action'), Icons.more_vert);
      expect(find.byType(SnackBar), findsNothing);
      await tester.pump(const Duration(milliseconds: 700));
      expect(moreIcon(tester, 'toggle'), Icons.check);

      await copy();
      expect(copied, hasLength(2));
      await tester.pump(const Duration(milliseconds: 700));
      expect(moreIcon(tester, 'toggle'), Icons.check, reason: 'started again');
      await tester.pump(const Duration(milliseconds: 310));
      expect(moreIcon(tester, 'toggle'), Icons.more_vert);
      expect(tester.getRect(more('toggle')), before);
    });

    testWidgets('tells a screen reader, which hears the name of the button '
        'otherwise', (tester) async {
      final semantics = tester.ensureSemantics();
      await start(tester);
      Finder icon() =>
          find.descendant(of: more('toggle'), matching: find.byType(Icon));
      expect(
        tester.getSemantics(icon()),
        isSemantics(label: 'Command menu', isButton: true, isLiveRegion: false),
      );
      await h.menu(tester, 'panel-item-menu-toggle', 'copy-osc');
      expect(
        tester.getSemantics(icon()),
        isSemantics(label: 'Copied', isButton: true, isLiveRegion: true),
      );
      await tester.pump(const Duration(seconds: 1));
      expect(
        tester.getSemantics(icon()),
        isSemantics(label: 'Command menu', isLiveRegion: false),
      );
      semantics.dispose();
    });

    testWidgets('gives the focus back to the button, by mouse and by key', (
      tester,
    ) async {
      await start(tester);
      await h.menu(tester, 'panel-item-menu-toggle', 'copy-osc');
      expect(hasFocusInside(tester, more('toggle')), isTrue);

      await openMenuByKey(tester, 'step');
      await press(tester, LogicalKeyboardKey.arrowDown);
      await press(tester, LogicalKeyboardKey.arrowDown);
      // Held: the repeats must not open the menu again.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      for (var i = 0; i < 3; i++) {
        await tester.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
      }
      await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
      expect(copied, [_addresses['toggle'], _addresses['step']]);
      expect(row('step', 'copy-osc'), findsNothing);
      expect(hasFocusInside(tester, more('step')), isTrue);
      // The button works while it shows the check.
      expect(moreIcon(tester, 'step'), Icons.check);
      await press(tester, LogicalKeyboardKey.enter);
      expect(row('step', 'copy-osc'), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
    });

    /// Clicks the row; the frames after it are the caller's.
    Future<void> copy(WidgetTester tester) async {
      await tester.tap(more('toggle'), kind: PointerDeviceKind.mouse);
      await tester.pump();
      await tester.tap(
        row('toggle', 'copy-osc'),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      await tester.pump();
    }

    List<LogEvent> logged() => [
      for (final e in h.container.read(eventLogProvider))
        if (e.severity == LogSeverity.error) e,
    ];

    Future<void> refuse() async => throw PlatformException(
      code: 'Clipboard error',
      message: 'Unable to open clipboard',
    );

    testWidgets('a copy the system refuses shows no check, the event log says '
        'why', (tester) async {
      await start(tester);
      onCopy = refuse;
      await copy(tester);
      expect(tester.takeException(), isNull);
      expect(moreIcon(tester, 'toggle'), Icons.more_vert);
      expect(
        [for (final e in logged()) e.message],
        ['Failed to copy the OSC address: Unable to open clipboard'],
      );
      expect(hasFocusInside(tester, more('toggle')), isTrue);
      await tester.pump(const Duration(seconds: 1));

      // The next one goes through; one refused within its second takes the
      // check away: what is on the clipboard is not what was asked for last.
      onCopy = null;
      await copy(tester);
      expect(moreIcon(tester, 'toggle'), Icons.check);
      onCopy = refuse;
      await copy(tester);
      expect(moreIcon(tester, 'toggle'), Icons.more_vert);
      await tester.pump(const Duration(seconds: 1));
      expect(moreIcon(tester, 'toggle'), Icons.more_vert);
      expect(copied, hasLength(1));
    });

    testWidgets('the check waits for the copy, and the newest of two decides '
        'whatever order they end in', (tester) async {
      await start(tester);
      final answers = [Completer<void>(), Completer<void>()];
      var asked = 0;
      onCopy = () => answers[asked++].future;
      await copy(tester);
      expect(moreIcon(tester, 'toggle'), Icons.more_vert);
      await copy(tester);
      expect(asked, 2);
      answers[1].complete();
      await tester.pump();
      await tester.pump();
      expect(moreIcon(tester, 'toggle'), Icons.check);
      await tester.pump(const Duration(milliseconds: 900));
      answers[0].completeError(PlatformException(code: 'late'));
      await tester.pump();
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(moreIcon(tester, 'toggle'), Icons.check);
      await tester.pump(const Duration(milliseconds: 110));
      expect(moreIcon(tester, 'toggle'), Icons.more_vert);
    });

    testWidgets('an item gone before the copy ended', (tester) async {
      await start(tester);
      for (final failed in [false, true]) {
        final answer = Completer<void>();
        onCopy = () => answer.future;
        await copy(tester);
        final before = h.panel;
        h.container
            .read(commandPanelProvider.notifier)
            .edit((p) => removeItem(p, 'toggle'));
        await tester.pumpAndSettle();
        if (failed) {
          answer.completeError(PlatformException(code: 'late'));
        } else {
          answer.complete();
        }
        await tester.pump();
        await tester.pump(const Duration(seconds: 2));
        expect(tester.takeException(), isNull);
        h.container.read(commandPanelProvider.notifier).edit((_) => before);
        await tester.pumpAndSettle();
      }
    });

    testWidgets('an item that goes away within the second leaves nothing '
        'behind', (tester) async {
      await start(tester);
      await h.menu(tester, 'panel-item-menu-toggle', 'copy-osc');
      h.container
          .read(commandPanelProvider.notifier)
          .edit((p) => removeItem(p, 'toggle'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 2));
      expect(tester.takeException(), isNull);
    });
  });

  group('OSC Address...', () {
    for (final (name, theme) in [
      ('dark', AppTheme.darkTheme),
      ('light', AppTheme.lightTheme),
    ]) {
      testWidgets('shows each kind inside an 800 x 600 window, also with text '
          'at 130 %, $name', (tester) async {
        await start(tester, panel: _oneLineRows, theme: theme);
        tester.view.physicalSize = const Size(800, 600);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        const both = 'At the end after a slash, or as the argument';
        for (final scale in [1.0, 1.3]) {
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          await tester.pumpAndSettle();
          for (final (id, values, place) in [
            (
              'choice',
              panelOscValues(libraryEntryById('picture-mode')!.kind),
              both,
            ),
            ('toggle', ['on', 'off'], both),
            ('action', ['None'], 'The address alone runs the command'),
            ('number', ['0 to 63'], 'A number, only as the argument'),
            ('step', ['up', 'down'], both),
            (
              'long',
              panelOscValues(libraryEntryById('back-color')!.kind),
              both,
            ),
          ]) {
            final reason = '$id at $scale';
            await open(tester, id);
            expect(tester.takeException(), isNull, reason: reason);
            final form = tester.getRect(find.byType(PanelOscForm));
            expect(form.width, 292, reason: reason);
            expect(form.top, greaterThanOrEqualTo(24), reason: reason);
            expect(form.bottom, lessThanOrEqualTo(600 - 24), reason: reason);
            expect(form.right, lessThanOrEqualTo(800 - 24), reason: reason);
            expect(address(tester, id).data, _addresses[id], reason: reason);
            expect(help(tester, id), _standing, reason: reason);
            expect(find.text(place), findsOneWidget, reason: reason);
            final list = find.descendant(
              of: key('panel-osc-values-$id'),
              matching: find.byType(Text),
            );
            expect(
              [for (final t in tester.widgetList<Text>(list)) t.data],
              [
                for (final (i, v) in values.indexed)
                  i < values.length - 1 ? '$v,' : v,
              ],
              reason: reason,
            );
            // Nothing of the form is wider or taller than its place: every
            // text shows whole, no value on two lines.
            for (final e
                in find
                    .descendant(
                      of: find.byType(PanelOscForm),
                      matching: find.byType(RichText),
                    )
                    .evaluate()) {
              final text = e.renderObject! as RenderParagraph;
              expect(text.didExceedMaxLines, isFalse, reason: reason);
              expect(
                text.getMaxIntrinsicHeight(text.size.width),
                lessThanOrEqualTo(text.size.height + 1),
                reason: '$reason: ${text.text.toPlainText()}',
              );
            }
            for (final e in list.evaluate()) {
              expect(
                (e.renderObject! as RenderBox).size.height,
                lessThan(18 * scale + 1),
                reason: reason,
              );
            }
            await press(tester, LogicalKeyboardKey.escape);
            expect(isOpen(), isFalse);
          }
        }
      });
    }

    testWidgets('hangs 4 px under the more button, right aligned, and takes '
        'the measures of the board', (tester) async {
      await start(tester);
      await open(tester, 'toggle');
      final form = tester.getRect(find.byType(PanelOscForm));
      final button = tester.getRect(more('toggle'));
      // The popover's own padding is 12.
      expect(form.right + 12, button.right);
      expect(form.top - 12, button.bottom + 4);
      expect(form.width + 24, 316);
      // Label, field, line, label, box, line, label, values, line.
      expect(
        form.height,
        24 + 40 + (6 + 18) + 14 + 24 + 48 + (6 + 18) + 14 + 24 + 18 + (6 + 18),
      );
      expect(tester.getRect(field('toggle')).height, 40);
      expect(tester.getRect(key('panel-osc-address-toggle')).height, 48);
      expect(
        tester.getRect(key('panel-osc-address-toggle')).top - form.top,
        24 + 40 + 24 + 14 + 24,
      );
      expect(input(tester, 'toggle').style!.fontFamily, 'IBM Plex Mono');
    });

    testWidgets('opens with the focus in the field and the name selected', (
      tester,
    ) async {
      await start(tester);
      await open(tester, 'choice');
      final f = input(tester, 'choice');
      expect(f.focusNode!.hasPrimaryFocus, isTrue);
      expect(f.controller!.text, 'picture-mode');
      expect(
        f.controller!.selection,
        const TextSelection(baseOffset: 0, extentOffset: 12),
      );
      // Again, after an edit that was dropped.
      await tester.enterText(field('choice'), 'x');
      await press(tester, LogicalKeyboardKey.escape);
      await open(tester, 'choice');
      expect(input(tester, 'choice').controller!.text, 'picture-mode');
    });

    testWidgets('the keys stay in the form', (tester) async {
      await start(tester);
      await open(tester, 'toggle');
      final f = input(tester, 'toggle');
      f.controller!.selection = const TextSelection.collapsed(offset: 3);
      await tester.pump();
      await press(tester, LogicalKeyboardKey.arrowLeft);
      expect(f.controller!.selection.baseOffset, 2);
      await press(tester, LogicalKeyboardKey.arrowRight);
      expect(f.controller!.selection.baseOffset, 3);
      for (final k in [
        LogicalKeyboardKey.arrowDown,
        LogicalKeyboardKey.arrowUp,
        LogicalKeyboardKey.tab,
      ]) {
        await press(tester, k);
        expect(f.focusNode!.hasPrimaryFocus, isTrue, reason: k.keyLabel);
        expect(isOpen(), isTrue);
      }
    });

    testWidgets('every message takes the place of the standing line and moves '
        'nothing', (tester) async {
      await start(tester);
      await open(tester, 'toggle');
      Map<String, Rect> rects() => {
        for (final (i, e)
            in find
                .descendant(
                  of: find.byType(PanelOscForm),
                  matching: find.byType(Text),
                )
                .evaluate()
                .indexed)
          // Not the texts that change: the line under the field and the
          // address; their places are below.
          if (e.widget case Text(:final data?)
              when i != 1 && !data.startsWith('/pgrid'))
            data: tester.getRect(
              find.byElementPredicate((x) => identical(x, e)),
            ),
        for (final k in ['help', 'address', 'values', 'field'])
          k: tester.getRect(key('panel-osc-$k-toggle')),
        'form': tester.getRect(find.byType(PanelOscForm)),
      };
      final before = rects();

      for (final (text, enter, line, addressText) in [
        ('freeze', false, _standing, '/pgrid/all/panel/freeze'),
        ('main-look', false, _standing, '/pgrid/all/panel/main-look'),
        ('', false, _standing, 'Type a name to get the address'),
        ('', true, 'Type a name', 'Type a name to get the address'),
        ('main-', false, _standing, '/pgrid/all/panel/main-'),
        (
          'main-',
          true,
          'Start and end with a letter or a digit',
          '/pgrid/all/panel/main-',
        ),
        (
          'freeze_main',
          false,
          'Only a to z, 0 to 9 and hyphens',
          '/pgrid/all/panel/freeze_main',
        ),
        ('a--b', false, 'No two hyphens in a row', '/pgrid/all/panel/a--b'),
        // By its label, not the entry's name.
        (
          'picture-mode',
          false,
          'Taken by "Look", page Show',
          '/pgrid/all/panel/picture-mode',
        ),
        (
          'gamma',
          false,
          'Taken by "Gamma", page Setup',
          '/pgrid/all/panel/gamma',
        ),
        ('gamma-2', false, _standing, '/pgrid/all/panel/gamma-2'),
      ]) {
        final reason = '"$text"${enter ? ' and Enter' : ''}';
        await tester.enterText(field('toggle'), text);
        await tester.pump();
        if (enter) await press(tester, LogicalKeyboardKey.enter);
        expect(help(tester, 'toggle'), line, reason: reason);
        final shown = address(tester, 'toggle');
        expect(shown.data, addressText, reason: reason);
        final bad = line != _standing;
        expect(
          shown.style!.decoration == TextDecoration.lineThrough,
          bad && text.isNotEmpty,
          reason: reason,
        );
        final error = AppTheme.darkTheme.colorScheme.error;
        final border = input(
          tester,
          'toggle',
        ).decoration!.focusedBorder!.borderSide;
        expect(border.color == error, bad, reason: reason);
        expect(border.width, 2);
        expect(
          find.descendant(
            of: key('panel-osc-help-toggle'),
            matching: find.byIcon(Icons.error_outline),
          ),
          bad ? findsOneWidget : findsNothing,
          reason: reason,
        );
        final now = rects();
        for (final MapEntry(key: name, value: rect) in before.entries) {
          expect(now[name], rect, reason: '$reason moved $name');
        }
        expect(isOpen(), isTrue);
        expect(osc('toggle'), 'freeze', reason: 'nothing saved');
      }
    });

    testWidgets('a message after Enter goes with the next key and does not '
        'come back by itself', (tester) async {
      await start(tester);
      await open(tester, 'toggle');
      await tester.enterText(field('toggle'), '');
      await press(tester, LogicalKeyboardKey.enter);
      expect(help(tester, 'toggle'), 'Type a name');
      await tester.enterText(field('toggle'), 'a');
      await tester.pump();
      expect(help(tester, 'toggle'), _standing);
      await tester.enterText(field('toggle'), '');
      await tester.pump();
      expect(help(tester, 'toggle'), _standing);
    });

    testWidgets('a taken name can be used once its item is gone', (
      tester,
    ) async {
      await start(tester);
      await open(tester, 'toggle');
      await tester.enterText(field('toggle'), 'gamma');
      await tester.pump();
      expect(help(tester, 'toggle'), startsWith('Taken by'));
      h.container
          .read(commandPanelProvider.notifier)
          .edit((p) => removeItem(p, 'other'));
      await tester.pumpAndSettle();
      expect(help(tester, 'toggle'), _standing);
      await press(tester, LogicalKeyboardKey.enter);
      expect(osc('toggle'), 'gamma');
    });

    testWidgets('a taken name with a long label is one line, whole in a '
        'tooltip', (tester) async {
      await start(tester);
      h.container
          .read(commandPanelProvider.notifier)
          .edit(
            (p) => renameItem(p, 'other', 'Front of house left tower gamma'),
          );
      await open(tester, 'toggle');
      await tester.enterText(field('toggle'), 'gamma');
      await tester.pump();
      const whole = 'Taken by "Front of house left tower gamma", page Setup';
      expect(find.text(whole), findsOneWidget);
      expect(tester.getSize(key('panel-osc-help-toggle')).height, 18);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.moveTo(tester.getCenter(find.text(whole)));
      await tester.pumpAndSettle();
      expect(find.text(whole), findsNWidgets(2));
    });

    testWidgets('Enter saves, closes and gives the focus back, and a held one '
        'does no more', (tester) async {
      await start(tester);
      await open(tester, 'toggle');
      await tester.enterText(field('toggle'), 'still');
      await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      for (var i = 0; i < 3; i++) {
        await tester.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
      }
      await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(isOpen(), isFalse);
      expect(osc('toggle'), 'still');
      expect(savedItem('toggle')['osc'], 'still');
      expect(savedItem('toggle').containsKey('label'), isFalse);
      expect(hasFocusInside(tester, more('toggle')), isTrue);
      expect(row('toggle', 'osc'), findsNothing, reason: 'the menu is closed');
      expect(editing(), isTrue);
      // The new address is the one that is copied.
      await h.menu(tester, 'panel-item-menu-toggle', 'copy-osc');
      expect(copied, ['/pgrid/all/panel/still']);
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('the done action of the field saves too', (tester) async {
      await start(tester);
      await open(tester, 'toggle');
      await tester.enterText(field('toggle'), '');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(help(tester, 'toggle'), 'Type a name');
      expect(input(tester, 'toggle').focusNode!.hasFocus, isTrue);
      await tester.enterText(field('toggle'), 'still');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(isOpen(), isFalse);
      expect(osc('toggle'), 'still');
    });

    testWidgets('a held Enter or Space that opened it does nothing in it', (
      tester,
    ) async {
      await start(tester);
      for (final k in [LogicalKeyboardKey.enter, LogicalKeyboardKey.space]) {
        await openMenuByKey(tester, 'toggle');
        for (var i = 0; i < 3; i++) {
          await press(tester, LogicalKeyboardKey.arrowDown);
        }
        await tester.sendKeyDownEvent(k);
        await tester.pumpAndSettle();
        expect(isOpen(), isTrue, reason: k.keyLabel);
        for (var i = 0; i < 3; i++) {
          expect(
            await tester.sendKeyRepeatEvent(k),
            isTrue,
            reason: 'taken: a repeat left alone types or submits',
          );
          await tester.pumpAndSettle();
        }
        await tester.sendKeyUpEvent(k);
        await tester.pumpAndSettle();
        expect(isOpen(), isTrue, reason: k.keyLabel);
        await press(tester, LogicalKeyboardKey.escape);
      }
    });

    testWidgets('Escape closes, keeps the old name and does nothing else', (
      tester,
    ) async {
      await start(tester);
      await open(tester, 'toggle');
      await tester.enterText(field('toggle'), 'still');
      await tester.sendKeyDownEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      for (var i = 0; i < 3; i++) {
        await tester.sendKeyRepeatEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
      }
      await tester.sendKeyUpEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(isOpen(), isFalse);
      expect(osc('toggle'), 'freeze');
      expect(editing(), isTrue);
      expect(hasFocusInside(tester, more('toggle')), isTrue);
      // The next one is for Edit mode.
      await press(tester, LogicalKeyboardKey.escape);
      expect(editing(), isFalse);
    });

    testWidgets('a click elsewhere keeps a name that can be used and drops any '
        'other', (tester) async {
      await start(tester);
      for (final (typed, kept) in [
        ('still', 'still'),
        ('gamma', 'still'),
        ('Not good', 'still'),
        ('', 'still'),
        ('end-', 'still'),
        ('freeze', 'freeze'),
      ]) {
        await open(tester, 'toggle');
        await tester.enterText(field('toggle'), typed);
        await tester.pump();
        await tester.tapAt(
          const Offset(200, 900),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pumpAndSettle();
        expect(isOpen(), isFalse, reason: typed);
        expect(osc('toggle'), kept, reason: typed);
        expect(savedItem('toggle')['osc'], kept, reason: typed);
        // Nothing there takes the focus: it is not lost.
        expect(hasFocusInside(tester, more('toggle')), isTrue, reason: typed);
      }
      expect(editing(), isTrue);
    });

    testWidgets('a click inside is no click elsewhere', (tester) async {
      await start(tester);
      await open(tester, 'toggle');
      await tester.enterText(field('toggle'), 'still');
      await tester.tap(
        key('panel-osc-address-toggle'),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();
      expect(isOpen(), isTrue);
      expect(input(tester, 'toggle').focusNode!.hasFocus, isTrue);
      expect(osc('toggle'), 'freeze');
      await press(tester, LogicalKeyboardKey.enter);
      expect(osc('toggle'), 'still');
    });

    testWidgets('a click on a card title keeps the name and puts the focus '
        'there', (tester) async {
      await start(tester);
      await open(tester, 'toggle');
      await tester.enterText(field('toggle'), 'still');
      await tester.tap(
        key('panel-card-title-c-1'),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();
      expect(osc('toggle'), 'still');
      expect(hasFocusInside(tester, key('panel-card-title-c-1')), isTrue);
    });

    testWidgets('the item removed under it: the popover goes, nothing is '
        'saved', (tester) async {
      await start(tester);
      await open(tester, 'toggle');
      await tester.enterText(field('toggle'), 'still');
      h.container
          .read(commandPanelProvider.notifier)
          .edit((p) => removeItem(p, 'toggle'));
      await tester.pumpAndSettle();
      expect(isOpen(), isFalse);
      expect(tester.takeException(), isNull);
      expect(takenOscNames(h.panel), isNot(contains('still')));
      expect(findPanelItem(h.panel, 'toggle'), isNull);
    });

    for (final (name, typed, kept) in [
      ('a name that can be used is kept', 'still', 'still'),
      ('any other is dropped', 'gamma', 'freeze'),
    ]) {
      testWidgets('the page shown changes under it: $name', (tester) async {
        await start(tester);
        await open(tester, 'toggle');
        await tester.enterText(field('toggle'), typed);
        h.container
            .read(commandPanelProvider.notifier)
            .edit((p) => showPage(p, 'p-2'));
        await tester.pumpAndSettle();
        expect(isOpen(), isFalse);
        expect(tester.takeException(), isNull);
        expect(osc('toggle'), kept);
        expect(savedItem('toggle')['osc'], kept);
      });
    }

    testWidgets('Edit mode ended with Done and the window changing size keep '
        'the name', (tester) async {
      await start(tester);
      await open(tester, 'toggle');
      await tester.enterText(field('toggle'), 'still');
      tester.view.physicalSize = const Size(1200, 1300);
      await tester.pumpAndSettle();
      expect(isOpen(), isFalse);
      expect(osc('toggle'), 'still');

      await open(tester, 'toggle');
      await tester.enterText(field('toggle'), 'frozen');
      await tester.tap(key('panel-edit'), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(editing(), isFalse);
      expect(osc('toggle'), 'frozen');
    });

    testWidgets('stays where it opened while the name grows', (tester) async {
      await start(tester);
      await open(tester, 'toggle');
      final at = tester.getRect(find.byType(PanelOscForm));
      for (final text in ['', 'a', _longName, 'a' * 60]) {
        await tester.enterText(field('toggle'), text);
        await tester.pumpAndSettle();
        expect(tester.getRect(find.byType(PanelOscForm)), at);
      }
      // Past two lines the address is cut, whole in a tooltip.
      final whole = '/pgrid/all/panel/${'a' * 60}';
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      // The click on the menu row left the pointer over the box.
      await mouse.moveTo(const Offset(200, 900));
      await tester.pump();
      await mouse.moveTo(tester.getCenter(key('panel-osc-address-toggle')));
      await tester.pumpAndSettle();
      expect(find.text(whole), findsNWidgets(2));
    });

    testWidgets('scrolls inside a window it does not fit', (tester) async {
      await start(tester);
      tester.view.physicalSize = const Size(800, 300);
      await tester.pumpAndSettle();
      await open(tester, 'choice');
      expect(tester.takeException(), isNull);
      final form = tester.getRect(find.byType(PanelOscForm));
      expect(form.top, 24);
      expect(form.bottom, 300 - 24);
      expect(
        find.descendant(
          of: find.byType(PanelOscForm),
          matching: find.byType(ScrollFade),
        ),
        findsWidgets,
      );
      expect(input(tester, 'choice').focusNode!.hasFocus, isTrue);
    });

    testWidgets('a pasted name loses its line end and nothing else', (
      tester,
    ) async {
      await start(tester);
      for (final (pasted, text, line) in [
        ('main-look\r\n', 'main-look', _standing),
        ('main-look\n', 'main-look', _standing),
        ('main-look\r', 'main-look', _standing),
        (' main-look', ' main-look', 'Only a to z, 0 to 9 and hyphens'),
        ('main-look\t', 'main-look\t', 'Only a to z, 0 to 9 and hyphens'),
        ('Main-Look\r\n', 'Main-Look', 'Only a to z, 0 to 9 and hyphens'),
      ]) {
        toPaste = pasted;
        await open(tester, 'toggle');
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pumpAndSettle();
        final reason = Uri.encodeComponent(pasted);
        expect(input(tester, 'toggle').controller!.text, text, reason: reason);
        expect(help(tester, 'toggle'), line, reason: reason);
        await press(tester, LogicalKeyboardKey.escape);
      }
      toPaste = 'main-look\r\n';
      await open(tester, 'toggle');
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await press(tester, LogicalKeyboardKey.enter);
      expect(osc('toggle'), 'main-look');
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

    group('under a dialog', () {
      /// Opens a dialog as a shortcut of the window does: a question that
      /// answers Escape itself, or a plain one that Flutter dismisses.
      Future<void> openDialog(
        WidgetTester tester, {
        required bool question,
      }) async {
        unawaited(
          showDialog<String>(
            context: tester.element(find.byType(ControlBar)),
            barrierDismissible: !question,
            builder: (_) => question
                ? const ConfirmDialog<String>(
                    icon: Icons.save_outlined,
                    title: 'Question',
                    escapeValue: 'cancel',
                    actions: [
                      ConfirmAction(label: 'Cancel', value: 'cancel'),
                      ConfirmAction(
                        label: 'Save',
                        value: 'save',
                        kind: ConfirmActionKind.filled,
                      ),
                    ],
                  )
                : const AlertDialog(
                    title: Text('Question'),
                    content: TextField(autofocus: true),
                  ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Question'), findsOneWidget);
      }

      for (final question in [true, false]) {
        final kind = question ? 'a question' : 'a plain dialog';

        testWidgets('one Escape closes $kind, not the popover, held too', (
          tester,
        ) async {
          await start(tester);
          await open(tester, 'toggle');
          await tester.enterText(field('toggle'), 'still');
          await openDialog(tester, question: question);
          await tester.sendKeyDownEvent(LogicalKeyboardKey.escape);
          await tester.pumpAndSettle();
          for (var i = 0; i < 3; i++) {
            await tester.sendKeyRepeatEvent(LogicalKeyboardKey.escape);
            await tester.pumpAndSettle();
          }
          await tester.sendKeyUpEvent(LogicalKeyboardKey.escape);
          await tester.pumpAndSettle();
          expect(find.text('Question'), findsNothing);
          expect(isOpen(), isTrue);
          expect(input(tester, 'toggle').controller!.text, 'still');
          expect(input(tester, 'toggle').focusNode!.hasFocus, isTrue);
          expect(osc('toggle'), 'freeze');
          // The next Escape is the popover's.
          await press(tester, LogicalKeyboardKey.escape);
          expect(isOpen(), isFalse);
          expect(osc('toggle'), 'freeze');
          expect(editing(), isTrue);
        });
      }

      testWidgets(
        'a click on its button leaves the popover, Enter then saves',
        (tester) async {
          await start(tester);
          await open(tester, 'toggle');
          await tester.enterText(field('toggle'), 'still');
          await openDialog(tester, question: true);
          await tester.tap(find.text('Cancel'), kind: PointerDeviceKind.mouse);
          await tester.pumpAndSettle();
          expect(isOpen(), isTrue);
          await press(tester, LogicalKeyboardKey.enter);
          expect(isOpen(), isFalse);
          expect(osc('toggle'), 'still');
        },
      );

      testWidgets('Options and the card icons stay as well', (tester) async {
        await start(tester);
        for (final (popover, openIt) in <(Type, Future<void> Function())>[
          (
            PanelOptionsForm,
            () => h.menu(tester, 'panel-item-menu-choice', 'options'),
          ),
          (PanelIconGrid, () => h.tap(tester, key('panel-card-icon-c-1'))),
        ]) {
          await openIt();
          expect(find.byType(popover), findsOneWidget);
          await openDialog(tester, question: true);
          await press(tester, LogicalKeyboardKey.escape);
          expect(find.text('Question'), findsNothing);
          expect(find.byType(popover), findsOneWidget, reason: '$popover');
          await press(tester, LogicalKeyboardKey.escape);
          expect(find.byType(popover), findsNothing, reason: '$popover');
          expect(editing(), isTrue);
        }
      });

      testWidgets('an open menu leaves the arrows and Escape to it', (
        tester,
      ) async {
        await start(tester);
        await h.menu(tester, 'panel-item-menu-toggle');
        await openDialog(tester, question: false);
        await press(tester, LogicalKeyboardKey.arrowDown);
        expect(
          hasFocusInside(tester, find.byType(AlertDialog)),
          isTrue,
          reason: 'the focus did not go to a row under the dialog',
        );
        await press(tester, LogicalKeyboardKey.escape);
        expect(find.text('Question'), findsNothing);
        expect(row('toggle', 'osc'), findsOneWidget);
      });
    });

    testWidgets('Remove still asks nothing', (tester) async {
      await start(tester);
      await h.menu(tester, 'panel-item-menu-toggle', 'remove');
      expect(find.byType(ConfirmDialog<bool>), findsNothing);
      expect(findPanelItem(h.panel, 'toggle'), isNull);
    });
  });

  group('in the app, with a changed name in the popover,', () {
    late ProviderContainer container;
    late List<String> calls;

    /// The app in Edit mode, [typed] in the name form of `freeze`.
    Future<void> typeName(WidgetTester tester, String typed) async {
      calls = await pumpApp(tester, FakeProtocolService());
      container = appContainer(tester);
      container.read(workspaceProvider.notifier).setNodes([node('1')]);
      container.read(selectionProvider.notifier).set({'1'});
      container.read(commandPanelProvider.notifier).edit((_) => _panel);
      await tester.pumpAndSettle();
      Future<void> click(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.pumpAndSettle();
        await tester.tap(finder, kind: PointerDeviceKind.mouse);
        await tester.pumpAndSettle();
      }

      await click(key('panel-edit'));
      await click(more('toggle'));
      await click(row('toggle', 'osc'));
      expect(isOpen(), isTrue);
      await tester.enterText(field('toggle'), typed);
      await tester.pump();
    }

    String? name() =>
        findPanelItem(container.read(commandPanelProvider), 'toggle')!.osc;

    String file() =>
        File('${configDir().path}/command_panel.json').readAsStringSync();

    for (final (shortcut, letter) in [
      ('Ctrl+N', LogicalKeyboardKey.keyN),
      ('Ctrl+O', LogicalKeyboardKey.keyO),
    ]) {
      testWidgets('$shortcut asks about unsaved changes, and Escape there '
          'leaves the name being typed', (tester) async {
        await typeName(tester, 'still');
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(letter);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pumpAndSettle();
        expect(find.text('Unsaved changes'), findsOneWidget);
        await press(tester, LogicalKeyboardKey.escape);
        expect(find.text('Unsaved changes'), findsNothing);
        expect(isOpen(), isTrue);
        expect(input(tester, 'toggle').controller!.text, 'still');
        expect(input(tester, 'toggle').focusNode!.hasFocus, isTrue);
        expect(name(), 'freeze');
        await press(tester, LogicalKeyboardKey.enter);
        expect(name(), 'still');
      });
    }

    testWidgets('closing the window keeps it, before the question about '
        'unsaved changes', (tester) async {
      await typeName(tester, 'still');
      await sendWindowEvent(tester, 'close');
      expect(find.text('Unsaved changes'), findsOneWidget);
      expect(name(), 'still');
      expect(file(), contains('"osc":"still"'));
      await passPressGuard(tester);
      await tester.tap(find.widgetWithText(TextButton, 'Discard'));
      await tester.pumpAndSettle();
      expect(calls, contains('destroy'));
    });

    testWidgets('closing the window drops one that cannot be used', (
      tester,
    ) async {
      await typeName(tester, 'gamma');
      await sendWindowEvent(tester, 'close');
      expect(name(), 'freeze');
      expect(file(), contains('"osc":"freeze"'));
      expect(tester.takeException(), isNull);
    });

    testWidgets('quitting from the system menu keeps it', (tester) async {
      // The native menu bar the app builds on macOS talks to this channel.
      const menu = MethodChannel('flutter/menu');
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(menu, (_) async => null);
      addTearDown(() => messenger.setMockMethodCallHandler(menu, null));
      await typeName(tester, 'still');
      unawaited(
        tester.binding.defaultBinaryMessenger.handlePlatformMessage(
          'projector_grid/quit',
          const StandardMethodCodec().encodeMethodCall(
            const MethodCall('confirmQuit'),
          ),
          (_) {},
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Unsaved changes'), findsOneWidget);
      expect(name(), 'still');
      expect(file(), contains('"osc":"still"'));
    }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

    testWidgets('switching to Monitoring keeps it and closes the popover', (
      tester,
    ) async {
      await typeName(tester, 'still');
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.digit2);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      // Hidden with its view, not removed: it must not stay over Monitoring.
      expect(find.byType(PanelOscForm, skipOffstage: false), findsNothing);
      expect(name(), 'still');
      // The shortcuts of the workspace go on.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.digit1);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(more('toggle'), findsOneWidget);
      expect(isOpen(), isFalse);
    });
  });

  testWidgets('the form of every Library command fits 800 x 600 with its '
      'values whole, past four lines they scroll', (tester) async {
    tester.view.physicalSize = const Size(800, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final scale in [1.0, 1.3]) {
      late BuildContext context;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: MediaQuery(
            data: MediaQueryData(
              size: const Size(800, 600),
              textScaler: TextScaler.linear(scale),
            ),
            child: Material(
              child: Builder(
                builder: (c) {
                  context = c;
                  return const SizedBox();
                },
              ),
            ),
          ),
        ),
      );
      var scrolled = 0;
      for (final entry in kLibraryCatalog) {
        final layout = PanelOscLayout.of(context, entry.kind);
        expect(layout.scrolls, isFalse, reason: '${entry.id} at $scale');
        expect(layout.valueRows, lessThanOrEqualTo(4));
        if (layout.valuesScroll) scrolled++;
        for (final v in panelOscValues(entry.kind)) {
          // Plex Mono: every character is 0.6 of the size wide.
          expect(
            (v.length + 1) * 12 * 0.6 * scale,
            lessThan(PanelOscForm.width - PanelOscLayout.thumbLane),
            reason: '$v of ${entry.id} at $scale',
          );
        }
      }
      expect(scrolled, isPositive, reason: 'at $scale');
    }
  });

  testWidgets('a long list of values scrolls under its thumb', (tester) async {
    late String longest;
    var most = 0;
    for (final entry in kLibraryCatalog) {
      final n = panelOscValues(entry.kind).join(', ').length;
      if (n > most) (most, longest) = (n, entry.id);
    }
    await start(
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
                title: 'All',
                items: [PanelItem(id: 'toggle', entry: longest, osc: 'x')],
              ),
            ],
          ),
        ],
      ),
    );
    await open(tester, 'toggle');
    final values = key('panel-osc-values-toggle');
    expect(tester.getSize(values).height, 4 * 18);
    final position = tester
        .state<ScrollableState>(
          find.descendant(of: values, matching: find.byType(Scrollable)),
        )
        .position;
    expect(position.maxScrollExtent, isPositive);
    final last = find.descendant(of: values, matching: find.byType(Text)).last;
    expect(
      tester.getRect(last).bottom,
      greaterThan(tester.getRect(values).bottom),
    );
    position.jumpTo(position.maxScrollExtent);
    await tester.pumpAndSettle();
    expect(
      tester.getRect(last).bottom,
      lessThanOrEqualTo(tester.getRect(values).bottom + 0.5),
    );
    expect(isOpen(), isTrue, reason: 'scrolling the values keeps it open');
  });
}
