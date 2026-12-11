import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/projector_node.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/selection_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/projector_card.dart';

import '../helpers/fake_protocol_service.dart';
import '../helpers/test_config_dir.dart';

void main() {
  // The Arrange item of the menu reads the app settings and Alignment mode.
  useTempConfigDir();

  late List<String> invoked;
  late FocusNode canvas;

  Future<void> pumpCard(
    WidgetTester tester, {
    bool hasGroup = true,

    /// The ids selected on the canvas; the card under test has the id '1'.
    Set<String> selection = const {},
  }) async {
    invoked = [];
    VoidCallback record(String name) =>
        () => invoked.add(name);
    canvas = FocusNode(debugLabel: 'canvas');
    addTearDown(canvas.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          selectionProvider.overrideWithBuild((ref, notifier) => selection),
          protocolServiceProvider.overrideWithValue(FakeProtocolService()),
        ],
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          // Stands in for the canvas: holds focus and has its own Esc.
          home: CallbackShortcuts(
            bindings: {
              const SingleActivator(LogicalKeyboardKey.escape): record(
                'canvasEscape',
              ),
            },
            child: Focus(
              focusNode: canvas,
              autofocus: true,
              child: Scaffold(
                body: Stack(
                  children: [
                    ProjectorCard(
                      node: const ProjectorNode(
                        id: '1',
                        name: 'PT-RQ25K',
                        ipAddress: '10.0.0.1',
                        x: 40,
                        y: 40,
                      ),
                      dragOverrides: ValueNotifier(const {}),
                      zoom: 1,
                      onTap: record('tap'),
                      onPanDown: (_) {},
                      onPanUpdate: (_) {},
                      onPanEnd: (_) {},
                      onEdit: record('edit'),
                      onQuickStatus: record('quickStatus'),
                      onDelete: record('delete'),
                      onColorCorrection: record('color'),
                      onBrightnessControl: record('brightness'),
                      onGeometryCorrection: record('geometry'),
                      onEdgeBlending: record('edgeBlending'),
                      onRemotePreview: record('preview'),
                      onSelectGroup: hasGroup ? record('selectGroup') : null,
                      buildGroupMenuItems: () => [
                        MenuItemButton(
                          onPressed: record('assign'),
                          child: const Text('Stage'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> openMenu(WidgetTester tester) async {
    await tester.tap(find.text('PT-RQ25K'), buttons: kSecondaryButton);
    await tester.pumpAndSettle();
  }

  const items = [
    'Edit',
    'Quick status',
    'Brightness Control',
    'Color Correction',
    'Geometry Correction',
    'Edge Blending',
    'Remote Preview',
    'Open in Browser',
    'Select in Group',
    'Assign to Group',
    'Delete',
  ];

  testWidgets('right-click shows every menu item', (tester) async {
    await pumpCard(tester);
    await openMenu(tester);
    for (final label in items) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
  });

  const wiring = {
    'Edit': 'edit',
    'Quick status': 'quickStatus',
    'Brightness Control': 'brightness',
    'Color Correction': 'color',
    'Geometry Correction': 'geometry',
    'Edge Blending': 'edgeBlending',
    'Remote Preview': 'preview',
    'Select in Group': 'selectGroup',
    'Delete': 'delete',
  };
  for (final MapEntry(key: label, value: callback) in wiring.entries) {
    testWidgets('"$label" runs its callback and closes the menu', (
      tester,
    ) async {
      await pumpCard(tester);
      await openMenu(tester);
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      expect(invoked, [callback]);
      expect(find.text('Edit'), findsNothing);
    });
  }

  testWidgets('Esc closes the menu, not the canvas, and focus goes back', (
    tester,
  ) async {
    await pumpCard(tester);
    expect(canvas.hasPrimaryFocus, isTrue);
    await openMenu(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Edit'), findsNothing);
    expect(invoked, isEmpty);
    expect(canvas.hasPrimaryFocus, isTrue);
  });

  testWidgets('Assign to Group opens the group submenu', (tester) async {
    await pumpCard(tester);
    await openMenu(tester);
    await tester.tap(find.text('Assign to Group'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Stage'));
    await tester.pumpAndSettle();
    expect(invoked, ['assign']);
  });

  Finder header(Finder matching) => find.descendant(
    of: find.byKey(const ValueKey('card-menu-header')),
    matching: matching,
  );

  testWidgets('card menu header reads N selected for a clicked card in a '
      'multi selection', (tester) async {
    await pumpCard(tester, selection: {'1', '2', '3'});
    await openMenu(tester);
    expect(header(find.text('3 selected')), findsOneWidget);
    expect(header(find.text('PT-RQ25K')), findsNothing);
    expect(header(find.text('10.0.0.1')), findsNothing);
    expect(find.textContaining('Clicked'), findsNothing);
    // The items are the same.
    for (final label in items) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
  });

  testWidgets('card menu header shows model and IP for a single card or a '
      'card outside the selection', (tester) async {
    for (final selection in [
      <String>{},
      {'1'},
      {'2', '3'},
    ]) {
      await pumpCard(tester, selection: selection);
      await openMenu(tester);
      expect(header(find.text('PT-RQ25K')), findsOneWidget);
      expect(header(find.text('10.0.0.1')), findsOneWidget);
      expect(find.textContaining('selected'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('Select in Group is disabled without a group', (tester) async {
    await pumpCard(tester, hasGroup: false);
    await openMenu(tester);
    final button = tester.widget<MenuItemButton>(
      find.ancestor(
        of: find.text('Select in Group'),
        matching: find.byType(MenuItemButton),
      ),
    );
    expect(button.onPressed, isNull);
  });
}
