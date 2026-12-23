import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/control_bar/control_bar_parts.dart';

import '../helpers/app_fonts.dart';
import '../helpers/panel_values_harness.dart';
import '../helpers/test_config_dir.dart';

typedef _Sent = ({
  String label,
  String value,
  ui.SemanticsFlags flags,
  List<int> children,
});

/// The nodes the engine has, by id, as the last update of each left them.
final _sent = <int, _Sent>{};

/// Notes what goes to the engine: the tree in memory can hold nodes that are
/// never sent.
class _Recorder implements ui.SemanticsUpdateBuilder {
  _Recorder(this._real);

  final ui.SemanticsUpdateBuilder _real;

  @override
  ui.SemanticsUpdate build() => _real.build();

  @override
  dynamic noSuchMethod(Invocation call) {
    final args = call.namedArguments;
    if (call.memberName == #updateNode) {
      _sent[args[#id] as int] = (
        label: args[#label] as String,
        value: args[#value] as String,
        flags: args[#flags] as ui.SemanticsFlags,
        children: [...args[#childrenInTraversalOrder] as List<int>],
      );
      Function.apply(_real.updateNode, const [], args);
      return null;
    }
    if (call.memberName == #updateCustomAction) {
      Function.apply(_real.updateCustomAction, const [], args);
      return null;
    }
    return super.noSuchMethod(call);
  }
}

class _RecordingBinding extends AutomatedTestWidgetsFlutterBinding {
  @override
  ui.SemanticsUpdateBuilder createSemanticsUpdateBuilder() =>
      _Recorder(super.createSemanticsUpdateBuilder());
}

/// What a screen reader is given of the dropdowns of the control bar, walked
/// from the root in the order it reads.
void main() {
  _RecordingBinding();
  final configDir = useTempConfigDir();
  setUpAll(loadAppFonts);
  late PanelValuesHarness h;
  setUp(() {
    _sent.clear();
    h = PanelValuesHarness(configDir);
  });

  List<_Sent> read() {
    final nodes = <_Sent>[];
    final seen = <int>{};
    void walk(int id) {
      final node = _sent[id];
      if (node == null || !seen.add(id)) return;
      nodes.add(node);
      node.children.forEach(walk);
    }

    walk(0);
    return nodes;
  }

  /// The dropdowns among what is read: buttons that are fields too.
  List<_Sent> fields() => [
    for (final n in read())
      if (n.flags.isButton && n.flags.isTextField) n,
  ];

  for (final panel in [false, true]) {
    testWidgets('every option of an open list is read, '
        '${panel ? 'Panel' : 'General'} tab', (tester) async {
      final semantics = tester.ensureSemantics();
      await h.open(tester, openPanelTab: panel);
      if (!panel) {
        await h.tap(tester, find.byKey(const ValueKey('lens-setup-toggle')));
      }
      final rows = find.byType(DropdownSendRow<String>);
      expect(rows, findsNWidgets(panel ? 1 : 3));
      for (var i = 0; i < rows.evaluate().length; i++) {
        await tester.tapAt(
          tester.getRect(rows.at(i)).bottomLeft + const Offset(40, -16),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pumpAndSettle();
        final options = [
          for (final text in tester.widgetList<Text>(
            find.descendant(
              of: find.byType(MenuItemButton),
              matching: find.byType(Text),
            ),
          ))
            text.data!,
        ];
        expect(options, isNotEmpty, reason: 'row $i');
        final labels = [for (final n in read()) n.label];
        for (final option in options) {
          expect(labels, contains(option), reason: 'row $i');
        }
        await h.leave(tester);
      }
      semantics.dispose();
    });
  }

  testWidgets('a dropdown without a state of its own has its value alone', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await h.open(tester, openPanelTab: false);
    await h.tap(tester, find.byKey(const ValueKey('lens-setup-toggle')));
    expect(fields(), hasLength(3));
    for (final field in fields()) {
      expect(field.label, '', reason: field.value);
      expect(field.value, isNotEmpty);
      expect(field.flags.isImage, isFalse, reason: field.value);
    }
    semantics.dispose();
  });

  testWidgets('a panel dropdown has its state, closed and open', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await h.open(tester);
    void says(String label, String value) {
      // The page switcher is no dropdown of this kind.
      final field = fields().singleWhere((f) => f.label.contains('Picture'));
      expect(field.label, label);
      expect(field.value, value);
      final words = label.split('\n').last;
      expect(
        [
          for (final n in read())
            if (n.label.contains(words)) n.value,
        ],
        [value],
      );
    }

    says('Picture mode, current', 'Cinema');
    await h.tap(tester, find.byKey(const ValueKey('panel-choice-mode')));
    says('Picture mode, current', 'Cinema');
    await h.leave(tester);
    await h.pick(tester, 'mode', 'Standard');
    says('Picture mode, not sent, now Cinema', 'Standard');
    await h.select(tester, {'2'});
    await h.select(tester, {'1'});
    await h.read(tester);
    await h.changed(tester, {'QPM': 'ER401'});
    says('Select option\nPicture mode, not readable now', '');
    semantics.dispose();
  });
}
