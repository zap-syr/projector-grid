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
import 'projector_series.dart';
import 'web_api_dto.dart' show dispatchResultJson;

/// [panel] for the page; [modelNames] are the open project's projectors, which
/// the support counts are taken over.
Json panelJson(CommandPanel panel, List<String> modelNames) => {
  'page': panel.currentPage.id,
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
              'items': [for (final i in card.items) _itemJson(i, modelNames)],
            },
        ],
      },
  ],
};

Json _itemJson(PanelItem item, List<String> modelNames) {
  final entry = item.libraryEntry;
  final kind = entry?.kind;
  final choice = kind is ChoiceKind ? kind : null;
  final options = choice == null
      ? const <LibraryOption>[]
      : shownOptions(item, choice);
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
      for (final o in options) {'id': o.id, 'label': o.label},
    ],
    // What the app draws: Buttons stored for more than ten options go out as
    // a dropdown with every option.
    'show': choice == null ? null : effectivePanelShow(item, choice).name,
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
    'confirm': (entry?.confirm ?? ConfirmGroup.customCommands).name,
    'dangerous': entry?.dangerous ?? false,
    // Raw and unknown items are not checked against a model list.
    'supported': entry == null
        ? modelNames.length
        : supportCount(entry, modelNames),
    'total': modelNames.length,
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
Json panelDispatchResultJson(
  DispatchResult r, {
  required String item,
  required String label,
}) => {
  ...dispatchResultJson(r),
  'command': item,
  'label': label,
  'summary': dispatchSummary(r, label: label),
};
