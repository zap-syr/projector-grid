import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/features/workspace/domain/confirmation_policy.dart';
import 'package:projector_grid/features/workspace/domain/selection_approval.dart';
import 'package:projector_grid/features/workspace/presentation/providers/app_settings_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/selection_approval_provider.dart';

import '../helpers/provider_harness.dart';
import '../helpers/test_config_dir.dart';

const _steps = ConfirmGroup.lensSteps;
const _panel = ConfirmGroup.customCommands;

void main() {
  useTempConfigDir();

  group('SelectionApproval', () {
    test('the first command asks', () {
      expect(SelectionApproval.none.needsAsk(_steps, {'a'}), isTrue);
      expect(SelectionApproval.none.needsAsk(_steps, {'a', 'b'}), isTrue);
    });

    test('the same set does not ask again', () {
      final approved = SelectionApproval.none.approve(_steps, {'a', 'b'});
      expect(approved.needsAsk(_steps, {'a', 'b'}), isFalse);
      expect(approved.needsAsk(_steps, {'b', 'a'}), isFalse);
    });

    test('a changed set asks', () {
      final approved = SelectionApproval.none.approve(_steps, {'a', 'b'});
      expect(approved.needsAsk(_steps, {'a'}), isTrue);
      expect(approved.needsAsk(_steps, {'a', 'b', 'c'}), isTrue);
      expect(approved.needsAsk(_steps, {'c', 'd'}), isTrue);
      // Only the newest answer counts: going back asks again.
      final moved = approved.approve(_steps, {'c'});
      expect(moved.needsAsk(_steps, {'a', 'b'}), isTrue);
    });

    test('cancel keeps asking', () {
      // A cancelled question approves nothing: the state is the one before it.
      const before = SelectionApproval.none;
      expect(before.needsAsk(_steps, {'a'}), isTrue);
      expect(before.needsAsk(_steps, {'a'}), isTrue);
    });

    test('reselecting the same set does not ask', () {
      final approved = SelectionApproval.none.approve(_steps, {'a', 'b'});
      // Deselect, then select the same projectors again.
      expect(approved.needsAsk(_steps, {}), isFalse);
      expect(approved.needsAsk(_steps, {'b', 'a'}), isFalse);
    });

    test('the approved set is a copy: the selection changing in place does '
        'not change it', () {
      final selection = {'a'};
      final approved = SelectionApproval.none.approve(_steps, selection);
      selection.add('b');
      expect(approved.needsAsk(_steps, {'a'}), isFalse);
      expect(approved.needsAsk(_steps, selection), isTrue);
    });

    test('a yes counts for its own group only', () {
      final steps = SelectionApproval.none.approve(_steps, {'a'});
      expect(steps.needsAsk(_panel, {'a'}), isTrue);
      final both = steps.approve(_panel, {'b'});
      expect(both.needsAsk(_panel, {'b'}), isFalse);
      expect(both.needsAsk(_steps, {'a'}), isFalse);
      final left = both.without(_panel);
      expect(left.needsAsk(_panel, {'b'}), isTrue);
      expect(left.needsAsk(_steps, {'a'}), isFalse);
    });

    test('the same id at another address is another projector', () {
      final one = node('1');
      expect(
        projectorKey(one),
        isNot(projectorKey(one.copyWith(ipAddress: '10.9.9.9'))),
      );
      expect(projectorKey(one), isNot(projectorKey(one.copyWith(port: 9))));
      expect(projectorKey(one), projectorKey(one.copyWith(name: 'X')));
    });
  });

  group('selectionApprovalProvider', () {
    ({
      bool Function(ConfirmGroup group) asks,
      void Function(ConfirmGroup group, ConfirmWhen when) choose,
    })
    start({required bool watched}) {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      if (watched) container.listen(selectionApprovalProvider, (_, _) {});
      final approval = container.read(selectionApprovalProvider.notifier);
      for (final group in [_steps, _panel]) {
        approval.approve(group, {'a'});
      }
      return (
        asks: (group) =>
            container.read(selectionApprovalProvider).needsAsk(group, {'a'}),
        choose: (group, when) => container
            .read(appSettingsProvider.notifier)
            .setConfirmations(
              container
                  .read(appSettingsProvider)
                  .confirmations
                  .withDesktop(group, when),
            ),
      );
    }

    // In the app nothing watches it: the send reads it when it needs it.
    for (final watched in [true, false]) {
      final how = watched ? 'watched' : 'only read';
      test('a new choice for a group ends its yes, $how', () {
        final (:asks, :choose) = start(watched: watched);
        expect((asks(_steps), asks(_panel)), (false, false));
        choose(_panel, ConfirmWhen.always);
        expect((asks(_steps), asks(_panel)), (false, true));
        choose(_steps, ConfirmWhen.always);
        expect((asks(_steps), asks(_panel)), (true, true));
      });

      test('a change to another group leaves both, $how', () {
        final (:asks, :choose) = start(watched: watched);
        choose(ConfirmGroup.power, ConfirmWhen.always);
        expect((asks(_steps), asks(_panel)), (false, false));
      });

      test('a choice that was changed and changed back ends it too, $how', () {
        final (:asks, :choose) = start(watched: watched);
        choose(_panel, ConfirmWhen.always);
        choose(_panel, ConfirmWhen.never);
        expect(asks(_panel), isTrue);
      });
    }
  });
}
