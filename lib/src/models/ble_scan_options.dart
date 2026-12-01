import 'package:flutter/foundation.dart';

import 'ble_advertisement.dart';

/// How to recognise your devices in BLE advertisements and turn one into an SSID.
///
/// At least one filter ([manufacturerId] or [serviceUuids]) is required, otherwise scanning fails with
/// `WifiFailureReason.invalidBleOptions`. When both are given, an advertisement matching either of them is passed to
/// [ssidFromAdvertisement], which makes the final decision.
@immutable
class BleScanOptions {
  /// BLE company identifier to filter on.
  final int? manufacturerId;

  /// Advertised service UUIDs to filter on.
  final List<String> serviceUuids;

  /// Turns an advertisement into the SSID of the device's access point. Return `null` to ignore the advertisement.
  final String? Function(BleAdvertisement advertisement) ssidFromAdvertisement;

  /// How long a device stays in the list after its last advertisement.
  final Duration freshnessTimeout;

  /// How often devices that stopped advertising are removed from the list.
  final Duration freshnessCheckInterval;

  bool get hasFilter => manufacturerId != null || serviceUuids.isNotEmpty;

  const BleScanOptions({
    this.manufacturerId,
    this.serviceUuids = const [],
    required this.ssidFromAdvertisement,
    this.freshnessTimeout = const Duration(seconds: 10),
    this.freshnessCheckInterval = const Duration(seconds: 5),
  });
}
