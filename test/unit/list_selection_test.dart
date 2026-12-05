import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/features/workspace/domain/list_selection.dart';

// Six rows on screen; D cannot be ticked (Unsupported, or in the project).
const _order = ['A', 'B', 'C', 'D', 'E', 'F'];
const _tickable = {'A', 'B', 'C', 'E', 'F'};

ListSelection _tap(
  ListSelection from,
  String id, {
  bool range = false,
  Set<String> tickable = _tickable,
}) => tapRow(
  order: _order,
  tickable: tickable,
  current: from,
  clicked: id,
  range: range,
);

ListSelection _with(Set<String> selected, String? anchor) =>
    (selected: selected, anchor: anchor);

void main() {
  group('a plain click', () {
    test('ticks an unticked row and makes it the anchor', () {
      final r = _tap(kNoSelection, 'B');
      expect(r.selected, {'B'});
      expect(r.anchor, 'B');
    });

    test('unticks a ticked row and still makes it the anchor', () {
      final r = _tap(_with({'B', 'C'}, 'C'), 'B');
      expect(r.selected, {'C'});
      expect(r.anchor, 'B');
    });

    test('on a row that cannot be ticked changes nothing', () {
      final start = _with({'A'}, 'A');
      expect(_tap(start, 'D'), start);
    });
  });

  group('a Shift click', () {
    test('ticks every tickable row from the anchor down to the click', () {
      final r = _tap(_with({'A'}, 'A'), 'C', range: true);
      expect(r.selected, {'A', 'B', 'C'});
    });

    test('works upward as well', () {
      final r = _tap(_with({'F'}, 'F'), 'B', range: true);
      expect(r.selected, {'B', 'C', 'E', 'F'});
    });

    test('skips rows that cannot be ticked inside the range', () {
      final r = _tap(_with({'C'}, 'C'), 'F', range: true);
      expect(r.selected, {'C', 'E', 'F'});
      expect(r.selected.contains('D'), isFalse);
    });

    test('unticks the range when the clicked row is ticked', () {
      final start = _with({'A', 'B', 'C', 'E', 'F'}, 'A');
      final r = _tap(start, 'C', range: true);
      expect(r.selected, {'E', 'F'});
    });

    test('leaves rows outside the range as they were', () {
      final start = _with({'A', 'F'}, 'B');
      final r = _tap(start, 'C', range: true);
      expect(r.selected, {'A', 'B', 'C', 'F'});
    });

    test('never moves the anchor', () {
      final r = _tap(_with({'A'}, 'A'), 'E', range: true);
      expect(r.anchor, 'A');
      final again = _tap(r, 'F', range: true);
      expect(again.selected, {'A', 'B', 'C', 'E', 'F'});
      expect(again.anchor, 'A');
    });

    test('the clicked row itself decides: ticked clicked row unticks even '
        'when the rows between are not', () {
      final start = _with({'C'}, 'A');
      final r = _tap(start, 'C', range: true);
      expect(r.selected, isEmpty);
    });

    test('with no anchor acts as a plain click and sets the anchor', () {
      final r = _tap(kNoSelection, 'C', range: true);
      expect(r.selected, {'C'});
      expect(r.anchor, 'C');
    });

    test('with an anchor that is no longer listed acts as a plain click', () {
      final r = _tap(_with({'X'}, 'X'), 'C', range: true);
      expect(r.selected, {'X', 'C'});
      expect(r.anchor, 'C');
    });

    test('on a row that cannot be ticked changes nothing', () {
      final start = _with({'A'}, 'A');
      expect(_tap(start, 'D', range: true), start);
    });
  });

  group('the header checkbox', () {
    SelectionLevel level(Set<String> selected) =>
        selectionLevel(tickable: _tickable, selected: selected);

    test('shows none, partial and all', () {
      expect(level({}), SelectionLevel.none);
      expect(level({'A'}), SelectionLevel.partial);
      expect(level({'A', 'B', 'C', 'E'}), SelectionLevel.partial);
    });

    test('shows all (not the dash) when every tickable row is ticked, '
        'though a row that cannot be ticked is not', () {
      expect(level({'A', 'B', 'C', 'E', 'F'}), SelectionLevel.all);
      expect(_tickable.contains('D'), isFalse);
    });

    test('shows none with no tickable row at all', () {
      expect(
        selectionLevel(tickable: {}, selected: {'A'}),
        SelectionLevel.none,
      );
    });

    test('a click with nothing ticked ticks every tickable row', () {
      final r = toggleHeader(tickable: _tickable, selected: {});
      expect(r.selected, _tickable);
    });

    test('a click on the dash clears', () {
      final r = toggleHeader(tickable: _tickable, selected: {'A', 'B'});
      expect(r.selected, isEmpty);
    });

    test('a click with all ticked clears', () {
      final r = toggleHeader(tickable: _tickable, selected: {..._tickable});
      expect(r.selected, isEmpty);
    });

    test('drops the anchor either way', () {
      expect(toggleHeader(tickable: _tickable, selected: {}).anchor, isNull);
      expect(toggleHeader(tickable: _tickable, selected: {'A'}).anchor, isNull);
    });
  });

  group('a quick filter', () {
    test('replaces the selection, it does not add to it', () {
      final r = applyFilter({'E', 'F'});
      expect(r.selected, {'E', 'F'});
    });

    test('drops the anchor', () {
      expect(applyFilter({'E'}).anchor, isNull);
    });

    test('hands back a copy, not the filter set itself', () {
      final matching = {'E'};
      final r = applyFilter(matching);
      r.selected.add('F');
      expect(matching, {'E'});
    });
  });

  group('currentFilter', () {
    final sets = {
      'all': {'A', 'B', 'C'},
      'one': {'A'},
      'two': {'A', 'B'},
    };

    test('is the entry whose set equals the selection', () {
      expect(currentFilter(sets, {'B', 'A'}), 'two');
    });

    test('is the first entry when two sets are the same', () {
      expect(
        currentFilter(
          {
            'x': {'A'},
            'y': {'A'},
          },
          {'A'},
        ),
        'x',
      );
    });

    test('is null when nothing is ticked, even for an empty set', () {
      expect(currentFilter({'none': <String>{}}, {}), isNull);
    });

    test('is null when no set equals the selection', () {
      expect(currentFilter(sets, {'C'}), isNull);
    });
  });
}
