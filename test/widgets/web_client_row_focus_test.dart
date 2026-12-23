import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/features/workspace/domain/web_clients.dart';
import 'package:projector_grid/features/workspace/presentation/providers/web_clients_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/preferences_dialog.dart';

import '../helpers/app_fonts.dart';
import '../helpers/focus_ring_probe.dart';
import '../helpers/list_row_harness.dart';
import '../helpers/test_config_dir.dart';
import '../helpers/workspace_button_ring.dart'
    show pinTraditionalHighlight, shownRingCount;

void main() {
  useTempConfigDir();
  pinTraditionalHighlight();
  setUpAll(loadAppFonts);
  final windows = TargetPlatformVariant.only(TargetPlatform.windows);

  final clients = [
    stagedClient('a', '10.0.0.31'),
    stagedClient('b', '10.0.0.32'),
    stagedClient('c', '10.0.0.33'),
    stagedClient('d', '10.0.0.34'),
  ];
  final signOutAll = find.widgetWithText(OutlinedButton, 'Sign out all');
  final cancel = find.widgetWithText(TextButton, 'Cancel');

  Future<void> setClients(
    WidgetTester tester,
    ProviderContainer c,
    List<WebClient> clients,
  ) async {
    c.read(webClientsProvider.notifier).set(clients);
    await tester.pumpAndSettle();
  }

  /// The Sign out of the client with [ip].
  Finder signOutOf(String ip) => find.ancestor(
    of: find.byTooltip('Sign out $ip'),
    matching: find.byType(IconButton),
  );

  group('the focus stays with its client when', () {
    Future<ProviderContainer> focusSecond(
      WidgetTester tester,
      List<WebClient> clients,
    ) async {
      final c = await pumpWebSessions(tester, clients);
      expect(signOuts(), findsNWidgets(clients.length));
      await tabUntil(tester, signOuts().at(1));
      return c;
    }

    testWidgets('the one above leaves', (tester) async {
      final c = await focusSecond(tester, clients);
      await setClients(tester, c, clients.sublist(1));
      expect(hasFocusInside(tester, signOuts().first), isTrue);
      await pressKey(tester, LogicalKeyboardKey.enter);
      expect(signedOut(c), ['b']);
    }, variant: windows);

    testWidgets('the ones above and below leave at once', (tester) async {
      final c = await focusSecond(tester, clients);
      await setClients(tester, c, [clients[1], clients[3]]);
      await pressKey(tester, LogicalKeyboardKey.enter);
      expect(signedOut(c), ['b']);
    }, variant: windows);

    testWidgets('the list is sorted anew', (tester) async {
      final c = await focusSecond(tester, clients);
      await setClients(tester, c, [
        clients[2],
        clients[0],
        clients[3],
        clients[1],
      ]);
      expect(hasFocusInside(tester, signOuts().at(3)), isTrue);
      await pressKey(tester, LogicalKeyboardKey.enter);
      expect(signedOut(c), ['b']);
    }, variant: windows);

    testWidgets('another client behind the same address leaves', (
      tester,
    ) async {
      final same = [
        for (final id in ['a', 'b', 'c']) stagedClient(id, '10.0.0.31'),
      ];
      final c = await focusSecond(tester, same);
      await setClients(tester, c, same.sublist(1));
      await pressKey(tester, LogicalKeyboardKey.enter);
      expect(signedOut(c), ['b']);
    }, variant: windows);
  });

  group('the focus waits when its own client leaves', () {
    /// How the client with the focus leaves, and what that alone signs out.
    final leaving = {
      'by its own Enter': (WidgetTester t, ProviderContainer c, String id) =>
          pressKey(t, LogicalKeyboardKey.enter),
      'by its own held Space': (
        WidgetTester t,
        ProviderContainer c,
        String id,
      ) => pressKey(t, LogicalKeyboardKey.space, held: true),
      'by itself': (WidgetTester t, ProviderContainer c, String id) =>
          setClients(t, c, [
            for (final client in c.read(webClientsProvider))
              if (client.id != id) client,
          ]),
    };

    for (final (name, start, at, next, above) in [
      ('first', clients, 0, 'b', null),
      ('middle', clients, 1, 'c', 'a'),
      ('last', clients, 3, 'c', 'c'),
      ('only', clients.sublist(0, 1), 0, null, null),
    ]) {
      testWidgets('the $name one', (tester) async {
        for (final MapEntry(key: how, value: leave) in leaving.entries) {
          for (final reachedBack in [false, true]) {
            for (final back in [false, true]) {
              final reason =
                  '$how, reached ${reachedBack ? 'back' : 'forward'}, '
                  'then ${back ? 'Shift+Tab' : 'Tab'}';
              final c = await pumpWebSessions(tester, start);
              final mine = signOutOf(start[at].ip);
              if (reachedBack) await tabStep(tester, back: true);
              await tabUntil(tester, mine, back: reachedBack);
              await leave(tester, c, start[at].id);
              expect(mine, findsNothing, reason: reason);
              expect(focusWaits(), isTrue, reason: reason);
              expect(shownRingCount(tester), 0, reason: reason);
              final done = [...signedOut(c)];

              for (final key in [
                LogicalKeyboardKey.enter,
                LogicalKeyboardKey.space,
              ]) {
                await pressKey(tester, key);
                await pressKey(tester, key, held: true);
              }
              // Neither another client, nor Sign out all, nor Cancel.
              expect(signedOut(c), done, reason: reason);
              expect(find.byType(PreferencesDialog), findsOneWidget);
              expect(focusWaits(), isTrue, reason: reason);

              await tabStep(tester, back: back);
              final id = back ? above : next;
              final target = id != null
                  ? signOutOf(clients.firstWhere((c) => c.id == id).ip)
                  : back
                  ? signOutAll
                  : cancel;
              expect(hasFocusInside(tester, target), isTrue, reason: reason);
              expect(shownRingCount(tester), 1, reason: reason);
              if (id == null) continue;
              await pressKey(tester, LogicalKeyboardKey.enter, held: true);
              expect(signedOut(c), [...done, id], reason: reason);
            }
          }
        }
      }, variant: windows);
    }

    testWidgets('and one at its place does not get the key', (tester) async {
      final c = await pumpWebSessions(tester, clients.sublist(0, 3));
      await tabUntil(tester, signOuts().at(1));
      await setClients(tester, c, [clients[0], clients[2]]);
      await setClients(tester, c, [clients[0], clients[3], clients[2]]);
      await pressKey(tester, LogicalKeyboardKey.enter);
      expect(signedOut(c), isEmpty);
      await tabStep(tester);
      await pressKey(tester, LogicalKeyboardKey.enter);
      expect(signedOut(c), ['d']);
    }, variant: windows);

    testWidgets('and it comes back', (tester) async {
      final c = await pumpWebSessions(tester, clients);
      await tabUntil(tester, signOuts().at(1));
      await setClients(tester, c, [clients[0], clients[2]]);
      await setClients(tester, c, clients);
      await pressKey(tester, LogicalKeyboardKey.enter);
      expect(signedOut(c), isEmpty);
      await tabStep(tester);
      await pressKey(tester, LogicalKeyboardKey.enter);
      expect(signedOut(c), ['b']);
    }, variant: windows);

    testWidgets('and another section lets it go', (tester) async {
      for (final back in [false, true]) {
        final c = await pumpWebSessions(tester, clients);
        await tabUntil(tester, signOuts().at(1), back: back);
        await setClients(tester, c, [clients[0], clients[2]]);
        expect(focusWaits(), isTrue);
        await tester.tap(find.text('OSC').first, kind: PointerDeviceKind.mouse);
        await tester.pumpAndSettle();
        expect(signOuts(), findsNothing);
        expect(focusWaits(), isFalse);
        await pressKey(tester, LogicalKeyboardKey.enter);
        expect(signedOut(c), isEmpty);
      }
    }, variant: windows);

    testWidgets('and Escape closes the dialog', (tester) async {
      final c = await pumpWebSessions(tester, clients);
      await tabUntil(tester, signOuts().at(1));
      await setClients(tester, c, [clients[0], clients[2]]);
      expect(focusWaits(), isTrue);
      await pressKey(tester, LogicalKeyboardKey.escape);
      expect(find.byType(PreferencesDialog), findsNothing);
      expect(focusWaits(), isFalse);
      expect(signedOut(c), isEmpty);
    }, variant: windows);
  });

  group('out of sight:', () {
    List<WebClient> some(String of, int n) => [
      for (var i = 0; i < n; i++) stagedClient('$of$i', '10.0.1.$of$i'),
    ];
    final own = stagedClient('own', '10.0.0.99');
    final mine = signOutOf('10.0.0.99');
    final many = [...some('a', 8), own, ...some('b', 8)];

    ScrollPosition page(WidgetTester tester) =>
        Scrollable.of(tester.element(signOutAll)).position;

    bool inSight(WidgetTester tester, Finder button) {
      final box =
          Scrollable.of(tester.element(button)).context.findRenderObject()!
              as RenderBox;
      final view = box.localToGlobal(Offset.zero) & box.size;
      final rect = tester.getRect(button);
      return rect.top >= view.top && rect.bottom <= view.bottom;
    }

    void wheel(WidgetTester tester, {required bool down}) =>
        page(tester).pointerScroll(down ? 5000 : -5000);

    for (final (name, before, after) in [
      ('one signs in above', [own], [...some('a', 1), own]),
      (
        'many sign in above',
        [own, ...some('b', 9)],
        [...some('a', 12), own, ...some('b', 9)],
      ),
      (
        'many above leave',
        [...some('a', 14), own, ...some('b', 14)],
        [...some('a', 1), own, ...some('b', 14)],
      ),
      (
        'it is sorted to the end',
        [own, ...some('b', 14)],
        [...some('b', 14), own],
      ),
      (
        'it is sorted to the start',
        [...some('a', 14), own],
        [own, ...some('a', 14)],
      ),
    ]) {
      testWidgets('the client with the focus stays in view when $name', (
        tester,
      ) async {
        final c = await pumpWebSessions(tester, before);
        await tabUntil(tester, mine);
        c.read(webClientsProvider.notifier).set(after);
        // The list is drawn anew, then scrolled.
        await tester.pump();
        await tester.pump();
        expect(inSight(tester, mine), isTrue);
        expect(hasFocusInside(tester, mine), isTrue);
        expect(shownRingCount(tester), 1);
        await pressKey(tester, LogicalKeyboardKey.enter, held: true);
        expect(signedOut(c), ['own']);
      }, variant: windows);
    }

    for (final (name, button, down, gone) in [
      ('a client above', mine, true, 'own'),
      ('a client below', mine, false, 'own'),
      ('Sign out all', signOutAll, true, 'all'),
    ]) {
      testWidgets('$name takes no key after the wheel, the first one brings it '
          'back', (tester) async {
        for (final key in [
          LogicalKeyboardKey.enter,
          LogicalKeyboardKey.space,
        ]) {
          final c = await pumpWebSessions(tester, many);
          await tabUntil(tester, button);
          wheel(tester, down: down);
          await tester.pumpAndSettle();
          expect(inSight(tester, button), isFalse);

          await pressKey(tester, key, held: true);
          expect(signedOut(c), isEmpty);
          expect(inSight(tester, button), isTrue);
          expect(hasFocusInside(tester, button), isTrue);
          await pressKey(tester, key);
          expect(signedOut(c), [gone]);
        }
      }, variant: windows);
    }

    testWidgets('a client that moved after a click takes no key, the first one '
        'brings it back', (tester) async {
      final c = await pumpWebSessions(tester, [own, ...some('b', 9)]);
      await tabUntil(tester, mine);
      await tester.tap(
        find.text('Signed-in clients'),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();
      final at = page(tester).pixels;
      await setClients(tester, c, [...some('a', 12), own, ...some('b', 9)]);
      // The mouse is in use: the page stays.
      expect(page(tester).pixels, at);
      expect(hasFocusInside(tester, mine), isTrue);
      expect(inSight(tester, mine), isFalse);
      await pressKey(tester, LogicalKeyboardKey.enter, held: true);
      expect(signedOut(c), isEmpty);
      expect(inSight(tester, mine), isTrue);
      await pressKey(tester, LogicalKeyboardKey.enter);
      expect(signedOut(c), ['own']);
    }, variant: windows);

    testWidgets('the page does not scroll for another control, nor for a '
        'change that leaves the client where it was', (tester) async {
      final more = [...some('n', 5), ...many];
      for (final (name, focus, after) in [
        ('Sign out all', signOutAll, more),
        ('Cancel', cancel, more),
        ('below', mine, [...many, ...some('n', 5)]),
        (
          'seen again',
          mine,
          [
            for (final c in many)
              WebClient(
                id: c.id,
                ip: c.ip,
                role: c.role,
                pages: c.pages,
                lastSeen: DateTime(2027),
              ),
          ],
        ),
      ]) {
        final c = await pumpWebSessions(tester, many);
        await tabUntil(tester, focus);
        wheel(tester, down: false);
        await tester.pumpAndSettle();
        final at = page(tester).pixels;
        await setClients(tester, c, after);
        expect(page(tester).pixels, at, reason: name);
        expect(hasFocusInside(tester, focus), isTrue, reason: name);
      }
    }, variant: windows);
  });

  testWidgets('no row moves while the focus waits', (tester) async {
    // From Sign out all, as the page is scrolled to what has the focus.
    List<Rect> rects() {
      final from = tester.getTopLeft(signOutAll);
      return [
        for (final f in [signOutAll, signOuts().at(0), signOuts().at(1)])
          tester.getRect(f).shift(-from),
        tester.getRect(cancel),
        tester.getRect(find.byType(PreferencesDialog)),
      ];
    }

    final rest = [clients[0], clients[2]];
    var c = await pumpWebSessions(tester, clients.sublist(0, 3));
    await setClients(tester, c, rest);
    final without = rects();

    c = await pumpWebSessions(tester, clients.sublist(0, 3));
    await tabUntil(tester, signOuts().at(1));
    await setClients(tester, c, rest);
    expect(focusWaits(), isTrue);
    expect(rects(), without);
    await tabStep(tester);
    expect(rects(), without);
  }, variant: windows);

  testWidgets('a click leaves the focus where it was', (tester) async {
    final c = await pumpWebSessions(tester, clients);
    await tester.ensureVisible(signOuts().at(1));
    await tester.pumpAndSettle();
    await tester.tap(signOuts().at(1), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(signedOut(c), ['b']);
    expect(focusWaits(), isFalse);
    await pressKey(tester, LogicalKeyboardKey.enter);
    expect(signedOut(c), ['b']);

    // The focus was on the very button that is clicked.
    await tabUntil(tester, signOutOf('10.0.0.33'));
    await tester.tap(signOutOf('10.0.0.33'), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(focusWaits(), isTrue);
    await pressKey(tester, LogicalKeyboardKey.enter);
    expect(signedOut(c), ['b', 'c']);
  }, variant: windows);
}
