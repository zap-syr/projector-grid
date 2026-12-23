import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/core/docs/osc_reference_html.dart';
import 'package:projector_grid/features/workspace/domain/command_library/library_catalog.dart';
import 'package:projector_grid/features/workspace/domain/command_panel.dart';
import 'package:projector_grid/features/workspace/domain/command_panel_edit.dart';
import 'package:projector_grid/features/workspace/domain/panel_osc_reference.dart';

import '../helpers/osc_panel.dart';

void main() {
  String page(CommandPanel panel) => oscReferenceHtml(panelOscLines(panel));

  test('the lines are the Library commands in panel order, each with its '
      'page, card, address and values', () {
    var panel = addPage(oscPanel(), 'Second', id: 'p-9');
    panel = addCard(panel, 'p-9', 'More', id: 'c-9');
    panel = addEntryItem(panel, 'c-9', libraryEntryById('auto-setup')!);
    final lines = panelOscLines(panel);
    final first = panel.pages.first.name;
    expect(
      [for (final l in lines) (l.name, l.page, l.card, l.address)],
      [
        for (final (name, address) in [
          ('Status screen', 'status-screen'),
          ('QPD', 'qpd'),
          ('Lens memory load', 'lens-memory-load'),
          ('Contrast', 'contrast'),
          ('Volume', 'volume'),
          ('Audio balance', 'audio-balance'),
          ('HDR HLG system gamma', 'hdr-hlg-system-gamma'),
          ('Periphery focus', 'periphery-focus'),
          ('Volume up / down', 'volume-up-down'),
        ])
          (name, first, 'All', '/pgrid/all/panel/$address'),
        ('Auto setup', 'Second', 'More', '/pgrid/all/panel/auto-setup'),
      ],
    );
    expect(lines[0].values, isEmpty);
    expect(lines[0].note, 'None');
    expect(lines[1].values, ['on', 'off']);
    expect(lines[1].note, isNull);
    // All options, also those the item has no button for.
    expect(lines[2].values, [for (var i = 1; i <= 10; i++) 'memory-$i']);
    expect(lines[4].note, 'Number, 0 to 63, only as the argument');
    expect(lines[5].note, 'Number, -16 to 16, only as the argument');
    expect(lines[6].note, 'Number, 1.00 to 1.62, only as the argument');
    expect(lines[7].values, ['up', 'down']);
    expect(lines[7].note, isNull);
  });

  test('every Library command is listed, a raw one is not', () {
    final panel = oscPanel();
    final html = page(panel);
    for (final line in panelOscLines(panel)) {
      expect(html, contains('<td><code>${line.address}</code></td>'));
    }
    expect(html, contains('<code>on</code> <code>off</code></td></tr>'));
    expect(html, isNot(contains('House look')));
    expect(html, isNot(contains('/pgrid/all/custom/house-look')));
  });

  test('an entry this version does not know is not listed', () {
    final newer = CommandPanel.fromJson({
      'version': 1,
      'page': 'p-1',
      'pages': [
        {
          'id': 'p-1',
          'name': 'Panel',
          'cards': [
            {
              'id': 'c-1',
              'title': 'New',
              'items': [
                {'id': 'i-1', 'entry': 'from-the-future', 'osc': 'future'},
              ],
            },
          ],
        },
      ],
    }, source: 'test');
    expect(panelOscLines(newer), isEmpty);
  });

  test('what the user typed is escaped', () {
    var panel = addPage(CommandPanel.empty(), '<i>Page</i>', id: 'p-9');
    panel = addCard(panel, 'p-9', '<u>Card</u>', id: 'c-1');
    panel = addEntryItem(
      panel,
      'c-1',
      libraryEntryById('contrast')!,
      label: '<script>alert("a & b")</script>',
    );
    final html = page(panel);
    for (final raw in ['<script>', '<i>Page', '<u>Card']) {
      expect(html, isNot(contains(raw)), reason: raw);
    }
    expect(html, contains('&lt;script&gt;alert("a &amp; b")&lt;/script&gt;'));
    expect(
      html,
      contains('Page &lt;i&gt;Page&lt;/i&gt;, card &lt;u&gt;Card&lt;/u&gt;'),
    );
  });

  test('with no Library command one line says how to add one', () {
    final onlyRaw = addRawItem(
      addCard(CommandPanel.empty(), 'p-1', 'Card', id: 'c-1'),
      'c-1',
      'Raw',
      'STS',
      rawId: 'r',
    )!;
    for (final panel in [CommandPanel.empty(), onlyRaw]) {
      final html = page(panel);
      expect(html, contains('No commands from the Command Library yet.'));
      expect(html, isNot(contains('<table class="panel-table">')));
    }
  });

  test('the panel section replaces the removed ones', () {
    final html = page(CommandPanel.empty());
    expect(html, contains('<a href="#panel">Panel Commands</a>'));
    expect(
      html.indexOf('<h2 id="panel">Panel Commands</h2>'),
      allOf(isPositive, lessThan(html.indexOf('<h2 id="custom">'))),
    );
    for (final gone in [
      'picturemode',
      'backcolor',
      'startuplogo',
      'projection',
      'quadpixel',
    ]) {
      expect(html, isNot(contains('id="$gone"')), reason: gone);
      expect(html, isNot(contains('href="#$gone"')), reason: gone);
    }
    // No row offers a removed address.
    expect(
      RegExp(
        '<td><code>(picture-mode|back-color|startup-logo|projection|'
        'shutter-fade-in|shutter-fade-out|quad-pixel)/',
      ).hasMatch(html),
      isFalse,
    );
    expect(
      html,
      contains(
        'Renaming the command does not change it. To copy or change it, open '
        "the command's menu in Edit mode.</p>",
      ),
    );
    expect(html, contains('<h3>Values</h3>'));
    expect(html, contains('<code>/pgrid/all/panel/picture-mode/cinema</code>'));
    expect(html, contains('except for <a href="#panel">Panel Commands</a>.'));
    // The note names what changed besides `panel/`.
    for (final renamed in [
      'projection-method/',
      'quad-pixel-drive/',
      '0-5-s',
    ]) {
      expect(html, contains('>$renamed</code>'), reason: renamed);
    }
    expect(html, contains('only the newest value waits'));
    expect(html, contains('<strong>Raw command</strong>'));
    expect(html, isNot(contains('tab of the control bar')));
  });
}
