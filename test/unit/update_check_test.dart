import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/features/workspace/domain/update_check.dart';

const _digest =
    'sha256:0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';

Map<String, dynamic> _asset(String name, {Object? digest = _digest}) => {
  'name': name,
  'browser_download_url': 'https://example.test/$name',
  'size': 1000,
  'digest': ?digest,
};

Map<String, dynamic> _release({
  String tag = 'v2.2.0',
  bool prerelease = false,
  bool draft = false,
  List<Map<String, dynamic>>? assets,
  String body = '',
}) => {
  'tag_name': tag,
  'name': 'Projector Grid $tag',
  'body': body,
  'html_url': 'https://example.test/releases/$tag',
  'published_at': '2026-12-01T10:00:00Z',
  'prerelease': prerelease,
  'draft': draft,
  'assets':
      assets ??
      [_asset('ProjectorGrid_Setup.exe'), _asset('ProjectorGrid-macOS.dmg')],
};

UpdateCheckResult _evaluate(
  Map<String, dynamic> json, {
  String current = '2.0.1+13',
  UpdatePlatform platform = UpdatePlatform.windows,
}) => evaluateRelease(
  release: ReleaseInfo.tryParse(json)!,
  current: SemVer.tryParse(current)!,
  platform: platform,
);

void main() {
  group('SemVer', () {
    test('2.10.0 is newer than 2.9.0, not the other way round', () {
      final a = SemVer.tryParse('2.10.0')!;
      final b = SemVer.tryParse('2.9.0')!;
      expect(a > b, isTrue);
      expect(b > a, isFalse);
    });

    test('equal versions are not newer', () {
      expect(SemVer.tryParse('2.1.0')! > SemVer.tryParse('2.1.0')!, isFalse);
      expect(SemVer.tryParse('2.1.0'), SemVer.tryParse('2.1.0'));
    });

    test('an older version is not newer', () {
      expect(SemVer.tryParse('2.0.1')! > SemVer.tryParse('2.1.0')!, isFalse);
    });

    test('a v prefix is accepted', () {
      expect(SemVer.tryParse('v2.2.0'), SemVer.tryParse('2.2.0'));
      expect('${SemVer.tryParse('v2.2.0')}', '2.2.0');
    });

    test('the build number is ignored', () {
      expect(SemVer.tryParse('2.0.1+13'), SemVer.tryParse('2.0.1'));
      expect(
        SemVer.tryParse('2.0.1+99')! > SemVer.tryParse('2.0.1+13')!,
        isFalse,
      );
    });

    test('a prerelease suffix, a short version and text do not parse', () {
      expect(SemVer.tryParse('v2.2.0-beta.1'), isNull);
      expect(SemVer.tryParse('2.2'), isNull);
      expect(SemVer.tryParse('latest'), isNull);
      expect(SemVer.tryParse(''), isNull);
      expect(SemVer.tryParse('2.2.0.1'), isNull);
    });
  });

  group('ReleaseInfo.tryParse', () {
    test('reads the fields the update uses', () {
      final r = ReleaseInfo.tryParse(_release(body: 'Notes'))!;
      expect(r.tag, 'v2.2.0');
      expect(r.name, 'Projector Grid v2.2.0');
      expect(r.body, 'Notes');
      expect(r.htmlUrl, 'https://example.test/releases/v2.2.0');
      expect(r.publishedAt, DateTime.utc(2026, 12, 1, 10));
      expect(r.prerelease, isFalse);
      expect(r.draft, isFalse);
      expect(r.assets.map((a) => a.name), [
        'ProjectorGrid_Setup.exe',
        'ProjectorGrid-macOS.dmg',
      ]);
      expect(r.assets.first.size, 1000);
      expect(r.assets.first.digest, _digest);
    });

    test('anything that is not a release gives null', () {
      expect(ReleaseInfo.tryParse(null), isNull);
      expect(ReleaseInfo.tryParse('text'), isNull);
      expect(ReleaseInfo.tryParse(<Object?>[]), isNull);
      expect(ReleaseInfo.tryParse({'name': 'no tag'}), isNull);
      expect(ReleaseInfo.tryParse({'tag_name': 5}), isNull);
    });

    test(
      'missing optional fields are empty values, bad assets are left out',
      () {
        final r = ReleaseInfo.tryParse({
          'tag_name': 'v1.0.0',
          'assets': [
            'junk',
            {'name': 'no-url'},
            {'name': 'ok', 'browser_download_url': 'https://x.test/ok'},
          ],
        })!;
        expect(r.body, '');
        expect(r.publishedAt, isNull);
        expect(r.prerelease, isFalse);
        expect(r.htmlUrl, updateReleasesPageUrl);
        expect(r.assets.map((a) => a.name), ['ok']);
        expect(r.assets.single.size, isNull);
        expect(r.assets.single.digest, isNull);
      },
    );
  });

  group('parseSha256Digest', () {
    test('takes sha256: and 64 hex digits, lower-cased', () {
      expect(parseSha256Digest(_digest), _digest.substring(7));
      expect(parseSha256Digest('sha256:${'AB' * 32}'), 'ab' * 32);
    });

    test('anything else is null', () {
      expect(parseSha256Digest(null), isNull);
      expect(parseSha256Digest(''), isNull);
      expect(parseSha256Digest('sha256:abc'), isNull);
      expect(parseSha256Digest('sha1:${'a' * 40}'), isNull);
      expect(parseSha256Digest('md5:${'a' * 64}'), isNull);
      expect(parseSha256Digest('sha256:${'g' * 64}'), isNull);
      expect(parseSha256Digest('a' * 64), isNull);
    });
  });

  group('evaluateRelease', () {
    test('a newer release is offered with the Windows installer', () {
      final result = _evaluate(_release());
      expect(result, isA<UpdateCheckOffer>());
      final offer = (result as UpdateCheckOffer).offer;
      expect('${offer.version}', '2.2.0');
      expect(offer.asset.name, 'ProjectorGrid_Setup.exe');
      expect(offer.asset.url, 'https://example.test/ProjectorGrid_Setup.exe');
      expect(offer.asset.size, 1000);
      expect(offer.asset.sha256, _digest.substring(7));
    });

    test('macOS takes the dmg', () {
      final result = _evaluate(_release(), platform: UpdatePlatform.macos);
      expect(
        (result as UpdateCheckOffer).offer.asset.name,
        'ProjectorGrid-macOS.dmg',
      );
    });

    test('the same or an older release is up to date', () {
      expect(
        _evaluate(_release(tag: 'v2.0.1'), current: '2.0.1+13'),
        isA<UpdateCheckUpToDate>(),
      );
      expect(
        _evaluate(_release(tag: 'v2.0.0'), current: '2.0.1+13'),
        isA<UpdateCheckUpToDate>(),
      );
    });

    test('2.10.0 is offered over 2.9.0', () {
      expect(
        _evaluate(_release(tag: 'v2.10.0'), current: '2.9.0'),
        isA<UpdateCheckOffer>(),
      );
    });

    test('a prerelease tag, prerelease flag or draft is never offered', () {
      expect(
        _evaluate(_release(tag: 'v2.2.0-beta.1')),
        isA<UpdateCheckUpToDate>(),
      );
      expect(_evaluate(_release(prerelease: true)), isA<UpdateCheckUpToDate>());
      expect(_evaluate(_release(draft: true)), isA<UpdateCheckUpToDate>());
    });

    test('a tag that is not a version offers nothing and does not throw', () {
      final result = _evaluate(_release(tag: 'nightly'));
      expect(result, isA<UpdateCheckUpToDate>());
      expect((result as UpdateCheckUpToDate).latestTag, 'nightly');
    });

    test('a release without this platform asset is noAsset', () {
      final result = _evaluate(
        _release(assets: [_asset('ProjectorGrid-macOS.dmg')]),
      );
      final failure = (result as UpdateCheckFailed).failure;
      expect(failure.reason, UpdateFailureReason.noAsset);
      expect(failure.stage, UpdateStage.check);
    });

    test('an asset without a valid digest is noChecksum', () {
      for (final digest in [null, 'sha256:abc', 'md5:${'a' * 64}']) {
        final result = _evaluate(
          _release(assets: [_asset('ProjectorGrid_Setup.exe', digest: digest)]),
        );
        expect(
          (result as UpdateCheckFailed).failure.reason,
          UpdateFailureReason.noChecksum,
          reason: '$digest',
        );
      }
    });

    test('an old release is up to date even without an asset', () {
      expect(
        _evaluate(_release(tag: 'v1.0.0', assets: [])),
        isA<UpdateCheckUpToDate>(),
      );
    });
  });

  group('showsUpdateEntry', () {
    test('shows a found version unless it was skipped', () {
      expect(
        showsUpdateEntry(offeredVersion: '2.2.0', skippedVersion: null),
        isTrue,
      );
      expect(
        showsUpdateEntry(offeredVersion: '2.2.0', skippedVersion: '2.2.0'),
        isFalse,
      );
    });

    test('a newer release than the skipped one shows again', () {
      expect(
        showsUpdateEntry(offeredVersion: '2.3.0', skippedVersion: '2.2.0'),
        isTrue,
      );
    });
  });

  group('releaseNoteBlocks', () {
    ReleaseNoteBlock heading(String t) =>
        ReleaseNoteBlock(ReleaseNoteKind.heading, t);
    ReleaseNoteBlock bullet(String t) =>
        ReleaseNoteBlock(ReleaseNoteKind.bullet, t);
    ReleaseNoteBlock para(String t) =>
        ReleaseNoteBlock(ReleaseNoteKind.paragraph, t);

    test('headings lose their hashes', () {
      expect(releaseNoteBlocks('# Title\n## Added ##\n### Fixed'), [
        heading('Title'),
        heading('Added'),
        heading('Fixed'),
      ]);
    });

    test('bullets lose their markers', () {
      expect(releaseNoteBlocks('- one\n* two\n+ three\n1. four\n  - five'), [
        bullet('one'),
        bullet('two'),
        bullet('three'),
        bullet('four'),
        bullet('five'),
      ]);
    });

    test('bold, links, images and code lose their markup', () {
      expect(
        releaseNoteBlocks(
          '- **Check** for [updates](https://x.test/a) with `--feed`\n'
          '- __Also__ ![logo](https://x.test/l.png) and ~~old~~ and *new*',
        ),
        [
          bullet('Check for updates with --feed'),
          bullet('Also logo and old and new'),
        ],
      );
    });

    test('lines of one paragraph join, a blank line splits', () {
      expect(releaseNoteBlocks('First line\nsecond line\n\nNext one'), [
        para('First line second line'),
        para('Next one'),
      ]);
    });

    test('rules and code fences are dropped, code lines are kept', () {
      expect(releaseNoteBlocks('Intro\n---\n```\nrun this\n```\nEnd'), [
        para('Intro'),
        para('run this'),
        para('End'),
      ]);
    });

    test('windows line ends and quotes are handled', () {
      expect(releaseNoteBlocks('## A\r\n> quoted\r\n- b\r\n'), [
        heading('A'),
        para('quoted'),
        bullet('b'),
      ]);
    });

    test('an empty body gives no blocks', () {
      expect(releaseNoteBlocks(''), isEmpty);
      expect(releaseNoteBlocks('\n\n'), isEmpty);
    });

    test('a list of asterisks as a bullet is not a rule', () {
      expect(releaseNoteBlocks('* item'), [bullet('item')]);
    });
  });

  group('ProgressThrottle', () {
    test('emits the first, then at most every 100 ms, and the last', () {
      final t = ProgressThrottle();
      final start = DateTime(2026, 12, 17, 12);
      expect(t.shouldEmit(start, 10, 1000), isTrue);
      expect(
        t.shouldEmit(start.add(const Duration(milliseconds: 50)), 20, 1000),
        isFalse,
      );
      expect(
        t.shouldEmit(start.add(const Duration(milliseconds: 100)), 30, 1000),
        isTrue,
      );
      expect(
        t.shouldEmit(start.add(const Duration(milliseconds: 120)), 1000, 1000),
        isTrue,
      );
    });

    test('an unknown total never counts as done', () {
      final t = ProgressThrottle();
      final start = DateTime(2026, 12, 17, 12);
      expect(t.shouldEmit(start, 10, null), isTrue);
      expect(t.shouldEmit(start, 20, null), isFalse);
    });
  });

  group('updateFailureText', () {
    test('a rate limit names the time it lifts', () {
      final text = updateFailureText(
        UpdateFailure(
          UpdateStage.check,
          UpdateFailureReason.rateLimited,
          retryAfter: DateTime(2026, 12, 17, 15, 40),
        ),
      );
      expect(text, contains('after 15:40'));
    });

    test('an HTTP error names the status', () {
      final text = updateFailureText(
        const UpdateFailure(
          UpdateStage.check,
          UpdateFailureReason.httpError,
          httpStatus: 502,
        ),
      );
      expect(text, contains('HTTP 502'));
    });

    test('every reason has plain ASCII text', () {
      for (final reason in UpdateFailureReason.values) {
        final text = updateFailureText(
          UpdateFailure(UpdateStage.check, reason, httpStatus: 500),
        );
        expect(text, isNotEmpty);
        expect(text.codeUnits.every((c) => c < 128), isTrue, reason: text);
      }
    });

    test('a long detail is cut', () {
      final text = updateFailureText(
        UpdateFailure(
          UpdateStage.download,
          UpdateFailureReason.diskError,
          detail: 'x' * 300,
        ),
      );
      expect(text.length, lessThan(220));
    });
  });
}
