import 'dart:convert';
import 'dart:typed_data';

import 'package:mocktail/mocktail.dart';
import 'package:universal_ble/universal_ble.dart';
import 'package:universal_wifi/universal_wifi.dart';

/// Stands in for the platform channel behind the static [UniversalBle] facade.
/// Install it with `UniversalBle.setInstance(...)`, the seam the plugin exposes for tests.
class MockUniversalBlePlatform extends Mock implements UniversalBlePlatform {
  /// A real field rather than a mocked one: the scanner installs its listener here via `UniversalBle.onScanResult`,
  /// and tests need to read it back to deliver advertisements. A mocktail setter would discard it.
  @override
  OnScanResult? onScanResultUpdate;
}

class FakeScanFilter extends Fake implements ScanFilter {}

const testManufacturerId = 0xFFFF;
const otherManufacturerId = 0x004C;
const testServiceUuid = '0000feaa-0000-1000-8000-00805f9b34fb';

/// Test decoder: accepts a payload of at least 8 bytes under [testManufacturerId] and reads it as ASCII.
String? testDecoder(BleAdvertisement advertisement) {
  final payload = advertisement.manufacturerData[testManufacturerId];
  if (payload == null || payload.length < 8) return null;
  return 'device-${ascii.decode(payload, allowInvalid: true)}';
}

BleScanOptions testOptions({
  int? manufacturerId = testManufacturerId,
  List<String> serviceUuids = const [],
  String? Function(BleAdvertisement)? decoder,
}) => BleScanOptions(
  manufacturerId: manufacturerId,
  serviceUuids: serviceUuids,
  ssidFromAdvertisement: decoder ?? testDecoder,
);

/// Builds an advertisement carrying [payload] as manufacturer data under [companyId].
BleDevice bleDeviceWith({required String payload, int companyId = testManufacturerId, String deviceId = 'device-id'}) =>
    BleDevice(
      deviceId: deviceId,
      name: null,
      manufacturerDataList: [ManufacturerData(companyId, Uint8List.fromList(payload.codeUnits))],
    );

DiscoveredNetwork bleNetwork(String ssid) => DiscoveredNetwork(ssid: ssid, source: DiscoverySource.ble);
