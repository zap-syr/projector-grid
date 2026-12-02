// A column width in monitoring_view.json that the table cannot lay out (zero,
// negative, huge) is left out when the file is read, so Monitoring opens.

import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/core/services/remote_preview_service.dart';
import 'package:projector_grid/features/workspace/domain/monitoring_table_columns.dart';
import 'package:projector_grid/features/workspace/domain/projector_node.dart';
import 'package:projector_grid/features/workspace/presentation/providers/monitoring_view_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/remote_preview_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';

import '../helpers/app_harness.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/test_config_dir.dart';

class _IdlePreview extends RemotePreview {
  @override
  RemotePreviewState build(String host) => const RemotePreviewConnecting();
}

void main() {
  final configDir = useTempConfigDir();

  for (final (name, widths) in <(String, Map<String, num>)>[
    ('negative', {'projector': -80, 'power': -1}),
    ('zero', {'projector': 0, 'power': 0}),
    ('huge', {'projector': 1e9, 'power': 5e8}),
  ]) {
    testWidgets('the Monitoring table with $name column widths in the file '
        'opens, and the widths are left out', (tester) async {
      File('${configDir().path}${Platform.pathSeparator}monitoring_view.json')
          .writeAsStringSync(
            jsonEncode({
              'columns': ['projector', 'power', 'shutter'],
              'columnWidths': {...widths, 'shutter': 140},
            }),
          );
      await pumpApp(
        tester,
        FakeProtocolService(),
        overrides: [remotePreviewProvider.overrideWith2((_) => _IdlePreview())],
      );
      final c = appContainer(tester);
      c.read(workspaceProvider.notifier).setNodes([
        const ProjectorNode(
          id: '1',
          name: 'RZ34K',
          ipAddress: '10.0.0.1',
          x: 0,
          y: 0,
          connectionStatus: ConnectionStatus.connected,
          polled: true,
        ),
      ]);
      expect(c.read(monitoringViewProvider).columnWidths, {'shutter': 140.0});
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.digit2);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(kMonitoringTableMinColumnWidth, lessThan(140));
    });
  }
}
