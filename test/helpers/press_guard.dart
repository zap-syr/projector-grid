import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/network_setup/press_lock.dart';

/// Lets the time pass in which a question that just opened takes no click (it
/// may be the second half of a double click). Call before answering it.
Future<void> passPressGuard(WidgetTester tester) =>
    tester.pump(kDesktopDoubleClickInterval * 1.2);
