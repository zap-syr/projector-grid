import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/scroll_fade.dart';

void main() {
  test('UI-R-122 a fade is at most a sixth of a short viewport', () {
    // Discover at 800 x 600: a 77 px list keeps its middle rows clear.
    expect(ScrollFade.fadeFraction(24, 77) * 77, closeTo(77 / 6, 1e-9));
    expect(ScrollFade.fadeFraction(24, 77) * 2, lessThan(0.5));
  });

  test('UI-R-122 no change at normal heights', () {
    expect(ScrollFade.fadeFraction(24, 600), closeTo(0.04, 1e-9));
    expect(ScrollFade.fadeFraction(24, 144), closeTo(1 / 6, 1e-9));
    expect(ScrollFade.fadeFraction(24, 0), 1 / 6);
  });
}
