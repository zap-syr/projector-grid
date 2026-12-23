import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/features/workspace/presentation/providers/app_settings_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/project_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/confirm_dialog.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/project_file_failure_dialog.dart';

import '../helpers/app_fonts.dart';
import '../helpers/app_harness.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/held_project_write.dart';
import '../helpers/poll.dart';
import '../helpers/press_guard.dart';
import '../helpers/provider_harness.dart';
import '../helpers/test_config_dir.dart';

const _saveSentence =
    'The file could not be written. Choose another folder or name.';

/// The visible card of the open dialog (the `Dialog` widget itself spans the
/// window).
Finder _dialogCard() => find
    .descendant(of: find.byType(Dialog), matching: find.byType(Material))
    .first;

void main() {
  final configDir = useTempConfigDir();

  setUpAll(loadAppFonts);

  /// What the injected Save As dialog answers, one entry per call.
  late List<String?> saveAnswers;

  /// Set when the dialog stays open until the test answers it.
  Completer<String?>? saveDialog;
  late int saveCalls;
  late List<String> windowCalls;
  late ProviderContainer container;

  String inConfigDir(String name) =>
      '${configDir().path}${Platform.pathSeparator}$name';

  /// A path whose folder is a plain file, so nothing can be written there.
  String unwritablePath([String name = 'a.pgrid']) {
    final blocker = File(inConfigDir('blocker'))..writeAsStringSync('x');
    return '${blocker.path}${Platform.pathSeparator}$name';
  }

  Future<void> pump(WidgetTester tester) async {
    saveCalls = 0;
    windowCalls = await pumpApp(
      tester,
      FakeProtocolService(),
      overrides: [
        projectSaveDialogProvider.overrideWithValue(({
          required title,
          required defaultName,
          required filterLabel,
          required extension,
          initialDirectory,
        }) async {
          final i = saveCalls++;
          if (saveDialog case final dialog?) return dialog.future;
          return i < saveAnswers.length ? saveAnswers[i] : null;
        }),
      ],
    );
    container = appContainer(tester);
  }

  void makeDirty() =>
      container.read(workspaceProvider.notifier).setNodes([node('1')]);

  /// Lets the file reads and writes the app started finish (they run in real
  /// time, not in the test's fake clock), then settles the frames.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pumpAndSettle();
  }

  /// Waits for [text] to be on screen, then settles the frames.
  Future<void> waitForText(WidgetTester tester, String text) async {
    await pollUntilPumped(
      tester,
      () => find.text(text).evaluate().isNotEmpty,
      reason: 'the text "$text" to show',
    );
    await tester.pumpAndSettle();
  }

  Future<void> mouseTap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder, kind: PointerDeviceKind.mouse);
    await settle(tester);
  }

  /// Save As that fails, so the failure dialog opens.
  Future<void> failSave(WidgetTester tester, {String? path}) async {
    saveAnswers = [path ?? unwritablePath()];
    makeDirty();
    unawaited(container.read(projectStateProvider.notifier).saveProjectAs());
    await waitForText(tester, 'Project not saved');
  }

  setUp(() {
    saveAnswers = [];
    saveDialog = null;
  });

  for (final mode in [ThemeMode.dark, ThemeMode.light]) {
    testWidgets('a failed save shows the dialog in ${mode.name}', (
      tester,
    ) async {
      await pump(tester);
      container.read(appSettingsProvider.notifier).setThemeMode(mode);
      await tester.pumpAndSettle();
      final path = unwritablePath();

      await failSave(tester, path: path);

      expect(find.text('Project not saved'), findsOneWidget);
      expect(find.text(pathBreakingAtSeparators(path)), findsOneWidget);
      expect(find.text(_saveSentence), findsOneWidget);
      expect(find.text('Cancel'), findsOneWidget);
      expect(find.text('Save As...'), findsOneWidget);
      expect(find.byIcon(Icons.error_outline), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a long path wraps inside the dialog', (tester) async {
    await pump(tester);
    final longName =
        '${List.filled(12, 'a-very-long-folder-name').join('-')}.pgrid';
    final path = unwritablePath(longName);

    await failSave(tester, path: path);

    expect(tester.takeException(), isNull);
    final dialog = tester.getRect(_dialogCard());
    expect(dialog.width, lessThanOrEqualTo(440));
    final shown = tester.getRect(find.text(pathBreakingAtSeparators(path)));
    expect(shown.right, lessThanOrEqualTo(dialog.right));
    expect(shown.height, greaterThan(30), reason: 'it wrapped');
  });

  /// The lines the dialog's path is laid out in, each turned back into the
  /// plain path text (no break marks, plain spaces).
  List<String> pathLines(WidgetTester tester, String path) {
    final zeroWidthSpace = String.fromCharCode(0x200B);
    final wordJoiner = String.fromCharCode(0x2060);
    final noBreakSpace = String.fromCharCode(0xA0);
    final paragraph = tester.renderObject<RenderParagraph>(
      find.text(pathBreakingAtSeparators(path)),
    );
    final painter = TextPainter(
      text: paragraph.text,
      textDirection: TextDirection.ltr,
      textScaler: paragraph.textScaler,
    )..layout(maxWidth: paragraph.size.width);
    addTearDown(painter.dispose);
    final text = paragraph.text.toPlainText();
    final lines = <String>[];
    var offset = 0;
    while (offset < text.length) {
      final line = painter.getLineBoundary(TextPosition(offset: offset));
      lines.add(
        text
            .substring(line.start, line.end)
            .replaceAll(zeroWidthSpace, '')
            .replaceAll(wordJoiner, '')
            .replaceAll(noBreakSpace, ' '),
      );
      offset = line.end > offset ? line.end : offset + 1;
    }
    return lines;
  }

  testWidgets('a long path breaks only after a folder separator at 800 x 600', (
    tester,
  ) async {
    await pump(tester);
    tester.view.physicalSize = const Size(800, 600);
    await tester.pumpAndSettle();
    // Cyrillic folder names with spaces and hyphens, which would otherwise be
    // break chances inside a name.
    final shows =
        '${String.fromCharCodes([0x428, 0x43E, 0x443])} 2026 - '
        '${String.fromCharCodes([0x437, 0x430, 0x43B])}';
    final week =
        '${String.fromCharCodes([0x41D, 0x435, 0x434, 0x435, 0x43B, 0x44F])} 3';
    final backups =
        '${String.fromCharCodes([0x420, 0x435, 0x437, 0x435, 0x440, 0x432])} '
        '${String.fromCharCodes([0x43A, 0x43E, 0x43F, 0x438, 0x438])}';
    final sep = Platform.pathSeparator;
    final path = unwritablePath(
      [shows, week, backups, shows, week, 'project.pgrid'].join(sep),
    );

    await failSave(tester, path: path);

    expect(tester.takeException(), isNull);
    final lines = pathLines(tester, path);
    expect(lines.length, greaterThan(1), reason: 'it wrapped');
    for (final line in lines.take(lines.length - 1)) {
      expect(line, endsWith(sep), reason: 'line "$line" ends inside a name');
    }
    expect(lines.join(), path, reason: 'nothing is cut off');
    final dialog = tester.getRect(_dialogCard());
    final shown = tester.getRect(find.text(pathBreakingAtSeparators(path)));
    expect(shown.right, lessThanOrEqualTo(dialog.right));
  });

  testWidgets(
    'a single name longer than the line still wraps, nothing is cut',
    (tester) async {
      await pump(tester);
      final path = unwritablePath('${'x' * 120}.pgrid');

      await failSave(tester, path: path);

      expect(tester.takeException(), isNull);
      final lines = pathLines(tester, path);
      expect(lines.length, greaterThan(2));
      expect(lines.join(), path);
      final dialog = tester.getRect(_dialogCard());
      final shown = tester.getRect(find.text(pathBreakingAtSeparators(path)));
      expect(shown.right, lessThanOrEqualTo(dialog.right));
    },
  );

  testWidgets('Cancel closes the dialog and changes nothing', (tester) async {
    await pump(tester);
    await failSave(tester);

    await mouseTap(tester, find.text('Cancel'));

    expect(find.text('Project not saved'), findsNothing);
    expect(saveCalls, 1);
    expect(container.read(projectStateProvider).isDirty, isTrue);
  });

  testWidgets('Save As... saves with a new dialog and closes', (tester) async {
    await pump(tester);
    final good = inConfigDir('ok.pgrid');
    await failSave(tester);
    saveAnswers = [saveAnswers.first, good];

    await mouseTap(tester, find.text('Save As...'));
    await pollUntilPumped(
      tester,
      () => container.read(projectStateProvider).currentFilePath == good,
      reason: 'the project to be saved as the new file',
    );

    expect(saveCalls, 2);
    expect(find.text('Project not saved'), findsNothing);
    expect(File(good).existsSync(), isTrue);
    expect(container.read(projectStateProvider).currentFilePath, good);
    expect(container.read(projectStateProvider).isDirty, isFalse);
  });

  testWidgets('a Save As... that fails again shows the dialog again', (
    tester,
  ) async {
    await pump(tester);
    await failSave(tester);
    final second = unwritablePath('b.pgrid');
    saveAnswers = [saveAnswers.first, second];

    await mouseTap(tester, find.text('Save As...'));
    await pollUntilPumped(
      tester,
      () => find.text(pathBreakingAtSeparators(second)).evaluate().isNotEmpty,
      reason: 'the dialog to show the second path',
    );

    expect(find.text('Project not saved'), findsOneWidget);
    expect(find.text(pathBreakingAtSeparators(second)), findsOneWidget);
  });

  testWidgets('a held Enter opens one Save As dialog, not two', (tester) async {
    await pump(tester);
    await failSave(tester);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();

    expect(saveCalls, 2, reason: 'the failed one and one from the button');
    expect(find.text('Project not saved'), findsNothing);
  });

  testWidgets('an Enter still held when the dialog opens does not press it', (
    tester,
  ) async {
    await pump(tester);
    saveAnswers = [unwritablePath()];
    makeDirty();

    await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
    unawaited(container.read(projectStateProvider.notifier).saveProjectAs());
    await waitForText(tester, 'Project not saved');
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();

    expect(find.text('Project not saved'), findsOneWidget);
    expect(saveCalls, 1);

    await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(saveCalls, 2, reason: 'a new press works');
  });

  group('a save of a project that is closed since', () {
    /// Shows the dialog the way it comes up in the app, and checks that it
    /// only informs: [sentence], the path and OK, no Save As.
    Future<void> check(
      WidgetTester tester, {
      required String path,
      required String sentence,
    }) async {
      await waitForText(tester, 'Project not saved');
      expect(find.text(pathBreakingAtSeparators(path)), findsOneWidget);
      expect(find.text(sentence), findsOneWidget);
      expect(find.text('OK'), findsOneWidget);
      expect(find.text('Save As...'), findsNothing);
      expect(find.text('Cancel'), findsNothing);
      expect(find.byIcon(Icons.error_outline), findsOneWidget);
      final card = tester.getRect(_dialogCard());
      final text = tester.getRect(find.text(sentence));
      expect(text.right, lessThanOrEqualTo(card.right));
      expect(tester.takeException(), isNull);
    }

    /// Answers the Save As dialog only after [replace] put another project in
    /// place of the one it was opened for.
    Future<String> answerLate(
      WidgetTester tester,
      Future<void> Function(ProjectStateNotifier project) replace,
    ) async {
      final path = inConfigDir('late.pgrid');
      final dialog = saveDialog = Completer<String?>();
      makeDirty();
      final project = container.read(projectStateProvider.notifier);
      unawaited(project.saveProjectAs());
      await tester.runAsync(() => replace(project));
      dialog.complete(path);
      return path;
    }

    Future<void> openAnother(ProjectStateNotifier project) {
      final other = File(inConfigDir('b.pgrid'))
        ..writeAsStringSync(
          jsonEncode({'version': 2, 'groups': [], 'nodes': []}),
        );
      return project.openProject(other.path);
    }

    for (final (name, replace, sentence) in [
      (
        'opened',
        openAnother,
        'A project was opened in the meantime. This file was not written.',
      ),
      (
        'started',
        (ProjectStateNotifier project) async => project.newProject(),
        'A new project was started in the meantime. '
            'This file was not written.',
      ),
    ]) {
      testWidgets('a Save As answered after a project was $name; Escape closes '
          'it', (tester) async {
        await pump(tester);
        final path = await answerLate(tester, replace);
        await check(tester, path: path, sentence: sentence);

        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();

        expect(find.byType(Dialog), findsNothing);
        expect(saveCalls, 1);
        expect(File(path).existsSync(), isFalse);
      });

      testWidgets('a Save As answered after a project was $name; Enter closes '
          'it', (tester) async {
        await pump(tester);
        tester.view.physicalSize = const Size(800, 600);
        final path = await answerLate(tester, replace);
        await check(tester, path: path, sentence: sentence);

        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();

        expect(find.byType(Dialog), findsNothing);
        expect(saveCalls, 1);
        expect(File(path).existsSync(), isFalse);
      });

      testWidgets('the Save As... of a failed save after a project was $name '
          'saves nothing', (tester) async {
        await pump(tester);
        final path = unwritablePath();
        await failSave(tester, path: path);
        final project = container.read(projectStateProvider.notifier);
        await tester.runAsync(() => replace(project));
        await tester.pumpAndSettle();
        final open = container.read(projectStateProvider).currentFilePath;

        await mouseTap(tester, find.text('Save As...'));
        await check(
          tester,
          path: path,
          sentence:
              'The file could not be written. Its project is no longer open.',
        );
        await mouseTap(tester, find.text('OK'));
        expect(find.byType(Dialog), findsNothing);
        expect(saveCalls, 1, reason: 'no file dialog for the open project');
        expect(container.read(projectStateProvider).currentFilePath, open);
      });

      testWidgets('the Save As... of a failed save answered after a project '
          'was $name saves nothing', (tester) async {
        await pump(tester);
        await failSave(tester);
        final dialog = saveDialog = Completer<String?>();
        await mouseTap(tester, find.text('Save As...'));
        expect(saveCalls, 2);
        final project = container.read(projectStateProvider.notifier);
        await tester.runAsync(() => replace(project));
        final open = container.read(projectStateProvider).currentFilePath;
        final path = inConfigDir('late.pgrid');
        dialog.complete(path);

        await check(tester, path: path, sentence: sentence);
        expect(File(path).existsSync(), isFalse);
        expect(container.read(projectStateProvider).currentFilePath, open);
      });
    }

    testWidgets('a write that fails after a project was started', (
      tester,
    ) async {
      await pump(tester);
      final path = inConfigDir('a.pgrid');
      saveAnswers = [path];
      makeDirty();
      final hold = HeldProjectWrite(
        error: const FileSystemException('disk is gone'),
      );
      final project = container.read(projectStateProvider.notifier);
      unawaited(hold.run(project.saveProjectAs));
      await pollUntilPumped(
        tester,
        () => hold.written.isCompleted,
        reason: 'the save to be written',
      );
      project.newProject();
      hold.finish.complete();
      await check(
        tester,
        path: path,
        sentence:
            'The file could not be written. Its project is no longer open.',
      );

      await mouseTap(tester, find.text('OK'));
      expect(find.byType(Dialog), findsNothing);
      expect(saveCalls, 1);
    });
  });

  group('a failed open', () {
    testWidgets('a missing file says it was removed from Recent', (
      tester,
    ) async {
      await pump(tester);
      final path = inConfigDir('gone.pgrid');

      unawaited(
        container.read(projectStateProvider.notifier).openProject(path),
      );
      await waitForText(tester, 'Project not opened');

      expect(find.text('Project not opened'), findsOneWidget);
      expect(find.text(pathBreakingAtSeparators(path)), findsOneWidget);
      expect(
        find.text('The file no longer exists. It was removed from Recent.'),
        findsOneWidget,
      );
      expect(find.text('OK'), findsOneWidget);
      expect(find.text('Cancel'), findsNothing);

      await mouseTap(tester, find.text('OK'));
      expect(find.text('Project not opened'), findsNothing);
    });

    testWidgets('an unreadable file says it could not be read', (tester) async {
      await pump(tester);
      final bad = File(inConfigDir('bad.pgrid'))..writeAsStringSync('{no');

      unawaited(
        container.read(projectStateProvider.notifier).openProject(bad.path),
      );
      await waitForText(tester, 'Project not opened');

      expect(find.text('Project not opened'), findsOneWidget);
      expect(find.text(pathBreakingAtSeparators(bad.path)), findsOneWidget);
      expect(find.text('The file could not be read.'), findsOneWidget);
      expect(find.text('OK'), findsOneWidget);
    });

    testWidgets('a file that opens shows no dialog', (tester) async {
      await pump(tester);
      final good = File(inConfigDir('a.pgrid'))
        ..writeAsStringSync(
          jsonEncode({'version': 2, 'groups': [], 'nodes': []}),
        );

      unawaited(
        container.read(projectStateProvider.notifier).openProject(good.path),
      );
      // Stays: proves no dialog appears once the open has finished.
      await settle(tester);

      expect(find.byType(Dialog), findsNothing);
    });
  });

  group('closing the window', () {
    testWidgets('a save that fails keeps the window open', (tester) async {
      await pump(tester);
      saveAnswers = [unwritablePath()];
      makeDirty();
      await tester.pumpAndSettle();

      await sendWindowEvent(tester, 'close');
      expect(find.text('Unsaved changes'), findsOneWidget);
      await passPressGuard(tester);
      await mouseTap(tester, find.text('Save'));
      await waitForText(tester, 'Project not saved');

      expect(find.text('Project not saved'), findsOneWidget);
      expect(windowCalls, isNot(contains('destroy')));

      await mouseTap(tester, find.text('Cancel'));
      expect(find.byType(Dialog), findsNothing);
      expect(windowCalls, isNot(contains('destroy')));
    });

    testWidgets('Save As... from that dialog does not close the window', (
      tester,
    ) async {
      await pump(tester);
      final good = inConfigDir('ok.pgrid');
      saveAnswers = [unwritablePath(), good];
      makeDirty();
      await tester.pumpAndSettle();

      await sendWindowEvent(tester, 'close');
      await passPressGuard(tester);
      await mouseTap(tester, find.text('Save'));
      await waitForText(tester, 'Save As...');
      await mouseTap(tester, find.text('Save As...'));
      await pollUntilPumped(
        tester,
        () => File(good).existsSync() && find.byType(Dialog).evaluate().isEmpty,
        reason: 'the file to be saved and the dialog to close',
      );

      expect(File(good).existsSync(), isTrue);
      expect(find.byType(Dialog), findsNothing);
      expect(windowCalls, isNot(contains('destroy')));
    });

    testWidgets('a save that works closes the window', (tester) async {
      await pump(tester);
      saveAnswers = [inConfigDir('ok.pgrid')];
      makeDirty();
      await tester.pumpAndSettle();

      await sendWindowEvent(tester, 'close');
      await passPressGuard(tester);
      await mouseTap(tester, find.text('Save'));
      await pollUntilPumped(
        tester,
        () => windowCalls.contains('destroy'),
        reason: 'the window to be destroyed',
      );

      expect(windowCalls, contains('destroy'));
    });
  });

  group('ConfirmDialog detail', () {
    Future<Size> sizeOf(WidgetTester tester, {String? detail}) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ConfirmDialog<bool>(
                icon: Icons.info_outline,
                title: 'Title',
                subtitle: 'Subtitle',
                details: [?detail],
                actions: const [ConfirmAction(label: 'OK', value: true)],
              ),
            ),
          ),
        ),
      );
      return tester.getSize(_dialogCard());
    }

    testWidgets('without it nothing but the subtitle sits under the title', (
      tester,
    ) async {
      final plain = await sizeOf(tester);
      expect(find.text('Title'), findsOneWidget);
      expect(find.text('Subtitle'), findsOneWidget);
      expect(
        find.byType(Text),
        findsNWidgets(3),
        reason: 'title, subtitle, OK',
      );

      final withDetail = await sizeOf(tester, detail: 'More');
      expect(find.text('More'), findsOneWidget);
      expect(withDetail.height, greaterThan(plain.height));
      expect(withDetail.width, plain.width);
    });
  });
}
