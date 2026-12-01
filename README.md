# universal_wifi

Scan for and join WPA/WPA2-PSK Wi-Fi networks on Android, iOS and Windows with one API.

iOS has no API to scan for Wi-Fi networks. To still find networks there, the package can listen for BLE advertisements
from devices that announce the SSID of their own access point. This is not a general BLE scanner: it only finds
networks whose device advertises them as described in [Finding networks over BLE](#finding-networks-over-ble).

A pure Dart package on top of [`wifi_iot`](https://pub.dev/packages/wifi_iot),
[`wifi_scan`](https://pub.dev/packages/wifi_scan), [`network_info_plus`](https://pub.dev/packages/network_info_plus),
[`universal_ble`](https://pub.dev/packages/universal_ble), [`permission_handler`](https://pub.dev/packages/permission_handler)
and [`win32`](https://pub.dev/packages/win32).

## Platform support

|                         | Android | iOS | Windows |
| ----------------------- | :-----: | :-: | :-----: |
| Wi-Fi scan              |    ✓    |     |    ✓    |
| Networks found over BLE |    ✓    |  ✓  |         |
| Connect / disconnect    |    ✓    |  ✓  |    ✓    |
| Current network         |    ✓    |  ✓  |    ✓    |

On other platforms every call returns `WifiFailureReason.unsupportedPlatform`. `UniversalWifi.capabilities` reports
the current platform's support at runtime.

## Usage

```dart
import 'package:universal_wifi/universal_wifi.dart';

final wifi = UniversalWifi();

final result = await wifi.startScan(
  (networks) {
    for (final network in networks) {
      print('${network.ssid} (${network.source.name})');
    }
  },
  ble: BleScanOptions(
    manufacturerId: 0xFFFF,
    ssidFromAdvertisement: (advertisement) {
      final payload = advertisement.manufacturerData[0xFFFF];
      return payload == null ? null : String.fromCharCodes(payload);
    },
  ),
);

if (result case WifiFailure(:final reason, :final cause)) {
  print('scan not started: ${reason.name} $cause');
}

await wifi.stopScan();

switch (await wifi.connect('MyDevice-1234', 'password')) {
  case WifiSuccess():
    print('connected');
  case WifiFailure(:final reason):
    print('connect failed: ${reason.name}');
}

await wifi.disconnect();
```

Every scan update reports the full current list of networks, from the Wi-Fi scan and from BLE merged. Each entry is a
`DiscoveredNetwork` with its `ssid` and `source` (`DiscoverySource.wifiScan` or `DiscoverySource.ble`). The same SSID
can appear once per source. Without `ble`, only the Wi-Fi scan runs, so on iOS `ble` is required.

### Results instead of exceptions

Every call returns a `WifiResult<T>`: `WifiSuccess<T>` or `WifiFailure<T>`. Plugin exceptions and platform error
codes become failures, with the original exception, return code or a message in `WifiFailure.cause`. The package doesn't
log, so log failures in your app.

| `WifiFailureReason`    | When                                                                               |
| ---------------------- | ---------------------------------------------------------------------------------- |
| `unsupportedPlatform`  | not Android, iOS or Windows                                                         |
| `bleOptionsRequired`   | `startScan` on iOS without `ble`                                                    |
| `invalidBleOptions`    | `BleScanOptions` with neither `manufacturerId` nor `serviceUuids`                   |
| `permissionDenied`     | location (on `connect`) or Bluetooth (on a BLE scan) not granted                    |
| `bluetoothUnavailable` | Bluetooth is off or not available                                                   |
| `wifiUnavailable`      | Wi-Fi scan results not available (Android), no WLAN interface (Windows)             |
| `connectionFailed`     | joining was rejected, or the device is not on the SSID afterwards                   |
| `platformError`        | unexpected exception or non-zero Win32 return code                                  |

### Finding networks over BLE

A network shows up through BLE only if the device behind it advertises its SSID, and your app tells the package how to
recognise and read those advertisements. Both sides have to match.

#### Device side

While its access point is open, the device sends BLE advertisements that

- **can be recognised**: either manufacturer specific data under a company identifier, or an advertised service UUID.
  Use your company's [Bluetooth SIG company identifier](https://www.bluetooth.com/specifications/assigned-numbers/) or
  your own service UUID. Don't use Apple's iBeacon format: iOS doesn't pass iBeacon advertisements to apps.
- **carry the SSID**, or enough to rebuild it: in the manufacturer data payload, in the service data of the service
  UUID, or in the device name. A legacy advertisement holds 31 bytes in total, so a 32-byte SSID often doesn't fit.
  Sending only the variable part (e.g. a serial number) and adding a fixed prefix in the app works well.
- **repeat often enough**: the app drops a network when no advertisement arrived for `freshnessTimeout` (10 s by
  default), so advertise at an interval well below that, e.g. every 100 ms to 1 s. Stop advertising when the access
  point closes.

The device doesn't need to be connectable. The package never connects over BLE and never reads a password from the
advertisement: your app passes the password to `connect` itself.

#### App side

Passing `BleScanOptions` to `startScan` turns this on:

- `manufacturerId`: BLE company identifier to filter on.
- `serviceUuids`: advertised service UUIDs to filter on.
- `ssidFromAdvertisement`: gets every advertisement that passes the filter as a `BleAdvertisement` (`name`,
  `serviceUuids`, `manufacturerData` by company id, `serviceData` by service UUID) and returns the SSID, or `null` to
  ignore it.
- `freshnessTimeout` (default 10 s) and `freshnessCheckInterval` (default 5 s): a device is removed from the list
  once it hasn't advertised for `freshnessTimeout`. The check runs every `freshnessCheckInterval`.

At least one of `manufacturerId` and `serviceUuids` is required. If you give both, an advertisement matching
**either** passes (that's how `universal_ble` combines filters), so check what you rely on in `ssidFromAdvertisement`.
`serviceData` keys are 128-bit lowercase UUIDs.

Per platform:
- Android: `ble` is optional. With it, BLE runs next to the Wi-Fi scan, and `startScan` succeeds if at least one of
  them started. If both fail, you get the Wi-Fi scan's reason.
- iOS: `ble` is required (`bleOptionsRequired` otherwise), because BLE is the only way to find networks.
- Windows: `ble` is ignored.

## Platform setup

The package requests permissions at runtime: location on `connect`, Bluetooth when a BLE scan starts. Your app
declares them.

### Android

`wifi_iot`, `wifi_scan` and `network_info_plus` merge in the Wi-Fi and location permissions (`ACCESS_WIFI_STATE`,
`CHANGE_WIFI_STATE`, `CHANGE_NETWORK_STATE`, `ACCESS_FINE_LOCATION`, `ACCESS_COARSE_LOCATION`, …). To find networks
over BLE, add to `android/app/src/main/AndroidManifest.xml`:

```xml
<uses-permission android:name="android.permission.ACCESS_NETWORK_STATE" />
<uses-permission android:name="android.permission.BLUETOOTH" android:maxSdkVersion="30" />
<uses-permission android:name="android.permission.BLUETOOTH_ADMIN" android:maxSdkVersion="30" />
<uses-permission android:name="android.permission.BLUETOOTH_CONNECT" />
<uses-permission
    android:name="android.permission.BLUETOOTH_SCAN"
    android:usesPermissionFlags="neverForLocation" />
```

Remove `neverForLocation` if your devices advertise as beacons, because Android filters some beacons out of the results
when that flag is set.

### iOS

`ios/Runner/Info.plist`:

```xml
<key>NSBluetoothAlwaysUsageDescription</key>
<string>Bluetooth is used to discover nearby devices.</string>
<key>NSLocationWhenInUseUsageDescription</key>
<string>Location access is required to join Wi-Fi networks.</string>
<key>NSLocationAlwaysAndWhenInUseUsageDescription</key>
<string>Location access is required to join Wi-Fi networks.</string>
```

`ios/Runner/Runner.entitlements` (set as `CODE_SIGN_ENTITLEMENTS` of the Runner target), with both capabilities
enabled for your App ID:

```xml
<key>com.apple.developer.networking.HotspotConfiguration</key>
<true/>
<key>com.apple.developer.networking.wifi-info</key>
<true/>
```

`HotspotConfiguration` is needed to join networks, `wifi-info` to read the current SSID. `connect` reads it to check
that joining worked.

`permission_handler` only compiles in the permissions an app enables:

- **Swift Package Manager**: nothing to do. `permission_handler_apple` enables the location permission by itself when
  one of the location usage descriptions above is in `Info.plist`.
- **CocoaPods**: enable it in `ios/Podfile`:

  ```ruby
  post_install do |installer|
    installer.pods_project.targets.each do |target|
      flutter_additional_ios_build_settings(target)
      target.build_configurations.each do |config|
        config.build_settings['GCC_PREPROCESSOR_DEFINITIONS'] ||= [
          '$(inherited)',
          'PERMISSION_LOCATION=1',
        ]
      end
    end
  end
  ```

### Windows

No setup needed.

## Behaviour and limitations

- **WPA/WPA2-PSK only.** Security type and timings are fixed.
- **`connect` succeeds only once the device is on the requested SSID.** On Android it also routes the app's traffic
  over Wi-Fi (`forceWifiUsage`). `disconnect` undoes that.
- **Android ignores the first Wi-Fi scan results.** They come from Android's cache and can list access points that are
  gone. The scan repeats every 30 s.
- **Windows uses the first WLAN interface only.** It scans every 5 s and reads the network list every 2 s. `connect`
  joins with a temporary profile and waits up to 10 s for the connection. SSIDs are decoded as UTF-8, or as Latin-1
  if they aren't valid UTF-8.

## License

MIT, see [LICENSE](LICENSE).
