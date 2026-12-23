import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../../core/services/app_config_dir.dart';
import '../../../../core/services/app_log_file.dart';
import '../../../../core/services/atomic_file.dart';
import '../../../../core/services/lenient_json.dart';
import '../../../../core/services/native_file_dialog.dart';
import '../../domain/free_grid_curves.dart';
import '../../domain/log_event.dart';
import '../../domain/project_file_key.dart';
import '../../domain/projector_group.dart';
import '../../domain/projector_node.dart';
import '../../domain/scheduled_task.dart';
import '../../domain/scheduled_task_json.dart';
import 'event_log_provider.dart';
import 'scheduled_tasks_provider.dart';
import 'workspace_provider.dart';

part 'project_provider.g.dart';

/// Why a project file could not be saved or opened.
enum ProjectFileFailureKind {
  /// The file of the open project could not be written.
  save,

  /// The same, but the project was replaced during the write: a Save As now
  /// would save the other one.
  saveClosedProject,

  /// The Save As dialog was answered after another project was opened, or a new
  /// one started: nothing was written.
  saveAsAfterOpen,
  saveAsAfterNew,

  openMissing,
  openUnreadable,
}

/// The latest save or open that failed. The window shows it once and clears
/// it; a new failure is a new instance, so two in a row are told apart.
class ProjectFileFailure {
  const ProjectFileFailure(this.kind, this.path);

  final ProjectFileFailureKind kind;
  final String path;
}

class ProjectState {
  final String? currentFilePath;
  final bool isDirty;
  final List<String> recentProjects;

  /// A failure the window has not shown yet.
  final ProjectFileFailure? failure;

  const ProjectState({
    this.currentFilePath,
    this.isDirty = false,
    this.recentProjects = const [],
    this.failure,
  });

  ProjectState copyWith({
    String? currentFilePath,
    bool clearCurrentFilePath = false,
    bool? isDirty,
    List<String>? recentProjects,
    ProjectFileFailure? failure,
    bool clearFailure = false,
  }) {
    return ProjectState(
      currentFilePath: clearCurrentFilePath
          ? null
          : (currentFilePath ?? this.currentFilePath),
      isDirty: isDirty ?? this.isDirty,
      recentProjects: recentProjects ?? this.recentProjects,
      failure: clearFailure ? null : (failure ?? this.failure),
    );
  }
}

/// The open dialog, as a provider so tests never open a real one.
@Riverpod(keepAlive: true)
NativeOpenDialog projectOpenDialog(Ref ref) => showNativeOpenDialog;

/// The save dialog of Save As, as a provider so tests never open a real one.
@Riverpod(keepAlive: true)
NativeSaveDialog projectSaveDialog(Ref ref) => showNativeSaveDialog;

@Riverpod(keepAlive: true)
class ProjectStateNotifier extends _$ProjectStateNotifier {
  bool _suppressDirty = false;

  /// Whether the open project came from New Project, not from a file.
  bool _startedNew = false;

  // Groups live beside the node list, not in it: a group edit only rebuilds
  // the list, so the listener compares them with the last ones it saw.
  List<ProjectorGroup> _groupsSeen = const [];

  static String get _recentProjectsPath => appConfigFilePath('recent.json');

  @override
  ProjectState build() {
    final recentProjects = _loadRecentProjects();

    ref.listen(workspaceProvider, (previous, next) {
      final groups = ref.read(workspaceProvider.notifier).groups;
      final groupsChanged = !_listsEqual(groups, _groupsSeen);
      _groupsSeen = groups;
      if (_suppressDirty || previous == null) return;
      if (groupsChanged || _configurableStateChanged(previous, next)) {
        _markChanged();
      }
    });

    ref.listen<List<ScheduledTask>>(scheduledTasksProvider, (previous, next) {
      if (_suppressDirty || previous == null) return;
      if (_taskConfigChanged(previous, next)) _markChanged();
    });

    return ProjectState(recentProjects: recentProjects);
  }

  // ── Dirty tracking ────────────────────────────────────────────────────────

  /// Goes up with every change, and with a save that fails: the changed mark
  /// alone does not tell a new change from one the user has already chosen to
  /// discard.
  int _changes = 0;

  void _markChanged() {
    _changes++;
    state = state.copyWith(isDirty: true);
  }

  /// The changes so far, for [unsavedSince] later on.
  int changes() => _changes;

