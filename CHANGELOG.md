## 0.1.0

- Initial release.
- `UniversalWifi` with `startScan`, `stopScan`, `connect`, `disconnect`, `currentNetwork` and `capabilities` for
  Android, iOS and Windows.
- Networks can also be found through devices that announce their SSID over BLE (`BleScanOptions`, filtering by
  manufacturer id and/or service UUIDs). This is the only way to find networks on iOS.
- All calls return a `WifiResult` and never throw.
- Windows: SSID and password are XML-escaped in the WLAN profile. A missing WLAN interface is reported as
  `wifiUnavailable`, and a rejected `WlanConnect` fails right away with `connectionFailed`.
- Windows: SSIDs are decoded as UTF-8 (Latin-1 fallback), and the WLAN API's interface and network lists are freed
  after use.
