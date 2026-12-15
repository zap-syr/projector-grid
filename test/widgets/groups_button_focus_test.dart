import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/projector_group.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/ring_focus.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/groups/group_inline_editor.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/groups/group_row.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/groups/new_group_card.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/manage_groups_dialog.dart';

import '../helpers/app_fonts.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/provider_harness.dart';
import '../helpers/test_config_dir.dart';
import '../helpers/workspace_button_ring.dart';

const _left = ProjectorGroup(
  id: 'g1',
  name: 'Left wall',
  color: 0xFFF97316,
  oscAddress: '/group/left-wall',
);
const _right = ProjectorGroup(
  id: 'g2',
  name: 'Right wall',
  color: 0xFF14B8A6,
  oscAddress: '/group/right-wall',
);

void main() {
  useTempConfigDir();
  pinTraditionalHighlight();
  setUpAll(loadAppFonts);

  /// Manage Groups open in a 1280 x 800 window, or in [size], with [groups].
  Future<void> openDialog(
    WidgetTester tester, {
    Size size = const Size(1280, 800),
    List<ProjectorGroup> groups = const [_left, _right],
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          protocolServiceProvider.overrideWithValue(FakeProtocolService()),
        ],
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (_) => const ManageGroupsDialog(),
                ),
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
    container.listen(workspaceProvider, (_, _) {});
    final ws = container.read(workspaceProvider.notifier);
    ws.setGroups(groups);
    ws.setNodes([
      for (var i = 1; i <= 4; i++)
        node(
          '$i',
          ip: '192.168.0.${10 + i}',
          groupId: i <= 2 ? 'g1' : (i == 3 ? 'g2' : null),
        ),
    ]);
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  group('a group row', () {
    testWidgets('the edit and delete buttons wear a pill ring', (tester) async {
      await openDialog(tester);
      final row = find.byType(GroupRow).first;
      final buttons = buttonsIn(row);
      expect(buttons, findsNWidgets(2));
      for (var i = 0; i < 2; i++) {
        await expectRingedButton(
          tester,
          buttons.at(i),
          radius: RingFocus.buttonRadius,
          face: const Size(34, 32),
        );
      }
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

    testWidgets('the row keeps its rect with the ring on', (tester) async {
      await openDialog(tester);
      final row = find.byType(GroupRow).first;
      final rowRect = tester.getRect(row);
      final buttons = buttonsIn(row);
      final rects = [for (var i = 0; i < 2; i++) tester.getRect(buttons.at(i))];
      for (var i = 0; i < 2; i++) {
        await tabOnto(tester, buttons.at(i));
      }
      expect(tester.getRect(row), rowRect);
      expect([
        for (var i = 0; i < 2; i++) tester.getRect(buttons.at(i)),
      ], rects);
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
  });

  testWidgets('the inline editor\'s Cancel and Save wear a pill ring', (
    tester,
  ) async {
    await openDialog(tester);
    await tester.tap(find.byTooltip('Edit Left wall'));
    await tester.pumpAndSettle();
    final editor = find.byType(GroupInlineEditor);
    expect(editor, findsOneWidget);
    for (final label in ['Cancel', 'Save']) {
      final button = find.descendant(
        of: editor,
        matching: find.ancestor(
          of: find.text(label),
          matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
        ),
      );
      await expectRingedButton(
        tester,
        button,
        radius: RingFocus.buttonRadius,
        face: Size(tester.getSize(button).width, 32),
      );
    }
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  // The body scrolls at 800 x 600: Tab to the editor's buttons (and back)
  // leaves their rings clear of the body's edge and the dialog's shape.
  for (final reverse in [false, true]) {
    testWidgets(
      'at 800 x 600 the editor of the last group keeps its rings in view, '
      '${reverse ? 'Shift+Tab' : 'Tab'}',
      (tester) async {
        await openDialog(
          tester,
          size: const Size(800, 600),
          groups: [
            for (var i = 1; i <= 8; i++)
              ProjectorGroup(
                id: 'g$i',
                name: 'Group $i',
                color: 0xFF3B82F6 + i,
                oscAddress: '/group/g$i',
              ),
          ],
        );
        final edit = find.byTooltip('Edit Group 8');
        await tester.ensureVisible(edit);
        await tester.pumpAndSettle();
        await tester.tap(edit);
        await tester.pumpAndSettle();
        final walk = await tabWalkCuts(
          tester,
          find.byType(GroupInlineEditor),
          steps: 60,
          reverse: reverse,
        );
        expect(walk.stopsInside, greaterThan(1));
        expect(walk.cuts, isEmpty);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.windows),
    );
  }

  testWidgets('Enter on Cancel collapses the editor once', (tester) async {
    await openDialog(tester);
    await tester.tap(find.byTooltip('Edit Left wall'));
    await tester.pumpAndSettle();
    final cancel = find.descendant(
      of: find.byType(GroupInlineEditor),
      matching: find.ancestor(
        of: find.text('Cancel'),
        matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
      ),
    );
    await tabOnto(tester, cancel);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.byType(GroupInlineEditor), findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  group('the new group card', () {
    testWidgets('Cancel and Create group wear a pill ring', (tester) async {
      await openDialog(tester);
      await tester.tap(find.widgetWithText(FilledButton, 'New group'));
      await tester.pumpAndSettle();
      final card = find.byType(NewGroupCard);
      expect(card, findsOneWidget);
      for (final label in ['Cancel', 'Create group']) {
        final button = find.descendant(
          of: card,
          matching: find.ancestor(
            of: find.text(label),
            matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
          ),
        );
        await expectRingedButton(
          tester,
          button,
          radius: RingFocus.buttonRadius,
          face: Size(tester.getSize(button).width, 32),
        );
      }
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

    testWidgets('Cancel keeps its 8 px gap to Create group under the ring', (
      tester,
    ) async {
      await openDialog(tester);
      await tester.tap(find.widgetWithText(FilledButton, 'New group'));
      await tester.pumpAndSettle();
      final cancel = find.descendant(
        of: find.byType(NewGroupCard),
        matching: find.ancestor(
          of: find.text('Cancel'),
          matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
        ),
      );
      final create = find.descendant(
        of: find.byType(NewGroupCard),
        matching: find.ancestor(
          of: find.text('Create group'),
          matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
        ),
      );
      final cancelRect = tester.getRect(cancel);
      final createRect = tester.getRect(create);
      expect(createRect.left - cancelRect.right, 8);
      await tabOnto(tester, create);
      expect(tester.getRect(cancel), cancelRect);
      expect(tester.getRect(create), createRect);
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
  });

  // Behaviour the ring wrappers must not touch.
  group('Enter in a name field', () {
    testWidgets('creates the group from the new group card', (tester) async {
      await openDialog(tester);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(ManageGroupsDialog)),
      );
      await tester.tap(find.widgetWithText(FilledButton, 'New group'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.descendant(
          of: find.byType(NewGroupCard),
          matching: find.byType(TextField),
        ),
        'Back wall',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(
        container.read(workspaceProvider.notifier).groups.map((g) => g.name),
        contains('Back wall'),
      );
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

    testWidgets('saves the editor and collapses it', (tester) async {
      await openDialog(tester);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(ManageGroupsDialog)),
      );
      await tester.tap(find.byTooltip('Edit Left wall'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.descendant(
          of: find.byType(GroupInlineEditor),
          matching: find.byType(TextField),
        ),
        'Left side',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(
        container.read(workspaceProvider.notifier).groups.map((g) => g.name),
        contains('Left side'),
      );
      expect(find.byType(GroupInlineEditor), findsNothing);
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
  });

  testWidgets('an icon button keeps its tooltip with the ring around it', (
    tester,
  ) async {
    await openDialog(tester);
    final edit = find.descendant(
      of: find.byType(GroupRow).first,
      matching: find.byType(IconButton),
    );
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: tester.getCenter(edit.first));
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('Edit Left wall'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
}
