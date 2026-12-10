import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../../core/services/device_setup_credentials.dart' as build;
import '../../domain/easynt_packets.dart';

part 'device_setup_account_provider.g.dart';

/// The device setup account this build carries, or null when it was built
/// without one (network setup of new projectors is then unavailable). A
/// provider rather than the global so widgets and tests decide per scope.
@Riverpod(keepAlive: true)
EasyntAccount? deviceSetupAccount(Ref ref) => build.deviceSetupAccount;
