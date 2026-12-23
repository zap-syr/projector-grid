// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'command_panel_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The panel: pages of cards of Library entries and raw commands, saved to
/// `command_panel.json` after every change. Edits are the pure functions of
/// `command_panel_edit.dart`, handed to [edit].

@ProviderFor(CommandPanelNotifier)
final commandPanelProvider = CommandPanelNotifierProvider._();

/// The panel: pages of cards of Library entries and raw commands, saved to
/// `command_panel.json` after every change. Edits are the pure functions of
/// `command_panel_edit.dart`, handed to [edit].
final class CommandPanelNotifierProvider
    extends $NotifierProvider<CommandPanelNotifier, CommandPanel> {
  /// The panel: pages of cards of Library entries and raw commands, saved to
  /// `command_panel.json` after every change. Edits are the pure functions of
  /// `command_panel_edit.dart`, handed to [edit].
  CommandPanelNotifierProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'commandPanelProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$commandPanelNotifierHash();

  @$internal
  @override
  CommandPanelNotifier create() => CommandPanelNotifier();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(CommandPanel value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<CommandPanel>(value),
    );
  }
}

String _$commandPanelNotifierHash() =>
    r'42a22b8f9d0f9f8d86135e16d3a16c2cb5b78d3b';

/// The panel: pages of cards of Library entries and raw commands, saved to
/// `command_panel.json` after every change. Edits are the pure functions of
/// `command_panel_edit.dart`, handed to [edit].

abstract class _$CommandPanelNotifier extends $Notifier<CommandPanel> {
  CommandPanel build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<CommandPanel, CommandPanel>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<CommandPanel, CommandPanel>,
              CommandPanel,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
