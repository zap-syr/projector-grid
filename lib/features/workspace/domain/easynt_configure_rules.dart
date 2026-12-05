/// Pure rules behind the Configure projector dialog: what the projector
/// accepts for a name and an account, what a set of field values means for
/// the SET to send, and the text of every outcome. The dialog only calls these.
library;

import 'dart:io';

import '../../../core/services/easynt_service.dart';
import 'easynt_device.dart';
import 'easynt_packets.dart';
import 'easynt_table.dart';

/// The longest name, login and password the projector stores. A current name
/// that is already longer keeps its own length as the limit.
const int kEasyntNameMaxLength = 8;
const int kEasyntLoginMaxLength = 16;
const int kEasyntPasswordMaxLength = 16;

final RegExp _upperName = RegExp(r'^[A-Z0-9.\-]+$');
final RegExp _anyCaseName = RegExp(r'^[A-Za-z0-9.\-]+$');
final RegExp _printableAscii = RegExp(r'^[\x20-\x7E]*$');
final RegExp _lowerLetter = RegExp('[a-z]');

/// The longest name [currentName]'s unit takes.
int easyntNameLimit(String currentName) =>
    currentName.length > kEasyntNameMaxLength
    ? currentName.length
    : kEasyntNameMaxLength;

/// Whether the unit takes lower case: only when its own name already has some.
bool easyntNameAllowsLower(String currentName) =>
    _lowerLetter.hasMatch(currentName);

/// The message for a [name] the projector would not take, or null. A name
/// that equals [currentName] is always fine: it is not sent.
///
/// The projector takes `A-Z`, `0-9`, `-` and `.`. Lower case is allowed only
/// when the current name already has some, so the unit's own choice is kept.
String? validateEasyntName(String name, {required String currentName}) {
  if (name == currentName) return null;
  if (name.isEmpty) return 'Enter a name';
  final limit = easyntNameLimit(currentName);
  final lowerAllowed = easyntNameAllowsLower(currentName);
  if (!(lowerAllowed ? _anyCaseName : _upperName).hasMatch(name)) {
    return lowerAllowed
        ? 'Use letters, digits, - and . only'
        : 'Use A-Z, 0-9, - and . only';
  }
  if (name.length > limit) return 'Up to $limit characters';
  return null;
}

/// The standing help line under the name field: the rule
/// [validateEasyntName] enforces for a unit whose name is [currentName].
String easyntNameHelp(String currentName) {
  final limit = easyntNameLimit(currentName);
  final letters = easyntNameAllowsLower(currentName) ? 'A-Z, a-z' : 'A-Z';
  return 'Up to $limit characters: $letters, 0-9, - and .';
}

/// The message for a [login] that cannot be sent, or null. Empty is not a
/// format problem: whether it is required depends on the unit.
///
/// The login travels in an encrypted fixed-size block and is hashed as
/// `login:password:nonce`, so a colon in it is refused.
String? validateEasyntLogin(String login) {
  if (!_printableAscii.hasMatch(login)) return 'Use printable ASCII only';
  if (login.contains(':')) return 'A colon is not allowed';
  // An edge space is invisible in a field and would lock the unit behind a
  // login nobody can read back.
  if (login.startsWith(' ') || login.endsWith(' ')) {
    return 'No spaces at the start or end of the login';
  }
  if (login.length > kEasyntLoginMaxLength) {
    return 'Up to $kEasyntLoginMaxLength characters';
  }
  return null;
}

/// Like [validateEasyntLogin] for a password; a colon is fine here.
String? validateEasyntPassword(String password) {
  if (!_printableAscii.hasMatch(password)) return 'Use printable ASCII only';
  if (password.length > kEasyntPasswordMaxLength) {
    return 'Up to $kEasyntPasswordMaxLength characters';
  }
  return null;
}

/// What the dialog's fields add up to: every field's problem (shown once the
/// field was edited) and the SET arguments they mean.
class EasyntConfigureCheck {
  const EasyntConfigureCheck({
    this.nameError,
    this.loginError,
    this.passwordError,
    this.currentLoginError,
    this.currentPasswordError,
    this.newName,
    this.newAccount,
    this.currentAccount,
    required this.hasChange,
  });

  final String? nameError;
  final String? loginError;
  final String? passwordError;
  final String? currentLoginError;
  final String? currentPasswordError;

  /// Null when the name is unchanged: no rename is sent.
  final String? newName;

  /// Null when no new account is asked for.
  final EasyntAccount? newAccount;

  /// The login a set-up unit is authenticated with; null for a unit that is
  /// not set up (the SET packet then uses the built-in service account).
  final EasyntAccount? currentAccount;

  /// Whether sending would change anything.
  final bool hasChange;

  bool get valid =>
      nameError == null &&
      loginError == null &&
      passwordError == null &&
      currentLoginError == null &&
      currentPasswordError == null;

  bool get canConfigure => valid && hasChange;
}

