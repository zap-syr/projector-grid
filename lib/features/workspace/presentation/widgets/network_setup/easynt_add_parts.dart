import 'package:material_ui/material_ui.dart';

import '../../../../../core/theme/app_theme.dart';
import '../../../domain/easynt_add_rules.dart';
import '../../../domain/easynt_device.dart';
import '../../../domain/easynt_table.dart';
import '../common/dialog_parts.dart';
import '../common/status_pill.dart';
import '../custom_tooltip.dart';
import 'configure_text_field.dart';
import 'network_projector_cell.dart';

/// The height of the card on top: the login card before the add, the summary
/// card after it, so the table under it never moves.
const double kAddCardHeight = 72;

const double _rowHeight = 44;
const double _headerHeight = 32;

/// The widths the board gives the columns at the full window and at 800 x 600
/// (the dialog is then 720 wide).
class _Columns {
  const _Columns({
    required this.mac,
    required this.login,
    required this.action,
    required this.pad,
  });

  final double mac;
  final double login;
  final double action;
  final double pad;

  static const full = _Columns(mac: 168, login: 196, action: 48, pad: 16);
  static const compact = _Columns(mac: 152, login: 188, action: 44, pad: 12);
}

/// Where a row stands in the add.
enum AddRowPhase { ready, waiting, checking, checked }

/// What one row of the table shows.
class AddRowData {
  const AddRowData({
    required this.device,
    required this.kind,
    this.choice,
    this.phase = AddRowPhase.ready,
    this.word,
    this.added = false,
  });

  final EasyntDevice device;
  final AddRowKind kind;

  /// The login the row is checked and added with; null for a row that is
  /// not added.
  final AddLoginChoice? choice;
  final AddRowPhase phase;

  /// The status word the login check ended with.
  final String? word;

  /// In the outcome: the unit went into the project.
  final bool added;
}

/// A 16 px spinner in the box the row's icons use.
class _Spinner extends StatelessWidget {
  const _Spinner();

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: 16,
      child: CircularProgressIndicator(
        strokeWidth: 2,
        color: Theme.of(context).colorScheme.primary,
      ),
    );
  }
}

/// The login card on top, in one row: what it is, then the two fields. It
/// is the login for every unit that has none of its own.
class AddLoginCard extends StatelessWidget {
  const AddLoginCard({
    super.key,
    required this.login,
    required this.password,
    required this.loginFocus,
    required this.passwordFocus,
    required this.lastUsed,
    required this.busy,
    required this.compact,
    required this.onEdited,
  });

  final TextEditingController login;
  final TextEditingController password;
  final FocusNode loginFocus;
  final FocusNode passwordFocus;

  /// The fields still hold the login saved from the last add.
  final bool lastUsed;

  /// The checks run: the card is dimmed and cannot be edited.
  final bool busy;
  final bool compact;
  final VoidCallback onEdited;

  @override
  Widget build(BuildContext context) {
    final t = AppText.of(context);
    final card = DialogCard(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 15),
        child: Row(
          children: [
            const DialogIconTile(Icons.lock_outline),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Projector login',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.cardTitle,
                  ),
                  Row(
                    children: [
                      if (lastUsed) ...[
                        Icon(Icons.history, size: 14, color: t.secondary),
                        const SizedBox(width: 5),
                      ],
                      Flexible(
                        child: Text(
                          lastUsed ? 'Last used' : 'Optional',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: t.description,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 14),
            SizedBox(
              width: compact ? 150 : 170,
              child: ConfigureTextField(
                fieldKey: const ValueKey('add-card-login'),
                controller: login,
                focusNode: loginFocus,
                hintText: 'Login',
                autofocus: true,
                onChanged: onEdited,
                onSubmitted: () => passwordFocus.requestFocus(),
              ),
            ),
            const SizedBox(width: 10),
            SizedBox(
              width: compact ? 170 : 190,
              child: ConfigureTextField(
                fieldKey: const ValueKey('add-card-password'),
                controller: password,
                focusNode: passwordFocus,
                hintText: 'Password',
                secret: true,
                revealable: true,
                onChanged: onEdited,
                onSubmitted: () {},
              ),
            ),
          ],
        ),
      ),
    );
    return SizedBox(
      key: const ValueKey('add-login-card'),
      height: kAddCardHeight,
      child: Opacity(
        opacity: busy ? 0.38 : 1,
        child: IgnorePointer(
          ignoring: busy,
          child: ExcludeFocus(excluding: busy, child: card),
        ),
      ),
    );
  }
}

/// The summary that takes the login card's place once the units were added.
class AddSummaryCard extends StatelessWidget {
  const AddSummaryCard({super.key, required this.summary});

  final AddSummary summary;