  /// Whether there are unsaved changes the user has not answered for: [asked]
  /// is what [changes] gave when he did, null when he was not asked.
  bool unsavedSince(int? asked) => state.isDirty && _changes != asked;

  bool _configurableStateChanged(
    List<ProjectorNode> prev,
    List<ProjectorNode> next,
  ) {
    if (prev.length != next.length) return true;
    final prevMap = {for (final n in prev) n.id: n};
    for (final node in next) {
      final p = prevMap[node.id];
      if (p == null) return true;
      if (p.name != node.name ||
          p.ipAddress != node.ipAddress ||
          p.port != node.port ||
          p.login != node.login ||
          p.password != node.password ||
          p.x != node.x ||
          p.y != node.y ||
          p.groupId != node.groupId ||
          p.lensLocked != node.lensLocked ||
          p.freeGridCurves != node.freeGridCurves) {
        return true;
      }
    }
    return false;
  }

  bool _taskConfigChanged(List<ScheduledTask> prev, List<ScheduledTask> next) {
    if (prev.length != next.length) return true;
    final prevMap = {for (final t in prev) t.id: t};
    for (final t in next) {
      final p = prevMap[t.id];
      if (p == null) return true;
      if (p.name != t.name ||
          p.command != t.command ||
          p.commandLabel != t.commandLabel ||
          p.entryId != t.entryId ||
          p.optionId != t.optionId ||
          p.value != t.value ||
          p.target != t.target ||
          !_listsEqual(p.targetGroupIds, t.targetGroupIds) ||
          p.scheduleType != t.scheduleType ||
          p.oneTimeAt != t.oneTimeAt ||
          p.timeOfDay != t.timeOfDay ||
          !_listsEqual(p.weekdays, t.weekdays) ||
          p.enabled != t.enabled) {
        return true;
      }
    }
    return false;
  }

