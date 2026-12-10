/// The quick filters of Projector Network Setup's header menu: which MACs
/// each one ticks. Every filter is built from the rules the actions use
/// (what can be ticked, what `Add selected` adds), so the count beside a menu
/// item is the count the footer and the buttons report after picking it.
library;

import 'easynt_add_rules.dart';
import 'easynt_device.dart';
import 'easynt_table.dart';

/// The header menu's sets, in menu order.
enum NetworkSelectFilter {
  /// Every unit that can be ticked (Unsupported never can).
  all,
  notSetUp,
  setUp,

  /// On this subnet, no shared IP, not in the project yet, and set up: the
  /// units `Add selected` would add.
  canBeAdded,
  otherSubnet,
}

/// The MACs [filter] ticks, out of [devices] scanned on [interfaceAddress]
/// while the project holds [projectIps].
Set<String> networkFilterMacs(
  NetworkSelectFilter filter,
  List<EasyntDevice> devices,
  String interfaceAddress,
  Set<String> projectIps, {
  required bool setupAvailable,
}) {
  final selectable = [
    for (final d in devices)
      if (isSelectable(d, setupAvailable: setupAvailable)) d,
  ];
  switch (filter) {
    case NetworkSelectFilter.all:
      return {for (final d in selectable) d.mac};
    case NetworkSelectFilter.notSetUp:
      return notSetUpSelectableMacs(devices, setupAvailable: setupAvailable);
    case NetworkSelectFilter.setUp:
      return {
        for (final d in selectable)
          if (d.accountStatus == EasyntAccountStatus.setUp) d.mac,
      };
    case NetworkSelectFilter.canBeAdded:
      final macs = {for (final d in selectable) d.mac};
      final onSubnet = addableMacs(
        devices,
        macs,
        interfaceAddress,
        setupAvailable: setupAvailable,
      );
      return {
        for (final d in selectable)
          if (onSubnet.contains(d.mac) &&
              addRowKindOf(d, projectIps) == AddRowKind.addable)
            d.mac,
      };
    case NetworkSelectFilter.otherSubnet:
      return {
        for (final d in selectable)
          if (isOtherSubnet(d, interfaceAddress)) d.mac,
      };
  }
}

/// Every filter's set, for the menu's counts and its check.
Map<NetworkSelectFilter, Set<String>> networkFilterSets(
  List<EasyntDevice> devices,
  String interfaceAddress,
  Set<String> projectIps, {
  required bool setupAvailable,
}) => {
  for (final f in NetworkSelectFilter.values)
    f: networkFilterMacs(
      f,
      devices,
      interfaceAddress,
      projectIps,
      setupAvailable: setupAvailable,
    ),
};