  @override
  Widget build(BuildContext context) {
    final t = AppText.of(context);
    final sc = AppStatusColors.of(context);
    return SizedBox(
      key: const ValueKey('add-summary'),
      height: kAddCardHeight,
      child: DialogCard(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 15),
          child: Row(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(7, 0, 2, 0),
                child: summary.problems
                    ? Icon(
                        Icons.warning_amber_rounded,
                        size: 20,
                        color: sc.warning,
                      )
                    : Icon(Icons.check, size: 20, color: sc.success),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      summary.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: t.cardTitle,
                    ),
                    Text(
                      summary.detail,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: t.description,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The table of the picked units: Projector, MAC, then Login (before the add)
/// or Result (after it), and the pencil.
class AddTable extends StatelessWidget {
  const AddTable({
    super.key,
    required this.rows,
    required this.outcome,
    required this.compact,
    required this.editing,
    required this.pencilFocus,
    required this.onEdit,
  });

  final List<AddRowData> rows;

  /// Past the add: the third column is Result and there are no pencils.
  final bool outcome;
  final bool compact;

  /// The upper case MAC whose popover is open.
  final String? editing;
  final FocusNode Function(String mac) pencilFocus;
  final ValueChanged<AddRowData> onEdit;

  /// The pencils are there before the checks start only.
  static bool _hasPencil(AddRowData r) =>
      r.kind == AddRowKind.addable && r.phase == AddRowPhase.ready;

  @override
  Widget build(BuildContext context) {
    final cols = compact ? _Columns.compact : _Columns.full;
    return DialogCard(
      key: const ValueKey('add-table'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _header(context, cols),
          Expanded(
            child: ListView.builder(
              itemExtent: _rowHeight,
              itemCount: rows.length,
              itemBuilder: (context, i) => _row(context, rows[i], cols),
            ),
          ),
        ],
      ),
    );
  }

  Widget _line(
    BuildContext context,
    _Columns cols, {
    required Widget projector,
    required Widget mac,
    required Widget third,
    required Widget action,
  }) {
    Widget cell(Widget child, [double? width]) {
      final padded = Padding(
        padding: EdgeInsets.only(left: cols.pad),
        child: Align(alignment: Alignment.centerLeft, child: child),
      );
      return width == null
          ? Expanded(child: padded)
          : SizedBox(width: width, child: padded);
    }

    return Row(
      children: [
        cell(projector),
        cell(mac, cols.mac),
        cell(third, cols.login),
        SizedBox(
          width: cols.action,
          child: Center(child: action),
        ),
      ],
    );
  }

  Widget _header(BuildContext context, _Columns cols) {
    final cs = Theme.of(context).colorScheme;
    final t = AppText.of(context);
    return Container(
      height: _headerHeight,
      decoration: BoxDecoration(
        color: DialogSurfaces.of(context).soft,
        border: Border(bottom: BorderSide(color: cs.outlineVariant)),
      ),
      child: DefaultTextStyle.merge(
        style: t.label,
        child: _line(
          context,
          cols,
          projector: const Text('Projector'),
          mac: const Text('MAC'),
          third: Text(outcome ? 'Result' : 'Login'),
          action: const SizedBox.shrink(),
        ),
      ),
    );
  }

  Widget _row(BuildContext context, AddRowData r, _Columns cols) {
    final cs = Theme.of(context).colorScheme;
    final t = AppText.of(context);
    final d = r.device;
    final key = addMacKey(d.mac);
    final dim = r.kind != AddRowKind.addable;
    final open = editing == key;
    return Container(
      key: ValueKey('add-row-${d.mac}'),
      height: _rowHeight,
      decoration: BoxDecoration(
        color: open ? cs.primary.withValues(alpha: 0.10) : Colors.transparent,
        border: Border(
          bottom: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.6)),
        ),
      ),
      child: _line(
        context,
        cols,
        projector: NetworkProjectorCell(
          name: d.name,
          model: d.model,
          ip: d.ipAddress,
          dim: dim,
        ),
        mac: Text(
          formatMac(d.mac),
          maxLines: 1,
          style: t.mono.copyWith(color: t.tertiary),
        ),
        third: KeyedSubtree(
          key: ValueKey('add-cell-${d.mac}'),
          child: _third(context, r),
        ),
        action: _hasPencil(r) && !outcome
            ? _pencil(context, r, open)
            : const SizedBox.shrink(),
      ),
    );
  }

  Widget _pencil(BuildContext context, AddRowData r, bool open) {
    final cs = Theme.of(context).colorScheme;
    final own = r.choice?.source == AddLoginSource.own;
    return CustomTooltip(
      message: own ? 'Change its own login' : 'Use its own login',
      child: IconButton(
        key: ValueKey('add-edit-${r.device.mac}'),
        focusNode: pencilFocus(addMacKey(r.device.mac)),
        onPressed: () => onEdit(r),
        icon: const Icon(Icons.edit_outlined, size: 18),
        iconSize: 18,
        visualDensity: VisualDensity.compact,
        style:
            IconButton.styleFrom(
              minimumSize: const Size(30, 30),
              maximumSize: const Size(30, 30),
              padding: EdgeInsets.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              backgroundColor: open
                  ? DialogSurfaces.of(context).soft
                  : Colors.transparent,
              foregroundColor: open ? cs.primary : cs.onSurfaceVariant,
            ).copyWith(
              // A colour that fades in is a flash.
              animationDuration: Duration.zero,
            ),
      ),
    );
  }

  Widget _third(BuildContext context, AddRowData r) {
    final t = AppText.of(context);
    if (r.kind == AddRowKind.inProject) {
      return StatusPill(label: 'Already in project', color: t.secondary);
    }
    if (r.kind == AddRowKind.notSetUp) {
      return StatusPill(
        label: outcome ? 'Skipped: configure first' : 'Configure first',
        color: t.secondary,
      );
    }
    if (outcome) {
      final word = r.word;
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.check, size: 14, color: t.secondary),
          const SizedBox(width: 4),
          Text('Added', style: t.description),
          if (word != null) ...[
            const SizedBox(width: 8),
            ConnectionStatusBadge(status: addConnectionStatus(word)),
          ],
        ],
      );
    }
    switch (r.phase) {
      case AddRowPhase.waiting:
        return Text(
          'Waiting',
          style: t.description.copyWith(color: t.tertiary),
        );
      case AddRowPhase.checking:
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const _Spinner(),
            const SizedBox(width: 8),
            Text('Checking', style: t.description),
          ],
        );
      case AddRowPhase.checked:
        return ConnectionStatusBadge(
          status: addConnectionStatus(r.word ?? 'offline'),
        );
      case AddRowPhase.ready:
        return switch (r.choice!.source) {
          AddLoginSource.setJustNow => Text(
            'Login set just now',
            style: t.description,
          ),
          AddLoginSource.card => Text('Login above', style: t.description),
          AddLoginSource.own => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                r.choice!.login.login.isEmpty ? '-' : r.choice!.login.login,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: t.mono,
              ),
              Text('Own login', style: t.caption),
            ],
          ),
        };
    }
  }
}

