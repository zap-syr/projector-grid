import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/list_selection_controller.dart';

// D cannot be ticked (in the project, or unsupported).
const _order = ['A', 'B', 'C', 'D', 'E'];
const _tickable = {'A', 'B', 'C', 'E'};

void main() {
  late ListSelectionController c;

  setUp(() => c = ListSelectionController());
  tearDown(() => c.dispose());

  void tap(String id) =>
      c.tap(order: _order, tickable: _tickable, id: id, range: false);

  group('QA-123 rows found after a user change', () {
    test('untouched: every found row is ticked', () {
      c.addFound('A');
      c.addFound('B');
      expect(c.selected, {'A', 'B'});
    });

    test('a tap on a tickable row stops later rows from ticking', () {
      c.addFound('A');
      tap('A');
      c.addFound('B');
      expect(c.selected, isEmpty);
    });

    test('a Space press on a row counts too', () {
      c.tap(
        order: _order,
        tickable: _tickable,
        id: 'A',
        range: false,
        byKey: true,
      );
      c.addFound('B');
      expect(c.selected, {'A'});
    });

    test('the header checkbox stops later rows from ticking', () {
      c.addFound('A');
      c.toggleHeader(_tickable);
      c.addFound('B');
      expect(c.selected, isEmpty); // some were ticked, so the header clears
    });

    test('a quick-filter pick stops later rows from ticking', () {
      c.addFound('A');
      c.pick({'A'});
      c.addFound('B');
      expect(c.selected, {'A'});
    });

    test('Select all by the shortcut stops later rows from ticking', () {
      c.selectAll({'A'});
      c.addFound('B');
      expect(c.selected, {'A'});
    });

    test('Clear selection stops later rows from ticking', () {
      c.addFound('A');
      c.clear();
      c.addFound('B');
      expect(c.selected, isEmpty);
    });

    test('a tap on a row that cannot be ticked is not a change', () {
      c.addFound('A');
      tap('D');
      c.addFound('B');
      expect(c.selected, {'A', 'B'});
    });

    test('a tap dropped by the pick lock is not a change', () {
      c.pick({'A'});
      c.reset(); // a rescan right after the menu pick, the lock still on
      tap('B'); // dropped: the menu closed under the pointer
      c.addFound('C');
      expect(c.selected, {'C'});
    });

    test('a second header click inside the lock is not a change', () {
      c.toggleHeader(_tickable);
      c.reset();
      c.toggleHeader(_tickable); // dropped by the header lock
      c.addFound('A');
      expect(c.selected, {'A'});
    });

    test('a second click on the same row inside the lock is not a change', () {
      tap('D'); // locks the row, changes nothing
      tap('D');
      c.addFound('A');
      expect(c.selected, {'A'});
    });

    test('reset lets found rows tick again', () {
      c.clear();
      c.addFound('A');
      expect(c.selected, isEmpty);
      c.reset();
      c.addFound('B');
      expect(c.selected, {'B'});
    });

    test('removeAll is not a user change', () {
      c.addFound('A');
      c.removeAll(['A']);
      c.addFound('B');
      expect(c.selected, {'B'});
    });
  });
}
