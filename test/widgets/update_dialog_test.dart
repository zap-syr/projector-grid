import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:projector_grid/core/services/external_links.dart';
import 'package:projector_grid/core/services/update_service.dart';
import 'package:projector_grid/core/theme/app_theme.dart';
import 'package:projector_grid/features/workspace/domain/update_check.dart';
import 'package:projector_grid/features/workspace/presentation/providers/app_settings_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/update_provider.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/app_icon.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/common/dialog_parts.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/dialog_title_bar.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/network_setup/press_lock.dart';
import 'package:projector_grid/features/workspace/presentation/widgets/update_dialog.dart';

import '../helpers/app_fonts.dart';
import '../helpers/test_config_dir.dart';
import '../helpers/update_fakes.dart';

/// The checking state has a spinner, so nothing here pumps until it settles.
/// The footer's buttons ignore presses for the double-click interval after
/// the dialog opens and after each state change: this waits it out.
Future<void> settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(
    kDesktopDoubleClickInterval + const Duration(milliseconds: 50),
  );
}

Future<void> openDialog(WidgetTester tester) async {
  await tester.tap(find.text('open'), kind: PointerDeviceKind.mouse);
  await settle(tester);
}

void main() {
  useTempConfigDir();
  setUpAll(loadAppFonts);

  final opened = <String>[];
  setUp(() {
    opened.clear();
    debugOpenInBrowserOverride = opened.add;
  });
  tearDown(() => debugOpenInBrowserOverride = null);

  /// Pumps a button that opens the dialog as the status bar entry does, with
  /// [notifier] as the update state. Returns the scope's container.
  Future<ProviderContainer> pumpHost(
    WidgetTester tester, {
    FakeUpdateNotifier? notifier,
    FakeUpdateService? service,
    List<Override> overrides = const [],
    ThemeData? theme,
    bool open = true,
  }) async {
    tester.view.physicalSize = const Size(800, 600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...updateBaseOverrides(service ?? FakeUpdateService()),
          if (notifier != null) updateProvider.overrideWith(() => notifier),
          ...overrides,
        ],
        child: MaterialApp(
          theme: theme ?? AppTheme.darkTheme,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showUpdateDialog(context),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    final c = ProviderScope.containerOf(tester.element(find.text('open')));
    if (open) await openDialog(tester);
    return c;
  }

  Finder footer() => find.byType(DialogFooter);

  /// The buttons the user sees in the footer, left to right: the invisible
  /// ones that hold a slot's width are not hit-testable.
  List<({String label, bool enabled, bool filled})> footerButtons(
    WidgetTester tester,
  ) {
    final found = find
        .descendant(
          of: footer(),
          matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
        )
        .hitTestable();
    final buttons = tester.widgetList<ButtonStyleButton>(found).toList()
      ..sort(
        (a, b) => tester
            .getTopLeft(find.byWidget(a))
            .dx
            .compareTo(tester.getTopLeft(find.byWidget(b)).dx),
      );
    return [
      for (final b in buttons)
        (
          label: ((b.child! as Text).data)!,
          enabled: b.onPressed != null,
          filled: b is FilledButton,
        ),
    ];
  }

  /// The visible button with [label]: the invisible ones that hold a slot's
  /// width are not hit-testable.
  Finder button(String label) => find
      .ancestor(
        of: find.descendant(of: footer(), matching: find.text(label)),
        matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
      )
      .hitTestable();

  Future<void> press(WidgetTester tester, String label) async {
    await tester.tap(button(label), kind: PointerDeviceKind.mouse);
    await settle(tester);
  }

  UpdateFailure downloadFailure() => const UpdateFailure(
    UpdateStage.download,
    UpdateFailureReason.checksumMismatch,
  );

  group('states', () {
    final table =
        <
          ({
            String name,
            UpdateState state,
            String headline,
            String line,
            List<String> buttons,
          })
        >[
          (
            name: 'checking',
            state: fakeUpdateState(UpdatePhase.checking),
            headline: 'Checking for updates',
            line: 'You have Projector Grid 2.1.0',
            buttons: ['Cancel'],
          ),
          (
            name: 'up to date',
            state: fakeUpdateState(UpdatePhase.upToDate),
            headline: 'Projector Grid is up to date',
            line: '2.1.0 is the latest version',
            buttons: ['Close'],
          ),
          (
            name: 'available',
            state: fakeUpdateState(UpdatePhase.available),
            headline: 'Projector Grid 2.2.0 is available',
            line: 'You have 2.1.0. Download size 24.6 MB.',
            buttons: ['Skip This Version', 'Later', 'Download and Install'],
          ),
          (
            name: 'downloading',
            state: fakeUpdateState(UpdatePhase.downloading),
            headline: 'Downloading 2.2.0',
            line: 'You can keep working, the app installs nothing yet',
            buttons: ['Cancel', 'Install and Restart'],
          ),
          (
            name: 'ready',
            state: fakeUpdateState(UpdatePhase.ready),
            headline: 'Ready to install 2.2.0',
            line: 'Downloaded and checked, 24.6 MB',
            buttons: ['Later', 'Install and Restart'],
          ),
          (
            name: 'check failed',
            state: fakeUpdateState(UpdatePhase.error),
            headline: 'Could not check for updates',
            line: 'No connection to github.com. Check the network.',
            buttons: ['Close', 'Open Release Page'],
          ),
        ];

    for (final row in table) {
      testWidgets('${row.name} says its headline, line and buttons', (
        tester,
      ) async {
        await pumpHost(tester, notifier: FakeUpdateNotifier(row.state));
        expect(find.text('Software Update'), findsOneWidget);
        expect(find.text(row.headline), findsOneWidget);
        expect(find.text(row.line), findsOneWidget);
        expect([for (final b in footerButtons(tester)) b.label], row.buttons);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('a failed download names the version and the reason', (
      tester,
    ) async {
      final base = fakeUpdateState(UpdatePhase.available);
      await pumpHost(
        tester,
        notifier: FakeUpdateNotifier(
          UpdateState(
            phase: UpdatePhase.error,
            currentVersion: base.currentVersion,
            offer: base.offer,
            failure: downloadFailure(),
          ),
        ),
      );
      expect(find.text('Could not download 2.2.0'), findsOneWidget);
      expect(
        find.text('The download did not match its checksum and was deleted.'),
        findsOneWidget,
      );
    });

    testWidgets('the error line is in the error colour', (tester) async {
      await pumpHost(
        tester,
        notifier: FakeUpdateNotifier(fakeUpdateState(UpdatePhase.error)),
      );
      final line = tester.widget<Text>(
        find.text('No connection to github.com. Check the network.'),
      );
      expect(line.style!.color, AppTheme.darkTheme.colorScheme.error);
    });

    for (final phase in [UpdatePhase.upToDate, UpdatePhase.error]) {
      testWidgets('the ${phase.name} tile is the 34 px card tile', (
        tester,
      ) async {
        await pumpHost(
          tester,
          notifier: FakeUpdateNotifier(fakeUpdateState(phase)),
        );
        expect(
          tester.getSize(find.byType(DialogIconTile)),
          const Size.square(34),
        );
      });
    }

    testWidgets('the app icon in the state line is flat', (tester) async {
      await pumpHost(
        tester,
        notifier: FakeUpdateNotifier(fakeUpdateState(UpdatePhase.available)),
      );
      final box = tester.widget<DecoratedBox>(
        find
            .descendant(
              of: find.byType(AppIcon),
              matching: find.byType(DecoratedBox),
            )
            .first,
      );
      expect((box.decoration as BoxDecoration).boxShadow, isNull);
      expect(tester.getSize(find.byType(AppIcon)), const Size(44, 44));
    });

    testWidgets('the idle state is shown as checking', (tester) async {
      await pumpHost(
        tester,
        notifier: FakeUpdateNotifier(fakeUpdateState(UpdatePhase.idle)),
      );
      expect(find.text('Checking for updates'), findsOneWidget);
      // The version comes from the platform while no check has read it.
      expect(find.text('You have Projector Grid 2.1.0'), findsOneWidget);
    });

    testWidgets('cards carry their content', (tester) async {
      final notifier = FakeUpdateNotifier(
        fakeUpdateState(UpdatePhase.checking),
      );
      await pumpHost(tester, notifier: notifier);
      expect(find.text('Asking GitHub for the latest release'), findsOneWidget);

      notifier.set(fakeUpdateState(UpdatePhase.upToDate));
      await settle(tester);
      expect(find.text('You have the latest version'), findsOneWidget);
      expect(find.text('Checked today at 14:32'), findsOneWidget);
      expect(find.text("What's new in 2.1.0"), findsOneWidget);

      notifier.set(fakeUpdateState(UpdatePhase.available));
      await settle(tester);
      expect(find.text("What's new in 2.2.0"), findsOneWidget);
      expect(find.text('Released 20 Jan 2027'), findsOneWidget);
      expect(find.text('Added'), findsOneWidget);
      expect(find.text('Check for Updates'), findsOneWidget);
      expect(find.text('Fixed'), findsOneWidget);

      notifier.set(fakeUpdateState(UpdatePhase.downloading));
      await settle(tester);
      expect(find.text('ProjectorGrid_Setup.exe'), findsOneWidget);
      expect(find.text('45%'), findsOneWidget);
      expect(find.text('11.2 MB of 24.6 MB'), findsOneWidget);
      expect(
        find.text(
          'Checked against its SHA-256 checksum when the download ends.',
        ),
        findsOneWidget,
      );
      final bar = tester.widget<LinearProgressIndicator>(
        find.byType(LinearProgressIndicator),
      );
      expect(bar.value, closeTo(11.2 / 24.6, 0.001));

      notifier.set(fakeUpdateState(UpdatePhase.error));
      await settle(tester);
      expect(find.text('Nothing has changed'), findsOneWidget);
      expect(
        find.text(
          'Projector Grid 2.1.0 keeps running. The release page on GitHub '
          'has the installers too.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('the release date is left out when the feed has none', (
      tester,
    ) async {
      final base = fakeUpdateState(UpdatePhase.available);
      final offer = base.offer!;
      final undated = ReleaseInfo(
        tag: offer.release.tag,
        name: offer.release.name,
        body: offer.release.body,
        htmlUrl: offer.release.htmlUrl,
        publishedAt: null,
        prerelease: false,
        draft: false,
        assets: offer.release.assets,
      );
      await pumpHost(
        tester,
        notifier: FakeUpdateNotifier(
          UpdateState(
            phase: UpdatePhase.available,
            currentVersion: base.currentVersion,
            offer: fakeOffer(release: undated),
          ),
        ),
      );
      expect(find.textContaining('Released'), findsNothing);
      expect(find.text("What's new in 2.2.0"), findsOneWidget);
    });

    testWidgets('the Windows permission row shows only on Windows', (
      tester,
    ) async {
      await pumpHost(
        tester,
        notifier: FakeUpdateNotifier(fakeUpdateState(UpdatePhase.ready)),
      );
      expect(find.text('Windows asks for permission'), findsOneWidget);
      expect(
        find.text('Accept the prompt, or nothing is installed'),
        findsOneWidget,
      );
      expect(find.text('Projectors keep running'), findsOneWidget);
      expect(find.text('Polling, OSC and Web Access stop'), findsOneWidget);
      expect(
        find.text('The app closes, installs and starts again'),
        findsOneWidget,
      );

      await tester.pumpWidget(const SizedBox());
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      await pumpHost(
        tester,
        notifier: FakeUpdateNotifier(fakeUpdateState(UpdatePhase.ready)),
      );
      expect(find.text('Windows asks for permission'), findsNothing);
      expect(find.text('Projectors keep running'), findsOneWidget);
    });
  });

  group('frame', () {
    /// Where the fixed parts are, to compare between states.
    List<Object> frame(WidgetTester tester) {
      Rect rect(Finder f) => tester.getRect(f);
      return [
        rect(find.byType(DialogTitleBar)),
        rect(find.byType(AppIcon)),
        rect(find.byType(DialogCard)),
        rect(footer()),
        rect(find.byKey(const ValueKey('update-slot-middle'))),
        rect(find.byKey(const ValueKey('update-slot-right'))),
      ];
    }

    for (final (name, theme) in [
      ('dark', AppTheme.darkTheme),
      ('light', AppTheme.lightTheme),
    ]) {
      testWidgets('no state moves the frame ($name)', (tester) async {
        final notifier = FakeUpdateNotifier(
          fakeUpdateState(UpdatePhase.checking),
        );
        await pumpHost(tester, notifier: notifier, theme: theme);
        final first = frame(tester);

        // The dialog is 560 x 480: the title bar's width, and from its top to
        // the footer's bottom.
        final title = first[0] as Rect;
        final foot = first[3] as Rect;
        expect(title.width, 560);
        expect(foot.bottom - title.top, 480);

        for (final state in [
          fakeUpdateState(UpdatePhase.upToDate),
          fakeUpdateState(UpdatePhase.available),
          fakeUpdateState(UpdatePhase.downloading),
          fakeUpdateState(UpdatePhase.ready),
          fakeUpdateState(UpdatePhase.installing),
          fakeUpdateState(UpdatePhase.error),
          UpdateState(
            phase: UpdatePhase.error,
            currentVersion: fakeAppVersion,
            offer: fakeOffer(),
            failure: downloadFailure(),
          ),
          installFailureState(UpdateFailureReason.installDeclined),
          installFailureState(UpdateFailureReason.notWritable),
        ]) {
          notifier.set(state);
          await settle(tester);
          expect(frame(tester), first, reason: '${state.phase.name} ($name)');
          expect(tester.takeException(), isNull);
        }
      });
    }

    testWidgets('the state line, card and slots keep the dialog\'s measures', (
      tester,
    ) async {
      await pumpHost(
        tester,
        notifier: FakeUpdateNotifier(fakeUpdateState(UpdatePhase.available)),
      );
      final title = tester.getRect(find.byType(DialogTitleBar));
      final icon = tester.getRect(find.byType(AppIcon));
      final card = tester.getRect(find.byType(DialogCard));
      expect(icon.size, const Size(44, 44));
      // 20 above the 48 px state line, 24 at the sides.
      expect(icon.left - title.left, 24);
      expect(card.left - title.left, 24);
      expect(title.right - card.right, 24);
      // The card starts 16 under the state line.
      expect(card.top - (title.bottom + 20 + 48), 16);
    });

    testWidgets('a disabled button keeps its width', (tester) async {
      final notifier = FakeUpdateNotifier(fakeUpdateState(UpdatePhase.ready));
      await pumpHost(tester, notifier: notifier);
      final enabled = tester.getRect(button('Install and Restart'));
      notifier.set(fakeUpdateState(UpdatePhase.downloading));
      await settle(tester);
      expect(tester.getRect(button('Install and Restart')), enabled);
    });

    testWidgets('installing keeps both footer buttons where ready has them', (
      tester,
    ) async {
      final notifier = FakeUpdateNotifier(fakeUpdateState(UpdatePhase.ready));
      await pumpHost(tester, notifier: notifier);
      final later = tester.getRect(button('Later'));
      final install = tester.getRect(button('Install and Restart'));
      final card = tester.getRect(find.byType(DialogCard));
      notifier.set(fakeUpdateState(UpdatePhase.installing));
      await settle(tester);
      expect(tester.getRect(button('Later')), later);
      expect(tester.getRect(button('Install and Restart')), install);
      expect(tester.getRect(find.byType(DialogCard)), card);
      expect(find.text('Windows asks for permission'), findsOneWidget);
    });

    testWidgets('Open Downloaded DMG fits the slot every state shares', (
      tester,
    ) async {
      final notifier = FakeUpdateNotifier(fakeUpdateState(UpdatePhase.ready));
      await pumpHost(tester, notifier: notifier);
      final slot = find.byKey(const ValueKey('update-slot-right'));
      final size = tester.getSize(slot);
      final install = tester.getRect(button('Install and Restart'));
      notifier.set(installFailureState(UpdateFailureReason.notWritable));
      await settle(tester);
      expect(tester.getSize(slot), size);
      // The same place and size as every other filled button of the slot.
      expect(tester.getRect(button('Open Downloaded DMG')), install);
    });
  });

  group('buttons', () {
    testWidgets('only one filled button is enabled in any state', (
      tester,
    ) async {
      final notifier = FakeUpdateNotifier(
        fakeUpdateState(UpdatePhase.checking),
      );
      await pumpHost(tester, notifier: notifier);
      const expected = {
        UpdatePhase.checking: 0,
        UpdatePhase.upToDate: 0,
        UpdatePhase.available: 1,
        UpdatePhase.downloading: 0,
        UpdatePhase.ready: 1,
        UpdatePhase.installing: 0,
        UpdatePhase.error: 1,
      };
      for (final MapEntry(key: phase, value: count) in expected.entries) {
        notifier.set(fakeUpdateState(phase));
        await settle(tester);
        final enabledFilled = footerButtons(tester)
            .where((b) => b.filled && b.enabled);
        expect(enabledFilled, hasLength(count), reason: phase.name);
      }
    });

    testWidgets('downloading shows Install and Restart disabled', (
      tester,
    ) async {
      await pumpHost(
        tester,
        notifier: FakeUpdateNotifier(fakeUpdateState(UpdatePhase.downloading)),
      );
      final install = footerButtons(tester)
          .singleWhere((b) => b.label == 'Install and Restart');
      expect(install.filled, isTrue);
      expect(install.enabled, isFalse);
    });

    testWidgets('installing disables Later and Install and Restart', (
      tester,
    ) async {
      await pumpHost(
        tester,
        notifier: FakeUpdateNotifier(fakeUpdateState(UpdatePhase.installing)),
      );
      final buttons = footerButtons(tester);
      expect(
        [for (final b in buttons) b.label],
        ['Later', 'Install and Restart'],
      );
      expect(buttons.every((b) => !b.enabled), isTrue);
    });

    testWidgets('Install and Restart asks the provider to install', (
      tester,
    ) async {
      final notifier = FakeUpdateNotifier(fakeUpdateState(UpdatePhase.ready));
      await pumpHost(tester, notifier: notifier);
      await press(tester, 'Install and Restart');
      expect(notifier.calls, ['requestInstall']);
    });

    testWidgets('a double click on Install and Restart installs once', (
      tester,
    ) async {
      final service = FakeUpdateService()..existing = '/updates/x.exe';
      final c = await pumpHost(tester, service: service);
      final phases = <UpdatePhase>[];
      c.listen(updateProvider.select((s) => s.phase), (_, p) => phases.add(p));
      await c.read(updateProvider.notifier).checkNow();
      await settle(tester);

      final at = tester.getCenter(button('Install and Restart'));
      await tester.tapAt(at, kind: PointerDeviceKind.mouse);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tapAt(at, kind: PointerDeviceKind.mouse);
      await settle(tester);
      expect(phases.where((p) => p == UpdatePhase.installing), hasLength(1));
      expect(c.read(updateProvider).phase, UpdatePhase.installing);
    });

    testWidgets('Open Downloaded DMG opens the file, not the release page', (
      tester,
    ) async {
      await pumpHost(
        tester,
        notifier: FakeUpdateNotifier(
          installFailureState(UpdateFailureReason.notWritable),
        ),
      );
      // The slot's hidden labels hold the width, only the visible one counts.
      expect(button('Open Release Page'), findsNothing);
      expect(find.text('Could not install 2.2.0'), findsOneWidget);
      expect(
        find.text('Projector Grid cannot replace itself in this folder.'),
        findsOneWidget,
      );
      // The reason fits the state line: it is not cut with an ellipsis.
      final line = tester.renderObject<RenderParagraph>(
        find.text('Projector Grid cannot replace itself in this folder.'),
      );
      expect(line.didExceedMaxLines, isFalse);
      await press(tester, 'Open Downloaded DMG');
      expect(opened, ['/updates/2.2.0/ProjectorGrid_Setup.exe']);
    });

    testWidgets('a declined install keeps Open Release Page and Close', (
      tester,
    ) async {
      await pumpHost(
        tester,
        notifier: FakeUpdateNotifier(
          installFailureState(UpdateFailureReason.installDeclined),
        ),
      );
      expect(
        [for (final b in footerButtons(tester)) b.label],
        ['Close', 'Open Release Page'],
      );
      expect(
        find.text('Windows did not allow the installer to run.'),
        findsOneWidget,
      );
    });

    testWidgets('Cancel while checking closes the dialog and nothing else', (
      tester,
    ) async {
      final notifier = FakeUpdateNotifier(
        fakeUpdateState(UpdatePhase.checking),
      );
      await pumpHost(tester, notifier: notifier);
      await press(tester, 'Cancel');
      expect(find.byType(UpdateDialog), findsNothing);
      expect(notifier.calls, ['dismiss']);
    });

    testWidgets('Close of the up to date state dismisses it', (tester) async {
      final notifier = FakeUpdateNotifier(
        fakeUpdateState(UpdatePhase.upToDate),
      );
      await pumpHost(tester, notifier: notifier);
      await press(tester, 'Close');
      expect(find.byType(UpdateDialog), findsNothing);
      expect(notifier.calls, ['dismiss']);
    });

    testWidgets('Later dismisses and closes', (tester) async {
      final notifier = FakeUpdateNotifier(
        fakeUpdateState(UpdatePhase.available),
      );
      await pumpHost(tester, notifier: notifier);
      await press(tester, 'Later');
      expect(find.byType(UpdateDialog), findsNothing);
      expect(notifier.calls, ['dismiss']);
    });

    testWidgets('Download and Install starts the download and stays', (
      tester,
    ) async {
      final notifier = FakeUpdateNotifier(
        fakeUpdateState(UpdatePhase.available),
      );
      await pumpHost(tester, notifier: notifier);
      await press(tester, 'Download and Install');
      expect(find.byType(UpdateDialog), findsOneWidget);
      expect(notifier.calls, ['download']);
    });

    testWidgets('Open Release Page opens the page and the dialog stays', (
      tester,
    ) async {
      // A check that failed before it read a release: the releases page.
      await pumpHost(
        tester,
        notifier: FakeUpdateNotifier(fakeUpdateState(UpdatePhase.error)),
      );
      await press(tester, 'Open Release Page');
      expect(opened, [updateReleasesPageUrl]);
      expect(find.byType(UpdateDialog), findsOneWidget);
    });

    testWidgets('Open Release Page opens the release that was read', (
      tester,
    ) async {
      final release = fakeRelease(tag: 'v2.3.0');
      await pumpHost(
        tester,
        notifier: FakeUpdateNotifier(
          UpdateState(
            phase: UpdatePhase.error,
            currentVersion: fakeAppVersion,
            release: release,
            failure: const UpdateFailure(
              UpdateStage.check,
              UpdateFailureReason.noAsset,
            ),
          ),
        ),
      );
      await press(tester, 'Open Release Page');
      expect(opened, ['https://example.test/releases/v2.3.0']);
    });

    testWidgets('Open Release Page after a failed download opens its release', (
      tester,
    ) async {
      final base = fakeUpdateState(UpdatePhase.available);
      await pumpHost(
        tester,
        notifier: FakeUpdateNotifier(
          UpdateState(
            phase: UpdatePhase.error,
            currentVersion: base.currentVersion,
            offer: base.offer,
            failure: downloadFailure(),
          ),
        ),
      );
      await press(tester, 'Open Release Page');
      expect(opened, ['https://example.test/releases/v2.2.0']);
    });

    testWidgets("What's new opens the running version's notes", (tester) async {
      await pumpHost(
        tester,
        notifier: FakeUpdateNotifier(fakeUpdateState(UpdatePhase.upToDate)),
      );
      await tester.tap(
        find.text("What's new in 2.1.0"),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      expect(opened, [
        'https://github.com/zap-syr/projector-grid/releases/tag/v2.1.0',
      ]);
    });
  });

  group('closing', () {
    /// The real notifier on a fake service whose download never ends.
    Future<({ProviderContainer c, UpdateCancelToken Function() token})>
    pumpReal(
      WidgetTester tester, {
      required FakeUpdateService service,
      bool open = true,
    }) async {
      UpdateCancelToken? token;
      service.onDownload = (asset, version, onProgress, cancel) {
        token = cancel;
        onProgress(11200000, 24600000);
        return Completer<String>().future;
      };
      final c = await pumpHost(tester, service: service, open: false);
      unawaited(c.read(updateProvider.notifier).checkNow());
      await settle(tester);
      expect(c.read(updateProvider).phase, UpdatePhase.available);
      if (open) await openDialog(tester);
      return (c: c, token: () => token!);
    }

    testWidgets('the cross during a download leaves it running', (
      tester,
    ) async {
      final r = await pumpReal(tester, service: FakeUpdateService());
      await press(tester, 'Download and Install');
      expect(find.text('Downloading 2.2.0'), findsOneWidget);

      await tester.tap(find.byTooltip('Close'), kind: PointerDeviceKind.mouse);
      await settle(tester);
      expect(find.byType(UpdateDialog), findsNothing);
      expect(r.c.read(updateProvider).phase, UpdatePhase.downloading);
      expect(r.token().isCancelled, isFalse);
    });

    testWidgets('Esc and the barrier close it the same way', (tester) async {
      final r = await pumpReal(tester, service: FakeUpdateService());
      await press(tester, 'Download and Install');

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(tester);
      expect(find.byType(UpdateDialog), findsNothing);
      expect(r.c.read(updateProvider).phase, UpdatePhase.downloading);

      await openDialog(tester);
      expect(find.text('Downloading 2.2.0'), findsOneWidget);
      await tester.tapAt(const Offset(4, 4), kind: PointerDeviceKind.mouse);
      await settle(tester);
      expect(find.byType(UpdateDialog), findsNothing);
      expect(r.c.read(updateProvider).phase, UpdatePhase.downloading);
      expect(r.token().isCancelled, isFalse);
    });

    testWidgets('Cancel while downloading goes back to available and stays', (
      tester,
    ) async {
      final r = await pumpReal(tester, service: FakeUpdateService());
      await press(tester, 'Download and Install');
      expect(r.c.read(updateProvider).phase, UpdatePhase.downloading);

      await press(tester, 'Cancel');
      expect(find.byType(UpdateDialog), findsOneWidget);
      expect(r.c.read(updateProvider).phase, UpdatePhase.available);
      expect(r.token().isCancelled, isTrue);
      expect(find.text('Projector Grid 2.2.0 is available'), findsOneWidget);
    });

    testWidgets('Skip This Version saves the version and closes', (
      tester,
    ) async {
      final r = await pumpReal(tester, service: FakeUpdateService());
      await press(tester, 'Skip This Version');
      expect(find.byType(UpdateDialog), findsNothing);
      expect(r.c.read(appSettingsProvider).skippedUpdateVersion, '2.2.0');
      expect(r.c.read(updateStatusEntryProvider), isNull);
    });

    testWidgets('the closing fade keeps what was shown', (tester) async {
      final r = await pumpReal(tester, service: FakeUpdateService());
      await tester.tap(button('Skip This Version'));
      // Mid fade: the provider is idle now, the dialog must not say
      // "Checking".
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(r.c.read(updateProvider).phase, UpdatePhase.idle);
      expect(find.text('Checking for updates'), findsNothing);
      expect(find.text('Projector Grid 2.2.0 is available'), findsOneWidget);
      await settle(tester);
    });

    testWidgets('the dialog follows the state without closing', (tester) async {
      final service = FakeUpdateService();
      final r = await pumpReal(tester, service: service, open: false);
      // Opened from the menu: the check is under way.
      final gate = Completer<ReleaseInfo>();
      service.onFetch = () => gate.future;
      unawaited(r.c.read(updateProvider.notifier).checkNow());
      await openDialog(tester);
      expect(find.text('Checking for updates'), findsOneWidget);

      gate.complete(fakeRelease(tag: 'v2.1.0'));
      await settle(tester);
      expect(find.text('Projector Grid is up to date'), findsOneWidget);
      expect(find.byType(UpdateDialog), findsOneWidget);
    });
  });

  group('entry points', () {
    testWidgets('checkForUpdatesAndShow starts a check and opens the dialog', (
      tester,
    ) async {
      final notifier = FakeUpdateNotifier(fakeUpdateState(UpdatePhase.idle));
      tester.view.physicalSize = const Size(800, 600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...updateBaseOverrides(FakeUpdateService()),
            updateProvider.overrideWith(() => notifier),
          ],
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: Scaffold(
              body: Consumer(
                builder: (context, ref, _) => TextButton(
                  onPressed: () => checkForUpdatesAndShow(context, ref),
                  child: const Text('check'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('check'), kind: PointerDeviceKind.mouse);
      await settle(tester);
      expect(notifier.calls, ['checkNow']);
      expect(find.byType(UpdateDialog), findsOneWidget);
      expect(find.text('Checking for updates'), findsOneWidget);
    });

    testWidgets('a check during a download changes nothing in the dialog', (
      tester,
    ) async {
      final service = FakeUpdateService();
      service.onDownload = (a, v, onProgress, token) {
        onProgress(11200000, 24600000);
        return Completer<String>().future;
      };
      final c = await pumpHost(tester, service: service, open: false);
      final notifier = c.read(updateProvider.notifier);
      unawaited(notifier.checkNow());
      await settle(tester);
      unawaited(notifier.download());
      await settle(tester);
      unawaited(notifier.checkNow());
      await openDialog(tester);
      expect(find.text('Downloading 2.2.0'), findsOneWidget);
      expect(find.text('Checking for updates'), findsNothing);
    });
  });
}
