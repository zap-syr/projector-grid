import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../../core/theme/app_theme.dart';
import '../../../domain/command_source.dart';
import '../../../domain/control_options.dart';
import '../../../domain/lens_commands.dart';
import '../../providers/panel_reader_provider.dart';
import '../../providers/selected_lens_lock_provider.dart';
import '../../providers/workspace_provider.dart';
import '../common/dialog_parts.dart';
import '../common/focus_hold.dart';
import '../common/ring_focus.dart';
import '../custom_tooltip.dart';
import '../network_setup/activation_key_guard.dart';
import 'confirm_send.dart';
import 'control_bar_parts.dart';
import 'panel_cut_text.dart';
import 'panel_reader_part.dart';

/// Direction of one lens step button, named after its chevron SVG.
enum LensDirection { up, down, left, right }

/// Key of a lens step button: `lens-up-fast`, `focus-left-slow`, …
ValueKey<String> lensButtonKey(
  String prefix,
  LensDirection direction,
  LensSpeed speed,
) => ValueKey('$prefix-${direction.name}-${speed.name}');

/// The radius of the 30 px round Home and Lock buttons, also their focus
/// ring's.
const double _roundButtonRadius = 15;

/// The corner radius of the Lens setup row, also its focus ring's.
const double setupToggleRadius = 8;

String _asset(LensDirection direction, LensSpeed speed) =>
    'assets/icons/lens_shift/${direction.name}_${speed.name}.svg';

/// Lens shift cross, Focus and Zoom rows and the collapsible Lens setup
/// (calibration, lens type). Home position sits in the header, away from
/// the arrows, so it isn't hit by mistake.
class LensCard extends ConsumerStatefulWidget {
  const LensCard({super.key});

  @override
  ConsumerState<LensCard> createState() => _LensCardState();
}

class _LensCardState extends ConsumerState<LensCard> {
  static final _calibrationItems = dropdownItems(kLensCalibrationOptions);

  // Seven 38 px buttons and six gaps fill 284 of the card's 296 px.
  static const double _crossButton = 38;
  static const double _crossRowGap = 5;
  static const double _crossColumnGap = 3;
  static const double _linearButton = 36;

  bool _isSending = false;
  bool _setupOpen = false;
  String _calibration = 'VXX:LNSI0=+00001';

  // Owned here because the lock button is a filled or an outlined one by its
  // state: the new widget takes the node, and with it the keyboard focus.
  final _lockFocus = FocusNode(debugLabel: 'lens lock');

  @override
  void dispose() {
    _lockFocus.dispose();
    super.dispose();
  }

  Future<void> _send(String cmd) =>
      sendWithConfirmation(context, ref, cmd, source: CommandSource.controlBar);

  // A motor step is dropped while the previous one is still in flight, so
  // holding a key or clicking fast doesn't queue up moves. The question of
  // the first step (when Lens steps asks) is part of that step.
  Future<void> _throttledSend(String cmd) async {
    if (_isSending) return;
    setState(() => _isSending = true);
    try {
      await _send(cmd);
    } finally {
      if (mounted) setState(() => _isSending = false);
    }
  }

  // [locked]: the whole selection has Lens lock on, so every motor button is
  // disabled in place. A partly locked selection keeps them enabled; the
  // dispatch skips the locked projectors.
  Widget _step(
    String keyPrefix,
    LensDirection direction,
    LensAxis axis,
    LensSpeed speed, {
    required bool plus,
    required bool locked,
    double size = _crossButton,
  }) => FocusHold(
    change: locked,
    radius: size / 2,
    distance: LensStepButton.ringDistance,
    child: LensStepButton(
      key: lensButtonKey(keyPrefix, direction, speed),
      asset: _asset(direction, speed),
      size: size,
      onPressed: locked
          ? null
          : () =>
                _throttledSend(lensStepCommand(axis, plus: plus, speed: speed)),
    ),
  );

