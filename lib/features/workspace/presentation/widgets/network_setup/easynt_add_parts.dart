import 'package:material_ui/material_ui.dart';

import '../../../../../core/theme/app_theme.dart';
import '../../../domain/easynt_add_rules.dart';
import '../../../domain/easynt_device.dart';
import '../../../domain/easynt_table.dart';
import '../common/app_scrollbar.dart';
import '../common/dialog_parts.dart';
import '../common/focus_clear_of_fade.dart';
import '../common/ring_focus.dart';
import '../common/status_pill.dart';
import '../custom_tooltip.dart';
import '../projector_form/projector_login_card.dart';
import 'activation_key_guard.dart';
import 'configure_text_field.dart';
import 'network_projector_cell.dart';

/// The height of the card on top: the login card before the add, the summary
/// card after it, so the table under it never moves.
const double kAddCardHeight = 72;

/// The height of a table row; the dialog finds a row's place from it, so the
/// own login popover can sit by the row without a first frame at a guess.
const double kAddRowHeight = 44;
const double _rowHeight = kAddRowHeight;
const double _headerHeight = 32;

/// [FocusClearOfFade] for the rows, which have no fades: a control that takes
/// keyboard focus is scrolled only as far as its ring needs (the 4 px of the
/// ring and 2 of air), and not at all while the ring is inside the list.
class _ListFocusClear extends FocusClearOfFade {
  const _ListFocusClear({required super.child});

  @override
  double get margin => 6;
}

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

/// The login card on top: Add Projectors' one-row login (the shared
/// [CompactProjectorLogin]) in the slot the summary card takes later. It is
/// the login for every unit that has none of its own.
class AddLoginCard extends StatelessWidget {
  const AddLoginCard({
    super.key,
    required this.login,
    required this.password,
    required this.guard,
    required this.lastUsed,
    required this.busy,
    required this.onSubmitted,
  });

  final TextEditingController login;
  final TextEditingController password;

  /// Keeps a held Enter from submitting again and again.
  final ActivationKeyGuard guard;

  /// The fields still hold the login saved from the last add.
  final bool lastUsed;

  /// The checks run: the card is dimmed and cannot be edited.
  final bool busy;

  /// Enter in either field.
  final VoidCallback onSubmitted;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      key: const ValueKey('add-login-card'),
      height: kAddCardHeight,
      child: Opacity(
        opacity: busy ? 0.38 : 1,
        child: IgnorePointer(
          ignoring: busy,
          child: ExcludeFocus(
            excluding: busy,
            child: ActivationKeyGuarded(
              guard: guard,
              child: CompactProjectorLogin(
                login: login,
                password: password,
                subtitle: lastUsed ? 'Last used' : 'Optional',
                subtitleIcon: lastUsed ? Icons.history : null,
                fixedLabels: true,
                // Room for the names and an 8-character password, at both
                // window sizes alike.
                loginWidth: 195,
                passwordWidth: 250,
                height: kAddCardHeight,
                autofocusLogin: true,
                onSubmitted: onSubmitted,
              ),
            ),
          ),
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
    required this.results,
    required this.outcome,
    required this.compact,
    required this.scroll,
    required this.listKey,
    required this.editing,
    required this.pencilFocus,
    required this.guard,
    required this.onEdit,
  });

  final List<AddRowData> rows;

  /// The checks have started (while them and in the outcome): the third column
  /// is Result, not Login.
  final bool results;

  /// Past the add: there are no pencils.
  final bool outcome;
  final bool compact;

  /// The list's controller, which the scrollbar needs for its thumb.
  final ScrollController scroll;

  /// On the rows' viewport: the dialog reads its place to anchor the popover.
  final GlobalKey listKey;

  /// The upper case MAC whose popover is open.
  final String? editing;
  final FocusNode Function(String mac) pencilFocus;

