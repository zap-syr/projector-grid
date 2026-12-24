import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/services/app_log_file.dart';
import '../../../../core/services/docs_service.dart';
import '../../../../core/services/external_links.dart';
import '../../domain/arrange_rules.dart';
import '../providers/alignment_provider.dart';
import '../providers/app_settings_provider.dart';
import '../providers/arrange_availability_provider.dart';
import '../providers/command_panel_provider.dart';
import '../providers/edit_history_status_provider.dart';
import '../providers/monitoring_view_provider.dart';
import '../providers/project_provider.dart';
import '../providers/workspace_provider.dart';
import 'about_dialog.dart';
import 'add_projector_dialog.dart';
import 'alignment_banner.dart';
import 'arrange/arrange_menu.dart';
import 'common/file_window_guard.dart';
import 'keyboard_shortcuts_dialog.dart';
import 'manage_groups_dialog.dart';
import 'monitoring_table.dart';
import 'preferences_dialog.dart';
import 'projector_network_setup_dialog.dart';
import 'scheduled_tasks/scheduled_tasks_dialog.dart';
import 'top_menu_bar.dart';
import 'update_dialog.dart';

/// Wraps [child] with a native macOS menu bar via [PlatformMenuBar].
/// On Windows/Linux the widget is a transparent pass-through.
class MacMenuBar extends ConsumerWidget {
  const MacMenuBar({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Not dart:io's Platform: `flutter test` on a Mac host would build the
    // native menu, which only the real macOS embedder can take.
    if (defaultTargetPlatform != TargetPlatform.macOS) return child;

    final recentProjects = ref.watch(
      projectStateProvider.select((s) => s.recentProjects),
    );
    // Not workspaceProvider directly — that rebuilds this native menu (an
    // expensive PlatformMenuBar round trip) on every telemetry poll tick;
    // editHistoryStatusProvider dedupes down to only real undo/redo changes.
    final editHistory = ref.watch(editHistoryStatusProvider);
    final arrange = ref.watch(arrangeAvailabilityProvider);
    final projectNotifier = ref.read(projectStateProvider.notifier);
    final wsNotifier = ref.read(workspaceProvider.notifier);
    final showLogs = ref.watch(appSettingsProvider.select((s) => s.showLogs));
    final alignmentActive = ref.watch(
      alignmentProvider.select((s) => s.active),
    );
    final isMonitoringView = ref.watch(
      appSettingsProvider.select((s) => s.isMonitoringView),
    );
    final monitoringColumns = ref.watch(
      monitoringViewProvider.select((s) => s.columns),
    );
    final monitoringView = ref.read(monitoringViewProvider.notifier);
    final monitoringFitToWidth = ref.watch(
      appSettingsProvider.select((s) => s.monitoringFitToWidth),
    );
    final monitoringDensity = ref.watch(
      appSettingsProvider.select((s) => s.monitoringDensity),
    );
    final monitoringGroupBy = ref.watch(
      monitoringViewProvider.select((s) => s.groupByGroup),
    );
    final visibleColumns = MonitoringTable.resolveVisible(monitoringColumns);
    final settingsNotifier = ref.read(appSettingsProvider.notifier);
    // Another route (a dialog, a popup) is above the main screen. isCurrentOf
    // registers a dependency, so the menu rebuilds only when a route is pushed
    // or popped, not on telemetry ticks. A native menu is not covered by the
    // modal barrier, so items that open a window or change the project are
    // built disabled meanwhile (NSMenu then also skips their key equivalents).
    final underDialog = ModalRoute.isCurrentOf(context) == false;

    return PlatformMenuBar(
      menus: _behindFileWindowGuard(<PlatformMenuItem>[
        // ── App menu (first slot = app-name menu on macOS) ────────────────
        PlatformMenu(
          label: 'Projector Grid',
          menus: <PlatformMenuItem>[
            PlatformMenuItemGroup(
              members: <PlatformMenuItem>[
                PlatformMenuItem(
                  label: 'About Projector Grid',
                  onSelected: underDialog
                      ? null
                      : () {
                          if (!context.mounted) return;
                          showDialog(
                            context: context,
                            builder: (_) => const AppAboutDialog(),
                          );
                        },
                ),
                PlatformMenuItem(
                  label: 'Check for Updates…',
                  onSelected: underDialog
                      ? null
                      : () {
                          if (!context.mounted) return;
                          checkForUpdatesAndShow(context, ref);
                        },
                ),
              ],
            ),
            PlatformMenuItemGroup(
              members: <PlatformMenuItem>[
                PlatformMenuItem(
                  label: 'Settings…',
                  shortcut: const SingleActivator(
                    LogicalKeyboardKey.comma,
                    meta: true,
                  ),
                  onSelected: underDialog
                      ? null
                      : () {
                          if (!context.mounted) return;
                          showDialog(
                            context: context,
                            builder: (_) => const PreferencesDialog(),
                          );
                        },
                ),
              ],
            ),
            PlatformMenuItemGroup(
              members: <PlatformMenuItem>[
                const PlatformProvidedMenuItem(
                  type: PlatformProvidedMenuItemType.servicesSubmenu,
                ),
              ],
            ),
            PlatformMenuItemGroup(
              members: <PlatformMenuItem>[
                const PlatformProvidedMenuItem(
                  type: PlatformProvidedMenuItemType.hide,
                ),
                const PlatformProvidedMenuItem(
                  type: PlatformProvidedMenuItemType.hideOtherApplications,
                ),
                const PlatformProvidedMenuItem(
                  type: PlatformProvidedMenuItemType.showAllApplications,
                ),
              ],
            ),
            PlatformMenuItemGroup(
              members: <PlatformMenuItem>[
                const PlatformProvidedMenuItem(
                  type: PlatformProvidedMenuItemType.quit,
                ),
              ],
            ),
          ],
        ),

        // ── File ──────────────────────────────────────────────────────────
        PlatformMenu(
          label: 'File',
          menus: <PlatformMenuItem>[
            PlatformMenuItemGroup(
              members: <PlatformMenuItem>[
                PlatformMenuItem(
                  label: 'New Project',
                  shortcut: const SingleActivator(
                    LogicalKeyboardKey.keyN,
                    meta: true,
                  ),
                  onSelected: underDialog
                      ? null
                      : () async {
                          if (!context.mounted) return;
                          await TopMenuBar.newProject(context, ref);
                        },
                ),
                PlatformMenuItem(
                  label: 'Open…',
                  shortcut: const SingleActivator(
                    LogicalKeyboardKey.keyO,
                    meta: true,
                  ),
                  onSelected: underDialog
                      ? null
                      : () async {
                          if (!context.mounted) return;
                          await TopMenuBar.openProject(context, ref);
                        },
                ),
                PlatformMenu(
                  label: 'Open Recent',
                  menus: recentProjects.isEmpty
                      ? <PlatformMenuItem>[
                          const PlatformMenuItem(
                            label: '(No recent projects)',
                            onSelected: null,
                          ),
                        ]
                      : <PlatformMenuItem>[
                          ...recentProjects.map(
                            (path) => PlatformMenuItem(
                              label: projectFileName(path),
                              onSelected: underDialog
                                  ? null
                                  : () async {
                                      if (!context.mounted) return;
                                      await TopMenuBar.openProject(
                                        context,
                                        ref,
                                        path,
                                      );
                                    },
                            ),
                          ),
                          PlatformMenuItemGroup(
                            members: <PlatformMenuItem>[
                              PlatformMenuItem(
                                label: 'Clear Recent Projects',
                                onSelected: underDialog
                                    ? null
                                    : () =>
                                          projectNotifier.clearRecentProjects(),
                              ),
                            ],
                          ),
                        ],
                ),
              ],
            ),
            PlatformMenuItemGroup(
              members: <PlatformMenuItem>[
                PlatformMenuItem(
                  label: 'Save',
                  shortcut: const SingleActivator(
                    LogicalKeyboardKey.keyS,
                    meta: true,
                  ),
                  onSelected: underDialog
                      ? null
                      : () => projectNotifier.saveProject(),
                ),
                PlatformMenuItem(
                  label: 'Save As…',
                  shortcut: const SingleActivator(
                    LogicalKeyboardKey.keyS,
                    meta: true,
                    shift: true,
                  ),
                  onSelected: underDialog
                      ? null
                      : () => projectNotifier.saveProjectAs(),
                ),
              ],
            ),
          ],
        ),

        // ── Edit ──────────────────────────────────────────────────────────
        PlatformMenu(
          label: 'Edit',
          menus: <PlatformMenuItem>[
            PlatformMenuItemGroup(
              members: <PlatformMenuItem>[
                PlatformMenuItem(
                  label: 'Undo',
                  shortcut: const SingleActivator(
                    LogicalKeyboardKey.keyZ,
                    meta: true,
                  ),
                  onSelected: !underDialog && editHistory.canUndo
                      ? () => wsNotifier.undo()
                      : null,
                ),
                PlatformMenuItem(
                  label: 'Redo',
                  shortcut: const SingleActivator(
                    LogicalKeyboardKey.keyZ,
                    meta: true,
                    shift: true,
                  ),
                  onSelected: !underDialog && editHistory.canRedo
                      ? () => wsNotifier.redo()
                      : null,
                ),
              ],
            ),
          ],
        ),

        // Arrange: no icons and no tooltips, the platform shows neither.
        PlatformMenu(
          label: 'Arrange',
          menus: <PlatformMenuItem>[
            for (final group in arrangeMenuGroups)
              PlatformMenuItemGroup(
                members: <PlatformMenuItem>[
                  for (final command in group)
                    PlatformMenuItem(
                      label: command.label,
                      onSelected:
                          !underDialog && arrange.reasonFor(command) == null
                          ? () {
                              if (!context.mounted) return;
                              runArrangeCommand(context, ref, command);
                            }
                          : null,
                    ),
                ],
              ),
          ],
        ),

        // ── Tools ─────────────────────────────────────────────────────────
        PlatformMenu(
          label: 'Tools',
          menus: <PlatformMenuItem>[
            PlatformMenuItemGroup(
              members: <PlatformMenuItem>[
                PlatformMenuItem(
                  label: 'Add Projectors',
                  onSelected: underDialog
                      ? null
                      : () {
                          if (!context.mounted) return;
                          final existingIps = ref
                              .read(workspaceProvider)
                              .map((n) => n.ipAddress)
                              .toList();
                          showDialog(
                            context: context,
                            builder: (context) => AddProjectorDialog(
                              existingIps: existingIps,
                              onAddProjectors: (projectors) {
                                ref
                                    .read(workspaceProvider.notifier)
                                    .addProjectors(projectors);
                              },
                            ),
                          );
                        },
                ),
                PlatformMenuItem(
                  label: 'Projector Network Setup',
                  onSelected: underDialog
                      ? null
                      : () {
                          if (!context.mounted) return;
                          showDialog(
                            context: context,
                            builder: (_) => const ProjectorNetworkSetupDialog(),
                          );
                        },
                ),
                PlatformMenuItem(
                  label: 'Manage Groups',
                  onSelected: underDialog
                      ? null
                      : () {
                          if (!context.mounted) return;
                          showDialog(
                            context: context,
                            builder: (_) => const ManageGroupsDialog(),
                          );
                        },
                ),
                PlatformMenuItem(
                  label: 'Scheduled Tasks',
                  onSelected: underDialog
                      ? null
                      : () {
                          if (!context.mounted) return;
                          showDialog(
                            context: context,
                            builder: (_) => const ScheduledTasksDialog(),
                          );
                        },
                ),
                // No native shortcut: Cmd+L is bound in
                // main_workspace_screen.dart, and a toggle firing from both
                // would cancel itself out.
                PlatformMenuItem(
                  label: alignmentActive
                      ? '✓ Alignment Mode'
                      : 'Alignment Mode',
                  onSelected: underDialog
                      ? null
                      : () => toggleAlignmentMode(ref),
                ),
              ],
            ),
            PlatformMenuItemGroup(
              members: <PlatformMenuItem>[
                PlatformMenuItem(
                  label: 'Refresh',
                  shortcut: const SingleActivator(LogicalKeyboardKey.f5),
                  onSelected: underDialog
                      ? null
                      : () => wsNotifier.refreshAll(),
                ),
              ],
            ),
          ],
        ),

        // ── View ──────────────────────────────────────────────────────────
        PlatformMenu(
          label: 'View',
          menus: <PlatformMenuItem>[
            PlatformMenuItemGroup(
              members: <PlatformMenuItem>[
                PlatformMenuItem(
                  label: isMonitoringView ? 'Controls' : '✓ Controls',
                  shortcut: const SingleActivator(
                    LogicalKeyboardKey.digit1,
                    meta: true,
                  ),
                  onSelected: () => settingsNotifier.setMonitoringView(false),
                ),
                PlatformMenuItem(
                  label: isMonitoringView ? '✓ Monitoring' : 'Monitoring',
                  shortcut: const SingleActivator(
                    LogicalKeyboardKey.digit2,
                    meta: true,
                  ),
                  onSelected: () => settingsNotifier.setMonitoringView(true),
                ),
              ],
            ),
            PlatformMenuItemGroup(
              members: <PlatformMenuItem>[
                PlatformMenuItem(
                  label: showLogs ? 'Hide Logs' : 'Show Logs',
                  onSelected: () => settingsNotifier.setShowLogs(!showLogs),
                ),
              ],
            ),
            PlatformMenuItemGroup(
              members: <PlatformMenuItem>[
                PlatformMenu(
                  label: 'Monitoring Table',
                  menus: <PlatformMenuItem>[
                    PlatformMenuItemGroup(
                      members: <PlatformMenuItem>[
                        PlatformMenu(
                          label: 'Columns',
                          menus: <PlatformMenuItem>[
                            PlatformMenuItemGroup(
                              members: <PlatformMenuItem>[
                                for (final id in MonitoringTable.allColumnIds)
                                  PlatformMenuItem(
                                    label:
                                        '${visibleColumns.contains(id) ? '✓ ' : '   '}'
                                        '${MonitoringTable.labelFor(id)}',
                                    onSelected: () {
                                      final next =
                                          MonitoringTable.toggledColumn(
                                            monitoringColumns,
                                            id,
                                          );
                                      if (next != null) {
                                        monitoringView.setColumns(next);
                                      }
                                    },
                                  ),
                              ],
                            ),
                            PlatformMenuItemGroup(
                              members: <PlatformMenuItem>[
                                PlatformMenuItem(
                                  label: 'Show all columns',
                                  onSelected: () => monitoringView.setColumns(
                                    MonitoringTable.showAllColumns,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                        PlatformMenu(
                          label: 'Presets',
                          menus: <PlatformMenuItem>[
                            for (final entry in MonitoringTable.presets.entries)
                              PlatformMenuItem(
                                label: entry.key,
                                onSelected: () =>
                                    monitoringView.setColumns(entry.value),
                              ),
                          ],
                        ),
                      ],
                    ),
                    PlatformMenuItemGroup(
                      members: <PlatformMenuItem>[
                        PlatformMenu(
                          label: 'Row density',
                          menus: <PlatformMenuItem>[
                            for (final d in MonitoringDensity.values)
                              PlatformMenuItem(
                                label:
                                    '${monitoringDensity == d ? '✓ ' : '   '}'
                                    '${d.label}',
                                onSelected: () =>
                                    settingsNotifier.setMonitoringDensity(d),
                              ),
                          ],
                        ),
                      ],
                    ),
                    PlatformMenuItemGroup(
                      members: <PlatformMenuItem>[
                        PlatformMenuItem(
                          label: monitoringFitToWidth
                              ? '✓ Fit columns to window'
                              : '   Fit columns to window',
                          onSelected: () => settingsNotifier
                              .setMonitoringFitToWidth(!monitoringFitToWidth),
                        ),
                        PlatformMenuItem(
                          label: monitoringGroupBy
                              ? '✓ Merge into groups'
                              : '   Merge into groups',
                          onSelected: () => monitoringView.setGroupByGroup(
                            !monitoringGroupBy,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),

        // ── Help ──────────────────────────────────────────────────────────
        PlatformMenu(
          label: 'Help',
          menus: <PlatformMenuItem>[
            PlatformMenuItemGroup(
              members: <PlatformMenuItem>[
                PlatformMenuItem(
                  label: 'Documentation',
                  onSelected: () => openInBrowser(AppAboutDialog.docsUrl),
                ),
                PlatformMenuItem(
                  label: 'Keyboard Shortcuts',
                  onSelected: underDialog
                      ? null
                      : () {
                          if (!context.mounted) return;
                          showDialog(
                            context: context,
                            builder: (_) => const KeyboardShortcutsDialog(),
                          );
                        },
                ),
                PlatformMenuItem(
                  label: 'OSC Reference',
                  onSelected: () => DocsService.openOscReference(
                    ref.read(commandPanelProvider),
                  ),
                ),
                const PlatformMenuItem(
                  label: 'Open Logs Folder',
                  onSelected: AppLog.openFolder,
                ),
              ],
            ),
          ],
        ),
      ]),
      child: child,
    );
  }

  /// [items] that do nothing while [FileWindowGuard] holds the keys back: the
  /// system runs a menu's shortcut without the app hearing of the key.
  static List<PlatformMenuItem> _behindFileWindowGuard(
    List<PlatformMenuItem> items,
  ) => [
    for (final item in items)
      switch (item) {
        PlatformProvidedMenuItem() => item,
        PlatformMenu(:final label, :final menus) => PlatformMenu(
          label: label,
          menus: _behindFileWindowGuard(menus),
        ),
        PlatformMenuItemGroup(:final members) => PlatformMenuItemGroup(
          members: _behindFileWindowGuard(members),
        ),
        PlatformMenuItem(:final label, :final shortcut, :final onSelected) =>
          PlatformMenuItem(
            label: label,
            shortcut: shortcut,
            onSelected: onSelected == null
                ? null
                : () {
                    if (!FileWindowGuard.active) onSelected();
                  },
          ),
      },
  ];
}
