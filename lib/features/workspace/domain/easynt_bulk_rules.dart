/// Pure rules behind the bulk Configure dialog and its result: what a name
/// pattern turns into per unit, which fields a selection needs, the SET each
/// unit gets, and how every SET and the confirming discovery map to a result
/// row. The dialogs only call these.
library;

import 'dart:math' as math;

import '../../../core/services/easynt_service.dart';
import 'easynt_bulk_network_rules.dart';
import 'easynt_configure_rules.dart';
import 'easynt_device.dart';
import 'easynt_network_rules.dart';
import 'easynt_packets.dart';

/// The start number runs from 0 to this.
const int kEasyntStartMax = 9999;

final RegExp _startDigits = RegExp(r'^[0-9]{1,4}$');

/// `Configure 4 projectors`, or `Configure 1 projector`.
String easyntBulkTitle(int count) =>
    count == 1 ? 'Configure 1 projector' : 'Configure $count projectors';

/// The line under the title of the form: how the selection splits by
/// account.
String easyntBulkSubtitle(Iterable<EasyntDevice> devices) =>
    'Selected, ${_selectionSplit(devices)}';

/// The line under the title of the review step.
const String kEasyntBulkReviewSubtitle =
    'Review: nothing is sent until you press Configure';

/// The dim text after the count in the review's bar: how the selection splits
/// by account, and `, showing K` while a filter hides some rows.
String easyntBulkReviewDescription(
  Iterable<EasyntDevice> devices, {
  int? showing,
}) {
  final split = _selectionSplit(devices);
  return showing == null ? split : '$split, showing $showing';
}

String _selectionSplit(Iterable<EasyntDevice> devices) {
  final setUp = devices
      .where((d) => d.accountStatus == EasyntAccountStatus.setUp)
      .length;
  final total = devices.length;
  // "All" of one unit would read as if more were meant.
  if (setUp == 0) return total == 1 ? 'not set up' : 'all not set up';
  if (setUp == total) return total == 1 ? 'set up' : 'all set up';
  return '${total - setUp} not set up, $setUp set up';
}

/// The Current login card's line: when the selection holds units that are not
/// set up it names the [setUp] units the card is for (they are the only ones
/// that need a current login); when every unit is set up the card is for all
/// of them.
String easyntBulkLoginSubtitle({required int setUp, required int total}) {
  if (setUp == total) {
    return total == 1
        ? 'The login this projector uses now'
        : 'The login these projectors use now';
  }
  return setUp == 1
      ? 'The login the set up projector uses now'
      : 'The login the $setUp set up projectors use now';
}

/// The name rules for the whole selection, for the pattern's info tooltip:
/// the shortest limit of its units, and lower case only when every unit
/// already has some (what [validateEasyntName] enforces for the strictest).
String easyntBulkNameRules(Iterable<EasyntDevice> devices) {
  final limit = devices.map((d) => easyntNameLimit(d.name)).reduce(math.min);
  final lower = devices.every((d) => easyntNameAllowsLower(d.name));
  return 'Names: 1 to $limit characters, '
      '${lower ? 'A-Z, a-z' : 'A-Z'}, 0-9, - and .';
}

/// Whether [pattern] counts up from the start number: a pattern without
/// `{n}` names every unit the same, so the start number is not used.
bool easyntPatternUsesStart(String pattern) => pattern.contains('{n}');

/// The start number a field holds, or null when it is not a whole number
/// from 0 to [kEasyntStartMax].
int? parseEasyntStartNumber(String text) {
  if (!_startDigits.hasMatch(text)) return null;
  return int.parse(text);
}

/// [pattern] with every `{n}` replaced by [number].
String expandEasyntNamePattern(String pattern, int number) =>
    pattern.replaceAll('{n}', '$number');

/// The help line under the pattern row: the first and the last name [pattern]
/// makes for [count] units (`Names: SCREEN1 to SCREEN24`), so the whole range
/// is one short line. One unit gets its single name, an empty pattern keeps
/// the names, and a pattern that does not count up for several units is asked
/// for its `{n}`.
String easyntBulkPatternHelp({
  required String pattern,
  required String start,
  required int count,
}) {
  if (pattern.isEmpty) return 'Names stay as they are';
  final first = parseEasyntStartNumber(start) ?? 1;
  if (count == 1) {
    return 'Renames to ${expandEasyntNamePattern(pattern, first)}';
  }
  if (!easyntPatternUsesStart(pattern)) return 'Add {n} to number the names';
  return 'Names: ${expandEasyntNamePattern(pattern, first)} to '
      '${expandEasyntNamePattern(pattern, first + count - 1)}';
}

