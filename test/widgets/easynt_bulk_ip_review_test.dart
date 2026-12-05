import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/easynt_device.dart';
import 'package:projector_grid/features/workspace/domain/projector_node.dart';
import 'package:projector_grid/features/workspace/presentation/providers/easynt_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/workspace_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/status_pill.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/custom_tooltip.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/network_setup/easynt_bulk_configure_dialog.dart';

import '../helpers/app_fonts.dart';
import '../helpers/easynt_fake_device.dart';
import '../helpers/fake_easynt_service.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/provider_harness.dart' show node;
import '../helpers/test_config_dir.dart';

const _iface = '192.168.0.50';
const _login = 'zq7login';
const _password = 'zq7secret';

String _mac(int i) => 'B8208E0000${i.toString().padLeft(2, '0')}';

EasyntDevice _unit(
  int i, {
  String ip = '192.168.0.8',
  String model = 'PT-FAKE1',
  String? name,
}) => easyntFakeDevice(
  mac: _mac(i),
  model: model,
  name: name ?? 'FAKE$i',
  serial: 'FAKESN00$i',
  ip: ip,
);

/// The units of board 3: six reset units on 192.168.0.8, then two that have
/// addresses of their own.
List<EasyntDevice> _board() => [
  for (var i = 1; i <= 4; i++) _unit(i, model: 'PT-RQ25KE'),
  for (var i = 5; i <= 6; i++) _unit(i, model: 'PT-RZ34K'),
  _unit(7, model: 'PT-MZ20K', ip: '192.168.0.107'),
  _unit(8, model: 'PT-MZ20K', ip: '192.168.0.32'),
];

