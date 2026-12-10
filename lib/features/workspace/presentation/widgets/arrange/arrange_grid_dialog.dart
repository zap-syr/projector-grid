import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../core/theme/app_theme.dart';
import '../../../domain/arrange_grid_plan.dart';
import '../../../domain/arrange_rules.dart';
import '../../../domain/card_arrange.dart';
import '../../../domain/projector_node.dart';
import '../../providers/arrange_availability_provider.dart';
import '../../providers/arrange_grid_settings_provider.dart';
import '../../providers/selection_provider.dart';
import '../../providers/workspace_provider.dart';
import '../common/app_dropdown.dart';
import '../common/dialog_parts.dart';
import '../common/stepper_number_field.dart';
import '../dialog_title_bar.dart';
import '../network_setup/activation_key_guard.dart';
import '../network_setup/press_lock.dart';
import 'arrange_grid_preview.dart';

/// Opens the Arrange in Grid dialog for the projectors of [selectedIds].
Future<void> showArrangeGridDialog(
  BuildContext context,
  Set<String> selectedIds,
) => showDialog<void>(
  context: context,
  builder: (_) => ArrangeGridDialog(selectedIds: selectedIds),
);

/// The size of the dialog, the same in every state.
const Size _kDialogSize = Size(680, 490);

/// The number fields of the dialog, to say which one an error outlines.
enum _Field { rows, columns, horizontalGap, verticalGap }

/// Arrange in Grid: puts the selected projectors in rows and columns, with
/// the gaps and the order picked here, and shows the result before it is
/// made. The numbers are whole pixels and counts, so every state of the
/// dialog is the same frame.
class ArrangeGridDialog extends ConsumerStatefulWidget {
  const ArrangeGridDialog({super.key, required this.selectedIds});

  final Set<String> selectedIds;

  @override
  ConsumerState<ArrangeGridDialog> createState() => _ArrangeGridDialogState();
}

class _ArrangeGridDialogState extends ConsumerState<ArrangeGridDialog> {
  late final _nodes = [
    for (final n in ref.read(workspaceProvider))
      if (widget.selectedIds.contains(n.id)) n,
  ];
  late int _rows;
  late int _columns;
  late int _horizontalGap;
  late int _verticalGap;
  late GridOrder _order;

  /// The field an error outlines is the one edited last of those that make
  /// the error: a count for a grid that is too small, Columns or the
  /// horizontal gap for one too wide, Columns or the vertical gap for one too
  /// tall (typed Rows do not change the filled height).
  var _lastCount = _Field.columns;
  var _lastWidthField = _Field.columns;
  var _lastHeightField = _Field.verticalGap;

  /// The dialog has just opened under the pointer: a second click of the
  /// double click that chose the menu item must not close it again.
  final _openLock = PressLock(locked: true);

  /// An Enter or Space still held from before the dialog opened (the one that
  /// chose the menu item): its repeats must not press Arrange.
  final _keys = ActivationKeyGuard();

  /// The arrangement was made: a second click or a held Enter does nothing.
  var _done = false;

  @override
  void initState() {
    super.initState();
    _keys
      ..attach()
      ..record();
    final settings = ref.read(arrangeGridSettingsProvider);
    _horizontalGap = settings.horizontalGap;
    _verticalGap = settings.verticalGap;
    _columns = defaultGridColumns(_nodes.length, horizontalGap: _horizontalGap);
    _rows = defaultGridRows(_nodes.length, _columns);
    _order = settings.order;
  }

  @override
  void dispose() {
    _keys.detach();
    _openLock.dispose();
    super.dispose();
  }

  ArrangeGridPlan get _plan => ArrangeGridPlan(
    count: _nodes.length,
    rows: _rows,
    columns: _columns,
    horizontalGap: _horizontalGap,
    verticalGap: _verticalGap,
  );

  /// The dialog's projectors that still exist and are still selected: the
  /// ones Arrange acts on.
  List<String> _liveIds(Set<String> selection, List<ProjectorNode> nodes) => [
    for (final n in nodes)
      if (widget.selectedIds.contains(n.id) && selection.contains(n.id)) n.id,
  ];

  /// Why Arrange in Grid cannot run now, by the rule of the menus, or null.
  String? _unavailableReason(ArrangeAvailability availability, int liveCount) =>
      arrangeDisabledReason(
        ArrangeCommand.arrangeInGrid,
        monitoringView: availability.monitoringView,
        alignmentActive: availability.alignmentActive,
        selectedCount: liveCount,
      );

