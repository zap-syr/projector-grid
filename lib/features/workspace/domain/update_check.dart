/// Pure rules of the update check: reading a GitHub release, comparing
/// versions, picking the installer for the platform, the verification digest,
/// the release notes as plain blocks and what the status bar shows. No I/O.
library;

/// The release page the app falls back on when no release is known (a check
/// that failed before it read one).
const updateReleasesPageUrl =
    'https://github.com/zap-syr/projector-grid/releases/latest';

/// The release feed used unless `--update-feed` names another.
const defaultUpdateFeedUrl =
    'https://api.github.com/repos/zap-syr/projector-grid/releases/latest';

/// The platforms that have an installer to download.
enum UpdatePlatform {
  windows('ProjectorGrid_Setup.exe'),
  macos('ProjectorGrid-macOS.dmg');

  /// The fixed name of the release asset the platform installs from.
  final String assetName;
  const UpdatePlatform(this.assetName);
}

/// A release version, `major.minor.patch`. The build number (`+13`) is not
/// part of it, and a prerelease suffix (`-beta.1`) is not accepted at all:
/// the app only ever offers final releases.
class SemVer implements Comparable<SemVer> {
  final int major;
  final int minor;
  final int patch;

  const SemVer(this.major, this.minor, this.patch);

  static final _pattern = RegExp(
    r'^v?(\d{1,9})\.(\d{1,9})\.(\d{1,9})(?:\+[0-9A-Za-z.\-]+)?$',
  );

  /// `v2.2.0`, `2.2.0` and `2.0.1+13` parse; `v2.2.0-beta.1`, `2.2` and
  /// anything else give null.
  static SemVer? tryParse(String text) {
    final m = _pattern.firstMatch(text.trim());
    if (m == null) return null;
    return SemVer(
      int.parse(m.group(1)!),
      int.parse(m.group(2)!),
      int.parse(m.group(3)!),
    );
  }

  @override
  int compareTo(SemVer other) {
    if (major != other.major) return major.compareTo(other.major);
    if (minor != other.minor) return minor.compareTo(other.minor);
    return patch.compareTo(other.patch);
  }

  bool operator >(SemVer other) => compareTo(other) > 0;

  @override
  bool operator ==(Object other) => other is SemVer && compareTo(other) == 0;

  @override
  int get hashCode => Object.hash(major, minor, patch);

  @override
  String toString() => '$major.$minor.$patch';
}

/// A file attached to a release, as the feed lists it.
class ReleaseAsset {
  final String name;
  final String downloadUrl;

  /// Bytes, as the feed says; null when it does not.
  final int? size;

  /// The raw `digest` field (`sha256:<hex>`), null when absent.
  final String? digest;

  const ReleaseAsset({
    required this.name,
    required this.downloadUrl,
    this.size,
    this.digest,
  });
}

/// One release of the feed, as read from its JSON.
class ReleaseInfo {
  final String tag;
  final String name;
  final String body;
  final String htmlUrl;
  final DateTime? publishedAt;
  final bool prerelease;
  final bool draft;
  final List<ReleaseAsset> assets;

  const ReleaseInfo({
    required this.tag,
    required this.name,
    required this.body,
    required this.htmlUrl,
    required this.publishedAt,
    required this.prerelease,
    required this.draft,
    required this.assets,
  });

  /// The release JSON as a model, or null when it is not a release at all
  /// (not an object, no `tag_name`). A missing optional field is an empty
  /// value, not a failure. An asset entry without a name or a URL is left
  /// out.
  static ReleaseInfo? tryParse(Object? json) {
    if (json is! Map) return null;
    final tag = json['tag_name'];
    if (tag is! String || tag.isEmpty) return null;
    final assets = <ReleaseAsset>[];
    final rawAssets = json['assets'];
    if (rawAssets is List) {
      for (final a in rawAssets) {
        if (a is! Map) continue;
        final name = a['name'];
        final url = a['browser_download_url'];
        if (name is! String || url is! String) continue;
        final size = a['size'];
        final digest = a['digest'];
        assets.add(
          ReleaseAsset(
            name: name,
            downloadUrl: url,
            size: size is int ? size : null,
            digest: digest is String ? digest : null,
          ),
        );
      }
    }
    final published = json['published_at'];
    return ReleaseInfo(
      tag: tag,
      name: json['name'] is String ? json['name'] as String : '',
      body: json['body'] is String ? json['body'] as String : '',
      htmlUrl: json['html_url'] is String
          ? json['html_url'] as String
          : updateReleasesPageUrl,
      publishedAt: published is String ? DateTime.tryParse(published) : null,
      prerelease: json['prerelease'] == true,
      draft: json['draft'] == true,
      assets: assets,
    );
  }
}