/// One selected unit and what the pattern makes of its name.
class EasyntBulkUnit {
  const EasyntBulkUnit({
    required this.device,
    required this.resultingName,
    required this.newName,
    required this.nameError,
    this.newIp,
    this.addressIssues = const [],
    this.networkChange,
    this.gatewayKept = false,
  });

  final EasyntDevice device;

  /// The name the unit will have: its own when names are kept.
  final String resultingName;

  /// Null when no rename is sent for this unit (names kept, or the pattern
  /// gives the name it has).
  final String? newName;

  /// Why the projector would not take [resultingName], or null.
  final String? nameError;

  /// The address the unit gets from `Assign new IP addresses`, which may be
  /// the one it has; null when addresses are not assigned (or none was made).
  final String? newIp;

  /// What the new address runs into, errors first.
  final List<EasyntRowIssue> addressIssues;

  /// What the unit's SET carries for the network; null when nothing about its
  /// address, mask or gateway changes.
  final EasyntNetworkChange? networkChange;

  /// The unit keeps the gateway it has (none was typed).
  final bool gatewayKept;

  bool get setUp => device.accountStatus == EasyntAccountStatus.setUp;

  /// Everything wrong with the unit's row in Review: a refused name first (it
  /// is an error), then the address problems.
  List<EasyntRowIssue> get problems => [
    if (nameError != null) EasyntRowIssue(EasyntIssueTone.error, nameError!),
    ...addressIssues,
  ];

  /// The row cannot be sent as it is.
  bool get blocks => problems.any((p) => p.tone == EasyntIssueTone.error);

  /// The new address is the one the unit has: nothing to show but the address.
  bool get keepsIp => newIp != null && newIp == device.ipAddress;
}

/// How many of [jobs] get a SET: the rest have nothing to change.
int easyntBulkChangeCount(Iterable<EasyntBulkJob> jobs) =>
    jobs.where((j) => !j.noChange).length;

/// What a SET is asked to do to one unit.
class EasyntBulkJob {
  const EasyntBulkJob({
    required this.device,
    this.newName,
    this.newAccount,
    this.currentAccount,
    this.network,
    this.gatewayKept = false,
  });

  final EasyntDevice device;

  /// Null when the name stays.
  final String? newName;

  /// Null when no account is written.
  final EasyntAccount? newAccount;

  /// The login a set-up unit is authenticated with; null for a unit that is
  /// not set up.
  final EasyntAccount? currentAccount;

  /// The static address, mask and gateway the unit is set to; null when the
  /// network stays. DNS 1 and 2 are the unit's own, sent back as they are.
  final EasyntNetworkChange? network;

  /// [network]'s gateway is the unit's own (none was typed): the SET leaves
  /// the field to the unit's reply.
  final bool gatewayKept;

  bool get wasSetUp => device.accountStatus == EasyntAccountStatus.setUp;
  bool get accountSent => newAccount != null;

  /// The gateway the SET carries: null keeps the unit's own.
  String? get sentGateway => gatewayKept ? null : network?.gateway;

  /// Whether the SET moves the unit to another address.
  bool get movesIp => network != null && network!.ip != device.ipAddress;

  /// A set-up unit that keeps its name and gets no account or network change:
  /// nothing is sent to it, but the result still lists it.
  bool get noChange =>
      wasSetUp && newName == null && newAccount == null && network == null;
}

/// What the dialog's fields add up to for the selected units.
class EasyntBulkCheck {
  const EasyntBulkCheck({
    required this.units,
    this.patternError,
    this.startError,
    this.loginError,
    this.passwordError,
    this.currentLoginError,
    this.currentPasswordError,
    this.newAccount,
    this.currentAccount,
    required this.anySetUp,
    required this.anyNotSetUp,
    required this.hasChange,
    this.network,
  });

  final List<EasyntBulkUnit> units;

  /// What `Assign new IP addresses` makes of the selection; null while it is
  /// off (nothing about the network is checked or sent).
  final EasyntBulkNetworkCheck? network;

  final String? patternError;
  final String? startError;
  final String? loginError;
  final String? passwordError;
  final String? currentLoginError;
  final String? currentPasswordError;

