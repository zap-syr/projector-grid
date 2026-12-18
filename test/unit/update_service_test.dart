import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/core/services/update_service.dart';
import 'package:projector_grid/features/workspace/domain/update_check.dart';

import '../helpers/test_config_dir.dart';

void main() {
  final configDir = useTempConfigDir();
  late HttpServer server;
  late UpdateService service;

  /// What the loopback server answers; each test sets what it needs.
  late Future<void> Function(HttpRequest request) handler;
  final seenHeaders = <HttpHeaders>[];

  Uri url(String path) => Uri.parse('http://127.0.0.1:${server.port}$path');

  setUp(() async {
    seenHeaders.clear();
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      seenHeaders.add(request.headers);
      try {
        await handler(request);
      } catch (_) {
        // The client went away mid-answer: a cancel test does this.
      }
    });
    service = UpdateService(feed: url('/latest'));
  });

  tearDown(() async {
    service.dispose();
    await server.close(force: true);
  });

  Future<void> sendJson(HttpRequest r, Object body) async {
    r.response
      ..headers.contentType = ContentType.json
      ..write(jsonEncode(body));
    await r.response.close();
  }

  Map<String, dynamic> releaseJson() => {
    'tag_name': 'v2.2.0',
    'name': 'Projector Grid 2.2.0',
    'body': '- Added updates',
    'html_url': 'https://example.test/r',
    'assets': [],
  };

  /// A body big enough to arrive in several chunks.
  final payload = List<int>.generate(600 * 1024, (i) => (i * 31 + 7) % 256);
  final payloadSha = sha256.convert(payload).toString();

  UpdateAsset assetFor(String path, {String? sha, int? size}) => UpdateAsset(
    name: 'ProjectorGrid_Setup.exe',
    url: url(path).toString(),
    size: size ?? payload.length,
    sha256: sha ?? payloadSha,
  );

  Future<void> sendPayload(HttpRequest r) async {
    r.response.headers.contentLength = payload.length;
    r.response.add(payload);
    await r.response.close();
  }

  Future<UpdateFailure> failureOf(Future<Object?> call) async {
    try {
      await call;
    } on UpdateFailure catch (f) {
      return f;
    }
    fail('expected an UpdateFailure');
  }

  group('fetchLatest', () {
    test('reads the release and sends Accept and User-Agent', () async {
      handler = (r) => sendJson(r, releaseJson());
      final release = await service.fetchLatest(appVersion: '2.1.0');
      expect(release.tag, 'v2.2.0');
      expect(release.body, '- Added updates');
      expect(seenHeaders.single.value('accept'), 'application/vnd.github+json');
      expect(seenHeaders.single.value('user-agent'), 'ProjectorGrid/2.1.0');
    });

    test(
      '403 with no requests left is rateLimited with the reset time',
      () async {
        final reset = DateTime(2026, 12, 17, 15, 40);
        handler = (r) async {
          r.response
            ..statusCode = HttpStatus.forbidden
            ..headers.set('x-ratelimit-remaining', '0')
            ..headers.set(
              'x-ratelimit-reset',
              '${reset.millisecondsSinceEpoch ~/ 1000}',
            );
          await r.response.close();
        };
        final f = await failureOf(service.fetchLatest(appVersion: '2.1.0'));
        expect(f.reason, UpdateFailureReason.rateLimited);
        expect(f.stage, UpdateStage.check);
        expect(f.retryAfter, reset);
        expect(f.httpStatus, 403);
      },
    );

    test('429 with no requests left is rateLimited too', () async {
      handler = (r) async {
        r.response
          ..statusCode = HttpStatus.tooManyRequests
          ..headers.set('x-ratelimit-remaining', '0');
        await r.response.close();
      };
      final f = await failureOf(service.fetchLatest(appVersion: '2.1.0'));
      expect(f.reason, UpdateFailureReason.rateLimited);
      expect(f.retryAfter, isNull);
    });

    test('a 403 with requests left is a plain HTTP error', () async {
      handler = (r) async {
        r.response
          ..statusCode = HttpStatus.forbidden
          ..headers.set('x-ratelimit-remaining', '12');
        await r.response.close();
      };
      final f = await failureOf(service.fetchLatest(appVersion: '2.1.0'));
      expect(f.reason, UpdateFailureReason.httpError);
      expect(f.httpStatus, 403);
    });

    test('another status keeps its code', () async {
      handler = (r) async {
        r.response.statusCode = HttpStatus.notFound;
        await r.response.close();
      };
      final f = await failureOf(service.fetchLatest(appVersion: '2.1.0'));
      expect(f.reason, UpdateFailureReason.httpError);
      expect(f.httpStatus, 404);
    });

    test('a refused connection is noNetwork', () async {
      final port = server.port;
      await server.close(force: true);
      final refused = UpdateService(
        feed: Uri.parse('http://127.0.0.1:$port/latest'),
      );
      addTearDown(refused.dispose);
      final f = await failureOf(refused.fetchLatest(appVersion: '2.1.0'));
      expect(f.reason, UpdateFailureReason.noNetwork);
      expect(f.stage, UpdateStage.check);
      expect(f.detail, isNotEmpty);
      // The tearDown closes the server once more.
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    });

    test('an answer that never comes is noNetwork after the timeout', () async {
      final hold = Completer<void>();
      addTearDown(() {
        if (!hold.isCompleted) hold.complete();
      });
      handler = (r) => hold.future;
      final quick = UpdateService(
        feed: url('/latest'),
        checkTimeout: const Duration(milliseconds: 200),
      );
      addTearDown(quick.dispose);
      final f = await failureOf(quick.fetchLatest(appVersion: '2.1.0'));
      expect(f.reason, UpdateFailureReason.noNetwork);
    });

    test('text that is not JSON is badResponse', () async {
      handler = (r) async {
        r.response.write('<html>nope</html>');
        await r.response.close();
      };
      final f = await failureOf(service.fetchLatest(appVersion: '2.1.0'));
      expect(f.reason, UpdateFailureReason.badResponse);
    });

    test('JSON that is not a release is badResponse', () async {
      handler = (r) => sendJson(r, {'message': 'hello'});
      final f = await failureOf(service.fetchLatest(appVersion: '2.1.0'));
      expect(f.reason, UpdateFailureReason.badResponse);
    });
  });

  group('download', () {
    String partPath() =>
        '${UpdateService.downloadedFilePath('2.2.0', 'ProjectorGrid_Setup.exe')}.part';

    test(
      'saves the file, reports progress and removes the part file',
      () async {
        handler = sendPayload;
        final reports = <(int, int?)>[];
        final path = await service.download(
          asset: assetFor('/a'),
          version: '2.2.0',
          appVersion: '2.1.0',
          onProgress: (r, t) => reports.add((r, t)),
          cancelToken: UpdateCancelToken(),
        );
        expect(
          path,
          '${configDir().path}${Platform.pathSeparator}updates'
          '${Platform.pathSeparator}2.2.0${Platform.pathSeparator}'
          'ProjectorGrid_Setup.exe',
        );
        expect(File(path).readAsBytesSync(), payload);
        expect(File(partPath()).existsSync(), isFalse);
        expect(reports, isNotEmpty);
        expect(reports.last, (payload.length, payload.length));
        expect(
          reports.map((r) => r.$1),
          orderedEquals([...reports.map((r) => r.$1)]..sort()),
        );
        expect(seenHeaders.single.value('user-agent'), 'ProjectorGrid/2.1.0');
      },
    );

    test(
      'a different hash deletes the file and fails checksumMismatch',
      () async {
        handler = sendPayload;
        final f = await failureOf(
          service.download(
            asset: assetFor('/a', sha: 'f' * 64),
            version: '2.2.0',
            appVersion: '2.1.0',
            onProgress: (_, _) {},
            cancelToken: UpdateCancelToken(),
          ),
        );
        expect(f.reason, UpdateFailureReason.checksumMismatch);
        expect(f.stage, UpdateStage.download);
        final dir = Directory(UpdateService.versionDirPath('2.2.0'));
        expect(dir.listSync(), isEmpty);
      },
    );

    test('follows a redirect', () async {
      handler = (r) async {
        if (r.uri.path == '/start') {
          r.response
            ..statusCode = HttpStatus.found
            ..headers.set('location', '/final');
          await r.response.close();
        } else {
          await sendPayload(r);
        }
      };
      final path = await service.download(
        asset: assetFor('/start'),
        version: '2.2.0',
        appVersion: '2.1.0',
        onProgress: (_, _) {},
        cancelToken: UpdateCancelToken(),
      );
      expect(File(path).lengthSync(), payload.length);
    });

    test('cancel mid-download stops it and deletes the part file', () async {
      final gotFirstChunk = Completer<void>();
      final release = Completer<void>();
      addTearDown(() {
        if (!release.isCompleted) release.complete();
      });
      handler = (r) async {
        r.response.headers.contentLength = payload.length;
        r.response.add(payload.sublist(0, 100 * 1024));
        await r.response.flush();
        if (!gotFirstChunk.isCompleted) gotFirstChunk.complete();
        await release.future;
        r.response.add(payload.sublist(100 * 1024));
        await r.response.close();
      };
      final token = UpdateCancelToken();
      final call = service.download(
        asset: assetFor('/a'),
        version: '2.2.0',
        appVersion: '2.1.0',
        onProgress: (received, _) {
          if (received > 0) token.cancel();
        },
        cancelToken: token,
      );
      await expectLater(call, throwsA(isA<UpdateCancelled>()));
      expect(File(partPath()).existsSync(), isFalse);
      expect(
        File(
          UpdateService.downloadedFilePath('2.2.0', 'ProjectorGrid_Setup.exe'),
        ).existsSync(),
        isFalse,
      );
    });

    test('a token cancelled before the start never writes a file', () async {
      handler = sendPayload;
      final token = UpdateCancelToken()..cancel();
      await expectLater(
        service.download(
          asset: assetFor('/a'),
          version: '2.2.0',
          appVersion: '2.1.0',
          onProgress: (_, _) {},
          cancelToken: token,
        ),
        throwsA(isA<UpdateCancelled>()),
      );
      expect(File(partPath()).existsSync(), isFalse);
    });

    test('an HTTP error is httpError and leaves no file', () async {
      handler = (r) async {
        r.response.statusCode = HttpStatus.notFound;
        await r.response.close();
      };
      final f = await failureOf(
        service.download(
          asset: assetFor('/a'),
          version: '2.2.0',
          appVersion: '2.1.0',
          onProgress: (_, _) {},
          cancelToken: UpdateCancelToken(),
        ),
      );
      expect(f.reason, UpdateFailureReason.httpError);
      expect(f.httpStatus, 404);
      expect(f.stage, UpdateStage.download);
      expect(File(partPath()).existsSync(), isFalse);
    });

    test('a connection that drops half way is noNetwork', () async {
      handler = (r) async {
        r.response.headers.contentLength = payload.length;
        final socket = await r.response.detachSocket();
        socket.add(payload.sublist(0, 50 * 1024));
        await socket.flush();
        socket.destroy();
      };
      final f = await failureOf(
        service.download(
          asset: assetFor('/a'),
          version: '2.2.0',
          appVersion: '2.1.0',
          onProgress: (_, _) {},
          cancelToken: UpdateCancelToken(),
        ),
      );
      expect(f.reason, UpdateFailureReason.noNetwork);
      expect(File(partPath()).existsSync(), isFalse);
    });

    test(
      'a connection that goes quiet is noNetwork after the idle time',
      () async {
        final hold = Completer<void>();
        addTearDown(() {
          if (!hold.isCompleted) hold.complete();
        });
        handler = (r) async {
          r.response.headers.contentLength = payload.length;
          r.response.add(payload.sublist(0, 50 * 1024));
          await r.response.flush();
          await hold.future;
        };
        final quick = UpdateService(
          feed: url('/latest'),
          idleTimeout: const Duration(milliseconds: 300),
        );
        addTearDown(quick.dispose);
        final f = await failureOf(
          quick.download(
            asset: assetFor('/a'),
            version: '2.2.0',
            appVersion: '2.1.0',
            onProgress: (_, _) {},
            cancelToken: UpdateCancelToken(),
          ),
        );
        expect(f.reason, UpdateFailureReason.noNetwork);
        expect(File(partPath()).existsSync(), isFalse);
      },
    );

    test('a download folder that cannot be created is diskError', () async {
      handler = sendPayload;
      // A file where the updates folder should be.
      File(UpdateService.updatesDirPath).writeAsStringSync('in the way');
      final f = await failureOf(
        service.download(
          asset: assetFor('/a'),
          version: '2.2.0',
          appVersion: '2.1.0',
          onProgress: (_, _) {},
          cancelToken: UpdateCancelToken(),
        ),
      );
      expect(f.reason, UpdateFailureReason.diskError);
      expect(f.stage, UpdateStage.download);
    });

    test(
      'the folders of other versions are deleted when a download starts',
      () async {
        handler = sendPayload;
        final old = Directory(UpdateService.versionDirPath('2.1.5'))
          ..createSync(recursive: true);
        File('${old.path}${Platform.pathSeparator}ProjectorGrid_Setup.exe')
            .writeAsStringSync('old');
        File(
          '${UpdateService.updatesDirPath}${Platform.pathSeparator}stray.txt',
        ).writeAsStringSync('stray');
        await service.download(
          asset: assetFor('/a'),
          version: '2.2.0',
          appVersion: '2.1.0',
          onProgress: (_, _) {},
          cancelToken: UpdateCancelToken(),
        );
        expect(old.existsSync(), isFalse);
        final left = Directory(UpdateService.updatesDirPath)
            .listSync()
            .map((e) => e.uri.pathSegments.where((s) => s.isNotEmpty).last);
        expect(left, ['2.2.0']);
      },
    );
  });

  group('existingVerifiedDownload', () {
    test('returns the path of a file whose hash matches', () async {
      final path = UpdateService.downloadedFilePath(
        '2.2.0',
        'ProjectorGrid_Setup.exe',
      );
      File(path)
        ..createSync(recursive: true)
        ..writeAsBytesSync(payload);
      expect(
        await service.existingVerifiedDownload(
          asset: assetFor('/a'),
          version: '2.2.0',
        ),
        path,
      );
    });

    test('a file with another hash is deleted and not returned', () async {
      final path = UpdateService.downloadedFilePath(
        '2.2.0',
        'ProjectorGrid_Setup.exe',
      );
      File(path)
        ..createSync(recursive: true)
        ..writeAsStringSync('damaged');
      expect(
        await service.existingVerifiedDownload(
          asset: assetFor('/a'),
          version: '2.2.0',
        ),
        isNull,
      );
      expect(File(path).existsSync(), isFalse);
    });

    test('no file gives null', () async {
      expect(
        await service.existingVerifiedDownload(
          asset: assetFor('/a'),
          version: '2.2.0',
        ),
        isNull,
      );
    });
  });
}