/// `sha256:<64 hex>` as the lower-case hex, or null for anything else (no
/// digest, another algorithm, a short or damaged value). A file whose digest
/// is null is never downloaded: it could not be verified.
String? parseSha256Digest(String? digest) {
  if (digest == null) return null;
  final m = RegExp(r'^sha256:([0-9a-fA-F]{64})$').firstMatch(digest.trim());
  return m?.group(1)!.toLowerCase();
}

/// The installer of an offered release: the asset to download and the
/// SHA-256 its bytes must have.
class UpdateAsset {
  final String name;
  final String url;
  final int? size;

  /// Lower-case hex.
  final String sha256;

  const UpdateAsset({
    required this.name,
    required this.url,
    required this.size,
    required this.sha256,
  });
}

/// A newer release that can be downloaded and verified.
class UpdateOffer {
  final ReleaseInfo release;
  final SemVer version;
  final UpdateAsset asset;
  final List<ReleaseNoteBlock> notes;

  const UpdateOffer({
    required this.release,
    required this.version,
    required this.asset,
    required this.notes,
  });
}

/// Where an update attempt stopped.
enum UpdateStage { check, download, install }

/// Why a stage failed. The UI words each one.
enum UpdateFailureReason {
  /// Connection refused, DNS, timeout, the link dropped.
  noNetwork,

  /// GitHub's request limit is used up; [UpdateFailure.retryAfter] says
  /// when it resets.
  rateLimited,

  /// Any other HTTP status, in [UpdateFailure.httpStatus].
  httpError,

  /// The answer was not a release.
  badResponse,

  /// The release has no installer for this platform.
  noAsset,

  /// The installer has no usable SHA-256 digest, so it is not downloaded.
  noChecksum,

  /// The downloaded bytes do not match the digest; the file is deleted.
  checksumMismatch,

  /// The download folder cannot be written.
  diskError,

  /// Windows: the user refused the permission prompt, so the installer did
  /// not run.
  installDeclined,

  /// The installer, or the helper that starts it, could not be started, or
  /// the downloaded file is gone.
  installFailed,

  /// macOS: the folder that holds the app cannot be written, so the app
  /// cannot replace itself there.
  notWritable,
}

/// A failed update step, thrown by the service and carried in the state.
class UpdateFailure implements Exception {
  final UpdateStage stage;
  final UpdateFailureReason reason;

  /// For [UpdateFailureReason.httpError] and a rate limit that came with one.
  final int? httpStatus;

  /// When a rate limit lifts, in local time.
  final DateTime? retryAfter;

  /// The system's own words (a socket or file error), for the logs only.
  final String? detail;

  const UpdateFailure(
    this.stage,
    this.reason, {
    this.httpStatus,
    this.retryAfter,
    this.detail,
  });

  @override
  String toString() => 'UpdateFailure(${stage.name}, ${reason.name})';
}

/// What a check made of a release.
sealed class UpdateCheckResult {
  const UpdateCheckResult();
}

/// Nothing newer to offer: the release is the running version or older, a
/// draft, a prerelease or has a tag that is not `X.Y.Z`.
class UpdateCheckUpToDate extends UpdateCheckResult {
  final String latestTag;
  const UpdateCheckUpToDate(this.latestTag);
}

class UpdateCheckOffer extends UpdateCheckResult {
  final UpdateOffer offer;
  const UpdateCheckOffer(this.offer);
}

/// A newer release the app cannot install from ([UpdateFailureReason.noAsset]
/// or [UpdateFailureReason.noChecksum]).
class UpdateCheckFailed extends UpdateCheckResult {
  final UpdateFailure failure;
  const UpdateCheckFailed(this.failure);
}

/// Decides what to do with [release] for the running [current] version on
/// [platform].
UpdateCheckResult evaluateRelease({
  required ReleaseInfo release,
  required SemVer current,
  required UpdatePlatform platform,
}) {
  final version = SemVer.tryParse(release.tag);
  if (release.draft ||
      release.prerelease ||
      version == null ||
      !(version > current)) {
    return UpdateCheckUpToDate(release.tag);
  }
  final asset = release.assets
      .where((a) => a.name == platform.assetName)
      .firstOrNull;
  if (asset == null) {
    return const UpdateCheckFailed(
      UpdateFailure(UpdateStage.check, UpdateFailureReason.noAsset),
    );
  }
  final sha = parseSha256Digest(asset.digest);
  if (sha == null) {
    return const UpdateCheckFailed(
      UpdateFailure(UpdateStage.check, UpdateFailureReason.noChecksum),
    );
  }
  return UpdateCheckOffer(
    UpdateOffer(
      release: release,
      version: version,
      asset: UpdateAsset(
        name: asset.name,
        url: asset.downloadUrl,
        size: asset.size,
        sha256: sha,
      ),
      notes: releaseNoteBlocks(release.body),
    ),
  );
}

