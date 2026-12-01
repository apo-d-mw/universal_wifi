import 'dart:async';
import 'dart:ffi';
import 'dart:isolate';
import 'dart:math';

import 'package:ffi/ffi.dart';
import 'package:network_info_plus/network_info_plus.dart';
import 'package:win32/win32.dart';

import '../models/ble_scan_options.dart';
import '../models/discovered_network.dart';
import '../models/discovery_source.dart';
import '../models/wifi_result.dart';
import '../wifi_platform_adapter.dart';
import 'ssid_decoder.dart';
import 'wlan_available_network_list_extension.dart';
import 'wlan_profile.dart';

final class WindowsWifiAdapter implements WifiPlatformAdapter {
  static const _scanInterval = Duration(seconds: 5);
  static const _getAvailableNetworksInterval = Duration(seconds: 2);
  static const _checkConnectionDelay = Duration(seconds: 1);
  static const _checkConnectionRetries = 10;
  static const _emptyBssid = '00:00:00:00:00:00';
  static const _maxSsidLength = 32;

  final NetworkInfo _networkInfo = NetworkInfo();
  Timer? _scanTimer;
  Timer? _getAvailableNetworksTimer;
  HANDLE _clientHandle = HANDLE(nullptr);
  Pointer<GUID>? _guidPointer;

  @override
  Future<WifiResult<void>> startScan(
    void Function(List<DiscoveredNetwork>) onNetworksUpdated,
    BleScanOptions? ble,
  ) async {
    try {
      final initializeFailure = await _initializeWifi();
      if (initializeFailure != null) {
        return initializeFailure;
      }
      _scan();
      final getAvailableNetworksFailure = _getAvailableNetworks(onNetworksUpdated);
      if (getAvailableNetworksFailure != null) {
        return getAvailableNetworksFailure;
      }
      _scanTimer = Timer.periodic(_scanInterval, (_) => _scan());
      _getAvailableNetworksTimer = Timer.periodic(
        _getAvailableNetworksInterval,
        (_) => _getAvailableNetworks(onNetworksUpdated),
      );
      return const WifiSuccess(null);
    } catch (e) {
      return WifiFailure(WifiFailureReason.platformError, cause: e);
    }
  }

  @override
  Future<WifiResult<void>> stopScan() async {
    _scanTimer?.cancel();
    _scanTimer = null;
    _getAvailableNetworksTimer?.cancel();
    _getAvailableNetworksTimer = null;
    return const WifiSuccess(null);
  }

  @override
  Future<WifiResult<void>> connect(String ssid, String password) async {
    try {
      // initialize again in case a failed reconnection attempt called disconnect without a scan in between
      if (_guidPointer == null) {
        final initializeFailure = await _initializeWifi();
        if (initializeFailure != null) {
          return initializeFailure;
        }
      }
      final guidPointer = _guidPointer;
      if (guidPointer == null) {
        return const WifiFailure(WifiFailureReason.wifiUnavailable, cause: 'no WLAN interface');
      }

      final clientHandle = _clientHandle;
      final returnCode = await using((arena) async {
        final connectionParameters = arena<WLAN_CONNECTION_PARAMETERS>();
        connectionParameters.ref.wlanConnectionMode = wlan_connection_mode_temporary_profile;
        connectionParameters.ref.strProfile = PWSTR(wlanProfile(ssid, password).toNativeUtf16(allocator: arena));
        connectionParameters.ref.dwFlags = 0;
        connectionParameters.ref.dot11BssType = dot11_BSS_type_infrastructure;
        connectionParameters.ref.pDot11Ssid = nullptr;
        connectionParameters.ref.pDesiredBssidList = nullptr;

        return await Isolate.run(() => WlanConnect(clientHandle, guidPointer, connectionParameters));
      });
      if (returnCode != 0) {
        await disconnect();
        return WifiFailure(WifiFailureReason.connectionFailed, cause: 'WlanConnect returned $returnCode');
      }

      final checkConnectionFailure = await _checkConnection(ssid);
      if (checkConnectionFailure != null) {
        await disconnect();
        return checkConnectionFailure;
      }
      return const WifiSuccess(null);
    } catch (e) {
      return WifiFailure(WifiFailureReason.platformError, cause: e);
    }
  }

  @override
  Future<WifiResult<void>> disconnect() async {
    try {
      final guidPointer = _guidPointer;
      if (guidPointer == null) {
        return const WifiSuccess(null);
      }
      final clientHandle = _clientHandle;
      final returnCode = await Isolate.run(() => WlanDisconnect(clientHandle, guidPointer));
      await _resetState();
      if (returnCode != 0) {
        return WifiFailure(WifiFailureReason.platformError, cause: 'WlanDisconnect returned $returnCode');
      }
      return const WifiSuccess(null);
    } catch (e) {
      return WifiFailure(WifiFailureReason.platformError, cause: e);
    }
  }

