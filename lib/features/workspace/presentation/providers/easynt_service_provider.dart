import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../../core/services/easynt_service.dart';
import 'device_setup_account_provider.dart';

part 'easynt_service_provider.g.dart';

/// The network-setup UDP client. A provider rather than a field so tests can
/// override it with a fake that never opens a socket.
@Riverpod(keepAlive: true)
EasyntService easyntService(Ref ref) =>
    EasyntService(setupAccount: ref.watch(deviceSetupAccountProvider));
