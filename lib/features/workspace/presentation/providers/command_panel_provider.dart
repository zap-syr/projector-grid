import 'dart:async';
import 'dart:convert';

import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../../core/services/app_config_dir.dart';
import '../../../../core/services/app_log_file.dart';
import '../../../../core/services/atomic_file.dart';
import '../../domain/command_panel.dart';
import '../../domain/command_panel_edit.dart';
import '../../domain/custom_command.dart';
import '../../domain/panel_migration.dart';

part 'command_panel_provider.g.dart';

String get _legacyCommandsPath => appConfigFilePath('custom_commands.json');

/// The commands saved before the Panel existed. Read only, once, when the
/// panel is first created: the file is never written or deleted again, so a
/// downgrade still finds the commands.
List<CustomCommand> readLegacyCustomCommands() {
  const maxRawLogChars = 300;
  final path = _legacyCommandsPath;
  return readJsonConfigOrQuarantine(path, 'Custom commands', (json) {
        // Parse each entry independently so one malformed command (e.g. from
        // a partial write during a crash) doesn't discard every other
        // previously-saved command, only that one entry is dropped.
        final entries = json as List<dynamic>;
        final commands = <CustomCommand>[];
        for (var i = 0; i < entries.length; i++) {
          final e = entries[i];
          try {
            commands.add(CustomCommand.fromJson(e as Map<String, dynamic>));
          } catch (cause) {
            // The entry vanishes from the panel, so the log keeps what the
            // owner needs to restore it. The position is in the first line
            // because the log collapses repeats by that line, and two
            // entries can fail with the same text. No stack: the message says
            // everything.
            var raw = jsonEncode(e);
            if (raw.length > maxRawLogChars) {
              raw = '${raw.substring(0, maxRawLogChars)}...';
            }
            AppLog.error(
              'Custom commands load',
              'entry ${i + 1} of ${entries.length} in $path dropped '
                  '($cause), raw JSON: $raw',
              null,
            );
          }
        }
        return commands;
      }) ??
      [];
}

/// The panel: pages of cards of Library entries and raw commands, saved to
/// `command_panel.json` after every change. Edits are the pure functions of
/// `command_panel_edit.dart`, handed to [edit].
@Riverpod(keepAlive: true)
class CommandPanelNotifier extends _$CommandPanelNotifier {
  /// How long a pick waits for the next one before it is written: a dropdown
  /// can be stepped through with the arrow keys.
  static const pickSaveDelay = Duration(milliseconds: 500);

  static String get _filePath => appConfigFilePath('command_panel.json');

  Timer? _pickTimer;
  CommandPanel? _unsaved;

  /// The Step items whose last step has not finished.
  final Set<String> _stepping = {};

  @override
  CommandPanel build() {
    ref.onDispose(_flushPick);
    final saved = readJsonConfigOrQuarantine(
      _filePath,
      'Command panel',
      (json) => CommandPanel.fromJson(json, source: _filePath),
    );
    return saved ?? _migrate();
  }

  CommandPanel _migrate() {
    final commands = readLegacyCustomCommands();
    final panel = buildMigratedPanel(commands);
    // A panel or old commands that are there but were not read must be what
    // the next start finds: a panel saved now would stand in their place.
    if (configFileUnread(_filePath) || configFileUnread(_legacyCommandsPath)) {
      return panel;
    }
    _save(panel);
    AppLog.info(
      'Panel created from the System tab and ${commands.length} custom '
      'commands',
    );
    return panel;
  }

  void _save(CommandPanel panel) {
    _dropUnsaved();
    saveConfigFileSync(_filePath, 'Command panel', panel.toJsonString());
  }

  void _dropUnsaved() {
    _pickTimer?.cancel();
    _pickTimer = null;
    _unsaved = null;
  }

  /// Shows [panel] once it is in the file. Throws when it cannot be written:
  /// the panel is then as it was, on screen and in the file, a pick still to
  /// be saved included.
  void replaceOnceSaved(CommandPanel panel) {
    writeFileAtomicSync(_filePath, panel.toJsonString());
    _dropUnsaved();
    state = panel;
  }

  void _flushPick() {
    _pickTimer?.cancel();
    _pickTimer = null;
    final unsaved = _unsaved;
    _unsaved = null;
    if (unsaved != null) {
      saveConfigFileSync(_filePath, 'Command panel', unsaved.toJsonString());
    }
  }

  /// Applies an edit and saves.
  void edit(CommandPanel Function(CommandPanel panel) change) {
    final next = change(state);
    state = next;
    _save(next);
  }

  /// Applies an edit that can be refused (null: a raw command's name would
  /// clash with another one). Returns whether it was applied.
  bool editChecked(CommandPanel? Function(CommandPanel panel) change) {
    final next = change(state);
    if (next == null) return false;
    state = next;
    _save(next);
    return true;
  }

  /// Gives the item [itemId] the OSC name [name] when it can have it, and
  /// saves; anything else is dropped. An editor that goes away with its item
  /// reports its name after the tree is torn down, when the app may be closing
  /// or the item gone.
  void setOsc(String itemId, String name) {
    if (!ref.mounted || findPanelItem(state, itemId)?.osc == name) return;
    editChecked((p) => setItemOsc(p, itemId, name));
  }

  /// Remembers the option picked in a dropdown. The state changes at once;
  /// the file is written after [pickSaveDelay] without another pick, or when
  /// anything else is saved, or when the app lets go of the provider.
  void setPick(String itemId, String? pick) =>
      _saveLater(setItemPick(state, itemId, pick));

  /// Remembers the number of a Value item, written as late as a pick is. A
  /// row that goes away reports its number after the frame, when the app may
  /// be closing or the item gone; the number it already holds is no change.
  void setValue(String itemId, int? value) {
    if (!ref.mounted) return;
    final item = findPanelItem(state, itemId);
    if (item == null || item.value == value) return;
    _saveLater(setItemValue(state, itemId, value));
  }

  /// Runs [send] for the Step item [itemId], or nothing while its last step
  /// is still going. Kept here and not by the row: one built anew (a page
  /// switch, the find results) must not send a second step while the first
  /// still moves the lens.
  Future<void> step(String itemId, Future<void> Function() send) async {
    if (!_stepping.add(itemId)) return;
    try {
      await send();
    } finally {
      _stepping.remove(itemId);
    }
  }

  void _saveLater(CommandPanel next) {
    state = next;
    _unsaved = next;
    _pickTimer?.cancel();
    _pickTimer = Timer(pickSaveDelay, () => _save(next));
  }
}
