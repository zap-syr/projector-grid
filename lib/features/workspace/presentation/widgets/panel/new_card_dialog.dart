import 'package:material_ui/material_ui.dart';

import '../common/dialog_parts.dart';
import '../dialog_title_bar.dart';
import 'panel_icon_grid.dart';

/// What the New Card form returns: the name and the icon key of the card to
/// make. The caller adds the card.
class NewCardResult {
  final String title;
  final String icon;

  const NewCardResult(this.title, this.icon);
}

/// Opens the New Card form: a name and an icon in one place. Returns null when
/// it is cancelled. [pageName] is only named in the footer: the card goes to
/// the end of that page, which the caller decides. [suggestedFor] is the
/// category label a suggested icon comes from (a card made from the command
/// library); a card made in Edit mode gives none and shows no line.
Future<NewCardResult?> showNewCardDialog(
  BuildContext context, {
  required String pageName,
  String initialTitle = '',
  String initialIcon = 'tune',
  String? suggestedFor,
}) => showDialog<NewCardResult>(
  context: context,
  builder: (_) => _NewCardDialog(
    pageName: pageName,
    initialTitle: initialTitle,
    initialIcon: initialIcon,
    suggestedFor: suggestedFor,
  ),
);

class _NewCardDialog extends StatefulWidget {
  const _NewCardDialog({
    required this.pageName,
    required this.initialTitle,
    required this.initialIcon,
    required this.suggestedFor,
  });

  final String pageName;
  final String initialTitle;
  final String initialIcon;
  final String? suggestedFor;

  @override
  State<_NewCardDialog> createState() => _NewCardDialogState();
}

class _NewCardDialogState extends State<_NewCardDialog> {
  late final TextEditingController _name = TextEditingController(
    text: widget.initialTitle,
  );
  late String _icon = widget.initialIcon;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  bool get _valid => _name.text.trim().isNotEmpty;

  void _submit() {
    if (!_valid) return;
    Navigator.of(context).pop(NewCardResult(_name.text.trim(), _icon));
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440, maxHeight: 720),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const DialogTitleBar(
              icon: Icons.add_box_outlined,
              title: 'New Card',
            ),
            Flexible(
              child: DialogScrollBody(
                padding: const EdgeInsets.fromLTRB(24, 20, 24, 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // An empty help line holds the place the form's spacing
                    // is drawn with.
                    LabeledField(
                      label: 'Name',
                      help: const FieldHelp(''),
                      child: TextField(
                        key: const ValueKey('new-card-name'),
                        controller: _name,
                        autofocus: true,
                        style: plainFieldStyle,
                        decoration: dialogFieldDecoration(context),
                        onChanged: (_) => setState(() {}),
                        onSubmitted: (_) => _submit(),
                      ),
                    ),
                    const SizedBox(height: 8),
                    LabeledField(
                      label: 'Icon',
                      // No line when the card is made in Edit mode: nothing
                      // is suggested then.
                      help: FieldHelp(
                        widget.suggestedFor == null
                            ? ''
                            : 'Suggested for ${widget.suggestedFor} commands',
                      ),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: PanelIconGrid(
                          selected: _icon,
                          onPick: (key) => setState(() => _icon = key),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            DialogFooter(
              message: Text(
                'Goes to the end of ${widget.pageName}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              actionLabel: 'Create card',
              onAction: _valid ? _submit : null,
            ),
          ],
        ),
      ),
    );
  }
}
