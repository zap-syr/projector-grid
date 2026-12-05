import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/core/services/easynt_service.dart';
import 'package:projector_grid/features/workspace/domain/easynt_configure_rules.dart';
import 'package:projector_grid/features/workspace/domain/easynt_device.dart';

import '../helpers/easynt_fake_device.dart';

/// A non-ASCII letter, built from its code so the file stays ASCII.
final _eAcute = String.fromCharCode(0xe9);

EasyntConfigureCheck _check({
  bool setUp = false,
  String currentName = 'FAKE01',
  String? name,
  String login = '',
  String password = '',
  String currentLogin = '',
  String currentPassword = '',
}) => checkEasyntConfigure(
  setUp: setUp,
  currentName: currentName,
  name: name ?? currentName,
  login: login,
  password: password,
  currentLogin: currentLogin,
  currentPassword: currentPassword,
);

void main() {
  group('validateEasyntName', () {
    test('1 to 8 of A-Z, 0-9, - and . is valid', () {
      for (final n in ['A', 'STAGE-L', 'LEFT.01', 'ABCDEFGH', '12345678']) {
        expect(validateEasyntName(n, currentName: 'FAKE01'), isNull, reason: n);
      }
    });

    test('empty is refused', () {
      expect(validateEasyntName('', currentName: 'FAKE01'), 'Enter a name');
    });

    test('9 characters are too long when the current name is short', () {
      expect(
        validateEasyntName('ABCDEFGHI', currentName: 'FAKE01'),
        'Up to 8 characters',
      );
    });

    test('a current name of 9 or more keeps its own length as the limit', () {
      expect(validateEasyntName('ABCDEFGHI', currentName: 'XXXXXXXXX'), isNull);
      expect(
        validateEasyntName('ABCDEFGHIJ', currentName: 'XXXXXXXXX'),
        'Up to 9 characters',
      );
      expect(
        validateEasyntName('ABCDEFGHIJKL', currentName: 'XXXXXXXXXXX'),
        'Up to 11 characters',
      );
    });

    test('a space, an underscore or a non-ASCII letter is refused', () {
      for (final n in ['A B', 'A_B', 'A${_eAcute}B', 'A:B', 'A/B']) {
        expect(
          validateEasyntName(n, currentName: 'FAKE01'),
          'Use A-Z, 0-9, - and . only',
          reason: n,
        );
      }
    });

    test('lower case is refused when the current name has none', () {
      expect(
        validateEasyntName('Stage', currentName: 'FAKE01'),
        'Use A-Z, 0-9, - and . only',
      );
    });

    test('lower case is allowed when the current name has some', () {
      expect(validateEasyntName('Stage', currentName: 'Fake01'), isNull);
      expect(validateEasyntName('STAGE', currentName: 'fake'), isNull);
      expect(
        validateEasyntName('St age', currentName: 'Fake01'),
        'Use letters, digits, - and . only',
      );
    });

    test('an unchanged name is valid whatever it holds', () {
      expect(validateEasyntName('my name', currentName: 'my name'), isNull);
      expect(validateEasyntName('', currentName: ''), isNull);
    });
  });

  group('easyntNameHelp', () {
    test('the rule for a unit with an upper-case name', () {
      expect(easyntNameHelp('FAKE01'), 'Up to 8 characters: A-Z, 0-9, - and .');
    });

    test('lower case is named when the current name has some', () {
      expect(
        easyntNameHelp('Fake01'),
        'Up to 8 characters: A-Z, a-z, 0-9, - and .',
      );
    });

    test('a longer current name sets the limit', () {
      expect(
        easyntNameHelp('PROJECTOR1'),
        'Up to 10 characters: A-Z, 0-9, - and .',
      );
      expect(
        easyntNameHelp('Projector1'),
        'Up to 10 characters: A-Z, a-z, 0-9, - and .',
      );
    });

    test('says what validateEasyntName accepts', () {
      // The limit in the help is the limit the check enforces.
      for (final current in ['FAKE01', 'Fake01', 'PROJECTOR1', '']) {
        final limit = RegExp(r'Up to (\d+)')
            .firstMatch(easyntNameHelp(current))!
            .group(1)!;
        final ok = 'A' * int.parse(limit);
        expect(validateEasyntName(ok, currentName: current), isNull);
        expect(
          validateEasyntName('${ok}A', currentName: current),
          'Up to $limit characters',
        );
      }
    });
  });

  group('validateEasyntLogin', () {
    test('up to 16 printable characters without a colon is valid', () {
      expect(validateEasyntLogin('admin1'), isNull);
      expect(validateEasyntLogin('0123456789ABCDEF'), isNull);
      expect(validateEasyntLogin('a b~!'), isNull);
    });

    test('17 characters are too long', () {
      expect(validateEasyntLogin('0123456789ABCDEFG'), 'Up to 16 characters');
    });

    test('a colon is refused', () {
      expect(validateEasyntLogin('a:b'), 'A colon is not allowed');
    });

    test('non-ASCII and control characters are refused', () {
      expect(validateEasyntLogin('caf$_eAcute'), 'Use printable ASCII only');
      expect(validateEasyntLogin('a\tb'), 'Use printable ASCII only');
    });

    test('a space at the start or the end is refused, one inside is fine', () {
      const message = 'No spaces at the start or end of the login';
      expect(validateEasyntLogin(' admin'), message);
      expect(validateEasyntLogin('admin '), message);
      expect(validateEasyntLogin(' '), message);
      expect(validateEasyntLogin('ad min'), isNull);
    });

    test('the current login follows the same space rule', () {
      final c = _check(setUp: true, name: 'X', currentLogin: 'admin ');
      expect(c.currentLoginError, 'No spaces at the start or end of the login');
      expect(c.canConfigure, isFalse);
    });

    test('empty has no format problem (required is checked elsewhere)', () {
      expect(validateEasyntLogin(''), isNull);
    });
  });

  group('validateEasyntPassword', () {
    test('up to 16 printable characters is valid, a colon included', () {
      expect(validateEasyntPassword('secret:1'), isNull);
      expect(validateEasyntPassword('0123456789ABCDEF'), isNull);
    });

    test('17 characters are too long', () {
      expect(
        validateEasyntPassword('0123456789ABCDEFG'),
        'Up to 16 characters',
      );
    });

    test('non-ASCII is refused', () {
      expect(
        validateEasyntPassword('p${String.fromCharCode(0xe4)}ss'),
        'Use printable ASCII only',
      );
    });
  });

  group('checkEasyntConfigure, not set up', () {
    test('needs both a login and a password', () {
      final none = _check();
      expect(none.loginError, 'Enter a login');
      expect(none.passwordError, 'Enter a password');
      expect(none.canConfigure, isFalse);

      expect(_check(login: 'admin1').passwordError, 'Enter a password');
      expect(_check(password: 'secret1').loginError, 'Enter a login');
    });

    test('is valid with both, and sends no current account', () {
      final c = _check(login: 'admin1', password: 'secret1');
      expect(c.canConfigure, isTrue);
      expect(c.currentAccount, isNull);
      expect(c.newAccount!.id, 'admin1');
      expect(c.newAccount!.password, 'secret1');
      expect(c.newName, isNull);
    });

    test('a changed name is sent, an unchanged one is not', () {
      expect(_check(name: 'STAGE', login: 'a', password: 'b').newName, 'STAGE');
      expect(_check(login: 'a', password: 'b').newName, isNull);
    });

    test('an invalid name blocks Configure', () {
      final c = _check(name: 'bad name', login: 'a', password: 'b');
      expect(c.nameError, isNotNull);
      expect(c.canConfigure, isFalse);
    });

    test('the current login fields are not looked at', () {
      final c = _check(login: 'a', password: 'b', currentLogin: 'x:y');
      expect(c.currentLoginError, isNull);
      expect(c.canConfigure, isTrue);
    });
  });

  group('checkEasyntConfigure, set up', () {
    test('needs the current login', () {
      final c = _check(setUp: true, name: 'STAGE');
      expect(c.currentLoginError, 'Enter the current login');
      expect(c.canConfigure, isFalse);
    });

    test('an empty current password is allowed', () {
      final c = _check(setUp: true, name: 'STAGE', currentLogin: 'admin1');
      expect(c.currentPasswordError, isNull);
      expect(c.canConfigure, isTrue);
      expect(c.currentAccount!.id, 'admin1');
      expect(c.currentAccount!.password, '');
    });

    test('nothing changes with the same name and no new account', () {
      final c = _check(setUp: true, currentLogin: 'admin1');
      expect(c.hasChange, isFalse);
      expect(c.canConfigure, isFalse);
    });

    test('a new account alone is a change, the name stays null', () {
      final c = _check(
        setUp: true,
        currentLogin: 'admin1',
        login: 'new1',
        password: 'pw1',
      );
      expect(c.canConfigure, isTrue);
      expect(c.newName, isNull);
      expect(c.newAccount!.id, 'new1');
    });

    test('a new account is both or none', () {
      final onlyLogin = _check(
        setUp: true,
        name: 'STAGE',
        currentLogin: 'admin1',
        login: 'new1',
      );
      expect(onlyLogin.passwordError, 'Enter a password');
      expect(onlyLogin.canConfigure, isFalse);

      final onlyPassword = _check(
        setUp: true,
        name: 'STAGE',
        currentLogin: 'admin1',
        password: 'pw1',
      );
      expect(onlyPassword.loginError, 'Enter a login');
      expect(onlyPassword.canConfigure, isFalse);
    });

    test('both new fields empty keep the account', () {
      final c = _check(setUp: true, name: 'STAGE', currentLogin: 'admin1');
      expect(c.newAccount, isNull);
      expect(c.newName, 'STAGE');
      expect(c.canConfigure, isTrue);
    });

    test('the current login follows the login rules', () {
      expect(
        _check(setUp: true, name: 'X', currentLogin: 'a:b').currentLoginError,
        'A colon is not allowed',
      );
      expect(
        _check(
          setUp: true,
          name: 'X',
          currentLogin: 'a',
          currentPassword: '0123456789ABCDEFG',
        ).currentPasswordError,
        'Up to 16 characters',
      );
    });
  });

  group('easyntSetOutcomeMessage', () {
    String msg(
      EasyntSetStatus status, {
      bool setUp = false,
      bool accountSent = false,
      String? code,
    }) => easyntSetOutcomeMessage(
      EasyntSetAttempt(status: status, code: code),
      setUp: setUp,
      accountSent: accountSent,
    );

    test('rejected after an account change on a set-up unit', () {
      expect(
        msg(EasyntSetStatus.rejected, setUp: true, accountSent: true),
        'Account change not supported by this projector.',
      );
    });

    test('the unit now has an account', () {
      expect(
        msg(EasyntSetStatus.accountNowSetUp),
        'This projector already has an account now. Close and scan again.',
      );
    });

    test('rejected without an account change', () {
      expect(
        msg(EasyntSetStatus.rejected, setUp: true),
        'The projector refused the change. Check the current login.',
      );
      expect(
        msg(EasyntSetStatus.rejected, accountSent: true),
        'The projector refused the change.',
      );
    });

    test('the other outcomes', () {
      expect(
        msg(EasyntSetStatus.unknownCode, code: '7'),
        'The projector answered with error code 7.',
      );
      expect(
        msg(EasyntSetStatus.noAck),
        'No answer from the projector. It may have applied the change: scan '
        'again to check.',
      );
      expect(
        msg(EasyntSetStatus.notFound),
        'The projector did not answer, so nothing was sent.',
      );
    });
  });

  group('easyntThrownMessage', () {
    test('prefixes the message and keeps the stack out', () {
      expect(
        easyntThrownMessage(const FormatException('x')),
        startsWith('Could not send: '),
      );
      expect(
        easyntThrownMessage(UnsupportedError('Setting an FMP box')),
        'Could not send: Setting an FMP box',
      );
      expect(
        easyntThrownMessage(ArgumentError('needs a login')),
        'Could not send: needs a login',
      );
    });
  });

  group('easyntStillReports', () {
    EasyntDevice fresh({
      String name = 'FAKE01',
      EasyntAccountStatus status = EasyntAccountStatus.setUp,
    }) => easyntFakeDevice(name: name, status: status);

    test('null when what was asked for shows in the reply', () {
      expect(
        easyntStillReports(
          fresh(name: 'STAGE'),
          requestedName: 'STAGE',
          accountSent: true,
          wasSetUp: false,
        ),
        isNull,
      );
    });

    test('names the old name', () {
      expect(
        easyntStillReports(
          fresh(),
          requestedName: 'STAGE',
          accountSent: false,
          wasSetUp: true,
        ),
        'the name FAKE01',
      );
    });

    test('names a missing account only for a unit that had none', () {
      final notSetUp = fresh(status: EasyntAccountStatus.notSetUp);
      expect(
        easyntStillReports(
          notSetUp,
          requestedName: null,
          accountSent: true,
          wasSetUp: false,
        ),
        'no account',
      );
      expect(
        easyntStillReports(
          notSetUp,
          requestedName: null,
          accountSent: true,
          wasSetUp: true,
        ),
        isNull,
      );
    });

    test('joins both', () {
      expect(
        easyntStillReports(
          fresh(status: EasyntAccountStatus.notSetUp),
          requestedName: 'STAGE',
          accountSent: true,
          wasSetUp: false,
        ),
        'the name FAKE01 and no account',
      );
    });
  });

  group('easyntConfigureLogText', () {
    test('says what changed without any account value', () {
      final text = easyntConfigureLogText(
        device: easyntFakeDevice(),
        newName: 'STAGE',
        accountSent: true,
        wasSetUp: false,
        result: 'applied',
      );
      expect(text, contains('PT-FAKE1'));
      expect(text, contains('192.168.0.250'));
      expect(text, contains('B8:20:8E:00:00:F2'));
      expect(text, contains('rename FAKE01 -> STAGE'));
      expect(text, contains('account set'));
      expect(text, endsWith('applied'));
    });

    test('the network change is named with the other changes', () {
      final text = easyntConfigureLogText(
        device: easyntFakeDevice(),
        newName: 'STAGE',
        accountSent: false,
        wasSetUp: true,
        result: 'applied',
        networkText: 'IP 192.168.0.250 -> 192.168.0.20',
      );
      expect(text, contains('rename FAKE01 -> STAGE, IP 192.168.0.250'));
      expect(text, endsWith('-> 192.168.0.20: applied'));
    });

    test('an account change on a set-up unit reads changed', () {
      final text = easyntConfigureLogText(
        device: easyntFakeDevice(status: EasyntAccountStatus.setUp),
        newName: null,
        accountSent: true,
        wasSetUp: true,
        result: 'refused',
      );
      expect(text, contains('account changed'));
      expect(text, isNot(contains('rename')));
    });
  });
}
