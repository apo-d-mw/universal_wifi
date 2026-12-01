import 'package:flutter/foundation.dart';

@immutable
class WifiCapabilities {
  /// Scanning for Wi-Fi access points is available (Android, Windows).
  final bool canScanWifi;

  /// Scanning for BLE advertisements is available (Android, iOS).
  final bool canScanBle;

  /// Joining and leaving networks is available (Android, iOS, Windows).
  final bool canConnect;

  const WifiCapabilities({required this.canScanWifi, required this.canScanBle, required this.canConnect});

  static const none = WifiCapabilities(canScanWifi: false, canScanBle: false, canConnect: false);

  @override
  bool operator ==(Object other) =>
      other is WifiCapabilities &&
      other.canScanWifi == canScanWifi &&
      other.canScanBle == canScanBle &&
      other.canConnect == canConnect;

  @override
  int get hashCode => Object.hash(canScanWifi, canScanBle, canConnect);

  @override
  String toString() => 'WifiCapabilities(canScanWifi: $canScanWifi, canScanBle: $canScanBle, canConnect: $canConnect)';
}