/// Whether the quiet status bar entry shows for the found [offeredVersion].
/// A version the user skipped is not announced there; a manual check still
/// offers it in the dialog.
bool showsUpdateEntry({
  required String offeredVersion,
  required String? skippedVersion,
}) => offeredVersion != skippedVersion;

enum ReleaseNoteKind { heading, bullet, paragraph }

/// One line-level piece of the release notes, as plain text.
class ReleaseNoteBlock {
  final ReleaseNoteKind kind;
  final String text;
  const ReleaseNoteBlock(this.kind, this.text);

  @override
  bool operator ==(Object other) =>
      other is ReleaseNoteBlock && other.kind == kind && other.text == text;

  @override
  int get hashCode => Object.hash(kind, text);

  @override
  String toString() => 'ReleaseNoteBlock(${kind.name}, $text)';
}

final _headingLine = RegExp(r'^\s{0,3}#{1,6}\s+(.*?)\s*#*\s*$');
final _bulletLine = RegExp(r'^\s*(?:[-*+]|\d+[.)])\s+(.*)$');
final _ruleLine = RegExp(r'^\s*(?:(?:-\s*){3,}|(?:\*\s*){3,}|(?:_\s*){3,})$');
final _fenceLine = RegExp(r'^\s*(?:```|~~~)');

/// The Markdown release [body] as headings, bullets and paragraphs of plain
/// text: markers, emphasis, links and code ticks are stripped, rules and
/// code fences dropped, lines of one paragraph joined. The dialog shows them
/// as plain text.
List<ReleaseNoteBlock> releaseNoteBlocks(String body) {
  final blocks = <ReleaseNoteBlock>[];
  final paragraph = <String>[];

  void flushParagraph() {
    if (paragraph.isEmpty) return;
    blocks.add(
      ReleaseNoteBlock(ReleaseNoteKind.paragraph, paragraph.join(' ')),
    );
    paragraph.clear();
  }

  var inFence = false;
  for (final raw in body.split(RegExp(r'\r\n|\r|\n'))) {
    if (_fenceLine.hasMatch(raw)) {
      flushParagraph();
      inFence = !inFence;
      continue;
    }
    if (inFence) {
      // Code stays as it is, one line each.
      if (raw.trim().isNotEmpty) {
        blocks.add(ReleaseNoteBlock(ReleaseNoteKind.paragraph, raw.trim()));
      }
      continue;
    }
    final line = raw.replaceFirst(RegExp(r'^\s*>\s?'), '');
    if (line.trim().isEmpty || _ruleLine.hasMatch(line)) {
      flushParagraph();
      continue;
    }
    final heading = _headingLine.firstMatch(line);
    if (heading != null) {
      flushParagraph();
      final text = _plainInline(heading.group(1)!);
      if (text.isNotEmpty) {
        blocks.add(ReleaseNoteBlock(ReleaseNoteKind.heading, text));
      }
      continue;
    }
    final bullet = _bulletLine.firstMatch(line);
    if (bullet != null) {
      flushParagraph();
      final text = _plainInline(bullet.group(1)!);
      if (text.isNotEmpty) {
        blocks.add(ReleaseNoteBlock(ReleaseNoteKind.bullet, text));
      }
      continue;
    }
    final text = _plainInline(line);
    if (text.isNotEmpty) paragraph.add(text);
  }
  flushParagraph();
  return blocks;
}

/// Inline Markdown as plain text: images and links keep their text, bold,
/// italic and strike-through and code ticks keep what they wrap.
String _plainInline(String text) {
  var s = text;
  s = s.replaceAllMapped(
    RegExp(r'!?\[([^\]]*)\]\([^)\s]*(?:\s+"[^"]*")?\)'),
    (m) => m.group(1)!,
  );
  s = s.replaceAllMapped(RegExp(r'\*\*(.+?)\*\*|__(.+?)__'), (m) {
    return m.group(1) ?? m.group(2)!;
  });
  s = s.replaceAllMapped(RegExp(r'~~(.+?)~~'), (m) => m.group(1)!);
  s = s.replaceAllMapped(
    RegExp(r'(?<![*\w])\*(?!\s)([^*]+?)(?<!\s)\*(?![*\w])'),
    (m) => m.group(1)!,
  );
  s = s.replaceAllMapped(RegExp(r'`+([^`]+)`+'), (m) => m.group(1)!.trim());
  return s.trim();
}

