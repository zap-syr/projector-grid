import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/presentation/providers/alignment_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/alignment_banner.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/ring_focus.dart';

import '../helpers/fake_protocol_service.dart';
import '../helpers/provider_harness.dart';
import '../helpers/test_config_dir.dart';
import '../helpers/workspace_button_ring.dart';

class _FakeAlignment extends AlignmentNotifier {
  void show({required Set<String> scope, required String focusedId}) =>
      state = state.copyWith(active: true, scope: scope, focusedId: focusedId);
}

/// The banner's nearest button around [text].
Finder _buttonWith(String text) => find
    .ancestor(
      of: find.textContaining(text),
      matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
    )
    .first;

Finder _iconButton(IconData icon) => find
    .ancestor(of: find.byIcon(icon), matching: find.byType(IconButton))
    .first;

void main() {
  useTempConfigDir();
  pinTraditionalHighlight();

  Future<void> pumpBanner(WidgetTester tester, {required double width}) async {
    tester.view.physicalSize = Size(width, 600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          protocolServiceProvider.overrideWithValue(FakeProtocolService()),
          alignmentProvider.overrideWith(_FakeAlignment.new),
        ],
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          home: const Scaffold(body: Column(children: [AlignmentBanner()])),
        ),
      ),
    );
    final c = ProviderScope.containerOf(
      tester.element(find.byType(AlignmentBanner)),
    );
    c.read(workspaceProvider.notifier).setNodes([
      for (var i = 1; i <= 3; i++) node('$i', x: i * 150.0, y: 40),
    ]);
    (c.read(alignmentProvider.notifier) as _FakeAlignment).show(
      scope: {'1', '2', '3'},
      focusedId: '2',
    );
    await tester.pumpAndSettle();
  }

  group('wide banner', () {
    testWidgets('the text buttons wear the pill ring', (tester) async {
      await pumpBanner(tester, width: 1600);
      for (final label in [
        'Neighbours',
        'Show All',
        'Presets',
        'Adjust',
        'Exit',
      ]) {
        await expectRingedButton(
          tester,
          _buttonWith(label),
          radius: RingFocus.buttonRadius,
          face: Size(tester.getSize(_buttonWith(label)).width, 32),
        );
      }
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

    testWidgets('the arrows wear the ring around their 34 x 32 pill', (
      tester,
    ) async {
      await pumpBanner(tester, width: 1600);
      for (final icon in [Icons.chevron_left, Icons.chevron_right]) {
        await expectRingedButton(
          tester,
          _iconButton(icon),
          radius: RingFocus.buttonRadius,
          face: const Size(34, 32),
        );
      }
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
  });

  group('medium and compact banner', () {
    testWidgets('the icon toggles of a medium banner wear the ring', (
      tester,
    ) async {
      await pumpBanner(tester, width: 700);
      for (final icon in [Icons.view_column_outlined, Icons.grid_view]) {
        await expectRingedButton(
          tester,
          _iconButton(icon),
          radius: RingFocus.buttonRadius,
          face: const Size(34, 32),
        );
      }
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

    testWidgets('every compact button, the close icon too, wears the ring', (
      tester,
    ) async {
      await pumpBanner(tester, width: 500);
      for (final icon in [
        Icons.view_column_outlined,
        Icons.grid_view,
        Icons.tune,
        Icons.close,
      ]) {
        await expectRingedButton(
          tester,
          _iconButton(icon),
          radius: RingFocus.buttonRadius,
          face: const Size(34, 32),
        );
      }
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
  });

  testWidgets('the banner and a toggle keep their rects with the ring on', (
    tester,
  ) async {
    await pumpBanner(tester, width: 1600);
    final neighbours = _buttonWith('Neighbours');
    final before = tester.getRect(neighbours);
    final bannerBefore = tester.getRect(find.byType(AlignmentBanner));
    await tabOnto(tester, neighbours);
    expect(tester.getRect(neighbours), before);
    expect(tester.getRect(find.byType(AlignmentBanner)), bannerBefore);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
}
