import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/core/services/easynt_service.dart';
import 'package:projector_grid/features/workspace/domain/easynt_bulk_rules.dart';
import 'package:projector_grid/features/workspace/domain/easynt_device.dart';
import 'package:projector_grid/features/workspace/domain/easynt_packets.dart';

import '../helpers/easynt_fake_device.dart';

EasyntDevice _new(int i, {String name = 'FAKE01'}) => easyntFakeDevice(
  mac: 'B8208E0000${i.toString().padLeft(2, '0')}',
  name: name,
);

EasyntDevice _set(int i, {String name = 'FAKE01'}) => easyntFakeDevice(
  mac: 'B8208E0000${i.toString().padLeft(2, '0')}',
  name: name,
  status: EasyntAccountStatus.setUp,
);

EasyntBulkCheck _check(
  List<EasyntDevice> devices, {
  String pattern = '',
  String start = '1',
  String login = '',
  String password = '',
  String currentLogin = '',
  String currentPassword = '',
}) => checkEasyntBulk(
  devices: devices,
  pattern: pattern,
  start: start,
  login: login,
  password: password,
  currentLogin: currentLogin,
  currentPassword: currentPassword,
);

EasyntSetAttempt _attempt(EasyntSetStatus status, {String? code}) =>
    EasyntSetAttempt(status: status, code: code);

EasyntBulkJob _job({
  EasyntDevice? device,
  String? newName,
  EasyntAccount? newAccount,
}) => EasyntBulkJob(
  device: device ?? _new(1),
  newName: newName,
  newAccount: newAccount,
);

const _account = EasyntAccount(id: 'zq7login', password: 'zq7secret');

