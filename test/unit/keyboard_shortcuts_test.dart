import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/features/workspace/domain/keyboard_shortcuts.dart';

void main() {
  final sections = shortcutSections(macOS: false);

  List<String> descriptions(String query) => [
    for (final s in filterShortcuts(sections, query))
      for (final h in s.hits) h.entry.description,
  ];

  test('the list has 41 shortcuts in 8 sections', () {
    // In the order the dialog pairs them, left and right.
    expect(sections.map((s) => s.title), [
      'Project and edit', 'Selection', //
      'Canvas navigation', 'Alignment',
      'View', 'Edge Blending',
      'Projector control', 'Lens shift',
    ]);
    expect(sections.map((s) => s.id), ShortcutSectionId.values);
    expect(shortcutCount(sections), 41);
  });

  test('Undo and Redo are in the joined section, after the project', () {
    for (final query in ['undo', 'redo']) {
      final hits = filterShortcuts(sections, query).single;
      expect(hits.section.title, 'Project and edit');
    }
    expect(sections.first.entries.map((e) => e.description), [
      'New project',
      'Open project',
      'Save project',
      'Save project as',
      'Refresh all projectors',
      'Exit the app',
      'Undo',
      'Redo',
    ]);
  });

  test('an empty query keeps every section', () {
    final hits = filterShortcuts(sections, '  ');
    expect(hits, hasLength(8));
    expect(hits.every((s) => s.hits.every((h) => h.highlights.isEmpty)), true);
  });

  test('matches descriptions, case-insensitive, with every occurrence', () {
    expect(descriptions('SHUTTER'), [
      'Open the shutter',
      'Close the shutter',
      'Toggle the shutter',
    ]);
    final hit = filterShortcuts(sections, 'sel')
        .expand((s) => s.hits)
        .firstWhere(
          (h) =>
              h.entry.description == 'Select a projector, deselect the others',
        );
    expect(hit.highlights, [(0, 3), (22, 25)]);
  });

  test('matches keys word by word', () {
    expect(descriptions('ctrl g'), [
      'Select the whole group of the selected projector',
    ]);
    expect(descriptions('Ctrl+G'), [
      'Select the whole group of the selected projector',
    ]);
    expect(descriptions('esc'), [
      'Exit Alignment mode',
      'Close the projector panel in Monitoring',
      'Clear the selection',
    ]);
    expect(descriptions('middle drag'), ['Pan the canvas']);
    expect(descriptions('cmd z'), ['Undo']);
  });

  test('sections without a match are left out', () {
    final hits = filterShortcuts(sections, 'zoom');
    expect(hits.map((s) => s.section.id), [ShortcutSectionId.canvasNavigation]);
    expect(filterShortcuts(sections, 'nothing like this'), isEmpty);
  });

  test('Redo follows the platform', () {
    List<String> redo(bool macOS) =>
        shortcutSections(macOS: macOS)
            .expand((s) => s.entries)
            .firstWhere((e) => e.description == 'Redo')
            .inputs
            .map((i) => i.label)
            .toList();
    expect(redo(false), ['Ctrl', 'Y']);
    expect(redo(true), ['Ctrl', 'Shift', 'Z']);
  });
}
