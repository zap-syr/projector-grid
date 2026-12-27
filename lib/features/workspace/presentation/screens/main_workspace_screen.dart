import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:window_manager/window_manager.dart';

import '../../../../core/keyboard/primary_shortcut.dart';
import '../../../../core/services/app_log_file.dart';
import '../../../../core/theme/app_theme.dart';
import '../providers/alert_notifications_provider.dart';
import '../providers/alerts_provider.dart';
import '../providers/alignment_provider.dart';
import '../providers/app_settings_provider.dart';
import '../providers/osc_provider.dart';
import '../providers/panel_open_edits_provider.dart';
import '../providers/update_provider.dart';
import '../providers/warp_window_close_guard_provider.dart';
import '../providers/web_server_provider.dart';
import '../providers/project_provider.dart';
import '../providers/workspace_provider.dart';
import '../widgets/alignment_banner.dart';
import '../widgets/common/focus_ring.dart';
import '../widgets/control_bar.dart';
import '../widgets/event_log_panel.dart';
import '../widgets/mac_menu_bar.dart';
import '../widgets/monitoring/monitoring_shortcuts.dart';
import '../widgets/projector_workspace.dart';
import '../widgets/monitoring_table.dart';
import '../widgets/project_file_failure_dialog.dart';
import '../widgets/status_bar.dart';
import '../widgets/toolbar.dart';
import '../widgets/top_menu_bar.dart';

class _NewProjectIntent extends Intent {
  const _NewProjectIntent();
}

class _OpenProjectIntent extends Intent {
  const _OpenProjectIntent();
}

class _SaveProjectIntent extends Intent {
  const _SaveProjectIntent();
}

class _SaveAsProjectIntent extends Intent {
  const _SaveAsProjectIntent();
}

class _RefreshIntent extends Intent {
  const _RefreshIntent();
}

class _ShowControlsIntent extends Intent {
  const _ShowControlsIntent();
}

class _ShowMonitoringIntent extends Intent {
  const _ShowMonitoringIntent();
}

class _ToggleAlignmentIntent extends Intent {
  const _ToggleAlignmentIntent();
}

class MainWorkspaceScreen extends ConsumerStatefulWidget {
  const MainWorkspaceScreen({super.key});

  @override
  ConsumerState<MainWorkspaceScreen> createState() =>
      _MainWorkspaceScreenState();
}

// Watches both isMonitoringView and showLogs independently so neither
// triggers a rebuild of the keyboard-shortcut / action tree above it.
// Holds two FocusScopeNodes so it can re-focus the correct view after every
// IndexedStack switch (IndexedStack wraps inactive children in Visibility,
// which inserts ExcludeFocus and unfocuses the previously active widget,
// leaving primaryFocus = null and silently breaking all Shortcuts).
class _WorkspaceBody extends ConsumerStatefulWidget {
  const _WorkspaceBody();

  @override
  ConsumerState<_WorkspaceBody> createState() => _WorkspaceBodyState();
}

class _WorkspaceBodyState extends ConsumerState<_WorkspaceBody> {
  // FocusScopeNode remembers its last focused descendant in _focusedChildren.
  // When the view becomes inactive, IndexedStack's Visibility wraps it with
  // ExcludeFocus(excluding: true), making canRequestFocus == false on the scope.
  // unfocus() only clears _focusedChildren when canRequestFocus == true, so the
  // inner focus is preserved. When requestFocus() is called on the scope after
  // the view becomes active again, _doRequestFocus restores the inner Focus —
  // which means the inner Shortcuts (Ctrl+A, Ctrl+Z, etc.) keep working.
  final _controlsScopeNode = FocusScopeNode(debugLabel: 'workspace-controls');
  final _monitoringScopeNode = FocusScopeNode(
    debugLabel: 'workspace-monitoring',
  );

  @override
  void dispose() {
    _controlsScopeNode.dispose();
    _monitoringScopeNode.dispose();
    super.dispose();
  }