  void _arrange() {
    if (_done || !_plan.canArrange || _keys.activationKeyHeld) return;
    final ids = _liveIds(
      ref.read(selectionProvider),
      ref.read(workspaceProvider),
    );
    if (_unavailableReason(ref.read(arrangeAvailabilityProvider), ids.length) !=
        null) {
      return;
    }
    _done = true;
    ref
        .read(workspaceProvider.notifier)
        .arrangeCards(
          ids,
          ArrangeCommand.arrangeInGrid,
          grid: ArrangeGridOptions(
            columns: _columns,
            horizontalGap: _horizontalGap.toDouble(),
            verticalGap: _verticalGap.toDouble(),
            order: _order,
          ),
        );
    ref.read(arrangeGridSettingsProvider.notifier).remember((
      horizontalGap: _horizontalGap,
      verticalGap: _verticalGap,
      order: _order,
    ));
    Navigator.of(context).pop();
  }

  /// Escape and the barrier. Not within the double click interval of the
  /// opening click.
  void _onPopRequest() {
    if (_openLock.locked) return;
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final plan = _plan;
    final ordered = gridOrdered(_nodes, _order);
    // The same rule as the menus, read again while the dialog is open: the
    // view, Alignment mode and the dialog's own projectors can all change.
    final selection = ref.watch(selectionProvider);
    final liveCount = ref.watch(
      workspaceProvider.select((nodes) => _liveIds(selection, nodes).length),
    );
    final reason = _unavailableReason(
      ref.watch(arrangeAvailabilityProvider),
      liveCount,
    );
    final outlined = switch (plan.problem) {
      null => null,
      ArrangeGridProblem.tooSmall => _lastCount,
      ArrangeGridProblem.tooWide => _lastWidthField,
      ArrangeGridProblem.tooTall => _lastHeightField,
    };
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _onPopRequest();
      },
      child: ActivationKeyGuarded(
        guard: _keys,
        child: Dialog(
          clipBehavior: Clip.antiAlias,
          backgroundColor: DialogSurfaces.of(context).body,
          child: SizedBox.fromSize(
            key: const ValueKey('arrange-dialog-box'),
            size: _kDialogSize,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DialogTitleBar(
                  icon: Icons.grid_view,
                  title: 'Arrange in Grid',
                  subtitle: '${_nodes.length} selected projectors',
                  plainSubtitle: true,
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
                    child: Align(
                      alignment: Alignment.topLeft,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(
                            width: 332,
                            height: 322,
                            child: DialogCard(
                              padding: const EdgeInsets.all(16),
                              child: _Settings(
                                plan: plan,
                                order: _order,
                                unavailableReason: reason,
                                outlined: outlined,
                                onRows: (v) => setState(() {
                                  _rows = v;
                                  _lastCount = _Field.rows;
                                }),
                                onColumns: (v) => setState(() {
                                  _columns = v;
                                  _lastCount = _Field.columns;
                                  _lastWidthField = _Field.columns;
                                  _lastHeightField = _Field.columns;
                                }),
                                onHorizontalGap: (v) => setState(() {
                                  _horizontalGap = v;
                                  _lastWidthField = _Field.horizontalGap;
                                }),
                                onVerticalGap: (v) => setState(() {
                                  _verticalGap = v;
                                  _lastHeightField = _Field.verticalGap;
                                }),
                                onOrder: (v) => setState(() => _order = v),
                                onSubmitted: _arrange,
                              ),
                            ),
                          ),
                          const SizedBox(width: 16),
                          SizedBox(
                            width: 284,
                            height: 322,
                            child: DialogCard(
                              padding: const EdgeInsets.all(16),
                              child: _PreviewPanel(
                                plan: plan,
                                addressParts: [
                                  for (final n in ordered)
                                    lastAddressPart(n.ipAddress),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                DialogFooter(
                  actionLabel: 'Arrange',
                  onAction: plan.canArrange && reason == null ? _arrange : null,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Rows, Columns, the gaps and the order, with a help line under each group.
class _Settings extends StatelessWidget {
  const _Settings({
    required this.plan,
    required this.order,
    required this.unavailableReason,
    required this.outlined,
    required this.onRows,
    required this.onColumns,
    required this.onHorizontalGap,
    required this.onVerticalGap,
    required this.onOrder,
    required this.onSubmitted,
  });

  final ArrangeGridPlan plan;
  final GridOrder order;

  /// Why Arrange cannot run now (the words of the menu tooltip), or null.
  /// Shown in the reserved line under Rows and Columns before any error.
  final String? unavailableReason;

  /// The field the grid's error outlines, or null without an error.
  final _Field? outlined;
  final ValueChanged<int> onRows;
  final ValueChanged<int> onColumns;
  final ValueChanged<int> onHorizontalGap;
  final ValueChanged<int> onVerticalGap;
  final ValueChanged<GridOrder> onOrder;
  final VoidCallback onSubmitted;

  /// One group: [fields] side by side, a reserved help line under them.
  static Widget _group({required Widget fields, required Widget help}) =>
      SizedBox(
        height: 88,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            fields,
            const SizedBox(height: 6),
            SizedBox(height: 18, child: help),
          ],
        ),
      );

  static Widget _pair(Widget left, Widget right) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(child: left),
      const SizedBox(width: 16),
      Expanded(child: right),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final error = unavailableReason ?? plan.error;
    final warn = plan.gapOverNeighbourLimit;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _group(
          fields: _pair(
            LabeledField(
              label: 'Rows',
              child: StepperNumberField(
                key: const ValueKey('arrange-rows'),
                value: plan.rows,
                min: 1,
                max: kGridCountMax,
                autofocus: true,
                error: outlined == _Field.rows,
                onChanged: onRows,
                onSubmitted: onSubmitted,
                semanticLabel: 'Rows',
              ),
            ),
            LabeledField(
              label: 'Columns',
              child: StepperNumberField(
                key: const ValueKey('arrange-columns'),
                value: plan.columns,
                min: 1,
                max: kGridCountMax,
                error: outlined == _Field.columns,
                onChanged: onColumns,
                onSubmitted: onSubmitted,
                semanticLabel: 'Columns',
              ),
            ),
          ),
          help: FieldHelp(
            error ?? plan.help,
            tone: error == null ? FieldHelpTone.muted : FieldHelpTone.error,
            maxLines: 1,
          ),
        ),
        const SizedBox(height: 12),
        _group(
          fields: _pair(
            LabeledField(
              label: 'Horizontal gap',
              child: StepperNumberField(
                key: const ValueKey('arrange-horizontal-gap'),
                value: plan.horizontalGap,
                min: 0,
                max: kGridGapMax,
                unit: 'px',
                error: outlined == _Field.horizontalGap,
                warning: plan.horizontalGap > kNeighbourGapMax,
                onChanged: onHorizontalGap,
                onSubmitted: onSubmitted,
                semanticLabel: 'Horizontal gap',
              ),
            ),
            LabeledField(
              label: 'Vertical gap',
              child: StepperNumberField(
                key: const ValueKey('arrange-vertical-gap'),
                value: plan.verticalGap,
                min: 0,
                max: kGridGapMax,
                unit: 'px',
                error: outlined == _Field.verticalGap,
                warning: plan.verticalGap > kNeighbourGapMax,
                onChanged: onVerticalGap,
                onSubmitted: onSubmitted,
                semanticLabel: 'Vertical gap',
              ),
            ),
          ),
          help: FieldHelp(
            warn
                ? 'Over ${kNeighbourGapMax.round()} px: no neighbours in '
                      'Alignment mode'
                : 'Alignment mode neighbours: ${kNeighbourGapMax.round()} px '
                      'at most',
            tone: warn ? FieldHelpTone.warning : FieldHelpTone.muted,
            maxLines: 1,
          ),
        ),
        const SizedBox(height: 12),
        _group(
          fields: LabeledField(
            label: 'Order',
            child: AppDropdown<GridOrder>(
              value: order,
              items: const [
                AppDropdownItem(
                  value: GridOrder.onScreen,
                  label: 'On-screen order',
                ),
                AppDropdownItem(value: GridOrder.name, label: 'Name'),
                AppDropdownItem(
                  value: GridOrder.ipAddress,
                  label: 'IP address',
                ),
              ],
              onChanged: onOrder,
            ),
          ),
          help: FieldHelp(gridOrderHelp(order), maxLines: 1),
        ),
      ],
    );
  }
}

/// The preview card: its title with the grid size, the frame and the note.
class _PreviewPanel extends StatelessWidget {
  const _PreviewPanel({required this.plan, required this.addressParts});

  final ArrangeGridPlan plan;
  final List<String> addressParts;

  @override
  Widget build(BuildContext context) {
    final t = AppText.of(context);
    final cs = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 18,
          child: Row(
            children: [
              Text('Preview', style: t.label),
              const Spacer(),
              Text(
                plan.caption,
                key: const ValueKey('arrange-preview-caption'),
                style: plan.holdsAll
                    ? t.caption
                    : t.caption.copyWith(
                        color: cs.error,
                        fontWeight: FontWeight.w600,
                      ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        ArrangeGridPreview(plan: plan, addressParts: addressParts),
        const SizedBox(height: 12),
        // Takes what is left, so a font that wraps it onto more lines can
        // never push the frame or the card's edge.
        Expanded(
          child: Text(
            'Starts at the top left of the selection. Other projectors stay '
            'where they are.',
            style: t.description,
            overflow: TextOverflow.clip,
          ),
        ),
      ],
    );
  }
}
