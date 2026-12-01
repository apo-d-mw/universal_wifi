# Testing

## Automated tests

```bash
flutter test
```

| Area | File | Covers |
| --- | --- | --- |
| Models | `test/models/` | equality, defaults, `hasFilter`, exhaustive `WifiResult` matching |
| BLE scanner | `test/ble/` | permission / Bluetooth state / invalid options mapping, `ScanFilter` contents (manufacturer id, service UUIDs, both), decoder input, de-duplication, freshness timeout |
| Android / iOS adapter | `test/mobile/` | iOS BLE-only scan, `bleOptionsRequired`, Android Wi-Fi + BLE merge, first Wi-Fi batch dropped, `connect` / `disconnect` / `currentNetwork` result mapping (plugin channels mocked) |
| Windows | `test/windows/` | WLAN profile XML (unchanged for plain input, escaped special characters), SSID decoding (UTF-8, Latin-1 fallback) |
| Facade | `test/universal_wifi_test.dart` | platform selection, capabilities, `ble` ignored on Windows, exceptions become `platformError` |

Not covered by unit tests: anything that talks to real hardware. The Windows adapter (`wlanapi.dll` through FFI) can
only be tested on Windows. All of the checks below are manual.

## Builds

```bash
cd example
flutter build apk
flutter build ios --no-codesign   # macOS
flutter build windows             # Windows
```

## Manual tests with the example app

Preparation:
- A phone hotspot (WPA2) you can rename. Use three SSID/password pairs during the run:
  1. plain: `test-hotspot` / `password123`
  2. XML special characters: `Tom & Jerry <5G>` / `p&ss<w>rd"'`
  3. non-ASCII: `Café ☕` / `password123`
- A second phone running a BLE advertiser (e.g. nRF Connect → Advertiser) with
  - manufacturer data: company id `FFFF`, payload = the hotspot SSID as ASCII, and
  - a service UUID (e.g. `FEAA`) with service data = the hotspot SSID as ASCII.

Results are shown as a snackbar (`OK` or `failed: <reason> (<cause>)`).

### Android

| # | Test | Expected |
| --- | --- | --- |
| A-1 | Start scan with both BLE fields empty | Wi-Fi networks appear with chip `wifiScan`. Networks that went away before the scan don't show up (first result batch is dropped), the list refreshes about every 30 s |
| A-2 | Start scan with manufacturer id `FFFF` | the advertised SSID also appears with chip `ble`. It disappears 10–15 s after the advertiser stops |
| A-3 | Start scan with only service UUID `FEAA` | the SSID decoded from the service data appears with chip `ble` |
| A-4 | Manufacturer id + service UUID, advertiser sends only one of them | the device still appears (filters are combined with OR) |
| A-5 | Tap the hotspot, enter the password | `Connect: OK`, current network = the hotspot. Repeat with SSID pairs 2 and 3 |
| A-6 | Connect with a wrong password | `connectionFailed`, no crash |
| A-7 | Disconnect | `Disconnect: OK`, the phone goes back to its normal network |
| A-8 | Deny the location permission, then connect | `permissionDenied` |
| A-9 | Bluetooth off, scan with a manufacturer id | scan still starts (Wi-Fi only). With location services also off: `wifiUnavailable` |
| A-10 | Deny the Bluetooth permission, scan with a manufacturer id | scan still starts (Wi-Fi only), no BLE results |

### iOS

| # | Test | Expected |
| --- | --- | --- |
| I-1 | Start scan with both BLE fields empty | `bleOptionsRequired` |
| I-2 | Start scan with manufacturer id `FFFF` | the advertised SSID appears with chip `ble` |
| I-3 | Start scan with only service UUID `FEAA` | the SSID from the service data appears |
| I-4 | Connect to the hotspot (SSID pairs 1–3) | system join prompt, then `Connect: OK` and current network = the hotspot |
| I-5 | Disconnect | `Disconnect: OK` |
| I-6 | Fresh install, deny Bluetooth, scan | `permissionDenied` |
| I-7 | Fresh install, deny location, connect | `permissionDenied` |
| I-8 | Bluetooth off, scan | `bluetoothUnavailable` |
| I-9 | Signed build with only the `HotspotConfiguration` and `wifi-info` entitlements | I-4 and the current network both work |

### Windows

These cover the behaviour that changed compared with the code the package was extracted from.

| # | Test | Expected |
| --- | --- | --- |
| W-1 | Start scan | Wi-Fi networks appear with chip `wifiScan`, the list updates every few seconds. The BLE fields are not shown |
| W-2 | Non-ASCII SSID (pair 3) | shown correctly as `Café ☕`, not as garbled characters. Connect succeeds |
| W-3 | XML special characters (pair 2) | connect succeeds (the profile is XML-escaped) |
| W-4 | Plain SSID (pair 1), then disconnect | `Connect: OK`, current network = the hotspot. `Disconnect: OK`, Windows goes back to its usual network |
| W-5 | Wrong password | `connectionFailed`. If Windows rejects `WlanConnect` it fails right away with `WlanConnect returned <code>`, otherwise after about 10 s with `connected network is …` |
| W-6 | Disable the Wi-Fi adapter (Device Manager or airplane mode), start scan | `wifiUnavailable` right away (before: the scan "started" and stayed empty) |
| W-7 | Re-enable the adapter, connect without scanning first | connect still works (the adapter initialises itself) |
| W-8 | Memory: start the scan and leave it running for 15 min. Watch the app's memory (Task Manager → Details → Memory (private working set)) | stays flat. Before, it grew steadily because the network list was never freed (one list every 2 s) |
| W-9 | Memory: connect and disconnect 20 times in a row | no steady growth, no crash |

### Unsupported platforms

| # | Test | Expected |
| --- | --- | --- |
| U-1 | Call any method on macOS or Linux (e.g. from a test app) | `unsupportedPlatform` with the platform name as cause, no crash. `UniversalWifi.capabilities` all false |
