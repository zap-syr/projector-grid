import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/core/services/native_file_dialog.dart';

import '../helpers/desktop_start_guard.dart';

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
      expect(
        script,
        contains(r"if ($r -eq 'OK') { Write-Output $dialog.FileName }"),
      );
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
        // The real PowerShell is the point here; the script only prints.
        allowRealRun(
          (exe, args) =>
              exe == 'powershell' && !args.last.contains('ShowDialog'),
        );
        final printed = await runWindowsDialogScript(
          "$windowsUtf8OutputPrelude\nWrite-Output '$path'",
        );
        expect(printed, path);
      },
      skip: !Platform.isWindows,
    );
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
      expect(
        script,
        contains(r"if ($r -eq 'OK') { Write-Output $dialog.FileName }"),
      );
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
