import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:clock/clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/core/services/update_service.dart';
import 'package:projector_grid/features/workspace/domain/log_event.dart';
import 'package:projector_grid/features/workspace/domain/update_check.dart';
import 'package:projector_grid/features/workspace/presentation/providers/app_settings_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/event_log_provider.dart';
import 'package:projector_grid/features/workspace/presentation/providers/update_provider.dart';

import '../helpers/test_config_dir.dart';

const _sha = 'abababababababababababababababababababababababababababababababab';

ReleaseInfo _release({
  String tag = 'v2.2.0',
  List<ReleaseAsset>? assets,
  String body = '- Added updates',
}) => ReleaseInfo(
  tag: tag,
  name: 'Projector Grid $tag',
  body: body,
  htmlUrl: 'https://example.test/releases/$tag',
  publishedAt: null,
  prerelease: false,
  draft: false,
  assets:
      assets ??
      const [
        ReleaseAsset(
          name: 'ProjectorGrid_Setup.exe',
          downloadUrl: 'https://example.test/ProjectorGrid_Setup.exe',
          size: 1000,
          digest: 'sha256:$_sha',
        ),
        ReleaseAsset(
          name: 'ProjectorGrid-macOS.dmg',
          downloadUrl: 'https://example.test/ProjectorGrid-macOS.dmg',
          size: 2000,
          digest: 'sha256:$_sha',
        ),
      ],
);

/// A feed and downloader the test steers: no socket, no file.
class FakeUpdateService implements UpdateService {
  Future<ReleaseInfo> Function() onFetch = () async => _release();
  Future<String> Function(
    UpdateAsset asset,
    String version,
    UpdateProgress onProgress,
    UpdateCancelToken token,
  )?
  onDownload;
  String? existing;

  int fetchCalls = 0;
  final appVersions = <String>[];
  final downloads = <String>[];

  @override
  Future<ReleaseInfo> fetchLatest({required String appVersion}) {
    fetchCalls++;
    appVersions.add(appVersion);
    return onFetch();
  }

  @override
  Future<String> download({
    required UpdateAsset asset,
    required String version,
    required String appVersion,
    required UpdateProgress onProgress,
    required UpdateCancelToken cancelToken,
  }) {
    downloads.add(version);
    final handler = onDownload;
    return handler == null
        ? Future.value('/updates/$version/${asset.name}')
        : handler(asset, version, onProgress, cancelToken);
  }

  @override
  Future<String?> existingVerifiedDownload({
    required UpdateAsset asset,
    required String version,
  }) async => existing;

  @override
  void dispose() {}

  @override
  Uri get feed => Uri();
  @override
  Duration get connectTimeout => Duration.zero;
  @override
  Duration get checkTimeout => Duration.zero;
  @override
  Duration get idleTimeout => Duration.zero;
}

