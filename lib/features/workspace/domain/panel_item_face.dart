/// What the control of a panel item shows while one projector is selected: the
/// projector's value or the user's own pick for it, and the words beside the
/// item's name. Pure; the widgets draw it.
library;

import 'command_library/library_entry.dart';
import 'panel_values.dart';

/// What the user picked or typed for the selected projector. It lives with the
/// selection: not the pick the panel stores, which stands for no projector.
final class PanelPick {
  const PanelPick(this.value, {this.sent = false, this.filler = false});

  final PanelReading value;

  /// The projector got it; what came of it is not known yet, or it was not
  /// taken.
  final bool sent;

  /// It was only shown while the projector's number was not known, and gives
  /// way to it.
  final bool filler;

  @override
  bool operator ==(Object other) =>
      other is PanelPick &&
      other.value == value &&
      other.sent == sent &&
      other.filler == filler;

  @override
  int get hashCode => Object.hash(value, sent, filler);
}

/// How what is shown stands with the projector.
enum PanelFaceState {
  /// The first answer is awaited: nothing is shown yet, and nothing said.
  awaited('', PanelFaceDot.none),

  /// The same, once it takes longer.
  reading('Reading', PanelFaceDot.none),

  /// Shown is what the projector has.
  current('Current', PanelFaceDot.filled),

  /// Shown is the user's pick, which is not sent.
  notSent('Not sent', PanelFaceDot.open),

  /// The pick was sent, the answer is awaited.
  sent('', PanelFaceDot.none),

  /// The pick was sent and the projector has something else.
  notTaken('Not taken', PanelFaceDot.open),

  /// The pick was sent and the projector does not say its value now.
  sentNotReadable('Sent, not readable now', PanelFaceDot.none),

  /// The projector does not say its value now.
  notReadable('Not readable now', PanelFaceDot.none),

  /// The projector said something that is none of the entry's values.
  unknown('Unknown value', PanelFaceDot.none);

  const PanelFaceState(this.words, this.dot);

  final String words;
  final PanelFaceDot dot;
}

/// The dot before the words: filled for the projector's value, open for the
/// user's pick.
enum PanelFaceDot { none, filled, open }

/// What one item shows.
final class PanelItemFace {
  const PanelItemFace(this.state, {this.shown, this.now});

  final PanelFaceState state;

  /// The option or number on the control; null leaves it empty.
  final PanelReading? shown;

  /// What the projector has, beside a pick that is something else.
  final String? now;

  /// Empty when there is nothing to say.
  String get words => now == null ? state.words : '${state.words}, now $now';

  /// The first answer is awaited, whether the words say so or not.
  bool get isAwaited =>
      state == PanelFaceState.awaited || state == PanelFaceState.reading;

  /// Whether the send button looks on. While the first answer is awaited it
  /// does, so it does not blink, and sends nothing.
  bool get sendLooksOn => shown != null || isAwaited;

  @override
  bool operator ==(Object other) =>
      other is PanelItemFace &&
      other.state == state &&
      other.shown == shown &&
      other.now == now;

  @override
  int get hashCode => Object.hash(state, shown, now);
}

/// What an item of [kind] shows of the projector's [value] and the user's
/// [pick] for it. [slow]: the first answer takes so long that it says so.
PanelItemFace panelItemFace(
  LibraryKind kind,
  PanelValue? value,
  PanelPick? pick, {
  bool slow = false,
}) {
  final reading = value?.reading;
  if (pick == null) {
    return switch (reading) {
      null => PanelItemFace(
        slow ? PanelFaceState.reading : PanelFaceState.awaited,
      ),
      NotReadable() => const PanelItemFace(PanelFaceState.notReadable),
      UnknownReading() => const PanelItemFace(PanelFaceState.unknown),
      _ => PanelItemFace(PanelFaceState.current, shown: reading),
    };
  }
  final sent = value?.sent;
  final outcome = sent?.value == pick.value ? sent!.outcome : null;
  final state = switch (outcome) {
    SentOutcome.awaited => PanelFaceState.sent,
    SentOutcome.notTaken => PanelFaceState.notTaken,
    SentOutcome.notReadable => PanelFaceState.sentNotReadable,
    null =>
      panelPickIsCurrent(value, pick)
          ? PanelFaceState.current
          : PanelFaceState.notSent,
  };
  final saysNow =
      state == PanelFaceState.notTaken ||
      state == PanelFaceState.notSent && !_overtaken(value);
  return PanelItemFace(
    state,
    shown: pick.value,
    now: saysNow ? _textOf(kind, reading) : null,
  );
}

/// Whether the projector has [pick] already.
bool panelPickIsCurrent(PanelValue? value, PanelPick pick) =>
    value?.reading == pick.value && !_overtaken(value);

/// A command went out after the last reading, which says nothing any more.
bool _overtaken(PanelValue? value) =>
    value?.sent?.outcome == SentOutcome.awaited;

/// The mark of one button of an item.
enum PanelButtonMark {
  none,

  /// The first answer takes long: it looks like [none] and only says so.
  reading,

  /// The projector has this one now.
  current,

  /// The projector does not say which one it has.
  unreadable,

  /// It has one the app does not know.
  unknown;

  /// The button's tooltip, and what a screen reader says after its label.
  String? get words => switch (this) {
    none => null,
    reading => PanelFaceState.reading.words,
    current => 'Current value',
    unreadable => PanelFaceState.notReadable.words,
    unknown => PanelFaceState.unknown.words,
  };
}

/// The mark of the button that sets [option] (an [OptionReading] or a
/// [SwitchReading]) while the projector answered [reading]; none before the
/// first answer, unless that is [slow].
PanelButtonMark panelButtonMark(
  PanelReading? reading,
  PanelReading option, {
  bool slow = false,
}) => switch (reading) {
  null => slow ? PanelButtonMark.reading : PanelButtonMark.none,
  NotReadable() => PanelButtonMark.unreadable,
  UnknownReading() => PanelButtonMark.unknown,
  _ => reading == option ? PanelButtonMark.current : PanelButtonMark.none,
};

String? _textOf(LibraryKind kind, PanelReading? reading) => switch (reading) {
  OptionReading(:final option) => option.label,
  NumberReading(:final steps) => (kind as ValueKind).text(steps),
  _ => null,
};
