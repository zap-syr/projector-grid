import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/projector_node.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/edge_blending/edge_blending_dialog.dart';

import '../helpers/app_fonts.dart';
import '../helpers/canvas_legend_probe.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/test_config_dir.dart';

const _a = ProjectorNode(
  id: 'a',
  name: 'PRJ-01',
  ipAddress: '10.0.0.1',
  x: 0,
  y: 0,
  connectionStatus: ConnectionStatus.connected,
);
const _b = ProjectorNode(
  id: 'b',
  name: 'PRJ-02',
  ipAddress: '10.0.0.2',
  x: 200,
  y: 0,
  connectionStatus: ConnectionStatus.connected,
);

void main() {
  useTempConfigDir();
  // The real fonts: the legend's line height is the font's.
  setUpAll(loadAppFonts);

  for (final size in const [Size(800, 600), Size(1920, 1080)]) {
    testWidgets('canvas legend draws at full size when it fits, Edge Blending '
        'pair at ${size.width.toInt()} x ${size.height.toInt()}', (
      tester,
    ) async {
      final fake = FakeProtocolService()
        ..rawResponses.addAll({
          'QVX:EDBI0': 'EDBI0=+00001',
          'QID': 'PT-RQ35K',
          'QGL': '1',
          'QGR': '1',
          'QVX:ELWI0': 'ELWI0=+00192',
          'QVX:ERWI0': 'ERWI0=+00192',
          'QJI': '000,000,000,000',
        });
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [protocolServiceProvider.overrideWithValue(fake)],
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: TextButton(
                    onPressed: () => showDialog<void>(
                      context: context,
                      builder: (_) => EdgeBlendingDialog(nodes: [_a, _b]),
                    ),
                    child: const Text('open'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expectLegendAtFullSize(tester, reason: 'Blend tab');
      expect(tester.takeException(), isNull);
    });
  }
}