/// Checks the field values of a unit that is [setUp] (has an account) or not.
///
/// Not set up: the new login and password are the point and both required.
/// Set up: the current login is required (the unit cannot be reached without
/// it); a new account is optional, both fields or none.
EasyntConfigureCheck checkEasyntConfigure({
  required bool setUp,
  required String currentName,
  required String name,
  required String login,
  required String password,
  required String currentLogin,
  required String currentPassword,
}) {
  final accountAsked = login.isNotEmpty || password.isNotEmpty;
  final accountRequired = !setUp || accountAsked;
  final loginError = login.isNotEmpty
      ? validateEasyntLogin(login)
      : accountRequired
      ? 'Enter a login'
      : null;
  final passwordError = password.isNotEmpty
      ? validateEasyntPassword(password)
      : accountRequired
      ? 'Enter a password'
      : null;

  final nameError = validateEasyntName(name, currentName: currentName);
  final newName = name == currentName ? null : name;
  final newAccount = login.isNotEmpty && password.isNotEmpty
      ? EasyntAccount(id: login, password: password)
      : null;

  String? currentLoginError;
  String? currentPasswordError;
  EasyntAccount? currentAccount;
  if (setUp) {
    currentLoginError = currentLogin.isEmpty
        ? 'Enter the current login'
        : validateEasyntLogin(currentLogin);
    currentPasswordError = validateEasyntPassword(currentPassword);
    currentAccount = EasyntAccount(id: currentLogin, password: currentPassword);
  }

  return EasyntConfigureCheck(
    nameError: nameError,
    loginError: loginError,
    passwordError: passwordError,
    currentLoginError: currentLoginError,
    currentPasswordError: currentPasswordError,
    newName: newName,
    newAccount: newAccount,
    currentAccount: currentAccount,
    hasChange: !setUp || newName != null || newAccount != null,
  );
}

/// The footer line for a SET that did not apply. [setUp]: the unit had an
/// account; [accountSent]: the SET carried a new one.
String easyntSetOutcomeMessage(
  EasyntSetAttempt attempt, {
  required bool setUp,
  required bool accountSent,
}) => switch (attempt.status) {
  EasyntSetStatus.rejected =>
    setUp && accountSent
        ? 'Account change not supported by this projector.'
        : setUp
        ? 'The projector refused the change. Check the current login.'
        : 'The projector refused the change.',
  EasyntSetStatus.unknownCode =>
    'The projector answered with error code ${attempt.code}.',
  EasyntSetStatus.noAck =>
    'No answer from the projector. It may have applied the change: scan '
        'again to check.',
  EasyntSetStatus.notFound =>
    'The projector did not answer, so nothing was sent.',
  EasyntSetStatus.accountNowSetUp =>
    'This projector already has an account now. Close and scan again.',
  EasyntSetStatus.applied => 'Applied',
};

/// The footer line for a SET that threw: no stack, and nothing that could
/// carry a login or password.
String easyntThrownMessage(Object error) =>
    'Could not send: ${_thrownDetail(error)}';

/// The footer line for the check after an applied SET that threw: the change
/// went in, only the look at the unit failed.
String easyntCheckFailedMessage(Object error) =>
    'Applied, but the check failed: ${_thrownDetail(error)}';

String _thrownDetail(Object error) => switch (error) {
  SocketException e =>
    (e.osError?.message ?? '').isNotEmpty ? e.osError!.message : e.message,
  UnsupportedError e => e.message ?? '',
  ArgumentError e => '${e.message}',
  _ => '$error',
};

/// What a fresh reply after an applied SET still shows that was changed
/// ("the name OLD", "no account"), or null when it shows everything that was
/// asked for. A set-up unit given a new account stays set up, so that cannot
/// be checked.
String? easyntStillReports(
  EasyntDevice fresh, {
  required String? requestedName,
  required bool accountSent,
  required bool wasSetUp,
}) {
  final parts = [
    if (requestedName != null && fresh.name != requestedName)
      'the name ${fresh.name}',
    if (accountSent &&
        !wasSetUp &&
        fresh.accountStatus == EasyntAccountStatus.notSetUp)
      'no account',
  ];
  return parts.isEmpty ? null : parts.join(' and ');
}

/// Why a unit seen again does not match what was asked for.
String easyntMismatchMessage(String still) =>
    'The projector answered OK but still reports $still.';

/// Said for a unit that answered OK and has not answered a scan since.
const String kEasyntNotSeenMessage =
    'Applied, but the projector has not answered a scan yet. Scan again in a '
    'few seconds.';

/// The event log line of one SET: which unit, what was asked for (never a
/// login or password) and how it ended.
String easyntConfigureLogText({
  required EasyntDevice device,
  required String? newName,
  required bool accountSent,
  required bool wasSetUp,
  required String result,
  String? networkText,
}) {
  final changes = [
    if (newName != null) 'rename ${device.name} -> $newName',
    if (accountSent) wasSetUp ? 'account changed' : 'account set',
    ?networkText,
  ].join(', ');
  final unit =
      '${device.model} (${device.ipAddress ?? 'no IP'}, '
      '${formatMac(device.mac)})';
  return 'Configure $unit: $changes: $result';
}
