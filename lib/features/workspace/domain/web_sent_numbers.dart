/// The numbers that got through of the panel's items without a send button, so
/// that a page can let go of its own number once another one replaced it. A
/// page learns the number alone, never the command.
library;

import '../../../core/services/web_api.dart' show Json;
import 'command_library/library_entry.dart';
import 'command_panel.dart';
import 'panel_send.dart';

/// The number a command sets of an entry.
typedef SentNumber = ({String entry, ValueKind kind, int steps});

/// The entries that [panel] sends without a button and [command] is a number
/// of. An entry is named once, however many items have it.
List<SentNumber> atOnceNumbers(CommandPanel panel, String command) {
  final numbers = <String, SentNumber>{};
  for (final page in panel.pages) {
    for (final card in page.cards) {
      for (final item in card.items) {
        if (effectivePanelSend(item) != PanelSend.atOnce) continue;
        final kind = item.libraryEntry!.kind as ValueKind;
        final steps = kind.numberIn(command);
        if (steps == null) continue;
        final entry = item.entry!;
        numbers[entry] = (entry: entry, kind: kind, steps: steps);
      }
    }
  }
  return [...numbers.values];
}

/// Counts the numbers that got through, in the order they did. A page reads two
/// connections, the replies to its own presses and the event stream, and the
/// count tells it which of the two is ahead.
class WebSentNumbers {
  var _count = 0;
  int get count => _count;

  /// Notes that [projector] took [number]; returns the `panelSent` event.
  Json took(String projector, SentNumber number) => {
    'entry': number.entry,
    'projector': projector,
    'value': number.kind.toNumber(number.steps),
    'seq': ++_count,
  };
}
