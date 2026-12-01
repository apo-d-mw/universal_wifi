import 'dart:async';
import 'dart:typed_data';

import 'package:clock/clock.dart';
import 'package:universal_ble/universal_ble.dart';

import '../models/ble_advertisement.dart';
import '../models/ble_scan_options.dart';
import '../models/discovered_network.dart';
import '../models/discovery_source.dart';
import '../models/wifi_result.dart';

class BleAdvertisementScanner {
  final Map<String, DateTime> _discoveredDevices = {};
  Timer? _freshnessTimer;
  bool _isScanning = false;

  Future<WifiResult<void>> startScan(
    BleScanOptions options,
    void Function(List<DiscoveredNetwork>) onNetworksUpdated,
  ) async {
    if (!options.hasFilter) {
      return const WifiFailure(
        WifiFailureReason.invalidBleOptions,
        cause: 'BleScanOptions need a manufacturerId or serviceUuids',
      );
    }
    final preconditionFailure = await _checkPreconditions();
    if (preconditionFailure != null) {
      return preconditionFailure;
    }
    try {
      UniversalBle.onScanResult = (device) => _onScanResult(device, options, onNetworksUpdated);
      final manufacturerId = options.manufacturerId;
      await UniversalBle.startScan(
        scanFilter: ScanFilter(
          withServices: options.serviceUuids,
          withManufacturerData: [if (manufacturerId != null) ManufacturerDataFilter(companyIdentifier: manufacturerId)],
        ),
      );
    } catch (e) {
      UniversalBle.onScanResult = null;
      return WifiFailure(WifiFailureReason.platformError, cause: e);
    }
    _isScanning = true;
    _freshnessTimer?.cancel();
    _freshnessTimer = Timer.periodic(
      options.freshnessCheckInterval,
      (_) => _freshnessCheck(options, onNetworksUpdated),
    );
    return const WifiSuccess(null);
  }

  Future<WifiResult<void>> stopScan() async {
    _freshnessTimer?.cancel();
    _freshnessTimer = null;
    _discoveredDevices.clear();
    UniversalBle.onScanResult = null;
    if (!_isScanning) {
      return const WifiSuccess(null);
    }
    _isScanning = false;
    try {
      await UniversalBle.stopScan();
      return const WifiSuccess(null);
    } on UniversalBleException catch (e) {
      // the OS already stops the scan when Bluetooth is turned off, so there is nothing left to stop
      if (e.code == UniversalBleErrorCode.bluetoothNotEnabled) {
        return const WifiSuccess(null);
      }
      return WifiFailure(WifiFailureReason.platformError, cause: e);
    } catch (e) {
      return WifiFailure(WifiFailureReason.platformError, cause: e);
    }
  }

  Future<WifiFailure<void>?> _checkPreconditions() async {
    try {
      await UniversalBle.requestPermissions();
    } catch (e) {
      return WifiFailure(WifiFailureReason.permissionDenied, cause: e);
    }
    try {
      final state = await UniversalBle.getBluetoothAvailabilityState();
      if (state != AvailabilityState.poweredOn) {
        return WifiFailure(WifiFailureReason.bluetoothUnavailable, cause: state);
      }
    } catch (e) {
      return WifiFailure(WifiFailureReason.platformError, cause: e);
    }
    return null;
  }

  void _onScanResult(
    BleDevice device,
    BleScanOptions options,
    void Function(List<DiscoveredNetwork>) onNetworksUpdated,
  ) {
    final manufacturerData = <int, Uint8List>{
      for (final data in device.manufacturerDataList.reversed) data.companyId: data.payload,
    };
    final ssid = options.ssidFromAdvertisement(
      BleAdvertisement(
        name: device.name,
        serviceUuids: device.services,
        manufacturerData: manufacturerData,
        serviceData: device.serviceData,
      ),
    );
    if (ssid == null) return;

    final knownCount = _discoveredDevices.length;
    _discoveredDevices[ssid] = clock.now();
    if (_discoveredDevices.length == knownCount) return;

    onNetworksUpdated(_networks());
  }

  void _freshnessCheck(BleScanOptions options, void Function(List<DiscoveredNetwork>) onNetworksUpdated) {
    final knownCount = _discoveredDevices.length;
    _discoveredDevices.removeWhere((_, lastSeen) => lastSeen.add(options.freshnessTimeout).isBefore(clock.now()));
    if (_discoveredDevices.length == knownCount) return;

    onNetworksUpdated(_networks());
  }

  List<DiscoveredNetwork> _networks() =>
      _discoveredDevices.keys.map((ssid) => DiscoveredNetwork(ssid: ssid, source: DiscoverySource.ble)).toList();
}
