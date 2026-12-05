import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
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
import 'package:projector_grid/features/workspace/presentation/widgets/dialog_title_bar.dart';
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

EasyntDevice _new(int i, {String name = 'FAKE01', String model = 'PT-FAKE1'}) =>
    easyntFakeDevice(
      mac: _mac(i),
      model: model,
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

/// The form's `Review` button.
Finder get _reviewButton => _key('bulk-review');

/// The review step's `Configure N` button.
Finder get _submit => _key('bulk-submit');
Finder get _back => _key('bulk-back');
Finder get _dialog => _key('easynt-bulk-dialog');

/// The label of the Configure button itself.
Finder _submitLabel(String text) =>
    find.descendant(of: _submit, matching: find.text(text));

Finder _row(int i) => _key('bulk-review-row-${_mac(i)}');

/// The icon `which` inside a review row.
Finder _inRow(int i, IconData icon) =>
    find.descendant(of: _row(i), matching: find.byIcon(icon));

Finder _rowText(int i, String text) =>
    find.descendant(of: _row(i), matching: find.text(text));

/// Presses Review and lets the double-click lock of that press run out, so a
/// test can press Configure right after.
Future<void> _goReview(WidgetTester tester) async {
  await tester.tap(_reviewButton);
  await tester.pumpAndSettle();
  await tester.pump(const Duration(seconds: 1));
}

Future<void> _goBack(WidgetTester tester) async {
  await tester.tap(_back);
  await tester.pumpAndSettle();
}

bool _canReview(WidgetTester tester) =>
    tester.widget<FilledButton>(_reviewButton).onPressed != null;

/// Whether the review step is on.
bool _onReview() => _submit.evaluate().isNotEmpty;

/// The scroll extent of the form's body.
double _bodyExtent(WidgetTester tester) => tester
    .state<ScrollableState>(find.byType(Scrollable).first)
    .position
    .maxScrollExtent;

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

/// Configure N on the review step.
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
    if (_key('bulk-done').evaluate().isNotEmpty &&
        _key('bulk-stop').evaluate().isEmpty) {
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
      expect(find.text('Review'), findsOneWidget);
      expect(find.byIcon(Icons.chevron_right), findsOneWidget);
      expect(_submit, findsNothing);
      expect(find.text('Names stay as they are'), findsOneWidget);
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

    testWidgets('the form has no preview list and shows the name range', (
      tester,
    ) async {
      await _open(tester, [
        _new(1, name: 'ONE'),
        _new(2, name: 'TWO'),
        _new(3),
        _new(4),
      ]);

      expect(_key('bulk-preview'), findsNothing);
      expect(find.text('resulting name'), findsNothing);
      expect(find.text('ONE'), findsNothing);
      expect(_row(1), findsNothing);

      await _type(tester, 'bulk-pattern', 'PJ{n}');
      expect(find.text('Names: PJ1 to PJ4'), findsOneWidget);
    });

    testWidgets('all set up: the current login comes first and is required', (
      tester,
    ) async {
      await _open(tester, [_set(1), _set(2)]);

      expect(find.text('Selected, all set up'), findsOneWidget);
      expect(find.text('Current login'), findsOneWidget);
      expect(find.text('The login these projectors use now'), findsOneWidget);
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
      expect(find.text('Selected, not set up'), findsOneWidget);
      expect(find.text('Names stay as they are'), findsOneWidget);
      await _type(tester, 'bulk-pattern', 'PJ{n}');
      expect(find.text('Renames to PJ1'), findsOneWidget);
    });

    testWidgets('Assign new IP addresses is there, off, and a live switch', (
      tester,
    ) async {
      await _open(tester, [_new(1), _new(2)]);

      expect(find.text('Assign new IP addresses'), findsOneWidget);
      final sw = tester.widget<Switch>(_key('bulk-network-switch'));
      expect(sw.value, isFalse);
      // E9: the switch works (it was disabled until the IP step).
      expect(sw.onChanged, isNotNull);
      // Off, the card is only its head: no fields.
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
        submits.add(tester.getRect(_reviewButton));
        // A message in the help line, an invalid name and typed values change
        // nothing about the frame.
        await _type(tester, 'bulk-pattern', 'a b');
        expect(tester.getSize(_dialog), sizes.last);
        expect(tester.getRect(_reviewButton), submits.last);
        await _type(tester, 'bulk-pattern', 'PJ{n}');
        await _type(tester, 'bulk-start', '');
        expect(tester.getSize(_dialog), sizes.last);
        expect(tester.getRect(_reviewButton), submits.last);
        await tester.pumpWidget(const SizedBox());
      }
      expect(sizes.toSet().length, 1);
      expect(submits.toSet().length, 1);
    });

    testWidgets('the help line and the fields keep their places when a '
        'message replaces the example', (tester) async {
      await _open(tester, [_new(1), _new(2)]);
      final fieldTop = tester.getTopLeft(_key('configure-login')).dy;
      final networkTop = tester.getTopLeft(_key('bulk-network-switch')).dy;

      await _type(tester, 'bulk-pattern', 'STAGE');
      await _click(tester, _key('configure-login'));
      expect(find.text('Add {n} so each name is different'), findsOneWidget);
      expect(tester.getTopLeft(_key('configure-login')).dy, fieldTop);
      expect(tester.getTopLeft(_key('bulk-network-switch')).dy, networkTop);
    });

    testWidgets('invalid generated names: the help slot shows the error, '
        'nothing moves and Review stays on', (tester) async {
      await _open(tester, [_new(1), _new(2)]);
      await _fillNewAccount(tester);
      await _type(tester, 'bulk-pattern', 'PJ{n}');
      final patternTop = tester.getTopLeft(_key('bulk-pattern')).dy;
      final loginTop = tester.getTopLeft(_key('configure-login')).dy;
      final reviewRect = tester.getRect(_reviewButton);
      final help = find.byType(FieldHelp).first;
      final helpRect = tester.getRect(help);
      expect(find.text('Names: PJ1 to PJ2'), findsOneWidget);

      await _type(tester, 'bulk-pattern', 'ABCDEFGH{n}');
      expect(find.text('Up to 8 characters (2 projectors)'), findsOneWidget);
      expect(find.text('Names: ABCDEFGH1 to ABCDEFGH2'), findsNothing);
      expect(tester.getRect(help), helpRect);
      expect(tester.getTopLeft(_key('bulk-pattern')).dy, patternTop);
      expect(tester.getTopLeft(_key('configure-login')).dy, loginTop);
      expect(tester.getRect(_reviewButton), reviewRect);
      expect(_canReview(tester), isTrue);
      // The info icon stays with the label.
      expect(_key('bulk-pattern-info'), findsOneWidget);
      final error = Theme.of(tester.element(_dialog)).colorScheme.error;
      expect(_labelColor(tester, 'Name pattern'), error);
    });

    testWidgets('at 800 x 600 an all-not-set-up form needs no scrolling', (
      tester,
    ) async {
      await _open(tester, [
        _new(1),
        _new(2),
        _new(3),
      ], window: const Size(800, 600));
      expect(_bodyExtent(tester), 0);
      await _type(tester, 'bulk-pattern', 'ABCDEFGH{n}');
      expect(_bodyExtent(tester), 0);
    });
  });

  group('name pattern', () {
    testWidgets('the help line follows the pattern and the start number', (
      tester,
    ) async {
      await _open(tester, [_new(1), _new(2), _new(3), _new(4)]);

      expect(find.text('Names stay as they are'), findsOneWidget);
      await _type(tester, 'bulk-pattern', 'ST{n}');
      expect(find.text('Names: ST1 to ST4'), findsOneWidget);
      await _type(tester, 'bulk-start', '7');
      expect(find.text('Names: ST7 to ST10'), findsOneWidget);
      await _type(tester, 'bulk-pattern', '');
      expect(find.text('Names stay as they are'), findsOneWidget);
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

    testWidgets('the review shows the names the pattern makes', (tester) async {
      await _open(tester, [
        _new(1, name: 'ONE'),
        _new(2, name: 'TWO'),
        _new(3, name: 'SIX'),
      ]);
      await _fillNewAccount(tester);

      await _type(tester, 'bulk-pattern', 'ST{n}');
      await _type(tester, 'bulk-start', '10');
      await _goReview(tester);
      for (final (i, cur, name) in [
        (1, 'ONE', 'ST10'),
        (2, 'TWO', 'ST11'),
        (3, 'SIX', 'ST12'),
      ]) {
        expect(_rowText(i, cur), findsOneWidget);
        expect(_rowText(i, name), findsOneWidget);
        expect(_inRow(i, Icons.arrow_forward), findsOneWidget);
      }
    });

    testWidgets('a pattern without {n} for several units holds Review back at '
        'once and says so once the field was left', (tester) async {
      await _open(tester, [_new(1), _new(2)]);
      await _fillNewAccount(tester);
      expect(_canReview(tester), isTrue);

      await _type(tester, 'bulk-pattern', 'STAGE');
      expect(_canReview(tester), isFalse);
      await _click(tester, _key('configure-login'));
      expect(find.text('Add {n} so each name is different'), findsOneWidget);
      expect(_canReview(tester), isFalse);

      await _type(tester, 'bulk-pattern', 'STAGE{n}');
      expect(find.text('Add {n} so each name is different'), findsNothing);
      expect(_canReview(tester), isTrue);
    });

    testWidgets('one unit needs no {n}', (tester) async {
      await _open(tester, [_new(1)]);
      await _fillNewAccount(tester);
      await _type(tester, 'bulk-pattern', 'STAGE');
      expect(_canReview(tester), isTrue);
    });

    testWidgets('a name the projector would not take is said on the form, '
        'marks its row on the review and holds Configure back', (tester) async {
      // The second unit's own name has lower case, so lower case is fine
      // there and nowhere else.
      await _open(tester, [_new(1), _new(2, name: 'Stage2')]);
      await _fillNewAccount(tester);

      await _type(tester, 'bulk-pattern', 'pj{n}');
      // The reason is on the help line, so it is seen without hovering.
      expect(find.text('Use A-Z, 0-9, - and . only'), findsOneWidget);
      // The form lets the operator see the names: Review is on.
      expect(_canReview(tester), isTrue);

      await _goReview(tester);
      // The refused row is all that shows; switch the filter off to see both.
      await tester.tap(_key('bulk-problems-switch'));
      await tester.pumpAndSettle();
      // K (E9): a refused name is red, as every row that blocks is.
      final error = Theme.of(tester.element(_dialog)).colorScheme.error;
      Color? nameColor(int i, String name) =>
          tester.widget<Text>(_rowText(i, name)).style?.color;
      expect(nameColor(1, 'pj1'), error);
      expect(nameColor(2, 'pj2'), isNot(error));

      final marker = _key('bulk-review-marker-${_mac(1)}');
      expect(marker, findsOneWidget);
      expect(_key('bulk-review-marker-${_mac(2)}'), findsNothing);
      final tooltip = tester.widget<CustomTooltip>(
        find.ancestor(of: marker, matching: find.byType(CustomTooltip)),
      );
      expect(tooltip.message, 'Use A-Z, 0-9, - and . only');
      expect(_canSubmit(tester), isFalse);

      await _goBack(tester);
      await _type(tester, 'bulk-pattern', 'PJ{n}');
      expect(_canReview(tester), isTrue);
      await _goReview(tester);
      expect(_canSubmit(tester), isTrue);
    });

    testWidgets('a name over eight characters is refused on Configure, not '
        'on Review', (tester) async {
      await _open(tester, [_new(1), _new(2)]);
      await _fillNewAccount(tester);
      await _type(tester, 'bulk-pattern', 'ABCDEFGH{n}');
      expect(find.text('Up to 8 characters (2 projectors)'), findsOneWidget);
      expect(_canReview(tester), isTrue);
      await _goReview(tester);
      expect(_canSubmit(tester), isFalse);
    });

    testWidgets('a bad start number holds Review back', (tester) async {
      await _open(tester, [_new(1), _new(2)]);
      await _fillNewAccount(tester);
      await _type(tester, 'bulk-pattern', 'PJ{n}');
      expect(_canReview(tester), isTrue);

      await _type(tester, 'bulk-start', '');
      expect(find.text('Enter a number from 0 to 9999'), findsOneWidget);
      expect(_canReview(tester), isFalse);

      // Letters never get in.
      await _type(tester, 'bulk-start', '4a');
      expect(
        tester.widget<TextField>(_key('bulk-start')).controller!.text,
        '4',
      );
      expect(_canReview(tester), isTrue);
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
        'they were and the help line stays one line', (tester) async {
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
      expect(
        find.text('Names: HALLSOUTHSTAGE1 to HALLSOUTHSTAGE3'),
        findsOneWidget,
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

  group('Review waits', () {
    testWidgets('all not set up: for a login and a password', (tester) async {
      await _open(tester, [_new(1), _new(2)]);
      expect(_canReview(tester), isFalse);
      await _type(tester, 'configure-login', _login);
      expect(_canReview(tester), isFalse);
      await _type(tester, 'configure-password', _password);
      expect(_canReview(tester), isTrue);
    });

    testWidgets('all set up: for something to change and the current login', (
      tester,
    ) async {
      await _open(tester, [_set(1), _set(2)]);
      // Nothing would change: names kept, no new account.
      await _type(tester, 'configure-current-login', _currentLogin);
      expect(_canReview(tester), isFalse);

      await _type(tester, 'bulk-pattern', 'PJ{n}');
      expect(_canReview(tester), isTrue);

      await _type(tester, 'configure-current-login', '');
      expect(_canReview(tester), isFalse);
    });

    testWidgets('all set up: a new account is both fields or none', (
      tester,
    ) async {
      await _open(tester, [_set(1), _set(2)]);
      await _fillCurrentAccount(tester);
      expect(_canReview(tester), isFalse);

      await _type(tester, 'configure-login', _login);
      expect(_canReview(tester), isFalse);
      await _type(tester, 'configure-password', _password);
      expect(_canReview(tester), isTrue);
    });

    testWidgets('mixed: both the new and the current login are needed', (
      tester,
    ) async {
      await _open(tester, [_new(1), _set(2)]);
      await _fillNewAccount(tester);
      expect(_canReview(tester), isFalse);
      await _fillCurrentAccount(tester);
      expect(_canReview(tester), isTrue);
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
      await _goReview(tester);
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
      await _goReview(tester);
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
      await _goReview(tester);
      await tester.tap(_submit);
      await tester.pump();
      await _finishRun(tester);

      expect([for (final c in fake.setCalls) c.mac], [_mac(2)]);
    });

    testWidgets('Enter in a field presses Review when it can go, and Enter '
        'on the review presses Configure', (tester) async {
      final fake = FakeEasyntService();
      await _open(tester, [_new(1)], fake: fake);
      await _fillNewAccount(tester);

      await tester.tap(_key('configure-password'));
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(_onReview(), isTrue);
      expect(fake.setCalls, isEmpty);

      // A held Enter repeating would otherwise send at once: the lock of the
      // Review press has to run out first.
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(fake.setCalls, isEmpty);
      await tester.pump(const Duration(seconds: 1));
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      await _finishRun(tester);

      expect(fake.setCalls.length, 1);
    });

    testWidgets('a double click on Review does not reach Configure', (
      tester,
    ) async {
      final fake = FakeEasyntService();
      await _open(tester, [_new(1), _new(2)], fake: fake);
      await _fillNewAccount(tester);

      Future<void> click(Offset at) async {
        final g = await tester.startGesture(at, kind: PointerDeviceKind.mouse);
        await g.up();
      }

      final at = tester.getCenter(_reviewButton);
      await click(at);
      await tester.pump(const Duration(milliseconds: 100));
      await click(tester.getCenter(_submit));
      await tester.pump();
      expect(_onReview(), isTrue);
      expect(fake.setCalls, isEmpty);
    });

    testWidgets('a double click sends each SET once and leaves the result '
        'open', (tester) async {
      final fake = FakeEasyntService();
      await _open(tester, [_new(1), _new(2)], fake: fake);
      await _fillNewAccount(tester);
      await _goReview(tester);
      // Let the lock of the Review press run out.
      await tester.pump(const Duration(seconds: 1));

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
      expect(find.text('Add {n} to number the names'), findsOneWidget);
      final error = Theme.of(tester.element(_dialog)).colorScheme.error;
      expect(_labelColor(tester, 'Name pattern'), isNot(error));
      // Review stays held back all along.
      expect(_canReview(tester), isFalse);

      await _click(tester, _key('configure-login'));
      expect(find.text('Add {n} so each name is different'), findsOneWidget);
      expect(find.text('Add {n} to number the names'), findsNothing);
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
    testWidgets('all set up, one set up of two, and 2 set up of 24', (
      tester,
    ) async {
      await _open(tester, [_set(1), _set(2)]);
      expect(find.text('The login these projectors use now'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());

      await _open(tester, [_new(1), _set(2), _new(3)]);
      expect(
        find.text('The login the set up projector uses now'),
        findsOneWidget,
      );
      expect(find.text('The login these projectors use now'), findsNothing);
      await tester.pumpWidget(const SizedBox());

      await _open(tester, [
        for (var i = 1; i <= 22; i++) _new(i),
        _set(23),
        _set(24),
      ]);
      expect(
        find.text('The login the 2 set up projectors use now'),
        findsOneWidget,
      );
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
      expect(find.text('Renames to STAGE-L'), findsOneWidget);
      expect(tester.widget<TextField>(_key('bulk-start')).enabled, isFalse);

      await _type(tester, 'bulk-pattern', 'ST{n}');
      expect(tester.widget<TextField>(_key('bulk-start')).enabled, isTrue);
      expect(find.text('Renames to ST1'), findsOneWidget);
    });

    testWidgets('a start number nobody uses blocks nothing', (tester) async {
      await _open(tester, [_new(1)]);
      await _fillNewAccount(tester);
      await _type(tester, 'bulk-pattern', 'ST{n}');
      await _type(tester, 'bulk-start', '');
      expect(find.text('Enter a number from 0 to 9999'), findsOneWidget);
      expect(_canReview(tester), isFalse);

      await _type(tester, 'bulk-pattern', 'STAGE-L');
      expect(find.text('Enter a number from 0 to 9999'), findsNothing);
      expect(_canReview(tester), isTrue);
    });
  });

  group('QA-060: Configure N counts the units that get a change', () {
    testWidgets('a unit that already has its name does not count, and with '
        'nothing to change the button is off', (tester) async {
      await _open(tester, [_set(1, name: 'PJ1'), _set(2), _set(3)]);
      await _fillCurrentAccount(tester);

      await _type(tester, 'bulk-pattern', 'PJ{n}');
      expect(_canReview(tester), isTrue);
      await _goReview(tester);
      expect(_submitLabel('Configure 2'), findsOneWidget);
      expect(_canSubmit(tester), isTrue);

      // Start at 1 for units that are already PJ1, PJ2: nothing changes, so
      // there is nothing to review.
      await tester.pumpWidget(const SizedBox());
      await _open(tester, [_set(1, name: 'PJ1'), _set(2, name: 'PJ2')]);
      await _fillCurrentAccount(tester);
      await _type(tester, 'bulk-pattern', 'PJ{n}');
      expect(_canReview(tester), isFalse);
    });

    testWidgets('the form buttons keep their rects as the fields change', (
      tester,
    ) async {
      await _open(tester, [_set(1, name: 'PJ1'), _set(2), _set(3)]);
      await _fillCurrentAccount(tester);
      final review = tester.getRect(_reviewButton);
      final cancel = tester.getRect(_key('bulk-cancel'));

      await _type(tester, 'bulk-pattern', 'PJ{n}');
      expect(tester.getRect(_reviewButton), review);
      expect(tester.getRect(_key('bulk-cancel')), cancel);

      await _type(tester, 'bulk-pattern', '');
      expect(tester.getRect(_reviewButton), review);
    });

    testWidgets('a unit that already has its name shows it with no arrow, no '
        'marker', (tester) async {
      await _open(tester, [_set(1, name: 'PJ1'), _set(2)]);
      await _fillCurrentAccount(tester);
      await _type(tester, 'bulk-pattern', 'PJ{n}');
      await _goReview(tester);

      expect(_rowText(1, 'PJ1'), findsOneWidget);
      expect(_inRow(1, Icons.arrow_forward), findsNothing);
      expect(_inRow(2, Icons.arrow_forward), findsOneWidget);
      expect(_submitLabel('Configure 1'), findsOneWidget);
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
      await _goReview(tester);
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

  _reviewTests();
  _fixRound2Tests();
  _reviewTableFixTests();
}

/// Fills every field a mixed selection needs, with a pattern that is valid.
Future<void> _fillMixed(WidgetTester tester) async {
  await _fillCurrentAccount(tester);
  await _type(tester, 'bulk-pattern', 'PJ{n}');
  await _type(tester, 'bulk-start', '5');
  await _fillNewAccount(tester);
}

String _fieldText(WidgetTester tester, String key) =>
    tester.widget<TextField>(_key(key)).controller!.text;

void _reviewTests() {
  group('UI-R-67: the review step', () {
    testWidgets('the columns run Model, IP address, Name, MAC, with a header '
        'and a bar', (tester) async {
      await _open(tester, [_new(1, name: 'ONE'), _set(2, name: 'TWO')]);
      await _fillMixed(tester);
      await _goReview(tester);

      expect(
        find.text('Review: nothing is sent until you press Configure'),
        findsOneWidget,
      );
      expect(find.text('Configure 2 projectors'), findsOneWidget);
      expect(find.text('Selected, 1 not set up, 1 set up'), findsNothing);
      expect(find.text('2 projectors'), findsOneWidget);
      expect(find.text('1 not set up, 1 set up'), findsOneWidget);

      final header = _key('bulk-review-header');
      double left(String text) => tester
          .getTopLeft(find.descendant(of: header, matching: find.text(text)))
          .dx;
      expect(left('Model'), lessThan(left('IP address')));
      expect(left('IP address'), lessThan(left('Name')));
      expect(left('Name'), lessThan(left('MAC')));

      // The row's cells line up under the header.
      expect(tester.getTopLeft(_rowText(1, 'PT-FAKE1')).dx, left('Model'));
      expect(
        tester.getTopLeft(_rowText(1, '192.168.0.1')).dx,
        left('IP address'),
      );
      expect(tester.getTopLeft(_rowText(1, 'ONE')).dx, left('Name'));
      expect(
        tester.getTopLeft(_rowText(1, 'B8:20:8E:00:00:01')).dx,
        left('MAC'),
      );
      // One line per row, the table's row height, no summary card.
      expect(tester.getSize(_row(1)).height, 36);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the column widths are the board widths at both sizes', (
      tester,
    ) async {
      for (final (window, widths) in [
        (const Size(1280, 720), [40.0, 112.0, 256.0, 168.0]),
        (const Size(800, 600), [32.0, 100.0, 214.0, 146.0]),
      ]) {
        await _open(tester, [_new(1), _new(2)], window: window);
        await _fillNewAccount(tester);
        await _goReview(tester);
        final row = tester.getRect(_row(1));
        // The Name column takes what is left; the MAC column ends the row.
        final mac = tester.getRect(_key('bulk-review-cell-mac-${_mac(1)}'));
        final marker = tester.getRect(_key('bulk-review-cell-mark-${_mac(1)}'));
        final model = tester.getRect(_key('bulk-review-cell-model-${_mac(1)}'));
        final ip = tester.getRect(_key('bulk-review-cell-ip-${_mac(1)}'));
        expect(marker.width, widths[0]);
        expect(model.width, widths[1]);
        expect(ip.width, widths[2]);
        expect(mac.width, widths[3]);
        expect(mac.right, row.right);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('the bar and the footer: Back and Configure N', (tester) async {
      await _open(tester, [_new(1), _new(2)]);
      await _fillNewAccount(tester);
      await _goReview(tester);

      expect(
        find.text('Written to each projector over the network'),
        findsOneWidget,
      );
      expect(find.text('Back'), findsOneWidget);
      expect(_submitLabel('Configure 2'), findsOneWidget);
      expect(_canSubmit(tester), isTrue);
      // The form is gone.
      expect(_key('bulk-pattern'), findsNothing);
      expect(_reviewButton, findsNothing);
      expect(find.text('Cancel'), findsNothing);
    });

    testWidgets('names unchanged: the current name only, no arrow', (
      tester,
    ) async {
      await _open(tester, [_new(1, name: 'ONE'), _new(2, name: 'TWO')]);
      await _fillNewAccount(tester);
      await _goReview(tester);

      expect(_rowText(1, 'ONE'), findsOneWidget);
      expect(_rowText(2, 'TWO'), findsOneWidget);
      expect(find.byIcon(Icons.arrow_forward), findsNothing);
      expect(find.byIcon(Icons.warning_amber_rounded), findsNothing);
    });

    testWidgets('a rename shows current, an arrow icon and the new name', (
      tester,
    ) async {
      await _open(tester, [_new(1, name: 'ONE'), _new(2, name: 'TWO')]);
      await _fillNewAccount(tester);
      await _type(tester, 'bulk-pattern', 'PJ{n}');
      await _goReview(tester);

      for (final (i, cur, name) in [(1, 'ONE', 'PJ1'), (2, 'TWO', 'PJ2')]) {
        expect(_rowText(i, cur), findsOneWidget);
        expect(_rowText(i, name), findsOneWidget);
        expect(_inRow(i, Icons.arrow_forward), findsOneWidget);
        // The old name left of the arrow, the new one right of it.
        final arrow = tester.getCenter(_inRow(i, Icons.arrow_forward)).dx;
        expect(tester.getCenter(_rowText(i, cur)).dx, lessThan(arrow));
        expect(tester.getCenter(_rowText(i, name)).dx, greaterThan(arrow));
      }
      // The IP column keeps the current address: no change in this stage.
      expect(_rowText(1, '192.168.0.1'), findsOneWidget);
    });

    group('problems', () {
      Future<void> openProblems(WidgetTester tester, {Size? window}) async {
        await _open(tester, [
          _new(1),
          _new(2, name: 'Stage2'),
          _new(3),
        ], window: window ?? const Size(1600, 1000));
        await _fillNewAccount(tester);
        await _type(tester, 'bulk-pattern', 'pj{n}');
        await _goReview(tester);
      }

      testWidgets('the chip counts the invalid units and Configure is off', (
        tester,
      ) async {
        await openProblems(tester);
        await tester.tap(_key('bulk-problems-switch'));
        await tester.pumpAndSettle();
        // K (E9): the rows that block are red, and the bar counts them as
        // errors (it said "2 invalid" in the warning colour before).
        expect(find.text('2 errors'), findsOneWidget);
        expect(find.text('all not set up'), findsOneWidget);
        expect(_inRow(1, Icons.error_outline), findsOneWidget);
        expect(_inRow(2, Icons.error_outline), findsNothing);
        expect(_inRow(3, Icons.error_outline), findsOneWidget);
        expect(_inRow(1, Icons.warning_amber_rounded), findsNothing);
        expect(_canSubmit(tester), isFalse);
        // Back stays on.
        expect(tester.widget<TextButton>(_back).onPressed, isNotNull);
      });

      testWidgets('Show only problems filters to the invalid rows', (
        tester,
      ) async {
        await openProblems(tester);
        final sw = _key('bulk-problems-switch');
        // On entry (UI-R-84): the refused rows are what shows.
        expect(tester.widget<Switch>(sw).value, isTrue);
        expect(tester.widget<Switch>(sw).onChanged, isNotNull);
        expect(_row(1), findsOneWidget);
        expect(_row(2), findsNothing);
        expect(_row(3), findsOneWidget);
        expect(find.text('all not set up, showing 2'), findsOneWidget);

        await tester.tap(sw);
        await tester.pumpAndSettle();
        expect(tester.widget<Switch>(sw).value, isFalse);
        expect(_row(2), findsOneWidget);
        expect(find.text('all not set up'), findsOneWidget);

        await tester.tap(sw);
        await tester.pumpAndSettle();
        expect(_row(2), findsNothing);
        expect(find.text('all not set up, showing 2'), findsOneWidget);
      });

      testWidgets('the switch is off and disabled when nothing is invalid', (
        tester,
      ) async {
        await _open(tester, [_new(1), _new(2)]);
        await _fillNewAccount(tester);
        await _goReview(tester);
        final sw = tester.widget<Switch>(_key('bulk-problems-switch'));
        expect(sw.value, isFalse);
        expect(sw.onChanged, isNull);
        expect(find.textContaining('invalid'), findsNothing);
      });

      testWidgets('the marker tooltip says why', (tester) async {
        await openProblems(tester);
        final tooltip = tester.widget<CustomTooltip>(
          find.ancestor(
            of: _key('bulk-review-marker-${_mac(1)}'),
            matching: find.byType(CustomTooltip),
          ),
        );
        expect(tooltip.message, 'Use A-Z, 0-9, - and . only');
      });
    });

    testWidgets('the header stays at the top while the table scrolls', (
      tester,
    ) async {
      await _open(tester, [
        for (var i = 1; i <= 24; i++) _new(i),
      ], window: const Size(1280, 720));
      await _fillNewAccount(tester);
      await _goReview(tester);

      final header = _key('bulk-review-header');
      final headerTop = tester.getTopLeft(header).dy;
      expect(_row(1), findsOneWidget);
      expect(_row(24), findsNothing);

      await tester.drag(_key('bulk-review-table'), const Offset(0, -2000));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(header).dy, headerTop);
      expect(_row(1), findsNothing);
      expect(_row(24), findsOneWidget);
      // The body does not scroll: only the table does.
      expect(tester.takeException(), isNull);
    });

    testWidgets('long cells are cut to one line', (tester) async {
      await _open(tester, [
        _new(1, name: 'HALLNORTHSTAGE01'),
        _new(2, name: 'HALLNORTHSTAGE02'),
      ], window: const Size(800, 600));
      await _fillNewAccount(tester);
      await _type(tester, 'bulk-pattern', 'HALLSOUTHSTAGE{n}');
      await _goReview(tester);
      expect(tester.takeException(), isNull);
      expect(tester.getSize(_row(1)).height, 36);
      final name = find.descendant(
        of: _key('bulk-review-cell-name-${_mac(1)}'),
        matching: find.byType(Text),
      );
      for (final e in name.evaluate()) {
        expect((e.widget as Text).maxLines, 1);
      }
    });

    group('Back and Escape', () {
      testWidgets('Back returns to the form with every value kept and the '
          'focus on Review', (tester) async {
        await _open(tester, [_new(1), _set(2), _new(3)]);
        await _fillMixed(tester);
        await _goReview(tester);
        await _goBack(tester);

        expect(_onReview(), isFalse);
        expect(_fieldText(tester, 'bulk-pattern'), 'PJ{n}');
        expect(_fieldText(tester, 'bulk-start'), '5');
        expect(_fieldText(tester, 'configure-login'), _login);
        expect(_fieldText(tester, 'configure-password'), _password);
        expect(_fieldText(tester, 'configure-current-login'), _currentLogin);
        expect(
          _fieldText(tester, 'configure-current-password'),
          _currentPassword,
        );
        expect(_canReview(tester), isTrue);
        expect(
          tester.widget<FilledButton>(_reviewButton).focusNode!.hasFocus,
          isTrue,
        );
        // No message came out of the round trip.
        expect(find.text('Enter a login'), findsNothing);
        expect(find.text('Enter the current login'), findsNothing);
      });

      testWidgets('Escape on the review goes back and keeps the dialog', (
        tester,
      ) async {
        final popped = await _open(tester, [_new(1), _new(2)]);
        await _fillNewAccount(tester);
        await _type(tester, 'bulk-pattern', 'PJ{n}');
        await _goReview(tester);

        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(_dialog, findsOneWidget);
        expect(_onReview(), isFalse);
        expect(popped.done, isFalse);
        expect(_fieldText(tester, 'configure-login'), _login);
        expect(_fieldText(tester, 'bulk-pattern'), 'PJ{n}');

        // On the form it still closes, once the interval of the first press
        // has run out.
        await tester.pump(const Duration(seconds: 1));
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(_dialog, findsNothing);
        expect(popped.result, isNull);
      });

      testWidgets('the title bar cross closes it from the review', (
        tester,
      ) async {
        final popped = await _open(tester, [_new(1)]);
        await _fillNewAccount(tester);
        await _goReview(tester);
        await tester.tap(find.byIcon(Icons.close));
        await tester.pumpAndSettle();
        expect(_dialog, findsNothing);
        expect(popped.done, isTrue);
        expect(popped.result, isNull);
      });
    });

    group('focus', () {
      testWidgets('entering the review focuses Configure N', (tester) async {
        await _open(tester, [_new(1), _new(2)]);
        await _fillNewAccount(tester);
        await _goReview(tester);
        expect(
          tester.widget<FilledButton>(_submit).focusNode!.hasFocus,
          isTrue,
        );
      });

      testWidgets('with Configure off, Back has the focus', (tester) async {
        await _open(tester, [_new(1), _new(2)]);
        await _fillNewAccount(tester);
        await _type(tester, 'bulk-pattern', 'ABCDEFGH{n}');
        await _goReview(tester);
        expect(_canSubmit(tester), isFalse);
        expect(tester.widget<TextButton>(_back).focusNode!.hasFocus, isTrue);
      });
    });

    group('the frame', () {
      for (final window in [const Size(1280, 720), const Size(800, 600)]) {
        testWidgets('the title bar and the footer keep their rects at '
            '${window.width.toInt()} x ${window.height.toInt()}', (
          tester,
        ) async {
          await _open(tester, [_new(1), _set(2), _new(3)], window: window);
          await _fillMixed(tester);
          final title = find.byType(DialogTitleBar);
          final footer = find.byType(DialogFooter);
          final formTitle = tester.getRect(title);
          final formFooter = tester.getRect(footer);
          final formSize = tester.getSize(_dialog);
          expect(formTitle.height, 61);
          expect(formFooter.height, 61);

          await _goReview(tester);
          final reviewTitle = tester.getRect(title);
          final reviewFooter = tester.getRect(footer);
          final reviewSize = tester.getSize(_dialog);
          // Same heights and tops, the dialog only gets wider.
          expect(reviewSize.height, formSize.height);
          expect(reviewTitle.top, formTitle.top);
          expect(reviewTitle.height, formTitle.height);
          expect(reviewFooter.top, formFooter.top);
          expect(reviewFooter.height, formFooter.height);
          expect(reviewSize.width, window.width > 900 ? 960 : 720);
          expect(formSize.width, 680);

          await _goBack(tester);
          expect(tester.getRect(title), formTitle);
          expect(tester.getRect(footer), formFooter);
          expect(tester.getSize(_dialog), formSize);
        });
      }

      testWidgets('both themes build the review at both sizes', (tester) async {
        for (final theme in [AppTheme.darkTheme, AppTheme.lightTheme]) {
          for (final window in [const Size(1280, 720), const Size(800, 600)]) {
            await _open(
              tester,
              [_new(1), _new(2, name: 'Stage2'), _set(3)],
              theme: theme,
              window: window,
            );
            await _fillMixed(tester);
            await _type(tester, 'bulk-pattern', 'pj{n}');
            await _goReview(tester);
            expect(tester.takeException(), isNull);
            expect(
              tester.getSize(_dialog).height,
              lessThanOrEqualTo(window.height),
            );
            await tester.pumpWidget(const SizedBox());
          }
        }
      });
    });

    testWidgets('Configure N on the review hands over the same jobs as '
        'before', (tester) async {
      final fake = FakeEasyntService();
      await _open(tester, [_new(1), _set(2)], fake: fake);
      await _fillMixed(tester);
      await _goReview(tester);
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(_submit);
      await tester.pump();
      await _finishRun(tester);

      expect([for (final c in fake.setCalls) c.mac], [_mac(1), _mac(2)]);
      expect([for (final c in fake.setCalls) c.newName], ['PJ5', 'PJ6']);
      expect(fake.setCalls[1].currentAccount!.id, _currentLogin);
    });
  });
}

Future<void> _clickPoint(WidgetTester tester, Offset at) async {
  final g = await tester.startGesture(at, kind: PointerDeviceKind.mouse);
  await g.up();
}

/// Holds [key] down as Windows does: nothing for the 500 ms keyboard delay,
/// then a repeat about every 33 ms, until [held] has passed; then lets go.
Future<void> _holdFor(
  WidgetTester tester,
  LogicalKeyboardKey key,
  Duration held,
) async {
  var t = const Duration(milliseconds: 500);
  await tester.pump(const Duration(milliseconds: 500));
  while (t < held) {
    await tester.sendKeyRepeatEvent(key);
    await tester.pump(const Duration(milliseconds: 33));
    t += const Duration(milliseconds: 33);
  }
  await tester.sendKeyUpEvent(key);
  await tester.pump();
}

/// Fix round 2: QA-065 to 067, 069 and UI-R-79, 80, 82, 83.
void _fixRound2Tests() {
  group('QA-065: a held key never presses Configure N', () {
    testWidgets('Enter held in a field for 0.7 s sends nothing', (
      tester,
    ) async {
      final fake = FakeEasyntService();
      await _open(tester, [_new(1), _new(2), _new(3)], fake: fake);
      await _fillNewAccount(tester);
      await _type(tester, 'bulk-pattern', 'PJ{n}');
      await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(_onReview(), isTrue);

      await _holdFor(
        tester,
        LogicalKeyboardKey.enter,
        const Duration(milliseconds: 700),
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(fake.setCalls, isEmpty);
      expect(_key('easynt-bulk-result-dialog'), findsNothing);
      expect(_onReview(), isTrue);
    });

    testWidgets('Space held on Review sends nothing', (tester) async {
      final fake = FakeEasyntService();
      await _open(tester, [_new(1), _new(2)], fake: fake);
      await _fillNewAccount(tester);
      await _type(tester, 'bulk-pattern', 'PJ{n}');
      await _goReview(tester);
      await _goBack(tester);
      expect(
        tester.widget<FilledButton>(_reviewButton).focusNode!.hasFocus,
        isTrue,
      );
      await tester.sendKeyDownEvent(LogicalKeyboardKey.space);
      await tester.pump();
      expect(_onReview(), isTrue);

      await _holdFor(
        tester,
        LogicalKeyboardKey.space,
        const Duration(milliseconds: 700),
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(fake.setCalls, isEmpty);
    });

    testWidgets('a fresh Enter after the key was let go still configures', (
      tester,
    ) async {
      final fake = FakeEasyntService();
      await _open(tester, [_new(1), _new(2)], fake: fake);
      await _fillNewAccount(tester);
      await _type(tester, 'bulk-pattern', 'PJ{n}');
      await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      await _holdFor(
        tester,
        LogicalKeyboardKey.enter,
        const Duration(milliseconds: 700),
      );
      await tester.pump(const Duration(milliseconds: 600));
      expect(fake.setCalls, isEmpty);

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      await _finishRun(tester);
      expect(fake.setCalls, hasLength(2));
    });

    testWidgets('a fresh Space on the focused Configure N still configures', (
      tester,
    ) async {
      final fake = FakeEasyntService();
      await _open(tester, [_new(1)], fake: fake);
      await _fillNewAccount(tester);
      await _goReview(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump();
      await _finishRun(tester);
      expect(fake.setCalls, hasLength(1));
    });
  });

  group('QA-070: a key held from Configure N never closes the result', () {
    for (final key in [LogicalKeyboardKey.enter, LogicalKeyboardKey.space]) {
      testWidgets('${key.keyLabel.trim().isEmpty ? 'Space' : key.keyLabel} '
          'held through the end of the run', (tester) async {
        // Every unit answers as set up, so the check ends in its first round.
        final fake = FakeEasyntService()
          ..devicesForCall = (_) => [_set(1), _set(2)];
        final popped = await _open(tester, [_new(1), _new(2)], fake: fake);
        await _fillNewAccount(tester);
        await _goReview(tester);

        // A fresh press on Configure N, kept down while the run ends and
        // Done takes the focus.
        await tester.sendKeyDownEvent(key);
        await tester.pump();
        expect(_key('easynt-bulk-result-dialog'), findsOneWidget);
        await tester.pump(const Duration(milliseconds: 500));
        var held = const Duration(milliseconds: 500);
        while (held < const Duration(seconds: 5) &&
            !(_key('bulk-done').evaluate().isNotEmpty &&
                _key('bulk-stop').evaluate().isEmpty &&
                tester.widget<FilledButton>(_key('bulk-done')).onPressed !=
                    null)) {
          await tester.sendKeyRepeatEvent(key);
          await tester.pump(const Duration(milliseconds: 33));
          held += const Duration(milliseconds: 33);
        }
        // The run has ended and Done has the focus; the key is still down.
        expect(
          tester.widget<FilledButton>(_key('bulk-done')).onPressed,
          isNotNull,
        );
        expect(
          tester.widget<FilledButton>(_key('bulk-done')).focusNode!.hasFocus,
          isTrue,
        );
        for (var i = 0; i < 20; i++) {
          await tester.sendKeyRepeatEvent(key);
          await tester.pump(const Duration(milliseconds: 33));
        }
        await tester.sendKeyUpEvent(key);
        await tester.pump();
        expect(fake.setCalls, hasLength(2));
        expect(_key('easynt-bulk-result-dialog'), findsOneWidget);
        expect(popped.done, isFalse);

        // A new press on Done closes it.
        await tester.sendKeyEvent(key);
        await tester.pumpAndSettle();
        expect(_key('easynt-bulk-result-dialog'), findsNothing);
        expect(popped.done, isTrue);
      });
    }
  });

  group('QA-066: a double click on Review stays on the review', () {
    for (final window in [const Size(1280, 720), const Size(1600, 1000)]) {
      testWidgets('at ${window.width.toInt()} x ${window.height.toInt()}', (
        tester,
      ) async {
        final fake = FakeEasyntService();
        await _open(
          tester,
          [for (var i = 1; i <= 24; i++) _new(i)],
          fake: fake,
          window: window,
        );
        await _fillNewAccount(tester);
        await _type(tester, 'bulk-pattern', 'SCREEN{n}');
        final at = tester.getCenter(_reviewButton);
        await _clickPoint(tester, at);
        await tester.pump(const Duration(milliseconds: 150));
        expect(_onReview(), isTrue);
        // The dialog is wider now: Back sits where Review was.
        await _clickPoint(tester, at);
        await tester.pump();
        expect(_onReview(), isTrue);
        expect(fake.setCalls, isEmpty);

        // Once the interval has run out Back works again.
        await tester.pump(const Duration(seconds: 1));
        await _goBack(tester);
        expect(_onReview(), isFalse);
      });
    }
  });

  group('QA-067: a double click on the barrier after Back keeps the form', () {
    testWidgets('the second click does not close it', (tester) async {
      final popped = await _open(tester, [_new(1), _new(2)]);
      await _fillNewAccount(tester);
      await _type(tester, 'bulk-pattern', 'PJ{n}');
      await _goReview(tester);
      await _clickPoint(tester, const Offset(5, 5));
      await tester.pump(const Duration(milliseconds: 150));
      expect(_onReview(), isFalse);
      await _clickPoint(tester, const Offset(5, 5));
      await tester.pumpAndSettle();
      expect(_dialog, findsOneWidget);
      expect(popped.done, isFalse);
      expect(_fieldText(tester, 'configure-login'), _login);

      // A later click on the barrier closes it as before.
      await tester.pump(const Duration(seconds: 1));
      await _clickPoint(tester, const Offset(5, 5));
      await tester.pumpAndSettle();
      expect(_dialog, findsNothing);
    });

    testWidgets('Back and then Escape within the interval keeps it too', (
      tester,
    ) async {
      await _open(tester, [_new(1)]);
      await _fillNewAccount(tester);
      await _goReview(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(_dialog, findsOneWidget);
    });
  });

  group('UI-R-85: the result opens at the review size', () {
    for (final window in [const Size(1280, 720), const Size(800, 600)]) {
      testWidgets('at ${window.width.toInt()} x ${window.height.toInt()}', (
        tester,
      ) async {
        final fake = FakeEasyntService()..setDelay = const Duration(seconds: 1);
        await _open(tester, [_new(1), _new(2)], fake: fake, window: window);
        await _fillNewAccount(tester);
        await _goReview(tester);
        final review = tester.getRect(_dialog);
        final titleBar = tester.getRect(find.byType(DialogTitleBar));
        await tester.tap(_submit);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        final result = tester.getRect(_key('easynt-bulk-result-dialog'));
        expect(result, review);
        expect(tester.getRect(find.byType(DialogTitleBar)), titleBar);
        await _finishRun(tester);
        expect(tester.getRect(_key('easynt-bulk-result-dialog')), review);
      });
    }
  });

  group('UI-R-79: the filter switch stays flush right', () {
    testWidgets('one rect with the filter on and off and a long split', (
      tester,
    ) async {
      for (final window in [const Size(1280, 720), const Size(800, 600)]) {
        await _open(tester, [
          for (var i = 1; i <= 20; i++) _new(i),
          _set(21),
          _set(22),
        ], window: window);
        await _fillCurrentAccount(tester);
        await _fillNewAccount(tester);
        await _type(tester, 'bulk-pattern', 'pj{n}');
        await _goReview(tester);
        final sw = _key('bulk-problems-switch');
        final off = tester.getRect(sw);
        // Flush right of the bar: the body's 24 px padding.
        expect(
          tester.getRect(_dialog).right - off.right,
          moreOrLessEquals(24, epsilon: 0.5),
        );
        // Review opens with the filter on, the refused names showing.
        expect(find.textContaining('showing'), findsOneWidget);

        await tester.tap(sw);
        await tester.pumpAndSettle();
        expect(find.text('20 not set up, 2 set up'), findsOneWidget);
        expect(tester.getRect(sw), off);
        await tester.tap(sw);
        await tester.pumpAndSettle();
        expect(find.textContaining('showing'), findsOneWidget);
        expect(tester.getRect(sw), off);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('the split is cut, not the switch, when the bar is short', (
      tester,
    ) async {
      await _open(tester, [
        for (var i = 1; i <= 20; i++) _new(i),
        _set(21),
        _set(22),
      ], window: const Size(800, 600));
      await _fillCurrentAccount(tester);
      await _fillNewAccount(tester);
      await _type(tester, 'bulk-pattern', 'pj{n}');
      await _goReview(tester);
      final sw = _key('bulk-problems-switch');
      final off = tester.getRect(sw);
      await tester.tap(sw);
      await tester.pumpAndSettle();
      expect(tester.getRect(sw), off);
      expect(tester.takeException(), isNull);
    });
  });

  group('UI-R-80: the new name is whole, the current one is cut', () {
    testWidgets('at 800 x 600 SCREEN22 to SCREEN24 are not cut', (
      tester,
    ) async {
      await _open(tester, [
        _new(1, name: 'NAME0001'),
        _new(2, name: 'NAME0002'),
        _new(3, name: 'NAME0003'),
      ], window: const Size(800, 600));
      await _fillNewAccount(tester);
      await _type(tester, 'bulk-pattern', 'SCREEN{n}');
      await _type(tester, 'bulk-start', '22');
      await _goReview(tester);
      for (final (i, name) in [
        (1, 'SCREEN22'),
        (2, 'SCREEN23'),
        (3, 'SCREEN24'),
      ]) {
        final paragraph = tester.renderObject<RenderParagraph>(
          _rowText(i, name),
        );
        expect(paragraph.didExceedMaxLines, isFalse, reason: name);
        expect(
          paragraph.size.width,
          greaterThanOrEqualTo(paragraph.getMaxIntrinsicWidth(double.infinity)),
          reason: name,
        );
      }
      // The current name gives way, and the tooltip says both.
      final tip = tester.widget<CustomTooltip>(
        find.ancestor(
          of: find.descendant(
            of: _key('bulk-review-cell-name-${_mac(1)}'),
            matching: find.byIcon(Icons.arrow_forward),
          ),
          matching: find.byType(CustomTooltip),
        ),
      );
      expect(tip.message, 'NAME0001 to SCREEN22');
      expect(tip.enabled, isTrue);
    });
  });

  group('UI-R-83: the model is in the secondary colour', () {
    testWidgets('as the board has it', (tester) async {
      await _open(tester, [_new(1), _new(2)]);
      await _fillNewAccount(tester);
      await _goReview(tester);
      final t = AppText.of(tester.element(_dialog));
      final text = tester.widget<Text>(_rowText(1, 'PT-FAKE1'));
      expect(text.style?.color, t.secondary);
    });
  });
}

/// Whether the text at [at] is shown whole: not cut by its line.
void _expectWhole(WidgetTester tester, Finder at, String reason) {
  final paragraph = tester.renderObject<RenderParagraph>(at);
  expect(paragraph.didExceedMaxLines, isFalse, reason: reason);
  expect(
    paragraph.size.width,
    greaterThanOrEqualTo(paragraph.getMaxIntrinsicWidth(double.infinity)),
    reason: reason,
  );
}

/// The rows of the open review that are built, as unit numbers.
List<int> _visibleRows(int count) => [
  for (var i = 1; i <= count; i++)
    if (_row(i).evaluate().isNotEmpty) i,
];

void _reviewTableFixTests() {
  group('QA-068: the Model column fits the real models at 800 x 600', () {
    testWidgets('PT-RQ25KE and PT-RZ34K are whole, IP gives up the room', (
      tester,
    ) async {
      await _open(tester, [
        _new(1, model: 'PT-RQ25KE'),
        _new(2, model: 'PT-RZ34K'),
      ], window: const Size(800, 600));
      await _fillNewAccount(tester);
      await _goReview(tester);

      _expectWhole(tester, _rowText(1, 'PT-RQ25KE'), 'PT-RQ25KE');
      _expectWhole(tester, _rowText(2, 'PT-RZ34K'), 'PT-RZ34K');
      for (final i in [1, 2]) {
        final tip = tester.widget<CustomTooltip>(
          find.descendant(
            of: _key('bulk-review-cell-model-${_mac(i)}'),
            matching: find.byType(CustomTooltip),
          ),
        );
        expect(tip.enabled, isFalse);
      }

      final row = tester.getRect(_row(1));
      final marker = tester.getRect(_key('bulk-review-cell-mark-${_mac(1)}'));
      final model = tester.getRect(_key('bulk-review-cell-model-${_mac(1)}'));
      final ip = tester.getRect(_key('bulk-review-cell-ip-${_mac(1)}'));
      final name = tester.getRect(_key('bulk-review-cell-name-${_mac(1)}'));
      final mac = tester.getRect(_key('bulk-review-cell-mac-${_mac(1)}'));
      // Model 80 -> 100, IP 234 -> 214: the same total, so the Name and MAC
      // columns start where they did.
      expect(model.width, 100);
      expect(ip.width, 214);
      expect(model.width + ip.width, 80 + 234);
      expect(name.left, row.left + 32 + 80 + 234);
      expect(name.width, row.width - (32 + 80 + 234) - 146);
      expect(mac.width, 146);
      expect(mac.right, row.right);
      expect(marker.width, 32);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the regular widths stay, with IP on or off', (tester) async {
      await _open(tester, [
        _new(1, model: 'PT-RQ25KE'),
      ], window: const Size(1280, 720));
      await _fillNewAccount(tester);
      await _goReview(tester);
      expect(
        tester.getSize(_key('bulk-review-cell-model-${_mac(1)}')).width,
        112,
      );
      expect(tester.getSize(_key('bulk-review-cell-ip-${_mac(1)}')).width, 256);
    });
  });

  group('UI-R-84: Show only problems opens on when a name is refused', () {
    testWidgets('on with the 2 refused rows, off when none, off after a fix', (
      tester,
    ) async {
      await _open(tester, [_new(1), _new(2, name: 'Stage2'), _new(3)]);
      await _fillNewAccount(tester);
      await _type(tester, 'bulk-pattern', 'pj{n}');
      await _goReview(tester);

      final sw = _key('bulk-problems-switch');
      expect(tester.widget<Switch>(sw).value, isTrue);
      expect(tester.widget<Switch>(sw).onChanged, isNotNull);
      expect(_row(1), findsOneWidget);
      expect(_row(2), findsNothing);
      expect(_row(3), findsOneWidget);
      expect(find.text('all not set up, showing 2'), findsOneWidget);

      // The operator can still switch it off.
      await tester.tap(sw);
      await tester.pumpAndSettle();
      expect(tester.widget<Switch>(sw).value, isFalse);
      expect(_row(2), findsOneWidget);

      // Back and Review again re-apply the rule from the current state.
      await _goBack(tester);
      await _type(tester, 'bulk-pattern', 'PJ{n}');
      await _goReview(tester);
      final fixed = tester.widget<Switch>(sw);
      expect(fixed.value, isFalse);
      expect(fixed.onChanged, isNull);
      expect(_row(2), findsOneWidget);

      // Break it again: on again, although it was left off before.
      await _goBack(tester);
      await _type(tester, 'bulk-pattern', 'pj{n}');
      await _goReview(tester);
      expect(tester.widget<Switch>(sw).value, isTrue);
    });

    testWidgets('with no refused name it opens off and disabled', (
      tester,
    ) async {
      await _open(tester, [_new(1), _new(2)]);
      await _fillNewAccount(tester);
      await _goReview(tester);
      final sw = tester.widget<Switch>(_key('bulk-problems-switch'));
      expect(sw.value, isFalse);
      expect(sw.onChanged, isNull);
      expect(_row(1), findsOneWidget);
      expect(_row(2), findsOneWidget);
    });
  });

  group('UI-R-86: arrows and new names form straight columns', () {
    for (final window in [const Size(1280, 720), const Size(800, 600)]) {
      testWidgets('mixed name lengths at '
          '${window.width.toInt()} x ${window.height.toInt()}', (tester) async {
        const names = [
          'A',
          'BBBBBBBB',
          'CCC',
          'DDDDDDD',
          'E',
          'FFFFFF',
          'GGGGGGGG',
          'HH',
          'IIIII',
          'J',
          'KKKKKKKK',
          'LLLL',
        ];
        await _open(tester, [
          for (var i = 1; i <= 12; i++) _new(i, name: names[i - 1]),
        ], window: window);
        await _fillNewAccount(tester);
        await _type(tester, 'bulk-pattern', 'PJ{n}');
        await _goReview(tester);

        final rows = _visibleRows(12);
        expect(rows.length, greaterThanOrEqualTo(6));
        final arrowX = <double>{};
        final nameX = <double>{};
        for (final i in rows) {
          arrowX.add(tester.getTopLeft(_inRow(i, Icons.arrow_forward)).dx);
          final next = _rowText(i, 'PJ$i');
          nameX.add(tester.getTopLeft(next).dx);
          _expectWhole(tester, next, 'PJ$i');
        }
        expect(arrowX.length, 1, reason: '$arrowX');
        expect(nameX.length, 1, reason: '$nameX');
        // Right of the arrow, and the current name left of it.
        expect(nameX.first, greaterThan(arrowX.first));
        expect(tester.takeException(), isNull);
      });

      testWidgets('with refused 9-character names too, and a kept name '
          'at '
          '${window.width.toInt()} x ${window.height.toInt()}', (tester) async {
        await _open(tester, [
          _new(1, name: 'NAME0001'),
          _new(2, name: 'N2'),
          _new(3, name: 'NAME0003'),
        ], window: window);
        await _fillNewAccount(tester);
        await _type(tester, 'bulk-pattern', 'SCREEN{n}');
        await _type(tester, 'bulk-start', '98');
        await _goReview(tester);
        // SCREEN98, SCREEN99 fit; SCREEN100 is refused (9 characters), so the
        // filter is on and only it shows.
        expect(tester.widget<Switch>(_key('bulk-problems-switch')).value, true);
        await tester.tap(_key('bulk-problems-switch'));
        await tester.pumpAndSettle();

        final arrowX = <double>{};
        final nameX = <double>{};
        for (final (i, next) in [
          (1, 'SCREEN98'),
          (2, 'SCREEN99'),
          (3, 'SCREEN100'),
        ]) {
          arrowX.add(tester.getTopLeft(_inRow(i, Icons.arrow_forward)).dx);
          final text = _rowText(i, next);
          nameX.add(tester.getTopLeft(text).dx);
          _expectWhole(tester, text, next);
        }
        expect(arrowX.length, 1, reason: '$arrowX');
        expect(nameX.length, 1, reason: '$nameX');
      });
    }

    group('UI-R-87: the pair sits right after the longest current name', () {
      const names = ['A', 'BBBBBBBB', 'CCC', 'DDDDDDD', 'E', 'FFFFFF'];

      Future<void> openPair(WidgetTester tester, Size window) async {
        await _open(tester, [
          for (var i = 1; i <= 6; i++) _new(i, name: names[i - 1]),
        ], window: window);
        await _fillNewAccount(tester);
        await _type(tester, 'bulk-pattern', 'PJ{n}');
        await _goReview(tester);
      }

      testWidgets('at 1280 x 720 the arrow is after the widest current name '
          'and the new name ends well before MAC', (tester) async {
        await openPair(tester, const Size(1280, 720));
        final widest = tester
            .renderObject<RenderParagraph>(_rowText(2, 'BBBBBBBB'))
            .getMaxIntrinsicWidth(double.infinity)
            .ceilToDouble();
        final cell = tester.getTopLeft(
          _key('bulk-review-cell-name-${_mac(2)}'),
        );
        final arrowX = <double>{};
        for (var i = 1; i <= 6; i++) {
          arrowX.add(tester.getTopLeft(_inRow(i, Icons.arrow_forward)).dx);
          final macLeft = tester
              .getTopLeft(_key('bulk-review-cell-mac-${_mac(i)}'))
              .dx;
          final next = tester.getTopRight(_rowText(i, 'PJ$i')).dx;
          expect(next, lessThan(macLeft - 100), reason: 'row $i');
        }
        expect(arrowX.length, 1, reason: '$arrowX');
        // Cell left + the 16 px padding + the widest current name + the gap.
        expect(arrowX.first, moreOrLessEquals(cell.dx + 16 + widest + 6));
        // No current name is cut.
        for (var i = 1; i <= 6; i++) {
          _expectWhole(tester, _rowText(i, names[i - 1]), names[i - 1]);
        }
      });

      testWidgets('at 800 x 600 the arrow and the new name keep their x', (
        tester,
      ) async {
        // Long current names: the room cap applies, as before this rule.
        await _open(tester, [
          _new(1, name: 'HALLNORTHSTAGE01'),
          _new(2, name: 'HALLNORTHSTAGE02'),
          _new(3, name: 'HALLNORTHSTAGE03'),
        ], window: const Size(800, 600));
        await _fillNewAccount(tester);
        await _type(tester, 'bulk-pattern', 'SCREEN{n}');
        await _goReview(tester);
        final arrow = tester.getTopLeft(_inRow(2, Icons.arrow_forward)).dx;
        final next = tester.getTopLeft(_rowText(2, 'SCREEN2')).dx;
        final cell = tester.getTopLeft(
          _key('bulk-review-cell-name-${_mac(2)}'),
        );
        // The values of the layout at e84767e, before the current part got
        // its own width.
        expect(arrow - cell.dx, 91);
        expect(next - cell.dx, 111);
        for (var i = 1; i <= 3; i++) {
          expect(
            tester.getTopLeft(_inRow(i, Icons.arrow_forward)).dx,
            arrow,
            reason: 'row $i',
          );
        }
      });
    });

    group('QA-071: the new name is never cut at 800 x 600', () {
      testWidgets('a refused 14-character name next to a one-letter current '
          'name', (tester) async {
        await _open(tester, [
          _new(1, name: 'A'),
          _new(2, name: 'B'),
        ], window: const Size(800, 600));
        await _fillNewAccount(tester);
        await _type(tester, 'bulk-pattern', 'HALLSOUTHSTAG{n}');
        await _goReview(tester);
        for (final i in [1, 2]) {
          _expectWhole(tester, _rowText(i, 'HALLSOUTHSTAG$i'), 'row $i');
        }
        expect(tester.takeException(), isNull);
      });

      testWidgets('a valid 15-character name next to 16-character current '
          'names', (tester) async {
        await _open(tester, [
          _new(1, name: 'HALLNORTHSTAGE01'),
          _new(2, name: 'HALLNORTHSTAGE02'),
        ], window: const Size(800, 600));
        await _fillNewAccount(tester);
        await _type(tester, 'bulk-pattern', 'HALLSOUTHSTAGE{n}');
        await _goReview(tester);
        for (final i in [1, 2]) {
          _expectWhole(tester, _rowText(i, 'HALLSOUTHSTAGE$i'), 'row $i');
        }
        final arrowX = {
          for (final i in [1, 2])
            tester.getTopLeft(_inRow(i, Icons.arrow_forward)).dx,
        };
        expect(arrowX.length, 1);
        expect(tester.takeException(), isNull);
      });
    });

    testWidgets('a row that keeps its name shows the current name across'
        'the cell', (tester) async {
      await _open(tester, [
        _new(1, name: 'PJ1'),
        _new(2, name: 'LONGERNAME2'),
      ], window: const Size(800, 600));
      await _fillNewAccount(tester);
      await _type(tester, 'bulk-pattern', 'PJ{n}');
      await _goReview(tester);
      // Unit 1 keeps PJ1: no arrow in its row, the name starts at the cell.
      expect(_inRow(1, Icons.arrow_forward), findsNothing);
      expect(_inRow(2, Icons.arrow_forward), findsOneWidget);
      expect(
        tester.getTopLeft(_rowText(1, 'PJ1')).dx,
        tester.getTopLeft(_key('bulk-review-cell-name-${_mac(1)}')).dx + 12,
      );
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
