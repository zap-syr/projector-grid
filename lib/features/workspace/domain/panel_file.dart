/// The file a panel is exported to: a JSON object that says what it is, which
/// version of the format it has, and the panel as `command_panel.json` has it.
/// Nothing else goes in, so a file can be handed to somebody.
library;

import 'dart:convert';

import 'command_panel.dart';
import 'custom_command.dart';
import 'panel_unread_part.dart';

/// Without the dot.
const String kPanelFileExtension = 'pgpanel';

const String _type = 'projector-grid-command-panel';
const int _version = 1;

/// A longer file is no panel: this is far more than ten thousand commands.
const int kPanelFileMaxBytes = 4 * 1024 * 1024;

String panelFileText(CommandPanel panel) =>
    jsonEncode({'type': _type, 'version': _version, 'panel': panel.toJson()});

/// What reading a panel file gives: a [PanelFile] or a [PanelFileRefusal].
sealed class PanelFileContent {
  const PanelFileContent();
}

/// Why nothing of a file can be imported.
enum PanelFileProblem {
  /// The file is missing, locked or not a file.
  cannotOpen,

  /// It is something else, or a panel file that is cut off.
  notAPanel,

  newerVersion,

  /// It is a panel file without a single page that can be read.
  noPage,
}

class PanelFileRefusal extends PanelFileContent {
  const PanelFileRefusal(this.problem);

  final PanelFileProblem problem;
}

/// A command of an entry this version does not know, and where it is.
typedef PanelFileUnknown = ({String name, String card, String page});

/// What is in a panel file.
class PanelFile extends PanelFileContent {
  const PanelFile(this.panel, {this.unread = const []});

  /// The panel as the file has it. Its ids and names may repeat, and those of
  /// the panel in use: `panel_import.dart` gives the ones that fit.
  final CommandPanel panel;

  /// Everything that is lost, page by page.
  final List<PanelUnreadPart> unread;

  int get commandCount => panel.items.length;

  List<CustomCommand> get customCommands => panel.rawCommands;

  /// Named by their own label, else by the id of the entry.
  List<PanelFileUnknown> get unknown => [
    for (final page in panel.pages)
      for (final card in page.cards)
        for (final item in card.items)
          if (item.unknownJson case final json?)
            (
              name: switch (json['label']) {
                final String label when label.trim().isNotEmpty => label,
                _ => item.entry!,
              },
              card: card.title,
              page: page.name,
            ),
  ];
}

/// Reads a panel file. Changes nothing and writes nothing to the app log.
PanelFileContent readPanelFile(List<int> bytes) {
  const notAPanel = PanelFileRefusal(PanelFileProblem.notAPanel);
  const newer = PanelFileRefusal(PanelFileProblem.newerVersion);
  if (bytes.length > kPanelFileMaxBytes) return notAPanel;
  final Object? json;
  try {
    json = jsonDecode(utf8.decode(bytes));
  } on FormatException {
    return notAPanel;
  }
  if (json is! Map || json['type'] != _type) return notAPanel;
  final version = json['version'];
  if (version is! num || version < 1) return notAPanel;
  if (version > _version) return newer;
  final saved = json['panel'];
  if (saved is! Map) return notAPanel;
  if (saved['version'] case final num v when v > CommandPanel.version) {
    return newer;
  }

  final unread = <PanelUnreadPart>[];
  final panel = CommandPanel.readAsSaved(
    saved,
    source: 'a panel file',
    onUnread: (part) {
      // A page or card that is lost as a whole is named once, not with each
      // of its parts.
      while (unread.isNotEmpty && part.covers(unread.last)) {
        unread.removeLast();
      }
      unread.add(part);
    },
  );
  return panel == null
      ? const PanelFileRefusal(PanelFileProblem.noPage)
      : PanelFile(panel, unread: unread);
}