  void _requestViewFocus(bool isMonitoring) {
    // Schedule after the frame so Visibility/ExcludeFocus from IndexedStack
    // have already updated before we call requestFocus.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // setFirstFocus on the scope above both views: with the focus in this
      // route it focuses the view as requestFocus does; with a dialog holding
      // the focus it only moves the view to the top of the focus history, so
      // the dialog keeps its keys and the view is focused when it closes.
      FocusScope.of(
        context,
      ).setFirstFocus(isMonitoring ? _monitoringScopeNode : _controlsScopeNode);
    });
  }

  @override
  Widget build(BuildContext context) {
    final isMonitoringView = ref.watch(
      appSettingsProvider.select((s) => s.isMonitoringView),
    );
    final showLogs = ref.watch(appSettingsProvider.select((s) => s.showLogs));

    ref.listen(
      appSettingsProvider.select((s) => s.isMonitoringView),
      (_, isMonitoring) => _requestViewFocus(isMonitoring),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        // The log can grow until 150 px are left above it (the status bar
        // included), so the view never disappears behind it.
        const minWorkspaceHeight = 150.0;
        final maxLogHeight = math.max(
          EventLogPanel.minHeight,
          constraints.maxHeight - minWorkspaceHeight,
        );

        // Each major section gets its own RepaintBoundary so a repaint in one
        // (e.g. the StatusBar poll spinner, or a card being dragged in the
        // workspace) can't bubble up and force the others to re-rasterize.
        return Column(
          children: [
            // Shared above the Controls/Monitoring switch (rather than
            // nested inside the Controls branch) so it stays visible in
            // both views instead of disappearing in Monitoring.
            const RepaintBoundary(child: StatusBar()),
            Expanded(
              child: IndexedStack(
                index: isMonitoringView ? 1 : 0,
                children: [
                  FocusScope(
                    node: _controlsScopeNode,
                    child: const Row(
                      children: [
                        Expanded(
                          child: Column(
                            children: [
                              AlignmentBanner(),
                              Expanded(
                                child: RepaintBoundary(
                                  child: ProjectorWorkspace(),
                                ),
                              ),
                            ],
                          ),
                        ),
                        RepaintBoundary(child: ControlBar()),
                      ],
                    ),
                  ),
                  MonitoringShortcuts(
                    child: FocusScope(
                      node: _monitoringScopeNode,
                      child: const RepaintBoundary(child: MonitoringTable()),
                    ),
                  ),
                ],
              ),
            ),
            if (showLogs)
              RepaintBoundary(child: EventLogPanel(maxHeight: maxLogHeight)),
          ],
        );
      },
    );
  }
}