  /// Null when no new account is asked for.
  final EasyntAccount? newAccount;

  /// The login the set-up units are authenticated with; null when no
  /// selected unit is set up.
  final EasyntAccount? currentAccount;

  /// Some selected unit has an account: the current login is needed.
  final bool anySetUp;

  /// Some selected unit has none: the new account is needed.
  final bool anyNotSetUp;

  /// Whether sending would change anything.
  final bool hasChange;

  /// The units whose name would not be taken.
  List<EasyntBulkUnit> get invalidUnits => [
    for (final u in units)
      if (u.nameError != null) u,
  ];

  /// The line that says why names do not work, or null: the first reason in
  /// table order, with how many units have exactly that reason when more than
  /// one unit is refused (the others may have a different reason).
  String? get nameProblem {
    final bad = invalidUnits;
    if (bad.isEmpty) return null;
    final first = bad.first.nameError!;
    if (bad.length == 1) return first;
    final count = bad.where((u) => u.nameError == first).length;
    return '$first ($count ${count == 1 ? 'projector' : 'projectors'})';
  }

  /// The units whose row blocks Configure: a refused name, or a new address
  /// that a found unit that is not selected has.
  List<EasyntBulkUnit> get blockedUnits => [
    for (final u in units)
      if (u.blocks) u,
  ];

  /// The units whose row has any problem, an error or only a warning.
  List<EasyntBulkUnit> get problemUnits => [
    for (final u in units)
      if (u.problems.isNotEmpty) u,
  ];

  /// How many rows only warn.
  int get warningCount => problemUnits.length - blockedUnits.length;

  /// Every field is usable. The names the pattern makes, and the addresses the
  /// range makes, may still be refused or taken: the review step shows which.
  bool get fieldsValid =>
      patternError == null &&
      startError == null &&
      loginError == null &&
      passwordError == null &&
      currentLoginError == null &&
      currentPasswordError == null &&
      (network?.valid ?? true);

  bool get valid => fieldsValid && blockedUnits.isEmpty;

  /// Whether the form can go on to the review: invalid generated names and
  /// addresses that are taken do not hold it back, the review is where they
  /// are listed.
  bool get canReview => fieldsValid && hasChange;

  bool get canConfigure => valid && hasChange;

  /// How many selected units are set up.
  int get setUpCount => units.where((u) => u.setUp).length;

  /// One job per ticked unit, in the units' order, so the result accounts for
  /// every unit picked. A unit with nothing to change (set up, name kept or
  /// already that name, no account) is a job with [EasyntBulkJob.noChange]:
  /// it gets no SET.
  List<EasyntBulkJob> get jobs => [
    for (final u in units)
      EasyntBulkJob(
        device: u.device,
        newName: u.newName,
        newAccount: newAccount,
        currentAccount: u.setUp ? currentAccount : null,
        network: u.networkChange,
        gatewayKept: u.gatewayKept,
      ),
  ];

  /// How many units get a SET: what `Configure N` counts.
  int get changeCount => easyntBulkChangeCount(jobs);
}

