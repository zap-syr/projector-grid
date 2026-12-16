import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/projector_node.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/color_correction/method_card.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/color_correction_dialog.dart';

import '../helpers/app_fonts.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/test_config_dir.dart';

void main() {
  useTempConfigDir();
  setUpAll(loadAppFonts);

  Future<void> pumpDialog(WidgetTester tester, Size size, int method) async {
    final fake = FakeProtocolService();
    fake.rawResponses.addAll({
      'QVX:CMAI0': 'CMAI0=+0000$method',
      'QTE': '10',
      'QMR': '2048,0000,0000',
      'QMG': '0000,2048,0000',
      'QMB': '0000,0000,2048',
      for (var i = 0; i < 7; i++) 'QVX:C7CS$i': 'C7CS$i=2048,0000,2000',
      'QHR': '138',
      'QHG': '128',
      'QHB': '117',
      'QOR': '113',
      'QOG': '128',
      'QOB': '148',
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
                    builder: (_) => const ColorCorrectionDialog(
                      node: ProjectorNode(
                        id: '1',
                        name: 'P',
                        ipAddress: '10.0.0.1',
                        x: 0,
                        y: 0,
                      ),
                    ),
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
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  // The painted paragraphs: a tab strip lays out each label a second time,
  // unseen (zero opacity), to reserve its bold width.
  Iterable<RenderParagraph> paragraphs(WidgetTester tester) => find
      .descendant(of: find.byType(MethodCard), matching: find.byType(RichText))
      .evaluate()
      .where((e) {
        var unseen = false;
        e.visitAncestorElements((a) {
          final w = a.widget;
          unseen = w is Opacity && w.opacity == 0;
          return !unseen;
        });
        return !unseen;
      })
      .map((e) => e.renderObject! as RenderParagraph);

  for (final size in const [Size(800, 600), Size(1280, 800)]) {
    testWidgets('method segments show every label uncut at '
        '${size.width.toInt()} x ${size.height.toInt()}', (tester) async {
      for (var method = 0; method < 3; method++) {
        await pumpDialog(tester, size, method);
        final labels = paragraphs(tester).where(
          (p) => const [
            'Off',
            '3 colors',
            '7 colors',
          ].contains(p.text.toPlainText()),
        );
        expect(labels, hasLength(3), reason: 'method $method');
        for (final p in labels) {
          final text = p.text.toPlainText();
          expect(
            p.didExceedMaxLines,
            isFalse,
            reason: '"$text" is ellipsized (method $method)',
          );
          final needed = p.getMaxIntrinsicWidth(double.infinity);
          expect(
            needed,
            lessThanOrEqualTo(p.size.width + 0.01),
            reason: '"$text" needs $needed px of ${p.size.width}',
          );
        }
        await tester.pumpWidget(const SizedBox());
      }
    });
  }

  testWidgets('method card heading stays on one line', (tester) async {
    await pumpDialog(tester, const Size(800, 600), 1);
    final heading = paragraphs(tester).where((p) {
      final t = p.text.toPlainText();
      return t == 'Method' || t == 'Match projectors side by side';
    });
    expect(heading, hasLength(2));
    for (final p in heading) {
      expect(p.didExceedMaxLines, isFalse);
      expect(
        p.getMaxIntrinsicWidth(double.infinity),
        lessThanOrEqualTo(p.size.width + 0.01),
        reason: p.text.toPlainText(),
      );
    }
  });
}
