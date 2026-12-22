import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../../../../core/services/app_config_dir.dart';
import '../../../../../core/services/atomic_file.dart';
import '../../../../../core/theme/app_theme.dart';
import '../../../domain/command_source.dart';
import '../../../domain/test_patterns.dart';
import '../common/app_dropdown.dart';
import '../common/dashed_border.dart';
import '../common/focus_ring.dart';
import '../common/ring_focus.dart';
import '../custom_tooltip.dart';
import '../network_setup/activation_key_guard.dart';
import '../network_setup/press_lock.dart';
import 'confirm_send.dart';
import 'control_bar_parts.dart';

/// The thumbnail's size in the dropdown's field and list.
const double testPatternThumbnailSize = 18;

/// A test pattern's thumbnail (the existing pattern icons).
Widget testPatternThumbnail(
  String code, {
  double size = testPatternThumbnailSize,
}) {
  final path = kTestPatternIcons[code];
  if (path == null) return SizedBox.square(dimension: size);
  return ClipRRect(
    borderRadius: BorderRadius.circular(3),
    child: SvgPicture.asset(path, width: size, height: size),
  );
}

/// Off, four favourite slots and the pattern dropdown with *Show*.
///
/// Favourites live in `test_pattern_favorites.json`: an empty slot adds the
/// pattern picked in the dropdown (unless it's already a favourite), a
/// filled slot shows its pattern, Ctrl+click clears it.
class TestPatternCard extends ConsumerStatefulWidget {
  const TestPatternCard({super.key});

  static const int slotCount = 4;
  static const double slotWidth = 44;
  static const double rowHeight = ControlBarMetrics.commandButtonHeight;

  @override
  ConsumerState<TestPatternCard> createState() => _TestPatternCardState();
}

class _TestPatternCardState extends ConsumerState<TestPatternCard> {
  static final _items = dropdownItems(
    kTestPatternLabels,
    leading: (code) => testPatternThumbnail(code),
    leadingWidth: testPatternThumbnailSize,
  );

  String _selected = 'OTS:01';
  final List<String?> _favorites = List.filled(TestPatternCard.slotCount, null);

  /// Over the pattern dropdown and *Show*, to reach the dropdown's focus.
  final _pickerRow = FocusNode(
    debugLabel: 'pattern picker row',
    canRequestFocus: false,
    skipTraversal: true,
  );

  static String get _favoritesFilePath =>
      appConfigFilePath('test_pattern_favorites.json');

  @override
  void initState() {
    super.initState();
    _loadFavorites();
  }

  void _loadFavorites() {
    readJsonConfigOrQuarantine<void>(
      _favoritesFilePath,
      'Test pattern favorites',
      (json) {
        final list = json as List<dynamic>;
        for (int i = 0; i < _favorites.length && i < list.length; i++) {
          final val = list[i];
          if (val is String && kTestPatternLabels.containsKey(val)) {
            _favorites[i] = val;
          }
        }
      },
    );
  }

  void _saveFavorites() => saveConfigFileSync(
    _favoritesFilePath,
    'Test pattern favorites',
    jsonEncode(_favorites),
  );

  void _addFavorite(int index) {
    if (_favorites[index] != null) return;
    if (_favorites.contains(_selected)) return;
    setState(() => _favorites[index] = _selected);
    _saveFavorites();
  }