  /// Keeps an Enter or Space held from the popover from pressing the pencil
  /// that gets the focus back.
  final ActivationKeyGuard guard;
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
            // The only scrollbar of the list, always on while the rows
            // scroll: the rows below the fold are the ones that explain the
            // counts (`6 of 8 can be added`), and half a line of text is the
            // only other sign of them. The automatic bar, which shows on
            // hover or scroll only, is off.
            child: KeyedSubtree(
              key: listKey,
              child: ScrollConfiguration(
                behavior: ScrollConfiguration.of(context)
                    .copyWith(scrollbars: false),
                child: AppScrollbar(
                  controller: scroll,
                  thumbVisibility: true,
                  child: _ListFocusClear(
                    child: ListView.builder(
                      controller: scroll,
                      itemExtent: _rowHeight,
                      itemCount: rows.length,
                      itemBuilder: (context, i) => _row(context, rows[i], cols),
                    ),
                  ),
                ),
              ),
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
          third: Text(results ? 'Result' : 'Login'),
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
      child: ActivationKeyGuarded(
        guard: guard,
        child: RingFocus(
          // The theme's compact density takes 8 px off the 30: the face is a
          // 22 px circle.
          radius: 11,
          child: IconButton(
            key: ValueKey('add-edit-${r.device.mac}'),
            focusNode: pencilFocus(addMacKey(r.device.mac)),
            onPressed: () => onEdit(r),
            icon: const Icon(Icons.edit_outlined, size: 18),
            iconSize: 18,
            visualDensity: VisualDensity.compact,
            style: RingFocus.style(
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
          ),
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
    required this.revertsToSetJustNow,
    required this.guard,
    required this.onUse,
    required this.onCancel,
    required this.onRevert,
  });

  final String unitName;
  final TextEditingController login;
  final TextEditingController password;
  final FocusNode loginFocus;
  final FocusNode passwordFocus;

  /// The row's login without its own is the one set just now, not the card's:
  /// the words say which one the revert button goes back to.
  final bool revertsToSetJustNow;

  /// Keeps an Enter held from the pencil from using the login unseen.
  final ActivationKeyGuard guard;
  final VoidCallback onUse;
  final VoidCallback onCancel;
  final VoidCallback onRevert;

  /// As the app's menus (`menuStyle` in `app_theme.dart`): a raised layer
  /// whose shadow the theme gives, not a fixed black.
  static const double _elevation = 8;

  /// The two text buttons take 8 px at each side instead of 12, so
  /// `Use login set just now`, `Cancel` and `Use` fit the 344 px of the board
  /// in one row.
  static final ButtonStyle _tightText = TextButton.styleFrom(
    padding: const EdgeInsets.symmetric(horizontal: 8),
  );

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final t = AppText.of(context);
    return Material(
      key: const ValueKey('add-own'),
      color: DialogSurfaces.of(context).editor,
      elevation: _elevation,
      shadowColor: cs.shadow,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: cs.outlineVariant),
      ),
      child: ActivationKeyGuarded(
        guard: guard,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Own login', style: t.cardTitle),
              Text(
                revertsToSetJustNow
                    ? 'For $unitName only, replaces the login set just now'
                    : 'For $unitName only, in place of the login above',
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
                  RingFocus(
                    radius: RingFocus.buttonRadius,
                    child: TextButton(
                      key: const ValueKey('add-own-revert'),
                      style: RingFocus.style(_tightText),
                      onPressed: onRevert,
                      child: Text(
                        revertsToSetJustNow
                            ? 'Use login set just now'
                            : 'Use login above',
                      ),
                    ),
                  ),
                  const Spacer(),
                  RingFocus(
                    radius: RingFocus.buttonRadius,
                    child: TextButton(
                      key: const ValueKey('add-own-cancel'),
                      style: RingFocus.style(_tightText),
                      onPressed: onCancel,
                      child: const Text('Cancel'),
                    ),
                  ),
                  // As the dialogs' footers: the two rings keep their air.
                  const SizedBox(width: 8),
                  RingFocus(
                    radius: RingFocus.buttonRadius,
                    child: FilledButton(
                      key: const ValueKey('add-own-use'),
                      style: RingFocus.style(
                        const ButtonStyle(animationDuration: Duration.zero),
                      ),
                      onPressed: onUse,
                      child: const Text('Use'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
