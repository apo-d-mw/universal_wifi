import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:network_info_plus/network_info_plus.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:wifi_iot/wifi_iot.dart';
import 'package:wifi_scan/wifi_scan.dart';

import '../ble/ble_advertisement_scanner.dart';
import '../models/ble_scan_options.dart';
import '../models/discovered_network.dart';
import '../models/discovery_source.dart';
import '../models/wifi_result.dart';
import '../wifi_platform_adapter.dart';

class MobileWifiAdapter implements WifiPlatformAdapter {
  static const _rescanInterval = Duration(seconds: 30);

  final BleAdvertisementScanner _bleAdvertisementScanner;
  final NetworkInfo _networkInfo = NetworkInfo();
  Timer? _updateScanTimer;
  StreamSubscription<List<WiFiAccessPoint>>? _scanResultsSubscription;
  bool _isBleScanRequested = false;
  List<DiscoveredNetwork> _wifiScanNetworks = [];
  List<DiscoveredNetwork> _bleScanNetworks = [];

  MobileWifiAdapter({BleAdvertisementScanner? bleAdvertisementScanner})
    : _bleAdvertisementScanner = bleAdvertisementScanner ?? BleAdvertisementScanner();

  @override
  Future<WifiResult<void>> connect(String ssid, String password) async {
    try {
      final permissionStatus = await Permission.location.request();
      if (!permissionStatus.isGranted) {
        return WifiFailure(WifiFailureReason.permissionDenied, cause: permissionStatus);
      }
      if (!await WiFiForIoTPlugin.connect(ssid, password: password, security: NetworkSecurity.WPA)) {
        return const WifiFailure(WifiFailureReason.connectionFailed, cause: 'WiFiForIoTPlugin.connect returned false');
      }
      await WiFiForIoTPlugin.forceWifiUsage(true);

      // WiFiForIoTPlugin.connect also returns true when the device is already on another network and joining fails
      final connectedNetwork = await _connectedNetwork();
      if (connectedNetwork != ssid) {
        return WifiFailure(WifiFailureReason.connectionFailed, cause: 'connected network is $connectedNetwork');
      }
      return const WifiSuccess(null);
    } catch (e) {
      return WifiFailure(WifiFailureReason.platformError, cause: e);
    }
  }

  @override
  Future<WifiResult<void>> disconnect() async {
    try {
      await WiFiForIoTPlugin.forceWifiUsage(false);
      await WiFiForIoTPlugin.disconnect();
      return const WifiSuccess(null);
    } catch (e) {
      return WifiFailure(WifiFailureReason.platformError, cause: e);
    }
  }

  @override
  Future<WifiResult<String?>> currentNetwork() async {
    try {
      return WifiSuccess(await _connectedNetwork());
    } catch (e) {
      return WifiFailure(WifiFailureReason.platformError, cause: e);
    }
  }

  @override
  Future<WifiResult<void>> startScan(
    void Function(List<DiscoveredNetwork>) onNetworksUpdated,
    BleScanOptions? ble,
  ) async {
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      if (ble == null) {
        return const WifiFailure(WifiFailureReason.bleOptionsRequired);
      }
      _isBleScanRequested = true;
      return await _bleAdvertisementScanner.startScan(ble, onNetworksUpdated);
    }

    // on Android devices are discovered both by the wifi scan and by their BLE advertisements, so every update
    // reports the latest results of both scans together
    final wifiScanResult = await _startAccessPointScan((networks) {
      _wifiScanNetworks = networks;
      onNetworksUpdated([..._wifiScanNetworks, ..._bleScanNetworks]);
    });
    if (ble == null) {
      return wifiScanResult;
    }
    _isBleScanRequested = true;
    final bleScanResult = await _bleAdvertisementScanner.startScan(ble, (networks) {
      _bleScanNetworks = networks;
      onNetworksUpdated([..._wifiScanNetworks, ..._bleScanNetworks]);
    });
    return bleScanResult.isSuccess ? bleScanResult : wifiScanResult;
  }

  @override
  Future<WifiResult<void>> stopScan() async {
    final subscriptionCancelled = _scanResultsSubscription?.cancel();
    _scanResultsSubscription = null;
    _updateScanTimer?.cancel();
    _updateScanTimer = null;
    _wifiScanNetworks = [];
    _bleScanNetworks = [];

    final isBleScanRequested = _isBleScanRequested;
    _isBleScanRequested = false;
    final bleStopResult = isBleScanRequested ? await _bleAdvertisementScanner.stopScan() : const WifiSuccess(null);
    try {
      await subscriptionCancelled;
    } catch (e) {
      return WifiFailure(WifiFailureReason.platformError, cause: e);
    }
    return bleStopResult;
  }

  Future<WifiResult<void>> _startAccessPointScan(void Function(List<DiscoveredNetwork>) onAccessPointsUpdated) async {
    var isFirstCheck = true;

    try {
      final canGetScannedResults = await WiFiScan.instance.canGetScannedResults();
      if (canGetScannedResults != CanGetScannedResults.yes) {
        return WifiFailure(WifiFailureReason.wifiUnavailable, cause: canGetScannedResults);
      }

      await WiFiScan.instance.startScan();
      _updateScanTimer = Timer.periodic(_rescanInterval, (_) => unawaited(_rescan()));

      _scanResultsSubscription = WiFiScan.instance.onScannedResultsAvailable.listen((_) async {
        if (isFirstCheck) {
          // The first results include cached ones from earlier scans, which may no longer exist
          isFirstCheck = false;
          return;
        }

        try {
          final accessPoints = await WiFiScan.instance.getScannedResults();
          onAccessPointsUpdated(
            accessPoints.map((ap) => DiscoveredNetwork(ssid: ap.ssid, source: DiscoverySource.wifiScan)).toList(),
          );
        } catch (_) {}
      }, onError: (_) {});
      return const WifiSuccess(null);
    } catch (e) {
      return WifiFailure(WifiFailureReason.platformError, cause: e);
    }
  }

  Future<void> _rescan() async {
    try {
      await WiFiScan.instance.startScan();
    } catch (_) {}
  }

  Future<String?> _connectedNetwork() async {
    final connectedNetwork = await _networkInfo.getWifiName();

    // on Android the network name is wrapped in quotes, see https://pub.dev/packages/network_info_plus#android
    if (defaultTargetPlatform == TargetPlatform.android) {
      return connectedNetwork?.replaceAll('"', '');
    }
    return connectedNetwork;
  }
}