/// Lets a progress callback that fires per chunk update the state a few
/// times a second instead of per chunk.
class ProgressThrottle {
  static const interval = Duration(milliseconds: 100);

  DateTime? _lastEmit;

  /// True when this report should reach the state: the first one, one
  /// [interval] after the last that did, and the one that completes the
  /// download.
  bool shouldEmit(DateTime now, int received, int? total) {
    final last = _lastEmit;
    final done = total != null && received >= total;
    if (last == null || done || now.difference(last) >= interval) {
      _lastEmit = now;
      return true;
    }
    return false;
  }
}

/// One line for the event log and the logs: what went wrong, in plain
/// English, no codes.
String updateFailureText(UpdateFailure f) {
  final text = switch (f.reason) {
    UpdateFailureReason.noNetwork => 'could not reach the update server',
    UpdateFailureReason.rateLimited => switch (f.retryAfter) {
      final DateTime t =>
        'the update server limit is reached, try again after ${formatClock(t)}',
      null => 'the update server limit is reached, try again later',
    },
    UpdateFailureReason.httpError =>
      'the update server answered with HTTP ${f.httpStatus}',
    UpdateFailureReason.badResponse =>
      'the update server sent an answer that is not a release',
    UpdateFailureReason.noAsset =>
      'the release has no installer for this computer',
    UpdateFailureReason.noChecksum =>
      'the release has no checksum for the installer, so it is not downloaded',
    UpdateFailureReason.checksumMismatch =>
      'the downloaded file does not match its checksum and was deleted',
    UpdateFailureReason.diskError => 'the download folder cannot be written',
    UpdateFailureReason.installDeclined =>
      'Windows did not allow the installer to run',
    UpdateFailureReason.installFailed => 'the installer could not be started',
    UpdateFailureReason.notWritable =>
      'the folder that holds the app cannot be written',
  };
  final detail = f.detail;
  if (detail == null || detail.isEmpty) return text;
  final shown = detail.length > 120 ? '${detail.substring(0, 120)}...' : detail;
  return '$text ($shown)';
}

/// `21:04`: the local clock time, as the dialog and the log say it.
String formatClock(DateTime t) =>
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

/// `2.1.0` for `2.1.0+14` or `v2.1.0`: a version as the user reads it, with
/// no build number. Text that is not a version is returned as it is.
String shownVersion(String version) =>
    SemVer.tryParse(version)?.toString() ?? version;

/// `24.6 MB`: bytes with one decimal, 1 MB = 1,000,000 bytes like GitHub.
String formatMegabytes(int bytes) =>
    '${(bytes / 1000000).toStringAsFixed(1)} MB';

/// The whole percent of a download for the dialog and the status bar: 100
/// only when the download is complete, never a rounded-up 99.6.
int updatePercent(double progress) => (progress * 100).floor().clamp(0, 100);

const _monthNames = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

/// `9 Dec 2026`, in local time (the feed gives UTC).
String formatReleaseDate(DateTime t) {
  final local = t.toLocal();
  return '${local.day} ${_monthNames[local.month - 1]} ${local.year}';
}

/// The sentence the update dialog shows for a failed step: what happened
/// and what the user can do, no codes. [updateFailureText] is the log's
/// wording of the same failures.
String updateFailureSentence(UpdateFailure f) => switch (f.reason) {
  UpdateFailureReason.noNetwork =>
    'No connection to github.com. Check the network.',
  UpdateFailureReason.rateLimited => switch (f.retryAfter) {
    final DateTime t =>
      'GitHub limits checks for now. Try again after ${formatClock(t)}.',
    null => 'GitHub limits checks for now. Try again later.',
  },
  UpdateFailureReason.httpError => 'GitHub answered with HTTP ${f.httpStatus}.',
  UpdateFailureReason.badResponse =>
    'GitHub sent an answer the app cannot read.',
  UpdateFailureReason.noAsset =>
    'This release has no installer for this computer.',
  UpdateFailureReason.noChecksum =>
    'This release has no checksum, so it is not installed.',
  UpdateFailureReason.checksumMismatch =>
    'The download did not match its checksum and was deleted.',
  UpdateFailureReason.diskError => 'Could not save the download to the disk.',
  UpdateFailureReason.installDeclined =>
    'Windows did not allow the installer to run.',
  UpdateFailureReason.installFailed => 'The installer could not be started.',
  // One line of the dialog's state line; the error card says what to do.
  UpdateFailureReason.notWritable =>
    'Projector Grid cannot replace itself in this folder.',
};
