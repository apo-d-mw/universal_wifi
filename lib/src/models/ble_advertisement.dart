import 'package:flutter/foundation.dart';

/// What a single BLE advertisement contained, handed to `BleScanOptions.ssidFromAdvertisement`.
@immutable
class BleAdvertisement {
  final String? name;
  final List<String> serviceUuids;

  /// Company identifier → manufacturer specific payload.
  final Map<int, Uint8List> manufacturerData;

  /// Service UUID → service data payload.
  final Map<String, Uint8List> serviceData;

  const BleAdvertisement({
    this.name,
    this.serviceUuids = const [],
    this.manufacturerData = const {},
    this.serviceData = const {},
  });

  @override
  String toString() =>
      'BleAdvertisement(name: $name, serviceUuids: $serviceUuids, manufacturerData: ${manufacturerData.keys}, '
      'serviceData: ${serviceData.keys})';
}