void main() {
  group('title and subtitle', () {
    test('the title counts the units', () {
      expect(easyntBulkTitle(1), 'Configure 1 projector');
      expect(easyntBulkTitle(4), 'Configure 4 projectors');
    });

    test('the subtitle says how the selection splits', () {
      expect(
        easyntBulkSubtitle([_new(1), _new(2)]),
        'Selected, all not set up',
      );
      expect(easyntBulkSubtitle([_set(1), _set(2)]), 'Selected, all set up');
      expect(
        easyntBulkSubtitle([_new(1), _new(2), _set(3)]),
        'Selected, 2 not set up, 1 set up',
      );
      expect(easyntBulkSubtitle([_set(1), _set(2)]), 'Selected, all set up');
    });
  });

  group('start number', () {
    test('a whole number from 0 to 9999', () {
      expect(parseEasyntStartNumber('0'), 0);
      expect(parseEasyntStartNumber('1'), 1);
      expect(parseEasyntStartNumber('9999'), 9999);
      expect(parseEasyntStartNumber('007'), 7);
    });

    test('anything else is refused', () {
      expect(parseEasyntStartNumber(''), isNull);
      expect(parseEasyntStartNumber('-1'), isNull);
      expect(parseEasyntStartNumber('10000'), isNull);
      expect(parseEasyntStartNumber('1.5'), isNull);
      expect(parseEasyntStartNumber('a'), isNull);
      expect(parseEasyntStartNumber(' 1'), isNull);
    });
  });

  group('pattern expansion', () {
    test('every {n} counts up from the start', () {
      expect(expandEasyntNamePattern('PJ{n}', 3), 'PJ3');
      expect(expandEasyntNamePattern('{n}-{n}', 12), '12-12');
      expect(expandEasyntNamePattern('PJ', 3), 'PJ');
    });

    test('units get start, start + 1, ... in order', () {
      final check = _check([_new(1), _new(2), _new(3)], pattern: 'PJ{n}');
      expect(
        [for (final u in check.units) u.resultingName],
        ['PJ1', 'PJ2', 'PJ3'],
      );
      expect([for (final u in check.units) u.newName], ['PJ1', 'PJ2', 'PJ3']);

      final from7 = _check([_new(1), _new(2)], pattern: 'PJ{n}', start: '7');
      expect([for (final u in from7.units) u.resultingName], ['PJ7', 'PJ8']);
    });

    test('an empty pattern keeps every name and sends no rename', () {
      final check = _check([_new(1, name: 'ONE'), _new(2, name: 'TWO')]);
      expect([for (final u in check.units) u.resultingName], ['ONE', 'TWO']);
      expect([for (final u in check.units) u.newName], [null, null]);
      expect(check.patternError, isNull);
      expect(check.startError, isNull);
    });

    test('a name equal to the unit\'s own is not sent', () {
      final check = _check([_set(1, name: 'PJ1'), _set(2)], pattern: 'PJ{n}');
      expect(check.units[0].newName, isNull);
      expect(check.units[1].newName, 'PJ2');
    });
  });

  group('pattern validation', () {
    test('several units need {n}', () {
      final check = _check([_new(1), _new(2)], pattern: 'STAGE');
      expect(check.patternError, 'Add {n} so each name is different');
      expect(check.canConfigure, isFalse);
    });

    test('one unit may do without {n}', () {
      final check = _check(
        [_new(1)],
        pattern: 'STAGE',
        login: 'a',
        password: 'b',
      );
      expect(check.patternError, isNull);
      expect(check.canConfigure, isTrue);
    });

    test('every resulting name is checked for its own unit', () {
      // Lower case only where the unit's own name has some.
      final check = _check(
        [_new(1, name: 'Stage1'), _new(2)],
        pattern: 'pj{n}',
        login: 'a',
        password: 'b',
      );
      expect(check.units[0].nameError, isNull);
      expect(check.units[1].nameError, 'Use A-Z, 0-9, - and . only');
      expect(check.invalidUnits.length, 1);
      expect(check.canConfigure, isFalse);
    });

    test('a name over eight characters is refused, a long own name keeps '
        'its length', () {
      final check = _check([
        _new(1, name: 'ABCDEFGHIJ'),
        _new(2),
      ], pattern: 'ABCDEFGH{n}');
      expect(check.units[0].nameError, isNull);
      expect(check.units[1].nameError, 'Up to 8 characters');
    });

    test('the example text of the board is not a valid name', () {
      final check = _check([_new(1), _new(2)], pattern: 'Stage {n}');
      expect(check.units[0].nameError, isNotNull);
    });

    test('the problem line names the reason and how many units', () {
      final one = _check([_new(1)], pattern: 'a b');
      expect(one.nameProblem, 'Use A-Z, 0-9, - and . only');
      final two = _check([_new(1), _new(2)], pattern: 'a {n}');
      expect(two.nameProblem, 'Use A-Z, 0-9, - and . only (2 projectors)');
      expect(_check([_new(1)], pattern: 'PJ').nameProblem, isNull);
    });

    test('the count is of the units with the first reason only', () {
      // pjlong99 has lower case; pjlong100 is also too long for a unit whose
      // own name has lower case.
      final mixed = _check(
        [_new(1), _new(2, name: 'abc')],
        pattern: 'pjlong{n}',
        start: '99',
      );
      expect(mixed.units[0].nameError, 'Use A-Z, 0-9, - and . only');
      expect(mixed.units[1].nameError, 'Up to 8 characters');
      expect(mixed.nameProblem, 'Use A-Z, 0-9, - and . only (1 projector)');

      final three = _check(
        [_new(1), _new(2), _new(3)],
        pattern: 'PJLONG{n}',
        start: '99',
      );
      // PJLONG99 is 8 characters, PJLONG100 and PJLONG101 are 9.
      expect(three.invalidUnits, hasLength(2));
      expect(three.nameProblem, 'Up to 8 characters (2 projectors)');
    });

    test('the start number is checked only with a pattern', () {
      expect(_check([_new(1)], start: 'x').startError, isNull);
      expect(
        _check([_new(1)], pattern: 'PJ{n}', start: 'x').startError,
        'Enter a number from 0 to 9999',
      );
      expect(
        _check([_new(1)], pattern: 'PJ{n}', start: '10000').startError,
        'Enter a number from 0 to 9999',
      );
      expect(
        _check([_new(1)], pattern: 'PJ{n}', start: '0').startError,
        isNull,
      );
    });

    test('a bad start number blames no unit', () {
      final check = _check([_new(1), _new(2)], pattern: 'PJ{n}', start: '');
      expect(check.invalidUnits, isEmpty);
      expect(check.valid, isFalse);
    });
  });

  group('help line', () {
    test('names the range the pattern makes for several units', () {
      expect(
        easyntBulkPatternHelp(pattern: 'ST{n}', start: '4', count: 5),
        'Names: ST4 to ST8',
      );
      expect(
        easyntBulkPatternHelp(pattern: 'SCREEN{n}', start: '1', count: 24),
        'Names: SCREEN1 to SCREEN24',
      );
      expect(
        easyntBulkPatternHelp(pattern: 'ST{n}', start: '1', count: 2),
        'Names: ST1 to ST2',
      );
    });

    test('one unit gets its single name, not a range', () {
      expect(
        easyntBulkPatternHelp(pattern: 'ST{n}', start: '1', count: 1),
        'Renames to ST1',
      );
    });

    test('an empty pattern keeps the names, for any number of units', () {
      expect(
        easyntBulkPatternHelp(pattern: '', start: '1', count: 4),
        'Names stay as they are',
      );
      expect(
        easyntBulkPatternHelp(pattern: '', start: '1', count: 1),
        'Names stay as they are',
      );
    });

    test('a bad start number falls back to 1', () {
      expect(
        easyntBulkPatternHelp(pattern: 'ST{n}', start: '', count: 2),
        'Names: ST1 to ST2',
      );
    });

    test('a pattern without {n} for several units asks for it', () {
      expect(
        easyntBulkPatternHelp(pattern: 'STAGE', start: '1', count: 3),
        'Add {n} to number the names',
      );
    });
  });

  group('canReview (UI-R-67)', () {
    test('invalid generated names do not hold Review back, Configure is', () {
      final check = _check(
        [_new(1), _new(2)],
        pattern: 'ABCDEFGH{n}',
        login: 'zq7login',
        password: 'zq7secret',
      );
      expect(check.invalidUnits, hasLength(2));
      expect(check.canReview, isTrue);
      expect(check.canConfigure, isFalse);
    });

    test('valid fields: Review and Configure agree', () {
      final check = _check(
        [_new(1), _new(2)],
        pattern: 'PJ{n}',
        login: 'zq7login',
        password: 'zq7secret',
      );
      expect(check.canReview, isTrue);
      expect(check.canConfigure, isTrue);
    });

    test('a missing required login holds it back', () {
      final check = _check([_new(1), _new(2)], pattern: 'PJ{n}');
      expect(check.canReview, isFalse);
      final noPassword = _check([_new(1)], login: 'zq7login');
      expect(noPassword.canReview, isFalse);
    });

    test('a missing current login holds it back', () {
      final check = _check(
        [_new(1), _set(2)],
        login: 'zq7login',
        password: 'zq7secret',
      );
      expect(check.canReview, isFalse);
      final ok = _check(
        [_new(1), _set(2)],
        login: 'zq7login',
        password: 'zq7secret',
        currentLogin: 'zq7current',
        currentPassword: 'zq7oldpass',
      );
      expect(ok.canReview, isTrue);
    });

    test('a pattern format error and a bad start number hold it back', () {
      final noN = _check(
        [_new(1), _new(2)],
        pattern: 'STAGE',
        login: 'zq7login',
        password: 'zq7secret',
      );
      expect(noN.canReview, isFalse);
      final badStart = _check(
        [_new(1), _new(2)],
        pattern: 'PJ{n}',
        start: '',
        login: 'zq7login',
        password: 'zq7secret',
      );
      expect(badStart.canReview, isFalse);
    });

    test('nothing to change holds it back', () {
      final check = _check(
        [_set(1), _set(2)],
        currentLogin: 'zq7current',
        currentPassword: 'zq7oldpass',
      );
      expect(check.canReview, isFalse);
    });
  });

  group('review wording (UI-R-67)', () {
    test('the selection under the bar', () {
      expect(easyntBulkReviewDescription([_new(1), _new(2)]), 'all not set up');
      expect(easyntBulkReviewDescription([_set(1), _set(2)]), 'all set up');
      expect(easyntBulkReviewDescription([_new(1)]), 'not set up');
      expect(easyntBulkReviewDescription([_set(1)]), 'set up');
      expect(
        easyntBulkReviewDescription([_new(1), _new(2), _set(3)]),
        '2 not set up, 1 set up',
      );
      expect(
        easyntBulkReviewDescription([_new(1), _new(2)], showing: 1),
        'all not set up, showing 1',
      );
    });

    test('the subtitle on the review step', () {
      expect(
        kEasyntBulkReviewSubtitle,
        'Review: nothing is sent until you press Configure',
      );
    });
  });

  group('account fields by selection', () {
    test('all not set up: login and password required, no current login', () {
      final check = _check([_new(1), _new(2)]);
      expect(check.anyNotSetUp, isTrue);
      expect(check.anySetUp, isFalse);
      expect(check.loginError, 'Enter a login');
      expect(check.passwordError, 'Enter a password');
      expect(check.currentLoginError, isNull);
      expect(check.currentAccount, isNull);
      expect(check.canConfigure, isFalse);

      final ok = _check([_new(1), _new(2)], login: 'a', password: 'b');
      expect(ok.canConfigure, isTrue);
      expect(ok.newAccount!.id, 'a');
    });

    test('all set up: the current login is required, the new one optional', () {
      final check = _check([_set(1), _set(2)], pattern: 'PJ{n}');
      expect(check.loginError, isNull);
      expect(check.passwordError, isNull);
      expect(check.currentLoginError, 'Enter the current login');
      expect(check.canConfigure, isFalse);

      final ok = _check(
        [_set(1), _set(2)],
        pattern: 'PJ{n}',
        currentLogin: 'cur',
      );
      expect(ok.canConfigure, isTrue);
      expect(ok.currentAccount!.id, 'cur');
      expect(ok.newAccount, isNull);
    });

    test('all set up: a new account needs both fields', () {
      final half = _check(
        [_set(1)],
        pattern: 'PJ1',
        currentLogin: 'cur',
        login: 'a',
      );
      expect(half.passwordError, 'Enter a password');
      expect(half.canConfigure, isFalse);
    });

    test('mixed: both the new and the current login are required', () {
      final check = _check([_new(1), _set(2)]);
      expect(check.loginError, 'Enter a login');
      expect(check.currentLoginError, 'Enter the current login');
      final ok = _check(
        [_new(1), _set(2)],
        login: 'a',
        password: 'b',
        currentLogin: 'cur',
      );
      expect(ok.canConfigure, isTrue);
    });

    test('login and password follow the single-unit rules', () {
      expect(
        _check([_new(1)], login: 'a:b', password: 'p').loginError,
        'A colon is not allowed',
      );
      expect(
        _check([_new(1)], login: 'a', password: 'x' * 17).passwordError,
        'Up to 16 characters',
      );
      expect(
        _check([_set(1)], currentLogin: 'a:b').currentLoginError,
        'A colon is not allowed',
      );
    });
  });

  group('nothing to change', () {
    test('all set up, names kept, no account: nothing to send', () {
      final check = _check([_set(1), _set(2)], currentLogin: 'cur');
      expect(check.valid, isTrue);
      expect(check.hasChange, isFalse);
      expect(check.canConfigure, isFalse);
    });

    test('a rename, or a new account, is a change', () {
      expect(
        _check([_set(1)], pattern: 'PJ{n}', currentLogin: 'cur').hasChange,
        isTrue,
      );
      expect(
        _check(
          [_set(1)],
          currentLogin: 'cur',
          login: 'a',
          password: 'b',
        ).hasChange,
        isTrue,
      );
    });

    test('a not set up unit is always a change (it needs an account)', () {
      expect(_check([_new(1)]).hasChange, isTrue);
    });

    test('a pattern that gives every unit its own name changes nothing', () {
      final check = _check(
        [_set(1, name: 'PJ1'), _set(2, name: 'PJ2')],
        pattern: 'PJ{n}',
        currentLogin: 'cur',
      );
      expect(check.hasChange, isFalse);
      expect(check.jobs.where((j) => !j.noChange), isEmpty);
    });
  });

  group('jobs', () {
    test('one job per ticked unit, in order, with the right account', () {
      final check = _check(
        [_new(1), _set(2), _set(3, name: 'PJ3')],
        pattern: 'PJ{n}',
        login: 'a',
        password: 'b',
        currentLogin: 'cur',
        currentPassword: 'pw',
      );
      final jobs = check.jobs;
      expect(jobs.length, 3);
      expect(jobs[0].device.mac, _new(1).mac);
      expect(jobs[0].newName, 'PJ1');
      expect(jobs[0].newAccount!.id, 'a');
      expect(jobs[0].currentAccount, isNull);
      expect(jobs[1].newName, 'PJ2');
      expect(jobs[1].currentAccount!.id, 'cur');
      expect(jobs[1].currentAccount!.password, 'pw');
      // Its name is its own: only the account goes.
      expect(jobs[2].newName, isNull);
      expect(jobs[2].newAccount!.id, 'a');
    });

    test('a set up unit with nothing to change gets a job with no change', () {
      final check = _check(
        [_new(1), _set(2, name: 'PJ2')],
        pattern: 'PJ{n}',
        login: 'a',
        password: 'b',
        currentLogin: 'cur',
      );
      // The account goes to both: the set up unit keeps a job.
      expect(check.jobs.length, 2);

      final renameOnly = _check(
        [_set(1, name: 'PJ1'), _set(2)],
        pattern: 'PJ{n}',
        currentLogin: 'cur',
      );
      expect(
        [
          for (final j in renameOnly.jobs)
            if (!j.noChange) j.device.mac,
        ],
        [_set(2).mac],
      );
    });

    test('names kept: no job carries a rename', () {
      final check = _check([_new(1), _new(2)], login: 'a', password: 'b');
      expect([for (final j in check.jobs) j.newName], [null, null]);
    });
  });

  group('row outcome after the SET', () {
    test('code 0 waits for the check', () {
      final row = easyntRowAfterSet(_job(), _attempt(EasyntSetStatus.applied));
      expect(row.stage, EasyntRowStage.checking);
      expect(row.outcome, isNull);
      expect(row.finished, isFalse);
    });

    test('a refusal is Failed with the reason', () {
      final row = easyntRowAfterSet(
        _job(device: _set(1), newAccount: _account),
        _attempt(EasyntSetStatus.rejected, code: '3'),
      );
      expect(row.outcome, EasyntRowOutcome.failed);
      expect(row.detail, 'Account change not supported by this projector.');
      // A refusal changed nothing.
      expect(row.maybeChanged, isFalse);
    });

    test('an unknown code is Failed and says the code', () {
      final row = easyntRowAfterSet(
        _job(),
        _attempt(EasyntSetStatus.unknownCode, code: '7'),
      );
      expect(row.outcome, EasyntRowOutcome.failed);
      expect(row.detail, 'The projector answered with error code 7.');
      expect(row.maybeChanged, isTrue);
    });

    test('no answer is a Response timeout', () {
      final row = easyntRowAfterSet(_job(), _attempt(EasyntSetStatus.noAck));
      expect(row.outcome, EasyntRowOutcome.responseTimeout);
      expect(row.maybeChanged, isTrue);
    });

    test('a unit that did not answer the probe is Not found, nothing sent', () {
      final row = easyntRowAfterSet(_job(), _attempt(EasyntSetStatus.notFound));
      expect(row.outcome, EasyntRowOutcome.notFound);
      expect(row.maybeChanged, isFalse);
    });

    test('a unit with an account now says what to do', () {
      final row = easyntRowAfterSet(
        _job(),
        _attempt(EasyntSetStatus.accountNowSetUp),
      );
      expect(row.outcome, EasyntRowOutcome.hasAccountNow);
      expect(
        row.detail,
        'Close and scan again, then configure it with the login it has now.',
      );
      expect(row.maybeChanged, isFalse);
    });

    test('a thrown error is Failed, with no stack and no credentials', () {
      final row = easyntRowAfterThrow(ArgumentError('Bad value'));
      expect(row.outcome, EasyntRowOutcome.failed);
      expect(row.detail, 'Could not send: Bad value');
    });

    test('Not sent is neutral and sent nothing', () {
      const row = EasyntRowState.notSent();
      expect(row.outcome, EasyntRowOutcome.notSent);
      expect(row.finished, isTrue);
      expect(row.maybeChanged, isFalse);
    });
  });

  group('row outcome after the check', () {
    test('seen with the requested name: Configured', () {
      final job = _job(newName: 'PJ1');
      final fresh = _new(1, name: 'PJ1');
      final row = easyntRowAfterCheck(job, fresh);
      expect(row.outcome, EasyntRowOutcome.configured);
      expect(row.fresh, same(fresh));
    });

    test('seen with another name: Not confirmed, says which', () {
      final row = easyntRowAfterCheck(
        _job(newName: 'PJ1'),
        _new(1, name: 'OLD'),
      );
      expect(row.outcome, EasyntRowOutcome.notConfirmed);
      expect(
        row.detail,
        'The projector answered OK but still reports the name OLD.',
      );
      expect(row.fresh, isNull);
    });

    test('an account sent to a unit that still has none: Not confirmed', () {
      final row = easyntRowAfterCheck(_job(newAccount: _account), _new(1));
      expect(row.outcome, EasyntRowOutcome.notConfirmed);
      expect(row.detail, contains('no account'));
    });

    test('an account sent to a unit that is now set up: Configured', () {
      final row = easyntRowAfterCheck(_job(newAccount: _account), _set(1));
      expect(row.outcome, EasyntRowOutcome.configured);
    });

    test('never seen: Not confirmed', () {
      final row = easyntRowAfterCheck(_job(newName: 'PJ1'), null);
      expect(row.outcome, EasyntRowOutcome.notConfirmed);
      expect(
        row.detail,
        'Applied, but the projector has not answered a scan yet. Scan again '
        'in a few seconds.',
      );
    });

    test('a stopped check says so', () {
      final row = easyntRowAfterCheck(_job(), null, stopped: true);
      expect(row.outcome, EasyntRowOutcome.notConfirmed);
      expect(row.detail, contains('checking was stopped'));
    });
  });

  group('labels', () {
    test('every outcome has its badge text', () {
      expect(
        {for (final o in EasyntRowOutcome.values) o: easyntRowLabel(o)},
        {
          EasyntRowOutcome.configured: 'Configured',
          EasyntRowOutcome.notConfirmed: 'Not confirmed',
          EasyntRowOutcome.responseTimeout: 'Response timeout',
          EasyntRowOutcome.failed: 'Failed',
          EasyntRowOutcome.notFound: 'Not found',
          EasyntRowOutcome.hasAccountNow: 'Has an account now',
          EasyntRowOutcome.notSent: 'Not sent',
          EasyntRowOutcome.noChange: 'No change',
        },
      );
    });
  });

  group('retry and result', () {
    final rows = <EasyntRowState>[
      easyntRowAfterCheck(_job(), _new(1)),
      easyntRowAfterSet(_job(), _attempt(EasyntSetStatus.noAck)),
      easyntRowAfterSet(_job(), _attempt(EasyntSetStatus.rejected, code: '3')),
      easyntRowAfterSet(_job(), _attempt(EasyntSetStatus.notFound)),
      easyntRowAfterCheck(_job(), null),
      easyntRowAfterSet(_job(), _attempt(EasyntSetStatus.accountNowSetUp)),
      const EasyntRowState.notSent(),
    ];

    test('Retry failed covers everything but done and has an account', () {
      expect(
        [for (final r in rows) easyntRowRetryable(r)],
        [false, true, true, true, true, false, true],
      );
      expect(easyntRetryCount(rows), 5);
    });

    test('rows still in a stage are not retryable', () {
      expect(easyntRowRetryable(const EasyntRowState.waiting()), isFalse);
      expect(easyntRowRetryable(const EasyntRowState.sending()), isFalse);
      expect(easyntRowRetryable(const EasyntRowState.checking()), isFalse);
    });

    test('counts the configured rows', () {
      expect(easyntConfiguredCount(rows), 1);
      expect(easyntConfiguredCount(const []), 0);
    });

    test('the result carries the confirmed devices and asks for a rescan '
        'when a SET went out unconfirmed', () {
      final result = easyntBulkResultOf(rows);
      expect(result.devices.length, 1);
      expect(result.rescan, isTrue);
    });

    test('all confirmed: no rescan', () {
      final result = easyntBulkResultOf([
        easyntRowAfterCheck(_job(), _new(1)),
        easyntRowAfterCheck(_job(), _new(2)),
      ]);
      expect(result.devices.length, 2);
      expect(result.rescan, isFalse);
    });

    test('refused, not found and not sent rows ask for no rescan', () {
      final result = easyntBulkResultOf([
        easyntRowAfterSet(
          _job(),
          _attempt(EasyntSetStatus.rejected, code: '3'),
        ),
        easyntRowAfterSet(_job(), _attempt(EasyntSetStatus.notFound)),
        const EasyntRowState.notSent(),
      ]);
      expect(result.devices, isEmpty);
      expect(result.rescan, isFalse);
    });

    test('a unit that has an account now asks for a rescan', () {
      final result = easyntBulkResultOf([
        easyntRowAfterSet(_job(), _attempt(EasyntSetStatus.accountNowSetUp)),
      ]);
      expect(result.rescan, isTrue);
    });

    group('the logins the result hands on', () {
      final given = _job(device: _new(1), newAccount: _account);
      final nameOnly = _job(device: _set(2), newName: 'PJ2');

      test('a confirmed unit that was given a login hands it on', () {
        final result = easyntBulkResultOf(
          [easyntRowAfterCheck(given, _set(1))],
          jobs: [given],
        );
        expect(result.accounts.keys, [_new(1).mac.toUpperCase()]);
        expect(result.accounts.values.single.id, 'zq7login');
        expect(result.accounts.values.single.password, 'zq7secret');
        expect(result.uncertain, isEmpty);
      });

      test('a confirmed rename alone hands on no login', () {
        final result = easyntBulkResultOf(
          [easyntRowAfterCheck(nameOnly, _set(2, name: 'PJ2'))],
          jobs: [nameOnly],
        );
        expect(result.accounts, isEmpty);
        expect(result.uncertain, isEmpty);
      });

      test('a unit that was not seen again is uncertain, not confirmed', () {
        final result = easyntBulkResultOf(
          [easyntRowAfterCheck(given, null)],
          jobs: [given],
        );
        expect(result.accounts, isEmpty);
        expect(result.uncertain, {_new(1).mac.toUpperCase()});
      });

      test('a refused SET changed nothing: nothing is uncertain', () {
        final result = easyntBulkResultOf(
          [
            easyntRowAfterSet(
              given,
              _attempt(EasyntSetStatus.rejected, code: '3'),
            ),
          ],
          jobs: [given],
        );
        expect(result.accounts, isEmpty);
        expect(result.uncertain, isEmpty);
      });

      test('without the jobs nothing is handed on', () {
        final result = easyntBulkResultOf([
          easyntRowAfterCheck(given, _set(1)),
        ]);
        expect(result.accounts, isEmpty);
        expect(result.uncertain, isEmpty);
      });
    });
  });

  group('retry decision', () {
    EasyntDevice fresh(EasyntBulkJob job, {String? name, bool? setUp}) =>
        easyntFakeDevice(
          mac: job.device.mac,
          name: name ?? job.device.name,
          status: (setUp ?? job.wasSetUp)
              ? EasyntAccountStatus.setUp
              : EasyntAccountStatus.notSetUp,
        );

    final notConfirmed = easyntRowAfterCheck(_job(), null);
    final timeout = easyntRowAfterSet(_job(), _attempt(EasyntSetStatus.noAck));

    test('only a row that may already have the change is checked first', () {
      expect(easyntRetryFirst(notConfirmed), EasyntRetryFirst.check);
      expect(easyntRetryFirst(timeout), EasyntRetryFirst.check);
      for (final status in [
        EasyntSetStatus.rejected,
        EasyntSetStatus.unknownCode,
        EasyntSetStatus.notFound,
      ]) {
        expect(
          easyntRetryFirst(easyntRowAfterSet(_job(), _attempt(status))),
          EasyntRetryFirst.set,
          reason: '$status',
        );
      }
      expect(
        easyntRetryFirst(const EasyntRowState.notSent()),
        EasyntRetryFirst.set,
      );
    });

    test('Not confirmed is written again only when the reply shows the old '
        'state', () {
      final job = _job(newName: 'PJ1');
      expect(easyntRetryVerdict(job, notConfirmed, fresh(job)).sendSet, isTrue);
      final reset = _job(newAccount: _account);
      expect(
        easyntRetryVerdict(reset, notConfirmed, fresh(reset)).sendSet,
        isTrue,
      );

      // A set-up unit sent only an account shows nothing either way.
      final accountOnly = _job(device: _set(1), newAccount: _account);
      final same = easyntRetryVerdict(
        accountOnly,
        notConfirmed,
        fresh(accountOnly),
      );
      expect(same.sendSet, isFalse);

      final unseen = easyntRetryVerdict(job, notConfirmed, null);
      expect(unseen.sendSet, isFalse);
      expect(unseen.row!.outcome, EasyntRowOutcome.notConfirmed);

      final done = easyntRetryVerdict(
        job,
        notConfirmed,
        fresh(job, name: 'PJ1'),
      );
      expect(done.sendSet, isFalse);
      expect(done.row!.outcome, EasyntRowOutcome.configured);
    });

    test('a timeout whose reply shows the new name is Configured', () {
      final job = _job(newName: 'PJ1');
      final v = easyntRetryVerdict(job, timeout, fresh(job, name: 'PJ1'));
      expect(v.sendSet, isFalse);
      expect(v.row!.outcome, EasyntRowOutcome.configured);
      expect(v.row!.fresh!.name, 'PJ1');
    });

    test('a reset unit that now shows an account is Configured', () {
      final job = _job(newAccount: _account);
      final v = easyntRetryVerdict(job, timeout, fresh(job, setUp: true));
      expect(v.row!.outcome, EasyntRowOutcome.configured);
    });

    test('a timeout whose reply shows the old name is written again', () {
      final job = _job(newName: 'PJ1');
      expect(easyntRetryVerdict(job, timeout, fresh(job)).sendSet, isTrue);
    });

    test('a timeout of a reset unit that is still not set up is written '
        'again', () {
      final job = _job(newAccount: _account);
      expect(easyntRetryVerdict(job, timeout, fresh(job)).sendSet, isTrue);
    });

    test('a set-up unit sent only an account cannot be told: no SET, the '
        'row says why', () {
      final job = _job(device: _set(1), newAccount: _account);
      final v = easyntRetryVerdict(job, timeout, fresh(job));
      expect(v.sendSet, isFalse);
      expect(v.row!.outcome, EasyntRowOutcome.responseTimeout);
      expect(v.row!.detail, kEasyntRetryUndecidedMessage);
      expect(
        kEasyntRetryUndecidedMessage,
        'Could not tell whether the new login was applied. Try the new and '
        'the old login on the projector.',
      );
    });

    test('a timeout whose unit is not seen stays a timeout, no SET', () {
      final v = easyntRetryVerdict(_job(newName: 'PJ1'), timeout, null);
      expect(v.sendSet, isFalse);
      expect(v.row!.outcome, EasyntRowOutcome.responseTimeout);
    });
  });

  group('rescan over every attempt', () {
    test('a row that ever may have changed keeps the rescan when its last '
        'attempt was a refusal', () {
      final refused = easyntRowAfterSet(
        _job(),
        _attempt(EasyntSetStatus.rejected, code: '3'),
      );
      expect(easyntBulkResultOf([refused]).rescan, isFalse);
      expect(easyntBulkResultOf([refused], touched: {0}).rescan, isTrue);
    });

    test('a confirmed row needs no rescan whatever it went through', () {
      final done = easyntRowAfterCheck(_job(), _new(1));
      final result = easyntBulkResultOf([done], touched: {0});
      expect(result.rescan, isFalse);
      expect(result.devices, hasLength(1));
    });
  });

  group('log text', () {
    test('a row logs its label and reason, nothing else', () {
      final row = easyntRowAfterSet(
        _job(device: _set(1), newAccount: _account),
        _attempt(EasyntSetStatus.rejected, code: '3'),
      );
      expect(
        easyntRowLogResult(row),
        'Failed: Account change not supported by this projector.',
      );
      expect(
        easyntRowLogResult(easyntRowAfterCheck(_job(), _new(1))),
        'Configured',
      );
    });
  });

  group('QA-060: every ticked unit has a row', () {
    test('a unit with nothing to change is a job that says so', () {
      final check = _check(
        [_set(1, name: 'PJ1'), _set(2), _new(3, name: 'PJ3')],
        pattern: 'PJ{n}',
        login: '',
        password: '',
        currentLogin: 'cur',
      );
      expect(
        [for (final j in check.jobs) j.device.mac],
        [_set(1).mac, _set(2).mac, _new(3).mac],
      );
      expect([for (final j in check.jobs) j.noChange], [true, false, false]);
      expect(check.changeCount, 2);
    });

    test('a not set up unit always has a change, a set up one with a new '
        'account too', () {
      final withAccount = _check(
        [_set(1, name: 'PJ1')],
        pattern: 'PJ{n}',
        login: 'a',
        password: 'b',
        currentLogin: 'cur',
      );
      expect(withAccount.jobs.single.noChange, isFalse);
      expect(_check([_new(1)]).jobs.single.noChange, isFalse);
    });

    test('nothing to change anywhere: every job is no change, the count is 0 '
        'and Configure is held back', () {
      final check = _check(
        [_set(1, name: 'PJ1'), _set(2, name: 'PJ2')],
        pattern: 'PJ{n}',
        currentLogin: 'cur',
      );
      expect(check.jobs.every((j) => j.noChange), isTrue);
      expect(check.changeCount, 0);
      expect(check.canConfigure, isFalse);
    });

    test('names kept: the count is the not set up units, plus all of them '
        'when an account is asked for', () {
      expect(_check([_set(1), _new(2)], currentLogin: 'cur').changeCount, 1);
      expect(
        _check(
          [_set(1), _set(2)],
          currentLogin: 'cur',
          login: 'a',
          password: 'b',
        ).changeCount,
        2,
      );
    });

    test('the count of jobs that get a change', () {
      expect(
        easyntBulkChangeCount([
          _job(),
          _job(device: _set(2)),
          _job(device: _set(3), newName: 'PJ3'),
        ]),
        2,
      );
    });

    test('No change is a finished, neutral row: sent nothing, nothing to '
        'retry, no rescan', () {
      const row = EasyntRowState.noChange();
      expect(row.finished, isTrue);
      expect(row.outcome, EasyntRowOutcome.noChange);
      expect(row.maybeChanged, isFalse);
      expect(easyntRowLabel(EasyntRowOutcome.noChange), 'No change');
      expect(easyntRowRetryable(row), isFalse);
      expect(easyntRetryCount([row, row]), 0);
      expect(easyntConfiguredCount([row]), 0);
      final result = easyntBulkResultOf([
        row,
        easyntRowAfterCheck(_job(), _new(1)),
      ]);
      expect(result.rescan, isFalse);
      expect(result.devices, hasLength(1));
    });
  });

  group('UI-R-70 and the wording rules', () {
    test('a row with an account now tells to scan with the login it has '
        'now', () {
      final row = easyntRowAfterSet(
        _job(),
        _attempt(EasyntSetStatus.accountNowSetUp),
      );
      expect(
        row.detail,
        'Close and scan again, then configure it with the login it has now.',
      );
    });

    test('UI-R-72: the current login card names the set-up units', () {
      expect(
        easyntBulkLoginSubtitle(setUp: 1, total: 3),
        'The login the set up projector uses now',
      );
      expect(
        easyntBulkLoginSubtitle(setUp: 2, total: 24),
        'The login the 2 set up projectors use now',
      );
      // Every unit is set up: the card is for all of them.
      expect(
        easyntBulkLoginSubtitle(setUp: 3, total: 3),
        'The login these projectors use now',
      );
      expect(
        easyntBulkLoginSubtitle(setUp: 1, total: 1),
        'The login this projector uses now',
      );
    });

    test('UI-R-75: one unit is not "all"', () {
      expect(easyntBulkSubtitle([_new(1)]), 'Selected, not set up');
      expect(easyntBulkSubtitle([_set(1)]), 'Selected, set up');
      expect(
        easyntBulkSubtitle([_new(1), _new(2)]),
        'Selected, all not set up',
      );
    });

    test('UI-R-75: one unit with a pattern without {n} shows the name, and '
        'the start number is not used', () {
      expect(
        easyntBulkPatternHelp(pattern: 'STAGE-L', start: '1', count: 1),
        'Renames to STAGE-L',
      );
      expect(
        easyntBulkPatternHelp(pattern: 'PJ{n}', start: '4', count: 1),
        'Renames to PJ4',
      );
      expect(easyntPatternUsesStart('STAGE-L'), isFalse);
      expect(easyntPatternUsesStart(''), isFalse);
      expect(easyntPatternUsesStart('PJ{n}'), isTrue);
    });

    test('UI-R-75: a start number nobody uses is not an error', () {
      final check = _check([_new(1)], pattern: 'STAGE-L', start: '');
      expect(check.startError, isNull);
      expect(check.units.single.newName, 'STAGE-L');
      final counted = _check([_new(1), _new(2)], pattern: 'ST{n}', start: '');
      expect(counted.startError, 'Enter a number from 0 to 9999');
    });

    test('UI-R-74: the name rules of the strictest unit', () {
      expect(
        easyntBulkNameRules([_new(1), _new(2)]),
        'Names: 1 to 8 characters, A-Z, 0-9, - and .',
      );
      // Lower case only when every unit already has some.
      expect(
        easyntBulkNameRules([_new(1, name: 'abc'), _new(2, name: 'Stage')]),
        'Names: 1 to 8 characters, A-Z, a-z, 0-9, - and .',
      );
      expect(
        easyntBulkNameRules([_new(1, name: 'abc'), _new(2)]),
        'Names: 1 to 8 characters, A-Z, 0-9, - and .',
      );
      // A name already longer than 8 keeps its own length for that unit; the
      // shortest limit rules.
      expect(
        easyntBulkNameRules([
          _new(1, name: 'HALLNORTHSTAGE01'),
          _new(2, name: 'HALLNORTHSTAGE02'),
        ]),
        'Names: 1 to 16 characters, A-Z, 0-9, - and .',
      );
      expect(
        easyntBulkNameRules([_new(1, name: 'HALLNORTHSTAGE01'), _new(2)]),
        'Names: 1 to 8 characters, A-Z, 0-9, - and .',
      );
    });
  });
}
