import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../domain/command_panel.dart';
import '../../domain/command_panel_edit.dart';
import '../../domain/custom_command.dart';
import 'command_panel_provider.dart';

part 'custom_commands_provider.g.dart';

/// The raw commands of the panel as a flat list in panel order (pages, cards,
/// items), with the API the custom commands always had, so OSC, schedules
/// and the command dialog read and change them without knowing the panel.
/// The panel owns the data and the file.
@Riverpod(keepAlive: true)
class CustomCommandsNotifier extends _$CustomCommandsNotifier {
  @override
  List<CustomCommand> build() {
    ref.listen(commandPanelProvider, (_, panel) {
      _show(panel.rawCommands);
    });
    return ref.read(commandPanelProvider).rawCommands;
  }

  // The panel changes on every pick and every edit of an entry item: the
  // list is replaced only when a raw command changed, so what watches it does
  // not rebuild for those.
  void _show(List<CustomCommand> commands) {
    final same =
        commands.length == state.length &&
        [
          for (var i = 0; i < commands.length; i++)
            if (commands[i].id != state[i].id ||
                commands[i].name != state[i].name ||
                commands[i].command != state[i].command)
              i,
        ].isEmpty;
    if (!same) state = commands;
  }

  // The list follows at once instead of waiting for the listener, so a read
  // right after a change sees it.
  bool _apply(CommandPanel? Function(CommandPanel panel) change) {
    final applied = ref.read(commandPanelProvider.notifier).editChecked(change);
    _show(ref.read(commandPanelProvider).rawCommands);
    return applied;
  }

  /// Adds the command to the panel's `Custom` card (created at the end of the
  /// first page when there is none). Returns true on success, false if the
  /// slug already exists.
  bool add(String name, String command) =>
      _apply((p) => addRawToCustomCard(p, name, command, rawId: _newRawId(p)));

  // The clock alone can repeat on a coarse timer, and an id must name one
  // command.
  String _newRawId(CommandPanel panel) {
    final taken = {for (final c in panel.rawCommands) c.id};
    var n = DateTime.now().microsecondsSinceEpoch;
    while (taken.contains('$n')) {
      n++;
    }
    return '$n';
  }

  /// Returns true on success, false if the slug already exists on another
  /// command.
  bool update(String id, String name, String command) =>
      _apply((p) => updateRawItem(p, id, name, command));

  void remove(String id) => _apply((p) => removeRawItem(p, id));

  /// Moves the command at [oldIndex] so that it stands at [newIndex] of the
  /// flat list once it is out of it. In the panel it goes into the card of
  /// the command it now precedes, right before it (after the last command
  /// when it moves to the end); the other items of the cards stay where they
  /// are.
  void reorder(int oldIndex, int newIndex) {
    final id = state[oldIndex].id;
    _apply((p) => moveRawToIndex(p, id, newIndex));
  }

  /// Looks up a command by its OSC slug. Used by OscService.
  String? resolveBySlug(String slug) {
    for (final c in ref.read(commandPanelProvider).rawCommands) {
      if (c.oscSlug == slug) return c.command;
    }
    return null;
  }
}