class _MainWorkspaceScreenState extends ConsumerState<MainWorkspaceScreen>
    with WindowListener {
  static const _quitChannel = MethodChannel('projector_grid/quit');

  @override
  void initState() {
    super.initState();
    windowManager.addListener(this);
    windowManager.setPreventClose(true);
    if (defaultTargetPlatform == TargetPlatform.macOS) {
      _quitChannel.setMethodCallHandler(_handleQuitChannelCall);
    }
    // The provider waits its own delay, so the check never competes with the
    // project load and the first poll.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(updateProvider.notifier).startupCheck();
    });
  }

  @override
  void dispose() {
    windowManager.removeListener(this);
    if (defaultTargetPlatform == TargetPlatform.macOS) {
      _quitChannel.setMethodCallHandler(null);
    }
    super.dispose();
  }

  /// Answers AppDelegate's `applicationShouldTerminate` — invoked when the
  /// app is quit via the system menu bar (or its Cmd+Q equivalent when no
  /// Flutter view has focus), which bypasses `onWindowClose` below entirely.
  Future<bool> _handleQuitChannelCall(MethodCall call) async {
    if (call.method != 'confirmQuit') return true;
    if (!mounted) return true;
    // A "no" here would call off the quit that is still waiting for its
    // answer, so a second one gets the same.
    if (_ending case final ending?) return ending;
    FocusRing.hideUntilNextKey();
    return _endOnce(() async {
      ref.read(panelOpenEditsProvider).settle();
      if (!await _prepareToEnd()) return false;
      AppLog.stop();
      return true;
    });
  }

  /// The close or quit under way, with whether it ends the app. Stays set once
  /// it does.
  Future<bool>? _ending;

  Future<bool> _endOnce(Future<bool> Function() end) async {
    final done = Completer<bool>();
    _ending = done.future;
    var ended = false;
    try {
      return ended = await end();
    } finally {
      if (!ended) _ending = null;
      done.complete(ended);
    }
  }

  /// A leave of Alignment mode that a close waited for to the limit and gave
  /// up on; no close waits for it again.
  Future<void>? _givenUp;

  /// Puts projectors back before the app goes away. Bounded so an
  /// unreachable projector can't hold up quitting; any shutter fade left
  /// zeroed is restored on the next launch. False when there was nothing to
  /// wait for.
  Future<bool> _leaveAlignmentMode() async {
    final leave = ref.read(alignmentProvider.notifier).leaveForClose();
    if (leave == null || identical(leave, _givenUp)) return false;
    try {
      await leave.timeout(
        const Duration(seconds: 5),
        // A block: a returned future would be waited for.
        onTimeout: () {
          _givenUp = leave;
        },
      );
    } catch (e, stack) {
      // An entry or exit that failed must not keep the app from closing.
      AppLog.error('Alignment mode', e, stack);
      _givenUp = leave;
    }
    return true;
  }

  /// Everything that has to be put right on the projectors before the app
  /// goes: Alignment mode, and the Free grid sessions (a write that runs is
  /// waited for, the grid overlay and the cursor are taken off). The Free grid
  /// part returns at once when no session has anything to settle, and is
  /// bounded at about 10 s.
  Future<void> _releaseProjectors() async {
    await _leaveAlignmentMode();
    final warp = ref.read(warpWindowCloseGuardProvider);
    await warp.settle();
    // The window stayed usable: the mode may have come on again meanwhile.
    // Looked at once more only, so the close always ends.
    if (await _leaveAlignmentMode()) await warp.settle();
  }

  /// `windowManager.destroy()` always calls `NSApp.terminate(nil)` under the
  /// hood, which re-enters AppDelegate's `applicationShouldTerminate` on
  /// macOS. Call this right before `destroy()` in a path that already ran
  /// its own confirmation, so that re-entry doesn't prompt a second time.
  static Future<void> _markTerminationApproved() async {
    if (defaultTargetPlatform != TargetPlatform.macOS) return;
    try {
      await _quitChannel.invokeMethod('markTerminationApproved');
    } catch (_) {
      // Best-effort: if this doesn't land, applicationShouldTerminate falls
      // back to asking Flutter again via confirmQuit.
    }
  }

  static const _appName = 'Projector Grid';

  void _updateWindowTitle(ProjectState projectState) {
    final String title;
    if (projectState.currentFilePath == null && !projectState.isDirty) {
      title = _appName;
    } else {
      final fileName = projectState.currentFilePath != null
          ? projectFileName(projectState.currentFilePath!)
          : 'New Project';
      final dirtyMark = projectState.isDirty ? '● ' : '';
      title = '$_appName - $fileName $dirtyMark';
    }
    windowManager.setTitle(title);
  }

  /// The one place a failed project save or open reaches the user, whichever
  /// menu, shortcut or close flow started it. It never closes the window: that
  /// stays with [onWindowClose].
  Future<void> _showProjectFailure(ProjectFileFailure failure) async {
    final project = ref.read(projectStateProvider.notifier);
    final workspace = ref.read(workspaceProvider.notifier);
    final failed = workspace.projectGeneration();
    project.clearFailure();
    if (!await showProjectFileFailure(context, failure) || !mounted) return;
    if (workspace.projectGeneration() == failed) {
      await project.saveProjectAs();
      return;
    }
    // Another project was opened under the dialog: Save As would save that.
    await showProjectFileFailure(
      context,
      ProjectFileFailure(
        ProjectFileFailureKind.saveClosedProject,
        failure.path,
      ),
    );
  }

  @override
  void onWindowClose() async {
    if (!mounted) {
      AppLog.stop();
      windowManager.destroy();
      return;
    }
    // The native close button is no Flutter pointer press.
    FocusRing.hideUntilNextKey();
    await _closeApp();
  }

  /// Makes everything ready for the app to end; false keeps it open. A save
  /// still being written is waited for first: the app would take it along, and
  /// only after it is known what is left to ask about. One that fails keeps the
  /// app open with its failure shown. Then come the question and the
  /// projectors. All this takes time and the window stays usable, so what was
  /// changed or saved meanwhile starts another round. Projectors already put
  /// back are left alone then.
  ///
  /// [beforeClose] runs once nothing is left to ask or to write. It can wait
  /// for the user too, so the same is looked at once more after it, but it
  /// cannot be taken back: from there on the app ends, and the question offers
  /// no Cancel and is asked until it is answered.
  Future<bool> _prepareToEnd({Future<bool> Function()? beforeClose}) async {
    final project = ref.read(projectStateProvider.notifier);
    var mustEnd = false;
    int? asked;
    while (true) {
      if (!await project.savesDone() && !mustEnd) return false;
      if (!mounted) return true;
      if (project.unsavedSince(asked)) {
        if (await TopMenuBar.confirmUnsavedChanges(
          context,
          ref,
          canCancel: !mustEnd,
          // They would ask while the projectors are put back.
          then: project.dropWaiting,
        )) {
          asked = project.changes();
        } else if (!mustEnd) {
          return false;
        }
        // A save may have begun while the question was up.
        continue;
      }
      await _releaseProjectors();
      if (project.saving() || project.unsavedSince(asked)) continue;
      if (beforeClose == null || mustEnd) return true;
      if (!await beforeClose()) return false;
      mustEnd = true;
    }
  }

  /// The one close sequence: the window close, the Exit shortcut and the
  /// update install all end the app here. Settles a panel name still being
  /// typed, runs [_prepareToEnd] (Cancel or a [beforeClose] that gives false
  /// leave the app open) and destroys the window. Does nothing while a close
  /// or quit is under way. Returns whether it closed the app.
  Future<bool> _closeApp({Future<bool> Function()? beforeClose}) async {
    if (_ending != null) return false;
    return _endOnce(() async {
      ref.read(panelOpenEditsProvider).settle();
      if (!await _prepareToEnd(beforeClose: beforeClose)) return false;
      await _markTerminationApproved();
      AppLog.stop();
      await windowManager.destroy();
      return true;
    });
  }

  /// *Install and Restart* of the update dialog: the close sequence with the
  /// installer started as its last step, as it waits for the app to end only
  /// for so long. Cancelling the unsaved changes question, or a close already
  /// under way, puts the update back to ready; a failed start has set the
  /// error state already.
  Future<void> _installUpdate() async {
    FocusRing.hideUntilNextKey();
    final notifier = ref.read(updateProvider.notifier);
    var tried = false;
    await _closeApp(
      beforeClose: () {
        tried = true;
        return notifier.startInstaller();
      },
    );
    if (!tried && mounted) notifier.cancelInstall();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(projectStateProvider, (previous, next) {
      _updateWindowTitle(next);
      final failure = next.failure;
      if (failure != null && !identical(failure, previous?.failure)) {
        _showProjectFailure(failure);
      }
    });

    ref.listen(updateProvider.select((s) => s.phase), (previous, next) {
      if (next == UpdatePhase.installing &&
          previous != UpdatePhase.installing) {
        _installUpdate();
      }
    });

    final projectNotifier = ref.read(projectStateProvider.notifier);
    final workspaceNotifier = ref.read(workspaceProvider.notifier);

    // Force the keepAlive OSC provider to build on launch so it can restore a
    // persisted "OSC enabled" setting. Nothing else reads it until the user
    // opens Preferences, and a lazy keepAlive provider doesn't self-instantiate.
    ref.read(oscProvider.notifier);
    // Same for the Web Access server.
    ref.read(webServerProvider.notifier);
    // Same for Alignment mode: it restores shutter fades a previous session
    // left zeroed as soon as those projectors come online.
    ref.read(alignmentProvider.notifier);
    // Same for alerts: they must evaluate every poll, watched or not, and
    // reach the operator as notifications and sound.
    ref.read(alertsProvider.notifier);
    ref.read(alertNotificationsProvider);

    return MacMenuBar(
      child: Shortcuts(
        shortcuts: {
          primaryShortcut(LogicalKeyboardKey.keyN): const _NewProjectIntent(),
          primaryShortcut(LogicalKeyboardKey.keyO): const _OpenProjectIntent(),
          primaryShortcut(LogicalKeyboardKey.keyS): const _SaveProjectIntent(),
          primaryShortcut(LogicalKeyboardKey.keyS, shift: true):
              const _SaveAsProjectIntent(),
          primaryShortcut(LogicalKeyboardKey.keyQ): const ExitIntent(),
          const SingleActivator(LogicalKeyboardKey.f5): const _RefreshIntent(),
          primaryShortcut(LogicalKeyboardKey.digit1):
              const _ShowControlsIntent(),
          primaryShortcut(LogicalKeyboardKey.digit2):
              const _ShowMonitoringIntent(),
          primaryShortcut(LogicalKeyboardKey.keyL):
              const _ToggleAlignmentIntent(),
        },
        child: Actions(
          actions: {
            _NewProjectIntent: CallbackAction<_NewProjectIntent>(
              onInvoke: (_) async {
                await TopMenuBar.newProject(context, ref);
                return null;
              },
            ),
            _OpenProjectIntent: CallbackAction<_OpenProjectIntent>(
              onInvoke: (_) async {
                await TopMenuBar.openProject(context, ref);
                return null;
              },
            ),
            _SaveProjectIntent: CallbackAction<_SaveProjectIntent>(
              onInvoke: (_) async {
                await projectNotifier.saveProject();
                return null;
              },
            ),
            _SaveAsProjectIntent: CallbackAction<_SaveAsProjectIntent>(
              onInvoke: (_) async {
                await projectNotifier.saveProjectAs();
                return null;
              },
            ),
            ExitIntent: CallbackAction<ExitIntent>(
              onInvoke: (_) async {
                await _closeApp();
                return null;
              },
            ),
            _RefreshIntent: CallbackAction<_RefreshIntent>(
              onInvoke: (_) {
                workspaceNotifier.refreshAll();
                return null;
              },
            ),
            _ShowControlsIntent: CallbackAction<_ShowControlsIntent>(
              onInvoke: (_) {
                ref.read(appSettingsProvider.notifier).setMonitoringView(false);
                return null;
              },
            ),
            _ShowMonitoringIntent: CallbackAction<_ShowMonitoringIntent>(
              onInvoke: (_) {
                ref.read(appSettingsProvider.notifier).setMonitoringView(true);
                return null;
              },
            ),
            _ToggleAlignmentIntent: CallbackAction<_ToggleAlignmentIntent>(
              onInvoke: (_) {
                toggleAlignmentMode(ref);
                return null;
              },
            ),
          },
          child: Scaffold(
            backgroundColor: AppTheme.windowBackground(
              Theme.of(context).colorScheme,
            ),
            body: Column(
              children: [
                // Isolated as defense-in-depth: editHistoryStatusProvider and
                // MainToolbar's own .select() watches already stop most
                // spurious rebuilds, but a boundary here also caps repaint
                // cost for whatever legitimately does rebuild this strip.
                if (defaultTargetPlatform != TargetPlatform.macOS)
                  const RepaintBoundary(child: TopMenuBar()),
                const RepaintBoundary(child: MainToolbar()),
                const Expanded(child: _WorkspaceBody()),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