/// The popover of a row's pencil: a login of its own for that unit.
class AddOwnLoginPopover extends StatelessWidget {
  const AddOwnLoginPopover({
    super.key,
    required this.unitName,
    required this.login,
    required this.password,
    required this.loginFocus,
    required this.passwordFocus,
    required this.onUse,
    required this.onCancel,
    required this.onRevert,
  });

  final String unitName;
  final TextEditingController login;
  final TextEditingController password;
  final FocusNode loginFocus;
  final FocusNode passwordFocus;
  final VoidCallback onUse;
  final VoidCallback onCancel;
  final VoidCallback onRevert;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final t = AppText.of(context);
    return DecoratedBox(
      key: const ValueKey('add-own'),
      decoration: BoxDecoration(
        color: DialogSurfaces.of(context).editor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: cs.outlineVariant),
        boxShadow: [
          BoxShadow(
            color: cs.shadow.withValues(alpha: 0.5),
            blurRadius: 28,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Own login', style: t.cardTitle),
            Text(
              'For $unitName only, in place of the login above',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: t.description,
            ),
            const SizedBox(height: 14),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: LabeledField(
                    label: 'Login',
                    child: ConfigureTextField(
                      fieldKey: const ValueKey('add-own-login'),
                      controller: login,
                      focusNode: loginFocus,
                      autofocus: true,
                      onChanged: () {},
                      onSubmitted: onUse,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: LabeledField(
                    label: 'Password',
                    child: ConfigureTextField(
                      fieldKey: const ValueKey('add-own-password'),
                      controller: password,
                      focusNode: passwordFocus,
                      secret: true,
                      revealable: true,
                      onChanged: () {},
                      onSubmitted: onUse,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            const FieldHelp('Enter uses it, Esc closes'),
            const SizedBox(height: 14),
            Row(
              children: [
                TextButton(
                  key: const ValueKey('add-own-revert'),
                  onPressed: onRevert,
                  child: const Text('Use login above'),
                ),
                const Spacer(),
                TextButton(
                  key: const ValueKey('add-own-cancel'),
                  onPressed: onCancel,
                  child: const Text('Cancel'),
                ),
                const SizedBox(width: 4),
                FilledButton(
                  key: const ValueKey('add-own-use'),
                  style: const ButtonStyle(animationDuration: Duration.zero),
                  onPressed: onUse,
                  child: const Text('Use'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
