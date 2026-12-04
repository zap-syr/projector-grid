import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/easynt_bulk_rules.dart';
import 'package:projector_grid/features/workspace/domain/easynt_device.dart';
import 'package:projector_grid/features/workspace/presentation/providers/easynt_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/dialog_parts.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/custom_tooltip.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/network_setup/easynt_bulk_configure_dialog.dart';

import '../helpers/app_fonts.dart';
import '../helpers/easynt_fake_device.dart';
import '../helpers/fake_easynt_service.dart';
import '../helpers/test_config_dir.dart';

const _iface = '192.168.0.5';

/// Typed into the fields: odd enough that nothing else contains them.
const _login = 'zq7login';
const _password = 'zq7secret';
const _currentLogin = 'zq7current';
const _currentPassword = 'zq7oldpass';

String _mac(int i) => 'B8208E0000${i.toString().padLeft(2, '0')}';

EasyntDevice _new(int i, {String name = 'FAKE01'}) => easyntFakeDevice(
  mac: _mac(i),
  name: name,
  serial: 'FAKESN00$i',
  ip: '192.168.0.$i',
);

EasyntDevice _set(int i, {String name = 'FAKE01'}) => easyntFakeDevice(
  mac: _mac(i),
  name: name,
  serial: 'FAKESN00$i',
  ip: '192.168.0.$i',
  status: EasyntAccountStatus.setUp,
);

/// What the form handed to the result dialog, and whether it closed.
class _Popped {
  var done = false;
  EasyntBulkResult? result;
}

Future<_Popped> _open(
  WidgetTester tester,
  List<EasyntDevice> devices, {
  FakeEasyntService? fake,
  ThemeData? theme,
  Size window = const Size(1600, 1000),
}) async {
  tester.view.physicalSize = window;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final popped = _Popped();
  await tester.pumpWidget(const SizedBox());
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        easyntServiceProvider.overrideWithValue(fake ?? FakeEasyntService()),
      ],
      child: MaterialApp(
        theme: theme ?? AppTheme.darkTheme,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                popped.result = await EasyntBulkConfigureDialog.run(
                  context,
                  devices: devices,
                  interfaceAddress: _iface,
                );
                popped.done = true;
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return popped;
}

Finder _key(String k) => find.byKey(ValueKey(k));
Finder get _submit => _key('bulk-submit');
Finder get _dialog => _key('easynt-bulk-dialog');

/// The label of the Configure button itself: its widest label is laid out
/// invisibly beside it, which a plain `find.text` would count too.
Finder _submitLabel(String text) =>
    find.descendant(of: _submit, matching: find.text(text));

/// A real mouse click, as the owner makes it.
Future<void> _click(WidgetTester tester, Finder at) async {
  final g = await tester.startGesture(
    tester.getCenter(at),
    kind: PointerDeviceKind.mouse,
  );
  await g.up();
  await tester.pump();
}

bool _hasFocus(WidgetTester tester, String key) =>
    tester.widget<TextField>(_key(key)).focusNode!.hasFocus;

Color? _labelColor(WidgetTester tester, String label) =>
    tester.widget<Text>(find.text(label)).style?.color;

bool _canSubmit(WidgetTester tester) =>
    tester.widget<FilledButton>(_submit).onPressed != null;

Future<void> _type(WidgetTester tester, String key, String text) async {
  await tester.enterText(_key(key), text);
  await tester.pump();
}

Future<void> _fillNewAccount(WidgetTester tester) async {
  await _type(tester, 'configure-login', _login);
  await _type(tester, 'configure-password', _password);
}

Future<void> _fillCurrentAccount(WidgetTester tester) async {
  await _type(tester, 'configure-current-login', _currentLogin);
  await _type(tester, 'configure-current-password', _currentPassword);
}

/// Pumps until the result dialog has finished (Done is enabled).
Future<void> _finishRun(WidgetTester tester) async {
  for (var i = 0; i < 100; i++) {
    await tester.pump(const Duration(milliseconds: 100));
    final done = _key('bulk-done');
    if (done.evaluate().isNotEmpty &&
        tester.widget<FilledButton>(done).onPressed != null) {
      break;
    }
  }
  await tester.pump();
}

