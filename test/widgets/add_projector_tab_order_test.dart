import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/add_projector/discover_tab.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/add_projector_dialog.dart';

import '../helpers/dialog_button_ring.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/focus_clear_probe.dart' show tabOnce;
import '../helpers/focus_ring_probe.dart';
import '../helpers/test_config_dir.dart';

class _PopCounter extends NavigatorObserver {
  int pops = 0;

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) => pops++;
}

Future<_PopCounter> _open(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1600, 1000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final pops = _PopCounter();
  final container = ProviderContainer(
    overrides: [
      protocolServiceProvider.overrideWithValue(FakeProtocolService()),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: AppTheme.darkTheme,
        navigatorObservers: [pops],
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => AddProjectorDialog(
                  existingIps: const [],
                  onAddProjectors: (_) {},
                  loadInterfaces: () async => const [
                    (name: 'Ethernet', address: '192.168.0.5'),
                  ],
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  pops.pops = 0;
  return pops;
}

final _close = find.ancestor(
  of: find.byTooltip('Close'),
  matching: find.byType(IconButton),
);

Finder _password() =>
    find.byKey(const ValueKey('projector-password')).hitTestable();

Future<void> _focusPassword(WidgetTester tester) async {
  await tester.tap(_password());
  await tester.pump();
  expect(hasFocusInside(tester, _password()), isTrue);
}

/// Tabs from the current focus until [target] holds it; false after [max].
Future<bool> _tabTo(WidgetTester tester, Finder target, {int max = 30}) async {
  for (var i = 0; i < max; i++) {
    await tabOnce(tester);
    if (hasFocusInside(tester, target)) return true;
  }
  return false;
}

/// The focus nodes one full Tab (or Shift+Tab) cycle visits, from the
/// current focus until it returns there.
Future<List<FocusNode>> _cycle(
  WidgetTester tester, {
  bool shift = false,
}) async {
  final start = FocusManager.instance.primaryFocus!;
  final seen = <FocusNode>[start];
  for (var i = 0; i < 60; i++) {
    await tabOnce(tester, shift: shift);
    final now = FocusManager.instance.primaryFocus!;
    if (now == start) return seen;
    seen.add(now);
  }
  fail('the Tab cycle never came back to its start');
}

void main() {
  useTempConfigDir();
  pinTraditionalHighlight();

  testWidgets('tab from the password field reaches the close button', (
    tester,
  ) async {
    await _open(tester);
    await _focusPassword(tester);
    expect(await _tabTo(tester, _close), isTrue);
  });

  testWidgets('tab from the password field reaches the close button on IP '
      'range', (tester) async {
    await _open(tester);
    await tester.tap(find.text('IP range'));
    await tester.pumpAndSettle();
    await _focusPassword(tester);
    expect(await _tabTo(tester, _close), isTrue);
  });

  testWidgets('tab from the password field reaches the close button on '
      'Discover', (tester) async {
    await _open(tester);
    await tester.tap(find.text('Discover'));
    await tester.pumpAndSettle();
    await _focusPassword(tester);
    expect(await _tabTo(tester, _close), isTrue);
  });

  testWidgets('shift tab walks the add projectors dialog in exact reverse', (
    tester,
  ) async {
    await _open(tester);
    await _focusPassword(tester);
    final start = FocusManager.instance.primaryFocus!;
    final forward = await _cycle(tester);
    expect(forward.length, greaterThan(3));
    bool onCycle(Finder target) {
      final root = tester.element(target.first);
      return forward.any((n) {
        var inside = false;
        n.context!.visitAncestorElements((e) {
          inside = e == root;
          return !inside;
        });
        return inside;
      });
    }

    expect(onCycle(_close), isTrue, reason: 'the close button is on the cycle');
    expect(
      onCycle(
        find.byWidgetPredicate(
          (w) => w.runtimeType.toString().startsWith('SegmentedTabs'),
        ),
      ),
      isTrue,
      reason: 'the tab switcher is on the cycle',
    );
    // Back at the start; the reverse cycle visits the same nodes backwards.
    expect(FocusManager.instance.primaryFocus, start);
    final backward = await _cycle(tester, shift: true);
    expect(backward, [forward.first, ...forward.skip(1).toList().reversed]);
  });

  testWidgets('each tab keeps its own focus across a tab switch', (
    tester,
  ) async {
    await _open(tester);
    await _focusPassword(tester);
    final addressNode = FocusManager.instance.primaryFocus!;

    await tester.tap(find.text('IP range'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('range-to')).hitTestable());
    await tester.pump();
    final rangeNode = FocusManager.instance.primaryFocus!;
    expect(rangeNode, isNot(addressNode));

    await tester.tap(find.text('Address'));
    await tester.pumpAndSettle();
    expect(FocusManager.instance.primaryFocus, addressNode);

    await tester.tap(find.text('IP range'));
    await tester.pumpAndSettle();
    expect(FocusManager.instance.primaryFocus, rangeNode);
  });

  testWidgets('a hidden tab never takes focus from a Tab walk', (tester) async {
    await _open(tester);
    await _focusPassword(tester);
    for (final n in await _cycle(tester)) {
      final ctx = n.context!;
      var hidden = false;
      ctx.visitAncestorElements((e) {
        if (e.widget is Offstage && (e.widget as Offstage).offstage) {
          hidden = true;
        }
        return !hidden;
      });
      expect(hidden, isFalse);
    }
  });

  testWidgets('enter on the focused close button closes the dialog once', (
    tester,
  ) async {
    final pops = await _open(tester);
    await _focusPassword(tester);
    expect(await _tabTo(tester, _close), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.byType(AddProjectorDialog), findsNothing);
    expect(pops.pops, 1);
  });

  testWidgets('escape closes the dialog from a field', (tester) async {
    final pops = await _open(tester);
    await _focusPassword(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(AddProjectorDialog), findsNothing);
    expect(pops.pops, 1);
  });

  group('switching tabs puts focus inside the new tab', () {
    Finder switcherTab(String label) => find
        .ancestor(of: find.text(label), matching: find.byType(InkWell))
        .first;

    bool onField() {
      final ctx = FocusManager.instance.primaryFocus?.context;
      if (ctx == null) return false;
      return ctx.widget is EditableText ||
          ctx.findAncestorWidgetOfExactType<EditableText>() != null;
    }

    void expectInsideATab(String reason) {
      final node = FocusManager.instance.primaryFocus;
      expect(node, isNotNull, reason: reason);
      expect(node, isNot(isA<FocusScopeNode>()), reason: reason);
    }

    Future<void> tabToSwitcher(WidgetTester tester, String label) async {
      expect(await _tabTo(tester, switcherTab(label)), isTrue, reason: label);
    }

    for (final key in [LogicalKeyboardKey.enter, LogicalKeyboardKey.space]) {
      testWidgets("switching tabs by keyboard focuses the new tab's first "
          'field (${key.keyLabel.trim().isEmpty ? 'Space' : key.keyLabel})', (
        tester,
      ) async {
        await _open(tester);
        await _focusPassword(tester);
        await tabToSwitcher(tester, 'IP range');
        await tester.sendKeyEvent(key);
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('range-from')), findsOneWidget);
        expect(
          hasFocusInside(
            tester,
            find.byKey(const ValueKey('range-from')).hitTestable(),
          ),
          isTrue,
        );
      });
    }

    testWidgets('revisiting a tab by keyboard after tabbing out focuses its '
        'remembered field', (tester) async {
      await _open(tester);
      await _focusPassword(tester);
      await tabToSwitcher(tester, 'IP range');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      await tabToSwitcher(tester, 'Address');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expectInsideATab('revisit by keyboard');
      expect(onField(), isTrue);
    });

    testWidgets('revisiting a tab by mouse after tabbing out focuses its '
        'remembered field', (tester) async {
      await _open(tester);
      await _focusPassword(tester);
      await tabToSwitcher(tester, 'IP range');
      await tester.tap(find.text('IP range'));
      await tester.pumpAndSettle();
      await tabToSwitcher(tester, 'Address');
      await tester.tap(find.text('Address'));
      await tester.pumpAndSettle();
      expectInsideATab('revisit by mouse');
      expect(onField(), isTrue);
    });

    testWidgets('first visit of discover focuses its first control', (
      tester,
    ) async {
      await _open(tester);
      await tester.tap(find.text('Discover'));
      await tester.pumpAndSettle();
      expectInsideATab('first visit of Discover');
      expect(
        hasFocusInside(tester, find.byType(DiscoverTab)),
        isTrue,
        reason: 'the focus is inside the Discover tab',
      );
    });
  });
}