/// Checks the field values for [devices], the ticked units in table order.
///
/// A name pattern needs `{n}` with more than one unit, and every resulting
/// name has to pass [validateEasyntName] for its own unit. The new account is
/// required when some unit is not set up, optional (both or none) when all are
/// set up; the current login is required when some unit is set up.
EasyntBulkCheck checkEasyntBulk({
  required List<EasyntDevice> devices,
  required String pattern,
  required String start,
  required String login,
  required String password,
  required String currentLogin,
  required String currentPassword,
  EasyntBulkNetworkInput? network,
  EasyntBulkNetworkContext? networkContext,
}) {
  final keep = pattern.isEmpty;
  final first = parseEasyntStartNumber(start);
  // The start number only matters to a pattern that counts up.
  final usesStart = easyntPatternUsesStart(pattern);
  final startError = usesStart && first == null
      ? 'Enter a number from 0 to $kEasyntStartMax'
      : null;
  final patternError = !keep && devices.length > 1 && !pattern.contains('{n}')
      ? 'Add {n} so each name is different'
      : null;

  // The addresses are made in the units' order, the Review table's.
  final networkCheck = network == null
      ? null
      : checkEasyntBulkNetwork(
          input: network,
          devices: devices,
          context: networkContext!,
        );

  final units = <EasyntBulkUnit>[];
  for (var i = 0; i < devices.length; i++) {
    final device = devices[i];
    final newIp = networkCheck?.assigned[i];
    final addressIssues = networkCheck?.issues[i] ?? const <EasyntRowIssue>[];
    final change = networkCheck?.changes[i];
    final gatewayKept = network != null && network.gateway.isEmpty;
    // With no usable start number the names cannot be worked out: the start
    // message says so, and no unit is blamed for it.
    if (keep || (usesStart && first == null)) {
      units.add(
        EasyntBulkUnit(
          device: device,
          resultingName: device.name,
          newName: null,
          nameError: null,
          newIp: newIp,
          addressIssues: addressIssues,
          networkChange: change,
          gatewayKept: gatewayKept,
        ),
      );
      continue;
    }
    final name = expandEasyntNamePattern(pattern, (first ?? 0) + i);
    units.add(
      EasyntBulkUnit(
        device: device,
        resultingName: name,
        newName: name == device.name ? null : name,
        nameError: validateEasyntName(name, currentName: device.name),
        newIp: newIp,
        addressIssues: addressIssues,
        networkChange: change,
        gatewayKept: gatewayKept,
      ),
    );
  }

  final anySetUp = devices.any(
    (d) => d.accountStatus == EasyntAccountStatus.setUp,
  );
  final anyNotSetUp = devices.any(
    (d) => d.accountStatus != EasyntAccountStatus.setUp,
  );

  final accountAsked = login.isNotEmpty || password.isNotEmpty;
  final accountRequired = anyNotSetUp || accountAsked;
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
  final newAccount = login.isNotEmpty && password.isNotEmpty
      ? EasyntAccount(id: login, password: password)
      : null;

  String? currentLoginError;
  String? currentPasswordError;
  EasyntAccount? currentAccount;
  if (anySetUp) {
    currentLoginError = currentLogin.isEmpty
        ? 'Enter the current login'
        : validateEasyntLogin(currentLogin);
    currentPasswordError = validateEasyntPassword(currentPassword);
    currentAccount = EasyntAccount(id: currentLogin, password: currentPassword);
  }

  return EasyntBulkCheck(
    units: units,
    patternError: patternError,
    startError: startError,
    loginError: loginError,
    passwordError: passwordError,
    currentLoginError: currentLoginError,
    currentPasswordError: currentPasswordError,
    newAccount: newAccount,
    currentAccount: currentAccount,
    anySetUp: anySetUp,
    anyNotSetUp: anyNotSetUp,
    hasChange:
        anyNotSetUp ||
        units.any((u) => u.newName != null || u.networkChange != null) ||
        newAccount != null,
    network: networkCheck,
  );
}

/// How a row ended once it is finished.
enum EasyntRowOutcome {
  /// Code 0 and the fresh reply shows what was asked for.
  configured,

  /// Code 0, but the unit was not seen again or shows something else.
  notConfirmed,

  /// The SET went out and nothing answered.
  responseTimeout,

  /// Refused, an unknown code, or the SET could not be sent.
  failed,

  /// The unit did not answer the fresh probe; nothing was sent.
  notFound,

  /// The unit has an account now; nothing was sent.
  hasAccountNow,

  /// The run was stopped before this unit's turn.
  notSent,

  /// The unit was ticked but has nothing to change; nothing was sent.
  noChange,
}

/// Where a row is in a run.
enum EasyntRowStage { waiting, sending, checking, finished }

/// One row of the result: its stage, and once finished its outcome.
class EasyntRowState {
  const EasyntRowState._(
    this.stage, {
    this.outcome,
    this.detail,
    this.setStatus,
    this.fresh,
  });

  const EasyntRowState.waiting() : this._(EasyntRowStage.waiting);
  const EasyntRowState.sending() : this._(EasyntRowStage.sending);

  /// Code 0 came back; the verification pass has not seen the unit yet.
  const EasyntRowState.checking()
    : this._(EasyntRowStage.checking, setStatus: EasyntSetStatus.applied);

  const EasyntRowState.notSent()
    : this._(
        EasyntRowStage.finished,
        outcome: EasyntRowOutcome.notSent,
        detail: 'Stopped before this projector was reached.',
      );

  /// A unit with nothing to change: finished from the start, with no SET.
  const EasyntRowState.noChange()
    : this._(EasyntRowStage.finished, outcome: EasyntRowOutcome.noChange);

