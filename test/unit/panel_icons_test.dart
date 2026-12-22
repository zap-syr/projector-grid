import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/features/workspace/domain/command_library/library_entry.dart';
import 'package:projector_grid/features/workspace/domain/panel_icons.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/panel/panel_icon_data.dart';

/// The keys between `export const <name>...= {` and the closing `};` of the
/// web page's icon tables, each at the start of a line.
Set<String> _webKeys(String source, String table) {
  final start = source.indexOf('export const $table');
  final open = source.indexOf('= {', start) + 3;
  final close = source.indexOf('\n};', open);
  return {
    for (final m in RegExp(
      r'^  (\w+):',
      multiLine: true,
    ).allMatches(source.substring(open, close)))
      m.group(1)!,
  };
}

Map<String, String> _webAliases(String source) {
  final start = source.indexOf('export const LEGACY_PANEL_ICON_ALIASES');
  final open = source.indexOf('= {', start) + 3;
  final close = source.indexOf('\n};', open);
  return {
    for (final m in RegExp(
      r"^  (\w+): '(\w+)'",
      multiLine: true,
    ).allMatches(source.substring(open, close)))
      m.group(1)!: m.group(2)!,
  };
}

void main() {
  final picker = [for (final i in kPanelIcons) i.key];

  test('the picker offers 48 keys, each once, each with a tooltip', () {
    expect(picker, hasLength(48));
    expect(picker.toSet(), hasLength(48));
    expect(
      {for (final i in kPanelIcons) i.tooltip},
      hasLength(48),
      reason: 'two tooltips alike',
    );
  });

  test('no two picker keys draw the same glyph', () {
    final drawn = <int, String>{};
    for (final key in picker) {
      final glyph = kPanelIconData[key];
      expect(glyph, isNotNull, reason: key);
      final other = drawn[glyph!.codePoint];
      expect(other, isNull, reason: '$key draws the same as $other');
      drawn[glyph.codePoint] = key;
    }
    expect(kPanelIconData.keys.toSet(), picker.toSet());
  });

  test('the picker draws outlined glyphs, not their filled twins', () {
    // Each of these once drew the filled glyph next to outlined neighbours.
    expect(panelIconData('bolt'), Icons.bolt_outlined);
    expect(panelIconData('brightness'), Icons.light_mode_outlined);
    expect(panelIconData('lens'), isNot(panelIconData('focus')));
  });

  test('a key an older version stored still draws', () {
    expect(panelIconData('geometry'), panelIconData('grid'));
    expect(panelIconData('color'), panelIconData('palette'));
    expect(panelIconData('sun'), panelIconData('brightness'));
    for (final key in kLegacyPanelIconData.keys) {
      expect(panelIconData(key), kLegacyPanelIconData[key], reason: key);
      expect(picker, isNot(contains(key)), reason: key);
    }
    expect(
      kLegacyPanelIconData.keys.toSet().intersection(
        kLegacyPanelIconAliases.keys.toSet(),
      ),
      isEmpty,
    );
  });

  test('an unknown key reads as tune', () {
    expect(panelIconData('no-such-icon'), kPanelIconData['tune']);
  });

  test('every icon New card presets is one the picker offers', () {
    for (final c in LibraryCategory.values) {
      expect(picker, contains(defaultIconFor(c)), reason: c.name);
    }
  });

  test('the web page draws every key the app can store, the same way', () {
    final source = File('web_ui/src/lib/logic/panelIconPaths.ts')
        .readAsStringSync();
    expect(_webKeys(source, 'PANEL_ICON_PATHS'), {
      ...picker,
      ...kLegacyPanelIconData.keys,
    });
    expect(_webAliases(source), kLegacyPanelIconAliases);
  });
}
