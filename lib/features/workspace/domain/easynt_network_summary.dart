/// The wording of the summary line under the network fields of Configure
/// projector: the help text while nothing is wrong, else a count and where the
/// problems are. Pure, so the dialog only calls it.
library;

import 'easynt_network_rules.dart' show kEasyntLinkLocalWarning;

/// What the summary says when no field has a problem and DHCP is on.
const String kEasyntDhcpHelp =
    'The address comes from the DHCP server. Discovery re-checks it by MAC.';

/// ... with the IP address changed: the unit comes back on another address.
const String kEasyntMovedHelp =
    'The projector reconnects on the new address. Discovery re-checks it by '
    'MAC.';

/// ... with the IP address as the unit has it (a gateway or DNS change).
const String kEasyntSettingsHelp = 'Discovery re-checks the settings by MAC.';

/// The help text of the summary cell while no problem shows.
String easyntNetworkHelpText({required bool dhcp, required bool ipChanged}) =>
    dhcp
    ? kEasyntDhcpHelp
    : ipChanged
    ? kEasyntMovedHelp
    : kEasyntSettingsHelp;

/// What one field has to say: its error (a field has at most one), else its
/// warnings, in the check's order. Only messages that are on screen belong
/// here.
class FieldProblems {
  const FieldProblems(this.label, {this.error, this.warnings = const []});

  /// The field's name as the label above it says it.
  final String label;
  final String? error;
  final List<String> warnings;
}

enum ProblemSummaryTone { warning, error }

/// The summary of the problems on screen: a [headline] in the [tone] and the
/// [detail] under it.
class ProblemSummary {
  const ProblemSummary(this.tone, this.headline, this.detail);

  final ProblemSummaryTone tone;
  final String headline;
  final String detail;

  @override
  bool operator ==(Object other) =>
      other is ProblemSummary &&
      other.tone == tone &&
      other.headline == headline &&
      other.detail == detail;

  @override
  int get hashCode => Object.hash(tone, headline, detail);
}

/// The summary of [fields], in form order, or null when none has a problem.
///
/// Errors come first and alone: while one shows, the warnings leave the
/// summary (they stay on their fields and come back once no error is left).
/// One problem names its field and says the message with its first letter
/// lowered; several name only the fields, with a count in brackets for a
/// field that has more than one.
ProblemSummary? summarizeProblems(List<FieldProblems> fields) {
  final errors = [
    for (final f in fields)
      if (f.error != null) f,
  ];
  if (errors.isNotEmpty) {
    final one = errors.length == 1;
    return ProblemSummary(
      ProblemSummaryTone.error,
      one
          ? '1 error: fix it to configure'
          : '${errors.length} errors: fix them to configure',
      one
          ? '${errors.single.label}: ${_lowered(errors.single.error!)}'
          : 'In ${_joined([for (final f in errors) f.label])}',
    );
  }
  final withWarnings = [
    for (final f in fields)
      if (f.warnings.isNotEmpty) f,
  ];
  final total = withWarnings.fold<int>(0, (sum, f) => sum + f.warnings.length);
  if (total == 0) return null;
  if (total == 1) {
    final f = withWarnings.single;
    return ProblemSummary(
      ProblemSummaryTone.warning,
      '1 warning',
      '${f.label}: ${_warningText(f.warnings.single)}',
    );
  }
  return ProblemSummary(
    ProblemSummaryTone.warning,
    '$total warnings',
    'On ${_joined([for (final f in withWarnings) f.warnings.length > 1 ? '${f.label} (${f.warnings.length})' : f.label])}',
  );
}

/// A warning as one line after its field's name. The link-local one is the
/// owner's own wording, not the message lowered.
String _warningText(String message) => message == kEasyntLinkLocalWarning
    ? 'link-local, other devices may not reach it'
    : _lowered(message);

String _lowered(String message) =>
    message.isEmpty ? message : message[0].toLowerCase() + message.substring(1);

/// `A`, `A and B`, `A, B and C`.
String _joined(List<String> names) => names.length < 2
    ? names.join()
    : '${names.sublist(0, names.length - 1).join(', ')} and ${names.last}';
