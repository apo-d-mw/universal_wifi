import 'package:flutter/foundation.dart';

import 'discovery_source.dart';

@immutable
class DiscoveredNetwork {
  final String ssid;
  final DiscoverySource source;

  const DiscoveredNetwork({required this.ssid, required this.source});

  @override
  bool operator ==(Object other) => other is DiscoveredNetwork && other.ssid == ssid && other.source == source;

  @override
  int get hashCode => Object.hash(ssid, source);

  @override
  String toString() => 'DiscoveredNetwork(ssid: $ssid, source: ${source.name})';
}
