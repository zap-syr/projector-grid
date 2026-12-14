import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/features/workspace/domain/confirmation_policy.dart';
import 'package:projector_grid/features/workspace/domain/lens_step_arming.dart';
import 'package:projector_grid/features/workspace/presentation/providers/app_settings_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/lens_step_arming_provider.dart';

import '../helpers/test_config_dir.dart';

void main() {
  useTempConfigDir();

  group('LensStepArming', () {
    test('the first step asks', () {
      expect(LensStepArming.none.needsAsk({'a'}), isTrue);
      expect(LensStepArming.none.needsAsk({'a', 'b'}), isTrue);
    });

    test('the same set does not ask again', () {
      final armed = LensStepArming.none.arm({'a', 'b'});
      expect(armed.needsAsk({'a', 'b'}), isFalse);
      expect(armed.needsAsk({'b', 'a'}), isFalse);
    });

    test('a changed set asks', () {
      final armed = LensStepArming.none.arm({'a', 'b'});
      expect(armed.needsAsk({'a'}), isTrue);
      expect(armed.needsAsk({'a', 'b', 'c'}), isTrue);
      expect(armed.needsAsk({'c', 'd'}), isTrue);
      // Only the newest answer counts: going back asks again.
      final moved = armed.arm({'c'});
      expect(moved.needsAsk({'a', 'b'}), isTrue);
    });

    test('cancel keeps asking', () {
      // A cancelled question arms nothing: the state is the one before it.
      const before = LensStepArming.none;
      expect(before.needsAsk({'a'}), isTrue);
      expect(before.needsAsk({'a'}), isTrue);
    });

    test('reselecting the same set does not ask', () {
      final armed = LensStepArming.none.arm({'a', 'b'});
      // Deselect, then select the same projectors again.
      expect(armed.needsAsk({}), isFalse);
      expect(armed.needsAsk({'b', 'a'}), isFalse);
    });

    test('the armed set is a copy: the selection changing in place does not '
        'change it', () {
      final selection = {'a'};
      final armed = LensStepArming.none.arm(selection);
      selection.add('b');
      expect(armed.needsAsk({'a'}), isFalse);
      expect(armed.needsAsk(selection), isTrue);
    });
  });

  group('lensStepArmingProvider', () {
    test('a policy change clears the armed set', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      container.listen(lensStepArmingProvider, (_, _) {});
      final settings = container.read(appSettingsProvider.notifier);
      container.read(lensStepArmingProvider.notifier).arm({'a'});
      expect(container.read(lensStepArmingProvider).needsAsk({'a'}), isFalse);

      settings.setConfirmations(
        container
            .read(appSettingsProvider)
            .confirmations
            .withDesktop(ConfirmGroup.lensSteps, ConfirmWhen.always),
      );
      expect(container.read(lensStepArmingProvider).needsAsk({'a'}), isTrue);
    });

    test('a change to another group leaves the armed set', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      container.listen(lensStepArmingProvider, (_, _) {});
      container.read(lensStepArmingProvider.notifier).arm({'a'});

      container
          .read(appSettingsProvider.notifier)
          .setConfirmations(
            container
                .read(appSettingsProvider)
                .confirmations
                .withDesktop(ConfirmGroup.power, ConfirmWhen.always),
          );
      expect(container.read(lensStepArmingProvider).needsAsk({'a'}), isFalse);
    });
  });
}
