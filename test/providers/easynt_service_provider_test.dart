import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/features/workspace/domain/easynt_device.dart';
import 'package:projector_grid/features/workspace/presentation/providers/easynt_service_provider.dart';

import '../helpers/easynt_fake_data.dart';
import '../helpers/fake_easynt_service.dart';
import '../helpers/test_config_dir.dart';

void main() {
  useTempConfigDir();

  test(
    'the provider can be overridden with a fake that has no socket',
    () async {
      final fake = FakeEasyntService(
        devices: [EasyntDevice.fromBytes(easyntFakeReply())!],
      );
      final container = ProviderContainer(
        overrides: [easyntServiceProvider.overrideWithValue(fake)],
      );
      addTearDown(container.dispose);

      final service = container.read(easyntServiceProvider);
      expect(service, same(fake));
      final found = await service
          .discover(interfaceAddress: '127.0.0.1')
          .toList();
      expect(found.single.mac, 'B8208E0000F2');
    },
  );
}
