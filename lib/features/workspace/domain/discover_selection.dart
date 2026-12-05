/// The quick filters of Add Projectors > Discover's header menu: which IPs
/// each one ticks. A projector already in the project can never be ticked, so
/// no filter and no range ever includes it.
library;

import 'projector_node.dart';

/// The header menu's sets, in menu order.
enum DiscoverSelectFilter { all, online, noLogin, wrongLogin }

/// A found projector as the filters see it.
typedef FoundUnit = ({String ip, ConnectionStatus status});

/// The IPs [filter] ticks out of [found], leaving out those in [existingIps].
Set<String> discoverFilterIps(
  DiscoverSelectFilter filter,
  Iterable<FoundUnit> found,
  Set<String> existingIps,
) {
  bool matches(ConnectionStatus s) => switch (filter) {
    DiscoverSelectFilter.all => true,
    DiscoverSelectFilter.online => s == ConnectionStatus.connected,
    DiscoverSelectFilter.noLogin => s == ConnectionStatus.unprotected,
    DiscoverSelectFilter.wrongLogin => s == ConnectionStatus.unauthorized,
  };
  return {
    for (final u in found)
      if (!existingIps.contains(u.ip) && matches(u.status)) u.ip,
  };
}

/// Every filter's set, for the menu's counts and its check.
Map<DiscoverSelectFilter, Set<String>> discoverFilterSets(
  Iterable<FoundUnit> found,
  Set<String> existingIps,
) => {
  for (final f in DiscoverSelectFilter.values)
    f: discoverFilterIps(f, found, existingIps),
};