  void _clearFavorite(int index, {required bool focused}) {
    setState(() => _favorites[index] = null);
    _saveFavorites();
    // With the picked pattern a favourite elsewhere, the emptied slot cannot
    // add it and drops the focus: it goes to the dropdown, where the pick is
    // changed and Enter sends nothing.
    if (focused && _favorites.contains(_selected)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focusDropdown();
      });
    }
  }

  // By its widget, not the row's first stop: the dropdown attaches late (in a
  // LayoutBuilder), so that one is Show, and an Enter there sends.
  void _focusDropdown() => _pickerRow.traversalDescendants
      .where(
        (n) =>
            n.context?.findAncestorWidgetOfExactType<AppDropdown<String>>() !=
            null,
      )
      .firstOrNull
      ?.requestFocus();

  @override
  void dispose() {
    _pickerRow.dispose();
    super.dispose();
  }

  void _send(String cmd) =>
      sendWithConfirmation(context, ref, cmd, source: CommandSource.controlBar);

  @override
  Widget build(BuildContext context) {
    final canAddSelected = !_favorites.contains(_selected);
    return ControlBarCard(
      icon: Icons.grid_on,
      title: 'Test pattern',
      child: OncePerPress(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: TestPatternCard.rowHeight,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: CommandButton(
                      key: const ValueKey('test-pattern-off'),
                      label: 'Off',
                      icon: Icons.grid_off,
                      iconColor: Theme.of(context).colorScheme.error,
                      height: TestPatternCard.rowHeight,
                      onPressed: () => _send(kTestPatternOff),
                    ),
                  ),
                  for (int i = 0; i < _favorites.length; i++) ...[
                    const SizedBox(width: 6),
                    SizedBox(
                      key: ValueKey('favorite-slot-$i'),
                      width: TestPatternCard.slotWidth,
                      child: _FavoriteSlot(
                        code: _favorites[i],
                        selectedLabel: kTestPatternLabels[_selected],
                        onShow: () => _send(_favorites[i]!),
                        onAdd: _favorites[i] == null && canAddSelected
                            ? () => _addFavorite(i)
                            : null,
                        onClear: ({required focused}) =>
                            _clearFavorite(i, focused: focused),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 10),
            Focus(
              focusNode: _pickerRow,
              includeSemantics: false,
              child: DropdownSendRow<String>(
                items: _items,
                value: _selected,
                sendLabel: 'Show',
                menuHeight: 300,
                onChanged: (v) => setState(() => _selected = v),
                onSend: () => _send(_selected),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One favourite slot. Empty: dashed with a +, adds the picked pattern.
/// Filled: the pattern's thumbnail; click shows it, Ctrl+click clears it.
/// Both are the same size, so filling or clearing a slot moves nothing.
class _FavoriteSlot extends StatefulWidget {
  const _FavoriteSlot({
    required this.code,
    required this.selectedLabel,
    required this.onShow,
    required this.onAdd,
    required this.onClear,
  });

  final String? code;
  final String? selectedLabel;
  final VoidCallback onShow;
  final VoidCallback? onAdd;

  /// Empties the slot; [focused] when it has the focus.
  final void Function({required bool focused}) onClear;

  @override
  State<_FavoriteSlot> createState() => _FavoriteSlotState();
}

class _FavoriteSlotState extends State<_FavoriteSlot> {
  // Owned here because filling or emptying the slot replaces its control: the
  // new one takes the node, and with it the keyboard focus. A held key's
  // repeats then reach it, and the card's OncePerPress drops them.
  final _focus = FocusNode(debugLabel: 'favorite slot');

  final _changed = PressLock();

  // The second click of a double click that filled or emptied the slot must
  // not show the pattern just added, or add one to the slot just emptied. A
  // key press is never such a click.
  bool get _secondClick => _changed.locked && !FocusRing.keyboardDriven;

  @override
  void didUpdateWidget(_FavoriteSlot old) {
    super.didUpdateWidget(old);
    if (old.code != widget.code) _changed.lock();
  }

  @override
  void dispose() {
    _changed.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = AppText.of(context);
    final code = widget.code;
    if (code == null) {
      final add = widget.onAdd;
      // The ring goes around the dashed outline, not inside it.
      final slot = RingFocus(
        radius: commandButtonRadius,
        child: DashedBorder(
          radius: commandButtonRadius,
          color: add == null ? t.disabled : t.tertiary,
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              focusNode: _focus,
              borderRadius: BorderRadius.circular(commandButtonRadius),
              onTap: add == null
                  ? null
                  : () {
                      if (!_secondClick) add();
                    },
              // The ring is the focus look.
              focusColor: Colors.transparent,
              child: Center(
                child: Icon(
                  Icons.add,
                  size: 16,
                  color: add == null ? t.disabled : t.secondary,
                ),
              ),
            ),
          ),
        ),
      );
      final label = widget.selectedLabel;
      return add == null || label == null
          ? slot
          : CustomTooltip(
              message: 'Add to favorites',
              detail: label,
              child: slot,
            );
    }
    return CustomTooltip(
      message: kTestPatternLabels[code] ?? code,
      detail: 'Ctrl click to remove',
      child: RingFocus(
        radius: commandButtonRadius,
        child: OutlinedButton(
          focusNode: _focus,
          style: RingFocus.style(
            commandButtonStyle(
              context,
              height: TestPatternCard.rowHeight,
              padding: EdgeInsets.zero,
            ),
          ),
          onPressed: () {
            if (_secondClick) return;
            if (HardwareKeyboard.instance.isControlPressed) {
              widget.onClear(focused: _focus.hasPrimaryFocus);
            } else {
              widget.onShow();
            }
          },
          child: testPatternThumbnail(code, size: 20),
        ),
      ),
    );
  }
}
