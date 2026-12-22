import 'package:material_ui/material_ui.dart';

import 'control_bar_scroll.dart';
import 'input_card.dart';
import 'lens_card.dart';
import 'power_card.dart';
import 'test_pattern_card.dart';

class GeneralTab extends StatelessWidget {
  const GeneralTab({super.key});

  static const _cards = <Widget>[
    PowerCard(),
    InputCard(),
    LensCard(),
    TestPatternCard(),
  ];

  @override
  Widget build(BuildContext context) {
    // The bar walks its focus in attach order, and a dropdown (built under a
    // LayoutBuilder), the Lens setup fold and a favourite slot that can be
    // picked again attach their stops late: they would come after the card's
    // other controls, or after the last card. A group of its own for each card
    // keeps the order the eye reads: card by card, the controls of a card in
    // reading order.
    return ControlBarScroll(
      children: [for (final card in _cards) FocusTraversalGroup(child: card)],
    );
  }
}