void main() {
  useTempConfigDir();

  setUpAll(loadAppFonts);

  group('layout', () {
    testWidgets('all not set up', (tester) async {
      await _open(tester, [_new(1), _new(2), _new(3)]);

      expect(find.text('Configure 3 projectors'), findsOneWidget);
      expect(find.text('Selected, all not set up'), findsOneWidget);
      expect(find.text('Name pattern'), findsOneWidget);
      expect(find.text('Start number'), findsOneWidget);
      expect(find.text('New login'), findsOneWidget);
      expect(find.text('New password'), findsOneWidget);
      // No set-up unit: no current login to ask for.
      expect(find.text('Current login'), findsNothing);
      expect(_key('configure-current-login'), findsNothing);
      expect(
        find.text('Written to each projector over the network'),
        findsOneWidget,
      );
      expect(find.text('Cancel'), findsOneWidget);
      expect(_submitLabel('Configure 3'), findsOneWidget);
      expect(
        find.text(
          'Leave empty to keep current names. {n} counts up: '
          'PJ1, PJ2, PJ3',
        ),
        findsOneWidget,
      );
      // The pattern starts empty, with its placeholder, and the start number
      // is greyed.
      expect(
        tester.widget<TextField>(_key('bulk-pattern')).controller!.text,
        isEmpty,
      );
      expect(
        tester.widget<TextField>(_key('bulk-pattern')).decoration!.hintText,
        'Keep current names',
      );
      expect(tester.widget<TextField>(_key('bulk-start')).enabled, isFalse);
      expect(
        tester.widget<TextField>(_key('bulk-start')).controller!.text,
        '1',
      );
    });

    testWidgets('the preview lists every unit with its model, serial and '
        'MAC, and no IP', (tester) async {
      await _open(tester, [_new(1, name: 'ONE'), _new(2, name: 'TWO')]);

      expect(find.text('2 projectors'), findsOneWidget);
      expect(find.text('resulting name'), findsOneWidget);
      for (final (i, name) in [(1, 'ONE'), (2, 'TWO')]) {
        final row = _key('bulk-row-${_mac(i)}');
        expect(
          find.descendant(of: row, matching: find.text(name)),
          findsOneWidget,
        );
        expect(
          find.descendant(of: row, matching: find.text('PT-FAKE1')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: row, matching: find.text('FAKESN00$i')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: row, matching: find.text('B8:20:8E:00:00:0$i')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: row, matching: find.text('192.168.0.$i')),
          findsNothing,
        );
      }
    });

    testWidgets('all set up: the current login comes first and is required', (
      tester,
    ) async {
      await _open(tester, [_set(1), _set(2)]);

      expect(find.text('Selected, all set up'), findsOneWidget);
      expect(find.text('Current login'), findsOneWidget);
      expect(
        find.text('The login the set-up projectors use now'),
        findsOneWidget,
      );
      expect(find.text('Optional'), findsNothing);
      // Above the name pattern.
      expect(
        tester.getTopLeft(find.text('Current login')).dy,
        lessThan(tester.getTopLeft(find.text('Name pattern')).dy),
      );
      expect(
        find.text('Leave both empty to keep the current login.'),
        findsOneWidget,
      );
    });

    testWidgets('a mixed selection', (tester) async {
      await _open(tester, [_new(1), _new(2), _set(3)]);

      expect(find.text('Selected, 2 not set up, 1 set up'), findsOneWidget);
      expect(find.text('Current login'), findsOneWidget);
      expect(
        find.text(
          'The projectors will require this login for NTCONTROL afterwards.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('one unit reads in the singular', (tester) async {
      await _open(tester, [_new(1)]);
      expect(find.text('Configure 1 projector'), findsOneWidget);
      expect(find.text('1 projector'), findsOneWidget);
      expect(_submitLabel('Configure 1'), findsOneWidget);
      expect(find.text('Selected, not set up'), findsOneWidget);
      expect(
        find.text('Leave empty to keep current names. {n} counts up: PJ1'),
        findsOneWidget,
      );
    });

    testWidgets('Assign new IP addresses is there but off and disabled', (
      tester,
    ) async {
      await _open(tester, [_new(1), _new(2)]);

      expect(find.text('Assign new IP addresses'), findsOneWidget);
      final sw = tester.widget<Switch>(_key('bulk-network-switch'));
      expect(sw.value, isFalse);
      expect(sw.onChanged, isNull);
      // No IP fields until stage 2.
      expect(find.text('Starting IP'), findsNothing);
    });

    testWidgets('both themes build every kind of selection at 800 x 600', (
      tester,
    ) async {
      for (final theme in [AppTheme.darkTheme, AppTheme.lightTheme]) {
        for (final devices in [
          [_new(1), _new(2)],
          [_set(1), _set(2)],
          [_new(1), _set(2)],
        ]) {
          await _open(
            tester,
            devices,
            theme: theme,
            window: const Size(800, 600),
          );
          expect(tester.takeException(), isNull);
          expect(tester.getSize(_dialog).height, lessThanOrEqualTo(600));
          await tester.pumpWidget(const SizedBox());
        }
      }
    });

    testWidgets('the dialog keeps one size and its buttons stay put across '
        'selections and states', (tester) async {
      final sizes = <Size>[];
      final submits = <Rect>[];
      for (final devices in [
        [_new(1), _new(2), _new(3)],
        [_set(1), _set(2), _set(3)],
        [_new(1), _set(2), _new(3)],
      ]) {
        await _open(tester, devices);
        sizes.add(tester.getSize(_dialog));
        submits.add(tester.getRect(_submit));
        // A message in the help line, an invalid name and typed values change
        // nothing about the frame.
        await _type(tester, 'bulk-pattern', 'a b');
        expect(tester.getSize(_dialog), sizes.last);
        expect(tester.getRect(_submit), submits.last);
        await _type(tester, 'bulk-pattern', 'PJ{n}');
        await _type(tester, 'bulk-start', '');
        expect(tester.getSize(_dialog), sizes.last);
        expect(tester.getRect(_submit), submits.last);
        await tester.pumpWidget(const SizedBox());
      }
      expect(sizes.toSet().length, 1);
      expect(submits.toSet().length, 1);
    });

    testWidgets('the help line and the fields keep their places when a '
        'message replaces the example', (tester) async {
      await _open(tester, [_new(1), _new(2)]);
      final fieldTop = tester.getTopLeft(_key('configure-login')).dy;
      final previewTop = tester.getTopLeft(_key('bulk-preview')).dy;

      await _type(tester, 'bulk-pattern', 'STAGE');
      await _click(tester, _key('configure-login'));
      expect(find.text('Add {n} so each name is different'), findsOneWidget);
      expect(tester.getTopLeft(_key('configure-login')).dy, fieldTop);
      expect(tester.getTopLeft(_key('bulk-preview')).dy, previewTop);
    });
  });

  group('name pattern', () {
    testWidgets('the help line follows the pattern and the start number', (
      tester,
    ) async {
      await _open(tester, [_new(1), _new(2), _new(3), _new(4)]);

      await _type(tester, 'bulk-pattern', 'ST{n}');
      expect(
        find.text(
          'Leave empty to keep current names. {n} counts up: '
          'ST1, ST2, ST3',
        ),
        findsOneWidget,
      );
      await _type(tester, 'bulk-start', '7');
      expect(
        find.text(
          'Leave empty to keep current names. {n} counts up: '
          'ST7, ST8, ST9',
        ),
        findsOneWidget,
      );
    });

    testWidgets('the info icon explains it', (tester) async {
      await _open(tester, [_new(1), _new(2)]);
      final tooltip = tester.widget<CustomTooltip>(
        find.ancestor(
          of: _key('bulk-pattern-info'),
          matching: find.byType(CustomTooltip),
        ),
      );
      expect(
        tooltip.message,
        "Leave empty to keep each projector's current name. A pattern like "
        'PJ{n} renames them; {n} counts up from the start number.',
      );
    });

    testWidgets('the start number wakes up with a pattern and goes back to '
        'sleep without', (tester) async {
      await _open(tester, [_new(1), _new(2)]);
      bool startEnabled() =>
          tester.widget<TextField>(_key('bulk-start')).enabled ?? true;

      expect(startEnabled(), isFalse);
      await _type(tester, 'bulk-pattern', 'PJ{n}');
      expect(startEnabled(), isTrue);
      await _type(tester, 'bulk-pattern', '');
      expect(startEnabled(), isFalse);
    });

    testWidgets('the preview shows the names the pattern makes', (
      tester,
    ) async {
      await _open(tester, [_new(1), _new(2), _new(3)]);

      await _type(tester, 'bulk-pattern', 'ST{n}');
      for (final (i, name) in [(1, 'ST1'), (2, 'ST2'), (3, 'ST3')]) {
        expect(
          find.descendant(
            of: _key('bulk-row-${_mac(i)}'),
            matching: find.text(name),
          ),
          findsOneWidget,
        );
      }
      await _type(tester, 'bulk-start', '10');
      expect(
        find.descendant(
          of: _key('bulk-row-${_mac(1)}'),
          matching: find.text('ST10'),
        ),
        findsOneWidget,
      );

      // Emptied again: each unit shows its own name.
      await _type(tester, 'bulk-pattern', '');
      expect(
        find.descendant(
          of: _key('bulk-row-${_mac(2)}'),
          matching: find.text('FAKE01'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('a pattern without {n} for several units holds Configure back '
        'at once and says so once the field was left', (tester) async {
      await _open(tester, [_new(1), _new(2)]);
      await _fillNewAccount(tester);
      expect(_canSubmit(tester), isTrue);

      await _type(tester, 'bulk-pattern', 'STAGE');
      expect(_canSubmit(tester), isFalse);
      await _click(tester, _key('configure-login'));
      expect(find.text('Add {n} so each name is different'), findsOneWidget);
      expect(_canSubmit(tester), isFalse);

      await _type(tester, 'bulk-pattern', 'STAGE{n}');
      expect(find.text('Add {n} so each name is different'), findsNothing);
      expect(_canSubmit(tester), isTrue);
    });

    testWidgets('one unit needs no {n}', (tester) async {
      await _open(tester, [_new(1)]);
      await _fillNewAccount(tester);
      await _type(tester, 'bulk-pattern', 'STAGE');
      expect(_canSubmit(tester), isTrue);
    });

    testWidgets('a name the projector would not take marks its row, says why '
        'in a tooltip and holds Configure back', (tester) async {
      // The second unit's own name has lower case, so lower case is fine
      // there and nowhere else.
      await _open(tester, [_new(1), _new(2, name: 'Stage2')]);
      await _fillNewAccount(tester);

      await _type(tester, 'bulk-pattern', 'pj{n}');

      final bad = _key('bulk-row-${_mac(1)}');
      final good = _key('bulk-row-${_mac(2)}');
      final error = Theme.of(tester.element(bad)).colorScheme.error;
      Color? nameColor(Finder row, String name) => tester
          .widget<Text>(find.descendant(of: row, matching: find.text(name)))
          .style
          ?.color;
      expect(nameColor(bad, 'pj1'), error);
      expect(nameColor(good, 'pj2'), isNot(error));

      final tooltip = tester.widget<CustomTooltip>(
        find.ancestor(of: bad, matching: find.byType(CustomTooltip)),
      );
      expect(tooltip.message, 'Use A-Z, 0-9, - and . only');
      expect(
        find.ancestor(of: good, matching: find.byType(CustomTooltip)),
        findsNothing,
      );
      expect(_canSubmit(tester), isFalse);
      // The reason is on the help line too, so it is seen without hovering.
      expect(find.text('Use A-Z, 0-9, - and . only'), findsOneWidget);

      await _type(tester, 'bulk-pattern', 'PJ{n}');
      expect(_canSubmit(tester), isTrue);
    });

    testWidgets('a name over eight characters is refused', (tester) async {
      await _open(tester, [_new(1), _new(2)]);
      await _fillNewAccount(tester);
      await _type(tester, 'bulk-pattern', 'ABCDEFGH{n}');
      expect(find.text('Up to 8 characters (2 projectors)'), findsOneWidget);
      expect(_canSubmit(tester), isFalse);
    });

    testWidgets('a bad start number holds Configure back', (tester) async {
      await _open(tester, [_new(1), _new(2)]);
      await _fillNewAccount(tester);
      await _type(tester, 'bulk-pattern', 'PJ{n}');
      expect(_canSubmit(tester), isTrue);

      await _type(tester, 'bulk-start', '');
      expect(find.text('Enter a number from 0 to 9999'), findsOneWidget);
      expect(_canSubmit(tester), isFalse);

      // Letters never get in.
      await _type(tester, 'bulk-start', '4a');
      expect(
        tester.widget<TextField>(_key('bulk-start')).controller!.text,
        '4',
      );
      expect(_canSubmit(tester), isTrue);
      await _type(tester, 'bulk-start', '99999');
      expect(
        tester.widget<TextField>(_key('bulk-start')).controller!.text,
        '9999',
      );
    });

    testWidgets('the name message counts only the units with the first '
        'reason', (tester) async {
      await _open(tester, [_new(1), _new(2, name: 'abc')]);
      await _type(tester, 'bulk-pattern', 'pjlong{n}');
      await _type(tester, 'bulk-start', '99');
      expect(
        find.text('Use A-Z, 0-9, - and . only (1 projector)'),
        findsOneWidget,
      );
      expect(find.textContaining('(2 projectors)'), findsNothing);
    });

    testWidgets('at 800 x 600, 16-character names keep the login fields where '
        'they were and the help line is cut to one line with a tooltip', (
      tester,
    ) async {
      await _open(tester, [
        _new(1, name: 'HALLNORTHSTAGE01'),
        _new(2, name: 'HALLNORTHSTAGE02'),
        _new(3, name: 'HALLNORTHSTAGE03'),
      ], window: const Size(800, 600));
      final login = tester.getRect(_key('configure-login'));
      final password = tester.getRect(_key('configure-password'));
      final help = find.byType(FieldHelp).first;
      final helpHeight = tester.getSize(help).height;

      await _type(tester, 'bulk-pattern', 'HALLSOUTHSTAGE{n}');
      expect(tester.getRect(_key('configure-login')), login);
      expect(tester.getRect(_key('configure-password')), password);
      expect(tester.getSize(help).height, helpHeight);
      final text = find.descendant(of: help, matching: find.byType(Text));
      expect(tester.widget<Text>(text).maxLines, 1);
      expect(tester.widget<Text>(text).overflow, TextOverflow.ellipsis);
      final tip = find.descendant(
        of: help,
        matching: find.byType(CustomTooltip),
      );
      expect(tester.widget<CustomTooltip>(tip).enabled, isTrue);
      expect(
        tester.widget<CustomTooltip>(tip).message,
        startsWith('Leave empty to keep current names.'),
      );

      await _type(tester, 'bulk-pattern', 'A{n}');
      expect(tester.getRect(_key('configure-login')), login);
    });

    for (final window in [const Size(1600, 1000), const Size(800, 600)]) {
      testWidgets('PJ{n} with three units is not cut and has no tooltip at '
          '${window.width.toInt()} x ${window.height.toInt()}', (tester) async {
        await _open(tester, [_new(1), _new(2), _new(3)], window: window);
        await _type(tester, 'bulk-pattern', 'PJ{n}');
        final help = find.byType(FieldHelp).first;
        expect(
          tester
              .widget<CustomTooltip>(
                find.descendant(of: help, matching: find.byType(CustomTooltip)),
              )
              .enabled,
          isFalse,
        );
      });
    }

    testWidgets('a one-line FieldHelp has a tooltip only when its text is '
        'cut', (tester) async {
      Future<bool> tipEnabled(String text) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.darkTheme,
            home: Scaffold(
              body: SizedBox(width: 200, child: FieldHelp(text, maxLines: 1)),
            ),
          ),
        );
        return tester.widget<CustomTooltip>(find.byType(CustomTooltip)).enabled;
      }

      expect(await tipEnabled('Short'), isFalse);
      expect(
        await tipEnabled('A text that is far too long to fit in 200 px'),
        isTrue,
      );
    });
  });

  group('Configure waits', () {
    testWidgets('all not set up: for a login and a password', (tester) async {
      await _open(tester, [_new(1), _new(2)]);
      expect(_canSubmit(tester), isFalse);
      await _type(tester, 'configure-login', _login);
      expect(_canSubmit(tester), isFalse);
      await _type(tester, 'configure-password', _password);
      expect(_canSubmit(tester), isTrue);
    });

    testWidgets('all set up: for something to change and the current login', (
      tester,
    ) async {
      await _open(tester, [_set(1), _set(2)]);
      // Nothing would change: names kept, no new account.
      await _type(tester, 'configure-current-login', _currentLogin);
      expect(_canSubmit(tester), isFalse);

      await _type(tester, 'bulk-pattern', 'PJ{n}');
      expect(_canSubmit(tester), isTrue);

      await _type(tester, 'configure-current-login', '');
      expect(_canSubmit(tester), isFalse);
    });

    testWidgets('all set up: a new account is both fields or none', (
      tester,
    ) async {
      await _open(tester, [_set(1), _set(2)]);
      await _fillCurrentAccount(tester);
      expect(_canSubmit(tester), isFalse);

      await _type(tester, 'configure-login', _login);
      expect(_canSubmit(tester), isFalse);
      await _type(tester, 'configure-password', _password);
      expect(_canSubmit(tester), isTrue);
    });

    testWidgets('mixed: both the new and the current login are needed', (
      tester,
    ) async {
      await _open(tester, [_new(1), _set(2)]);
      await _fillNewAccount(tester);
      expect(_canSubmit(tester), isFalse);
      await _fillCurrentAccount(tester);
      expect(_canSubmit(tester), isTrue);
    });

    testWidgets('a message about an empty field shows after the field was '
        'left, a format message at once', (tester) async {
      await _open(tester, [_new(1), _new(2)]);
      expect(find.text('Enter a login'), findsNothing);

      await _type(tester, 'configure-login', 'a:b');
      expect(find.text('A colon is not allowed'), findsOneWidget);

      await _type(tester, 'configure-login', 'a');
      await _type(tester, 'configure-login', '');
      expect(find.text('Enter a login'), findsOneWidget);
    });

    testWidgets('Enter with a bad value shows every message, sends nothing', (
      tester,
    ) async {
      final fake = FakeEasyntService();
      await _open(tester, [_new(1), _new(2)], fake: fake);

      await tester.tap(_key('bulk-pattern'));
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();

      expect(find.text('Enter a login'), findsOneWidget);
      expect(_key('easynt-bulk-dialog'), findsOneWidget);
      expect(fake.setCalls, isEmpty);
    });
  });

  group('closing', () {
    testWidgets('Cancel closes with nothing sent', (tester) async {
      final fake = FakeEasyntService();
      final popped = await _open(tester, [_new(1)], fake: fake);
      await tester.tap(_key('bulk-cancel'));
      await tester.pumpAndSettle();

      expect(_dialog, findsNothing);
      expect(popped.done, isTrue);
      expect(popped.result, isNull);
      expect(fake.setCalls, isEmpty);
    });

    testWidgets('Escape closes it', (tester) async {
      final popped = await _open(tester, [_new(1)]);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(_dialog, findsNothing);
      expect(popped.result, isNull);
    });

    testWidgets('a click on the barrier right after opening leaves it open', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1600, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            easyntServiceProvider.overrideWithValue(FakeEasyntService()),
          ],
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => EasyntBulkConfigureDialog.run(
                    context,
                    devices: [_new(1)],
                    interfaceAddress: _iface,
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      );
      final g = await tester.startGesture(
        tester.getCenter(find.text('open')),
        kind: PointerDeviceKind.mouse,
      );
      await g.up();
      await tester.pump(const Duration(milliseconds: 100));
      final barrier = await tester.startGesture(
        const Offset(5, 5),
        kind: PointerDeviceKind.mouse,
      );
      await barrier.up();
      await tester.pumpAndSettle();
      expect(_dialog, findsOneWidget);
    });
  });

  group('Configure N', () {
    testWidgets('hands the SETs to the result dialog: one per unit, in table '
        'order, with the right arguments', (tester) async {
      final fake = FakeEasyntService();
      await _open(tester, [_new(1), _set(2), _new(3)], fake: fake);

      await _type(tester, 'bulk-pattern', 'PJ{n}');
      await _type(tester, 'bulk-start', '5');
      await _fillNewAccount(tester);
      await _fillCurrentAccount(tester);
      await tester.tap(_submit);
      await tester.pump();
      await _finishRun(tester);
      // The form has left; nothing is running now, so this settles.
      await tester.pumpAndSettle();

      expect(find.text('Configure projectors'), findsOneWidget);
      expect(_dialog, findsNothing);
      expect(fake.setCalls.length, 3);
      expect(
        [for (final c in fake.setCalls) c.mac],
        [_mac(1), _mac(2), _mac(3)],
      );
      expect([for (final c in fake.setCalls) c.newName], ['PJ5', 'PJ6', 'PJ7']);
      for (final c in fake.setCalls) {
        expect(c.interfaceAddress, _iface);
        expect(c.newAccount!.id, _login);
        expect(c.newAccount!.password, _password);
      }
      // Only the set-up unit is authenticated with the current login.
      expect(fake.setCalls[0].currentAccount, isNull);
      expect(fake.setCalls[1].currentAccount!.id, _currentLogin);
      expect(fake.setCalls[1].currentAccount!.password, _currentPassword);
      expect(fake.setCalls[2].currentAccount, isNull);
    });

    testWidgets('names kept: no rename is sent', (tester) async {
      final fake = FakeEasyntService();
      await _open(tester, [_new(1), _new(2)], fake: fake);
      await _fillNewAccount(tester);
      await tester.tap(_submit);
      await tester.pump();
      await _finishRun(tester);

      expect([for (final c in fake.setCalls) c.newName], [null, null]);
    });

    testWidgets('a set-up unit that keeps its name and gets no account is '
        'not sent anything', (tester) async {
      final fake = FakeEasyntService();
      await _open(tester, [_set(1, name: 'PJ1'), _set(2)], fake: fake);
      await _fillCurrentAccount(tester);
      await _type(tester, 'bulk-pattern', 'PJ{n}');
      await tester.tap(_submit);
      await tester.pump();
      await _finishRun(tester);

      expect([for (final c in fake.setCalls) c.mac], [_mac(2)]);
    });

    testWidgets('Enter in a field presses Configure when it can go', (
      tester,
    ) async {
      final fake = FakeEasyntService();
      await _open(tester, [_new(1)], fake: fake);
      await _fillNewAccount(tester);

      await tester.tap(_key('configure-password'));
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      await _finishRun(tester);

      expect(fake.setCalls.length, 1);
    });

    testWidgets('a double click sends each SET once and leaves the result '
        'open', (tester) async {
      final fake = FakeEasyntService();
      await _open(tester, [_new(1), _new(2)], fake: fake);
      await _fillNewAccount(tester);

      Future<void> click(Offset at) async {
        final g = await tester.startGesture(at, kind: PointerDeviceKind.mouse);
        await g.up();
      }

      final at = tester.getCenter(_submit);
      await click(at);
      await tester.pump(const Duration(milliseconds: 100));
      await click(at);
      await tester.pump();
      await _finishRun(tester);

      expect(find.text('Configure projectors'), findsOneWidget);
      expect(fake.setCalls.length, 2);
    });
  });

  group('UI-R-68: the first field has the focus', () {
    testWidgets('no unit set up: Name pattern, and a click in it shows no '
        'message about New login', (tester) async {
      await _open(tester, [_new(1), _new(2)]);
      expect(_hasFocus(tester, 'bulk-pattern'), isTrue);
      expect(_hasFocus(tester, 'configure-login'), isFalse);

      await _click(tester, _key('bulk-pattern'));
      expect(find.text('Enter a login'), findsNothing);
      expect(find.text('Enter a password'), findsNothing);
    });

    testWidgets('a set-up unit: the Current login card stays first and keeps '
        'the focus', (tester) async {
      await _open(tester, [_new(1), _set(2)]);
      expect(_hasFocus(tester, 'configure-current-login'), isTrue);
      expect(_hasFocus(tester, 'bulk-pattern'), isFalse);
    });
  });

  group('UI-R-69: the {n} message waits for the field to be left', () {
    testWidgets('typing a pattern keeps the live example, leaving the field '
        'shows the message and the red field', (tester) async {
      await _open(tester, [_new(1), _new(2)]);

      await _type(tester, 'bulk-pattern', 'PJ');
      expect(find.text('Add {n} so each name is different'), findsNothing);
      expect(find.textContaining('{n} counts up'), findsOneWidget);
      final error = Theme.of(tester.element(_dialog)).colorScheme.error;
      expect(_labelColor(tester, 'Name pattern'), isNot(error));
      // Configure stays held back all along.
      expect(_canSubmit(tester), isFalse);

      await _click(tester, _key('configure-login'));
      expect(find.text('Add {n} so each name is different'), findsOneWidget);
      expect(find.textContaining('{n} counts up'), findsNothing);
      expect(_labelColor(tester, 'Name pattern'), error);
    });

    testWidgets('an attempt shows it too, without leaving the field', (
      tester,
    ) async {
      final fake = FakeEasyntService();
      await _open(tester, [_new(1), _new(2)], fake: fake);
      await _type(tester, 'bulk-pattern', 'PJ');
      expect(find.text('Add {n} so each name is different'), findsNothing);

      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(find.text('Add {n} so each name is different'), findsOneWidget);
      expect(fake.setCalls, isEmpty);
    });

    testWidgets('a format message stays immediate', (tester) async {
      await _open(tester, [_new(1), _new(2)]);
      await _type(tester, 'bulk-pattern', 'pj{n}');
      expect(
        find.text('Use A-Z, 0-9, - and . only (2 projectors)'),
        findsOneWidget,
      );
    });
  });

  group('UI-R-72: the Current login card names its units', () {
    testWidgets('several set-up projectors, one, and a mixed selection', (
      tester,
    ) async {
      await _open(tester, [_set(1), _set(2)]);
      expect(
        find.text('The login the set-up projectors use now'),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox());

      await _open(tester, [_new(1), _set(2), _new(3)]);
      expect(
        find.text('The login the set-up projector uses now'),
        findsOneWidget,
      );
      expect(find.text('The login these projectors use now'), findsNothing);
    });
  });

  group('UI-R-73: Start number dims with its field', () {
    testWidgets('the label follows the field', (tester) async {
      await _open(tester, [_new(1), _new(2)]);
      final dialogContext = tester.element(_dialog);
      final disabled = AppText.of(dialogContext).disabled;
      final secondary = AppText.of(dialogContext).label.color;

      expect(tester.widget<TextField>(_key('bulk-start')).enabled, isFalse);
      expect(_labelColor(tester, 'Start number'), disabled);

      await _type(tester, 'bulk-pattern', 'PJ{n}');
      expect(tester.widget<TextField>(_key('bulk-start')).enabled, isTrue);
      expect(_labelColor(tester, 'Start number'), secondary);
    });
  });

  group('UI-R-74: the info tooltip gives the name rules', () {
    testWidgets('the strictest unit decides', (tester) async {
      await _open(tester, [_new(1), _new(2)]);
      expect(
        _patternTooltip(tester).detail,
        'Names: 1 to 8 characters, A-Z, 0-9, - and .',
      );
      await tester.pumpWidget(const SizedBox());

      await _open(tester, [_new(1, name: 'abc'), _new(2, name: 'Stage')]);
      expect(
        _patternTooltip(tester).detail,
        'Names: 1 to 8 characters, A-Z, a-z, 0-9, - and .',
      );
    });
  });

  group('UI-R-75: one unit, and a pattern without {n}', () {
    testWidgets('the help line gives the plain name and Start number is '
        'off', (tester) async {
      await _open(tester, [_new(1)]);
      await _type(tester, 'bulk-pattern', 'STAGE-L');
      expect(
        find.text('Leave empty to keep current names. Renames to STAGE-L'),
        findsOneWidget,
      );
      expect(find.textContaining('{n} counts up'), findsNothing);
      expect(tester.widget<TextField>(_key('bulk-start')).enabled, isFalse);

      await _type(tester, 'bulk-pattern', 'ST{n}');
      expect(tester.widget<TextField>(_key('bulk-start')).enabled, isTrue);
      expect(
        find.text('Leave empty to keep current names. {n} counts up: ST1'),
        findsOneWidget,
      );
    });

    testWidgets('a start number nobody uses blocks nothing', (tester) async {
      await _open(tester, [_new(1)]);
      await _fillNewAccount(tester);
      await _type(tester, 'bulk-pattern', 'ST{n}');
      await _type(tester, 'bulk-start', '');
      expect(find.text('Enter a number from 0 to 9999'), findsOneWidget);
      expect(_canSubmit(tester), isFalse);

      await _type(tester, 'bulk-pattern', 'STAGE-L');
      expect(find.text('Enter a number from 0 to 9999'), findsNothing);
      expect(_canSubmit(tester), isTrue);
    });
  });

  group('QA-060: Configure N counts the units that get a change', () {
    testWidgets('a unit that already has its name does not count, and with '
        'nothing to change the button is off', (tester) async {
      await _open(tester, [_set(1, name: 'PJ1'), _set(2), _set(3)]);
      await _fillCurrentAccount(tester);

      await _type(tester, 'bulk-pattern', 'PJ{n}');
      expect(_submitLabel('Configure 2'), findsOneWidget);
      expect(_canSubmit(tester), isTrue);

      // Start at 1 for units that are already PJ1, PJ2, PJ3: nothing changes.
      await tester.pumpWidget(const SizedBox());
      await _open(tester, [_set(1, name: 'PJ1'), _set(2, name: 'PJ2')]);
      await _fillCurrentAccount(tester);
      await _type(tester, 'bulk-pattern', 'PJ{n}');
      expect(_submitLabel('Configure 0'), findsOneWidget);
      expect(_canSubmit(tester), isFalse);
    });

    testWidgets('the button keeps its rect as its number changes', (
      tester,
    ) async {
      await _open(tester, [_set(1, name: 'PJ1'), _set(2), _set(3)]);
      await _fillCurrentAccount(tester);
      final submit = tester.getRect(_submit);
      final cancel = tester.getRect(_key('bulk-cancel'));

      await _type(tester, 'bulk-pattern', 'PJ{n}');
      expect(_submitLabel('Configure 2'), findsOneWidget);
      expect(tester.getRect(_submit), submit);
      expect(tester.getRect(_key('bulk-cancel')), cancel);

      await _type(tester, 'bulk-pattern', '');
      expect(_submitLabel('Configure 0'), findsOneWidget);
      expect(tester.getRect(_submit), submit);
    });

    testWidgets('the result lists every ticked unit, sends nothing to the '
        'one with no change and counts only the others', (tester) async {
      final unit2 = easyntFakeDevice(
        mac: _mac(2),
        name: 'PJ2',
        serial: 'FAKESN002',
        ip: '192.168.0.2',
        status: EasyntAccountStatus.setUp,
      );
      final fake = FakeEasyntService(devices: [unit2]);
      await _open(tester, [_set(1, name: 'PJ1'), _set(2)], fake: fake);
      await _fillCurrentAccount(tester);
      await _type(tester, 'bulk-pattern', 'PJ{n}');
      expect(_submitLabel('Configure 1'), findsOneWidget);
      await tester.tap(_submit);
      await tester.pump();
      await _finishRun(tester);

      expect([for (final c in fake.setCalls) c.mac], [_mac(2)]);
      expect(_key('bulk-result-row-${_mac(1)}'), findsOneWidget);
      expect(_key('bulk-result-row-${_mac(2)}'), findsOneWidget);
      expect(
        find.descendant(
          of: _key('bulk-result-badge-${_mac(1)}'),
          matching: find.text('No change'),
        ),
        findsOneWidget,
      );
      expect(find.text('1 of 1 succeeded'), findsOneWidget);
    });
  });
}

CustomTooltip _patternTooltip(WidgetTester tester) =>
    tester.widget<CustomTooltip>(
      find.ancestor(
        of: _key('bulk-pattern-info'),
        matching: find.byType(CustomTooltip),
      ),
    );
