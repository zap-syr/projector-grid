import 'dart:io';
import 'dart:typed_data';

import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../../core/services/app_config_dir.dart';
import '../../../../core/services/app_log_file.dart';
import '../../../../core/services/atomic_file.dart';
import '../../../../core/services/native_file_dialog.dart';
import '../../domain/command_panel.dart';
import '../../domain/log_event.dart';
import '../../domain/panel_file.dart';
import '../../domain/panel_import.dart';
import 'command_panel_provider.dart';
import 'event_log_provider.dart';
import 'panel_open_edits_provider.dart';
import 'project_provider.dart' show projectFileName;

part 'panel_file_provider.g.dart';

const String _fileKind = 'Command Panel';
const String _baseName = 'Command panel';

/// The save dialog of the export, as a provider so tests never open a real
/// one.
@Riverpod(keepAlive: true)
NativeSaveDialog panelSaveDialog(Ref ref) => showNativeSaveDialog;

/// The open dialog of the import, for the same reason.
@Riverpod(keepAlive: true)
NativeOpenDialog panelOpenDialog(Ref ref) => showNativeOpenDialog;

/// Where an export went, or was to go.
typedef PanelExport = ({String path, bool saved});

/// A file the user chose to import, and what it holds.
typedef PickedPanelFile = ({String path, PanelFileContent content});

enum PanelImportResult {
  done,

  /// The present panel could not be copied, so it was not replaced.
  copyNotSaved,

  /// The new panel could not be written, so the present one stays.
  panelNotSaved,
}

/// The export of the panel to a file and the import of one. The state is
/// whether one of the two has its file dialog open or its file at work; a
/// second one is not started then.
///
/// Nothing here sends to a projector or knows the open project.
@Riverpod(keepAlive: true)
class PanelFileNotifier extends _$PanelFileNotifier {
  /// Where the last replaced panel was saved: the next open dialog starts
  /// there, as the folder is hidden on both systems.
  String? _copyFolder;

  @override
  bool build() => false;

  Future<T?> _alone<T>(Future<T?> Function() run) async {
    if (state) return null;
    state = true;
    try {
      return await run();
    } finally {
      if (ref.mounted) state = false;
    }
  }

  /// The answer of a file dialog. Null when it was cancelled, when it could
  /// not be opened (the event log says so) and when the app ended meanwhile.
  Future<String?> _ask(Future<String?> Function() dialog) async {
    try {
      final path = await dialog();
      return ref.mounted ? path : null;
    } catch (e) {
      if (ref.mounted) {
        _log(LogSeverity.error, 'Failed to open the file picker: $e');
      }
      return null;
    }
  }

  /// Asks where to save the panel and writes it there, as it is once the user
  /// has answered. Null when nothing was to be written.
  Future<PanelExport?> exportPanel() => _alone(() async {
    final chosen = await _ask(
      () => ref.read(panelSaveDialogProvider)(
        title: 'Export Panel',
        defaultName: '$_baseName.$kPanelFileExtension',
        filterLabel: _fileKind,
        extension: kPanelFileExtension,
      ),
    );
    if (chosen == null) return null;
    ref.read(panelOpenEditsProvider).settle();
    final panel = ref.read(commandPanelProvider);
    final complete = chosen.toLowerCase().endsWith('.$kPanelFileExtension');
    final path = complete ? chosen : '$chosen.$kPanelFileExtension';
    try {
      // The dialog asked about replacing the name as it was typed, not about
      // the one it becomes.
      if (!complete && await File(path).exists()) {
        throw FileSystemException('There is a file of this name', path);
      }
      await writeFileAtomic(path, panelFileText(panel));
    } catch (e) {
      AppLog.error('Command panel export', describeConfigError(e), null);
      return (path: path, saved: false);
    }
    if (ref.mounted) {
      _log(
        LogSeverity.success,
        'Command panel exported to ${projectFileName(path)}',
      );
    }
    return (path: path, saved: true);
  });

  /// Asks for a file and reads it. Changes nothing. Null when there is nothing
  /// to show for it.
  Future<PickedPanelFile?> pickFile() => _alone(() async {
    final folder = _copyFolder;
    final path = await _ask(
      () => ref.read(panelOpenDialogProvider)(
        title: 'Import Panel',
        filterLabel: _fileKind,
        extension: kPanelFileExtension,
        initialDirectory: folder != null && Directory(folder).existsSync()
            ? folder
            : null,
      ),
    );
    if (path == null) return null;
    final content = await _read(path);
    if (!ref.mounted) return null;
    _note(projectFileName(path), content);
    return (path: path, content: content);
  });

