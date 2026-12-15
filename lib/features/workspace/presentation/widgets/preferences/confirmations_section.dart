import 'package:material_ui/material_ui.dart';

import '../../../../../core/theme/app_theme.dart';
import '../../../domain/confirmation_policy.dart';
import '../common/app_switch.dart';
import '../common/focus_clear_of_fade.dart';
import '../settings_dropdown.dart';
import '../settings_rows.dart';

/// The note under the hidden-projectors switch. One place, so the wording
/// follows where a selection can be hidden.
const String kHiddenProjectorsHint = 'By a search or filter on the web page';

/// A choice's width: the longest entry, `2 or more`, fits with its chevron.
const double _cellWidth = 112;
const double _cellGap = 10;

/// From the top of the group title line to the top of the first row's cells:
/// the line (about 16 + 6), the panel border and the cell's offset in its row.
const double _titleLineAbove = 34;

/// The Confirmations tab of Preferences: when each kind of command asks
/// before it is sent, on the desktop and on the web page. Edits a copy of the
/// policy; the dialog's Save writes it.
class ConfirmationsSection extends StatelessWidget {
  const ConfirmationsSection({
    super.key,
    required this.policy,
    required this.onChanged,
  });

  final ConfirmationPolicy policy;
  final ValueChanged<ConfirmationPolicy> onChanged;

  static final _entries = [
    for (final when in ConfirmWhen.values)
      SettingsDropdownEntry(value: when, label: when.label),
  ];

  Widget _choice(
    ConfirmGroup group, {
    required bool desktop,
  }) => SettingsDropdown<ConfirmWhen>(
    key: ValueKey('confirm-${desktop ? 'desktop' : 'web'}-${group.name}'),
    width: _cellWidth,
    icon: null,
    semanticLabel: '${group.label}, ${desktop ? 'desktop app' : 'web page'}',
    value: desktop ? policy.desktopFor(group) : policy.webFor(group),
    entries: _entries,
    onSelected: (when) => onChanged(
      desktop ? policy.withDesktop(group, when) : policy.withWeb(group, when),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final t = AppText.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 20,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SettingsGroup(
              title: 'Ask before sending',
              titleTrailing: const _ColumnTitles(),
              children: [
                for (final group in ConfirmGroup.values)
                  FocusClearAbove(
                    // The first row's cells are named by the column titles
                    // over them: a focus that scrolls to it keeps them in
                    // view too.
                    extent: group == ConfirmGroup.values.first
                        ? _titleLineAbove
                        : 0,
                    child: SettingsRow(
                      label: group.label,
                      hint: group.hint,
                      controlWidth: _cellWidth * 2 + _cellGap,
                      control: Row(
                        mainAxisSize: MainAxisSize.min,
                        spacing: _cellGap,
                        children: [
                          _choice(group, desktop: true),
                          if (group.onWeb)
                            _choice(group, desktop: false)
                          else
                            SizedBox(
                              width: _cellWidth,
                              child: Padding(
                                padding: const EdgeInsets.only(left: 10),
                                child: Text(
                                  'Desktop only',
                                  maxLines: 1,
                                  style: t.caption,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 6, 4, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final line in const [
                    '2 or more asks only when a command goes to more than one '
                        'projector.',
                    'OSC messages and scheduled tasks never ask.',
                    'Lens steps ask once per selection, not on every press.',
                  ])
                    Text(line, style: t.description.copyWith(height: 1.44)),
                ],
              ),
            ),
          ],
        ),
        SettingsGroup(
          title: 'Hidden projectors',
          children: [
            SettingsRow(
              label: 'Ask when part of the selection is hidden',
              hint: kHiddenProjectorsHint,
              controlWidth: 52,
              control: AppSwitch(
                value: policy.askWhenHidden,
                onChanged: (on) =>
                    onChanged(policy.copyWith(askWhenHidden: on)),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// `Desktop app` and `Web page`, over the two cells of every row: the group
/// title line carries them, so the panel needs no header row of its own.
class _ColumnTitles extends StatelessWidget {
  const _ColumnTitles();

  @override
  Widget build(BuildContext context) {
    final style = SettingsGroup.titleStyle(context);
    Widget title(String text) => SizedBox(
      width: _cellWidth,
      child: Padding(
        padding: const EdgeInsets.only(left: 10),
        child: Text(text, maxLines: 1, softWrap: false, style: style),
      ),
    );
    return Row(
      children: [
        title('DESKTOP APP'),
        const SizedBox(width: _cellGap),
        title('WEB PAGE'),
        // The panel border and a row's right padding, so the titles sit over
        // their cells.
        const SizedBox(width: 17),
      ],
    );
  }
}