  static bool _listsEqual<T>(List<T>? a, List<T>? b) {
    if (a == null && b == null) return true;
    if (a == null || b == null) return false;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  // ── Project operations ────────────────────────────────────────────────────

  /// Goes up with every Open and New: of several, the last one counts.
  int _openings = 0;

  int _drops = 0;

  /// The app ends: drops an Open whose file is still being read, and the
  /// questions that wait in [askAlone].
  void dropWaiting() {
    _openings++;
    _drops++;
  }

  /// Completes when the unsaved changes question that is up is done with.
  Completer<void>? _question;

  /// Runs [ask], the unsaved changes question, once no other one is up. It is
  /// about the open project: until [ask] is done no Open replaces that. False
  /// when it was dropped while it waited.
  Future<bool> askAlone(Future<bool> Function() ask) async {
    final drops = _drops;
    while (_question != null) {
      await _question!.future;
    }
    if (_drops != drops) return false;
    final question = _question = Completer<void>();
    try {
      return await ask();
    } finally {
      _question = null;
      question.complete();
    }
  }

  void newProject() {
    _openings++;
    _suppressDirty = true;
    final wsNotifier = ref.read(workspaceProvider.notifier);
    wsNotifier.setNodes([]);
    wsNotifier.setGroups([]);
    _groupsSeen = wsNotifier.groups;
    ref.read(scheduledTasksProvider.notifier).loadTasks([]);
    _suppressDirty = false;
    _startedNew = true;
    state = state.copyWith(clearCurrentFilePath: true, isDirty: false);
    AppLog.note('New project');
  }

  /// Opens [path]. The caller has asked about unsaved changes already;
  /// [confirmChanges] asks again about those made while the file was read.
  /// Without it they keep the project, and nothing is opened.
  Future<void> openProject(
    String path, {
    Future<bool> Function()? confirmChanges,
  }) async {
    final opening = ++_openings;
    bool dropped() => !ref.mounted || opening != _openings;
    final key = projectFileKey(path);
    var asked = _changes;
    try {
      String content;
      while (true) {
        // A save of this very file has to land first, or the window would
        // show what the file held before it.
        while (_saves.containsKey(key)) {
          await _saves[key];
        }
        if (dropped()) return;
        final saves = _savesBegun;
        final file = File(path);
        final exists = await file.exists();
        if (dropped()) return;
        if (!exists) {
          state = state.copyWith(
            recentProjects: _removeFromRecent(path, state.recentProjects),
            failure: ProjectFileFailure(
              ProjectFileFailureKind.openMissing,
              path,
            ),
          );
          _saveRecentProjects(state.recentProjects);
          _logError('Project file not found: $path');
          return;
        }

        content = await file.readAsString();
        if (dropped()) return;
        if (_savesBegun != saves) continue;
        if (_question case final question?) {
          // Its answer may save this file, drop this open or end the app.
          await question.future;
          continue;
        }
        if (!unsavedSince(asked)) break;
        if (confirmChanges == null || !await confirmChanges()) return;
        // Read again: the answer may have been a save of this file.
        asked = _changes;
      }

      final json = jsonDecode(content) as Map<String, dynamic>;
      final nodes = _deserializeNodes(json);
      final groups = _deserializeGroups(json);
      final tasks = _deserializeTasks(json);

      // Everything is read: from here on nothing may fail, or the window
      // would show a mix of two projects.
      _suppressDirty = true;
      final wsNotifier = ref.read(workspaceProvider.notifier);
      wsNotifier.setNodes(nodes);
      wsNotifier.setGroups(groups);
      _groupsSeen = wsNotifier.groups;
      wsNotifier.refreshAll();
      ref.read(scheduledTasksProvider.notifier).loadTasks(tasks, file: path);
      _suppressDirty = false;
      _startedNew = false;

      final updated = _addToRecent(path, state.recentProjects);
      state = state.copyWith(
        currentFilePath: path,
        isDirty: false,
        recentProjects: updated,
      );
      _saveRecentProjects(updated);
      AppLog.note('Project opened: $path');
    } catch (e, stack) {
      AppLog.error('Opening the project $path', e, stack);
      // A read that failed because the container went away has no log to go to.
      if (dropped()) return;
      _logError('Failed to open project: $e');
      state = state.copyWith(
        failure: ProjectFileFailure(
          ProjectFileFailureKind.openUnreadable,
          path,
        ),
      );
    }
  }

  void _logError(String message) => ref
      .read(eventLogProvider.notifier)
      .log(
        LogEvent(
          severity: LogSeverity.error,
          type: LogEventType.command,
          message: message,
        ),
      );

  /// Called by the window once it has shown the failure.
  void clearFailure() {
    if (state.failure != null) state = state.copyWith(clearFailure: true);
  }

  /// The dialog does not block the window: [confirmChanges] is asked before the
  /// picked file is opened when the project changed while it was up.
  Future<bool> pickAndOpenProject({
    required Future<bool> Function() confirmChanges,
  }) async {
    final changes = _changes;
    String? path;
    try {
      path = await ref.read(projectOpenDialogProvider)(
        title: 'Open Project',
        filterLabel: 'Projector Grid Project',
        extension: 'pgrid',
      );
    } catch (e) {
      if (!ref.mounted) return false;
      // The native picker process itself failed to launch (e.g. PowerShell
      // blocked by policy, osascript unavailable) — surface it instead of
      // letting the exception propagate out of a plain onPressed handler.
      ref
          .read(eventLogProvider.notifier)
          .log(
            LogEvent(
              severity: LogSeverity.error,
              type: LogEventType.command,
              message: 'Failed to open the file picker: $e',
            ),
          );
      return false;
    }
    if (path == null || !ref.mounted) return false;
    if (_changes != changes && !await confirmChanges()) return false;
    await openProject(path, confirmChanges: confirmChanges);
    return true;
  }

  /// Saves to current file if it exists, otherwise triggers saveProjectAs.
  Future<bool> saveProject() async {
    if (state.currentFilePath != null) {
      return _writeToFile(state.currentFilePath!);
    }
    return saveProjectAs();
  }

  /// Always shows the save dialog regardless of current file path.
  Future<bool> saveProjectAs() async {
    final defaultName = state.currentFilePath != null
        ? _fileName(state.currentFilePath!)
        : 'project.pgrid';
    final project = _generation();

    String? path;
    try {
      path = await ref.read(projectSaveDialogProvider)(
        title: 'Save Project',
        defaultName: defaultName,
        filterLabel: 'Projector Grid Project',
        extension: 'pgrid',
      );
    } catch (e) {
      if (!ref.mounted) return false;
      // Same reasoning as pickAndOpenProject: the native picker process
      // itself failed to launch, not a project-file write failure.
      ref
          .read(eventLogProvider.notifier)
          .log(
            LogEvent(
              severity: LogSeverity.error,
              type: LogEventType.command,
              message: 'Failed to open the file picker: $e',
            ),
          );
      return false;
    }
    if (path == null || !ref.mounted) return false;
    final filePath = path.endsWith('.pgrid') ? path : '$path.pgrid';
    // The dialog does not block the window: the name was chosen for a project
    // that is closed now, and the one that is open must not get it.
    if (_generation() != project) {
      _dropSaveAs(filePath);
      return false;
    }
    return _writeToFile(filePath, rename: true);
  }

  void _dropSaveAs(String path) {
    ref
        .read(eventLogProvider.notifier)
        .log(
          LogEvent(
            severity: LogSeverity.warning,
            type: LogEventType.command,
            message:
                'Project not saved to $path: '
                '${_startedNew ? 'a new project was started' : 'a project was opened'}'
                ' in the meantime',
          ),
        );
    state = state.copyWith(
      failure: ProjectFileFailure(
        _startedNew
            ? ProjectFileFailureKind.saveAsAfterNew
            : ProjectFileFailureKind.saveAsAfterOpen,
        path,
      ),
    );
  }

  int _generation() => ref.read(workspaceProvider.notifier).projectGeneration();

  /// The saves under way, by [projectFileKey]. Two saves of one file share its
  /// temp file, so each waits for the one before it.
  final _saves = <String, Future<bool>>{};
  int _savesBegun = 0;

  /// Whether a save is under way.
  bool saving() => _saves.isNotEmpty;

  /// Waits for the saves under way, if there are any. False when one failed.
  Future<bool> savesDone() async {
    var ok = true;
    while (_saves.isNotEmpty) {
      ok = await _saves.values.first && ok;
    }
    return ok;
  }

  /// Saves the project as it is now to [path]; with [rename] that becomes its
  /// file.
  Future<bool> _writeToFile(String path, {bool rename = false}) {
    _savesBegun++;
    final key = projectFileKey(path);
    final save = _write(path, rename: rename, before: _saves[key]);
    _saves[key] = save;
    return save.whenComplete(() {
      if (identical(_saves[key], save)) _saves.remove(key);
    });
  }

  Future<bool> _write(
    String path, {
    required bool rename,
    required Future<bool>? before,
  }) async {
    final project = _generation();
    try {
      final nodes = ref.read(workspaceProvider);
      final groups = ref.read(workspaceProvider.notifier).groups;
      final tasks = ref.read(scheduledTasksProvider);
      final json = jsonEncode({
        'version': 2,
        'groups': groups.map(_serializeGroup).toList(),
        'nodes': nodes.map(_serializeNode).toList(),
        'scheduledTasks': tasks.map(scheduledTaskToJson).toList(),
      });

      if (before != null) await before;
      await writeFileAtomic(path, json);
      // Written, so a save: only the recent list and dirty flag are lost.
      if (!ref.mounted) return true;

      final recent = _addToRecent(path, state.recentProjects);
      final renamed = rename && path != state.currentFilePath;
      // Not when another project was opened during the write, or a Save As
      // gave this one another file.
      if (_generation() == project &&
          (rename || path == state.currentFilePath)) {
        ref.read(scheduledTasksProvider.notifier).savedAs(path);
        state = state.copyWith(
          currentFilePath: path,
          // Only what was written is saved, not a change made since.
          isDirty:
              _configurableStateChanged(nodes, ref.read(workspaceProvider)) ||
              !_listsEqual(
                groups,
                ref.read(workspaceProvider.notifier).groups,
              ) ||
              _taskConfigChanged(tasks, ref.read(scheduledTasksProvider)),
          recentProjects: recent,
        );
      } else {
        state = state.copyWith(recentProjects: recent);
      }
      _saveRecentProjects(recent);
      if (renamed) AppLog.note('Project saved as: $path');
      return true;
    } catch (e, stack) {
      AppLog.error('Saving the project to $path', e, stack);
      if (!ref.mounted) return false;
      _logError('Failed to save project to $path: $e');
      final stillOpen = _generation() == project;
      // Who saves wants the changes kept, whatever was answered before.
      if (stillOpen) _changes++;
      state = state.copyWith(
        failure: ProjectFileFailure(
          stillOpen
              ? ProjectFileFailureKind.save
              : ProjectFileFailureKind.saveClosedProject,
          path,
        ),
      );
      return false;
    }
  }

  // ── Serialization ─────────────────────────────────────────────────────────

  Map<String, dynamic> _serializeNode(ProjectorNode node) => {
    'id': node.id,
    'name': node.name,
    'ipAddress': node.ipAddress,
    'port': node.port,
    'login': node.login,
    'password': node.password,
    'x': node.x,
    'y': node.y,
    if (node.groupId != null) 'groupId': node.groupId,
    if (node.lensLocked) 'lensLocked': true,
    if (node.freeGridCurves != null)
      'freeGridCurves': node.freeGridCurves!.toJson(),
  };

  /// The Free Grid handles of a saved node. A field that does not read is
  /// dropped with one log line; the rest of the node, and the project, load.
  static FreeGridCurves? _deserializeFreeGridCurves(Map<dynamic, dynamic> n) {
    final raw = n['freeGridCurves'];
    if (raw == null) return null;
    try {
      return FreeGridCurves.fromJson(raw);
    } catch (e, stack) {
      AppLog.error('Reading the Free Grid curves of ${n['id']}', e, stack);
      return null;
    }
  }

  static Map<String, dynamic> _serializeGroup(ProjectorGroup group) => {
    'id': group.id,
    'name': group.name,
    'color': group.color,
    'oscAddress': group.oscAddress,
  };

  List<ProjectorNode> _deserializeNodes(Map<String, dynamic> json) {
    final nodes = json['nodes'] as List<dynamic>;
    if (nodes.length > 500) {
      throw FormatException(
        'Project contains too many nodes (${nodes.length}); maximum is 500',
      );
    }
    return nodes
        .map(
          (n) => ProjectorNode(
            id: n['id'] as String,
            name: n['name'] as String,
            ipAddress: n['ipAddress'] as String,
            port: (n['port'] as int).clamp(1, 65535),
            login: n['login'] as String,
            password: n['password'] as String,
            x: (n['x'] as num).toDouble(),
            y: (n['y'] as num).toDouble(),
            groupId: n['groupId'] as String?,
            lensLocked: n['lensLocked'] as bool? ?? false,
            freeGridCurves: _deserializeFreeGridCurves(n as Map),
          ),
        )
        .toList();
  }

  static List<ProjectorGroup> _deserializeGroups(Map<String, dynamic> json) {
    final groups = json['groups'] as List<dynamic>?;
    if (groups == null) return [];
    return groups
        .map(
          (g) => ProjectorGroup(
            id: g['id'] as String,
            name: g['name'] as String,
            color: g['color'] as int,
            oscAddress: (g['oscAddress'] as String?) ?? '',
          ),
        )
        .toList();
  }

  static List<ScheduledTask> _deserializeTasks(Map<String, dynamic> json) {
    final list = json['scheduledTasks'] as List<dynamic>?;
    if (list == null) return [];
    return list
        .map((e) => scheduledTaskFromJson(e as Map<String, dynamic>))
        .toList();
  }

  // ── Recent projects ───────────────────────────────────────────────────────

  List<String> _loadRecentProjects() =>
      readJsonConfigOrQuarantine(
        _recentProjectsPath,
        'Recent projects',
        // A root that is not a list throws and moves the file aside; an
        // entry that is not text is dropped on its own.
        (json) => LenientJson.stringsOf(
          json as List<dynamic>,
          'Recent projects',
          'the list',
        ).where((p) => File(p).existsSync()).toList(),
      ) ??
      [];

  void _saveRecentProjects(List<String> recent) => saveConfigFileSync(
    _recentProjectsPath,
    'Recent projects',
    jsonEncode(recent),
  );

  List<String> _addToRecent(String path, List<String> current) {
    final updated = [path, ...current.where((p) => p != path)];
    return updated.take(10).toList();
  }

  List<String> _removeFromRecent(String path, List<String> current) {
    return current.where((p) => p != path).toList();
  }

  void clearRecentProjects() {
    state = state.copyWith(recentProjects: []);
    _saveRecentProjects([]);
  }

  // ── Helpers ───────────────────────────────────────────────────────────────

  static String _fileName(String path) => path.split(RegExp(r'[/\\]')).last;
}

/// Returns just the file name from a full path.
String projectFileName(String path) => path.split(RegExp(r'[/\\]')).last;