  static Future<PanelFileContent> _read(String path) async {
    final Uint8List bytes;
    try {
      final file = File(path);
      // Something that is no panel can be too large to load.
      if (await file.length() > kPanelFileMaxBytes) {
        return const PanelFileRefusal(PanelFileProblem.notAPanel);
      }
      bytes = await file.readAsBytes();
    } on FileSystemException catch (e) {
      AppLog.error('Command panel import', describeConfigError(e), null);
      return const PanelFileRefusal(PanelFileProblem.cannotOpen);
    }
    return readPanelFile(bytes);
  }

  /// What was wrong with the file, for the app log: places, never content.
  static void _note(String name, PanelFileContent content) {
    const maxPlaces = 100;
    switch (content) {
      case PanelFileRefusal(:final problem):
        AppLog.warn('Panel file $name refused: ${problem.name}');
      case PanelFile(:final unread) when unread.isNotEmpty:
        final places = [for (final p in unread.take(maxPlaces)) p.place];
        final more = unread.length - places.length;
        AppLog.warn(
          'Panel file $name, ${unread.length} parts cannot be read: '
          '${places.join('; ')}${more > 0 ? '; and $more more' : ''}',
        );
      case PanelFile():
    }
  }

  /// Adds the pages of [file], which was read from [path], to the panel as it
  /// is now.
  PanelImportResult addPages(String path, PanelFile file) {
    ref.read(panelOpenEditsProvider).settle();
    final import = addPanelFile(ref.read(commandPanelProvider), file);
    if (!_show(import.panel)) return PanelImportResult.panelNotSaved;
    final pages = import.pageCount == 1
        ? '1 page'
        : '${import.pageCount} pages';
    _log(
      LogSeverity.success,
      '$pages added to the command panel from ${projectFileName(path)}',
    );
    return PanelImportResult.done;
  }

  /// Puts the pages of [file] in place of the panel as it is now, which is
  /// saved as [copyName] of [at] first.
  PanelImportResult replacePanel(PanelFile file, {required DateTime at}) {
    ref.read(panelOpenEditsProvider).settle();
    final panel = ref.read(commandPanelProvider);
    final copy = _copyPath(at);
    try {
      writeFileAtomicSync(copy, panelFileText(panel));
    } catch (e) {
      AppLog.error('Command panel copy', describeConfigError(e), null);
      return PanelImportResult.copyNotSaved;
    }
    if (!_show(replaceWithPanelFile(panel, file).panel)) {
      _deleteCopy(copy);
      return PanelImportResult.panelNotSaved;
    }
    _copyFolder = appConfigDirPath;
    _log(
      LogSeverity.success,
      'Command panel replaced, copy: ${projectFileName(copy)}',
    );
    return PanelImportResult.done;
  }

  /// The name of the copy that a replace at [at] saves.
  String copyName(DateTime at) => projectFileName(_copyPath(at));

  /// The path of that copy: never one that is there already.
  static String _copyPath(DateTime at) {
    String two(int n) => n.toString().padLeft(2, '0');
    final name =
        '$_baseName ${at.year}-${two(at.month)}-${two(at.day)} '
        '${two(at.hour)}-${two(at.minute)}';
    String path(String number) =>
        appConfigFilePath('$name$number.$kPanelFileExtension');
    var free = path('');
    for (var n = 2; _isTaken(free); n++) {
      free = path(' ($n)');
    }
    return free;
  }

  static bool _isTaken(String path) =>
      FileSystemEntity.typeSync(path, followLinks: false) !=
      FileSystemEntityType.notFound;

  /// The copy of a panel that was not replaced after all.
  static void _deleteCopy(String path) {
    try {
      File(path).deleteSync();
    } on FileSystemException catch (e) {
      AppLog.warn('Command panel copy: ${describeConfigError(e)}');
    }
  }

  /// Whether [panel] is written, and with that shown.
  bool _show(CommandPanel panel) {
    try {
      ref.read(commandPanelProvider.notifier).replaceOnceSaved(panel);
      return true;
    } catch (e) {
      AppLog.error('Command panel import', describeConfigError(e), null);
      return false;
    }
  }

  void _log(LogSeverity severity, String message) => ref
      .read(eventLogProvider.notifier)
      .log(
        LogEvent(
          severity: severity,
          type: LogEventType.command,
          message: message,
        ),
      );
}
