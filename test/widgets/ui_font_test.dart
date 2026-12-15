import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/log_event.dart';
import 'package:projector_grid/features/workspace/presentation/providers/custom_commands_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/event_log_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/event_log_request_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/selection_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';

import '../helpers/app_fonts.dart';
import '../helpers/app_harness.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/provider_harness.dart';
import '../helpers/test_config_dir.dart';

/// The family the first text of [paragraph] resolves to: the root span of a
/// `Text` already carries its style merged over the ambient default.
String? _family(RenderParagraph paragraph) {
  String? family;
  paragraph.text.visitChildren((span) {
    if (span is TextSpan && span.text != null && family == null) {
      family = span.style?.fontFamily;
    }
    return true;
  });
  return family ?? (paragraph.text as TextSpan).style?.fontFamily;
}

void main() {
  useTempConfigDir();
  setUpAll(loadAppFonts);

  testWidgets('app text roles name the ui font', (tester) async {
    for (final theme in [AppTheme.lightTheme, AppTheme.darkTheme]) {
      late AppText t;
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: Builder(
            builder: (context) {
              t = AppText.of(context);
              return const SizedBox();
            },
          ),
        ),
      );
      final roles = {
        'hero': t.hero,
        'dialogTitle': t.dialogTitle,
        'cardTitle': t.cardTitle,
        'label': t.label,
        'body': t.body,
        'description': t.description,
        'caption': t.caption,
        'value': t.value,
      };
      roles.forEach((name, style) {
        expect(style.fontFamily, AppTheme.fontFamily, reason: name);
      });
      expect(t.mono.fontFamily, AppTheme.monoStyle.fontFamily);
      expect(t.monoSmall.fontFamily, AppTheme.monoStyle.fontFamily);
    }
  });

  group('in the main window', () {
    Future<void> pump(WidgetTester tester) async {
      await pumpApp(tester, FakeProtocolService());
      final c = appContainer(tester);
      c.read(workspaceProvider.notifier).setNodes([
        node('1'),
        node('2', x: 300),
      ]);
      c.read(customCommandsProvider.notifier).add('Dynamic', 'OSH:1');
      c.read(selectionProvider.notifier).set({'1'});
      c
          .read(eventLogProvider.notifier)
          .log(
            LogEvent(
              type: LogEventType.alert,
              severity: LogSeverity.error,
              message: 'Error F305',
              projectorIp: '10.0.0.1',
              timestamp: DateTime.now(),
            ),
          );
      c.read(eventLogRequestProvider.notifier).show();
      await tester.pumpAndSettle();
      // The row's actions exist only while the pointer is over the row.
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(
        location: tester.getCenter(find.text('Error F305')),
      );
      await tester.pumpAndSettle();
    }

    String? familyOf(WidgetTester tester, Finder label) => _family(
      tester.renderObject<RenderParagraph>(
        find.descendant(of: label.first, matching: find.byType(RichText)),
      ),
    );

    testWidgets('button labels with their own text style resolve to the ui '
        'font', (tester) async {
      await pump(tester);
      // Groups is a control that already passed: not a Material button.
      for (final label in ['Add projectors', 'Groups', 'On', 'Standby']) {
        expect(find.text(label), findsWidgets, reason: label);
        expect(
          familyOf(tester, find.text(label)),
          AppTheme.fontFamily,
          reason: label,
        );
      }
      for (final tab in ['System', 'Custom']) {
        await tester.tap(find.text(tab));
        await tester.pumpAndSettle();
        final buttons = find.descendant(
          of: find.byType(Scaffold),
          matching: find.bySubtype<ButtonStyleButton>(),
        );
        for (final b in buttons.evaluate()) {
          final texts = find.descendant(
            of: find.byWidget(b.widget),
            matching: find.byType(RichText),
          );
          for (final p in texts.evaluate()) {
            final r = p.renderObject! as RenderParagraph;
            if (r.text.toPlainText().trim().isEmpty) continue;
            if (_family(r) == 'MaterialIcons') continue;
            expect(
              _family(r),
              AppTheme.fontFamily,
              reason: '$tab: ${r.text.toPlainText()}',
            );
          }
        }
      }
      for (final label in ['Locate', 'Open alerts']) {
        if (label == 'Locate') {
          expect(find.text(label), findsWidgets, reason: label);
        }
        for (final e in find.text(label).evaluate()) {
          expect(
            _family(e.renderObject! as RenderParagraph),
            AppTheme.fontFamily,
            reason: label,
          );
        }
      }
    });

    testWidgets('no visible text resolves to a null family', (tester) async {
      await pump(tester);
      for (final tab in ['General', 'System', 'Custom']) {
        await tester.tap(find.text(tab));
        await tester.pumpAndSettle();
        final bare = <String>[];
        for (final e in find.byType(RichText).evaluate()) {
          final r = e.renderObject;
          if (r is! RenderParagraph) continue;
          final text = r.text.toPlainText().trim();
          if (text.isEmpty || _family(r) != null) continue;
          bare.add(text);
        }
        expect(bare, isEmpty, reason: '$tab: texts without a family');
      }
    });
  });
}
