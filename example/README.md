# universal_wifi example

Lists Wi-Fi networks found by Wi-Fi scan (Android, Windows) and through devices that announce their SSID over BLE
(Android, iOS), joins a network after asking for its password, leaves it again and shows the current network.

To try finding networks over BLE, play the device side with a second phone: advertise with the nRF Connect advertiser
(or similar) with custom manufacturer data or a service UUID with service data, and enter the manufacturer id (hex)
and/or the service UUID before starting the scan. The manufacturer or service data payload is shown as ASCII, falling
back to the device name.