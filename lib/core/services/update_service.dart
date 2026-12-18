import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import '../../features/workspace/domain/update_check.dart';
import 'app_config_dir.dart';

/// Stops a running [UpdateService.download].
class UpdateCancelToken {
  bool _cancelled = false;
  void Function()? _onCancel;

  bool get isCancelled => _cancelled;

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    _onCancel?.call();
  }
}

/// A download that [UpdateCancelToken.cancel] stopped. Not a failure: the
/// part file is already gone.
class UpdateCancelled implements Exception {
  const UpdateCancelled();
}

/// Reports bytes received and the total (from the feed's size or the
/// response, null when neither is known).
typedef UpdateProgress = void Function(int received, int? total);

/// The network and file side of an update: reads the release feed and
/// downloads and verifies the installer. No state and no Riverpod; the
/// update provider drives it.
class UpdateService {
  final Uri feed;
  final Duration connectTimeout;

  /// The whole feed request, connect to last byte.
  final Duration checkTimeout;

  /// How long a download may go without a byte before it counts as dropped.
  final Duration idleTimeout;

  final _clients = <HttpClient>{};

  UpdateService({
    required this.feed,
    this.connectTimeout = const Duration(seconds: 10),
    this.checkTimeout = const Duration(seconds: 20),
    this.idleTimeout = const Duration(seconds: 30),
  });

  /// Where the downloads live: `<config dir>/updates`.
  static String get updatesDirPath => appConfigFilePath('updates');

  /// The folder, then the file, of [asset] for [version].
  static String versionDirPath(String version) =>
      '$updatesDirPath${Platform.pathSeparator}$version';

  static String downloadedFilePath(String version, String assetName) =>
      '${versionDirPath(version)}${Platform.pathSeparator}$assetName';

  /// Closes anything still open, so a request that is mid-flight at quit
  /// ends at once.
  void dispose() {
    for (final c in _clients.toList()) {
      c.close(force: true);
    }
    _clients.clear();
  }

  HttpClient _newClient(String appVersion) {
    // GitHub rejects a request without a User-Agent.
    final client = HttpClient()
      ..connectionTimeout = connectTimeout
      ..userAgent = 'ProjectorGrid/$appVersion';
    _clients.add(client);
    return client;
  }

  void _release(HttpClient client) {
    _clients.remove(client);
    client.close(force: true);
  }

  /// The latest release of the feed. Throws [UpdateFailure] (stage check).
  Future<ReleaseInfo> fetchLatest({required String appVersion}) async {
    final client = _newClient(appVersion);
    try {
      final (status, headers, body) = await _get(client).timeout(checkTimeout);
      if (status != HttpStatus.ok) {
        throw _failureForStatus(UpdateStage.check, status, headers);
      }
      final Object? json;
      try {
        json = jsonDecode(body);
      } on FormatException {
        throw const UpdateFailure(
          UpdateStage.check,
          UpdateFailureReason.badResponse,
        );
      }
      final release = ReleaseInfo.tryParse(json);
      if (release == null) {
        throw const UpdateFailure(
          UpdateStage.check,
          UpdateFailureReason.badResponse,
        );
      }
      return release;
    } on UpdateFailure {
      rethrow;
    } on Exception catch (e) {
      throw _networkFailure(UpdateStage.check, e);
    } finally {
      _release(client);
    }
  }

  Future<(int, HttpHeaders, String)> _get(HttpClient client) async {
    final request = await client.getUrl(feed);
    request.headers.set(
      HttpHeaders.acceptHeader,
      'application/vnd.github+json',
    );
    final response = await request.close();
    final body = await response.transform(utf8.decoder).join();
    return (response.statusCode, response.headers, body);
  }