Future<void> _open(
  WidgetTester tester,
  List<EasyntDevice> devices, {
  List<EasyntDevice>? found,
  List<ProjectorNode> cards = const [],
  ThemeData? theme,
  Size window = const Size(1280, 720),
}) async {
  tester.view.physicalSize = window;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(const SizedBox());
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        easyntServiceProvider.overrideWithValue(FakeEasyntService()),
        protocolServiceProvider.overrideWithValue(FakeProtocolService()),
      ],
      child: MaterialApp(
        theme: theme ?? AppTheme.darkTheme,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => EasyntBulkConfigureDialog.run(
                context,
                devices: devices,
                interfaceAddress: _iface,
                foundUnits: found ?? devices,
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
  if (cards.isNotEmpty) {
    ProviderScope.containerOf(tester.element(find.byType(Scaffold)))
        .read(workspaceProvider.notifier)
        .setNodes(cards);
  }
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

Finder _key(String k) => find.byKey(ValueKey(k));
Finder get _dialog => _key('easynt-bulk-dialog');
Finder get _submit => _key('bulk-submit');
Finder _row(int i) => _key('bulk-review-row-${_mac(i)}');
Finder _cell(String col, int i) => _key('bulk-review-cell-$col-${_mac(i)}');
Finder _inRow(int i, Finder what) =>
    find.descendant(of: _row(i), matching: what);

bool _canSubmit(WidgetTester tester) =>
    tester.widget<FilledButton>(_submit).onPressed != null;

Future<void> _type(WidgetTester tester, String key, String text) async {
  await tester.enterText(_key(key), text);
  await tester.pump();
}

/// The form of a run: the account, the addresses from [start], and Review.
Future<void> _goReview(
  WidgetTester tester, {
  String start = '192.168.0.101',
  String gateway = '',
  String pattern = '',
  String mask = '',
}) async {
  await _type(tester, 'configure-login', _login);
  await _type(tester, 'configure-password', _password);
  if (pattern.isNotEmpty) await _type(tester, 'bulk-pattern', pattern);
  await tester.tap(_key('bulk-network-switch'));
  await tester.pumpAndSettle();
  await _type(tester, 'bulk-net-ip', start);
  if (mask.isNotEmpty) await _type(tester, 'bulk-net-mask', mask);
  if (gateway.isNotEmpty) await _type(tester, 'bulk-net-gateway', gateway);
  await tester.tap(_key('bulk-review'));
  await tester.pumpAndSettle();
  await tester.pump(const Duration(seconds: 1));
}

Color? _textColor(WidgetTester tester, Finder f) =>
    tester.widget<Text>(f).style?.color;

void main() {
  useTempConfigDir();

  setUpAll(loadAppFonts);

  /// The run of board 3: a found PT-RZ34K that is not selected has .105, and a
  /// project card has .108.
  final foreign = _unit(30, model: 'PT-RZ34K', ip: '192.168.0.105');
  List<ProjectorNode> cards() => [node('c1', ip: '192.168.0.108')];

  Future<void> openBoard(WidgetTester tester, {Size? window}) async {
    final devices = _board();
    await _open(
      tester,
      devices,
      found: [...devices, foreign],
      cards: cards(),
      window: window ?? const Size(1280, 720),
    );
    await _goReview(tester);
  }

  group('Review: the IP column', () {
    testWidgets('a unit that moves shows current, an arrow and the new '
        'address', (tester) async {
      await openBoard(tester);
      await tester.tap(_key('bulk-problems-switch'));
      await tester.pumpAndSettle();
      expect(find.text('IP address'), findsOneWidget);
      expect(_inRow(1, find.text('192.168.0.8')), findsOneWidget);
      expect(_inRow(1, find.text('192.168.0.101')), findsOneWidget);
      // The arrow of the name cell, the same icon.
      expect(_inRow(1, find.byIcon(Icons.arrow_forward)), findsOneWidget);
      expect(_inRow(8, find.text('192.168.0.32')), findsOneWidget);
      expect(_inRow(8, find.text('192.168.0.108')), findsOneWidget);
    });

    testWidgets('A: a new address equal to the current one is shown alone, '
        'with no arrow and no marker', (tester) async {
      await openBoard(tester);
      await tester.tap(_key('bulk-problems-switch'));
      await tester.pumpAndSettle();
      // Unit 7 is on .107 and the range hands it .107.
      expect(_inRow(7, find.text('192.168.0.107')), findsOneWidget);
      expect(_inRow(7, find.byIcon(Icons.arrow_forward)), findsNothing);
      expect(_key('bulk-review-marker-${_mac(7)}'), findsNothing);
      // Its own project card (if it had one) would be no conflict either.
    });

    testWidgets('the addresses go to the rows in the table\'s order', (
      tester,
    ) async {
      await openBoard(tester);
      await tester.tap(_key('bulk-problems-switch'));
      await tester.pumpAndSettle();
      for (var i = 1; i <= 8; i++) {
        expect(
          _inRow(i, find.text('192.168.0.${100 + i}')),
          findsOneWidget,
          reason: 'row $i',
        );
      }
    });

    testWidgets('a found unit that is not selected blocks: red, with the '
        'reason', (tester) async {
      await openBoard(tester);
      final cs = Theme.of(tester.element(_dialog)).colorScheme;
      // Row 5 is the one that would get .105.
      final marker = _key('bulk-review-marker-${_mac(5)}');
      expect(marker, findsOneWidget);
      expect(tester.widget<Icon>(marker).icon, Icons.error_outline);
      expect(tester.widget<Icon>(marker).color, cs.error);
      final tooltip = tester.widget<CustomTooltip>(
        find.ancestor(of: marker, matching: find.byType(CustomTooltip)),
      );
      expect(tooltip.message, 'Also used by PT-RZ34K (192.168.0.105)');
      // The new address is red too, and the row is tinted.
      expect(
        _textColor(tester, _inRow(5, find.text('192.168.0.105'))),
        cs.error,
      );
      final decoration =
          tester.widget<Container>(_row(5)).decoration! as BoxDecoration;
      expect(decoration.color, cs.error.withValues(alpha: 0.06));
      expect(_canSubmit(tester), isFalse);
    });

    testWidgets('a project card that has the address only warns, in amber, '
        'and Configure stays on', (tester) async {
      final devices = _board();
      await _open(tester, devices, cards: cards());
      await _goReview(tester);
      final warning = AppStatusColors.of(tester.element(_dialog)).warning;
      final marker = _key('bulk-review-marker-${_mac(8)}');
      expect(tester.widget<Icon>(marker).icon, Icons.warning_amber_rounded);
      expect(tester.widget<Icon>(marker).color, warning);
      final tooltip = tester.widget<CustomTooltip>(
        find.ancestor(of: marker, matching: find.byType(CustomTooltip)),
      );
      expect(tooltip.message, 'Used by a projector in this project');
      expect(
        _textColor(tester, _inRow(8, find.text('192.168.0.108'))),
        warning,
      );
      expect(_canSubmit(tester), isTrue);
    });

    testWidgets('G: a selected unit\'s current address is no conflict', (
      tester,
    ) async {
      // Unit 2 is at .102 and has a card; unit 1 is handed .101 and unit 2
      // keeps .102; unit 3 is handed .103, which unit 4 holds and leaves.
      final devices = [
        _unit(1),
        _unit(2, ip: '192.168.0.102'),
        _unit(3),
        _unit(4, ip: '192.168.0.103'),
      ];
      await _open(
        tester,
        devices,
        cards: [
          node('c', ip: '192.168.0.102'),
          node('d', ip: '192.168.0.103'),
        ],
      );
      await _goReview(tester);
      for (var i = 1; i <= 4; i++) {
        expect(
          _key('bulk-review-marker-${_mac(i)}'),
          findsNothing,
          reason: 'row $i',
        );
      }
      expect(_canSubmit(tester), isTrue);
    });
  });

  group('Review: the bar', () {
    testWidgets('one pill for the rows that block, one for those that warn', (
      tester,
    ) async {
      await openBoard(tester);
      final cs = Theme.of(tester.element(_dialog)).colorScheme;
      final warning = AppStatusColors.of(tester.element(_dialog)).warning;
      final errors = tester.widget<StatusPill>(_key('bulk-review-errors'));
      expect(errors.label, '1 error');
      expect(errors.color, cs.error);
      final warnings = tester.widget<StatusPill>(_key('bulk-review-warnings'));
      expect(warnings.label, '1 warning');
      expect(warnings.color, warning);
    });

    testWidgets('J: Show only problems starts on when a row blocks, with the '
        'pills counting every row', (tester) async {
      await openBoard(tester);
      expect(tester.widget<Switch>(_key('bulk-problems-switch')).value, isTrue);
      // The refused row and the warned one, of eight.
      expect(_row(5), findsOneWidget);
      expect(_row(8), findsOneWidget);
      expect(_row(1), findsNothing);
      expect(find.text('all not set up, showing 2'), findsOneWidget);
      expect(find.text('8 projectors'), findsOneWidget);
      expect(find.text('1 error'), findsOneWidget);

      await tester.tap(_key('bulk-problems-switch'));
      await tester.pumpAndSettle();
      expect(_row(1), findsOneWidget);
      expect(find.text('all not set up'), findsOneWidget);
    });

    testWidgets('J: with warnings only the switch is off and works', (
      tester,
    ) async {
      final devices = _board();
      await _open(tester, devices, cards: cards());
      await _goReview(tester);
      final sw = tester.widget<Switch>(_key('bulk-problems-switch'));
      expect(sw.value, isFalse);
      expect(sw.onChanged, isNotNull);
      expect(_row(1), findsOneWidget);
      expect(find.text('1 warning'), findsOneWidget);
      expect(find.text('1 error'), findsNothing);

      await tester.tap(_key('bulk-problems-switch'));
      await tester.pumpAndSettle();
      expect(_row(8), findsOneWidget);
      expect(_row(1), findsNothing);
    });

    testWidgets('J: with no problem the switch is off and disabled', (
      tester,
    ) async {
      await _open(tester, [_unit(1), _unit(2)]);
      await _goReview(tester);
      final sw = tester.widget<Switch>(_key('bulk-problems-switch'));
      expect(sw.value, isFalse);
      expect(sw.onChanged, isNull);
      expect(_key('bulk-review-errors'), findsNothing);
      expect(_key('bulk-review-warnings'), findsNothing);
      expect(_canSubmit(tester), isTrue);
    });

    testWidgets('Configure N is off while a row blocks, and Back keeps what '
        'was typed', (tester) async {
      await openBoard(tester);
      expect(_canSubmit(tester), isFalse);
      await tester.tap(_key('bulk-back'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(_key('bulk-net-ip')).controller!.text,
        '192.168.0.101',
      );
      // Moving the start past the found unit clears the block.
      await _type(tester, 'bulk-net-ip', '192.168.0.151');
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(_key('bulk-review'));
      await tester.pumpAndSettle();
      expect(_canSubmit(tester), isTrue);
    });
  });

  group('K: an invalid name is red, like every row that blocks', () {
    testWidgets('the name, the marker and the row turn red, the pill says '
        'error', (tester) async {
      await _open(tester, [_unit(1), _unit(2), _unit(3)]);
      await _goReview(tester, pattern: 'pj{n}');
      final cs = Theme.of(tester.element(_dialog)).colorScheme;
      await tester.tap(_key('bulk-problems-switch'));
      await tester.pumpAndSettle();
      expect(_textColor(tester, _inRow(1, find.text('pj1'))), cs.error);
      expect(
        tester.widget<Icon>(_key('bulk-review-marker-${_mac(1)}')).icon,
        Icons.error_outline,
      );
      expect(find.text('3 errors'), findsOneWidget);
      expect(_canSubmit(tester), isFalse);
    });

    testWidgets('a row with a refused name and a taken address says both', (
      tester,
    ) async {
      final devices = [_unit(1), _unit(2)];
      await _open(
        tester,
        devices,
        found: [
          ...devices,
          _unit(30, model: 'PT-RZ34K', ip: '192.168.0.101'),
        ],
      );
      await _goReview(tester, pattern: 'pj{n}');
      final tooltip = tester.widget<CustomTooltip>(
        find.ancestor(
          of: _key('bulk-review-marker-${_mac(1)}'),
          matching: find.byType(CustomTooltip),
        ),
      );
      expect(tooltip.message, 'Use A-Z, 0-9, - and . only');
      expect(tooltip.detail, 'Also used by PT-RZ34K (192.168.0.101)');
      // Two rows block (both names), not three.
      expect(find.text('2 errors'), findsOneWidget);
    });
  });

  group('Review: layout', () {
    testWidgets('the columns keep their widths with the addresses on or off', (
      tester,
    ) async {
      Future<List<double>> widths(bool withIp) async {
        await _open(tester, [_unit(1), _unit(2)]);
        await _type(tester, 'configure-login', _login);
        await _type(tester, 'configure-password', _password);
        if (withIp) {
          await tester.tap(_key('bulk-network-switch'));
          await tester.pumpAndSettle();
          await _type(tester, 'bulk-net-ip', '192.168.0.101');
        }
        await tester.tap(_key('bulk-review'));
        await tester.pumpAndSettle();
        final w = [
          for (final c in ['mark', 'model', 'ip', 'name', 'mac'])
            tester.getSize(_cell(c, 1)).width,
        ];
        await tester.pumpWidget(const SizedBox());
        return w;
      }

      expect(await widths(true), await widths(false));
    });

    testWidgets('the dialog and its footer keep their rects between the '
        'form and the review', (tester) async {
      await _open(tester, _board());
      await _type(tester, 'configure-login', _login);
      await _type(tester, 'configure-password', _password);
      await tester.tap(_key('bulk-network-switch'));
      await tester.pumpAndSettle();
      await _type(tester, 'bulk-net-ip', '192.168.0.101');
      final footerOnForm = tester.getRect(_key('bulk-cancel')).top;
      final dialogOnForm = tester.getRect(_dialog).top;
      await tester.tap(_key('bulk-review'));
      await tester.pumpAndSettle();
      expect(tester.getRect(_key('bulk-back')).top, footerOnForm);
      expect(tester.getRect(_dialog).top, dialogOnForm);
    });

    testWidgets('both themes build the review with problems at both sizes', (
      tester,
    ) async {
      for (final theme in [AppTheme.darkTheme, AppTheme.lightTheme]) {
        for (final window in [const Size(1280, 720), const Size(800, 600)]) {
          final devices = _board();
          await _open(
            tester,
            devices,
            found: [...devices, foreign],
            cards: cards(),
            theme: theme,
            window: window,
          );
          await _goReview(tester);
          expect(tester.takeException(), isNull);
          await tester.tap(_key('bulk-problems-switch'));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox());
        }
      }
    });
  });

  group('L3: the IP column fits the worst case', () {
    /// Eight units on 192.168.100.200 and its neighbours, handed 3-digit
    /// addresses of the same kind: the widest `current -> new` pair there is.
    List<EasyntDevice> worst() => [
      for (var i = 1; i <= 8; i++)
        _unit(i, ip: '192.168.100.${200 + i}', model: 'PT-RQ25KE'),
    ];

    for (final window in [const Size(1280, 720), const Size(800, 600)]) {
      testWidgets('nothing is cut at ${window.width.toInt()} x '
          '${window.height.toInt()}', (tester) async {
        await _open(tester, worst(), window: window);
        await _goReview(tester, start: '192.168.100.101');
        final tooltips = find.descendant(
          of: _cell('ip', 1),
          matching: find.byType(CustomTooltip),
        );
        expect(tooltips, findsWidgets);
        for (final e in tooltips.evaluate()) {
          expect((e.widget as CustomTooltip).enabled, isFalse);
        }
        final cell = tester.getRect(_cell('ip', 1));
        final current = tester.getRect(
          find.descendant(
            of: _cell('ip', 1),
            matching: find.text('192.168.100.201'),
          ),
        );
        final next = tester.getRect(
          find.descendant(
            of: _cell('ip', 1),
            matching: find.text('192.168.100.101'),
          ),
        );
        // Both addresses are whole, inside the cell, the new one last.
        expect(current.left, greaterThanOrEqualTo(cell.left));
        expect(next.right, lessThanOrEqualTo(cell.right));
        expect(current.right, lessThan(next.left));
        // The Name column keeps the room for a name.
        expect(tester.getSize(_cell('name', 1)).width, greaterThan(100));
        // Measured with the app fonts: the pair is 270 px wide (two
        // 15-character addresses, the arrow and its gaps), and the column is
        // that and its padding, 16 px, or 12 px in the small dialog.
        expect(
          (next.right - current.left).roundToDouble(),
          270,
          reason: 'the widest pair of addresses',
        );
        expect(
          tester.getSize(_cell('ip', 1)).width,
          window.width > 800 ? 286 : 282,
        );
      });
    }

    testWidgets('a typical run leaves the IP column at its board width', (
      tester,
    ) async {
      await _open(tester, _board());
      await _goReview(tester);
      expect(tester.getSize(_cell('ip', 1)).width, 256);
    });

    testWidgets('a 16-character name next to the addresses is cut with a '
        'tooltip, the addresses are not', (tester) async {
      final devices = [
        for (var i = 1; i <= 3; i++)
          _unit(i, ip: '192.168.100.${200 + i}', name: 'StageLeftUpper$i'),
      ];
      await _open(tester, devices, window: const Size(800, 600));
      await _goReview(tester, start: '192.168.100.101', pattern: 'SCREEN{n}');
      final ip = find.descendant(
        of: _cell('ip', 1),
        matching: find.byType(CustomTooltip),
      );
      for (final e in ip.evaluate()) {
        expect((e.widget as CustomTooltip).enabled, isFalse);
      }
    });
  });

  group('E9 fix round 1: Review', () {
    List<EasyntDevice> renamed(int n) => [
      for (var i = 1; i <= n; i++)
        _unit(
          i,
          ip: '192.168.100.${200 + i}',
          model: 'PT-RQ25KE',
          name: 'StageLeftUpper$i',
        ),
    ];

    testWidgets('QA-115 a selected unit that keeps an address other found '
        'units share shows the amber in-use marker', (tester) async {
      // Six reset units on .8, three ticked: the first keeps .8 and the
      // other three found units still have it.
      final all = [for (var i = 1; i <= 6; i++) _unit(i)];
      await _open(tester, all.take(3).toList(), found: all);
      await _goReview(tester, start: '192.168.0.8');
      final warning = AppStatusColors.of(tester.element(_dialog)).warning;
      final marker = _key('bulk-review-marker-${_mac(1)}');
      expect(marker, findsOneWidget);
      expect(tester.widget<Icon>(marker).icon, Icons.warning_amber_rounded);
      expect(tester.widget<Icon>(marker).color, warning);
      final tooltip = tester.widget<CustomTooltip>(
        find.ancestor(of: marker, matching: find.byType(CustomTooltip)),
      );
      expect(tooltip.message, 'Also used by PT-FAKE1 (192.168.0.8) and 2 more');
      // No arrow: the unit keeps its address; it is not a block.
      expect(_inRow(1, find.byIcon(Icons.arrow_forward)), findsNothing);
      expect(_canSubmit(tester), isTrue);
      // The rows that move to free addresses have no marker.
      expect(_key('bulk-review-marker-${_mac(2)}'), findsNothing);
      expect(_key('bulk-review-marker-${_mac(3)}'), findsNothing);
    });

    testWidgets('QA-115 a kept address that no other found unit has shows no '
        'marker', (tester) async {
      await _open(tester, [_unit(1, ip: '192.168.0.101'), _unit(2)]);
      await _goReview(tester, start: '192.168.0.101');
      expect(_key('bulk-review-marker-${_mac(1)}'), findsNothing);
    });

    testWidgets('UI-R-116 the conflict tooltip is 340 wide like the table\'s '
        'others', (tester) async {
      final devices = _board();
      await _open(tester, devices, found: [...devices, foreign]);
      await _goReview(tester);
      final marker = _key('bulk-review-marker-${_mac(5)}');
      final tooltip = tester.widget<CustomTooltip>(
        find.ancestor(of: marker, matching: find.byType(CustomTooltip)),
      );
      expect(tooltip.maxWidth, 340);
    });

    testWidgets('UI-R-112 at 800 x 600 a rename and new addresses drop the '
        'MAC column: names and the old address are whole', (tester) async {
      await _open(tester, renamed(8), window: const Size(800, 600));
      await _goReview(tester, start: '192.168.100.101', pattern: 'PJ{n}');
      expect(find.text('MAC'), findsNothing);
      expect(_cell('mac', 1), findsNothing);
      final name = find.descendant(
        of: _cell('name', 1),
        matching: find.text('StageLeftUpper1'),
      );
      final current = find.descendant(
        of: _cell('ip', 1),
        matching: find.text('192.168.100.201'),
      );
      expect(
        tester.renderObject<RenderParagraph>(name).didExceedMaxLines,
        isFalse,
      );
      expect(
        tester.renderObject<RenderParagraph>(current).didExceedMaxLines,
        isFalse,
      );
      debugPrint(
        'UI-R-112 review at 800 x 600 (rename + new IPs, no MAC): current '
        'name ${tester.getSize(name).width} px, current address '
        '${tester.getSize(current).width} px, Name column '
        '${tester.getSize(_cell('name', 1)).width} px, IP column '
        '${tester.getSize(_cell('ip', 1)).width} px',
      );
      expect(tester.getSize(name).width, greaterThanOrEqualTo(100));
      expect(tester.getSize(current).width, greaterThanOrEqualTo(120));
      // Nothing of the name or the address is cut, so neither has a tooltip.
      for (final column in ['name', 'ip']) {
        for (final tip
            in find
                .descendant(
                  of: _cell(column, 1),
                  matching: find.byType(CustomTooltip),
                )
                .evaluate()) {
          expect((tip.widget as CustomTooltip).enabled, isFalse);
        }
      }
    });

    testWidgets('UI-R-112 the MAC is in the model\'s tooltip when the column '
        'is gone', (tester) async {
      await _open(tester, renamed(3), window: const Size(800, 600));
      await _goReview(tester, start: '192.168.100.101', pattern: 'PJ{n}');
      final tip = tester.widget<CustomTooltip>(
        find.descendant(
          of: _cell('model', 1),
          matching: find.byType(CustomTooltip),
        ),
      );
      expect(tip.enabled, isTrue);
      expect(tip.detail, 'B8:20:8E:00:00:01');
    });

    testWidgets('UI-R-112 the MAC column stays at 1280 x 720, without a '
        'rename, and without new addresses', (tester) async {
      await _open(tester, renamed(3));
      await _goReview(tester, start: '192.168.100.101', pattern: 'PJ{n}');
      expect(find.text('MAC'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await _open(tester, renamed(3), window: const Size(800, 600));
      await _goReview(tester, start: '192.168.100.101');
      expect(find.text('MAC'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await _open(tester, renamed(3), window: const Size(800, 600));
      await _type(tester, 'configure-login', _login);
      await _type(tester, 'configure-password', _password);
      await _type(tester, 'bulk-pattern', 'PJ{n}');
      await tester.tap(_key('bulk-review'));
      await tester.pumpAndSettle();
      expect(find.text('MAC'), findsOneWidget);
    });
  });
}
