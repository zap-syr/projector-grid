/// Pure rules behind Projector Network Setup's `Add N projectors`: which of
/// the picked units can go into the project, where each one's login comes
/// from, what a quick login check makes of its status, and the wording of
/// the summary. Widgets only call these.
library;

import 'easynt_device.dart';
import 'easynt_packets.dart';
import 'projector_node.dart';

/// The most login checks in flight at once: the app's one-off burst size
/// (`panasonic-ntcontrol`, bursts of at most 8).
const int kAddCheckConcurrency = 8;

/// The port every unit is added with (NTCONTROL's default).
const int kAddPort = 1024;

/// A login and password as a projector takes them.
typedef ProjectorLogin = ({String login, String password});

/// The key a unit is kept under in memory: its MAC, upper case, since a
/// reply may spell it either way.
String addMacKey(String mac) => mac.toUpperCase();

/// What a picked unit is in this dialog.
enum AddRowKind {
  /// Gets a login check and goes into the project.
  addable,

  /// Has no login yet: configure it first. Never added, not counted.
  notSetUp,

  /// Its IP is already a projector of the project. Never added, not counted.
  inProject,
}

/// What [device] is, given the IPs the project already holds. An IP that is
/// in the project wins: the unit is there whatever its account says.
AddRowKind addRowKindOf(EasyntDevice device, Set<String> projectIps) {
  final ip = device.ipAddress;
  if (ip != null && projectIps.contains(ip)) return AddRowKind.inProject;
  if (device.accountStatus == EasyntAccountStatus.notSetUp) {
    return AddRowKind.notSetUp;
  }
  return AddRowKind.addable;
}

/// How many of the [listed] units the Add dialog would check and add: the
/// count Network Setup's footer and `Add selected` use, so the two dialogs of
/// one flow never give two numbers for the same pick.
int addableUnitCount(Iterable<EasyntDevice> listed, Set<String> projectIps) =>
    listed
        .where((d) => addRowKindOf(d, projectIps) == AddRowKind.addable)
        .length;

/// Where a unit's login comes from.
enum AddLoginSource {
  /// Set in this Network Setup session and confirmed by the unit.
  setJustNow,

  /// Typed for this unit alone with the row's pencil.
  own,

  /// The card on top.
  card,
}

/// The login a unit is checked and added with, and where it came from.
typedef AddLoginChoice = ({AddLoginSource source, ProjectorLogin login});

/// [own] is what the user typed for this unit with the row's pencil: it is
/// the most specific, so it wins. Without it a login set in this session
/// (`setJustNow`, kept by MAC key, see [addMacKey]) is used, and a unit with
/// neither takes the [card].
AddLoginChoice resolveAddLogin({
  required String mac,
  required Map<String, EasyntAccount> setJustNow,
  required Map<String, ProjectorLogin> own,
  required ProjectorLogin card,
}) {
  final key = addMacKey(mac);
  final typed = own[key];
  if (typed != null) return (source: AddLoginSource.own, login: typed);
  final set = setJustNow[key];
  if (set != null) {
    return (
      source: AddLoginSource.setJustNow,
      login: (login: set.id, password: set.password),
    );
  }
  return (source: AddLoginSource.card, login: card);
}

/// The status word `WorkspaceNotifier.addProjectors` reads, from what a
/// login check answered: its own word, and `offline` when nothing answered
/// (the workspace then pings the unit itself).
String addStatusWord(Map<String, dynamic>? probe) => switch (probe?['status']) {
  'online' => 'online',
  'unprotected' => 'unprotected',
  'auth_error' => 'auth_error',
  _ => 'offline',
};

/// The badge a status word shows: the one the workspace gives the node.
ConnectionStatus addConnectionStatus(String word) => switch (word) {
  'online' => ConnectionStatus.connected,
  'unprotected' => ConnectionStatus.unprotected,
  'auth_error' => ConnectionStatus.unauthorized,
  _ => ConnectionStatus.offline,
};

/// `Add 8 projectors`.
String addDialogTitle(int count) =>
    count == 1 ? 'Add 1 projector' : 'Add $count projectors';

/// The footer before and after the picks are checked: how many of the units
/// can go in.
String addReadyMessage(int addable, int total) =>
    '$addable of $total can be added';

/// The footer while the logins are checked.
String addCheckingMessage(int done, int total) =>
    'Checking logins: $done of $total done';

/// The footer once every unit was added.
const String kAddOutcomeMessage =
    'Added with the status each login check found';

/// What the summary card says about a finished add.
typedef AddSummary = ({String title, String detail, bool problems});

/// `6 of 8 added` over `1 with a wrong login, 1 offline, 2 skipped`.
/// [problems] is true when a unit was added with a wrong login or offline,
/// which is what the card's warning icon is for; skipped units are named in
/// the line but were not tried.
AddSummary addSummary({
  required int added,
  required int total,
  required int wrongLogin,
  required int offline,
  required int skipped,
}) {
  final parts = [
    if (wrongLogin > 0) '$wrongLogin with a wrong login',
    if (offline > 0) '$offline offline',
    if (skipped > 0) '$skipped skipped',
  ];
  return (
    title: '$added of $total added',
    detail: parts.isEmpty ? 'No problems found' : parts.join(', '),
    problems: wrongLogin > 0 || offline > 0,
  );
}

/// The event log line of an add: how many went in, and why the rest did not
/// or how they stand. Never a login or a password.
String addLogText(AddSummary summary) =>
    'Projector Network Setup: ${summary.title}'
    '${summary.detail == 'No problems found' ? '' : ' (${summary.detail})'}';

/// Runs [tasks] with at most [limit] in flight, starting the next as soon as
/// one ends, and calls [onDone] with each result as it arrives. Results come
/// back in task order.
Future<List<T>> runLimited<T>(
  List<Future<T> Function()> tasks,
  int limit, {
  void Function(int index, T result)? onDone,
}) async {
  final results = List<T?>.filled(tasks.length, null);
  var next = 0;
  Future<void> worker() async {
    // `next` is read and moved with no await between: safe without a lock.
    while (next < tasks.length) {
      final i = next++;
      final result = await tasks[i]();
      results[i] = result;
      onDone?.call(i, result);
    }
  }

  await Future.wait([
    for (var w = 0; w < limit.clamp(1, tasks.isEmpty ? 1 : tasks.length); w++)
      worker(),
  ]);
  return results.cast<T>();
}
