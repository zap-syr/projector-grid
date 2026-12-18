import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/features/workspace/domain/update_check.dart';

void main() {
  group('updateFailureSentence', () {
    String say(UpdateFailureReason reason, {int? status, DateTime? retry}) =>
        updateFailureSentence(
          UpdateFailure(
            UpdateStage.check,
            reason,
            httpStatus: status,
            retryAfter: retry,
          ),
        );

    test('has the exact sentence for every reason', () {
      expect(
        say(UpdateFailureReason.noNetwork),
        'No connection to github.com. Check the network.',
      );
      expect(
        say(UpdateFailureReason.httpError, status: 503),
        'GitHub answered with HTTP 503.',
      );
      expect(
        say(UpdateFailureReason.badResponse),
        'GitHub sent an answer the app cannot read.',
      );
      expect(
        say(UpdateFailureReason.noAsset),
        'This release has no installer for this computer.',
      );
      expect(
        say(UpdateFailureReason.noChecksum),
        'This release has no checksum, so it is not installed.',
      );
      expect(
        say(UpdateFailureReason.checksumMismatch),
        'The download did not match its checksum and was deleted.',
      );
      expect(
        say(UpdateFailureReason.diskError),
        'Could not save the download to the disk.',
      );
      expect(
        say(UpdateFailureReason.installDeclined),
        'Windows did not allow the installer to run.',
      );
      expect(
        say(UpdateFailureReason.installFailed),
        'The installer could not be started.',
      );
      expect(
        say(UpdateFailureReason.notWritable),
        'Projector Grid cannot replace itself in this folder.',
      );
    });

    test('a rate limit names the local reset time when it has one', () {
      expect(
        say(
          UpdateFailureReason.rateLimited,
          retry: DateTime(2027, 1, 20, 9, 5),
        ),
        'GitHub limits checks for now. Try again after 09:05.',
      );
    });

    test('a rate limit without a reset time says later', () {
      expect(
        say(UpdateFailureReason.rateLimited),
        'GitHub limits checks for now. Try again later.',
      );
    });

    test('every reason has a sentence in plain ASCII', () {
      for (final reason in UpdateFailureReason.values) {
        final text = say(reason, status: 500);
        expect(text, isNotEmpty);
        expect(text.codeUnits.every((c) => c < 128), isTrue, reason: text);
      }
    });
  });

  group('shownVersion', () {
    test('drops the build number and a leading v', () {
      expect(shownVersion('2.1.0+14'), '2.1.0');
      expect(shownVersion('v2.2.0'), '2.2.0');
      expect(shownVersion('2.1.0'), '2.1.0');
    });

    test('leaves text that is not a version alone', () {
      expect(shownVersion('nightly'), 'nightly');
    });
  });

  group('formatMegabytes', () {
    test('is one decimal, 1 MB = 1,000,000 bytes', () {
      expect(formatMegabytes(24600000), '24.6 MB');
      expect(formatMegabytes(11249999), '11.2 MB');
      expect(formatMegabytes(0), '0.0 MB');
      expect(formatMegabytes(1000000), '1.0 MB');
      expect(formatMegabytes(51234567), '51.2 MB');
    });
  });

  group('updatePercent', () {
    test('reaches 100 only when the download is complete', () {
      expect(updatePercent(0), 0);
      expect(updatePercent(0.456), 45);
      expect(updatePercent(0.996), 99);
      expect(updatePercent(1), 100);
    });
  });

  group('formatClock and formatReleaseDate', () {
    test('clock is HH:mm with a leading zero', () {
      expect(formatClock(DateTime(2027, 1, 20, 7, 3)), '07:03');
      expect(formatClock(DateTime(2027, 1, 20, 14, 32)), '14:32');
    });

    test('release date is d MMM yyyy in local time', () {
      expect(formatReleaseDate(DateTime(2027, 1, 20, 12)), '20 Jan 2027');
      expect(formatReleaseDate(DateTime(2026, 12, 3, 12)), '3 Dec 2026');
    });
  });
}
