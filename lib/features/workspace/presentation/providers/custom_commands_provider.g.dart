// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'custom_commands_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The raw commands of the panel as a flat list in panel order (pages, cards,
/// items), with the API the custom commands always had, so OSC, schedules
/// and the command dialog read and change them without knowing the panel.
/// The panel owns the data and the file.

@ProviderFor(CustomCommandsNotifier)
final customCommandsProvider = CustomCommandsNotifierProvider._();

/// The raw commands of the panel as a flat list in panel order (pages, cards,
/// items), with the API the custom commands always had, so OSC, schedules
/// and the command dialog read and change them without knowing the panel.
/// The panel owns the data and the file.
final class CustomCommandsNotifierProvider
    extends $NotifierProvider<CustomCommandsNotifier, List<CustomCommand>> {
  /// The raw commands of the panel as a flat list in panel order (pages, cards,
  /// items), with the API the custom commands always had, so OSC, schedules
  /// and the command dialog read and change them without knowing the panel.
  /// The panel owns the data and the file.
  CustomCommandsNotifierProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'customCommandsProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$customCommandsNotifierHash();

  @$internal
  @override
  CustomCommandsNotifier create() => CustomCommandsNotifier();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(List<CustomCommand> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<List<CustomCommand>>(value),
    );
  }
}

String _$customCommandsNotifierHash() =>
    r'a2562b49dfc8bce723f2595bb6fb6a2ed9a9929f';

/// The raw commands of the panel as a flat list in panel order (pages, cards,
/// items), with the API the custom commands always had, so OSC, schedules
/// and the command dialog read and change them without knowing the panel.
/// The panel owns the data and the file.

abstract class _$CustomCommandsNotifier extends $Notifier<List<CustomCommand>> {
  List<CustomCommand> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<List<CustomCommand>, List<CustomCommand>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<List<CustomCommand>, List<CustomCommand>>,
              List<CustomCommand>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
