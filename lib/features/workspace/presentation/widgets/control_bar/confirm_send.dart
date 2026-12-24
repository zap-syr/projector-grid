import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../domain/command_source.dart';
import '../../../domain/confirm_wording.dart';
import '../../../domain/confirmation_policy.dart';
import '../../../domain/lens_commands.dart';
import '../../providers/app_settings_provider.dart';
import '../../providers/confirm_open_provider.dart';
import '../../providers/lens_step_arming_provider.dart';
import '../../providers/selection_provider.dart';
import '../../providers/workspace_provider.dart';
import '../common/confirm_dialog.dart';
import '../dialog_title_bar.dart';
import 'answer_guard.dart';

/// Sends [cmd] to the selected projectors, asking first when the desktop
/// choice for its group says so. Every control of the bar and every canvas
/// shortcut goes through here; the notifier below it is shared with OSC,
/// schedules, the Web page and Retry, which never ask.
///
/// A command in no group is sent at once. [customName] is the name of a custom
/// command being run: it is asked about as a custom command whatever its text
/// is. The command goes to the projectors the question named, even if the
/// selection changed while it was open. Without a selection nothing happens.
///
/// [panelWording] is the question of a panel item (`panelEntryWording`): it
/// words the question by the item and asks by the item's group; one that
/// [ConfirmWording.alwaysAsks] asks whatever the choice for its group says.
///
/// [takes] says whether a projector of the given model can run [cmd]. The
/// question counts and names only those that can; the others stay in the send,
/// which skips them and logs why, also one that can by the time the question is
/// answered. When none can, nothing is asked.
Future<void> sendWithConfirmation(
  BuildContext context,
  WidgetRef ref,
  String cmd, {
  required CommandSource source,
  String? customName,
  ConfirmWording? panelWording,
  bool Function(String model)? takes,
}) async {
  final workspace = ref.read(workspaceProvider.notifier);
  final selected = ref.read(selectionProvider);
  final all = [
    for (final n in ref.read(workspaceProvider))
      if (selected.contains(n.id)) n,
  ];
  if (all.isEmpty) return;
  final ids = [for (final n in all) n.id];
  Future<void> send({Set<String>? named}) => workspace.sendCommandToNodes(
    ids,
    cmd,
    source: source,
    takes: takes,
    named: named,
  );
  final nodes = takes == null
      ? all
      : [
          for (final n in all)
            if (takes(n.name)) n,
        ];
  if (nodes.isEmpty) return send();

  final wording =
      panelWording ?? confirmWordingFor(cmd, customName: customName);
  if (wording == null) return send();

  // A question is open: a held key repeats into it, and those repeats are
  // neither a second question nor a command behind the first.
  if (ref.read(confirmOpenProvider)) return;

  final group = wording.group;
  // What Lens lock holds back: the lens groups, and lens throw type, which
  // asks as a panel command.
  final held =
      group == ConfirmGroup.lensHome ||
      group == ConfirmGroup.lensSteps ||
      isLensThrowType(cmd);
  // With every target locked the command is skipped for all of them, and the
  // log says so, so there is nothing to ask about.
  if (held && nodes.every((n) => n.lensLocked)) return send();

  final policy = ref.read(appSettingsProvider).confirmations;
  // The desktop has no search or filter that hides a selected projector.
  var ask =
      wording.alwaysAsks ||
      shouldConfirm(
        policy.desktopFor(group),
        count: nodes.length,
        hidden: 0,
        askWhenHidden: policy.askWhenHidden,
      );
  // A lens step asks once per set of targets, then runs freely until the
  // set changes.
  // The address is part of the key: the same id at a new address is another
  // projector to the operator.
  final targetKeys = {
    for (final n in nodes) '${n.id}@${n.ipAddress}:${n.port}',
  };
  if (ask && group == ConfirmGroup.lensSteps) {
    ask = ref.read(lensStepArmingProvider).needsAsk(targetKeys);
  }
  if (!ask) return send();

  final one = nodes.length == 1;
  // Of the projectors named only: a locked one that is skipped anyway must
  // not tag the one the question is about.
  final idSet = {for (final n in nodes) n.id};
  final open = ref.read(confirmOpenProvider.notifier);
  final arming = ref.read(lensStepArmingProvider.notifier);
  open.set(open: true);
  final input = AnswerInput();
  var byPointer = false;
  final bool? ok;
  try {
    ok = await showDialog<bool>(
      context: context,
      // A lock made under the open question (the Web page, OSC) shows in it.
      builder: (_) => Consumer(
        builder: (_, ref, _) {
          // The ids, not a count: the list marks which rows are locked.
          final lockedIds = held
              ? ref
                    .watch(
                      workspaceProvider.select(
                        (s) => [
                          for (final n in s)
                            if (idSet.contains(n.id) && n.lensLocked) n.id,
                        ].join(','),
                      ),
                    )
                    .split(',')
                    .where((id) => id.isNotEmpty)
                    .toSet()
              : const <String>{};
          return ConfirmDialog<bool>(
            icon: _icon(wording.kind),
            title: wording.title(nodes.length),
            subtitle: one
                ? projectorLabel(nodes.single.name, nodes.single.ipAddress)
                : null,
            monoSubtitle: one,
            // A lock made while the question is open adds a tag, not a
            // line: the buttons stay where the pointer found them.
            subtitleLocked: one && held ? lockedIds.isNotEmpty : null,
            details: [?wording.warningAt(nodes.length)],
            targets: one
                ? const []
                : [
                    for (final n in nodes)
                      ConfirmTarget(
                        model: n.name,
                        address: n.ipAddress,
                        locked: lockedIds.contains(n.id),
                      ),
                  ],
            destructive: wording.destructive,
            guardPresses: true,
            actions: [
              const ConfirmAction(label: 'Cancel', value: false),
              ConfirmAction(
                label: wording.button,
                value: true,
                kind: wording.destructive
                    ? ConfirmActionKind.destructive
                    : ConfirmActionKind.filled,
              ),
            ],
          );
        },
      ),
    );
  } finally {
    open.set(open: false);
    byPointer = input.byPointer;
    input.dispose();
  }
  // The answer is given: what is still held or clicking must not go on to
  // press what the focus or the pointer lands on next. A key answer has no
  // second click to guard against.
  swallowHeldAnswerKeys();
  if (byPointer && context.mounted) absorbClicksAfterAnswer(context);
  if (ok != true) return;
  // The step that opened the question runs once, and the set is armed.
  if (group == ConfirmGroup.lensSteps) arming.arm(targetKeys);
  return send(named: idSet);
}

IconData _icon(ConfirmKind kind) => switch (kind) {
  ConfirmKind.powerOn || ConfirmKind.standby => Icons.power_settings_new,
  // The icons of the control bar's Open and Close buttons.
  ConfirmKind.shutterOpen => Icons.visibility_outlined,
  ConfirmKind.shutterClose ||
  ConfirmKind.shutterToggle => Icons.visibility_off_outlined,
  ConfirmKind.lensHome ||
  ConfirmKind.calibration ||
  ConfirmKind.lensStep ||
  ConfirmKind.panelLens => Icons.adjust,
  ConfirmKind.panelDangerous => Icons.warning_amber_rounded,
  ConfirmKind.patternShow => Icons.grid_on,
  ConfirmKind.patternOff => Icons.grid_off,
  ConfirmKind.input => Icons.input,
  ConfirmKind.custom || ConfirmKind.panel => Icons.play_arrow,
};
