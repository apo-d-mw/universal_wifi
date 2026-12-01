import 'models/ble_scan_options.dart';
import 'models/discovered_network.dart';
import 'models/wifi_result.dart';

abstract interface class WifiPlatformAdapter {
  Future<WifiResult<void>> startScan(void Function(List<DiscoveredNetwork>) onNetworksUpdated, BleScanOptions? ble);

  Future<WifiResult<void>> stopScan();

  Future<WifiResult<void>> connect(String ssid, String password);

  Future<WifiResult<void>> disconnect();

  Future<WifiResult<String?>> currentNetwork();
}