  final EasyntRowStage stage;
  final EasyntRowOutcome? outcome;

  /// What a tooltip says about the outcome; null when there is nothing to add.
  final String? detail;

  /// How the SET ended, when it got as far as an answer.
  final EasyntSetStatus? setStatus;

  /// The unit's fresh reply once it confirmed the row.
  final EasyntDevice? fresh;

  bool get finished => stage == EasyntRowStage.finished;

  /// The unit is at its new address but its gateway or a DNS reads other than
  /// what was sent: a model that keeps or normalises them, which a resend
  /// would not change.
  bool get otherNotShown => detail == kEasyntBulkOtherNotShownMessage;

  /// The unit may have changed without the row being settled: the SET was
  /// applied, was answered with a code nobody knows, or was not answered. A
  /// plain refusal changed nothing, and nothing was sent when it was not
  /// found or has an account now.
  bool get maybeChanged => switch (setStatus) {
    EasyntSetStatus.applied ||
    EasyntSetStatus.unknownCode ||
    EasyntSetStatus.noAck => true,
    _ => false,
  };
}

/// The row after [attempt]: waiting for the check when the unit said code 0,
/// finished with the reason otherwise.
EasyntRowState easyntRowAfterSet(EasyntBulkJob job, EasyntSetAttempt attempt) {
  if (attempt.status == EasyntSetStatus.applied) {
    return const EasyntRowState.checking();
  }
  final detail = easyntSetOutcomeMessage(
    attempt,
    setUp: job.wasSetUp,
    accountSent: job.accountSent,
  );
  final outcome = switch (attempt.status) {
    EasyntSetStatus.noAck => EasyntRowOutcome.responseTimeout,
    EasyntSetStatus.notFound => EasyntRowOutcome.notFound,
    EasyntSetStatus.accountNowSetUp => EasyntRowOutcome.hasAccountNow,
    _ => EasyntRowOutcome.failed,
  };
  return EasyntRowState._(
    EasyntRowStage.finished,
    outcome: outcome,
    detail: outcome == EasyntRowOutcome.hasAccountNow
        ? 'Close and scan again, then configure it with the login it has now.'
        : detail,
    setStatus: attempt.status,
  );
}

/// The row after a SET that threw: nothing is known about the unit.
EasyntRowState easyntRowAfterThrow(Object error) => EasyntRowState._(
  EasyntRowStage.finished,
  outcome: EasyntRowOutcome.failed,
  detail: easyntThrownMessage(error),
);

/// Said when the check was stopped before the unit answered.
const String kEasyntCheckStoppedMessage =
    'Applied, but checking was stopped before the projector answered a scan.';

/// Said when a unit is at its new address but its gateway or a DNS reads other
/// than what was sent (a model that keeps or normalises them). The move
/// counts, the row does not say it is fully as asked.
const String kEasyntBulkOtherNotShownMessage =
    'At the new address. Gateway or DNS not shown as set.';

/// The finished row of a unit whose SET was applied: [fresh] is its latest
/// reply from the verification pass, null when no round saw it. [stopped] says
/// the pass was cut short by the user.
///
/// A network change is judged as [easyntNetworkSeen] does for the single
/// dialog: a reply that is not at the new address (or still shows the old
/// settings) is not a confirmation, and one at the new IP and mask counts as
/// the move even when the gateway or a DNS reads differently (the row then
/// says so, and keeps the reply so the project card can follow).
EasyntRowState easyntRowAfterCheck(
  EasyntBulkJob job,
  EasyntDevice? fresh, {
  bool stopped = false,
}) {
  final net = job.network;
  if (fresh == null) {
    return EasyntRowState._(
      EasyntRowStage.finished,
      outcome: EasyntRowOutcome.notConfirmed,
      detail: stopped
          ? kEasyntCheckStoppedMessage
          : net != null
          ? easyntNetworkNotShownMessage(net, null)
          : kEasyntNotSeenMessage,
      setStatus: EasyntSetStatus.applied,
    );
  }
  final seen = net == null
      ? EasyntNetworkSeen.confirmed
      : easyntNetworkSeen(fresh, net, job.device);
  if (seen == EasyntNetworkSeen.notYet) {
    return EasyntRowState._(
      EasyntRowStage.finished,
      outcome: EasyntRowOutcome.notConfirmed,
      detail: easyntNetworkNotShownMessage(net!, fresh),
      setStatus: EasyntSetStatus.applied,
    );
  }
  final still = easyntStillReports(
    fresh,
    requestedName: job.newName,
    accountSent: job.accountSent,
    wasSetUp: job.wasSetUp,
  );
  if (still != null) {
    return EasyntRowState._(
      EasyntRowStage.finished,
      outcome: EasyntRowOutcome.notConfirmed,
      detail: easyntMismatchMessage(still),
      setStatus: EasyntSetStatus.applied,
      // At its new address all the same: the card may follow it.
      fresh: net != null ? fresh : null,
    );
  }
  if (seen == EasyntNetworkSeen.confirmedOtherSettings) {
    return EasyntRowState._(
      EasyntRowStage.finished,
      outcome: EasyntRowOutcome.notConfirmed,
      detail: kEasyntBulkOtherNotShownMessage,
      setStatus: EasyntSetStatus.applied,
      fresh: fresh,
    );
  }
  return EasyntRowState._(
    EasyntRowStage.finished,
    outcome: EasyntRowOutcome.configured,
    setStatus: EasyntSetStatus.applied,
    fresh: fresh,
  );
}

