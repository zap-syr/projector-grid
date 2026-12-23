import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/services/web_auth.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/web_clients.dart';
import 'package:projector_grid/features/workspace/presentation/providers/protocol_service_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/web_clients_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/web_server_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/preferences_dialog.dart';

import '../helpers/app_fonts.dart';
import '../helpers/fake_protocol_service.dart';
import '../helpers/focus_ring_probe.dart';
import '../helpers/test_config_dir.dart';
import '../helpers/workspace_button_ring.dart';

/// Web Access on, without a server: notes who is signed out.
class _RunningWeb extends WebServerNotifier {
  final signedOut = <String>[];

  @override
  bool build() => true;

  @override
  void signOut(String token) {
    signedOut.add(token);
    final clients = ref.read(webClientsProvider);
    ref.read(webClientsProvider.notifier).set([
      for (final c in clients)
        if (c.id != token) c,
    ]);
  }
}

WebClient _client(String id, String ip) => WebClient(
  id: id,
  ip: ip,
  role: WebRole.viewer,
  pages: 1,
  lastSeen: DateTime(2026),
);

void main() {
  useTempConfigDir();
  pinTraditionalHighlight();
  setUpAll(loadAppFonts);
  final windows = TargetPlatformVariant.only(TargetPlatform.windows);

  Future<ProviderContainer> pump(
    WidgetTester tester,
    List<WebClient> clients,
  ) async {
    tester.view.physicalSize = const Size(900, 700);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          protocolServiceProvider.overrideWithValue(FakeProtocolService()),
          webServerProvider.overrideWith(_RunningWeb.new),
        ],
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          home: const Scaffold(body: PreferencesDialog()),
        ),
      ),
    );
    final c = ProviderScope.containerOf(
      tester.element(find.byType(PreferencesDialog)),
    );
    c.read(webClientsProvider.notifier).set(clients);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Web Access').first);
    await tester.pumpAndSettle();
    return c;
  }

  List<String> signedOut(ProviderContainer c) =>
      (c.read(webServerProvider.notifier) as _RunningWeb).signedOut;

  /// The Sign out buttons in list order (two clients may share an address).
  Finder signOuts() => find.ancestor(
    of: find.byIcon(Icons.logout),
    matching: find.byType(IconButton),
  );

  final clients = [
    _client('a', '10.0.0.31'),
    _client('b', '10.0.0.32'),
    _client('c', '10.0.0.33'),
    _client('d', '10.0.0.34'),
  ];

  Future<ProviderContainer> focusSecond(
    WidgetTester tester,
    List<WebClient> clients,
  ) async {
    final c = await pump(tester, clients);
    expect(signOuts(), findsNWidgets(clients.length));
    expect(await tabOnto(tester, signOuts().at(1)), isTrue);
    return c;
  }

  testWidgets('the focus stays with its client when the one above leaves', (
    tester,
  ) async {
    final c = await focusSecond(tester, clients);
    c.read(webClientsProvider.notifier).set(clients.sublist(1));
    await tester.pumpAndSettle();
    expect(hasFocusInside(tester, signOuts().first), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(signedOut(c), ['b']);
  }, variant: windows);

  testWidgets('the focus stays with its client when the ones above and below '
      'leave at once', (tester) async {
    final c = await focusSecond(tester, clients);
    c.read(webClientsProvider.notifier).set([clients[1], clients[3]]);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(signedOut(c), ['b']);
  }, variant: windows);

  testWidgets('the focus stays with its client when the list is sorted anew', (
    tester,
  ) async {
    final c = await focusSecond(tester, clients);
    c.read(webClientsProvider.notifier).set([
      clients[2],
      clients[0],
      clients[3],
      clients[1],
    ]);
    await tester.pumpAndSettle();
    expect(hasFocusInside(tester, signOuts().at(3)), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(signedOut(c), ['b']);
  }, variant: windows);

  testWidgets('two clients behind one address stay apart', (tester) async {
    final same = [
      _client('a', '10.0.0.31'),
      _client('b', '10.0.0.31'),
      _client('c', '10.0.0.31'),
    ];
    final c = await focusSecond(tester, same);
    c.read(webClientsProvider.notifier).set(same.sublist(1));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(signedOut(c), ['b']);
  }, variant: windows);
}
