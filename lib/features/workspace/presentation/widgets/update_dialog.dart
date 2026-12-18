import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/services/external_links.dart';
import '../../../../core/theme/app_theme.dart';
import '../../domain/update_check.dart';
import '../providers/update_provider.dart';
import 'common/app_icon.dart';
import 'common/dialog_parts.dart';
import 'common/ring_focus.dart';
import 'dialog_title_bar.dart';
import 'network_setup/activation_key_guard.dart';
import 'network_setup/press_lock.dart';
import 'update_dialog_cards.dart';

/// Opens the Software Update dialog on whatever the update state is now, with
/// no new check (the status bar entry).
Future<void> showUpdateDialog(BuildContext context) =>
    showDialog<void>(context: context, builder: (_) => const UpdateDialog());

/// *Check for Updates* of the menus and About: starts a check and opens the
/// dialog at once, which shows it going on. While a download runs or is ready
/// the check changes nothing and the dialog shows that state.
void checkForUpdatesAndShow(BuildContext context, WidgetRef ref) {
  unawaited(ref.read(updateProvider.notifier).checkNow());
  unawaited(showUpdateDialog(context));
}

/// Software Update: one frame for every state of the update (checking, up to
/// date, available, downloading, ready, error). It shows the provider's state
/// live and never closes itself; only the card's content changes, so the
/// title bar, the state line, the card's frame and the footer's slots stay
/// where they are.
class UpdateDialog extends ConsumerStatefulWidget {
  const UpdateDialog({super.key});

  /// The dialog's size in every state, as a cap for small windows.
  static const Size size = Size(560, 480);

  /// The height of the state line, and the gap under it.
  static const double stateLineHeight = 48;
  static const double stateLineGap = 16;