  @override
  Future<WifiResult<String?>> currentNetwork() async {
    try {
      return WifiSuccess(await _networkInfo.getWifiName());
    } catch (e) {
      return WifiFailure(WifiFailureReason.platformError, cause: e);
    }
  }

  Future<WifiFailure<void>?> _initializeWifi() async {
    await _resetState();
    return await using((arena) async {
      final negotiatedVersionPointer = arena<Uint32>();
      final clientHandlePointer = arena<Pointer>();
      final openReturnCode = await Isolate.run(() => WlanOpenHandle(2, negotiatedVersionPointer, clientHandlePointer));
      if (openReturnCode != 0) {
        return WifiFailure(WifiFailureReason.wifiUnavailable, cause: 'WlanOpenHandle returned $openReturnCode');
      }
      final clientHandle = HANDLE(clientHandlePointer.value);
      _clientHandle = clientHandle;

      final interfacesPointer = arena<Pointer<WLAN_INTERFACE_INFO_LIST>>();
      final enumReturnCode = await Isolate.run(() => WlanEnumInterfaces(clientHandle, interfacesPointer));
      if (enumReturnCode != 0) {
        return WifiFailure(WifiFailureReason.wifiUnavailable, cause: 'WlanEnumInterfaces returned $enumReturnCode');
      }
      try {
        final interfacesList = interfacesPointer.value.ref;
        if (interfacesList.dwNumberOfItems == 0) {
          return const WifiFailure(WifiFailureReason.wifiUnavailable, cause: 'no WLAN interface');
        }
        _guidPointer = malloc<GUID>()..ref = interfacesList.InterfaceInfo[0].InterfaceGuid;
        return null;
      } finally {
        WlanFreeMemory(interfacesPointer.value);
      }
    });
  }

  Future<WifiFailure<void>?> _checkConnection(String ssid) async {
    var retriesLeft = _checkConnectionRetries;
    String? connectedNetwork;
    while (retriesLeft != 0) {
      try {
        connectedNetwork = await _networkInfo.getWifiName();
        final bssid = await _networkInfo.getWifiBSSID();

        // getWifiName may already report the network the computer is still trying to join, but then the BSSID is
        // empty, so both checks together ensure that the connection is established
        if (connectedNetwork == ssid && bssid != _emptyBssid) {
          return null;
        }
      } catch (e) {
        return WifiFailure(WifiFailureReason.platformError, cause: e);
      }
      retriesLeft -= 1;
      await Future<void>.delayed(_checkConnectionDelay);
    }
    return WifiFailure(WifiFailureReason.connectionFailed, cause: 'connected network is $connectedNetwork');
  }

  void _scan() {
    final guidPointer = _guidPointer;
    if (guidPointer == null) {
      return;
    }
    WlanScan(_clientHandle, guidPointer, null, null);
  }

  WifiFailure<void>? _getAvailableNetworks(void Function(List<DiscoveredNetwork>) onNetworksUpdated) {
    return using((arena) {
      final guidPointer = _guidPointer;
      if (guidPointer == null) {
        return const WifiFailure(WifiFailureReason.wifiUnavailable, cause: 'no WLAN interface');
      }
      final availableNetworksPointer = arena<Pointer<WLAN_AVAILABLE_NETWORK_LIST>>();
      final returnCode = WlanGetAvailableNetworkList(_clientHandle, guidPointer, 1, availableNetworksPointer);
      if (returnCode != 0) {
        return WifiFailure(WifiFailureReason.platformError, cause: 'WlanGetAvailableNetworkList returned $returnCode');
      }
      final networks = <DiscoveredNetwork>[];
      try {
        for (final network in availableNetworksPointer.value.network) {
          final dot11Ssid = network.dot11Ssid;
          final length = min(dot11Ssid.uSSIDLength, _maxSsidLength);
          final ssid = decodeSsid([for (var i = 0; i < length; i++) dot11Ssid.ucSSID[i]]);
          networks.add(DiscoveredNetwork(ssid: ssid, source: DiscoverySource.wifiScan));
        }
      } finally {
        WlanFreeMemory(availableNetworksPointer.value);
      }
      onNetworksUpdated(networks);
      return null;
    });
  }

  Future<void> _resetState() async {
    final clientHandle = _clientHandle;
    if (clientHandle.address != 0) {
      final returnCode = await Isolate.run(() => WlanCloseHandle(clientHandle));
      if (returnCode != 0) return;
    }
    _clientHandle = HANDLE(nullptr);
    final guidPointer = _guidPointer;
    if (guidPointer != null) {
      malloc.free(guidPointer);
    }
    _guidPointer = null;
  }
}
