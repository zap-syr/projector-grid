import 'package:flutter_test/flutter_test.dart';
import 'package:projector_grid/features/workspace/domain/command_library/library_catalog.dart';
import 'package:projector_grid/features/workspace/domain/command_library/library_entry.dart';
import 'package:projector_grid/features/workspace/domain/panel_item_face.dart';
import 'package:projector_grid/features/workspace/domain/panel_values.dart';

LibraryKind _kind(String id) =>
    kLibraryCatalog.singleWhere((e) => e.id == id).kind;

/// What a pick shows beside [value]: its state and the whole of its words.
void main() {
  final contrast = _kind('contrast');
  final mode = _kind('picture-mode');
  OptionReading option(String id) => OptionReading(
    (mode as ChoiceKind).options.singleWhere((o) => o.id == id),
  );

  PanelValue value(PanelReading? reading, {SentValue? sent}) =>
      PanelValue(reading: reading, sent: sent);

  SentValue sent(PanelReading of, SentOutcome outcome) =>
      SentValue(of, outcome);

  (PanelFaceState, PanelReading?, String) face(
    PanelValue? value, {
    PanelReading? pick,
    LibraryKind? kind,
  }) {
    final f = panelItemFace(
      kind ?? contrast,
      value,
      pick == null ? null : PanelPick(pick),
    );
    return (f.state, f.shown, f.words);
  }

  const forty = NumberReading(40);
  const other = NumberReading(45);

  group('without a pick', () {
    test('the projector\'s value, or why there is none', () {
      expect(face(null), (PanelFaceState.awaited, null, ''));
      expect(face(value(null)), (PanelFaceState.awaited, null, ''));
      expect(face(value(forty)), (PanelFaceState.current, forty, 'Current'));
      expect(face(value(const NotReadable())), (
        PanelFaceState.notReadable,
        null,
        'Not readable now',
      ));
      expect(face(value(const UnknownReading('XYZ'))), (
        PanelFaceState.unknown,
        null,
        'Unknown value',
      ));
    });

    test('what was sent from elsewhere says nothing', () {
      for (final outcome in SentOutcome.values) {
        expect(face(value(forty, sent: sent(other, outcome))), (
          PanelFaceState.current,
          forty,
          'Current',
        ), reason: outcome.name);
      }
    });
  });

  group('with a pick', () {
    test('not sent names what the projector has', () {
      expect(face(value(forty), pick: other), (
        PanelFaceState.notSent,
        other,
        'Not sent, now 40',
      ));
      expect(
        face(value(option('cinema')), pick: option('standard'), kind: mode),
        (PanelFaceState.notSent, option('standard'), 'Not sent, now Cinema'),
      );
    });

    test('not sent names nothing that is not known', () {
      for (final reading in [
        null,
        const NotReadable(),
        const UnknownReading('XYZ'),
      ]) {
        expect(face(value(reading), pick: other), (
          PanelFaceState.notSent,
          other,
          'Not sent',
        ), reason: '$reading');
      }
      expect(face(null, pick: other), (
        PanelFaceState.notSent,
        other,
        'Not sent',
      ));
    });

    test('equal to the projector\'s value it is current', () {
      expect(face(value(forty), pick: forty), (
        PanelFaceState.current,
        forty,
        'Current',
      ));
    });

    test('sent: awaited, not taken, not readable', () {
      expect(
        face(value(forty, sent: sent(other, SentOutcome.awaited)), pick: other),
        (PanelFaceState.sent, other, ''),
      );
      expect(
        face(
          value(forty, sent: sent(other, SentOutcome.notTaken)),
          pick: other,
        ),
        (PanelFaceState.notTaken, other, 'Not taken, now 40'),
      );
      expect(
        face(
          value(
            const NotReadable(),
            sent: sent(other, SentOutcome.notReadable),
          ),
          pick: other,
        ),
        (PanelFaceState.sentNotReadable, other, 'Sent, not readable now'),
      );
    });

    test('while something else sent is awaited the old value says nothing', () {
      final overtaken = value(
        forty,
        sent: sent(const NumberReading(50), SentOutcome.awaited),
      );
      expect(face(overtaken, pick: other), (
        PanelFaceState.notSent,
        other,
        'Not sent',
      ));
      expect(face(overtaken, pick: forty), (
        PanelFaceState.notSent,
        forty,
        'Not sent',
      ));
    });

    test('something else not taken leaves it not sent', () {
      final v = value(
        forty,
        sent: sent(const NumberReading(50), SentOutcome.notTaken),
      );
      expect(face(v, pick: other).$3, 'Not sent, now 40');
      expect(face(v, pick: forty).$3, 'Current');
    });
  });

  test('Set looks on with something to send and before the first answer', () {
    bool on(PanelValue? v, [PanelReading? pick]) => panelItemFace(
      contrast,
      v,
      pick == null ? null : PanelPick(pick),
    ).sendLooksOn;
    expect(on(null), isTrue);
    expect(on(value(forty)), isTrue);
    expect(on(value(const NotReadable())), isFalse);
    expect(on(value(const UnknownReading('XYZ'))), isFalse);
    expect(on(value(const NotReadable()), other), isTrue);
  });

  test('a slow first answer says so, until there is a word or a pick', () {
    PanelItemFace slow(PanelValue? v, [PanelReading? pick]) => panelItemFace(
      contrast,
      v,
      pick == null ? null : PanelPick(pick),
      slow: true,
    );
    expect(slow(null), const PanelItemFace(PanelFaceState.reading));
    expect(slow(null).words, 'Reading');
    expect(PanelFaceState.reading.dot, PanelFaceDot.none);
    expect(slow(null).sendLooksOn, isTrue);
    expect(slow(value(forty)).words, 'Current');
    expect(slow(value(const NotReadable())).words, 'Not readable now');
    expect(slow(null, other).words, 'Not sent');
    expect(
      slow(value(null, sent: sent(other, SentOutcome.awaited)), other).words,
      '',
    );
    const on = SwitchReading(on: true);
    expect(panelButtonMark(null, on, slow: true), PanelButtonMark.reading);
    expect(panelButtonMark(on, on, slow: true), PanelButtonMark.current);
  });

  test('the mark of a button', () {
    final blue = option('cinema');
    final black = option('standard');
    expect(panelButtonMark(null, blue), PanelButtonMark.none);
    expect(panelButtonMark(blue, blue), PanelButtonMark.current);
    expect(panelButtonMark(black, blue), PanelButtonMark.none);
    expect(
      panelButtonMark(const NotReadable(), blue),
      PanelButtonMark.unreadable,
    );
    expect(
      panelButtonMark(const UnknownReading('XYZ'), blue),
      PanelButtonMark.unknown,
    );
  });
}
