// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'panel_reader_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// Reads what a projector has now for the panel items on screen, and the name
/// of its detected lens: for the control bar, which shows the one selected
/// projector (the state), and for every web page that asks with [watch].
///
/// A part of the control bar says what it shows with [show] and takes it back
/// with [hide]; while nobody shows anything, nothing is read and no timer
/// runs. It reads [settle] after the selection came to rest, when something
/// new is shown (only that), after any command that got through to the
/// projector, when its signal or input changed, and after every regular poll.
///
/// After a command only the item it belongs to is read right away. The rest
/// waits until no command has reached the projector for [settle], so a fader
/// that streams values costs one query for each and the page once at its end.
/// Commands that move the lens are left out altogether.
///
/// One query at a time per projector, whoever looks at it: an answer is for
/// all who show the item. And only while nothing else of the app talks to it:
/// the reader looks at [WorkspaceNotifier.isNodeBusy] before each query. It
/// never claims the projector, as the regular poll would then leave it out for
/// a whole cycle. It sends nothing but the entries' queries and
/// [kDetectedLensQuery], writes no log row and raises no alert: a projector
/// that stops answering is reported by the regular poll.

@ProviderFor(PanelReaderNotifier)
final panelReaderProvider = PanelReaderNotifierProvider._();

/// Reads what a projector has now for the panel items on screen, and the name
/// of its detected lens: for the control bar, which shows the one selected
/// projector (the state), and for every web page that asks with [watch].
///
/// A part of the control bar says what it shows with [show] and takes it back
/// with [hide]; while nobody shows anything, nothing is read and no timer
/// runs. It reads [settle] after the selection came to rest, when something
/// new is shown (only that), after any command that got through to the
/// projector, when its signal or input changed, and after every regular poll.
///
/// After a command only the item it belongs to is read right away. The rest
/// waits until no command has reached the projector for [settle], so a fader
/// that streams values costs one query for each and the page once at its end.
/// Commands that move the lens are left out altogether.
///
/// One query at a time per projector, whoever looks at it: an answer is for
/// all who show the item. And only while nothing else of the app talks to it:
/// the reader looks at [WorkspaceNotifier.isNodeBusy] before each query. It
/// never claims the projector, as the regular poll would then leave it out for
/// a whole cycle. It sends nothing but the entries' queries and
/// [kDetectedLensQuery], writes no log row and raises no alert: a projector
/// that stops answering is reported by the regular poll.
final class PanelReaderNotifierProvider
    extends $NotifierProvider<PanelReaderNotifier, PanelReadings> {
  /// Reads what a projector has now for the panel items on screen, and the name
  /// of its detected lens: for the control bar, which shows the one selected
  /// projector (the state), and for every web page that asks with [watch].
  ///
  /// A part of the control bar says what it shows with [show] and takes it back
  /// with [hide]; while nobody shows anything, nothing is read and no timer
  /// runs. It reads [settle] after the selection came to rest, when something
  /// new is shown (only that), after any command that got through to the
  /// projector, when its signal or input changed, and after every regular poll.
  ///
  /// After a command only the item it belongs to is read right away. The rest
  /// waits until no command has reached the projector for [settle], so a fader
  /// that streams values costs one query for each and the page once at its end.
  /// Commands that move the lens are left out altogether.
  ///
  /// One query at a time per projector, whoever looks at it: an answer is for
  /// all who show the item. And only while nothing else of the app talks to it:
  /// the reader looks at [WorkspaceNotifier.isNodeBusy] before each query. It
  /// never claims the projector, as the regular poll would then leave it out for
  /// a whole cycle. It sends nothing but the entries' queries and
  /// [kDetectedLensQuery], writes no log row and raises no alert: a projector
  /// that stops answering is reported by the regular poll.
  PanelReaderNotifierProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'panelReaderProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$panelReaderNotifierHash();

  @$internal
  @override
  PanelReaderNotifier create() => PanelReaderNotifier();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(PanelReadings value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<PanelReadings>(value),
    );
  }
}

String _$panelReaderNotifierHash() =>
    r'298a26502119b28a2c09c4091e552bd18c35c540';

/// Reads what a projector has now for the panel items on screen, and the name
/// of its detected lens: for the control bar, which shows the one selected
/// projector (the state), and for every web page that asks with [watch].
///
/// A part of the control bar says what it shows with [show] and takes it back
/// with [hide]; while nobody shows anything, nothing is read and no timer
/// runs. It reads [settle] after the selection came to rest, when something
/// new is shown (only that), after any command that got through to the
/// projector, when its signal or input changed, and after every regular poll.
///
/// After a command only the item it belongs to is read right away. The rest
/// waits until no command has reached the projector for [settle], so a fader
/// that streams values costs one query for each and the page once at its end.
/// Commands that move the lens are left out altogether.
///
/// One query at a time per projector, whoever looks at it: an answer is for
/// all who show the item. And only while nothing else of the app talks to it:
/// the reader looks at [WorkspaceNotifier.isNodeBusy] before each query. It
/// never claims the projector, as the regular poll would then leave it out for
/// a whole cycle. It sends nothing but the entries' queries and
/// [kDetectedLensQuery], writes no log row and raises no alert: a projector
/// that stops answering is reported by the regular poll.

abstract class _$PanelReaderNotifier extends $Notifier<PanelReadings> {
  PanelReadings build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<PanelReadings, PanelReadings>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<PanelReadings, PanelReadings>,
              PanelReadings,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