  /// Streams [asset] to `<config dir>/updates/<version>/<name>.part`, hashing
  /// as it goes, then renames it to its final name and returns that path.
  /// The download folders of other versions are deleted first.
  ///
  /// Throws [UpdateFailure] (stage download), or [UpdateCancelled] after
  /// [cancelToken] stopped it; no `.part` is left behind in either case.
  Future<String> download({
    required UpdateAsset asset,
    required String version,
    required String appVersion,
    required UpdateProgress onProgress,
    required UpdateCancelToken cancelToken,
  }) async {
    final finalPath = downloadedFilePath(version, asset.name);
    final part = File('$finalPath.part');
    RandomAccessFile? file;
    try {
      _pruneOtherVersions(version);
      Directory(versionDirPath(version)).createSync(recursive: true);
      file = await part.open(mode: FileMode.write);
    } on FileSystemException catch (e) {
      throw UpdateFailure(
        UpdateStage.download,
        UpdateFailureReason.diskError,
        detail: _fileErrorText(e),
      );
    }

    final client = _newClient(appVersion);
    StreamSubscription<List<int>>? sub;
    var fileClosed = false;
    Future<void>? writing;
    try {
      if (cancelToken.isCancelled) throw const UpdateCancelled();
      final request = await client.getUrl(Uri.parse(asset.url));
      request.headers.set(HttpHeaders.acceptHeader, 'application/octet-stream');
      final response = await request.close();
      if (response.statusCode != HttpStatus.ok) {
        await response.drain<void>();
        throw _failureForStatus(
          UpdateStage.download,
          response.statusCode,
          response.headers,
        );
      }
      final total = asset.size ?? _contentLength(response);

      final digests = _DigestCatcher();
      final hasher = sha256.startChunkedConversion(digests);
      var received = 0;
      final finished = Completer<bool>();

      void settle(bool cancelled) {
        if (!finished.isCompleted) finished.complete(cancelled);
      }

      void fail(Object error, StackTrace stack) {
        if (!finished.isCompleted) finished.completeError(error, stack);
      }

      cancelToken._onCancel = () => settle(true);
      if (cancelToken.isCancelled) settle(true);

      // One write at a time: the stream is paused while a chunk is written,
      // so a slow disk slows the download instead of filling memory.
      sub = response
          .timeout(
            idleTimeout,
            onTimeout: (sink) {
              sink.addError(TimeoutException('no data', idleTimeout));
              sink.close();
            },
          )
          .listen(
            (chunk) {
              sub!.pause();
              writing = () async {
                try {
                  await file!.writeFrom(chunk);
                  hasher.add(chunk);
                  received += chunk.length;
                  onProgress(received, total);
                  if (!finished.isCompleted) sub!.resume();
                } catch (e, s) {
                  fail(e, s);
                }
              }();
            },
            onError: fail,
            onDone: () => settle(false),
            cancelOnError: true,
          );

      final cancelled = await finished.future;
      await sub.cancel();
      sub = null;
      await writing;
      await file.close();
      fileClosed = true;
      if (cancelled) throw const UpdateCancelled();
      hasher.close();
      if (digests.digest.toString() != asset.sha256) {
        throw const UpdateFailure(
          UpdateStage.download,
          UpdateFailureReason.checksumMismatch,
        );
      }
      final finalFile = File(finalPath);
      if (finalFile.existsSync()) finalFile.deleteSync();
      await part.rename(finalPath);
      return finalPath;
    } on UpdateFailure {
      rethrow;
    } on UpdateCancelled {
      rethrow;
    } on FileSystemException catch (e) {
      throw UpdateFailure(
        UpdateStage.download,
        UpdateFailureReason.diskError,
        detail: _fileErrorText(e),
      );
    } on Exception catch (e) {
      throw _networkFailure(UpdateStage.download, e);
    } finally {
      cancelToken._onCancel = null;
      await sub?.cancel();
      await writing;
      if (!fileClosed) {
        try {
          await file.close();
        } on FileSystemException {
          // Already closed or gone: the part file is deleted below anyway.
        }
      }
      _release(client);
      _deleteQuietly(part);
    }
  }

  /// The verified installer of [version] from an earlier session, or null.
  /// A file whose hash differs is deleted, so it is never offered.
  Future<String?> existingVerifiedDownload({
    required UpdateAsset asset,
    required String version,
  }) async {
    final path = downloadedFilePath(version, asset.name);
    final file = File(path);
    try {
      if (!file.existsSync()) return null;
      final digest = await sha256.bind(file.openRead()).first;
      if (digest.toString() == asset.sha256) return path;
      file.deleteSync();
    } on FileSystemException {
      // Unreadable: treated as not downloaded; the download rewrites it.
    }
    return null;
  }

  /// Keeps only `<updates>/<version>`; older and newer folders and loose
  /// files go. A folder that cannot be deleted (open in an installer) stays.
  void _pruneOtherVersions(String keep) {
    final root = Directory(updatesDirPath);
    if (!root.existsSync()) return;
    for (final entry in root.listSync(followLinks: false)) {
      final name = entry.uri.pathSegments.where((s) => s.isNotEmpty).last;
      if (name == keep) continue;
      try {
        entry.deleteSync(recursive: true);
      } on FileSystemException {
        // Left for the next download.
      }
    }
  }

  static int? _contentLength(HttpClientResponse response) {
    final n = response.contentLength;
    return n >= 0 ? n : null;
  }

  static UpdateFailure _failureForStatus(
    UpdateStage stage,
    int status,
    HttpHeaders headers,
  ) {
    final limited =
        (status == HttpStatus.forbidden ||
            status == HttpStatus.tooManyRequests) &&
        headers.value('x-ratelimit-remaining') == '0';
    if (limited) {
      final epoch = int.tryParse(headers.value('x-ratelimit-reset') ?? '');
      return UpdateFailure(
        stage,
        UpdateFailureReason.rateLimited,
        httpStatus: status,
        retryAfter: epoch == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(epoch * 1000),
      );
    }
    return UpdateFailure(
      stage,
      UpdateFailureReason.httpError,
      httpStatus: status,
    );
  }

  static UpdateFailure _networkFailure(UpdateStage stage, Object e) {
    final text = switch (e) {
      SocketException(:final message, :final osError) =>
        osError?.message ?? message,
      HttpException(:final message) => message,
      TlsException(:final message) => message,
      TimeoutException() => 'timed out',
      _ => e.toString(),
    };
    return UpdateFailure(stage, UpdateFailureReason.noNetwork, detail: text);
  }

  static String _fileErrorText(FileSystemException e) =>
      e.osError?.message ?? e.message;

  static void _deleteQuietly(File f) {
    try {
      if (f.existsSync()) f.deleteSync();
    } on FileSystemException {
      // Nothing more to do; the next download overwrites it.
    }
  }
}

/// Receives the one digest a chunked hash ends in.
class _DigestCatcher implements Sink<Digest> {
  late Digest digest;

  @override
  void add(Digest data) => digest = data;

  @override
  void close() {}
}