/// Whether the unit's reply [fresh] is not at the state [job] asked for:
/// the name or account it still reports, or the network settings it was not
/// seen with. The row then keeps what a write may still fix.
bool _showsOldState(EasyntBulkJob job, EasyntDevice fresh) {
  if (easyntStillReports(
        fresh,
        requestedName: job.newName,
        accountSent: job.accountSent,
        wasSetUp: job.wasSetUp,
      ) !=
      null) {
    return true;
  }
  final net = job.network;
  return net != null &&
      easyntNetworkSeen(fresh, net, job.device) == EasyntNetworkSeen.notYet;
}

/// The badge text of a finished row.
String easyntRowLabel(EasyntRowOutcome outcome) => switch (outcome) {
  EasyntRowOutcome.configured => 'Configured',
  EasyntRowOutcome.notConfirmed => 'Not confirmed',
  EasyntRowOutcome.responseTimeout => 'Response timeout',
  EasyntRowOutcome.failed => 'Failed',
  EasyntRowOutcome.notFound => 'Not found',
  EasyntRowOutcome.hasAccountNow => 'Has an account now',
  EasyntRowOutcome.notSent => 'Not sent',
  EasyntRowOutcome.noChange => 'No change',
};

/// Whether Retry failed runs this row again: everything that is neither done,
/// nor in need of a login the dialog does not have, nor without a change, nor
/// a unit already at its new address that shows another gateway or DNS (a
/// resend cannot change what it reports).
bool easyntRowRetryable(EasyntRowState row) => switch (row.outcome) {
  EasyntRowOutcome.failed ||
  EasyntRowOutcome.responseTimeout ||
  EasyntRowOutcome.notFound ||
  EasyntRowOutcome.notSent => true,
  EasyntRowOutcome.notConfirmed => !row.otherNotShown,
  _ => false,
};

/// What Retry failed does first with a row.
enum EasyntRetryFirst {
  /// Only look for the unit in a discovery: it may already have the change,
  /// so no SET goes out before it is seen.
  check,

  /// Send the SET again: nothing was written.
  set,
}

/// Said for a Response timeout unit that a check cannot settle.
const String kEasyntRetryUndecidedMessage =
    'Could not tell whether the new login was applied. Try the new and the '
    'old login on the projector.';

/// A unit that answered code 0 (Not confirmed) or did not answer (Response
/// timeout) may already have the change, so it is checked before anything is
/// written; every other retryable row never reached the unit.
EasyntRetryFirst easyntRetryFirst(EasyntRowState row) => switch (row.outcome) {
  EasyntRowOutcome.notConfirmed ||
  EasyntRowOutcome.responseTimeout => EasyntRetryFirst.check,
  _ => EasyntRetryFirst.set,
};

/// What a retry check decided for one row.
class EasyntRetryVerdict {
  const EasyntRetryVerdict.send() : row = null;
  const EasyntRetryVerdict.settled(EasyntRowState this.row);

  /// The finished row, or null when the SET has to go out again.
  final EasyntRowState? row;

  bool get sendSet => row == null;
}

