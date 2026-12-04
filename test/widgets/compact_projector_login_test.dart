import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/dialog_parts.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/projector_form/projector_login_card.dart';

import '../helpers/app_fonts.dart';

/// The shared one-row login card, alone in a 700 px column. Its two users are
/// Add Projectors > Discover (the defaults) and Projector Network Setup's Add
/// dialog (every option).
Future<TextEditingController> _pump(
  WidgetTester tester, {
  bool lastUsed = false,
  String? subtitle,
  IconData? subtitleIcon,
  bool fixedLabels = false,
  double? height,
  bool autofocusLogin = false,
  VoidCallback? onSubmitted,
  String loginText = '',
  ThemeData? theme,
}) async {
  tester.view.physicalSize = const Size(1000, 600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final login = TextEditingController(text: loginText);
  final password = TextEditingController();
  addTearDown(login.dispose);
  addTearDown(password.dispose);
  await tester.pumpWidget(
    MaterialApp(
      theme: theme ?? AppTheme.darkTheme,
      home: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 700,
            child: CompactProjectorLogin(
              key: const ValueKey('card'),
              login: login,
              password: password,
              lastUsed: lastUsed,
              subtitle: subtitle,
              subtitleIcon: subtitleIcon,
              fixedLabels: fixedLabels,
              height: height,
              autofocusLogin: autofocusLogin,
              onSubmitted: onSubmitted,
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  return login;
}

Finder get _card => find.byKey(const ValueKey('card'));
Finder _inCard(Finder f) => find.descendant(of: _card, matching: f);
Rect _rect(WidgetTester tester, Finder f) => tester.getRect(f);

void main() {
  setUpAll(loadAppFonts);

  group('defaults (Add Projectors > Discover)', () {
    testWidgets('one 66 px row: the heading, then fields of 180 and 200', (
      tester,
    ) async {
      await _pump(tester);
      final card = _rect(tester, _card);
      expect(card.size, const Size(700, 66));
      final login = _rect(tester, find.byType(LoginField));
      final password = _rect(tester, find.byType(PasswordField));
      expect(login.width, 180);
      expect(password.width, 200);
      expect(login.height, dialogFieldHeight);
      expect(password.height, dialogFieldHeight);
      expect(password.left - login.right, 10);
      // The card's border (1) and padding (16) at the right.
      expect(card.right - password.right, 17);
      // 1 border and 12 padding above and below the 40 px field.
      expect(login.top - card.top, 13);
    });

    testWidgets('its words: Optional, or Last used, optional; hints name '
        'the fields', (tester) async {
      await _pump(tester);
      expect(_inCard(find.text('Projector login')), findsOneWidget);
      expect(_inCard(find.text('Optional')), findsOneWidget);
      expect(_inCard(find.text('Login')), findsOneWidget);
      expect(_inCard(find.text('Password')), findsOneWidget);
      expect(_inCard(find.byIcon(Icons.history)), findsNothing);

      await _pump(tester, lastUsed: true);
      expect(_inCard(find.text('Last used, optional')), findsOneWidget);
      expect(_inCard(find.byIcon(Icons.history)), findsNothing);
    });
  });

  group('options (the Add dialog)', () {
    testWidgets('height centres the row in a card of that height', (
      tester,
    ) async {
      await _pump(tester, height: 72);
      final card = _rect(tester, _card);
      expect(card.size, const Size(700, 72));
      final login = _rect(tester, find.byType(LoginField));
      expect(login.center.dy, card.center.dy);
      expect(_rect(tester, find.byType(PasswordField)).width, 200);
      expect(_rect(tester, find.byType(LoginField)).width, 180);
      final tile = _rect(tester, _inCard(find.byType(DialogIconTile)));
      expect(tile.center.dy, card.center.dy);
    });

    testWidgets('subtitle and its icon replace the default words', (
      tester,
    ) async {
      await _pump(
        tester,
        lastUsed: true,
        subtitle: 'Last used',
        subtitleIcon: Icons.history,
      );
      expect(_inCard(find.text('Last used')), findsOneWidget);
      expect(_inCard(find.text('Last used, optional')), findsNothing);
      expect(_inCard(find.byIcon(Icons.history)), findsOneWidget);
    });

    testWidgets('fixed labels stay in front of the value, filled or not', (
      tester,
    ) async {
      await _pump(tester, fixedLabels: true, loginText: 'crew');
      expect(_inCard(find.text('Login')), findsOneWidget);
      expect(_inCard(find.text('Password')), findsOneWidget);
      // Same card, same fields as without them.
      expect(_rect(tester, find.byType(LoginField)).width, 180);
      expect(_rect(tester, _card).height, 66);

      // They are text in front of the value, not a hint: typing keeps them.
      await tester.enterText(find.byKey(const ValueKey('projector-login')), '');
      await tester.pump();
      expect(_inCard(find.text('Login')), findsOneWidget);
    });

    testWidgets('Enter in either field calls onSubmitted', (tester) async {
      var submitted = 0;
      await _pump(tester, onSubmitted: () => submitted++);
      await tester.showKeyboard(find.byKey(const ValueKey('projector-login')));
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.showKeyboard(
        find.byKey(const ValueKey('projector-password')),
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      expect(submitted, 2);
    });

    testWidgets('autofocusLogin puts the focus in the login field', (
      tester,
    ) async {
      await _pump(tester, autofocusLogin: true);
      await tester.pump();
      final field = tester.widget<TextField>(
        find.byKey(const ValueKey('projector-login')),
      );
      expect(field.focusNode!.hasFocus, isTrue);
    });

    for (final theme in [AppTheme.lightTheme, AppTheme.darkTheme]) {
      testWidgets('builds clean with every option, ${theme.brightness.name}', (
        tester,
      ) async {
        await _pump(
          tester,
          lastUsed: true,
          subtitle: 'Last used',
          subtitleIcon: Icons.history,
          fixedLabels: true,
          height: 72,
          theme: theme,
        );
        expect(tester.takeException(), isNull);
      });
    }
  });
}
