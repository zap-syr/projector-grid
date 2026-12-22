import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/features/workspace/domain/lens_commands.dart';

void main() {
  test('Lens lock holds back every LNSI command', () {
    for (final code in [
      '0',
      '1',
      '2',
      '3',
      '4',
      '5',
      '6',
      '7',
      '8',
      '9',
      'A',
    ]) {
      expect(isLensMotionCommand('VXX:LNSI$code=+00001'), isTrue, reason: code);
      expect(
        isLensMotionCommand('vxx:lnsi${code.toLowerCase()}=+00001'),
        isTrue,
        reason: code,
      );
    }
    // Lens throw type: it is not known whether it moves the lens.
    for (final cmd in [
      'VXX:LNSI6=+00000',
      'VXX:LNSI6=+00001',
      'VXX:LNSI6=+00002',
      'vxx:lnsi6=+00002',
    ]) {
      expect(isLensMotionCommand(cmd), isTrue, reason: cmd);
      expect(isLensThrowType(cmd), isTrue, reason: cmd);
    }
    for (final cmd in [kLensHomeCommand, 'VXX:LNEI1=+00001']) {
      expect(isLensThrowType(cmd), isFalse, reason: cmd);
    }
  });

  test('every lens motor command is a lens motion, lens type is not', () {
    for (final cmd in [
      lensStepCommand(LensAxis.shiftH, plus: true, speed: LensSpeed.fast),
      lensStepCommand(LensAxis.shiftV, plus: false, speed: LensSpeed.slow),
      lensStepCommand(LensAxis.focus, plus: true, speed: LensSpeed.normal),
      lensStepCommand(LensAxis.zoom, plus: false, speed: LensSpeed.normal),
      kLensHomeCommand,
      'VXX:LNSI0=+00001',
      'VXX:LNSI7=+00120',
      'VXX:LNSSD=+00000 +00000 +01000 +00500',
      'VXX:LNMI1=+00002',
      'VXX:LFEI1=+00001',
      'VXX:LFEI1=+00002',
      'LPN',
      'LPF',
      'lpn',
      'vxx:lnsi3=+00000',
    ]) {
      expect(isLensMotionCommand(cmd), isTrue, reason: cmd);
    }
    for (final cmd in [
      'VXX:LNEI1=+00001',
      'VXX:LNMI2=+00002',
      'VXX:LNMI3=+00002',
      'QVX:LNSSD',
      'OSH:1',
      'PON',
      'OTS:07',
      // The periphery focus steps are whole commands.
      'LPN:1',
      'LP',
      'AUU',
    ]) {
      expect(isLensMotionCommand(cmd), isFalse, reason: cmd);
    }
  });

  test('lensLockState: none, some or all of the selection', () {
    expect(lensLockState([]), LensLockState.none);
    expect(lensLockState([false, false]), LensLockState.none);
    expect(lensLockState([true, false]), LensLockState.some);
    expect(lensLockState([true, true]), LensLockState.all);
  });
}
