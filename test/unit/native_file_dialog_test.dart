import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/core/services/desktop_process.dart';
import 'package:projector_grid/core/services/native_file_dialog.dart';

import '../helpers/desktop_start_guard.dart';
import '../helpers/fake_file_window.dart';

void main() {
  group('windowsOpenDialogScript', () {
    test('starts with the UTF-8 output line and names the filter', () {
      final script = windowsOpenDialogScript(
        title: 'Open Project',
        filterLabel: 'Projector Grid Project',
        extension: 'pgrid',
      );
      expect(script, startsWith('$windowsUtf8OutputPrelude\n'));
      expect(
        script,
        contains(
          r"$dialog.Filter = 'Projector Grid Project (*.pgrid)|*.pgrid'",
        ),
      );
      expect(script, contains(r"$dialog.Title = 'Open Project'"));
      expect(
        script,
        contains(r'New-Object System.Windows.Forms.OpenFileDialog'),
      );
      expect(script, contains(r'$owner.TopMost = $true'));
      expect(script, isNot(contains('InitialDirectory')));
    });

    test('sets the initial folder and escapes single quotes', () {
      final script = windowsOpenDialogScript(
        title: 'Import Panel',
        filterLabel: 'Command Panel',
        extension: 'pgpanel',
        initialDirectory: r"C:\Users\O'Neil\AppData\Roaming\ProjectorGrid",
      );
      expect(
        script.split('\n'),
        containsAllInOrder([
          r'$dialog = New-Object System.Windows.Forms.OpenFileDialog',
          r"$dialog.InitialDirectory = "
              r"'C:\Users\O''Neil\AppData\Roaming\ProjectorGrid'",
          r"$dialog.Title = 'Import Panel'",
          r'$r = $dialog.ShowDialog($owner)',
        ]),
      );
    });
  });

  group('windowsUtf8OutputPrelude', () {
    test('sets UTF-8 console output without a byte order mark', () {
      expect(
        windowsUtf8OutputPrelude,
        r'[Console]::OutputEncoding = New-Object '
        r'System.Text.UTF8Encoding $false',
      );
    });

    test(
      'a path with Cyrillic letters comes back from PowerShell unchanged',
      () async {
        // "Proverka" (a test) in Cyrillic, as a folder name.
        const folder = '\u041F\u0440\u043E\u0432\u0435\u0440\u043A\u0430';
        final path = 'C:\\$folder\\\u043F\u0440\u043E\u0435\u043A\u0442.pgrid';
        // The real PowerShell is the point here, with an object that only
        // answers in the place of the dialog: no window opens.
        allowRealRun(
          (exe, args) =>
              exe == 'powershell' &&
              !args.last.contains('System.Windows.Forms'),
        );
        final whole = windowsOpenDialogScript(
          title: 'a',
          filterLabel: 'b',
          extension: 'c',
        );
        Future<String?> answer(String result) => runWindowsDialogScript(
          [
            windowsUtf8OutputPrelude,
            "\$owner = New-Object IO.MemoryStream",
            "\$dialog = [pscustomobject]@{ FileName = '$path' }",
            '\$dialog | Add-Member ScriptMethod ShowDialog { \'$result\' }',
            whole.substring(whole.indexOf(r'$r = ')),
          ].join('\n'),
        );
        expect(await answer('OK'), path);
        expect(await answer('Cancel'), isNull);
      },
      skip: !Platform.isWindows,
    );
  });

  group('the answer of a Windows dialog', () {
    late FakeFileWindows windows;
    late int closed;

    setUp(() {
      windows = FakeFileWindows();
      closed = 0;
      void count() => closed++;
      fileDialogClosed.addListener(count);
      addTearDown(() => fileDialogClosed.removeListener(count));
    });

    /// Opens a window and keeps what comes of it: a path, null, or an error.
    (FakeFileWindow, List<Object?>) open() {
      final got = <Object?>[];
      runWindowsDialogScript(r'$dialog.ShowDialog($owner)')
          .then(got.add, onError: (Object e) => got.add(e))
          .ignore();
      return (windows.opened.last, got);
    }

    test(
      'the script prints it at once, with its end, before anything else',
      () {
        const answer = r'''
$r = $dialog.ShowDialog($owner)
$path = if ($r -eq 'OK') { $dialog.FileName } else { '' }
[Console]::Out.Write($path + [char]10 + '<end of answer>' + [char]10)
[Console]::Out.Flush()
$owner.Dispose()
''';
        expect(
          windowsOpenDialogScript(title: 'a', filterLabel: 'b', extension: 'c'),
          endsWith(answer),
        );
        expect(
          windowsSaveDialogScript(
            title: 'a',
            defaultName: 'a.c',
            filterLabel: 'b',
            extension: 'c',
          ),
          endsWith(answer),
        );
      },
    );

    test('is taken while the process goes on', () async {
      final (window, got) = open();
      window.answer(r'C:\a.pgrid');
      expect(closed, 1, reason: 'told before anything waits');
      await pumpEventQueue();
      expect(got, [r'C:\a.pgrid']);
    });

    test('of a cancelled one is null, while the process goes on', () async {
      final (window, got) = open();
      window.answer(null);
      expect(closed, 1);
      await pumpEventQueue();
      expect(got, [null]);
    });

    test('is exact when it arrives byte by byte', () async {
      // Cyrillic, a character of four bytes, a space that trim() would take.
      const path = 'C:\\\u041F\u0440 \u{1F3A5}\\it\'s\u00A0.pgrid\u00A0';
      final (window, got) = open();
      final all = utf8.encode('$path\n<end of answer>');
      for (final (i, byte) in all.indexed) {
        await pumpEventQueue();
        expect(got, isEmpty, reason: 'after $i bytes');
        expect(closed, 0);
        window.prints([byte]);
      }
      await pumpEventQueue();
      expect(got, [path]);
    });

    test(
      'is given once: a late output, end or error changes nothing',
      () async {
        final (first, got) = open();
        first.answer(r'C:\a.pgrid');
        final (second, gotSecond) = open();
        first.prints(utf8.encode('C:\\b.pgrid$windowsAnswerEnd\n'));
        await pumpEventQueue();
        first.end();
        await pumpEventQueue();
        expect(got, [r'C:\a.pgrid']);
        expect(gotSecond, isEmpty);
        expect(closed, 1);

        second.answer(null);
        second.fail(StateError('late'));
        await pumpEventQueue();
        expect(gotSecond, [null]);
        expect(closed, 2);
      },
    );

    test('is none when the process ends without the end of it', () async {
      final (silent, got) = open();
      silent.end();
      await pumpEventQueue();
      expect(got, [null]);

      final (torn, gotTorn) = open();
      torn.prints(utf8.encode('C:\\a.pgr'));
      torn.end();
      await pumpEventQueue();
      expect(gotTorn, [null], reason: 'half a path is no path');
      expect(closed, 2);
    });

    test('is the error when the process cannot be started', () async {
      final (window, got) = open();
      window.fail(const ProcessException('powershell', []));
      await pumpEventQueue();
      expect(got.single, isA<ProcessException>());
      expect(closed, 0, reason: 'there was no window');
    });

    test('a process that ends within a minute of it is not stopped', () {
      fakeAsync((async) {
        final (window, _) = open();
        window.answer(null);
        async.elapse(const Duration(seconds: 10));
        window.end();
        async.elapse(const Duration(hours: 1));
        expect(window.stops, 0);
        expect(async.pendingTimers, isEmpty);
      });
    });

    test('one that stays is stopped once, each a minute after its answer', () {
      fakeAsync((async) {
        final (first, _) = open();
        first.answer(null);
        async.elapse(const Duration(seconds: 30));
        final (second, _) = open();
        second.answer(r'C:\a.pgrid');
        async.elapse(const Duration(milliseconds: 29999));
        expect([first.stops, second.stops], [0, 0]);
        async.elapse(const Duration(milliseconds: 1));
        expect([first.stops, second.stops], [1, 0]);
        async.elapse(const Duration(seconds: 30));
        expect([first.stops, second.stops], [1, 1]);
        async.elapse(const Duration(hours: 1));
        expect([first.stops, second.stops], [1, 1]);
      });
    });

    test('one whose window is still open is never stopped', () {
      fakeAsync((async) {
        final (window, got) = open();
        window.prints(utf8.encode('C:\\a'));
        async.elapse(const Duration(days: 1));
        expect(window.stops, 0);
        expect(got, isEmpty);
      });
    });
  });

  test(
    'without an end the answer is the whole output, less the line end',
    () async {
      final windows = FakeFileWindows();
      Future<String?> ask(String? printed) {
        final answer = runNativeDialog('osascript', ['-e', 'x']);
        if (printed != null) windows.opened.last.prints(utf8.encode(printed));
        windows.opened.last.end();
        return answer;
      }

      expect(await ask('/Users/me/a .pgrid \n'), '/Users/me/a .pgrid ');
      expect(await ask(null), isNull);
    },
  );

  group('the real run', () {
    /// PowerShell or a shell that opens nothing.
    Future<void> run(
      String script, {
      required void Function(List<int>) onOutput,
      required Future<void> stop,
    }) {
      allowRealRun((_, args) => args.last == script);
      return Platform.isWindows
          ? runProcess(
              'powershell',
              ['-NoProfile', '-NonInteractive', '-Command', script],
              onOutput: onOutput,
              stop: stop,
            )
          : runProcess(
              '/bin/sh',
              ['-c', script],
              onOutput: onOutput,
              stop: stop,
            );
    }

    test('gives the output while it runs, and stops it when told', () async {
      final printed = Completer<void>();
      final stop = Completer<void>();
      final clock = Stopwatch()..start();
      final ended = run(
        Platform.isWindows
            ? "[Console]::Out.Write('here'); Start-Sleep -Seconds 60"
            : 'printf here; exec sleep 60',
        onOutput: (bytes) {
          if (!printed.isCompleted) printed.complete();
        },
        stop: stop.future,
      );
      await printed.future;
      stop.complete();
      await ended;
      expect(clock.elapsed, lessThan(const Duration(seconds: 50)));
    });
  });

  group('windowsSaveDialogScript', () {
    test('starts with the UTF-8 output line', () {
      final script = windowsSaveDialogScript(
        title: 'Save Project',
        defaultName: 'project.pgrid',
        filterLabel: 'Projector Grid Project',
        extension: 'pgrid',
      );
      expect(script, startsWith('$windowsUtf8OutputPrelude\n'));
    });

    test('keeps the Save Project dialog it was moved from', () {
      final script = windowsSaveDialogScript(
        title: 'Save Project',
        defaultName: 'project.pgrid',
        filterLabel: 'Projector Grid Project',
        extension: 'pgrid',
      );
      expect(
        script,
        contains(
          r"$dialog.Filter = 'Projector Grid Project (*.pgrid)|*.pgrid'",
        ),
      );
      expect(script, contains(r"$dialog.DefaultExt = 'pgrid'"));
      expect(script, contains(r"$dialog.FileName = 'project.pgrid'"));
      expect(script, contains(r"$dialog.Title = 'Save Project'"));
      expect(script, isNot(contains('InitialDirectory')));
      expect(script, contains(r'$owner.TopMost = $true'));
    });

    test('sets the initial folder and escapes single quotes', () {
      final script = windowsSaveDialogScript(
        title: "Don't",
        defaultName: "it's.txt",
        filterLabel: 'Text file',
        extension: 'txt',
        initialDirectory: r"C:\Users\O'Neil\logs",
      );
      expect(script, contains(r"$dialog.Filter = 'Text file (*.txt)|*.txt'"));
      expect(script, contains(r"$dialog.FileName = 'it''s.txt'"));
      expect(script, contains(r"$dialog.Title = 'Don''t'"));
      expect(
        script,
        contains(r"$dialog.InitialDirectory = 'C:\Users\O''Neil\logs'"),
      );
    });
  });

  group('macOpenDialogScript', () {
    test('names the prompt and the file type', () {
      expect(
        macOpenDialogScript(title: 'Open Project', extension: 'pgrid'),
        'POSIX path of (choose file with prompt "Open Project" '
        'of type {"pgrid"})',
      );
    });

    test('sets the default folder and escapes quotes and backslashes', () {
      expect(
        macOpenDialogScript(
          title: 'Import Panel',
          extension: 'pgpanel',
          initialDirectory: r'/Users/me/a "b" \c',
        ),
        r'POSIX path of (choose file with prompt "Import Panel" '
        r'of type {"pgpanel"} '
        r'default location (POSIX file "/Users/me/a \"b\" \\c"))',
      );
    });
  });

  group('macSaveDialogScript', () {
    test('names the prompt and the default name', () {
      expect(
        macSaveDialogScript(title: 'Save Project', defaultName: 'a.pgrid'),
        'POSIX path of (choose file name with prompt "Save Project" '
        'default name "a.pgrid")',
      );
    });

    test('sets the default folder and escapes quotes and backslashes', () {
      final script = macSaveDialogScript(
        title: 'Save "x"',
        defaultName: r'a\b.txt',
        initialDirectory: '/Users/me/Library/Application Support/Logs',
      );
      expect(script, contains(r'prompt "Save \"x\""'));
      expect(script, contains(r'default name "a\\b.txt"'));
      expect(
        script,
        contains(
          'default location (POSIX file '
          '"/Users/me/Library/Application Support/Logs")',
        ),
      );
    });
  });
}
