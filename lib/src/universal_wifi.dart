import 'package:flutter/foundation.dart';

import 'mobile/mobile_wifi_adapter.dart';
import 'models/ble_scan_options.dart';
import 'models/discovered_network.dart';
import 'models/wifi_capabilities.dart';
import 'models/wifi_result.dart';
import 'wifi_platform_adapter.dart';
import 'windows/windows_wifi_adapter.dart';

class UniversalWifi {
  /// What the current platform supports. All false on unsupported platforms (macOS, Linux, web).
  static WifiCapabilities get capabilities {
    if (kIsWeb) return WifiCapabilities.none;
    return switch (defaultTargetPlatform) {
      TargetPlatform.android => const WifiCapabilities(canScanWifi: true, canScanBle: true, canConnect: true),
      TargetPlatform.iOS => const WifiCapabilities(canScanWifi: false, canScanBle: true, canConnect: true),
      TargetPlatform.windows => const WifiCapabilities(canScanWifi: true, canScanBle: false, canConnect: true),
      _ => WifiCapabilities.none,
    };
  }

  final WifiPlatformAdapter? _adapter;

  UniversalWifi() : _adapter = platformAdapter();

  @visibleForTesting
  UniversalWifi.withAdapter(WifiPlatformAdapter? adapter) : _adapter = adapter;

  /// Starts scanning. Every update reports the full current list (Wi-Fi and BLE merged).
  ///
  /// [ble]:
  /// - Android: optional. If given, the BLE scan runs next to the Wi-Fi scan.
  /// - iOS: required, because iOS has no Wi-Fi scan API. Without it the result is
  ///   [WifiFailureReason.bleOptionsRequired].
  /// - Windows: ignored.
  ///
  /// On Android the scan succeeds if at least one of the Wi-Fi scan and the BLE scan started. If both fail, the
  /// failure carries the reason of the Wi-Fi scan.
  Future<WifiResult<void>> startScan(
    void Function(List<DiscoveredNetwork> networks) onNetworksUpdated, {
    BleScanOptions? ble,
  }) => _run(
    (adapter) => adapter.startScan(onNetworksUpdated, defaultTargetPlatform == TargetPlatform.windows ? null : ble),
  );

  Future<WifiResult<void>> stopScan() => _run((adapter) => adapter.stopScan());

  /// Joins a WPA/WPA2-PSK network. Succeeds only once the device is verified to be on [ssid].
  Future<WifiResult<void>> connect(String ssid, String password) => _run((adapter) => adapter.connect(ssid, password));

  Future<WifiResult<void>> disconnect() => _run((adapter) => adapter.disconnect());

  /// SSID of the currently connected Wi-Fi network, or `WifiSuccess(null)` if not connected.
  Future<WifiResult<String?>> currentNetwork() => _run((adapter) => adapter.currentNetwork());

  Future<WifiResult<T>> _run<T>(Future<WifiResult<T>> Function(WifiPlatformAdapter adapter) call) async {
    final adapter = _adapter;
    if (adapter == null) {
      return WifiFailure(WifiFailureReason.unsupportedPlatform, cause: kIsWeb ? 'web' : defaultTargetPlatform.name);
    }
    try {
      return await call(adapter);
    } catch (e) {
      return WifiFailure(WifiFailureReason.platformError, cause: e);
    }
  }
}

/// The adapter for the current platform, or `null` if the platform is not supported.
@visibleForTesting
WifiPlatformAdapter? platformAdapter() {
  if (kIsWeb) return null;
  return switch (defaultTargetPlatform) {
    TargetPlatform.android || TargetPlatform.iOS => MobileWifiAdapter(),
    TargetPlatform.windows => WindowsWifiAdapter(),
    _ => null,
  };
}