  @override
  ConsumerState<UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends ConsumerState<UpdateDialog> {
  /// The newest state that was not idle. *Later*, *Close* and *Skip This
  /// Version* send the provider to idle while the dialog fades out, and the
  /// fade must keep showing what was there, not flash "Checking".
  UpdateState? _shown;

  /// Keeps a key held since before a change (the Enter that opened the dialog
  /// from a menu, or that pressed Cancel) from pressing the button that takes
  /// the focus now.
  final _keyGuard = ActivationKeyGuard();

  /// Locked for the double-click interval after the dialog opened and after
  /// every phase change: a slot's button changes what it does on the first
  /// click (Cancel, then Later), and the second click of a double click must
  /// not land on the new one.
  final _pressLock = PressLock(locked: true);

  /// The state's enabled filled button, and its dismiss button: Enter goes to
  /// the first when there is one, else the second.
  final _primaryFocus = FocusNode(debugLabel: 'update primary');
  final _dismissFocus = FocusNode(debugLabel: 'update dismiss');

  /// The title bar's cross, which Enter reaches while downloading.
  final _closeFocus = FocusNode(debugLabel: 'update close');

  /// The phase the footer was last built for.
  UpdatePhase? _builtPhase;

  UpdateNotifier get _notifier => ref.read(updateProvider.notifier);

  @override
  void initState() {
    super.initState();
    _keyGuard
      ..attach()
      ..record();
  }

  @override
  void dispose() {
    _keyGuard.detach();
    _pressLock.dispose();
    _primaryFocus.dispose();
    _dismissFocus.dispose();
    _closeFocus.dispose();
    super.dispose();
  }

  /// A footer button's press, ignored inside the double-click interval.
  VoidCallback? _press(VoidCallback? action) => action == null
      ? null
      : () {
          if (!_pressLock.locked) action();
        };

  /// On open and on every phase change: the lock, the held key and the
  /// focus follow what the footer now holds.
  void _phaseBuilt(UpdatePhase phase, {required FocusNode target}) {
    if (_builtPhase == phase) return;
    final opening = _builtPhase == null;
    _builtPhase = phase;
    if (!opening) {
      _pressLock.lock();
      _keyGuard.record();
    }
    // The buttons are rebuilt and enabled by the next frame.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _builtPhase != phase) return;
      target.requestFocus();
    });
  }

  /// The cross, Esc, the barrier, *Later* and *Close*. A download goes on:
  /// closing never cancels it.
  void _close() {
    _notifier.dismiss();
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final live = ref.watch(updateProvider);
    if (live.phase != UpdatePhase.idle || _shown == null) _shown = live;
    final state = _shown!;
    // Idle is a dialog opened before the check reported in.
    final phase = state.phase == UpdatePhase.idle
        ? UpdatePhase.checking
        : state.phase;
    final running = state.currentVersion ?? ref.watch(appVersionProvider).value;
    final current = running == null ? null : shownVersion(running);
    final summary = updateSummary(state, phase, current);
    final surfaces = DialogSurfaces.of(context);
    _phaseBuilt(
      phase,
      target: switch (phase) {
        UpdatePhase.available ||
        UpdatePhase.ready ||
        UpdatePhase.error => _primaryFocus,
        // Enter closes the dialog like Esc, and the download goes on: the
        // one button that would act on it (Cancel) is not what Enter is for.
        // While the install starts both buttons are off, and the question
        // about unsaved changes holds the focus anyway.
        UpdatePhase.downloading || UpdatePhase.installing => _closeFocus,
        _ => _dismissFocus,
      },
    );

    return PopScope(
      canPop: false,
      // Esc and the barrier close it like the cross.
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _close();
      },
      child: Dialog(
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: UpdateDialog.size.width,
            maxHeight: UpdateDialog.size.height,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DialogTitleBar(
                icon: Icons.system_update_alt,
                title: 'Software Update',
                onClose: _close,
                closeFocusNode: _closeFocus,
              ),
              Expanded(
                child: ColoredBox(
                  color: surfaces.body,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _StateLine(summary: summary),
                        const SizedBox(height: UpdateDialog.stateLineGap),
                        Expanded(
                          child: UpdateCardBody(
                            state: state,
                            phase: phase,
                            current: current,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              // Behind the guard for a key held across a change; it takes no
              // focus itself.
              ActivationKeyGuarded(
                guard: _keyGuard,
                child: _footer(state, phase),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _footer(UpdateState state, UpdatePhase phase) {
    final notifier = _notifier;
    final releaseUrl =
        state.release?.htmlUrl ??
        state.offer?.release.htmlUrl ??
        updateReleasesPageUrl;
    Widget? left;
    Widget? middle;
    Widget? right;
    var rightFilled = false;
    switch (phase) {
      case UpdatePhase.idle:
      case UpdatePhase.checking:
        right = _textButton('Cancel', _close, dismiss: true);
      case UpdatePhase.upToDate:
        right = _textButton('Close', _close, dismiss: true);
      case UpdatePhase.available:
        left = _textButton('Skip This Version', () {
          notifier.skipVersion();
          Navigator.of(context).pop();
        });
        middle = _textButton('Later', _close, dismiss: true);
        right = _filledButton('Download and Install', notifier.download);
        rightFilled = true;
      case UpdatePhase.downloading:
        middle = _textButton('Cancel', notifier.cancelDownload, dismiss: true);
        right = _filledButton('Install and Restart', null);
        rightFilled = true;
      case UpdatePhase.ready:
        middle = _textButton('Later', _close, dismiss: true);
        right = _filledButton('Install and Restart', notifier.requestInstall);
        rightFilled = true;
      case UpdatePhase.installing:
        // The app is closing: nothing here can be pressed, and nothing moves.
        middle = _textButton('Later', null);
        right = _filledButton('Install and Restart', null);
        rightFilled = true;
      case UpdatePhase.error:
        middle = _textButton('Close', _close, dismiss: true);
        final dmg = state.filePath;
        right =
            state.failure?.reason == UpdateFailureReason.notWritable &&
                dmg != null
            // Mounts the disk image and shows it in Finder.
            ? _filledButton('Open Downloaded DMG', () => openInBrowser(dmg))
            : _filledButton(
                'Open Release Page',
                () => openInBrowser(releaseUrl),
              );
        rightFilled = true;
    }
    return DialogFooter(
      message: left == null
          ? null
          : Align(alignment: Alignment.centerLeft, child: left),
      actions: [
        _FooterSlot(
          key: const ValueKey('update-slot-middle'),
          labels: const ['Cancel', 'Later', 'Close'],
          filled: false,
          button: middle,
        ),
        _FooterSlot(
          key: const ValueKey('update-slot-right'),
          labels: const [
            'Download and Install',
            'Install and Restart',
            'Open Release Page',
            'Open Downloaded DMG',
          ],
          filled: true,
          // A filled button takes the slot's width; a text button keeps its
          // own and sits at the slot's right edge.
          fill: rightFilled,
          button: right,
        ),
      ],
    );
  }

  /// [dismiss]: the state's dismiss button, which Enter reaches when the
  /// state has no enabled filled one.
  Widget _textButton(
    String label,
    VoidCallback? onPressed, {
    bool dismiss = false,
  }) => RingFocus(
    radius: RingFocus.buttonRadius,
    child: TextButton(
      focusNode: dismiss ? _dismissFocus : null,
      style: RingFocus.style(),
      onPressed: _press(onPressed),
      child: Text(label),
    ),
  );

  Widget _filledButton(String label, VoidCallback? onPressed) => RingFocus(
    radius: RingFocus.buttonRadius,
    child: FilledButton(
      focusNode: _primaryFocus,
      style: RingFocus.style(),
      onPressed: _press(onPressed),
      child: Text(label),
    ),
  );
}

/// One button place of the footer, as wide as the widest of the [labels] a
/// button there ever has: the button of the state sits at its right edge, and
/// an empty slot keeps the width, so no state moves another's button. The
/// widest labels laid out invisibly under it set the width, as
/// `DialogFooter.widestActionLabel` does.
class _FooterSlot extends StatelessWidget {
  const _FooterSlot({
    super.key,
    required this.labels,
    required this.filled,
    required this.button,
    this.fill = false,
  });

  final List<String> labels;
  final bool filled;
  final Widget? button;
  final bool fill;

  @override
  Widget build(BuildContext context) {
    // All the labels in one stack: the widest one sets the width.
    final label = Stack(children: [for (final l in labels) Text(l)]);
    final ghost = Visibility(
      visible: false,
      maintainSize: true,
      maintainAnimation: true,
      maintainState: true,
      child: filled
          ? FilledButton(onPressed: null, child: label)
          : TextButton(onPressed: null, child: label),
    );
    final real = button;
    return Stack(
      alignment: Alignment.centerRight,
      children: [
        ghost,
        if (real != null) fill ? Positioned.fill(child: real) : real,
      ],
    );
  }
}

class _StateLine extends StatelessWidget {
  const _StateLine({required this.summary});

  final UpdateSummary summary;

  @override
  Widget build(BuildContext context) {
    final t = AppText.of(context);
    final cs = Theme.of(context).colorScheme;
    return SizedBox(
      height: UpdateDialog.stateLineHeight,
      child: Row(
        children: [
          const AppIcon(size: 44, shadow: false),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  summary.headline,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: t.cardTitle,
                ),
                // Always there, so a state without a line moves nothing.
                Text(
                  summary.line,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: summary.isError
                      ? t.description.copyWith(color: cs.error)
                      : t.description,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
