/// The panel as `GET /api/panel` serves it. `web_ui/api/openapi.yaml` is the
/// contract, and `test/unit/web_panel_dto_test.dart` writes the golden fixture
/// the web tests check against it.
///
/// No command string leaves the app here, raw items included: a page can show
/// and run an item, but not read what it sends.
library;

import '../../../core/services/web_api.dart' show Json;
import 'command_library/library_confirm.dart';
import 'command_library/library_entry.dart';
import 'command_panel.dart';
import 'confirmation_policy.dart';
import 'dispatch_result.dart';
import 'panel_send.dart';
import 'panel_support.dart';
import 'projector_series.dart';
import 'web_api_dto.dart' show dispatchResultJson;

/// A projector of the open project as the page's support lines see it.
typedef PanelProjector = ({String id, String model});

/// [panel] for the page; [projectors] are the open project's. The page knows
/// its own selection, so it gets each projector's series and, for every item
/// and option, the series that are not sent it: it only looks them up, and
/// [projectorTakes] alone decides.
Json panelJson(CommandPanel panel, List<PanelProjector> projectors) {
  final series = {for (final p in projectors) p.id: seriesOf(p.model)};
  // One model of each series stands for it: nothing else of a model counts.
  final models = {for (final p in projectors) ?series[p.id]: p.model};
  final keys = models.keys.toList()..sort();
  List<String> notOn(LibraryEntry? entry, [LibraryOption? option]) => [
    // Raw and unknown items are not checked against a model list.
    if (entry != null)
      for (final key in keys)
        if (!projectorTakes(entry, models[key]!, option)) key,
  ];
  return {
    'page': panel.currentPage.id,
    'series': series,
    'pages': [
      for (final page in panel.pages)
        {
          'id': page.id,
          'name': page.name,
          'cards': [
            for (final card in page.cards)
              {
                'id': card.id,
                'title': card.title,
                'icon': card.icon,
                'collapsed': card.collapsed,
                'items': [for (final i in card.items) _itemJson(i, notOn)],
              },
          ],
        },
    ],
  };
}

Json _itemJson(
  PanelItem item,
  List<String> Function(LibraryEntry? entry, [LibraryOption? option]) notOn,
) {
  final entry = item.libraryEntry;
  final kind = entry?.kind;
  final choice = kind is ChoiceKind ? kind : null;
  final options = choice == null
      ? const <LibraryOption>[]
      : shownOptions(item, choice);
  final hidden = [
    if (choice != null &&
        effectivePanelShow(item, choice) == PanelShow.dropdown)
      for (final o in choice.options)
        if (!options.contains(o)) o,
  ];
  final pick = item.pick;
  return {
    'id': item.id,
    'kind': switch (kind) {
      _ when item.isUnknownEntry => 'unknown',
      _ when item.isRaw => 'raw',
      ActionKind() => 'action',
      ToggleKind() => 'toggle',
      ChoiceKind() => 'choice',
      ValueKind() => 'value',
      StepKind() => 'step',
      null => 'unknown',
    },
    'label': panelItemLabel(item),
    'options': [
      for (final o in options)
        {'id': o.id, 'label': o.label, 'notOn': notOn(entry, o)},
    ],
    // A projector can have one of these all the same, and the page names it.
    if (hidden.isNotEmpty)
      'hiddenOptions': [
        for (final o in hidden)
          {'id': o.id, 'label': o.label, 'notOn': notOn(entry, o)},
      ],
    // What the app draws: Buttons stored for more than ten options go out as
    // a dropdown with all of them, a slider of too long a range as a number,
    // which has no word.
    'show': switch (kind) {
      ChoiceKind() => effectivePanelShow(item, kind).name,
      ValueKind() when effectiveValueShow(item, kind) == PanelShow.slider =>
        PanelShow.slider.name,
      _ => null,
    },
    // A pick the entry no longer has is no pick.
    'pick': choice != null && pick != null && choice.optionById(pick) != null
        ? pick
        : null,
    'sendLabel':
        choice?.sendLabel ?? (kind is ValueKind ? kind.sendLabel : null),
    'range': kind is ValueKind ? _rangeJson(kind, item.value) : null,
    'steps': kind is StepKind
        ? {'minus': kind.minus.word, 'plus': kind.plus.word}
        : null,
    'hasValue': switch (kind) {
      ToggleKind() || ChoiceKind() || ValueKind() => entry!.query != null,
      ActionKind() || StepKind() || null => false,
    },
    'confirm': (entry?.confirm ?? ConfirmGroup.customCommands).name,
    'dangerous': entry?.dangerous ?? false,
    'notOn': notOn(entry),
    // Only for a number without Set. The page sends one number of an entry at
    // a time, also when two items have it.
    if (effectivePanelSend(item) == PanelSend.atOnce) ...{
      'send': PanelSend.atOnce.name,
      'entry': item.entry,
    },
  };
}

/// The numbers of [kind] as a person reads them; [value] is in its steps.
Json _rangeJson(ValueKind kind, int? value) => {
  'min': kind.toNumber(kind.min),
  'max': kind.toNumber(kind.max),
  'step': kind.toNumber(1),
  'decimals': kind.decimals,
  'start': kind.toNumber(kind.start),
  'value': value == null ? null : kind.toNumber(value),
};

/// The reply to a `panel` action, in [dispatchResultJson]'s shape. The
/// `command` is the item's id and the label names the item and the choice, so
/// a raw item's command does not reach the page through its result.
///
/// [seq] is the count of the numbers that got through by now, the press's own
/// included: every `panelSent` event up to it went out before this reply.
Json panelDispatchResultJson(
  DispatchResult r, {
  required String item,
  required String label,
  required int seq,
}) => {
  ...dispatchResultJson(r),
  'command': item,
  'label': label,
  'summary': dispatchSummary(r, label: label),
  'seq': seq,
};