/// What the retry check of a [EasyntRetryFirst.check] row decides, given the
/// unit's [fresh] reply (null when no round saw it). A row is settled when the
/// reply shows the change; written again only when the reply clearly shows
/// the old state (a Not confirmed row can only leave that state this way);
/// left as it was when the unit is not seen or the reply cannot tell (a
/// set-up unit sent only an account looks the same either way).
EasyntRetryVerdict easyntRetryVerdict(
  EasyntBulkJob job,
  EasyntRowState previous,
  EasyntDevice? fresh, {
  bool stopped = false,
}) {
  if (previous.outcome == EasyntRowOutcome.notConfirmed) {
    if (fresh != null && _showsOldState(job, fresh)) {
      return const EasyntRetryVerdict.send();
    }
    return EasyntRetryVerdict.settled(
      easyntRowAfterCheck(job, fresh, stopped: stopped),
    );
  }
  if (fresh == null) return EasyntRetryVerdict.settled(previous);
  final canTell =
      job.newName != null ||
      job.network != null ||
      (job.accountSent && !job.wasSetUp);
  if (!canTell) {
    return const EasyntRetryVerdict.settled(
      EasyntRowState._(
        EasyntRowStage.finished,
        outcome: EasyntRowOutcome.responseTimeout,
        detail: kEasyntRetryUndecidedMessage,
        setStatus: EasyntSetStatus.noAck,
      ),
    );
  }
  if (_showsOldState(job, fresh)) return const EasyntRetryVerdict.send();
  return EasyntRetryVerdict.settled(easyntRowAfterCheck(job, fresh));
}

/// How many rows Retry failed would run.
int easyntRetryCount(Iterable<EasyntRowState> rows) =>
    rows.where(easyntRowRetryable).length;

/// How many rows are [EasyntRowOutcome.configured].
int easyntConfiguredCount(Iterable<EasyntRowState> rows) =>
    rows.where((r) => r.outcome == EasyntRowOutcome.configured).length;

/// What a closed result dialog hands back.
class EasyntBulkResult {
  const EasyntBulkResult({
    required this.devices,
    required this.rescan,
    this.accounts = const {},
    this.uncertain = const {},
  });

  /// The fresh reply of every confirmed unit: its row is replaced by it.
  final List<EasyntDevice> devices;

  /// Some unit may have changed without being confirmed, or no longer
  /// matches the list: scan again.
  final bool rescan;

  /// The new login of every confirmed unit that was given one, by upper case
  /// MAC. Projector Network Setup keeps these in memory for Add selected.
  final Map<String, EasyntAccount> accounts;

  /// The upper case MACs of units that were sent a new login and did not
  /// confirm it: a login remembered for them may no longer be right.
  final Set<String> uncertain;
}

/// What closing the result dialog hands back for [rows]. [touched] holds the
/// indices of rows that were ever [EasyntRowState.maybeChanged] or had an
/// account by the time of an attempt: a retry that ends in a refusal does not
/// undo what an earlier attempt may have written. [jobs] (the rows' jobs, in
/// the same order) say which unit was given which login.
EasyntBulkResult easyntBulkResultOf(
  Iterable<EasyntRowState> rows, {
  Set<int> touched = const {},
  List<EasyntBulkJob> jobs = const [],
}) {
  final devices = <EasyntDevice>[];
  final accounts = <String, EasyntAccount>{};
  final uncertain = <String>{};
  var rescan = false;
  var i = -1;
  for (final row in rows) {
    i++;
    final job = i < jobs.length ? jobs[i] : null;
    final account = job?.newAccount;
    final mac = job?.device.mac.toUpperCase();
    if (row.outcome == EasyntRowOutcome.configured) {
      devices.add(row.fresh!);
      if (account != null) accounts[mac!] = account;
    } else if (row.maybeChanged ||
        row.outcome == EasyntRowOutcome.hasAccountNow ||
        touched.contains(i)) {
      rescan = true;
      if (account != null && (row.maybeChanged || touched.contains(i))) {
        uncertain.add(mac!);
      }
    }
  }
  return EasyntBulkResult(
    devices: devices,
    rescan: rescan,
    accounts: accounts,
    uncertain: uncertain,
  );
}

/// The event log line and severity text of a finished row: never a login or
/// a password.
String easyntRowLogResult(EasyntRowState row) {
  final outcome = row.outcome!;
  final label = easyntRowLabel(outcome);
  final detail = row.detail;
  return detail == null ? label : '$label: $detail';
}