  Widget _cross({required bool locked}) {
    Widget v(LensDirection d, LensSpeed s) => _step(
      'lens',
      d,
      LensAxis.shiftV,
      s,
      plus: d == LensDirection.up,
      locked: locked,
    );
    Widget h(LensDirection d, LensSpeed s) => _step(
      'lens',
      d,
      LensAxis.shiftH,
      s,
      plus: d == LensDirection.right,
      locked: locked,
    );
    const rowGap = SizedBox(height: _crossRowGap);
    const columnGap = SizedBox(width: _crossColumnGap);
    return Column(
      children: [
        v(LensDirection.up, LensSpeed.fast),
        rowGap,
        v(LensDirection.up, LensSpeed.normal),
        rowGap,
        v(LensDirection.up, LensSpeed.slow),
        rowGap,
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            h(LensDirection.left, LensSpeed.fast),
            columnGap,
            h(LensDirection.left, LensSpeed.normal),
            columnGap,
            h(LensDirection.left, LensSpeed.slow),
            // The empty centre cell and its two gaps.
            const SizedBox(width: _crossButton + 2 * _crossColumnGap),
            h(LensDirection.right, LensSpeed.slow),
            columnGap,
            h(LensDirection.right, LensSpeed.normal),
            columnGap,
            h(LensDirection.right, LensSpeed.fast),
          ],
        ),
        rowGap,
        v(LensDirection.down, LensSpeed.slow),
        rowGap,
        v(LensDirection.down, LensSpeed.normal),
        rowGap,
        v(LensDirection.down, LensSpeed.fast),
      ],
    );
  }

  /// Focus or Zoom: three steps towards near / out, a gap, three towards
  /// far / in, fast on the outside.
  Widget _linear(String label, LensAxis axis, {required bool locked}) {
    final prefix = label.toLowerCase();
    Widget b(LensDirection d, LensSpeed s) => _step(
      prefix,
      d,
      axis,
      s,
      plus: d == LensDirection.right,
      locked: locked,
      size: _linearButton,
    );
    const gap = SizedBox(width: _crossColumnGap);
    return SizedBox(
      height: 54,
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppText.of(context).body
                  .copyWith(fontWeight: FontWeight.w500),
            ),
          ),
          b(LensDirection.left, LensSpeed.fast),
          gap,
          b(LensDirection.left, LensSpeed.normal),
          gap,
          b(LensDirection.left, LensSpeed.slow),
          const SizedBox(width: 12),
          b(LensDirection.right, LensSpeed.slow),
          gap,
          b(LensDirection.right, LensSpeed.normal),
          gap,
          b(LensDirection.right, LensSpeed.fast),
        ],
      ),
    );
  }

  Widget _homeButton({required bool locked}) {
    return CustomTooltip(
      message: 'Home position',
      child: SizedBox.square(
        dimension: 30,
        child: FocusHold(
          change: locked,
          radius: _roundButtonRadius,
          child: RingFocus(
            radius: _roundButtonRadius,
            child: OutlinedButton(
              key: const ValueKey('lens-home'),
              style: RingFocus.style(
                commandButtonStyle(
                  context,
                  height: 30,
                  padding: EdgeInsets.zero,
                  shape: const CircleBorder(),
                ),
              ),
              onPressed: locked ? null : () => _send(kLensHomeCommand),
              child: const Icon(Icons.home_outlined, size: 16),
            ),
          ),
        ),
      ),
    );
  }

  /// Lens lock of the selection: outlined with an open lock when none of
  /// it is locked, filled when all of it is, outlined in blue with a dot
  /// when part of it is. A click locks all unless all is locked already.
  Widget _lockButton(({LensLockState state, int locked, int total}) lock) {
    final cs = Theme.of(context).colorScheme;
    String projectors(int n) => n == 1 ? '1 projector' : '$n projectors';
    final message = switch (lock.state) {
      LensLockState.none =>
        lock.total == 0 ? 'Lock lens' : 'Lock lens (${projectors(lock.total)})',
      LensLockState.all => 'Unlock lens (${projectors(lock.total)})',
      LensLockState.some =>
        'Lens locked on ${lock.locked} of ${projectors(lock.total)}. '
            'Click to lock all',
    };
    void toggle() => ref
        .read(workspaceProvider.notifier)
        .toggleLensLockOfSelected(source: CommandSource.controlBar);
    const shape = CircleBorder();
    final Widget button = switch (lock.state) {
      LensLockState.all => FilledButton(
        key: const ValueKey('lens-lock'),
        focusNode: _lockFocus,
        style: RingFocus.style(
          FilledButton.styleFrom(
            minimumSize: const Size.square(30),
            maximumSize: const Size.square(30),
            visualDensity: VisualDensity.standard,
            padding: EdgeInsets.zero,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            shape: shape,
            backgroundColor: cs.primaryContainer,
            foregroundColor: cs.onPrimaryContainer,
          ),
        ),
        onPressed: toggle,
        child: const Icon(Icons.lock, size: 16),
      ),
      LensLockState.some => OutlinedButton(
        key: const ValueKey('lens-lock'),
        focusNode: _lockFocus,
        style: RingFocus.style(
          commandButtonStyle(
            context,
            height: 30,
            padding: EdgeInsets.zero,
            shape: shape,
            iconColor: cs.primary,
          ).copyWith(
            side: WidgetStatePropertyAll(
              BorderSide(color: cs.primary, width: 1.5),
            ),
            // The two outlined states are one widget: without this the
            // border would fade from one to the other.
            animationDuration: Duration.zero,
          ),
        ),
        onPressed: toggle,
        child: const Icon(Icons.lock_outline, size: 16),
      ),
      LensLockState.none => OutlinedButton(
        key: const ValueKey('lens-lock'),
        focusNode: _lockFocus,
        style: RingFocus.style(
          commandButtonStyle(
            context,
            height: 30,
            padding: EdgeInsets.zero,
            shape: shape,
          ).copyWith(animationDuration: Duration.zero),
        ),
        onPressed: toggle,
        child: const Icon(Icons.lock_open_outlined, size: 16),
      ),
    };
    return CustomTooltip(
      message: message,
      child: SizedBox.square(
        dimension: 30,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(
              child: RingFocus(radius: _roundButtonRadius, child: button),
            ),
            if (lock.state == LensLockState.some)
              Positioned(
                top: -2,
                right: -2,
                child: IgnorePointer(
                  child: Container(
                    key: const ValueKey('lens-lock-partial'),
                    width: 9,
                    height: 9,
                    decoration: BoxDecoration(
                      color: cs.primary,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: DialogSurfaces.of(context).card,
                        width: 2,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _setupToggle() {
    final t = AppText.of(context);
    return Semantics(
      button: true,
      expanded: _setupOpen,
      child: RingFocus(
        radius: setupToggleRadius,
        child: InkWell(
          key: const ValueKey('lens-setup-toggle'),
          borderRadius: BorderRadius.circular(setupToggleRadius),
          onTap: () => setState(() => _setupOpen = !_setupOpen),
          // The ring is the focus look.
          focusColor: Colors.transparent,
          child: SizedBox(
            height: 44,
            child: Row(
              children: [
                Icon(Icons.tune, size: 16, color: t.secondary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Lens setup',
                    style: t.body.copyWith(fontWeight: FontWeight.w500),
                  ),
                ),
                AnimatedRotation(
                  turns: _setupOpen ? 0.5 : 0,
                  duration: const Duration(milliseconds: 150),
                  child: Icon(Icons.expand_more, size: 20, color: t.secondary),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _setup({required bool locked}) {
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _DetectedLens(),
          const SizedBox(height: 10),
          OncePerPress(
            child: DropdownSendRow<String>(
              label: 'Calibration',
              items: _calibrationItems,
              value: _calibration,
              onChanged: (v) => setState(() => _calibration = v),
              onSend: locked ? null : () => _send(_calibration),
              sendChange: locked,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final lock = ref.watch(selectedLensLockProvider);
    final locked = lock.state == LensLockState.all;
    return ControlBarCard(
      icon: Icons.center_focus_weak,
      title: 'Lens shift',
      // The header's buttons only: a key held on a step goes on stepping.
      trailing: OncePerPress(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _lockButton(lock),
            const SizedBox(width: 8),
            _homeButton(locked: locked),
          ],
        ),
      ),
      headerGap: 6,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _cross(locked: locked),
          const SizedBox(height: 16),
          const CardRowDivider(),
          _linear('Focus', LensAxis.focus, locked: locked),
          const CardRowDivider(),
          _linear('Zoom', LensAxis.zoom, locked: locked),
          const CardRowDivider(),
          _setupToggle(),
          PanelReaderPart(
            lens: _setupOpen,
            child: AnimatedSize(
              duration: const Duration(milliseconds: 150),
              curve: Curves.easeOut,
              alignment: Alignment.topCenter,
              child: _setupOpen
                  ? _setup(locked: locked)
                  : const SizedBox(width: double.infinity),
            ),
          ),
        ],
      ),
    );
  }
}

/// The name of the lens the one selected projector reports, a minus sign when
/// there is none to show: the row stays, so nothing below it moves.
class _DetectedLens extends ConsumerWidget {
  const _DetectedLens();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lens = ref.watch(panelReaderProvider.select((r) => r.lens));
    final t = AppText.of(context);
    return MergeSemantics(
      child: SizedBox(
        key: const ValueKey('detected-lens'),
        height: 24,
        child: Row(
          children: [
            Text('Detected lens', style: t.label),
            const SizedBox(width: 12),
            Expanded(
              child: Align(
                alignment: AlignmentDirectional.centerEnd,
                child: PanelCutText(
                  lens ?? '-',
                  marked: false,
                  style: t.body.copyWith(fontWeight: FontWeight.w500),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