void main() {
  final configDir = useTempConfigDir();
  late FakeUpdateService fake;

  ProviderContainer make({
    String version = '2.0.1+13',
    Duration delay = Duration.zero,
    UpdatePlatform platform = UpdatePlatform.windows,
  }) {
    final c = ProviderContainer(
      overrides: [
        updateServiceProvider.overrideWithValue(fake),
        appVersionProvider.overrideWith((ref) async => version),
        updatePlatformProvider.overrideWithValue(platform),
        updateStartupDelayProvider.overrideWithValue(delay),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  setUp(() => fake = FakeUpdateService());

  /// Every state the provider takes, in order.
  List<UpdateState> record(ProviderContainer c) {
    final states = <UpdateState>[];
    c.listen(updateProvider, (_, s) => states.add(s), fireImmediately: false);
    return states;
  }

  List<LogEvent> log(ProviderContainer c) => c.read(eventLogProvider);

  Future<void> settle() => Future<void>.delayed(Duration.zero);

  group('startup check', () {
    test('does nothing when the setting is off', () async {
      final c = make();
      c.read(appSettingsProvider.notifier).setCheckForUpdatesAtStartup(false);
      await c.read(updateProvider.notifier).startupCheck();
      expect(fake.fetchCalls, 0);
      expect(c.read(updateProvider).phase, UpdatePhase.idle);
      expect(log(c), isEmpty);
    });

    test('waits its delay, then sets available and shows the entry', () async {
      final c = make(delay: const Duration(milliseconds: 150));
      final noon = DateTime(2026, 12, 17, 12);
      final done = withClock(
        Clock.fixed(noon),
        () => c.read(updateProvider.notifier).startupCheck(),
      );
      await settle();
      expect(fake.fetchCalls, 0, reason: 'still inside the delay');
      expect(c.read(updateProvider).phase, UpdatePhase.idle);

      await done;
      final state = c.read(updateProvider);
      expect(state.phase, UpdatePhase.available);
      expect(state.offer!.version.toString(), '2.2.0');
      expect(state.offer!.asset.name, 'ProjectorGrid_Setup.exe');
      expect(state.offer!.notes.single.text, 'Added updates');
      expect(state.currentVersion, '2.0.1+13');
      expect(state.lastCheckWasStartup, isTrue);
      expect(state.lastCheckedAt, isNotNull);
      final entry = c.read(updateStatusEntryProvider)!;
      expect(entry.version, '2.2.0');
      expect(entry.phase, UpdatePhase.available);
      expect(fake.appVersions, ['2.0.1']);
    });

    test('logs one row for the version it found', () async {
      final c = make();
      await c.read(updateProvider.notifier).startupCheck();
      final rows = log(c);
      expect(rows, hasLength(1));
      expect(rows.single.message, 'Update 2.2.0 available');
      expect(rows.single.severity, LogSeverity.info);
    });

    test('runs once per start', () async {
      final c = make();
      final notifier = c.read(updateProvider.notifier);
      await notifier.startupCheck();
      await notifier.startupCheck();
      expect(fake.fetchCalls, 1);
    });

    test('is skipped when a manual check already answered', () async {
      final c = make(delay: const Duration(milliseconds: 100));
      final notifier = c.read(updateProvider.notifier);
      final startup = notifier.startupCheck();
      await notifier.checkNow();
      await startup;
      expect(fake.fetchCalls, 1);
    });

    test('up to date sets the state and writes no row', () async {
      fake.onFetch = () async => _release(tag: 'v2.0.1');
      final c = make();
      await c.read(updateProvider.notifier).startupCheck();
      expect(c.read(updateProvider).phase, UpdatePhase.upToDate);
      expect(c.read(updateStatusEntryProvider), isNull);
      expect(log(c), isEmpty);
    });

    test('a failure stays quiet: error state and one warning row', () async {
      fake.onFetch = () async => throw const UpdateFailure(
        UpdateStage.check,
        UpdateFailureReason.noNetwork,
        detail: 'Connection refused',
      );
      final c = make();
      await c.read(updateProvider.notifier).startupCheck();
      final state = c.read(updateProvider);
      expect(state.phase, UpdatePhase.error);
      expect(state.failure!.stage, UpdateStage.check);
      expect(state.failure!.reason, UpdateFailureReason.noNetwork);
      expect(state.lastCheckWasStartup, isTrue);
      expect(c.read(updateStatusEntryProvider), isNull);
      final row = log(c).single;
      expect(row.severity, LogSeverity.warning);
      expect(row.message, startsWith('Update check failed: '));
      expect(row.message, contains('Connection refused'));
    });
  });

  group('checkNow', () {
    test('a skipped version is hidden in the entry, still offered', () async {
      final c = make();
      c.read(appSettingsProvider.notifier).setSkippedUpdateVersion('2.2.0');
      final notifier = c.read(updateProvider.notifier);

      await notifier.startupCheck();
      expect(c.read(updateProvider).phase, UpdatePhase.available);
      expect(c.read(updateStatusEntryProvider), isNull);

      await notifier.checkNow();
      final state = c.read(updateProvider);
      expect(state.phase, UpdatePhase.available);
      expect(state.offer!.version.toString(), '2.2.0');
      expect(c.read(updateStatusEntryProvider), isNull);
      expect(state.lastCheckWasStartup, isFalse);
    });

    test('a double call sends one request', () async {
      final gate = Completer<ReleaseInfo>();
      fake.onFetch = () => gate.future;
      final c = make();
      final notifier = c.read(updateProvider.notifier);
      final first = notifier.checkNow();
      final second = notifier.checkNow();
      await settle();
      expect(c.read(updateProvider).phase, UpdatePhase.checking);
      gate.complete(_release());
      await Future.wait([first, second]);
      expect(fake.fetchCalls, 1);
      expect(c.read(updateProvider).phase, UpdatePhase.available);
    });

    test('goes checking, then upToDate with the time', () async {
      fake.onFetch = () async => _release(tag: 'v2.0.1');
      final c = make();
      final states = record(c);
      await withClock(
        Clock.fixed(DateTime(2026, 12, 17, 9, 30)),
        () => c.read(updateProvider.notifier).checkNow(),
      );
      expect(states.map((s) => s.phase), [
        UpdatePhase.checking,
        UpdatePhase.upToDate,
      ]);
      expect(states.last.lastCheckedAt, DateTime(2026, 12, 17, 9, 30));
      expect(states.last.release!.tag, 'v2.0.1');
      expect(log(c), isEmpty);
    });

    test('a rate limit carries the time it lifts', () async {
      final reset = DateTime(2026, 12, 17, 15, 40);
      fake.onFetch = () async => throw UpdateFailure(
        UpdateStage.check,
        UpdateFailureReason.rateLimited,
        httpStatus: 403,
        retryAfter: reset,
      );
      final c = make();
      await c.read(updateProvider.notifier).checkNow();
      final state = c.read(updateProvider);
      expect(state.phase, UpdatePhase.error);
      expect(state.failure!.reason, UpdateFailureReason.rateLimited);
      expect(state.failure!.retryAfter, reset);
      expect(log(c).single.message, contains('try again after 15:40'));
    });

    test('an HTTP error keeps its code', () async {
      fake.onFetch = () async => throw const UpdateFailure(
        UpdateStage.check,
        UpdateFailureReason.httpError,
        httpStatus: 502,
      );
      final c = make();
      await c.read(updateProvider.notifier).checkNow();
      expect(c.read(updateProvider).failure!.httpStatus, 502);
      expect(log(c).single.message, contains('HTTP 502'));
    });

    test(
      'a release without the installer is an error that knows the release',
      () async {
        fake.onFetch = () async => _release(assets: const []);
        final c = make();
        await c.read(updateProvider.notifier).checkNow();
        final state = c.read(updateProvider);
        expect(state.phase, UpdatePhase.error);
        expect(state.failure!.reason, UpdateFailureReason.noAsset);
        expect(state.release!.htmlUrl, 'https://example.test/releases/v2.2.0');
        expect(state.offer, isNull);
        expect(log(c).single.message, contains('v2.2.0'));
      },
    );

    test('macOS picks the dmg', () async {
      final c = make(platform: UpdatePlatform.macos);
      await c.read(updateProvider.notifier).checkNow();
      expect(
        c.read(updateProvider).offer!.asset.name,
        'ProjectorGrid-macOS.dmg',
      );
    });

    test('a download from an earlier session goes straight to ready', () async {
      fake.existing = '/updates/2.2.0/ProjectorGrid_Setup.exe';
      final c = make();
      await c.read(updateProvider.notifier).checkNow();
      final state = c.read(updateProvider);
      expect(state.phase, UpdatePhase.ready);
      expect(state.filePath, '/updates/2.2.0/ProjectorGrid_Setup.exe');
      expect(state.offer!.version.toString(), '2.2.0');
      expect(log(c).single.message, contains('already downloaded'));
      expect(log(c).single.message, contains('ProjectorGrid_Setup.exe'));
    });

    test(
      'a surprise from the service still leaves the checking phase',
      () async {
        fake.onFetch = () async => throw StateError('boom');
        final c = make();
        await c.read(updateProvider.notifier).checkNow();
        expect(c.read(updateProvider).phase, UpdatePhase.error);
        expect(c.read(updateProvider).failure!.stage, UpdateStage.check);
      },
    );

    test(
      'a second manual check of the same version adds no second row',
      () async {
        final c = make();
        final notifier = c.read(updateProvider.notifier);
        await notifier.checkNow();
        await notifier.checkNow();
        expect(fake.fetchCalls, 2);
        expect(log(c), hasLength(1));
      },
    );
  });

  group('download', () {
    Future<ProviderContainer> available() async {
      final c = make();
      await c.read(updateProvider.notifier).checkNow();
      expect(c.read(updateProvider).phase, UpdatePhase.available);
      return c;
    }

    test('goes downloading, then ready, and logs the file', () async {
      final c = await available();
      fake.onDownload = (asset, version, onProgress, token) async {
        onProgress(400, 1000);
        onProgress(1000, 1000);
        return '/updates/$version/${asset.name}';
      };
      final states = record(c);
      await c.read(updateProvider.notifier).download();
      expect(states.map((s) => s.phase), [
        UpdatePhase.downloading,
        UpdatePhase.downloading,
        UpdatePhase.downloading,
        UpdatePhase.ready,
      ]);
      expect(states.first.received, 0);
      expect(states.first.total, 1000);
      expect(states[1].received, 400);
      expect(states[2].progress, 1.0);
      final ready = c.read(updateProvider);
      expect(ready.filePath, '/updates/2.2.0/ProjectorGrid_Setup.exe');
      expect(fake.downloads, ['2.2.0']);
      final row = log(c).first;
      expect(row.severity, LogSeverity.success);
      expect(row.message, contains('2.2.0 downloaded and verified'));
      expect(row.message, contains('/updates/2.2.0/ProjectorGrid_Setup.exe'));
    });

    test('progress updates are throttled, the last one always shows', () async {
      final c = await available();
      fake.onDownload = (asset, version, onProgress, token) async {
        for (var i = 1; i <= 9; i++) {
          onProgress(i * 100, 1000);
        }
        onProgress(1000, 1000);
        return '/f';
      };
      final states = record(c);
      await withClock(
        Clock.fixed(DateTime(2026, 12, 17, 12)),
        () => c.read(updateProvider.notifier).download(),
      );
      final downloading = states
          .where((s) => s.phase == UpdatePhase.downloading)
          .toList();
      // The initial state, the first report and the final one.
      expect(downloading, hasLength(3));
    });

    test('the status entry shows the progress', () async {
      final c = await available();
      final gate = Completer<String>();
      fake.onDownload = (asset, version, onProgress, token) {
        onProgress(250, 1000);
        return gate.future;
      };
      final done = c.read(updateProvider.notifier).download();
      await settle();
      final entry = c.read(updateStatusEntryProvider)!;
      expect(entry.phase, UpdatePhase.downloading);
      expect(entry.progress, 0.25);
      gate.complete('/f');
      await done;
      expect(c.read(updateStatusEntryProvider)!.phase, UpdatePhase.ready);
    });

    test(
      'lives in the provider: nothing else is needed to finish it',
      () async {
        final c = await available();
        final gate = Completer<String>();
        fake.onDownload = (asset, version, onProgress, token) => gate.future;
        unawaited(c.read(updateProvider.notifier).download());
        await settle();
        expect(c.read(updateProvider).phase, UpdatePhase.downloading);
        gate.complete('/updates/2.2.0/ProjectorGrid_Setup.exe');
        await settle();
        expect(c.read(updateProvider).phase, UpdatePhase.ready);
      },
    );

    test('a checksum mismatch is an error of the download stage', () async {
      final c = await available();
      fake.onDownload = (asset, version, onProgress, token) async =>
          throw const UpdateFailure(
            UpdateStage.download,
            UpdateFailureReason.checksumMismatch,
          );
      await c.read(updateProvider.notifier).download();
      final state = c.read(updateProvider);
      expect(state.phase, UpdatePhase.error);
      expect(state.failure!.stage, UpdateStage.download);
      expect(state.failure!.reason, UpdateFailureReason.checksumMismatch);
      expect(state.offer!.version.toString(), '2.2.0');
      expect(c.read(updateStatusEntryProvider)!.version, '2.2.0');
      final row = log(c).first;
      expect(row.severity, LogSeverity.error);
      expect(row.message, contains('2.2.0 download failed'));
      expect(row.message, contains('checksum'));
    });

    test(
      'a network failure keeps the offer so it can be tried again',
      () async {
        final c = await available();
        fake.onDownload = (asset, version, onProgress, token) async =>
            throw const UpdateFailure(
              UpdateStage.download,
              UpdateFailureReason.noNetwork,
            );
        final notifier = c.read(updateProvider.notifier);
        await notifier.download();
        expect(c.read(updateProvider).phase, UpdatePhase.error);

        fake.onDownload = null;
        await notifier.download();
        expect(c.read(updateProvider).phase, UpdatePhase.ready);
        expect(fake.downloads, ['2.2.0', '2.2.0']);
      },
    );

    test(
      'cancelDownload goes back to available and the download ends quietly',
      () async {
        final c = await available();
        final gate = Completer<void>();
        fake.onDownload = (asset, version, onProgress, token) async {
          await gate.future;
          if (token.isCancelled) throw const UpdateCancelled();
          return '/f';
        };
        final notifier = c.read(updateProvider.notifier);
        final done = notifier.download();
        await settle();
        expect(c.read(updateProvider).phase, UpdatePhase.downloading);

        notifier.cancelDownload();
        expect(c.read(updateProvider).phase, UpdatePhase.available);
        expect(c.read(updateProvider).offer!.version.toString(), '2.2.0');

        gate.complete();
        await done;
        expect(c.read(updateProvider).phase, UpdatePhase.available);
        expect(log(c), hasLength(1), reason: 'only the found row');
      },
    );

    test(
      'a download started after a cancel waits for the cancelled one',
      () async {
        final c = await available();
        final firstGate = Completer<void>();
        var running = 0;
        var maxRunning = 0;
        fake.onDownload = (asset, version, onProgress, token) async {
          running++;
          if (running > maxRunning) maxRunning = running;
          try {
            if (!firstGate.isCompleted) {
              await firstGate.future;
              if (token.isCancelled) throw const UpdateCancelled();
            }
            return '/f';
          } finally {
            running--;
          }
        };
        final notifier = c.read(updateProvider.notifier);
        final first = notifier.download();
        await settle();
        notifier.cancelDownload();
        final second = notifier.download();
        await settle();
        expect(fake.downloads, ['2.2.0'], reason: 'the second one waits');
        firstGate.complete();
        await Future.wait([first, second]);
        expect(fake.downloads, ['2.2.0', '2.2.0']);
        expect(maxRunning, 1);
        expect(c.read(updateProvider).phase, UpdatePhase.ready);
      },
    );

    test('checkNow while downloading keeps the download', () async {
      final c = await available();
      final gate = Completer<String>();
      fake.onDownload = (asset, version, onProgress, token) => gate.future;
      final notifier = c.read(updateProvider.notifier);
      final done = notifier.download();
      await settle();
      final calls = fake.fetchCalls;

      await notifier.checkNow();
      expect(fake.fetchCalls, calls);
      expect(c.read(updateProvider).phase, UpdatePhase.downloading);

      gate.complete('/f');
      await done;
      await notifier.checkNow();
      expect(fake.fetchCalls, calls);
      expect(c.read(updateProvider).phase, UpdatePhase.ready);
    });

    test('downloading a skipped version takes the skip back', () async {
      final c = make();
      c.read(appSettingsProvider.notifier).setSkippedUpdateVersion('2.2.0');
      await c.read(updateProvider.notifier).checkNow();
      expect(c.read(updateStatusEntryProvider), isNull);

      await c.read(updateProvider.notifier).download();
      expect(c.read(appSettingsProvider).skippedUpdateVersion, isNull);
      expect(c.read(updateStatusEntryProvider)!.phase, UpdatePhase.ready);
    });

    test('download with nothing found does nothing', () async {
      final c = make();
      await c.read(updateProvider.notifier).download();
      expect(fake.downloads, isEmpty);
      expect(c.read(updateProvider).phase, UpdatePhase.idle);
    });

    test(
      'a download that ends after the container is gone writes nothing',
      () async {
        final c = make();
        await c.read(updateProvider.notifier).checkNow();
        final gate = Completer<String>();
        fake.onDownload = (asset, version, onProgress, token) async {
          onProgress(500, 1000);
          return gate.future;
        };
        final done = c.read(updateProvider.notifier).download();
        await settle();
        c.dispose();
        gate.complete('/f');
        await done;
      },
    );
  });

  group('skip and dismiss', () {
    test('skipVersion saves the version, hides the entry, goes idle', () async {
      final c = make();
      final notifier = c.read(updateProvider.notifier);
      await notifier.checkNow();
      expect(c.read(updateStatusEntryProvider), isNotNull);

      notifier.skipVersion();
      expect(c.read(updateProvider).phase, UpdatePhase.idle);
      expect(c.read(appSettingsProvider).skippedUpdateVersion, '2.2.0');
      expect(c.read(updateStatusEntryProvider), isNull);

      final json = jsonDecode(
        File('${configDir().path}${Platform.pathSeparator}app_settings.json')
            .readAsStringSync(),
      ) as Map;
      expect(json['skippedUpdateVersion'], '2.2.0');
    });

    test('a newer release than the skipped one is announced again', () async {
      final c = make();
      final notifier = c.read(updateProvider.notifier);
      await notifier.checkNow();
      notifier.skipVersion();

      fake.onFetch = () async => _release(tag: 'v2.3.0');
      await notifier.checkNow();
      expect(c.read(updateStatusEntryProvider)!.version, '2.3.0');
    });

    test(
      'dismiss keeps a found update and clears a result nobody needs',
      () async {
        final c = make();
        final notifier = c.read(updateProvider.notifier);
        await notifier.checkNow();
        notifier.dismiss();
        expect(c.read(updateProvider).phase, UpdatePhase.available);
        expect(c.read(updateStatusEntryProvider), isNotNull);

        fake.onFetch = () async => _release(tag: 'v2.0.1');
        await notifier.checkNow();
        expect(c.read(updateProvider).phase, UpdatePhase.upToDate);
        notifier.dismiss();
        expect(c.read(updateProvider).phase, UpdatePhase.idle);
      },
    );

    test('skipVersion with nothing found does nothing', () async {
      final c = make();
      c.read(updateProvider.notifier).skipVersion();
      expect(c.read(appSettingsProvider).skippedUpdateVersion, isNull);
    });
  });

  group('settings', () {
    test('defaults: checks at startup, nothing skipped', () {
      const s = AppSettings();
      expect(s.checkForUpdatesAtStartup, isTrue);
      expect(s.skippedUpdateVersion, isNull);
    });

    test('a file without the keys loads the defaults', () {
      final s = AppSettings.fromJson({'themeMode': 'light'});
      expect(s.checkForUpdatesAtStartup, isTrue);
      expect(s.skippedUpdateVersion, isNull);
    });

    test('both keys round trip through JSON', () {
      final s = const AppSettings().copyWith(
        checkForUpdatesAtStartup: false,
        skippedUpdateVersion: '2.2.0',
      );
      final back = AppSettings.fromJson(
        jsonDecode(jsonEncode(s.toJson())) as Map<String, dynamic>,
      );
      expect(back.checkForUpdatesAtStartup, isFalse);
      expect(back.skippedUpdateVersion, '2.2.0');
    });

    test('the setters save and forget, and a new container reads them', () {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      c.read(appSettingsProvider.notifier)
        ..setCheckForUpdatesAtStartup(false)
        ..setSkippedUpdateVersion('2.2.0');

      final again = ProviderContainer();
      addTearDown(again.dispose);
      expect(again.read(appSettingsProvider).checkForUpdatesAtStartup, isFalse);
      expect(again.read(appSettingsProvider).skippedUpdateVersion, '2.2.0');

      again.read(appSettingsProvider.notifier).setSkippedUpdateVersion(null);
      final third = ProviderContainer();
      addTearDown(third.dispose);
      expect(third.read(appSettingsProvider).skippedUpdateVersion, isNull);
      expect(third.read(appSettingsProvider).checkForUpdatesAtStartup, isFalse);
    });

    test('an empty skipped version reads as none', () {
      expect(
        AppSettings.fromJson({'skippedUpdateVersion': ''}).skippedUpdateVersion,
        isNull,
      );
    });
  });
}
