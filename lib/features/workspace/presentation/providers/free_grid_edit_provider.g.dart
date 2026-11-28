// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'free_grid_edit_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The Free grid editor's state for one projector: the control grid being
/// edited, the selection, the drag that runs and the undo history. Not
/// `keepAlive`: it lives while the editor is open, and starts from what the
/// session read (or stored) the next time. The projector is the session's
/// ([warpEditSessionProvider]); this only holds what is on screen, and sends
/// nothing itself except the discard of unstored edits when the app window
/// closes.
///
/// Every edit is refused while the session reads or writes. One drag, arrow
/// press, typed value, Reset positions or Discard changes is one history step;
/// the selection is not part of the history.

@ProviderFor(FreeGridEdit)
final freeGridEditProvider = FreeGridEditFamily._();

/// The Free grid editor's state for one projector: the control grid being
/// edited, the selection, the drag that runs and the undo history. Not
/// `keepAlive`: it lives while the editor is open, and starts from what the
/// session read (or stored) the next time. The projector is the session's
/// ([warpEditSessionProvider]); this only holds what is on screen, and sends
/// nothing itself except the discard of unstored edits when the app window
/// closes.
///
/// Every edit is refused while the session reads or writes. One drag, arrow
/// press, typed value, Reset positions or Discard changes is one history step;
/// the selection is not part of the history.
final class FreeGridEditProvider
    extends $NotifierProvider<FreeGridEdit, FreeGridEditState> {
  /// The Free grid editor's state for one projector: the control grid being
  /// edited, the selection, the drag that runs and the undo history. Not
  /// `keepAlive`: it lives while the editor is open, and starts from what the
  /// session read (or stored) the next time. The projector is the session's
  /// ([warpEditSessionProvider]); this only holds what is on screen, and sends
  /// nothing itself except the discard of unstored edits when the app window
  /// closes.
  ///
  /// Every edit is refused while the session reads or writes. One drag, arrow
  /// press, typed value, Reset positions or Discard changes is one history step;
  /// the selection is not part of the history.
  FreeGridEditProvider._({
    required FreeGridEditFamily super.from,
    required String super.argument,
  }) : super(
         retry: null,
         name: r'freeGridEditProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$freeGridEditHash();

  @override
  String toString() {
    return r'freeGridEditProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  FreeGridEdit create() => FreeGridEdit();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(FreeGridEditState value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<FreeGridEditState>(value),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is FreeGridEditProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$freeGridEditHash() => r'4b53a17bed3d6af0dbefd3315e77b81109b81fac';

/// The Free grid editor's state for one projector: the control grid being
/// edited, the selection, the drag that runs and the undo history. Not
/// `keepAlive`: it lives while the editor is open, and starts from what the
/// session read (or stored) the next time. The projector is the session's
/// ([warpEditSessionProvider]); this only holds what is on screen, and sends
/// nothing itself except the discard of unstored edits when the app window
/// closes.
///
/// Every edit is refused while the session reads or writes. One drag, arrow
/// press, typed value, Reset positions or Discard changes is one history step;
/// the selection is not part of the history.

final class FreeGridEditFamily extends $Family
    with
        $ClassFamilyOverride<
          FreeGridEdit,
          FreeGridEditState,
          FreeGridEditState,
          FreeGridEditState,
          String
        > {
  FreeGridEditFamily._()
    : super(
        retry: null,
        name: r'freeGridEditProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// The Free grid editor's state for one projector: the control grid being
  /// edited, the selection, the drag that runs and the undo history. Not
  /// `keepAlive`: it lives while the editor is open, and starts from what the
  /// session read (or stored) the next time. The projector is the session's
  /// ([warpEditSessionProvider]); this only holds what is on screen, and sends
  /// nothing itself except the discard of unstored edits when the app window
  /// closes.
  ///
  /// Every edit is refused while the session reads or writes. One drag, arrow
  /// press, typed value, Reset positions or Discard changes is one history step;
  /// the selection is not part of the history.

  FreeGridEditProvider call(String nodeId) =>
      FreeGridEditProvider._(argument: nodeId, from: this);

  @override
  String toString() => r'freeGridEditProvider';
}

/// The Free grid editor's state for one projector: the control grid being
/// edited, the selection, the drag that runs and the undo history. Not
/// `keepAlive`: it lives while the editor is open, and starts from what the
/// session read (or stored) the next time. The projector is the session's
/// ([warpEditSessionProvider]); this only holds what is on screen, and sends
/// nothing itself except the discard of unstored edits when the app window
/// closes.
///
/// Every edit is refused while the session reads or writes. One drag, arrow
/// press, typed value, Reset positions or Discard changes is one history step;
/// the selection is not part of the history.

abstract class _$FreeGridEdit extends $Notifier<FreeGridEditState> {
  late final _$args = ref.$arg as String;
  String get nodeId => _$args;

  FreeGridEditState build(String nodeId);
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<FreeGridEditState, FreeGridEditState>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<FreeGridEditState, FreeGridEditState>,
              FreeGridEditState,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, () => build(_$args));
  }
}
