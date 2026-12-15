import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/app_scrollbar.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/confirm_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/dialog_parts.dart';

import '../helpers/scrollbar_probe.dart';
import '../helpers/test_config_dir.dart';

void main() {
  useTempConfigDir();

  testWidgets(
    'a confirm list thumb is at full opacity once the dialog is open',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: windowsTheme(Brightness.dark),
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => ConfirmDialog<String>(
                  icon: Icons.tune,
                  title: 'Apply the change?',
                  targets: [
                    for (var i = 0; i < 12; i++)
                      ConfirmTarget(
                        model: 'RZ34K',
                        address: '192.168.0.${10 + i}',
                      ),
                  ],
                  actions: const [ConfirmAction(label: 'OK', value: 'ok')],
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      // The route's own open animation: the dialog is opaque from 144 ms.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 144));

      final full = argbOf(
        AppScrollbar.thumbColors(windowsTheme(Brightness.dark).colorScheme)
            .idle,
      );
      final bar = find.byType(ConfirmDialog<String>);
      expect(paintedThumb(tester, bar), isNotNull);
      expect(argbOf(paintedThumb(tester, bar)!.color), full);

      // Still full after a scroll and a second of idle.
      await tester.drag(find.byType(ListView).last, const Offset(0, -60));
      await tester.pump(const Duration(seconds: 1));
      expect(argbOf(paintedThumb(tester, bar)!.color), full);
    },
  );

  testWidgets('a dialog body thumb is at full opacity on the first frame', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: windowsTheme(Brightness.light),
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 300,
              height: 200,
              child: DialogScrollBody(
                child: Column(
                  children: [
                    for (var i = 0; i < 30; i++)
                      SizedBox(height: 30, child: Text('line $i')),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    // The overflow flag is read after the first layout.
    await tester.pump();
    final thumb = paintedThumb(tester, find.byType(DialogScrollBody));
    expect(thumb, isNotNull);
    expect(
      argbOf(thumb!.color),
      argbOf(
        AppScrollbar.thumbColors(windowsTheme(Brightness.light).colorScheme)
            .idle,
      ),
    );
  });
}
